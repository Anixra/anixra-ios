import Foundation
import Observation
import SwiftUI
import UIKit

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

enum AccentColorPreset: String, CaseIterable, Identifiable, Sendable {
    case indigo
    case purple
    case blue
    case emerald
    case pink
    case orange

    var id: String { rawValue }

    var title: String {
        switch self {
        case .indigo: "Индиго"
        case .purple: "Фиолетовый"
        case .blue: "Синий"
        case .emerald: "Изумрудный"
        case .pink: "Розовый"
        case .orange: "Оранжевый"
        }
    }

    var color: Color {
        switch self {
        case .indigo: .indigo
        case .purple: .purple
        case .blue: .blue
        case .emerald: Color(red: 0.10, green: 0.68, blue: 0.48)
        case .pink: .pink
        case .orange: .orange
        }
    }
}

/// Theme & accent color choices that survive a restart.
@Observable
@MainActor
final class AppearancePreferences {
    private(set) var theme: AppTheme
    private(set) var selectedPreset: AccentColorPreset?
    private(set) var accentColor: Color

    @ObservationIgnored private let defaults: UserDefaults

    private enum Key {
        static let theme = "appearance.theme.v1"
        static let accentPreset = "appearance.accent.preset.v1"
        static let accentCustomHex = "appearance.accent.hex.v1"
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let stored = AppTheme(rawValue: defaults.string(forKey: Key.theme) ?? "") ?? .system
        let forced = ProcessInfo.processInfo.environment["ANIXRA_THEME"].flatMap(AppTheme.init(rawValue:))
        theme = forced ?? stored

        if let hex = defaults.string(forKey: Key.accentCustomHex),
           let custom = Self.color(fromHex: hex) {
            selectedPreset = nil
            accentColor = custom
        } else {
            let preset = AccentColorPreset(rawValue: defaults.string(forKey: Key.accentPreset) ?? "") ?? .indigo
            selectedPreset = preset
            accentColor = preset.color
        }
    }

    func setTheme(_ value: AppTheme) {
        theme = value
        defaults.set(value.rawValue, forKey: Key.theme)
    }

    func setAccentPreset(_ preset: AccentColorPreset) {
        selectedPreset = preset
        accentColor = preset.color
        defaults.set(preset.rawValue, forKey: Key.accentPreset)
        defaults.removeObject(forKey: Key.accentCustomHex)
    }

    func setCustomAccentColor(_ color: Color) {
        selectedPreset = nil
        accentColor = color
        if let hex = Self.hex(from: color) {
            defaults.set(hex, forKey: Key.accentCustomHex)
        }
        defaults.removeObject(forKey: Key.accentPreset)
    }

    nonisolated static func hex(from color: Color) -> String? {
        let uiColor = UIColor(color)
        var r: CGFloat = 0
        var g: CGFloat = 0
        var b: CGFloat = 0
        var a: CGFloat = 0
        guard uiColor.getRed(&r, green: &g, blue: &b, alpha: &a) else { return nil }
        return String(
            format: "#%02X%02X%02X",
            Int(round(max(0, min(1, r)) * 255)),
            Int(round(max(0, min(1, g)) * 255)),
            Int(round(max(0, min(1, b)) * 255))
        )
    }

    nonisolated static func color(fromHex hex: String) -> Color? {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        guard cleaned.count == 6, let value = UInt64(cleaned, radix: 16) else { return nil }
        let r = Double((value >> 16) & 0xFF) / 255.0
        let g = Double((value >> 8) & 0xFF) / 255.0
        let b = Double(value & 0xFF) / 255.0
        return Color(red: r, green: g, blue: b)
    }
}
