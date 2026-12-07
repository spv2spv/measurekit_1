import SwiftUI

/// Entry point of the MeasureKit application.
///
/// MeasureKit is an independent third-party tool for measuring instruments that
/// use the publicly documented Bluetooth Low Energy profile. It is not a Testo
/// product.
@main
struct MeasureKitApp: App {
    /// The single owner of the Bluetooth stack, the protocol session and the
    /// recorded measurements.
    @StateObject private var model = AppModel()

    /// The application snapshots the running recording when it goes into the
    /// background, so a termination does not lose it.
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(model)
                .onChange(of: scenePhase) { _, phase in
                    if phase == .background {
                        model.applicationDidEnterBackground()
                    }
                }
        }
    }
}
