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

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(model)
        }
    }
}
