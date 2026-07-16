import GoogleSignIn
import SwiftUI

@main
struct DaylineApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var calendarStore = CalendarStore()
    @StateObject private var googleCalendar = GoogleCalendarService()
    @StateObject private var draftSession = DraftSession()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(calendarStore)
                .environmentObject(googleCalendar)
                .environmentObject(draftSession)
                .onOpenURL { url in
                    GIDSignIn.sharedInstance.handle(url)
                }
                .onAppear {
                    calendarStore.reloadHomeScreenWidgets()
                }
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            calendarStore.reloadHomeScreenWidgets()
        }
    }
}
