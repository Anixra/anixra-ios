import SwiftUI

/// The portrait half of the player: title, parameters and the episode grid
/// under the 16:9 video, backed by a subtle ambient blur of the release poster.
struct PlayerPortraitInfo: View {
    let model: PlayerViewModel
    var insets = PlayerEdgeInsets(top: 14, leading: 16, bottom: 12, trailing: 16)
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        ZStack {
            ambientBackdrop

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(model.release.title)
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(.white)
                            .lineLimit(2)
                        if let subtitle = model.episodeSubtitle {
                            Text(subtitle)
                                .font(.footnote)
                                .foregroundStyle(.white.opacity(0.68))
                                .lineLimit(1)
                        }
                    }

                    ScrollView(.horizontal) {
                        PlayerParameterChips(model: model, includesEpisode: false)
                    }
                    .scrollIndicators(.hidden)

                    if let skip = model.skipKind {
                        Button {
                            AnixraHaptics.playerAction()
                            model.skipCurrentMark()
                        } label: {
                            Label(model.skipButtonTitle, systemImage: skip.symbol)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.white)
                        }
                        .buttonStyle(.glassProminent)
                        .tint(Color.accentColor)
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
    }

    @ViewBuilder
    private var ambientBackdrop: some View {
        if !environment.settings.isPowerSavingActive, let url = model.release.imageURL {
            ZStack {
                Color.black
                Color.clear
                    .overlay {
                        PosterImage(url: url)
                            .blur(radius: 48)
                            .scaleEffect(1.18)
                            .opacity(0.28)
                    }
                    .clipped()
                LinearGradient(
                    colors: [
                        Color.black.opacity(0.55),
                        Color.black.opacity(0.72),
                        Color.black.opacity(0.92),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        } else {
            Color.black
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    private var episodeSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Серии")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.white.opacity(0.58))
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
                .font(.footnote)
                .foregroundStyle(.white.opacity(0.55))
        case .empty:
            Text("Источник пока не отдал ни одной серии")
                .font(.footnote)
                .foregroundStyle(.white.opacity(0.55))
        case .failed(let message):
            HStack(spacing: 10) {
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.6))
                    .lineLimit(2)
                Button {
                    AnixraHaptics.light()
                    model.retry()
                } label: {
                    Text("Повторить")
                        .foregroundStyle(.white)
                }
                .buttonStyle(.glass)
                .controlSize(.small)
            }
        case .loaded:
            PlayerEpisodeGrid(model: model, minimumWidth: 52)
        }
    }
}
