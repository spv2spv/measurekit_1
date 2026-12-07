import MeasureKitBLE
import MeasureKitProbes
import SwiftUI

/// Main menu of the application: the connected probes, the measurement
/// programs, the saved data and the application settings.
struct HomeView: View {
    @EnvironmentObject private var model: AppModel
    @Binding var selection: AppTab

    var body: some View {
        NavigationStack {
            List {
                statusSection
                workspaceSection
                applicationSection
            }
            .listStyle(.insetGrouped)
            .navigationTitle("MeasureKit")
        }
    }

    // MARK: - Sections

    private var statusSection: some View {
        Section {
            if model.connectedProbes.isEmpty {
                Text("No instrument is connected.")
                    .foregroundStyle(.secondary)

                Button {
                    selection = .devices
                } label: {
                    Label("Find instruments", systemImage: "dot.radiowaves.left.and.right")
                }
            } else {
                ForEach(model.connectedProbes) { probe in
                    NavigationLink {
                        LiveMeasurementView(device: probe.device)
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 8) {
                                Text(probe.device.name)
                                    .font(.headline)

                                if probe.id == model.activeProbeID {
                                    Text("Active")
                                        .font(.caption2.weight(.semibold))
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(Color.accentColor.opacity(0.15), in: Capsule())
                                }
                            }

                            Text(modelText(for: probe))
                                .font(.subheadline)
                                .foregroundStyle(.secondary)

                            if let serial = probe.instrument?.serialNumber {
                                Text("S/N \(serial)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }

            if model.isRecording {
                Label(
                    model.recordingProbes.isEmpty
                        ? "Recording in progress"
                        : "Recording: \(model.recordingProbeSummary)",
                    systemImage: "record.circle"
                )
                .foregroundStyle(.red)
            }
        } header: {
            Text("Connected probes")
        } footer: {
            Text("Every connected probe keeps measuring. The screens show the active "
                 + "probe; tap another one to switch.")
        }
    }

    private var workspaceSection: some View {
        Section("Workspace") {
            NavigationLink {
                ProgramsView(selection: $selection)
            } label: {
                Label("Measurement programs", systemImage: "square.grid.2x2")
            }

            Button {
                selection = .records
            } label: {
                Label("Saved data and reports", systemImage: "list.bullet.rectangle")
            }

            NavigationLink {
                CustomersPlaceholderView()
            } label: {
                Label("Customers", systemImage: "person.2")
            }

            Button {
                selection = .devices
            } label: {
                Label("Measuring instruments", systemImage: "antenna.radiowaves.left.and.right")
            }
        }
    }

    private var applicationSection: some View {
        Section("Application") {
            Button {
                selection = .settings
            } label: {
                Label("Settings", systemImage: "gearshape")
            }

            NavigationLink {
                AboutView()
            } label: {
                Label("Help and information", systemImage: "questionmark.circle")
            }
        }
    }

    // MARK: - Helpers

    /// Model and connection state of a probe, as one line.
    private func modelText(for probe: ProbeConnection) -> String {
        let model = probe.instrument?.modelIdentifier
        return [model, probe.stateDescription].compactMap { $0 }.joined(separator: " · ")
    }
}

/// Customers, objects and measuring sites are the next module; until then the
/// entry explains what will appear here.
struct CustomersPlaceholderView: View {
    var body: some View {
        ContentUnavailableView(
            "Customers",
            systemImage: "person.2",
            description: Text("Customers, objects and measuring sites will be available here.")
        )
        .navigationTitle("Customers")
    }
}

/// Version and a short description of the application.
struct AboutView: View {
    private var version: String {
        let short = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String
        return [short, build].compactMap { $0 }.joined(separator: " (")
            + (build == nil ? "" : ")")
    }

    var body: some View {
        List {
            Section("MeasureKit") {
                LabeledContent("Version", value: version)
                Text("An independent client for testo measuring instruments. "
                     + "Not affiliated with Testo SE & Co. KGaA.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Section("Support") {
                Text("The protocol of the instruments is implemented from public "
                     + "documentation and observed traffic; measurements are not "
                     + "certified for regulatory use.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Help and information")
    }
}
