import Foundation
import SwiftUI

extension CalendarEvent {
    /// Builds a Dayline event from a Google Calendar API resource.
    init?(googleJSON: [String: Any], calendarId: String, calendarTitle: String, calendarColor: Color, userEmail: String?) {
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
        startDate = start
        endDate = end
        isAllDay = allDay
        self.calendarTitle = calendarTitle
        calendarIdentifier = "gcal:\(calendarId)"
        self.calendarColor = calendarColor
        location = googleJSON["location"] as? String
        notes = googleJSON["description"] as? String
        attendees = parsedAttendees
        self.myStatus = myStatus
        canRSVP = amInvited && !organizerIsSelf
        allowsModifications = true
    }

    /// Prefer Google’s fresher fields while keeping EventKit’s local identity when possible.
    static func merging(local: CalendarEvent, google: CalendarEvent) -> CalendarEvent {
        CalendarEvent(
            id: local.id,
            eventIdentifier: local.eventIdentifier,
            externalIdentifier: google.externalIdentifier ?? local.externalIdentifier,
            googleCalendarId: google.googleCalendarId ?? local.googleCalendarId,
            googleEventId: google.googleEventId ?? local.googleEventId,
            googleAccountEmail: google.googleAccountEmail ?? local.googleAccountEmail,
            title: google.title,
            startDate: google.startDate,
            endDate: google.endDate,
            isAllDay: google.isAllDay,
            calendarTitle: local.calendarTitle,
            calendarIdentifier: local.calendarIdentifier,
            calendarColor: local.calendarColor,
            location: google.location ?? local.location,
            notes: google.notes ?? local.notes,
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

    fileprivate init(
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
        location: String?,
        notes: String?,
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
        self.location = location
        self.notes = notes
        self.attendees = attendees
        self.myStatus = myStatus
        self.canRSVP = canRSVP
        self.allowsModifications = allowsModifications
    }

    private static func parseGoogleDate(_ info: [String: Any]) -> (Date, Bool)? {
        if let dateTime = info["dateTime"] as? String {
            if let date = googleDateTimeFormatter.date(from: dateTime)
                ?? googleDateTimeFractionalFormatter.date(from: dateTime) {
                return (date, false)
            }
            return nil
        }
        if let dateOnly = info["date"] as? String,
           let date = googleDateOnlyFormatter.date(from: dateOnly) {
            return (date, true)
        }
        return nil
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

private let googleDateOnlyFormatter: DateFormatter = {
    let formatter = DateFormatter()
    formatter.calendar = Calendar(identifier: .gregorian)
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = TimeZone(secondsFromGMT: 0)
    formatter.dateFormat = "yyyy-MM-dd"
    return formatter
}()
