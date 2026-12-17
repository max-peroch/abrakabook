import os

/// Unified logging: visible in Console.app (filter by subsystem). Interpolated strings, such as file names, are
/// redacted as <private> unless a debugger is attached or the user opts in, so drops don't leak into shared logs.
enum Log {
    static let subsystem = "io.github.max-peroch.abrakabook"
    static let app = Logger(subsystem: subsystem, category: "app")
    static let drops = Logger(subsystem: subsystem, category: "drops")
    static let plugins = Logger(subsystem: subsystem, category: "plugins")
}
