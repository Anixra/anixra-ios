import NukeUI
import SwiftUI

struct PosterImage: View {
    let url: URL?
    var body: some View {
        LazyImage(url: url) { state in
            if let image = state.image {
                image
                    .resizable()
                    .scaledToFill()
            } else {
                ZStack {
                    Color.indigo.opacity(0.16)
                    if state.isLoading {
                        ProgressView()
                    } else {
                        Image(systemName: "photo")
                            .font(.title)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .background(.quaternary)
        .clipped()
    }
}

struct ReleaseCard: View {
    let release: AnimeRelease

    var body: some View {
        NavigationLink(value: release.id) {
            ZStack(alignment: .bottomLeading) {
                PosterImage(url: release.imageURL)
                LinearGradient(
                    colors: [.clear, .black.opacity(0.12), .black.opacity(0.88)],
                    startPoint: .top,
                    endPoint: .bottom
                )
                VStack(alignment: .leading, spacing: 5) {
                    if release.grade > 0 {
                        Label(release.grade.formatted(.number.precision(.fractionLength(1))), systemImage: "star.fill")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.yellow)
                    }
                    Text(release.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    Text([release.year, release.category?.name].compactMap { $0 }.joined(separator: " • "))
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.76))
                        .lineLimit(1)
                }
                .padding(11)
            }
            .aspectRatio(2 / 3, contentMode: .fit)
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
    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 155), spacing: 14)], spacing: 16) {
            ForEach(releases) { release in
                ReleaseCard(release: release)
            }
        }
        .padding(.horizontal)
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

extension View {
    func glassChip() -> some View {
        padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(.ultraThinMaterial, in: Capsule())
    }
}
