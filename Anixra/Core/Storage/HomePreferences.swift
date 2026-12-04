import Foundation
import Observation

/// Home choices that survive a restart: the default sub-feed and the saved
/// filter behind "Моя вкладка". Stored locally in UserDefaults, like
/// PlaybackPreferences; the server has no verified endpoint for a custom tab,
/// so nothing here is sent to Anixart as a stored tab.
@Observable
@MainActor
final class HomePreferences {
    var defaultSection: HomeSection
    var customFilter: FilterRequest?
    var customTabTitle: String?

    @ObservationIgnored private let defaults: UserDefaults

    private enum Key {
        static let defaultSection = "home.defaultSection.v1"
        static let customFilter = "home.customFilter.v1"
        static let customTabTitle = "home.customTabTitle.v1"
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let raw = defaults.string(forKey: Key.defaultSection),
           let section = HomeSection(rawValue: raw) {
            defaultSection = section
        } else {
            defaultSection = .latest
        }
        if let data = defaults.data(forKey: Key.customFilter) {
            customFilter = try? JSONDecoder().decode(FilterRequest.self, from: data)
        } else {
            customFilter = nil
        }
        let storedTitle = defaults.string(forKey: Key.customTabTitle)?.trimmingCharacters(in: .whitespacesAndNewlines)
        customTabTitle = storedTitle?.isEmpty == false ? storedTitle : nil
    }

    var isCustomConfigured: Bool { customFilter != nil }
    var resolvedCustomTitle: String { customTabTitle ?? HomeSection.custom.title }

    func setDefaultSection(_ section: HomeSection) {
        defaultSection = section
        defaults.set(section.rawValue, forKey: Key.defaultSection)
    }

    func setCustomFilter(_ filter: FilterRequest?) {
        customFilter = filter
        if let filter, let data = try? JSONEncoder().encode(filter) {
            defaults.set(data, forKey: Key.customFilter)
        } else {
            defaults.removeObject(forKey: Key.customFilter)
        }
    }

    func setCustomTabTitle(_ title: String?) {
        let trimmed = title?.trimmingCharacters(in: .whitespacesAndNewlines)
        customTabTitle = trimmed?.isEmpty == false ? trimmed : nil
        if let customTabTitle {
            defaults.set(customTabTitle, forKey: Key.customTabTitle)
        } else {
            defaults.removeObject(forKey: Key.customTabTitle)
        }
    }

    func reset() {
        setDefaultSection(.latest)
        setCustomFilter(nil)
        setCustomTabTitle(nil)
    }
}
