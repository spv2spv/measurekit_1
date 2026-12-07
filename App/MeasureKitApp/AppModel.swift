import Combine
import CoreBluetooth
import Foundation
import MeasureKitBLE
import MeasureKitCore

/// One frame of the instrument protocol, kept for the diagnostics screen.
struct FrameDiagnostic: Identifiable, Equatable {
    /// Stable identity for the SwiftUI list.
    let id: UUID

    /// Moment the frame was received.
    let timestamp: Date

    /// Command byte of the frame.
    let command: UInt8

    /// Sequence byte of the frame.
    let sequence: UInt8

    /// Raw payload of the frame, without the checksums.
    let payload: [UInt8]

    init(
        id: UUID = UUID(),
        timestamp: Date,
        command: UInt8,
        sequence: UInt8,
        payload: [UInt8]
    ) {
        self.id = id
        self.timestamp = timestamp
        self.command = command
        self.sequence = sequence
        self.payload = payload
    }

    /// The payload as a hex string.
    var hexPayload: String {
        Formatting.hex(payload)
    }
}

/// A value of one channel over time, kept for the chart.
struct ChannelPoint: Identifiable, Equatable {
    let id = UUID()
    let date: Date
    let value: Float
}

/// Central owner of the application state.
///
/// The model owns the Bluetooth central, the protocol session, the channel
/// registry and the store of the recorded measurements. Every change of the
/// user interface state is published, so the SwiftUI views only read from it.
final class AppModel: ObservableObject {

    // MARK: - Published state

    /// Instruments that were found during the current scan.
    @Published private(set) var discoveredDevices: [TestoBLEDevice] = []

    /// Whether a scan is currently running.
    @Published private(set) var isScanning = false

    /// State of the connection to the instrument.
    @Published private(set) var connectionState: TestoConnectionState = .idle

    /// The instrument the app is currently working with.
    @Published private(set) var connectedDevice: TestoBLEDevice?

    /// Identity of the connected instrument.
    @Published private(set) var instrument: TestoInstrumentIdentity?

    /// The most recent reading of every channel that has been reported.
    @Published private(set) var channelReadings: [UInt32: TestoChannelReading] = [:]

    /// The most recent frames, newest first.
    @Published private(set) var recentFrames: [FrameDiagnostic] = []

    /// All stored recordings, newest first.
    @Published private(set) var recordings: [MeasurementRecording] = []

    /// Human readable description of the Bluetooth authorisation state.
    @Published private(set) var bluetoothDescription: String = TestoBluetoothAuthorization.description

    /// Whether a recording is currently being written.
    @Published private(set) var isRecording = false

    /// The last property reply of the instrument, shown for diagnostics.
    @Published private(set) var lastPropertyReply: String?

    /// Moment the last measurement frame arrived; the live screen uses it to
    /// show that the values have gone stale.
    @Published private(set) var lastMeasurementAt: Date?

    /// Last frame that could not be decoded, shown on the diagnostics screen
    /// instead of raising an alert for every push.
    @Published private(set) var lastProtocolError: String?

    /// Recent values of every channel, for the live chart.
    @Published private(set) var history: [UInt32: [ChannelPoint]] = [:]

    /// Number of points kept per channel.
    private let historyLimit = 600

    /// Measurement settings of the connected instrument.
    @Published private(set) var configuration: MeasurementConfiguration = .default

    /// Instrument model the settings belong to.
    private var configurationModel: String?

    /// Smoothed values of the damping filter.
    private var smoothedValues: [UInt32: Float] = [:]

    /// The last error that is shown as an alert.
    @Published var errorMessage: String?

    // MARK: - Owned objects

    /// The channel descriptions of the known instrument models.
    private(set) var registry: TestoChannelRegistry

    /// The store of the recorded measurements.
    let store: RecordingStore

    private let central: TestoBLECentral
    private var session: TestoSession?
    private var transport: TestoBLETransport?

    /// Number of frames kept for the diagnostics screen.
    private let frameHistoryLimit = 25

    // MARK: - Life cycle

    init() {
        registry = AppModel.loadRegistry()

        let store = RecordingStore(fileURL: AppModel.recordingsFileURL())
        self.store = store

        central = TestoBLECentral(queue: .main)

        wireUp()
        store.load()
        recordings = store.recordings
        isRecording = store.activeRecording != nil
        bluetoothDescription = TestoBluetoothAuthorization.description
    }

    // MARK: - Derived state

    /// The Bluetooth authorisation state as reported by CoreBluetooth.
    var bluetoothStatus: CBManagerAuthorization {
        TestoBluetoothAuthorization.status
    }

    /// `true` when the user has to grant Bluetooth access first.
    var bluetoothNeedsPermission: Bool {
        let status = TestoBluetoothAuthorization.status
        return status == .denied || status == .restricted
    }

    /// A readable description of the connection state.
    var connectionStateDescription: String {
        AppModel.describe(connectionState)
    }

    /// The channels that are shown on the live screen.
    ///
    /// The known channels of the instrument model come first, channels that
    /// were reported without being known are appended.
    var channels: [TestoChannelDescriptor] {
        let modelIdentifier = instrument?.modelIdentifier

        var result = modelIdentifier.map { registry.channels(forModel: $0) } ?? []
        var known = Set(result.map(\.channelId))

        for channelId in channelReadings.keys.sorted() where !known.contains(channelId) {
            known.insert(channelId)
            result.append(descriptor(for: channelId, modelIdentifier: modelIdentifier))
        }

        return result
    }

    /// The device with the given identifier, connected or discovered.
    ///
    /// The discovered list is cleared on every scan, so the live screen must
    /// not depend on it alone.
    func device(withId id: UUID) -> TestoBLEDevice? {
        if let connectedDevice, connectedDevice.id == id { return connectedDevice }
        return discoveredDevices.first { $0.id == id }
    }

    /// Channels that are shown on the live screen.
    var visibleChannels: [TestoChannelDescriptor] {
        channels.filter { !configuration.hiddenChannels.contains($0.channelId) }
    }

    /// The last reading of a channel, if the channel has been reported.
    func reading(for channelId: UInt32) -> TestoChannelReading? {
        channelReadings[channelId]
    }

    /// The formatted value of a channel, or an em dash when the instrument did
    /// not deliver a measurement.
    func valueText(for channelId: UInt32) -> String {
        guard let reading = channelReadings[channelId], reading.hasValue else {
            return "—"
        }

        let descriptor = descriptor(for: channelId, modelIdentifier: instrument?.modelIdentifier)
        let value = smoothed(reading.value, channelId: channelId)

        switch descriptor.quantity {
        case .temperature:
            let celsius = configuration.temperatureUnit.toCelsius(value, unit: descriptor.unit)
            return Formatting.value(configuration.temperatureUnit.fromCelsius(celsius),
                                    unit: configuration.temperatureUnit.symbol)
        case .pressure, .differentialPressure:
            let pascal = pascals(value, unit: descriptor.unit)
            return Formatting.value(configuration.pressureUnit.fromPascal(pascal),
                                    unit: configuration.pressureUnit.symbol)
        default:
            return Formatting.value(value, unit: descriptor.unit)
        }
    }

    /// The unit of a channel after the configured conversion.
    func unit(for channelId: UInt32) -> String {
        let descriptor = descriptor(for: channelId, modelIdentifier: instrument?.modelIdentifier)
        switch descriptor.quantity {
        case .temperature: return configuration.temperatureUnit.symbol
        case .pressure, .differentialPressure: return configuration.pressureUnit.symbol
        default: return descriptor.unit
        }
    }

    // MARK: - Measurement configuration

    func setTemperatureUnit(_ unit: TemperatureUnit) {
        configuration.temperatureUnit = unit
        persistConfiguration()
    }

    func setPressureUnit(_ unit: PressureUnit) {
        configuration.pressureUnit = unit
        persistConfiguration()
    }

    func setDamping(_ value: Double) {
        configuration.damping = min(max(value, 0), 0.9)
        smoothedValues.removeAll()
        persistConfiguration()
    }

    func setChannel(_ channelId: UInt32, hidden: Bool) {
        if hidden {
            configuration.hiddenChannels.insert(channelId)
        } else {
            configuration.hiddenChannels.remove(channelId)
        }
        persistConfiguration()
    }

    private func persistConfiguration() {
        guard let configurationModel else { return }
        MeasurementConfigurationStore.save(configuration, model: configurationModel)
    }

    /// Exponential smoothing used when damping is on. The stored recording
    /// keeps the raw values, only the display is smoothed.
    private func smoothed(_ value: Float, channelId: UInt32) -> Float {
        let damping = configuration.damping
        guard damping > 0 else { return value }
        let previous = smoothedValues[channelId] ?? value
        let next = previous + (value - previous) * Float(1 - damping)
        smoothedValues[channelId] = next
        return next
    }

    /// Converts a pressure value of the instrument unit to pascal.
    private func pascals(_ value: Float, unit: String) -> Float {
        switch unit {
        case "hPa", "mbar": return value * 100
        case "bar": return value * 100_000
        case "kPa": return value * 1_000
        default: return value
        }
    }

    /// Description of a channel: the registry first, then the property name the
    /// instrument reported, then a generic name.
    private func descriptor(for channelId: UInt32, modelIdentifier: String?) -> TestoChannelDescriptor {
        if let known = registry.descriptor(forChannelId: channelId, modelIdentifier: modelIdentifier) {
            return known
        }
        if let label = channelReadings[channelId]?.label {
            if let model = modelIdentifier,
               let spec = ProbeCatalog.model(id: model)?.channel(for: label) {
                return TestoChannelDescriptor(
                    channelId: channelId,
                    name: spec.name,
                    unit: spec.unit,
                    quantity: spec.quantity
                )
            }
            return TestoChannelDescriptor(
                channelId: channelId,
                name: label,
                unit: TestoPropertyChannel.unit(for: label),
                quantity: TestoPropertyChannel.quantity(for: label)
            )
        }
        return TestoChannelRegistry.fallbackDescriptor(forChannelId: channelId)
    }

    // MARK: - Scanning

    /// Starts a search for instruments.
    func startScan() {
        refreshBluetoothAuthorization()

        guard !bluetoothNeedsPermission else {
            errorMessage = "Bluetooth access is not granted for MeasureKit. "
                + "Enable it in the system Settings and try again."
            return
        }

        discoveredDevices.removeAll()
        central.startScan()
        isScanning = central.isScanningNow
        if isScanning {
            connectionState = .discovering
        }
    }

    /// Stops the search for instruments.
    func stopScan() {
        central.stopScan()
        isScanning = false
        if connectionState == .discovering {
            connectionState = .idle
        }
    }

    // MARK: - Connection

    /// Connects to an instrument that was found while scanning.
    func connect(to device: TestoBLEDevice) {
        guard connectionState != .ready, connectionState != .connecting else { return }

        // Replacing a connected instrument is a single operation: the old link
        // is closed before the new one is opened.
        if let connectedDevice, connectedDevice.id != device.id {
            disconnect()
        }

        stopScan()
        connectedDevice = device

        // Smart probes advertise as "T915i SN:83237649", so the model and the
        // serial number are known before the first measurement.
        let probe = ProbeCatalog.model(forAdvertisement: device.name)
        instrument = TestoInstrumentIdentity(
            displayName: probe?.displayName ?? device.name,
            modelIdentifier: probe?.id ?? device.name,
            serialNumber: ProbeCatalog.serialNumber(fromAdvertisement: device.name),
            firmwareVersion: nil,
            deviceIdentifier: device.id.uuidString
        )
        channelReadings = [:]
        history = [:]
        recentFrames = []
        lastMeasurementAt = nil
        smoothedValues = [:]

        let model = instrument?.modelIdentifier ?? device.name
        configurationModel = model
        configuration = MeasurementConfigurationStore.load(model: model)

        connectionState = .connecting
        central.connect(to: device)
    }

    /// Closes the connection to the instrument.
    func disconnect() {
        session?.stop()
        session = nil
        transport = nil
        connectedDevice = nil
        instrument = nil
        channelReadings = [:]
        history = [:]
        smoothedValues = [:]
        connectionState = .disconnected
        stopRecording()
    }

    // MARK: - Recording

    /// Starts a new recording of the connected instrument.
    func startRecording(title: String? = nil) {
        guard let instrument else {
            errorMessage = "No instrument is connected."
            return
        }

        let resolvedTitle = title?.trimmingCharacters(in: .whitespacesAndNewlines)
        let name: String
        if let resolvedTitle, !resolvedTitle.isEmpty {
            name = resolvedTitle
        } else {
            name = "Measurement \(Formatting.timestamp(Date()))"
        }

        store.startRecording(title: name, instrument: instrument)
        isRecording = true
    }

    /// Finishes the running recording and stores it.
    func stopRecording() {
        guard store.activeRecording != nil else {
            isRecording = false
            return
        }
        store.stopRecording()
        isRecording = false
    }

    /// Removes a recording from the store.
    func delete(_ recording: MeasurementRecording) {
        store.delete(recording.id)
    }

    /// Removes every recording from the store.
    func removeAllRecordings() {
        store.removeAll()
    }

    /// Writes the recordings to the application support directory.
    func persistRecordings() {
        store.persist()
    }

    /// Called when the application moves into the background.
    func applicationDidEnterBackground() {
        persistRecordings()
        // A suspended app can be terminated; the running recording would be
        // lost otherwise.
        store.persistActiveSnapshot()
    }

    // MARK: - Bluetooth authorisation

    /// Reads the current Bluetooth authorisation state again.
    func refreshBluetoothAuthorization() {
        bluetoothDescription = TestoBluetoothAuthorization.description
    }

    // MARK: - Wiring

    private func wireUp() {
        central.onDeviceDiscovered = { [weak self] device in
            guard let self else { return }
            if let index = self.discoveredDevices.firstIndex(where: { $0.id == device.id }) {
                self.discoveredDevices[index] = device
            } else {
                self.discoveredDevices.append(device)
            }
        }

        central.onTransportReady = { [weak self] transport in
            self?.attachSession(to: transport)
        }

        central.onTransportDisconnected = { [weak self] transport in
            self?.handleTransportDisconnected(transport)
        }

        central.onScanStateChange = { [weak self] scanning in
            guard let self else { return }
            self.isScanning = scanning
            if scanning {
                self.connectionState = .discovering
            } else if self.connectionState == .discovering {
                self.connectionState = .idle
            }
        }

        central.onError = { [weak self] message in
            guard let self else { return }
            self.errorMessage = message

            // A failure while the link is being opened belongs to the
            // connection attempt and is shown in the live screen as well.
            if self.connectionState == .connecting {
                self.connectionState = .failed(message)
            }
        }

        store.onChange = { [weak self] in
            guard let self else { return }
            self.recordings = self.store.recordings
            self.isRecording = self.store.activeRecording != nil
        }
    }

    /// Creates the protocol session on top of a connected transport.
    ///
    /// The central hands the transport over before the GATT setup is finished,
    /// so the session is subscribed to the transport before the transport
    /// announces that the link is ready.
    private func attachSession(to transport: TestoBLETransport) {
        self.transport = transport

        let session = TestoSession(transport: transport)
        self.session = session

        session.onMeasurement = { [weak self] measurement, date in
            self?.handle(measurement: measurement, at: date)
        }

        session.onPropertyReply = { [weak self] reply in
            self?.handle(propertyReply: reply)
        }

        session.onStateChange = { [weak self] state in
            self?.handle(state: state)
        }

        session.onProtocolError = { [weak self] error in
            self?.lastProtocolError = error.localizedDescription
        }

        session.onRawFrame = { [weak self] frame in
            self?.handle(rawFrame: frame)
        }

        session.start(identifier: transport.identifier)
    }

    private func handle(measurement: TestoMeasurementSet, at date: Date) {
        TestoLog.app.debug("measurement with \(measurement.readings.count) channels")
        lastMeasurementAt = date
        lastProtocolError = nil
        for reading in measurement.readings {
            channelReadings[reading.channelId] = reading

            guard reading.hasValue else { continue }
            var points = history[reading.channelId, default: []]
            points.append(ChannelPoint(date: date, value: reading.value))
            if points.count > historyLimit {
                points.removeFirst(points.count - historyLimit)
            }
            history[reading.channelId] = points
        }

        // Channels without a measurement are written as well: the export marks
        // them as "empty" instead of dropping them silently.
        if store.activeRecording != nil {
            store.append(measurement.readings, timestamp: date)
        }
    }

    /// Reads the identity properties once the session is up. Without this the
    /// serial number and the firmware version stay empty in the TJF export.
    private func requestInstrumentIdentity() {
        guard let session else { return }
        session.readProperty("DeviceInfo")
        session.readProperty("FirmwareVersion")
        session.readProperty("Serial")
    }

    private func handle(propertyReply: TestoPropertyReply) {
        TestoLog.app.notice(
            "reply \(propertyReply.property, privacy: .public) = \(Formatting.hex(propertyReply.rawValue), privacy: .public)"
        )
        lastPropertyReply = "\(propertyReply.property) → \(Formatting.hex(propertyReply.rawValue))"

        // String valued properties are `u32 length + bytes`, the same shape the
        // request uses.
        var reader = ByteReader(propertyReply.rawValue)
        guard let value = try? reader.readString(), !value.isEmpty else { return }
        guard var identity = instrument else { return }

        switch propertyReply.property {
        case "FirmwareVersion", "BleFirmwareVersion":
            identity.firmwareVersion = value
        case "Serial":
            identity.serialNumber = value
        default:
            return
        }
        instrument = identity
    }

    private func handle(rawFrame frame: TestoFrame) {
        let diagnostic = FrameDiagnostic(
            timestamp: Date(),
            command: frame.command,
            sequence: frame.sequence,
            payload: frame.payload
        )

        recentFrames.insert(diagnostic, at: 0)
        if recentFrames.count > frameHistoryLimit {
            recentFrames.removeLast(recentFrames.count - frameHistoryLimit)
        }
    }

    private func handle(state: TestoConnectionState) {
        connectionState = state

        switch state {
        case .ready:
            requestInstrumentIdentity()
        case .failed(let reason):
            errorMessage = reason
        case .disconnected:
            channelReadings = [:]
            stopRecording()
        default:
            break
        }
    }

    private func handleTransportDisconnected(_ transport: TestoBLETransport) {
        guard self.transport === transport || self.transport == nil else { return }

        self.transport = nil
        session = nil
        connectedDevice = nil
        instrument = nil
        channelReadings = [:]
        smoothedValues = [:]
        connectionState = .disconnected
        stopRecording()
    }

    // MARK: - Static helpers

    /// Reads the channel registry from the application bundle.
    private static func loadRegistry() -> TestoChannelRegistry {
        guard let url = Bundle.main.url(forResource: "device-profiles", withExtension: "json"),
              let data = try? Data(contentsOf: url) else {
            return .empty
        }

        do {
            return try TestoChannelRegistry.load(from: data)
        } catch {
            return .empty
        }
    }

    /// The file the recordings are stored in.
    private static func recordingsFileURL() -> URL? {
        let fileManager = FileManager.default

        guard let base = try? fileManager.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        ) else {
            return nil
        }

        let directory = base.appendingPathComponent("MeasureKit", isDirectory: true)
        if !fileManager.fileExists(atPath: directory.path) {
            try? fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        }

        return directory.appendingPathComponent("recordings.json")
    }

    /// A readable description of a connection state.
    private static func describe(_ state: TestoConnectionState) -> String {
        switch state {
        case .idle:
            return "Not connected"
        case .discovering:
            return "Searching for instruments"
        case .connecting:
            return "Connecting"
        case .ready:
            return "Connected"
        case .disconnected:
            return "Disconnected"
        case .failed(let reason):
            return "Connection failed: \(reason)"
        }
    }
}
