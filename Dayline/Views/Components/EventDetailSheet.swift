import SwiftUI

struct EventDetailSheet: View {
    let event: CalendarEvent

    @EnvironmentObject private var calendarStore: CalendarStore
    @EnvironmentObject private var googleCalendar: GoogleCalendarService
    @Environment(\.dismiss) private var dismiss

    @State private var isEditing = false
    @State private var title: String
    @State private var location: String
    @State private var notes: String
    @State private var calendarID: String
    @State private var startDate: Date
    @State private var endDate: Date
    @State private var isAllDay: Bool
    @State private var myStatus: RSVPStatus
    @State private var daylineColor: DaylineEventColor?
    @State private var alerts: [EventAlert]
    @State private var isUpdatingRSVP = false
    @State private var isSaving = false
    @State private var rsvpMessage: String?
    @State private var errorMessage: String?
    @State private var savedTimedStart: Date?
    @State private var savedTimedEnd: Date?
    /// Until the user edits Ends, changing Starts keeps the current duration.
    @State private var hasUserAdjustedEnd = false

    init(event: CalendarEvent) {
        self.event = event
        let editableTitle = event.title == "(No title)" ? "" : event.title
        _title = State(initialValue: editableTitle)
        _location = State(initialValue: event.location ?? "")
        _notes = State(initialValue: event.notes ?? "")
        _calendarID = State(initialValue: event.calendarIdentifier)
        _startDate = State(initialValue: event.startDate)
        _endDate = State(initialValue: Self.editorEndDate(for: event))
        _isAllDay = State(initialValue: event.isAllDay)
        _myStatus = State(initialValue: event.myStatus)
        _daylineColor = State(initialValue: event.daylineColor)
        _alerts = State(initialValue: event.alerts)
    }

    private var canEdit: Bool {
        calendarStore.canUpdateEvent(event)
    }

    var body: some View {
        NavigationStack {
            Form {
                if isEditing {
                    editDetailsSection
                    calendarSection

                    Section("Color") {
                        EventColorPicker(
                            selection: $daylineColor,
                            calendarColor: selectedCalendarColor
                        )
                        .listRowInsets(EdgeInsets(top: 10, leading: 16, bottom: 10, trailing: 16))
                    }

                    EventAlertPicker(
                        alerts: $alerts,
                        isAllDay: isAllDay,
                        isEditable: true
                    )

                    Section {
                        TextField("Location", text: $location)
                        TextField("Notes", text: $notes, axis: .vertical)
                            .lineLimit(3...6)
                    }
                } else {
                    readOnlyDetailsSection

                    if let location = event.location, !location.isEmpty {
                        Section {
                            LabeledContent("Location") {
                                Text(location)
                                    .multilineTextAlignment(.trailing)
                            }
                        }
                    }

                    EventAlertPicker(
                        alerts: .constant(event.alerts),
                        isAllDay: event.isAllDay,
                        isEditable: false
                    )
                }

                if event.canRSVP {
                    rsvpSection
                }

                if !event.attendees.isEmpty {
                    Section("Guests · \(event.attendees.count)") {
                        ForEach(sortedGuests) { attendee in
                            AttendeeRowView(attendee: attendee)
                        }
                    }
                }

                if !isEditing, let notes = event.notes, !notes.isEmpty {
                    Section("Notes") {
                        Text(notes)
                    }
                }

                if let errorMessage {
                    Section {
                        Text(errorMessage)
                            .foregroundStyle(.red)
                            .font(.footnote)
                    }
                }
            }
            .navigationTitle(isEditing ? "Edit Event" : event.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if isEditing {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { cancelEditing() }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save") {
                            Task { await save() }
                        }
                        .fontWeight(.semibold)
                        .disabled(isSaving || !isDirty)
                    }
                } else {
                    if canEdit {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Done") { dismiss() }
                        }
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Edit") { isEditing = true }
                        }
                    } else {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") { dismiss() }
                        }
                    }
                }
            }
            .onChange(of: daylineColor) { _, newValue in
                guard isEditing else { return }
                calendarStore.updateDaylineColor(for: event, color: newValue)
            }
        }
    }

    @ViewBuilder
    private var editDetailsSection: some View {
        Section {
            TextField("Add title", text: $title)
                .textInputAutocapitalization(.sentences)

            Toggle("All-day", isOn: allDayBinding)

            DatePicker(
                "Starts",
                selection: startDateBinding,
                displayedComponents: datePickerComponents
            )
            DatePicker(
                "Ends",
                selection: endDateBinding,
                displayedComponents: datePickerComponents
            )
        }
    }

    @ViewBuilder
    private var calendarSection: some View {
        if event.canChangeCalendar, !calendarStore.writableCalendars.isEmpty {
            Section("Calendar") {
                Picker("Calendar", selection: $calendarID) {
                    // Keep the current calendar visible even if it became read-only.
                    if !calendarStore.writableCalendars.contains(where: { $0.id == calendarID }) {
                        HStack {
                            Circle()
                                .fill(event.calendarColor)
                                .frame(width: 8, height: 8)
                            Text(event.calendarTitle)
                        }
                        .tag(calendarID)
                    }
                    ForEach(calendarStore.writableCalendars) { calendar in
                        HStack {
                            Circle()
                                .fill(calendar.color)
                                .frame(width: 8, height: 8)
                            Text("\(calendar.title) · \(calendar.sourceName)")
                        }
                        .tag(calendar.id)
                    }
                }
                .labelsHidden()
            }
        } else {
            Section("Calendar") {
                HStack(spacing: 8) {
                    Circle()
                        .fill(daylineColor?.color ?? event.calendarColor)
                        .frame(width: 8, height: 8)
                    Text(event.calendarTitle)
                }
            }
        }
    }

    private var readOnlyDetailsSection: some View {
        Section {
            if event.isAllDay {
                LabeledContent("Starts") {
                    Text(allDayDateLabel(event.startDate))
                        .multilineTextAlignment(.trailing)
                }
                LabeledContent("Ends") {
                    Text(allDayDateLabel(event.inclusiveAllDayEndDate()))
                        .multilineTextAlignment(.trailing)
                }
            } else {
                LabeledContent("Day") {
                    Text(dayLabel)
                        .multilineTextAlignment(.trailing)
                }

                LabeledContent("Time") {
                    Text(timeLabel)
                        .multilineTextAlignment(.trailing)
                }
            }

            LabeledContent("Calendar") {
                HStack(spacing: 8) {
                    Circle()
                        .fill(event.displayColor)
                        .frame(width: 8, height: 8)
                    Text(event.calendarTitle)
                }
            }
        }
    }

    @ViewBuilder
    private var rsvpSection: some View {
        Section {
            RSVPPicker(
                current: myStatus,
                isEditable: isEditing,
                isBusy: isUpdatingRSVP
            ) { status in
                Task { await respond(status) }
            }

            if isEditing {
                if !GoogleAuthConfig.isConfigured {
                    Text("Add a Google OAuth iOS client ID in GoogleAuthConfig.swift to enable RSVP sync.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } else if !googleCalendar.isSignedIn {
                    Button("Sign in with Google to RSVP") {
                        Task {
                            do {
                                try await googleCalendar.addAccount()
                            } catch {
                                rsvpMessage = error.localizedDescription
                            }
                        }
                    }
                } else if let owner = event.googleAccountEmail,
                          !googleCalendar.accounts.contains(where: {
                              $0.email.lowercased() == owner.lowercased()
                          }) {
                    Text("This invite belongs to \(owner). Add that Google account to RSVP.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Button("Add Google account…") {
                        Task {
                            do {
                                try await googleCalendar.addAccount()
                            } catch {
                                rsvpMessage = error.localizedDescription
                            }
                        }
                    }
                }

                if let rsvpMessage {
                    Text(rsvpMessage)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private var datePickerComponents: DatePickerComponents {
        isAllDay ? [.date] : [.date, .hourAndMinute]
    }

    private var startDateBinding: Binding<Date> {
        Binding(
            get: { startDate },
            set: { newStart in
                applyMovedStart(newStart, preservingDuration: !hasUserAdjustedEnd)
            }
        )
    }

    private var endDateBinding: Binding<Date> {
        Binding(
            get: { endDate },
            set: { newEnd in
                hasUserAdjustedEnd = true
                if isAllDay {
                    let calendar = Calendar.current
                    endDate = max(calendar.startOfDay(for: newEnd), calendar.startOfDay(for: startDate))
                } else {
                    endDate = max(newEnd, startDate.addingTimeInterval(EventDraft.minimumDuration))
                }
            }
        )
    }

    private var allDayBinding: Binding<Bool> {
        Binding(
            get: { isAllDay },
            set: { setAllDay($0) }
        )
    }

    /// Move start (and end when linked) in one update so Ends never briefly precedes Starts.
    private func applyMovedStart(_ newStart: Date, preservingDuration: Bool) {
        let calendar = Calendar.current
        if isAllDay {
            let start = calendar.startOfDay(for: newStart)
            let daySpan = calendar.dateComponents(
                [.day],
                from: calendar.startOfDay(for: startDate),
                to: calendar.startOfDay(for: endDate)
            ).day ?? 0
            startDate = start
            endDate = preservingDuration
                ? (calendar.date(byAdding: .day, value: daySpan, to: start) ?? start)
                : max(calendar.startOfDay(for: endDate), start)
            return
        }

        if preservingDuration {
            let duration = max(endDate.timeIntervalSince(startDate), EventDraft.minimumDuration)
            startDate = newStart
            endDate = newStart.addingTimeInterval(duration)
            return
        }

        if endDate < newStart {
            startDate = newStart
            endDate = newStart.addingTimeInterval(EventDraft.defaultDuration)
        } else {
            startDate = newStart
        }
    }

    private var selectedCalendarColor: Color {
        if let match = calendarStore.writableCalendars.first(where: { $0.id == calendarID }) {
            return match.color
        }
        return event.calendarColor
    }

    private var isDirty: Bool {
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let originalTitle = event.title == "(No title)" ? "" : event.title
        let originalEnd = Self.editorEndDate(for: event)
        let originalLocation = event.location ?? ""
        let originalNotes = event.notes ?? ""

        return trimmedTitle != originalTitle
            || isAllDay != event.isAllDay
            || !Self.isSameMoment(startDate, event.startDate, allDay: isAllDay)
            || !Self.isSameMoment(endDate, originalEnd, allDay: isAllDay)
            || (event.canChangeCalendar && calendarID != event.calendarIdentifier)
            || location != originalLocation
            || notes != originalNotes
            || alerts != event.alerts
    }

    private var sortedGuests: [EventAttendee] {
        event.attendees
            .map(displayedAttendee)
            .sorted { lhs, rhs in
                let left = lhs.status.guestSortPriority
                let right = rhs.status.guestSortPriority
                if left != right { return left < right }
                return lhs.displayName.localizedCaseInsensitiveCompare(rhs.displayName) == .orderedAscending
            }
    }

    private func displayedAttendee(_ attendee: EventAttendee) -> EventAttendee {
        guard attendee.isCurrentUser else { return attendee }
        return EventAttendee(
            id: attendee.id,
            name: attendee.name,
            email: attendee.email,
            status: myStatus,
            isCurrentUser: true,
            isOrganizer: attendee.isOrganizer
        )
    }

    private func cancelEditing() {
        isEditing = false
        if daylineColor != event.daylineColor {
            calendarStore.updateDaylineColor(for: event, color: event.daylineColor)
        }
        resetFromEvent()
        errorMessage = nil
    }

    private func resetFromEvent() {
        title = event.title == "(No title)" ? "" : event.title
        location = event.location ?? ""
        notes = event.notes ?? ""
        calendarID = event.calendarIdentifier
        startDate = event.startDate
        endDate = Self.editorEndDate(for: event)
        isAllDay = event.isAllDay
        daylineColor = event.daylineColor
        alerts = event.alerts
        savedTimedStart = nil
        savedTimedEnd = nil
        hasUserAdjustedEnd = false
    }

    private func setAllDay(_ allDay: Bool) {
        let calendar = Calendar.current
        if allDay {
            if !isAllDay {
                savedTimedStart = startDate
                savedTimedEnd = endDate
            }
            let start = calendar.startOfDay(for: startDate)
            let end = max(calendar.startOfDay(for: endDate), start)
            startDate = start
            endDate = end
            isAllDay = true
            alerts = EventAlert.defaults(isAllDay: true)
            return
        }

        let startDay = calendar.startOfDay(for: startDate)
        let endDay = calendar.startOfDay(for: endDate)
        let restoredStart: Date
        let restoredEnd: Date

        if let savedTimedStart, let savedTimedEnd {
            let startTime = calendar.dateComponents([.hour, .minute, .second], from: savedTimedStart)
            let endTime = calendar.dateComponents([.hour, .minute, .second], from: savedTimedEnd)
            restoredStart = calendar.date(byAdding: startTime, to: startDay)
                ?? startDay.addingTimeInterval(9 * 3600)
            let candidateEnd = calendar.date(byAdding: endTime, to: endDay)
                ?? restoredStart.addingTimeInterval(EventDraft.defaultDuration)
            restoredEnd = max(candidateEnd, restoredStart.addingTimeInterval(EventDraft.minimumDuration))
        } else {
            restoredStart = EventDraft.defaultStart(for: startDay)
            restoredEnd = restoredStart.addingTimeInterval(EventDraft.defaultDuration)
        }

        startDate = restoredStart
        endDate = restoredEnd
        isAllDay = false
        alerts = EventAlert.defaults(isAllDay: false)
    }

    private func save() async {
        isSaving = true
        errorMessage = nil
        defer { isSaving = false }

        do {
            _ = try calendarStore.updateEvent(
                eventIdentifier: event.eventIdentifier,
                title: title,
                startDate: startDate,
                endDate: endDate,
                isAllDay: isAllDay,
                calendarIdentifier: event.canChangeCalendar ? calendarID : event.calendarIdentifier,
                location: location.isEmpty ? nil : location,
                notes: notes.isEmpty ? nil : notes,
                daylineColor: daylineColor,
                alerts: alerts
            )
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func respond(_ status: RSVPStatus) async {
        isUpdatingRSVP = true
        rsvpMessage = nil
        defer { isUpdatingRSVP = false }

        do {
            let updated = try await googleCalendar.setRSVP(
                googleCalendarId: event.googleCalendarId,
                googleEventId: event.googleEventId,
                googleAccountEmail: event.googleAccountEmail,
                iCalUID: event.externalIdentifier,
                startDate: event.startDate,
                title: event.title,
                status: status
            )
            myStatus = updated
            calendarStore.updateLocalRSVP(eventIdentifier: event.eventIdentifier, status: updated)
            rsvpMessage = "Response saved to Google Calendar."
        } catch {
            if let googleError = error as? GoogleCalendarError,
               case .eventNotFound = googleError,
               googleCalendar.isSignedIn {
                rsvpMessage = "Couldn't find this event. Try Add Google account… if it belongs to another inbox."
            } else {
                rsvpMessage = error.localizedDescription
            }
        }
    }

    private var dayLabel: String {
        let calendar = Calendar.current
        if calendar.isDate(event.startDate, inSameDayAs: event.endDate) {
            return event.startDate.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
        }

        let start = event.startDate.formatted(.dateTime.month(.abbreviated).day())
        let end = event.endDate.formatted(.dateTime.month(.abbreviated).day())
        return "\(start) – \(end)"
    }

    private var timeLabel: String {
        let start = event.startDate.formatted(.dateTime.hour().minute())
        let end = event.endDate.formatted(.dateTime.hour().minute())
        return "\(start) – \(end)"
    }

    private func allDayDateLabel(_ date: Date) -> String {
        date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
    }

    /// EventKit all-day ends are exclusive; the editor uses inclusive calendar days.
    private static func editorEndDate(for event: CalendarEvent) -> Date {
        guard event.isAllDay else { return event.endDate }
        return event.inclusiveAllDayEndDate()
    }

    private static func isSameMoment(_ lhs: Date, _ rhs: Date, allDay: Bool) -> Bool {
        let calendar = Calendar.current
        if allDay {
            return calendar.isDate(lhs, inSameDayAs: rhs)
        }
        return abs(lhs.timeIntervalSince(rhs)) < 1
    }
}
