import OSLog

/// Unified-logging helpers so launch and monitor failures are observable from
/// Console or `log stream --predicate 'subsystem == "com.priyansh.edgepilot"'`
/// instead of disappearing silently.
enum Log {
    private static let lifecycleLogger = Logger(subsystem: "com.priyansh.edgepilot", category: "lifecycle")
    private static let inputLogger = Logger(subsystem: "com.priyansh.edgepilot", category: "input")
    private static let actionLogger = Logger(subsystem: "com.priyansh.edgepilot", category: "actions")

    static func lifecycle(_ message: String) {
        lifecycleLogger.info("\(message, privacy: .public)")
    }

    static func input(_ message: String) {
        inputLogger.info("\(message, privacy: .public)")
    }

    static func failure(_ message: String) {
        actionLogger.error("\(message, privacy: .public)")
    }
}
