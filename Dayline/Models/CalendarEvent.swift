import EventKit
import SwiftUI

struct CalendarEvent: Identifiable, Hashable {
    let id: String
    let eventIdentifier: String
    let externalIdentifier: String?
    /// Google Calendar API calendar id when known (from live sync overlay).
    let googleCalendarId: String?
    /// Google Calendar API event id when known (from live sync overlay).
    let googleEventId: String?
    /// Signed-in Google account email that owns this API copy (for multi-account RSVP).
    let googleAccountEmail: String?
    let title: String
    let startDate: Date
    let endDate: Date
    let isAllDay: Bool
    let calendarTitle: String
    let calendarIdentifier: String
    let calendarColor: Color
    /// Dayline-only color override; `nil` means use `calendarColor`.
    let daylineColor: DaylineEventColor?
    let location: String?
    let notes: String?
    /// EventKit alarms (relative offsets); delivered by the system like Apple Calendar.
    let alerts: [EventAlert]
    let attendees: [EventAttendee]
    let myStatus: RSVPStatus
    let canRSVP: Bool
    let allowsModifications: Bool

    /// Color used for timeline blocks, month dots, and detail chrome.
    var displayColor: Color {
        daylineColor?.color ?? calendarColor
    }

    /// Invitations and events organized by someone else stay on the calendar that received them.
    var canChangeCalendar: Bool {
        guard let organizer = attendees.first(where: \.isOrganizer) else {
            return true
        }
        return organizer.isCurrentUser
    }

    init(ekEvent: EKEvent, daylineColor: DaylineEventColor? = nil) {
        let identifier = ekEvent.eventIdentifier ?? UUID().uuidString
        id = identifier
        eventIdentifier = identifier
        externalIdentifier = ekEvent.calendarItemExternalIdentifier
        googleCalendarId = nil
        googleEventId = nil
        googleAccountEmail = nil
        title = ekEvent.title?.isEmpty == false ? ekEvent.title! : "(No title)"
        let normalized = Self.normalizedAllDayDates(
            start: ekEvent.startDate,
            end: ekEvent.endDate,
            isAllDay: ekEvent.isAllDay
        )
        startDate = normalized.start
        endDate = normalized.end
        isAllDay = normalized.isAllDay
        calendarTitle = ekEvent.calendar.title
        calendarIdentifier = ekEvent.calendar.calendarIdentifier
        calendarColor = Color(cgColor: ekEvent.calendar.cgColor)
        self.daylineColor = daylineColor
        location = ekEvent.location
        notes = ekEvent.notes
        alerts = EventAlert.from(ekAlarms: ekEvent.alarms, eventStart: startDate)
        allowsModifications = ekEvent.calendar.allowsContentModifications

        let organizerEmail = Self.email(from: ekEvent.organizer)
        let organizerIsCurrentUser = ekEvent.organizer?.isCurrentUser == true

        var parsedAttendees: [EventAttendee] = (ekEvent.attendees ?? []).map { participant in
            let email = Self.email(from: participant)
            let isOrganizer = participant.participantRole == .chair
                || (email != nil && email == organizerEmail)
                || (participant.isCurrentUser && organizerIsCurrentUser)
            return EventAttendee(
                id: email ?? participant.url.absoluteString,
                name: participant.name,
                email: email,
                status: RSVPStatus(ekStatus: participant.participantStatus),
                isCurrentUser: participant.isCurrentUser,
                isOrganizer: isOrganizer
            )
        }

        // Ensure organizer appears even when not duplicated in attendees.
        if let organizer = ekEvent.organizer {
            let email = Self.email(from: organizer)
            let alreadyListed = parsedAttendees.contains { attendee in
                if let email, let attendeeEmail = attendee.email {
                    return attendeeEmail.caseInsensitiveCompare(email) == .orderedSame
                }
                return attendee.isOrganizer
            }
            if !alreadyListed {
                parsedAttendees.insert(
                    EventAttendee(
                        id: email ?? "organizer",
                        name: organizer.name,
                        email: email,
                        status: RSVPStatus(ekStatus: organizer.participantStatus),
                        isCurrentUser: organizer.isCurrentUser,
                        isOrganizer: true
                    ),
                    at: 0
                )
            }
        }

        attendees = parsedAttendees.sorted { lhs, rhs in
            if lhs.isOrganizer != rhs.isOrganizer { return lhs.isOrganizer && !rhs.isOrganizer }
            if lhs.isCurrentUser != rhs.isCurrentUser { return lhs.isCurrentUser && !rhs.isCurrentUser }
            return lhs.displayName.localizedCaseInsensitiveCompare(rhs.displayName) == .orderedAscending
        }

        myStatus = parsedAttendees.first(where: \.isCurrentUser)?.status ?? .unknown
        let amInvited = parsedAttendees.contains(where: \.isCurrentUser)
        canRSVP = amInvited && !organizerIsCurrentUser
    }

    func withDaylineColor(_ color: DaylineEventColor?) -> CalendarEvent {
        CalendarEvent(
            id: id,
            eventIdentifier: eventIdentifier,
            externalIdentifier: externalIdentifier,
            googleCalendarId: googleCalendarId,
            googleEventId: googleEventId,
            googleAccountEmail: googleAccountEmail,
            title: title,
            startDate: startDate,
            endDate: endDate,
            isAllDay: isAllDay,
            calendarTitle: calendarTitle,
            calendarIdentifier: calendarIdentifier,
            calendarColor: calendarColor,
            daylineColor: color,
            location: location,
            notes: notes,
            alerts: alerts,
            attendees: attendees,
            myStatus: myStatus,
            canRSVP: canRSVP,
            allowsModifications: allowsModifications
        )
    }

    var durationMinutes: Double {
        max(endDate.timeIntervalSince(startDate) / 60.0, 15)
    }

    /// Last civil day this all-day event includes (EventKit/Google ends are exclusive).
    func inclusiveAllDayEndDate(calendar: Calendar = .current) -> Date {
        let normalized = Self.normalizedAllDayDates(
            start: startDate,
            end: endDate,
            isAllDay: true,
            calendar: calendar
        )
        let start = calendar.startOfDay(for: normalized.start)
        let exclusive = calendar.startOfDay(for: normalized.end)
        let inclusive = calendar.date(byAdding: .day, value: -1, to: exclusive) ?? start
        return max(inclusive, start)
    }

    /// Whether this event belongs on `day` (all-day ends are exclusive).
    func occurs(on day: Date, calendar: Calendar = .current) -> Bool {
        AllDayEventTiming.occurs(
            on: day,
            start: startDate,
            end: endDate,
            isAllDay: isAllDay,
            calendar: calendar
        )
    }

    /// Banner/all-day strip vs timed grid for a given day.
    func appearsInAllDaySection(on day: Date) -> Bool {
        if isAllDay { return true }

        let calendar = Calendar.current
        let dayStart = calendar.startOfDay(for: day)
        guard let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart) else {
            return false
        }

        let visibleStart = max(startDate, dayStart)
        let visibleEnd = min(endDate, dayEnd)
        guard visibleEnd > visibleStart else { return false }

        let visibleDuration = visibleEnd.timeIntervalSince(visibleStart)
        let dayDuration = dayEnd.timeIntervalSince(dayStart)

        // Single-day (or overnight stub) that covers essentially the whole day.
        if visibleDuration >= dayDuration - 60 { return true }

        // Multi-day timed events: middle days hit the full-day check above, but the
        // first/last days only cover part of the grid and would paint huge blocks.
        // Long multi-day spans belong in the all-day strip; short overnights stay timed.
        if spansMultipleCalendarDays(calendar: calendar),
           endDate.timeIntervalSince(startDate) >= 12 * 3600 {
            return true
        }

        return false
    }

    /// True when the event crosses a local midnight (multi-day / overnight span).
    func spansMultipleCalendarDays(calendar: Calendar = .current) -> Bool {
        let startDay = calendar.startOfDay(for: startDate)
        // Exclusive ends at midnight belong to the previous civil day.
        let lastInstant = endDate > startDate ? endDate.addingTimeInterval(-1) : startDate
        let endDay = calendar.startOfDay(for: lastInstant)
        return startDay < endDay
    }

    /// EventKit/Google all-day dates are civil days with an exclusive end.
    /// Normalize to local start-of-day so day membership and the timeline stay correct.
    static func normalizedAllDayDates(
        start: Date,
        end: Date,
        isAllDay: Bool,
        calendar: Calendar = .current
    ) -> (start: Date, end: Date, isAllDay: Bool) {
        AllDayEventTiming.normalizedAllDayDates(
            start: start,
            end: end,
            isAllDay: isAllDay,
            calendar: calendar
        )
    }

    /// True when `date` is midnight in the local calendar or GMT (EventKit all-day).
    static func isDayBoundary(_ date: Date, calendar: Calendar = .current) -> Bool {
        AllDayEventTiming.isDayBoundary(date, calendar: calendar)
    }

    /// Calendar day represented by an all-day instant (local midnight or midnight UTC).
    static func civilDay(from date: Date, calendar: Calendar = .current) -> Date {
        AllDayEventTiming.civilDay(from: date, calendar: calendar)
    }

    /// How this event should render on the timeline based on your RSVP.
    var participationStyle: EventParticipationStyle {
        // Your own events (not invitations) always look confirmed.
        if !canRSVP {
            return .confirmed
        }
        switch myStatus {
        case .accepted:
            return .confirmed
        case .tentative:
            return .tentative
        case .declined:
            return .declined
        case .needsAction, .unknown:
            return .pending
        }
    }

    private static func email(from participant: EKParticipant?) -> String? {
        guard let participant else { return nil }
        let url = participant.url
        if url.scheme?.lowercased() == "mailto" {
            let value = url.absoluteString.replacingOccurrences(of: "mailto:", with: "", options: .caseInsensitive)
            return value.isEmpty ? nil : value
        }
        return nil
    }
}

enum EventParticipationStyle {
    case confirmed
    case tentative
    case pending
    case declined
}
