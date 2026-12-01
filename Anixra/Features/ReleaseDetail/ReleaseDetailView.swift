import SwiftUI
import UIKit

@Observable
@MainActor
final class ReleaseDetailViewModel {
    let releaseID: Int
    private(set) var release: AnimeRelease?
    private(set) var isLoading = false
    var errorMessage: String?
    private let api: AnixartAPIClient

    init(releaseID: Int, api: AnixartAPIClient) {
        self.releaseID = releaseID
        self.api = api
    }

    func load() async {
        guard !isLoading else { return }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            release = try await api.release(id: releaseID)
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

struct ReleaseDetailView: View {
    let releaseID: Int
    @Environment(AppEnvironment.self) private var environment
    @State private var model: ReleaseDetailViewModel?
    @State private var selection: PlaybackSelectionViewModel?
    @State private var didAutoOpenPlayback = false
    @State private var playerItem: PlaybackItem?
    @State private var descriptionExpanded = false
    @State private var titleExpanded = false
    @State private var bookmarkError: String?
    @State private var pendingPlayback: PlaybackItem?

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
        }
        // Keep the system back button, its Liquid Glass treatment and the
        // interactive edge-swipe pop gesture: no custom chevron, no extra circle.
        .navigationBarTitleDisplayMode(.inline)
        // `sheet(item:)` presents exactly the model that is passed in. The old
        // `isPresented` + optional model pair could render a nil body and leave
        // a spinner on screen if the two state updates were split.
        .sheet(item: $selection, onDismiss: {
            if let pending = pendingPlayback {
                pendingPlayback = nil
                playerItem = pending
            }
        }) { playback in
            PlaybackSelectionView(
                model: playback,
                onPlay: { item in
                    pendingPlayback = item
                    self.selection = nil
                    Task { await environment.recordHistory(release: item.release, episode: item.episode) }
                }
            )
        }
        .fullScreenCover(item: $playerItem) { item in
            NativePlayerView(item: item)
        }
        .alert("Закладки", isPresented: Binding(
            get: { bookmarkError != nil },
            set: { if !$0 { bookmarkError = nil } }
        )) {
            Button("OK") { bookmarkError = nil }
        } message: {
            Text(bookmarkError ?? "")
        }
    }

    /// The model is created first and the sheet is driven by `item:`, so the
    /// sheet can never be presented with a nil model.
    private func openPlayback(_ release: AnimeRelease) {
        guard !release.isPlayDisabled else { return }
        selection = PlaybackSelectionViewModel(
            release: release,
            api: environment.api,
            library: environment.library
        )
    }

    /// CI aid: `ANIXRA_OPEN_PLAYBACK=1` opens the selection sheet after the
    /// release has loaded, so the screenshot job can capture a real stage.
    /// No effect in normal use.
    private func autoOpenPlaybackIfRequested() async {
        guard ProcessInfo.processInfo.environment["ANIXRA_OPEN_PLAYBACK"] == "1",
              !didAutoOpenPlayback,
              let release = model?.release else { return }
        didAutoOpenPlayback = true
        try? await Task.sleep(for: .seconds(2))
        openPlayback(release)
    }

    @ViewBuilder
    private func releaseContent(_ release: AnimeRelease) -> some View {
        ScrollView {
            LazyVStack(spacing: 22) {
                hero(release)
                facts(release)
                watchAndBookmark(release)
                progressRow(release)
                socialRow(release)
                genres(release)
                description(release)
                screenshots(release)
                details(release)
                related(release)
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
        return PosterImage(url: release.imageURL)
            .frame(height: 520)
            .blur(radius: 32)
            .overlay {
                LinearGradient(
                    stops: [
                        .init(color: .black.opacity(0.26), location: 0.00),
                        .init(color: .black.opacity(0.10), location: 0.22),
                        .init(color: background.opacity(0.70), location: 0.48),
                        .init(color: background.opacity(0.94), location: 0.66),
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
            Button {
                openPlayback(release)
            } label: {
                Label(release.isPlayDisabled ? "Просмотр недоступен" : "Смотреть", systemImage: release.isPlayDisabled ? "play.slash" : "play.fill")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
            }
            .buttonStyle(.borderedProminent)
            .disabled(release.isPlayDisabled)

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
                    environment.library.status(for: release.id)?.title ?? "Добавить в список",
                    systemImage: environment.library.status(for: release.id) == nil ? "plus" : "bookmark.fill"
                )
                .frame(maxWidth: .infinity)
                .padding(.vertical, 11)
            }
            .buttonStyle(.bordered)
        }
        .padding(.horizontal)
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

    /// "Продолжить с серии N" — the Android redesign shows the last watched episode as a
    /// caption under the watch button; tapping it reopens that exact episode.
    @ViewBuilder
    private func progressRow(_ release: AnimeRelease) -> some View {
        if let record = environment.library.history.first(where: { $0.release.id == release.id }),
           !release.isPlayDisabled {
            let episodeLabel = record.episode.name.isEmpty
                ? "Серия \(record.episode.position)"
                : "Серия \(record.episode.position) · \(record.episode.name)"
            let percent = record.duration > 0
                ? min(1, max(0, record.position / record.duration))
                : 0
            Button {
                openPlayback(release)
            } label: {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        Image(systemName: "play.circle.fill")
                            .font(.title3)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Продолжить просмотр").font(.subheadline.weight(.semibold))
                            Text(episodeLabel)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Spacer()
                        Text(percent > 0 ? "\(Int(percent * 100))%" : "с начала")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    if percent > 0 {
                        ProgressView(value: percent)
                            .tint(.indigo)
                    }
                }
                .padding(14)
                .frame(maxWidth: .infinity)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18))
            }
            .buttonStyle(.plain)
            .padding(.horizontal)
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
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))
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
                        Text(genre)
                            .font(.caption.weight(.medium))
                            .glassChip()
                    }
                }
                .padding(.horizontal)
            }
        }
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
                        ForEach(images, id: \.self) { image in
                            PosterImage(url: URL(string: image))
                                .frame(width: 260, height: 150)
                                .clipShape(RoundedRectangle(cornerRadius: 14))
                        }
                    }
                    .padding(.horizontal)
                }
            }
        }
    }

    private func details(_ release: AnimeRelease) -> some View {
        let rows = [
            ("Категория", release.category?.name),
            ("Статус", release.status?.name),
            ("Страна", release.country),
            ("Студия", release.studio),
            ("Режиссёр", release.director),
            ("Автор", release.author),
            ("Источник", release.source),
            ("Длительность", release.duration > 0 ? "\(release.duration) мин" : nil),
        ].filter { $0.1?.isEmpty == false }
        return VStack(spacing: 12) {
            SectionTitle(title: "О релизе")
            VStack(spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                    detailRow(row.0, row.1)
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
