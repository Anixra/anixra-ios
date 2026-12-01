import SwiftUI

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

    private var panelTransition: AnyTransition {
        verticalSizeClass == .compact
            ? .move(edge: .trailing).combined(with: .opacity)
            : .move(edge: .bottom).combined(with: .opacity)
    }

    var body: some View {
        ZStack {
            Color.black
                .ignoresSafeArea()

            PlayerSurface(
                player: model.avPlayer,
                gravity: model.videoGravity,
                onLayerReady: { layer in
                    // Registering the PiP controller mutates observable state;
                    // do it after the view update, never during it.
                    Task { @MainActor in
                        guard environment.playback.viewModel === model else { return }
                        environment.playback.pictureInPicture.configure(layer: layer)
                    }
                }
            )
            .ignoresSafeArea()

            PlayerGestureSurface(model: model)
                .ignoresSafeArea()

            if model.controlsVisible || model.controlsLocked {
                PlayerControlsOverlay(model: model)
                    .transition(.opacity)
            }

            PlayerLoadingOverlay(model: model)

            if let panel = model.activePanel {
                PlayerPanelContainer(panel: panel, model: model)
                    .transition(panelTransition)
                    .zIndex(10)
            }

            if let notice = model.notice {
                VStack {
                    Spacer()
                    Text(notice)
                        .font(.system(size: 13))
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .padding(.horizontal, 24)
                        .padding(.bottom, 120)
                        .onTapGesture { model.dismissNotice() }
                }
                .transition(.opacity)
                .zIndex(11)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: model.controlsVisible)
        .animation(.easeInOut(duration: 0.24), value: model.activePanel)
        .animation(.easeInOut(duration: 0.24), value: model.phase)
        .animation(.easeInOut(duration: 0.2), value: model.notice)
    }
}
