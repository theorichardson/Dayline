import SwiftUI

struct CreateEventSheet: View {
    @ObservedObject var draftSession: DraftSession
    let initialDraft: EventDraft

    @EnvironmentObject private var calendarStore: CalendarStore

    @State private var working: EventDraft
    @State private var title: String = ""
    @State private var location: String = ""
    @State private var notes: String = ""
    @State private var calendarID: String?
    @State private var errorMessage: String?
    @State private var isSaving = false

    init(draftSession: DraftSession, initialDraft: EventDraft) {
        self.draftSession = draftSession
        self.initialDraft = initialDraft
        _working = State(initialValue: initialDraft)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Add title", text: $title)
                        .textInputAutocapitalization(.sentences)

                    DatePicker("Starts", selection: $working.startDate, displayedComponents: [.date, .hourAndMinute])
                    DatePicker(
                        "Ends",
                        selection: $working.endDate,
                        in: working.startDate...,
                        displayedComponents: [.date, .hourAndMinute]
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
            .onChange(of: draftSession.draft) { _, newValue in
                // Keep sheet fields in sync when the timeline resizes the draft.
                guard let newValue, newValue.id == working.id else { return }
                if newValue.startDate != working.startDate || newValue.endDate != working.endDate {
                    working = newValue
                }
            }
        }
    }

    private var preferredCalendarID: String? {
        let calendars = calendarStore.writableCalendars
        if let google = calendars.first(where: {
            $0.sourceName.localizedCaseInsensitiveContains("google")
                || $0.sourceName.localizedCaseInsensitiveContains("gmail")
                || $0.title.localizedCaseInsensitiveContains("gmail")
        }) {
            return google.id
        }
        return calendars.first?.id
    }

    private func save() async {
        isSaving = true
        errorMessage = nil
        defer { isSaving = false }

        do {
            _ = try calendarStore.createEvent(
                title: title,
                startDate: working.startDate,
                endDate: working.endDate,
                calendarIdentifier: calendarID,
                location: location.isEmpty ? nil : location,
                notes: notes.isEmpty ? nil : notes
            )
            draftSession.clear()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
