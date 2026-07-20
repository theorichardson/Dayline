import GoogleSignIn
import SwiftUI

@main
struct DaylineApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var calendarStore = CalendarStore()
    @StateObject private var remindersStore = RemindersStore()
    @StateObject private var googleCalendar = GoogleCalendarService()
    @StateObject private var draftSession = DraftSession()
    /// Day swipes must stay snappy — never kick off Google sync mid-gesture.
    @State private var googleDayRefreshTask: Task<Void, Never>?

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(calendarStore)
                .environmentObject(remindersStore)
                .environmentObject(googleCalendar)
                .environmentObject(draftSession)
                .onOpenURL { url in
                    GIDSignIn.sharedInstance.handle(url)
                }
                .onAppear {
                    calendarStore.reloadHomeScreenWidgets()
                    startGoogleLiveSyncIfNeeded()
                    Task {
                        await remindersStore.requestAccessIfNeeded()
                        await remindersStore.ensureReminders(around: calendarStore.selectedDay)
                    }
                }
                .onChange(of: calendarStore.hasCalendarAccess) { _, hasAccess in
                    guard hasAccess else { return }
                    Task { await remindersStore.requestAccessIfNeeded() }
                }
                .onChange(of: calendarStore.selectedDay) { _, day in
                    Task { await remindersStore.ensureReminders(around: day) }
                    // EventKit already fills the new day synchronously. Debounce Google
                    // so rapid swipes / month taps don't stack multi-account network work.
                    googleDayRefreshTask?.cancel()
                    googleDayRefreshTask = Task {
                        try? await Task.sleep(for: .milliseconds(900))
                        guard !Task.isCancelled else { return }
                        await refreshGoogleOverlay()
                    }
                }
                .onChange(of: googleCalendar.isSignedIn) { _, signedIn in
                    if signedIn {
                        startGoogleLiveSyncIfNeeded()
                        Task { await refreshGoogleOverlay() }
                    } else {
                        googleDayRefreshTask?.cancel()
                        googleCalendar.stopLiveSync()
                        calendarStore.clearGoogleOverlay()
                    }
                }
                .onChange(of: googleCalendar.accounts.count) { _, count in
                    if count > 0 {
                        // Restart poller after add/remove so every account is included.
                        googleCalendar.stopLiveSync()
                        startGoogleLiveSyncIfNeeded()
                        Task { await refreshGoogleOverlay() }
                    }
                }
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active:
                calendarStore.reloadHomeScreenWidgets()
                Task {
                    await calendarStore.reloadVisibleDays()
                    await remindersStore.ensureReminders(around: calendarStore.selectedDay)
                    // Only fetch Google when already signed in — never trigger auth UI here.
                    if googleCalendar.isSignedIn {
                        await refreshGoogleOverlay()
                        startGoogleLiveSyncIfNeeded()
                    }
                }
            case .inactive, .background:
                googleCalendar.stopLiveSync()
            @unknown default:
                break
            }
        }
    }

    private func startGoogleLiveSyncIfNeeded() {
        guard GoogleAuthConfig.isConfigured, googleCalendar.isSignedIn else { return }
        googleCalendar.startLiveSync(
            window: { calendarStore.googleSyncWindow },
            onUpdate: { events in
                calendarStore.applyGoogleEvents(events)
            }
        )
    }

    private func refreshGoogleOverlay() async {
        guard googleCalendar.isSignedIn else { return }
        let window = calendarStore.googleSyncWindow
        if let events = await googleCalendar.syncNow(from: window.start, to: window.end) {
            calendarStore.applyGoogleEvents(events)
        }
    }
}
