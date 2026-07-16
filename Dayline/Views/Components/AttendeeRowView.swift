import SwiftUI

struct AttendeeAvatarView: View {
    let attendee: EventAttendee

    var body: some View {
        Text(attendee.initials)
            .font(.caption.weight(.semibold))
            .foregroundStyle(.white)
            .frame(width: 40, height: 40)
            .background(Color.accentColor.opacity(0.85), in: Circle())
    }
}

struct AttendeeRowView: View {
    let attendee: EventAttendee

    var body: some View {
        HStack(spacing: 12) {
            AttendeeAvatarView(attendee: attendee)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(attendee.displayName)
                        .font(.body.weight(.medium))
                        .lineLimit(1)

                    if attendee.isOrganizer {
                        Text("Organizer")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color(.tertiarySystemFill), in: Capsule())
                    }

                    if attendee.isCurrentUser {
                        Text("You")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(Color.accentColor)
                    }
                }

                if let email = attendee.email, !email.isEmpty, email != attendee.displayName {
                    Text(email)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 0)

            Text(attendee.status.title)
                .font(.caption.weight(.medium))
                .foregroundStyle(statusColor)
        }
        .padding(.vertical, 4)
    }

    private var statusColor: Color {
        switch attendee.status {
        case .accepted: return .green
        case .declined: return .red
        case .tentative: return .orange
        case .needsAction, .unknown: return .secondary
        }
    }
}
