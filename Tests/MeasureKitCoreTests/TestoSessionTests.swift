import XCTest

@testable import MeasureKitCore

/// A transport that records everything and can inject frames.
final class MockTransport: TestoTransport {
    let identifier = UUID()

    var onStateChange: ((TestoConnectionState) -> Void)?
    var onData: (([UInt8]) -> Void)?

    private(set) var sent: [[UInt8]] = []
    private(set) var connectCount = 0
    private(set) var disconnectCount = 0

    private var stateObservers: [(TestoConnectionState) -> Void] = []
    private var dataObservers: [([UInt8]) -> Void] = []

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

    private func emit(_ state: TestoConnectionState) {
        onStateChange?(state)
        for observer in stateObservers {
            observer(state)
        }
    }
}

/// Scheduler that runs the work immediately.
final class ImmediateScheduler: TestoScheduler {
    func schedule(after delay: TimeInterval, _ work: @escaping () -> Void) {
        work()
    }
}

final class TestoSessionTests: XCTestCase {
    private func bytes(_ hex: String) -> [UInt8] {
        hex.split(separator: " ").compactMap { UInt8($0, radix: 16) }
    }

    private func makeSession() -> (MockTransport, TestoSession) {
        let transport = MockTransport()
        let session = TestoSession(transport: transport)
        session.scheduler = ImmediateScheduler()
        return (transport, session)
    }

    func testSendsHandshakeWhenTransportBecomesReady() {
        let (transport, session) = makeSession()
        session.start(identifier: UUID())

        XCTAssertEqual(transport.connectCount, 1)
        XCTAssertEqual(transport.sent.count, 5)
        XCTAssertEqual(transport.sent[0], bytes("56 00 03 00 00 00 0C 69 02 3E 81"))
        XCTAssertEqual(transport.sent[1], bytes("20 00 00 00 00 00 07 7B"))
        XCTAssertEqual(transport.sent[2], bytes("11 00 00 00 00 00 03 5A"))
        XCTAssertEqual(transport.sent[3], bytes("20 01 00 00 00 00 3A BB"))
        XCTAssertEqual(transport.sent[4], bytes("11 04 00 00 00 00 F2 9A"))
    }

    func testDoesNotRepeatHandshakeOnSecondReadyEvent() {
        let (transport, session) = makeSession()
        session.start(identifier: UUID())
        transport.onStateChange?(.ready)
        XCTAssertEqual(transport.sent.count, 5)
    }

    func testDecodesPushedMeasurement() throws {
        let (transport, session) = makeSession()

        var payload: [UInt8] = []
        payload.append(contentsOf: [18, 0, 0, 0])
        payload.append(contentsOf: Array("Measurement.Values".utf8))
        payload.append(contentsOf: [1, 0, 0, 0])
        payload.append(contentsOf: [0x01, 0x00, 0x00, 0x00])
        payload.append(contentsOf: [0x00, 0x00, 0x40, 0x41])  // 12.0f
        payload.append(contentsOf: [0x00, 0x00])

        let frame = TestoFrame(command: TestoCommand.notification.rawValue, sequence: 0x80, payload: payload)

        var received: TestoMeasurementSet?
        session.onMeasurement = { measurements, _ in received = measurements }

        transport.deliver(frame.encoded())

        XCTAssertEqual(received?.readings.count, 1)
        XCTAssertEqual(received?.readings[0].channelId, 0x01)
        XCTAssertEqual(received?.readings[0].value ?? 0, 12.0, accuracy: 0.0001)
    }

    func testReportsProtocolErrorsWithoutCrashing() {
        let (transport, session) = makeSession()
        var reported = false
        session.onProtocolError = { _ in reported = true }

        var corrupted = bytes("56 00 03 00 00 00 0C 69 02 3E 81")
        corrupted[6] ^= 0xFF
        transport.deliver(corrupted)

        XCTAssertTrue(reported)
    }

    func testReadPropertyUsesIncrementingSequence() {
        let (transport, session) = makeSession()
        session.start(identifier: UUID())

        session.readProperty("Device.Name")
        session.readProperty("Device.Serial")

        XCTAssertEqual(transport.sent.count, 7)
        XCTAssertEqual(transport.sent[5][0], TestoCommand.get.rawValue)
        XCTAssertEqual(transport.sent[5][1], 0x05)
        XCTAssertEqual(transport.sent[6][1], 0x06)
    }

    func testDeliversSmartProbeProperty() {
        let (transport, session) = makeSession()
        var received: TestoMeasurementSet?
        session.onMeasurement = { set, _ in received = set }

        var payload: [UInt8] = [11, 0, 0, 0]
        payload.append(contentsOf: Array("Temperature".utf8))
        payload.append(contentsOf: [0xF1, 0x7A, 0xD5, 0x41])
        payload.append(contentsOf: [0x01, 0x00])
        let frame = TestoFrame(
            command: TestoCommand.notification.rawValue,
            sequence: 0x80,
            payload: payload
        )

        transport.deliver(frame.encoded())

        XCTAssertEqual(received?.property, "Temperature")
        XCTAssertEqual(received?.readings.first?.label, "Temperature")
        XCTAssertEqual(received?.readings.first?.value ?? 0, 26.686, accuracy: 0.01)
    }

    func testDeliversClampProbeLineTemperature() {
        let (transport, session) = makeSession()
        var received: TestoMeasurementSet?
        session.onMeasurement = { set, _ in received = set }

        // The 115i reports its pipe sensor as LineTemperature.
        var payload: [UInt8] = [15, 0, 0, 0]
        payload.append(contentsOf: Array("LineTemperature".utf8))
        payload.append(contentsOf: [0xF1, 0x7A, 0xD5, 0x41])
        payload.append(contentsOf: [0x01, 0x00])
        let frame = TestoFrame(
            command: TestoCommand.notification.rawValue,
            sequence: 0x80,
            payload: payload
        )

        transport.deliver(frame.encoded())

        XCTAssertEqual(received?.property, "LineTemperature")
        XCTAssertEqual(received?.readings.first?.label, "LineTemperature")
        XCTAssertEqual(
            received?.readings.first?.channelId,
            TestoPropertyChannel.id(for: "LineTemperature")
        )
        XCTAssertEqual(received?.readings.first?.value ?? 0, 26.686, accuracy: 0.01)
        XCTAssertEqual(TestoPropertyChannel.unit(for: "LineTemperature"), "°C")
        XCTAssertEqual(TestoPropertyChannel.quantity(for: "LineTemperature"), .temperature)
    }

    func testIgnoresNotificationsThatAreNotMeasurements() {
        let (transport, session) = makeSession()
        var measurements = 0
        var errors = 0
        session.onMeasurement = { _, _ in measurements += 1 }
        session.onProtocolError = { _ in errors += 1 }

        // Instruments push Errorstate, DataSync and battery frames too; they
        // are expected traffic, not protocol errors and not measurement
        // channels.
        var bogus = TestoProperty.encodeName("Errorstate")
        bogus.append(contentsOf: [0x00])
        let bad = TestoFrame(command: TestoCommand.notification.rawValue, sequence: 0x80, payload: bogus)

        var batteryPayload = TestoProperty.encodeName("BatteryLevel")
        batteryPayload.append(contentsOf: [0x33, 0x33, 0xCB, 0x40]) // 6.35 %
        batteryPayload.append(contentsOf: [0x01, 0x00])
        let battery = TestoFrame(command: TestoCommand.notification.rawValue, sequence: 0x82, payload: batteryPayload)

        var payload: [UInt8] = [18, 0, 0, 0]
        payload.append(contentsOf: Array("Measurement.Values".utf8))
        payload.append(contentsOf: [1, 0, 0, 0])
        payload.append(contentsOf: [0x01, 0x00, 0x00, 0x00])
        payload.append(contentsOf: [0x00, 0x00, 0x40, 0x41])
        payload.append(contentsOf: [0x00, 0x00])
        let good = TestoFrame(command: TestoCommand.notification.rawValue, sequence: 0x81, payload: payload)

        transport.deliver(bad.encoded() + battery.encoded() + good.encoded())

        XCTAssertEqual(measurements, 1)
        XCTAssertEqual(errors, 0)
    }

    func testStopDisconnectsTransport() {
        let (transport, session) = makeSession()
        session.start(identifier: UUID())
        session.stop()
        XCTAssertEqual(transport.disconnectCount, 1)
    }
}
