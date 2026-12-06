import SwiftUI

/// All episodes of the release in one place: the sheet behind the split
/// "Смотреть" button (and external sources picker). Exposes every available
/// dubber (AniLiberty, AnimeVost, Dream Cast, Субтитры, etc.) and source
/// (Liberty, Kodik, Sibnet, VK, etc.) so the user can pick any combination
/// before playback starts.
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
    private var preferredDubberID: Int?
    private var preferredSourceID: Int?

    private(set) var phase: Phase = .loading
    private(set) var dubbers: [Dubber] = []
    private(set) var sources: [VideoSource] = []
    private(set) var episodes: [Episode] = []
    private(set) var dubber: Dubber?
    private(set) var source: VideoSource?
    private(set) var isLoading = false
    private(set) var isSwitching = false
    private var generation = 0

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
        generation += 1
        let gen = generation
        isLoading = true
        if phase != .loaded { phase = .loading }
        defer { if generation == gen { isLoading = false } }
        do {
            let loadedDubbers = try await resolver.dubbers(releaseId: releaseID)
            guard generation == gen else { return }
            self.dubbers = PlaybackSelectionPolicy.orderedDubbers(loadedDubbers, preferredID: nil)
            guard let pickedDubber = PlaybackSelectionPolicy.dubber(
                in: loadedDubbers,
                preferredID: preferredDubberID
            ) else {
                throw PlayerLoadError.noDubbers
            }
            try Task.checkCancellation()
            try await loadSourcesAndEpisodes(for: pickedDubber, generation: gen)
        } catch is CancellationError {
        } catch {
            guard generation == gen else { return }
            phase = .failed(error.localizedDescription)
        }
    }

    func selectDubber(_ picked: Dubber) async {
        guard picked.id != dubber?.id else { return }
        generation += 1
        let gen = generation
        preferredDubberID = picked.id
        isSwitching = true
        defer { if generation == gen { isSwitching = false } }
        do {
            try await loadSourcesAndEpisodes(for: picked, generation: gen)
        } catch is CancellationError {
        } catch {
            guard generation == gen else { return }
            phase = .failed(error.localizedDescription)
        }
    }

    func selectSource(_ picked: VideoSource) async {
        guard let currentDubber = dubber, picked.id != source?.id else { return }
        generation += 1
        let gen = generation
        preferredSourceID = picked.id
        isSwitching = true
        defer { if generation == gen { isSwitching = false } }
        do {
            let list = try await resolver.episodes(
                releaseId: releaseID,
                typeId: currentDubber.id,
                sourceId: picked.id
            )
            guard generation == gen else { return }
            self.source = picked
            self.episodes = list.sorted { $0.position < $1.position }
            self.phase = episodes.isEmpty ? .empty : .loaded
        } catch is CancellationError {
        } catch {
            guard generation == gen else { return }
            phase = .failed(error.localizedDescription)
        }
    }

    private func loadSourcesAndEpisodes(for pickedDubber: Dubber, generation gen: Int) async throws {
        let loadedSources = try await resolver.sources(releaseId: releaseID, typeId: pickedDubber.id)
        guard self.generation == gen else { return }
        self.dubber = pickedDubber
        self.sources = PlaybackSelectionPolicy.orderedSources(loadedSources, preferredID: nil)
        guard let pickedSource = PlaybackSelectionPolicy.source(
            in: loadedSources,
            preferredID: preferredSourceID
        ) else {
            throw PlayerLoadError.noSources
        }
        try Task.checkCancellation()
        let list = try await resolver.episodes(
            releaseId: releaseID,
            typeId: pickedDubber.id,
            sourceId: pickedSource.id
        )
        guard self.generation == gen else { return }
        self.source = pickedSource
        self.episodes = list.sorted { $0.position < $1.position }
        self.phase = episodes.isEmpty ? .empty : .loaded
    }
}

/// The episode list as rectangular cards with interactive dubber & source pickers
/// (e.g. AniLiberty / Liberty / Kodik / Sibnet) right at the top.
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
                .navigationTitle("Серии и озвучка")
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
                let hasWatched = environment.library.history.contains { $0.release.id == release.id }
                    || release.lastViewTimestamp > 0
                model = ReleaseEpisodesViewModel(
                    releaseID: release.id,
                    resolver: OfflineAwarePlaybackResolver(
                        base: PlaybackResolver(api: environment.api),
                        offline: environment.downloads
                    ),
                    preferredDubberID: preferences.resolvedPreferredDubberID(
                        for: release.id,
                        hasWatched: hasWatched
                    ),
                    preferredSourceID: preferences.resolvedPreferredSourceID(
                        for: release.id,
                        hasWatched: hasWatched
                    )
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
            ProgressView("Загружаем озвучки и серии…")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .failed(let message):
            ErrorRetryView(message: message) {
                Task { await model?.load() }
            }
        case .empty:
            VStack(spacing: 16) {
                if let model, !model.dubbers.isEmpty {
                    selectorsBar(model)
                        .padding(.horizontal, 16)
                        .padding(.top, 12)
                }
                ContentUnavailableView(
                    "Серий нет",
                    systemImage: "rectangle.stack",
                    description: Text("Выбранный источник пока не отдал ни одной серии. Попробуйте другую озвучку или плеер.")
                )
            }
        case .loaded:
            grid
        }
    }

    private var grid: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let model {
                    selectorsBar(model)
                }
                if let caption {
                    HStack(spacing: 8) {
                        Text(caption)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        if model?.isSwitching == true {
                            ProgressView()
                                .controlSize(.mini)
                        }
                    }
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

    @ViewBuilder
    private func selectorsBar(_ model: ReleaseEpisodesViewModel) -> some View {
        let groups = PlaybackSelectionPolicy.partitionedDubbers(model.dubbers)
        VStack(alignment: .leading, spacing: 10) {
            if !model.dubbers.isEmpty {
                Menu {
                    if !groups.voiceovers.isEmpty {
                        Section("Озвучки (\(groups.voiceovers.count))") {
                            ForEach(groups.voiceovers) { item in
                                dubberMenuRow(item, model: model)
                            }
                        }
                    }
                    if !groups.subtitles.isEmpty {
                        Section("Субтитры (\(groups.subtitles.count))") {
                            ForEach(groups.subtitles) { item in
                                dubberMenuRow(item, model: model)
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: model.dubber.map(PlaybackSelectionPolicy.isSubtitle) == true ? "captions.bubble" : "waveform")
                            .foregroundStyle(Color.accentColor)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(dubberPickerSubtitle(groups: groups, current: model.dubber))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            Text(model.dubber?.name ?? "Выбрать озвучку")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                        }
                        Spacer()
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .anixraCardSurface(cornerRadius: 12)
                }
                .buttonStyle(.plain)
            }

            if model.sources.count > 1 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(model.sources) { item in
                            let selected = item.id == model.source?.id
                            Button {
                                environment.playback.preferences.setPreferredSource(item.id, for: release.id)
                                Task { await model.selectSource(item) }
                            } label: {
                                HStack(spacing: 5) {
                                    Image(systemName: "play.tv")
                                        .font(.caption2)
                                    Text(
                                        item.episodesCount > 0
                                            ? "\(item.name) · \(item.episodesCount)"
                                            : item.name
                                    )
                                    .font(.caption.weight(.semibold))
                                }
                                .padding(.horizontal, 11)
                                .padding(.vertical, 7)
                                .foregroundStyle(selected ? .white : .primary)
                                .background(
                                    selected ? Color.accentColor : Color(uiColor: .secondarySystemFill),
                                    in: Capsule()
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func dubberMenuRow(_ item: Dubber, model: ReleaseEpisodesViewModel) -> some View {
        Button {
            environment.playback.preferences.setPreferredDubber(item.id, for: release.id)
            Task { await model.selectDubber(item) }
        } label: {
            let label = item.episodesCount > 0
                ? "\(item.name) (\(RussianPlural.episodes(item.episodesCount)))"
                : item.name
            if item.id == model.dubber?.id {
                Label(label, systemImage: "checkmark")
            } else {
                Text(label)
            }
        }
    }

    private func dubberPickerSubtitle(
        groups: (voiceovers: [Dubber], subtitles: [Dubber]),
        current: Dubber?
    ) -> String {
        if let current, PlaybackSelectionPolicy.isSubtitle(current) {
            return "Субтитры · всего \(groups.voiceovers.count + groups.subtitles.count)"
        }
        if !groups.subtitles.isEmpty {
            return "Озвучки (\(groups.voiceovers.count)) · Субтитры (\(groups.subtitles.count))"
        }
        return "Озвучка (\(groups.voiceovers.count))"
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
            if let dubberID = model?.dubber?.id {
                environment.playback.preferences.setPreferredDubber(dubberID, for: release.id)
            }
            if let sourceID = model?.source?.id {
                environment.playback.preferences.setPreferredSource(sourceID, for: release.id)
            }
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
                            .foregroundStyle(.white, Color.accentColor)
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
                        .tint(Color.accentColor)
                        .accessibilityHidden(true)
                }
            }
        }
        .buttonStyle(.plain)
        .contextMenu { downloadAction(episode) }
        .accessibilityLabel(accessibilityLabel(for: episode, watched: watched, fraction: fraction))
    }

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
        HomeView.formattedEpisodeLabel(position: episode.position, name: episode.name)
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

    private func thumbnailURL(for episode: Episode) -> URL? {
        let stills = release.screenshotImages.compactMap { URL(string: $0) }
        guard !stills.isEmpty else { return release.imageURL }
        let index = max(episode.position - 1, 0) % stills.count
        return stills[index]
    }
}
