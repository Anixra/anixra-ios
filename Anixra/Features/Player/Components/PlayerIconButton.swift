import SwiftUI

/// One plain icon button with a 44 pt hit area. The player is fully custom, so
/// it does not use the system bordered styles — but it also never nests circles.
struct PlayerIconButton: View {
    let symbol: String
    var label: String
    var size: CGFloat = 21
    var diameter: CGFloat = 44
    var backgroundOpacity: Double = 0.35
    var isEnabled = true
    var hint: String?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .medium))
                .foregroundStyle(.white)
                .frame(width: diameter, height: diameter)
                .background(Color.black.opacity(backgroundOpacity), in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .frame(minWidth: 44, minHeight: 44)
        .opacity(isEnabled ? 1 : 0.45)
        .disabled(!isEnabled)
        .accessibilityLabel(label)
        .accessibilityHint(hint ?? "")
    }
}

/// A compact parameter pill: an icon plus the current value, the way streaming
/// apps show episode/dubber/source/quality. The full meaning lives in the
/// accessibility label, so VoiceOver never reads a bare "E-3".
struct PlayerChip: View {
    var symbol: String?
    let title: String
    var accessibilityTitle: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let symbol {
                    Image(systemName: symbol)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.white.opacity(0.65))
                }
                Text(title)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .frame(maxWidth: 132, alignment: .leading)
            }
            .padding(.horizontal, 11)
            .frame(height: 34)
            .background(Color.white.opacity(0.10), in: Capsule())
        }
        .buttonStyle(.plain)
        .frame(minHeight: 44)
        .accessibilityLabel(accessibilityTitle)
    }
}

/// The four parameter chips. Shared by the landscape bottom bar and the
/// portrait info section, so both open the same panels. Portrait leaves the
/// episode chip out: the episode grid under the video is the one selector
/// there, and two of them on screen would be the same control twice.
struct PlayerParameterChips: View {
    let model: PlayerViewModel
    var includesEpisode = true

    var body: some View {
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
                symbol: "4k.tv",
                title: model.selectedStream?.quality ?? "Качество",
                accessibilityTitle: "Качество: \(model.selectedStream?.quality ?? "нет")"
            ) {
                model.open(.quality)
            }
        }
    }
}
