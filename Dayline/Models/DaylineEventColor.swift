import SwiftUI

/// Dayline-only event colors (do not sync to Google / EventKit).
enum DaylineEventColor: String, CaseIterable, Identifiable, Hashable {
    case lavender
    case sage
    case grape
    case flamingo
    case banana
    case tangerine
    case peacock
    case graphite
    case blueberry
    case basil
    case tomato

    var id: String { rawValue }

    /// Approximate Google Calendar classic palette so “Banana” matches familiar yellow blocks.
    var color: Color {
        switch self {
        case .lavender: Color(red: 0.475, green: 0.525, blue: 0.796)
        case .sage: Color(red: 0.200, green: 0.714, blue: 0.475)
        case .grape: Color(red: 0.557, green: 0.141, blue: 0.667)
        case .flamingo: Color(red: 0.902, green: 0.486, blue: 0.451)
        case .banana: Color(red: 0.965, green: 0.749, blue: 0.149)
        case .tangerine: Color(red: 0.957, green: 0.318, blue: 0.118)
        case .peacock: Color(red: 0.012, green: 0.608, blue: 0.898)
        case .graphite: Color(red: 0.380, green: 0.380, blue: 0.380)
        case .blueberry: Color(red: 0.247, green: 0.318, blue: 0.710)
        case .basil: Color(red: 0.043, green: 0.502, blue: 0.263)
        case .tomato: Color(red: 0.835, green: 0.000, blue: 0.000)
        }
    }

    var accessibilityName: String {
        switch self {
        case .lavender: "Lavender"
        case .sage: "Sage"
        case .grape: "Grape"
        case .flamingo: "Flamingo"
        case .banana: "Banana"
        case .tangerine: "Tangerine"
        case .peacock: "Peacock"
        case .graphite: "Graphite"
        case .blueberry: "Blueberry"
        case .basil: "Basil"
        case .tomato: "Tomato"
        }
    }
}
