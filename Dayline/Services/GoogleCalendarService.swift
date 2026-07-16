import Foundation
import GoogleSignIn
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
        case .api(let message):
            return message
        }
    }
}

@MainActor
final class GoogleCalendarService: ObservableObject {
    @Published private(set) var isSignedIn = false
    @Published private(set) var userEmail: String?
    @Published var lastErrorMessage: String?

    init() {
        restorePreviousSignIn()
    }

    func restorePreviousSignIn() {
        guard GoogleAuthConfig.isConfigured else {
            isSignedIn = false
            userEmail = nil
            return
        }

        GIDSignIn.sharedInstance.configuration = GIDConfiguration(clientID: GoogleAuthConfig.clientID)
        GIDSignIn.sharedInstance.restorePreviousSignIn { [weak self] user, _ in
            Task { @MainActor in
                self?.apply(user: user)
            }
        }
    }

    func signIn() async throws {
        guard GoogleAuthConfig.isConfigured else { throw GoogleCalendarError.notConfigured }
        guard let root = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .flatMap(\.windows)
            .first(where: \.isKeyWindow)?
            .rootViewController else {
            throw GoogleCalendarError.missingRootViewController
        }

        GIDSignIn.sharedInstance.configuration = GIDConfiguration(clientID: GoogleAuthConfig.clientID)
        let result = try await GIDSignIn.sharedInstance.signIn(
            withPresenting: root,
            hint: nil,
            additionalScopes: [GoogleAuthConfig.calendarEventsScope]
        )
        apply(user: result.user)
    }

    func signOut() {
        GIDSignIn.sharedInstance.signOut()
        apply(user: nil)
    }

    func ensureSignedIn() async throws {
        if isSignedIn {
            try await addCalendarScopeIfNeeded()
            return
        }
        try await signIn()
    }

    func setRSVP(
        iCalUID: String?,
        status: RSVPStatus
    ) async throws -> RSVPStatus {
        try await ensureSignedIn()
        let token = try await validAccessToken()
        let snapshot = try await findEvent(iCalUID: iCalUID, accessToken: token)

        guard let myEmail = userEmail?.lowercased() else {
            throw GoogleCalendarError.notSignedIn
        }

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
    }

    private var hasCalendarScope: Bool {
        GIDSignIn.sharedInstance.currentUser?
            .grantedScopes?
            .contains(where: { $0 == GoogleAuthConfig.calendarEventsScope }) == true
    }

    private func addCalendarScopeIfNeeded() async throws {
        guard let user = GIDSignIn.sharedInstance.currentUser else {
            try await signIn()
            return
        }
        guard !hasCalendarScope else { return }
        guard let root = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .flatMap(\.windows)
            .first(where: \.isKeyWindow)?
            .rootViewController else {
            throw GoogleCalendarError.missingRootViewController
        }
        _ = try await user.addScopes([GoogleAuthConfig.calendarEventsScope], presenting: root)
        apply(user: GIDSignIn.sharedInstance.currentUser)
    }

    private func apply(user: GIDGoogleUser?) {
        isSignedIn = user != nil
        userEmail = user?.profile?.email
    }

    private func validAccessToken() async throws -> String {
        guard let user = GIDSignIn.sharedInstance.currentUser else {
            throw GoogleCalendarError.notSignedIn
        }
        try await user.refreshTokensIfNeeded()
        return user.accessToken.tokenString
    }

    private func findEvent(iCalUID: String?, accessToken: String) async throws -> GoogleCalendarEventSnapshot {
        guard let iCalUID, !iCalUID.isEmpty else {
            throw GoogleCalendarError.eventNotFound
        }

        // Prefer primary, then fall back to scanning the user's calendar list.
        if let found = try await fetchEvent(iCalUID: iCalUID, calendarId: "primary", accessToken: accessToken) {
            return found
        }

        let calendarIDs = try await listCalendarIDs(accessToken: accessToken)
        for calendarId in calendarIDs where calendarId != "primary" {
            if let found = try await fetchEvent(iCalUID: iCalUID, calendarId: calendarId, accessToken: accessToken) {
                return found
            }
        }

        throw GoogleCalendarError.eventNotFound
    }

    private func fetchEvent(
        iCalUID: String,
        calendarId: String,
        accessToken: String
    ) async throws -> GoogleCalendarEventSnapshot? {
        var components = URLComponents(string: "https://www.googleapis.com/calendar/v3/calendars/\(calendarId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? calendarId)/events")!
        components.queryItems = [
            URLQueryItem(name: "iCalUID", value: iCalUID),
            URLQueryItem(name: "maxResults", value: "1"),
            URLQueryItem(name: "singleEvents", value: "true")
        ]

        var request = URLRequest(url: components.url!)
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")

        let (data, response) = try await URLSession.shared.data(for: request)
        try validate(response: response, data: data)

        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let items = json["items"] as? [[String: Any]],
              let first = items.first,
              let eventId = first["id"] as? String else {
            return nil
        }

        let attendees = first["attendees"] as? [[String: Any]] ?? []
        return GoogleCalendarEventSnapshot(eventId: eventId, calendarId: calendarId, attendees: attendees)
    }

    private func listCalendarIDs(accessToken: String) async throws -> [String] {
        var request = URLRequest(url: URL(string: "https://www.googleapis.com/calendar/v3/users/me/calendarList?maxResults=50")!)
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        let (data, response) = try await URLSession.shared.data(for: request)
        try validate(response: response, data: data)
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let items = json["items"] as? [[String: Any]] else {
            return ["primary"]
        }
        return items.compactMap { $0["id"] as? String }
    }

    private func patchAttendees(
        calendarId: String,
        eventId: String,
        attendees: [[String: Any]],
        accessToken: String
    ) async throws {
        let encodedCalendar = calendarId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? calendarId
        let encodedEvent = eventId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? eventId
        var components = URLComponents(string: "https://www.googleapis.com/calendar/v3/calendars/\(encodedCalendar)/events/\(encodedEvent)")!
        components.queryItems = [URLQueryItem(name: "sendUpdates", value: "all")]

        var request = URLRequest(url: components.url!)
        request.httpMethod = "PATCH"
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["attendees": attendees])

        let (data, response) = try await URLSession.shared.data(for: request)
        try validate(response: response, data: data)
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
}
