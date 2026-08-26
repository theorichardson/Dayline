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

    /// Local hour when "Up Next" flips from today to tomorrow.
    static let nextDayFlipHour = 20

    static var hasAccess: Bool {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess, .authorized:
            return true
        default:
            return false
        }
    }

    /// Day the widget focuses on: today until 8pm, then tomorrow.
    static func displayDay(for date: Date = Date()) -> Date {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: date)
        if calendar.component(.hour, from: date) >= nextDayFlipHour {
            return calendar.date(byAdding: .day, value: 1, to: today) ?? today
        }
        return today
    }

    /// Next upcoming events on the widget's display day only.
    static func nextEvents(limit: Int = 2, from date: Date = Date()) -> [WidgetEvent] {
        guard hasAccess, limit > 0 else { return [] }

        let calendar = Calendar.current
        let dayStart = displayDay(for: date)
        guard let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart) else {
            return []
        }

        // Still on today: start from now. After the flip: show tomorrow from the start of that day.
        let start = calendar.isDate(dayStart, inSameDayAs: date) ? date : dayStart

        let predicate = store.predicateForEvents(withStart: start, end: dayEnd, calendars: nil)
        let events = store.events(matching: predicate)
            .filter { event in
                guard AllDayEventTiming.occurs(
                    on: dayStart,
                    start: event.startDate,
                    end: event.endDate,
                    isAllDay: event.isAllDay,
                    calendar: calendar
                ) else {
                    return false
                }
                // All-day events stay listed for the whole display day; timed ones drop after they end.
                return event.isAllDay || event.endDate > date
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

    /// How far ahead to precompute widget entries so flips survive overnight without a reload.
    static let timelineHorizonHours = 36

    /// Dates when the widget should advance: 8pm flips, midnights, and event boundaries.
    /// Precomputing these entries avoids relying on WidgetKit to honor `.after` overnight.
    static func timelineTransitionDates(from date: Date = Date()) -> [Date] {
        let calendar = Calendar.current
        let horizon = calendar.date(byAdding: .hour, value: timelineHorizonHours, to: date) ?? date.addingTimeInterval(TimeInterval(timelineHorizonHours * 3600))

        var dates: [Date] = []
        var day = calendar.startOfDay(for: date)

        while day <= horizon {
            if let flip = calendar.date(bySettingHour: nextDayFlipHour, minute: 0, second: 0, of: day),
               flip > date,
               flip <= horizon {
                dates.append(flip)
            }

            guard let nextMidnight = calendar.date(byAdding: .day, value: 1, to: day) else { break }
            if nextMidnight > date, nextMidnight <= horizon {
                dates.append(nextMidnight)
            }
            day = nextMidnight
        }

        // Sample events at now and at each structural transition so we capture
        // today's boundaries and tomorrow's after the 8pm flip.
        var sampleTimes = [date]
        sampleTimes.append(contentsOf: dates)
        for sample in sampleTimes {
            for event in nextEvents(limit: 10, from: sample) {
                if event.startDate > date, event.startDate <= horizon {
                    dates.append(event.startDate)
                }
                if event.endDate > date, event.endDate <= horizon {
                    dates.append(event.endDate)
                }
            }
        }

        // Unique to the second, sorted ascending.
        var seen = Set<Int>()
        return dates
            .sorted()
            .filter { candidate in
                let key = Int(candidate.timeIntervalSinceReferenceDate.rounded())
                return seen.insert(key).inserted
            }
    }

    /// When WidgetKit should ask for a fresh timeline after the last precomputed entry.
    static func nextReloadDate(afterLastEntryDate date: Date) -> Date {
        date.addingTimeInterval(15 * 60)
    }
}
