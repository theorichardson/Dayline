import EventKit
import Foundation

/// A relative alert offset, matching Apple Calendar’s reminder style.
/// Negative `relativeOffset` fires before the event start; `0` is at time of event.
struct EventAlert: Hashable, Identifiable {
    let id: UUID
    /// Seconds relative to event start (EventKit convention: negative = before).
    let relativeOffset: TimeInterval

    init(id: UUID = UUID(), relativeOffset: TimeInterval) {
        self.id = id
        self.relativeOffset = relativeOffset
    }

    /// Equality ignores identity so dirty-checks compare alert timing only.
    static func == (lhs: EventAlert, rhs: EventAlert) -> Bool {
        abs(lhs.relativeOffset - rhs.relativeOffset) < 0.5
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(Int(relativeOffset.rounded()))
    }

    var title: String {
        Self.title(for: relativeOffset)
    }

    static func minutesBefore(_ minutes: Int) -> EventAlert {
        EventAlert(relativeOffset: -TimeInterval(minutes * 60))
    }

    static func hoursBefore(_ hours: Int) -> EventAlert {
        EventAlert(relativeOffset: -TimeInterval(hours * 3600))
    }

    static func daysBefore(_ days: Int) -> EventAlert {
        EventAlert(relativeOffset: -TimeInterval(days * 24 * 3600))
    }

    /// Default for new timed events (Apple / Google style).
    static var defaultTimed: EventAlert { .minutesBefore(10) }

    /// Default for new all-day events: day before at 9:00 AM
    /// (all-day starts at midnight → −15 hours).
    static var defaultAllDay: EventAlert {
        EventAlert(relativeOffset: -15 * 3600)
    }

    static func defaults(isAllDay: Bool) -> [EventAlert] {
        [isAllDay ? .defaultAllDay : .defaultTimed]
    }

    static func presets(isAllDay: Bool) -> [EventAlert] {
        isAllDay ? allDayPresets : timedPresets
    }

    /// Apple Calendar–style timed presets.
    static let timedPresets: [EventAlert] = [
        EventAlert(relativeOffset: 0),
        .minutesBefore(5),
        .minutesBefore(10),
        .minutesBefore(15),
        .minutesBefore(30),
        .hoursBefore(1),
        .hoursBefore(2),
        .daysBefore(1),
        .daysBefore(2),
        EventAlert(relativeOffset: -7 * 24 * 3600),
    ]

    /// All-day presets use offsets from midnight start (9 AM day-of / day-before, etc.).
    static let allDayPresets: [EventAlert] = [
        EventAlert(relativeOffset: 9 * 3600), // On day of event (9:00 AM)
        EventAlert(relativeOffset: -15 * 3600), // 1 day before (9:00 AM)
        EventAlert(relativeOffset: -39 * 3600), // 2 days before (9:00 AM)
        EventAlert(relativeOffset: -(6 * 24 + 15) * 3600), // 1 week before (9:00 AM)
    ]

    static func from(ekAlarm: EKAlarm, eventStart: Date) -> EventAlert {
        // Absolute-only alarms (common for all-day) have relativeOffset == 0.
        if let absolute = ekAlarm.absoluteDate, abs(ekAlarm.relativeOffset) < 0.5 {
            return EventAlert(relativeOffset: absolute.timeIntervalSince(eventStart))
        }
        return EventAlert(relativeOffset: ekAlarm.relativeOffset)
    }

    static func from(ekAlarms: [EKAlarm]?, eventStart: Date) -> [EventAlert] {
        (ekAlarms ?? []).map { from(ekAlarm: $0, eventStart: eventStart) }.uniquedByOffset()
    }

    /// Google Calendar `reminders.overrides[].minutes` → relative alert.
    static func from(googleMinutesBefore minutes: Int) -> EventAlert {
        EventAlert(relativeOffset: -TimeInterval(minutes * 60))
    }

    func makeEKAlarm() -> EKAlarm {
        let alarm = EKAlarm()
        alarm.relativeOffset = relativeOffset
        return alarm
    }

    static func title(for relativeOffset: TimeInterval) -> String {
        let seconds = Int(relativeOffset.rounded())
        if seconds == 0 { return "At time of event" }

        // All-day 9 AM style offsets.
        if seconds == 9 * 3600 { return "On day of event (9:00 AM)" }
        if seconds == -15 * 3600 { return "1 day before (9:00 AM)" }
        if seconds == -39 * 3600 { return "2 days before (9:00 AM)" }
        if seconds == -(6 * 24 + 15) * 3600 { return "1 week before (9:00 AM)" }

        let before = seconds < 0
        let absSeconds = abs(seconds)
        let label: String

        if absSeconds % (7 * 24 * 3600) == 0 {
            let weeks = absSeconds / (7 * 24 * 3600)
            label = weeks == 1 ? "1 week" : "\(weeks) weeks"
        } else if absSeconds % (24 * 3600) == 0 {
            let days = absSeconds / (24 * 3600)
            label = days == 1 ? "1 day" : "\(days) days"
        } else if absSeconds % 3600 == 0 {
            let hours = absSeconds / 3600
            label = hours == 1 ? "1 hour" : "\(hours) hours"
        } else if absSeconds % 60 == 0 {
            let minutes = absSeconds / 60
            label = minutes == 1 ? "1 minute" : "\(minutes) minutes"
        } else {
            label = "\(absSeconds) seconds"
        }

        return before ? "\(label) before" : "\(label) after"
    }
}

/// Deduplicate alert offsets while preserving display order (soonest first).
extension Array where Element == EventAlert {
    func uniquedByOffset() -> [EventAlert] {
        var seen = Set<Int>()
        var result: [EventAlert] = []
        for alert in self {
            let key = Int(alert.relativeOffset.rounded())
            guard seen.insert(key).inserted else { continue }
            result.append(alert)
        }
        return result.sorted { $0.relativeOffset > $1.relativeOffset }
    }
}
