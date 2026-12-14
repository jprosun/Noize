// Chủ sở hữu: lead. Log của app (CLAUDE.md: Logger subsystem "noize").

import os

enum AppLog {
    static let app = Logger(subsystem: "noize", category: "app")
}
