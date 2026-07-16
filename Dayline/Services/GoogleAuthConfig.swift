import Foundation

enum GoogleAuthConfig {
    /// Set this to your iOS OAuth client ID from Google Cloud Console
    /// (APIs & Services → Credentials → Create Credentials → OAuth client ID → iOS).
    /// Also add the reversed client ID as a URL scheme (see README).
    /// Required for RSVP writes and live Google Calendar polling.
    static let clientID = "579489199206-c6kmb9u6kuntv4pdagq70recrn1bqki6.apps.googleusercontent.com"

    static var isConfigured: Bool {
        !clientID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    static var reversedClientID: String? {
        guard isConfigured else { return nil }
        let parts = clientID.split(separator: ".")
        guard parts.count >= 3 else { return nil }
        return parts.reversed().joined(separator: ".")
    }

    /// Read/write events on calendars.
    static let calendarEventsScope = "https://www.googleapis.com/auth/calendar.events"

    /// Read calendar list + event feeds (needed for live sync across calendars).
    static let calendarReadonlyScope = "https://www.googleapis.com/auth/calendar.readonly"

    static var signInScopes: [String] {
        [calendarEventsScope, calendarReadonlyScope]
    }
}
