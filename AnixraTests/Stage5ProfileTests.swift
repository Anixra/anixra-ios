import Foundation
import Testing
@testable import Anixra

private func stage5FixtureData(_ name: String) throws -> Data {
    let testFile = URL(fileURLWithPath: #filePath)
    let fixturesDir = testFile.deletingLastPathComponent().appendingPathComponent("Fixtures")
    let url = fixturesDir.appendingPathComponent("\(name).json")
    guard FileManager.default.fileExists(atPath: url.path) else {
        throw NSError(domain: "AnixraTests", code: 1, userInfo: [NSLocalizedDescriptionKey: "Missing fixture \(name) at \(url.path)"])
    }
    return try Data(contentsOf: url)
}

private func stage5Friend(_ id: Int) throws -> ProfileFriend {
    let object: [String: Any] = [
        "id": id,
        "login": "friend\(id)",
        "avatar": "",
        "friend_count": id * 10,
        "is_online": id % 2 == 0,
        "is_verified": false,
        "is_sponsor": false,
        "friend_status": 2
    ]
    let data = try JSONSerialization.data(withJSONObject: object)
    return try JSONDecoder().decode(ProfileFriend.self, from: data)
}

private func stage5Badge(_ id: Int) throws -> ProfileBadge {
    let object: [String: Any] = [
        "id": id,
        "name": "Значок \(id)",
        "description": "Описание \(id)",
        "image_url": "https://example.com/badge\(id).webp",
        "image_preview_url": "https://example.com/badge\(id).png",
        "image_small_url": "https://example.com/badge\(id)-small.webp"
    ]
    let data = try JSONSerialization.data(withJSONObject: object)
    return try JSONDecoder().decode(ProfileBadge.self, from: data)
}

private func stage5Release(_ id: Int) throws -> AnimeRelease {
    let object: [String: Any] = [
        "id": id,
        "title_ru": "Релиз \(id)",
        "title_original": "Release \(id)"
    ]
    let data = try JSONSerialization.data(withJSONObject: object)
    return try JSONDecoder().decode(AnimeRelease.self, from: data)
}

private func stage5BadgeResponse(sectionBadges: [ProfileBadge]) throws -> ProfileBadgeSectionsResponse {
    let badgeObjects: [[String: Any]] = sectionBadges.map {
        [
            "id": $0.id,
            "name": $0.name,
            "description": $0.details,
            "image_url": $0.image,
            "image_preview_url": $0.imagePreview,
            "image_small_url": $0.imageSmall
        ]
    }
    let object: [String: Any] = [
        "code": 0,
        "sections": [["id": 1, "title": "Просмотр аниме", "count": 34, "content": badgeObjects]],
        "recent": [],
        "showcased": [],
        "total_count": 36
    ]
    let data = try JSONSerialization.data(withJSONObject: object)
    return try JSONDecoder().decode(ProfileBadgeSectionsResponse.self, from: data)
}

private actor Stage5Sections: ProfileSectionsAPI {
    private(set) var requestedFriendPages: [Int] = []
    private(set) var requestedListPages: [Int] = []
    private(set) var requestedBadgeSectionPages: [Int] = []
    private let friendPages: [Int: [ProfileFriend]]
    private let friendTotal: Int
    private let badgeResponse: ProfileBadgeSectionsResponse?
    private let badgeSectionPages: [Int: [ProfileBadge]]
    private let listPages: [Int: [AnimeRelease]]
    private let listTotal: Int

    init(
        friendPages: [Int: [ProfileFriend]] = [:],
        friendTotal: Int = 0,
        badgeResponse: ProfileBadgeSectionsResponse? = nil,
        badgeSectionPages: [Int: [ProfileBadge]] = [:],
        listPages: [Int: [AnimeRelease]] = [:],
        listTotal: Int = 0
    ) {
        self.friendPages = friendPages
        self.friendTotal = friendTotal
        self.badgeResponse = badgeResponse
        self.badgeSectionPages = badgeSectionPages
        self.listPages = listPages
        self.listTotal = listTotal
    }

    func profileFriends(id: Int, page: Int) async throws -> Page<ProfileFriend> {
        requestedFriendPages.append(page)
        return Page(content: friendPages[page] ?? [], totalCount: friendTotal, totalPageCount: 0, currentPage: page)
    }

    func profileBadgeSections(id: Int) async throws -> ProfileBadgeSectionsResponse {
        guard let badgeResponse else {
            throw NSError(domain: "AnixraTests", code: 2, userInfo: [NSLocalizedDescriptionKey: "No badge response stubbed"])
        }
        return badgeResponse
    }

    func profileBadgeSection(id: Int, categoryId: Int, page: Int) async throws -> Page<ProfileBadge> {
        requestedBadgeSectionPages.append(page)
        let content = badgeSectionPages[page] ?? []
        return Page(content: content, totalCount: content.count, totalPageCount: 0, currentPage: page)
    }

    func profileListByProfile(profileId: Int, status: Int, page: Int) async throws -> Page<AnimeRelease> {
        requestedListPages.append(page)
        return Page(content: listPages[page] ?? [], totalCount: listTotal, totalPageCount: 0, currentPage: page)
    }

    func profileCollections(profileId: Int, page: Int) async throws -> Page<ProfileCollection> {
        Page(content: [], totalCount: 0, totalPageCount: 0, currentPage: page)
    }

    func profileVideos(profileId: Int, page: Int) async throws -> Page<ProfileVideo> {
        Page(content: [], totalCount: 0, totalPageCount: 0, currentPage: page)
    }
}

@Suite("Stage 5 profile sections")
struct Stage5ProfileTests {
    @Test("Profile fixture decodes watched time, dynamics and list statuses")
    func decodeProfileStatistics() throws {
        let response = try JSONDecoder().decode(ProfileDetailResponse.self, from: stage5FixtureData("profile_detail"))
        let profile = try #require(response.profile)
        #expect(profile.watchedTime == 200294)
        #expect(profile.watchedEpisodeCount == 8486)
        #expect(profile.friendCount == 7)
        #expect(profile.badgeCount == 36)
        #expect(profile.subscriptionCount == 0)
        #expect(profile.friendStatus == nil)
        #expect(profile.watchDynamics.count == 31)
        let sorted = profile.watchDynamics.sorted { $0.timestamp < $1.timestamp }
        #expect(sorted.map(\.timestamp) == sorted.map(\.timestamp).sorted())
        #expect(profile.listCounts.map(\.status) == [1, 2, 3, 4, 5])
        #expect(profile.listCounts.map(\.title) == ["Смотрю", "В планах", "Просмотрено", "Отложено", "Брошено"])
    }

    @Test("Friend decodes badge fields and sponsor flag")
    func decodeFriendBadgeFields() throws {
        let object: [String: Any] = [
            "id": 2206444, "login": "VERFIX25", "avatar": "https://example.com/a.jpg",
            "friend_count": 188, "is_online": false, "is_verified": false, "is_sponsor": true,
            "friend_status": 2, "badge_id": 51, "badge_name": "Решимость Золотого рассвета",
            "badge_url": "https://example.com/badge.webp"
        ]
        let data = try JSONSerialization.data(withJSONObject: object)
        let friend = try JSONDecoder().decode(ProfileFriend.self, from: data)
        #expect(friend.isSponsor)
        #expect(friend.friendStatus == 2)
        #expect(friend.badgeID == 51)
        #expect(friend.badgeName == "Решимость Золотого рассвета")
        #expect(friend.badgeImageURL != nil)
    }

    @Test("Friends load two pages without duplicating ids")
    @MainActor
    func friendsPaginationDeduplicates() async throws {
        var page0: [ProfileFriend] = []
        for id in 1...25 { page0.append(try stage5Friend(id)) }
        var page1: [ProfileFriend] = []
        for id in 25...31 { page1.append(try stage5Friend(id)) }
        let stub = Stage5Sections(friendPages: [0: page0, 1: page1], friendTotal: 31)
        let model = ProfileFriendsViewModel(api: stub, profileID: 1599555)
        await model.load()
        #expect(model.phase == .loaded)
        #expect(model.friends.count == 25)
        #expect(model.totalCount == 31)
        #expect(model.hasMore)
        await model.loadMore()
        #expect(model.friends.count == 31)
        #expect(Set(model.friends.map(\.id)).count == 31)
        #expect(!model.hasMore)
        #expect(await stub.requestedFriendPages == [0, 1])
    }

    @Test("Badge sections decode and load more per section")
    @MainActor
    func badgeSectionsLoadMore() async throws {
        var first: [ProfileBadge] = []
        for id in 1...25 { first.append(try stage5Badge(id)) }
        var rest: [ProfileBadge] = []
        for id in 26...34 { rest.append(try stage5Badge(id)) }
        let response = try stage5BadgeResponse(sectionBadges: first)
        #expect(response.totalCount == 36)
        #expect(response.sections.count == 1)
        #expect(response.sections.first?.count == 34)
        let stub = Stage5Sections(badgeResponse: response, badgeSectionPages: [1: rest])
        let model = ProfileBadgesViewModel(api: stub, profileID: 1599555)
        await model.load()
        #expect(model.phase == .loaded)
        let section = try #require(model.sections.first)
        #expect(model.badges(for: section).count == 25)
        #expect(model.canLoadMore(section))
        await model.loadMore(for: section)
        #expect(model.badges(for: section).count == 34)
        #expect(Set(model.badges(for: section).map(\.id)).count == 34)
        #expect(!model.canLoadMore(section))
        #expect(await stub.requestedBadgeSectionPages == [1])
    }

    @Test("Profile list loads two pages without duplicating ids")
    @MainActor
    func profileListPaginationDeduplicates() async throws {
        var page0: [AnimeRelease] = []
        for id in 1...25 { page0.append(try stage5Release(id)) }
        var page1: [AnimeRelease] = []
        for id in 25...40 { page1.append(try stage5Release(id)) }
        let stub = Stage5Sections(listPages: [0: page0, 1: page1], listTotal: 40)
        let model = ProfileListViewModel(api: stub, profileID: 1599555, status: 3)
        await model.load()
        #expect(model.phase == .loaded)
        #expect(model.releases.count == 25)
        #expect(model.hasMore)
        await model.loadMore()
        #expect(model.releases.count == 40)
        #expect(Set(model.releases.map(\.id)).count == 40)
        #expect(!model.hasMore)
        #expect(await stub.requestedListPages == [0, 1])
    }

    @Test("Collections page and empty videos page decode")
    func decodeCollectionsAndVideosPages() throws {
        let collectionsJSON = #"{"code":0,"content":[{"id":321530,"title":"мой топ аниме","description":"","image":"","release_count":24,"favorites_count":0,"comment_count":3,"releases_preview":[],"creator":{"id":1599555,"login":"искусства-это взрыв!","avatar":""}}],"total_count":21,"total_page_count":0,"current_page":0}"#
        let collections = try JSONDecoder().decode(Page<ProfileCollection>.self, from: Data(collectionsJSON.utf8))
        #expect(collections.totalCount == 21)
        #expect(collections.content.count == 1)
        #expect(collections.content.first?.releaseCount == 24)
        #expect(collections.content.first?.creator?.id == 1599555)
        let videosJSON = #"{"code":0,"content":[],"total_count":0,"total_page_count":0,"current_page":0}"#
        let videos = try JSONDecoder().decode(Page<ProfileVideo>.self, from: Data(videosJSON.utf8))
        #expect(videos.content.isEmpty)
        #expect(videos.totalCount == 0)
    }

    @Test("Pagination helpers require a full page and new ids")
    func paginationHelperRules() {
        #expect(ProfileFriendsViewModel.hasMore(received: 25, added: 25, loaded: 25, totalCount: 31))
        #expect(!ProfileFriendsViewModel.hasMore(received: 25, added: 25, loaded: 31, totalCount: 31))
        #expect(!ProfileFriendsViewModel.hasMore(received: 7, added: 7, loaded: 7, totalCount: 7))
        #expect(ProfileListViewModel.hasMore(received: 25, added: 25, loaded: 25, totalCount: 610))
        #expect(!ProfileListViewModel.hasMore(received: 25, added: 0, loaded: 25, totalCount: 610))
        #expect(ProfileCollectionsViewModel.hasMore(received: 25, added: 25, loaded: 25, totalCount: 0))
        #expect(!ProfileVideosViewModel.hasMore(received: 0, added: 0, loaded: 0, totalCount: 0))
    }
}
