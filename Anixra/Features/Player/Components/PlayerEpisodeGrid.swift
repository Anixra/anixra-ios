import SwiftUI

/// The episode grid shared by the episodes panel and the portrait info section.
/// Both show the same cells, so an episode never looks different depending on
/// where it was opened from.
struct PlayerEpisodeGrid: View {
    let model: PlayerViewModel
    var minimumWidth: CGFloat = 56

    private var columns: [GridItem] {
        [GridItem(.adaptive(minimum: minimumWidth), spacing: 8)]
    }

    var body: some View {
        LazyVGrid(columns: columns, spacing: 8) {
            ForEach(model.episodes) { episode in
                cell(episode)
            }
        }
    }

    private func cell(_ episode: Episode) -> some View {
        let isCurrent = model.selectedEpisode?.id == episode.id
        let watched = model.isEpisodeWatched(episode)
        let progress = model.progress(for: episode)

        return Button {
            model.select(episode: episode)
        } label: {
            VStack(spacing: 3) {
                Text(PlayerEpisodeTitle.compact(position: episode.position))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                    .minimumScaleFactor(0.75)
                    .lineLimit(1)
                if watched {
                    Image(systemName: "checkmark")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.white.opacity(isCurrent ? 1 : 0.6))
                } else if progress > 0 {
                    ProgressView(value: progress)
                        .tint(.white)
                        .frame(width: 26)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(
                isCurrent ? Color.indigo : Color.white.opacity(0.08),
                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
            )
        }
        .buttonStyle(.plain)
        .id(episode.id)
        .accessibilityLabel(
            accessibilityLabel(for: episode, watched: watched, isCurrent: isCurrent)
        )
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
    }

    /// VoiceOver must hear the number even when the provider names an episode
    /// "Финал", plus the state the cell shows visually.
    private func accessibilityLabel(for episode: Episode, watched: Bool, isCurrent: Bool) -> String {
        var parts = [
            PlayerEpisodeTitle.subtitle(position: episode.position, name: episode.name)
        ]
        if isCurrent {
            parts.append("Текущая")
        }
        if watched {
            parts.append("Просмотрено")
        }
        return parts.joined(separator: ", ")
    }
}
