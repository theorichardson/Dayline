import EventKit
import Foundation

enum RSVPStatus: String, Hashable, CaseIterable {
    case accepted
    case declined
    case tentative
    case needsAction
    case unknown

    init(ekStatus: EKParticipantStatus) {
        switch ekStatus {
        case .accepted: self = .accepted
        case .declined: self = .declined
        case .tentative: self = .tentative
        case .pending: self = .needsAction
        default: self = .unknown
        }
    }

    var googleValue: String {
        switch self {
        case .accepted: return "accepted"
        case .declined: return "declined"
        case .tentative: return "tentative"
        case .needsAction, .unknown: return "needsAction"
        }
    }

    init?(googleValue: String) {
        switch googleValue {
        case "accepted": self = .accepted
        case "declined": self = .declined
        case "tentative": self = .tentative
        case "needsAction": self = .needsAction
        default: return nil
        }
    }

    var title: String {
        switch self {
        case .accepted: return "Yes"
        case .declined: return "No"
        case .tentative: return "Maybe"
        case .needsAction: return "Pending"
        case .unknown: return "Unknown"
        }
    }

    /// Guests list: acceptances, then denials, then unknowns / no reply.
    var guestSortPriority: Int {
        switch self {
        case .accepted: return 0
        case .declined: return 1
        case .tentative, .needsAction, .unknown: return 2
        }
    }

    var statusSymbolName: String {
        switch self {
        case .accepted: return "checkmark.circle.fill"
        case .declined: return "xmark.circle.fill"
        case .tentative: return "questionmark.circle.fill"
        case .needsAction, .unknown: return "questionmark.circle.fill"
        }
    }
}

struct EventAttendee: Identifiable, Hashable {
    let id: String
    let name: String?
    let email: String?
    let status: RSVPStatus
    let isCurrentUser: Bool
    let isOrganizer: Bool

    var displayName: String {
        if let name, !name.isEmpty { return name }
        if let email, !email.isEmpty { return email }
        return "Unknown"
    }

    var initials: String {
        let source = displayName
        let parts = source.split(whereSeparator: { $0 == " " || $0 == "@" })
        let letters = parts.prefix(2).compactMap { $0.first.map(String.init) }
        return letters.joined().uppercased()
    }
}
