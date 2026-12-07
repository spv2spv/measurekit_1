import MeasureKitBLE
import MeasureKitProbes
import SwiftUI
import UIKit

/// Lists the connected probes, the instruments that were found and connects to
/// them.
struct DevicesView: View {
    @EnvironmentObject private var model: AppModel

    /// The probe that is opened in the live screen.
    @State private var path: [UUID] = []

    var body: some View {
        NavigationStack(path: $path) {
            List {
                if model.bluetoothNeedsPermission {
                    permissionSection
                }

                if !model.connectedProbes.isEmpty {
                    connectedSection
                }

                if !newDevices.isEmpty {
                    deviceSection
                } else if model.connectedProbes.isEmpty {
                    emptySection
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Devices")
            .navigationDestination(for: UUID.self) { deviceId in
                if let device = model.device(withId: deviceId) {
                    LiveMeasurementView(device: device)
                } else {
                    ContentUnavailableView(
                        "Instrument unavailable",
                        systemImage: "questionmark.circle",
                        description: Text("The instrument is no longer in the list of the found devices.")
                    )
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    if model.isScanning {
                        Button {
                            model.stopScan()
                        } label: {
                            Label("Stop", systemImage: "stop.circle")
                        }
                    } else {
                        Button {
                            model.startScan()
                        } label: {
                            Label("Scan", systemImage: "dot.radiowaves.left.and.right")
                        }
                    }
                }
            }
            .onAppear {
                model.refreshBluetoothAuthorization()
            }
        }
    }

    // MARK: - Sections

    private var permissionSection: some View {
        Section {
            Label(model.bluetoothDescription, systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)

            Button {
                openSystemSettings()
            } label: {
                Label("Open the system Settings", systemImage: "gearshape")
            }
        } header: {
            Text("Bluetooth")
        } footer: {
            Text("MeasureKit needs Bluetooth to talk to the measuring instruments. "
                 + "Enable the Bluetooth access of MeasureKit in the system Settings.")
        }
    }

    private var emptySection: some View {
        Section {
            if model.isScanning {
                HStack(spacing: 12) {
                    ProgressView()
                    Text("Searching for instruments …")
                        .foregroundStyle(.secondary)
                }
            } else {
                Text("No instrument has been found yet. Start a scan to look for measuring instruments in the range.")
                    .foregroundStyle(.secondary)
            }
        }
    }

    /// Probes that are already connected stay reachable even when they stop
    /// advertising, so they have their own section.
    private var connectedSection: some View {
        Section {
            ForEach(model.connectedProbes) { probe in
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(probe.device.name)
                            .font(.headline)

                        Text(probe.stateDescription)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    Button {
                        path.append(probe.id)
                    } label: {
                        Text("Open")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Button {
                        model.disconnect(probe.id)
                    } label: {
                        Text("Disconnect")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .tint(.red)
                }
            }
        } header: {
            Text("Connected probes")
        } footer: {
            Text("Every probe keeps its own link, channels and history. Disconnecting "
                 + "one probe leaves the others running.")
        }
    }

    private var deviceSection: some View {
        Section {
            ForEach(newDevices) { device in
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(device.name)
                            .font(.headline)

                        Text("Signal \(device.rssi) dBm")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    Button {
                        // Connecting a new probe leaves the connected ones
                        // untouched.
                        model.connect(to: device)
                        path.append(device.id)
                    } label: {
                        Text("Connect")
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
            }
        } header: {
            Text("Found instruments")
        } footer: {
            Text("Only instruments that advertise the Bluetooth profile of the measuring protocol are listed.")
        }
    }

    // MARK: - Helpers

    /// Found instruments that are not connected yet.
    private var newDevices: [TestoBLEDevice] {
        model.discoveredDevices.filter { model.probe(withId: $0.id) == nil }
    }

    private func openSystemSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }
}
