import CoreBluetooth
import Foundation

/// The GATT profile used by the testo instruments.
public enum TestoGATT {
    /// Service that carries the control and data characteristics.
    public static let service = CBUUID(string: "0000FFF0-0000-1000-8000-00805F9B34FB")
    /// Characteristic that accepts commands.
    public static let write = CBUUID(string: "0000FFF1-0000-1000-8000-00805F9B34FB")
    /// Characteristic that pushes notifications.
    public static let notify = CBUUID(string: "0000FFF2-0000-1000-8000-00805F9B34FB")
}

/// An instrument found while scanning.
public struct TestoBLEDevice: Identifiable, Equatable {
    /// CoreBluetooth identifier of the peripheral.
    public let id: UUID
    /// Advertised or cached name.
    public let name: String
    /// Signal strength at the time of discovery.
    public let rssi: Int
    /// Raw manufacturer data, if the peripheral sends any.
    public let manufacturerData: Data?
    /// Services the peripheral advertises.
    public let serviceUUIDs: [CBUUID]
    /// Whether the peripheral accepts connections.
    public let isConnectable: Bool

    public init(
        id: UUID,
        name: String,
        rssi: Int,
        manufacturerData: Data? = nil,
        serviceUUIDs: [CBUUID] = [],
        isConnectable: Bool = true
    ) {
        self.id = id
        self.name = name
        self.rssi = rssi
        self.manufacturerData = manufacturerData
        self.serviceUUIDs = serviceUUIDs
        self.isConnectable = isConnectable
    }
}

/// Current authorisation state of the Bluetooth subsystem.
public enum TestoBluetoothAuthorization {
    /// The authorisation state as reported by CoreBluetooth.
    public static var status: CBManagerAuthorization { CBManager.authorization }

    /// `true` when the app may use Bluetooth.
    public static var isAuthorized: Bool { status == .allowedAlways }

    /// A short description of the current state, for the user interface.
    public static var description: String {
        switch status {
        case .allowedAlways: return "Bluetooth is allowed"
        case .denied: return "Bluetooth access is denied"
        case .restricted: return "Bluetooth access is restricted"
        case .notDetermined: return "Bluetooth access has not been requested yet"
        case .unsupported: return "Bluetooth is not supported on this device"
        @unknown default: return "Unknown Bluetooth state"
        }
    }
}
