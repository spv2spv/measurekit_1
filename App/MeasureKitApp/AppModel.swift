import Combine
import CoreBluetooth
import Foundation
import MeasureKitBLE
import MeasureKitCore
import MeasureKitProbes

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

/// Central owner of the application state.
///
/// The model owns the Bluetooth central, the multi-probe manager, the channel
/// registry and the store of the recorded measurements. Several probes can be
/// connected at the same time; `ProbeManager` keeps one `ProbeConnection` per
/// probe and the published properties below are the mirror of the active one,
/// so the screens that were written for a single instrument keep working.
final class AppModel: ObservableObject {

    // MARK: - Published state

    /// Instruments that were found during the current scan.
    @Published private(set) var discoveredDevices: [TestoBLEDevice] = []

    /// Whether a scan is currently running.
    @Published private(set) var isScanning = false

    /// State of the connection to the active probe.
    @Published private(set) var connectionState: TestoConnectionState = .idle

    /// The active probe.
    @Published private(set) var connectedDevice: TestoBLEDevice?

    /// Every connected probe, in connection order.
    @Published private(set) var connectedProbes: [ProbeConnection] = []

    /// The probe the screens show.
    @Published private(set) var activeProbeID: UUID?

    /// Identity of the active probe.
    @Published private(set) var instrument: TestoInstrumentIdentity?

    /// The most recent reading of every channel of the active probe.
    @Published private(set) var channelReadings: [UInt32: TestoChannelReading] = [:]

    /// The most recent frames, newest first.
    @Published private(set) var recentFrames: [FrameDiagnostic] = []

    /// All stored recordings, newest first.
    @Published private(set) var recordings: [MeasurementRecording] = []

    /// Human readable description of the Bluetooth authorisation state.
    @Published private(set) var bluetoothDescription: String = TestoBluetoothAuthorization.description

    /// Whether a recording is currently being written.
    @Published private(set) var isRecording = false

    /// Bumped when any connected probe receives a measurement.
    ///
    /// The active probe already refreshes the mirrors; this counter makes the
    /// overview of all probes redraw when a probe that is not active measures.
    @Published private(set) var probeDataRevision = 0

    /// Probes that started the active recording, in start order.
    @Published private(set) var recordingProbes: [ProbeIdentity] = []

    /// Technical keys of the probes that still deliver frames into the
    /// active recording.
    @Published private(set) var recordingWritingProbeIDs: Set<String> = []

    /// The last property reply of an instrument, shown for diagnostics.
    @Published private(set) var lastPropertyReply: String?

    /// Moment the last measurement frame of the active probe arrived; the live
    /// screen uses it to show that the values have gone stale.
    @Published private(set) var lastMeasurementAt: Date?

    /// Last frame of the active probe that could not be decoded, shown on the
    /// diagnostics screen instead of raising an alert for every push.
    @Published private(set) var lastProtocolError: String?

    /// Recent values of every channel of the active probe, for the live chart.
    @Published private(set) var history: [UInt32: [ChannelPoint]] = [:]

    /// Measurement settings of the active probe.
    @Published private(set) var configuration: MeasurementConfiguration = .default

    /// The last error that is shown as an alert.
    @Published var errorMessage: String?

    // MARK: - Owned objects

    /// The channel descriptions of the known instrument models.
    private(set) var registry: TestoChannelRegistry

    /// The store of the recorded measurements.
    let store: RecordingStore

    private let central: TestoBLECentral
    private let probes: ProbeManager

    /// The recording across probes; keeps the participants and ignores frames
    /// of probes that stopped writing.
    private let recordingSession: RecordingSession

    /// The probe whose data the published mirrors currently hold.
    private var mirroredProbeID: UUID?

    /// Number of frames kept for the diagnostics screen.
    private let frameHistoryLimit = 25

    // MARK: - Life cycle

    init() {
        registry = AppModel.loadRegistry()

        let store = RecordingStore(fileURL: AppModel.recordingsFileURL())
        self.store = store
        recordingSession = RecordingSession(store: store)

        central = TestoBLECentral(queue: .main)
        probes = ProbeManager()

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
        connectionState.userDescription
    }

    /// The channels of the active probe.
    var channels: [TestoChannelDescriptor] {
        guard let probe = probes.activeProbe else { return [] }
        return channels(for: probe)
    }

    /// The channels of one probe: the known channels of its model first, then
    /// every channel it reported without being in the table.
    func channels(for probe: ProbeConnection) -> [TestoChannelDescriptor] {
        let modelIdentifier = probe.instrument?.modelIdentifier

        var result = modelIdentifier.map { registry.channels(forModel: $0) } ?? []
        var known = Set(result.map(\.channelId))

        for channelId in probe.readings.keys.sorted() where !known.contains(channelId) {
            known.insert(channelId)
            result.append(descriptor(
                for: channelId,
                modelIdentifier: modelIdentifier,
                readings: probe.readings
            ))
        }

        return result
    }

    /// The device with the given identifier, connected or discovered.
    ///
    /// The discovered list is cleared on every scan, so the live screen must
    /// not depend on it alone.
    func device(withId id: UUID) -> TestoBLEDevice? {
        if let probe = probes.probe(id: id) { return probe.device }
        return discoveredDevices.first { $0.id == id }
    }

    /// The probe with the given identifier, when it is connected.
    func probe(withId id: UUID) -> ProbeConnection? {
        probes.probe(id: id)
    }

    /// Channels of the active probe that are not hidden in its settings.
    var visibleChannels: [TestoChannelDescriptor] {
        guard let probe = probes.activeProbe else { return [] }
        return visibleChannels(for: probe)
    }

    /// Channels of one probe that are not hidden in its settings.
    func visibleChannels(for probe: ProbeConnection) -> [TestoChannelDescriptor] {
        channels(for: probe).filter { !probe.configuration.hiddenChannels.contains($0.channelId) }
    }

    /// The last reading of a channel, if the channel has been reported.
    func reading(for channelId: UInt32) -> TestoChannelReading? {
        channelReadings[channelId]
    }

    /// Number of connected probes that can write a measurement.
    var readyProbeCount: Int {
        probes.connectedProbes.filter { $0.isReady && $0.instrument != nil }.count
    }

    /// Whether a probe currently writes into the active recording.
    func isWritingRecording(_ probe: ProbeConnection) -> Bool {
        recordingSession.isWriting(probe.id.uuidString)
    }

    /// Compact summary of all probes of the active recording.
    var recordingProbeSummary: String {
        recordingProbes.map(\.shortLabel).joined(separator: " · ")
    }

    /// Compact summary of the probes that still write.
    var recordingWritingProbeSummary: String {
        recordingProbes
            .filter { recordingWritingProbeIDs.contains($0.id) }
            .map(\.shortLabel)
            .joined(separator: " · ")
    }

    /// The formatted value of a channel of the active probe.
    func valueText(for channelId: UInt32) -> String {
        guard let probe = probes.activeProbe else { return "—" }
        return valueText(for: channelId, of: probe)
    }

    /// The formatted value of a channel of one probe, or an em dash when the
    /// probe did not deliver a measurement.
    func valueText(for channelId: UInt32, of probe: ProbeConnection) -> String {
        guard let reading = probe.readings[channelId], reading.hasValue else {
            return "—"
        }

        let descriptor = descriptor(
            for: channelId,
            modelIdentifier: probe.instrument?.modelIdentifier,
            readings: probe.readings
        )
        let value = smoothed(reading.value, channelId: channelId, probe: probe)
        let configuration = probe.configuration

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

    /// The unit of a channel of the active probe after the configured conversion.
    func unit(for channelId: UInt32) -> String {
        guard let probe = probes.activeProbe else { return "" }
        return unit(for: channelId, of: probe)
    }

    /// The unit of a channel of one probe after its configured conversion.
    func unit(for channelId: UInt32, of probe: ProbeConnection) -> String {
        let descriptor = descriptor(
            for: channelId,
            modelIdentifier: probe.instrument?.modelIdentifier,
            readings: probe.readings
        )
        switch descriptor.quantity {
        case .temperature: return probe.configuration.temperatureUnit.symbol
        case .pressure, .differentialPressure: return probe.configuration.pressureUnit.symbol
        default: return descriptor.unit
        }
    }

    // MARK: - Measurement configuration

    func setTemperatureUnit(_ unit: TemperatureUnit) {
        guard let probe = probes.activeProbe else { return }
        probe.configuration.temperatureUnit = unit
        configuration = probe.configuration
        persistConfiguration(of: probe)
    }

    func setPressureUnit(_ unit: PressureUnit) {
        guard let probe = probes.activeProbe else { return }
        probe.configuration.pressureUnit = unit
        configuration = probe.configuration
        persistConfiguration(of: probe)
    }

    func setDamping(_ value: Double) {
        guard let probe = probes.activeProbe else { return }
        probe.configuration.damping = min(max(value, 0), 0.9)
        probe.smoothed.removeAll()
        configuration = probe.configuration
        persistConfiguration(of: probe)
    }

    func setChannel(_ channelId: UInt32, hidden: Bool) {
        guard let probe = probes.activeProbe else { return }
        if hidden {
            probe.configuration.hiddenChannels.insert(channelId)
        } else {
            probe.configuration.hiddenChannels.remove(channelId)
        }
        configuration = probe.configuration
        persistConfiguration(of: probe)
    }

    private func persistConfiguration(of probe: ProbeConnection) {
        guard let model = probe.instrument?.modelIdentifier else { return }
        MeasurementConfigurationStore.save(probe.configuration, model: model)
    }

    /// Exponential smoothing used when damping is on. The stored recording
    /// keeps the raw values, only the display is smoothed.
    private func smoothed(_ value: Float, channelId: UInt32, probe: ProbeConnection) -> Float {
        let damping = probe.configuration.damping
        guard damping > 0 else { return value }
        let previous = probe.smoothed[channelId] ?? value
        let next = previous + (value - previous) * Float(1 - damping)
        probe.smoothed[channelId] = next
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
    /// probe reported, then a generic name.
    private func descriptor(
        for channelId: UInt32,
        modelIdentifier: String?,
        readings: [UInt32: TestoChannelReading]
    ) -> TestoChannelDescriptor {
        if let known = registry.descriptor(forChannelId: channelId, modelIdentifier: modelIdentifier) {
            return known
        }
        if let label = readings[channelId]?.label {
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
        if isScanning, probes.activeProbe == nil {
            connectionState = .discovering
        }
    }

    /// Stops the search for instruments.
    func stopScan() {
        central.stopScan()
        isScanning = false
        if probes.activeProbe == nil, connectionState == .discovering {
            connectionState = .idle
        }
    }

    // MARK: - Connection

    /// Connects to an instrument that was found while scanning.
    ///
    /// A probe that is already connected stays connected; the application keeps
    /// one link per probe. The new probe becomes the active one.
    func connect(to device: TestoBLEDevice) {
        stopScan()
        probes.connect(to: device)
    }

    /// Makes the probe the one the screens show.
    ///
    /// A running recording collects every participating probe; switching the
    /// screen therefore does not end it and does not change what is recorded.
    func activate(_ probeID: UUID) {
        probes.activate(probeID)
    }

    /// Closes the connection to one probe and leaves the others untouched.
    ///
    /// A running recording keeps going on the other probes; the last one that
    /// leaves finishes it (see `reconcileRecording`).
    func disconnect(_ probeID: UUID) {
        probes.disconnect(probeID)
    }

    /// Closes the connection to the active probe.
    func disconnect() {
        guard let activeProbeID = probes.activeProbeID else { return }
        disconnect(activeProbeID)
    }

    // MARK: - Recording

    /// Starts a new recording on every ready probe.
    ///
    /// The active probe is the primary one; the others are written into the
    /// same recording, each sample tagged with the probe it came from.
    func startRecording(title: String? = nil) {
        let ready = probes.connectedProbes.filter { $0.isReady && $0.instrument != nil }
        guard let primary = ready.first(where: { $0.id == probes.activeProbeID }) ?? ready.first,
              primary.instrument != nil else {
            errorMessage = "No instrument is ready."
            return
        }

        let identities = ready.compactMap { probe -> ProbeIdentity? in
            guard let instrument = probe.instrument else { return nil }
            return ProbeIdentity(id: probe.id.uuidString, instrument: instrument)
        }
        guard let primaryIdentity = identities.first(where: { $0.id == primary.id.uuidString }) else {
            errorMessage = "No instrument is ready."
            return
        }

        let resolvedTitle = title?.trimmingCharacters(in: .whitespacesAndNewlines)
        let name: String
        if let resolvedTitle, !resolvedTitle.isEmpty {
            name = resolvedTitle
        } else {
            name = "Measurement \(Formatting.timestamp(Date()))"
        }

        recordingSession.start(title: name, primary: primaryIdentity, additional: identities)
        recordingProbes = recordingSession.participants
        recordingWritingProbeIDs = recordingSession.writingProbeIDs
        isRecording = recordingSession.isActive
    }

    /// Finishes the running recording and stores it.
    func stopRecording() {
        recordingSession.stop()
        recordingProbes = []
        recordingWritingProbeIDs = []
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
        probes.configurationProvider = { device in
            let model = ProbeCatalog.model(forAdvertisement: device.name)?.id ?? device.name
            return MeasurementConfigurationStore.load(model: model)
        }

        probes.onConnectRequest = { [weak self] device in
            self?.central.connect(to: device)
        }

        probes.onDisconnectRequest = { [weak self] device in
            self?.central.disconnect(from: device)
        }

        probes.onChange = { [weak self] in
            self?.syncMirrors()
        }

        probes.onMeasurement = { [weak self] probe, measurement, date in
            self?.storeMeasurement(measurement, from: probe, at: date)
        }

        probes.onProbeUpdate = { [weak self] _ in
            self?.probeDataRevision += 1
        }

        probes.onPropertyReply = { [weak self] probe, reply in
            guard let self, probe.id == self.probes.activeProbeID else { return }
            self.handle(propertyReply: reply, from: probe)
        }

        probes.onRawFrame = { [weak self] probe, frame in
            guard let self, probe.id == self.probes.activeProbeID else { return }
            self.handle(rawFrame: frame)
        }

        probes.onError = { [weak self] message in
            self?.errorMessage = message
        }

        central.onDeviceDiscovered = { [weak self] device in
            guard let self else { return }
            if let index = self.discoveredDevices.firstIndex(where: { $0.id == device.id }) {
                self.discoveredDevices[index] = device
            } else {
                self.discoveredDevices.append(device)
            }
        }

        central.onTransportReady = { [weak self] transport in
            self?.probes.transportReady(transport)
        }

        central.onTransportDisconnected = { [weak self] transport in
            self?.probes.transportDisconnected(transport)
        }

        central.onScanStateChange = { [weak self] scanning in
            guard let self else { return }
            self.isScanning = scanning
            guard self.probes.activeProbe == nil else { return }
            if scanning {
                self.connectionState = .discovering
            } else if self.connectionState == .discovering {
                self.connectionState = .idle
            }
        }

        central.onError = { [weak self] message in
            self?.errorMessage = message
        }

        // A failed connection attempt belongs to one probe; the other probes
        // must not be touched by it.
        central.onConnectionFailed = { [weak self] probeID, reason in
            guard let self else { return }
            self.errorMessage = reason
            self.probes.fail(probeID, reason: reason)
        }

        store.onChange = { [weak self] in
            guard let self else { return }
            self.recordings = self.store.recordings
            self.isRecording = self.store.activeRecording != nil
        }
    }

    /// Copies the state of the active probe into the published properties.
    ///
    /// Keeping the mirror means the live screen, the settings and the recording
    /// keep working with one active probe while the others keep measuring.
    private func syncMirrors() {
        let newActiveProbeID = probes.activeProbeID

        if newActiveProbeID != mirroredProbeID {
            // The diagnostics belong to one probe; frames and replies of the
            // previous one must not leak into the new screen.
            recentFrames = []
            lastPropertyReply = nil
            mirroredProbeID = newActiveProbeID
        }

        connectedProbes = probes.connectedProbes
        activeProbeID = newActiveProbeID

        if let probe = probes.activeProbe {
            connectionState = probe.state
            connectedDevice = probe.device
            instrument = probe.instrument
            channelReadings = probe.readings
            history = probe.history
            lastMeasurementAt = probe.lastMeasurementAt
            lastProtocolError = probe.lastProtocolError
            configuration = probe.configuration
        } else {
            connectedDevice = nil
            instrument = nil
            channelReadings = [:]
            history = [:]
            lastMeasurementAt = nil
            lastProtocolError = nil
            configuration = .default
            if connectionState != .discovering {
                connectionState = .idle
            }
        }

        // A recording loses one participant when its probe goes away; only the
        // last one finishes the recording.
        reconcileRecording()
    }

    /// Drops probes that left the recording and finishes it on the last one.
    private func reconcileRecording() {
        // Copy the set: `probeDisconnected` mutates it.
        for probeID in Array(recordingSession.writingProbeIDs) {
            let stillConnected = probes.connectedProbes.contains { $0.id.uuidString == probeID }
            if !stillConnected {
                _ = recordingSession.probeDisconnected(probeID)
            }
        }

        recordingProbes = recordingSession.participants
        recordingWritingProbeIDs = recordingSession.writingProbeIDs
        isRecording = recordingSession.isActive
    }

    private func storeMeasurement(
        _ measurement: TestoMeasurementSet,
        from probe: ProbeConnection,
        at date: Date
    ) {
        TestoLog.app.debug(
            "measurement from \(probe.device.name, privacy: .public): \(measurement.readings.count) channels"
        )

        guard recordingSession.isWriting(probe.id.uuidString) else { return }
        recordingSession.append(measurement.readings, from: probe.id.uuidString, timestamp: date)
    }

    private func handle(propertyReply: TestoPropertyReply, from probe: ProbeConnection) {
        TestoLog.app.notice(
            "reply \(propertyReply.property, privacy: .public) = \(Formatting.hex(propertyReply.rawValue), privacy: .public)"
        )
        lastPropertyReply = "\(probe.device.name) · \(propertyReply.property) → "
            + Formatting.hex(propertyReply.rawValue)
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
}
