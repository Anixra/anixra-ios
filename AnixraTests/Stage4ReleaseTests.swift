import Foundation
import Testing
@testable import Anixra

private func stage4FixtureData(_ name: String) throws -> Data {
    let testFile = URL(fileURLWithPath: #filePath)
    let fixturesDir = testFile.deletingLastPathComponent().appendingPathComponent("Fixtures")
    let url = fixturesDir.appendingPathComponent("\(name).json")
    guard FileManager.default.fileExists(atPath: url.path) else {
        throw NSError(domain: "AnixraTests", code: 1, userInfo: [NSLocalizedDescriptionKey: "Missing fixture \(name) at \(url.path)"])
    }
    return try Data(contentsOf: url)
}

private func stage4Comment(_ id: Int, replyCount: Int = 0, episode: Int? = nil) throws -> ReleaseComment {
    var object: [String: Any] = [
        "id": id,
        "message": "Комментарий \(id)",
        "timestamp": 1_700_000_000 + id,
        "profile": ["id": 1000 + id, "login": "user\(id)", "avatar": ""],
        "vote": 0,
        "vote_count": 0,
        "likes_count": 0,
        "reply_count": replyCount,
        "is_spoiler": false,
        "is_edited": false,
        "is_deleted": false,
        "is_reply": false
    ]
    if let episode { object["posted_at_episode"] = episode }
    let data = try JSONSerialization.data(withJSONObject: object)
    return try JSONDecoder().decode(ReleaseComment.self, from: data)
}

private actor Stage4Comments: ReleaseCommentsAPI {
    private(set) var requestedPages: [Int] = []
    private(set) var requestedReplies: [Int] = []
    private let pages: [Int: [ReleaseComment]]
    private let totalCount: Int
    private let repliesByComment: [Int: [ReleaseComment]]

    init(pages: [Int: [ReleaseComment]], totalCount: Int, repliesByComment: [Int: [ReleaseComment]] = [:]) {
        self.pages = pages
        self.totalCount = totalCount
        self.repliesByComment = repliesByComment
    }

    func releaseComments(releaseId: Int, page: Int) async throws -> Page<ReleaseComment> {
        requestedPages.append(page)
        return Page(content: pages[page] ?? [], totalCount: totalCount, totalPageCount: 0, currentPage: page)
    }

    func commentReplies(commentId: Int, page: Int) async throws -> Page<ReleaseComment> {
        requestedReplies.append(commentId)
        let content = repliesByComment[commentId] ?? []
        return Page(content: content, totalCount: content.count, totalPageCount: 0, currentPage: page)
    }
}

@Suite("Stage 4 release and comments")
struct Stage4ReleaseTests {
    @Test("Release fixture decodes rating distribution, list counters and preview comments")
    func decodeReleaseStatistics() throws {
        let response = try JSONDecoder().decode(ReleaseResponse.self, from: stage4FixtureData("release"))
        let release = try #require(response.release)
        #expect(release.vote1Count == 18)
        #expect(release.vote2Count == 3)
        #expect(release.vote3Count == 4)
        #expect(release.vote4Count == 12)
        #expect(release.vote5Count == 233)
        #expect(release.vote1Count + release.vote2Count + release.vote3Count + release.vote4Count + release.vote5Count == release.voteCount)
        #expect(release.voteCount == 270)
        #expect(release.yourVote == nil)
        #expect(release.isFavorite == false)
        #expect(release.commentCount == 69)
        #expect(release.favoritesCount == 2785)
        #expect(release.watchingCount == 1682)
        #expect(release.planCount == 2180)
        #expect(release.completedCount == 62)
        #expect(release.holdOnCount == 291)
        #expect(release.droppedCount == 125)
        #expect(!release.previewComments.isEmpty)
        #expect(release.previewComments.contains { $0.postedAtEpisode == 13 && $0.replyCount == 1 })
    }

    @Test("Comment decodes vote, spoiler, episode and reply fields")
    func decodeCommentFields() throws {
        let object: [String: Any] = [
            "id": 10, "message": "Текст", "timestamp": 123,
            "profile": ["id": 2, "login": "Ann", "avatar": ""],
            "vote": 1, "vote_count": 5, "likes_count": 3, "reply_count": 2,
            "posted_at_episode": 7, "is_spoiler": true, "is_edited": true,
            "is_deleted": false, "is_reply": false
        ]
        let data = try JSONSerialization.data(withJSONObject: object)
        let comment = try JSONDecoder().decode(ReleaseComment.self, from: data)
        #expect(comment.id == 10)
        #expect(comment.profile?.login == "Ann")
        #expect(comment.vote == 1)
        #expect(comment.voteCount == 5)
        #expect(comment.likesCount == 3)
        #expect(comment.replyCount == 2)
        #expect(comment.postedAtEpisode == 7)
        #expect(comment.isSpoiler)
        #expect(comment.isEdited)
        #expect(!comment.isDeleted)
    }

    @Test("Comment hasMore requires a full page, new ids and remaining total")
    func commentHasMoreRules() {
        #expect(ReleaseCommentsViewModel.hasMore(received: 25, added: 25, loaded: 25, totalCount: 74))
        #expect(ReleaseCommentsViewModel.hasMore(received: 25, added: 25, loaded: 25, totalCount: 0))
        #expect(!ReleaseCommentsViewModel.hasMore(received: 24, added: 24, loaded: 49, totalCount: 74))
        #expect(!ReleaseCommentsViewModel.hasMore(received: 25, added: 0, loaded: 25, totalCount: 74))
        #expect(!ReleaseCommentsViewModel.hasMore(received: 25, added: 24, loaded: 49, totalCount: 49))
    }

    @Test("Comments load two pages without duplicating ids")
    @MainActor
    func commentsPaginationDeduplicates() async throws {
        var page0: [ReleaseComment] = []
        for id in 1...25 { page0.append(try stage4Comment(id)) }
        var page1: [ReleaseComment] = []
        for id in 25...49 { page1.append(try stage4Comment(id)) }
        let stub = Stage4Comments(pages: [0: page0, 1: page1], totalCount: 49)
        let model = ReleaseCommentsViewModel(api: stub, releaseID: 20927)
        await model.load()
        #expect(model.phase == .loaded)
        #expect(model.comments.count == 25)
        #expect(model.totalCount == 49)
        #expect(model.hasMore)
        await model.loadMore()
        #expect(model.comments.count == 49)
        #expect(Set(model.comments.map(\.id)).count == 49)
        #expect(!model.hasMore)
        #expect(await stub.requestedPages == [0, 1])
    }

    @Test("Replies load lazily once and are cached by parent id")
    @MainActor
    func repliesLoadOnce() async throws {
        let parent = try stage4Comment(100, replyCount: 2)
        let replies = [try stage4Comment(201), try stage4Comment(202)]
        let stub = Stage4Comments(pages: [:], totalCount: 0, repliesByComment: [100: replies])
        let model = ReleaseCommentsViewModel(api: stub, releaseID: 20927)
        await model.loadReplies(for: parent)
        await model.loadReplies(for: parent)
        #expect(model.replies[100]?.map(\.id) == [201, 202])
        #expect(await stub.requestedReplies == [100])
    }
}
