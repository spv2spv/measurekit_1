import CoreBluetooth
import Foundation
import MeasureKitCore

/// Finds and connects testo instruments over Bluetooth Low Energy.
///
/// The class owns the `CBCentralManager` and keeps one `TestoBLETransport`
/// per connected instrument.
public final class TestoBLECentral: NSObject {
    /// Called for every instrument that is found while scanning.
    public var onDeviceDiscovered: ((TestoBLEDevice) -> Void)?
    /// Called when an instrument is connected and its transport is handed over.
    ///
    /// The callback arrives before the GATT setup finishes, so that the
    /// protocol session can subscribe to the transport before the transport
    /// reports that the link is ready.
    public var onTransportReady: ((TestoBLETransport) -> Void)?
    /// Called when the connection to an instrument ends.
    public var onTransportDisconnected: ((TestoBLETransport) -> Void)?
    /// Called for errors that are not bound to a single instrument.
    public var onError: ((String) -> Void)?

    /// Instruments found during the current scan.
    public private(set) var discoveredDevices: [TestoBLEDevice] = []

    private var central: CBCentralManager!
    private var peripherals: [UUID: CBPeripheral] = [:]
    private var transports: [UUID: TestoBLETransport] = [:]
    private var isScanning = false

    /// - Parameter queue: the queue on which the CoreBluetooth callbacks are
    ///   delivered. The default is the main queue.
    public init(queue: DispatchQueue = .main) {
        super.init()
        central = CBCentralManager(
            delegate: self,
            queue: queue,
            options: [CBCentralManagerOptionShowPowerAlertKey: false]
        )
    }

    /// Starts a scan for instruments.
    ///
    /// - Parameter serviceFilter: when set, only peripherals that advertise
    ///   this service are reported.
    public func startScan(serviceFilter: CBUUID? = TestoGATT.service) {
        guard central.state == .poweredOn else {
            onError?("Bluetooth is not ready: \(central.state.rawValue)")
            return
        }
        discoveredDevices.removeAll()
        isScanning = true
        central.scanForPeripherals(
            withServices: serviceFilter.map { [$0] },
            options: [CBCentralManagerScanOptionAllowDuplicatesKey: false]
        )
    }

    /// Stops the scan.
    public func stopScan() {
        guard isScanning else { return }
        isScanning = false
        central.stopScan()
    }

    /// Connects to an instrument that was found while scanning.
    public func connect(to device: TestoBLEDevice) {
        guard let peripheral = peripherals[device.id] else {
            onError?("The instrument is no longer known")
            return
        }
        central.connect(peripheral, options: nil)
    }

    /// Closes the connection to an instrument.
    public func disconnect(from device: TestoBLEDevice) {
        guard let peripheral = peripherals[device.id] else { return }
        central.cancelPeripheralConnection(peripheral)
    }

    /// The transport of a connected instrument, if it exists.
    public func transport(for device: TestoBLEDevice) -> TestoBLETransport? {
        transports[device.id]
    }
}

// MARK: - CBCentralManagerDelegate

extension TestoBLECentral: CBCentralManagerDelegate {
    public func centralManagerDidUpdateState(_ central: CBCentralManager) {
        switch central.state {
        case .poweredOn:
            break
        case .poweredOff:
            onError?("Bluetooth is switched off")
        case .unauthorized:
            onError?("Bluetooth access is not authorised")
        case .unsupported:
            onError?("Bluetooth is not supported on this device")
        case .resetting:
            onError?("Bluetooth is resetting")
        case .unknown:
            onError?("The Bluetooth state is unknown")
        @unknown default:
            onError?("The Bluetooth state is unknown")
        }
    }

    public func centralManager(
        _ central: CBCentralManager,
        didDiscover peripheral: CBPeripheral,
        advertisementData: [String: Any],
        rssi RSSI: NSNumber
    ) {
        peripherals[peripheral.identifier] = peripheral

        let advertisedServices = (advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID]) ?? []
        let manufacturerData = advertisementData[CBAdvertisementDataManufacturerDataKey] as? Data
        let isConnectable = (advertisementData[CBAdvertisementDataIsConnectable] as? NSNumber)?.boolValue ?? true

        let device = TestoBLEDevice(
            id: peripheral.identifier,
            name: peripheral.name
                ?? (advertisementData[CBAdvertisementDataLocalNameKey] as? String)
                ?? "Unknown device",
            rssi: RSSI.intValue,
            manufacturerData: manufacturerData,
            serviceUUIDs: advertisedServices,
            isConnectable: isConnectable
        )

        if let index = discoveredDevices.firstIndex(where: { $0.id == device.id }) {
            discoveredDevices[index] = device
        } else {
            discoveredDevices.append(device)
        }
        onDeviceDiscovered?(device)
    }

    public func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        let transport = TestoBLETransport(peripheral: peripheral, central: central)
        transports[peripheral.identifier] = transport

        transport.onStateChange = { [weak self] state in
            guard let self else { return }
            if case .failed(let reason) = state {
                self.onError?(reason)
            }
        }

        // The transport is handed over before the GATT setup starts. That
        // gives the protocol session the chance to subscribe to the transport
        // before the transport announces that the link is ready.
        onTransportReady?(transport)

        transport.prepareServices()
    }

    public func centralManager(
        _ central: CBCentralManager,
        didFailToConnect peripheral: CBPeripheral,
        error: Error?
    ) {
        let reason = error?.localizedDescription ?? "The connection failed"
        transports[peripheral.identifier]?.notifyState(.failed(reason))
        transports[peripheral.identifier] = nil
        onError?(reason)
    }

    public func centralManager(
        _ central: CBCentralManager,
        didDisconnectPeripheral peripheral: CBPeripheral,
        error: Error?
    ) {
        let transport = transports[peripheral.identifier]
        transport?.notifyDisconnected()
        transports[peripheral.identifier] = nil
        if let transport {
            onTransportDisconnected?(transport)
        }
        if let error {
            onError?(error.localizedDescription)
        }
    }
}
