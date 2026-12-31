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

/// Shared visual capsule for both panel-opening buttons and native `Menu` chips.
private struct PlayerChipLabel: View {
    var symbol: String?
    let title: String

    var body: some View {
        HStack(spacing: 6) {
            if let symbol {
                Image(systemName: symbol)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.75))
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
            PlayerChipLabel(symbol: symbol, title: title)
        }
        .buttonStyle(.plain)
        .frame(minHeight: 44)
        .accessibilityLabel(accessibilityTitle)
    }
}

/// The parameter chips grouped in a `GlassEffectContainer`.
/// Source and quality open native iOS `Menu` pickers inline when already loaded,
/// while episodes and dubbers open their dedicated sheets.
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

                sourceChip
                qualityChip
            }
        }
    }

    @ViewBuilder
    private var sourceChip: some View {
        let title = model.selectedSource?.name ?? "Источник"
        if model.sourcesState == .loaded, !model.sources.isEmpty {
            Menu {
                ForEach(model.sources) { source in
                    let isSelected = model.selectedSource?.id == source.id
                    let itemTitle = source.episodesCount > 0
                        ? "\(source.name) · \(RussianPlural.episodes(source.episodesCount))"
                        : source.name
                    Button {
                        AnixraHaptics.selection()
                        model.select(source: source)
                    } label: {
                        if isSelected {
                            Label(itemTitle, systemImage: "checkmark")
                        } else {
                            Text(itemTitle)
                        }
                    }
                }
            } label: {
                PlayerChipLabel(symbol: "server.rack", title: title)
            }
            .buttonStyle(.plain)
            .frame(minHeight: 44)
            .accessibilityLabel("Источник: \(model.selectedSource?.name ?? "нет")")
        } else {
            PlayerChip(
                symbol: "server.rack",
                title: title,
                accessibilityTitle: "Источник: \(model.selectedSource?.name ?? "нет")"
            ) {
                model.open(.sources)
            }
        }
    }

    @ViewBuilder
    private var qualityChip: some View {
        let title = model.selectedStream?.quality ?? "Качество"
        if !model.streams.isEmpty {
            Menu {
                ForEach(model.streams) { stream in
                    let isSelected = model.selectedStream?.id == stream.id
                    let format = stream.kind == .hls ? "HLS" : "MP4"
                    let itemTitle = "\(stream.quality) · \(format)"
                    Button {
                        AnixraHaptics.selection()
                        model.select(stream: stream)
                    } label: {
                        if isSelected {
                            Label(itemTitle, systemImage: "checkmark")
                        } else {
                            Text(itemTitle)
                        }
                    }
                }
            } label: {
                PlayerChipLabel(symbol: "tv", title: title)
            }
            .buttonStyle(.plain)
            .frame(minHeight: 44)
            .accessibilityLabel("Качество: \(model.selectedStream?.quality ?? "нет")")
        } else {
            PlayerChip(
                symbol: "tv",
                title: title,
                accessibilityTitle: "Качество: \(model.selectedStream?.quality ?? "нет")"
            ) {
                model.open(.quality)
            }
        }
    }
}
