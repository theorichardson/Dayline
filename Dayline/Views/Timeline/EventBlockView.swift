import SwiftUI

struct EventBlockView: View {
    let event: CalendarEvent
    /// Single-line layout for fixed-height slots (all-day strip, short blocks).
    var compact: Bool = false
    var onTap: (() -> Void)?

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let color = event.calendarColor.eventDisplayColor(for: colorScheme)
        let accepted = event.participationStyle == .confirmed
        let declined = event.participationStyle == .declined

        Button {
            onTap?()
        } label: {
            Text(event.title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(accepted ? color.contrastingTitleColor() : color)
                .strikethrough(declined)
                .lineLimit(compact || event.durationMinutes < 40 ? 1 : 4)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .padding(.horizontal, 7)
                .padding(.vertical, 5)
                .background {
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(accepted ? color : Color.clear)
                }
                .overlay {
                    if !accepted {
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .strokeBorder(color, lineWidth: 1.5)
                    }
                }
                .opacity(declined ? 0.7 : 1)
                .contentShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(.trailing, 1)
    }
}
