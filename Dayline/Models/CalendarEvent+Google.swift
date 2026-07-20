import Foundation
import SwiftUI

extension CalendarEvent {
    /// Builds a Dayline event from a Google Calendar API resource.
    init?(
        googleJSON: [String: Any],
        calendarId: String,
        calendarTitle: String,
        calendarColor: Color,
        userEmail: String?,
        daylineColor: DaylineEventColor? = nil
    ) {
        guard let eventId = googleJSON["id"] as? String else { return nil }
        if let status = googleJSON["status"] as? String, status == "cancelled" { return nil }

        guard let startInfo = googleJSON["start"] as? [String: Any],
              let endInfo = googleJSON["end"] as? [String: Any],
              let (start, startAllDay) = Self.parseGoogleDate(startInfo),
              let (end, endAllDay) = Self.parseGoogleDate(endInfo) else {
            return nil
        }

        let allDay = startAllDay || endAllDay
        let iCalUID = googleJSON["iCalUID"] as? String
        let me = userEmail?.lowercased()

        let organizerEmail = ((googleJSON["organizer"] as? [String: Any])?["email"] as? String)?.lowercased()
        let organizerIsSelf = ((googleJSON["organizer"] as? [String: Any])?["self"] as? Bool) == true
            || (me != nil && organizerEmail == me)

        let rawAttendees = googleJSON["attendees"] as? [[String: Any]] ?? []
        var parsedAttendees: [EventAttendee] = rawAttendees.map { raw in
            let email = (raw["email"] as? String)?.lowercased()
            let isSelf = (raw["self"] as? Bool) == true || (me != nil && email == me)
            let isOrganizer = (raw["organizer"] as? Bool) == true
                || (email != nil && email == organizerEmail)
            let status = RSVPStatus(googleValue: (raw["responseStatus"] as? String) ?? "") ?? .unknown
            return EventAttendee(
                id: email ?? (raw["displayName"] as? String) ?? UUID().uuidString,
                name: raw["displayName"] as? String,
                email: email,
                status: status,
                isCurrentUser: isSelf,
                isOrganizer: isOrganizer
            )
        }

        if let organizer = googleJSON["organizer"] as? [String: Any] {
            let email = (organizer["email"] as? String)?.lowercased()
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
                        name: organizer["displayName"] as? String,
                        email: email,
                        status: .accepted,
                        isCurrentUser: organizerIsSelf,
                        isOrganizer: true
                    ),
                    at: 0
                )
            }
        }

        parsedAttendees.sort { lhs, rhs in
            if lhs.isOrganizer != rhs.isOrganizer { return lhs.isOrganizer && !rhs.isOrganizer }
            if lhs.isCurrentUser != rhs.isCurrentUser { return lhs.isCurrentUser && !rhs.isCurrentUser }
            return lhs.displayName.localizedCaseInsensitiveCompare(rhs.displayName) == .orderedAscending
        }

        let myStatus = parsedAttendees.first(where: \.isCurrentUser)?.status ?? .unknown
        let amInvited = parsedAttendees.contains(where: \.isCurrentUser)

        id = "gcal:\(calendarId):\(eventId)"
        eventIdentifier = id
        externalIdentifier = iCalUID
        googleCalendarId = calendarId
        googleEventId = eventId
        googleAccountEmail = me
        title = {
            let summary = googleJSON["summary"] as? String
            return (summary?.isEmpty == false) ? summary! : "(No title)"
        }()
        let normalized = Self.normalizedAllDayDates(start: start, end: end, isAllDay: allDay)
        startDate = normalized.start
        endDate = normalized.end
        isAllDay = normalized.isAllDay
        self.calendarTitle = calendarTitle
        calendarIdentifier = "gcal:\(calendarId)"
        self.calendarColor = calendarColor
        self.daylineColor = daylineColor
        location = googleJSON["location"] as? String
        notes = googleJSON["description"] as? String
        alerts = Self.parseGoogleReminders(googleJSON["reminders"] as? [String: Any])
        attendees = parsedAttendees
        self.myStatus = myStatus
        canRSVP = amInvited && !organizerIsSelf
        allowsModifications = true
    }

    /// Prefer Google’s fresher fields while keeping EventKit’s local identity when possible.
    static func merging(local: CalendarEvent, google: CalendarEvent) -> CalendarEvent {
        // If either copy is all-day, keep the event in the all-day strip. Prefer the
        // all-day date range when only one side has the flag (avoids timed duplicates).
        let allDay = local.isAllDay || google.isAllDay
        let dateSource: CalendarEvent = {
            if google.isAllDay { return google }
            if local.isAllDay { return local }
            return google
        }()
        let normalized = normalizedAllDayDates(
            start: dateSource.startDate,
            end: dateSource.endDate,
            isAllDay: allDay
        )

        return CalendarEvent(
            id: local.id,
            eventIdentifier: local.eventIdentifier,
            externalIdentifier: google.externalIdentifier ?? local.externalIdentifier,
            googleCalendarId: google.googleCalendarId ?? local.googleCalendarId,
            googleEventId: google.googleEventId ?? local.googleEventId,
            googleAccountEmail: google.googleAccountEmail ?? local.googleAccountEmail,
            title: google.title,
            startDate: normalized.start,
            endDate: normalized.end,
            isAllDay: normalized.isAllDay,
            calendarTitle: local.calendarTitle,
            calendarIdentifier: local.calendarIdentifier,
            calendarColor: local.calendarColor,
            daylineColor: local.daylineColor ?? google.daylineColor,
            location: google.location ?? local.location,
            notes: google.notes ?? local.notes,
            // EventKit alarms are authoritative when present; fall back to Google reminders.
            alerts: local.alerts.isEmpty ? google.alerts : local.alerts,
            attendees: google.attendees.isEmpty ? local.attendees : google.attendees,
            myStatus: google.attendees.isEmpty ? local.myStatus : google.myStatus,
            canRSVP: google.canRSVP || local.canRSVP,
            allowsModifications: local.allowsModifications
        )
    }

    /// When the same invite is fetched under two Google accounts, prefer the RSVP-able copy.
    static func preferredGoogleCopy(_ lhs: CalendarEvent, _ rhs: CalendarEvent) -> CalendarEvent {
        if lhs.canRSVP != rhs.canRSVP {
            return lhs.canRSVP ? lhs : rhs
        }
        return lhs
    }

    /// EventKit’s external id and Google’s iCalUID are usually equal, but Google often
    /// stores `id@google.com` while EventKit sometimes has the bare id (or vice versa).
    static func externalIdentifiersMatch(_ lhs: String?, _ rhs: String?) -> Bool {
        guard let lhs, let rhs else { return false }
        if lhs == rhs { return true }
        let left = normalizeExternalIdentifier(lhs)
        let right = normalizeExternalIdentifier(rhs)
        return left == right
    }

    private static func normalizeExternalIdentifier(_ value: String) -> String {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if trimmed.hasSuffix("@google.com") {
            return String(trimmed.dropLast("@google.com".count))
        }
        return trimmed
    }

    init(
        id: String,
        eventIdentifier: String,
        externalIdentifier: String?,
        googleCalendarId: String?,
        googleEventId: String?,
        googleAccountEmail: String?,
        title: String,
        startDate: Date,
        endDate: Date,
        isAllDay: Bool,
        calendarTitle: String,
        calendarIdentifier: String,
        calendarColor: Color,
        daylineColor: DaylineEventColor?,
        location: String?,
        notes: String?,
        alerts: [EventAlert],
        attendees: [EventAttendee],
        myStatus: RSVPStatus,
        canRSVP: Bool,
        allowsModifications: Bool
    ) {
        self.id = id
        self.eventIdentifier = eventIdentifier
        self.externalIdentifier = externalIdentifier
        self.googleCalendarId = googleCalendarId
        self.googleEventId = googleEventId
        self.googleAccountEmail = googleAccountEmail
        self.title = title
        self.startDate = startDate
        self.endDate = endDate
        self.isAllDay = isAllDay
        self.calendarTitle = calendarTitle
        self.calendarIdentifier = calendarIdentifier
        self.calendarColor = calendarColor
        self.daylineColor = daylineColor
        self.location = location
        self.notes = notes
        self.alerts = alerts
        self.attendees = attendees
        self.myStatus = myStatus
        self.canRSVP = canRSVP
        self.allowsModifications = allowsModifications
    }

    private static func parseGoogleReminders(_ reminders: [String: Any]?) -> [EventAlert] {
        guard let reminders,
              let overrides = reminders["overrides"] as? [[String: Any]] else {
            return []
        }
        return overrides.compactMap { override -> EventAlert? in
            let method = (override["method"] as? String)?.lowercased()
            // Popup / notification reminders map to local alerts; skip email-only.
            guard method == nil || method == "popup" || method == "notification" else {
                return nil
            }
            guard let minutes = override["minutes"] as? Int else { return nil }
            return EventAlert.from(googleMinutesBefore: minutes)
        }
        .uniquedByOffset()
    }

    private static func parseGoogleDate(_ info: [String: Any]) -> (Date, Bool)? {
        if let dateTime = info["dateTime"] as? String {
            if let date = googleDateTimeFormatter.date(from: dateTime)
                ?? googleDateTimeFractionalFormatter.date(from: dateTime) {
                return (date, false)
            }
            return nil
        }
        // All-day `date` values are civil calendar days, not UTC instants.
        if let dateOnly = info["date"] as? String,
           let date = Self.parseGoogleCivilDate(dateOnly) {
            return (date, true)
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
}

private let googleDateTimeFormatter: ISO8601DateFormatter = {
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime]
    return formatter
}()

private let googleDateTimeFractionalFormatter: ISO8601DateFormatter = {
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    return formatter
}()
