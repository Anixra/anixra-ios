import Foundation
import Observation

/// Playback choices that survive an app restart. Only stable identifiers are
/// stored — never a signed stream URL.
@Observable
@MainActor
final class PlaybackPreferences {
    static let rates: [Double] = [0.5, 0.75, 1, 1.25, 1.5, 2]
    static let seekSteps: [Int] = [5, 10, 15, 30]
    static let openingSkipOptions: [Int] = [60, 85, 90, 120]

    private(set) var preferredDubberID: Int?
    private(set) var preferredSourceID: Int?
    private(set) var preferredQuality: String?
    private(set) var rate: Double
    private(set) var autoPlayNext: Bool
    private(set) var autoPictureInPicture: Bool
    private(set) var fillsScreen: Bool
    private(set) var seekStepSeconds: Int
    private(set) var openingSkipSeconds: Int
    private(set) var wifiOnlyDownloads: Bool

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var releaseDubberIDs: [String: Int]
    @ObservationIgnored private var releaseSourceIDs: [String: Int]

    private enum Key {
        static let dubber = "playback.dubber.v1"
        static let source = "playback.source.v1"
        static let releaseDubbers = "playback.releaseDubber.v1"
        static let releaseSources = "playback.releaseSource.v1"
        static let quality = "playback.quality.v1"
        static let rate = "playback.rate.v1"
        static let autoPlayNext = "playback.autoNext.v1"
        static let autoPiP = "playback.autoPiP.v1"
        static let fillsScreen = "playback.fillsScreen.v1"
        static let seekStep = "playback.seekStep.v1"
        static let openingSkip = "playback.openingSkip.v1"
        static let wifiOnlyDownloads = "downloads.wifiOnly.v1"
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let storedDubber = defaults.object(forKey: Key.dubber) as? Int
        let storedSource = defaults.object(forKey: Key.source) as? Int
        preferredDubberID = storedDubber
        preferredSourceID = storedSource
        releaseDubberIDs = defaults.dictionary(forKey: Key.releaseDubbers) as? [String: Int] ?? [:]
        releaseSourceIDs = defaults.dictionary(forKey: Key.releaseSources) as? [String: Int] ?? [:]
        preferredQuality = defaults.string(forKey: Key.quality)
        let storedRate = defaults.object(forKey: Key.rate) as? Double ?? 1
        rate = Self.rates.contains(storedRate) ? storedRate : 1
        autoPlayNext = defaults.object(forKey: Key.autoPlayNext) as? Bool ?? true
        autoPictureInPicture = defaults.object(forKey: Key.autoPiP) as? Bool ?? false
        fillsScreen = defaults.object(forKey: Key.fillsScreen) as? Bool ?? false
        let storedStep = defaults.object(forKey: Key.seekStep) as? Int ?? 10
        seekStepSeconds = Self.seekSteps.contains(storedStep) ? storedStep : 10
        let storedOpening = defaults.object(forKey: Key.openingSkip) as? Int ?? 85
        openingSkipSeconds = Self.openingSkipOptions.contains(storedOpening) ? storedOpening : 85
        wifiOnlyDownloads = defaults.object(forKey: Key.wifiOnlyDownloads) as? Bool ?? false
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

    /// Returns the remembered dubber for this release if one exists, falling
    /// back to the legacy global preference only when the user already has
    /// watch history for this release. Unwatched titles return `nil` so
    /// `PlaybackSelectionPolicy` auto-selects by episode count (voiceovers first).
    func resolvedPreferredDubberID(for releaseID: Int, hasWatched: Bool) -> Int? {
        if let perRelease = preferredDubberID(for: releaseID) {
            return perRelease
        }
        return hasWatched ? preferredDubberID : nil
    }

    func resolvedPreferredSourceID(for releaseID: Int, hasWatched: Bool) -> Int? {
        if let perRelease = preferredSourceID(for: releaseID) {
            return perRelease
        }
        return hasWatched ? preferredSourceID : nil
    }

    func setPreferredQuality(_ quality: String?) {
        preferredQuality = quality
        defaults.set(quality, forKey: Key.quality)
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

    func setOpeningSkipSeconds(_ value: Int) {
        let clamped = Self.openingSkipOptions.contains(value) ? value : 85
        openingSkipSeconds = clamped
        defaults.set(clamped, forKey: Key.openingSkip)
    }

    func setWifiOnlyDownloads(_ value: Bool) {
        wifiOnlyDownloads = value
        defaults.set(value, forKey: Key.wifiOnlyDownloads)
    }
}
