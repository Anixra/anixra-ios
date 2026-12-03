import SwiftUI

/// The portrait half of the player: title, episode, parameters and a compact
/// episode strip under the 16:9 video. It stays visible while the overlay
/// controls auto-hide, so the parameters are always one tap away.
struct PlayerPortraitInfo: View {
    let model: PlayerViewModel
    var insets = PlayerEdgeInsets(top: 14, leading: 16, bottom: 12, trailing: 16)

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(model.release.title)
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(2)
                    if let subtitle = model.episodeSubtitle {
                        Text(subtitle)
                            .font(.system(size: 13))
                            .foregroundStyle(.white.opacity(0.65))
                            .lineLimit(1)
                    }
                }

                HStack(spacing: 8) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        PlayerParameterChips(model: model)
                    }

                    PlayerIconButton(
                        symbol: "lock.fill",
                        label: "Заблокировать управление",
                        size: 17,
                        diameter: 40,
                        backgroundOpacity: 0.12
                    ) {
                        model.lockControls()
                    }
                }

                if model.openingSkipTarget != nil {
                    Button {
                        model.skipOpening()
                    } label: {
                        Label("Пропустить опенинг", systemImage: "forward.end.fill")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14)
                            .frame(height: 36)
                            .background(Color.white.opacity(0.12), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }

                if model.hasNextEpisode {
                    Button {
                        model.playNext()
                    } label: {
                        Label("Следующая серия", systemImage: "forward.end.fill")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14)
                            .frame(height: 36)
                            .background(Color.white.opacity(0.12), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }

                episodeStrip
            }
            .padding(.top, insets.top)
            .padding(.leading, insets.leading)
            .padding(.trailing, insets.trailing)
            .padding(.bottom, insets.bottom)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    @ViewBuilder
    private var episodeStrip: some View {
        if model.episodes.isEmpty {
            episodePlaceholder
        } else {
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 8) {
                    ForEach(model.episodes) { episode in
                        episodeButton(episode)
                    }
                }
                .padding(.vertical, 2)
            }
            .frame(height: 52)
        }
    }

    @ViewBuilder
    private var episodePlaceholder: some View {
        if model.episodesState.isLoading {
            Text("Загрузка серий…")
                .font(.system(size: 13))
                .foregroundStyle(.white.opacity(0.55))
        } else if model.episodesState == .empty {
            Text("Источник пока не отдал ни одной серии")
                .font(.system(size: 13))
                .foregroundStyle(.white.opacity(0.55))
        } else if let message = model.episodesState.failureMessage {
            HStack(spacing: 10) {
                Text(message)
                    .font(.system(size: 13))
                    .foregroundStyle(.white.opacity(0.55))
                    .lineLimit(2)
                Button("Повторить") {
                    model.retry()
                }
                .buttonStyle(.bordered)
                .tint(.white)
                .controlSize(.small)
            }
        }
    }

    private func episodeButton(_ episode: Episode) -> some View {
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
            .frame(width: 48, height: 48)
            .background(
                isCurrent ? Color.indigo : Color.white.opacity(0.10),
                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(episode.name.isEmpty ? "Серия \(episode.position)" : episode.name)
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
    }
}
