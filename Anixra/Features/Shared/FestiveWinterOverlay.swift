import SwiftUI

/// Tasteful, non-interactive New Year / winter global overlay (snowfall,
/// subtle corner frost, and compact bottom snowdrifts). Strictly
/// `allowsHitTesting(false)` and automatically pauses motion when Power Saving
/// or Reduce Motion is active.
struct FestiveWinterOverlay: View {
    let snowfallEnabled: Bool
    let frostEnabled: Bool
    let pauseMotion: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    private var isMotionPaused: Bool {
        pauseMotion || reduceMotion
    }

    var body: some View {
        ZStack {
            if frostEnabled {
                FestiveFrostAndDriftsLayer(colorScheme: colorScheme)
            }
            if snowfallEnabled, !isMotionPaused {
                FestiveSnowfallLayer(colorScheme: colorScheme)
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Compact glowing garland designed to hang directly beneath a pill bar or
/// segmented switcher (e.g., Home section bar or Bookmarks switcher).
struct FestiveAttachedGarland: View {
    var bulbCount: Int = 9

    @Environment(AppEnvironment.self) private var environment
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let bulbColors: [Color] = [
        Color(red: 0.68, green: 0.47, blue: 0.98), // Никсея
        Color(red: 0.98, green: 0.72, blue: 0.25), // Солария
        Color(red: 0.24, green: 0.86, blue: 0.82), // Аврора
        Color(red: 0.97, green: 0.44, blue: 0.69), // Сакура
        Color(red: 0.45, green: 0.72, blue: 0.99), // Лунария
    ]

    var body: some View {
        if environment.settings.isFestiveDecorActive, environment.settings.festiveGarlandEnabled {
            let paused = environment.settings.isPowerSavingActive || reduceMotion
            TimelineView(.animation(minimumInterval: 1.0 / 20.0, paused: paused)) { timeline in
                let t = paused ? 0 : timeline.date.timeIntervalSinceReferenceDate
                Canvas { context, size in
                    guard size.width > 24 else { return }
                    let inset: CGFloat = 14
                    let usableWidth = size.width - inset * 2
                    let step = usableWidth / CGFloat(max(bulbCount - 1, 1))
                    let baseY: CGFloat = 2

                    var wire = Path()
                    wire.move(to: CGPoint(x: inset - 4, y: baseY))
                    for idx in 0..<bulbCount {
                        let x = inset + step * CGFloat(idx)
                        let sag: CGFloat = (idx % 2 == 1) ? 5.5 : 3.2
                        let prevX = idx == 0 ? inset - 4 : inset + step * CGFloat(idx - 1)
                        wire.addQuadCurve(
                            to: CGPoint(x: x, y: baseY + sag),
                            control: CGPoint(x: (prevX + x) * 0.5, y: baseY + sag + 2.5)
                        )
                    }
                    wire.addQuadCurve(
                        to: CGPoint(x: size.width - inset + 4, y: baseY),
                        control: CGPoint(x: size.width - inset, y: baseY + 4)
                    )
                    context.stroke(
                        wire,
                        with: .color(Color.primary.opacity(0.24)),
                        lineWidth: 0.9
                    )

                    for idx in 0..<bulbCount {
                        let x = inset + step * CGFloat(idx)
                        let sag: CGFloat = (idx % 2 == 1) ? 5.5 : 3.2
                        let y = baseY + sag + 3.2
                        let color = Self.bulbColors[idx % Self.bulbColors.count]
                        let wave: Double
                        if paused {
                            wave = 0.85
                        } else {
                            let groupPhase = Double(idx % 3) * (.pi * 2.0 / 3.0)
                            let pulse = pow(0.5 + 0.5 * sin(t * 3.4 + groupPhase), 1.8)
                            let shimmer = 0.14 * sin(t * 7.2 + Double(idx) * 1.9)
                            wave = min(1.0, max(0.18, 0.22 + 0.78 * pulse + shimmer))
                        }

                        let haloRadius = 7.5 + 4.5 * wave
                        let haloRect = CGRect(
                            x: x - haloRadius,
                            y: y - haloRadius,
                            width: haloRadius * 2,
                            height: haloRadius * 2
                        )
                        context.opacity = (paused ? 0.30 : 0.44) * wave
                        context.fill(
                            Path(ellipseIn: haloRect),
                            with: .radialGradient(
                                Gradient(colors: [color, color.opacity(0)]),
                                center: CGPoint(x: x, y: y),
                                startRadius: 0.5,
                                endRadius: haloRadius
                            )
                        )

                        let bulbRect = CGRect(x: x - 2.1, y: y - 2.6, width: 4.2, height: 5.2)
                        context.opacity = 0.35 + 0.65 * wave
                        context.fill(Path(ellipseIn: bulbRect), with: .color(color))

                        if wave > 0.55 {
                            let coreRect = CGRect(x: x - 0.9, y: y - 1.2, width: 1.8, height: 2.2)
                            context.opacity = 0.55 * wave
                            context.fill(Path(ellipseIn: coreRect), with: .color(.white))
                        }
                    }
                }
            }
            .frame(height: 18)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }
}

/// Realistic frosted corner mist, sculpted top snow ledge, and icy micro-crystals
/// for Discover quick-action tiles. Varying `seed` organically varies the snow contour.
struct FestiveCornerSnowCap: View {
    var seed: Int = 0

    @Environment(AppEnvironment.self) private var environment
    @Environment(\.colorScheme) private var colorScheme

    private func unit(_ salt: Int) -> CGFloat {
        let mixed = abs((seed &* 131) &+ (salt &* 73) &+ 19) % 101
        return CGFloat(mixed) / 100.0
    }

    var body: some View {
        if environment.settings.isFestiveDecorActive, environment.settings.festiveFrostEnabled {
            Canvas(rendersAsynchronously: true) { context, size in
                guard size.width > 8, size.height > 8 else { return }
                let w = size.width
                let h = size.height
                let dark = colorScheme == .dark
                let swapMajor = (seed % 2 == 1)

                let leftDepth = h * ((swapMajor ? 0.14 : 0.21) + 0.04 * unit(1))
                let rightDepth = h * ((swapMajor ? 0.20 : 0.13) + 0.04 * unit(2))
                let midDip = h * (0.045 + 0.025 * unit(3))
                let peakX = w * ((swapMajor ? 0.66 : 0.32) + (unit(4) - 0.5) * 0.10)
                let midSlope = h * (0.095 + 0.03 * unit(5))

                // 1. Subtle crystalline frost mist blooming from the top corners
                let frostTint = dark
                    ? Color(red: 0.72, green: 0.88, blue: 1.0)
                    : Color(red: 0.82, green: 0.93, blue: 1.0)
                context.fill(
                    Path(ellipseIn: CGRect(x: -w * 0.25, y: -h * 0.25, width: w * 0.62, height: h * 0.55)),
                    with: .radialGradient(
                        Gradient(colors: [frostTint.opacity(dark ? 0.18 : 0.34), .clear]),
                        center: .zero,
                        startRadius: 1,
                        endRadius: w * 0.36
                    )
                )
                context.fill(
                    Path(ellipseIn: CGRect(x: w * 0.63, y: -h * 0.25, width: w * 0.62, height: h * 0.55)),
                    with: .radialGradient(
                        Gradient(colors: [frostTint.opacity(dark ? 0.16 : 0.30), .clear]),
                        center: CGPoint(x: w, y: 0),
                        startRadius: 1,
                        endRadius: w * 0.34
                    )
                )

                // 2. Unified sculpted snow ledge contour along the top rim (zero overlap seams)
                let p0 = CGPoint(x: 0, y: leftDepth)
                let p1 = CGPoint(x: peakX, y: midDip)
                let p2 = CGPoint(x: w, y: rightDepth)

                let c1 = CGPoint(x: w * 0.18, y: leftDepth + h * 0.025)
                let c2 = CGPoint(x: peakX - w * 0.12, y: midSlope)
                let c3 = CGPoint(x: peakX + w * 0.14, y: midDip + h * 0.03)
                let c4 = CGPoint(x: w * 0.82, y: rightDepth + h * 0.025)

                var snowBody = Path()
                snowBody.move(to: .zero)
                snowBody.addLine(to: CGPoint(x: w, y: 0))
                snowBody.addLine(to: p2)
                snowBody.addCurve(to: p1, control1: c4, control2: c3)
                snowBody.addCurve(to: p0, control1: c2, control2: c1)
                snowBody.closeSubpath()

                var rimPath = Path()
                rimPath.move(to: p0)
                rimPath.addCurve(to: p1, control1: c1, control2: c2)
                rimPath.addCurve(to: p2, control1: c3, control2: c4)

                // Subtle contact shadow beneath the overhanging snow crest
                var shadowTransform = CGAffineTransform(translationX: 0, y: 1.5)
                if let shadowPath = snowBody.cgPath.copy(using: &shadowTransform) {
                    context.fill(
                        Path(shadowPath),
                        with: .color(Color.black.opacity(dark ? 0.28 : 0.09))
                    )
                }

                // Volumetric 3-stop icy snow gradient
                let maxDepth = max(leftDepth, rightDepth) + 4
                let snowGradient = Gradient(stops: [
                    .init(color: Color.white.opacity(dark ? 0.86 : 0.96), location: 0.0),
                    .init(color: Color(red: 0.84, green: 0.93, blue: 1.0).opacity(dark ? 0.66 : 0.86), location: 0.58),
                    .init(color: Color(red: 0.65, green: 0.81, blue: 0.98).opacity(dark ? 0.44 : 0.70), location: 1.0),
                ])
                context.fill(
                    snowBody,
                    with: .linearGradient(
                        snowGradient,
                        startPoint: .zero,
                        endPoint: CGPoint(x: 0, y: maxDepth)
                    )
                )

                // Soft specular crest line on the lower wavy snow edge
                context.stroke(
                    rimPath,
                    with: .color(Color.white.opacity(dark ? 0.50 : 0.88)),
                    lineWidth: 0.8
                )

                // 3. Powdery frost specks & 2 micro ice crystals in the frosted corners
                for i in 0..<24 {
                    let fx = w * unit(20 + i * 3)
                    let cornerBias = min(fx / w, 1.0 - fx / w)
                    let fy = h * (0.04 + (0.28 - 0.14 * cornerBias) * unit(21 + i * 3))
                    let radius = 0.5 + 0.85 * unit(22 + i * 3)
                    let rect = CGRect(x: fx - radius, y: fy - radius, width: radius * 2, height: radius * 2)
                    context.opacity = (dark ? 0.22 : 0.40) + 0.32 * unit(23 + i * 3)
                    context.fill(Path(ellipseIn: rect), with: .color(.white))
                }

                context.opacity = dark ? 0.42 : 0.62
                drawMicroCrystal(in: &context, center: CGPoint(x: w * 0.14, y: leftDepth + 5), radius: 2.4)
                drawMicroCrystal(in: &context, center: CGPoint(x: w * 0.86, y: rightDepth + 5), radius: 2.0)
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }

    private func drawMicroCrystal(in context: inout GraphicsContext, center: CGPoint, radius: CGFloat) {
        var star = Path()
        for step in 0..<3 {
            let angle = CGFloat(step) * (.pi / 3.0)
            let dx = cos(angle) * radius
            let dy = sin(angle) * radius
            star.move(to: CGPoint(x: center.x - dx, y: center.y - dy))
            star.addLine(to: CGPoint(x: center.x + dx, y: center.y + dy))
        }
        context.stroke(star, with: .color(.white), lineWidth: 0.7)
    }
}

// MARK: - 1. Falling Snow (GPU Canvas + 30fps TimelineView)

private struct FestiveSnowfallLayer: View {
    let colorScheme: ColorScheme

    private struct Flake {
        let xFraction: Double
        let yFraction: Double
        let speed: Double
        let radius: Double
        let driftAmp: Double
        let driftFreq: Double
        let phase: Double
        let opacity: Double
    }

    private static let flakes: [Flake] = (0..<36).map { index in
        let s1 = Double((index * 73 + 19) % 97) / 97.0
        let s2 = Double((index * 41 + 7) % 89) / 89.0
        let s3 = Double((index * 29 + 13) % 67) / 67.0
        let s4 = Double((index * 53 + 31) % 79) / 79.0
        return Flake(
            xFraction: s1,
            yFraction: s4,
            speed: 18 + s2 * 26,
            radius: 1.4 + s3 * 2.4,
            driftAmp: 6 + s4 * 12,
            driftFreq: 0.45 + s2 * 0.55,
            phase: s4 * .pi * 2,
            opacity: 0.28 + s3 * 0.48
        )
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { timeline in
            let elapsed = timeline.date.timeIntervalSinceReferenceDate
            Canvas { context, size in
                guard size.width > 0, size.height > 0 else { return }
                let baseColor: Color = colorScheme == .dark
                    ? Color(red: 0.88, green: 0.94, blue: 1.0)
                    : Color(red: 0.62, green: 0.78, blue: 0.98)

                for flake in Self.flakes {
                    let travelHeight = size.height + 24
                    let rawY = (flake.yFraction * travelHeight + elapsed * flake.speed)
                        .truncatingRemainder(dividingBy: travelHeight)
                    let y = rawY - 12
                    let sway = sin(elapsed * flake.driftFreq + flake.phase) * flake.driftAmp
                    let x = flake.xFraction * size.width + sway

                    let rect = CGRect(
                        x: x - flake.radius,
                        y: y - flake.radius,
                        width: flake.radius * 2,
                        height: flake.radius * 2
                    )
                    context.opacity = flake.opacity
                    context.fill(Path(ellipseIn: rect), with: .color(baseColor))
                }
            }
        }
    }
}

// MARK: - 2. Frost Vignette & Compact Snow Drifts

private struct FestiveFrostAndDriftsLayer: View {
    let colorScheme: ColorScheme

    private var frostTint: Color {
        colorScheme == .dark
            ? Color(red: 0.76, green: 0.88, blue: 1.0)
            : Color(red: 0.62, green: 0.80, blue: 0.99)
    }

    var body: some View {
        ZStack {
            VStack {
                HStack {
                    cornerFrostGlow(alignment: .topLeading)
                    Spacer()
                    cornerFrostGlow(alignment: .topTrailing)
                }
                Spacer()
                HStack {
                    cornerFrostGlow(alignment: .bottomLeading)
                    Spacer()
                    cornerFrostGlow(alignment: .bottomTrailing)
                }
            }

            // Multi-layered shaded winter snowbanks with soft mist & powdery frost sparkles.
            VStack {
                Spacer()
                Canvas(rendersAsynchronously: true) { context, size in
                    guard size.width > 16, size.height > 16 else { return }
                    let h = size.height
                    let w = size.width
                    let dark = colorScheme == .dark

                    // Soft atmospheric frost mist at bottom edge
                    let mistGradient = Gradient(colors: [
                        .clear,
                        frostTint.opacity(dark ? 0.14 : 0.22),
                    ])
                    context.fill(
                        Path(CGRect(origin: .zero, size: size)),
                        with: .linearGradient(
                            mistGradient,
                            startPoint: .zero,
                            endPoint: CGPoint(x: 0, y: h)
                        )
                    )

                    // 1. Distant shaded snowbank horizon across full width
                    var backBank = Path()
                    backBank.move(to: CGPoint(x: 0, y: h))
                    backBank.addLine(to: CGPoint(x: 0, y: h - 27))
                    backBank.addCurve(
                        to: CGPoint(x: w * 0.50, y: h - 7),
                        control1: CGPoint(x: w * 0.18, y: h - 30),
                        control2: CGPoint(x: w * 0.34, y: h - 9)
                    )
                    backBank.addCurve(
                        to: CGPoint(x: w, y: h - 24),
                        control1: CGPoint(x: w * 0.66, y: h - 5),
                        control2: CGPoint(x: w * 0.83, y: h - 27)
                    )
                    backBank.addLine(to: CGPoint(x: w, y: h))
                    backBank.closeSubpath()

                    let backGradient = Gradient(stops: [
                        .init(color: Color(red: 0.72, green: 0.86, blue: 1.0).opacity(dark ? 0.34 : 0.56), location: 0.0),
                        .init(color: Color(red: 0.54, green: 0.72, blue: 0.94).opacity(dark ? 0.14 : 0.30), location: 1.0),
                    ])
                    context.fill(
                        backBank,
                        with: .linearGradient(
                            backGradient,
                            startPoint: CGPoint(x: 0, y: h - 30),
                            endPoint: CGPoint(x: 0, y: h)
                        )
                    )

                    // 2. Foreground sculpted snowdrifts with soft specular ridge
                    let f0 = CGPoint(x: 0, y: h - 20)
                    let f1 = CGPoint(x: w * 0.44, y: h - 3)
                    let f2 = CGPoint(x: w * 0.58, y: h - 4)
                    let f3 = CGPoint(x: w, y: h - 22)

                    var frontDrift = Path()
                    frontDrift.move(to: CGPoint(x: 0, y: h))
                    frontDrift.addLine(to: f0)
                    frontDrift.addCurve(
                        to: f1,
                        control1: CGPoint(x: w * 0.14, y: h - 24),
                        control2: CGPoint(x: w * 0.28, y: h - 5)
                    )
                    frontDrift.addLine(to: f2)
                    frontDrift.addCurve(
                        to: f3,
                        control1: CGPoint(x: w * 0.73, y: h - 6),
                        control2: CGPoint(x: w * 0.87, y: h - 24)
                    )
                    frontDrift.addLine(to: CGPoint(x: w, y: h))
                    frontDrift.closeSubpath()

                    var frontCrest = Path()
                    frontCrest.move(to: f0)
                    frontCrest.addCurve(
                        to: f1,
                        control1: CGPoint(x: w * 0.14, y: h - 24),
                        control2: CGPoint(x: w * 0.28, y: h - 5)
                    )
                    frontCrest.move(to: f2)
                    frontCrest.addCurve(
                        to: f3,
                        control1: CGPoint(x: w * 0.73, y: h - 6),
                        control2: CGPoint(x: w * 0.87, y: h - 24)
                    )

                    let frontGradient = Gradient(stops: [
                        .init(color: Color.white.opacity(dark ? 0.56 : 0.86), location: 0.0),
                        .init(color: Color(red: 0.84, green: 0.92, blue: 1.0).opacity(dark ? 0.36 : 0.66), location: 0.55),
                        .init(color: Color(red: 0.68, green: 0.82, blue: 0.98).opacity(dark ? 0.18 : 0.42), location: 1.0),
                    ])
                    context.fill(
                        frontDrift,
                        with: .linearGradient(
                            frontGradient,
                            startPoint: CGPoint(x: 0, y: h - 24),
                            endPoint: CGPoint(x: 0, y: h)
                        )
                    )
                    context.stroke(
                        frontCrest,
                        with: .color(Color.white.opacity(dark ? 0.46 : 0.88)),
                        lineWidth: 0.9
                    )

                    // 3. Delicate powdery snow glints dusted along the drifts
                    for i in 0..<34 {
                        let s1 = CGFloat((i * 79 + 17) % 101) / 100.0
                        let s2 = CGFloat((i * 43 + 29) % 89) / 89.0
                        let s3 = CGFloat((i * 61 + 11) % 73) / 73.0
                        let x = s1 * w
                        let edgeBias = abs(s1 - 0.5) * 2.0
                        let y = h - 3 - s2 * (6 + 18 * edgeBias)
                        let r = 0.55 + 0.80 * s3
                        context.opacity = (dark ? 0.24 : 0.44) + 0.32 * s3
                        context.fill(
                            Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)),
                            with: .color(.white)
                        )
                    }
                }
                .frame(height: 54)
            }
        }
    }

    private func cornerFrostGlow(alignment: Alignment) -> some View {
        let unitPoint: UnitPoint = switch alignment {
        case .topLeading: .topLeading
        case .topTrailing: .topTrailing
        case .bottomLeading: .bottomLeading
        default: .bottomTrailing
        }
        return RadialGradient(
            colors: [
                frostTint.opacity(colorScheme == .dark ? 0.16 : 0.20),
                frostTint.opacity(0.05),
                .clear
            ],
            center: unitPoint,
            startRadius: 2,
            endRadius: 150
        )
        .frame(width: 160, height: 160)
    }
}
