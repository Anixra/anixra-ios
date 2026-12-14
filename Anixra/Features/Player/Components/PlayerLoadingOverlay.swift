import SwiftUI
import UIKit

/// Loading is a message, not an endless spinner: every network step has a
/// deadline and every failure offers retry, another source and close.
struct PlayerLoadingOverlay: View {
    let model: PlayerViewModel

    var body: some View {
        Group {
            if let title = model.phase.loadingTitle {
                card {
                    ProgressView().tint(.white)
                    Text(title)
                        .font(.system(size: 15, weight: .medium))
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
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .padding(24)
    }

    private func failureCard(_ message: String) -> some View {
        VStack(spacing: 14) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.title2)
                .foregroundStyle(.yellow)
            Text("Не удалось воспроизвести")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.white)
            Text(message)
                .font(.system(size: 13))
                .foregroundStyle(.white.opacity(0.75))
                .multilineTextAlignment(.center)

            VStack(spacing: 10) {
                HStack(spacing: 10) {
                    Button("Повторить") {
                        model.retry()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Color.accentColor)

                    if model.webFallback?.url != nil || URL(string: model.selectedEpisode?.url ?? "") != nil {
                        Button("Веб-плеер") {
                            model.openInWebPlayer()
                        }
                        .buttonStyle(.bordered)
                        .tint(.white)
                    } else if !model.sources.isEmpty {
                        Button("Сменить плеер") {
                            model.open(.sources)
                        }
                        .buttonStyle(.bordered)
                        .tint(.white)
                    }
                }

                HStack(spacing: 10) {
                    if (model.webFallback?.url != nil || URL(string: model.selectedEpisode?.url ?? "") != nil), !model.sources.isEmpty {
                        Button("Сменить плеер") {
                            model.open(.sources)
                        }
                        .buttonStyle(.bordered)
                        .tint(.white)
                    }

                    if model.dubbers.count > 1 {
                        Button("Сменить озвучку") {
                            model.open(.dubbers)
                        }
                        .buttonStyle(.bordered)
                        .tint(.white)
                    }
                }

                if let openExternal = model.onOpenExternalPlatforms {
                    Button {
                        openExternal()
                    } label: {
                        Label("Где посмотреть (внешние сервисы)", systemImage: "play.tv")
                            .font(.system(size: 13, weight: .semibold))
                    }
                    .buttonStyle(.bordered)
                    .tint(.white)
                }
            }

            Button("Закрыть") {
                model.requestClose()
            }
            .buttonStyle(.plain)
            .font(.system(size: 13))
            .foregroundStyle(.white.opacity(0.7))
        }
        .padding(22)
        .frame(maxWidth: 340)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .padding(24)
    }

    private var endedCard: some View {
        VStack(spacing: 14) {
            Image(systemName: "checkmark.circle.fill")
                .font(.title2)
                .foregroundStyle(.white.opacity(0.85))
            Text("Серия завершена")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.white)

            HStack(spacing: 10) {
                if model.hasNextEpisode {
                    Button("Следующая серия") {
                        model.playNext()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.indigo)
                }
                Button("Повторить") {
                    model.replay()
                }
                .buttonStyle(.bordered)
                .tint(.white)
            }

            Button("Закрыть") {
                model.requestClose()
            }
            .buttonStyle(.plain)
            .font(.system(size: 13))
            .foregroundStyle(.white.opacity(0.7))
        }
        .padding(22)
        .frame(maxWidth: 340)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .padding(24)
    }

    private var bufferingPill: some View {
        HStack(spacing: 8) {
            ProgressView().tint(.white)
            Text("Буферизация…")
                .font(.system(size: 13))
                .foregroundStyle(.white)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(.ultraThinMaterial, in: Capsule())
        .allowsHitTesting(false)
    }
}
