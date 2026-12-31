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
            AnixraHaptics.selection()
            model.select(episode: episode)
        } label: {
            VStack(spacing: 3) {
                Text(PlayerEpisodeTitle.compact(position: episode.position))
                    .font(.footnote.weight(.semibold).monospacedDigit())
                    .foregroundStyle(.white)
                    .minimumScaleFactor(0.75)
                    .lineLimit(1)
                if watched {
                    Image(systemName: "checkmark")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.white.opacity(isCurrent ? 1 : 0.65))
                } else if progress > 0 {
                    ProgressView(value: progress)
                        .tint(.white)
                        .frame(width: 26)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(
                isCurrent ? Color.accentColor : Color.white.opacity(0.09),
                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
            )
            .overlay {
                if isCurrent {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(.white.opacity(0.28), lineWidth: 0.75)
                }
            }
        }
        .buttonStyle(.plain)
        .id(episode.id)
        .accessibilityLabel(
            accessibilityLabel(for: episode, watched: watched, isCurrent: isCurrent)
        )
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
    }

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
