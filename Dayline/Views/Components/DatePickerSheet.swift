import SwiftUI

struct DatePickerSheet: View {
    let selectedDay: Date
    let onSelect: (Date) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var draftDate: Date

    init(selectedDay: Date, onSelect: @escaping (Date) -> Void) {
        self.selectedDay = selectedDay
        self.onSelect = onSelect
        _draftDate = State(initialValue: selectedDay)
    }

    var body: some View {
        NavigationStack {
            DatePicker(
                "Select day",
                selection: $draftDate,
                displayedComponents: [.date]
            )
            .datePickerStyle(.graphical)
            .padding()
            .navigationTitle("Jump to day")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        onSelect(draftDate)
                    }
                    .fontWeight(.semibold)
                }
            }
        }
    }
}
