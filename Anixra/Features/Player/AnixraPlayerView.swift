import AVKit
import SwiftUI
import UIKit

/// Full-screen custom player. The composition order is fixed: black, video,
/// gestures, gradients and controls, loading/error, then the active panel.
struct AnixraPlayerView: View {
    let request: PlaybackRequest

    @Environment(AppEnvironment.self) private var environment
    @Environment(\.scenePhase) private var scenePhase

    private var coordinator: PlaybackCoordinator { environment.playback }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            if let model = coordinator.viewModel, model.release.id == request.release.id {
                if let web = model.activeWebPlayer, let url = web.url {
                    WebPlayerView(
                        url: url,
                        isIframe: web.isIframe,
                        title: model.release.title,
                        subtitle: model.episodeSubtitle,
                        onBackToPlayer: {
                            AnixraHaptics.tabSwitch()
                            model.closeWebPlayer()
                        },
                        onClose: {
                            coordinator.closePlayer()
                        }
                    )
                } else if coordinator.usesSystemPlayer {
                    SystemPlayerStage(
                        model: model,
                        onSwitchToAnixraPlayer: {
                            AnixraHaptics.tabSwitch()
                            coordinator.usesSystemPlayer = false
                        },
                        onClose: {
                            coordinator.closePlayer()
                        }
                    )
                } else {
                    PlayerStage(model: model)
                }
            } else {
                VStack(spacing: 14) {
                    ProgressView().tint(.white)
                    Text("Открываем плеер…")
                        .font(.system(size: 13))
                        .foregroundStyle(.white.opacity(0.7))
                }
            }
        }
        .preferredColorScheme(.dark)
        .statusBarHidden(true)
        .persistentSystemOverlays(.hidden)
        .task {
            OrientationController.shared.enterPlayer()
            coordinator.open(request)
            if let flag = ProcessInfo.processInfo.environment["ANIXRA_PLAYER_EXPANDED"] {
                coordinator.preferences.setFillsScreen(flag == "1")
            }
            if ProcessInfo.processInfo.environment["ANIXRA_PLAYER_FORCE_LANDSCAPE"] == "1"
                || coordinator.preferences.onlyLandscape {
                OrientationController.shared.requestLandscape()
            }
        }
        .onDisappear {
            coordinator.playerViewDidDisappear()
        }
        .onChange(of: scenePhase) { _, phase in
            coordinator.handleScenePhase(phase)
        }
    }
}

private struct PlayerStage: View {
    let model: PlayerViewModel
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Read from the key window because a `GeometryReader` that ignores the
    /// safe area reports zero insets.
    @State private var safeArea: UIEdgeInsets = .zero

    private var panelTransition: AnyTransition {
        if reduceMotion {
            return .opacity
        }
        return verticalSizeClass == .compact
            ? .move(edge: .trailing).combined(with: .opacity)
            : .move(edge: .bottom).combined(with: .opacity)
    }

    var body: some View {
        GeometryReader { proxy in
            let metrics = PlayerLayoutMetrics(
                size: proxy.size,
                safeAreaTop: safeArea.top,
                safeAreaLeft: safeArea.left,
                safeAreaRight: safeArea.right,
                safeAreaBottom: safeArea.bottom,
                fillsScreen: model.preferences.fillsScreen
            )

            ZStack(alignment: .topLeading) {
                Color.black

                videoLayer(metrics)
                gestureLayer(metrics)

                Group {
                    if let feedback = model.gestureFeedback {
                        PlayerGestureFeedbackOverlay(feedback: feedback)
                            .frame(width: metrics.videoRect.width, height: metrics.videoRect.height)
                            .position(x: metrics.videoRect.midX, y: metrics.videoRect.midY)
                            .transition(.opacity)
                    }
                }
                .animation(.easeInOut(duration: 0.18), value: model.gestureFeedback)

                if !metrics.isLandscape {
                    PlayerPortraitInfo(model: model, insets: metrics.infoInsets)
                        .frame(width: metrics.infoRect.width, height: metrics.infoRect.height)
                        .position(x: metrics.infoRect.midX, y: metrics.infoRect.midY)
                }

                controlsLayer(metrics)

                if !model.controlsVisible,
                   !model.controlsLocked,
                   let skip = model.skipKind {
                    Color.clear
                        .frame(width: metrics.videoRect.width, height: metrics.videoRect.height)
                        .overlay(alignment: .bottomTrailing) {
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
                            .padding(.trailing, 24)
                            .padding(.bottom, 32)
                        }
                        .position(x: metrics.videoRect.midX, y: metrics.videoRect.midY)
                }

                PlayerLoadingOverlay(model: model)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                if model.activePanel != nil {
                    Color.black.opacity(0.38)
                        .ignoresSafeArea()
                        .contentShape(Rectangle())
                        .onTapGesture {
                            model.closePanel()
                        }
                        .transition(.opacity)
                        .zIndex(9)
                }

                if let panel = model.activePanel {
                    PlayerPanelContainer(panel: panel, model: model)
                        .transition(panelTransition)
                        .zIndex(10)
                }

                if let notice = model.notice {
                    VStack {
                        Spacer()
                        Button {
                            model.dismissNotice()
                        } label: {
                            Text(notice)
                                .font(.system(size: 13))
                                .foregroundStyle(.white)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 10)
                                .glassEffect(.regular, in: .capsule)
                        }
                        .buttonStyle(.plain)
                        .padding(.horizontal, 24)
                        .padding(.bottom, 120)
                        .accessibilityLabel(notice)
                        .accessibilityHint("Скрыть сообщение")
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .transition(.opacity)
                    .zIndex(11)
                }
            }
            .onChange(of: proxy.size) { _, _ in
                safeArea = PlayerSafeArea.insets
            }
        }
        .ignoresSafeArea()
        .animation(.easeInOut(duration: 0.24), value: model.activePanel)
        .animation(.easeInOut(duration: 0.24), value: model.phase)
        .animation(.easeInOut(duration: 0.2), value: model.notice)
        .onAppear { safeArea = PlayerSafeArea.insets }
        .onChange(of: verticalSizeClass) { _, _ in
            safeArea = PlayerSafeArea.insets
        }
    }

    /// One stable `PlayerSurface` for both compositions. Only its frame and
    /// position change on rotation, so the AVPlayerLayer and the PiP controller
    /// are never recreated.
    private func videoLayer(_ metrics: PlayerLayoutMetrics) -> some View {
        PlayerSurface(
            player: model.avPlayer,
            gravity: metrics.videoGravity,
            onLayerReady: { layer in
                // Registering the PiP controller mutates observable state;
                // do it after the view update, never during it.
                Task { @MainActor in
                    guard environment.playback.viewModel === model else { return }
                    environment.playback.pictureInPicture.configure(layer: layer)
                }
            }
        )
        .frame(width: metrics.videoRect.width, height: metrics.videoRect.height)
        .position(x: metrics.videoRect.midX, y: metrics.videoRect.midY)
    }

    private func gestureLayer(_ metrics: PlayerLayoutMetrics) -> some View {
        PlayerGestureSurface(model: model)
            .frame(width: metrics.videoRect.width, height: metrics.videoRect.height)
            .position(x: metrics.videoRect.midX, y: metrics.videoRect.midY)
    }

    @ViewBuilder
    private func controlsLayer(_ metrics: PlayerLayoutMetrics) -> some View {
        Group {
            if model.controlsVisible {
                if metrics.isLandscape {
                    PlayerControlsOverlay(
                        model: model,
                        compact: false,
                        insets: metrics.controlsInsets
                    )
                    .transition(.opacity)
                } else {
                    PlayerControlsOverlay(
                        model: model,
                        compact: true,
                        insets: metrics.videoControlsInsets
                    )
                    .frame(width: metrics.videoRect.width, height: metrics.videoRect.height)
                    .position(x: metrics.videoRect.midX, y: metrics.videoRect.midY)
                    .transition(.opacity)
                }
            }
        }
        // Scoped to the controls: showing or hiding them must never animate the
        // video surface.
        .animation(.easeInOut(duration: 0.2), value: model.controlsVisible)
    }
}

// MARK: - Native System AVPlayerViewController Mode

private struct SystemPlayerStage: View {
    let model: PlayerViewModel
    let onSwitchToAnixraPlayer: () -> Void
    let onClose: () -> Void

    var body: some View {
        ZStack(alignment: .top) {
            Color.black.ignoresSafeArea()

            if let player = model.avPlayer {
                SystemAVPlayerView(
                    player: player,
                    allowsPiP: true,
                    autoPiP: model.preferences.autoPictureInPicture,
                    fillsScreen: model.preferences.fillsScreen
                )
                .ignoresSafeArea()
            }

            if let message = model.phase.failureMessage {
                VStack(spacing: 14) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.title)
                        .foregroundStyle(.orange)
                    Text(message)
                        .font(.subheadline)
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 24)
                    HStack(spacing: 12) {
                        Button("Повторить") { model.retry() }
                            .buttonStyle(.borderedProminent)
                        Button("Плеер Anixra", action: onSwitchToAnixraPlayer)
                            .buttonStyle(.bordered)
                            .tint(.white)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(.black.opacity(0.82))
            } else if model.phase.isLoading {
                VStack(spacing: 12) {
                    ProgressView().tint(.white)
                    Text(model.release.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    if let loadingTitle = model.phase.loadingTitle {
                        Text(loadingTitle)
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.7))
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(.black.opacity(0.75))
            }

            // Compact top Liquid Glass bar for switching back or closing cleanly.
            HStack(spacing: 10) {
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(width: 36, height: 36)
                        .glassEffect(.regular.interactive(), in: .circle)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Закрыть плеер")

                Spacer()

                Button(action: onSwitchToAnixraPlayer) {
                    Label("Плеер Anixra", systemImage: "slider.horizontal.3")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .frame(height: 36)
                        .glassEffect(.regular.interactive(), in: .capsule)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
        }
    }
}

private struct SystemAVPlayerView: UIViewControllerRepresentable {
    let player: AVPlayer
    let allowsPiP: Bool
    let autoPiP: Bool
    let fillsScreen: Bool

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let controller = AVPlayerViewController()
        controller.player = player
        controller.showsPlaybackControls = true
        controller.allowsPictureInPicturePlayback = allowsPiP
        controller.canStartPictureInPictureAutomaticallyFromInline = autoPiP
        controller.updatesNowPlayingInfoCenter = false
        controller.videoGravity = fillsScreen ? .resizeAspectFill : .resizeAspect
        return controller
    }

    func updateUIViewController(_ controller: AVPlayerViewController, context: Context) {
        if controller.player !== player {
            controller.player = player
        }
        controller.allowsPictureInPicturePlayback = allowsPiP
        controller.canStartPictureInPictureAutomaticallyFromInline = autoPiP
        controller.videoGravity = fillsScreen ? .resizeAspectFill : .resizeAspect
    }
}
