import Foundation
import Testing
@testable import Anixra

private actor Stage3CommentsStub: ReleaseCommentsAPI {
    var requestedSorts: [Int] = []
    var addedRequests: [CommentAddRequest] = []
    var editedRequests: [(Int, CommentEditRequest)] = []
    var deletedIDs: [Int] = []
    var voted: [(Int, Int)] = []
    var reported: [ReleaseCommentReportRequest] = []

    func releaseComments(releaseId: Int, page: Int) async throws -> Page<ReleaseComment> {
        try await releaseComments(releaseId: releaseId, page: page, sort: 1)
    }

    func releaseComments(releaseId: Int, page: Int, sort: Int) async throws -> Page<ReleaseComment> {
        requestedSorts.append(sort)
        let json = """
        {
          "code": 0,
          "content": [
            {
              "id": \(sort * 100 + 1),
              "message": "Комментарий \(sort)",
              "timestamp": 1700000000,
              "vote": 0,
              "vote_count": 3,
              "likes_count": 5,
              "reply_count": 0,
              "is_spoiler": false,
              "is_edited": false,
              "is_deleted": false,
              "is_reply": false
            }
          ],
          "total_count": 1,
          "total_page_count": 1,
          "current_page": 0
        }
        """
        return try JSONDecoder().decode(Page<ReleaseComment>.self, from: Data(json.utf8))
    }

    func commentReplies(commentId: Int, page: Int) async throws -> Page<ReleaseComment> {
        try JSONDecoder().decode(Page<ReleaseComment>.self, from: Data(#"{"code":0,"content":[]}"#.utf8))
    }

    func addReleaseComment(releaseId: Int, request: CommentAddRequest) async throws -> CommentAddResponse {
        addedRequests.append(request)
        let json = """
        {
          "code": 0,
          "comment": {
            "id": 999,
            "message": "\(request.message)",
            "timestamp": 1700000100,
            "vote": 0,
            "vote_count": 0,
            "likes_count": 0,
            "reply_count": 0,
            "is_spoiler": \(request.spoiler ? "true" : "false"),
            "is_edited": false,
            "is_deleted": false,
            "is_reply": false
          }
        }
        """
        return try JSONDecoder().decode(CommentAddResponse.self, from: Data(json.utf8))
    }

    func editReleaseComment(commentId: Int, request: CommentEditRequest) async throws -> APIResult {
        editedRequests.append((commentId, request))
        return APIResult(code: 0)
    }

    func deleteReleaseComment(commentId: Int) async throws -> APIResult {
        deletedIDs.append(commentId)
        return APIResult(code: 0)
    }

    func voteReleaseComment(commentId: Int, vote: Int) async throws -> APIResult {
        voted.append((commentId, vote))
        return APIResult(code: 0)
    }

    func reportReleaseComment(_ request: ReleaseCommentReportRequest) async throws -> APIResult {
        reported.append(request)
        return APIResult(code: 0)
    }
}

@Suite("Stage 3 Catalog, Release & Comments 2.0")
struct Stage3CatalogReleaseCommentsTests {
    @Test("FilterCatalog provides verified APK reference lists and 0...7 sort options")
    func filterCatalogVerification() {
        #expect(FilterCatalog.countries == ["Япония", "Китай", "Южная Корея"])
        #expect(FilterCatalog.sources.count == 16)
        #expect(FilterCatalog.studios.count >= 170)
        #expect(Set(FilterCatalog.sortOptions.map(\.id)) == Set(0...7))
        #expect(FilterCatalog.genreGroups.map(\.title) == ["Основные", "Аудитория", "Тематика"])
        #expect(FilterCatalog.commentReportReasons.count == 5)
    }

    @Test("ReleaseVideosResponse decodes streaming platforms and last videos")
    func releaseVideosDecoding() throws {
        let json = """
        {
          "code": 0,
          "streaming_platforms": [
            {"id": 1, "name": "Crunchyroll", "icon": "https://example.com/cr.png", "url": "https://crunchyroll.com/watch"}
          ],
          "last_videos": [
            {"id": 42, "title": "PV 1", "image": "https://example.com/pv.jpg", "url": "https://example.com/v", "player_url": "https://example.com/p", "timestamp": 1700000000, "is_favorite": false, "favorites_count": 10, "category_name": "Трейлер"}
          ]
        }
        """
        let decoded = try JSONDecoder().decode(ReleaseVideosResponse.self, from: Data(json.utf8))
        #expect(decoded.streamingPlatforms.count == 1)
        #expect(decoded.streamingPlatforms.first?.name == "Crunchyroll")
        #expect(decoded.lastVideos.count == 1)
        #expect(decoded.lastVideos.first?.title == "PV 1")
    }

    @Test("CommentAddRequest encodes camelCase fields expected by Anixart backend")
    func commentAddRequestEncoding() throws {
        let req = CommentAddRequest(parentCommentId: 12, replyToProfileId: 34, message: "Привет", spoiler: true)
        let data = try JSONEncoder().encode(req)
        let raw = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        #expect(raw?["parentCommentId"] as? Int == 12)
        #expect(raw?["replyToProfileId"] as? Int == 34)
        #expect(raw?["message"] as? String == "Привет")
        #expect(raw?["spoiler"] as? Bool == true)
    }

    @Test("ReleaseCommentsViewModel supports sort, submit, edit, vote, report, and delete")
    @MainActor
    func commentsViewModelMutations() async {
        let stub = Stage3CommentsStub()
        let vm = ReleaseCommentsViewModel(api: stub, releaseID: 20927)
        await vm.load()
        #expect(vm.comments.first?.id == 101)

        await vm.setSort(.popular)
        #expect(vm.sort == .popular)
        #expect(vm.comments.first?.id == 301)

        let added = await vm.submitComment(message: "Новый отзыв", spoiler: true)
        #expect(added)
        #expect(vm.comments.first?.id == 999)
        #expect(vm.comments.first?.isSpoiler == true)

        if let first = vm.comments.first {
            await vm.voteComment(first, targetVote: 2)
            #expect(vm.comments.first?.vote == 2)
            #expect(vm.comments.first?.likesCount == 1)

            let edited = await vm.editComment(vm.comments.first!, message: "Обновлённый", spoiler: false)
            #expect(edited)
            #expect(vm.comments.first?.message == "Обновлённый")
            #expect(vm.comments.first?.isEdited == true)

            let reported = await vm.reportComment(vm.comments.first!, reason: 1, message: "Тест")
            #expect(reported)

            await vm.deleteComment(vm.comments.first!)
            #expect(vm.comments.first?.isDeleted == true)
        }
    }
}
