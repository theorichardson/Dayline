import SwiftUI

struct EventBlockView: View {
    let event: CalendarEvent
    /// Single-line layout for fixed-height slots (all-day strip, short blocks).
    var compact: Bool = false
    var onTap: (() -> Void)?

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let color = event.displayColor.eventDisplayColor(for: colorScheme)
        let accepted = event.participationStyle == .confirmed
        let declined = event.participationStyle == .declined
        // Keep padding inside the duration frame so short blocks stay proportionally short.
        let isShort = compact || event.durationMinutes < 30
        let verticalPadding: CGFloat = isShort ? 2 : 5

        Button {
            onTap?()
        } label: {
            Text(event.title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(accepted ? color.contrastingTitleColor() : color)
                .strikethrough(declined)
                .lineLimit(compact || event.durationMinutes < 40 ? 1 : 4)
                .multilineTextAlignment(.leading)
                .padding(.horizontal, 7)
                .padding(.vertical, verticalPadding)
                // Compact (all-day) slots are fixed height — center the label vertically.
                .frame(
                    maxWidth: .infinity,
                    maxHeight: .infinity,
                    alignment: compact ? .leading : .topLeading
                )
                .background {
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(accepted ? color : Color.clear)
                }
                // Clip fill/text only; draw the border after so short outlined events keep a full bottom stroke.
                // strokeBorder keeps the stroke inside the shared frame so outlined and filled blocks match height.
                .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                .overlay {
                    if !accepted {
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .strokeBorder(color, lineWidth: 1.5)
                    }
                }
                .opacity(declined ? 0.45 : 1)
                .contentShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
        }
        .buttonStyle(.plain)
        .frame(
            maxWidth: .infinity,
            maxHeight: .infinity,
            alignment: compact ? .leading : .topLeading
        )
    }
}
