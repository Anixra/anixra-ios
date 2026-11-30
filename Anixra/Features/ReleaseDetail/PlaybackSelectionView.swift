import SwiftUI
import UIKit

@Observable
@MainActor
final class PlaybackSelectionViewModel {
    enum Step { case dubbers, sources, episodes }

    let release: AnimeRelease
    private(set) var dubbers: [Dubber] = []
    private(set) var sources: [VideoSource] = []
    private(set) var episodes: [Episode] = []
    var selectedDubber: Dubber?
    var selectedSource: VideoSource?
    var step: Step = .dubbers
    private(set) var isLoading = false
    private(set) var isResolving = false
    var errorMessage: String?
    var externalURL: URL?
    var id: Int { release.id }

    private let api: AnixartAPIClient
    private let library: LocalLibraryStore

    init(release: AnimeRelease, api: AnixartAPIClient, library: LocalLibraryStore) {
        self.release = release
        self.api = api
        self.library = library
        Task { await loadDubbers() }
    }

    func loadDubbers() async {
        guard !isLoading else { return }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            dubbers = try await api.episodeTypes(releaseId: release.id)
            if dubbers.isEmpty { errorMessage = "Для этого релиза пока нет озвучек" }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func select(_ dubber: Dubber) async {
        guard !isLoading else { return }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            let sources = try await api.episodeSources(releaseId: release.id, typeId: dubber.id)
            guard !sources.isEmpty else { throw AnixartError.missingData("sources") }
            selectedDubber = dubber
            selectedSource = nil
            self.sources = sources
            step = .sources
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func select(_ source: VideoSource) async {
        guard let dubber = selectedDubber, !isLoading else { return }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            let episodes = try await api.episodes(releaseId: release.id, typeId: dubber.id, sourceId: source.id)
            guard !episodes.isEmpty else { throw AnixartError.missingData("episodes") }
            selectedSource = source
            self.episodes = episodes
            step = .episodes
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func back() {
        switch step {
        case .dubbers: break
        case .sources: step = .dubbers
        case .episodes: step = .sources
        }
    }

    func play(_ episode: Episode, onPlay: @escaping @MainActor (PlaybackItem) -> Void) async {
        guard !isResolving else { return }
        isResolving = true
        errorMessage = nil
        externalURL = nil
        defer { isResolving = false }
        do {
            guard let source = selectedSource else { throw AnixartError.missingData("source") }
            let target = try await api.episodeTarget(releaseId: release.id, sourceId: source.id, position: episode.position)
            let urlText = target.url.isEmpty ? episode.url : target.url
            guard let url = URL(string: urlText) else { throw ExtractorError.invalidLink }
            let streams = try await VideoExtractorResolver().streams(for: url)
            if let stream = streams.first, stream.kind != .web {
                let resume = library.position(releaseId: release.id, sourceId: episode.sourceId, episode: episode.position)
                onPlay(PlaybackItem(release: release, episode: episode, streams: streams, resumePosition: resume))
            } else {
                externalURL = url
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

struct PlaybackSelectionView: View {
    @Bindable var model: PlaybackSelectionViewModel
    let onPlay: @MainActor (PlaybackItem) -> Void
    @Environment(\.openURL) private var openURL

    var body: some View {
        NavigationStack {
            Group {
                if let externalURL = model.externalURL {
                    VStack(spacing: 16) {
                        ContentUnavailableView(
                            "Прямой поток недоступен",
                            systemImage: "safari",
                            description: Text("Источник не предоставляет поток для AVPlayer. Откройте оригинальный плеер в браузере.")
                        )
                        Button("Открыть в браузере") { openURL(externalURL) }
                            .buttonStyle(.borderedProminent)
                    }
                } else {
                    content
                }
            }
            .navigationTitle(model.release.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        if model.step == .dubbers {
                            model.externalURL = nil
                        } else {
                            model.back()
                        }
                    } label: {
                        Image(systemName: "chevron.left")
                    }
                    .disabled(model.step == .dubbers)
                }
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        List {
            Section {
                switch model.step {
                case .dubbers:
                    if model.dubbers.isEmpty && !model.isLoading {
                        ContentUnavailableView {
                            Label("Озвучки не найдены", systemImage: "mic.slash")
                        } description: {
                            Text(model.errorMessage ?? "Для этого релиза пока нет доступных озвучек")
                        } actions: {
                            Button("Повторить") { Task { await model.loadDubbers() } }
                        }
                    }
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
                                    Text(dubber.episodesCount > 0 ? "\(dubber.episodesCount) серий" : "\(dubber.viewCount) просмотров")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                            }
                        }
                    }
                case .sources:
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
                case .episodes:
                    ForEach(model.episodes) { episode in
                        rowButton {
                            Task { await model.play(episode, onPlay: onPlay) }
                        } label: {
                            HStack {
                                VStack(alignment: .leading) {
                                    Text(episode.name.isEmpty ? "Серия \(episode.position)" : episode.name)
                                    if let position = episode.playbackPosition, position > 0 {
                                        Text("Просмотрено ранее").font(.caption).foregroundStyle(.secondary)
                                    }
                                }
                                Spacer()
                                Image(systemName: episode.isWatched ? "checkmark.circle.fill" : "play.circle")
                                    .foregroundStyle(.tint)
                            }
                        }
                    }
                }
            } header: {
                switch model.step {
                case .dubbers: Text("ШАГ 1 ИЗ 3 · ОЗВУЧКА")
                case .sources: Text("ШАГ 2 ИЗ 3 · ИСТОЧНИК")
                case .episodes: Text("ШАГ 3 ИЗ 3 · СЕРИЯ")
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Color(uiColor: .systemBackground))
        .overlay {
            if model.isLoading || model.isResolving {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color(uiColor: .systemBackground).opacity(0.85))
            }
        }
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 8) {
                if let message = model.errorMessage {
                    Text(message)
                        .font(.footnote)
                        .foregroundStyle(.red)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                if let dubber = model.selectedDubber {
                    Text("Озвучка: \(dubber.name)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding()
            .background(.ultraThinMaterial)
        }
    }

    private func rowButton<Label: View>(action: @escaping () -> Void, @ViewBuilder label: () -> Label) -> some View {
        Button(action: action, label: label)
            .buttonStyle(.plain)
            .padding(.vertical, 4)
    }
}
