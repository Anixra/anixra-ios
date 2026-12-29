import Foundation
import Observation

/// Lightweight metadata for the last watched selection per release, mirroring
/// Android's `LastWatchedEpisode` Room table so cards display "Озвучка · Плеер · Серия N".
struct LastWatchedSelection: Codable, Sendable, Equatable {
    var dubberID: Int
    var dubberName: String
    var sourceID: Int
    var sourceName: String
    var episodePosition: Int
    var episodeName: String
    var updatedAt: Date
}

/// Playback choices that survive an app restart. Only stable identifiers are
/// stored — never a signed stream URL.
@Observable
@MainActor
final class PlaybackPreferences {
    static let rates: [Double] = [0.5, 0.75, 1, 1.25, 1.5, 2]
    static let seekSteps: [Int] = [5, 10, 15, 30]
    static let openingSkipOptions: [Int] = [60, 85, 90, 120]
    static let openingSkipRange: ClosedRange<Int> = 30...180
    static let qualityOptions: [String] = ["1080p", "720p", "480p", "360p"]

    private(set) var preferredDubberID: Int?
    private(set) var preferredSourceID: Int?
    private(set) var preferredQuality: String?
    private(set) var downloadQuality: String?
    private(set) var playerEngine: PlayerEngineMode
    private(set) var rate: Double
    private(set) var autoPlayNext: Bool
    private(set) var autoPictureInPicture: Bool
    private(set) var fillsScreen: Bool
    private(set) var onlyLandscape: Bool
    private(set) var rememberVoiceoverAndSource: Bool
    private(set) var skipStreamingPlatforms: Bool
    private(set) var episodeSortAscending: Bool
    private(set) var seekStepSeconds: Int
    private(set) var openingSkipSeconds: Int
    private(set) var openingSkipAutoMode: Bool
    private(set) var autoSkipMarkedSegments: Bool
    private(set) var wifiOnlyDownloads: Bool
    private(set) var doubleTapSeekEnabled: Bool
    private(set) var longPressSpeedBoostEnabled: Bool
    private(set) var pinchToFillEnabled: Bool
    private(set) var brightnessVolumeGesturesEnabled: Bool
    private(set) var showAirPlayButton: Bool

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var releaseDubberIDs: [String: Int]
    @ObservationIgnored private var releaseSourceIDs: [String: Int]
    @ObservationIgnored private(set) var unlockedThirdPartyReleaseIDs: Set<Int>
    @ObservationIgnored private var lastWatchedSelections: [String: LastWatchedSelection]

    private enum Key {
        static let dubber = "playback.dubber.v1"
        static let source = "playback.source.v1"
        static let releaseDubbers = "playback.releaseDubber.v1"
        static let releaseSources = "playback.releaseSource.v1"
        static let unlockedThirdParty = "playback.unlockedThirdParty.v1"
        static let lastSelections = "playback.lastSelection.v1"
        static let quality = "playback.quality.v1"
        static let downloadQuality = "downloads.quality.v1"
        static let playerEngine = "playback.engine.v1"
        static let rate = "playback.rate.v1"
        static let autoPlayNext = "playback.autoNext.v1"
        static let autoPiP = "playback.autoPiP.v1"
        static let fillsScreen = "playback.fillsScreen.v1"
        static let onlyLandscape = "playback.onlyLandscape.v1"
        static let rememberVoiceover = "playback.rememberVoiceover.v1"
        static let skipStreamingPlatforms = "playback.skipStreamingPlatforms.v1"
        static let episodeSortAsc = "playback.episodeSortAsc.v1"
        static let seekStep = "playback.seekStep.v1"
        static let openingSkip = "playback.openingSkip.v1"
        static let openingSkipAuto = "playback.openingSkipAuto.v1"
        static let autoSkipSegments = "playback.autoSkipSegments.v1"
        static let wifiOnlyDownloads = "downloads.wifiOnly.v1"
        static let doubleTapSeek = "playback.gesture.doubleTap.v1"
        static let longPressBoost = "playback.gesture.longPressBoost.v1"
        static let pinchToFill = "playback.gesture.pinchToFill.v1"
        static let brightnessVolume = "playback.gesture.brightnessVolume.v1"
        static let showAirPlay = "playback.ui.showAirPlay.v1"
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let storedDubber = defaults.object(forKey: Key.dubber) as? Int
        let storedSource = defaults.object(forKey: Key.source) as? Int
        preferredDubberID = storedDubber
        preferredSourceID = storedSource
        releaseDubberIDs = defaults.dictionary(forKey: Key.releaseDubbers) as? [String: Int] ?? [:]
        releaseSourceIDs = defaults.dictionary(forKey: Key.releaseSources) as? [String: Int] ?? [:]
        unlockedThirdPartyReleaseIDs = Set(defaults.array(forKey: Key.unlockedThirdParty) as? [Int] ?? [])
        if let data = defaults.data(forKey: Key.lastSelections),
           let decoded = try? JSONDecoder().decode([String: LastWatchedSelection].self, from: data) {
            lastWatchedSelections = decoded
        } else {
            lastWatchedSelections = [:]
        }
        preferredQuality = defaults.string(forKey: Key.quality)
        downloadQuality = defaults.string(forKey: Key.downloadQuality)
        playerEngine = PlayerEngineMode(rawValue: defaults.string(forKey: Key.playerEngine) ?? "") ?? .anixra
        let storedRate = defaults.object(forKey: Key.rate) as? Double ?? 1
        rate = Self.rates.contains(storedRate) ? storedRate : 1
        autoPlayNext = defaults.object(forKey: Key.autoPlayNext) as? Bool ?? true
        autoPictureInPicture = defaults.object(forKey: Key.autoPiP) as? Bool ?? false
        fillsScreen = defaults.object(forKey: Key.fillsScreen) as? Bool ?? false
        onlyLandscape = defaults.object(forKey: Key.onlyLandscape) as? Bool ?? false
        rememberVoiceoverAndSource = defaults.object(forKey: Key.rememberVoiceover) as? Bool ?? true
        skipStreamingPlatforms = defaults.object(forKey: Key.skipStreamingPlatforms) as? Bool ?? false
        episodeSortAscending = defaults.object(forKey: Key.episodeSortAsc) as? Bool ?? true
        let storedStep = defaults.object(forKey: Key.seekStep) as? Int ?? 10
        seekStepSeconds = Self.seekSteps.contains(storedStep) ? storedStep : 10
        let storedOpening = defaults.object(forKey: Key.openingSkip) as? Int ?? 85
        openingSkipSeconds = min(max(storedOpening, Self.openingSkipRange.lowerBound), Self.openingSkipRange.upperBound)
        openingSkipAutoMode = defaults.object(forKey: Key.openingSkipAuto) as? Bool ?? true
        autoSkipMarkedSegments = defaults.object(forKey: Key.autoSkipSegments) as? Bool ?? false
        wifiOnlyDownloads = defaults.object(forKey: Key.wifiOnlyDownloads) as? Bool ?? false
        doubleTapSeekEnabled = defaults.object(forKey: Key.doubleTapSeek) as? Bool ?? true
        longPressSpeedBoostEnabled = defaults.object(forKey: Key.longPressBoost) as? Bool ?? true
        pinchToFillEnabled = defaults.object(forKey: Key.pinchToFill) as? Bool ?? true
        brightnessVolumeGesturesEnabled = defaults.object(forKey: Key.brightnessVolume) as? Bool ?? true
        showAirPlayButton = defaults.object(forKey: Key.showAirPlay) as? Bool ?? true
    }

    func setPreferredDubber(_ id: Int?) {
        preferredDubberID = id
        defaults.set(id, forKey: Key.dubber)
    }

    func setPreferredSource(_ id: Int?) {
        preferredSourceID = id
        defaults.set(id, forKey: Key.source)
    }

    func preferredDubberID(for releaseID: Int) -> Int? {
        releaseDubberIDs[String(releaseID)]
    }

    func preferredSourceID(for releaseID: Int) -> Int? {
        releaseSourceIDs[String(releaseID)]
    }

    func setPreferredDubber(_ id: Int?, for releaseID: Int) {
        setPreferredDubber(id)
        let key = String(releaseID)
        if let id {
            releaseDubberIDs[key] = id
        } else {
            releaseDubberIDs.removeValue(forKey: key)
        }
        defaults.set(releaseDubberIDs, forKey: Key.releaseDubbers)
    }

    func setPreferredSource(_ id: Int?, for releaseID: Int) {
        setPreferredSource(id)
        let key = String(releaseID)
        if let id {
            releaseSourceIDs[key] = id
        } else {
            releaseSourceIDs.removeValue(forKey: key)
        }
        defaults.set(releaseSourceIDs, forKey: Key.releaseSources)
    }

    func isThirdPartyUnlocked(for releaseID: Int) -> Bool {
        unlockedThirdPartyReleaseIDs.contains(releaseID)
    }

    func markThirdPartyUnlocked(for releaseID: Int) {
        guard unlockedThirdPartyReleaseIDs.insert(releaseID).inserted else { return }
        defaults.set(Array(unlockedThirdPartyReleaseIDs), forKey: Key.unlockedThirdParty)
    }

    func lastSelection(for releaseID: Int) -> LastWatchedSelection? {
        lastWatchedSelections[String(releaseID)]
    }

    func saveLastSelection(_ selection: LastWatchedSelection, for releaseID: Int) {
        lastWatchedSelections[String(releaseID)] = selection
        if lastWatchedSelections.count > 200 {
            let sorted = lastWatchedSelections.sorted { $0.value.updatedAt > $1.value.updatedAt }
            lastWatchedSelections = Dictionary(uniqueKeysWithValues: sorted.prefix(200).map { ($0.key, $0.value) })
        }
        if let encoded = try? JSONEncoder().encode(lastWatchedSelections) {
            defaults.set(encoded, forKey: Key.lastSelections)
        }
    }

    func setSkipStreamingPlatforms(_ value: Bool) {
        skipStreamingPlatforms = value
        defaults.set(value, forKey: Key.skipStreamingPlatforms)
    }

    func setEpisodeSortAscending(_ value: Bool) {
        episodeSortAscending = value
        defaults.set(value, forKey: Key.episodeSortAsc)
    }

    /// Returns the remembered dubber for this release if one exists, falling
    /// back to the legacy global preference only when the user already has
    /// watch history for this release. Unwatched titles return `nil` so
    /// `PlaybackSelectionPolicy` auto-selects by episode count (voiceovers first).
    func resolvedPreferredDubberID(for releaseID: Int, hasWatched: Bool) -> Int? {
        guard rememberVoiceoverAndSource else { return nil }
        if let perRelease = preferredDubberID(for: releaseID) {
            return perRelease
        }
        return hasWatched ? preferredDubberID : nil
    }

    func resolvedPreferredSourceID(for releaseID: Int, hasWatched: Bool) -> Int? {
        guard rememberVoiceoverAndSource else { return nil }
        if let perRelease = preferredSourceID(for: releaseID) {
            return perRelease
        }
        return hasWatched ? preferredSourceID : nil
    }

    func setPreferredQuality(_ quality: String?) {
        preferredQuality = quality
        defaults.set(quality, forKey: Key.quality)
    }

    func setDownloadQuality(_ quality: String?) {
        downloadQuality = quality
        defaults.set(quality, forKey: Key.downloadQuality)
    }

    func setPlayerEngine(_ value: PlayerEngineMode) {
        playerEngine = value
        defaults.set(value.rawValue, forKey: Key.playerEngine)
    }

    func setOnlyLandscape(_ value: Bool) {
        onlyLandscape = value
        defaults.set(value, forKey: Key.onlyLandscape)
    }

    func setRememberVoiceoverAndSource(_ value: Bool) {
        rememberVoiceoverAndSource = value
        defaults.set(value, forKey: Key.rememberVoiceover)
    }

    func resetRememberedSelections() {
        preferredDubberID = nil
        preferredSourceID = nil
        releaseDubberIDs = [:]
        releaseSourceIDs = [:]
        lastWatchedSelections = [:]
        defaults.removeObject(forKey: Key.dubber)
        defaults.removeObject(forKey: Key.source)
        defaults.removeObject(forKey: Key.releaseDubbers)
        defaults.removeObject(forKey: Key.releaseSources)
        defaults.removeObject(forKey: Key.lastSelections)
    }

    func setRate(_ value: Double) {
        let clamped = Self.rates.contains(value) ? value : 1
        rate = clamped
        defaults.set(clamped, forKey: Key.rate)
    }

    func setAutoPlayNext(_ value: Bool) {
        autoPlayNext = value
        defaults.set(value, forKey: Key.autoPlayNext)
    }

    func setAutoPictureInPicture(_ value: Bool) {
        autoPictureInPicture = value
        defaults.set(value, forKey: Key.autoPiP)
    }

    func setFillsScreen(_ value: Bool) {
        fillsScreen = value
        defaults.set(value, forKey: Key.fillsScreen)
    }

    func setSeekStepSeconds(_ value: Int) {
        let clamped = Self.seekSteps.contains(value) ? value : 10
        seekStepSeconds = clamped
        defaults.set(clamped, forKey: Key.seekStep)
    }

    var customOpeningSkipSeconds: Int? {
        openingSkipAutoMode ? nil : openingSkipSeconds
    }

    var openingSkipSummary: String {
        if openingSkipAutoMode {
            return autoSkipMarkedSegments ? "Авто · автопропуск" : "Авто"
        }
        return "+\(openingSkipSeconds) с" + (autoSkipMarkedSegments ? " · авто" : "")
    }

    func setOpeningSkipSeconds(_ value: Int) {
        let clamped = min(max(value, Self.openingSkipRange.lowerBound), Self.openingSkipRange.upperBound)
        openingSkipSeconds = clamped
        defaults.set(clamped, forKey: Key.openingSkip)
    }

    func setOpeningSkipAutoMode(_ value: Bool) {
        openingSkipAutoMode = value
        defaults.set(value, forKey: Key.openingSkipAuto)
    }

    func setAutoSkipMarkedSegments(_ value: Bool) {
        autoSkipMarkedSegments = value
        defaults.set(value, forKey: Key.autoSkipSegments)
    }

    func setWifiOnlyDownloads(_ value: Bool) {
        wifiOnlyDownloads = value
        defaults.set(value, forKey: Key.wifiOnlyDownloads)
    }

    func setDoubleTapSeekEnabled(_ value: Bool) {
        doubleTapSeekEnabled = value
        defaults.set(value, forKey: Key.doubleTapSeek)
    }

    func setLongPressSpeedBoostEnabled(_ value: Bool) {
        longPressSpeedBoostEnabled = value
        defaults.set(value, forKey: Key.longPressBoost)
    }

    func setPinchToFillEnabled(_ value: Bool) {
        pinchToFillEnabled = value
        defaults.set(value, forKey: Key.pinchToFill)
    }

    func setBrightnessVolumeGesturesEnabled(_ value: Bool) {
        brightnessVolumeGesturesEnabled = value
        defaults.set(value, forKey: Key.brightnessVolume)
    }

    func setShowAirPlayButton(_ value: Bool) {
        showAirPlayButton = value
        defaults.set(value, forKey: Key.showAirPlay)
    }
}
