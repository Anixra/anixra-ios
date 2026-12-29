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
                let knobCenterX = min(max(width * played, knob / 2), width - knob / 2)
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(.white.opacity(0.22))
                        .frame(height: 4)
                    Capsule()
                        .fill(.white.opacity(0.38))
                        .frame(width: width * buffered, height: 4)
                    if model.duration > 0 {
                        ForEach(model.timelineSegments) { segment in
                            let startFrac = CGFloat(PlayerTimelineMath.fraction(current: segment.start, duration: model.duration))
                            let endFrac = CGFloat(PlayerTimelineMath.fraction(current: segment.end, duration: model.duration))
                            let segWidth = max(2, width * max(0, endFrac - startFrac))
                            let segColor = Color.anixraHex(segment.colorHex)
                                ?? (segment.isEnding ? Color.purple.opacity(0.85) : Color.pink.opacity(0.85))
                            Capsule()
                                .fill(segColor)
                                .frame(width: segWidth, height: 5)
                                .offset(x: width * startFrac)
                        }
                    }
                    Capsule()
                        .fill(Color.indigo)
                        .frame(width: width * played, height: 4)
                    Circle()
                        .fill(.white)
                        .frame(width: knob, height: knob)
                        .offset(x: min(max(width * played - knob / 2, 0), width - knob))
                }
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

    @ViewBuilder
    private func scrubPreviewBadge(containerWidth: CGFloat, centerX: CGFloat) -> some View {
        let timeText = PlayerTimeFormatter.string(from: model.displayedTime)
        if let image = model.storyboardLoader.previewImage {
            let previewWidth: CGFloat = 148
            let previewHeight: CGFloat = 84
            let half = previewWidth / 2
            let offsetX = min(max(centerX - half, 0), max(0, containerWidth - previewWidth))
            VStack(spacing: 4) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: previewWidth, height: previewHeight)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .stroke(.white.opacity(0.6), lineWidth: 1)
                    }
                    .shadow(color: .black.opacity(0.55), radius: 8, y: 4)
                Text(timeText)
                    .font(.system(size: 11, weight: .bold).monospacedDigit())
                    .foregroundStyle(.white)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .background(Color.black.opacity(0.75), in: Capsule())
            }
            .frame(width: previewWidth)
            .offset(x: offsetX, y: -(previewHeight + 34))
            .allowsHitTesting(false)
        } else {
            let pillWidth: CGFloat = 64
            let half = pillWidth / 2
            let offsetX = min(max(centerX - half, 0), max(0, containerWidth - pillWidth))
            Text(timeText)
                .font(.system(size: 12, weight: .bold).monospacedDigit())
                .foregroundStyle(.white)
                .frame(width: pillWidth)
                .padding(.vertical, 4)
                .background(Color.black.opacity(0.78), in: Capsule())
                .overlay {
                    Capsule().stroke(.white.opacity(0.25), lineWidth: 0.75)
                }
                .offset(x: offsetX, y: -34)
                .allowsHitTesting(false)
        }
    }
}
