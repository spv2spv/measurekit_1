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
    /// Called when the link to one instrument could not be opened, with the
    /// identifier of that peripheral. The error text is not tied to a probe.
    public var onConnectionFailed: ((UUID, String) -> Void)?
    /// Called whenever a scan actually starts or stops.
    public var onScanStateChange: ((Bool) -> Void)?

    /// Instruments found during the current scan.
    public private(set) var discoveredDevices: [TestoBLEDevice] = []

    /// Whether a scan is currently running.
    public var isScanningNow: Bool { isScanning }

    /// How long a connection attempt may take before it is cancelled.
    public var connectionTimeout: TimeInterval = 10

    private var central: CBCentralManager!
    private let callbackQueue: DispatchQueue
    private var peripherals: [UUID: CBPeripheral] = [:]
    private var transports: [UUID: TestoBLETransport] = [:]
    private var isScanning = false
    /// `true` while the user wants a scan, even if Bluetooth is not ready yet.
    private var wantsScan = false
    private var scanServiceFilter: CBUUID?
    private var connectionTimeouts: [UUID: DispatchWorkItem] = [:]

    /// - Parameter queue: the queue on which the CoreBluetooth callbacks are
    ///   delivered. The default is the main queue.
    public init(queue: DispatchQueue = .main) {
        callbackQueue = queue
        super.init()
        central = CBCentralManager(
            delegate: self,
            queue: queue,
            options: [CBCentralManagerOptionShowPowerAlertKey: false]
        )
    }

    /// Starts a scan for instruments.
    ///
    /// When Bluetooth is still starting up the scan is remembered and begins
    /// as soon as the manager reports `.poweredOn`.
    ///
    /// - Parameter serviceFilter: when set, only peripherals that advertise
    ///   this service are reported.
    public func startScan(serviceFilter: CBUUID? = TestoGATT.service) {
        wantsScan = true
        scanServiceFilter = serviceFilter
        beginScanIfPossible()
    }

    /// Stops the scan.
    public func stopScan() {
        wantsScan = false
        guard isScanning else { return }
        isScanning = false
        central.stopScan()
        TestoLog.ble.notice("scan stopped")
        onScanStateChange?(false)
    }

    /// Connects to an instrument that was found while scanning.
    public func connect(to device: TestoBLEDevice) {
        guard let peripheral = peripherals[device.id] else {
            let reason = "The instrument is no longer known"
            onError?(reason)
            onConnectionFailed?(device.id, reason)
            return
        }
        TestoLog.ble.notice("connecting to \(device.name, privacy: .public)")
        scheduleConnectionTimeout(for: peripheral)
        central.connect(peripheral, options: nil)
    }

    /// Closes the connection to an instrument.
    public func disconnect(from device: TestoBLEDevice) {
        guard let peripheral = peripherals[device.id] else { return }
        cancelConnectionTimeout(for: peripheral.identifier)
        central.cancelPeripheralConnection(peripheral)
    }

    /// The transport of a connected instrument, if it exists.
    public func transport(for device: TestoBLEDevice) -> TestoBLETransport? {
        transports[device.id]
    }

    // MARK: - Internals

    private func beginScanIfPossible() {
        guard wantsScan, !isScanning, central.state == .poweredOn else { return }
        discoveredDevices.removeAll()
        isScanning = true
        TestoLog.ble.notice("scan started")
        onScanStateChange?(true)
        central.scanForPeripherals(
            withServices: scanServiceFilter.map { [$0] },
            options: [CBCentralManagerScanOptionAllowDuplicatesKey: false]
        )
    }

    /// Cancels a connection attempt that never produced a callback.
    private func scheduleConnectionTimeout(for peripheral: CBPeripheral) {
        let identifier = peripheral.identifier
        connectionTimeouts[identifier]?.cancel()

        let work = DispatchWorkItem { [weak self, weak peripheral] in
            guard let self, let peripheral else { return }
            guard self.transports[identifier] == nil else { return }
            self.connectionTimeouts[identifier] = nil
            let reason = "The connection to the instrument timed out"
            TestoLog.ble.error("connection timed out")
            self.onError?(reason)
            self.onConnectionFailed?(identifier, reason)
            self.central.cancelPeripheralConnection(peripheral)
        }
        connectionTimeouts[identifier] = work
        callbackQueue.asyncAfter(deadline: .now() + connectionTimeout, execute: work)
    }

    private func cancelConnectionTimeout(for identifier: UUID) {
        connectionTimeouts[identifier]?.cancel()
        connectionTimeouts[identifier] = nil
    }
}

// MARK: - CBCentralManagerDelegate

extension TestoBLECentral: CBCentralManagerDelegate {
    public func centralManagerDidUpdateState(_ central: CBCentralManager) {
        switch central.state {
        case .poweredOn:
            beginScanIfPossible()
        case .poweredOff:
            isScanning = false
            onScanStateChange?(false)
            onError?("Bluetooth is switched off")
        case .unauthorized:
            isScanning = false
            onScanStateChange?(false)
            onError?("Bluetooth access is not authorised")
        case .unsupported:
            onError?("Bluetooth is not supported on this device")
        case .resetting:
            isScanning = false
            onScanStateChange?(false)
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
        TestoLog.ble.debug(
            "found \(peripheral.name ?? "unknown", privacy: .public) rssi=\(RSSI.intValue)"
        )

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
        cancelConnectionTimeout(for: peripheral.identifier)
        TestoLog.ble.notice("connected to \(peripheral.name ?? "unknown", privacy: .public)")

        // A reconnect reuses the peripheral but must not keep the old transport
        // and its observers alive.
        if let existing = transports[peripheral.identifier] {
            existing.notifyDisconnected()
            transports[peripheral.identifier] = nil
        }

        let transport = TestoBLETransport(peripheral: peripheral, central: central)
        transport.onError = { [weak self] message in
            self?.onError?(message)
        }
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
        cancelConnectionTimeout(for: peripheral.identifier)
        let reason = error?.localizedDescription ?? "The connection failed"
        TestoLog.ble.error("connect failed: \(reason, privacy: .public)")
        transports[peripheral.identifier]?.notifyState(.failed(reason))
        transports[peripheral.identifier] = nil
        onError?(reason)
        onConnectionFailed?(peripheral.identifier, reason)
    }

    public func centralManager(
        _ central: CBCentralManager,
        didDisconnectPeripheral peripheral: CBPeripheral,
        error: Error?
    ) {
        cancelConnectionTimeout(for: peripheral.identifier)
        TestoLog.ble.notice("disconnected\(error.map { ": \($0.localizedDescription)" } ?? "", privacy: .public)")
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
