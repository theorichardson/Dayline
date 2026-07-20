import Foundation
import GoogleSignIn
import SwiftUI
import UIKit

struct GoogleCalendarEventSnapshot {
    let eventId: String
    let calendarId: String
    let attendees: [[String: Any]]
}

enum GoogleCalendarError: LocalizedError {
    case notConfigured
    case notSignedIn
    case missingRootViewController
    case eventNotFound
    case invalidResponse
    case accountAlreadyLinked(String)
    case api(String)

    var errorDescription: String? {
        switch self {
        case .notConfigured:
            return "Google Sign-In is not configured yet."
        case .notSignedIn:
            return "Sign in with Google to RSVP."
        case .missingRootViewController:
            return "Unable to present Google Sign-In."
        case .eventNotFound:
            return "Couldn't find this event in Google Calendar."
        case .invalidResponse:
            return "Unexpected response from Google Calendar."
        case .accountAlreadyLinked(let email):
            return "\(email) is already signed in."
        case .api(let message):
            return message
        }
    }
}

private struct GoogleCalendarListEntry {
    let id: String
    let title: String
    let color: Color
}

private final class GoogleAccountRuntime {
    let account: GoogleAccount
    var refreshToken: String
    var accessToken: String?
    var accessTokenExpiry: Date?

    init(account: GoogleAccount, refreshToken: String, accessToken: String? = nil, accessTokenExpiry: Date? = nil) {
        self.account = account
        self.refreshToken = refreshToken
        self.accessToken = accessToken
        self.accessTokenExpiry = accessTokenExpiry
    }
}

@MainActor
final class GoogleCalendarService: ObservableObject {
    @Published private(set) var accounts: [GoogleAccount] = []
    @Published private(set) var isSignedIn = false
    /// Primary account email (first linked) — kept for call-site compatibility.
    @Published private(set) var userEmail: String?
    @Published private(set) var profileImageURL: URL?
    @Published private(set) var isLiveSyncing = false
    @Published private(set) var lastSyncedAt: Date?
    @Published private(set) var lastSyncError: String?
    @Published var lastErrorMessage: String?

    /// Poll while the app is foregrounded so RSVPs/new invites show up quickly.
    static let liveSyncInterval: TimeInterval = 15

    private var liveSyncTask: Task<Void, Never>?
    private var syncGeneration = 0
    private var runtimes: [String: GoogleAccountRuntime] = [:]
    private var calendarCache: [String: (fetchedAt: Date, calendars: [GoogleCalendarListEntry])] = [:]

    init() {
        restoreSessions()
    }

    // MARK: - Account management

    func restoreSessions() {
        guard GoogleAuthConfig.isConfigured else {
            publishAccounts([])
            return
        }

        GIDSignIn.sharedInstance.configuration = GIDConfiguration(clientID: GoogleAuthConfig.clientID)

        var loaded: [GoogleAccountRuntime] = []
        for account in GoogleAccountStore.loadAccounts() {
            guard let refresh = GoogleAccountStore.refreshToken(for: account.id) else { continue }
            loaded.append(GoogleAccountRuntime(account: account, refreshToken: refresh))
        }
        applyRuntimes(loaded)

        GIDSignIn.sharedInstance.restorePreviousSignIn { [weak self] user, _ in
            Task { @MainActor in
                self?.importSDKUserIfNeeded(user)
            }
        }
    }

    /// Interactive sign-in — adds (or refreshes) one account without wiping others.
    func addAccount() async throws {
        guard GoogleAuthConfig.isConfigured else { throw GoogleCalendarError.notConfigured }
        guard let root = Self.topViewController() else {
            throw GoogleCalendarError.missingRootViewController
        }

        GIDSignIn.sharedInstance.configuration = GIDConfiguration(clientID: GoogleAuthConfig.clientID)
        let result = try await GIDSignIn.sharedInstance.signIn(
            withPresenting: root,
            hint: nil,
            additionalScopes: GoogleAuthConfig.signInScopes
        )
        try persistGIDUser(result.user, allowDuplicateRefresh: true)
    }

    /// Compatibility alias used by older call sites.
    func signIn() async throws {
        try await addAccount()
    }

    func removeAccount(id: String) {
        GoogleAccountStore.removeAccount(id: id)
        runtimes.removeValue(forKey: id)
        calendarCache.removeValue(forKey: id)
        publishFromRuntimes()
        if accounts.isEmpty {
            stopLiveSync()
            GIDSignIn.sharedInstance.signOut()
            lastSyncedAt = nil
            lastSyncError = nil
        }
    }

    func signOut() {
        stopLiveSync()
        GIDSignIn.sharedInstance.signOut()
        GoogleAccountStore.removeAll()
        runtimes.removeAll()
        calendarCache.removeAll()
        lastSyncedAt = nil
        lastSyncError = nil
        publishFromRuntimes()
    }

    func ensureSignedIn() async throws {
        if isSignedIn { return }
        try await addAccount()
    }

    /// Profile photo for an attendee — matches any signed-in account email.
    func photoURL(for email: String?) -> URL? {
        guard let raw = email?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return nil
        }
        return accounts.first(where: { $0.email.lowercased() == raw.lowercased() })?.profileImageURL
    }

    // MARK: - Live sync

    func startLiveSync(
        interval: TimeInterval = GoogleCalendarService.liveSyncInterval,
        window: @escaping @MainActor () -> (start: Date, end: Date),
        onUpdate: @escaping @MainActor ([CalendarEvent]) -> Void
    ) {
        guard GoogleAuthConfig.isConfigured, isSignedIn else { return }
        if liveSyncTask != nil { return }

        liveSyncTask = Task { @MainActor [weak self] in
            guard let self else { return }
            await self.pollOnce(window: window, onUpdate: onUpdate)
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: UInt64(interval * 1_000_000_000))
                guard !Task.isCancelled else { break }
                await self.pollOnce(window: window, onUpdate: onUpdate)
            }
        }
    }

    func stopLiveSync() {
        liveSyncTask?.cancel()
        liveSyncTask = nil
        isLiveSyncing = false
    }

    func syncNow(
        from start: Date,
        to end: Date
    ) async -> [CalendarEvent]? {
        guard isSignedIn else { return nil }

        syncGeneration += 1
        let generation = syncGeneration
        isLiveSyncing = true
        defer {
            if generation == syncGeneration {
                isLiveSyncing = false
            }
        }

        let snapshot = Array(runtimes.values)
        guard !snapshot.isEmpty else { return nil }

        var combined: [CalendarEvent] = []
        var errors: [String] = []

        await withTaskGroup(of: Result<[CalendarEvent], Error>.self) { group in
            for runtime in snapshot {
                group.addTask { @MainActor in
                    do {
                        let events = try await self.fetchEvents(for: runtime, from: start, to: end)
                        return .success(events)
                    } catch {
                        return .failure(error)
                    }
                }
            }

            for await result in group {
                switch result {
                case .success(let events):
                    combined.append(contentsOf: events)
                case .failure(let error):
                    errors.append(error.localizedDescription)
                }
            }
        }

        if combined.isEmpty, !errors.isEmpty {
            lastSyncError = errors.joined(separator: " · ")
            lastErrorMessage = lastSyncError
            return nil
        }

        lastSyncedAt = Date()
        lastSyncError = errors.isEmpty ? nil : errors.joined(separator: " · ")
        return Self.dedupeGoogleEvents(combined).sorted { $0.startDate < $1.startDate }
    }

    private func pollOnce(
        window: @MainActor () -> (start: Date, end: Date),
        onUpdate: @MainActor ([CalendarEvent]) -> Void
    ) async {
        guard isSignedIn else { return }
        let range = window()
        if let events = await syncNow(from: range.start, to: range.end) {
            onUpdate(events)
        }
    }

    // MARK: - RSVP

    func setRSVP(
        googleCalendarId: String?,
        googleEventId: String?,
        googleAccountEmail: String?,
        iCalUID: String?,
        startDate: Date?,
        title: String?,
        status: RSVPStatus
    ) async throws -> RSVPStatus {
        try await ensureSignedIn()

        let ordered = orderedAccountsForRSVP(preferredEmail: googleAccountEmail, iCalUID: iCalUID)
        guard !ordered.isEmpty else { throw GoogleCalendarError.notSignedIn }

        var lastError: Error = GoogleCalendarError.eventNotFound
        for runtime in ordered {
            do {
                let token = try await validAccessToken(for: runtime)
                let snapshot = try await findEvent(
                    googleCalendarId: googleCalendarId,
                    googleEventId: googleEventId,
                    iCalUID: iCalUID,
                    startDate: startDate,
                    title: title,
                    accessToken: token,
                    accountID: runtime.account.id
                )

                let myEmail = runtime.account.email.lowercased()
                var attendees = snapshot.attendees
                var foundSelf = false
                for index in attendees.indices {
                    let email = (attendees[index]["email"] as? String)?.lowercased()
                    if email == myEmail || (attendees[index]["self"] as? Bool) == true {
                        attendees[index]["responseStatus"] = status.googleValue
                        foundSelf = true
                    }
                }

                if !foundSelf {
                    attendees.append([
                        "email": myEmail,
                        "responseStatus": status.googleValue,
                        "self": true
                    ])
                }

                try await patchAttendees(
                    calendarId: snapshot.calendarId,
                    eventId: snapshot.eventId,
                    attendees: attendees,
                    accessToken: token
                )
                return status
            } catch {
                lastError = error
                continue
            }
        }

        throw lastError
    }

    private func orderedAccountsForRSVP(preferredEmail: String?, iCalUID _: String?) -> [GoogleAccountRuntime] {
        let all = Array(runtimes.values)
        guard !all.isEmpty else { return [] }

        var ordered: [GoogleAccountRuntime] = []
        var seen = Set<String>()

        func append(_ runtime: GoogleAccountRuntime) {
            guard !seen.contains(runtime.account.id) else { return }
            seen.insert(runtime.account.id)
            ordered.append(runtime)
        }

        if let preferredEmail {
            if let match = all.first(where: { $0.account.email.lowercased() == preferredEmail.lowercased() }) {
                append(match)
            }
        }

        for runtime in all {
            append(runtime)
        }
        return ordered
    }

    // MARK: - Event fetch (per account)

    private func fetchEvents(
        for runtime: GoogleAccountRuntime,
        from start: Date,
        to end: Date
    ) async throws -> [CalendarEvent] {
        let token = try await validAccessToken(for: runtime)
        let calendars = try await calendarList(for: runtime.account.id, accessToken: token)
        var events: [CalendarEvent] = []

        for calendar in calendars {
            let batch = try await fetchEvents(
                calendar: calendar,
                from: start,
                to: end,
                accessToken: token,
                userEmail: runtime.account.email
            )
            events.append(contentsOf: batch)
        }
        return events
    }

    private func fetchEvents(
        calendar: GoogleCalendarListEntry,
        from start: Date,
        to end: Date,
        accessToken: String,
        userEmail: String
    ) async throws -> [CalendarEvent] {
        let encoded = Self.encodePathComponent(calendar.id)
        var components = URLComponents(
            string: "https://www.googleapis.com/calendar/v3/calendars/\(encoded)/events"
        )!
        components.queryItems = [
            URLQueryItem(name: "timeMin", value: iso8601(start)),
            URLQueryItem(name: "timeMax", value: iso8601(end)),
            URLQueryItem(name: "singleEvents", value: "true"),
            URLQueryItem(name: "orderBy", value: "startTime"),
            URLQueryItem(name: "maxResults", value: "250"),
            URLQueryItem(name: "showDeleted", value: "false")
        ]

        var request = URLRequest(url: components.url!)
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")

        let (data, response) = try await URLSession.shared.data(for: request)
        try validate(response: response, data: data)

        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let items = json["items"] as? [[String: Any]] else {
            return []
        }

        return items.compactMap {
            CalendarEvent(
                googleJSON: $0,
                calendarId: calendar.id,
                calendarTitle: calendar.title,
                calendarColor: calendar.color,
                userEmail: userEmail
            )
        }
    }

    private func calendarList(for accountID: String, accessToken: String) async throws -> [GoogleCalendarListEntry] {
        if let cached = calendarCache[accountID],
           Date().timeIntervalSince(cached.fetchedAt) < 5 * 60 {
            return cached.calendars
        }

        var request = URLRequest(
            url: URL(string: "https://www.googleapis.com/calendar/v3/users/me/calendarList?maxResults=50")!
        )
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        let (data, response) = try await URLSession.shared.data(for: request)

        if let http = response as? HTTPURLResponse, http.statusCode == 403 {
            let fallback = [GoogleCalendarListEntry(id: "primary", title: "Primary", color: .accentColor)]
            calendarCache[accountID] = (Date(), fallback)
            return fallback
        }

        try validate(response: response, data: data)

        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let items = json["items"] as? [[String: Any]] else {
            let fallback = [GoogleCalendarListEntry(id: "primary", title: "Primary", color: .accentColor)]
            calendarCache[accountID] = (Date(), fallback)
            return fallback
        }

        let calendars: [GoogleCalendarListEntry] = items.compactMap { item in
            guard let id = item["id"] as? String else { return nil }
            if let hidden = item["hidden"] as? Bool, hidden { return nil }
            if let selected = item["selected"] as? Bool, !selected { return nil }
            let title = (item["summary"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? id
            let color = Color(googleHex: item["backgroundColor"] as? String) ?? .accentColor
            return GoogleCalendarListEntry(id: id, title: title, color: color)
        }

        let resolved = calendars.isEmpty
            ? [GoogleCalendarListEntry(id: "primary", title: "Primary", color: .accentColor)]
            : calendars
        calendarCache[accountID] = (Date(), resolved)
        return resolved
    }

    // MARK: - Auth helpers

    private func importSDKUserIfNeeded(_ user: GIDGoogleUser?) {
        guard let user else { return }
        try? persistGIDUser(user, allowDuplicateRefresh: true)
    }

    private func persistGIDUser(_ user: GIDGoogleUser, allowDuplicateRefresh: Bool) throws {
        guard let userID = user.userID,
              let email = user.profile?.email else {
            throw GoogleCalendarError.invalidResponse
        }

        let refresh = user.refreshToken.tokenString
        guard !refresh.isEmpty else {
            throw GoogleCalendarError.api("Google did not return a refresh token. Sign out and try again.")
        }

        let alreadyLinked = runtimes.values.contains {
            $0.account.id == userID || $0.account.email.lowercased() == email.lowercased()
        }
        if alreadyLinked, !allowDuplicateRefresh {
            throw GoogleCalendarError.accountAlreadyLinked(email)
        }

        let photo = user.profile?.imageURL(withDimension: 128)
        GoogleAccountStore.saveAccount(
            id: userID,
            email: email,
            profileImageURL: photo,
            refreshToken: refresh
        )

        let account = GoogleAccount(id: userID, email: email, profileImageURL: photo)
        let runtime = GoogleAccountRuntime(
            account: account,
            refreshToken: refresh,
            accessToken: user.accessToken.tokenString,
            accessTokenExpiry: user.accessToken.expirationDate
        )

        // Replace any prior runtime with same email under a different id.
        if let stale = runtimes.first(where: {
            $0.value.account.email.lowercased() == email.lowercased() && $0.key != userID
        }) {
            runtimes.removeValue(forKey: stale.key)
            calendarCache.removeValue(forKey: stale.key)
        }
        runtimes[userID] = runtime
        publishFromRuntimes()
    }

    private func applyRuntimes(_ list: [GoogleAccountRuntime]) {
        runtimes = Dictionary(uniqueKeysWithValues: list.map { ($0.account.id, $0) })
        publishFromRuntimes()
    }

    private func publishFromRuntimes() {
        let sorted = runtimes.values.map(\.account).sorted {
            $0.email.localizedCaseInsensitiveCompare($1.email) == .orderedAscending
        }
        publishAccounts(sorted)
    }

    private func publishAccounts(_ list: [GoogleAccount]) {
        accounts = list
        isSignedIn = !list.isEmpty
        userEmail = list.first?.email
        profileImageURL = list.first?.profileImageURL
    }

    private func validAccessToken(for runtime: GoogleAccountRuntime) async throws -> String {
        if let token = runtime.accessToken,
           let expiry = runtime.accessTokenExpiry,
           expiry > Date() {
            return token
        }

        let refreshed = try await GoogleAccountStore.refreshAccessToken(
            refreshToken: runtime.refreshToken,
            clientID: GoogleAuthConfig.clientID
        )
        runtime.accessToken = refreshed.accessToken
        runtime.accessTokenExpiry = refreshed.expiresAt
        if let newRefresh = refreshed.refreshToken, !newRefresh.isEmpty {
            runtime.refreshToken = newRefresh
            GoogleAccountStore.saveAccount(
                id: runtime.account.id,
                email: runtime.account.email,
                profileImageURL: runtime.account.profileImageURL,
                refreshToken: newRefresh
            )
        }
        return refreshed.accessToken
    }

    private static func topViewController(
        base: UIViewController? = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .flatMap(\.windows)
            .first(where: \.isKeyWindow)?
            .rootViewController
    ) -> UIViewController? {
        if let nav = base as? UINavigationController {
            return topViewController(base: nav.visibleViewController)
        }
        if let tab = base as? UITabBarController {
            return topViewController(base: tab.selectedViewController)
        }
        if let presented = base?.presentedViewController {
            return topViewController(base: presented)
        }
        return base
    }

    private static func dedupeGoogleEvents(_ events: [CalendarEvent]) -> [CalendarEvent] {
        var byUID: [String: CalendarEvent] = [:]
        var withoutUID: [CalendarEvent] = []

        for event in events {
            guard let uid = event.externalIdentifier?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !uid.isEmpty else {
                withoutUID.append(event)
                continue
            }
            let key = uid.lowercased()
            if let existing = byUID[key] {
                byUID[key] = CalendarEvent.preferredGoogleCopy(existing, event)
            } else {
                byUID[key] = event
            }
        }
        return Array(byUID.values) + withoutUID
    }

    // MARK: - RSVP lookup / patch

    private func findEvent(
        googleCalendarId: String?,
        googleEventId: String?,
        iCalUID: String?,
        startDate: Date?,
        title: String?,
        accessToken: String,
        accountID: String
    ) async throws -> GoogleCalendarEventSnapshot {
        if let googleCalendarId, let googleEventId,
           let found = try await fetchEventByID(
            calendarId: googleCalendarId,
            eventId: googleEventId,
            accessToken: accessToken
           ) {
            return found
        }

        let calendarIDs = try await searchableCalendarIDs(accountID: accountID, accessToken: accessToken)
        let uidCandidates = Self.iCalUIDCandidates(from: iCalUID)

        for uid in uidCandidates {
            for calendarId in calendarIDs {
                if let found = try await fetchEvent(
                    iCalUID: uid,
                    calendarId: calendarId,
                    matchingStart: startDate,
                    accessToken: accessToken
                ) {
                    return found
                }
            }
        }

        for candidate in uidCandidates {
            let bareID = Self.stripGoogleMailSuffix(candidate)
            for calendarId in calendarIDs {
                if let found = try await fetchEventByID(
                    calendarId: calendarId,
                    eventId: bareID,
                    accessToken: accessToken
                ) {
                    return found
                }
            }
        }

        if let startDate,
           let found = try await findEventNear(
            startDate: startDate,
            title: title,
            iCalUIDCandidates: uidCandidates,
            calendarIDs: calendarIDs,
            accessToken: accessToken
           ) {
            return found
        }

        throw GoogleCalendarError.eventNotFound
    }

    private func searchableCalendarIDs(accountID: String, accessToken: String) async throws -> [String] {
        var ids = ["primary"]
        let listed = try await calendarList(for: accountID, accessToken: accessToken).map(\.id)
        for id in listed where !ids.contains(id) {
            ids.append(id)
        }
        return ids
    }

    private func fetchEventByID(
        calendarId: String,
        eventId: String,
        accessToken: String
    ) async throws -> GoogleCalendarEventSnapshot? {
        let encodedCalendar = Self.encodePathComponent(calendarId)
        let encodedEvent = Self.encodePathComponent(eventId)
        let url = URL(
            string: "https://www.googleapis.com/calendar/v3/calendars/\(encodedCalendar)/events/\(encodedEvent)"
        )!
        var request = URLRequest(url: url)
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")

        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, http.statusCode == 404 {
            return nil
        }
        try validate(response: response, data: data)

        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let resolvedID = json["id"] as? String else {
            return nil
        }
        if let status = json["status"] as? String, status == "cancelled" {
            return nil
        }

        let attendees = json["attendees"] as? [[String: Any]] ?? []
        return GoogleCalendarEventSnapshot(
            eventId: resolvedID,
            calendarId: calendarId,
            attendees: attendees
        )
    }

    private func fetchEvent(
        iCalUID: String,
        calendarId: String,
        matchingStart: Date?,
        accessToken: String
    ) async throws -> GoogleCalendarEventSnapshot? {
        var components = URLComponents(
            string: "https://www.googleapis.com/calendar/v3/calendars/\(Self.encodePathComponent(calendarId))/events"
        )!
        components.queryItems = [
            URLQueryItem(name: "iCalUID", value: iCalUID),
            URLQueryItem(name: "maxResults", value: "50"),
            URLQueryItem(name: "singleEvents", value: "true"),
            URLQueryItem(name: "showDeleted", value: "false")
        ]

        var request = URLRequest(url: components.url!)
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")

        let (data, response) = try await URLSession.shared.data(for: request)
        try validate(response: response, data: data)

        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let items = json["items"] as? [[String: Any]],
              !items.isEmpty else {
            return nil
        }

        let chosen: [String: Any]
        if let matchingStart,
           let match = items.first(where: { Self.eventStart($0).map { abs($0.timeIntervalSince(matchingStart)) < 120 } == true }) {
            chosen = match
        } else if let first = items.first {
            chosen = first
        } else {
            return nil
        }

        guard let eventId = chosen["id"] as? String else { return nil }
        let attendees = chosen["attendees"] as? [[String: Any]] ?? []
        return GoogleCalendarEventSnapshot(eventId: eventId, calendarId: calendarId, attendees: attendees)
    }

    private func findEventNear(
        startDate: Date,
        title: String?,
        iCalUIDCandidates: [String],
        calendarIDs: [String],
        accessToken: String
    ) async throws -> GoogleCalendarEventSnapshot? {
        let windowStart = startDate.addingTimeInterval(-5 * 60)
        let windowEnd = startDate.addingTimeInterval(24 * 60 * 60)
        let normalizedCandidates = Set(iCalUIDCandidates.map { Self.stripGoogleMailSuffix($0).lowercased() })
        let normalizedTitle = title?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        for calendarId in calendarIDs {
            let encoded = Self.encodePathComponent(calendarId)
            var components = URLComponents(
                string: "https://www.googleapis.com/calendar/v3/calendars/\(encoded)/events"
            )!
            components.queryItems = [
                URLQueryItem(name: "timeMin", value: iso8601(windowStart)),
                URLQueryItem(name: "timeMax", value: iso8601(windowEnd)),
                URLQueryItem(name: "singleEvents", value: "true"),
                URLQueryItem(name: "orderBy", value: "startTime"),
                URLQueryItem(name: "maxResults", value: "50"),
                URLQueryItem(name: "showDeleted", value: "false")
            ]

            var request = URLRequest(url: components.url!)
            request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
            let (data, response) = try await URLSession.shared.data(for: request)
            try validate(response: response, data: data)

            guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let items = json["items"] as? [[String: Any]] else {
                continue
            }

            if let uidMatch = items.first(where: { item in
                guard let uid = item["iCalUID"] as? String else { return false }
                return normalizedCandidates.contains(Self.stripGoogleMailSuffix(uid).lowercased())
            }), let eventId = uidMatch["id"] as? String {
                let attendees = uidMatch["attendees"] as? [[String: Any]] ?? []
                return GoogleCalendarEventSnapshot(
                    eventId: eventId,
                    calendarId: calendarId,
                    attendees: attendees
                )
            }

            guard let normalizedTitle, !normalizedTitle.isEmpty else { continue }
            let timeTitleMatches = items.filter { item in
                guard let eventStart = Self.eventStart(item),
                      abs(eventStart.timeIntervalSince(startDate)) < 60 else {
                    return false
                }
                let summary = ((item["summary"] as? String) ?? "(No title)")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                    .lowercased()
                return summary == normalizedTitle
            }
            guard timeTitleMatches.count == 1,
                  let match = timeTitleMatches.first,
                  let eventId = match["id"] as? String else {
                continue
            }
            let attendees = match["attendees"] as? [[String: Any]] ?? []
            return GoogleCalendarEventSnapshot(
                eventId: eventId,
                calendarId: calendarId,
                attendees: attendees
            )
        }

        return nil
    }

    private func patchAttendees(
        calendarId: String,
        eventId: String,
        attendees: [[String: Any]],
        accessToken: String
    ) async throws {
        let encodedCalendar = Self.encodePathComponent(calendarId)
        let encodedEvent = Self.encodePathComponent(eventId)
        var components = URLComponents(
            string: "https://www.googleapis.com/calendar/v3/calendars/\(encodedCalendar)/events/\(encodedEvent)"
        )!
        components.queryItems = [URLQueryItem(name: "sendUpdates", value: "all")]

        var request = URLRequest(url: components.url!)
        request.httpMethod = "PATCH"
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["attendees": attendees])

        let (data, response) = try await URLSession.shared.data(for: request)
        try validate(response: response, data: data)
    }

    private static func encodePathComponent(_ value: String) -> String {
        var allowed = CharacterSet.urlPathAllowed
        allowed.remove(charactersIn: "@/+")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }

    private static func iCalUIDCandidates(from iCalUID: String?) -> [String] {
        guard let raw = iCalUID?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return []
        }
        var candidates = [raw]
        let bare = stripGoogleMailSuffix(raw)
        if bare != raw {
            candidates.append(bare)
        } else if !raw.contains("@") {
            candidates.append("\(raw)@google.com")
        }
        return candidates
    }

    private static func stripGoogleMailSuffix(_ value: String) -> String {
        let lower = value.lowercased()
        if lower.hasSuffix("@google.com") {
            return String(value.dropLast("@google.com".count))
        }
        return value
    }

    private static func eventStart(_ json: [String: Any]) -> Date? {
        guard let start = json["start"] as? [String: Any] else { return nil }
        if let dateTime = start["dateTime"] as? String {
            return googleAPIDateFormatter.date(from: dateTime)
                ?? googleAPIDateTimeFractionalFormatter.date(from: dateTime)
        }
        if let dateOnly = start["date"] as? String {
            return Self.parseGoogleCivilDate(dateOnly)
        }
        return nil
    }

    private static func parseGoogleCivilDate(_ dateOnly: String) -> Date? {
        let parts = dateOnly.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        let calendar = Calendar.current
        var components = DateComponents()
        components.year = parts[0]
        components.month = parts[1]
        components.day = parts[2]
        guard let date = calendar.date(from: components) else { return nil }
        return calendar.startOfDay(for: date)
    }

    private func validate(response: URLResponse, data: Data) throws {
        guard let http = response as? HTTPURLResponse else {
            throw GoogleCalendarError.invalidResponse
        }
        guard (200...299).contains(http.statusCode) else {
            if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let error = json["error"] as? [String: Any],
               let message = error["message"] as? String {
                throw GoogleCalendarError.api(message)
            }
            throw GoogleCalendarError.api("Google Calendar request failed (\(http.statusCode)).")
        }
    }

    private func iso8601(_ date: Date) -> String {
        googleAPIDateFormatter.string(from: date)
    }
}

private let googleAPIDateFormatter: ISO8601DateFormatter = {
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime]
    return formatter
}()

private let googleAPIDateTimeFractionalFormatter: ISO8601DateFormatter = {
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    return formatter
}()

private extension Color {
    init?(googleHex: String?) {
        guard var hex = googleHex?.trimmingCharacters(in: .whitespacesAndNewlines), !hex.isEmpty else {
            return nil
        }
        if hex.hasPrefix("#") { hex.removeFirst() }
        guard hex.count == 6, let value = UInt64(hex, radix: 16) else { return nil }
        let r = Double((value >> 16) & 0xFF) / 255
        let g = Double((value >> 8) & 0xFF) / 255
        let b = Double(value & 0xFF) / 255
        self = Color(.sRGB, red: r, green: g, blue: b, opacity: 1)
    }
}
