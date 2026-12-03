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
                PlayerStage(model: model)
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
            if ProcessInfo.processInfo.environment["ANIXRA_PLAYER_FORCE_LANDSCAPE"] == "1" {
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
                    Button {
                        model.skipCurrentMark()
                    } label: {
                        Label(skip.title, systemImage: skip.symbol)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(.black.opacity(0.65), in: Capsule())
                            .overlay {
                                Capsule().stroke(.white.opacity(0.22), lineWidth: 0.75)
                            }
                    }
                    .buttonStyle(.plain)
                    .position(
                        x: metrics.videoRect.maxX - 96,
                        y: metrics.videoRect.maxY - 28
                    )
                }

                PlayerLoadingOverlay(model: model)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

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
                                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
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
            if model.controlsVisible || model.controlsLocked {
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
