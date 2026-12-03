import SwiftUI
import UIKit

/// Information about the application, the Bluetooth permission and the legal
/// notice.
struct SettingsView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        NavigationStack {
            List {
                Section("Bluetooth") {
                    LabeledContent("Status", value: model.bluetoothDescription)

                    if model.bluetoothNeedsPermission {
                        Button {
                            openSystemSettings()
                        } label: {
                            Label("Open the system Settings", systemImage: "gearshape")
                        }
                    }
                }

                Section("Version") {
                    LabeledContent("Version", value: SettingsView.versionString)
                    LabeledContent("Build", value: SettingsView.buildString)
                    LabeledContent("Known instrument models", value: "\(model.registry.profiles.count)")
                }

                Section {
                    Text("MeasureKit is an independent third-party tool. It talks to Testo measuring instruments over the publicly documented Bluetooth Low Energy profile of the measuring protocol and is developed and distributed by an organisation that is not part of Testo SE & Co. KGaA.")
                    Text("MeasureKit is not affiliated with, endorsed by, sponsored by or approved by Testo SE & Co. KGaA. The trademark “testo” and the names of the products it refers to belong to their respective owner and are used here only to describe the compatibility of the application.")
                    Text("The recorded data stays on the device. The application does not send measurements to a server.")
                } header: {
                    Text("About")
                } footer: {
                    Text("The measurements are exported as files that you share yourself.")
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Settings")
            .onAppear {
                model.refreshBluetoothAuthorization()
            }
        }
    }

    // MARK: - Version

    /// The marketing version of the application.
    static var versionString: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—"
    }

    /// The build number of the application.
    static var buildString: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "—"
    }

    // MARK: - Helpers

    private func openSystemSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }
}
