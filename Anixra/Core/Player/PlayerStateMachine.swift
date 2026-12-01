import Foundation

enum PlayerPhase: Equatable, Sendable {
    case preparing
    case ready
    case playing
    case stalled
    case failed(String)

    var isFailure: Bool {
        if case .failed = self { return true }
        return false
    }
}

/// Signals mapped from AVFoundation callbacks. Keeping the reducer free of
/// AVPlayer types makes the failure/stall transitions unit testable.
enum PlayerSignal: Equatable, Sendable {
    case itemUnknown
    case itemReady
    case itemFailed(String)
    case playbackPlaying
    case playbackWaiting
    case playbackPaused
}

struct PlayerStateMachine: Sendable {
    private(set) var phase: PlayerPhase = .preparing

    mutating func apply(_ signal: PlayerSignal) {
        // A terminal failure is only cleared by an explicit reload, so a late
        // "playing" callback from the old item cannot hide the error.
        if phase.isFailure, signal != .itemUnknown {
            return
        }
        switch signal {
        case .itemUnknown:
            break
        case .itemReady:
            if phase != .playing { phase = .ready }
        case .itemFailed(let message):
            phase = .failed(message)
        case .playbackPlaying:
            phase = .playing
        case .playbackWaiting:
            phase = phase == .preparing ? .preparing : .stalled
        case .playbackPaused:
            switch phase {
            case .playing, .ready, .stalled:
                phase = .ready
            case .preparing, .failed:
                break
            }
        }
    }

    mutating func reset() {
        phase = .preparing
    }
}
