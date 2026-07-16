import SwiftUI

struct DayHeaderView: View {
    let selectedDay: Date
    let onToday: () -> Void
    let onSelectDate: () -> Void
    var onShowCalendar: (() -> Void)?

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

            if let onShowCalendar {
                Button(action: onShowCalendar) {
                    Image(systemName: "calendar")
                        .imageScale(.large)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Calendar")
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 8)
    }

    private var title: String {
        selectedDay.formatted(.dateTime.weekday(.wide).month(.abbreviated).day())
    }
}
