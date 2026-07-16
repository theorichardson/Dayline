import SwiftUI

/// Split calendar: month grid on top, day timeline below — day selection stays coupled.
struct CalendarSplitView: View {
    @EnvironmentObject private var calendarStore: CalendarStore
    @EnvironmentObject private var draftSession: DraftSession

    var onShowDayView: (() -> Void)?

    @State private var scrollState = SharedTimelineScrollState()
    @State private var showDatePicker = false
    @State private var selectedEvent: CalendarEvent?
    @State private var displayedMonth: Date
    /// Month-grid highlight; updates at swipe threshold without loading events mid-drag.
    @State private var highlightedDay: Date
    /// Header month title; updates at month-swipe threshold without loading mid-drag.
    @State private var headerMonth: Date

    init(onShowDayView: (() -> Void)? = nil) {
        self.onShowDayView = onShowDayView
        let today = Calendar.current.startOfDay(for: Date())
        let month = MonthCalendarView.startOfMonth(for: today)
        _displayedMonth = State(initialValue: month)
        _highlightedDay = State(initialValue: today)
        _headerMonth = State(initialValue: month)
    }

    var body: some View {
        VStack(spacing: 0) {
            CalendarSplitHeaderView(
                displayedMonth: headerMonth,
                selectedDay: highlightedDay,
                onToday: {
                    draftSession.clear()
                    let today = Calendar.current.startOfDay(for: Date())
                    let month = MonthCalendarView.startOfMonth(for: today)
                    highlightedDay = today
                    headerMonth = month
                    calendarStore.goToToday()
                    displayedMonth = month
                },
                onSelectDate: { showDatePicker = true },
                onShowDayView: onShowDayView
            )

            MonthCalendarView(
                selectedDay: highlightedDay,
                displayedMonth: $displayedMonth,
                onMonthPreview: { month in
                    headerMonth = month
                },
                onSelectDay: { day in
                    draftSession.clear()
                    let start = Calendar.current.startOfDay(for: day)
                    let month = MonthCalendarView.startOfMonth(for: day)
                    highlightedDay = start
                    headerMonth = month
                    calendarStore.selectDay(day)
                    displayedMonth = month
                }
            )

            Divider()

            DayPagerView(
                selectedDay: calendarStore.selectedDay,
                onDayPreview: { day in
                    highlightedDay = day
                },
                onDayChange: { day in
                    draftSession.clear()
                    highlightedDay = day
                    calendarStore.selectDay(day)
                    let month = MonthCalendarView.startOfMonth(for: day)
                    if !Calendar.current.isDate(month, equalTo: displayedMonth, toGranularity: .month) {
                        displayedMonth = month
                        headerMonth = month
                    }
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
        .onAppear {
            let selected = calendarStore.selectedDay
            let month = MonthCalendarView.startOfMonth(for: selected)
            highlightedDay = selected
            headerMonth = month
            displayedMonth = month
            calendarStore.retainMonth(displayedMonth)
        }
        .onDisappear {
            calendarStore.releaseRetainedMonths()
        }
        .sheet(isPresented: $showDatePicker) {
            DatePickerSheet(
                selectedDay: calendarStore.selectedDay,
                onSelect: { date in
                    draftSession.clear()
                    let day = Calendar.current.startOfDay(for: date)
                    let month = MonthCalendarView.startOfMonth(for: date)
                    highlightedDay = day
                    headerMonth = month
                    calendarStore.selectDay(date)
                    displayedMonth = month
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

private struct CalendarSplitHeaderView: View {
    let displayedMonth: Date
    let selectedDay: Date
    let onToday: () -> Void
    let onSelectDate: () -> Void
    var onShowDayView: (() -> Void)?

    private var isToday: Bool {
        Calendar.current.isDateInToday(selectedDay)
    }

    var body: some View {
        HStack(spacing: 12) {
            Button(action: onSelectDate) {
                Text(title)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.primary)
            }
            .buttonStyle(.plain)

            Spacer(minLength: 0)

            if !isToday {
                Button("Today", action: onToday)
                    .fontWeight(.semibold)
                    .buttonStyle(.borderless)
            }

            GoogleSyncMenuButton()

            if let onShowDayView {
                Button(action: onShowDayView) {
                    Image(systemName: "list.bullet")
                        .imageScale(.large)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("List")
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 4)
    }

    private var title: String {
        displayedMonth.formatted(.dateTime.month(.wide).year())
    }
}
