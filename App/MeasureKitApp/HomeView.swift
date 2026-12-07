import SwiftUI

/// Main menu of the application: the instrument, the measurement programs, the
/// saved data and the application settings.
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
        Section("Instrument") {
            if let device = model.connectedDevice {
                VStack(alignment: .leading, spacing: 4) {
                    Text(device.name)
                        .font(.headline)
                    Text(model.connectionStateDescription)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    if let serial = model.instrument?.serialNumber {
                        Text("S/N \(serial)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Button {
                    selection = .devices
                } label: {
                    Label("Open the live screen", systemImage: "waveform.path.ecg")
                }
            } else {
                Text("No instrument is connected.")
                    .foregroundStyle(.secondary)

                Button {
                    selection = .devices
                } label: {
                    Label("Find instruments", systemImage: "dot.radiowaves.left.and.right")
                }
            }

            if model.isRecording {
                Label("Recording in progress", systemImage: "record.circle")
                    .foregroundStyle(.red)
            }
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
