import SwiftUI

struct RSVPPicker: View {
    let current: RSVPStatus
    let isBusy: Bool
    let onSelect: (RSVPStatus) -> Void

    private let options: [RSVPStatus] = [.accepted, .tentative, .declined]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Going?")
                .font(.subheadline.weight(.semibold))

            HStack(spacing: 8) {
                ForEach(options, id: \.self) { status in
                    Button {
                        onSelect(status)
                    } label: {
                        Text(status.title)
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(background(for: status), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .foregroundStyle(foreground(for: status))
                    }
                    .buttonStyle(.plain)
                    .disabled(isBusy)
                }
            }
        }
    }

    private func background(for status: RSVPStatus) -> Color {
        if current == status {
            switch status {
            case .accepted: return Color.green.opacity(0.2)
            case .declined: return Color.red.opacity(0.18)
            case .tentative: return Color.orange.opacity(0.2)
            default: return Color.accentColor.opacity(0.15)
            }
        }
        return Color(.secondarySystemFill)
    }

    private func foreground(for status: RSVPStatus) -> Color {
        if current == status {
            switch status {
            case .accepted: return .green
            case .declined: return .red
            case .tentative: return .orange
            default: return .accentColor
            }
        }
        return .primary
    }
}
