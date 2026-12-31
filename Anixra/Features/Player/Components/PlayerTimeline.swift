import SwiftUI

/// Three layers — played, buffered, remaining — plus colored segment overlays
/// and an iOS 26/27 Liquid Glass capsule scrubber thumb. Time labels sit snugly
/// above the track, and Kodik storyboard frames float above while scrubbing.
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
            HStack {
                Text(PlayerTimeFormatter.string(from: model.displayedTime))
                Spacer()
                Text(PlayerTimeFormatter.string(from: model.duration))
            }
            .font(.caption.weight(.medium).monospacedDigit())
            .foregroundStyle(.white.opacity(0.88))
            .shadow(color: .black.opacity(0.45), radius: 2, y: 1)

            GeometryReader { proxy in
                let width = max(proxy.size.width, 1)
                let trackHeight: CGFloat = model.isScrubbing ? 12 : 7
                let segmentHeight: CGFloat = model.isScrubbing ? 13 : 8
                let thumbWidth: CGFloat = model.isScrubbing ? 34 : 24
                let thumbHeight: CGFloat = model.isScrubbing ? 20 : 14
                let played = CGFloat(playedFraction)
                let buffered = CGFloat(bufferedFraction)
                let thumbCenterX = min(max(width * played, thumbWidth / 2), width - thumbWidth / 2)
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
                            let segWidth = max(3, width * max(0, endFrac - startFrac))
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
                    Capsule()
                        .fill(Color.white.opacity(model.isScrubbing ? 0.30 : 0.92))
                        .frame(width: thumbWidth, height: thumbHeight)
                        .glassEffect(.regular.interactive(), in: .capsule)
                        .shadow(color: .black.opacity(0.32), radius: 4, y: 1)
                        .offset(x: min(max(width * played - thumbWidth / 2, 0), width - thumbWidth))
                }
                .animation(.snappy(duration: 0.18), value: model.isScrubbing)
                .overlay(alignment: .topLeading) {
                    if model.isScrubbing {
                        scrubPreviewBadge(containerWidth: width, centerX: thumbCenterX)
                    }
                }
                .frame(maxHeight: .infinity, alignment: .center)
                .contentShape(Rectangle().inset(by: -10))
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
            .frame(height: 28)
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
            .offset(x: offsetX, y: -(previewHeight + 52))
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
                .offset(x: offsetX, y: -48)
                .allowsHitTesting(false)
        }
    }
}
