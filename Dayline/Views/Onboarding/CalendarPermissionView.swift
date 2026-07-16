import EventKit
import SwiftUI

struct CalendarPermissionView: View {
    @EnvironmentObject private var calendarStore: CalendarStore

    var body: some View {
        VStack(spacing: 28) {
            Spacer()

            Image(systemName: "calendar")
                .font(.system(size: 56, weight: .light))
                .foregroundStyle(Color.accentColor)

            VStack(spacing: 10) {
                Text("Your day, at a glance")
                    .font(.title2.weight(.semibold))
                    .multilineTextAlignment(.center)

                Text("Dayline shows a vertical timeline of today’s events from the calendars on this iPhone — including Google Calendar when it’s synced in Settings.")
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 28)
            }

            if let message = calendarStore.lastErrorMessage {
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(.red)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 28)
            }

            VStack(spacing: 12) {
                Button {
                    Task { await calendarStore.requestAccess() }
                } label: {
                    Text("Continue")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                }
                .buttonStyle(.borderedProminent)
                .padding(.horizontal, 28)

                if calendarStore.authorizationStatus == .denied || calendarStore.authorizationStatus == .restricted {
                    Button("Open Settings") {
                        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
                        UIApplication.shared.open(url)
                    }
                    .font(.subheadline.weight(.medium))
                }
            }

            Spacer()

            Text("Tip: Settings → Calendar → Accounts → add your Google account, then enable Calendars.")
                .font(.caption)
                .foregroundStyle(.tertiary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
                .padding(.bottom, 24)
        }
        .background(Color(.systemBackground))
    }
}
