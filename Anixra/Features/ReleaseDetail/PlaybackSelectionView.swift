import SwiftUI
import UIKit

enum PlaybackStage: Int, Equatable, Sendable {
    case dubbers
    case sources
    case episodes
}

enum PlaybackPhase: Equatable, Sendable {
    case idle
    case loading
    case loaded
    case empty
    case failed(String)
}

@Observable
@MainActor
final class PlaybackSelectionViewModel: Identifiable {
    private static let requestTimeout: Double = 30

    // A stored `let` of a Sendable type is implicitly nonisolated, so it can
    // satisfy `Identifiable.id` without a MainActor-isolation witness error.
    let id: Int
    let release: AnimeRelease

    private(set) var stage: PlaybackStage = .dubbers
    private(set) var dubbers: [Dubber] = []
    private(set) var sources: [VideoSource] = []
    private(set) var episodes: [Episode] = []
    private(set) var dubbersPhase: PlaybackPhase = .idle
    private(set) var sourcesPhase: PlaybackPhase = .idle
    private(set) var episodesPhase: PlaybackPhase = .idle
    private(set) var selectedDubber: Dubber?
    private(set) var selectedSource: VideoSource?
    private(set) var isResolving = false
    private(set) var lastEpisode: Episode?

    var resolutionError: String?
    var externalURL: URL?
    var unsupportedProvider: String?

    private let api: any PlaybackAPI
    private let library: LocalLibraryStore
    private let resolver: any StreamResolving
    private var started = false

    init(
        release: AnimeRelease,
        api: any PlaybackAPI,
        library: LocalLibraryStore,
        resolver: any StreamResolving = VideoExtractorResolver()
    ) {
        self.id = release.id
        self.release = release
        self.api = api
        self.library = library
        self.resolver = resolver
    }

    var canGoBack: Bool {
        externalURL != nil || stage != .dubbers
    }

    var stepHeader: String {
        let number = stage.rawValue + 1
        let name = switch stage {
        case .dubbers: "ОЗВУЧКА"
        case .sources: "ИСТОЧНИК"
        case .episodes: "СЕРИЯ"
        }
        return "ШАГ \(number) ИЗ 3 · \(name)"
    }

    // MARK: - Startup

    /// Started from the view's `.task`, not from `init`: the sheet is already on
    /// screen when the first request begins, and SwiftUI owns the task lifetime.
    func start() async {
        guard !started else { return }
        started = true
        await loadDubbers()
    }

    // MARK: - Stages

    func loadDubbers() async {
        guard dubbersPhase != .loading else { return }
        dubbersPhase = .loading
        dubbers = []
        let releaseID = release.id
        let api = self.api
        do {
            let list = try await withTimeout(seconds: Self.requestTimeout) {
                try await api.episodeTypes(releaseId: releaseID)
            }
            dubbers = list
            dubbersPhase = list.isEmpty ? .empty : .loaded
            AnixraLog.playback.debug("stage=dubbers release=\(releaseID, privacy: .public) count=\(list.count, privacy: .public) phase=\(list.isEmpty ? "empty" : "loaded", privacy: .public)")
        } catch {
            dubbersPhase = Self.phase(for: error)
            AnixraLog.playback.error("stage=dubbers release=\(releaseID, privacy: .public) failed error=\(String(describing: type(of: error)), privacy: .public)")
        }
    }

    func select(_ dubber: Dubber) async {
        selectedDubber = dubber
        selectedSource = nil
        sources = []
        episodes = []
        sourcesPhase = .idle
        episodesPhase = .idle
        stage = .sources
        await loadSources()
    }

    func loadSources() async {
        guard let dubber = selectedDubber, sourcesPhase != .loading else { return }
        sourcesPhase = .loading
        sources = []
        let releaseID = release.id
        let api = self.api
        do {
            let list = try await withTimeout(seconds: Self.requestTimeout) {
                try await api.episodeSources(releaseId: releaseID, typeId: dubber.id)
            }
            sources = list
            sourcesPhase = list.isEmpty ? .empty : .loaded
            AnixraLog.playback.debug("stage=sources release=\(releaseID, privacy: .public) type=\(dubber.id, privacy: .public) count=\(list.count, privacy: .public) phase=\(list.isEmpty ? "empty" : "loaded", privacy: .public)")
        } catch {
            sourcesPhase = Self.phase(for: error)
            AnixraLog.playback.error("stage=sources release=\(releaseID, privacy: .public) type=\(dubber.id, privacy: .public) failed error=\(String(describing: type(of: error)), privacy: .public)")
        }
    }

    func select(_ source: VideoSource) async {
        guard let dubber = selectedDubber else { return }
        selectedSource = source
        episodes = []
        episodesPhase = .idle
        stage = .episodes
        await loadEpisodes()
    }

    func loadEpisodes() async {
        guard let dubber = selectedDubber, let source = selectedSource,
              episodesPhase != .loading else { return }
        episodesPhase = .loading
        episodes = []
        let releaseID = release.id
        let api = self.api
        do {
            let list = try await withTimeout(seconds: Self.requestTimeout) {
                try await api.episodes(releaseId: releaseID, typeId: dubber.id, sourceId: source.id)
            }
            episodes = list
            episodesPhase = list.isEmpty ? .empty : .loaded
            AnixraLog.playback.debug("stage=episodes release=\(releaseID, privacy: .public) type=\(dubber.id, privacy: .public) source=\(source.id, privacy: .public) count=\(list.count, privacy: .public) phase=\(list.isEmpty ? "empty" : "loaded", privacy: .public)")
        } catch {
            episodesPhase = Self.phase(for: error)
            AnixraLog.playback.error("stage=episodes release=\(releaseID, privacy: .public) source=\(source.id, privacy: .public) failed error=\(String(describing: type(of: error)), privacy: .public)")
        }
    }

    func back() {
        resolutionError = nil
        externalURL = nil
        unsupportedProvider = nil
        switch stage {
        case .dubbers:
            break
        case .sources:
            stage = .dubbers
        case .episodes:
            stage = .sources
        }
    }

    // MARK: - Resolve and play

    func play(_ episode: Episode, onPlay: @escaping @MainActor (PlaybackItem) -> Void) async {
        guard !isResolving else { return }
        guard let source = selectedSource else {
            resolutionError = "Сначала выберите источник"
            return
        }
        lastEpisode = episode
        isResolving = true
        resolutionError = nil
        externalURL = nil
        unsupportedProvider = nil
        defer { isResolving = false }

        let releaseID = release.id
        let api = self.api
        let resolver = self.resolver
        let startedAt = Date()
        do {
            // Always request a fresh signed target: the URL returned by the
            // episode list expires and must not be reused.
            let target = try await withTimeout(seconds: Self.requestTimeout) {
                try await api.episodeTarget(
                    releaseId: releaseID,
                    sourceId: source.id,
                    position: episode.position
                )
            }
            let raw = target.url.isEmpty ? episode.url : target.url
            guard let url = URL(string: raw),
                  let scheme = url.scheme?.lowercased(),
                  scheme == "http" || scheme == "https" else {
                throw ExtractorError.invalidLink
            }
            AnixraLog.playback.debug("stage=target release=\(releaseID, privacy: .public) source=\(source.id, privacy: .public) position=\(episode.position, privacy: .public) host=\(url.host ?? "-", privacy: .public)")

            let streams = try await withTimeout(seconds: Self.requestTimeout) {
                try await resolver.streams(for: url)
            }
            let direct = streams.filter { $0.kind != .web }
            guard !direct.isEmpty else {
                externalURL = url
                unsupportedProvider = VideoProvider.displayName(for: url) ?? "Этот источник"
                AnixraLog.playback.debug("stage=fallback-provider release=\(releaseID, privacy: .public) source=\(source.id, privacy: .public) host=\(url.host ?? "-", privacy: .public)")
                return
            }
            let resume = library.position(
                releaseId: release.id,
                sourceId: episode.sourceId,
                episode: episode.position
            )
            onPlay(PlaybackItem(
                release: release,
                episode: episode,
                streams: direct,
                resumePosition: resume
            ))
            AnixraLog.playback.debug("stage=resolved release=\(releaseID, privacy: .public) source=\(source.id, privacy: .public) position=\(episode.position, privacy: .public) streams=\(direct.count, privacy: .public) ms=\(Int(Date().timeIntervalSince(startedAt) * 1000), privacy: .public)")
        } catch {
            resolutionError = descriptiveMessage(for: error)
            AnixraLog.playback.error("stage=resolve release=\(releaseID, privacy: .public) source=\(source.id, privacy: .public) position=\(episode.position, privacy: .public) failed error=\(String(describing: type(of: error)), privacy: .public)")
        }
    }

    func retryResolution(onPlay: @escaping @MainActor (PlaybackItem) -> Void) async {
        guard let lastEpisode else { return }
        await play(lastEpisode, onPlay: onPlay)
    }

    func clearExternalURL() {
        externalURL = nil
        unsupportedProvider = nil
    }

    private static func phase(for error: Error) -> PlaybackPhase {
        if error is CancellationError { return .idle }
        return .failed(descriptiveMessage(for: error))
    }
}

struct PlaybackSelectionView: View {
    let model: PlaybackSelectionViewModel
    let onPlay: @MainActor (PlaybackItem) -> Void
    @Environment(\.openURL) private var openURL
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                if let url = model.externalURL {
                    fallback(url)
                } else {
                    content
                }
            }
            .navigationTitle(model.release.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if model.canGoBack {
                        Button {
                            if model.externalURL != nil {
                                model.clearExternalURL()
                            } else {
                                model.back()
                            }
                        } label: {
                            Label("Назад", systemImage: "chevron.left")
                        }
                    } else {
                        Button("Закрыть") { dismiss() }
                    }
                }
            }
        }
        .task { await model.start() }
    }

    private var content: some View {
        List {
            Section {
                switch model.stage {
                case .dubbers:
                    dubbersContent
                case .sources:
                    sourcesContent
                case .episodes:
                    episodesContent
                }
            } header: {
                Text(model.stepHeader)
            }
        }
        .scrollContentBackground(.hidden)
        .background(Color(uiColor: .systemBackground))
        .safeAreaInset(edge: .bottom) {
            bottomBar
        }
    }

    @ViewBuilder
    private var dubbersContent: some View {
        switch model.dubbersPhase {
        case .idle, .loading:
            loadingRow("Загрузка озвучек…")
        case .failed(let message):
            failureRow(message) { Task { await model.loadDubbers() } }
        case .empty:
            emptyRow(
                title: "Озвучки не найдены",
                message: "Для этого релиза пока нет доступных озвучек",
                retry: { Task { await model.loadDubbers() } }
            )
        case .loaded:
            ForEach(model.dubbers) { dubber in
                rowButton {
                    Task { await model.select(dubber) }
                } label: {
                    HStack {
                        PosterImage(url: dubber.icon.flatMap { URL(string: $0) })
                            .frame(width: 42, height: 42)
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                        VStack(alignment: .leading) {
                            Text(dubber.name).font(.body.weight(.medium))
                            Text(dubber.episodesCount > 0
                                 ? "\(dubber.episodesCount) серий"
                                 : "\(dubber.viewCount) просмотров")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var sourcesContent: some View {
        switch model.sourcesPhase {
        case .idle, .loading:
            loadingRow("Загрузка источников…")
        case .failed(let message):
            failureRow(message) { Task { await model.loadSources() } }
        case .empty:
            emptyRow(
                title: "Источников нет",
                message: "У этой озвучки нет доступных видеоисточников",
                retry: { model.back() },
                retryTitle: "Выбрать другую озвучку"
            )
        case .loaded:
            ForEach(model.sources) { source in
                rowButton {
                    Task { await model.select(source) }
                } label: {
                    HStack {
                        VStack(alignment: .leading) {
                            Text(source.name).font(.body.weight(.medium))
                            Text("\(source.episodesCount) серий")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var episodesContent: some View {
        switch model.episodesPhase {
        case .idle, .loading:
            loadingRow("Загрузка серий…")
        case .failed(let message):
            failureRow(message) { Task { await model.loadEpisodes() } }
        case .empty:
            emptyRow(
                title: "Серий нет",
                message: "Источник пока не отдал ни одной серии",
                retry: { model.back() },
                retryTitle: "Выбрать другой источник"
            )
        case .loaded:
            ForEach(model.episodes) { episode in
                rowButton {
                    Task { await model.play(episode, onPlay: onPlay) }
                } label: {
                    HStack {
                        VStack(alignment: .leading) {
                            Text(episode.name.isEmpty ? "Серия \(episode.position)" : episode.name)
                            if let position = episode.playbackPosition, position > 0 {
                                Text("Просмотрено ранее")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        Image(systemName: episode.isWatched ? "checkmark.circle.fill" : "play.circle")
                            .foregroundStyle(.tint)
                    }
                }
                .disabled(model.isResolving)
            }
        }
    }

    private func loadingRow(_ title: String) -> some View {
        HStack(spacing: 10) {
            ProgressView()
            Text(title).foregroundStyle(.secondary)
        }
        .padding(.vertical, 6)
    }

    private func failureRow(_ message: String, retry: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(message)
                .font(.footnote)
                .foregroundStyle(.secondary)
            Button("Повторить", action: retry)
                .buttonStyle(.bordered)
                .controlSize(.small)
        }
        .padding(.vertical, 4)
    }

    private func emptyRow(
        title: String,
        message: String,
        retry: @escaping () -> Void,
        retryTitle: String = "Повторить"
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(title, systemImage: "tray")
                .font(.headline)
            Text(message)
                .font(.footnote)
                .foregroundStyle(.secondary)
            Button(retryTitle, action: retry)
                .buttonStyle(.bordered)
                .controlSize(.small)
        }
        .padding(.vertical, 4)
    }

    private var bottomBar: some View {
        VStack(alignment: .leading, spacing: 8) {
            if model.isResolving {
                HStack(spacing: 8) {
                    ProgressView()
                    Text("Получаем ссылку на видео…")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            if let message = model.resolutionError {
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(.red)
                if model.lastEpisode != nil {
                    Button("Повторить") {
                        Task { await model.retryResolution(onPlay: onPlay) }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }
            if let dubber = model.selectedDubber {
                Text("Озвучка: \(dubber.name)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if let source = model.selectedSource {
                Text("Источник: \(source.name)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.ultraThinMaterial)
    }

    private func fallback(_ url: URL) -> some View {
        ContentUnavailableView {
            Label("Встроенное воспроизведение недоступно", systemImage: "safari")
        } description: {
            Text("\(model.unsupportedProvider ?? "Этот источник") отдаёт только веб-плеер. Откройте его в браузере — AVPlayer не может показать HTML-страницу.")
        } actions: {
            Button("Открыть в браузере") { openURL(url) }
                .buttonStyle(.borderedProminent)
            Button("Выбрать другую серию") { model.clearExternalURL() }
        }
    }

    private func rowButton<Label: View>(action: @escaping () -> Void, @ViewBuilder label: () -> Label) -> some View {
        Button(action: action, label: label)
            .buttonStyle(.plain)
            .padding(.vertical, 4)
    }
}
