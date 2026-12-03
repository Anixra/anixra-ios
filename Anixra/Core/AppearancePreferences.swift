import Foundation
import Observation
import SwiftUI

/// The three theme choices Anixart offers. Kept at file scope rather than
/// nested in the store so views, tests and the picker can name it without
/// touching the main actor.
enum AppTheme: String, CaseIterable, Identifiable, Sendable {
    case system
    case light
    case dark

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: "Как в системе"
        case .light: "Светлая"
        case .dark: "Тёмная"
        }
    }

    /// `nil` means «follow the system»: SwiftUI then reads the device setting
    /// on its own, including a change made while the app is open.
    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

/// Theme choice that survives a restart. The root view applies it with
/// `preferredColorScheme`; no screen forces a scheme of its own except the
/// player, which is always dark by design.
@Observable
@MainActor
final class AppearancePreferences {
    private(set) var theme: AppTheme

    @ObservationIgnored private let defaults: UserDefaults

    private enum Key {
        static let theme = "appearance.theme.v1"
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let stored = AppTheme(rawValue: defaults.string(forKey: Key.theme) ?? "") ?? .system
        // CI aid: `ANIXRA_THEME=light|dark|system` pins the theme for one
        // screenshot run without touching the device setting, so the shot can
        // prove that the app-level override wins. No effect in normal use.
        let forced = ProcessInfo.processInfo.environment["ANIXRA_THEME"].flatMap(AppTheme.init(rawValue:))
        theme = forced ?? stored
    }

    func setTheme(_ value: AppTheme) {
        theme = value
        defaults.set(value.rawValue, forKey: Key.theme)
    }
}
