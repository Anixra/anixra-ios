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
        case speedBoost(Double)
        case brightness(Double)
        case volume(Double)
    }

    let kind: Kind
    /// Bumped on every gesture, so two identical seeks still restart the
    /// animation.
    let token: Int
}

enum SleepTimerOption: String, CaseIterable, Identifiable, Equatable, Sendable {
    case off
    case endOfEpisode
    case minutes15
    case minutes30
    case minutes60

    var id: String { rawValue }

    var title: String {
        switch self {
        case .off: "Выкл"
        case .endOfEpisode: "Конец серии"
        case .minutes15: "15 мин"
        case .minutes30: "30 мин"
        case .minutes60: "60 мин"
        }
    }

    var durationSeconds: Int? {
        switch self {
        case .off, .endOfEpisode: nil
        case .minutes15: 15 * 60
        case .minutes30: 30 * 60
        case .minutes60: 60 * 60
        }
    }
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

/// One label for an episode. Providers put the number in `name` already
/// ("1 серия", "Серия 1"), so prefixing it again would read "Серия 1 · 1 серия".
///
/// There is no honest `S-N, E-N` to build: the Anixart episode contract has no
/// season field, and `AnimeRelease.season` is the time of year (1 winter,
/// 2 spring, 3 summer, 4 autumn), not a season number. Multi-season titles are
/// separate releases. The compact form therefore stays `E-N`.
enum PlayerEpisodeTitle {
    /// The compact form streaming services use in chips and grids: `E-3`.
    static func compact(position: Int) -> String {
        "E-\(position)"
    }

    static func subtitle(position: Int, name: String) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "Серия \(position)" }
        // The provider already names the episode: keep whatever it added after
        // the number ("1 серия · Финал"), but never repeat the number.
        if let remainder = strippedEpisodeMarker(trimmed, position: position) {
            return remainder.isEmpty ? "Серия \(position)" : "Серия \(position) · \(remainder)"
        }
        return "Серия \(position) · \(trimmed)"
    }

    private static let episodeWords: Set<String> = ["серия", "эпизод", "series", "episode"]

    /// Removes a leading "Серия 3" / trailing "3 серия" / bare "3" that repeats
    /// the position. Returns nil when the name has no such marker, and an empty
    /// string when nothing but the marker was there.
    private static func strippedEpisodeMarker(_ name: String, position: Int) -> String? {
        let tokens = name
            .split(whereSeparator: { $0.isWhitespace })
            .map(String.init)
        guard !tokens.isEmpty else { return nil }
        let target = String(position)

        func digits(of token: String) -> String {
            token.filter(\.isNumber)
        }
        func remainder(from index: Int) -> String {
            tokens
                .dropFirst(index)
                .joined(separator: " ")
                .trimmingCharacters(in: CharacterSet(charactersIn: "·-–—:.").union(.whitespaces))
        }

        let first = tokens[0].lowercased()
        if episodeWords.contains(first), tokens.count >= 2, digits(of: tokens[1]) == target {
            return remainder(from: 2)
        }
        if digits(of: first) == target {
            if tokens.count == 1 { return "" }
            if episodeWords.contains(tokens[1].lowercased()) {
                return remainder(from: 2)
            }
        }
        return nil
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
