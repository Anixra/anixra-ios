import PhotosUI
import SwiftUI
import UIKit

@Observable
@MainActor
final class CollectionDetailViewModel {
    enum Phase: Equatable {
        case idle
        case loading
        case loaded
        case empty
        case failed(String)
    }

    static let pageSize = 25
    private static let requestTimeout: Double = 30

    let collectionID: Int
    private(set) var detail: CollectionDetail?
    private(set) var releases: [AnimeRelease] = []
    private(set) var phase: Phase = .idle
    private(set) var isLoadingMore = false
    private(set) var loadMoreError: String?
    private(set) var isTogglingFavorite = false
    var actionMessage: String?

    private var nextPage = 0
    private(set) var hasMore = false
    private var totalCount = 0
    private var generation = 0

    private let api: any CollectionAPI

    init(api: any CollectionAPI, collectionID: Int) {
        self.api = api
        self.collectionID = collectionID
    }

    func load(refresh: Bool = false) async {
        if phase == .loading && !refresh { return }
        // `.task` re-fires on navigation pop; never wipe what is already shown.
        if !refresh, phase == .loaded || phase == .empty { return }
        generation += 1
        let generation = self.generation
        let id = collectionID
        if !refresh { releases = [] }
        nextPage = 0
        hasMore = false
        totalCount = 0
        isLoadingMore = false
        loadMoreError = nil
        phase = .loading
        let api = self.api
        do {
            let response = try await withTimeout(seconds: Self.requestTimeout) {
                try await api.collection(id: id)
            }
            guard self.generation == generation else { return }
            guard let loaded = response.collection else {
                phase = .failed("Сервер не вернул коллекцию")
                return
            }
            detail = loaded
            totalCount = loaded.releaseCount
            let page = try await withTimeout(seconds: Self.requestTimeout) {
                try await api.collectionReleases(id: id, page: 0)
            }
            guard self.generation == generation else { return }
            let unique = HomeViewModel.unique(page.content)
            releases = unique
            nextPage = 1
            if page.totalCount > 0 { totalCount = page.totalCount }
            hasMore = Self.hasMore(received: page.content.count, added: unique.count, loaded: unique.count, totalCount: totalCount)
            phase = unique.isEmpty && totalCount == 0 ? .empty : .loaded
        } catch {
            guard self.generation == generation else { return }
            if error is CancellationError || Task.isCancelled {
                phase = releases.isEmpty && detail == nil ? .idle : .loaded
                return
            }
            if !releases.isEmpty || detail != nil {
                phase = .loaded
                loadMoreError = descriptiveMessage(for: error)
            } else {
                phase = .failed(descriptiveMessage(for: error))
            }
        }
    }

    func loadMore() async {
        guard phase == .loaded, hasMore, !isLoadingMore else { return }
        let generation = self.generation
        let pageNumber = nextPage
        let id = collectionID
        isLoadingMore = true
        loadMoreError = nil
        let api = self.api
        do {
            let page = try await withTimeout(seconds: Self.requestTimeout) {
                try await api.collectionReleases(id: id, page: pageNumber)
            }
            guard self.generation == generation else { return }
            let existing = Set(releases.map(\.id))
            let fresh = page.content.filter { !existing.contains($0.id) }
            releases.append(contentsOf: fresh)
            nextPage = pageNumber + 1
            if page.totalCount > 0 { totalCount = page.totalCount }
            hasMore = Self.hasMore(received: page.content.count, added: fresh.count, loaded: releases.count, totalCount: totalCount)
            isLoadingMore = false
        } catch {
            guard self.generation == generation else { return }
            isLoadingMore = false
            if error is CancellationError || Task.isCancelled { return }
            loadMoreError = descriptiveMessage(for: error)
        }
    }

    func toggleFavorite(client: AnixartAPIClient) async {
        guard var current = detail, !isTogglingFavorite else { return }
        let wasFavorite = current.isFavorite
        let oldCount = current.favoritesCount
        isTogglingFavorite = true
        actionMessage = nil
        current.isFavorite = !wasFavorite
        current.favoritesCount = max(0, oldCount + (wasFavorite ? -1 : 1))
        detail = current
        defer { isTogglingFavorite = false }

        do {
            let result: APIResult
            if wasFavorite {
                result = try await client.deleteFavoriteCollection(collectionId: collectionID)
            } else {
                result = try await client.addFavoriteCollection(collectionId: collectionID)
            }
            if result.code != 0 {
                var reverted = detail ?? current
                reverted.isFavorite = wasFavorite
                reverted.favoritesCount = oldCount
                detail = reverted
                actionMessage = "Не удалось обновить избранное"
            }
        } catch {
            var reverted = detail ?? current
            reverted.isFavorite = wasFavorite
            reverted.favoritesCount = oldCount
            detail = reverted
            actionMessage = descriptiveMessage(for: error)
        }
    }

    func adjustCommentCount(delta: Int) {
        guard var current = detail else { return }
        current.commentCount = max(0, current.commentCount + delta)
        detail = current
    }

    func updateCoverURL(_ url: String) {
        guard var current = detail else { return }
        current.image = url
        detail = current
    }

    func removeRelease(_ release: AnimeRelease, client: AnixartAPIClient) async -> String? {
        guard let idx = releases.firstIndex(where: { $0.id == release.id }) else { return nil }
        let removed = releases.remove(at: idx)
        var oldCount = 0
        if var current = detail {
            oldCount = current.releaseCount
            current.releaseCount = max(0, oldCount - 1)
            detail = current
        }
        if releases.isEmpty { phase = .empty }

        do {
            let res = try await client.removeReleaseFromCollection(collectionId: collectionID, releaseId: release.id)
            if res.code == 0 {
                return nil
            }
            releases.insert(removed, at: min(idx, releases.count))
            if var current = detail {
                current.releaseCount = oldCount
                detail = current
            }
            phase = .loaded
            return "Не удалось удалить релиз из коллекции (код \(res.code))."
        } catch {
            releases.insert(removed, at: min(idx, releases.count))
            if var current = detail {
                current.releaseCount = oldCount
                detail = current
            }
            phase = .loaded
            return descriptiveMessage(for: error)
        }
    }

    static func hasMore(received: Int, added: Int, loaded: Int, totalCount: Int) -> Bool {
        guard received == pageSize, added > 0 else { return false }
        if totalCount > 0 && loaded >= totalCount { return false }
        return true
    }
}

/// Full collection screen, pushed by `AppRoute.collection(id)`.
/// Mirrors official Android `CollectionFragment`: cover, metadata, creator,
/// interactive Favorite/Save, Comments, Share, and Random Release actions,
/// plus paged releases grid.
struct CollectionDetailView: View {
    let collectionID: Int
    var previewTitle = ""
    var previewDetails = ""
    var previewImage: URL? = nil

    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss
    @State private var model: CollectionDetailViewModel?
    @State private var showsComments = false
    @State private var showsAuth = false
    @State private var showsEdit = false
    @State private var showsDeleteAlert = false
    @State private var showsCoverPicker = false
    @State private var pickedCoverItem: PhotosPickerItem?
    @State private var isUploadingCover = false
    @State private var isDeleting = false
    @State private var isPickingRandom = false
    @State private var showsReport = false

    private var shareURL: URL {
        URL(string: "https://anixart.tv/collection/\(collectionID)")!
    }

    private var isOwnCollection: Bool {
        guard environment.session.isSignedIn,
              let myID = environment.session.profile?.id,
              let creatorID = model?.detail?.creator?.id else { return false }
        return myID == creatorID
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 18) {
                header
                content
            }
            .padding(.bottom, 24)
        }
        .scrollEdgeEffectStyle(.soft, for: .top)
        .refreshable { await model?.load(refresh: true) }
        .task {
            if model == nil {
                model = CollectionDetailViewModel(api: environment.api, collectionID: collectionID)
            }
            await model?.load()
        }
        .navigationTitle("Коллекция")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                ShareLink(item: shareURL) {
                    Image(systemName: "square.and.arrow.up")
                }
                .accessibilityLabel("Поделиться коллекцией")
            }
            if isOwnCollection {
                ToolbarItem(placement: .topBarTrailing) {
                    ownCollectionMenu
                }
            } else if environment.session.isSignedIn {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button(role: .destructive) {
                            showsReport = true
                        } label: {
                            Label("Пожаловаться на коллекцию", systemImage: "exclamationmark.triangle")
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                    .accessibilityLabel("Действия с коллекцией")
                }
            }
        }
        .photosPicker(isPresented: $showsCoverPicker, selection: $pickedCoverItem, matching: .images)
        .onChange(of: pickedCoverItem) { _, item in
            guard let item else { return }
            Task { await uploadCover(item: item) }
        }
        .alert("Удалить коллекцию?", isPresented: $showsDeleteAlert) {
            Button("Удалить", role: .destructive) {
                Task { await deleteCollection() }
            }
            Button("Отмена", role: .cancel) {}
        } message: {
            Text("Коллекция «\(model?.detail?.title ?? previewTitle)» будет удалена без возможности восстановления.")
        }
        .sheet(isPresented: $showsEdit) {
            if let detail = model?.detail {
                EditCollectionSheet(
                    collection: detail,
                    initialReleases: model?.releases ?? []
                ) {
                    Task { await model?.load(refresh: true) }
                }
                .environment(environment)
            }
        }
        .sheet(isPresented: $showsComments) {
            CollectionCommentsSheet(
                collectionID: collectionID,
                collectionTitle: model?.detail?.title ?? previewTitle
            ) { delta in
                model?.adjustCommentCount(delta: delta)
            }
            .environment(environment)
        }
        .sheet(isPresented: $showsAuth) {
            AuthView(initialMode: .password)
                .environment(environment)
                .environment(environment.session)
        }
        .sheet(isPresented: $showsReport) {
            CollectionReportSheet(
                collectionID: collectionID,
                collectionTitle: model?.detail?.title ?? previewTitle
            )
            .environment(environment)
        }
    }

    private var ownCollectionMenu: some View {
        Menu {
            Button {
                AnixraHaptics.sheetPresent()
                showsEdit = true
            } label: {
                Label("Редактировать", systemImage: "pencil")
            }

            Button {
                showsCoverPicker = true
            } label: {
                Label(isUploadingCover ? "Загружаем обложку…" : "Изменить обложку", systemImage: "photo")
            }
            .disabled(isUploadingCover)

            Divider()

            Button(role: .destructive) {
                AnixraHaptics.warning()
                showsDeleteAlert = true
            } label: {
                Label("Удалить коллекцию", systemImage: "trash")
            }
            .disabled(isDeleting)
        } label: {
            Image(systemName: "ellipsis.circle")
        }
        .accessibilityLabel("Управление коллекцией")
    }

    private func uploadCover(item: PhotosPickerItem) async {
        defer { pickedCoverItem = nil }
        guard let raw = try? await item.loadTransferable(type: Data.self),
              let image = UIImage(data: raw),
              let jpeg = image.jpegData(compressionQuality: 0.85) else {
            environment.toast.error("Не удалось прочитать изображение")
            return
        }
        isUploadingCover = true
        defer { isUploadingCover = false }
        do {
            let response = try await environment.api.editCollectionImage(collectionId: collectionID, imageData: jpeg)
            if response.code == 0 {
                if let url = response.url, !url.isEmpty {
                    model?.updateCoverURL(url)
                } else {
                    await model?.load(refresh: true)
                }
                AnixraHaptics.success()
                environment.toast.success("Обложка обновлена")
            } else {
                environment.toast.error("Не удалось обновить обложку (код \(response.code))")
            }
        } catch {
            environment.toast.error(descriptiveMessage(for: error))
        }
    }

    private func deleteCollection() async {
        guard !isDeleting else { return }
        isDeleting = true
        defer { isDeleting = false }
        do {
            let res = try await environment.api.deleteCollection(id: collectionID)
            if res.code == 0 {
                AnixraHaptics.success()
                environment.toast.show("Коллекция удалена", style: .info, icon: "trash")
                dismiss()
            } else {
                environment.toast.error(CollectionDeleteErrorMapper.message(for: res.code))
            }
        } catch {
            environment.toast.error(descriptiveMessage(for: error))
        }
    }

    private func removeRelease(_ release: AnimeRelease, from model: CollectionDetailViewModel) async {
        if let error = await model.removeRelease(release, client: environment.api) {
            environment.toast.error(error)
        } else {
            AnixraHaptics.voteClear()
            environment.toast.show("Убрано из коллекции", style: .info, icon: "minus.circle")
        }
    }

    private func openRandomCollectionRelease(_ model: CollectionDetailViewModel) async {
        guard !isPickingRandom else { return }
        AnixraHaptics.dockRandomRoll()
        isPickingRandom = true
        defer { isPickingRandom = false }
        if let pick = try? await environment.api.randomCollectionRelease(collectionId: collectionID) {
            environment.router.push(.release(pick.id))
        } else if let fallback = model.releases.randomElement() {
            environment.router.push(.release(fallback.id))
        }
    }

    private var header: some View {
        let detail = model?.detail
        return VStack(alignment: .leading, spacing: 14) {
            Color.clear
                .aspectRatio(16.0 / 9.0, contentMode: .fit)
                .overlay { PosterImage(url: detail?.imageURL ?? previewImage) }
                .overlay {
                    LinearGradient(colors: [.clear, .black.opacity(0.55)], startPoint: .center, endPoint: .bottom)
                        .allowsHitTesting(false)
                }
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))

            VStack(alignment: .leading, spacing: 6) {
                Text(detail?.title ?? previewTitle)
                    .font(.title2.weight(.bold))

                if let detail {
                    HStack(spacing: 12) {
                        Label("\(detail.releaseCount) тайтлов", systemImage: "square.stack")
                        if detail.isPrivate {
                            Label("Приватная", systemImage: "lock.fill")
                        }
                    }
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                }
            }

            if let creator = detail?.creator {
                NavigationLink(value: AppRoute.profile(creator.id)) {
                    HStack(spacing: 8) {
                        ProfileAvatar(url: creator.avatarURL, size: 28)
                        Text(creator.login)
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                        Image(systemName: "chevron.right")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                }
                .buttonStyle(.plain)
            }

            if let detail {
                actionTilesRow(detail: detail)
            }

            if let model, !model.releases.isEmpty {
                Button {
                    Task { await openRandomCollectionRelease(model) }
                } label: {
                    HStack(spacing: 8) {
                        if isPickingRandom {
                            ProgressView()
                                .controlSize(.small)
                                .tint(.white)
                        } else {
                            Image(systemName: "dice.fill")
                        }
                        Text("Случайный релиз из коллекции")
                    }
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 11)
                }
                .disabled(isPickingRandom)
                .buttonStyle(.borderedProminent)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }

            if let message = model?.actionMessage {
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(.red)
            }

            let details = detail?.details ?? previewDetails
            if !details.isEmpty {
                Text(details)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 16)
    }

    private func actionTilesRow(detail: CollectionDetail) -> some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 10), count: 3)
        return LazyVGrid(columns: columns, spacing: 10) {
            Button {
                guard environment.session.isSignedIn else {
                    showsAuth = true
                    return
                }
                Task { await model?.toggleFavorite(client: environment.api) }
            } label: {
                VStack(spacing: 5) {
                    Image(systemName: detail.isFavorite ? "bookmark.fill" : "bookmark")
                        .font(.headline)
                        .foregroundStyle(detail.isFavorite ? Color.accentColor : .primary)
                    Text(detail.favoritesCount > 0 ? detail.favoritesCount.formatted() : (detail.isFavorite ? "Сохранено" : "Сохранить"))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(detail.isFavorite ? Color.accentColor : .secondary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .anixraCardSurface(cornerRadius: 14)
            }
            .buttonStyle(.plain)
            .disabled(model?.isTogglingFavorite == true)

            Button {
                showsComments = true
            } label: {
                VStack(spacing: 5) {
                    Image(systemName: "bubble.left.and.bubble.right")
                        .font(.headline)
                        .foregroundStyle(.primary)
                    Text(detail.commentCount > 0 ? detail.commentCount.formatted() : "Комментарии")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .anixraCardSurface(cornerRadius: 14)
            }
            .buttonStyle(.plain)

            ShareLink(item: shareURL) {
                VStack(spacing: 5) {
                    Image(systemName: "square.and.arrow.up")
                        .font(.headline)
                        .foregroundStyle(.primary)
                    Text("Поделиться")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .anixraCardSurface(cornerRadius: 14)
            }
            .buttonStyle(.plain)
        }
    }

    @ViewBuilder
    private var content: some View {
        if let model {
            if model.releases.isEmpty {
                switch model.phase {
                case .idle, .loading:
                    loadingRow
                case .failed(let message):
                    ErrorRetryView(message: message) { Task { await model.load(refresh: true) } }
                case .empty:
                    ContentUnavailableView("Коллекция пуста", systemImage: "square.stack", description: Text("В этой коллекции пока нет тайтлов"))
                        .frame(maxWidth: .infinity, minHeight: 220)
                case .loaded:
                    EmptyView()
                }
            } else if isOwnCollection {
                OwnCollectionReleaseGrid(releases: model.releases) { release in
                    Task { await removeRelease(release, from: model) }
                }
                footer(model)
            } else {
                ReleaseGrid(releases: model.releases)
                footer(model)
            }
        } else {
            loadingRow
        }
    }

    private var loadingRow: some View {
        VStack(spacing: 12) {
            ProgressView()
            Text("Загрузка коллекции…")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, minHeight: 220)
    }

    @ViewBuilder
    private func footer(_ model: CollectionDetailViewModel) -> some View {
        if model.isLoadingMore {
            HStack(spacing: 10) {
                ProgressView()
                Text("Загружаем ещё…")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
        } else if let message = model.loadMoreError {
            VStack(spacing: 8) {
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                Button("Повторить") { Task { await model.loadMore() } }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
        } else if model.hasMore {
            Color.clear
                .frame(height: 1)
                .onAppear { Task { await model.loadMore() } }
        }
    }
}

private struct OwnCollectionReleaseGrid: View {
    let releases: [AnimeRelease]
    let onRemove: (AnimeRelease) -> Void

    private let columns = [
        GridItem(.adaptive(minimum: 150, maximum: 220), spacing: 14, alignment: .top)
    ]

    var body: some View {
        LazyVGrid(columns: columns, alignment: .leading, spacing: 16) {
            ForEach(releases) { release in
                ReleaseCard(release: release)
                    .id(release.id)
                    .contextMenu {
                        Button(role: .destructive) {
                            onRemove(release)
                        } label: {
                            Label("Удалить из коллекции", systemImage: "trash")
                        }
                    }
            }
        }
        .padding(.horizontal, 16)
    }
}

// MARK: - Collection Comments Sheet (CollectionCommentApi)

private struct CollectionCommentsSheet: View {
    enum SortOrder: Int, CaseIterable, Identifiable {
        case newest = 1
        case oldest = 2
        case popular = 3

        var id: Int { rawValue }
        var title: String {
            switch self {
            case .newest: "Новые"
            case .oldest: "Старые"
            case .popular: "Популярные"
            }
        }
    }

    let collectionID: Int
    let collectionTitle: String
    let onCountDelta: (Int) -> Void

    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss
    @State private var comments: [ReleaseComment] = []
    @State private var totalCount = 0
    @State private var nextPage = 0
    @State private var hasMore = false
    @State private var isLoading = false
    @State private var isLoadingMore = false
    @State private var sort: SortOrder = .newest
    @State private var errorMessage: String?

    @State private var draft = ""
    @State private var isSpoiler = false
    @State private var isSending = false
    @State private var replyTo: ReleaseComment?
    @State private var revealedSpoilers: Set<Int> = []
    @State private var showsAuth = false

    private var trimmedDraft: String {
        draft.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if comments.isEmpty && isLoading {
                    ProgressView("Загрузка комментариев…")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let errorMessage, comments.isEmpty {
                    ErrorRetryView(message: errorMessage) {
                        Task { await load(refresh: true) }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if comments.isEmpty {
                    ContentUnavailableView(
                        "Комментариев пока нет",
                        systemImage: "bubble.left.and.bubble.right",
                        description: Text("Станьте первым, кто обсудит эту коллекцию")
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 12) {
                            ForEach(comments) { comment in
                                commentRow(comment)
                            }
                            if isLoadingMore {
                                ProgressView()
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 10)
                            } else if hasMore {
                                Color.clear
                                    .frame(height: 1)
                                    .task(id: nextPage) {
                                        await loadMore()
                                    }
                            }
                        }
                        .padding(16)
                    }
                    .refreshable { await load(refresh: true) }
                }

                Divider()
                composerBar
            }
            .navigationTitle(totalCount > 0 ? "Комментарии (\(totalCount))" : "Комментарии")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Закрыть") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Picker("Сортировка", selection: $sort) {
                            ForEach(SortOrder.allCases) { item in
                                Text(item.title).tag(item)
                            }
                        }
                    } label: {
                        Image(systemName: "arrow.up.arrow.down")
                    }
                    .accessibilityLabel("Сортировка комментариев")
                }
            }
            .onChange(of: sort) { _, _ in
                Task { await load(refresh: true) }
            }
            .task {
                await load(refresh: false)
            }
            .sheet(isPresented: $showsAuth) {
                AuthView(initialMode: .password)
                    .environment(environment)
                    .environment(environment.session)
            }
        }
    }

    private func commentRow(_ comment: ReleaseComment) -> some View {
        let isOwn = comment.profile?.id != nil && comment.profile?.id == environment.session.profile?.id
        let isHiddenSpoiler = comment.isSpoiler && !revealedSpoilers.contains(comment.id)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                ProfileAvatar(url: comment.profile?.avatarURL, size: 30)
                VStack(alignment: .leading, spacing: 1) {
                    Text(comment.profile?.login ?? "Пользователь")
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                    Text(AnixraFormatters.relativeDate(unixSeconds: comment.timestamp))
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
                Spacer()
                if isOwn {
                    Button(role: .destructive) {
                        Task { await deleteComment(comment) }
                    } label: {
                        Image(systemName: "trash")
                            .font(.caption)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                }
            }

            if isHiddenSpoiler {
                Button {
                    withAnimation(.snappy) {
                        _ = revealedSpoilers.insert(comment.id)
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "eye.slash.fill")
                        Text("Спойлер · нажмите, чтобы открыть")
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.orange)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(.plain)
            } else {
                Text(comment.message)
                    .font(.subheadline)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack(spacing: 14) {
                Button("Ответить") {
                    guard environment.session.isSignedIn else {
                        showsAuth = true
                        return
                    }
                    replyTo = comment
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

                Spacer()

                HStack(spacing: 8) {
                    Button {
                        Task { await vote(comment, direction: 1) }
                    } label: {
                        Image(systemName: "chevron.down")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(comment.vote == 1 ? .red : .secondary)
                    }
                    .buttonStyle(.plain)

                    Text("\(comment.voteCount)")
                        .font(.caption.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(comment.voteCount > 0 ? .green : (comment.voteCount < 0 ? .red : .secondary))

                    Button {
                        Task { await vote(comment, direction: 2) }
                    } label: {
                        Image(systemName: "chevron.up")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(comment.vote == 2 ? .green : .secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(12)
        .anixraCardSurface(cornerRadius: 14)
    }

    private var composerBar: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let replyTo {
                HStack(spacing: 6) {
                    Text("Ответ для \(replyTo.profile?.login ?? "пользователя")")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button {
                        self.replyTo = nil
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                    }
                    .buttonStyle(.plain)
                }
            }

            HStack(spacing: 8) {
                TextField("Ваш комментарий…", text: $draft, axis: .vertical)
                    .lineLimit(1...4)
                    .textFieldStyle(.plain)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .background(Color(uiColor: .secondarySystemFill), in: RoundedRectangle(cornerRadius: 14, style: .continuous))

                Button {
                    Task { await sendComment() }
                } label: {
                    if isSending {
                        ProgressView()
                            .frame(width: 34, height: 34)
                    } else {
                        Image(systemName: "arrow.up.circle.fill")
                            .font(.title2)
                            .foregroundStyle(trimmedDraft.isEmpty ? Color.secondary.opacity(0.4) : Color.accentColor)
                    }
                }
                .buttonStyle(.plain)
                .disabled(trimmedDraft.isEmpty || isSending)
            }

            HStack(spacing: 8) {
                Button {
                    isSpoiler.toggle()
                } label: {
                    Label("Спойлер", systemImage: isSpoiler ? "eye.slash.fill" : "eye.slash")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(isSpoiler ? .orange : .secondary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(
                            (isSpoiler ? Color.orange.opacity(0.16) : Color(uiColor: .secondarySystemFill)),
                            in: Capsule()
                        )
                }
                .buttonStyle(.plain)
                Spacer()
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(.bar)
    }

    private func load(refresh: Bool) async {
        guard !isLoading else { return }
        if !refresh && !comments.isEmpty { return }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            let page = try await environment.api.collectionComments(
                collectionId: collectionID,
                page: 0,
                sort: sort.rawValue
            )
            comments = page.content.filter { !$0.isDeleted }
            totalCount = page.totalCount > 0 ? page.totalCount : comments.count
            nextPage = 1
            hasMore = page.content.count >= 25
        } catch {
            if !(error is CancellationError) {
                errorMessage = descriptiveMessage(for: error)
            }
        }
    }

    private func loadMore() async {
        guard hasMore, !isLoading, !isLoadingMore else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }
        let pageNumber = nextPage
        do {
            let page = try await environment.api.collectionComments(
                collectionId: collectionID,
                page: pageNumber,
                sort: sort.rawValue
            )
            let existing = Set(comments.map(\.id))
            let fresh = page.content.filter { !$0.isDeleted && !existing.contains($0.id) }
            comments.append(contentsOf: fresh)
            nextPage = pageNumber + 1
            hasMore = page.content.count >= 25 && !fresh.isEmpty
        } catch {
            hasMore = false
        }
    }

    private func sendComment() async {
        guard environment.session.isSignedIn else {
            showsAuth = true
            return
        }
        let text = trimmedDraft
        guard !text.isEmpty, !isSending else { return }
        isSending = true
        defer { isSending = false }
        do {
            let req = CommentAddRequest(
                parentCommentId: replyTo?.id,
                replyToProfileId: replyTo?.profile?.id,
                message: text,
                spoiler: isSpoiler
            )
            let response = try await environment.api.addCollectionComment(collectionId: collectionID, request: req)
            if let created = response.comment {
                comments.insert(created, at: 0)
            } else {
                await load(refresh: true)
            }
            draft = ""
            isSpoiler = false
            replyTo = nil
            totalCount += 1
            onCountDelta(1)
        } catch {
            errorMessage = descriptiveMessage(for: error)
        }
    }

    private func deleteComment(_ comment: ReleaseComment) async {
        do {
            let res = try await environment.api.deleteCollectionComment(commentId: comment.id)
            if res.code == 0 {
                comments.removeAll { $0.id == comment.id }
                totalCount = max(0, totalCount - 1)
                onCountDelta(-1)
            }
        } catch {
            errorMessage = descriptiveMessage(for: error)
        }
    }

    private func vote(_ comment: ReleaseComment, direction: Int) async {
        guard environment.session.isSignedIn else {
            showsAuth = true
            return
        }
        guard let idx = comments.firstIndex(where: { $0.id == comment.id }) else { return }
        let current = comments[idx]
        let newVote = current.vote == direction ? 0 : direction
        let oldScore: Int = current.vote == 2 ? 1 : (current.vote == 1 ? -1 : 0)
        let newScore: Int = newVote == 2 ? 1 : (newVote == 1 ? -1 : 0)
        comments[idx].vote = newVote
        comments[idx].voteCount += (newScore - oldScore)
        do {
            _ = try await environment.api.voteCollectionComment(commentId: comment.id, vote: newVote)
        } catch {
            comments[idx] = current
        }
    }
}
