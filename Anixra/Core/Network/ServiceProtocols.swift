import Foundation

/// Small seams that keep view models testable without a second networking
/// stack. `AnixartAPIClient` and `VideoExtractorResolver` remain the only live
/// implementations; tests inject stubs.
protocol CatalogAPI: Sendable {
    func filter(_ filter: FilterRequest, page: Int) async throws -> Page<AnimeRelease>
    func schedule() async throws -> ScheduleResponse
}

protocol PlaybackAPI: Sendable {
    func episodeTypes(releaseId: Int) async throws -> [Dubber]
    func episodeSources(releaseId: Int, typeId: Int) async throws -> [VideoSource]
    func episodes(releaseId: Int, typeId: Int, sourceId: Int) async throws -> [Episode]
    func episodeTarget(releaseId: Int, sourceId: Int, position: Int) async throws -> Episode
}

protocol StreamResolving: Sendable {
    func streams(for url: URL) async throws -> [VideoStream]
}

/// The two reads the search tab performs. A protocol seam keeps the model
/// testable without a URLSession stub, exactly like `CatalogAPI` and
/// `PlaybackAPI`.
protocol SearchAPI: Sendable {
    func filter(_ filter: FilterRequest, page: Int) async throws -> Page<AnimeRelease>
    func search(_ query: String, page: Int) async throws -> SearchResponse
}

protocol DubberDirectoryAPI: Sendable {
    func dubberDirectory() async throws -> [Dubber]
}

/// The verified collection reads (DOCS_API §16) plus the random release.
/// Mutations (favorite/create/edit/add/remove) stay out: no verified
/// contract for them is in hand yet, see 01_ARCHITECTURE.md §4.
protocol CollectionAPI: Sendable {
    func collection(id: Int) async throws -> CollectionDetailResponse
    func collectionReleases(id: Int, page: Int) async throws -> Page<AnimeRelease>
    func randomRelease() async throws -> AnimeRelease
}

/// The verified release comment reads (DOCS_API §17) plus interactive comment
/// mutations (sort, add, reply, edit, delete, vote, report) verified against APK.
protocol ReleaseCommentsAPI: Sendable {
    func releaseComments(releaseId: Int, page: Int) async throws -> Page<ReleaseComment>
    func releaseComments(releaseId: Int, page: Int, sort: Int) async throws -> Page<ReleaseComment>
    func commentReplies(commentId: Int, page: Int) async throws -> Page<ReleaseComment>
    func addReleaseComment(releaseId: Int, request: CommentAddRequest) async throws -> CommentAddResponse
    func editReleaseComment(commentId: Int, request: CommentEditRequest) async throws -> APIResult
    func deleteReleaseComment(commentId: Int) async throws -> APIResult
    func voteReleaseComment(commentId: Int, vote: Int) async throws -> APIResult
    func reportReleaseComment(_ request: ReleaseCommentReportRequest) async throws -> APIResult
}

extension ReleaseCommentsAPI {
    func releaseComments(releaseId: Int, page: Int, sort: Int) async throws -> Page<ReleaseComment> {
        try await releaseComments(releaseId: releaseId, page: page)
    }

    func addReleaseComment(releaseId: Int, request: CommentAddRequest) async throws -> CommentAddResponse {
        throw AnixartError.api(code: 401)
    }

    func editReleaseComment(commentId: Int, request: CommentEditRequest) async throws -> APIResult {
        throw AnixartError.api(code: 401)
    }

    func deleteReleaseComment(commentId: Int) async throws -> APIResult {
        throw AnixartError.api(code: 401)
    }

    func voteReleaseComment(commentId: Int, vote: Int) async throws -> APIResult {
        throw AnixartError.api(code: 401)
    }

    func reportReleaseComment(_ request: ReleaseCommentReportRequest) async throws -> APIResult {
        throw AnixartError.api(code: 401)
    }
}

/// The verified profile section reads (DOCS_API §18). Friend requests,
/// profile editing, privacy and badge showcase stay out: they need an
/// authorized test account (PRF03).
protocol ProfileSectionsAPI: Sendable {
    func profileFriends(id: Int, page: Int) async throws -> Page<ProfileFriend>
    func profileBadgeSections(id: Int) async throws -> ProfileBadgeSectionsResponse
    func profileBadgeSection(id: Int, categoryId: Int, page: Int) async throws -> Page<ProfileBadge>
    func profileListByProfile(profileId: Int, status: Int, page: Int) async throws -> Page<AnimeRelease>
    func profileCollections(profileId: Int, page: Int) async throws -> Page<ProfileCollection>
    func profileVideos(profileId: Int, page: Int) async throws -> Page<ProfileVideo>
}

/// The verified social feed reads (DOCS_API §14, AnixDart `FeedApi` /
/// `ChannelApi`, guest probes 03.12.2026: all three feed endpoints answer
/// `{"code":401}` without a token). `feed/latest` returns only the newest
/// article id, never a list. Mutations — subscribe/unsubscribe, votes,
/// reposts, article create/edit/delete, channel management — stay out:
/// they need an authorized test account (SOC03).
protocol FeedAPI: Sendable {
    func latestArticle() async throws -> LatestArticleResponse
    func latestArticles(page: Int) async throws -> Page<CommunityArticle>
    func feedArticles(page: Int, channelId: Int?, date: Int) async throws -> Page<CommunityArticle>
    func channel(id: Int) async throws -> ChannelResponse
    func channelSubscriptions(page: Int) async throws -> Page<FeedChannel>
    func channelArticles(channelId: Int, page: Int) async throws -> Page<CommunityArticle>
}

/// The notification inbox reads & mutations of DOCS_API §19 / `NotificationApi.java`.
protocol NotificationsAPI: Sendable {
    func notifications(_ endpoint: NotificationEndpoint, page: Int) async throws -> NotificationPage
    func notificationCount() async throws -> NotificationCountResponse
    func markNotificationsRead() async throws -> APIResult
    func deleteAllNotifications() async throws -> APIResult
    func deleteNotification(kind: NotificationKind, id: Int) async throws -> APIResult
}

extension NotificationsAPI {
    func deleteAllNotifications() async throws -> APIResult {
        throw AnixartError.api(code: 401)
    }

    func deleteNotification(kind: NotificationKind, id: Int) async throws -> APIResult {
        throw AnixartError.api(code: 401)
    }
}

/// The download variant of `episode/target` (DOCS_API §20). Separate from
/// `PlaybackAPI` so the many playback stubs in tests stay untouched.
protocol EpisodeDownloadAPI: Sendable {
    func episodeDownloadTarget(
        releaseId: Int,
        sourceId: Int,
        position: Int
    ) async throws -> EpisodeTargetResponse
}

extension AnixartAPIClient: CatalogAPI, PlaybackAPI, SearchAPI, DubberDirectoryAPI, CollectionAPI, ReleaseCommentsAPI, ProfileSectionsAPI, FeedAPI, NotificationsAPI, EpisodeDownloadAPI {}
extension VideoExtractorResolver: StreamResolving {}

/// Human readable names for providers that only offer an embedded web player.
/// They must never be handed to AVPlayer: AVPlayer cannot render an HTML page.
enum VideoProvider {
    static func displayName(for url: URL) -> String? {
        let host = url.host?.lowercased() ?? ""
        let names: [(String, String)] = [
            ("sibnet.ru", "Sibnet"),
            ("vk.com", "VK"),
            ("vkvideo.ru", "VK"),
            ("rutube.ru", "RuTube"),
            ("ok.ru", "OK"),
            ("mail.ru", "Mail.ru"),
            ("dailymotion.com", "Dailymotion"),
            ("youtube.com", "YouTube"),
            ("youtu.be", "YouTube"),
        ]
        return names.first { host == $0.0 || host.hasSuffix("." + $0.0) }?.1
    }

    static func isKnownWebOnly(_ url: URL) -> Bool {
        displayName(for: url) != nil
    }
}
