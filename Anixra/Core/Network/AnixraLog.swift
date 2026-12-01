import Foundation
import os

/// Structured diagnostic channels. Never log tokens, passwords, cookies or
/// complete signed URLs: only stable identifiers, endpoint paths, status codes,
/// item counts and durations.
enum AnixraLog {
    private static let subsystem = "app.anixra.ios"

    static let api = Logger(subsystem: subsystem, category: "api")
    static let catalog = Logger(subsystem: subsystem, category: "catalog")
    static let playback = Logger(subsystem: subsystem, category: "playback")
    static let player = Logger(subsystem: subsystem, category: "player")
}
