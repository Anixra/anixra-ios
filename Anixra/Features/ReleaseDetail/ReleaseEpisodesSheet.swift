import SwiftUI

/// All episodes of the release in one place: the sheet behind the split
/// "Смотреть" button. It mirrors the player's own auto-selection (dubber, then
/// source, then the episode list), so the number the sheet shows is the number
/// the player opens.
@Observable
@MainActor
final class ReleaseEpisodesViewModel {
    enum Phase: Equatable {
        case loading
        case loaded
        case empty
        case failed(String)
    }

    private let releaseID: Int
    private let resolver: any PlaybackResolving
    private let preferredDubberID: Int?
    private let preferredSourceID: Int?

    private(set) var phase: Phase = .loading
    private(set) var episodes: [Episode] = []
    private(set) var dubber: Dubber?
    private(set) var source: VideoSource?
    private(set) var isLoading = false

    init(
        releaseID: Int,
        resolver: any PlaybackResolving,
        preferredDubberID: Int?,
        preferredSourceID: Int?
    ) {
        self.releaseID = releaseID
        self.resolver = resolver
        self.preferredDubberID = preferredDubberID
        self.preferredSourceID = preferredSourceID
    }

    func load() async {
        guard !isLoading else { return }
        isLoading = true
        if phase != .loaded { phase = .loading }
        defer { isLoading = false }
        do {
            let dubbers = try await resolver.dubbers(releaseId: releaseID)
            guard let dubber = PlaybackSelectionPolicy.dubber(
                in: dubbers,
                preferredID: preferredDubberID
            ) else {
                throw PlayerLoadError.noDubbers
            }
            try Task.checkCancellation()
            let sources = try await resolver.sources(releaseId: releaseID, typeId: dubber.id)
            guard let source = PlaybackSelectionPolicy.source(
                in: sources,
                preferredID: preferredSourceID
            ) else {
                throw PlayerLoadError.noSources
            }
            try Task.checkCancellation()
            let list = try await resolver.episodes(
                releaseId: releaseID,
                typeId: dubber.id,
                sourceId: source.id
            )
            try Task.checkCancellation()
            self.dubber = dubber
            self.source = source
            episodes = list.sorted { $0.position < $1.position }
            phase = episodes.isEmpty ? .empty : .loaded
        } catch is CancellationError {
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }
}

/// The episode list as rectangular cards. The Anixart contract has no
/// per-episode still (`Episode` carries no image), so the cards use the
/// release's own screenshots, cycled by episode number, instead of inventing a
/// frame that the server never sent.
struct ReleaseEpisodesSheet: View {
    let release: AnimeRelease
    let onSelect: (Int) -> Void

    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss
    @State private var model: ReleaseEpisodesViewModel?

    private let columns = [GridItem(.adaptive(minimum: 150), spacing: 12)]

    var body: some View {
        NavigationStack {
            content
                .navigationTitle("Серии")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Закрыть") { dismiss() }
                    }
                }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .task {
            if model == nil {
                let preferences = environment.playback.preferences
                model = ReleaseEpisodesViewModel(
                    releaseID: release.id,
                    resolver: OfflineAwarePlaybackResolver(
                        base: PlaybackResolver(api: environment.api),
                        offline: environment.downloads
                    ),
                    preferredDubberID: preferences.preferredDubberID,
                    preferredSourceID: preferences.preferredSourceID
                )
            }
            await model?.load()
        }
        .alert("Не удалось скачать", isPresented: Binding(
            get: { environment.downloads.lastError != nil },
            set: { if !$0 { environment.downloads.clearError() } }
        )) {
            Button("Закрыть", role: .cancel) { environment.downloads.clearError() }
        } message: {
            Text(environment.downloads.lastError ?? "")
        }
    }

    @ViewBuilder
    private var content: some View {
        switch model?.phase ?? .loading {
        case .loading:
            ProgressView("Загружаем серии…")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .failed(let message):
            ErrorRetryView(message: message) {
                Task { await model?.load() }
            }
        case .empty:
            ContentUnavailableView(
                "Серий нет",
                systemImage: "rectangle.stack",
                description: Text("Источник пока не отдал ни одной серии")
            )
        case .loaded:
            grid
        }
    }

    private var grid: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let caption {
                    Text(caption)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                LazyVGrid(columns: columns, spacing: 14) {
                    ForEach(model?.episodes ?? []) { episode in
                        card(episode)
                    }
                }
            }
            .padding(16)
        }
    }

    private var caption: String? {
        guard let model else { return nil }
        let count = RussianPlural.episodes(model.episodes.count)
        let names = [model.dubber?.name, model.source?.name]
            .compactMap { $0 }
            .filter { !$0.isEmpty }
        guard !names.isEmpty else { return count }
        return (names + [count]).joined(separator: " · ")
    }

    private func card(_ episode: Episode) -> some View {
        let record = environment.library.history.first {
            $0.release.id == release.id && $0.episode.position == episode.position
        }
        let fraction = record?.progressFraction ?? 0
        let watched = record?.isCompleted ?? false

        return Button {
            onSelect(episode.position)
        } label: {
            VStack(alignment: .leading, spacing: 7) {
                ZStack(alignment: .bottomLeading) {
                    PosterImage(url: thumbnailURL(for: episode))
                        .frame(height: 92)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                    LinearGradient(
                        colors: [.clear, .black.opacity(0.55)],
                        startPoint: .center,
                        endPoint: .bottom
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                    Text(PlayerEpisodeTitle.compact(position: episode.position))
                        .font(.caption.weight(.bold).monospacedDigit())
                        .foregroundStyle(.white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(.black.opacity(0.45), in: Capsule())
                        .padding(8)
                }
                .overlay(alignment: .topTrailing) {
                    if watched {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(.white, Color.indigo)
                            .padding(7)
                            .accessibilityHidden(true)
                    }
                }
                .overlay(alignment: .topLeading) {
                    if let state = downloadState(for: episode) {
                        Image(systemName: state == .completed
                            ? "arrow.down.circle.fill"
                            : "arrow.down.circle.dotted")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(7)
                            .accessibilityHidden(true)
                    }
                }

                Text(episodeTitle(episode))
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                if fraction > 0 {
                    ProgressView(value: fraction)
                        .tint(.indigo)
                        .accessibilityHidden(true)
                }
            }
        }
        .buttonStyle(.plain)
        .contextMenu { downloadAction(episode) }
        .accessibilityLabel(accessibilityLabel(for: episode, watched: watched, fraction: fraction))
    }

    /// One episode's download action. The label follows the real state of the
    /// index, so "Скачать" never appears for an episode that is already on disk
    /// and "Удалить" never for one that is not.
    @ViewBuilder
    private func downloadAction(_ episode: Episode) -> some View {
        if let model, let dubber = model.dubber, let source = model.source {
            let key = OfflineEpisodeKey(
                releaseId: release.id,
                sourceId: source.id,
                position: episode.position
            )
            switch environment.downloads.record(for: key)?.state {
            case .completed?:
                Button {
                    environment.downloads.delete(key)
                } label: {
                    Label("Удалить загрузку", systemImage: "trash")
                }
            case .downloading?, .queued?:
                Button {
                    environment.downloads.cancel(key)
                } label: {
                    Label("Отменить загрузку", systemImage: "xmark")
                }
            case .failed?, nil:
                Button {
                    Task {
                        await environment.downloads.enqueue(
                            release: release,
                            dubber: dubber,
                            source: source,
                            episode: episode
                        )
                    }
                } label: {
                    Label(
                        environment.downloads.record(for: key)?.state == .failed
                            ? "Повторить загрузку"
                            : "Скачать серию",
                        systemImage: "arrow.down.circle"
                    )
                }
            }
        }
    }

    private func downloadState(for episode: Episode) -> OfflineDownloadState? {
        guard let model, let source = model.source else { return nil }
        let key = OfflineEpisodeKey(
            releaseId: release.id,
            sourceId: source.id,
            position: episode.position
        )
        switch environment.downloads.record(for: key)?.state {
        case .completed?:
            return .completed
        case .downloading?, .queued?:
            return .downloading
        default:
            return nil
        }
    }

    private func episodeTitle(_ episode: Episode) -> String {
        let trimmed = episode.name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Серия \(episode.position)" : trimmed
    }

    private func accessibilityLabel(for episode: Episode, watched: Bool, fraction: Double) -> String {
        var parts = [PlayerEpisodeTitle.subtitle(position: episode.position, name: episode.name)]
        if watched {
            parts.append("Просмотрено")
        } else if fraction > 0 {
            parts.append("Просмотрено \(Int(fraction * 100))%")
        }
        if downloadState(for: episode) == .completed {
            parts.append("Скачано")
        }
        return parts.joined(separator: ", ")
    }

    /// `screenshot_images` is the only real still the API sends for a release.
    /// Cycling them keeps neighbouring cards from repeating the same frame;
    /// the poster is the fallback when a release has no screenshots at all.
    private func thumbnailURL(for episode: Episode) -> URL? {
        let stills = release.screenshotImages.compactMap { URL(string: $0) }
        guard !stills.isEmpty else { return release.imageURL }
        let index = max(episode.position - 1, 0) % stills.count
        return stills[index]
    }
}
