import Foundation

/// Errors raised while decoding binary payloads.
public enum TestoDecodeError: Error, Equatable {
    /// The payload ended before the requested number of bytes could be read.
    case truncated(needed: Int, available: Int)
    /// A length-prefixed string could not be decoded.
    case invalidString
    /// The payload did not contain the property that was expected.
    case unexpectedProperty(String)
}

/// A cursor over a byte payload that reads little-endian values.
///
/// The testo BLE protocol encodes every multi-byte integer in little-endian
/// order and every string as a `UInt32` length followed by that many ASCII
/// bytes.
public struct ByteReader {
    private let bytes: [UInt8]
    private var offset: Int

    public init(_ bytes: [UInt8]) {
        self.bytes = bytes
        self.offset = 0
    }

    /// Number of bytes that have not been consumed yet.
    public var remaining: Int { bytes.count - offset }

    /// Total number of bytes in the payload.
    public var count: Int { bytes.count }

    /// Reads a single byte.
    public mutating func readUInt8() throws -> UInt8 {
        try require(1)
        defer { offset += 1 }
        return bytes[offset]
    }

    /// Reads a little-endian `UInt16`.
    public mutating func readUInt16LE() throws -> UInt16 {
        try require(2)
        defer { offset += 2 }
        return UInt16(bytes[offset]) | (UInt16(bytes[offset + 1]) << 8)
    }

    /// Reads a little-endian `UInt32`.
    public mutating func readUInt32LE() throws -> UInt32 {
        try require(4)
        defer { offset += 4 }
        return UInt32(bytes[offset])
            | (UInt32(bytes[offset + 1]) << 8)
            | (UInt32(bytes[offset + 2]) << 16)
            | (UInt32(bytes[offset + 3]) << 24)
    }

    /// Reads a little-endian `Int32`.
    public mutating func readInt32LE() throws -> Int32 {
        Int32(bitPattern: try readUInt32LE())
    }

    /// Reads a little-endian IEEE-754 `Float`.
    public mutating func readFloat32LE() throws -> Float {
        Float(bitPattern: try readUInt32LE())
    }

    /// Reads a length-prefixed string (`UInt32` length + UTF-8 bytes).
    public mutating func readString() throws -> String {
        let length = Int(try readUInt32LE())
        let raw = try readBytes(length)
        guard let string = String(data: Data(raw), encoding: .utf8) else {
            throw TestoDecodeError.invalidString
        }
        return string
    }

    /// Reads `count` raw bytes.
    public mutating func readBytes(_ count: Int) throws -> [UInt8] {
        guard count >= 0 else {
            throw TestoDecodeError.truncated(needed: count, available: remaining)
        }
        try require(count)
        defer { offset += count }
        return Array(bytes[offset..<(offset + count)])
    }

    /// Returns the bytes that have not been consumed yet.
    public func remainingBytes() -> [UInt8] {
        guard offset < bytes.count else { return [] }
        return Array(bytes[offset...])
    }

    private func require(_ count: Int) throws {
        guard remaining >= count else {
            throw TestoDecodeError.truncated(needed: count, available: remaining)
        }
    }
}
