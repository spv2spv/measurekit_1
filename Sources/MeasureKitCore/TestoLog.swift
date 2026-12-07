import os

/// Loggers of the package.
///
/// Read them in Console.app on a Mac, with `idevicesyslog` on Windows, or in
/// the real-time log of 3uTools, filtered by the subsystem
/// `com.example.measurekit`.
public enum TestoLog {
    private static let subsystem = "com.example.measurekit"

    /// Application level events.
    public static let app = Logger(subsystem: subsystem, category: "app")
    /// Protocol session events.
    public static let session = Logger(subsystem: subsystem, category: "session")
    /// Bluetooth link events.
    public static let ble = Logger(subsystem: subsystem, category: "ble")
}
