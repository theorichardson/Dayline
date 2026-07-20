import SwiftUI

struct AllDayEventsStrip: View {
    let events: [CalendarEvent]
    var reminders: [ReminderItem] = []
    var onSelect: ((CalendarEvent) -> Void)?
    var onToggleReminder: ((ReminderItem) -> Void)?
    var onOpenReminder: ((ReminderItem) -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: TimelineMetrics.eventGap) {
            ForEach(reminders) { reminder in
                ReminderRowView(
                    reminder: reminder,
                    onToggleComplete: { onToggleReminder?(reminder) },
                    onOpen: { onOpenReminder?(reminder) }
                )
                .frame(height: TimelineMetrics.halfHourBlockHeight, alignment: .leading)
            }

            ForEach(events) { event in
                EventBlockView(event: event, compact: true) {
                    onSelect?(event)
                }
                .frame(height: TimelineMetrics.halfHourBlockHeight, alignment: .leading)
            }
        }
    }
}
