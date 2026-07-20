import EventKit
import Foundation
import SwiftUI

/// An Apple Reminder due on a given day (shown in the all-day strip).
struct ReminderItem: Identifiable, Equatable, Hashable {
    let id: String
    let calendarItemIdentifier: String
    let title: String
    let dueDate: Date?
    /// True when the reminder has a due time (not date-only).
    let hasDueTime: Bool
    let listTitle: String
    let listColor: Color
    var isCompleted: Bool

    init(ekReminder: EKReminder) {
        id = ekReminder.calendarItemIdentifier
        calendarItemIdentifier = ekReminder.calendarItemIdentifier
        title = ekReminder.title?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
            ?? "Untitled Reminder"
        listTitle = ekReminder.calendar?.title ?? "Reminders"
        if let cgColor = ekReminder.calendar?.cgColor {
            listColor = Color(cgColor: cgColor)
        } else {
            listColor = ReminderItem.accentOrange
        }
        isCompleted = ekReminder.isCompleted

        if let components = ekReminder.dueDateComponents {
            dueDate = Calendar.current.date(from: components)
            hasDueTime = components.hour != nil || components.minute != nil
        } else {
            dueDate = nil
            hasDueTime = false
        }
    }

    /// Apple Reminders orange.
    static let accentOrange = Color(red: 1.0, green: 0.584, blue: 0.0)
}

private extension String {
    var nilIfEmpty: String? {
        isEmpty ? nil : self
    }
}
