import SwiftUI

struct AllDayEventsStrip: View {
    let events: [CalendarEvent]
    var onSelect: ((CalendarEvent) -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(events) { event in
                EventBlockView(event: event, compact: true) {
                    onSelect?(event)
                }
                .frame(height: TimelineMetrics.halfHourBlockHeight, alignment: .leading)
            }
        }
    }
}
