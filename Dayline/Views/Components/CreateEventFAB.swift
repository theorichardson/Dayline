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
        .glassEffect(.regular.interactive(), in: Circle())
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
        .background(.thinMaterial, in: Circle())
        .accessibilityLabel("New Event")
    }

    private var plusSymbol: some View {
        Image(systemName: "plus")
            .imageScale(.large)
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(Color.primary)
    }
}
