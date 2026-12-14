import os

/// Loggers of NoizeAudio. Never used inside render blocks.
enum EngineLog {
    static let engine = Logger(subsystem: "noize", category: "engine")
    static let session = Logger(subsystem: "noize", category: "session")
    static let graph = Logger(subsystem: "noize", category: "graph")
    static let bells = Logger(subsystem: "noize", category: "bells")
    static let imported = Logger(subsystem: "noize", category: "imported")
    static let recordings = Logger(subsystem: "noize", category: "recordings")
    static let perf = Logger(subsystem: "noize", category: "perf")
}
