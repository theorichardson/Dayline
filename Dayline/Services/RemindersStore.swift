import EventKit
import Foundation
import SwiftUI
import UIKit

@MainActor
final class RemindersStore: ObservableObject {
    @Published private(set) var authorizationStatus: EKAuthorizationStatus
    @Published private(set) var remindersByDay: [Date: [ReminderItem]] = [:]
    @Published private(set) var lastErrorMessage: String?

    private let eventStore = EKEventStore()
    private nonisolated(unsafe) var changeObserver: NSObjectProtocol?
    private var loadGeneration = 0
    private var anchorDay: Date

    init(selectedDay: Date = Date()) {
        self.anchorDay = Calendar.current.startOfDay(for: selectedDay)
        authorizationStatus = Self.currentAuthorizationStatus()
        observeStoreChanges()
        if hasAccess {
            Task { await ensureReminders(around: self.anchorDay) }
        }
    }

    nonisolated deinit {
        if let changeObserver {
            NotificationCenter.default.removeObserver(changeObserver)
        }
    }

    var hasAccess: Bool {
        switch authorizationStatus {
        case .fullAccess, .authorized:
            return true
        default:
            return false
        }
    }

    var canRequestAccess: Bool {
        authorizationStatus == .notDetermined
    }

    func reminders(for day: Date) -> [ReminderItem] {
        let key = Calendar.current.startOfDay(for: day)
        return remindersByDay[key] ?? []
    }

    /// Soft prompt — never blocks calendar UI. Safe to call repeatedly.
    func requestAccessIfNeeded() async {
        authorizationStatus = Self.currentAuthorizationStatus()
        guard authorizationStatus == .notDetermined else {
            if hasAccess {
                await ensureReminders(around: anchorDay)
            }
            return
        }

        do {
            let granted = try await eventStore.requestFullAccessToReminders()
            authorizationStatus = Self.currentAuthorizationStatus()
            if granted {
                await ensureReminders(around: anchorDay)
            }
        } catch {
            authorizationStatus = Self.currentAuthorizationStatus()
            lastErrorMessage = error.localizedDescription
        }
    }

    func ensureReminders(around day: Date) async {
        let center = Calendar.current.startOfDay(for: day)
        anchorDay = center

        guard hasAccess else {
            remindersByDay = [:]
            return
        }

        let calendar = Calendar.current
        loadGeneration += 1
        let generation = loadGeneration

        var next: [Date: [ReminderItem]] = [:]
        for offset in -2...2 {
            guard let target = calendar.date(byAdding: .day, value: offset, to: center) else { continue }
            next[target] = await fetchReminders(for: target)
            guard generation == loadGeneration else { return }
        }

        if remindersByDay != next {
            remindersByDay = next
        }
    }

    func toggleComplete(_ reminder: ReminderItem) async {
        guard hasAccess else { return }
        lastErrorMessage = nil

        let newCompleted = !reminder.isCompleted
        // Optimistic update so the checkbox feels immediate and stays tappable.
        updateCompletionInCache(reminder, isCompleted: newCompleted)

        guard let ekReminder = eventStore.calendarItem(withIdentifier: reminder.calendarItemIdentifier) as? EKReminder else {
            await ensureReminders(around: anchorDay)
            lastErrorMessage = "Couldn’t find that reminder."
            return
        }

        ekReminder.isCompleted = newCompleted
        ekReminder.completionDate = newCompleted ? Date() : nil

        do {
            try eventStore.save(ekReminder, commit: true)
        } catch {
            lastErrorMessage = error.localizedDescription
            await ensureReminders(around: anchorDay)
        }
    }

    /// Opens the reminder in Apple Reminders when possible; otherwise the Reminders app.
    func openInRemindersApp(_ reminder: ReminderItem) {
        let encoded = reminder.calendarItemIdentifier
            .addingPercentEncoding(withAllowedCharacters: .urlPathAllowed)
            ?? reminder.calendarItemIdentifier
        let candidates = [
            URL(string: "x-apple-reminderkit://REMCDReminder/\(encoded)"),
            URL(string: "x-apple-reminderkit://"),
            URL(string: "reminders://"),
        ].compactMap { $0 }

        for url in candidates {
            if UIApplication.shared.canOpenURL(url) {
                UIApplication.shared.open(url)
                return
            }
        }

        if let fallback = URL(string: "x-apple-reminderkit://") {
            UIApplication.shared.open(fallback)
        }
    }

    private func fetchReminders(for day: Date) async -> [ReminderItem] {
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: day)
        guard let end = calendar.date(byAdding: .day, value: 1, to: start) else { return [] }

        // Incomplete due that day.
        let incompletePredicate = eventStore.predicateForIncompleteReminders(
            withDueDateStarting: start,
            ending: end,
            calendars: nil
        )
        // Completed with a completion date near that day — then keep those still due on `day`
        // so checked-off reminders stay visible and can be unchecked.
        let completedStart = calendar.date(byAdding: .day, value: -30, to: start) ?? start
        let completedPredicate = eventStore.predicateForCompletedReminders(
            withCompletionDateStarting: completedStart,
            ending: end,
            calendars: nil
        )

        async let incompleteEK = fetchEKReminders(matching: incompletePredicate)
        async let completedEK = fetchEKReminders(matching: completedPredicate)

        let incomplete = await incompleteEK
        let completed = await completedEK

        var seen = Set<String>()
        var items: [ReminderItem] = []
        for ek in incomplete + completed {
            let item = ReminderItem(ekReminder: ek)
            guard let due = item.dueDate, calendar.isDate(due, inSameDayAs: start) else { continue }
            guard seen.insert(item.id).inserted else { continue }
            items.append(item)
        }

        return items.sorted { lhs, rhs in
            // Incomplete first, then by due time / title.
            if lhs.isCompleted != rhs.isCompleted {
                return !lhs.isCompleted && rhs.isCompleted
            }
            switch (lhs.dueDate, rhs.dueDate) {
            case let (l?, r?):
                if lhs.hasDueTime != rhs.hasDueTime {
                    return lhs.hasDueTime && !rhs.hasDueTime
                }
                return l < r
            case (_?, nil):
                return true
            case (nil, _?):
                return false
            case (nil, nil):
                return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
            }
        }
    }

    private func fetchEKReminders(matching predicate: NSPredicate) async -> [EKReminder] {
        await withCheckedContinuation { continuation in
            eventStore.fetchReminders(matching: predicate) { reminders in
                continuation.resume(returning: reminders ?? [])
            }
        }
    }

    private func updateCompletionInCache(_ reminder: ReminderItem, isCompleted: Bool) {
        var updated = remindersByDay
        var didChange = false
        for (day, items) in remindersByDay {
            guard let index = items.firstIndex(where: { $0.id == reminder.id }) else { continue }
            var nextItems = items
            nextItems[index].isCompleted = isCompleted
            updated[day] = nextItems
            didChange = true
        }
        if didChange {
            remindersByDay = updated
        }
    }

    private func observeStoreChanges() {
        changeObserver = NotificationCenter.default.addObserver(
            forName: .EKEventStoreChanged,
            object: eventStore,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.hasAccess else { return }
                await self.ensureReminders(around: self.anchorDay)
            }
        }
    }

    private static func currentAuthorizationStatus() -> EKAuthorizationStatus {
        EKEventStore.authorizationStatus(for: .reminder)
    }
}
