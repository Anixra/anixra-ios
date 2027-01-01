import BackgroundTasks
import Foundation
@preconcurrency import UserNotifications

/// Persisted inside `<container>/Anixra/background/notifications_state.json`.
struct BackgroundNotificationState: Codable, Equatable, Sendable {
    var lastNotifiedUnreadCount: Int = 0
    var lastCheckedAt: Date? = nil
    var lastDeliveredIDs: [String] = []

    private static let maxDeliveredIDs = 60

    init(
        lastNotifiedUnreadCount: Int = 0,
        lastCheckedAt: Date? = nil,
        lastDeliveredIDs: [String] = []
    ) {
        self.lastNotifiedUnreadCount = lastNotifiedUnreadCount
        self.lastCheckedAt = lastCheckedAt
        self.lastDeliveredIDs = lastDeliveredIDs
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        lastNotifiedUnreadCount = try c.decodeIfPresent(Int.self, forKey: .lastNotifiedUnreadCount) ?? 0
        lastCheckedAt = try c.decodeIfPresent(Date.self, forKey: .lastCheckedAt)
        lastDeliveredIDs = try c.decodeIfPresent([String].self, forKey: .lastDeliveredIDs) ?? []
    }

    /// Returns the unread count to alert when it increased since the last check;
    /// resets cleanly when unread drops to 0.
    mutating func evaluate(unreadCount: Int, now: Date = Date()) -> Int? {
        let clamped = max(0, unreadCount)
        lastCheckedAt = now
        if clamped == 0 {
            lastNotifiedUnreadCount = 0
            lastDeliveredIDs = []
            return nil
        }
        if clamped > lastNotifiedUnreadCount {
            lastNotifiedUnreadCount = clamped
            return clamped
        }
        lastNotifiedUnreadCount = clamped
        return nil
    }

    /// Picks up to `limit` newest unread entries not yet delivered as local banners
    /// and records all newly seen unread IDs (capped to the last 60) so older items
    /// are not re-sent on the next refresh cycle.
    mutating func selectNewEntries(from entries: [NotificationEntry], limit: Int = 5) -> [NotificationEntry] {
        guard limit > 0 else { return [] }
        let seen = Set(lastDeliveredIDs)
        let unseen = entries
            .filter { $0.isNew && !seen.contains($0.id) }
            .sorted { $0.timestamp > $1.timestamp }
        guard !unseen.isEmpty else { return [] }

        for entry in unseen {
            lastDeliveredIDs.append(entry.id)
        }
        if lastDeliveredIDs.count > Self.maxDeliveredIDs {
            lastDeliveredIDs = Array(lastDeliveredIDs.suffix(Self.maxDeliveredIDs))
        }
        return Array(unseen.prefix(limit))
    }
}

/// Pure representation of a rich local notification built from `NotificationEntry`.
struct BackgroundNotificationDescriptor: Sendable, Equatable {
    var identifier: String
    var title: String
    var subtitle: String?
    var body: String
    var imageURL: URL?
    var threadIdentifier: String
    var route: AppRoute
}

enum BackgroundNotificationFormatter {
    nonisolated static func format(_ entry: NotificationEntry) -> BackgroundNotificationDescriptor {
        let identifier = "anixra.entry.\(entry.id)"
        switch entry.payload {
        case .episode(let releaseID, let releaseTitle, let image, let episodeName, let dubber, let source):
            let subtitleParts = [episodeName, dubber]
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            let trimmedSource = source.trimmingCharacters(in: .whitespacesAndNewlines)
            return BackgroundNotificationDescriptor(
                identifier: identifier,
                title: releaseTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    ? "Новая серия"
                    : releaseTitle.trimmingCharacters(in: .whitespacesAndNewlines),
                subtitle: subtitleParts.isEmpty ? nil : subtitleParts.joined(separator: " · "),
                body: trimmedSource.isEmpty ? "Вышла новая серия" : "Вышла новая серия · \(trimmedSource)",
                imageURL: validURL(from: image),
                threadIdentifier: "anixra.episodes",
                route: .release(releaseID)
            )

        case .relatedRelease(let releaseID, let title, let image):
            let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
            return BackgroundNotificationDescriptor(
                identifier: identifier,
                title: "Новый связанный релиз",
                subtitle: nil,
                body: trimmedTitle.isEmpty ? "Вышел новый релиз" : trimmedTitle,
                imageURL: validURL(from: image),
                threadIdentifier: "anixra.releases",
                route: .release(releaseID)
            )

        case .comment(_, let login, let avatar, let message, let isSpoiler, let context, let target):
            let title: String
            switch entry.kind {
            case .myCollection: title = "Комментарий к коллекции · \(login)"
            case .myArticle: title = "Комментарий к записи · \(login)"
            default: title = "Ответ от \(login)"
            }
            let trimmedContext = context.trimmingCharacters(in: .whitespacesAndNewlines)
            let trimmedMessage = message.trimmingCharacters(in: .whitespacesAndNewlines)
            let body: String
            if isSpoiler {
                body = "Сообщение скрыто под спойлером"
            } else if trimmedMessage.isEmpty {
                body = "Новый комментарий"
            } else {
                body = String(trimmedMessage.prefix(180))
            }
            let route: AppRoute
            switch target {
            case .release(let id)?: route = .comments(id)
            case .collection(let id)?: route = .collection(id)
            case .article(let compact)?: route = compact.id > 0 ? .article(compact.id) : .notifications
            case nil: route = .notifications
            }
            return BackgroundNotificationDescriptor(
                identifier: identifier,
                title: title,
                subtitle: trimmedContext.isEmpty ? nil : trimmedContext,
                body: body,
                imageURL: validURL(from: avatar),
                threadIdentifier: "anixra.comments",
                route: route
            )

        case .friend(let profileID, let login, let avatar, let accepted):
            return BackgroundNotificationDescriptor(
                identifier: identifier,
                title: accepted ? "Заявка принята" : "Новая заявка в друзья",
                subtitle: nil,
                body: accepted
                    ? "\(login) принял(а) вашу заявку в друзья"
                    : "\(login) хочет добавить вас в друзья",
                imageURL: validURL(from: avatar),
                threadIdentifier: "anixra.friends",
                route: .profile(profileID)
            )

        case .article(let id, _, let channelTitle, let channelAvatar, let document):
            let trimmedChannel = channelTitle.trimmingCharacters(in: .whitespacesAndNewlines)
            let trimmedText = document.plainText.trimmingCharacters(in: .whitespacesAndNewlines)
            return BackgroundNotificationDescriptor(
                identifier: identifier,
                title: trimmedChannel.isEmpty ? "Новая запись" : trimmedChannel,
                subtitle: nil,
                body: trimmedText.isEmpty ? "Новая запись в канале" : String(trimmedText.prefix(180)),
                imageURL: channelAvatar.flatMap(validURL(from:)),
                threadIdentifier: "anixra.articles",
                route: id > 0 ? .article(id) : .notifications
            )
        }
    }

    private nonisolated static func validURL(from raw: String) -> URL? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let url = URL(string: trimmed), url.scheme != nil else { return nil }
        return url
    }
}

/// Manages `BGAppRefreshTask` scheduling and native local notifications when
/// new unread Anixart notifications arrive while the app is backgrounded.
@MainActor
final class BackgroundRefreshManager: NSObject, UNUserNotificationCenterDelegate {
    static let shared = BackgroundRefreshManager()
    nonisolated static let stateFileName = "notifications_state.json"
    private static let enabledKey = "settings.backgroundNotifications.v1"
    private static let maxAttachmentBytes = 4 * 1024 * 1024

    private var pendingOpenNotifications = false
    private var pendingRoute: AppRoute?

    var onOpenNotifications: (() -> Void)? {
        didSet {
            guard pendingOpenNotifications, let handler = onOpenNotifications else { return }
            pendingOpenNotifications = false
            handler()
        }
    }

    var onOpenRoute: ((AppRoute) -> Void)? {
        didSet {
            guard let handler = onOpenRoute else { return }
            if let route = pendingRoute {
                pendingRoute = nil
                handler(route)
            } else if pendingOpenNotifications {
                pendingOpenNotifications = false
                handler(.notifications)
            }
        }
    }

    private var isRegistered = false

    func recordNotificationTap() {
        recordNotificationTap(route: .notifications)
    }

    func recordNotificationTap(route: AppRoute) {
        if let onOpenRoute {
            onOpenRoute(route)
        } else if route == .notifications, let onOpenNotifications {
            onOpenNotifications()
        } else if route == .notifications {
            pendingOpenNotifications = true
        } else {
            pendingRoute = route
        }
    }

    nonisolated static func userInfo(for route: AppRoute) -> [AnyHashable: Any] {
        switch route {
        case .release(let id):
            return ["route": "release", "releaseID": id]
        case .comments(let id):
            return ["route": "comments", "releaseID": id]
        case .collection(let id):
            return ["route": "collection", "collectionID": id]
        case .article(let id):
            return ["route": "article", "articleID": id]
        case .profile(let id):
            if let id {
                return ["route": "profile", "profileID": id]
            }
            return ["route": "profile"]
        case .notifications:
            return ["route": "notifications"]
        default:
            return ["route": "notifications"]
        }
    }

    nonisolated static func parseRoute(from userInfo: [AnyHashable: Any]) -> AppRoute? {
        guard let kind = userInfo["route"] as? String else { return nil }
        switch kind {
        case "release":
            if let id = userInfo["releaseID"] as? Int { return .release(id) }
            return .notifications
        case "comments":
            if let id = userInfo["releaseID"] as? Int { return .comments(id) }
            return .notifications
        case "collection":
            if let id = userInfo["collectionID"] as? Int { return .collection(id) }
            return .notifications
        case "article":
            if let id = userInfo["articleID"] as? Int { return .article(id) }
            return .notifications
        case "profile":
            return .profile(userInfo["profileID"] as? Int)
        case "notifications":
            return .notifications
        default:
            return nil
        }
    }

    /// Reads the permitted task identifier from `Info.plist` so signing tools
    /// that rewrite identifiers stay in sync with `BGTaskScheduler`.
    nonisolated static func resolvedTaskIdentifier(bundle: Bundle = .main) -> String {
        if let list = bundle.object(forInfoDictionaryKey: "BGTaskSchedulerPermittedIdentifiers") as? [String],
           let first = list.first?.trimmingCharacters(in: .whitespacesAndNewlines),
           !first.isEmpty {
            return first
        }
        return "app.anixra.ios.refresh"
    }

    func register() {
        guard !isRegistered else { return }
        isRegistered = true
        UNUserNotificationCenter.current().delegate = self

        let taskID = Self.resolvedTaskIdentifier()
        BGTaskScheduler.shared.register(forTaskWithIdentifier: taskID, using: .main) { task in
            MainActor.assumeIsolated {
                guard let refreshTask = task as? BGAppRefreshTask else {
                    task.setTaskCompleted(success: false)
                    return
                }
                let manager = BackgroundRefreshManager.shared
                let enabled = UserDefaults.standard.bool(forKey: Self.enabledKey)
                manager.scheduleIfNeeded(enabled: enabled)

                let worker = Task { @MainActor in
                    let success = await manager.runBackgroundCheck()
                    refreshTask.setTaskCompleted(success: success)
                }
                refreshTask.expirationHandler = {
                    worker.cancel()
                }
            }
        }
    }

    func scheduleIfNeeded(enabled: Bool) {
        let taskID = Self.resolvedTaskIdentifier()
        guard enabled else {
            BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: taskID)
            return
        }
        let request = BGAppRefreshTaskRequest(identifier: taskID)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 30 * 60)
        do {
            try BGTaskScheduler.shared.submit(request)
        } catch {
            // Unavailable on Simulator or when Background App Refresh is disabled in iOS Settings.
        }
    }

    func requestAuthorization() async -> Bool {
        do {
            return try await UNUserNotificationCenter.current().requestAuthorization(
                options: [.alert, .sound, .badge]
            )
        } catch {
            return false
        }
    }

    func syncForegroundUnreadCount(
        _ count: Int,
        container: AnixraSharedContainer = .shared,
        syncSystemBadge: Bool = true
    ) {
        let clamped = max(0, count)
        var state = container.read(
            BackgroundNotificationState.self,
            from: .background,
            fileName: Self.stateFileName
        ) ?? BackgroundNotificationState()
        state.lastNotifiedUnreadCount = clamped
        state.lastCheckedAt = Date()
        if clamped == 0 {
            state.lastDeliveredIDs = []
        }
        container.write(state, to: .background, fileName: Self.stateFileName)

        guard syncSystemBadge else { return }
        Task { @MainActor in
            let center = UNUserNotificationCenter.current()
            try? await center.setBadgeCount(clamped)
            if clamped == 0 {
                center.removeAllDeliveredNotifications()
            }
        }
    }

    func runBackgroundCheck(container: AnixraSharedContainer = .shared) async -> Bool {
        let enabled = UserDefaults.standard.bool(forKey: Self.enabledKey)
        let api = AnixartAPIClient()

        if let data = UserDefaults.standard.data(forKey: "settings.networkProxy.v1"),
           let proxy = try? JSONDecoder().decode(NetworkProxySettings.self, from: data),
           proxy.isEnabled {
            await api.applyProxy(proxy, password: KeychainTokenStore.readProxyPassword())
        }

        var didSucceed = false

        if enabled, let token = KeychainTokenStore.read(), !token.isEmpty {
            await api.setToken(token)
            if let response = try? await api.notificationCount() {
                didSucceed = true
                var state = container.read(
                    BackgroundNotificationState.self,
                    from: .background,
                    fileName: Self.stateFileName
                ) ?? BackgroundNotificationState()

                if response.count > 0 {
                    let page = try? await api.notifications(.all, page: 0)
                    let unseen = state.selectNewEntries(from: page?.content ?? [], limit: 5)
                    let fallbackCount = state.evaluate(unreadCount: response.count)
                    container.write(state, to: .background, fileName: Self.stateFileName)

                    if !unseen.isEmpty {
                        let ordered = Array(unseen.reversed())
                        for (index, entry) in ordered.enumerated() {
                            let isLast = index == ordered.count - 1
                            await postRichNotification(
                                for: entry,
                                badgeCount: isLast ? response.count : nil
                            )
                        }
                    } else if let count = fallbackCount {
                        await postUnreadNotification(count: count)
                    }
                } else {
                    _ = state.evaluate(unreadCount: 0)
                    container.write(state, to: .background, fileName: Self.stateFileName)
                    let center = UNUserNotificationCenter.current()
                    try? await center.setBadgeCount(0)
                    center.removeAllDeliveredNotifications()
                }
            }
        }

        if WidgetSnapshotSync.isScheduleSnapshotStale(container: container),
           let schedule = try? await api.schedule() {
            WidgetSnapshotSync.syncSchedule(schedule, container: container)
            didSucceed = true
        }

        return didSucceed
    }

    private func postRichNotification(for entry: NotificationEntry, badgeCount: Int?) async {
        let descriptor = BackgroundNotificationFormatter.format(entry)
        let content = UNMutableNotificationContent()
        content.title = descriptor.title
        if let subtitle = descriptor.subtitle {
            content.subtitle = subtitle
        }
        content.body = descriptor.body
        content.sound = .default
        content.threadIdentifier = descriptor.threadIdentifier
        if let badgeCount {
            content.badge = NSNumber(value: badgeCount)
        }
        content.userInfo = Self.userInfo(for: descriptor.route)

        if let imageURL = descriptor.imageURL,
           let attachment = await downloadAttachment(from: imageURL, identifier: "\(descriptor.identifier).img") {
            content.attachments = [attachment]
        }

        let request = UNNotificationRequest(
            identifier: descriptor.identifier,
            content: content,
            trigger: nil
        )
        try? await UNUserNotificationCenter.current().add(request)
    }

    private func postUnreadNotification(count: Int) async {
        let content = UNMutableNotificationContent()
        content.title = "Anixra"
        content.body = count == 1
            ? "У вас 1 новое уведомление"
            : "Новых уведомлений: \(count)"
        content.sound = .default
        content.badge = NSNumber(value: count)
        content.threadIdentifier = "anixra.summary"
        content.userInfo = Self.userInfo(for: .notifications)

        let request = UNNotificationRequest(
            identifier: "anixra.unread.\(count)",
            content: content,
            trigger: nil
        )
        try? await UNUserNotificationCenter.current().add(request)
    }

    private func downloadAttachment(from url: URL, identifier: String) async -> UNNotificationAttachment? {
        var request = URLRequest(url: url, timeoutInterval: 5)
        request.setValue("image/*", forHTTPHeaderField: "Accept")
        let session = ProxySessionProvider.shared.session
        guard let (data, response) = try? await session.data(for: request),
              let http = response as? HTTPURLResponse,
              http.statusCode == 200,
              !data.isEmpty,
              data.count <= Self.maxAttachmentBytes else {
            return nil
        }

        let mime = (http.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()
        let ext: String
        if mime.contains("png") {
            ext = "png"
        } else if mime.contains("gif") {
            ext = "gif"
        } else if mime.contains("webp") {
            ext = "webp"
        } else {
            ext = "jpg"
        }

        let fileURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("anixra_notif_\(UUID().uuidString).\(ext)")
        do {
            try data.write(to: fileURL, options: .atomic)
            return try UNNotificationAttachment(identifier: identifier, url: fileURL)
        } catch {
            try? FileManager.default.removeItem(at: fileURL)
            return nil
        }
    }

    // MARK: - UNUserNotificationCenterDelegate

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        let route = Self.parseRoute(from: response.notification.request.content.userInfo) ?? .notifications
        await MainActor.run {
            BackgroundRefreshManager.shared.recordNotificationTap(route: route)
        }
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }
}
