import Foundation
import CoreGraphics

/// Packs overlapping timed events into columns, similar to Google Calendar's day view.
struct TimelineLayoutItem: Identifiable {
    let id: String
    let event: CalendarEvent
    let column: Int
    let columnCount: Int
    let startMinute: CGFloat
    let endMinute: CGFloat

    func frame(
        hourHeight: CGFloat,
        containerWidth: CGFloat,
        gap: CGFloat = TimelineMetrics.eventGap
    ) -> CGRect {
        let columns = CGFloat(max(columnCount, 1))
        // Same gap between side-by-side columns as between stacked events.
        let totalSpacing = gap * (columns - 1)
        let columnWidth = max((containerWidth - totalSpacing) / columns, 1)
        let x = CGFloat(column) * (columnWidth + gap)
        let rawHeight = ((endMinute - startMinute) / 60.0) * hourHeight
        let y = (startMinute / 60.0) * hourHeight + (gap / 2)
        let height = max(rawHeight - gap, 14)
        return CGRect(x: x, y: y, width: columnWidth, height: height)
    }
}

enum TimelineLayout {
    static func compute(events: [CalendarEvent], day: Date) -> [TimelineLayoutItem] {
        let calendar = Calendar.current
        let dayStart = calendar.startOfDay(for: day)
        guard let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart) else { return [] }

        struct WorkingEvent {
            let event: CalendarEvent
            let startMinute: CGFloat
            let endMinute: CGFloat
        }

        let working: [WorkingEvent] = events.compactMap { event in
            let clampedStart = max(event.startDate, dayStart)
            let clampedEnd = min(event.endDate, dayEnd)
            guard clampedEnd > clampedStart else { return nil }

            let startMinute = CGFloat(clampedStart.timeIntervalSince(dayStart) / 60.0)
            let endMinute = max(
                CGFloat(clampedEnd.timeIntervalSince(dayStart) / 60.0),
                startMinute + 15
            )
            return WorkingEvent(event: event, startMinute: startMinute, endMinute: endMinute)
        }
        .sorted {
            if $0.startMinute != $1.startMinute {
                return $0.startMinute < $1.startMinute
            }
            return $0.endMinute > $1.endMinute
        }

        var results: [TimelineLayoutItem] = []
        var index = 0

        while index < working.count {
            var cluster = [working[index]]
            var clusterEnd = working[index].endMinute
            var cursor = index + 1

            while cursor < working.count, working[cursor].startMinute < clusterEnd {
                cluster.append(working[cursor])
                clusterEnd = max(clusterEnd, working[cursor].endMinute)
                cursor += 1
            }

            var columnEnds: [CGFloat] = []
            var assignments: [(WorkingEvent, Int)] = []

            for item in cluster {
                if let column = columnEnds.firstIndex(where: { $0 <= item.startMinute }) {
                    columnEnds[column] = item.endMinute
                    assignments.append((item, column))
                } else {
                    columnEnds.append(item.endMinute)
                    assignments.append((item, columnEnds.count - 1))
                }
            }

            let columnCount = max(columnEnds.count, 1)
            for (item, column) in assignments {
                results.append(
                    TimelineLayoutItem(
                        id: item.event.id,
                        event: item.event,
                        column: column,
                        columnCount: columnCount,
                        startMinute: item.startMinute,
                        endMinute: item.endMinute
                    )
                )
            }

            index = cursor
        }

        return results
    }
}
