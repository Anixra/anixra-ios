import SwiftUI

/// Renders a server-driven `GET config/bulletins` card on Home (for example
/// «Твои итоги 2026»), honoring server colors, gradients, backgrounds, strokes,
/// dismiss rules, and all 7 Android action types.
struct BulletinCardView: View {
    let bulletin: BulletinItem

    @Environment(AppEnvironment.self) private var environment
    @Environment(\.colorScheme) private var colorScheme
    @State private var dialogMessage: String?
    @State private var presentedWeb: InAppWebDestination?

    private var isDark: Bool { colorScheme == .dark }

    private var activeTheme: BulletinItem.Theme? {
        if isDark, let dark = bulletin.themeDark { return dark }
        return bulletin.theme
    }

    private var activeStroke: BulletinItem.Stroke? {
        if isDark, let dark = bulletin.strokeDark { return dark }
        return bulletin.stroke
    }

    private var activeSurface: String {
        if isDark, let dark = bulletin.surfaceDark { return dark }
        return bulletin.surface
    }

    private var accentColor: Color {
        let hex = isDark ? (bulletin.accentDark ?? bulletin.accentLight) : bulletin.accentLight
        return hex.flatMap(Color.init(anixraHex:)) ?? Color.accentColor
    }

    private var titleColor: Color {
        let hex = isDark ? (bulletin.titleColorDark ?? bulletin.titleColorLight) : bulletin.titleColorLight
        return hex.flatMap(Color.init(anixraHex:)) ?? .primary
    }

    private var textColor: Color {
        let hex = isDark ? (bulletin.textColorDark ?? bulletin.textColorLight) : bulletin.textColorLight
        return hex.flatMap(Color.init(anixraHex:)) ?? .secondary
    }

    var body: some View {
        let cardContent = VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                if let icon = bulletin.icon, let url = URL(string: icon.url) {
                    iconView(url: url, tint: icon.tint, badge: icon.badge)
                }

                VStack(alignment: .leading, spacing: 4) {
                    if let title = bulletin.title, !title.isEmpty {
                        Text(title)
                            .font(.headline)
                            .foregroundStyle(titleColor)
                            .multilineTextAlignment(.leading)
                    }
                    if let text = bulletin.text, !text.isEmpty {
                        Text(AnixartHTMLFormatter.attributedString(from: text))
                            .font(.subheadline)
                            .foregroundStyle(textColor)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                if bulletin.isDismissible {
                    Button {
                        AnixraHaptics.light()
                        withAnimation(.snappy) {
                            environment.bulletins.dismiss(bulletin)
                        }
                    } label: {
                        Image(systemName: "xmark")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(titleColor.opacity(0.7))
                            .padding(6)
                            .background(.black.opacity(0.18), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Скрыть объявление")
                }
            }

            if !bulletin.buttons.isEmpty {
                HStack(spacing: 10) {
                    ForEach(bulletin.buttons) { button in
                        bulletinButton(button)
                    }
                    Spacer(minLength: 0)
                }
            }
        }
        .padding(14)
        .background { cardBackground }
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay { cardStroke }

        Group {
            if let cardAction = bulletin.action, bulletin.buttons.isEmpty {
                Button {
                    perform(cardAction)
                } label: {
                    cardContent
                }
                .buttonStyle(.plain)
            } else {
                cardContent
            }
        }
        .padding(.horizontal, 16)
        .alert("Информация", isPresented: Binding(
            get: { dialogMessage != nil },
            set: { if !$0 { dialogMessage = nil } }
        )) {
            Button("Закрыть", role: .cancel) { dialogMessage = nil }
        } message: {
            if let dialogMessage {
                Text(dialogMessage)
            }
        }
        .fullScreenCover(item: $presentedWeb) { destination in
            AnixraInAppWebSheet(
                url: destination.url,
                title: bulletin.title ?? "Anixart"
            ) { intercepted in
                _ = environment.handleURL(intercepted)
            }
            .environment(environment)
        }
    }

    @ViewBuilder
    private func iconView(url: URL, tint: Bool, badge: Bool) -> some View {
        let base = PosterImage(url: url)
            .frame(width: badge ? 34 : 46, height: badge ? 34 : 46)
            .clipShape(RoundedRectangle(cornerRadius: badge ? 8 : 12, style: .continuous))

        if badge {
            base
                .padding(6)
                .background(accentColor.opacity(0.18), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        } else {
            base
        }
    }

    private func bulletinButton(_ button: BulletinItem.ButtonItem) -> some View {
        let customBG = (isDark ? (button.colorDark ?? button.colorLight) : button.colorLight)
            .flatMap(Color.init(anixraHex:))
        let customFG = (isDark ? (button.textColorDark ?? button.textColorLight) : button.textColorLight)
            .flatMap(Color.init(anixraHex:))

        let bgColor: Color
        let fgColor: Color
        switch button.style {
        case "tonal":
            bgColor = (customBG ?? accentColor).opacity(0.2)
            fgColor = customFG ?? accentColor
        case "text":
            bgColor = .clear
            fgColor = customFG ?? accentColor
        default:
            bgColor = customBG ?? accentColor
            fgColor = customFG ?? .white
        }

        return Button {
            perform(button.action)
        } label: {
            Text(button.text)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(fgColor)
                .padding(.horizontal, button.style == "text" ? 6 : 16)
                .padding(.vertical, 8)
                .background(bgColor, in: Capsule())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var cardBackground: some View {
        ZStack {
            if let theme = activeTheme, theme.themeEnabled {
                let startColor = theme.gradientStartColor.flatMap(Color.init(anixraHex:))
                let endColor = theme.gradientEndColor.flatMap(Color.init(anixraHex:))
                if let startColor, let endColor {
                    let (startPoint, endPoint) = Self.gradientPoints(angleRaw: theme.gradientAngle)
                    LinearGradient(colors: [startColor, endColor], startPoint: startPoint, endPoint: endPoint)
                } else if let startColor {
                    startColor
                } else {
                    fallbackSurface
                }

                if let bgURLString = theme.backgroundURL, let bgURL = URL(string: bgURLString) {
                    Color.clear
                        .overlay {
                            PosterImage(url: bgURL)
                                .opacity(min(1, max(0, theme.backgroundAlpha ?? 0.85)))
                        }
                        .clipped()
                }
            } else {
                fallbackSurface
            }
        }
    }

    @ViewBuilder
    private var fallbackSurface: some View {
        switch activeSurface {
        case "solid":
            Color(.secondarySystemGroupedBackground)
        case "outline":
            Color.clear
        default:
            accentColor.opacity(isDark ? 0.16 : 0.1)
        }
    }

    @ViewBuilder
    private var cardStroke: some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        if let stroke = activeStroke, stroke.width > 0 {
            let start = stroke.color.flatMap(Color.init(anixraHex:)) ?? accentColor
            let end = stroke.colorEnd.flatMap(Color.init(anixraHex:)) ?? start
            let (startPoint, endPoint) = Self.gradientPoints(angleRaw: stroke.angle)
            let style: StrokeStyle = {
                switch stroke.style {
                case "dashed":
                    StrokeStyle(lineWidth: stroke.width, dash: [stroke.dash, stroke.gap])
                case "dotted":
                    StrokeStyle(lineWidth: stroke.width, lineCap: .round, dash: [0.5, stroke.gap])
                default:
                    StrokeStyle(lineWidth: stroke.width)
                }
            }()
            shape.strokeBorder(
                LinearGradient(colors: [start, end], startPoint: startPoint, endPoint: endPoint),
                style: style
            )
        } else if activeSurface == "outline" {
            shape.strokeBorder(accentColor.opacity(0.45), lineWidth: 1)
        }
    }

    private func perform(_ action: BulletinItem.Action) {
        AnixraHaptics.light()
        switch action.type {
        case 1:
            dialogMessage = action.value
        case 2:
            environment.toast.show(action.value, style: .info)
        case 3:
            if let id = Int(action.value), id > 0 {
                environment.router.push(.release(id))
            }
        case 4:
            if let id = Int(action.value), id > 0 {
                environment.router.push(.collection(id))
            }
        case 5:
            if let url = URL(string: action.value) {
                switch AnixartLinkRouter.resolve(url) {
                case .external(let externalURL):
                    if AnixartLinkRouter.isAnixartHost(externalURL.host) {
                        presentedWeb = InAppWebDestination(url: externalURL)
                    } else {
                        environment.openExternalDirectly(externalURL)
                    }
                default:
                    _ = environment.handleURL(url)
                }
            }
        case 6:
            withAnimation(.snappy) {
                environment.bulletins.dismiss(bulletin)
            }
        case 7:
            environment.router.push(.settingsSubroute(.appIcon))
        default:
            break
        }
    }

    private static func gradientPoints(angleRaw: String?) -> (UnitPoint, UnitPoint) {
        let degrees = Double(angleRaw ?? "") ?? 135
        let normalized = ((degrees.truncatingRemainder(dividingBy: 360)) + 360).truncatingRemainder(dividingBy: 360)
        switch normalized {
        case 0..<45, 315..<360:
            return (.bottom, .top)
        case 45..<135:
            return (.leading, .trailing)
        case 135..<225:
            return (.top, .bottom)
        default:
            return (.trailing, .leading)
        }
    }
}

extension Color {
    /// Parses `#RGB`, `#RRGGBB`, or `#AARRGGBB` hex strings returned by Anixart API.
    init?(anixraHex: String) {
        var cleaned = anixraHex.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.hasPrefix("#") {
            cleaned.removeFirst()
        }
        guard cleaned.count == 6 || cleaned.count == 8,
              let value = UInt64(cleaned, radix: 16) else {
            return nil
        }
        if cleaned.count == 8 {
            let a = Double((value >> 24) & 0xFF) / 255.0
            let r = Double((value >> 16) & 0xFF) / 255.0
            let g = Double((value >> 8) & 0xFF) / 255.0
            let b = Double(value & 0xFF) / 255.0
            self.init(.sRGB, red: r, green: g, blue: b, opacity: a)
        } else {
            let r = Double((value >> 16) & 0xFF) / 255.0
            let g = Double((value >> 8) & 0xFF) / 255.0
            let b = Double(value & 0xFF) / 255.0
            self.init(.sRGB, red: r, green: g, blue: b, opacity: 1.0)
        }
    }
}
