import Charts
import MeasureKitBLE
import MeasureKitProbes
import SwiftUI

/// Shows the live values of the active probe and the frames that are exchanged
/// with it.
struct LiveMeasurementView: View {
    @EnvironmentObject private var model: AppModel

    /// The probe the screen belongs to.
    let device: TestoBLEDevice

    /// Whether the measurement settings sheet is open.
    @State private var isConfiguring = false

    /// The probe of this screen, while it is still connected.
    private var probe: ProbeConnection? {
        model.probe(withId: device.id)
    }

    var body: some View {
        List {
            connectionSection
            valuesSection
            chartSection
            recordingSection
            diagnosticsSection
        }
        .listStyle(.insetGrouped)
        .navigationTitle(probe?.device.name ?? device.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    isConfiguring = true
                } label: {
                    Label("Measurement settings", systemImage: "slider.horizontal.3")
                }
            }
        }
        .sheet(isPresented: $isConfiguring) {
            MeasurementConfigurationView()
                .environmentObject(model)
        }
        .onAppear {
            model.refreshBluetoothAuthorization()
            // The live screen always belongs to the active probe; the other
            // probes keep measuring in the background.
            model.activate(device.id)
        }
    }

    // MARK: - Sections

    private var connectionSection: some View {
        Section("Connection") {
            LabeledContent("State", value: probe?.stateDescription ?? model.connectionStateDescription)

            LabeledContent("Instrument", value: device.name)

            if let instrument = probe?.instrument ?? model.instrument {
                LabeledContent("Model", value: instrument.modelIdentifier)

                if let serialNumber = instrument.serialNumber {
                    LabeledContent("Serial number", value: serialNumber)
                }

                if let firmwareVersion = instrument.firmwareVersion {
                    LabeledContent("Firmware", value: firmwareVersion)
                }
            }

            LabeledContent("Bluetooth", value: model.bluetoothDescription)
        }
    }

    private var valuesSection: some View {
        Section {
            if let last = model.lastMeasurementAt {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    let age = context.date.timeIntervalSince(last)
                    Text(age < 2 ? "Live" : "Last frame \(Int(age)) s ago")
                        .font(.caption)
                        .foregroundStyle(age < 2 ? Color.green : Color.orange)
                }
            }

            if model.visibleChannels.isEmpty {
                Text("Waiting for the first measurement of the instrument …")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(model.visibleChannels) { channel in
                    HStack {
                        Text(channel.name)
                        Spacer()
                        Text(model.valueText(for: channel.channelId))
                            .monospacedDigit()
                            .foregroundStyle(
                                model.reading(for: channel.channelId)?.hasValue == true
                                    ? Color.primary
                                    : Color.secondary
                            )
                    }
                }
            }
        } header: {
            Text("Current values")
        } footer: {
            Text("Channels of \(probe?.device.name ?? device.name).")
        }
    }

    /// History of the first channel as a line chart.
    private var chartSection: some View {
        Section("Chart") {
            if let channel = model.visibleChannels.first,
               let points = model.history[channel.channelId], points.count > 1 {
                Chart(points) { point in
                    LineMark(
                        x: .value("Time", point.date),
                        y: .value("Value", point.value)
                    )
                    .interpolationMethod(.monotone)
                }
                .chartYAxis { AxisMarks(position: .leading) }
                .frame(height: 180)
                .padding(.vertical, 4)

                LabeledContent("Channel", value: "\(channel.name) [\(channel.unit)]")

                let values = points.map(\.value)
                if let minimum = values.min(), let maximum = values.max() {
                    let average = values.reduce(0, +) / Float(values.count)
                    LabeledContent(
                        "Range",
                        value: String(format: "%.1f … %.1f, avg %.1f",
                                     Double(minimum), Double(maximum), Double(average))
                    )
                }
            } else {
                Text("The chart appears after a few measurements.")
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var recordingSection: some View {
        Section("Recording") {
            Button {
                if model.isRecording {
                    model.stopRecording()
                } else {
                    model.startRecording()
                }
            } label: {
                Label(
                    model.isRecording
                        ? "Stop the recording"
                        : "Start the recording (\(readyProbeText))",
                    systemImage: model.isRecording ? "stop.circle" : "record.circle"
                )
            }
            .disabled(model.isRecording ? false : model.readyProbeCount == 0)

            if model.isRecording {
                Text("Recording \(model.recordingProbes.count) probes: \(model.recordingProbeSummary)")
                    .font(.footnote)
                    .foregroundStyle(.secondary)

                Text("Writing now: \(writingProbeText)")
                    .font(.footnote)
                    .foregroundStyle(.secondary)

                if let probe {
                    Text(model.isWritingRecording(probe)
                         ? "This probe writes into the recording."
                         : "This probe no longer writes: the other probes continue.")
                        .font(.footnote)
                        .foregroundStyle(model.isWritingRecording(probe) ? Color.secondary : Color.orange)
                }
            } else {
                Text("Every ready probe is written into one recording; each sample keeps "
                     + "the model and serial number of the probe it came from.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }

    /// Number of probes the next recording would collect.
    private var readyProbeText: String {
        model.readyProbeCount == 1 ? "1 probe" : "\(model.readyProbeCount) probes"
    }

    /// Probes that still deliver frames into the running recording.
    private var writingProbeText: String {
        let summary = model.recordingWritingProbeSummary
        return summary.isEmpty ? "none" : summary
    }

    private var diagnosticsSection: some View {
        Section("Diagnostics") {
            if let reply = model.lastPropertyReply {
                LabeledContent("Last property reply", value: reply)
                    .font(.footnote)
            }

            if let error = model.lastProtocolError {
                LabeledContent("Last protocol problem", value: error)
                    .font(.footnote)
                    .foregroundStyle(.orange)
            }

            if model.recentFrames.isEmpty {
                Text("No frame has been received yet.")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(model.recentFrames) { frame in
                    VStack(alignment: .leading, spacing: 4) {
                        Text("cmd \(frame.command) · seq \(frame.sequence) · \(Formatting.timestamp(frame.timestamp))")
                            .font(.caption)
                            .foregroundStyle(.secondary)

                        Text(frame.hexPayload.isEmpty ? "no payload" : frame.hexPayload)
                            .font(.caption.monospaced())
                            .textSelection(.enabled)
                    }
                }
            }

            Button(role: .destructive) {
                model.disconnect(device.id)
            } label: {
                Label("Disconnect", systemImage: "xmark.circle")
            }
        }
    }
}
