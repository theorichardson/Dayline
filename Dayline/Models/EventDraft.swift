import Foundation

struct EventDraft: Identifiable, Hashable {
    /// Default duration for new timed events (Apple Calendar–style).
    static let defaultDuration: TimeInterval = 60 * 60
    /// Matches timeline snap and CalendarStore minimums.
    static let minimumDuration: TimeInterval = 15 * 60

    let id: UUID
    let day: Date
    var startDate: Date
    var endDate: Date
    /// When true, `startDate` / `endDate` are inclusive calendar days (start-of-day).
    var isAllDay: Bool

    init(
        id: UUID = UUID(),
        day: Date,
        startDate: Date,
        endDate: Date,
        isAllDay: Bool = false
    ) {
        self.id = id
        self.day = Calendar.current.startOfDay(for: day)
        self.isAllDay = isAllDay
        if isAllDay {
            let calendar = Calendar.current
            let start = calendar.startOfDay(for: startDate)
            let end = calendar.startOfDay(for: endDate)
            self.startDate = start
            self.endDate = max(end, start)
        } else {
            self.startDate = startDate
            self.endDate = max(endDate, startDate.addingTimeInterval(Self.minimumDuration))
        }
    }

    /// Timed draft with the default one-hour duration.
    static func oneHour(day: Date, startingAt startDate: Date) -> EventDraft {
        EventDraft(
            day: day,
            startDate: startDate,
            endDate: startDate.addingTimeInterval(defaultDuration)
        )
    }

    /// Apple Calendar–style draft for the selected day (no timeline slot required).
    static func defaultForDay(_ day: Date, referenceNow: Date = .now) -> EventDraft {
        .oneHour(day: day, startingAt: defaultStart(for: day, referenceNow: referenceNow))
    }

    /// Next half-hour boundary on `day`, matching timeline snap behavior.
    static func defaultStart(for day: Date, referenceNow: Date = .now) -> Date {
        let calendar = Calendar.current
        let dayStart = calendar.startOfDay(for: day)

        let base: Date
        if calendar.isDate(day, inSameDayAs: referenceNow) {
            base = referenceNow
        } else {
            let comps = calendar.dateComponents([.hour, .minute], from: referenceNow)
            base = calendar.date(
                bySettingHour: comps.hour ?? 9,
                minute: comps.minute ?? 0,
                second: 0,
                of: dayStart
            ) ?? dayStart.addingTimeInterval(9 * 3600)
        }

        return snapUpToHalfHour(base, on: dayStart)
    }

    private static func snapUpToHalfHour(_ date: Date, on dayStart: Date) -> Date {
        let minutes = date.timeIntervalSince(dayStart) / 60
        let snapped = (minutes / 30).rounded(.up) * 30
        // Leave room for the default one-hour duration within the day.
        let clamped = min(max(snapped, 0), Double(24 * 60) - defaultDuration / 60)
        return dayStart.addingTimeInterval(clamped * 60)
    }

    func updating(
        startDate: Date? = nil,
        endDate: Date? = nil,
        isAllDay: Bool? = nil
    ) -> EventDraft {
        EventDraft(
            id: id,
            day: day,
            startDate: startDate ?? self.startDate,
            endDate: endDate ?? self.endDate,
            isAllDay: isAllDay ?? self.isAllDay
        )
    }

    var startMinute: CGFloat {
        CGFloat(startDate.timeIntervalSince(Calendar.current.startOfDay(for: day)) / 60)
    }

    var endMinute: CGFloat {
        CGFloat(endDate.timeIntervalSince(Calendar.current.startOfDay(for: day)) / 60)
    }
}
