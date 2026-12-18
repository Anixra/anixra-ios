import AVFoundation
import Foundation
import Testing
@testable import Anixra

private struct Stage13StubResolver: PlaybackResolving {
    func dubbers(releaseId: Int) async throws -> [Dubber] { [] }
    func sources(releaseId: Int, typeId: Int) async throws -> [VideoSource] { [] }
    func episodes(releaseId: Int, typeId: Int, sourceId: Int) async throws -> [Episode] { [] }
    func streams(releaseId: Int, source: VideoSource, episode: Episode) async throws -> PlaybackStreamSet {
        PlaybackStreamSet(direct: [], webURL: nil, providerName: nil)
    }
}

@MainActor
private final class Stage13StubEngine: PlaybackEngine {
    var avPlayer: AVPlayer? { nil }
    var snapshot = PlaybackSnapshot()
    var subtitleTracks: [SubtitleTrack] = []
    var selectedSubtitleID: String?
    var onSnapshot: ((PlaybackSnapshot) -> Void)?
    var onProgress: ((Double, Double) -> Void)?
    var onEnded: (() -> Void)?
    var onFailure: ((String) -> Void)?

    private(set) var lastRate: Double?

    func prepare(_ source: PlaybackSource, resumeAt: Double) async throws {}
    func play() {}
    func pause() {}
    func setRate(_ rate: Double) { lastRate = rate }
    func seek(to seconds: Double) {}
    func seek(by seconds: Double) {}
    func selectSubtitle(id: String?) { selectedSubtitleID = id }
    func shutdown() {}
}

@Suite("Stage 13: Player Gestures & AirPlay Preferences")
struct Stage13PlayerGesturesAndFeedTests {

    @Test("All gesture and AirPlay preferences default to true and persist toggles")
    @MainActor
    func gesturePreferencesPersistence() {
        let suiteName = "app.anixra.stage13.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let prefs = PlaybackPreferences(defaults: defaults)
        #expect(prefs.doubleTapSeekEnabled == true)
        #expect(prefs.longPressSpeedBoostEnabled == true)
        #expect(prefs.pinchToFillEnabled == true)
        #expect(prefs.brightnessVolumeGesturesEnabled == true)
        #expect(prefs.showAirPlayButton == true)

        prefs.setDoubleTapSeekEnabled(false)
        prefs.setLongPressSpeedBoostEnabled(false)
        prefs.setPinchToFillEnabled(false)
        prefs.setBrightnessVolumeGesturesEnabled(false)
        prefs.setShowAirPlayButton(false)

        let reloaded = PlaybackPreferences(defaults: defaults)
        #expect(reloaded.doubleTapSeekEnabled == false)
        #expect(reloaded.longPressSpeedBoostEnabled == false)
        #expect(reloaded.pinchToFillEnabled == false)
        #expect(reloaded.brightnessVolumeGesturesEnabled == false)
        #expect(reloaded.showAirPlayButton == false)
    }

    @Test("PlayerViewModel clamps volume/brightness gesture feedback and respects speed boost toggle")
    @MainActor
    func gestureFeedbackAndBoostGating() {
        let suiteName = "app.anixra.stage13.vm.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let prefs = PlaybackPreferences(defaults: defaults)
        let library = LocalLibraryStore(defaults: defaults)
        let engine = Stage13StubEngine()
        let vm = PlayerViewModel(
            release: AnimeRelease(id: 10, titleRu: "Тест", image: ""),
            resolver: Stage13StubResolver(),
            library: library,
            preferences: prefs,
            engine: engine
        )

        vm.adjustVolumeByGesture(-0.5)
        #expect(vm.currentVolume == 0)
        #expect(vm.gestureFeedback?.kind == .volume(0))

        vm.adjustVolumeByGesture(1.4)
        #expect(vm.currentVolume == 1)
        #expect(vm.gestureFeedback?.kind == .volume(1))

        vm.showBrightnessGestureFeedback(0.65)
        #expect(vm.gestureFeedback?.kind == .brightness(0.65))

        prefs.setLongPressSpeedBoostEnabled(false)
        vm.setSpeedBoost(true)
        #expect(vm.isSpeedBoostActive == false)
        #expect(engine.lastRate == nil)

        prefs.setLongPressSpeedBoostEnabled(true)
        vm.setSpeedBoost(true)
        #expect(vm.isSpeedBoostActive == true)
        #expect(engine.lastRate == 2.0)
        #expect(vm.gestureFeedback?.kind == .speedBoost(2.0))

        // Turning off while active restores normal playback rate cleanly.
        vm.toggleLongPressSpeedBoost()
        #expect(prefs.longPressSpeedBoostEnabled == false)
        #expect(vm.isSpeedBoostActive == false)
        #expect(engine.lastRate == 1.0)
    }
}
