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
    let location: String?
    let notes: String?
    let attendees: [EventAttendee]
    let myStatus: RSVPStatus
    let canRSVP: Bool
    let allowsModifications: Bool

    init(ekEvent: EKEvent) {
        let identifier = ekEvent.eventIdentifier ?? UUID().uuidString
        id = identifier
        eventIdentifier = identifier
        externalIdentifier = ekEvent.calendarItemExternalIdentifier
        googleCalendarId = nil
        googleEventId = nil
        googleAccountEmail = nil
        title = ekEvent.title?.isEmpty == false ? ekEvent.title! : "(No title)"
        startDate = ekEvent.startDate
        endDate = ekEvent.endDate
        isAllDay = ekEvent.isAllDay
        calendarTitle = ekEvent.calendar.title
        calendarIdentifier = ekEvent.calendar.calendarIdentifier
        calendarColor = Color(cgColor: ekEvent.calendar.cgColor)
        location = ekEvent.location
        notes = ekEvent.notes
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

    var durationMinutes: Double {
        max(endDate.timeIntervalSince(startDate) / 60.0, 15)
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

        // Covers essentially the whole day — would otherwise paint the entire timeline.
        return visibleDuration >= dayDuration - 60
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
