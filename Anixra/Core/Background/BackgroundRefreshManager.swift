import BackgroundTasks
import Foundation
@preconcurrency import UserNotifications

/// Persisted inside `<container>/Anixra/background/notifications_state.json`.
struct BackgroundNotificationState: Codable, Equatable, Sendable {
    var lastNotifiedUnreadCount: Int = 0
    var lastCheckedAt: Date? = nil

    /// Returns the unread count to alert when it increased since the last check;
    /// resets cleanly when unread drops to 0.
    mutating func evaluate(unreadCount: Int, now: Date = Date()) -> Int? {
        let clamped = max(0, unreadCount)
        lastCheckedAt = now
        if clamped == 0 {
            lastNotifiedUnreadCount = 0
            return nil
        }
        if clamped > lastNotifiedUnreadCount {
            lastNotifiedUnreadCount = clamped
            return clamped
        }
        lastNotifiedUnreadCount = clamped
        return nil
    }
}

/// Manages `BGAppRefreshTask` scheduling and native local notifications when
/// new unread Anixart notifications arrive while the app is backgrounded.
@MainActor
final class BackgroundRefreshManager: NSObject, UNUserNotificationCenterDelegate {
    static let shared = BackgroundRefreshManager()
    nonisolated static let stateFileName = "notifications_state.json"
    private static let enabledKey = "settings.backgroundNotifications.v1"

    private var pendingOpenNotifications = false
    var onOpenNotifications: (() -> Void)? {
        didSet {
            guard pendingOpenNotifications, let handler = onOpenNotifications else { return }
            pendingOpenNotifications = false
            handler()
        }
    }
    private var isRegistered = false

    func recordNotificationTap() {
        if let onOpenNotifications {
            onOpenNotifications()
        } else {
            pendingOpenNotifications = true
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
                let shouldAlert = state.evaluate(unreadCount: response.count)
                container.write(state, to: .background, fileName: Self.stateFileName)
                if let count = shouldAlert {
                    await postUnreadNotification(count: count)
                } else if response.count == 0 {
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

    private func postUnreadNotification(count: Int) async {
        let content = UNMutableNotificationContent()
        content.title = "Anixra"
        content.body = count == 1
            ? "У вас 1 новое уведомление"
            : "Новых уведомлений: \(count)"
        content.sound = .default
        content.badge = NSNumber(value: count)
        content.userInfo = ["route": "notifications"]

        let request = UNNotificationRequest(
            identifier: "anixra.unread.\(count)",
            content: content,
            trigger: nil
        )
        try? await UNUserNotificationCenter.current().add(request)
    }

    // MARK: - UNUserNotificationCenterDelegate

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        let route = response.notification.request.content.userInfo["route"] as? String
        if route == "notifications" {
            await MainActor.run {
                BackgroundRefreshManager.shared.recordNotificationTap()
            }
        }
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }
}
