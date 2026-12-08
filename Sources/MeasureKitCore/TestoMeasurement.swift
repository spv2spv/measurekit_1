import Foundation

/// Status words that the instrument reports next to a measurement value.
public enum TestoValueStatus {
    /// The instrument did not produce a measurement for this channel.
    ///
    /// The value field still carries the last known (stale) number, so it must
    /// not be shown as a current reading.
    public static let noMeasurement: UInt16 = 0x0800
}

/// One measurement value of a single channel.
public struct TestoChannelReading: Codable, Equatable, Hashable, Sendable, Identifiable {
    /// Numeric identifier of the channel inside the instrument.
    public let channelId: UInt32
    /// Raw value as transmitted by the instrument.
    public let value: Float
    /// Status word that qualifies the value.
    public let status: UInt16
    /// Property name the instrument used, when the value did not come from a
    /// `Measurement.Values` frame (smart probes send one property per frame).
    public let label: String?

    public init(channelId: UInt32, value: Float, status: UInt16, label: String? = nil) {
        self.channelId = channelId
        self.value = value
        self.status = status
        self.label = label
    }

    public var id: UInt32 { channelId }

    /// `false` when the instrument explicitly reported "no measurement".
    ///
    /// Any other status word is treated as "has value"; the raw word stays
    /// available through `status` so that overrange and underrange conditions
    /// can be classified once the instrument specific tables are known.
    public var hasValue: Bool { (status & TestoValueStatus.noMeasurement) == 0 }
}

/// A decoded measurement frame: the property name and all channel values.
public struct TestoMeasurementSet: Equatable, Sendable {
    /// Name of the property the frame belongs to, e.g. `Measurement.Values`.
    public let property: String
    /// Values of all channels reported in this frame.
    public let readings: [TestoChannelReading]

    public init(property: String, readings: [TestoChannelReading]) {
        self.property = property
        self.readings = readings
    }

    /// Returns the reading of a single channel, if the frame contains it.
    public func reading(channelId: UInt32) -> TestoChannelReading? {
        readings.first { $0.channelId == channelId }
    }
}

/// A reply to a property read request.
public struct TestoPropertyReply: Equatable, Sendable {
    /// Name of the property that was read.
    public let property: String
    /// Raw, still undecoded value bytes.
    public let rawValue: [UInt8]

    public init(property: String, rawValue: [UInt8]) {
        self.property = property
        self.rawValue = rawValue
    }
}

/// Decoders for the payload formats used by the testo BLE protocol.
public enum TestoMeasurementDecoder {
    /// Name of the property that carries measurement values.
    public static let valuesProperty = "Measurement.Values"

    /// Decodes a `Measurement.Values` payload.
    ///
    /// Layout:
    /// ```
    /// name   | count (u32 LE) | count x [ channel id (u32 LE) |
    ///                                      value (f32 LE) |
    ///                                      status (u16 LE) ]
    /// ```
    public static func decodeValues(payload: [UInt8]) throws -> TestoMeasurementSet {
        var reader = ByteReader(payload)
        let name = try reader.readString()
        guard name == valuesProperty else {
            throw TestoDecodeError.unexpectedProperty(name)
        }

        let count = Int(try reader.readUInt32LE())
        // Each channel takes ten bytes. Validate before reserving: the count
        // comes straight from the wire and 0xFFFFFFFF would try to allocate
        // tens of gigabytes.
        guard count <= 512, reader.remaining >= count * 10 else {
            throw TestoDecodeError.truncated(needed: count * 10, available: reader.remaining)
        }
        var readings: [TestoChannelReading] = []
        readings.reserveCapacity(count)

        for _ in 0..<count {
            let channelId = try reader.readUInt32LE()
            let value = try reader.readFloat32LE()
            let status = try reader.readUInt16LE()
            readings.append(TestoChannelReading(channelId: channelId, value: value, status: status))
        }

        return TestoMeasurementSet(property: name, readings: readings)
    }

    /// Decodes a single value notification: `name | value f32 | status u16`.
    ///
    /// Smart probes (testo 915i, 549i, 115i) do not use `Measurement.Values`;
    /// every frame carries exactly one property.
    public static func decodePropertyValue(payload: [UInt8]) throws -> TestoChannelReading {
        var reader = ByteReader(payload)
        let name = try reader.readString()
        let value = try reader.readFloat32LE()
        // Some properties (battery, for example) omit the status word.
        let status = reader.remaining >= 2 ? try reader.readUInt16LE() : 0
        return TestoChannelReading(
            channelId: TestoPropertyChannel.id(for: name),
            value: value,
            status: status,
            label: name
        )
    }
}

/// Channels of the instruments that report one property per frame.
public enum TestoPropertyChannel {
    /// Properties that carry a measurement. Everything else the instrument
    /// pushes (`Errorstate`, `DataSync`, `Logging.*`) is not a reading.
    public static let measurands: Set<String> = [
        "Temperature",
        // Clamp thermometers (115i) report their sensor as LineTemperature;
        // it is a temperature measurement, not a separate quantity.
        "LineTemperature",
        "DifferentialPressure",
        "AbsolutePressure",
        "Pressure",
        "Humidity",
        "Velocity",
        "CO2",
        "CO2Concentration",
        // BatteryLevel is a status property: it must not appear as a channel
        // next to the temperature of the same probe.
    ]

    /// Stable channel identifier for a property name.
    ///
    /// FNV-1a with the top bit set: numeric channel ids of `Measurement.Values`
    /// are small, so a probe channel cannot collide with them.
    public static func id(for property: String) -> UInt32 {
        var hash: UInt32 = 2_166_136_261
        for byte in property.utf8 {
            hash ^= UInt32(byte)
            hash = hash &* 16_777_619
        }
        return 0x8000_0000 | (hash & 0x7FFF_FFFF)
    }

    /// Unit of a probe property, when it is known.
    public static func unit(for property: String) -> String {
        switch property {
        case "Temperature", "LineTemperature": return "°C"
        case "Humidity": return "%RH"
        case "BatteryLevel": return "%"
        case "Velocity": return "m/s"
        case "CO2", "CO2Concentration": return "ppm"
        case "DifferentialPressure", "AbsolutePressure", "Pressure": return "Pa"
        default: return ""
        }
    }

    /// Physical quantity of a probe property.
    public static func quantity(for property: String) -> TestoQuantity {
        switch property {
        case "Temperature", "LineTemperature": return .temperature
        case "Humidity": return .humidity
        case "Velocity": return .velocity
        case "CO2", "CO2Concentration": return .carbonDioxide
        case "DifferentialPressure": return .differentialPressure
        case "AbsolutePressure", "Pressure": return .pressure
        default: return .unknown
        }
    }
}

/// Decoders and encoders for named properties.
public enum TestoProperty {
    /// Encodes a property name into the payload of a read request.
    ///
    /// The name is sent as a `UInt32` length followed by the UTF-8 bytes.
    public static func encodeName(_ name: String) -> [UInt8] {
        let utf8 = Array(name.utf8)
        var payload: [UInt8] = []
        let length = UInt32(utf8.count)
        payload.append(UInt8(length & 0xFF))
        payload.append(UInt8((length >> 8) & 0xFF))
        payload.append(UInt8((length >> 16) & 0xFF))
        payload.append(UInt8((length >> 24) & 0xFF))
        payload.append(contentsOf: utf8)
        return payload
    }

    /// Decodes a property reply.
    ///
    /// The reply starts with the property name; everything after it is kept as
    /// raw bytes because the value encoding depends on the property type.
    public static func decodeReply(payload: [UInt8]) throws -> TestoPropertyReply {
        var reader = ByteReader(payload)
        let name = try reader.readString()
        return TestoPropertyReply(property: name, rawValue: reader.remainingBytes())
    }
}
