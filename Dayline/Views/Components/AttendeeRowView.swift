import SwiftUI

struct AttendeeAvatarView: View {
    let attendee: EventAttendee
    var photoURL: URL?

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            ZStack {
                Circle()
                    .fill(Color.accentColor.opacity(0.85))

                Text(attendee.initials)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white)

                if let photoURL {
                    AsyncImage(url: photoURL) { phase in
                        switch phase {
                        case .success(let image):
                            image
                                .resizable()
                                .scaledToFill()
                        case .failure, .empty:
                            Color.clear
                        @unknown default:
                            Color.clear
                        }
                    }
                    .clipShape(Circle())
                }
            }
            .frame(width: 40, height: 40)

            Image(systemName: attendee.status.statusSymbolName)
                .font(.system(size: 14))
                .symbolRenderingMode(.palette)
                .foregroundStyle(.white, statusFillColor)
                // Surface-colored ring so the badge reads as cropped out of the avatar.
                .padding(1.5)
                .background(statusCropColor, in: Circle())
                .accessibilityHidden(true)
                .offset(x: 2, y: 2)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(attendee.displayName), \(attendee.status.title)")
    }

    private var statusFillColor: Color {
        switch attendee.status {
        case .accepted: return .green
        case .declined: return .red
        case .tentative, .needsAction, .unknown: return .yellow
        }
    }

    /// Matches Form / grouped list row background so the ring blends into the surface.
    private var statusCropColor: Color {
        Color(.secondarySystemGroupedBackground)
    }
}

struct AttendeeRowView: View {
    let attendee: EventAttendee
    @EnvironmentObject private var googleCalendar: GoogleCalendarService

    var body: some View {
        HStack(spacing: 12) {
            AttendeeAvatarView(
                attendee: attendee,
                photoURL: googleCalendar.photoURL(for: attendee.email)
            )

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
        }
        .padding(.vertical, 4)
    }
}
