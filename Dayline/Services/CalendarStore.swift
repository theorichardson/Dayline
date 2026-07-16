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

    private let eventStore = EKEventStore()
    private nonisolated(unsafe) var changeObserver: NSObjectProtocol?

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
        events(for: day).filter { $0.appearsInAllDaySection(on: day) }
    }

    func timedEvents(for day: Date) -> [CalendarEvent] {
        events(for: day).filter { !$0.appearsInAllDaySection(on: day) }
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
        // Load the tapped day synchronously so the day page never mounts empty
        // and then jumps when EventKit results arrive (all-day strip / events).
        if hasCalendarAccess {
            loadDayNow(start)
        }
        selectedDay = start
        Task { await ensureEvents(around: start) }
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
        Task { await ensureEvents(around: selectedDay) }
    }

    func ensureEvents(around day: Date) async {
        guard hasCalendarAccess else {
            eventsByDay = [:]
            return
        }

        isLoading = true
        lastErrorMessage = nil
        defer { isLoading = false }

        let calendar = Calendar.current
        let center = calendar.startOfDay(for: day)

        for offset in -1...1 {
            guard let target = calendar.date(byAdding: .day, value: offset, to: center) else { continue }
            await loadDay(target)
        }

        for month in retainedMonthStarts {
            await loadMonthGrid(month)
        }

        prune(to: keepSet(around: center))
        refreshWritableCalendars()
        reloadWidgets()
    }

    func ensureMonthEvents(_ month: Date) async {
        guard hasCalendarAccess else { return }

        isLoading = true
        lastErrorMessage = nil
        defer { isLoading = false }

        let start = Self.startOfMonth(for: month)
        retainedMonthStarts.insert(start)
        for retained in retainedMonthStarts {
            await loadMonthGrid(retained)
        }
        prune(to: keepSet(around: selectedDay))
        refreshWritableCalendars()
    }

    func reloadVisibleDays() async {
        await ensureEvents(around: selectedDay)
    }

    private func loadMonthGrid(_ month: Date) async {
        for day in Self.daysInMonthGrid(for: month) {
            await loadDay(day)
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
        notes: String?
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

        if let calendarIdentifier,
           let calendar = eventStore.calendar(withIdentifier: calendarIdentifier),
           calendar.allowsContentModifications {
            ekEvent.calendar = calendar
        } else {
            ekEvent.calendar = preferredWritableCalendar()
        }

        try eventStore.save(ekEvent, span: .thisEvent, commit: true)
        let created = CalendarEvent(ekEvent: ekEvent)
        reloadWidgets()
        Task { await reloadVisibleDays() }
        return created
    }

    func updateLocalRSVP(eventIdentifier: String, status: RSVPStatus) {
        for (day, events) in eventsByDay {
            guard let index = events.firstIndex(where: { $0.eventIdentifier == eventIdentifier }) else { continue }
            let old = events[index]
            let updatedAttendees = old.attendees.map { attendee -> EventAttendee in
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
            let updated = CalendarEvent(
                replacing: old,
                attendees: updatedAttendees,
                myStatus: status
            )
            var copy = events
            copy[index] = updated
            eventsByDay[day] = copy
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

        let predicate = eventStore.predicateForEvents(withStart: start, end: end, calendars: nil)
        let ekEvents = eventStore.events(matching: predicate)
            .sorted { lhs, rhs in
                if lhs.isAllDay != rhs.isAllDay {
                    return lhs.isAllDay && !rhs.isAllDay
                }
                return lhs.startDate < rhs.startDate
            }

        let mapped = ekEvents.map(CalendarEvent.init(ekEvent:))
        // Avoid publishing identical data — prevents a needless day-page re-layout.
        if eventsByDay[start] != mapped {
            eventsByDay[start] = mapped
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

private extension CalendarEvent {
    init(replacing old: CalendarEvent, attendees: [EventAttendee], myStatus: RSVPStatus) {
        id = old.id
        eventIdentifier = old.eventIdentifier
        externalIdentifier = old.externalIdentifier
        title = old.title
        startDate = old.startDate
        endDate = old.endDate
        isAllDay = old.isAllDay
        calendarTitle = old.calendarTitle
        calendarIdentifier = old.calendarIdentifier
        calendarColor = old.calendarColor
        location = old.location
        notes = old.notes
        self.attendees = attendees
        self.myStatus = myStatus
        canRSVP = old.canRSVP
        allowsModifications = old.allowsModifications
    }
}
