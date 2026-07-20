import SwiftUI

struct DayTimelineContent: View {
    let day: Date
    let events: [CalendarEvent]
    let draft: EventDraft?
    let onSelectEvent: (CalendarEvent) -> Void

    @State private var now = Date()
    private let clock = Timer.publish(every: 60, on: .main, in: .common).autoconnect()

    private let hourHeight = TimelineMetrics.hourHeight
    private let gutterWidth = TimelineMetrics.gutterWidth
    private let eventsLeadingInset = TimelineMetrics.eventsLeadingInset

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            timeGutter
                .frame(width: gutterWidth)

            ZStack(alignment: .topLeading) {
                hourLines
                eventLayer
                    .padding(.leading, eventsLeadingInset)
                draftLayer
                    .padding(.leading, eventsLeadingInset)
                if Calendar.current.isDateInToday(day) {
                    NowIndicator(
                        minuteOfDay: minuteOfDay(for: now),
                        hourHeight: hourHeight
                    )
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.trailing, 10)
        }
        .frame(height: TimelineMetrics.contentHeight)
        .padding(.bottom, 32)
        .onReceive(clock) { date in
            now = date
        }
    }

    private var timeGutter: some View {
        VStack(spacing: 0) {
            ForEach(0..<TimelineMetrics.hourCount, id: \.self) { hour in
                Text(hourLabel(hour))
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .padding(.trailing, 8)
                    .offset(y: -7)
                    .frame(height: hourHeight, alignment: .top)
            }
        }
        .allowsHitTesting(false)
    }

    private var hourLines: some View {
        VStack(spacing: 0) {
            ForEach(0..<TimelineMetrics.hourCount, id: \.self) { _ in
                VStack(spacing: 0) {
                    Rectangle()
                        .fill(Color(.separator).opacity(0.85))
                        .frame(height: 1)
                    Spacer(minLength: 0)
                }
                .frame(height: hourHeight)
            }
        }
        .allowsHitTesting(false)
    }

    private var eventLayer: some View {
        GeometryReader { geo in
            let layout = TimelineLayout.compute(events: events, day: day)
            let width = max(geo.size.width, 1)

            ForEach(layout) { item in
                let frame = item.frame(hourHeight: hourHeight, containerWidth: width)
                EventBlockView(event: item.event) {
                    onSelectEvent(item.event)
                }
                .frame(width: frame.width, height: frame.height, alignment: .topLeading)
                .position(x: frame.midX, y: frame.midY)
            }
        }
    }

    @ViewBuilder
    private var draftLayer: some View {
        if let draft {
            let gap = TimelineMetrics.eventGap
            let y = (draft.startMinute / 60) * hourHeight + gap / 2
            let height = max(((draft.endMinute - draft.startMinute) / 60) * hourHeight - gap, 14)
            let startText = draft.startDate.formatted(.dateTime.hour().minute())
            let endText = draft.endDate.formatted(.dateTime.hour().minute())

            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .fill(Color.accentColor.opacity(0.28))
                .overlay(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .strokeBorder(Color.accentColor, lineWidth: 1.5)
                )
                .overlay(alignment: .topLeading) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("(No title)")
                            .font(.caption.weight(.semibold))
                        Text("\(startText) – \(endText)")
                            .font(.caption2)
                            .foregroundStyle(Color.accentColor.opacity(0.9))
                    }
                    .foregroundStyle(Color.accentColor)
                    .padding(6)
                }
                .overlay(alignment: .bottom) {
                    Capsule()
                        .fill(Color.accentColor)
                        .frame(width: 36, height: 4)
                        .padding(.bottom, 5)
                }
                .frame(maxWidth: .infinity)
                .frame(height: height, alignment: .top)
                .offset(y: y)
                .allowsHitTesting(false)
        }
    }

    private func hourLabel(_ hour: Int) -> String {
        var components = DateComponents()
        components.hour = hour
        let date = Calendar.current.date(from: components) ?? Date()
        return date.formatted(.dateTime.hour(.defaultDigits(amPM: .abbreviated)))
    }

    private func minuteOfDay(for date: Date) -> CGFloat {
        let comps = Calendar.current.dateComponents([.hour, .minute], from: date)
        return CGFloat((comps.hour ?? 0) * 60 + (comps.minute ?? 0))
    }
}
