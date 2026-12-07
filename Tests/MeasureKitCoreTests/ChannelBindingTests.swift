import Foundation
import XCTest

@testable import MeasureKitCore

/// Channels of two probes must stay separate even when the probes report the
/// same property and therefore the same `channelId`.
final class ChannelBindingTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_700_000_000)
    private let temperatureId = TestoPropertyChannel.id(for: "Temperature")
    private let humidityId = TestoPropertyChannel.id(for: "Humidity")

    // MARK: - Fixtures

    private func makeProbe(id: String, model: String, serial: String) -> ProbeIdentity {
        ProbeIdentity(
            id: id,
            instrument: TestoInstrumentIdentity(
                displayName: "T\(model) SN:\(serial)",
                modelIdentifier: model,
                serialNumber: serial,
                firmwareVersion: "1.00",
                deviceIdentifier: id
            )
        )
    }

    private func temperature(_ value: Float) -> TestoChannelReading {
        TestoChannelReading(
            channelId: temperatureId,
            value: value,
            status: 0,
            label: "Temperature"
        )
    }

    private func humidity(_ value: Float) -> TestoChannelReading {
        TestoChannelReading(
            channelId: humidityId,
            value: value,
            status: 0,
            label: "Humidity"
        )
    }

    private func makeTwoProbeRecording() -> (MeasurementRecording, ProbeIdentity, ProbeIdentity) {
        let first = makeProbe(id: "probe-a", model: "915i", serial: "111")
        let second = makeProbe(id: "probe-b", model: "605i", serial: "222")
        let recording = MeasurementRecording(
            title: "Two probes",
            instrument: first.instrument,
            probes: [first, second],
            startedAt: start,
            samples: [
                MeasurementSample(
                    timestamp: start,
                    probeID: first.id,
                    readings: [temperature(26.5)]
                ),
                MeasurementSample(
                    timestamp: start.addingTimeInterval(1),
                    probeID: second.id,
                    readings: [temperature(21.5), humidity(45.5)]
                ),
            ]
        )
        return (recording, first, second)
    }

    // MARK: - Keys

    func testTwoProbesWithTheSameTemperatureStaySeparate() {
        let (recording, first, second) = makeTwoProbeRecording()

        XCTAssertEqual(recording.channelKeys, [
            ChannelKey(probeID: first.id, channelId: temperatureId),
            ChannelKey(probeID: second.id, channelId: temperatureId),
            ChannelKey(probeID: second.id, channelId: humidityId),
        ])

        // The legacy property still reports one numeric channel.
        XCTAssertEqual(recording.channelIds, [temperatureId, humidityId])

        // A sample of probe B cannot answer for the channel of probe A.
        XCTAssertNil(recording.reading(
            for: ChannelKey(probeID: first.id, channelId: temperatureId),
            in: recording.samples[1]
        ))
        XCTAssertEqual(
            recording.reading(
                for: ChannelKey(probeID: second.id, channelId: temperatureId),
                in: recording.samples[1]
            )?.value,
            21.5
        )
    }

    func testStatisticsKeepEqualChannelsOfTwoProbesApart() throws {
        let (recording, first, second) = makeTwoProbeRecording()

        let statistics = RecordingStatistics.channels(recording: recording)
        XCTAssertEqual(statistics.count, 3)

        let firstTemperature = try XCTUnwrap(
            statistics.first { $0.key == ChannelKey(probeID: first.id, channelId: temperatureId) }
        )
        XCTAssertEqual(firstTemperature.minimum, 26.5, accuracy: 0.0001)
        XCTAssertEqual(firstTemperature.count, 1)
        XCTAssertEqual(firstTemperature.probe.serialNumber, "111")

        let secondTemperature = try XCTUnwrap(
            statistics.first { $0.key == ChannelKey(probeID: second.id, channelId: temperatureId) }
        )
        XCTAssertEqual(secondTemperature.minimum, 21.5, accuracy: 0.0001)
        XCTAssertEqual(secondTemperature.probe.serialNumber, "222")

        let groups = RecordingStatistics.groups(recording: recording)
        XCTAssertEqual(groups.count, 2)
        XCTAssertEqual(groups.map(\.sampleCount), [1, 1])
        XCTAssertEqual(groups[0].channels.count, 1)
        XCTAssertEqual(groups[1].channels.count, 2)
        XCTAssertEqual(groups[1].channels.first?.probe.serialNumber, "222")
    }

    // MARK: - Store

    func testStorePersistsSamplesOfSeveralProbes() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("measurekit-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }

        let (recording, first, second) = makeTwoProbeRecording()
        let store = RecordingStore(fileURL: url)
        store.startRecording(
            title: "Two probes",
            instrument: first.instrument,
            probes: [first, second]
        )
        store.append([temperature(26.5)], probeID: first.id, timestamp: start)
        store.append(
            [temperature(21.5), humidity(45.5)],
            probeID: second.id,
            timestamp: start.addingTimeInterval(1)
        )
        XCTAssertNotNil(store.stopRecording())

        let loaded = RecordingStore(fileURL: url)
        loaded.load()
        let stored = try XCTUnwrap(loaded.recordings.first)

        XCTAssertEqual(stored.probes, [first, second])
        XCTAssertEqual(stored.samples.count, 2)
        XCTAssertEqual(stored.samples.map(\.probeID), [Optional(first.id), Optional(second.id)])
        XCTAssertEqual(stored.samples[1].readings.count, 2)
        XCTAssertEqual(stored.channelKeys.count, 3)
        XCTAssertEqual(stored.probeSummary, "915i S/N 111 · 605i S/N 222")
    }

    func testActiveSnapshotIsRestoredWithoutStoredList() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("measurekit-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }

        let (_, first, second) = makeTwoProbeRecording()
        let store = RecordingStore(fileURL: url)
        store.startRecording(title: "Running", instrument: first.instrument, probes: [first, second])
        store.append([temperature(26.5)], probeID: first.id, timestamp: start)
        store.persistActiveSnapshot()

        let loaded = RecordingStore(fileURL: url)
        loaded.load()

        let restored = try XCTUnwrap(loaded.recordings.first)
        XCTAssertEqual(restored.probes, [first, second])
        XCTAssertEqual(restored.samples.count, 1)
        XCTAssertEqual(restored.samples[0].probeID, first.id)
    }

    func testLegacyRecordingWithoutProbeBindingsStillLoads() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("measurekit-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }

        let legacy = """
        [
          {
            "id": "11111111-1111-1111-1111-111111111111",
            "title": "Old",
            "instrument": {
              "displayName": "testo 550s",
              "modelIdentifier": "testo 550s",
              "serialNumber": "1234567"
            },
            "startedAt": "2024-01-01T10:00:00.000Z",
            "samples": [
              {
                "id": "22222222-2222-2222-2222-222222222222",
                "timestamp": "2024-01-01T10:00:01.000Z",
                "readings": [
                  {"channelId": 1, "value": 23.7, "status": 0}
                ]
              }
            ]
          }
        ]
        """
        try legacy.write(to: url, atomically: true, encoding: .utf8)

        let store = RecordingStore(fileURL: url)
        store.load()
        let recording = try XCTUnwrap(store.recordings.first)

        XCTAssertTrue(recording.probes.isEmpty)
        XCTAssertNil(recording.samples.first?.probeID)
        XCTAssertEqual(recording.channelKeys, [ChannelKey(probeID: nil, channelId: 1)])
        XCTAssertEqual(recording.probeIdentities.count, 1)
        XCTAssertEqual(recording.probeIdentities[0].instrument.serialNumber, "1234567")

        let files = TJFExporter().exportFiles(recording: recording)
        XCTAssertEqual(files.count, 1)
        XCTAssertNil(files[0].probeID)
        let document = try XCTUnwrap(
            JSONSerialization.jsonObject(with: files[0].data) as? [String: Any]
        )
        let device = try XCTUnwrap(document["device"] as? [String: Any])
        XCTAssertEqual(device["serial"] as? String, "1234567")
    }

    // MARK: - TJF

    func testTJFExportsOneDocumentPerProbe() throws {
        let (recording, first, second) = makeTwoProbeRecording()

        let files = TJFExporter().exportFiles(recording: recording)
        XCTAssertEqual(files.count, 2)
        XCTAssertEqual(files.map(\.probeID), [Optional(first.id), Optional(second.id)])
        XCTAssertEqual(files.map(\.probeLabel), ["915i S/N 111", "605i S/N 222"])

        let firstDocument = try XCTUnwrap(
            JSONSerialization.jsonObject(with: files[0].data) as? [String: Any]
        )
        let firstDevice = try XCTUnwrap(firstDocument["device"] as? [String: Any])
        XCTAssertEqual(firstDevice["serial"] as? String, "111")
        XCTAssertEqual(firstDevice["name"] as? String, "T915i SN:111")
        let firstChannels = try XCTUnwrap(firstDocument["channels"] as? [[String: Any]])
        XCTAssertEqual(firstChannels.count, 1)
        let firstValues = try XCTUnwrap(firstChannels[0]["values"] as? [[String: Any]])
        XCTAssertEqual(firstValues.count, 1)
        let firstValue = try XCTUnwrap(firstValues[0]["value"] as? Double)
        XCTAssertEqual(firstValue, 26.5, accuracy: 0.0001)

        let secondDocument = try XCTUnwrap(
            JSONSerialization.jsonObject(with: files[1].data) as? [String: Any]
        )
        let secondDevice = try XCTUnwrap(secondDocument["device"] as? [String: Any])
        XCTAssertEqual(secondDevice["serial"] as? String, "222")
        let secondChannels = try XCTUnwrap(secondDocument["channels"] as? [[String: Any]])
        XCTAssertEqual(secondChannels.count, 2)

        // A single document would attribute the second probe's channels to the
        // first device, so the old API refuses to produce one.
        XCTAssertTrue(TJFExporter().export(recording: recording).isEmpty)
    }

    // MARK: - CSV

    func testCSVHasOneColumnPerProbeAndNoCrossFilledValues() {
        let (recording, _, _) = makeTwoProbeRecording()

        let csv = CSVExporter().export(recording: recording)
        let lines = csv.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)

        XCTAssertEqual(lines.count, 3)
        XCTAssertTrue(lines[0].contains("Temperature [°C] — 915i S/N 111"))
        XCTAssertTrue(lines[0].contains("Temperature [°C] — 605i S/N 222"))
        XCTAssertTrue(lines[0].contains("Humidity [%RH] — 605i S/N 222"))

        // First row: only the first probe has a value; the other columns stay
        // empty instead of borrowing the second probe's temperature.
        XCTAssertTrue(lines[1].hasSuffix(",26.500,,"))
        // Second row: both channels of the second probe, the first column empty.
        XCTAssertTrue(lines[2].hasSuffix(",21.500,45.500"))
    }

    // MARK: - Recording session

    func testDisconnectingOneProbeDoesNotEndTheRecording() throws {
        let store = RecordingStore()
        let session = RecordingSession(store: store)
        let first = makeProbe(id: "probe-a", model: "915i", serial: "111")
        let second = makeProbe(id: "probe-b", model: "605i", serial: "222")

        session.start(title: "Two", primary: first, additional: [second])
        session.append([temperature(26.5)], from: first.id, timestamp: start)
        session.append([temperature(21.5)], from: second.id, timestamp: start.addingTimeInterval(1))

        XCTAssertFalse(session.probeDisconnected(first.id))
        XCTAssertTrue(session.isActive)
        XCTAssertFalse(session.isWriting(first.id))
        XCTAssertTrue(session.isWriting(second.id))

        // Frames of the disconnected probe are ignored; the other one writes.
        session.append([temperature(26.6)], from: first.id, timestamp: start.addingTimeInterval(2))
        session.append([temperature(21.6)], from: second.id, timestamp: start.addingTimeInterval(3))

        let recording = try XCTUnwrap(session.stop())
        XCTAssertEqual(recording.probes, [first, second])
        XCTAssertEqual(
            recording.samples.map(\.probeID),
            [Optional(first.id), Optional(second.id), Optional(second.id)]
        )
        XCTAssertEqual(recording.samples.count, 3)
        XCTAssertFalse(session.isActive)
        XCTAssertEqual(store.recordings.count, 1)
    }

    func testDisconnectingTheLastProbeFinishesTheRecording() {
        let store = RecordingStore()
        let session = RecordingSession(store: store)
        let first = makeProbe(id: "probe-a", model: "915i", serial: "111")
        let second = makeProbe(id: "probe-b", model: "605i", serial: "222")

        session.start(title: "Two", primary: first, additional: [second])
        session.append([temperature(26.5)], from: first.id, timestamp: start)

        XCTAssertFalse(session.probeDisconnected(first.id))
        XCTAssertTrue(session.probeDisconnected(second.id))

        XCTAssertFalse(session.isActive)
        XCTAssertNil(store.activeRecording)
        XCTAssertEqual(store.recordings.count, 1)
        XCTAssertEqual(store.recordings[0].probes, [first, second])
    }
}
