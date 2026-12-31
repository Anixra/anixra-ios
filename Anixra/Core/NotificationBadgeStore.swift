import Foundation

/// The unread notification count behind the bell in the Home toolbar.
///
/// A badge is decoration: a failed count keeps the last known value instead of
/// raising an error the user cannot act on. Signing out zeroes it immediately,
/// because a guest has no inbox.
@Observable
@MainActor
final class NotificationBadgeStore {
    private(set) var unread = 0
    @ObservationIgnored var onUnreadChanged: (@MainActor (Int) -> Void)?

    private let api: any NotificationsAPI
    private let account: any AccountStateProviding
    private var generation = 0

    init(api: any NotificationsAPI, account: any AccountStateProviding) {
        self.api = api
        self.account = account
    }

    func refresh() async {
        guard account.isSignedIn else {
            unread = 0
            onUnreadChanged?(0)
            return
        }
        generation += 1
        let generation = self.generation
        let api = self.api
        do {
            let response = try await withTimeout(seconds: 15) {
                try await api.notificationCount()
            }
            guard self.generation == generation else { return }
            unread = max(0, response.count)
            onUnreadChanged?(unread)
        } catch {
            // Keep the previous count; the bell is not an error surface.
        }
    }

    /// After the inbox marked everything read: the bell clears at once, without
    /// waiting for another count round-trip.
    func clear() {
        generation += 1
        unread = 0
        onUnreadChanged?(0)
    }

    func decrementUnread() {
        unread = max(0, unread - 1)
        onUnreadChanged?(unread)
    }
}

/// The only fact the badge store needs from the account, so the store is
/// testable without Keychain or a live session.
@MainActor
protocol AccountStateProviding: AnyObject {
    var isSignedIn: Bool { get }
}

extension SessionStore: AccountStateProviding {}
