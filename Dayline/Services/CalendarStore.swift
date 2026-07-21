import Combine
import EventKit
import Foundation
import SwiftUI
import WidgetKit

struct WritableCalendarOption: Identifiable, Hashable {
    let id: String
    let title: String
    let color: Color
    let sourceName: String
}

@MainActor
final class CalendarStore: ObservableObject {
    @Published private(set) var authorizationStatus: EKAuthorizationStatus
    @Published private(set) var eventsByDay: [Date: [CalendarEvent]] = [:]
    @Published private(set) var selectedDay: Date
    @Published private(set) var isLoading = false
    @Published private(set) var lastErrorMessage: String?
    @Published private(set) var writableCalendars: [WritableCalendarOption] = []
    @Published private(set) var isGoogleOverlayActive = false

    private let eventStore = EKEventStore()
    private nonisolated(unsafe) var changeObserver: NSObjectProtocol?
    /// Latest Google API payload; re-applied after every EventKit reload.
    private var latestGoogleEvents: [CalendarEvent] = []

    init(selectedDay: Date = Date()) {
        self.selectedDay = Calendar.current.startOfDay(for: selectedDay)
        self.authorizationStatus = Self.currentAuthorizationStatus()
        observeStoreChanges()

        if hasCalendarAccess {
            refreshWritableCalendars()
            Task { await ensureEvents(around: self.selectedDay) }
        } else {
            reloadWidgets()
        }
    }

    nonisolated deinit {
        if let changeObserver {
            NotificationCenter.default.removeObserver(changeObserver)
        }
    }

    var hasCalendarAccess: Bool {
        switch authorizationStatus {
        case .fullAccess, .authorized:
            return true
        default:
            return false
        }
    }

    func events(for day: Date) -> [CalendarEvent] {
        let key = Calendar.current.startOfDay(for: day)
        return eventsByDay[key] ?? []
    }

    func allDayEvents(for day: Date) -> [CalendarEvent] {
        events(for: day).filter { $0.occurs(on: day) && $0.appearsInAllDaySection(on: day) }
    }

    func timedEvents(for day: Date) -> [CalendarEvent] {
        events(for: day).filter { $0.occurs(on: day) && !$0.appearsInAllDaySection(on: day) }
    }

    func requestAccess() async {
        lastErrorMessage = nil
        do {
            let granted: Bool
            if #available(iOS 17.0, *) {
                granted = try await eventStore.requestFullAccessToEvents()
            } else {
                granted = try await eventStore.requestAccess(to: .event)
            }
            authorizationStatus = Self.currentAuthorizationStatus()
            if granted {
                refreshWritableCalendars()
                await ensureEvents(around: selectedDay)
            } else {
                lastErrorMessage = "Calendar access was denied. Enable it in Settings to see your Google Calendar events."
                reloadWidgets()
            }
        } catch {
            authorizationStatus = Self.currentAuthorizationStatus()
            lastErrorMessage = error.localizedDescription
        }
    }

    /// Months whose full grids should stay cached (calendar month view).
    private var retainedMonthStarts: Set<Date> = []

    func selectDay(_ date: Date) {
        let start = Calendar.current.startOfDay(for: date)
        guard start != selectedDay else { return }
        // Warm selection + neighbors synchronously so month taps / pager jumps feel instant.
        if hasCalendarAccess {
            warmDaysAround(start, radius: 1)
        }
        selectedDay = start
        // Background: expand the warm window + prune. Never reload whole month grids here —
        // that made tapping days in the month view hitch hard.
        Task { await warmSelectionWindow(around: start) }
    }

    func shiftDay(by value: Int) {
        guard let next = Calendar.current.date(byAdding: .day, value: value, to: selectedDay) else { return }
        selectDay(next)
    }

    func goToToday() {
        selectDay(Date())
    }

    /// Keep a small window of month grids cached and load their events (for month overview indicators).
    func retainMonth(_ month: Date) {
        let calendar = Calendar.current
        let start = Self.startOfMonth(for: month)
        retainedMonthStarts = Set((-1...1).compactMap {
            calendar.date(byAdding: .month, value: $0, to: start).map(Self.startOfMonth(for:))
        })
        Task { await ensureMonthEvents(start) }
    }

    func releaseRetainedMonths() {
        retainedMonthStarts.removeAll()
        Task { await warmSelectionWindow(around: selectedDay) }
    }

    /// Full refresh used on launch / foreground / EventKit change — not on every day tap.
    func ensureEvents(around day: Date) async {
        guard hasCalendarAccess else {
            eventsByDay = [:]
            return
        }

        isLoading = true
        lastErrorMessage = nil
        defer { isLoading = false }

        let center = Calendar.current.startOfDay(for: day)
        warmDaysAround(center, radius: 2)

        for month in retainedMonthStarts {
            fillMonthGridGaps(month)
        }

        prune(to: keepSet(around: center))
        refreshWritableCalendars()
        reloadWidgets()
    }

    func ensureMonthEvents(_ month: Date) async {
        guard hasCalendarAccess else { return }

        let start = Self.startOfMonth(for: month)
        retainedMonthStarts.insert(start)
        // Only fetch days we don't already have — month swipes must stay light.
        for retained in retainedMonthStarts {
            fillMonthGridGaps(retained)
        }
        prune(to: keepSet(around: selectedDay))
    }

    func reloadVisibleDays() async {
        await ensureEvents(around: selectedDay)
    }

    /// Lightweight follow-up after selectDay — no isLoading, widgets, or month re-fetch.
    private func warmSelectionWindow(around day: Date) async {
        guard hasCalendarAccess else { return }
        let center = Calendar.current.startOfDay(for: day)
        warmDaysAround(center, radius: 2)
        prune(to: keepSet(around: center))
    }

    private func warmDaysAround(_ day: Date, radius: Int) {
        let calendar = Calendar.current
        let center = calendar.startOfDay(for: day)
        for offset in -radius...radius {
            guard let target = calendar.date(byAdding: .day, value: offset, to: center) else { continue }
            loadDayNow(target)
        }
    }

    /// Populate missing month-grid days only (skip EventKit work for already-cached days).
    private func fillMonthGridGaps(_ month: Date) {
        let calendar = Calendar.current
        for day in Self.daysInMonthGrid(for: month) {
            let key = calendar.startOfDay(for: day)
            if eventsByDay[key] == nil {
                loadDayNow(key)
            }
        }
    }

    /// Time window the Google live sync should cover (±2 days around selection).
    var googleSyncWindow: (start: Date, end: Date) {
        let calendar = Calendar.current
        let center = calendar.startOfDay(for: selectedDay)
        let start = calendar.date(byAdding: .day, value: -2, to: center) ?? center
        let end = calendar.date(byAdding: .day, value: 3, to: center) ?? center.addingTimeInterval(3 * 24 * 3600)
        return (start, end)
    }

    /// Merge fresher Google Calendar API events onto the EventKit cache.
    func applyGoogleEvents(_ remote: [CalendarEvent]) {
        // Skip no-op publishes — live sync often returns identical payloads.
        if remote == latestGoogleEvents, isGoogleOverlayActive { return }

        latestGoogleEvents = remote
        isGoogleOverlayActive = true

        // Re-merge only the visible day window. Retained month grids stay on EventKit
        // until the user opens those days — rewriting ~130 cells per poll made month
        // taps and day swipes hitch.
        warmDaysAround(selectedDay, radius: 2)
    }

    func clearGoogleOverlay() {
        latestGoogleEvents = []
        isGoogleOverlayActive = false
        Task { await reloadVisibleDays() }
    }

    private static func mergeDay(local: [CalendarEvent], google: [CalendarEvent], day: Date) -> [CalendarEvent] {
        let dayStart = Calendar.current.startOfDay(for: day)
        let googleForDay = google.filter { $0.occurs(on: dayStart) }

        var usedGoogleIDs = Set<String>()
        var merged: [CalendarEvent] = local.map { localEvent in
            guard let match = bestGoogleMatch(for: localEvent, in: googleForDay) else {
                return localEvent
            }
            usedGoogleIDs.insert(match.id)
            return CalendarEvent.merging(local: localEvent, google: match)
        }

        for remote in googleForDay {
            if usedGoogleIDs.contains(remote.id) { continue }
            if merged.contains(where: { eventsLikelySame($0, remote) }) { continue }
            merged.append(remote)
            usedGoogleIDs.insert(remote.id)
        }

        return merged.sorted { lhs, rhs in
            if lhs.isAllDay != rhs.isAllDay {
                return lhs.isAllDay && !rhs.isAllDay
            }
            return lhs.startDate < rhs.startDate
        }
    }

    private func keepSet(around day: Date) -> Set<Date> {
        let calendar = Calendar.current
        var keep = Set((-2...2).compactMap {
            calendar.date(byAdding: .day, value: $0, to: day).map { calendar.startOfDay(for: $0) }
        })
        for month in retainedMonthStarts {
            for gridDay in Self.daysInMonthGrid(for: month) {
                keep.insert(calendar.startOfDay(for: gridDay))
            }
        }
        return keep
    }

    private func prune(to keep: Set<Date>) {
        eventsByDay = eventsByDay.filter { keep.contains($0.key) }
    }

    static func startOfMonth(for date: Date) -> Date {
        let calendar = Calendar.current
        let components = calendar.dateComponents([.year, .month], from: date)
        return calendar.date(from: components).map { calendar.startOfDay(for: $0) } ?? calendar.startOfDay(for: date)
    }

    /// 42 days covering a month grid (leading/trailing adjacent days included).
    static func daysInMonthGrid(for month: Date) -> [Date] {
        let calendar = Calendar.current
        let monthStart = startOfMonth(for: month)
        let weekday = calendar.component(.weekday, from: monthStart)
        let leading = (weekday - calendar.firstWeekday + 7) % 7
        guard let gridStart = calendar.date(byAdding: .day, value: -leading, to: monthStart) else {
            return []
        }
        return (0..<42).compactMap { calendar.date(byAdding: .day, value: $0, to: gridStart) }
    }

    @discardableResult
    func createEvent(
        title: String,
        startDate: Date,
        endDate: Date,
        isAllDay: Bool = false,
        calendarIdentifier: String?,
        location: String?,
        notes: String?,
        daylineColor: DaylineEventColor? = nil,
        alerts: [EventAlert]? = nil
    ) throws -> CalendarEvent {
        guard hasCalendarAccess else {
            throw NSError(domain: "Dayline", code: 1, userInfo: [NSLocalizedDescriptionKey: "Calendar access is required."])
        }

        let ekEvent = EKEvent(eventStore: eventStore)
        ekEvent.title = title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "New Event"
            : title.trimmingCharacters(in: .whitespacesAndNewlines)
        ekEvent.isAllDay = isAllDay
        if isAllDay {
            let calendar = Calendar.current
            let start = calendar.startOfDay(for: startDate)
            let inclusiveEnd = max(calendar.startOfDay(for: endDate), start)
            // EventKit all-day end dates are exclusive (midnight of the day after).
            ekEvent.startDate = start
            ekEvent.endDate = calendar.date(byAdding: .day, value: 1, to: inclusiveEnd)
                ?? inclusiveEnd.addingTimeInterval(24 * 60 * 60)
        } else {
            ekEvent.startDate = startDate
            ekEvent.endDate = max(endDate, startDate.addingTimeInterval(15 * 60))
        }
        ekEvent.location = location
        ekEvent.notes = notes
        ekEvent.alarms = (alerts ?? EventAlert.defaults(isAllDay: isAllDay)).map { $0.makeEKAlarm() }

        if let calendarIdentifier,
           let calendar = eventStore.calendar(withIdentifier: calendarIdentifier),
           calendar.allowsContentModifications {
            ekEvent.calendar = calendar
        } else {
            ekEvent.calendar = preferredWritableCalendar()
        }

        try eventStore.save(ekEvent, span: .thisEvent, commit: true)
        let created = CalendarEvent(ekEvent: ekEvent, daylineColor: daylineColor)
        if let daylineColor {
            LocalEventColorStore.shared.setColor(
                daylineColor,
                eventIdentifier: created.eventIdentifier,
                externalIdentifier: created.externalIdentifier
            )
        }
        reloadWidgets()
        Task { await reloadVisibleDays() }
        return created
    }

    func canUpdateEvent(_ event: CalendarEvent) -> Bool {
        guard hasCalendarAccess,
              let ekEvent = eventStore.event(withIdentifier: event.eventIdentifier) else {
            return false
        }
        return ekEvent.calendar.allowsContentModifications
    }

    @discardableResult
    func updateEvent(
        eventIdentifier: String,
        title: String,
        startDate: Date,
        endDate: Date,
        isAllDay: Bool,
        calendarIdentifier: String?,
        location: String?,
        notes: String?,
        daylineColor: DaylineEventColor?,
        alerts: [EventAlert]
    ) throws -> CalendarEvent {
        guard hasCalendarAccess else {
            throw NSError(domain: "Dayline", code: 1, userInfo: [NSLocalizedDescriptionKey: "Calendar access is required."])
        }
        guard let ekEvent = eventStore.event(withIdentifier: eventIdentifier) else {
            throw NSError(domain: "Dayline", code: 2, userInfo: [NSLocalizedDescriptionKey: "Couldn't find this event to update."])
        }
        guard ekEvent.calendar.allowsContentModifications else {
            throw NSError(domain: "Dayline", code: 3, userInfo: [NSLocalizedDescriptionKey: "This calendar doesn't allow editing."])
        }

        ekEvent.title = title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "New Event"
            : title.trimmingCharacters(in: .whitespacesAndNewlines)
        ekEvent.isAllDay = isAllDay
        if isAllDay {
            let calendar = Calendar.current
            let start = calendar.startOfDay(for: startDate)
            let inclusiveEnd = max(calendar.startOfDay(for: endDate), start)
            ekEvent.startDate = start
            ekEvent.endDate = calendar.date(byAdding: .day, value: 1, to: inclusiveEnd)
                ?? inclusiveEnd.addingTimeInterval(24 * 60 * 60)
        } else {
            ekEvent.startDate = startDate
            ekEvent.endDate = max(endDate, startDate.addingTimeInterval(15 * 60))
        }
        ekEvent.location = location
        ekEvent.notes = notes
        ekEvent.alarms = alerts.map { $0.makeEKAlarm() }

        if let calendarIdentifier,
           let calendar = eventStore.calendar(withIdentifier: calendarIdentifier),
           calendar.allowsContentModifications {
            ekEvent.calendar = calendar
        }

        try eventStore.save(ekEvent, span: .thisEvent, commit: true)
        let updated = CalendarEvent(ekEvent: ekEvent, daylineColor: daylineColor)
        LocalEventColorStore.shared.setColor(
            daylineColor,
            eventIdentifier: updated.eventIdentifier,
            externalIdentifier: updated.externalIdentifier
        )
        reloadWidgets()
        Task { await reloadVisibleDays() }
        return updated
    }

    func updateDaylineColor(for event: CalendarEvent, color: DaylineEventColor?) {
        LocalEventColorStore.shared.setColor(color, for: event)
        for (day, events) in eventsByDay {
            guard let index = events.firstIndex(where: { $0.eventIdentifier == event.eventIdentifier }) else { continue }
            var copy = events
            copy[index] = events[index].withDaylineColor(color)
            eventsByDay[day] = copy
        }
    }

    func updateLocalRSVP(eventIdentifier: String, status: RSVPStatus) {
        var updatedEvents: [CalendarEvent] = []
        for (day, events) in eventsByDay {
            guard let index = events.firstIndex(where: { $0.eventIdentifier == eventIdentifier }) else { continue }
            var copy = events
            let updated = Self.event(copy[index], withRSVP: status)
            copy[index] = updated
            eventsByDay[day] = copy
            updatedEvents.append(updated)
        }

        // Keep the Google overlay in sync so the next EventKit reload doesn’t clobber the RSVP.
        guard !updatedEvents.isEmpty, !latestGoogleEvents.isEmpty else { return }
        latestGoogleEvents = latestGoogleEvents.map { remote in
            updatedEvents.contains(where: { Self.eventsLikelySame($0, remote) })
                ? Self.event(remote, withRSVP: status)
                : remote
        }
    }

    private func preferredWritableCalendar() -> EKCalendar {
        let writable = eventStore.calendars(for: .event).filter(\.allowsContentModifications)
        if let google = writable.first(where: { $0.source.sourceType == .calDAV && $0.source.title.localizedCaseInsensitiveContains("google") }) {
            return google
        }
        if let gmail = writable.first(where: { $0.source.title.localizedCaseInsensitiveContains("gmail") || $0.title.localizedCaseInsensitiveContains("gmail") }) {
            return gmail
        }
        return eventStore.defaultCalendarForNewEvents ?? writable.first ?? EKCalendar(for: .event, eventStore: eventStore)
    }

    private func refreshWritableCalendars() {
        guard hasCalendarAccess else {
            writableCalendars = []
            return
        }

        writableCalendars = eventStore.calendars(for: .event)
            .filter(\.allowsContentModifications)
            .map {
                WritableCalendarOption(
                    id: $0.calendarIdentifier,
                    title: $0.title,
                    color: Color(cgColor: $0.cgColor),
                    sourceName: $0.source.title
                )
            }
            .sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
    }

    private func loadDay(_ day: Date) async {
        loadDayNow(day)
    }

    /// Synchronous EventKit fetch so UI can warm a day before swapping pages.
    private func loadDayNow(_ day: Date) {
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: day)
        guard let end = calendar.date(byAdding: .day, value: 1, to: start) else { return }

        // EventKit omits declined invitations unless Calendar → Show Declined Events is on.
        // Keep any declined copies we already showed so they stay visible with muted styling.
        let previouslyDeclined = (eventsByDay[start] ?? []).filter {
            $0.participationStyle == .declined
        }

        let predicate = eventStore.predicateForEvents(withStart: start, end: end, calendars: nil)
        // EventKit includes all-day events on their exclusive end day — drop those.
        let ekEvents = eventStore.events(matching: predicate)
            .map { ekEvent -> CalendarEvent in
                let base = CalendarEvent(ekEvent: ekEvent)
                return base.withDaylineColor(LocalEventColorStore.shared.color(for: base))
            }
            .filter { $0.occurs(on: start) }
            .sorted { lhs, rhs in
                if lhs.isAllDay != rhs.isAllDay {
                    return lhs.isAllDay && !rhs.isAllDay
                }
                return lhs.startDate < rhs.startDate
            }

        let mapped = ekEvents
        let withGoogle: [CalendarEvent]
        if latestGoogleEvents.isEmpty {
            withGoogle = mapped
        } else {
            withGoogle = Self.mergeDay(local: mapped, google: latestGoogleEvents, day: start)
                .map { event in
                    event.withDaylineColor(LocalEventColorStore.shared.color(for: event) ?? event.daylineColor)
                }
        }

        let merged = Self.retainingDeclinedEvents(
            fresh: withGoogle,
            previouslyDeclined: previouslyDeclined,
            googleOverlayActive: isGoogleOverlayActive && !latestGoogleEvents.isEmpty
        )

        // Avoid publishing identical data — prevents a needless day-page re-layout.
        if eventsByDay[start] != merged {
            eventsByDay[start] = merged
        }
    }

    private func observeStoreChanges() {
        changeObserver = NotificationCenter.default.addObserver(
            forName: .EKEventStoreChanged,
            object: eventStore,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                await self?.reloadVisibleDays()
            }
        }
    }

    private static func currentAuthorizationStatus() -> EKAuthorizationStatus {
        EKEventStore.authorizationStatus(for: .event)
    }

    /// Call after install/launch so Home Screen widgets pick up fresh EventKit data.
    func reloadHomeScreenWidgets() {
        reloadWidgets()
    }

    private func reloadWidgets() {
        WidgetCenter.shared.reloadTimelines(ofKind: "DaylineUpcomingWidget")
        WidgetCenter.shared.reloadAllTimelines()
    }
}

private extension CalendarStore {
    static func event(_ event: CalendarEvent, withRSVP status: RSVPStatus) -> CalendarEvent {
        let updatedAttendees = event.attendees.map { attendee -> EventAttendee in
            guard attendee.isCurrentUser else { return attendee }
            return EventAttendee(
                id: attendee.id,
                name: attendee.name,
                email: attendee.email,
                status: status,
                isCurrentUser: true,
                isOrganizer: attendee.isOrganizer
            )
        }
        return CalendarEvent(replacing: event, attendees: updatedAttendees, myStatus: status)
    }

    /// EventKit drops declined invites; reattach ones we already displayed for this day.
    static func retainingDeclinedEvents(
        fresh: [CalendarEvent],
        previouslyDeclined: [CalendarEvent],
        googleOverlayActive: Bool
    ) -> [CalendarEvent] {
        guard !previouslyDeclined.isEmpty else { return fresh }

        var merged = fresh
        for declined in previouslyDeclined {
            if merged.contains(where: { eventsLikelySame($0, declined) }) {
                continue
            }
            // EventKit-only: keep showing declined invites the store omitted.
            // With Google live sync, absence means the API no longer returns the event.
            if !googleOverlayActive {
                merged.append(declined)
            }
        }

        return merged.sorted { lhs, rhs in
            if lhs.isAllDay != rhs.isAllDay {
                return lhs.isAllDay && !rhs.isAllDay
            }
            return lhs.startDate < rhs.startDate
        }
    }

    static func bestGoogleMatch(for local: CalendarEvent, in google: [CalendarEvent]) -> CalendarEvent? {
        if let uid = local.externalIdentifier {
            let uidMatches = google.filter {
                CalendarEvent.externalIdentifiersMatch($0.externalIdentifier, uid)
            }
            if let preferred = uidMatches.first(where: \.canRSVP) ?? uidMatches.first {
                return preferred
            }
        }

        // EventKit sometimes lacks / differs on external ids — fall back to start + title.
        // Don't require matching isAllDay: Google/EventKit often disagree for multi-day events.
        let looseMatches = google.filter { remote in
            remote.title == local.title && sameStart(local, remote)
        }
        return looseMatches.first(where: \.canRSVP) ?? looseMatches.first
    }

    static func eventsLikelySame(_ lhs: CalendarEvent, _ rhs: CalendarEvent) -> Bool {
        if lhs.id == rhs.id { return true }
        if CalendarEvent.externalIdentifiersMatch(lhs.externalIdentifier, rhs.externalIdentifier) {
            return true
        }
        if let leftGoogle = lhs.googleEventId, let rightGoogle = rhs.googleEventId,
           leftGoogle == rightGoogle,
           lhs.googleCalendarId == rhs.googleCalendarId {
            return true
        }
        return lhs.title == rhs.title && sameStart(lhs, rhs)
    }

    static func sameStart(_ lhs: CalendarEvent, _ rhs: CalendarEvent) -> Bool {
        if lhs.isAllDay || rhs.isAllDay || lhs.spansMultipleCalendarDays() || rhs.spansMultipleCalendarDays() {
            return Calendar.current.isDate(lhs.startDate, inSameDayAs: rhs.startDate)
        }
        return abs(lhs.startDate.timeIntervalSince(rhs.startDate)) < 60
    }
}

private extension CalendarEvent {
    init(replacing old: CalendarEvent, attendees: [EventAttendee], myStatus: RSVPStatus) {
        id = old.id
        eventIdentifier = old.eventIdentifier
        externalIdentifier = old.externalIdentifier
        googleCalendarId = old.googleCalendarId
        googleEventId = old.googleEventId
        googleAccountEmail = old.googleAccountEmail
        title = old.title
        startDate = old.startDate
        endDate = old.endDate
        isAllDay = old.isAllDay
        calendarTitle = old.calendarTitle
        calendarIdentifier = old.calendarIdentifier
        calendarColor = old.calendarColor
        daylineColor = old.daylineColor
        location = old.location
        notes = old.notes
        alerts = old.alerts
        self.attendees = attendees
        self.myStatus = myStatus
        canRSVP = old.canRSVP
        allowsModifications = old.allowsModifications
    }
}
