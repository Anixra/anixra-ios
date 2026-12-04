import SwiftUI
import UIKit

@Observable
@MainActor
final class ReleaseDetailViewModel {
    private(set) var releaseID: Int
    private(set) var release: AnimeRelease?
    private(set) var videosResponse: ReleaseVideosResponse?
    private(set) var releaseCollections: [ProfileCollection] = []
    private(set) var releaseCollectionsTotal = 0
    private(set) var isLoading = false
    private(set) var isVoting = false
    private(set) var isRollingRandom = false
    var errorMessage: String?
    var actionError: String?
    private let api: AnixartAPIClient

    init(releaseID: Int, api: AnixartAPIClient) {
        self.releaseID = releaseID
        self.api = api
    }

    func load(id: Int? = nil) async {
        if let id { releaseID = id }
        guard !isLoading else { return }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        let targetID = releaseID
        do {
            async let detailTask = api.release(id: targetID)
            async let videosTask = try? api.releaseVideos(releaseId: targetID)
            async let collectionsTask = try? api.releaseCollections(releaseId: targetID, page: 0)
            release = try await detailTask
            videosResponse = await videosTask
            if let page = await collectionsTask {
                releaseCollections = page.content
                releaseCollectionsTotal = page.totalCount > 0 ? page.totalCount : page.content.count
            } else {
                releaseCollections = []
                releaseCollectionsTotal = 0
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func rollRandom() async {
        guard !isRollingRandom else { return }
        isRollingRandom = true
        defer { isRollingRandom = false }
        do {
            let next = try await api.randomRelease()
            await load(id: next.id)
        } catch {
            actionError = descriptiveMessage(for: error)
        }
    }

    func vote(stars: Int) async {
        guard !isVoting, (1...5).contains(stars) else { return }
        isVoting = true
        defer { isVoting = false }
        do {
            _ = try await api.voteRelease(releaseId: releaseID, vote: stars)
            release?.yourVote = stars
        } catch {
            actionError = descriptiveMessage(for: error)
        }
    }

    func clearVote() async {
        guard !isVoting else { return }
        isVoting = true
        defer { isVoting = false }
        do {
            _ = try await api.deleteReleaseVote(releaseId: releaseID)
            release?.yourVote = nil
        } catch {
            actionError = descriptiveMessage(for: error)
        }
    }
}

struct ReleaseDetailView: View {
    let releaseID: Int
    var allowsRandomRoll = false
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.colorScheme) private var colorScheme
    @State private var model: ReleaseDetailViewModel?
    @State private var didAutoOpenPlayback = false
    @State private var descriptionExpanded = false
    @State private var titleExpanded = false
    @State private var bookmarkError: String?
    @State private var showsEpisodes = false
    @State private var pendingEpisode: Int?
    @State private var didAutoOpenEpisodes = false
    @State private var selectedScreenshotIndex: Int?
    @State private var showsVoteSheet = false
    @State private var showsAddToCollection = false
    @State private var showsReleaseCollections = false
    @State private var showsReportSheet = false
    @Environment(\.openURL) private var openURL

    var body: some View {
        ZStack(alignment: .top) {
            Color(uiColor: .systemBackground).ignoresSafeArea()
            if let release = model?.release {
                // One continuous wash behind the navigation bar and the scroll
                // content, so there is no seam where the hero used to start.
                ambientBackground(release)
                releaseContent(release)
            } else if model?.isLoading == true {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let message = model?.errorMessage {
                ErrorRetryView(message: message) { Task { await model?.load() } }
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .task {
            if model == nil {
                model = ReleaseDetailViewModel(releaseID: releaseID, api: environment.api)
                await model?.load()
            }
            await autoOpenPlaybackIfRequested()
            autoOpenEpisodesIfRequested()
        }
        // Keep the system back button, its Liquid Glass treatment and the
        // interactive edge-swipe pop gesture: no custom chevron, no extra circle.
        .scrollEdgeEffectStyle(.soft, for: .top)
        .navigationBarTitleDisplayMode(.inline)
        // The player is a full-screen cover, so it is opened only after the
        // episode sheet has actually gone away; presenting both at once loses
        // one of them.
        .sheet(isPresented: $showsEpisodes, onDismiss: {
            guard let position = pendingEpisode, let release = model?.release else { return }
            pendingEpisode = nil
            openPlayback(release, preferredEpisode: position)
        }) {
            if let release = model?.release {
                ReleaseEpisodesSheet(release: release) { position in
                    pendingEpisode = position
                    showsEpisodes = false
                }
            }
        }
        .alert("Закладки", isPresented: Binding(
            get: { bookmarkError != nil || model?.actionError != nil },
            set: { if !$0 { bookmarkError = nil; model?.actionError = nil } }
        )) {
            Button("OK") { bookmarkError = nil; model?.actionError = nil }
        } message: {
            Text(bookmarkError ?? model?.actionError ?? "")
        }
        .sheet(isPresented: $showsVoteSheet) {
            if let release = model?.release, let model {
                ReleaseVoteSheet(
                    title: release.title,
                    currentVote: release.yourVote,
                    onVote: { stars in await model.vote(stars: stars) },
                    onClear: { await model.clearVote() }
                )
            }
        }
        .fullScreenCover(isPresented: Binding(
            get: { selectedScreenshotIndex != nil },
            set: { if !$0 { selectedScreenshotIndex = nil } }
        )) {
            if let release = model?.release, let start = selectedScreenshotIndex {
                MediaLightboxView(
                    images: screenshotURLs(release),
                    initialIndex: start
                )
            }
        }
        .sheet(isPresented: $showsAddToCollection) {
            if let release = model?.release {
                AddToCollectionSheet(release: release)
                    .environment(environment)
            }
        }
        .sheet(isPresented: $showsReleaseCollections) {
            if let release = model?.release {
                ReleaseCollectionsSheet(releaseID: release.id)
                    .environment(environment)
            }
        }
        .sheet(isPresented: $showsReportSheet) {
            if let release = model?.release {
                ReleaseReportSheet(releaseID: release.id, releaseTitle: release.title)
                    .environment(environment)
            }
        }
        .toolbar {
            if let release = model?.release {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button {
                            showsAddToCollection = true
                        } label: {
                            Label("Добавить в коллекцию", systemImage: "folder.badge.plus")
                        }
                        if (model?.releaseCollectionsTotal ?? 0) > 0 {
                            Button {
                                showsReleaseCollections = true
                            } label: {
                                Label("В коллекциях (\(model?.releaseCollectionsTotal ?? 0))", systemImage: "square.stack.3d.up")
                            }
                        }
                        Divider()
                        if let shareURL = URL(string: "https://anixart.tv/release/\(release.id)") {
                            ShareLink(item: shareURL) {
                                Label("Поделиться", systemImage: "square.and.arrow.up")
                            }
                            Button {
                                UIPasteboard.general.string = shareURL.absoluteString
                            } label: {
                                Label("Скопировать ссылку", systemImage: "link")
                            }
                        }
                        if environment.session.isSignedIn {
                            Divider()
                            Button(role: .destructive) {
                                showsReportSheet = true
                            } label: {
                                Label("Пожаловаться", systemImage: "exclamationmark.triangle")
                            }
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                    .accessibilityLabel("Действия с релизом")
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            if allowsRandomRoll, let model {
                Button {
                    Task { await model.rollRandom() }
                } label: {
                    HStack(spacing: 8) {
                        if model.isRollingRandom {
                            ProgressView()
                                .controlSize(.small)
                                .tint(.white)
                        } else {
                            Image(systemName: "dice.fill")
                        }
                        Text(model.isRollingRandom ? "Подбираем…" : "Ещё случайный")
                            .font(.subheadline.weight(.semibold))
                    }
                    .padding(.horizontal, 18)
                    .padding(.vertical, 12)
                    .foregroundStyle(.white)
                    .background(Color.accentColor, in: Capsule())
                    .shadow(color: .black.opacity(0.22), radius: 10, y: 4)
                }
                .buttonStyle(.plain)
                .disabled(model.isRollingRandom)
                .padding(.bottom, 10)
            }
        }
    }

    /// The player opens immediately; dubber, source, episode and quality are
    /// chosen inside it. No intermediate step-by-step sheet.
    private func openPlayback(_ release: AnimeRelease, preferredEpisode: Int? = nil) {
        guard !release.isPlayDisabled else { return }
        environment.playback.present(release: release, preferredEpisode: preferredEpisode)
    }

    /// CI aid: `ANIXRA_OPEN_PLAYBACK=1` opens the player after the release has
    /// loaded, so the screenshot job can capture real player states.
    /// No effect in normal use.
    private func autoOpenPlaybackIfRequested() async {
        guard ProcessInfo.processInfo.environment["ANIXRA_OPEN_PLAYBACK"] == "1",
              !didAutoOpenPlayback,
              let release = model?.release else { return }
        didAutoOpenPlayback = true
        try? await Task.sleep(for: .seconds(2))
        openPlayback(release)
    }

    /// CI aid: `ANIXRA_OPEN_EPISODES=1` opens the episode sheet after the
    /// release has loaded, so the screenshot job can capture it.
    /// No effect in normal use.
    private func autoOpenEpisodesIfRequested() {
        guard ProcessInfo.processInfo.environment["ANIXRA_OPEN_EPISODES"] == "1",
              !didAutoOpenEpisodes,
              model?.release != nil else { return }
        didAutoOpenEpisodes = true
        showsEpisodes = true
    }

    @ViewBuilder
    private func releaseContent(_ release: AnimeRelease) -> some View {
        ScrollView {
            LazyVStack(spacing: 22) {
                hero(release)
                facts(release)
                watchAndBookmark(release)
                socialRow(release)
                genres(release)
                description(release)
                screenshots(release)
                videosSection
                platformsSection
                ratingSection(release)
                listStatsSection(release)
                collectionsSection
                details(release)
                related(release)
                commentsPreview(release)
            }
            .padding(.bottom, 30)
        }
        .refreshable { await model?.load() }
    }

    /// A single ambient wash: one blurred copy of the poster ends in the same
    /// `systemBackground` the page uses, spread over one continuous gradient.
    /// There is no second gradient, no band that ends early and no rear layer
    /// that can pop back into view underneath the title.
    private func ambientBackground(_ release: AnimeRelease) -> some View {
        let background = Color(uiColor: .systemBackground)
        let topScrim = colorScheme == .light ? Color.white.opacity(0.28) : Color.black.opacity(0.26)
        let midScrim = colorScheme == .light ? Color.white.opacity(0.18) : Color.black.opacity(0.10)
        return PosterImage(url: release.imageURL)
            .frame(height: 520)
            .blur(radius: 34)
            .opacity(colorScheme == .light ? 0.55 : 0.90)
            .overlay {
                LinearGradient(
                    stops: [
                        .init(color: topScrim, location: 0.00),
                        .init(color: midScrim, location: 0.22),
                        .init(color: background.opacity(0.75), location: 0.48),
                        .init(color: background.opacity(0.95), location: 0.66),
                        .init(color: background, location: 0.80),
                        .init(color: background, location: 1.00),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
            .clipped()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .ignoresSafeArea(edges: .top)
    }

    @ViewBuilder
    private func hero(_ release: AnimeRelease) -> some View {
        // No fixed 500pt frame and no `.ignoresSafeArea` here: the hero is a
        // normal scroll item that starts right below the navigation bar. The
        // ambient wash above provides the background continuity.
        VStack(spacing: 14) {
            PosterImage(url: release.imageURL)
                .frame(width: 200, height: 300)
                .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 28, style: .continuous)
                        .stroke(.white.opacity(0.16))
                }
                .shadow(radius: 24, y: 12)
            VStack(spacing: 6) {
                Text(release.title)
                    .font(.title2.weight(.bold))
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
                // Android hides the original/alternative titles behind a tap
                // so the poster stays the focus; one button reveals both.
                let alternateTitles = [release.titleOriginal, release.titleAlt]
                    .compactMap { $0 }
                    .filter { !$0.isEmpty && $0 != release.title }
                if !alternateTitles.isEmpty {
                    Button {
                        withAnimation(.spring(response: 0.32, dampingFraction: 0.9)) {
                            titleExpanded.toggle()
                        }
                    } label: {
                        VStack(spacing: 3) {
                            Text(alternateTitles.first ?? "")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                                .lineLimit(titleExpanded ? nil : 1)
                            if titleExpanded && alternateTitles.count > 1 {
                                Text(alternateTitles.dropFirst().joined(separator: "\n"))
                                    .font(.footnote)
                                    .foregroundStyle(.tertiary)
                                    .multilineTextAlignment(.center)
                            }
                            Image(systemName: titleExpanded ? "chevron.up" : "chevron.down")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(.horizontal)
        .padding(.top, 4)
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private func facts(_ release: AnimeRelease) -> some View {
        let rating: (String, String, String?)? = release.grade > 0
            ? (release.grade.formatted(.number.precision(.fractionLength(1))), "Рейтинг", "star.fill")
            : nil
        let episodes: (String, String, String?)? = release.episodesReleased.map { released in
            let text = release.episodesTotal.map { "\(released)/\($0)" } ?? "\(released)"
            return (text, "Серии", nil)
        }
        let year: (String, String, String?)? = release.year.flatMap { $0.isEmpty ? nil : ($0, "Год", nil) }
        let items = [rating, episodes, year].compactMap { $0 }
        if !items.isEmpty {
            HStack(spacing: 0) {
                ForEach(items, id: \.1) { item in
                    fact(value: item.0, label: item.1, systemImage: item.2)
                }
            }
            .padding(.horizontal)
        }
    }

    private func fact(value: String, label: String, systemImage: String?) -> some View {
        VStack(spacing: 4) {
            HStack(spacing: 4) {
                if let systemImage { Image(systemName: systemImage).foregroundStyle(.yellow) }
                Text(value).font(.headline)
            }
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    private func watchAndBookmark(_ release: AnimeRelease) -> some View {
        VStack(spacing: 12) {
            watchButton(release)

            HStack(spacing: 10) {
                Menu {
                    ForEach(BookmarkStatus.allCases) { status in
                        Button(status.title) { updateBookmark(release, status: status) }
                    }
                    if environment.library.status(for: release.id) != nil {
                        Divider()
                        Button("Удалить из списка", role: .destructive) { updateBookmark(release, status: nil) }
                    }
                } label: {
                    Label(
                        environment.library.status(for: release.id)?.title ?? "В список",
                        systemImage: environment.library.status(for: release.id) == nil ? "plus" : "bookmark.fill"
                    )
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 11)
                }
                .buttonStyle(.bordered)

                Button {
                    showsVoteSheet = true
                } label: {
                    if let vote = release.yourVote, vote > 0 {
                        Label("\(vote)", systemImage: "star.fill")
                            .padding(.vertical, 11)
                            .padding(.horizontal, 6)
                    } else {
                        Label("Оценить", systemImage: "star")
                            .padding(.vertical, 11)
                            .padding(.horizontal, 6)
                    }
                }
                .buttonStyle(.bordered)
                .tint(release.yourVote != nil ? .yellow : nil)

                Button {
                    showsAddToCollection = true
                } label: {
                    Label("Коллекция", systemImage: "folder.badge.plus")
                        .padding(.vertical, 11)
                        .padding(.horizontal, 8)
                }
                .buttonStyle(.bordered)

                if let shareURL = URL(string: "https://anixart.tv/release/\(release.id)") {
                    ShareLink(item: shareURL) {
                        Image(systemName: "square.and.arrow.up")
                            .padding(.vertical, 11)
                            .padding(.horizontal, 6)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityLabel("Поделиться релизом")
                }
            }

            if environment.downloads.records.contains(where: { $0.key.releaseId == release.id }) {
                NavigationLink(value: AppRoute.downloads(release.id)) {
                    Label("Загрузки", systemImage: "arrow.down.circle")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 11)
                }
                .buttonStyle(.bordered)
            }
        }
        .padding(.horizontal)
    }

    /// The play call to action is split: the wide left side starts (or resumes)
    /// playback, the rounded right segment opens the episode list. Both live in
    /// one shape, so the list is always one tap away without a second button
    /// competing with the primary action.
    private func watchButton(_ release: AnimeRelease) -> some View {
        let record = environment.library.history.first { $0.release.id == release.id }
        let fraction = record?.progressFraction ?? 0

        return HStack(spacing: 0) {
            Button {
                openPlayback(release, preferredEpisode: record?.episode.position)
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: release.isPlayDisabled ? "play.slash" : "play.fill")
                        .font(.headline)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(playTitle(release, record: record))
                            .font(.headline)
                        if let record {
                            Text(PlayerEpisodeTitle.subtitle(
                                position: record.episode.position,
                                name: record.episode.name
                            ))
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.8))
                            .lineLimit(1)
                        }
                    }
                    Spacer(minLength: 8)
                    if fraction > 0 {
                        Text("\(Int(fraction * 100))%")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.white.opacity(0.8))
                    }
                }
                .padding(.leading, 16)
                .padding(.trailing, 12)
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity, minHeight: 56)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Rectangle()
                .fill(.white.opacity(0.24))
                .frame(width: 1, height: 30)

            Button {
                showsEpisodes = true
            } label: {
                Image(systemName: "list.bullet.rectangle")
                    .font(.system(size: 18, weight: .semibold))
                    .frame(width: 58, height: 56)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Все серии")
            .accessibilityHint("Открывает список серий с превью")
        }
        .foregroundStyle(.white)
        .background(Color.accentColor, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .opacity(release.isPlayDisabled ? 0.45 : 1)
        .disabled(release.isPlayDisabled)
    }

    private func playTitle(_ release: AnimeRelease, record: WatchRecord?) -> String {
        if release.isPlayDisabled { return "Просмотр недоступен" }
        if let record, !record.isCompleted { return "Продолжить" }
        return "Смотреть"
    }

    private func updateBookmark(_ release: AnimeRelease, status: BookmarkStatus?) {
        Task {
            do {
                try await environment.setBookmark(release, status: status)
            } catch {
                bookmarkError = "Сохранено локально. Сервер: \(error.localizedDescription)"
            }
        }
    }

    /// Rating / votes / favorites / watching — mirrors the counters row of `item_release_about.xml`.
    @ViewBuilder
    private func socialRow(_ release: AnimeRelease) -> some View {
        let candidates: [(String, String)?] = [
            release.voteCount > 0 ? ("Голосов", release.voteCount.formatted()) : nil,
            release.favoritesCount > 0 ? ("В избранном", release.favoritesCount.formatted()) : nil,
            release.watchingCount > 0 ? ("Смотрят", release.watchingCount.formatted()) : nil,
        ]
        let counters: [(String, String)] = candidates.compactMap { $0 }
        if !counters.isEmpty {
            HStack(spacing: 10) {
                ForEach(counters, id: \.0) { item in
                    VStack(spacing: 3) {
                        Text(item.1)
                            .font(.subheadline.weight(.semibold).monospacedDigit())
                        Text(item.0)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .anixraCardSurface(cornerRadius: 14)
                }
            }
            .padding(.horizontal)
        }
    }

    @ViewBuilder
    private func genres(_ release: AnimeRelease) -> some View {
        if !release.genreList.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack {
                    ForEach(release.genreList, id: \.self) { genre in
                        Button {
                            openSearchFilter { $0.genres = [genre] }
                        } label: {
                            Text(genre)
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.primary)
                                .anixraTagChip()
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .contentMargins(.horizontal, 16, for: .scrollContent)
        }
    }

    private func openSearchFilter(_ configure: (inout FilterRequest) -> Void) {
        var filter = FilterRequest()
        configure(&filter)
        environment.search.query = ""
        environment.search.filter = filter
        environment.router.tab = .search
    }

    @ViewBuilder
    private func description(_ release: AnimeRelease) -> some View {
        if !release.description.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("Описание").font(.title3.weight(.bold))
                Text(release.description)
                    .foregroundStyle(.secondary)
                    .lineLimit(descriptionExpanded ? nil : 3)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button(descriptionExpanded ? "Свернуть" : "Подробнее") {
                    withAnimation(.spring(response: 0.35, dampingFraction: 1)) {
                        descriptionExpanded.toggle()
                    }
                }
                .font(.subheadline.weight(.semibold))
            }
            .padding(.horizontal)
        }
    }

    /// Plain helper (not @ViewBuilder) so mutable locals never get parsed as views.
    private func screenshotURLs(_ release: AnimeRelease) -> [String] {
        var images = release.screenshotImages.filter { !$0.isEmpty }
        if images.isEmpty {
            // The release endpoint sometimes returns only `screenshots` (bare
            // ids) instead of full `screenshot_images` URLs — build them so the
            // section is never empty.
            let base = "https://s.anixmirai.com/screenshots/"
            images = release.screenshots.compactMap { name in
                name.isEmpty ? nil : base + name + ".jpg"
            }
        }
        if images.isEmpty { images = release.screenshotAnimations.filter { !$0.isEmpty } }
        return images
    }

    @ViewBuilder
    private func screenshots(_ release: AnimeRelease) -> some View {
        let images = screenshotURLs(release)
        if !images.isEmpty {
            VStack(spacing: 10) {
                SectionTitle(title: "Кадры")
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 12) {
                        ForEach(Array(images.enumerated()), id: \.offset) { index, image in
                            Button {
                                selectedScreenshotIndex = index
                            } label: {
                                PosterImage(url: URL(string: image))
                                    .frame(width: 260, height: 150)
                                    .clipShape(RoundedRectangle(cornerRadius: 14))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal)
                }
            }
        }
    }

    private func details(_ release: AnimeRelease) -> some View {
        struct DetailEntry {
            let label: String
            let value: String
            let onTap: (() -> Void)?
        }

        let candidates: [DetailEntry?] = [
            release.category?.name.nilIfEmpty.map { DetailEntry(label: "Категория", value: $0, onTap: nil) },
            release.status?.name.nilIfEmpty.map { DetailEntry(label: "Статус", value: $0, onTap: nil) },
            release.country?.nilIfEmpty.map { country in
                DetailEntry(label: "Страна", value: country) {
                    openSearchFilter { $0.country = country }
                }
            },
            release.studio?.nilIfEmpty.map { studio in
                DetailEntry(label: "Студия", value: studio) {
                    openSearchFilter { $0.studio = studio }
                }
            },
            release.director?.nilIfEmpty.map { DetailEntry(label: "Режиссёр", value: $0, onTap: nil) },
            release.author?.nilIfEmpty.map { DetailEntry(label: "Автор", value: $0, onTap: nil) },
            release.source?.nilIfEmpty.map { source in
                DetailEntry(label: "Источник", value: source) {
                    openSearchFilter { $0.source = source }
                }
            },
            release.duration > 0 ? DetailEntry(label: "Длительность", value: "\(release.duration) мин", onTap: nil) : nil,
        ]
        let rows = candidates.compactMap { $0 }
        return VStack(spacing: 12) {
            SectionTitle(title: "О релизе")
            VStack(spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                    if let onTap = row.onTap {
                        Button(action: onTap) {
                            LabeledContent(row.label) {
                                HStack(spacing: 4) {
                                    Text(row.value)
                                        .foregroundStyle(Color.accentColor)
                                    Image(systemName: "chevron.right")
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(.tertiary)
                                }
                            }
                            .padding(.vertical, 10)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    } else {
                        detailRow(row.label, row.value)
                    }
                    if index < rows.count - 1 { Divider() }
                }
            }
            .padding(.horizontal)
        }
    }

    @ViewBuilder
    private func detailRow(_ label: String, _ value: String?) -> some View {
        if let value, !value.isEmpty {
            LabeledContent(label, value: value)
                .padding(.vertical, 10)
        }
    }

    @ViewBuilder
    private func ratingSection(_ release: AnimeRelease) -> some View {
        let counts = [release.vote5Count, release.vote4Count, release.vote3Count, release.vote2Count, release.vote1Count]
        let distributionTotal = counts.reduce(0, +)
        if release.grade > 0 || release.voteCount > 0 || distributionTotal > 0 {
            VStack(alignment: .leading, spacing: 10) {
                SectionTitle(title: "Оценки")
                VStack(alignment: .leading, spacing: 8) {
                    if release.grade > 0 {
                        HStack(spacing: 6) {
                            Image(systemName: "star.fill").foregroundStyle(.yellow)
                            Text(release.grade.formatted(.number.precision(.fractionLength(1)))).font(.headline)
                            if release.voteCount > 0 { Text("· \(release.voteCount.formatted()) голосов").font(.subheadline).foregroundStyle(.secondary) }
                            if let vote = release.yourVote, vote > 0 { Text("· ваша: \(vote)").font(.subheadline).foregroundStyle(.secondary) }
                        }
                    }
                    if distributionTotal > 0 {
                        ForEach(Array(counts.enumerated()), id: \.offset) { index, count in
                            let star = 5 - index
                            let fraction = Double(count) / Double(distributionTotal)
                            HStack(spacing: 8) {
                                Text("\(star)").font(.caption.weight(.semibold)).frame(width: 12, alignment: .trailing)
                                AnixraSegmentedBar(
                                    segments: [.init(id: "\(star)", value: count, color: .yellow)],
                                    total: distributionTotal
                                )
                                Text(count.formatted()).font(.caption).foregroundStyle(.secondary).frame(width: 44, alignment: .leading)
                            }
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel("Оценка \(star): \(count) голосов, \(Int((fraction * 100).rounded())) процентов")
                        }
                    }

                    if environment.session.isSignedIn, let model {
                        HStack(spacing: 8) {
                            Text("Ваша оценка")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                            Spacer()
                            HStack(spacing: 6) {
                                ForEach(1...5, id: \.self) { star in
                                    let active = (release.yourVote ?? 0) >= star
                                    Button {
                                        Task {
                                            if release.yourVote == star {
                                                await model.clearVote()
                                            } else {
                                                await model.vote(stars: star)
                                            }
                                        }
                                    } label: {
                                        Image(systemName: active ? "star.fill" : "star")
                                            .font(.title3)
                                            .foregroundStyle(active ? .yellow : .secondary.opacity(0.6))
                                    }
                                    .buttonStyle(.plain)
                                    .disabled(model.isVoting)
                                    .accessibilityLabel("Поставить \(star) из 5")
                                }
                            }
                        }
                        .padding(.top, 6)
                    }
                }
                .padding(.horizontal)
            }
        }
    }

    @ViewBuilder
    private var collectionsSection: some View {
        let items = model?.releaseCollections ?? []
        let total = model?.releaseCollectionsTotal ?? 0
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(total > 0 ? "В коллекциях · \(total.formatted())" : "В коллекциях")
                        .font(.title3.weight(.bold))
                    Spacer()
                    Button("Все") { showsReleaseCollections = true }
                        .font(.subheadline.weight(.semibold))
                }
                .padding(.horizontal)

                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 12) {
                        ForEach(items.prefix(8)) { collection in
                            NavigationLink(value: AppRoute.collection(collection.id)) {
                                HStack(spacing: 10) {
                                    PosterImage(url: collection.imageURL)
                                        .frame(width: 56, height: 56)
                                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(collection.title)
                                            .font(.subheadline.weight(.semibold))
                                            .lineLimit(2)
                                        Text("Тайтлов: \(collection.releaseCount)")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    .frame(width: 145, alignment: .leading)
                                }
                                .padding(8)
                                .anixraCardSurface(cornerRadius: 14)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal)
                }
            }
        }
    }

    @ViewBuilder
    private func listStatsSection(_ release: AnimeRelease) -> some View {
        let segments: [(String, Int, Color)] = [
            ("Смотрят", release.watchingCount, .indigo),
            ("В планах", release.planCount, .blue),
            ("Просмотрено", release.completedCount, .green),
            ("Отложено", release.holdOnCount, .orange),
            ("Брошено", release.droppedCount, .red),
        ]
        let total = segments.reduce(0) { $0 + $1.1 }
        if total > 0 {
            VStack(alignment: .leading, spacing: 10) {
                SectionTitle(title: "В списках у людей")
                VStack(alignment: .leading, spacing: 10) {
                    AnixraSegmentedBar(
                        segments: segments.map { .init(id: $0.0, value: $0.1, color: $0.2) },
                        total: total
                    )
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Всего в списках: \(total)")
                    ForEach(segments, id: \.0) { segment in
                        if segment.1 > 0 {
                            HStack(spacing: 8) {
                                Circle().fill(segment.2).frame(width: 8, height: 8)
                                Text(segment.0).font(.subheadline)
                                Spacer()
                                Text(segment.1.formatted()).font(.subheadline.weight(.semibold).monospacedDigit())
                            }
                        }
                    }
                    if release.favoritesCount > 0 {
                        HStack(spacing: 8) {
                            Image(systemName: "heart.fill").foregroundStyle(.pink).font(.caption)
                            Text("В избранном").font(.subheadline)
                            Spacer()
                            Text(release.favoritesCount.formatted()).font(.subheadline.weight(.semibold).monospacedDigit())
                        }
                    }
                }
                .padding(.horizontal)
            }
        }
    }

    @ViewBuilder
    private func commentsPreview(_ release: AnimeRelease) -> some View {
        if !release.previewComments.isEmpty || release.commentCount > 0 {
            VStack(alignment: .leading, spacing: 10) {
                SectionTitle(title: release.commentCount > 0 ? "Комментарии · \(release.commentCount.formatted())" : "Комментарии")
                VStack(spacing: 10) {
                    ForEach(release.previewComments.prefix(5)) { comment in
                        ReleaseCommentRow(comment: comment)
                    }
                    NavigationLink(value: AppRoute.comments(release.id)) {
                        Label("Все комментарии", systemImage: "text.bubble")
                            .font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity).padding(.vertical, 11)
                    }
                    .buttonStyle(.bordered)
                }
                .padding(.horizontal)
            }
        }
    }

    @ViewBuilder
    private var videosSection: some View {
        let videos = model?.videosResponse?.lastVideos ?? []
        if !videos.isEmpty {
            VStack(spacing: 10) {
                SectionTitle(title: "Видео и трейлеры")
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 12) {
                        ForEach(videos) { video in
                            Button {
                                if let url = video.playableURL {
                                    openURL(url)
                                }
                            } label: {
                                VStack(alignment: .leading, spacing: 6) {
                                    ZStack {
                                        PosterImage(url: video.imageURL)
                                            .frame(width: 220, height: 124)
                                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                        Image(systemName: "play.circle.fill")
                                            .font(.largeTitle)
                                            .foregroundStyle(.white)
                                            .shadow(radius: 6)
                                    }
                                    Text(video.title)
                                        .font(.caption.weight(.semibold))
                                        .lineLimit(2)
                                        .frame(width: 220, alignment: .leading)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal)
                }
            }
        }
    }

    @ViewBuilder
    private var platformsSection: some View {
        let platforms = model?.videosResponse?.streamingPlatforms ?? []
        if !platforms.isEmpty {
            VStack(spacing: 10) {
                SectionTitle(title: "Платформы")
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(platforms) { platform in
                            Button {
                                if let url = platform.targetURL {
                                    openURL(url)
                                }
                            } label: {
                                Label(platform.name, systemImage: "play.tv")
                                    .font(.caption.weight(.semibold))
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 8)
                                    .anixraCardSurface(cornerRadius: 12)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal)
                }
            }
        }
    }

    @ViewBuilder
    private func related(_ release: AnimeRelease) -> some View {
        let items = (release.relatedReleases + release.recommendedReleases).reduce(into: [AnimeRelease]()) { result, item in
            if !result.contains(where: { $0.id == item.id }) { result.append(item) }
        }
        if !items.isEmpty {
            VStack(spacing: 10) {
                SectionTitle(title: "Связанные и рекомендованные")
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 14) {
                        ForEach(items) { item in
                            ReleaseCard(release: item)
                                .frame(width: 165)
                        }
                    }
                    .padding(.horizontal)
                }
            }
        }
    }
}

private struct ReleaseVoteSheet: View {
    let title: String
    let currentVote: Int?
    let onVote: (Int) async -> Void
    let onClear: () async -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var selected: Int
    @State private var isSaving = false

    init(
        title: String,
        currentVote: Int?,
        onVote: @escaping (Int) async -> Void,
        onClear: @escaping () async -> Void
    ) {
        self.title = title
        self.currentVote = currentVote
        self.onVote = onVote
        self.onClear = onClear
        _selected = State(initialValue: currentVote ?? 5)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                Text(title)
                    .font(.headline)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)

                HStack(spacing: 14) {
                    ForEach(1...5, id: \.self) { star in
                        Button {
                            selected = star
                        } label: {
                            Image(systemName: star <= selected ? "star.fill" : "star")
                                .font(.title)
                                .foregroundStyle(star <= selected ? .yellow : .secondary)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(star) из 5")
                    }
                }

                Button {
                    isSaving = true
                    Task {
                        await onVote(selected)
                        isSaving = false
                        dismiss()
                    }
                } label: {
                    Text("Сохранить оценку (\(selected) ★)")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                }
                .buttonStyle(.borderedProminent)
                .tint(Color.accentColor)
                .disabled(isSaving)

                if currentVote != nil {
                    Button("Удалить оценку", role: .destructive) {
                        isSaving = true
                        Task {
                            await onClear()
                            isSaving = false
                            dismiss()
                        }
                    }
                    .disabled(isSaving)
                }
            }
            .padding()
            .navigationTitle("Оценка релиза")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Закрыть") { dismiss() }
                }
            }
        }
        .presentationDetents([.height(300)])
    }
}

private extension String {
    var nilIfEmpty: String? {
        isEmpty ? nil : self
    }
}
