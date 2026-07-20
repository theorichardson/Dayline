import SwiftUI

struct DayPageView: View {
    @EnvironmentObject private var calendarStore: CalendarStore
    @EnvironmentObject private var remindersStore: RemindersStore
    @EnvironmentObject private var draftSession: DraftSession

    let day: Date
    let scrollState: SharedTimelineScrollState
    let onSelectEvent: (CalendarEvent) -> Void

    private var draftBinding: Binding<EventDraft?> {
        Binding(
            get: {
                guard let draft = draftSession.draft,
                      !draft.isAllDay,
                      Calendar.current.isDate(draft.day, inSameDayAs: day) else { return nil }
                return draft
            },
            set: { newValue in
                if let newValue {
                    draftSession.update(newValue)
                } else if draftSession.draft.map({ Calendar.current.isDate($0.day, inSameDayAs: day) }) == true {
                    draftSession.clear()
                }
            }
        )
    }

    var body: some View {
        let allDayEvents = calendarStore.allDayEvents(for: day)
        let dayReminders = remindersStore.reminders(for: day)
        let timedEvents = calendarStore.timedEvents(for: day)

        VStack(spacing: 0) {
            if !allDayEvents.isEmpty || !dayReminders.isEmpty {
                AllDayEventsStrip(
                    events: allDayEvents,
                    reminders: dayReminders,
                    onSelect: onSelectEvent,
                    onToggleReminder: { reminder in
                        Task { await remindersStore.toggleComplete(reminder) }
                    },
                    onOpenReminder: { reminder in
                        remindersStore.openInRemindersApp(reminder)
                    }
                )
                .padding(.horizontal, 12)
                .padding(.bottom, 8)
            }

            DayTimelineScrollView(
                day: day,
                events: timedEvents,
                draft: draftBinding,
                scrollState: scrollState,
                onSelectEvent: onSelectEvent,
                onAdjustingDraft: { draftSession.setAdjustingOnTimeline($0) }
            )
        }
    }
}
