import SwiftUI

/// Header control for Google live sync — multi-account sign-in, sync now, see last refresh.
struct GoogleSyncMenuButton: View {
    @EnvironmentObject private var calendarStore: CalendarStore
    @EnvironmentObject private var googleCalendar: GoogleCalendarService

    var body: some View {
        Menu {
            if !GoogleAuthConfig.isConfigured {
                Text("Add your OAuth client ID in GoogleAuthConfig.swift")
            } else if googleCalendar.isSignedIn {
                ForEach(googleCalendar.accounts) { account in
                    Section {
                        Text(account.email)
                        Button("Remove \(account.email)", role: .destructive) {
                            googleCalendar.removeAccount(id: account.id)
                            if !googleCalendar.isSignedIn {
                                calendarStore.clearGoogleOverlay()
                            } else {
                                Task { await syncNow() }
                            }
                        }
                    }
                }

                Text(statusLabel)

                Button("Sync now") {
                    Task { await syncNow() }
                }

                Button("Add Google account…") {
                    Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(350))
                        do {
                            try await googleCalendar.addAccount()
                            await syncNow()
                        } catch {
                            googleCalendar.lastErrorMessage = error.localizedDescription
                        }
                    }
                }

                Button("Sign out of all", role: .destructive) {
                    googleCalendar.signOut()
                    calendarStore.clearGoogleOverlay()
                }
            } else {
                Button("Sign in with Google") {
                    Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(350))
                        do {
                            try await googleCalendar.addAccount()
                            await syncNow()
                        } catch {
                            googleCalendar.lastErrorMessage = error.localizedDescription
                        }
                    }
                }
            }

            if let error = googleCalendar.lastSyncError ?? googleCalendar.lastErrorMessage {
                Text(error)
            }
        } label: {
            ZStack {
                accountAvatar
            }
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
        }
        .accessibilityLabel("Google sync")
    }

    @ViewBuilder
    private var accountAvatar: some View {
        let accounts = googleCalendar.accounts
        if accounts.count >= 2 {
            ZStack {
                avatarImage(url: accounts[0].profileImageURL)
                    .frame(width: 22, height: 22)
                    .offset(x: -5, y: -4)
                avatarImage(url: accounts[1].profileImageURL)
                    .frame(width: 22, height: 22)
                    .offset(x: 5, y: 4)
            }
        } else if googleCalendar.isSignedIn, let url = googleCalendar.profileImageURL {
            avatarImage(url: url)
                .frame(width: 28, height: 28)
        } else {
            syncGlyph
        }
    }

    private func avatarImage(url: URL?) -> some View {
        Group {
            if let url {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let image):
                        image
                            .resizable()
                            .scaledToFill()
                    default:
                        Circle().fill(Color.secondary.opacity(0.35))
                    }
                }
            } else {
                Circle().fill(Color.secondary.opacity(0.35))
            }
        }
        .clipShape(Circle())
        .overlay(Circle().strokeBorder(Color(.systemBackground), lineWidth: 1.5))
    }

    private var syncGlyph: some View {
        Image(systemName: iconName)
            .imageScale(.large)
            .symbolEffect(.pulse, isActive: googleCalendar.isLiveSyncing)
    }

    private var iconName: String {
        if !GoogleAuthConfig.isConfigured {
            return "calendar.badge.exclamationmark"
        }
        if googleCalendar.isSignedIn {
            return googleCalendar.isLiveSyncing ? "arrow.triangle.2.circlepath" : "checkmark.icloud"
        }
        return "icloud.slash"
    }

    private var statusLabel: String {
        if googleCalendar.isLiveSyncing {
            return "Syncing…"
        }
        let count = googleCalendar.accounts.count
        let accountPart = count == 1 ? "1 account" : "\(count) accounts"
        if let lastSyncedAt = googleCalendar.lastSyncedAt {
            let seconds = Int(Date().timeIntervalSince(lastSyncedAt))
            if seconds < 5 { return "\(accountPart) · Synced just now" }
            if seconds < 60 { return "\(accountPart) · Synced \(seconds)s ago" }
            return "\(accountPart) · Synced \(seconds / 60)m ago"
        }
        return "\(accountPart) · Live sync on"
    }

    private func syncNow() async {
        let window = calendarStore.googleSyncWindow
        if let events = await googleCalendar.syncNow(from: window.start, to: window.end) {
            calendarStore.applyGoogleEvents(events)
        }
    }
}
