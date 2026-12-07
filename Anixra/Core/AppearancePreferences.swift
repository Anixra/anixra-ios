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

    var shortTitle: String {
        switch self {
        case .system: "Системная"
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
    case nixea
    case aurora
    case oceanis
    case lunaria
    case supernova
    case sakura
    case roseQuartz
    case solarAmber
    case eclipse

    var id: String { rawValue }

    var title: String {
        switch self {
        case .nixea: "Никсея"
        case .aurora: "Аврора"
        case .oceanis: "Океанис"
        case .lunaria: "Лунария"
        case .supernova: "Сверхновая"
        case .sakura: "Сакура"
        case .roseQuartz: "Розовый кварц"
        case .solarAmber: "Солнечный янтарь"
        case .eclipse: "Затмение"
        }
    }

    var color: Color {
        switch self {
        case .nixea: Color(red: 0.639, green: 0.443, blue: 0.961)
        case .aurora: Color(red: 0.173, green: 0.831, blue: 0.776)
        case .oceanis: Color(red: 0.180, green: 0.737, blue: 0.890)
        case .lunaria: Color(red: 0.424, green: 0.651, blue: 0.949)
        case .supernova: Color(red: 0.451, green: 0.298, blue: 0.937)
        case .sakura: Color(red: 0.957, green: 0.392, blue: 0.620)
        case .roseQuartz: Color(red: 0.925, green: 0.471, blue: 0.682)
        case .solarAmber: Color(red: 0.961, green: 0.620, blue: 0.157)
        case .eclipse: Color(red: 0.486, green: 0.502, blue: 0.616)
        }
    }

    /// Migrates legacy preset identifiers seamlessly to the Никсея palette.
    static func migrated(from raw: String?) -> AccentColorPreset {
        guard let raw else { return .nixea }
        if let exact = AccentColorPreset(rawValue: raw) { return exact }
        switch raw {
        case "indigo", "purple": return .nixea
        case "emerald": return .aurora
        case "blue": return .oceanis
        case "pink": return .sakura
        case "orange": return .solarAmber
        default: return .nixea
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
            let preset = AccentColorPreset.migrated(from: defaults.string(forKey: Key.accentPreset))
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
