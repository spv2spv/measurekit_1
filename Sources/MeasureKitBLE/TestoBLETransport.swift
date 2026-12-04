import CoreBluetooth
import Foundation
import MeasureKitCore

/// A connected instrument that implements the testo frame protocol.
///
/// The transport owns the GATT plumbing: it discovers the `FFF0` service,
/// finds the `FFF1` write and `FFF2` notify characteristics and forwards the
/// raw bytes to the session.
public final class TestoBLETransport: NSObject, TestoTransport {
    public var onStateChange: ((TestoConnectionState) -> Void)?
    public var onData: (([UInt8]) -> Void)?

    /// CoreBluetooth identifier of the peripheral.
    public var identifier: UUID { peripheral.identifier }

    /// Name of the peripheral.
    public var name: String { peripheral.name ?? "Unknown device" }

    /// Signal strength of the last connection attempt.
    public private(set) var rssi: Int = 0

    private let peripheral: CBPeripheral
    private let central: CBCentralManager
    private var writeCharacteristic: CBCharacteristic?
    private var notifyCharacteristic: CBCharacteristic?
    private var isReady = false
    private var isDisconnectNotified = false
    private var stateObservers: [(TestoConnectionState) -> Void] = []
    private var dataObservers: [([UInt8]) -> Void] = []

    init(peripheral: CBPeripheral, central: CBCentralManager) {
        self.peripheral = peripheral
        self.central = central
        super.init()
        peripheral.delegate = self
    }

    // MARK: - TestoTransport

    public func addStateObserver(_ observer: @escaping (TestoConnectionState) -> Void) {
        stateObservers.append(observer)
    }

    public func addDataObserver(_ observer: @escaping ([UInt8]) -> Void) {
        dataObservers.append(observer)
    }

    public func connect(to identifier: UUID) {
        connect()
    }

    public func disconnect() {
        if peripheral.state == .connected || peripheral.state == .connecting {
            central.cancelPeripheralConnection(peripheral)
        } else {
            notifyDisconnected()
        }
    }

    public func send(_ bytes: [UInt8]) {
        guard let characteristic = writeCharacteristic else { return }
        let type: CBCharacteristicWriteType = characteristic.properties.contains(.write)
            ? .withResponse
            : .withoutResponse
        peripheral.writeValue(Data(bytes), for: characteristic, type: type)
    }

    // MARK: - Connection

    /// Opens the link to the peripheral.
    public func connect() {
        guard peripheral.state != .connected, peripheral.state != .connecting else { return }
        notifyState(.connecting)
        central.connect(peripheral, options: nil)
    }

    /// Starts the discovery of the testo GATT service.
    func prepareServices() {
        peripheral.discoverServices([TestoGATT.service])
    }

    /// Starts the discovery of the control and data characteristics.
    func prepareCharacteristics(for service: CBService) {
        peripheral.discoverCharacteristics([TestoGATT.write, TestoGATT.notify], for: service)
    }

    // MARK: - Notifications

    /// Publishes a state change to the handler and to all observers.
    func notifyState(_ state: TestoConnectionState) {
        onStateChange?(state)
        for observer in stateObservers {
            observer(state)
        }
    }

    /// Publishes the end of the link exactly once.
    func notifyDisconnected() {
        guard !isDisconnectNotified else { return }
        isDisconnectNotified = true
        notifyState(.disconnected)
    }

    private func notifyData(_ bytes: [UInt8]) {
        onData?(bytes)
        for observer in dataObservers {
            observer(bytes)
        }
    }
}

// MARK: - CBPeripheralDelegate

extension TestoBLETransport: CBPeripheralDelegate {
    public func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        if let error {
            notifyState(.failed("Service discovery failed: \(error.localizedDescription)"))
            return
        }
        guard let service = peripheral.services?.first(where: { $0.uuid == TestoGATT.service }) else {
            notifyState(.failed("The instrument does not expose the testo GATT service"))
            return
        }
        prepareCharacteristics(for: service)
    }

    public func peripheral(
        _ peripheral: CBPeripheral,
        didDiscoverCharacteristicsFor service: CBService,
        error: Error?
    ) {
        if let error {
            notifyState(.failed("Characteristic discovery failed: \(error.localizedDescription)"))
            return
        }
        guard let characteristics = service.characteristics else { return }

        for characteristic in characteristics {
            if characteristic.uuid == TestoGATT.write {
                writeCharacteristic = characteristic
            } else if characteristic.uuid == TestoGATT.notify {
                notifyCharacteristic = characteristic
                peripheral.setNotifyValue(true, for: characteristic)
            }
        }

        if writeCharacteristic == nil {
            notifyState(.failed("The instrument does not expose the write characteristic"))
        }
    }

    public func peripheral(
        _ peripheral: CBPeripheral,
        didUpdateNotificationStateFor characteristic: CBCharacteristic,
        error: Error?
    ) {
        if let error {
            notifyState(.failed("Notification subscription failed: \(error.localizedDescription)"))
            return
        }
        guard characteristic.isNotifying, !isReady else { return }
        isReady = true
        notifyState(.ready)
    }

    public func peripheral(
        _ peripheral: CBPeripheral,
        didUpdateValueFor characteristic: CBCharacteristic,
        error: Error?
    ) {
        if let error {
            notifyState(.failed("Notification failed: \(error.localizedDescription)"))
            return
        }
        guard characteristic.uuid == TestoGATT.notify, let data = characteristic.value else { return }
        notifyData([UInt8](data))
    }

    public func peripheral(_ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: Error?) {
        if let error {
            notifyState(.failed("Write failed: \(error.localizedDescription)"))
        }
    }
}
