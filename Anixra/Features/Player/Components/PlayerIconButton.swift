import SwiftUI

/// Native iOS 26 Liquid Glass icon button with a 44 pt hit area.
/// Pass `usesGlass: false` when placed inside a shared glass capsule group.
struct PlayerIconButton: View {
    let symbol: String
    var label: String
    var size: CGFloat = 20
    var diameter: CGFloat = 44
    var backgroundOpacity: Double = 0.35
    var usesGlass = true
    var isEnabled = true
    var hint: String?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            iconLabel
        }
        .buttonStyle(.plain)
        .frame(minWidth: 44, minHeight: 44)
        .opacity(isEnabled ? 1 : 0.42)
        .disabled(!isEnabled)
        .accessibilityLabel(label)
        .accessibilityHint(hint ?? "")
    }

    @ViewBuilder
    private var iconLabel: some View {
        let icon = Image(systemName: symbol)
            .font(.system(size: size, weight: .semibold))
            .foregroundStyle(.white)
            .contentTransition(.symbolEffect(.replace))
            .frame(width: diameter, height: diameter)
            .contentShape(Circle())

        if usesGlass {
            icon
                .glassEffect(.regular.interactive(), in: .circle)
        } else {
            icon
        }
    }
}

/// A compact Liquid Glass parameter pill: an icon plus the current value.
/// VoiceOver reads the full `accessibilityTitle` instead of a bare "E-3".
struct PlayerChip: View {
    var symbol: String?
    let title: String
    var accessibilityTitle: String
    let action: () -> Void

    var body: some View {
        Button {
            AnixraHaptics.selection()
            action()
        } label: {
            HStack(spacing: 6) {
                if let symbol {
                    Image(systemName: symbol)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.72))
                }
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .frame(maxWidth: 132, alignment: .leading)
            }
            .padding(.horizontal, 12)
            .frame(height: 36)
            .glassEffect(.regular.interactive(), in: .capsule)
        }
        .buttonStyle(.plain)
        .frame(minHeight: 44)
        .accessibilityLabel(accessibilityTitle)
    }
}

/// The four parameter chips grouped in a `GlassEffectContainer` so Liquid Glass
/// blends cleanly across siblings. Portrait omits the episode chip since the
/// episode grid directly below the video is the sole selector there.
struct PlayerParameterChips: View {
    let model: PlayerViewModel
    var includesEpisode = true

    var body: some View {
        GlassEffectContainer(spacing: 10) {
            HStack(spacing: 8) {
                if includesEpisode {
                    PlayerChip(
                        symbol: "list.number",
                        title: model.selectedEpisode.map { PlayerEpisodeTitle.compact(position: $0.position) } ?? "—",
                        accessibilityTitle: "Серии: \(model.selectedEpisode.map { PlayerEpisodeTitle.compact(position: $0.position) } ?? "нет")"
                    ) {
                        model.open(.episodes)
                    }
                }
                PlayerChip(
                    symbol: "waveform",
                    title: model.selectedDubber?.name ?? "Озвучка",
                    accessibilityTitle: "Озвучка: \(model.selectedDubber?.name ?? "нет")"
                ) {
                    model.open(.dubbers)
                }
                PlayerChip(
                    symbol: "server.rack",
                    title: model.selectedSource?.name ?? "Источник",
                    accessibilityTitle: "Источник: \(model.selectedSource?.name ?? "нет")"
                ) {
                    model.open(.sources)
                }
                PlayerChip(
                    symbol: "tv",
                    title: model.selectedStream?.quality ?? "Качество",
                    accessibilityTitle: "Качество: \(model.selectedStream?.quality ?? "нет")"
                ) {
                    model.open(.quality)
                }
            }
        }
    }
}
