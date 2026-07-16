import SwiftUI

struct EventDetailSheet: View {
    let event: CalendarEvent

    @EnvironmentObject private var calendarStore: CalendarStore
    @EnvironmentObject private var googleCalendar: GoogleCalendarService
    @Environment(\.dismiss) private var dismiss

    @State private var myStatus: RSVPStatus
    @State private var isUpdatingRSVP = false
    @State private var rsvpMessage: String?

    init(event: CalendarEvent) {
        self.event = event
        _myStatus = State(initialValue: event.myStatus)
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    LabeledContent("Day") {
                        Text(dayLabel)
                            .multilineTextAlignment(.trailing)
                    }

                    LabeledContent("Time") {
                        Text(timeLabel)
                            .multilineTextAlignment(.trailing)
                    }

                    LabeledContent("Calendar") {
                        HStack(spacing: 8) {
                            Circle()
                                .fill(event.calendarColor)
                                .frame(width: 8, height: 8)
                            Text(event.calendarTitle)
                        }
                    }

                    if let location = event.location, !location.isEmpty {
                        LabeledContent("Location") {
                            Text(location)
                                .multilineTextAlignment(.trailing)
                        }
                    }
                }

                if event.canRSVP {
                    Section {
                        RSVPPicker(current: myStatus, isBusy: isUpdatingRSVP) { status in
                            Task { await respond(status) }
                        }

                        if !GoogleAuthConfig.isConfigured {
                            Text("Add a Google OAuth iOS client ID in GoogleAuthConfig.swift to enable RSVP sync.")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        } else if !googleCalendar.isSignedIn {
                            Button("Sign in with Google to RSVP") {
                                Task {
                                    do {
                                        try await googleCalendar.signIn()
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

                if !event.attendees.isEmpty {
                    Section("Guests · \(event.attendees.count)") {
                        ForEach(event.attendees) { attendee in
                            AttendeeRowView(attendee: displayedAttendee(attendee))
                        }
                    }
                }

                if let notes = event.notes, !notes.isEmpty {
                    Section("Notes") {
                        Text(notes)
                    }
                }
            }
            .navigationTitle(event.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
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

    private func respond(_ status: RSVPStatus) async {
        isUpdatingRSVP = true
        rsvpMessage = nil
        defer { isUpdatingRSVP = false }

        do {
            let updated = try await googleCalendar.setRSVP(
                iCalUID: event.externalIdentifier,
                status: status
            )
            myStatus = updated
            calendarStore.updateLocalRSVP(eventIdentifier: event.eventIdentifier, status: updated)
            rsvpMessage = "Response saved to Google Calendar."
        } catch {
            rsvpMessage = error.localizedDescription
        }
    }

    private var dayLabel: String {
        if event.isAllDay || Calendar.current.isDate(event.startDate, inSameDayAs: event.endDate) {
            return event.startDate.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
        }

        let start = event.startDate.formatted(.dateTime.month(.abbreviated).day())
        let end = event.endDate.formatted(.dateTime.month(.abbreviated).day())
        return "\(start) – \(end)"
    }

    private var timeLabel: String {
        if event.isAllDay {
            return "All day"
        }

        let start = event.startDate.formatted(.dateTime.hour().minute())
        let end = event.endDate.formatted(.dateTime.hour().minute())
        return "\(start) – \(end)"
    }
}
