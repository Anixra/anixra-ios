import SwiftUI

/// Tasteful, non-interactive New Year / winter overlay (garland, snowfall,
/// frost corners, and subtle bottom drifts). Strictly `allowsHitTesting(false)`
/// and automatically pauses motion when Power Saving or Reduce Motion is active.
struct FestiveWinterOverlay: View {
    let snowfallEnabled: Bool
    let garlandEnabled: Bool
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
            if snowfallEnabled {
                FestiveSnowfallLayer(paused: isMotionPaused, colorScheme: colorScheme)
            }
            if garlandEnabled {
                FestiveGarlandLayer(paused: isMotionPaused)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

// MARK: - 1. Falling Snow (GPU Canvas + 30fps TimelineView)

private struct FestiveSnowfallLayer: View {
    let paused: Bool
    let colorScheme: ColorScheme

    private struct Flake {
        let xFraction: Double
        let speed: Double
        let radius: Double
        let driftAmp: Double
        let driftFreq: Double
        let phase: Double
        let opacity: Double
    }

    private static let flakes: [Flake] = (0..<36).map { index in
        // Deterministic pseudo-random distribution so snowflakes never cluster or reset on re-render.
        let s1 = Double((index * 73 + 19) % 97) / 97.0
        let s2 = Double((index * 41 + 7) % 89) / 89.0
        let s3 = Double((index * 29 + 13) % 67) / 67.0
        let s4 = Double((index * 53 + 31) % 79) / 79.0
        return Flake(
            xFraction: s1,
            speed: 18 + s2 * 26,
            radius: 1.4 + s3 * 2.4,
            driftAmp: 6 + s4 * 12,
            driftFreq: 0.45 + s2 * 0.55,
            phase: s4 * .pi * 2,
            opacity: 0.28 + s3 * 0.48
        )
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: paused)) { timeline in
            let elapsed = paused ? 0 : timeline.date.timeIntervalSinceReferenceDate
            Canvas(rendersAsynchronously: true) { context, size in
                guard size.width > 0, size.height > 0 else { return }
                let baseColor: Color = colorScheme == .dark
                    ? Color(red: 0.88, green: 0.94, blue: 1.0)
                    : Color(red: 0.62, green: 0.78, blue: 0.98)

                for flake in Self.flakes {
                    let travelHeight = size.height + 24
                    let rawY = (flake.phase * 40 + elapsed * flake.speed)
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
        .ignoresSafeArea()
    }
}

// MARK: - 2. Top Garland (Soft Glowing Bulbs draped below the header & top buttons)

private struct FestiveGarlandLayer: View {
    let paused: Bool

    private static let bulbColors: [Color] = [
        Color(red: 0.68, green: 0.47, blue: 0.98), // Никсея
        Color(red: 0.98, green: 0.72, blue: 0.25), // Солария
        Color(red: 0.24, green: 0.86, blue: 0.82), // Аврора
        Color(red: 0.97, green: 0.44, blue: 0.69), // Сакура
        Color(red: 0.45, green: 0.72, blue: 0.99), // Лунария
    ]

    var body: some View {
        GeometryReader { proxy in
            let topOffset = max(proxy.safeAreaInsets.top, 20) + 46
            TimelineView(.animation(minimumInterval: 1.0 / 20.0, paused: paused)) { timeline in
                let t = paused ? 0 : timeline.date.timeIntervalSinceReferenceDate
                Canvas(rendersAsynchronously: true) { context, size in
                    guard size.width > 0 else { return }
                    let count = 11
                    let step = size.width / CGFloat(count + 1)
                    let baseY = topOffset

                    var wire = Path()
                    wire.move(to: CGPoint(x: 0, y: baseY - 4))
                    for idx in 1...count {
                        let x = step * CGFloat(idx)
                        let sag: CGFloat = (idx % 2 == 0) ? 9.0 : 5.5
                        let prevX = step * CGFloat(idx - 1)
                        let prevY = idx == 1 ? baseY - 4 : baseY + (((idx - 1) % 2 == 0) ? 9.0 : 5.5)
                        wire.addQuadCurve(
                            to: CGPoint(x: x, y: baseY + sag),
                            control: CGPoint(x: (prevX + x) * 0.5, y: max(prevY, baseY + sag) + 4)
                        )
                    }
                    wire.addQuadCurve(
                        to: CGPoint(x: size.width, y: baseY - 4),
                        control: CGPoint(x: size.width - step * 0.5, y: baseY + 6)
                    )
                    context.stroke(
                        wire,
                        with: .color(Color.primary.opacity(0.24)),
                        lineWidth: 1.0
                    )

                    for idx in 1...count {
                        let x = step * CGFloat(idx)
                        let sag: CGFloat = (idx % 2 == 0) ? 9.0 : 5.5
                        let y = baseY + sag + 4.0
                        let color = Self.bulbColors[(idx - 1) % Self.bulbColors.count]
                        let wave = paused ? 0.85 : (0.55 + 0.45 * sin(t * 2.1 + Double(idx) * 0.85))

                        let haloRect = CGRect(x: x - 13, y: y - 13, width: 26, height: 26)
                        context.opacity = 0.30 * wave
                        context.fill(
                            Path(ellipseIn: haloRect),
                            with: .radialGradient(
                                Gradient(colors: [color, color.opacity(0)]),
                                center: CGPoint(x: x, y: y),
                                startRadius: 0.5,
                                endRadius: 13
                            )
                        )

                        let bulbRect = CGRect(x: x - 2.6, y: y - 3.2, width: 5.2, height: 6.4)
                        context.opacity = 0.68 + 0.32 * wave
                        context.fill(Path(ellipseIn: bulbRect), with: .color(color))
                    }
                }
            }
            .ignoresSafeArea()
        }
    }
}

// MARK: - 3. Frost Vignette & Subtle Snow Drifts

private struct FestiveFrostAndDriftsLayer: View {
    let colorScheme: ColorScheme

    private var frostTint: Color {
        colorScheme == .dark
            ? Color(red: 0.76, green: 0.88, blue: 1.0)
            : Color(red: 0.62, green: 0.80, blue: 0.99)
    }

    var body: some View {
        ZStack {
            // Soft frost glow in the top & bottom corners (never obscures center content).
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

            // Visible layered snowdrifts framing the bottom corners around the Liquid Glass dock.
            VStack {
                Spacer()
                Canvas(rendersAsynchronously: true) { context, size in
                    guard size.width > 0, size.height > 0 else { return }
                    let h = size.height
                    let w = size.width

                    // Back drift layer (soft blue-white shadow)
                    var backDrift = Path()
                    backDrift.move(to: CGPoint(x: 0, y: h))
                    backDrift.addLine(to: CGPoint(x: 0, y: h - 54))
                    backDrift.addCurve(
                        to: CGPoint(x: w * 0.52, y: h - 14),
                        control1: CGPoint(x: w * 0.16, y: h - 58),
                        control2: CGPoint(x: w * 0.34, y: h - 18)
                    )
                    backDrift.addCurve(
                        to: CGPoint(x: w, y: h - 48),
                        control1: CGPoint(x: w * 0.72, y: h - 12),
                        control2: CGPoint(x: w * 0.86, y: h - 52)
                    )
                    backDrift.addLine(to: CGPoint(x: w, y: h))
                    backDrift.closeSubpath()

                    // Front corner drifts (brighter snow caps)
                    var leftDrift = Path()
                    leftDrift.move(to: CGPoint(x: 0, y: h))
                    leftDrift.addLine(to: CGPoint(x: 0, y: h - 66))
                    leftDrift.addCurve(
                        to: CGPoint(x: w * 0.44, y: h),
                        control1: CGPoint(x: w * 0.14, y: h - 64),
                        control2: CGPoint(x: w * 0.28, y: h - 12)
                    )
                    leftDrift.closeSubpath()

                    var rightDrift = Path()
                    rightDrift.move(to: CGPoint(x: w, y: h))
                    rightDrift.addLine(to: CGPoint(x: w, y: h - 60))
                    rightDrift.addCurve(
                        to: CGPoint(x: w * 0.54, y: h),
                        control1: CGPoint(x: w * 0.86, y: h - 58),
                        control2: CGPoint(x: w * 0.70, y: h - 10)
                    )
                    rightDrift.closeSubpath()

                    let backColor: Color = colorScheme == .dark
                        ? Color(red: 0.68, green: 0.82, blue: 0.98)
                        : Color(red: 0.74, green: 0.86, blue: 0.99)
                    let frontColor: Color = colorScheme == .dark
                        ? Color(red: 0.88, green: 0.94, blue: 1.0)
                        : Color(red: 0.86, green: 0.93, blue: 1.0)

                    context.opacity = colorScheme == .dark ? 0.16 : 0.24
                    context.fill(backDrift, with: .color(backColor))

                    context.opacity = colorScheme == .dark ? 0.26 : 0.36
                    context.fill(leftDrift, with: .color(frontColor))
                    context.fill(rightDrift, with: .color(frontColor))
                }
                .frame(height: 92)
            }
        }
        .ignoresSafeArea()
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
                frostTint.opacity(colorScheme == .dark ? 0.18 : 0.22),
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
