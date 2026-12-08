import SwiftUI

/// The areas of the application reachable from the bottom bar.
enum AppTab: Hashable {
    case live
    case home
    case devices
    case records
    case settings
}

/// The main areas of the application.
struct RootView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.scenePhase) private var scenePhase

    @State private var selection: AppTab = .live

    var body: some View {
        TabView(selection: $selection) {
            MeasurementsView()
                .tag(AppTab.live)
                .tabItem {
                    Label("Live", systemImage: "waveform.path.ecg")
                }

            HomeView(selection: $selection)
                .tag(AppTab.home)
                .tabItem {
                    Label("Home", systemImage: "house")
                }

            DevicesView()
                .tag(AppTab.devices)
                .tabItem {
                    Label("Devices", systemImage: "antenna.radiowaves.left.and.right")
                }

            RecordsView()
                .tag(AppTab.records)
                .tabItem {
                    Label("Records", systemImage: "list.bullet.rectangle")
                }

            SettingsView()
                .tag(AppTab.settings)
                .tabItem {
                    Label("Settings", systemImage: "gearshape")
                }
        }
        .onChange(of: scenePhase) { _, newPhase in
            switch newPhase {
            case .background:
                // Make sure nothing that was recorded in memory is lost.
                model.applicationDidEnterBackground()
            case .active:
                model.refreshBluetoothAuthorization()
            default:
                break
            }
        }
        .alert(
            "Error",
            isPresented: Binding(
                get: { model.errorMessage != nil },
                set: { if !$0 { model.errorMessage = nil } }
            )
        ) {
            Button("OK", role: .cancel) { model.errorMessage = nil }
        } message: {
            Text(model.errorMessage ?? "")
        }
    }
}
