import Foundation

/// Times written to EventKit for Dayline-created all-day events.
///
/// EventKit all-day ends are exclusive midnight of the following day. Saving that
/// midnight directly often gets interpreted as *including* the next civil day, so a
/// Sept 4–7 event appears on Sept 8. Anchoring the span to 12:01 AM on the first
/// marked day and 7:59 PM on the last marked day keeps every instant on those days.
enum AllDayEventTiming {
    /// 12:01 AM — just after midnight so timezone conversion cannot shift the start back a day.
    static let startHour = 0
    static let startMinute = 1

    /// 7:59 PM on the last included day — well before the next midnight exclusive end.
    static let endHour = 19
    static let endMinute = 59

    /// EventKit start/end for an all-day span whose last visible day is `inclusiveEndDay`.
    static func eventKitDates(
        startDay: Date,
        inclusiveEndDay: Date,
        calendar: Calendar = .current
    ) -> (start: Date, end: Date) {
        let start = calendar.startOfDay(for: startDay)
        let endDay = calendar.startOfDay(for: max(inclusiveEndDay, start))
        return (
            clockTime(hour: startHour, minute: startMinute, on: start, calendar: calendar),
            clockTime(hour: endHour, minute: endMinute, on: endDay, calendar: calendar)
        )
    }

    static func clockTime(
        hour: Int,
        minute: Int,
        on day: Date,
        calendar: Calendar = .current
    ) -> Date {
        let dayStart = calendar.startOfDay(for: day)
        var components = calendar.dateComponents([.year, .month, .day], from: dayStart)
        components.hour = hour
        components.minute = minute
        components.second = 0
        return calendar.date(from: components)
            ?? dayStart.addingTimeInterval(TimeInterval(hour * 3600 + minute * 60))
    }

    /// Whether an event belongs on `day`. All-day ends are exclusive of the next civil day.
    static func occurs(
        on day: Date,
        start: Date,
        end: Date,
        isAllDay: Bool,
        calendar: Calendar = .current
    ) -> Bool {
        let dayStart = calendar.startOfDay(for: day)
        guard let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart) else {
            return false
        }

        if isAllDay {
            let normalized = normalizedAllDayDates(
                start: start,
                end: end,
                isAllDay: true,
                calendar: calendar
            )
            let startDay = calendar.startOfDay(for: normalized.start)
            var exclusiveEnd = calendar.startOfDay(for: normalized.end)
            if exclusiveEnd <= startDay {
                exclusiveEnd = calendar.date(byAdding: .day, value: 1, to: startDay) ?? dayEnd
            }
            return dayStart >= startDay && dayStart < exclusiveEnd
        }

        return start < dayEnd && end > dayStart
    }

    /// EventKit/Google all-day dates are civil days with an exclusive end.
    /// Normalize to local start-of-day so day membership and the timeline stay correct.
    static func normalizedAllDayDates(
        start: Date,
        end: Date,
        isAllDay: Bool,
        calendar: Calendar = .current
    ) -> (start: Date, end: Date, isAllDay: Bool) {
        let startDay = civilDay(from: start, calendar: calendar)
        let endDay = civilDay(from: end, calendar: calendar)
        let alignedToMidnight = isDayBoundary(start, calendar: calendar)
            && isDayBoundary(end, calendar: calendar)
            && endDay > startDay

        // Midnight→midnight spans (even without the flag) belong in the all-day strip,
        // not painted as a full-height timed block.
        guard isAllDay || alignedToMidnight else {
            return (start, end, false)
        }

        var exclusiveEnd = endDay
        // Exclusive ends sit on a day boundary (midnight local or GMT). Inclusive
        // last moments (Outlook/Exchange 23:59:59 or Dayline 7:59 PM) include that civil day.
        if !isDayBoundary(end, calendar: calendar) {
            exclusiveEnd = calendar.date(byAdding: .day, value: 1, to: endDay)
                ?? endDay.addingTimeInterval(24 * 60 * 60)
        }
        if exclusiveEnd <= startDay {
            exclusiveEnd = calendar.date(byAdding: .day, value: 1, to: startDay)
                ?? startDay.addingTimeInterval(24 * 60 * 60)
        }
        return (startDay, exclusiveEnd, true)
    }

    /// True when `date` is midnight in the local calendar or GMT (EventKit all-day).
    static func isDayBoundary(_ date: Date, calendar: Calendar = .current) -> Bool {
        let local = calendar.startOfDay(for: date)
        if abs(date.timeIntervalSince(local)) < 60 { return true }

        var gmt = Calendar(identifier: .gregorian)
        gmt.timeZone = TimeZone(secondsFromGMT: 0)!
        return abs(date.timeIntervalSince(gmt.startOfDay(for: date))) < 60
    }

    /// Calendar day represented by an all-day instant (local midnight or midnight UTC).
    static func civilDay(from date: Date, calendar: Calendar = .current) -> Date {
        let local = calendar.startOfDay(for: date)
        if abs(date.timeIntervalSince(local)) < 60 {
            return local
        }

        var gmt = Calendar(identifier: .gregorian)
        gmt.timeZone = TimeZone(secondsFromGMT: 0)!
        let gmtMidnight = gmt.startOfDay(for: date)
        if abs(date.timeIntervalSince(gmtMidnight)) < 60 {
            let parts = gmt.dateComponents([.year, .month, .day], from: date)
            if let civil = calendar.date(from: parts) {
                return calendar.startOfDay(for: civil)
            }
        }

        return local
    }
}
