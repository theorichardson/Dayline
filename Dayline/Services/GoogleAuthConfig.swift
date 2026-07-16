import Foundation

enum GoogleAuthConfig {
    /// Set this to your iOS OAuth client ID from Google Cloud Console
    /// (APIs & Services → Credentials → Create Credentials → OAuth client ID → iOS).
    /// Also add the reversed client ID as a URL scheme (see README).
    static let clientID = ""

    static var isConfigured: Bool {
        !clientID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    static var reversedClientID: String? {
        guard isConfigured else { return nil }
        let parts = clientID.split(separator: ".")
        guard parts.count >= 3 else { return nil }
        return parts.reversed().joined(separator: ".")
    }

    static let calendarEventsScope = "https://www.googleapis.com/auth/calendar.events"
}
