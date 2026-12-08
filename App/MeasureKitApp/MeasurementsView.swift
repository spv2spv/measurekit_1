import MeasureKitBLE
import MeasureKitProbes
import SwiftUI

/// Live overview of every connected probe and every channel it reports.
///
/// The per-probe Live screen shows one instrument; this is the main screen for
/// a measurement with several probes: all channels of all probes in one list,
/// with the probe's model and serial number next to them.
struct MeasurementsView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        NavigationStack {
            List {
                if model.connectedProbes.isEmpty {
                    Section {
                        ContentUnavailableView(
                            "No instrument connected",
                            systemImage: "antenna.radiowaves.left.and.right",
                            description: Text("Connect a probe on the Devices tab to see every channel here.")
                        )
                    }
                } else {
                    recordingSection
                    ForEach(model.connectedProbes) { probe in
                        probeSection(probe)
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("All measurements")
        }
    }

    // MARK: - Recording

    private var recordingSection: some View {
        Section("Recording") {
            if model.isRecording {
                Label("Recording \(model.recordingProbes.count) probes", systemImage: "record.circle")
                    .foregroundStyle(.red)

                if !model.recordingProbeSummary.isEmpty {
                    Text(model.recordingProbeSummary)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Text("Writing now: \(writingProbeText)")
                    .font(.footnote)
                    .foregroundStyle(.secondary)

                Button(role: .destructive) {
                    model.stopRecording()
                } label: {
                    Label("Stop the recording", systemImage: "stop.circle")
                }
            } else {
                Button {
                    model.startRecording()
                } label: {
                    Label("Start the recording (\(readyProbeText))", systemImage: "record.circle")
                }
                .disabled(model.readyProbeCount == 0)

                Text("Every ready probe writes into one recording.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Probes

    private func probeSection(_ probe: ProbeConnection) -> some View {
        let channels = model.visibleChannels(for: probe)

        return Section {
            if channels.isEmpty {
                Text("Waiting for the first measurement …")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(channels) { channel in
                    NavigationLink {
                        LiveMeasurementView(device: probe.device)
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(channel.name)

                                if !channel.unit.isEmpty {
                                    Text(channel.unit)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }

                            Spacer()

                            Text(model.valueText(for: channel.channelId, of: probe))
                                .monospacedDigit()
                                .foregroundStyle(
                                    probe.readings[channel.channelId]?.hasValue == true
                                        ? Color.primary
                                        : Color.secondary
                                )
                        }
                    }
                }
            }
        } header: {
            HStack {
                Text(probe.device.name)

                Spacer()

                if probe.id == model.activeProbeID {
                    Text("Active")
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.accentColor.opacity(0.15), in: Capsule())
                }
            }
        } footer: {
            HStack {
                Text("\(probe.instrument?.modelIdentifier ?? "") · \(probe.stateDescription)")

                Spacer()

                if let last = probe.lastMeasurementAt {
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        let age = context.date.timeIntervalSince(last)
                        Text(age < 2 ? "live" : "\(Int(age)) s ago")
                            .foregroundStyle(age < 2 ? Color.green : Color.orange)
                    }
                }
            }
            .font(.caption)
        }
    }

    // MARK: - Helpers

    private var readyProbeText: String {
        model.readyProbeCount == 1 ? "1 probe" : "\(model.readyProbeCount) probes"
    }

    private var writingProbeText: String {
        let summary = model.recordingWritingProbeSummary
        return summary.isEmpty ? "none" : summary
    }
}
