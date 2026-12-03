import AVFoundation
import Foundation

struct SubtitleTrack: Equatable, Hashable, Identifiable, Sendable {
    let id: String
    let title: String
}

/// One video to hand to AVPlayer. Signed URLs are short lived and never stored.
struct PlaybackSource: Equatable, Sendable {
    var url: URL
    var headers: [String: String]
    var title: String
    var subtitle: String
}

enum PlaybackEngineError: LocalizedError, Sendable {
    case timedOut
    case cancelled
    case failed(String)

    var errorDescription: String? {
        switch self {
        case .timedOut: "Видео не подготовилось за 20 секунд. Проверьте соединение и повторите."
        case .cancelled: "Подготовка видео отменена"
        case .failed(let message): message
        }
    }
}

/// The seam between the player model and AVFoundation. The live implementation
/// is `PlayerManager`; tests inject a stub so resolution, switching and history
/// can be exercised without a real video stream.
@MainActor
protocol PlaybackEngine: AnyObject {
    var avPlayer: AVPlayer? { get }
    var snapshot: PlaybackSnapshot { get }
    var subtitleTracks: [SubtitleTrack] { get }
    var selectedSubtitleID: String? { get }

    var onSnapshot: ((PlaybackSnapshot) -> Void)? { get set }
    var onProgress: ((Double, Double) -> Void)? { get set }
    var onEnded: (() -> Void)? { get set }
    var onFailure: ((String) -> Void)? { get set }

    /// Replaces the current item, waits for `readyToPlay`, seeks to the resume
    /// position and leaves playback paused for the caller to start.
    func prepare(_ source: PlaybackSource, resumeAt: Double) async throws

    func play()
    func pause()
    func setRate(_ rate: Double)
    func seek(to seconds: Double)
    func seek(by seconds: Double)
    func selectSubtitle(id: String?)
    func shutdown()
}

extension PlaybackEngine {
    var subtitleTracks: [SubtitleTrack] { [] }
    var selectedSubtitleID: String? { nil }
    func selectSubtitle(id: String?) {}
}
