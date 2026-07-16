import EventKit
import SwiftUI

enum WidgetParticipationStyle: Hashable {
    case confirmed
    case tentative
    case pending
    case declined
}

struct WidgetEvent: Identifiable, Hashable {
    let id: String
    let title: String
    let startDate: Date
    let endDate: Date
    let isAllDay: Bool
    let calendarColor: Color
    let participationStyle: WidgetParticipationStyle
}

enum WidgetCalendarLoader {
    private static let store = EKEventStore()

    static var hasAccess: Bool {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess, .authorized:
            return true
        default:
            return false
        }
    }

    /// Next upcoming events from now, looking ahead a few days.
    static func nextEvents(limit: Int = 2, from date: Date = Date()) -> [WidgetEvent] {
        guard hasAccess, limit > 0 else { return [] }

        let calendar = Calendar.current
        let start = date
        guard let end = calendar.date(byAdding: .day, value: 3, to: calendar.startOfDay(for: date)) else {
            return []
        }

        let predicate = store.predicateForEvents(withStart: start, end: end, calendars: nil)
        let events = store.events(matching: predicate)
            .filter { event in
                if participationStyle(for: event) == .declined {
                    return false
                }
                return event.endDate > date
            }
            .sorted { lhs, rhs in
                if lhs.isAllDay != rhs.isAllDay {
                    return !lhs.isAllDay && rhs.isAllDay
                }
                return lhs.startDate < rhs.startDate
            }
            .prefix(limit)

        return events.map { event in
            WidgetEvent(
                id: event.eventIdentifier ?? UUID().uuidString,
                title: event.title?.isEmpty == false ? event.title! : "(No title)",
                startDate: event.startDate,
                endDate: event.endDate,
                isAllDay: event.isAllDay,
                calendarColor: Color(cgColor: event.calendar.cgColor),
                participationStyle: participationStyle(for: event)
            )
        }
    }

    /// Matches Dayline timeline: own events confirmed; invitations follow RSVP.
    private static func participationStyle(for event: EKEvent) -> WidgetParticipationStyle {
        let attendees = event.attendees ?? []
        let organizerIsCurrentUser = event.organizer?.isCurrentUser == true
        let amInvited = attendees.contains(where: \.isCurrentUser)
        let canRSVP = amInvited && !organizerIsCurrentUser

        guard canRSVP else { return .confirmed }

        switch attendees.first(where: \.isCurrentUser)?.participantStatus {
        case .accepted:
            return .confirmed
        case .tentative:
            return .tentative
        case .declined:
            return .declined
        case .pending, .unknown, .none:
            return .pending
        @unknown default:
            return .pending
        }
    }

    /// Next timeline refresh: soonest event boundary, else 30 minutes.
    static func nextRefreshDate(after date: Date = Date(), events: [WidgetEvent]) -> Date {
        let calendar = Calendar.current
        var candidates: [Date] = [
            date.addingTimeInterval(30 * 60),
            calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: date)) ?? date.addingTimeInterval(60 * 60)
        ]

        for event in events {
            if event.startDate > date {
                candidates.append(event.startDate)
            }
            if event.endDate > date {
                candidates.append(event.endDate)
            }
        }

        return candidates.filter { $0 > date }.min() ?? date.addingTimeInterval(30 * 60)
    }
}
