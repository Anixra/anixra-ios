import SwiftUI

@Observable
@MainActor
final class NotificationsViewModel {
    enum Phase: Equatable {
        case idle, loading, loaded, empty, needsSignIn
        case failed(String)
    }

    /// The official app requests pages of 25 like every other list.
    nonisolated static let pageSize = 25
    private static let requestTimeout: Double = 30

    private(set) var entries: [NotificationEntry] = []
    private(set) var phase: Phase = .idle
    private(set) var isLoadingMore = false
    private(set) var loadMoreError: String?
    private(set) var hasMore = false
    private(set) var filter: NotificationFilter

    var hasUnread: Bool {
        entries.contains(where: \.isNew)
    }

    private var nextPage = 0
    private var generation = 0
    @ObservationIgnored private var isMarkingRead = false
    private let api: any NotificationsAPI

    init(api: any NotificationsAPI, filter: NotificationFilter = .all) {
        self.api = api
        self.filter = filter
    }

    func setFilter(_ filter: NotificationFilter) async {
        guard filter != self.filter else { return }
        self.filter = filter
        await load()
    }

    func load(refresh: Bool = false) async {
        if phase == .loading && !refresh { return }
        generation += 1
        let generation = self.generation
        let endpoints = filter.endpoints
        let api = self.api
        if !refresh { entries = [] }
        nextPage = 0
        hasMore = false
        isLoadingMore = false
        loadMoreError = nil
        phase = .loading
        do {
            let result = try await withTimeout(seconds: Self.requestTimeout) {
                try await Self.fetch(endpoints, page: 0, api: api)
            }
            guard self.generation == generation else { return }
            entries = result.items
            nextPage = 1
            hasMore = result.hasMore
            phase = entries.isEmpty ? .empty : .loaded
        } catch {
            guard self.generation == generation else { return }
            if error is CancellationError || Task.isCancelled {
                phase = entries.isEmpty ? .idle : .loaded
                return
            }
            if Self.isUnauthorized(error) {
                // A guest or an expired token: the inbox must ask to sign in,
                // never show an empty list as if there were no notifications.
                phase = .needsSignIn
                return
            }
            if Self.isForbidden(error) {
                phase = .failed("Доступ к уведомлениям запрещён для этого аккаунта.")
                return
            }
            if entries.isEmpty {
                phase = .failed(descriptiveMessage(for: error))
            } else {
                phase = .loaded
                loadMoreError = descriptiveMessage(for: error)
            }
        }
    }

    func loadMore() async {
        guard phase == .loaded, hasMore, !isLoadingMore else { return }
        let generation = self.generation
        let pageNumber = nextPage
        let endpoints = filter.endpoints
        let api = self.api
        isLoadingMore = true
        loadMoreError = nil
        do {
            let result = try await withTimeout(seconds: Self.requestTimeout) {
                try await Self.fetch(endpoints, page: pageNumber, api: api)
            }
            guard self.generation == generation else { return }
            let existing = Set(entries.map(\.id))
            let fresh = result.items.filter { !existing.contains($0.id) }
            entries.append(contentsOf: fresh)
            nextPage = pageNumber + 1
            hasMore = result.hasMore && !fresh.isEmpty
            isLoadingMore = false
        } catch {
            guard self.generation == generation else { return }
            isLoadingMore = false
            if error is CancellationError || Task.isCancelled { return }
            loadMoreError = descriptiveMessage(for: error)
        }
    }

    func markAllRead() async -> String? {
        let api = self.api
        do {
            _ = try await withTimeout(seconds: 20) {
                try await api.markNotificationsRead()
            }
            for index in entries.indices {
                entries[index].isNew = false
            }
            return nil
        } catch {
            return descriptiveMessage(for: error)
        }
    }

    func markReadSilently() async -> Bool {
        guard !isMarkingRead else { return false }
        isMarkingRead = true
        defer { isMarkingRead = false }
        let api = self.api
        do {
            _ = try await withTimeout(seconds: 20) {
                try await api.markNotificationsRead()
            }
            for index in entries.indices {
                entries[index].isNew = false
            }
            return true
        } catch {
            return false
        }
    }

    func delete(_ entry: NotificationEntry) async -> String? {
        guard let index = entries.firstIndex(where: { $0.id == entry.id }) else { return nil }
        entries.remove(at: index)
        if entries.isEmpty {
            phase = .empty
        }
        let api = self.api
        do {
            let res = try await withTimeout(seconds: 20) {
                try await api.deleteNotification(kind: entry.kind, id: entry.notificationID)
            }
            if res.code == 0 {
                return nil
            }
            entries.insert(entry, at: min(index, entries.count))
            phase = .loaded
            return "Не удалось удалить уведомление (код \(res.code))"
        } catch {
            entries.insert(entry, at: min(index, entries.count))
            phase = .loaded
            return descriptiveMessage(for: error)
        }
    }

    func clearAll() async -> String? {
        let backup = entries
        entries = []
        phase = .empty
        let api = self.api
        do {
            let res = try await withTimeout(seconds: 20) {
                try await api.deleteAllNotifications()
            }
            if res.code == 0 {
                return nil
            }
            entries = backup
            phase = backup.isEmpty ? .empty : .loaded
            return "Не удалось очистить уведомления (код \(res.code))"
        } catch {
            entries = backup
            phase = backup.isEmpty ? .empty : .loaded
            return descriptiveMessage(for: error)
        }
    }

    // MARK: - Page assembly

    /// One page of the selected filter. The comments tab merges three feeds,
    /// exactly like the official presenter; the merged page is sorted newest
    /// first and deduplicated, since one event can reach two feeds.
    nonisolated static func fetch(
        _ endpoints: [NotificationEndpoint],
        page: Int,
        api: any NotificationsAPI
    ) async throws -> (items: [NotificationEntry], hasMore: Bool) {
        var pages: [NotificationPage] = []
        try await withThrowingTaskGroup(of: NotificationPage.self) { group in
            for endpoint in endpoints {
                group.addTask { try await api.notifications(endpoint, page: page) }
            }
            for try await page in group {
                pages.append(page)
            }
        }
        let items = merged(pages.flatMap(\.content))
        let hasMore = pages.contains { $0.content.count >= pageSize }
        return (items, hasMore)
    }

    nonisolated static func merged(_ items: [NotificationEntry]) -> [NotificationEntry] {
        var seen: Set<String> = []
        return items
            .sorted { $0.timestamp > $1.timestamp }
            .filter { seen.insert($0.id).inserted }
    }

    nonisolated static func isUnauthorized(_ error: Error) -> Bool {
        if let error = error as? AnixartError {
            switch error {
            case .api(401), .httpStatus(401): return true
            default: return false
            }
        }
        return false
    }

    nonisolated static func isForbidden(_ error: Error) -> Bool {
        if let error = error as? AnixartError {
            switch error {
            case .api(403), .httpStatus(403): return true
            default: return false
            }
        }
        return false
    }
}

struct NotificationsView: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var model: NotificationsViewModel?
    @State private var article: CommunityArticle?
    @State private var authMode: AuthMode?
    @State private var confirmClearAll = false
    @State private var expandedStackIDs: Set<String> = []
    @State private var autoReadTask: Task<Void, Never>?

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                content
            }
            .padding(.bottom, 24)
        }
        .navigationTitle("Уведомления")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { toolbar }
        .task {
            if model == nil {
                model = NotificationsViewModel(api: environment.api)
                await model?.load()
                await environment.notifications.refresh()
                scheduleAutoMarkRead()
            }
        }
        .refreshable {
            await model?.load(refresh: true)
            await environment.notifications.refresh()
            scheduleAutoMarkRead()
        }
        .onDisappear {
            autoReadTask?.cancel()
            autoReadTask = nil
            if model?.hasUnread == true || environment.notifications.unread > 0 {
                Task { await markReadSilently() }
            }
        }
        .onChange(of: environment.session.isSignedIn) { _, _ in
            Task {
                await model?.load(refresh: true)
                await environment.notifications.refresh()
            }
        }
        .sheet(item: $article) { article in
            ArticleSheet(article: article)
        }
        .sheet(item: $authMode) { mode in
            AuthView(initialMode: mode).environment(environment).environment(environment.session)
        }
        .alert("Очистить все уведомления?", isPresented: $confirmClearAll) {
            Button("Очистить", role: .destructive) {
                Task { await clearAllNotifications() }
            }
            Button("Отмена", role: .cancel) {}
        } message: {
            Text("Все уведомления будут удалены без возможности восстановления.")
        }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        if let model, !model.entries.isEmpty {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    AnixraHaptics.light()
                    Task { await markAllRead() }
                } label: {
                    Image(systemName: "checkmark.circle")
                }
                .accessibilityLabel("Отметить все прочитанными")
            }
        }
        ToolbarItem(placement: .topBarTrailing) {
            Menu {
                Picker("Показывать", selection: Binding(
                    get: { model?.filter ?? .all },
                    set: { filter in
                        AnixraHaptics.chipToggle()
                        Task { await model?.setFilter(filter) }
                    }
                )) {
                    ForEach(NotificationFilter.allCases) { filter in
                        Text(filter.title).tag(filter)
                    }
                }
                if let model, !model.entries.isEmpty {
                    Divider()
                    Button(role: .destructive) {
                        AnixraHaptics.warning()
                        confirmClearAll = true
                    } label: {
                        Label("Очистить все", systemImage: "trash")
                    }
                }
                Divider()
                NavigationLink(value: AppRoute.silentSubscriptions) {
                    Label("Тихие подписки", systemImage: "bell.slash")
                }
            } label: {
                Image(systemName: "line.3.horizontal.decrease.circle")
            }
            .accessibilityLabel("Фильтр и действия")
        }
    }

    @ViewBuilder
    private var content: some View {
        if let model {
            if model.entries.isEmpty {
                switch model.phase {
                case .idle, .loading:
                    ProgressView().frame(maxWidth: .infinity, minHeight: 260)
                case .needsSignIn:
                    signInCard
                case .failed(let message):
                    ErrorRetryView(message: message) { Task { await model.load(refresh: true) } }
                        .frame(maxWidth: .infinity, minHeight: 260)
                case .empty:
                    ContentUnavailableView(
                        "Нет уведомлений",
                        systemImage: "bell.slash",
                        description: Text("Здесь появятся новые серии, ответы и заявки в друзья.")
                    )
                    .frame(maxWidth: .infinity, minHeight: 260)
                case .loaded:
                    EmptyView()
                }
            } else {
                let groups = NotificationStackBuilder.group(model.entries)
                ForEach(groups) { group in
                    let isExpanded = expandedStackIDs.contains(group.id)
                    let isLastGroup = group.id == groups.last?.id

                    row(group.primary)
                        .simultaneousGesture(TapGesture().onEnded {
                            autoReadTask?.cancel()
                            Task { await markReadSilently() }
                        })
                        .contextMenu {
                            Button(role: .destructive) {
                                Task { await deleteNotification(group.primary) }
                            } label: {
                                Label("Удалить уведомление", systemImage: "trash")
                            }
                        }
                        .onAppear {
                            if isLastGroup {
                                Task { await model.loadMore() }
                            }
                        }

                    if group.extraCount > 0 {
                        Button {
                            AnixraHaptics.chipToggle(isSelected: !isExpanded)
                            withAnimation(.snappy) {
                                if isExpanded {
                                    expandedStackIDs.remove(group.id)
                                } else {
                                    expandedStackIDs.insert(group.id)
                                }
                            }
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                                    .font(.caption2.weight(.semibold))
                                Text(isExpanded
                                    ? "Свернуть (\(group.extraCount))"
                                    : NotificationStackBuilder.stackSummaryTitle(for: group))
                                    .font(.caption.weight(.semibold))
                                if !isExpanded && group.extraEntries.contains(where: \.isUnread) {
                                    Circle()
                                        .fill(Color.accentColor)
                                        .frame(width: 6, height: 6)
                                }
                            }
                            .foregroundStyle(Color.accentColor)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Color.accentColor.opacity(0.12), in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .padding(.leading, 76)
                        .padding(.bottom, 8)

                        if isExpanded {
                            ForEach(Array(group.extraEntries)) { extra in
                                Divider().padding(.leading, 94)
                                row(extra)
                                    .padding(.leading, 18)
                                    .simultaneousGesture(TapGesture().onEnded {
                                        autoReadTask?.cancel()
                                        Task { await markReadSilently() }
                                    })
                                    .contextMenu {
                                        Button(role: .destructive) {
                                            Task { await deleteNotification(extra) }
                                        } label: {
                                            Label("Удалить уведомление", systemImage: "trash")
                                        }
                                    }
                            }
                        }
                    }

                    Divider().padding(.leading, 76)
                }
                footer(model)
            }
        } else {
            ProgressView().frame(maxWidth: .infinity, minHeight: 260)
        }
    }

    @ViewBuilder
    private func row(_ entry: NotificationEntry) -> some View {
        switch entry.payload {
        case .episode(let releaseID, _, _, _, _, _), .relatedRelease(let releaseID, _, _):
            NavigationLink(value: AppRoute.release(releaseID)) {
                NotificationRow(entry: entry)
            }
            .buttonStyle(.plain)
        case .friend(let profileID, _, _, _):
            NavigationLink(value: AppRoute.profile(profileID)) {
                NotificationRow(entry: entry)
            }
            .buttonStyle(.plain)
        case .article(let id, _, _, _, _):
            if id > 0 {
                NavigationLink(value: AppRoute.article(id)) {
                    NotificationRow(entry: entry)
                }
                .buttonStyle(.plain)
            } else {
                Button { article = entry.articleSheetModel } label: {
                    NotificationRow(entry: entry)
                }
                .buttonStyle(.plain)
            }
        case .comment(_, _, _, _, _, _, let target):
            switch target {
            case .release(let id)?:
                NavigationLink(value: AppRoute.comments(id)) {
                    NotificationRow(entry: entry)
                }
                .buttonStyle(.plain)
            case .collection(let id)?:
                NavigationLink(value: AppRoute.collection(id)) {
                    NotificationRow(entry: entry)
                }
                .buttonStyle(.plain)
            case .article(let compact)?:
                if compact.id > 0 {
                    NavigationLink(value: AppRoute.article(compact.id)) {
                        NotificationRow(entry: entry)
                    }
                    .buttonStyle(.plain)
                } else {
                    Button { article = entry.articleSheetModel } label: {
                        NotificationRow(entry: entry)
                    }
                    .buttonStyle(.plain)
                }
            case nil:
                NotificationRow(entry: entry)
            }
        }
    }

    @ViewBuilder
    private func footer(_ model: NotificationsViewModel) -> some View {
        if model.isLoadingMore {
            HStack(spacing: 8) { ProgressView(); Text("Загружаем ещё…").font(.footnote).foregroundStyle(.secondary) }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
        } else if let message = model.loadMoreError {
            VStack(spacing: 6) {
                Text(message).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                Button("Повторить") { Task { await model.loadMore() } }
                    .font(.footnote)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
        }
    }

    private var signInCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Image(systemName: "bell.badge.fill").font(.title2).foregroundStyle(Color.accentColor)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Войдите, чтобы видеть уведомления").font(.headline)
                    Text("Сервер отдаёт уведомления только аккаунту: у гостя их нет.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            HStack(spacing: 10) {
                Button { authMode = .password } label: { Text("Войти").frame(maxWidth: .infinity) }
                    .buttonStyle(.borderedProminent)
                Button { authMode = .qr } label: { Text("QR-код").frame(maxWidth: .infinity) }
                    .buttonStyle(.bordered)
            }
            .controlSize(.large)
            Button {
                Task {
                    await model?.load(refresh: true)
                    await environment.notifications.refresh()
                }
            } label: {
                Label("Проверить снова", systemImage: "arrow.clockwise")
            }
            .buttonStyle(.plain)
            .font(.footnote)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .padding(.horizontal, 16)
        .padding(.top, 16)
    }

    private func markAllRead() async {
        guard let model else { return }
        autoReadTask?.cancel()
        if let error = await model.markAllRead() {
            environment.toast.error(error)
            return
        }
        environment.notifications.clear()
        environment.toast.success("Все уведомления отмечены прочитанными")
    }

    private func scheduleAutoMarkRead() {
        autoReadTask?.cancel()
        guard model?.hasUnread == true || environment.notifications.unread > 0 else { return }
        autoReadTask = Task {
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            await markReadSilently()
        }
    }

    private func markReadSilently() async {
        guard let model, model.hasUnread || environment.notifications.unread > 0 else { return }
        if await model.markReadSilently() {
            environment.notifications.clear()
        }
    }

    private func deleteNotification(_ entry: NotificationEntry) async {
        guard let model else { return }
        let wasUnread = entry.isUnread
        if let error = await model.delete(entry) {
            environment.toast.error(error)
            return
        }
        if wasUnread {
            environment.notifications.decrementUnread()
        }
        environment.toast.show("Уведомление удалено", style: .info, icon: "trash")
    }

    private func clearAllNotifications() async {
        guard let model else { return }
        if let error = await model.clearAll() {
            environment.toast.error(error)
            return
        }
        environment.notifications.clear()
        environment.toast.success("Уведомления очищены")
    }
}

private struct NotificationRow: View {
    let entry: NotificationEntry

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            artwork
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.subheadline)
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.leading)
                if let subtitle {
                    Text(subtitle)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(3)
                        .multilineTextAlignment(.leading)
                }
                Text(Self.relative(entry.timestamp))
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
            Spacer(minLength: 0)
            if entry.isNew {
                Circle()
                    .fill(Color.accentColor)
                    .frame(width: 8, height: 8)
                    .padding(.top, 6)
                    .accessibilityLabel("Непрочитанное")
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private var artwork: some View {
        switch entry.payload {
        case .episode(_, _, let image, _, _, _), .relatedRelease(_, _, let image):
            PosterImage(url: URL(string: image))
                .frame(width: 48, height: 48)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        case .friend(_, _, let avatar, _), .comment(_, _, let avatar, _, _, _, _):
            ProfileAvatar(url: URL(string: avatar), size: 44)
        case .article(_, _, _, let avatar, _):
            ProfileAvatar(url: avatar.flatMap { URL(string: $0) }, size: 44)
        }
    }

    private var title: String {
        switch entry.payload {
        case .friend(_, let login, _, let accepted):
            accepted ? "\(login) добавил вас в друзья" : "\(login) хочет добавить вас в друзья"
        case .episode(_, _, _, let episodeName, _, _):
            "Новая серия «\(episodeName)»"
        case .relatedRelease(_, let title, _):
            "Новый релиз «\(title)»"
        case .article(_, _, let channelTitle, _, _):
            channelTitle.isEmpty ? "Новая запись" : channelTitle
        case .comment(_, let login, _, let message, let isSpoiler, let context, _):
            Self.commentTitle(
                kind: entry.kind,
                login: login,
                message: message,
                isSpoiler: isSpoiler,
                context: context
            )
        }
    }

    private var subtitle: String? {
        switch entry.payload {
        case .friend(_, _, _, _):
            nil
        case .episode(_, let releaseTitle, _, _, let dubber, let source):
            [releaseTitle, dubber, source]
                .filter { !$0.isEmpty }
                .joined(separator: " · ")
        case .relatedRelease(_, _, _):
            nil
        case .article(_, _, _, _, let document):
            Self.articlePreview(document)
        case .comment(_, _, _, _, _, let context, _):
            context.isEmpty ? nil : context
        }
    }

    private static func articlePreview(_ document: ArticlePayload) -> String {
        let text = document.plainText.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? "Нажмите, чтобы посмотреть содержимое" : String(text.prefix(180))
    }

    static func commentTitle(
        kind: NotificationKind,
        login: String,
        message: String,
        isSpoiler: Bool,
        context: String
    ) -> String {
        let body = isSpoiler
            ? "[сообщение скрыто, так как может содержать спойлер]"
            : message
        switch kind {
        case .myCollection:
            return "Новый комментарий к вашей коллекции\(context.isEmpty ? "" : " «\(context)»") от \(login): \(body)"
        case .myArticle:
            return "Новый комментарий к вашей записи\(context.isEmpty ? "" : " «\(context)»") от \(login): \(body)"
        default:
            return "Новый ответ от \(login): \(body)"
        }
    }

    @MainActor
    private static func relative(_ date: Date) -> String {
        AnixraFormatters.relativeDate(date)
    }
}

extension NotificationEntry {
    /// The article sheet needs a `CommunityArticle`; a notification carries the
    /// compact form, which holds the channel and the same block document.
    var articleSheetModel: CommunityArticle? {
        switch payload {
        case .article(let id, let channelID, let channelTitle, let channelAvatar, let document):
            return CommunityArticle(
                id: id,
                channel: FeedChannelCompact(id: channelID, title: channelTitle, avatar: channelAvatar),
                document: document
            )
        case .comment(_, _, _, _, _, _, let target):
            guard case .article(let compact)? = target else { return nil }
            return CommunityArticle(
                id: compact.id,
                channel: FeedChannelCompact(
                    id: compact.channel.id,
                    title: compact.channel.title,
                    avatar: compact.channel.avatar
                ),
                document: compact.payload
            )
        default:
            return nil
        }
    }
}
