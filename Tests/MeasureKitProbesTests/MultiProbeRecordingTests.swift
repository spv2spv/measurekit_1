import Foundation
import MeasureKitBLE
import MeasureKitCore
import MeasureKitProbes
import XCTest

/// One recording across several probes, driven by the real probe manager and a
/// mock transport.
final class MultiProbeRecordingTests: XCTestCase {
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

    private func identity(of probe: ProbeConnection) throws -> ProbeIdentity {
        ProbeIdentity(
            id: probe.id.uuidString,
            instrument: try XCTUnwrap(probe.instrument)
        )
    }

    func testRecordingContinuesAfterOneProbeDisconnects() throws {
        let manager = makeManager()
        let firstDevice = makeDevice("T915i SN:111")
        let secondDevice = makeDevice("T605i SN:222")

        let firstTransport = attach(manager, for: firstDevice)
        let secondTransport = attach(manager, for: secondDevice)

        let firstProbe = try XCTUnwrap(manager.probe(id: firstDevice.id))
        let secondProbe = try XCTUnwrap(manager.probe(id: secondDevice.id))
        let firstIdentity = try identity(of: firstProbe)
        let secondIdentity = try identity(of: secondProbe)

        let store = RecordingStore()
        let session = RecordingSession(store: store)
        manager.onMeasurement = { probe, measurement, date in
            session.append(
                measurement.readings,
                from: probe.id.uuidString,
                timestamp: date
            )
        }

        session.start(title: "Two probes", primary: firstIdentity, additional: [secondIdentity])

        firstTransport.deliver(notification("Temperature", 26.5))
        secondTransport.deliver(notification("Temperature", 21.5))

        // The first probe goes away in the middle of the recording.
        manager.disconnect(firstDevice.id)
        XCTAssertFalse(session.probeDisconnected(firstDevice.id.uuidString))
        XCTAssertTrue(session.isActive)

        // A frame that still arrives on the closed link must not be recorded,
        // the second probe keeps writing.
        firstTransport.deliver(notification("Temperature", 99))
        secondTransport.deliver(notification("Humidity", 45.5))

        let recording = try XCTUnwrap(session.stop())
        XCTAssertEqual(recording.probes, [firstIdentity, secondIdentity])
        XCTAssertEqual(
            recording.samples.map(\.probeID),
            [Optional(firstIdentity.id), Optional(secondIdentity.id), Optional(secondIdentity.id)]
        )
        XCTAssertEqual(recording.samples.count, 3)

        let firstSample = recording.samples[0]
        XCTAssertEqual(firstSample.readings.first?.channelId, temperatureId)
        XCTAssertEqual(firstSample.readings.first?.value ?? 0, 26.5, accuracy: 0.0001)

        let lastSample = recording.samples[2]
        XCTAssertEqual(lastSample.readings.first?.channelId, humidityId)
        XCTAssertEqual(lastSample.readings.first?.value ?? 0, 45.5, accuracy: 0.0001)

        // No sample after the disconnect carries the removed probe.
        XCTAssertFalse(recording.samples.dropFirst(2).contains { $0.probeID == firstIdentity.id })
        XCTAssertEqual(store.recordings.count, 1)
    }

    func testLastDisconnectedProbeFinishesTheRecording() throws {
        let manager = makeManager()
        let firstDevice = makeDevice("T915i SN:111")
        let secondDevice = makeDevice("T605i SN:222")

        _ = attach(manager, for: firstDevice)
        _ = attach(manager, for: secondDevice)

        let firstIdentity = try identity(of: try XCTUnwrap(manager.probe(id: firstDevice.id)))
        let secondIdentity = try identity(of: try XCTUnwrap(manager.probe(id: secondDevice.id)))

        let store = RecordingStore()
        let session = RecordingSession(store: store)
        manager.onMeasurement = { probe, measurement, date in
            session.append(measurement.readings, from: probe.id.uuidString, timestamp: date)
        }

        session.start(title: "Two probes", primary: firstIdentity, additional: [secondIdentity])

        manager.disconnect(firstDevice.id)
        XCTAssertFalse(session.probeDisconnected(firstDevice.id.uuidString))
        XCTAssertTrue(session.isActive)

        manager.disconnect(secondDevice.id)
        XCTAssertTrue(session.probeDisconnected(secondDevice.id.uuidString))
        XCTAssertFalse(session.isActive)
        XCTAssertNil(store.activeRecording)
        XCTAssertEqual(store.recordings.count, 1)
        XCTAssertEqual(store.recordings[0].probes, [firstIdentity, secondIdentity])
    }
}
