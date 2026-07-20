import Foundation

/// Persists per-event Dayline colors in UserDefaults (app-local only).
@MainActor
final class LocalEventColorStore: ObservableObject {
    static let shared = LocalEventColorStore()

    /// Bumps whenever colors change so views can refresh.
    @Published private(set) var revision = 0

    private let defaultsKey = "dayline.localEventColors"
    private var colorsByKey: [String: String]

    private init() {
        colorsByKey = UserDefaults.standard.dictionary(forKey: defaultsKey) as? [String: String] ?? [:]
    }

    func color(for event: CalendarEvent) -> DaylineEventColor? {
        for key in lookupKeys(for: event) {
            if let raw = colorsByKey[key], let color = DaylineEventColor(rawValue: raw) {
                return color
            }
        }
        return nil
    }

    func setColor(_ color: DaylineEventColor?, for event: CalendarEvent) {
        let keys = lookupKeys(for: event)
        guard !keys.isEmpty else { return }

        if let color {
            for key in keys {
                colorsByKey[key] = color.rawValue
            }
        } else {
            for key in keys {
                colorsByKey.removeValue(forKey: key)
            }
        }
        persist()
    }

    func setColor(_ color: DaylineEventColor?, eventIdentifier: String, externalIdentifier: String?) {
        var keys = [eventIdentifier]
        if let externalIdentifier, !externalIdentifier.isEmpty {
            keys.append("ext:\(externalIdentifier)")
        }
        if let color {
            for key in keys {
                colorsByKey[key] = color.rawValue
            }
        } else {
            for key in keys {
                colorsByKey.removeValue(forKey: key)
            }
        }
        persist()
    }

    private func lookupKeys(for event: CalendarEvent) -> [String] {
        var keys: [String] = [event.eventIdentifier, event.id]
        if let external = event.externalIdentifier, !external.isEmpty {
            keys.append("ext:\(external)")
        }
        if let googleId = event.googleEventId, !googleId.isEmpty {
            keys.append("gcal:\(googleId)")
        }
        return Array(Set(keys))
    }

    private func persist() {
        UserDefaults.standard.set(colorsByKey, forKey: defaultsKey)
        revision += 1
    }
}
