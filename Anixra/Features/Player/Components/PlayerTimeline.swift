import SwiftUI

/// Three layers — played, buffered, remaining — plus a knob. Dragging only
/// updates a preview value; the seek happens once on release.
struct PlayerTimeline: View {
    let model: PlayerViewModel

    private var playedFraction: Double {
        PlayerTimelineMath.fraction(current: model.displayedTime, duration: model.duration)
    }

    private var bufferedFraction: Double {
        PlayerTimelineMath.bufferedFraction(buffered: model.bufferedTime, duration: model.duration)
    }

    var body: some View {
        VStack(spacing: 2) {
            GeometryReader { proxy in
                let width = max(proxy.size.width, 1)
                let knob: CGFloat = model.isScrubbing ? 16 : 12
                let played = CGFloat(playedFraction)
                let buffered = CGFloat(bufferedFraction)
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(.white.opacity(0.22))
                        .frame(height: 4)
                    Capsule()
                        .fill(.white.opacity(0.38))
                        .frame(width: width * buffered, height: 4)
                    Capsule()
                        .fill(Color.indigo)
                        .frame(width: width * played, height: 4)
                    Circle()
                        .fill(.white)
                        .frame(width: knob, height: knob)
                        .offset(x: min(max(width * played - knob / 2, 0), width - knob))
                }
                .frame(maxHeight: .infinity, alignment: .center)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            if !model.isScrubbing {
                                model.beginScrubbing()
                            }
                            model.updateScrubbing(to: min(max(value.location.x / width, 0), 1))
                        }
                        .onEnded { _ in
                            model.endScrubbing()
                        }
                )
            }
            .frame(height: 44)

            HStack {
                Text(PlayerTimeFormatter.string(from: model.displayedTime))
                Spacer()
                Text(PlayerTimeFormatter.string(from: model.duration))
            }
            .font(.system(size: 12).monospacedDigit())
            .foregroundStyle(.white.opacity(0.7))
        }
        .accessibilityElement()
        .accessibilityLabel("Позиция воспроизведения")
        .accessibilityValue(
            "\(PlayerTimeFormatter.string(from: model.displayedTime)) из \(PlayerTimeFormatter.string(from: model.duration))"
        )
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment:
                model.seek(by: 10)
            case .decrement:
                model.seek(by: -10)
            @unknown default:
                break
            }
        }
    }
}
