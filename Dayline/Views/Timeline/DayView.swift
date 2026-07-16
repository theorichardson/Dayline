import SwiftUI

struct DayView: View {
    @EnvironmentObject private var calendarStore: CalendarStore
    @EnvironmentObject private var draftSession: DraftSession

    var onShowCalendar: (() -> Void)?

    @State private var scrollState = SharedTimelineScrollState()
    @State private var showDatePicker = false
    @State private var selectedEvent: CalendarEvent?
    @State private var headerDay: Date

    init(onShowCalendar: (() -> Void)? = nil) {
        self.onShowCalendar = onShowCalendar
        _headerDay = State(initialValue: Calendar.current.startOfDay(for: Date()))
    }

    var body: some View {
        VStack(spacing: 0) {
            DayHeaderView(
                selectedDay: headerDay,
                onToday: {
                    draftSession.clear()
                    let today = Calendar.current.startOfDay(for: Date())
                    headerDay = today
                    calendarStore.goToToday()
                },
                onSelectDate: { showDatePicker = true },
                onShowCalendar: onShowCalendar
            )

            DayPagerView(
                selectedDay: calendarStore.selectedDay,
                onDayPreview: { day in
                    headerDay = day
                },
                onDayChange: { day in
                    draftSession.clear()
                    headerDay = day
                    calendarStore.selectDay(day)
                }
            ) { day in
                DayPageView(
                    day: day,
                    scrollState: scrollState,
                    onSelectEvent: { selectedEvent = $0 }
                )
            }
        }
        .background(Color(.systemBackground))
        .onAppear {
            headerDay = calendarStore.selectedDay
        }
        .overlay(alignment: .bottomTrailing) {
            if draftSession.draft == nil {
                CreateEventFAB {
                    draftSession.begin(.defaultForDay(calendarStore.selectedDay))
                }
                .padding(.trailing, 20)
                .padding(.bottom, 20)
                .transition(.scale.combined(with: .opacity))
            }
        }
        .animation(.easeInOut(duration: 0.2), value: draftSession.draft == nil)
        .sheet(isPresented: $showDatePicker) {
            DatePickerSheet(
                selectedDay: calendarStore.selectedDay,
                onSelect: { date in
                    draftSession.clear()
                    headerDay = Calendar.current.startOfDay(for: date)
                    calendarStore.selectDay(date)
                    showDatePicker = false
                }
            )
            .presentationDetents([.medium])
        }
        .sheet(item: $selectedEvent) { event in
            EventDetailSheet(event: event)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
        .sheet(item: draftSheetItem, onDismiss: { draftSession.clear() }) { item in
            CreateEventSheet(draftSession: draftSession, initialDraft: item.draft)
                .presentationDetents([.fraction(0.42), .medium, .large])
                .presentationDragIndicator(.visible)
                .presentationBackgroundInteraction(.enabled(upThrough: .medium))
        }
    }

    /// Stable sheet item — avoids force-unwrapping a draft that can become nil mid-update.
    private var draftSheetItem: Binding<DraftSheetItem?> {
        Binding(
            get: {
                guard let draft = draftSession.draft,
                      !draftSession.isAdjustingOnTimeline else { return nil }
                return DraftSheetItem(draft: draft)
            },
            set: { newValue in
                if newValue == nil {
                    draftSession.clear()
                }
            }
        )
    }
}

private struct DraftSheetItem: Identifiable {
    var id: UUID { draft.id }
    let draft: EventDraft
}
