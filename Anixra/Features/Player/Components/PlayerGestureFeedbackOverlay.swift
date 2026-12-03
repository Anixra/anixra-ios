import SwiftUI

/// YouTube-style confirmation for a double tap: a soft dark third with the
/// skip icon and the amount, or a large play/pause glyph in the center. It
/// never takes hits, so the gesture surface stays free.
struct PlayerGestureFeedbackOverlay: View {
    let feedback: PlayerGestureFeedback

    var body: some View {
        GeometryReader { proxy in
            switch feedback.kind {
            case .seek(let direction, let seconds):
                HStack(spacing: 0) {
                    if direction == .backward {
                        seekZone(direction: .backward, seconds: seconds, width: proxy.size.width / 3)
                        Spacer(minLength: 0)
                    } else {
                        Spacer(minLength: 0)
                        seekZone(direction: .forward, seconds: seconds, width: proxy.size.width / 3)
                    }
                }
            case .playPause(let isPlaying):
                ZStack {
                    Color.black.opacity(0.22)
                    Image(systemName: isPlaying ? "play.fill" : "pause.fill")
                        .font(.system(size: 42, weight: .semibold))
                        .foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.4), radius: 10)
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func seekZone(direction: PlayerSeekDirection, seconds: Double, width: CGFloat) -> some View {
        ZStack {
            LinearGradient(
                colors: direction == .backward
                    ? [Color.black.opacity(0.45), .clear]
                    : [.clear, Color.black.opacity(0.45)],
                startPoint: .leading,
                endPoint: .trailing
            )
            VStack(spacing: 6) {
                Image(systemName: direction == .backward ? "gobackward.10" : "goforward.10")
                    .font(.system(size: 30, weight: .semibold))
                Text("\(Int(seconds)) секунд")
                    .font(.system(size: 12, weight: .semibold))
            }
            .foregroundStyle(.white)
        }
        .frame(width: max(width, 1))
    }
}
