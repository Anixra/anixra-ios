import Foundation
import Observation

/// Response from `GET config/bulletins` (Anixart 11 / 11.1).
/// Carries personalized server-driven Home banner cards such as «Твои итоги 2026».
struct BulletinResponse: Decodable, Sendable {
    var code: Int = 0
    var bulletins: [BulletinItem] = []
    var refreshSeconds: Int? = nil

    enum CodingKeys: String, CodingKey {
        case code
        case bulletins
        case refreshSeconds = "refresh_seconds"
    }

    init(code: Int = 0, bulletins: [BulletinItem] = [], refreshSeconds: Int? = nil) {
        self.code = code
        self.bulletins = bulletins
        self.refreshSeconds = refreshSeconds
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        code = c.decodeLossyInt(forKey: .code)
        bulletins = c.decodeLossyArray(BulletinItem.self, forKey: .bulletins)
            .filter { $0.id > 0 && ($0.title?.isEmpty == false || $0.text?.isEmpty == false) }
        refreshSeconds = try? c.decodeIfPresent(Int.self, forKey: .refreshSeconds)
    }
}

struct BulletinItem: Decodable, Sendable, Identifiable, Equatable {
    struct Icon: Decodable, Sendable, Equatable {
        let url: String
        let tint: Bool
        let badge: Bool

        enum CodingKeys: String, CodingKey {
            case url, tint, badge
        }

        init(url: String, tint: Bool = true, badge: Bool = true) {
            self.url = url
            self.tint = tint
            self.badge = badge
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            url = c.decodeLossyString(forKey: .url).trimmingCharacters(in: .whitespacesAndNewlines)
            tint = c.decodeDefault(Bool.self, forKey: .tint, default: true)
            let rawBadge = c.decodeDefault(Bool.self, forKey: .badge, default: true)
            badge = tint && rawBadge
        }
    }

    struct Action: Decodable, Sendable, Equatable {
        /// 1 = dialog, 2 = toast, 3 = release, 4 = collection, 5 = link/deep link, 6 = dismiss, 7 = app-icon
        let type: Int
        let value: String

        enum CodingKeys: String, CodingKey {
            case type, value
        }

        init(type: Int, value: String) {
            self.type = type
            self.value = value
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            type = c.decodeLossyInt(forKey: .type)
            value = c.decodeLossyString(forKey: .value).trimmingCharacters(in: .whitespacesAndNewlines)
        }

        var isValid: Bool { (1...7).contains(type) }
    }

    struct ButtonItem: Decodable, Sendable, Equatable, Identifiable {
        let text: String
        let style: String // "filled", "tonal", "text"
        let action: Action
        let colorLight: String?
        let colorDark: String?
        let textColorLight: String?
        let textColorDark: String?

        var id: String { "\(text)|\(action.type)|\(action.value)" }

        enum CodingKeys: String, CodingKey {
            case text, style, action
            case colorLight = "color_light"
            case colorDark = "color_dark"
            case textColorLight = "text_color_light"
            case textColorDark = "text_color_dark"
        }

        init(
            text: String,
            style: String = "filled",
            action: Action,
            colorLight: String? = nil,
            colorDark: String? = nil,
            textColorLight: String? = nil,
            textColorDark: String? = nil
        ) {
            self.text = text
            self.style = style
            self.action = action
            self.colorLight = colorLight
            self.colorDark = colorDark
            self.textColorLight = textColorLight
            self.textColorDark = textColorDark
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            text = c.decodeLossyString(forKey: .text).trimmingCharacters(in: .whitespacesAndNewlines)
            let rawStyle = c.decodeLossyString(forKey: .style).lowercased()
            if rawStyle == "tonal" || rawStyle == "text" {
                style = rawStyle
            } else {
                style = "filled"
            }
            action = try c.decode(Action.self, forKey: .action)
            colorLight = Self.cleanString(try? c.decodeIfPresent(String.self, forKey: .colorLight))
            colorDark = Self.cleanString(try? c.decodeIfPresent(String.self, forKey: .colorDark))
            textColorLight = Self.cleanString(try? c.decodeIfPresent(String.self, forKey: .textColorLight))
            textColorDark = Self.cleanString(try? c.decodeIfPresent(String.self, forKey: .textColorDark))
        }

        fileprivate static func cleanString(_ raw: String?) -> String? {
            guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
                return nil
            }
            return trimmed
        }
    }

    struct Stroke: Decodable, Sendable, Equatable {
        let width: Double
        let color: String?
        let colorEnd: String?
        let angle: String?
        let style: String // "solid", "dashed", "dotted"
        let dash: Double
        let gap: Double

        enum CodingKeys: String, CodingKey {
            case width, color, angle, style, dash, gap
            case colorEnd = "color_end"
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            let rawWidth = (try? c.decodeIfPresent(Double.self, forKey: .width)) ?? 0
            width = min(max(rawWidth, 0), 12)
            color = ButtonItem.cleanString(try? c.decodeIfPresent(String.self, forKey: .color))
            colorEnd = ButtonItem.cleanString(try? c.decodeIfPresent(String.self, forKey: .colorEnd))
            angle = ButtonItem.cleanString(try? c.decodeIfPresent(String.self, forKey: .angle))
            let rawStyle = c.decodeLossyString(forKey: .style).lowercased()
            style = (rawStyle == "dashed" || rawStyle == "dotted") ? rawStyle : "solid"
            let rawDash = (try? c.decodeIfPresent(Double.self, forKey: .dash)) ?? 8
            dash = min(max(rawDash, 0.5), 96)
            let rawGap = (try? c.decodeIfPresent(Double.self, forKey: .gap)) ?? 4
            gap = min(max(rawGap, 0.5), 96)
        }
    }

    struct Theme: Decodable, Sendable, Equatable {
        let themeEnabled: Bool
        let gradientStartColor: String?
        let gradientEndColor: String?
        let gradientAngle: String?
        let backgroundURL: String?
        let backgroundAlpha: Double?

        enum CodingKeys: String, CodingKey {
            case themeEnabled = "theme_enabled"
            case gradientStartColor = "theme_gradient_start_color"
            case gradientEndColor = "theme_gradient_end_color"
            case gradientAngle = "theme_gradient_angle"
            case backgroundURL = "theme_background_url"
            case backgroundAlpha = "theme_background_alpha"
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            themeEnabled = c.decodeDefault(Bool.self, forKey: .themeEnabled, default: true)
            gradientStartColor = ButtonItem.cleanString(try? c.decodeIfPresent(String.self, forKey: .gradientStartColor))
            gradientEndColor = ButtonItem.cleanString(try? c.decodeIfPresent(String.self, forKey: .gradientEndColor))
            gradientAngle = ButtonItem.cleanString(try? c.decodeIfPresent(String.self, forKey: .gradientAngle))
            backgroundURL = ButtonItem.cleanString(try? c.decodeIfPresent(String.self, forKey: .backgroundURL))
            backgroundAlpha = try? c.decodeIfPresent(Double.self, forKey: .backgroundAlpha)
        }
    }

    let id: Int
    let title: String?
    let text: String?
    let icon: Icon?
    let accentLight: String?
    let accentDark: String?
    let titleColorLight: String?
    let titleColorDark: String?
    let textColorLight: String?
    let textColorDark: String?
    let surface: String
    let surfaceDark: String?
    let theme: Theme?
    let themeDark: Theme?
    let stroke: Stroke?
    let strokeDark: Stroke?
    let action: Action?
    let buttons: [ButtonItem]
    let isDismissible: Bool
    let dismissHours: Int?
    let endsAt: Int?

    enum CodingKeys: String, CodingKey {
        case id, title, text, icon, surface, theme, stroke, action, buttons
        case accentLight = "accent_light"
        case accentDark = "accent_dark"
        case titleColorLight = "title_color_light"
        case titleColorDark = "title_color_dark"
        case textColorLight = "text_color_light"
        case textColorDark = "text_color_dark"
        case surfaceDark = "surface_dark"
        case themeDark = "theme_dark"
        case strokeDark = "stroke_dark"
        case isDismissible = "dismissible"
        case dismissHours = "dismiss_hours"
        case endsAt = "ends_at"
    }

    init(
        id: Int,
        title: String? = nil,
        text: String? = nil,
        icon: Icon? = nil,
        accentLight: String? = nil,
        accentDark: String? = nil,
        titleColorLight: String? = nil,
        titleColorDark: String? = nil,
        textColorLight: String? = nil,
        textColorDark: String? = nil,
        surface: String = "tonal",
        surfaceDark: String? = nil,
        theme: Theme? = nil,
        themeDark: Theme? = nil,
        stroke: Stroke? = nil,
        strokeDark: Stroke? = nil,
        action: Action? = nil,
        buttons: [ButtonItem] = [],
        isDismissible: Bool = true,
        dismissHours: Int? = nil,
        endsAt: Int? = nil
    ) {
        self.id = id
        self.title = title
        self.text = text
        self.icon = icon
        self.accentLight = accentLight
        self.accentDark = accentDark
        self.titleColorLight = titleColorLight
        self.titleColorDark = titleColorDark
        self.textColorLight = textColorLight
        self.textColorDark = textColorDark
        self.surface = surface
        self.surfaceDark = surfaceDark
        self.theme = theme
        self.themeDark = themeDark
        self.stroke = stroke
        self.strokeDark = strokeDark
        self.action = action
        self.buttons = Array(buttons.prefix(2))
        self.isDismissible = isDismissible
        self.dismissHours = dismissHours
        self.endsAt = endsAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.decodeLossyInt(forKey: .id)
        title = ButtonItem.cleanString(try? c.decodeIfPresent(String.self, forKey: .title))
        text = ButtonItem.cleanString(try? c.decodeIfPresent(String.self, forKey: .text))
        if let decodedIcon = try? c.decodeIfPresent(Icon.self, forKey: .icon), !decodedIcon.url.isEmpty {
            icon = decodedIcon
        } else {
            icon = nil
        }
        accentLight = ButtonItem.cleanString(try? c.decodeIfPresent(String.self, forKey: .accentLight))
        accentDark = ButtonItem.cleanString(try? c.decodeIfPresent(String.self, forKey: .accentDark))
        titleColorLight = ButtonItem.cleanString(try? c.decodeIfPresent(String.self, forKey: .titleColorLight))
        titleColorDark = ButtonItem.cleanString(try? c.decodeIfPresent(String.self, forKey: .titleColorDark))
        textColorLight = ButtonItem.cleanString(try? c.decodeIfPresent(String.self, forKey: .textColorLight))
        textColorDark = ButtonItem.cleanString(try? c.decodeIfPresent(String.self, forKey: .textColorDark))

        let rawSurface = c.decodeLossyString(forKey: .surface).lowercased()
        surface = (rawSurface == "solid" || rawSurface == "outline") ? rawSurface : "tonal"
        let rawSurfaceDark = ButtonItem.cleanString(try? c.decodeIfPresent(String.self, forKey: .surfaceDark))?.lowercased()
        if let rawSurfaceDark, rawSurfaceDark == "tonal" || rawSurfaceDark == "solid" || rawSurfaceDark == "outline" {
            surfaceDark = rawSurfaceDark
        } else {
            surfaceDark = nil
        }

        theme = try? c.decodeIfPresent(Theme.self, forKey: .theme)
        themeDark = try? c.decodeIfPresent(Theme.self, forKey: .themeDark)
        stroke = try? c.decodeIfPresent(Stroke.self, forKey: .stroke)
        strokeDark = try? c.decodeIfPresent(Stroke.self, forKey: .strokeDark)

        if let decodedAction = try? c.decodeIfPresent(Action.self, forKey: .action), decodedAction.isValid {
            action = decodedAction
        } else {
            action = nil
        }

        let decodedButtons = c.decodeLossyArray(ButtonItem.self, forKey: .buttons)
            .filter { !$0.text.isEmpty && $0.action.isValid }
        buttons = Array(decodedButtons.prefix(2))

        isDismissible = c.decodeDefault(Bool.self, forKey: .isDismissible, default: true)
        let rawHours = c.decodeLossyInt(forKey: .dismissHours)
        dismissHours = rawHours > 0 ? rawHours : nil
        let rawEndsAt = c.decodeLossyInt(forKey: .endsAt)
        endsAt = rawEndsAt > 0 ? rawEndsAt : nil
    }

    func isExpired(now: Date = Date()) -> Bool {
        guard let endsAt, endsAt > 0 else { return false }
        return now.timeIntervalSince1970 >= TimeInterval(endsAt)
    }
}

/// Fetches, caches, and tracks dismissal state for `GET config/bulletins`.
@Observable
@MainActor
final class BulletinStore {
    private(set) var items: [BulletinItem] = []
    private(set) var dismissedUntil: [Int: TimeInterval] = [:]

    private let api: AnixartAPIClient?
    private let defaults: UserDefaults
    private let dismissedKey = "bulletins.dismissed.v1"
    private var lastFetchAt: Date = .distantPast
    private var refreshInterval: TimeInterval = 60

    init(api: AnixartAPIClient? = nil, defaults: UserDefaults = .standard) {
        self.api = api
        self.defaults = defaults
        if let data = defaults.data(forKey: dismissedKey),
           let decoded = try? JSONDecoder().decode([Int: TimeInterval].self, from: data) {
            dismissedUntil = decoded
        }
    }

    func activeBulletin(now: Date = Date()) -> BulletinItem? {
        let nowTS = now.timeIntervalSince1970
        return items.first { item in
            if item.isExpired(now: now) { return false }
            if let until = dismissedUntil[item.id], until > nowTS { return false }
            return true
        }
    }

    var activeBulletin: BulletinItem? {
        activeBulletin(now: Date())
    }

    func replaceItems(_ newItems: [BulletinItem]) {
        items = newItems
    }

    func refresh(force: Bool = false) async {
        guard let api else { return }
        if !force, Date().timeIntervalSince(lastFetchAt) < refreshInterval {
            return
        }
        do {
            let response = try await api.bulletins()
            lastFetchAt = Date()
            if let seconds = response.refreshSeconds, seconds > 0 {
                refreshInterval = TimeInterval(seconds)
            }
            items = response.bulletins
        } catch {
            // Bulletins are optional promotional/recap cards: keep existing state silently.
        }
    }

    func dismiss(_ bulletin: BulletinItem, now: Date = Date()) {
        let until: TimeInterval
        if let hours = bulletin.dismissHours, hours > 0 {
            until = now.timeIntervalSince1970 + TimeInterval(hours) * 3600
        } else {
            until = Date.distantFuture.timeIntervalSince1970
        }
        var updated = dismissedUntil.filter { $0.value > now.timeIntervalSince1970 }
        updated[bulletin.id] = until
        // Keep at most 50 entries, matching Android `Bulletins.dismiss`.
        if updated.count > 50 {
            let sorted = updated.sorted { $0.value > $1.value }.prefix(50)
            updated = Dictionary(uniqueKeysWithValues: sorted.map { ($0.key, $0.value) })
        }
        dismissedUntil = updated
        if let encoded = try? JSONEncoder().encode(updated) {
            defaults.set(encoded, forKey: dismissedKey)
        }
    }
}
