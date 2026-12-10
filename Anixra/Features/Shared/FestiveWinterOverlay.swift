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

/// Organic snowball and drift clusters resting in the top corners of square cards
/// (e.g., Discover quick tiles). Varying `seed` randomizes pile sizes per tile.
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
                guard size.width > 0, size.height > 0 else { return }
                let w = size.width
                let swapMajorSide = (seed % 2 == 1)

                let leftScale: CGFloat = swapMajorSide ? 0.78 : 1.04
                let rightScale: CGFloat = swapMajorSide ? 1.04 : 0.78

                // Cluster puffs hugging the top corners with irregular snowball contours.
                let leftPuffs: [(x: CGFloat, y: CGFloat, rx: CGFloat, ry: CGFloat)] = [
                    (w * 0.04, w * 0.02, w * 0.16 * leftScale, w * 0.14 * leftScale),
                    (w * (0.14 + 0.04 * unit(1)), w * 0.01, w * (0.13 + 0.03 * unit(2)) * leftScale, w * 0.10 * leftScale),
                    (w * (0.28 + 0.05 * unit(3)), -w * 0.01, w * 0.11 * leftScale, w * 0.075 * leftScale),
                    (w * 0.02, w * (0.14 + 0.04 * unit(4)), w * (0.11 + 0.03 * unit(5)) * leftScale, w * 0.095 * leftScale),
                    (w * (0.09 + 0.04 * unit(6)), w * (0.10 + 0.03 * unit(7)), w * 0.075 * leftScale, w * 0.065 * leftScale),
                ]

                let rightPuffs: [(x: CGFloat, y: CGFloat, rx: CGFloat, ry: CGFloat)] = [
                    (w * 0.96, w * 0.02, w * 0.15 * rightScale, w * 0.13 * rightScale),
                    (w * (0.83 - 0.04 * unit(8)), w * 0.01, w * (0.12 + 0.03 * unit(9)) * rightScale, w * 0.09 * rightScale),
                    (w * (0.70 - 0.04 * unit(10)), -w * 0.01, w * 0.095 * rightScale, w * 0.065 * rightScale),
                    (w * 0.98, w * (0.13 + 0.03 * unit(11)), w * 0.10 * rightScale, w * 0.085 * rightScale),
                ]

                let snowballs: [(x: CGFloat, y: CGFloat, r: CGFloat)] = [
                    (w * (0.20 + 0.06 * unit(12)), w * (0.17 + 0.04 * unit(13)), max(2.2, w * (0.032 + 0.014 * unit(14)))),
                    (w * (0.37 + 0.07 * unit(15)), w * (0.06 + 0.03 * unit(16)), max(1.8, w * (0.024 + 0.012 * unit(17)))),
                    (w * (0.76 - 0.06 * unit(18)), w * (0.15 + 0.04 * unit(19)), max(2.0, w * (0.028 + 0.012 * unit(20)))),
                ]

                let snowColor: Color = colorScheme == .dark
                    ? Color(red: 0.90, green: 0.96, blue: 1.0)
                    : Color.white
                let highlightColor: Color = colorScheme == .dark
                    ? Color.white
                    : Color(red: 0.86, green: 0.94, blue: 1.0)

                context.opacity = colorScheme == .dark ? 0.34 : 0.78
                for puff in leftPuffs + rightPuffs {
                    let rect = CGRect(
                        x: puff.x - puff.rx,
                        y: puff.y - puff.ry,
                        width: puff.rx * 2,
                        height: puff.ry * 2
                    )
                    context.fill(Path(ellipseIn: rect), with: .color(snowColor))
                }

                context.opacity = colorScheme == .dark ? 0.42 : 0.84
                for ball in snowballs {
                    let rect = CGRect(
                        x: ball.x - ball.r,
                        y: ball.y - ball.r,
                        width: ball.r * 2,
                        height: ball.r * 2
                    )
                    context.fill(Path(ellipseIn: rect), with: .color(highlightColor))
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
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

            // Compact, clearly visible snowdrifts hugging the bottom corners.
            VStack {
                Spacer()
                Canvas(rendersAsynchronously: true) { context, size in
                    guard size.width > 0, size.height > 0 else { return }
                    let h = size.height
                    let w = size.width

                    var leftDrift = Path()
                    leftDrift.move(to: CGPoint(x: 0, y: h))
                    leftDrift.addLine(to: CGPoint(x: 0, y: h - 22))
                    leftDrift.addCurve(
                        to: CGPoint(x: w * 0.42, y: h),
                        control1: CGPoint(x: w * 0.14, y: h - 24),
                        control2: CGPoint(x: w * 0.26, y: h - 4)
                    )
                    leftDrift.closeSubpath()

                    var rightDrift = Path()
                    rightDrift.move(to: CGPoint(x: w, y: h))
                    rightDrift.addLine(to: CGPoint(x: w, y: h - 20))
                    rightDrift.addCurve(
                        to: CGPoint(x: w * 0.56, y: h),
                        control1: CGPoint(x: w * 0.86, y: h - 22),
                        control2: CGPoint(x: w * 0.72, y: h - 3)
                    )
                    rightDrift.closeSubpath()

                    let driftColor: Color = colorScheme == .dark
                        ? Color(red: 0.88, green: 0.94, blue: 1.0)
                        : Color(red: 0.82, green: 0.90, blue: 1.0)

                    context.opacity = colorScheme == .dark ? 0.36 : 0.48
                    context.fill(leftDrift, with: .color(driftColor))
                    context.fill(rightDrift, with: .color(driftColor))
                }
                .frame(height: 36)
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
