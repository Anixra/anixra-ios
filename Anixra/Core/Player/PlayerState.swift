import Foundation

/// Stages of the preparation pipeline. Buffering, pause and the user's play
/// intent are tracked separately in `PlaybackSnapshot`, so "preparing" never
/// doubles as "buffering".
enum PlayerPhase: Equatable, Sendable {
    case idle
    case loadingDubbers
    case loadingSources
    case loadingEpisodes
    case resolvingStream
    case preparing
    case ready
    case failed(String)
    case ended

    var isLoading: Bool {
        switch self {
        case .idle, .loadingDubbers, .loadingSources, .loadingEpisodes, .resolvingStream, .preparing:
            true
        case .ready, .failed, .ended:
            false
        }
    }

    var loadingTitle: String? {
        switch self {
        case .idle: "Открываем плеер…"
        case .loadingDubbers: "Загрузка озвучек…"
        case .loadingSources: "Получение источников…"
        case .loadingEpisodes: "Загрузка серий…"
        case .resolvingStream: "Получаем ссылку на видео…"
        case .preparing: "Подготовка видео…"
        case .ready, .failed, .ended: nil
        }
    }

    var failureMessage: String? {
        if case .failed(let message) = self { return message }
        return nil
    }
}

/// Per-list state for the panels. A list can fail on its own without taking
/// down the phase of the video that is already playing.
enum LoadState: Equatable, Sendable {
    case idle
    case loading
    case loaded
    case empty
    case failed(String)

    var isLoading: Bool { self == .loading }

    var failureMessage: String? {
        if case .failed(let message) = self { return message }
        return nil
    }
}

enum PlayerPanel: String, Identifiable, CaseIterable, Sendable {
    case episodes
    case dubbers
    case sources
    case quality
    case settings

    var id: String { rawValue }

    var title: String {
        switch self {
        case .episodes: "Серии"
        case .dubbers: "Озвучка"
        case .sources: "Источник"
        case .quality: "Качество"
        case .settings: "Настройки"
        }
    }
}

/// Values the timeline and the controls read. One value per tick keeps the
/// SwiftUI update in step with what AVPlayer actually reports.
struct PlaybackSnapshot: Equatable, Sendable {
    var currentTime: Double = 0
    var duration: Double = 0
    var bufferedTime: Double = 0
    var isPlaying: Bool = false
    var isBuffering: Bool = false
}

enum PlayerTimelineMath {
    static func fraction(current: Double, duration: Double) -> Double {
        guard current.isFinite, duration.isFinite, duration > 0 else { return 0 }
        return min(max(current / duration, 0), 1)
    }

    static func bufferedFraction(buffered: Double, duration: Double) -> Double {
        guard buffered.isFinite, duration.isFinite, duration > 0 else { return 0 }
        return min(max(buffered / duration, 0), 1)
    }

    static func seconds(at fraction: Double, duration: Double) -> Double {
        guard duration.isFinite, duration > 0, fraction.isFinite else { return 0 }
        return min(max(fraction, 0), 1) * duration
    }
}

/// What a double tap just did. Shown as a short, non-interactive overlay so the
/// gesture confirms itself without waking the controls.
struct PlayerGestureFeedback: Equatable, Sendable {
    enum Kind: Equatable, Sendable {
        case seek(direction: PlayerSeekDirection, seconds: Double)
        case playPause(isPlaying: Bool)
    }

    let kind: Kind
    /// Bumped on every gesture, so two identical seeks still restart the
    /// animation.
    let token: Int
}

enum PlayerSeekDirection: Equatable, Sendable {
    case backward
    case forward
}

/// Which timed mark the skip button currently belongs to. Providers give real
/// timecodes; nothing is invented when a stream has none.
enum PlayerSkipKind: Equatable, Sendable {
    case opening
    case ending

    var title: String {
        switch self {
        case .opening: "Пропустить опенинг"
        case .ending: "Пропустить эндинг"
        }
    }

    var symbol: String {
        switch self {
        case .opening, .ending: "forward.end.fill"
        }
    }
}

/// One label for an episode. Providers sometimes put "Серия 3" in `name`
/// already; prefixing it again would read "Серия 3 · Серия 3".
enum PlayerEpisodeTitle {
    /// The compact form streaming services use in chips and grids: `E-3`.
    static func compact(position: Int) -> String {
        "E-\(position)"
    }

    static func subtitle(position: Int, name: String) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "Серия \(position)" }
        guard !hasSeriesPrefix(trimmed, position: position) else { return trimmed }
        return "Серия \(position) · \(trimmed)"
    }

    private static func hasSeriesPrefix(_ name: String, position: Int) -> Bool {
        let lowered = name.lowercased()
        for prefix in ["серия", "эпизод", "series", "episode"] where lowered.hasPrefix(prefix) {
            let rest = lowered
                .dropFirst(prefix.count)
                .drop(while: { $0 == " " || $0 == "#" || $0 == "." || $0 == ":" })
            let digits = rest.prefix(while: { $0.isNumber })
            if !digits.isEmpty, Int(digits) == position { return true }
        }
        return false
    }
}

enum PlayerTimeFormatter {
    static func string(from seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "0:00" }
        let total = Int(seconds.rounded(.down))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let remaining = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, remaining)
        }
        return String(format: "%d:%02d", minutes, remaining)
    }
}
