import SwiftUI

/// iOS Calendar–style horizontal color swatches. `nil` = use the calendar’s color.
struct EventColorPicker: View {
    @Binding var selection: DaylineEventColor?
    var calendarColor: Color

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 14) {
                swatch(
                    fill: calendarColor,
                    isSelected: selection == nil,
                    accessibilityLabel: "Calendar color"
                ) {
                    selection = nil
                }

                ForEach(DaylineEventColor.allCases) { color in
                    swatch(
                        fill: color.color,
                        isSelected: selection == color,
                        accessibilityLabel: color.accessibilityName
                    ) {
                        selection = color
                    }
                }
            }
            .padding(.vertical, 4)
        }
    }

    private func swatch(
        fill: Color,
        isSelected: Bool,
        accessibilityLabel: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            ZStack {
                Circle()
                    .fill(fill)
                    .frame(width: 28, height: 28)

                if isSelected {
                    Circle()
                        .strokeBorder(Color.primary.opacity(0.85), lineWidth: 2)
                        .frame(width: 34, height: 34)

                    Image(systemName: "checkmark")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(fill.contrastingTitleColor())
                }
            }
            .frame(width: 36, height: 36)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
