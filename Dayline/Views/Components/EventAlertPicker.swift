import SwiftUI

/// Apple Calendar–style alert rows: label on the left, menu picker on the right.
struct EventAlertPicker: View {
    @Binding var alerts: [EventAlert]
    var isAllDay: Bool
    var isEditable: Bool = true

    private var presets: [EventAlert] {
        EventAlert.presets(isAllDay: isAllDay)
    }

    var body: some View {
        Section {
            if alerts.isEmpty {
                if isEditable {
                    nonePicker
                } else {
                    LabeledContent("Alert") {
                        Text("None")
                            .foregroundStyle(.secondary)
                    }
                }
            } else {
                ForEach(Array(alerts.enumerated()), id: \.element.id) { index, alert in
                    alertPicker(at: index, alert: alert)
                }
            }

            if isEditable, alerts.count < 2 {
                Button("Add Alert") {
                    addAlert()
                }
            }
        } header: {
            Text(alerts.count > 1 ? "Alerts" : "Alert")
        }
    }

    private var nonePicker: some View {
        Picker("Alert", selection: noneSelection) {
            Text("None").tag(Optional<TimeInterval>.none)
            ForEach(presets) { preset in
                Text(preset.title).tag(Optional(preset.relativeOffset))
            }
        }
    }

    @ViewBuilder
    private func alertPicker(at index: Int, alert: EventAlert) -> some View {
        let label = index == 0 ? "Alert" : "Second Alert"

        if isEditable {
            Picker(label, selection: selectionBinding(at: index)) {
                Text("None").tag(Optional<TimeInterval>.none)
                ForEach(pickerOptions(including: alert)) { preset in
                    Text(preset.title).tag(Optional(preset.relativeOffset))
                }
            }
        } else {
            LabeledContent(label) {
                Text(alert.title)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.trailing)
            }
        }
    }

    private var noneSelection: Binding<TimeInterval?> {
        Binding(
            get: { nil },
            set: { newValue in
                guard let newValue else { return }
                alerts = [EventAlert(relativeOffset: newValue)]
            }
        )
    }

    private func selectionBinding(at index: Int) -> Binding<TimeInterval?> {
        Binding(
            get: {
                guard alerts.indices.contains(index) else { return nil }
                return alerts[index].relativeOffset
            },
            set: { newValue in
                guard alerts.indices.contains(index) else { return }
                if let newValue {
                    replace(at: index, with: newValue)
                } else {
                    alerts.remove(at: index)
                }
            }
        )
    }

    /// Presets plus the current value when it isn’t one of the standard options (e.g. Google).
    private func pickerOptions(including current: EventAlert) -> [EventAlert] {
        if presets.contains(where: { abs($0.relativeOffset - current.relativeOffset) < 0.5 }) {
            return presets
        }
        return [current] + presets
    }

    private func replace(at index: Int, with offset: TimeInterval) {
        guard alerts.indices.contains(index) else { return }
        let existingID = alerts[index].id
        // Avoid duplicate offsets.
        if let other = alerts.firstIndex(where: {
            $0.id != existingID && abs($0.relativeOffset - offset) < 0.5
        }) {
            alerts.remove(at: other)
            let adjusted = other < index ? index - 1 : index
            guard alerts.indices.contains(adjusted) else { return }
            alerts[adjusted] = EventAlert(id: existingID, relativeOffset: offset)
            return
        }
        alerts[index] = EventAlert(id: existingID, relativeOffset: offset)
    }

    private func addAlert() {
        let candidates = presets.filter { preset in
            !alerts.contains(where: { abs($0.relativeOffset - preset.relativeOffset) < 0.5 })
        }
        let next = candidates.first ?? (isAllDay ? EventAlert.defaultAllDay : EventAlert.minutesBefore(30))
        alerts.append(EventAlert(relativeOffset: next.relativeOffset))
    }
}
