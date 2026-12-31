import SwiftUI

/// Three layers — played, buffered, remaining — plus colored segment overlays
/// and a knob. The track smoothly expands while scrubbing and previews Kodik
/// storyboard frames inside a Liquid Glass badge.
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
                let trackHeight: CGFloat = model.isScrubbing ? 8 : 4
                let segmentHeight: CGFloat = model.isScrubbing ? 9 : 5
                let knob: CGFloat = model.isScrubbing ? 16 : 10
                let played = CGFloat(playedFraction)
                let buffered = CGFloat(bufferedFraction)
                let knobCenterX = min(max(width * played, knob / 2), width - knob / 2)
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(.white.opacity(0.24))
                        .frame(height: trackHeight)
                    Capsule()
                        .fill(.white.opacity(0.42))
                        .frame(width: width * buffered, height: trackHeight)
                    if model.duration > 0 {
                        ForEach(model.timelineSegments) { segment in
                            let startFrac = CGFloat(PlayerTimelineMath.fraction(current: segment.start, duration: model.duration))
                            let endFrac = CGFloat(PlayerTimelineMath.fraction(current: segment.end, duration: model.duration))
                            let segWidth = max(2, width * max(0, endFrac - startFrac))
                            let segColor = Color.anixraHex(segment.colorHex)
                                ?? (segment.isEnding ? Color.purple.opacity(0.88) : Color.pink.opacity(0.88))
                            Capsule()
                                .fill(segColor)
                                .frame(width: segWidth, height: segmentHeight)
                                .offset(x: width * startFrac)
                        }
                    }
                    Capsule()
                        .fill(Color.accentColor)
                        .frame(width: width * played, height: trackHeight)
                    Circle()
                        .fill(.white)
                        .shadow(color: .black.opacity(0.35), radius: 3, y: 1)
                        .frame(width: knob, height: knob)
                        .offset(x: min(max(width * played - knob / 2, 0), width - knob))
                }
                .animation(.snappy(duration: 0.18), value: model.isScrubbing)
                .overlay(alignment: .topLeading) {
                    if model.isScrubbing {
                        scrubPreviewBadge(containerWidth: width, centerX: knobCenterX)
                    }
                }
                .frame(maxHeight: .infinity, alignment: .center)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            if !model.isScrubbing {
                                AnixraHaptics.selection()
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
            .font(.caption.monospacedDigit())
            .foregroundStyle(.white.opacity(0.76))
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

    @ViewBuilder
    private func scrubPreviewBadge(containerWidth: CGFloat, centerX: CGFloat) -> some View {
        let timeText = PlayerTimeFormatter.string(from: model.displayedTime)
        if let image = model.storyboardLoader.previewImage {
            let previewWidth: CGFloat = 148
            let previewHeight: CGFloat = 84
            let half = previewWidth / 2
            let offsetX = min(max(centerX - half, 0), max(0, containerWidth - previewWidth))
            VStack(spacing: 6) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: previewWidth, height: previewHeight)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .padding(3)
                    .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                Text(timeText)
                    .font(.caption2.weight(.bold).monospacedDigit())
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 3)
                    .glassEffect(.regular, in: .capsule)
            }
            .frame(width: previewWidth + 6)
            .offset(x: offsetX, y: -(previewHeight + 44))
            .allowsHitTesting(false)
        } else {
            let pillWidth: CGFloat = 68
            let half = pillWidth / 2
            let offsetX = min(max(centerX - half, 0), max(0, containerWidth - pillWidth))
            Text(timeText)
                .font(.caption.weight(.bold).monospacedDigit())
                .foregroundStyle(.white)
                .frame(width: pillWidth)
                .padding(.vertical, 5)
                .glassEffect(.regular, in: .capsule)
                .offset(x: offsetX, y: -38)
                .allowsHitTesting(false)
        }
    }
}
