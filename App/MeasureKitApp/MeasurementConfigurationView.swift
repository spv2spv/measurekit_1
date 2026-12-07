import MeasureKitCore
import SwiftUI

/// Editor of the measurement settings of the connected instrument.
struct MeasurementConfigurationView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("Units") {
                    Picker("Temperature", selection: temperatureUnit) {
                        ForEach(TemperatureUnit.allCases) { unit in
                            Text(unit.title).tag(unit)
                        }
                    }

                    Picker("Pressure", selection: pressureUnit) {
                        ForEach(PressureUnit.allCases) { unit in
                            Text(unit.title).tag(unit)
                        }
                    }
                }

                Section {
                    Slider(value: damping, in: 0...0.9) {
                        Text("Damping")
                    } minimumValueLabel: {
                        Text("Off")
                    } maximumValueLabel: {
                        Text("Strong")
                    }
                    Text("Higher damping smooths the displayed values; the stored "
                         + "recording keeps the raw measurements.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } header: {
                    Text("Damping")
                }

                Section {
                    if model.channels.isEmpty {
                        Text("The instrument has not reported any channel yet.")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(model.channels) { channel in
                            Toggle(isOn: visibility(for: channel.channelId)) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(channel.name)
                                    Text(channel.unit.isEmpty ? "—" : channel.unit)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                } header: {
                    Text("Channels")
                } footer: {
                    Text("Hidden channels stay in the recording; they are only not shown on the live screen.")
                }
            }
            .navigationTitle("Measurement")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    // MARK: - Bindings

    private var temperatureUnit: Binding<TemperatureUnit> {
        Binding(
            get: { model.configuration.temperatureUnit },
            set: { model.setTemperatureUnit($0) }
        )
    }

    private var pressureUnit: Binding<PressureUnit> {
        Binding(
            get: { model.configuration.pressureUnit },
            set: { model.setPressureUnit($0) }
        )
    }

    private var damping: Binding<Double> {
        Binding(
            get: { model.configuration.damping },
            set: { model.setDamping($0) }
        )
    }

    private func visibility(for channelId: UInt32) -> Binding<Bool> {
        Binding(
            get: { !model.configuration.hiddenChannels.contains(channelId) },
            set: { model.setChannel(channelId, hidden: !$0) }
        )
    }
}
