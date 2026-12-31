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
    var sortAscending: Bool = true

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
        preferredSourceID: Int?,
        sortAscending: Bool = true
    ) {
        self.releaseID = releaseID
        self.resolver = resolver
        self.preferredDubberID = preferredDubberID
        self.preferredSourceID = preferredSourceID
        self.sortAscending = sortAscending
    }

    func applySortOrder(_ ascending: Bool) {
        sortAscending = ascending
        episodes = sortedEpisodes(episodes)
    }

    func setEpisodeWatched(position: Int, watched: Bool) {
        for idx in episodes.indices where episodes[idx].position == position {
            episodes[idx].isWatched = watched
        }
    }

    func setAllEpisodesWatched(_ watched: Bool) {
        for idx in episodes.indices {
            episodes[idx].isWatched = watched
        }
    }

    func setDubberPinned(_ pinned: Bool, dubberID: Int) {
        for idx in dubbers.indices where dubbers[idx].id == dubberID {
            dubbers[idx].pinned = pinned
        }
        if dubber?.id == dubberID {
            dubber?.pinned = pinned
        }
        dubbers = PlaybackSelectionPolicy.orderedDubbers(dubbers, preferredID: nil)
    }

    func forceReload() async {
        generation += 1
        let gen = generation
        isLoading = true
        phase = .loading
        defer { if generation == gen { isLoading = false } }
        do {
            let loadedDubbers = try await resolver.dubbers(releaseId: releaseID)
            guard generation == gen else { return }
            self.dubbers = PlaybackSelectionPolicy.orderedDubbers(loadedDubbers, preferredID: nil)
            let pickedID = dubber?.id ?? preferredDubberID
            guard let pickedDubber = PlaybackSelectionPolicy.dubber(
                in: loadedDubbers,
                preferredID: pickedID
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

    private func sortedEpisodes(_ raw: [Episode]) -> [Episode] {
        sortAscending
            ? raw.sorted { $0.position < $1.position }
            : raw.sorted { $0.position > $1.position }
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
            self.episodes = sortedEpisodes(list)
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
        self.episodes = sortedEpisodes(list)
        self.phase = episodes.isEmpty ? .empty : .loaded
    }
}

/// The episode list as rectangular cards with interactive dubber & source pickers
/// (e.g. AniLiberty / Liberty / Kodik / Sibnet) right at the top.
struct ReleaseEpisodesSheet: View {
    enum DubberKindFilter: String, CaseIterable, Identifiable {
        case all
        case voiceovers
        case subtitles

        var id: String { rawValue }
    }

    let release: AnimeRelease
    var onOpenChannel: ((Int) -> Void)? = nil
    let onSelect: (Int, PreloadedPlaybackContext?) -> Void

    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss
    @State private var model: ReleaseEpisodesViewModel?
    @State private var sortAscending = true
    @State private var kindFilter: DubberKindFilter = .all
    @State private var studioChannels: [Int: TypeChannelResponse] = [:]
    @State private var hiddenStudioIDs: Set<Int> = []
    @State private var isBatchDownloading = false
    @State private var reportingEpisode: Episode?
    @State private var showsEpisodeUpdates = false

    private let columns = [GridItem(.adaptive(minimum: 150), spacing: 12)]

    var body: some View {
        NavigationStack {
            content
                .navigationTitle("Серии и озвучка")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItemGroup(placement: .topBarLeading) {
                        Button {
                            AnixraHaptics.tabSwitch()
                            sortAscending.toggle()
                            environment.playback.preferences.setEpisodeSortAscending(sortAscending)
                            model?.applySortOrder(sortAscending)
                        } label: {
                            Image(systemName: sortAscending ? "arrow.up.arrow.down.circle" : "arrow.up.arrow.down.circle.fill")
                        }
                        .accessibilityLabel(sortAscending ? "Сортировка: сначала старые" : "Сортировка: сначала новые")

                        Button {
                            AnixraHaptics.light()
                            environment.playback.episodeCache.invalidate(releaseID: release.id)
                            Task { await model?.forceReload() }
                        } label: {
                            Image(systemName: "arrow.clockwise")
                        }
                        .accessibilityLabel("Обновить список серий")

                        Button {
                            AnixraHaptics.sheetPresent()
                            showsEpisodeUpdates = true
                        } label: {
                            Image(systemName: "clock.arrow.circlepath")
                        }
                        .accessibilityLabel("История обновлений серий")

                        if let model, model.phase == .loaded {
                            sheetActionsMenu(model)
                        }
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Закрыть") { dismiss() }
                    }
                }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .task {
            let preferences = environment.playback.preferences
            sortAscending = preferences.episodeSortAscending
            if model == nil {
                let hasWatched = environment.library.history.contains { $0.release.id == release.id }
                    || release.lastViewEpisode != nil
                model = ReleaseEpisodesViewModel(
                    releaseID: release.id,
                    resolver: environment.playback.makeEpisodesResolver(),
                    preferredDubberID: preferences.resolvedPreferredDubberID(
                        for: release.id,
                        hasWatched: hasWatched
                    ),
                    preferredSourceID: preferences.resolvedPreferredSourceID(
                        for: release.id,
                        hasWatched: hasWatched
                    ),
                    sortAscending: sortAscending
                )
            }
            await model?.load()
        }
        .task(id: model?.dubber?.id) {
            await loadStudioChannelIfNeeded()
        }
        .alert("Не удалось скачать", isPresented: Binding(
            get: { environment.downloads.lastError != nil },
            set: { if !$0 { environment.downloads.clearError() } }
        )) {
            Button("Закрыть", role: .cancel) { environment.downloads.clearError() }
        } message: {
            Text(environment.downloads.lastError ?? "")
        }
        .sheet(item: $reportingEpisode) { episode in
            EpisodeReportSheet(
                releaseID: release.id,
                sourceID: model?.source?.id ?? episode.sourceId,
                episode: episode
            )
            .environment(environment)
        }
        .sheet(isPresented: $showsEpisodeUpdates) {
            ReleaseEpisodeUpdatesSheet(
                releaseID: release.id,
                releaseTitle: release.title
            )
            .environment(environment)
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
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if let model {
                        selectorsBar(model)
                        studioChannelWidget(model)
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
                                .id(episode.position)
                        }
                    }
                }
                .padding(16)
            }
            .onAppear {
                let target = environment.library.history.first(where: { $0.release.id == release.id })?.episode.position
                    ?? release.lastViewEpisode?.position
                if let target,
                   model?.episodes.contains(where: { $0.position == target }) == true {
                    proxy.scrollTo(target, anchor: .center)
                }
            }
        }
    }

    @ViewBuilder
    private func selectorsBar(_ model: ReleaseEpisodesViewModel) -> some View {
        let groups = PlaybackSelectionPolicy.partitionedDubbers(model.dubbers)
        let visibleDubbers = filteredDubbers(groups: groups, all: model.dubbers)

        VStack(alignment: .leading, spacing: 12) {
            if !groups.voiceovers.isEmpty && !groups.subtitles.isEmpty {
                dubberKindFilterBar(groups: groups, model: model)
            }

            if !model.dubbers.isEmpty {
                dubberSelectorSection(model: model, groups: groups, visibleDubbers: visibleDubbers)
            }

            if !model.sources.isEmpty {
                sourcesSelectorRow(model)
            }
        }
    }

    private func filteredDubbers(
        groups: (voiceovers: [Dubber], subtitles: [Dubber]),
        all: [Dubber]
    ) -> [Dubber] {
        switch kindFilter {
        case .all: all
        case .voiceovers: groups.voiceovers
        case .subtitles: groups.subtitles
        }
    }

    private func dubberSelectorSection(
        model: ReleaseEpisodesViewModel,
        groups: (voiceovers: [Dubber], subtitles: [Dubber]),
        visibleDubbers: [Dubber]
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 8) {
                Text(dubberPickerSubtitle(groups: groups, current: model.dubber))
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 4)
                if model.dubbers.count > 1 {
                    dubberJumpMenu(model: model, groups: groups)
                }
            }

            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(visibleDubbers) { item in
                            dubberCard(item, model: model)
                                .id(item.id)
                        }
                    }
                    .padding(.vertical, 2)
                }
                .onAppear {
                    if let currentID = model.dubber?.id,
                       visibleDubbers.contains(where: { $0.id == currentID }) {
                        proxy.scrollTo(currentID, anchor: .center)
                    }
                }
                .onChange(of: model.dubber?.id) { _, newID in
                    if let newID, visibleDubbers.contains(where: { $0.id == newID }) {
                        withAnimation(.snappy) {
                            proxy.scrollTo(newID, anchor: .center)
                        }
                    }
                }
            }
        }
    }

    private func dubberJumpMenu(
        model: ReleaseEpisodesViewModel,
        groups: (voiceovers: [Dubber], subtitles: [Dubber])
    ) -> some View {
        let showVoiceovers = kindFilter == .all || kindFilter == .voiceovers
        let showSubtitles = kindFilter == .all || kindFilter == .subtitles
        return Menu {
            if showVoiceovers && !groups.voiceovers.isEmpty {
                Section("Озвучки (\(groups.voiceovers.count))") {
                    ForEach(groups.voiceovers) { item in
                        dubberMenuRow(item, model: model)
                    }
                }
            }
            if showSubtitles && !groups.subtitles.isEmpty {
                Section("Субтитры (\(groups.subtitles.count))") {
                    ForEach(groups.subtitles) { item in
                        dubberMenuRow(item, model: model)
                    }
                }
            }
        } label: {
            HStack(spacing: 4) {
                Text("Все (\(model.dubbers.count))")
                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption2.weight(.semibold))
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(Color.accentColor)
        }
        .buttonStyle(.plain)
    }

    private func dubberCard(_ item: Dubber, model: ReleaseEpisodesViewModel) -> some View {
        let selected = item.id == model.dubber?.id
        let isSub = PlaybackSelectionPolicy.isSubtitle(item)
        let isNew = release.episodeLastUpdate?.matchesDubber(item) == true
        let quality = item.qualityBadge

        return Button {
            AnixraHaptics.selection()
            environment.playback.preferences.setPreferredDubber(item.id, for: release.id)
            Task { await model.selectDubber(item) }
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    dubberAvatar(item, isSub: isSub)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 4) {
                            if item.pinned {
                                Image(systemName: "pin.fill")
                                    .font(.caption2)
                                    .foregroundStyle(Color.accentColor)
                            }
                            Text(item.name)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                        }
                        Text(dubberMetaText(item))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }

                if quality != nil || isNew || isSub {
                    HStack(spacing: 4) {
                        if let quality {
                            compactBadgePill(quality, tint: .blue, filled: false)
                        }
                        if isNew {
                            compactBadgePill("НОВИНКА", tint: .green, filled: true)
                        }
                        if isSub {
                            compactBadgePill("СУБТИТРЫ", tint: .secondary, filled: false)
                        }
                    }
                }
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 9)
            .frame(minWidth: 166, maxWidth: 230, alignment: .leading)
            .background(
                selected ? Color.accentColor.opacity(0.14) : Color(uiColor: .secondarySystemGroupedBackground),
                in: RoundedRectangle(cornerRadius: 14, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(
                        selected ? Color.accentColor : Color(uiColor: .separator).opacity(0.35),
                        lineWidth: selected ? 1.5 : 0.7
                    )
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    @ViewBuilder
    private func dubberAvatar(_ item: Dubber, isSub: Bool) -> some View {
        if let raw = item.icon?.trimmingCharacters(in: .whitespacesAndNewlines),
           !raw.isEmpty,
           let url = URL(string: raw) {
            PosterImage(url: url)
                .frame(width: 28, height: 28)
                .clipShape(Circle())
                .overlay {
                    Circle().stroke(Color(uiColor: .separator).opacity(0.35), lineWidth: 0.5)
                }
        } else {
            Image(systemName: isSub ? "captions.bubble.fill" : "waveform")
                .font(.caption.weight(.semibold))
                .foregroundStyle(Color.accentColor)
                .frame(width: 28, height: 28)
                .background(Color.accentColor.opacity(0.14), in: Circle())
        }
    }

    private func dubberMetaText(_ item: Dubber) -> String {
        var parts: [String] = []
        if item.episodesCount > 0 {
            parts.append(RussianPlural.episodes(item.episodesCount))
        }
        if item.viewCount > 0 {
            parts.append(ReleaseDetailViewModel.compactCount(item.viewCount))
        }
        return parts.isEmpty ? "Доступно" : parts.joined(separator: " · ")
    }

    private func compactBadgePill(_ text: String, tint: Color, filled: Bool) -> some View {
        Text(text)
            .font(.system(size: 10, weight: .bold))
            .foregroundStyle(filled ? .white : tint)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(
                filled ? tint : tint.opacity(0.16),
                in: Capsule()
            )
            .lineLimit(1)
    }

    private func sourcesSelectorRow(_ model: ReleaseEpisodesViewModel) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(model.sources.count > 1 ? "Источник (\(model.sources.count))" : "Источник")
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(model.sources) { item in
                        sourceChip(item, model: model)
                    }
                }
            }
        }
    }

    private func sourceChip(_ item: VideoSource, model: ReleaseEpisodesViewModel) -> some View {
        let selected = item.id == model.source?.id
        let isNew = release.episodeLastUpdate?.matchesSource(item) == true
        let quality = item.qualityBadge
        return Button {
            AnixraHaptics.selection()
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
                if let quality {
                    Text(quality)
                        .font(.system(size: 10, weight: .bold))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1.5)
                        .background(
                            selected ? Color.white.opacity(0.24) : Color.blue.opacity(0.18),
                            in: Capsule()
                        )
                        .foregroundStyle(selected ? .white : .blue)
                }
                if isNew {
                    Text("НОВИНКА")
                        .font(.system(size: 9, weight: .bold))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1.5)
                        .background(
                            selected ? Color.white.opacity(0.24) : Color.green.opacity(0.20),
                            in: Capsule()
                        )
                        .foregroundStyle(selected ? .white : .green)
                }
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
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func dubberKindFilterBar(
        groups: (voiceovers: [Dubber], subtitles: [Dubber]),
        model: ReleaseEpisodesViewModel
    ) -> some View {
        let total = groups.voiceovers.count + groups.subtitles.count
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                kindFilterChip(.all, title: "Все · \(total)", model: model, groups: groups)
                kindFilterChip(.voiceovers, title: "Озвучка · \(groups.voiceovers.count)", model: model, groups: groups)
                kindFilterChip(.subtitles, title: "Субтитры · \(groups.subtitles.count)", model: model, groups: groups)
            }
        }
    }

    private func kindFilterChip(
        _ target: DubberKindFilter,
        title: String,
        model: ReleaseEpisodesViewModel,
        groups: (voiceovers: [Dubber], subtitles: [Dubber])
    ) -> some View {
        let selected = kindFilter == target
        return Button {
            AnixraHaptics.chipToggle(isSelected: !selected)
            kindFilter = target
            switch target {
            case .all:
                break
            case .voiceovers:
                if let current = model.dubber, PlaybackSelectionPolicy.isSubtitle(current),
                   let firstVoice = groups.voiceovers.first {
                    environment.playback.preferences.setPreferredDubber(firstVoice.id, for: release.id)
                    Task { await model.selectDubber(firstVoice) }
                }
            case .subtitles:
                if let current = model.dubber, !PlaybackSelectionPolicy.isSubtitle(current),
                   let firstSub = groups.subtitles.first {
                    environment.playback.preferences.setPreferredDubber(firstSub.id, for: release.id)
                    Task { await model.selectDubber(firstSub) }
                }
            }
        } label: {
            Text(title)
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 11)
                .padding(.vertical, 6)
                .foregroundStyle(selected ? .white : .primary)
                .background(
                    selected ? Color.accentColor : Color(uiColor: .secondarySystemFill),
                    in: Capsule()
                )
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func studioChannelWidget(_ model: ReleaseEpisodesViewModel) -> some View {
        if let dubber = model.dubber,
           !hiddenStudioIDs.contains(dubber.id),
           let response = studioChannels[dubber.id],
           response.shouldDisplayWidget,
           let channel = response.channel {
            let latestPreview = response.articles.first?.text.trimmingCharacters(in: .whitespacesAndNewlines)
            HStack(spacing: 10) {
                Button {
                    AnixraHaptics.navigationTap()
                    onOpenChannel?(channel.id)
                } label: {
                    HStack(spacing: 10) {
                        ProfileAvatar(url: channel.avatarURL, size: 38)
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 4) {
                                Text(channel.title.isEmpty ? dubber.name : channel.title)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                if channel.isVerified {
                                    Image(systemName: "checkmark.seal.fill")
                                        .font(.caption2)
                                        .foregroundStyle(Color.accentColor)
                                }
                            }
                            Text((latestPreview?.isEmpty == false ? latestPreview : nil) ?? "Канал студии озвучки")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 4)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Menu {
                    Button {
                        hideStudioWidget(dubberID: dubber.id, permanent: false)
                    } label: {
                        Label("Скрыть сейчас", systemImage: "eye.slash")
                    }
                    if environment.session.isSignedIn {
                        Button(role: .destructive) {
                            hideStudioWidget(dubberID: dubber.id, permanent: true)
                        } label: {
                            Label("Скрыть навсегда", systemImage: "nosign")
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .frame(width: 28, height: 28)
                }
                .accessibilityLabel("Параметры виджета студии")
            }
            .padding(12)
            .anixraCardSurface(cornerRadius: 14)
        }
    }

    private func loadStudioChannelIfNeeded() async {
        guard let dubberID = model?.dubber?.id else { return }
        if studioChannels[dubberID] != nil || hiddenStudioIDs.contains(dubberID) { return }
        guard let response = try? await environment.api.typeChannel(typeId: dubberID) else { return }
        studioChannels[dubberID] = response
    }

    private func hideStudioWidget(dubberID: Int, permanent: Bool) {
        hiddenStudioIDs.insert(dubberID)
        AnixraHaptics.light()
        if environment.session.isSignedIn {
            let api = environment.api
            Task {
                _ = try? await api.hideTypeWidget(typeId: dubberID, permanent: permanent)
            }
        }
    }

    @ViewBuilder
    private func dubberMenuRow(_ item: Dubber, model: ReleaseEpisodesViewModel) -> some View {
        Button {
            environment.playback.preferences.setPreferredDubber(item.id, for: release.id)
            Task { await model.selectDubber(item) }
        } label: {
            let countPart = item.episodesCount > 0 ? " (\(RussianPlural.episodes(item.episodesCount)))" : ""
            let label = (item.pinned ? "📌 " : "") + item.name + countPart
            if item.id == model.dubber?.id {
                Label(label, systemImage: "checkmark")
            } else {
                Text(label)
            }
        }
    }

    @ViewBuilder
    private func sheetActionsMenu(_ model: ReleaseEpisodesViewModel) -> some View {
        Menu {
            if let source = model.source {
                Button {
                    AnixraHaptics.success()
                    model.setAllEpisodesWatched(true)
                    environment.playback.episodeCache.markAllWatched(
                        releaseID: release.id,
                        sourceID: source.id,
                        isWatched: true
                    )
                    if environment.session.isSignedIn {
                        let sync = environment.playback.watchSync
                        Task {
                            await sync.enqueue(kind: .watchAll, releaseID: release.id, sourceID: source.id)
                        }
                    }
                } label: {
                    Label("Отметить все просмотренными", systemImage: "checkmark.circle")
                }

                Button {
                    AnixraHaptics.voteClear()
                    model.setAllEpisodesWatched(false)
                    environment.playback.episodeCache.markAllWatched(
                        releaseID: release.id,
                        sourceID: source.id,
                        isWatched: false
                    )
                    for ep in model.episodes {
                        environment.library.removeEpisodeProgress(releaseID: release.id, episodePosition: ep.position)
                    }
                    if environment.session.isSignedIn {
                        let sync = environment.playback.watchSync
                        Task {
                            await sync.enqueue(kind: .unwatchAll, releaseID: release.id, sourceID: source.id)
                        }
                    }
                } label: {
                    Label("Снять отметки со всех", systemImage: "xmark.circle")
                }
            }

            if environment.session.isSignedIn, let dubber = model.dubber {
                Divider()
                Button {
                    let targetPin = !dubber.pinned
                    AnixraHaptics.bookmark()
                    model.setDubberPinned(targetPin, dubberID: dubber.id)
                    environment.playback.episodeCache.invalidate(releaseID: release.id)
                    let api = environment.api
                    let releaseID = release.id
                    let typeID = dubber.id
                    Task {
                        if targetPin {
                            _ = try? await api.pinDubber(releaseId: releaseID, typeId: typeID)
                        } else {
                            _ = try? await api.unpinDubber(releaseId: releaseID, typeId: typeID)
                        }
                    }
                } label: {
                    Label(
                        dubber.pinned ? "Открепить озвучку" : "Закрепить озвучку",
                        systemImage: dubber.pinned ? "pin.slash" : "pin"
                    )
                }
            }

            if model.dubber != nil, model.source != nil, !model.episodes.isEmpty {
                Divider()
                Section("Офлайн-загрузка") {
                    Button {
                        Task { await downloadBatch(model.episodes, model: model) }
                    } label: {
                        Label("Скачать все серии (\(model.episodes.count))", systemImage: "arrow.down.circle")
                    }
                    .disabled(isBatchDownloading)

                    let unwatched = model.episodes.filter { !isEpisodeCompleted($0) }
                    if !unwatched.isEmpty && unwatched.count < model.episodes.count {
                        Button {
                            Task { await downloadBatch(unwatched, model: model) }
                        } label: {
                            Label("Скачать непросмотренные (\(unwatched.count))", systemImage: "arrow.down.to.line")
                        }
                        .disabled(isBatchDownloading)
                    }
                }
            }
        } label: {
            Image(systemName: isBatchDownloading ? "arrow.down.circle.dotted" : "ellipsis.circle")
        }
        .accessibilityLabel("Действия со списком серий")
    }

    private func isEpisodeCompleted(_ episode: Episode) -> Bool {
        if episode.isWatched { return true }
        return environment.library.history.contains {
            $0.release.id == release.id && $0.episode.position == episode.position && $0.isCompleted
        }
    }

    private func downloadBatch(_ episodes: [Episode], model: ReleaseEpisodesViewModel) async {
        guard let dubber = model.dubber, let source = model.source, !isBatchDownloading else { return }
        isBatchDownloading = true
        defer { isBatchDownloading = false }
        let result = await environment.downloads.enqueueBatch(
            release: release,
            dubber: dubber,
            source: source,
            episodes: episodes
        )
        if result.enqueued > 0 {
            AnixraHaptics.success()
            environment.toast.success("В очереди загрузки: \(result.enqueued)")
        } else if let error = result.firstError {
            environment.toast.error(error)
        } else {
            environment.toast.show("Все выбранные серии уже скачаны", style: .info)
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
        let watched = episode.isWatched || (record?.isCompleted ?? false)

        return Button {
            if let dubberID = model?.dubber?.id {
                environment.playback.preferences.setPreferredDubber(dubberID, for: release.id)
            }
            if let sourceID = model?.source?.id {
                environment.playback.preferences.setPreferredSource(sourceID, for: release.id)
            }
            let context: PreloadedPlaybackContext? = {
                guard let model,
                      let dubber = model.dubber,
                      let source = model.source else { return nil }
                return PreloadedPlaybackContext(
                    dubbers: model.dubbers,
                    selectedDubber: dubber,
                    sources: model.sources,
                    selectedSource: source,
                    episodes: model.episodes
                )
            }()
            onSelect(episode.position, context)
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
                .overlay(alignment: .bottomTrailing) {
                    if let quality = episode.qualityBadge {
                        Text(quality)
                            .font(.system(size: 10, weight: .bold).monospacedDigit())
                            .foregroundStyle(.white)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(.black.opacity(0.55), in: Capsule())
                            .padding(8)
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
        .contextMenu {
            watchToggleAction(episode, watched: watched)
            downloadAction(episode)
            if environment.session.isSignedIn {
                Divider()
                Button(role: .destructive) {
                    reportingEpisode = episode
                } label: {
                    Label("Пожаловаться на серию", systemImage: "exclamationmark.triangle")
                }
            }
        }
        .accessibilityLabel(accessibilityLabel(for: episode, watched: watched, fraction: fraction))
    }

    @ViewBuilder
    private func watchToggleAction(_ episode: Episode, watched: Bool) -> some View {
        if let model, let source = model.source {
            Button {
                let targetWatched = !watched
                AnixraHaptics.bookmark()
                model.setEpisodeWatched(position: episode.position, watched: targetWatched)
                environment.playback.episodeCache.markEpisodeWatched(
                    releaseID: release.id,
                    sourceID: source.id,
                    position: episode.position,
                    isWatched: targetWatched
                )
                if !targetWatched {
                    environment.library.removeEpisodeProgress(releaseID: release.id, episodePosition: episode.position)
                }
                if environment.session.isSignedIn {
                    let sync = environment.playback.watchSync
                    Task {
                        await sync.enqueue(
                            kind: targetWatched ? .watchEpisode : .unwatchEpisode,
                            releaseID: release.id,
                            sourceID: source.id,
                            position: episode.position
                        )
                    }
                }
            } label: {
                Label(
                    watched ? "Снять отметку просмотра" : "Отметить просмотренной",
                    systemImage: watched ? "eye.slash" : "checkmark.circle"
                )
            }
        }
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
