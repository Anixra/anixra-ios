import Foundation
import Testing
@testable import Anixra

private actor Stage22StubNotificationsAPI: NotificationsAPI {
    var page = NotificationPage()
    var countValue = 0
    var markReadFailure: Error?
    private(set) var readCalls = 0

    func setPage(_ value: NotificationPage) { page = value }
    func setCount(_ value: Int) { countValue = value }
    func setMarkReadFailure(_ error: Error?) { markReadFailure = error }

    func notifications(_ endpoint: NotificationEndpoint, page: Int) async throws -> NotificationPage {
        page == 0 ? self.page : NotificationPage()
    }

    func notificationCount() async throws -> NotificationCountResponse {
        NotificationCountResponse(count: countValue)
    }

    func markNotificationsRead() async throws -> APIResult {
        if let markReadFailure { throw markReadFailure }
        readCalls += 1
        return APIResult(code: 0)
    }
}

@MainActor
private final class Stage22StubAccount: AccountStateProviding {
    var isSignedIn = true
}

private func makeUnreadEntry(id: Int, isNew: Bool = true) -> NotificationEntry {
    NotificationEntry(
        notificationID: id,
        timestamp: Date(timeIntervalSince1970: TimeInterval(1_700_000_000 + id)),
        isNew: isNew,
        kind: .friend,
        payload: .friend(profileID: id, login: "user\(id)", avatar: "", accepted: false)
    )
}

@Suite("Stage 22.2: Notification Auto-Read & iOS Badge Sync")
struct Stage22NotificationReadAndBadgeTests {
    @Test("NotificationBadgeStore invokes onUnreadChanged on refresh, decrement, clear, and guest logout")
    @MainActor
    func badgeStoreEmitsChanges() async {
        let api = Stage22StubNotificationsAPI()
        let account = Stage22StubAccount()
        let store = NotificationBadgeStore(api: api, account: account)

        var observed: [Int] = []
        store.onUnreadChanged = { observed.append($0) }

        await api.setCount(3)
        await store.refresh()
        store.decrementUnread()
        store.clear()

        account.isSignedIn = false
        await store.refresh()

        #expect(observed == [3, 2, 0, 0])
        #expect(store.unread == 0)
    }

    @Test("NotificationsViewModel.markReadSilently clears isNew on success and preserves dots on failure")
    @MainActor
    func markReadSilentlyBehavior() async {
        let api = Stage22StubNotificationsAPI()
        await api.setPage(NotificationPage(content: [
            makeUnreadEntry(id: 1, isNew: true),
            makeUnreadEntry(id: 2, isNew: true),
        ]))
        let model = NotificationsViewModel(api: api)
        await model.load()
        #expect(model.hasUnread == true)

        await api.setMarkReadFailure(URLError(.notConnectedToInternet))
        let failed = await model.markReadSilently()
        #expect(failed == false)
        #expect(model.hasUnread == true)

        await api.setMarkReadFailure(nil)
        let succeeded = await model.markReadSilently()
        #expect(succeeded == true)
        #expect(model.hasUnread == false)
        #expect(await api.readCalls == 1)
    }

    @Test("BackgroundNotificationState resets to 0 and re-alerts when unread count rises again")
    func backgroundStateResetsAndRealerts() {
        var state = BackgroundNotificationState()
        #expect(state.evaluate(unreadCount: 2) == 2)
        #expect(state.evaluate(unreadCount: 2) == nil)
        #expect(state.evaluate(unreadCount: 0) == nil)
        #expect(state.lastNotifiedUnreadCount == 0)
        #expect(state.evaluate(unreadCount: 1) == 1)
    }
}
