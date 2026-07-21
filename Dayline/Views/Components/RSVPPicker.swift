import SwiftUI

/// Form-row RSVP control: menu picker on the right when editable, plain value when not.
struct RSVPPicker: View {
    let current: RSVPStatus
    var isEditable: Bool = true
    var isBusy: Bool = false
    let onSelect: (RSVPStatus) -> Void

    private let options: [RSVPStatus] = [.accepted, .tentative, .declined]

    var body: some View {
        if isEditable {
            Picker("Going", selection: selection) {
                ForEach(pickerOptions, id: \.self) { status in
                    Text(status.title).tag(status)
                }
            }
            .disabled(isBusy)
        } else {
            LabeledContent("Going") {
                Text(current.title)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.trailing)
            }
        }
    }

    private var pickerOptions: [RSVPStatus] {
        if options.contains(current) {
            return options
        }
        return [current] + options
    }

    private var selection: Binding<RSVPStatus> {
        Binding(
            get: { current },
            set: { onSelect($0) }
        )
    }
}
