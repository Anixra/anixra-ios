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
                        colors: [.clear, .black.opacity(0.10), .black.opacity(0.88)],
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
    var size: CGFloat = 32

    var body: some View {
        Group {
            if let url {
                PosterImage(url: url)
                    .clipShape(Circle())
            } else {
                Image(systemName: "person.crop.circle.fill")
                    .resizable()
                    .scaledToFit()
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

extension View {
    func glassChip() -> some View {
        padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(.ultraThinMaterial, in: Capsule())
    }
}
