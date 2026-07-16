import SwiftUI
import WidgetKit

struct UpcomingEntry: TimelineEntry {
    let date: Date
    let events: [WidgetEvent]
    let hasAccess: Bool
}

struct UpcomingProvider: TimelineProvider {
    func placeholder(in context: Context) -> UpcomingEntry {
        UpcomingEntry(
            date: Date(),
            events: [
                WidgetEvent(
                    id: "1",
                    title: "Team sync",
                    startDate: Date().addingTimeInterval(3600),
                    endDate: Date().addingTimeInterval(5400),
                    isAllDay: false,
                    calendarColor: Color(red: 0.17, green: 0.42, blue: 0.91),
                    participationStyle: .confirmed
                ),
                WidgetEvent(
                    id: "2",
                    title: "Lunch",
                    startDate: Date().addingTimeInterval(7200),
                    endDate: Date().addingTimeInterval(9000),
                    isAllDay: false,
                    calendarColor: Color(red: 0.20, green: 0.62, blue: 0.40),
                    participationStyle: .pending
                )
            ],
            hasAccess: true
        )
    }

    func getSnapshot(in context: Context, completion: @escaping (UpcomingEntry) -> Void) {
        completion(makeEntry(at: Date()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<UpcomingEntry>) -> Void) {
        let now = Date()
        let entry = makeEntry(at: now)
        #if DEBUG
        // Keep Home Screen widgets fresh while iterating in Xcode.
        let refresh = now.addingTimeInterval(60)
        #else
        let refresh = WidgetCalendarLoader.nextRefreshDate(after: now, events: entry.events)
        #endif
        completion(Timeline(entries: [entry], policy: .after(refresh)))
    }

    private func makeEntry(at date: Date) -> UpcomingEntry {
        let hasAccess = WidgetCalendarLoader.hasAccess
        let events = hasAccess ? WidgetCalendarLoader.nextEvents(limit: 2, from: date) : []
        return UpcomingEntry(date: date, events: events, hasAccess: hasAccess)
    }
}

struct DaylineUpcomingWidget: Widget {
    let kind = WidgetKind.upcoming

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: UpcomingProvider()) { entry in
            UpcomingWidgetView(entry: entry)
                .containerBackground(for: .widget) {
                    Color(.systemBackground)
                }
        }
        .configurationDisplayName("Up Next")
        .description("Today’s date and your next two events.")
        .supportedFamilies([.systemSmall])
    }
}

enum WidgetKind {
    static let upcoming = "DaylineUpcomingWidget"
}

// MARK: - Views

struct UpcomingWidgetView: View {
    @Environment(\.colorScheme) private var colorScheme
    let entry: UpcomingEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            dateHeader

            if !entry.hasAccess {
                accessMessage
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            } else if entry.events.isEmpty {
                emptyMessage
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            } else {
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(entry.events) { event in
                        eventChip(event)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var dateHeader: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(weekdayTitle)
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)

            Text(monthDayTitle)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
        }
    }

    private var weekdayTitle: String {
        entry.date.formatted(.dateTime.weekday(.wide))
    }

    private var monthDayTitle: String {
        let month = entry.date.formatted(.dateTime.month(.wide))
        let day = Calendar.current.component(.day, from: entry.date)
        return "\(month) \(day)\(ordinalSuffix(day))"
    }

    private func ordinalSuffix(_ day: Int) -> String {
        let tens = day % 100
        if (11...13).contains(tens) { return "th" }
        switch day % 10 {
        case 1: return "st"
        case 2: return "nd"
        case 3: return "rd"
        default: return "th"
        }
    }

    private func eventChip(_ event: WidgetEvent) -> some View {
        let color = event.calendarColor.eventDisplayColor(for: colorScheme)
        let accepted = event.participationStyle == .confirmed
        let declined = event.participationStyle == .declined
        let titleColor = accepted ? color.contrastingTitleColor() : color
        let timeColor = accepted ? color.contrastingTitleColor().opacity(0.85) : color.opacity(0.85)

        return VStack(alignment: .leading, spacing: 1) {
            Text(timeLabel(for: event))
                .font(.caption2.weight(.medium))
                .foregroundStyle(timeColor)
                .lineLimit(1)

            Text(event.title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(titleColor)
                .strikethrough(declined)
                .lineLimit(2)
                .truncationMode(.tail)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(.horizontal, 7)
        .padding(.vertical, 5)
        .background {
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(accepted ? color : Color.clear)
        }
        .overlay {
            if !accepted {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(color, lineWidth: 1.5)
            }
        }
        .opacity(declined ? 0.7 : 1)
    }

    private var emptyMessage: some View {
        Text("No upcoming events")
            .font(.caption.weight(.medium))
            .foregroundStyle(.secondary)
    }

    private var accessMessage: some View {
        Text("Open Dayline to allow calendar access")
            .font(.caption.weight(.medium))
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func timeLabel(for event: WidgetEvent) -> String {
        if event.isAllDay {
            return "All day"
        }

        let time = event.startDate.formatted(date: .omitted, time: .shortened)
        let calendar = Calendar.current
        if !calendar.isDate(event.startDate, inSameDayAs: entry.date) {
            let day = event.startDate.formatted(.dateTime.weekday(.abbreviated))
            return "\(day) \(time)"
        }
        return time
    }
}

#Preview("Small", as: .systemSmall) {
    DaylineUpcomingWidget()
} timeline: {
    UpcomingEntry(
        date: .now,
        events: [
            WidgetEvent(
                id: "1",
                title: "Design review",
                startDate: .now.addingTimeInterval(1800),
                endDate: .now.addingTimeInterval(5400),
                isAllDay: false,
                calendarColor: Color(red: 0.17, green: 0.42, blue: 0.91),
                participationStyle: .confirmed
            ),
            WidgetEvent(
                id: "2",
                title: "Walk",
                startDate: .now.addingTimeInterval(7200),
                endDate: .now.addingTimeInterval(9000),
                isAllDay: false,
                calendarColor: Color(red: 0.20, green: 0.62, blue: 0.40),
                participationStyle: .pending
            )
        ],
        hasAccess: true
    )
}
