import SwiftUI

struct CreateEventSheet: View {
    @ObservedObject var draftSession: DraftSession
    let initialDraft: EventDraft

    @EnvironmentObject private var calendarStore: CalendarStore
    @AppStorage("dayline.lastChosenCalendarID") private var lastChosenCalendarID = ""

    @State private var working: EventDraft
    @State private var title: String = ""
    @State private var location: String = ""
    @State private var notes: String = ""
    @State private var calendarID: String?
    @State private var daylineColor: DaylineEventColor?
    @State private var alerts: [EventAlert]
    @State private var errorMessage: String?
    @State private var isSaving = false
    @State private var savedTimedStart: Date?
    @State private var savedTimedEnd: Date?

    init(draftSession: DraftSession, initialDraft: EventDraft) {
        self.draftSession = draftSession
        self.initialDraft = initialDraft
        _working = State(initialValue: initialDraft)
        _alerts = State(initialValue: EventAlert.defaults(isAllDay: initialDraft.isAllDay))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Add title", text: $title)
                        .textInputAutocapitalization(.sentences)

                    Toggle("All-day", isOn: allDayBinding)

                    DatePicker(
                        "Starts",
                        selection: $working.startDate,
                        displayedComponents: datePickerComponents
                    )
                    DatePicker(
                        "Ends",
                        selection: $working.endDate,
                        in: working.startDate...,
                        displayedComponents: datePickerComponents
                    )
                }

                if !calendarStore.writableCalendars.isEmpty {
                    Section("Calendar") {
                        Picker("Calendar", selection: Binding(
                            get: { calendarID ?? calendarStore.writableCalendars.first?.id ?? "" },
                            set: { calendarID = $0 }
                        )) {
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
                }

                Section("Color") {
                    EventColorPicker(
                        selection: $daylineColor,
                        calendarColor: selectedCalendarColor
                    )
                }

                EventAlertPicker(alerts: $alerts, isAllDay: working.isAllDay)

                Section {
                    TextField("Location", text: $location)
                    TextField("Notes", text: $notes, axis: .vertical)
                        .lineLimit(3...6)
                }

                if let errorMessage {
                    Section {
                        Text(errorMessage)
                            .foregroundStyle(.red)
                            .font(.footnote)
                    }
                }
            }
            .navigationTitle("New Event")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { draftSession.clear() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        Task { await save() }
                    }
                    .fontWeight(.semibold)
                    .disabled(isSaving)
                }
            }
            .onAppear {
                if calendarID == nil {
                    calendarID = preferredCalendarID
                }
            }
            .onChange(of: working) { _, newValue in
                draftSession.update(newValue)
            }
            .onChange(of: working.startDate) { _, newStart in
                if working.endDate < newStart {
                    working.endDate = working.isAllDay
                        ? Calendar.current.startOfDay(for: newStart)
                        : newStart.addingTimeInterval(30 * 60)
                }
            }
            .onChange(of: draftSession.draft) { _, newValue in
                // Keep sheet fields in sync when the timeline resizes the draft.
                guard let newValue, newValue.id == working.id else { return }
                if newValue.startDate != working.startDate
                    || newValue.endDate != working.endDate
                    || newValue.isAllDay != working.isAllDay {
                    working = newValue
                }
            }
        }
    }

    private var datePickerComponents: DatePickerComponents {
        working.isAllDay ? [.date] : [.date, .hourAndMinute]
    }

    private var allDayBinding: Binding<Bool> {
        Binding(
            get: { working.isAllDay },
            set: { setAllDay($0) }
        )
    }

    private var preferredCalendarID: String? {
        let calendars = calendarStore.writableCalendars
        if !lastChosenCalendarID.isEmpty,
           calendars.contains(where: { $0.id == lastChosenCalendarID }) {
            return lastChosenCalendarID
        }
        if let google = calendars.first(where: {
            $0.sourceName.localizedCaseInsensitiveContains("google")
                || $0.sourceName.localizedCaseInsensitiveContains("gmail")
                || $0.title.localizedCaseInsensitiveContains("gmail")
        }) {
            return google.id
        }
        return calendars.first?.id
    }

    private var selectedCalendarColor: Color {
        let id = calendarID ?? preferredCalendarID
        return calendarStore.writableCalendars.first(where: { $0.id == id })?.color
            ?? Color.accentColor
    }

    private func setAllDay(_ allDay: Bool) {
        let calendar = Calendar.current
        if allDay {
            if !working.isAllDay {
                savedTimedStart = working.startDate
                savedTimedEnd = working.endDate
            }
            let start = calendar.startOfDay(for: working.startDate)
            let end = max(calendar.startOfDay(for: working.endDate), start)
            working = working.updating(startDate: start, endDate: end, isAllDay: true)
            alerts = EventAlert.defaults(isAllDay: true)
            return
        }

        let startDay = calendar.startOfDay(for: working.startDate)
        let endDay = calendar.startOfDay(for: working.endDate)
        let restoredStart: Date
        let restoredEnd: Date

        if let savedTimedStart, let savedTimedEnd {
            let startTime = calendar.dateComponents([.hour, .minute, .second], from: savedTimedStart)
            let endTime = calendar.dateComponents([.hour, .minute, .second], from: savedTimedEnd)
            restoredStart = calendar.date(byAdding: startTime, to: startDay)
                ?? startDay.addingTimeInterval(9 * 3600)
            let candidateEnd = calendar.date(byAdding: endTime, to: endDay)
                ?? restoredStart.addingTimeInterval(30 * 60)
            restoredEnd = max(candidateEnd, restoredStart.addingTimeInterval(30 * 60))
        } else {
            restoredStart = EventDraft.defaultStart(for: startDay)
            restoredEnd = restoredStart.addingTimeInterval(30 * 60)
        }

        working = working.updating(
            startDate: restoredStart,
            endDate: restoredEnd,
            isAllDay: false
        )
        alerts = EventAlert.defaults(isAllDay: false)
    }

    private func save() async {
        isSaving = true
        errorMessage = nil
        defer { isSaving = false }

        do {
            let savedCalendarID = calendarID ?? preferredCalendarID
            _ = try calendarStore.createEvent(
                title: title,
                startDate: working.startDate,
                endDate: working.endDate,
                isAllDay: working.isAllDay,
                calendarIdentifier: savedCalendarID,
                location: location.isEmpty ? nil : location,
                notes: notes.isEmpty ? nil : notes,
                daylineColor: daylineColor,
                alerts: alerts
            )
            if let savedCalendarID {
                lastChosenCalendarID = savedCalendarID
            }
            draftSession.clear()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
