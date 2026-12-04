import NukeUI
import SwiftUI

/// A remote image that always fills the space its parent gives it.
///
/// The loaded image is `scaledToFill` inside a frame that the parent proposes,
/// then clipped. Without that frame a `LazyImage` reports the bitmap's own
/// intrinsic size, which leaks into card layout and makes cells grow or
/// overflow depending on the poster's aspect ratio.
struct PosterImage: View {
    let url: URL?

    var body: some View {
        LazyImage(url: url) { state in
            if let image = state.image {
                image
                    .resizable()
                    .scaledToFill()
            } else {
                placeholder(isLoading: state.isLoading)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.quaternary)
        .clipped()
    }

    private func placeholder(isLoading: Bool) -> some View {
        ZStack {
            Color.indigo.opacity(0.16)
            if isLoading {
                ProgressView()
            } else {
                Image(systemName: "photo")
                    .font(.title)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct ReleaseCard: View {
    let release: AnimeRelease

    var body: some View {
        NavigationLink(value: AppRoute.release(release.id)) {
            // The cell supplies the width; the card derives its height from a
            // fixed 2:3 poster ratio. A transparent sizing view (not the image)
            // owns the geometry, so the bitmap's intrinsic size can never
            // change the row height or overlap neighbouring cards.
            Color.clear
                .aspectRatio(2.0 / 3.0, contentMode: .fit)
                .overlay {
                    PosterImage(url: release.imageURL)
                }
                .overlay {
                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: 0.32),
                            .init(color: .black.opacity(0.24), location: 0.62),
                            .init(color: .black.opacity(0.90), location: 1.00),
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .allowsHitTesting(false)
                }
                .overlay(alignment: .bottomLeading) {
                    VStack(alignment: .leading, spacing: 5) {
                        if release.grade > 0 {
                            Label(
                                release.grade.formatted(.number.precision(.fractionLength(1))),
                                systemImage: "star.fill"
                            )
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.yellow)
                        }
                        Text(release.title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text([release.year, release.category?.name].compactMap { $0 }.joined(separator: " • "))
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.76))
                            .lineLimit(1)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(11)
                }
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .stroke(.white.opacity(0.09))
                }
                .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(release.title)
    }
}

struct ReleaseGrid: View {
    let releases: [AnimeRelease]

    /// Adaptive columns that stay two-up on a phone and never exceed a
    /// comfortable poster width on wider screens.
    private let columns = [
        GridItem(.adaptive(minimum: 150, maximum: 220), spacing: 14, alignment: .top)
    ]

    var body: some View {
        LazyVGrid(columns: columns, alignment: .leading, spacing: 16) {
            ForEach(releases) { release in
                ReleaseCard(release: release)
                    .id(release.id)
            }
        }
        // Lets `scrollPosition(id:)` and ScrollViewReader restore a feed's
        // last visible release when the user switches between sub-feeds.
        .scrollTargetLayout()
        .padding(.horizontal, 16)
    }
}

struct ErrorRetryView: View {
    let message: String
    let retry: () -> Void

    var body: some View {
        ContentUnavailableView {
            Label("Не удалось загрузить", systemImage: "wifi.exclamationmark")
        } description: {
            Text(message)
        } actions: {
            Button("Повторить", action: retry)
                .buttonStyle(.borderedProminent)
        }
    }
}

struct SectionTitle: View {
    let title: String
    var body: some View {
        Text(title)
            .font(.title3.weight(.bold))
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal)
    }
}

/// The signed-in avatar, or the system person glyph for a guest. Used in the
/// navigation bar, where it is the only entry to the profile page.
///
/// This is just the image clipped to a circle. A material disc behind it plus
/// a hand-drawn stroke made a second circle inside the toolbar button's own
/// shape; iOS 26 already draws the button, so the avatar never adds a ring.
/// The decorative ring stays in the profile header, where it belongs.
struct ProfileAvatar: View {
    let url: URL?
    var size: CGFloat = 26

    var body: some View {
        Group {
            if let url {
                PosterImage(url: url)
                    .clipShape(Circle())
            } else {
                Image(systemName: "person.crop.circle")
                    .resizable()
                    .scaledToFit()
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// Semantic elevated surface for static scrolling cards (light & dark tuned,
/// avoiding `.ultraThinMaterial` wash-out on white backgrounds).
private struct AnixraCardSurfaceModifier: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    let cornerRadius: CGFloat

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: shape)
            .overlay {
                shape.stroke(Color.primary.opacity(colorScheme == .light ? 0.08 : 0.06), lineWidth: 0.75)
            }
            .shadow(
                color: .black.opacity(colorScheme == .light ? 0.05 : 0),
                radius: 6,
                y: 2
            )
    }
}

/// Interactive pill for horizontal section/quick-action bars. Uses crisp
/// semantic contrast in both Light and Dark mode without specular glare.
private struct AnixraFilterChipModifier: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    let isSelected: Bool

    func body(content: Content) -> some View {
        content
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(isSelected ? .white : .primary)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background {
                if isSelected {
                    Capsule().fill(Color.accentColor)
                } else {
                    Capsule()
                        .fill(Color(uiColor: colorScheme == .light ? .secondarySystemBackground : .tertiarySystemBackground))
                        .overlay {
                            Capsule().stroke(Color.primary.opacity(colorScheme == .light ? 0.12 : 0.10), lineWidth: 0.75)
                        }
                }
            }
    }
}

/// Single-pass proportional horizontal bar without `GeometryReader`.
struct AnixraSegmentedBar: View {
    struct Segment: Identifiable {
        let id: String
        let value: Int
        let color: Color
    }

    let segments: [Segment]
    let total: Int
    var trackColor: Color = .secondary.opacity(0.18)

    var body: some View {
        Canvas { context, size in
            let fullRect = CGRect(origin: .zero, size: size)
            let capsule = Path(roundedRect: fullRect, cornerRadius: size.height / 2)
            context.clip(to: capsule)
            context.fill(Path(fullRect), with: .color(trackColor))

            guard total > 0 else { return }
            var x: CGFloat = 0
            for segment in segments where segment.value > 0 {
                let width = size.width * CGFloat(segment.value) / CGFloat(total)
                let rect = CGRect(x: x, y: 0, width: width, height: size.height)
                context.fill(Path(rect), with: .color(segment.color))
                x += width
            }
        }
        .frame(height: 8)
    }
}

extension View {
    func anixraCardSurface(cornerRadius: CGFloat = 16) -> some View {
        modifier(AnixraCardSurfaceModifier(cornerRadius: cornerRadius))
    }

    func anixraTagChip() -> some View {
        padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(Color(uiColor: .tertiarySystemFill), in: Capsule())
            .overlay {
                Capsule().stroke(Color.primary.opacity(0.06), lineWidth: 0.5)
            }
    }

    func anixraFilterChip(isSelected: Bool = false) -> some View {
        modifier(AnixraFilterChipModifier(isSelected: isSelected))
    }

    /// Legacy name retained for untouched callers; routes to the semantic tag chip.
    func glassChip() -> some View {
        anixraTagChip()
    }
}

/// Shared full-screen gallery with swipe pagination and double-tap/pinch zoom.
struct MediaLightboxView: View {
    let images: [String]
    @State private var selection: Int
    @Environment(\.dismiss) private var dismiss

    init(images: [String], initialIndex: Int) {
        self.images = images
        let bounded = images.isEmpty ? 0 : min(max(0, initialIndex), images.count - 1)
        _selection = State(initialValue: bounded)
    }

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.black.ignoresSafeArea()
            TabView(selection: $selection) {
                ForEach(Array(images.enumerated()), id: \.offset) { index, rawURL in
                    ZoomableImageSlide(url: URL(string: rawURL))
                        .tag(index)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .automatic))

            HStack {
                if images.count > 1 {
                    Text("\(selection + 1) / \(images.count)")
                        .font(.caption.monospacedDigit().weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(.black.opacity(0.55), in: Capsule())
                }
                Spacer()
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.title)
                        .foregroundStyle(.white, .black.opacity(0.6))
                }
                .accessibilityLabel("Закрыть галерею")
            }
            .padding()
        }
    }
}

private struct ZoomableImageSlide: View {
    let url: URL?
    @State private var scale: CGFloat = 1
    @State private var steadyScale: CGFloat = 1

    var body: some View {
        PosterImage(url: url)
            .scaledToFit()
            .scaleEffect(scale)
            .gesture(
                MagnifyGesture()
                    .onChanged { value in
                        scale = min(max(1, steadyScale * value.magnification), 4)
                    }
                    .onEnded { _ in
                        withAnimation(.snappy(duration: 0.2)) {
                            if scale < 1.05 { scale = 1 }
                            steadyScale = scale
                        }
                    }
            )
            .onTapGesture(count: 2) {
                withAnimation(.snappy(duration: 0.25)) {
                    scale = scale > 1.1 ? 1 : 2.2
                    steadyScale = scale
                }
            }
            .padding()
    }
}
