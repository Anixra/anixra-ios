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
    @Environment(\.dismiss) private var dismiss
    @State private var model: ReleaseDetailViewModel?
    @State private var selection: PlaybackSelectionViewModel?
    @State private var showSelection = false
    @State private var playerItem: PlaybackItem?
    @State private var descriptionExpanded = false
    @State private var titleExpanded = false
    @State private var bookmarkError: String?
    @State private var pendingPlayback: PlaybackItem?

    var body: some View {
        ZStack {
            Color(uiColor: .systemBackground).ignoresSafeArea()
            if let release = model?.release {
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
            guard model == nil else { return }
            model = ReleaseDetailViewModel(releaseID: releaseID, api: environment.api)
            await model?.load()
        }
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .toolbarBackground(.hidden, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button { dismiss() } label: {
                    Image(systemName: "chevron.left")
                        .font(.body.weight(.semibold))
                        .padding(9)
                        .background(.ultraThinMaterial, in: Circle())
                }
                .accessibilityLabel("Назад")
            }
        }
        .sheet(isPresented: $showSelection, onDismiss: {
            selection = nil
            if let pending = pendingPlayback {
                pendingPlayback = nil
                playerItem = pending
            }
        }) {
            if let selection {
                PlaybackSelectionView(
                    model: selection,
                    onPlay: { item in
                        pendingPlayback = item
                        showSelection = false
                        Task { await environment.recordHistory(release: item.release, episode: item.episode) }
                    }
                )
            }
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

    private func hero(_ release: AnimeRelease) -> some View {
        ZStack(alignment: .bottom) {
            PosterImage(url: release.imageURL)
                .frame(height: 370)
                .blur(radius: 18)
                .overlay {
                    LinearGradient(
                        colors: [.black.opacity(0.08), Color(uiColor: .systemBackground).opacity(0.2), Color(uiColor: .systemBackground)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                }
            VStack(spacing: 16) {
                PosterImage(url: release.imageURL)
                    .frame(width: 200, height: 300)
                    .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 28, style: .continuous)
                            .stroke(.white.opacity(0.16))
                    }
                    .shadow(radius: 24, y: 12)
                VStack(spacing: 7) {
                    Text(release.title)
                        .font(.title2.weight(.bold))
                        .multilineTextAlignment(.center)
                        .lineLimit(3)
                    // The Android redesign hides the original title behind a tap so the
                    // poster stays the focus; the same affordance keeps the hero compact.
                    if !release.titleOriginal.isEmpty, release.titleOriginal != release.title {
                        Button {
                            withAnimation(.spring(response: 0.32, dampingFraction: 0.9)) {
                                titleExpanded.toggle()
                            }
                        } label: {
                            VStack(spacing: 4) {
                                Text(release.titleOriginal)
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                                    .multilineTextAlignment(.center)
                                    .lineLimit(titleExpanded ? nil : 1)
                                if !titleExpanded {
                                    Image(systemName: "chevron.down")
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(.tertiary)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                    }
                    if titleExpanded, let alt = release.titleAlt, !alt.isEmpty, alt != release.title {
                        Text(alt)
                            .font(.footnote)
                            .foregroundStyle(.tertiary)
                            .multilineTextAlignment(.center)
                    }
                }
                .padding(.horizontal)
            }
        }
        .frame(height: 510)
        .ignoresSafeArea(edges: .top)
    }

    private func facts(_ release: AnimeRelease) -> some View {
        let episodes: String
        if let released = release.episodesReleased {
            if let total = release.episodesTotal {
                episodes = "\(released)/\(total)"
            } else {
                episodes = "\(released)"
            }
        } else {
            episodes = "—"
        }
        return HStack(spacing: 0) {
            fact(value: release.grade > 0 ? release.grade.formatted(.number.precision(.fractionLength(1))) : "—", label: "Рейтинг", systemImage: "star.fill")
            fact(value: episodes, label: "Серии", systemImage: nil)
            fact(value: release.year ?? "—", label: "Год", systemImage: nil)
        }
        .padding(.horizontal)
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
                guard !release.isPlayDisabled else { return }
                selection = PlaybackSelectionViewModel(release: release, api: environment.api, library: environment.library)
                showSelection = true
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
                selection = PlaybackSelectionViewModel(release: release, api: environment.api, library: environment.library)
                showSelection = true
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

    @ViewBuilder
    private func screenshots(_ release: AnimeRelease) -> some View {
        let images = release.screenshotImages.isEmpty ? release.screenshotAnimations : release.screenshotImages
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
        VStack(spacing: 12) {
            SectionTitle(title: "О релизе")
            VStack(spacing: 0) {
                detailRow("Категория", release.category?.name)
                detailRow("Статус", release.status?.name)
                detailRow("Страна", release.country)
                detailRow("Студия", release.studio)
                detailRow("Режиссёр", release.director)
                detailRow("Автор", release.author)
                detailRow("Источник", release.source)
                detailRow("Длительность", release.duration > 0 ? "\(release.duration) мин" : nil)
            }
            .padding(.horizontal)
        }
    }

    @ViewBuilder
    private func detailRow(_ label: String, _ value: String?) -> some View {
        if let value, !value.isEmpty {
            LabeledContent(label, value: value)
                .padding(.vertical, 10)
            Divider()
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
