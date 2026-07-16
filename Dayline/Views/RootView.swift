import SwiftUI

struct RootView: View {
    @EnvironmentObject private var calendarStore: CalendarStore

    @State private var mode: MainViewMode = .calendar

    var body: some View {
        Group {
            if calendarStore.hasCalendarAccess {
                switch mode {
                case .day:
                    DayView(onShowCalendar: { mode = .calendar })
                case .calendar:
                    CalendarSplitView(onShowDayView: { mode = .day })
                }
            } else {
                CalendarPermissionView()
            }
        }
        .animation(.easeInOut(duration: 0.2), value: calendarStore.hasCalendarAccess)
        .animation(.easeInOut(duration: 0.2), value: mode)
    }
}

private enum MainViewMode: Equatable {
    case day
    case calendar
}
