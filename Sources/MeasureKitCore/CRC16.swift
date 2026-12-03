import Foundation

/// CRC-16/MODBUS: reflected polynomial 0xA001, init 0xFFFF, no final XOR.
///
/// This is the checksum used by the testo BLE frame format. The canonical
/// check value for the algorithm is `CRC16-MODBUS("123456789") == 0x4B37`,
/// which `MeasureKitCoreTests` asserts.
public enum CRC16 {
    /// Computes the CRC-16/MODBUS checksum over `bytes`.
    @inline(__always)
    public static func modbus(_ bytes: [UInt8]) -> UInt16 {
        var crc: UInt16 = 0xFFFF
        for byte in bytes {
            crc ^= UInt16(byte)
            for _ in 0..<8 {
                if crc & 1 == 1 {
                    crc = (crc >> 1) ^ 0xA001
                } else {
                    crc >>= 1
                }
            }
        }
        return crc
    }

    /// Convenience overload for `Data`.
    @inline(__always)
    public static func modbus(_ data: Data) -> UInt16 {
        modbus([UInt8](data))
    }
}
