import Foundation
import MeasureKitBLE
import MeasureKitCore
import MeasureKitProbes
import XCTest

/// A transport that records everything and can inject frames.
final class MockTransport: TestoTransport {
    let identifier: UUID

    var onStateChange: ((TestoConnectionState) -> Void)?
    var onData: (([UInt8]) -> Void)?

    private(set) var sent: [[UInt8]] = []
    private(set) var connectCount = 0
    private(set) var disconnectCount = 0

    private var stateObservers: [(TestoConnectionState) -> Void] = []
    private var dataObservers: [([UInt8]) -> Void] = []

    init(identifier: UUID) {
        self.identifier = identifier
    }

    func addStateObserver(_ observer: @escaping (TestoConnectionState) -> Void) {
        stateObservers.append(observer)
    }

    func addDataObserver(_ observer: @escaping ([UInt8]) -> Void) {
        dataObservers.append(observer)
    }

    func connect(to identifier: UUID) {
        connectCount += 1
        emit(.ready)
    }

    func disconnect() {
        disconnectCount += 1
        emit(.disconnected)
    }

    func send(_ bytes: [UInt8]) {
        sent.append(bytes)
    }

    func deliver(_ bytes: [UInt8]) {
        onData?(bytes)
        for observer in dataObservers {
            observer(bytes)
        }
    }

    func emit(_ state: TestoConnectionState) {
        onStateChange?(state)
        for observer in stateObservers {
            observer(state)
        }
    }
}

/// Scheduler that runs the delayed handshake part immediately.
final class ImmediateScheduler: TestoScheduler {
    func schedule(after delay: TimeInterval, _ work: @escaping () -> Void) {
        work()
    }
}

/// Several probes in one application at the same time.
final class MultiProbeTests: XCTestCase {
    private let temperatureId = TestoPropertyChannel.id(for: "Temperature")
    private let humidityId = TestoPropertyChannel.id(for: "Humidity")

    private func makeManager() -> ProbeManager {
        let manager = ProbeManager()
        manager.sessionScheduler = ImmediateScheduler()
        return manager
    }

    private func makeDevice(_ name: String) -> TestoBLEDevice {
        TestoBLEDevice(id: UUID(), name: name, rssi: -42)
    }

    /// Connects the probe and hands the manager a transport, as the central
    /// does after the link is up.
    private func attach(_ manager: ProbeManager, for device: TestoBLEDevice) -> MockTransport {
        manager.connect(to: device)
        let transport = MockTransport(identifier: device.id)
        manager.transportReady(transport)
        return transport
    }

    private func notification(_ property: String, _ value: Float) -> [UInt8] {
        var payload = TestoProperty.encodeName(property)
        let bits = value.bitPattern.littleEndian
        payload.append(contentsOf: withUnsafeBytes(of: bits) { Array($0) })
        payload.append(contentsOf: [0x01, 0x00])
        return TestoFrame(
            command: TestoCommand.notification.rawValue,
            sequence: 0x80,
            payload: payload
        ).encoded()
    }

    // MARK: - Connecting

    func testConnectingASecondProbeKeepsTheFirstConnected() {
        let manager = makeManager()
        let first = makeDevice("T915i SN:111")
        let second = makeDevice("T605i SN:222")

        let firstTransport = attach(manager, for: first)
        let secondTransport = attach(manager, for: second)

        XCTAssertEqual(manager.connectedProbes.count, 2)
        XCTAssertEqual(manager.activeProbeID, second.id)
        XCTAssertTrue(manager.probe(id: first.id)?.isReady == true)
        XCTAssertTrue(manager.probe(id: second.id)?.isReady == true)
        XCTAssertEqual(manager.probe(id: second.id)?.instrument?.modelIdentifier, "605i")
        XCTAssertEqual(firstTransport.disconnectCount, 0)
        XCTAssertEqual(secondTransport.disconnectCount, 0)
    }

    func testSmartProbeWithSerialIsNotAskedForIdentity() {
        let manager = makeManager()
        let device = makeDevice("T915i SN:111")
        let transport = attach(manager, for: device)

        // Three startup frames and two resubscribe frames. No property reads:
        // the serial is already known from the advertisement, and the long
        // reads do not fit the 20-byte write of some probes.
        XCTAssertEqual(transport.sent.count, 5)
    }

    func testConnectingTheSameProbeAgainDoesNotRestartIt() {
        let manager = makeManager()
        let first = makeDevice("T915i SN:111")
        let second = makeDevice("T605i SN:222")

        let firstTransport = attach(manager, for: first)
        let secondTransport = attach(manager, for: second)

        manager.connect(to: first)

        XCTAssertEqual(manager.connectedProbes.count, 2)
        XCTAssertEqual(manager.activeProbeID, first.id)
        XCTAssertEqual(firstTransport.connectCount, 1)
        XCTAssertEqual(firstTransport.disconnectCount, 0)
        XCTAssertEqual(secondTransport.disconnectCount, 0)
    }

    // MARK: - Channels

    func testEachProbeKeepsItsOwnChannels() throws {
        let manager = makeManager()
        let first = makeDevice("T915i SN:111")
        let second = makeDevice("T605i SN:222")

        let firstTransport = attach(manager, for: first)
        let secondTransport = attach(manager, for: second)

        firstTransport.deliver(notification("Temperature", 26.5))
        secondTransport.deliver(notification("Temperature", 21.5))
        secondTransport.deliver(notification("Humidity", 45.5))

        let firstProbe = try XCTUnwrap(manager.probe(id: first.id))
        let secondProbe = try XCTUnwrap(manager.probe(id: second.id))

        XCTAssertEqual(firstProbe.readings[temperatureId]?.value ?? 0, 26.5, accuracy: 0.001)
        XCTAssertNil(firstProbe.readings[humidityId])
        XCTAssertEqual(secondProbe.readings[temperatureId]?.value ?? 0, 21.5, accuracy: 0.001)
        XCTAssertEqual(secondProbe.readings[humidityId]?.value ?? 0, 45.5, accuracy: 0.001)

        // The histories belong to the probe as well.
        XCTAssertEqual(firstProbe.history[temperatureId]?.last?.value ?? 0, 26.5, accuracy: 0.001)
        XCTAssertEqual(secondProbe.history[humidityId]?.last?.value ?? 0, 45.5, accuracy: 0.001)
        XCTAssertNil(firstProbe.history[humidityId])
    }

    func testEveryProbeFrameNotifiesTheOverview() throws {
        let manager = makeManager()
        let first = makeDevice("T915i SN:111")
        let second = makeDevice("T605i SN:222")

        let firstTransport = attach(manager, for: first)
        let secondTransport = attach(manager, for: second)

        var updated: [UUID] = []
        manager.onProbeUpdate = { updated.append($0.id) }

        // The first probe is not active any more; its frames still have to
        // refresh the overview of all probes.
        firstTransport.deliver(notification("Temperature", 26.5))
        secondTransport.deliver(notification("Humidity", 45.5))

        XCTAssertEqual(updated, [first.id, second.id])
        XCTAssertEqual(manager.activeProbeID, second.id)
    }

    func testFramesOnlyReachTheProbeTheyWereSentTo() throws {
        let manager = makeManager()
        let first = makeDevice("T915i SN:111")
        let second = makeDevice("T605i SN:222")

        let firstTransport = attach(manager, for: first)
        let secondTransport = attach(manager, for: second)

        firstTransport.deliver(notification("Temperature", 26.5))

        let secondProbe = try XCTUnwrap(manager.probe(id: second.id))
        XCTAssertTrue(secondProbe.readings.isEmpty)
        XCTAssertNil(secondProbe.lastMeasurementAt)

        secondTransport.deliver(notification("Temperature", 21.5))

        let firstProbe = try XCTUnwrap(manager.probe(id: first.id))
        XCTAssertEqual(firstProbe.readings[temperatureId]?.value ?? 0, 26.5, accuracy: 0.001)
        XCTAssertEqual(secondProbe.readings[temperatureId]?.value ?? 0, 21.5, accuracy: 0.001)
    }

    // MARK: - Active probe

    func testActivatingAnotherProbeSwitchesTheActiveMirror() throws {
        let manager = makeManager()
        let first = makeDevice("T915i SN:111")
        let second = makeDevice("T605i SN:222")

        let firstTransport = attach(manager, for: first)
        let secondTransport = attach(manager, for: second)
        firstTransport.deliver(notification("Temperature", 26.5))
        secondTransport.deliver(notification("Temperature", 21.5))

        manager.activate(first.id)
        XCTAssertEqual(manager.activeProbeID, first.id)
        let firstProbe = try XCTUnwrap(manager.activeProbe)
        XCTAssertEqual(firstProbe.id, first.id)
        XCTAssertEqual(firstProbe.readings[temperatureId]?.value ?? 0, 26.5, accuracy: 0.001)

        manager.activate(second.id)
        XCTAssertEqual(manager.activeProbeID, second.id)
        let secondProbe = try XCTUnwrap(manager.activeProbe)
        XCTAssertEqual(secondProbe.id, second.id)
        XCTAssertEqual(secondProbe.readings[temperatureId]?.value ?? 0, 21.5, accuracy: 0.001)
    }

    func testDisconnectingTheActiveProbeActivatesAnother() throws {
        let manager = makeManager()
        let first = makeDevice("T915i SN:111")
        let second = makeDevice("T605i SN:222")

        _ = attach(manager, for: first)
        _ = attach(manager, for: second)
        XCTAssertEqual(manager.activeProbeID, second.id)

        manager.disconnect(second.id)

        XCTAssertEqual(manager.connectedProbes.count, 1)
        XCTAssertEqual(manager.activeProbeID, first.id)
        XCTAssertEqual(try XCTUnwrap(manager.activeProbe).state, .ready)
    }

    // MARK: - Disconnecting

    func testDisconnectingOneProbeLeavesTheOtherRunning() throws {
        let manager = makeManager()
        let first = makeDevice("T915i SN:111")
        let second = makeDevice("T605i SN:222")

        let firstTransport = attach(manager, for: first)
        let secondTransport = attach(manager, for: second)

        manager.disconnect(first.id)

        XCTAssertNil(manager.probe(id: first.id))
        XCTAssertEqual(manager.connectedProbes.count, 1)
        XCTAssertEqual(manager.activeProbeID, second.id)
        XCTAssertEqual(firstTransport.disconnectCount, 1)
        XCTAssertEqual(secondTransport.disconnectCount, 0)

        // The second probe still receives measurements after the first one is
        // gone.
        secondTransport.deliver(notification("Temperature", 22.5))
        let secondProbe = try XCTUnwrap(manager.probe(id: second.id))
        XCTAssertEqual(secondProbe.readings[temperatureId]?.value ?? 0, 22.5, accuracy: 0.001)
        XCTAssertEqual(secondProbe.state, .ready)
    }

    func testAFailedProbeDoesNotDisturbTheOther() throws {
        let manager = makeManager()
        let first = makeDevice("T915i SN:111")
        let second = makeDevice("T605i SN:222")

        _ = attach(manager, for: first)
        let secondTransport = attach(manager, for: second)

        secondTransport.emit(.failed("the probe rejected the handshake"))

        XCTAssertNil(manager.probe(id: second.id))
        XCTAssertEqual(manager.connectedProbes.count, 1)
        XCTAssertEqual(manager.activeProbeID, first.id)
        XCTAssertTrue(try XCTUnwrap(manager.probe(id: first.id)).isReady)
    }

    // MARK: - Failures

    func testATransportWithoutAProbeIsClosed() {
        let manager = makeManager()
        let transport = MockTransport(identifier: UUID())

        manager.transportReady(transport)

        XCTAssertTrue(manager.connectedProbes.isEmpty)
        XCTAssertEqual(transport.disconnectCount, 1)
    }

    func testAFailedConnectionAttemptCancelsItsOwnLink() {
        let manager = makeManager()
        let first = makeDevice("T915i SN:111")
        let second = makeDevice("T605i SN:222")

        manager.connect(to: first)
        manager.connect(to: second)

        var disconnectRequests: [UUID] = []
        manager.onDisconnectRequest = { disconnectRequests.append($0.id) }

        manager.fail(first.id, reason: "The connection timed out")

        XCTAssertEqual(disconnectRequests, [first.id])
        XCTAssertNil(manager.probe(id: first.id))
        XCTAssertEqual(manager.connectedProbes.count, 1)
        XCTAssertEqual(manager.activeProbeID, second.id)
    }
}
