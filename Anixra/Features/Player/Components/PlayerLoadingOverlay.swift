import SwiftUI
import UIKit

/// Loading, failure, and ended states rendered with native iOS 26 Liquid Glass
/// surfaces and `.glass` / `.glassProminent` buttons.
struct PlayerLoadingOverlay: View {
    let model: PlayerViewModel

    var body: some View {
        Group {
            if let title = model.phase.loadingTitle {
                card {
                    ProgressView().tint(.white)
                    Text(title)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.white)
                }
            } else if let message = model.phase.failureMessage {
                failureCard(message)
            } else if model.phase == .ended {
                endedCard
            } else if model.isBuffering && !model.controlsVisible {
                VStack {
                    Spacer()
                    bufferingPill
                        .padding(.bottom, 48)
                }
            }
        }
        .allowsHitTesting(model.phase == .ended || model.phase.failureMessage != nil)
    }

    private func card<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(spacing: 14, content: content)
            .padding(22)
            .frame(maxWidth: 320)
            .glassEffect(
                .regular.tint(Color.black.opacity(0.38)),
                in: RoundedRectangle(cornerRadius: 24, style: .continuous)
            )
            .padding(24)
    }

    private func failureCard(_ message: String) -> some View {
        VStack(spacing: 14) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.title2)
                .foregroundStyle(.yellow)
            Text("Не удалось воспроизвести")
                .font(.headline)
                .foregroundStyle(.white)
            Text(message)
                .font(.footnote)
                .foregroundStyle(.white.opacity(0.78))
                .multilineTextAlignment(.center)

            VStack(spacing: 10) {
                HStack(spacing: 10) {
                    Button {
                        AnixraHaptics.primaryCTA()
                        model.retry()
                    } label: {
                        Text("Повторить")
                            .foregroundStyle(.white)
                    }
                    .buttonStyle(.glassProminent)
                    .tint(Color.accentColor)

                    if model.webFallback?.url != nil || URL(string: model.selectedEpisode?.url ?? "") != nil {
                        Button {
                            AnixraHaptics.light()
                            model.openInWebPlayer()
                        } label: {
                            Text("Веб-плеер")
                                .foregroundStyle(.white)
                        }
                        .buttonStyle(.glass)
                    } else if !model.sources.isEmpty {
                        Button {
                            AnixraHaptics.light()
                            model.open(.sources)
                        } label: {
                            Text("Сменить плеер")
                                .foregroundStyle(.white)
                        }
                        .buttonStyle(.glass)
                    }
                }

                HStack(spacing: 10) {
                    if (model.webFallback?.url != nil || URL(string: model.selectedEpisode?.url ?? "") != nil), !model.sources.isEmpty {
                        Button {
                            AnixraHaptics.light()
                            model.open(.sources)
                        } label: {
                            Text("Сменить плеер")
                                .foregroundStyle(.white)
                        }
                        .buttonStyle(.glass)
                    }

                    if model.dubbers.count > 1 {
                        Button {
                            AnixraHaptics.light()
                            model.open(.dubbers)
                        } label: {
                            Text("Сменить озвучку")
                                .foregroundStyle(.white)
                        }
                        .buttonStyle(.glass)
                    }
                }

                if let openExternal = model.onOpenExternalPlatforms {
                    Button {
                        AnixraHaptics.light()
                        openExternal()
                    } label: {
                        Label("Где посмотреть (внешние сервисы)", systemImage: "play.tv")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.white)
                    }
                    .buttonStyle(.glass)
                }
            }

            Button("Закрыть") {
                AnixraHaptics.light()
                model.requestClose()
            }
            .buttonStyle(.plain)
            .font(.footnote)
            .foregroundStyle(.white.opacity(0.7))
        }
        .padding(22)
        .frame(maxWidth: 340)
        .glassEffect(
            .regular.tint(Color.black.opacity(0.38)),
            in: RoundedRectangle(cornerRadius: 24, style: .continuous)
        )
        .padding(24)
    }

    private var endedCard: some View {
        VStack(spacing: 14) {
            Image(systemName: "checkmark.circle.fill")
                .font(.title2)
                .foregroundStyle(.white.opacity(0.9))
            Text("Серия завершена")
                .font(.headline)
                .foregroundStyle(.white)

            HStack(spacing: 10) {
                if model.hasNextEpisode {
                    Button {
                        AnixraHaptics.primaryCTA()
                        model.playNext()
                    } label: {
                        Text("Следующая серия")
                            .foregroundStyle(.white)
                    }
                    .buttonStyle(.glassProminent)
                    .tint(Color.accentColor)
                }
                Button {
                    AnixraHaptics.light()
                    model.replay()
                } label: {
                    Text("Повторить")
                        .foregroundStyle(.white)
                }
                .buttonStyle(.glass)
            }

            Button("Закрыть") {
                AnixraHaptics.light()
                model.requestClose()
            }
            .buttonStyle(.plain)
            .font(.footnote)
            .foregroundStyle(.white.opacity(0.7))
        }
        .padding(22)
        .frame(maxWidth: 340)
        .glassEffect(
            .regular.tint(Color.black.opacity(0.38)),
            in: RoundedRectangle(cornerRadius: 24, style: .continuous)
        )
        .padding(24)
    }

    private var bufferingPill: some View {
        HStack(spacing: 8) {
            ProgressView().tint(.white)
            Text("Буферизация…")
                .font(.footnote.weight(.medium))
                .foregroundStyle(.white)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .glassEffect(.regular, in: .capsule)
        .allowsHitTesting(false)
    }
}
