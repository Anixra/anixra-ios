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
            case .speedBoost(let rate):
                VStack {
                    Label(
                        "\(rate.formatted(.number.precision(.fractionLength(0...1))))× Скорость",
                        systemImage: "forward.fill"
                    )
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(.black.opacity(0.68), in: Capsule())
                    .padding(.top, 16)
                    Spacer(minLength: 0)
                }
            case .brightness(let level):
                levelPill(
                    symbol: level < 0.35 ? "sun.min.fill" : "sun.max.fill",
                    level: level
                )
            case .volume(let level):
                levelPill(
                    symbol: volumeSymbol(for: level),
                    level: level
                )
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func levelPill(symbol: String, level: Double) -> some View {
        let clamped = min(max(level, 0), 1)
        return VStack {
            HStack(spacing: 10) {
                Image(systemName: symbol)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 20)
                ProgressView(value: clamped)
                    .tint(.white)
                    .frame(width: 96)
                Text("\(Int((clamped * 100).rounded()))%")
                    .font(.system(size: 12, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.white)
                    .frame(width: 36, alignment: .trailing)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(.black.opacity(0.72), in: Capsule())
            .padding(.top, 16)
            Spacer(minLength: 0)
        }
    }

    private func volumeSymbol(for level: Double) -> String {
        if level <= 0.01 { return "speaker.slash.fill" }
        if level < 0.45 { return "speaker.wave.1.fill" }
        return "speaker.wave.3.fill"
    }

    private func seekZone(direction: PlayerSeekDirection, seconds: Double, width: CGFloat) -> some View {
        let total = Int(seconds.rounded())
        return ZStack {
            LinearGradient(
                colors: direction == .backward
                    ? [Color.black.opacity(0.45), .clear]
                    : [.clear, Color.black.opacity(0.45)],
                startPoint: .leading,
                endPoint: .trailing
            )
            VStack(spacing: 6) {
                Image(systemName: seekSymbol(direction: direction, seconds: total))
                    .font(.system(size: 30, weight: .semibold))
                Text(RussianPlural.seconds(total))
                    .font(.system(size: 12, weight: .semibold))
            }
            .foregroundStyle(.white)
        }
        .frame(width: max(width, 1))
    }

    private func seekSymbol(direction: PlayerSeekDirection, seconds: Int) -> String {
        let prefix = direction == .backward ? "gobackward" : "goforward"
        switch seconds {
        case 5, 10, 15, 30:
            return "\(prefix).\(seconds)"
        default:
            return prefix
        }
    }
}
