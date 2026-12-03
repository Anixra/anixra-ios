import SwiftUI

/// The portrait half of the player: title, parameters and the episode grid
/// under the 16:9 video. It stays visible while the overlay controls auto-hide,
/// so the parameters are always one tap away.
///
/// Everything that belongs to the video itself stays in the overlay: the
/// transport row carries the previous/next episode buttons, the timeline its
/// times. Nothing here repeats a player control, and the grid is the only
/// episode selector in portrait — the screen below the video never shows the
/// same action twice.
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

                ScrollView(.horizontal) {
                    PlayerParameterChips(model: model, includesEpisode: false)
                }
                .scrollIndicators(.hidden)

                if let skip = model.skipKind {
                    Button {
                        model.skipCurrentMark()
                    } label: {
                        Label(skip.title, systemImage: skip.symbol)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14)
                            .frame(height: 36)
                            .background(Color.white.opacity(0.12), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .frame(minHeight: 44)
                }

                episodeSection
            }
            .padding(.top, insets.top)
            .padding(.leading, insets.leading)
            .padding(.trailing, insets.trailing)
            .padding(.bottom, insets.bottom)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    private var episodeSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Серии")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white.opacity(0.55))
                .textCase(.uppercase)

            episodeContent
        }
        .padding(.top, 2)
    }

    @ViewBuilder
    private var episodeContent: some View {
        switch model.episodesState {
        case .idle, .loading:
            Text("Загрузка серий…")
                .font(.system(size: 13))
                .foregroundStyle(.white.opacity(0.55))
        case .empty:
            Text("Источник пока не отдал ни одной серии")
                .font(.system(size: 13))
                .foregroundStyle(.white.opacity(0.55))
        case .failed(let message):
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
        case .loaded:
            PlayerEpisodeGrid(model: model, minimumWidth: 52)
        }
    }
}
