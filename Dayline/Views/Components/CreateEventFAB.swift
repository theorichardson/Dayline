import SwiftUI

/// Floating + control that opens the create-event sheet for the selected day.
struct CreateEventFAB: View {
    var action: () -> Void

    private let side: CGFloat = 52

    var body: some View {
        Group {
            if #available(iOS 26.0, *) {
                glassButton
            } else {
                legacyButton
            }
        }
    }

    @available(iOS 26.0, *)
    private var glassButton: some View {
        Button(action: action) {
            plusSymbol
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .frame(width: side, height: side)
        .contentShape(Circle())
        .glassEffect(.regular.tint(.accentColor).interactive(), in: Circle())
        .accessibilityLabel("New Event")
    }

    private var legacyButton: some View {
        Button(action: action) {
            plusSymbol
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .frame(width: side, height: side)
        .contentShape(Circle())
        .background(Color.accentColor.opacity(0.18), in: Circle())
        .accessibilityLabel("New Event")
    }

    private var plusSymbol: some View {
        Image(systemName: "plus")
            .imageScale(.large)
            .font(.system(size: 17, weight: .semibold))
            // `.foreground` keeps the glyph solid; glass otherwise frosts Images into invisibility.
            .foregroundStyle(.foreground)
    }
}
