import SwiftUI

struct ReminderRowView: View {
    let reminder: ReminderItem
    var onToggleComplete: () -> Void
    var onOpen: () -> Void

    private let checkboxSize: CGFloat = 14

    var body: some View {
        HStack(spacing: 6) {
            Button {
                onToggleComplete()
            } label: {
                ZStack {
                    Circle()
                        .strokeBorder(ReminderItem.accentOrange, lineWidth: 1.75)
                        .frame(width: checkboxSize, height: checkboxSize)

                    Circle()
                        .fill(ReminderItem.accentOrange)
                        .frame(width: checkboxSize - 1, height: checkboxSize - 1)
                        .opacity(reminder.isCompleted ? 1 : 0)
                        .scaleEffect(reminder.isCompleted ? 1 : 0.4)
                }
                .frame(width: 22, height: 22)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(
                reminder.isCompleted
                    ? "Mark \(reminder.title) incomplete"
                    : "Mark \(reminder.title) completed"
            )

            Button {
                onOpen()
            } label: {
                Text(reminder.title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(ReminderItem.accentOrange)
                    .strikethrough(reminder.isCompleted)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Open \(reminder.title) in Reminders")
        }
        .padding(.leading, 4)
        .padding(.trailing, 7)
        .padding(.vertical, 2)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .fill(ReminderItem.accentOrange.opacity(0.08))
        }
        // Match EventBlockView: clip fill, strokeBorder inside the shared frame so edges aren’t cropped.
        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .strokeBorder(ReminderItem.accentOrange.opacity(0.35), lineWidth: 1)
        }
        .opacity(reminder.isCompleted ? 0.55 : 1)
        .animation(.easeInOut(duration: 0.15), value: reminder.isCompleted)
        .contentShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
    }
}
