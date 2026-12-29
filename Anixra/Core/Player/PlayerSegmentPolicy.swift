import Foundation

enum PlayerAutoSkipPolicy: Equatable, Sendable {
    case never
    case bySetting
    case always
}

struct ResolvedPlayerSegment: Identifiable, Equatable, Sendable {
    var id: String
    var start: Double
    var end: Double
    var title: String
    var isSkippable: Bool
    var colorHex: String?
    var autoSkip: PlayerAutoSkipPolicy

    var isEnding: Bool {
        PlayerSegmentPolicy.normalizedKind(id) == "ending"
    }
}

/// Pure segment resolution, auto-skip policy, and adaptive rewind heuristic
/// matching Anixart 11.3 (`PlayerSegment.java` & `PlayerSkipOpening.java`).
enum PlayerSegmentPolicy {
    private static let automaticKinds: Set<String> = ["opening", "ending"]

    static func normalizedKind(_ key: String) -> String {
        key.replacingOccurrences(of: #"_\d+$"#, with: "", options: .regularExpression)
            .lowercased()
    }

    static func resolveSegments(
        episodeSegments: [String: EpisodeSegment]?,
        streamOpening: StreamTimeRange?,
        streamEnding: StreamTimeRange?,
        duration: Double
    ) -> [ResolvedPlayerSegment] {
        var resolved: [ResolvedPlayerSegment] = []

        if let episodeSegments, !episodeSegments.isEmpty {
            for (key, segment) in episodeSegments {
                let start = Double(max(0, segment.start))
                let rawEnd = Double(segment.end)
                let end = duration > 1 ? min(rawEnd, duration - 1) : rawEnd
                guard end > start else { continue }

                let kind = normalizedKind(key)
                let customTitle = segment.title?.trimmingCharacters(in: .whitespacesAndNewlines)
                let title: String
                if let customTitle, !customTitle.isEmpty {
                    title = customTitle
                } else if kind == "opening" {
                    title = "Пропустить опенинг"
                } else if kind == "ending" {
                    title = "Пропустить эндинг"
                } else {
                    title = "Пропустить"
                }

                let policy: PlayerAutoSkipPolicy
                if !segment.isSkippable || segment.autoSkip == "never" {
                    policy = .never
                } else if segment.autoSkip == "always" {
                    policy = .always
                } else if segment.autoSkip == "setting" || automaticKinds.contains(kind) {
                    policy = .bySetting
                } else {
                    policy = .never
                }

                resolved.append(ResolvedPlayerSegment(
                    id: key,
                    start: start,
                    end: end,
                    title: title,
                    isSkippable: segment.isSkippable,
                    colorHex: segment.color,
                    autoSkip: policy
                ))
            }
        } else {
            if let opening = streamOpening, let stop = opening.stop, stop.isFinite {
                let start = max(0, opening.start ?? 0)
                let end = duration > 1 ? min(stop, duration - 1) : stop
                if end > start {
                    resolved.append(ResolvedPlayerSegment(
                        id: "opening",
                        start: start,
                        end: end,
                        title: "Пропустить опенинг",
                        isSkippable: true,
                        colorHex: nil,
                        autoSkip: .bySetting
                    ))
                }
            }
            if let ending = streamEnding, let stop = ending.stop, stop.isFinite {
                let start = max(0, ending.start ?? 0)
                let end = duration > 1 ? min(stop, duration - 1) : stop
                if end > start {
                    resolved.append(ResolvedPlayerSegment(
                        id: "ending",
                        start: start,
                        end: end,
                        title: "Пропустить эндинг",
                        isSkippable: true,
                        colorHex: nil,
                        autoSkip: .bySetting
                    ))
                }
            }
        }

        return resolved.sorted { $0.start < $1.start }
    }

    static func activeSkippableSegment(
        in segments: [ResolvedPlayerSegment],
        at time: Double
    ) -> ResolvedPlayerSegment? {
        segments.first { $0.isSkippable && $0.start <= time && time < $0.end }
    }

    /// Adaptive rewind duration matching `PlayerSkipOpening.java` in Anixart 11.3:
    /// when the user picks a custom duration, clamps to `30...180` seconds.
    static func autoRewindSeconds(
        currentTime: Double,
        duration: Double,
        country: String?,
        customSeconds: Int?
    ) -> Int {
        if let customSeconds {
            return min(max(customSeconds, 30), 180)
        }
        guard duration > 0, duration >= 420 else {
            return 85
        }
        let isChineseSeries = (country == "Китай") && duration < 2400
        let openingLimit = min(isChineseSeries ? 240.0 : 360.0, duration / 3.0)
        let inOpening = currentTime < openingLimit
        let inEnding = currentTime >= max(openingLimit, duration - 240.0)

        if duration < 1080 {
            return inOpening ? 55 : 85
        }
        if isChineseSeries {
            return 95
        }
        if duration >= 2400 && inEnding {
            return 150
        }
        return 85
    }
}
