import Foundation

enum AnixartError: LocalizedError, Sendable {
    case invalidURL
    case invalidResponse
    case httpStatus(Int)
    case api(code: Int)
    case missingData(String)

    var errorDescription: String? {
        switch self {
        case .invalidURL: "Некорректный адрес API"
        case .invalidResponse: "Сервер вернул неизвестный ответ"
        case .httpStatus(let code):
            switch code {
            case 429: "Слишком много запросов. Подождите немного и повторите."
            case 400: "Сервер отклонил запрос (HTTP 400). Повторите через несколько секунд."
            default: "Ошибка сети: HTTP \(code)"
            }
        case .api(let code): "Anixart вернул ошибку \(code)"
        case .missingData(let name): "В ответе отсутствует \(name)"
        }
    }
}

private enum HTTPMethod: String { case get = "GET", post = "POST" }

private enum RequestBody: Sendable {
    case json(any Encodable & Sendable)
    case form([String: String])
    case multipart(Data, boundary: String)
}

private struct Endpoint: Sendable {
    var method: HTTPMethod = .get
    var path: String
    var query: [String: String] = [:]
    var body: RequestBody?
    var apiV2 = false
    var includesToken = true
    var allowedCodes: Set<Int> = [0]

    /// Safe read-only endpoints may retry across mirrors; mutating POST calls
    /// must execute once to avoid duplicate comments, posts, collections, or reports.
    var allowsRetry: Bool {
        if method == .get { return true }
        return path.hasPrefix("filter/")
            || path.hasPrefix("search/")
            || path.hasPrefix("discover/")
            || path.hasPrefix("collection/all/")
    }
}

actor AnixartAPIClient {
    static let versionCode = 26122809
    static let userAgent = "AnixartApp/11.3-26122809 (Android 15; SDK 35; arm64-v8a; google sdk_gphone64_arm64; ru)"
    static let defaultURL = URL(string: "https://api.anixsekai.com/")!
    static let backupURL = URL(string: "https://api-s.anixsekai.com/")!

    private var session: URLSession
    private var ownsSession = false
    private let decoder = JSONDecoder()
    private let encoder = JSONEncoder()
    private var token: String?
    private var baseURL = AnixartAPIClient.defaultURL
    private var mirrors = [AnixartAPIClient.defaultURL, AnixartAPIClient.backupURL]
    /// Bounded list of user-facing failures, shown in Settings diagnostics.
    /// Only path, host and reason — never query items or headers.
    private var failures: [APIFailureRecord] = []
    private static let failureLimit = 20

    init(
        session: URLSession = .shared,
        token: String? = nil,
        proxy: NetworkProxySettings? = nil,
        proxyPassword: String? = nil
    ) {
        if let proxy, proxy.isEnabled {
            self.session = URLSession(configuration: proxy.makeURLSessionConfiguration(password: proxyPassword))
            self.ownsSession = true
        } else {
            self.session = session
            self.ownsSession = false
        }
        self.token = token?.isEmpty == true ? nil : token
    }

    func applyProxy(_ settings: NetworkProxySettings, password: String?) {
        if ownsSession {
            session.invalidateAndCancel()
            ownsSession = false
        }
        if settings.isEnabled {
            session = URLSession(configuration: settings.makeURLSessionConfiguration(password: password))
            ownsSession = true
        } else {
            session = .shared
            ownsSession = false
        }
    }

    /// Tests connectivity against the current mirror (and proxy if enabled), returning latency in ms.
    func pingConnection() async throws -> (host: String, latencyMs: Int) {
        let started = Date()
        _ = try await configUrls()
        let ms = max(1, Int(Date().timeIntervalSince(started) * 1000))
        return (baseURL.host ?? baseURL.absoluteString, ms)
    }

    func setToken(_ token: String?) {
        self.token = token?.isEmpty == true ? nil : token
    }

    func hasToken() -> Bool {
        token != nil
    }

    func selectMirror(_ url: URL?) {
        guard let url else {
            baseURL = mirrors.first ?? Self.defaultURL
            return
        }
        guard Self.isTrustedAPI(url) else { return }
        baseURL = url
        if !mirrors.contains(url) { mirrors.insert(url, at: 0) }
    }

    func configuration() -> (selected: URL, mirrors: [URL]) {
        (baseURL, mirrors)
    }

    func recentFailures() -> [APIFailureRecord] {
        failures
    }

    func clearFailures() {
        failures.removeAll()
    }

    @discardableResult
    func refreshMirrors() async throws -> ConfigUrls {
        let config = try await configUrls()
        let raw = config.apiUrls.compactMap { URL(string: $0) }.filter(Self.isTrustedAPI)
        // Order shortest host first (primary) + up to 2 backup mirrors for clean automatic failover.
        var ordered = raw.sorted { ($0.host?.count ?? 999) < ($1.host?.count ?? 999) }
        for fallback in [Self.defaultURL, Self.backupURL] where !ordered.contains(fallback) {
            ordered.append(fallback)
        }
        let capped = Array(ordered.prefix(3))
        if !capped.isEmpty {
            mirrors = capped
            if !capped.contains(baseURL) { baseURL = capped[0] }
        }
        return config
    }

    func configUrls() async throws -> ConfigUrls {
        try await send(Endpoint(
            path: "config/urls",
            query: ["version_code": String(Self.versionCode), "is_beta": "true"],
            includesToken: false,
            allowedCodes: []
        ))
    }

    func configToggles() async throws -> ConfigToggles {
        try await send(Endpoint(
            path: "config/toggles",
            query: ["version_code": String(Self.versionCode), "is_beta": "false", "is_api_alt": "false"],
            allowedCodes: []
        ))
    }

    func bulletins() async throws -> BulletinResponse {
        try await send(Endpoint(
            path: "config/bulletins",
            query: ["version_code": String(Self.versionCode), "is_beta": "false"],
            includesToken: true
        ))
    }

    func filter(_ filter: FilterRequest, page: Int = 0) async throws -> Page<AnimeRelease> {
        try await send(Endpoint(
            method: .post,
            path: "filter/\(page)",
            query: ["extended_mode": "true"],
            body: .json(filter)
        ))
    }

    func search(_ query: String, page: Int = 0) async throws -> SearchResponse {
        try await send(Endpoint(
            method: .post,
            path: "search/releases/\(page)",
            body: .json(SearchRequest(query: query)),
            apiV2: true
        ))
    }

    func release(id: Int) async throws -> AnimeRelease {
        let response: ReleaseResponse = try await send(Endpoint(
            path: "release/\(id)",
            query: ["extended_mode": "true", "details": "true"]
        ))
        guard let release = response.release else { throw AnixartError.missingData("release") }
        return release
    }

    func related(id: Int, page: Int = 0) async throws -> Page<AnimeRelease> {
        try await send(Endpoint(path: "related/\(id)/\(page)", apiV2: true))
    }

    func schedule() async throws -> ScheduleResponse {
        try await send(Endpoint(path: "schedule"))
    }

    func discoverHub() async throws -> DiscoverHub {
        try await send(Endpoint(path: "discover/hub"))
    }

    /// Verified live 03.12.2026 on collection 366143 (`release_count=100`,
    /// preview of 3, `releases=[]`): the detail carries metadata only.
    /// The full list comes from `collectionReleases` below. Unknown id
    /// answers `code=2`, which `send` surfaces as `AnixartError.api`.
    func collection(id: Int) async throws -> CollectionDetailResponse {
        try await send(Endpoint(path: "collection/\(id)"))
    }

    /// Pages start at 0, 25 per page. `total_page_count=0` lies here exactly
    /// like `/filter`, so the end is a short/empty page or no new ids.
    /// Verified live: pages 0-3 of 366143 hold 25 each, page 4 is empty.
    func collectionReleases(id: Int, page: Int = 0) async throws -> Page<AnimeRelease> {
        try await send(Endpoint(path: "collection/\(id)/releases/\(page)"))
    }

    func collectionHub() async throws -> CollectionHubResponse {
        try await send(Endpoint(path: "collection/hub"))
    }

    func collectionsAll(
        page: Int = 0,
        previousPage: Int = 0,
        whereFilter: Int = 1,
        sort: Int = 3
    ) async throws -> Page<ProfileCollection> {
        try await send(Endpoint(
            path: "collection/all/\(page)",
            query: [
                "previous_page": String(previousPage),
                "where": String(whereFilter),
                "sort": String(sort),
            ]
        ))
    }

    func releaseCollections(releaseId: Int, page: Int = 0, sort: Int = 1) async throws -> Page<ProfileCollection> {
        try await send(Endpoint(path: "collection/all/release/\(releaseId)/\(page)", query: ["sort": String(sort)]))
    }

    func myReleaseCollections(releaseId: Int, page: Int = 0) async throws -> Page<ProfileCollection> {
        try await send(Endpoint(path: "collectionMy/all/release/\(releaseId)/\(page)"))
    }

    func createCollection(_ request: CollectionCreateEditRequest) async throws -> CollectionCreateEditResponse {
        try await send(Endpoint(
            method: .post,
            path: "collectionMy/create",
            body: .json(request),
            allowedCodes: [0, 2, 3, 4, 5, 6, 7, 8, 9]
        ))
    }

    func editCollection(id: Int, request: CollectionCreateEditRequest) async throws -> CollectionCreateEditResponse {
        try await send(Endpoint(
            method: .post,
            path: "collectionMy/edit/\(id)",
            body: .json(request),
            allowedCodes: [0, 2, 3, 4, 5, 6, 7, 8, 9]
        ))
    }

    @discardableResult
    func deleteCollection(id: Int) async throws -> APIResult {
        try await send(Endpoint(
            path: "collectionMy/delete/\(id)",
            allowedCodes: [0, 2, 3, 4]
        ))
    }

    func editCollectionImage(collectionId: Int, imageData: Data) async throws -> CollectionEditImageResponse {
        let boundary = "AnixraBoundary-\(UUID().uuidString)"
        var body = Data()
        func append(_ string: String) {
            if let data = string.data(using: .utf8) { body.append(data) }
        }
        append("--\(boundary)\r\n")
        append("Content-Disposition: form-data; name=\"name\"\r\n\r\n")
        append("cover.jpg\r\n")
        append("--\(boundary)\r\n")
        append("Content-Disposition: form-data; name=\"image\"; filename=\"cover.jpg\"\r\n")
        append("Content-Type: image/jpeg\r\n\r\n")
        body.append(imageData)
        append("\r\n--\(boundary)--\r\n")
        return try await send(Endpoint(
            method: .post,
            path: "collectionMy/editImage/\(collectionId)",
            body: .multipart(body, boundary: boundary),
            allowedCodes: [0, CollectionEditImageResponse.collectionNotFoundCode]
        ))
    }

    func myCollectionReleases(collectionId: Int) async throws -> Page<AnimeRelease> {
        try await send(Endpoint(path: "collectionMy/\(collectionId)/releases"))
    }

    @discardableResult
    func addReleaseToCollection(collectionId: Int, releaseId: Int) async throws -> APIResult {
        try await send(Endpoint(path: "collectionMy/release/add/\(collectionId)", query: ["release_id": String(releaseId)]))
    }

    @discardableResult
    func removeReleaseFromCollection(collectionId: Int, releaseId: Int) async throws -> APIResult {
        try await send(Endpoint(path: "collectionMy/release/remove/\(collectionId)", query: ["release_id": String(releaseId)]))
    }

    func releaseReportReasons() async throws -> [ReleaseReportReason] {
        try await send(Endpoint(path: "report/release/reasons", allowedCodes: []))
    }

    @discardableResult
    func reportRelease(releaseId: Int, reasonId: Int, message: String) async throws -> APIResult {
        try await send(Endpoint(
            method: .post,
            path: "report/release",
            body: .json(ReleaseCommentReportRequest(entityId: releaseId, message: message, reason: reasonId))
        ))
    }

    /// Verified live 03.12.2026 (DOCS_API §17): pages from 0, 25 per page,
    /// `total_count=74` on release 20927; replies use `sort=2`.
    func releaseComments(releaseId: Int, page: Int = 0) async throws -> Page<ReleaseComment> {
        try await releaseComments(releaseId: releaseId, page: page, sort: 1)
    }

    func releaseComments(releaseId: Int, page: Int = 0, sort: Int = 1) async throws -> Page<ReleaseComment> {
        try await send(Endpoint(path: "release/comment/all/\(releaseId)/\(page)", query: ["sort": String(sort)]))
    }

    func commentReplies(commentId: Int, page: Int = 0) async throws -> Page<ReleaseComment> {
        try await send(Endpoint(path: "release/comment/replies/\(commentId)/\(page)", query: ["sort": "2"]))
    }

    func addReleaseComment(releaseId: Int, request: CommentAddRequest) async throws -> CommentAddResponse {
        try await send(Endpoint(method: .post, path: "release/comment/add/\(releaseId)", body: .json(request)))
    }

    func editReleaseComment(commentId: Int, request: CommentEditRequest) async throws -> APIResult {
        try await send(Endpoint(method: .post, path: "release/comment/edit/\(commentId)", body: .json(request)))
    }

    func deleteReleaseComment(commentId: Int) async throws -> APIResult {
        try await send(Endpoint(path: "release/comment/delete/\(commentId)"))
    }

    func voteReleaseComment(commentId: Int, vote: Int) async throws -> APIResult {
        try await send(Endpoint(path: "release/comment/vote/\(commentId)/\(vote)"))
    }

    func reportReleaseComment(_ request: ReleaseCommentReportRequest) async throws -> APIResult {
        try await send(Endpoint(method: .post, path: "report/comment/release", body: .json(request)))
    }

    func voteRelease(releaseId: Int, vote: Int) async throws -> APIResult {
        try await send(Endpoint(path: "release/vote/add/\(releaseId)/\(vote)"))
    }

    func deleteReleaseVote(releaseId: Int) async throws -> APIResult {
        try await send(Endpoint(path: "release/vote/delete/\(releaseId)"))
    }

    func releaseVideos(releaseId: Int) async throws -> ReleaseVideosResponse {
        try await send(Endpoint(path: "video/release/\(releaseId)"))
    }

    func releaseVideosPage(releaseId: Int, page: Int = 0) async throws -> Page<ProfileVideo> {
        try await send(Endpoint(path: "video/release/\(releaseId)/\(page)", includesToken: false))
    }

    func releaseVideoCategories() async throws -> [ReleaseVideoCategory] {
        let response: ReleaseVideoCategoriesResponse = try await send(Endpoint(
            path: "video/release/categories",
            includesToken: false
        ))
        return response.categories
    }

    func favoriteVideos(profileId: Int, page: Int = 0) async throws -> Page<ProfileVideo> {
        try await send(Endpoint(path: "releaseVideoFavorite/all/\(profileId)/\(page)"))
    }

    @discardableResult
    func addFavoriteVideo(id: Int) async throws -> APIResult {
        try await send(Endpoint(path: "releaseVideoFavorite/add/\(id)"))
    }

    @discardableResult
    func deleteFavoriteVideo(id: Int) async throws -> APIResult {
        try await send(Endpoint(path: "releaseVideoFavorite/delete/\(id)"))
    }

    func videoAppeals(page: Int = 0) async throws -> Page<ProfileVideo> {
        try await send(Endpoint(path: "video/appeal/profile/\(page)"))
    }

    func addVideoAppeal(_ request: ReleaseVideoAppealRequest) async throws -> ReleaseVideoAppealResponse {
        try await send(Endpoint(
            method: .post,
            path: "video/appeal/add",
            body: .json(request),
            allowedCodes: [0, 2, 3, 4, 5, 6, 7, 8, 9, 10]
        ))
    }

    func deleteVideoAppeal(appealId: Int) async throws -> ReleaseVideoAppealResponse {
        try await send(Endpoint(
            method: .post,
            path: "video/appeal/delete/\(appealId)",
            allowedCodes: [0, 8, 9]
        ))
    }

    func episodeReportReasons() async throws -> [ReleaseReportReason] {
        try await send(Endpoint(path: "report/episode/reasons", allowedCodes: []))
    }

    @discardableResult
    func reportEpisode(_ request: EpisodeReportRequest) async throws -> APIResult {
        try await send(Endpoint(
            method: .post,
            path: "report/episode",
            body: .json(request)
        ))
    }

    func collectionReportReasons() async throws -> [ReleaseReportReason] {
        try await send(Endpoint(path: "report/collection/reasons", allowedCodes: []))
    }

    @discardableResult
    func reportCollection(collectionId: Int, reasonId: Int, message: String) async throws -> APIResult {
        try await send(Endpoint(
            method: .post,
            path: "report/collection",
            body: .json(ReleaseCommentReportRequest(entityId: collectionId, message: message, reason: reasonId))
        ))
    }

    func randomFavoriteRelease() async throws -> AnimeRelease {
        let response: ReleaseResponse = try await send(Endpoint(
            path: "release/random/favorite",
            query: ["extended_mode": "true"]
        ))
        guard let release = response.release else { throw AnixartError.missingData("release") }
        return release
    }

    func randomProfileListRelease(profileId: Int, status: Int) async throws -> AnimeRelease {
        let response: ReleaseResponse = try await send(Endpoint(
            path: "release/random/profile/list/\(profileId)/\(status)",
            query: ["extended_mode": "true"]
        ))
        guard let release = response.release else { throw AnixartError.missingData("release") }
        return release
    }

    func randomCollectionRelease(collectionId: Int) async throws -> AnimeRelease {
        let response: ReleaseResponse = try await send(Endpoint(
            path: "release/collection/\(collectionId)/random",
            query: ["extended_mode": "true"]
        ))
        guard let release = response.release else { throw AnixartError.missingData("release") }
        return release
    }

    func releaseStreamingPlatforms(releaseId: Int) async throws -> Page<ReleaseStreamingPlatform> {
        try await send(Endpoint(path: "release/streaming/platform/\(releaseId)"))
    }

    /// Verified live 03.12.2026: `GET /release/random` returns `code=0`
    /// with a full `release` (id 17231 in the probe).
    func randomRelease() async throws -> AnimeRelease {
        let response: ReleaseResponse = try await send(Endpoint(
            path: "release/random",
            query: ["extended_mode": "true"]
        ))
        guard let release = response.release else { throw AnixartError.missingData("release") }
        return release
    }

    /// `GET feed/latest` is NOT the feed list: in AnixDart and AnixartJS it
    /// decodes as `LatestArticleResponse {code, articleId}` — the id of the
    /// newest article only. Guest probe 03.12.2026: HTTP 200, `{"code":401}`.
    func latestArticle() async throws -> LatestArticleResponse {
        try await send(Endpoint(path: "feed/latest"))
    }

    /// The fresh feed: `GET feed/latest/all/{page}`, pages from 0, a
    /// `Page<CommunityArticle>` (`content[]`). Guest probe 03.12.2026:
    /// HTTP 200, `{"code":401}` — a signed-in account is required, and the
    /// 401 must surface as sign-in, never as an empty feed.
    func latestArticles(page: Int = 0) async throws -> Page<CommunityArticle> {
        try await send(Endpoint(path: "feed/latest/all/\(page)"))
    }

    /// The personal feed: `GET feed/all/{page}` with `date` always sent
    /// (AnixartJS: without it the server returns an empty answer; default 0)
    /// and an optional `channel_id`. Guest probe 03.12.2026: HTTP 200,
    /// `{"code":401}`.
    func feedArticles(page: Int = 0, channelId: Int? = nil, date: Int = 0) async throws -> Page<CommunityArticle> {
        var query: [String: String] = ["date": String(date)]
        if let channelId { query["channel_id"] = String(channelId) }
        return try await send(Endpoint(path: "feed/all/\(page)", query: query))
    }

    /// Channel by id: `GET channel/{id}` -> `{code, channel, suggestion_count}`.
    /// Read only; subscribe/unsubscribe and other mutations stay out until an
    /// authorized test account exists (SOC03).
    func channel(id: Int) async throws -> ChannelResponse {
        try await send(Endpoint(path: "channel/\(id)"))
    }

    /// Subscriptions of the signed-in account:
    /// `GET channel/subscription/all/{page}?sort={sort}`, pages from 0.
    func channelSubscriptions(page: Int = 0) async throws -> Page<FeedChannel> {
        try await channelSubscriptions(page: page, sort: 1)
    }

    func channelSubscriptions(page: Int, sort: Int) async throws -> Page<FeedChannel> {
        try await send(Endpoint(path: "channel/subscription/all/\(page)", query: ["sort": String(sort)]))
    }

    func channelSubscriptionCount() async throws -> SubscriptionCountResponse {
        try await send(Endpoint(path: "channel/subscription/count"))
    }

    func channelRecommendations(
        page: Int = 0,
        isBlog: Bool? = nil,
        excludeSubscribed: Bool? = nil
    ) async throws -> Page<FeedChannel> {
        var query: [String: String] = [:]
        if let isBlog { query["is_blog"] = isBlog ? "true" : "false" }
        if let excludeSubscribed { query["exclude_subscribed"] = excludeSubscribed ? "true" : "false" }
        return try await send(Endpoint(path: "channel/recommendations/\(page)", query: query))
    }

    func channels(page: Int = 0, filter: ChannelsFilterRequest) async throws -> Page<FeedChannel> {
        try await send(Endpoint(method: .post, path: "channel/all/\(page)", body: .json(filter)))
    }

    func blog(profileId: Int) async throws -> ChannelResponse {
        try await send(Endpoint(path: "channel/blog/\(profileId)", allowedCodes: [0, 2]))
    }

    func createBlog() async throws -> BlogCreateResponse {
        try await send(Endpoint(method: .post, path: "channel/blog/create"))
    }

    func createChannel(_ request: ChannelCreateEditRequest) async throws -> ChannelCreateEditResponse {
        try await send(Endpoint(method: .post, path: "channel/create", body: .json(request)))
    }

    func editChannel(id: Int, request: ChannelCreateEditRequest) async throws -> ChannelCreateEditResponse {
        try await send(Endpoint(method: .post, path: "channel/edit/\(id)", body: .json(request)))
    }

    func deleteChannel(id: Int) async throws -> APIResult {
        try await send(Endpoint(method: .post, path: "channel/delete/\(id)"))
    }

    func uploadChannelAvatar(channelId: Int, imageData: Data) async throws -> ChannelUploadCoverAvatarResponse {
        let (body, boundary) = Self.makeImageMultipart(partName: "image", filename: "avatar.jpg", mimeType: "image/jpeg", data: imageData)
        return try await send(Endpoint(
            method: .post,
            path: "channel/avatar/upload/\(channelId)",
            body: .multipart(body, boundary: boundary)
        ))
    }

    func uploadChannelCover(channelId: Int, imageData: Data) async throws -> ChannelUploadCoverAvatarResponse {
        let (body, boundary) = Self.makeImageMultipart(partName: "image", filename: "cover.jpg", mimeType: "image/jpeg", data: imageData)
        return try await send(Endpoint(
            method: .post,
            path: "channel/cover/upload/\(channelId)",
            body: .multipart(body, boundary: boundary)
        ))
    }

    func deleteChannelCover(channelId: Int) async throws -> ChannelUploadCoverAvatarResponse {
        try await send(Endpoint(method: .post, path: "channel/cover/delete/\(channelId)"))
    }

    func muteChannel(id: Int) async throws -> APIResult {
        try await send(Endpoint(method: .post, path: "channel/mute/\(id)"))
    }

    func unmuteChannel(id: Int) async throws -> APIResult {
        try await send(Endpoint(method: .post, path: "channel/unmute/\(id)"))
    }

    func mutedChannels(page: Int = 0) async throws -> Page<FeedChannel> {
        try await send(Endpoint(path: "channel/mute/all/\(page)"))
    }

    // MARK: - Channel Notifications (Anixart 11)

    func disableChannelNotifications(channelId: Int) async throws -> ChannelNotificationsResponse {
        try await send(Endpoint(
            method: .post,
            path: "channel/notifications/disable/\(channelId)",
            allowedCodes: [
                0,
                ChannelNotificationsResponse.channelNotFoundCode,
                ChannelNotificationsResponse.subscriptionNotExistsCode,
            ]
        ))
    }

    func enableChannelNotifications(channelId: Int) async throws -> ChannelNotificationsResponse {
        try await send(Endpoint(
            method: .post,
            path: "channel/notifications/enable/\(channelId)",
            allowedCodes: [
                0,
                ChannelNotificationsResponse.channelNotFoundCode,
                ChannelNotificationsResponse.subscriptionNotExistsCode,
            ]
        ))
    }

    func disabledNotificationChannels(afterTitle: String? = nil, afterId: Int? = nil) async throws -> Page<FeedChannel> {
        var query: [String: String] = [:]
        if let afterTitle, !afterTitle.isEmpty {
            query["after_title"] = afterTitle
        }
        if let afterId, afterId > 0 {
            query["after_id"] = String(afterId)
        }
        return try await send(Endpoint(path: "channel/notifications/disabled", query: query))
    }

    func channelEditorAvailable(
        channelId: Int,
        isSuggestion: Bool = false,
        isEditMode: Bool = false
    ) async throws -> EditorAvailableResponse {
        try await send(Endpoint(
            path: "channel/\(channelId)/editor/available",
            query: [
                "is_suggestion": isSuggestion ? "true" : "false",
                "is_edit_mode": isEditMode ? "true" : "false",
            ]
        ))
    }

    func editorAvailableChannels(onlySubscribed: Bool? = nil) async throws -> EditorChannelsResponse {
        var query: [String: String] = [:]
        if let onlySubscribed { query["only_subscribed"] = onlySubscribed ? "true" : "false" }
        return try await send(Endpoint(path: "channel/editor/available/all", query: query))
    }

    func channelPermissions(channelId: Int, page: Int = 0, permission: Int = 1) async throws -> Page<ChannelProfile> {
        try await send(Endpoint(
            method: .post,
            path: "channel/\(channelId)/permission/all/\(page)",
            body: .json(ChannelPermissionsFilterRequest(permission: permission))
        ))
    }

    func manageChannelPermission(channelId: Int, request: ChannelPermissionManageRequest) async throws -> APIResult {
        try await send(Endpoint(
            method: .post,
            path: "channel/\(channelId)/permission/manage",
            body: .json(request)
        ))
    }

    func channelBlocks(channelId: Int, page: Int = 0) async throws -> Page<ChannelProfile> {
        try await send(Endpoint(path: "channel/\(channelId)/block/all/\(page)"))
    }

    func manageChannelBlock(channelId: Int, request: ChannelBlockManageRequest) async throws -> APIResult {
        try await send(Endpoint(
            method: .post,
            path: "channel/\(channelId)/block/manage",
            body: .json(request)
        ))
    }

    func searchChannelSubscribers(channelId: Int, query: String = "", page: Int = 0) async throws -> Page<ChannelProfile> {
        try await send(Endpoint(
            method: .post,
            path: "search/channel/\(channelId)/subscribers/\(page)",
            body: .json(SearchRequest(query: query))
        ))
    }

    /// Articles of one channel: `POST channel/{id}/article/all/{page}`,
    /// pages from 0 (POST with no body, as in AnixDart `ChannelApi.articles`).
    func channelArticles(channelId: Int, page: Int = 0) async throws -> Page<CommunityArticle> {
        try await send(Endpoint(method: .post, path: "channel/\(channelId)/article/all/\(page)"))
    }

    func subscribeChannel(id: Int) async throws -> APIResult {
        try await send(Endpoint(method: .post, path: "channel/subscribe/\(id)"))
    }

    func unsubscribeChannel(id: Int) async throws -> APIResult {
        try await send(Endpoint(method: .post, path: "channel/unsubscribe/\(id)"))
    }

    func article(id: Int) async throws -> ArticleResponse {
        try await send(Endpoint(path: "article/\(id)"))
    }

    func createArticle(channelId: Int, request: ArticleCreateEditRequest) async throws -> ArticleCreateEditResponse {
        try await send(Endpoint(method: .post, path: "article/create/\(channelId)", body: .json(request)))
    }

    func editArticle(articleId: Int, request: ArticleCreateEditRequest) async throws -> ArticleCreateEditResponse {
        try await send(Endpoint(method: .post, path: "article/edit/\(articleId)", body: .json(request)))
    }

    func deleteArticle(articleId: Int) async throws -> APIResult {
        try await send(Endpoint(method: .post, path: "article/delete/\(articleId)"))
    }

    func pinArticle(articleId: Int, isPinned: Bool) async throws -> APIResult {
        try await send(Endpoint(
            path: "article/edit/pinned/\(articleId)",
            query: ["is_pinned": isPinned ? "true" : "false"]
        ))
    }

    func muteArticle(articleId: Int) async throws -> APIResult {
        try await send(Endpoint(path: "article/mute/\(articleId)"))
    }

    func unmuteArticle(articleId: Int) async throws -> APIResult {
        try await send(Endpoint(path: "article/unmute/\(articleId)"))
    }

    func voteArticle(id: Int, vote: Int) async throws -> APIResult {
        try await send(Endpoint(path: "article/vote/\(id)/\(vote)"))
    }

    func articleVotes(articleId: Int, page: Int = 0, sort: Int = 0) async throws -> Page<ProfileSnippet> {
        try await send(Endpoint(
            method: .post,
            path: "article/votes/\(articleId)/\(page)",
            query: ["sort": String(sort)]
        ))
    }

    func articleReposts(articleId: Int, page: Int = 0, sort: Int = 1) async throws -> Page<CommunityArticle> {
        try await send(Endpoint(
            path: "article/reposts/\(articleId)/\(page)",
            query: ["sort": String(sort)]
        ))
    }

    func articleSuggestions(channelId: Int, page: Int = 0) async throws -> Page<CommunityArticle> {
        try await send(Endpoint(
            method: .post,
            path: "article/suggestion/all/\(page)",
            body: .json(ArticleSuggestionsFilterRequest(channelId: channelId))
        ))
    }

    func createArticleSuggestion(
        channelId: Int,
        request: ArticleSuggestionCreateEditRequest
    ) async throws -> ArticleCreateEditResponse {
        try await send(Endpoint(
            method: .post,
            path: "article/suggestion/create/\(channelId)",
            body: .json(request)
        ))
    }

    func publishArticleSuggestion(suggestionId: Int, isSigned: Bool) async throws -> ArticleCreateEditResponse {
        try await send(Endpoint(
            method: .post,
            path: "article/suggestion/publish/\(suggestionId)",
            query: ["is_signed": isSigned ? "true" : "false"]
        ))
    }

    func deleteArticleSuggestion(suggestionId: Int) async throws -> APIResult {
        try await send(Endpoint(method: .post, path: "article/suggestion/delete/\(suggestionId)"))
    }

    func articleComments(articleId: Int, page: Int = 0, sort: Int = 1) async throws -> Page<ReleaseComment> {
        try await send(Endpoint(path: "article/comment/all/\(articleId)/\(page)", query: ["sort": String(sort)]))
    }

    func articlePopularComments(articleId: Int) async throws -> Page<ReleaseComment> {
        try await send(Endpoint(path: "article/comment/all/\(articleId)/popular"))
    }

    func articleCommentReplies(commentId: Int, page: Int = 0, sort: Int = 2) async throws -> Page<ReleaseComment> {
        try await send(Endpoint(
            method: .post,
            path: "article/comment/replies/\(commentId)/\(page)",
            query: ["sort": String(sort)]
        ))
    }

    func addArticleComment(articleId: Int, request: CommentAddRequest) async throws -> CommentAddResponse {
        try await send(Endpoint(method: .post, path: "article/comment/add/\(articleId)", body: .json(request)))
    }

    func editArticleComment(commentId: Int, request: CommentEditRequest) async throws -> APIResult {
        try await send(Endpoint(method: .post, path: "article/comment/edit/\(commentId)", body: .json(request)))
    }

    func deleteArticleComment(commentId: Int) async throws -> APIResult {
        try await send(Endpoint(path: "article/comment/delete/\(commentId)"))
    }

    func voteArticleComment(commentId: Int, vote: Int) async throws -> APIResult {
        try await send(Endpoint(path: "article/comment/vote/\(commentId)/\(vote)"))
    }

    func articleCommentVotes(commentId: Int, page: Int = 0, sort: Int = 0) async throws -> Page<ProfileSnippet> {
        try await send(Endpoint(
            method: .post,
            path: "article/comment/votes/\(commentId)/\(page)",
            query: ["sort": String(sort)]
        ))
    }

    func articleReportReasons() async throws -> [ReleaseReportReason] {
        try await send(Endpoint(path: "report/article/reasons"))
    }

    func reportArticle(articleId: Int, reasonId: Int, message: String) async throws -> APIResult {
        try await send(Endpoint(
            method: .post,
            path: "report/article",
            body: .json(ReleaseCommentReportRequest(entityId: articleId, message: message, reason: reasonId))
        ))
    }

    func articleCommentReportReasons() async throws -> [ReleaseReportReason] {
        try await send(Endpoint(path: "report/comment/article/reasons"))
    }

    func reportArticleComment(commentId: Int, reasonId: Int, message: String) async throws -> APIResult {
        try await send(Endpoint(
            method: .post,
            path: "report/comment/article",
            body: .json(ReleaseCommentReportRequest(entityId: commentId, message: message, reason: reasonId))
        ))
    }

    func channelReportReasons() async throws -> [ReleaseReportReason] {
        try await send(Endpoint(path: "report/channel/reasons"))
    }

    func reportChannel(channelId: Int, reasonId: Int, message: String) async throws -> APIResult {
        try await send(Endpoint(
            method: .post,
            path: "report/channel",
            body: .json(ReleaseCommentReportRequest(entityId: channelId, message: message, reason: reasonId))
        ))
    }

    private func executeEditorRequest(_ request: URLRequest, pathLabel: String) async throws -> (Data, HTTPURLResponse) {
        var timedRequest = request
        timedRequest.timeoutInterval = 20
        do {
            let (data, response) = try await session.data(for: timedRequest)
            guard let http = response as? HTTPURLResponse else {
                let err = AnixartError.invalidResponse
                recordFailure(path: pathLabel, host: "editor.anixsekai.com", error: err)
                throw err
            }
            return (data, http)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            if Task.isCancelled { throw CancellationError() }
            recordFailure(path: pathLabel, host: "editor.anixsekai.com", error: error)
            throw error
        }
    }

    /// Uploads an article image to Anixart's editor content server (`POST https://editor.anixsekai.com/content/upload`)
    /// using the short-lived `media_upload_token` returned by `GET channel/{id}/editor/available`.
    func uploadArticleMedia(imageData: Data, mediaUploadToken: String) async throws -> ArticleMediaItem {
        guard let url = URL(string: "https://editor.anixsekai.com/content/upload") else {
            throw AnixartError.invalidResponse
        }
        let (body, boundary) = Self.makeImageMultipart(
            partName: "file",
            filename: "image.jpg",
            mimeType: "image/jpeg",
            data: imageData
        )
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("Bearer \(mediaUploadToken)", forHTTPHeaderField: "Authorization")
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        request.httpBody = body
        let (data, http) = try await executeEditorRequest(request, pathLabel: "editor/content/upload")
        guard http.statusCode == 200 else {
            if http.statusCode == 413 { throw AnixartError.missingData("изображение слишком большое") }
            throw AnixartError.httpStatus(http.statusCode)
        }
        let decoded = try JSONDecoder().decode(ContentUploadResponse.self, from: data)
        guard decoded.success == 1, let file = decoded.file, !file.url.isEmpty else {
            throw AnixartError.invalidResponse
        }
        return ArticleMediaItem(
            id: file.id,
            hash: file.hash,
            url: file.url,
            width: max(file.width, 1),
            height: max(file.height, 1)
        )
    }

    /// Fetches rich embed metadata from Anixart's editor content server (`GET https://editor.anixsekai.com/embed/{service}?url=...`).
    func fetchArticleEmbed(url rawURL: String, mediaUploadToken: String) async throws -> ArticleEmbed {
        let lower = rawURL.lowercased()
        let service = (lower.contains("youtube.com") || lower.contains("youtu.be")) ? "youtube" : "link"
        var components = URLComponents(string: "https://editor.anixsekai.com/embed/\(service)")
        components?.queryItems = [URLQueryItem(name: "url", value: rawURL)]
        guard let url = components?.url else { throw AnixartError.invalidURL }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("Bearer \(mediaUploadToken)", forHTTPHeaderField: "Authorization")
        let (data, http) = try await executeEditorRequest(request, pathLabel: "editor/embed/\(service)")
        guard http.statusCode == 200 else {
            throw AnixartError.httpStatus(http.statusCode)
        }
        let decoded = try JSONDecoder().decode(ContentEmbedResponse.self, from: data)
        guard decoded.success == 1, !decoded.hash.isEmpty else {
            throw AnixartError.invalidResponse
        }
        return ArticleEmbed(
            hash: decoded.hash,
            url: rawURL,
            embed: decoded.embed,
            image: decoded.image,
            title: decoded.title,
            service: service,
            siteName: decoded.siteName.isEmpty ? (URL(string: rawURL)?.host ?? service) : decoded.siteName,
            description: decoded.description,
            width: decoded.width,
            height: decoded.height
        )
    }

    private static func makeImageMultipart(
        partName: String,
        filename: String,
        mimeType: String,
        data imageData: Data
    ) -> (Data, String) {
        let boundary = "AnixraBoundary-\(UUID().uuidString)"
        var body = Data()
        func append(_ string: String) {
            if let encoded = string.data(using: .utf8) { body.append(encoded) }
        }
        append("--\(boundary)\r\n")
        append("Content-Disposition: form-data; name=\"\(partName)\"; filename=\"\(filename)\"\r\n")
        append("Content-Type: \(mimeType)\r\n\r\n")
        body.append(imageData)
        append("\r\n--\(boundary)--\r\n")
        return (body, boundary)
    }

    func discoverRecommendations(page: Int = 0, previousPage: Int = 0) async throws -> Page<AnimeRelease> {
        try await send(Endpoint(
            method: .post,
            path: "discover/recommendations/\(page)",
            query: ["previous_page": String(previousPage)]
        ))
    }

    func discoverWatching(page: Int = 0) async throws -> Page<AnimeRelease> {
        try await send(Endpoint(method: .post, path: "discover/watching/\(page)"))
    }

    func searchProfiles(query: String, page: Int = 0) async throws -> Page<ProfileSnippet> {
        try await send(Endpoint(method: .post, path: "search/profiles/\(page)", body: .json(SearchRequest(query: query))))
    }

    func searchCollections(query: String, page: Int = 0) async throws -> Page<ProfileCollection> {
        try await send(Endpoint(method: .post, path: "search/collections/\(page)", body: .json(SearchRequest(query: query))))
    }

    func searchFavorites(query: String, page: Int = 0) async throws -> Page<AnimeRelease> {
        try await send(Endpoint(method: .post, path: "search/favorites/\(page)", body: .json(SearchRequest(query: query))))
    }

    func searchHistory(query: String, page: Int = 0) async throws -> Page<AnimeRelease> {
        try await send(Endpoint(method: .post, path: "search/history/\(page)", body: .json(SearchRequest(query: query))))
    }

    func searchProfileList(status: Int, query: String, page: Int = 0) async throws -> Page<AnimeRelease> {
        try await send(Endpoint(method: .post, path: "search/profile/list/\(status)/\(page)", body: .json(SearchRequest(query: query))))
    }

    func searchFavoriteCollections(query: String, page: Int = 0) async throws -> Page<ProfileCollection> {
        try await send(Endpoint(method: .post, path: "search/favoriteCollections/\(page)", body: .json(SearchRequest(query: query))))
    }

    func searchFeed(query: String, searchBy: Int = 0, page: Int = 0) async throws -> FeedSearchResponse {
        try await send(Endpoint(
            method: .post,
            path: "search/feed/\(page)",
            body: .json(SearchRequest(query: query, searchBy: searchBy))
        ))
    }

    func searchChannelArticles(channelId: Int, query: String, page: Int = 0) async throws -> Page<CommunityArticle> {
        try await send(Endpoint(
            method: .post,
            path: "search/articles/\(page)",
            body: .json(ArticlesSearchRequest(channelId: channelId, query: query))
        ))
    }

    func searchArticles(query: String, page: Int = 0) async throws -> Page<CommunityArticle> {
        let feed = try await searchFeed(query: query, searchBy: query.hasPrefix("#") ? 1 : 0, page: page)
        return feed.articles ?? Page(content: [], totalCount: 0, totalPageCount: 0, currentPage: page)
    }

    func searchChannels(query: String, page: Int = 0) async throws -> Page<FeedChannel> {
        try await send(Endpoint(
            method: .post,
            path: "search/channels/\(page)",
            body: .json(ChannelsSearchRequest(query: query))
        ))
    }

    func searchProfileCollections(profileId: Int, query: String, page: Int = 0) async throws -> Page<ProfileCollection> {
        try await send(Endpoint(
            method: .post,
            path: "search/profileCollections/\(profileId)/\(page)",
            body: .json(SearchRequest(query: query))
        ))
    }

    func searchProfileFriends(profileId: Int, query: String, page: Int = 0) async throws -> Page<ProfileFriend> {
        try await send(Endpoint(
            method: .post,
            path: "search/profile/friends/\(profileId)/\(page)",
            body: .json(SearchRequest(query: query))
        ))
    }

    func profileDetail(id: Int) async throws -> ProfileDetailResponse {
        try await send(Endpoint(path: "profile/\(id)"))
    }

    func sendFriendRequest(profileId: Int) async throws -> APIResult {
        try await send(Endpoint(path: "profile/friend/request/send/\(profileId)"))
    }

    func removeFriendRequest(profileId: Int) async throws -> APIResult {
        try await send(Endpoint(path: "profile/friend/request/remove/\(profileId)"))
    }

    func blockProfile(profileId: Int) async throws -> APIResult {
        try await send(Endpoint(path: "profile/blocklist/add/\(profileId)"))
    }

    func unblockProfile(profileId: Int) async throws -> APIResult {
        try await send(Endpoint(path: "profile/blocklist/remove/\(profileId)"))
    }

    func blockList(page: Int = 0) async throws -> Page<ProfileSnippet> {
        try await send(Endpoint(path: "profile/blocklist/all/\(page)"))
    }

    func editProfileStatus(_ status: String) async throws -> APIResult {
        struct StatusRequest: Encodable, Sendable { let status: String }
        return try await send(Endpoint(method: .post, path: "profile/preference/status/edit", body: .json(StatusRequest(status: status))))
    }

    func profilePreferences() async throws -> ProfilePreferenceResponse {
        try await send(Endpoint(path: "profile/preference/my"))
    }

    func profileSocial() async throws -> ProfileSocialResponse {
        try await send(Endpoint(path: "profile/preference/social"))
    }

    func editProfileSocial(_ request: SocialPagesEditRequest) async throws -> APIResult {
        try await send(Endpoint(method: .post, path: "profile/preference/social/edit", body: .json(request)))
    }

    func changeLogin(_ login: String) async throws -> APIResult {
        try await send(Endpoint(method: .post, path: "profile/preference/login/change", query: ["login": login]))
    }

    func deleteProfileAvatar() async throws -> APIResult {
        try await send(Endpoint(path: "profile/preference/avatar/delete"))
    }

    func uploadProfileAvatar(imageData: Data) async throws -> ProfilePreferenceResponse {
        let boundary = "AnixraBoundary-\(UUID().uuidString)"
        var body = Data()
        func append(_ string: String) {
            if let data = string.data(using: .utf8) { body.append(data) }
        }
        append("--\(boundary)\r\n")
        append("Content-Disposition: form-data; name=\"name\"\r\n\r\n")
        append("avatar.jpg\r\n")
        append("--\(boundary)\r\n")
        append("Content-Disposition: form-data; name=\"image\"; filename=\"avatar.jpg\"\r\n")
        append("Content-Type: image/jpeg\r\n\r\n")
        body.append(imageData)
        append("\r\n--\(boundary)--\r\n")
        return try await send(Endpoint(
            method: .post,
            path: "profile/preference/avatar/edit",
            body: .multipart(body, boundary: boundary)
        ))
    }

    func editPrivacyStats(_ permission: Int) async throws -> APIResult {
        try await send(Endpoint(method: .post, path: "profile/preference/privacy/stats/edit", body: .json(PrivacyEditRequest(permission: permission))))
    }

    func editPrivacyCounts(_ permission: Int) async throws -> APIResult {
        try await send(Endpoint(method: .post, path: "profile/preference/privacy/counts/edit", body: .json(PrivacyEditRequest(permission: permission))))
    }

    func editPrivacySocial(_ permission: Int) async throws -> APIResult {
        try await send(Endpoint(method: .post, path: "profile/preference/privacy/social/edit", body: .json(PrivacyEditRequest(permission: permission))))
    }

    func editPrivacyFriendRequests(_ permission: Int) async throws -> APIResult {
        try await send(Endpoint(method: .post, path: "profile/preference/privacy/friendRequests/edit", body: .json(PrivacyEditRequest(permission: permission))))
    }

    func toggleIncognito() async throws -> APIResult {
        try await send(Endpoint(path: "profile/preference/privacy/incognito/edit"))
    }

    func changePassword(current: String, new: String) async throws -> APIResult {
        try await send(Endpoint(method: .post, path: "profile/preference/password/change", body: .form(["current": current, "new": new])))
    }

    func profileFriends(id: Int, page: Int = 0) async throws -> Page<ProfileFriend> {
        try await send(Endpoint(path: "profile/friend/all/\(id)/\(page)"))
    }

    func profileBadgeSections(id: Int) async throws -> ProfileBadgeSectionsResponse {
        try await send(Endpoint(path: "profile/\(id)/badge/list"))
    }

    func profileBadgeSection(id: Int, categoryId: Int, page: Int = 0) async throws -> Page<ProfileBadge> {
        try await send(Endpoint(path: "profile/\(id)/badge/list/\(categoryId)/\(page)"))
    }

    func profileListByProfile(profileId: Int, status: Int, page: Int = 0) async throws -> Page<AnimeRelease> {
        try await send(Endpoint(path: "profile/list/all/\(profileId)/\(status)/\(page)"))
    }

    func profileCollections(profileId: Int, page: Int = 0) async throws -> Page<ProfileCollection> {
        try await send(Endpoint(path: "collection/all/profile/\(profileId)/\(page)"))
    }

    func profileVideos(profileId: Int, page: Int = 0) async throws -> Page<ProfileVideo> {
        try await send(Endpoint(path: "video/profile/\(profileId)/\(page)"))
    }

    func dubberDirectory() async throws -> [Dubber] {
        let response: DubberListResponse = try await send(Endpoint(path: "type/all"))
        return response.types
    }

    // MARK: - Notifications (DOCS_API §19)

    /// One page of one notification feed. `all` is the polymorphic feed of the
    /// official app; the other paths are its filtered tabs. Every path needs a
    /// token: a guest gets HTTP 200 with `{"code":401}`.
    func notifications(_ endpoint: NotificationEndpoint, page: Int = 0) async throws -> NotificationPage {
        try await send(Endpoint(path: "notification/\(endpoint.path)/\(page)"))
    }

    func notificationCount() async throws -> NotificationCountResponse {
        try await send(Endpoint(path: "notification/count"))
    }

    /// Marks every notification read.
    @discardableResult
    func markNotificationsRead() async throws -> APIResult {
        try await send(Endpoint(path: "notification/read"))
    }

    /// Deletes every notification (`GET notification/delete/all`, `NotificationApi.java:39`).
    @discardableResult
    func deleteAllNotifications() async throws -> APIResult {
        try await send(Endpoint(path: "notification/delete/all"))
    }

    /// Deletes a single notification (`NotificationApi.java:42-67`).
    @discardableResult
    func deleteNotification(kind: NotificationKind, id: Int) async throws -> APIResult {
        try await send(Endpoint(path: kind.deletePath(id: id)))
    }

    func notificationPreferences() async throws -> NotificationPreferencesResponse {
        try await send(Endpoint(path: "profile/preference/notification/my"))
    }

    @discardableResult
    func toggleNotificationPreference(_ toggle: NotificationPreferenceToggle) async throws -> APIResult {
        try await send(Endpoint(path: toggle.path))
    }

    func profileHealthStatus() async throws -> ProfileHealthStatusResponse {
        try await send(Endpoint(path: "profile/health/status"))
    }

    func accountEnforcements(page: Int = 0) async throws -> [ProfileEnforcementItem] {
        try await send(Endpoint(path: "profile/health/enforcement/account/all/\(page)", allowedCodes: []))
    }

    func contentEnforcements(page: Int = 0) async throws -> [ProfileEnforcementItem] {
        try await send(Endpoint(path: "profile/health/enforcement/content/all/\(page)", allowedCodes: []))
    }

    func enforcementDetail(id: Int) async throws -> ProfileEnforcementDetailResponse {
        try await send(Endpoint(path: "profile/health/enforcement/\(id)"))
    }

    @discardableResult
    func submitEnforcementAppeal(enforcementId: Int, message: String) async throws -> APIResult {
        try await send(Endpoint(
            method: .post,
            path: "profile/health/enforcement/\(enforcementId)/appeal",
            body: .json(ProfileEnforcementAppealRequest(message: message)),
            allowedCodes: [0, 2, 3, 4, 5]
        ))
    }

    @discardableResult
    func editEpisodeWidgetPreference(hidden: Bool) async throws -> APIResult {
        try await send(Endpoint(
            method: .post,
            path: "profile/preference/episode-widget/edit",
            query: ["hidden": hidden ? "true" : "false"]
        ))
    }

    func exportBookmarks(profileLists: [Int], sort: Int? = nil) async throws -> BookmarksExportResponse {
        var query: [String: String] = [:]
        if let sort { query["sort"] = String(sort) }
        return try await send(Endpoint(
            method: .post,
            path: "export/bookmarks",
            query: query,
            body: .json(BookmarksExportRequest(bookmarksExportProfileLists: profileLists)),
            allowedCodes: [0, 2, 3]
        ))
    }

    func profileLoginHistory(id: Int, page: Int = 0) async throws -> Page<ProfileLoginHistoryItem> {
        try await send(Endpoint(path: "profile/login/history/all/\(id)/\(page)"))
    }

    func publicProfileSocial(id: Int) async throws -> ProfileSocialResponse {
        try await send(Endpoint(path: "profile/social/\(id)"))
    }

    // MARK: - Profile 3.0 (Stage 7 Module 5)

    func equipProfileBadge(badgeId: Int) async throws -> ProfileBadgeResponse {
        try await send(Endpoint(path: "profile/preference/badge/edit/\(badgeId)"))
    }

    func removeProfileBadge() async throws -> APIResult {
        try await send(Endpoint(path: "profile/preference/badge/remove"))
    }

    func pinShowcaseBadge(badgeId: Int) async throws -> ProfileBadgeShowcaseResponse {
        try await send(Endpoint(
            method: .post,
            path: "profile/preference/badge/showcase/pin/\(badgeId)",
            allowedCodes: [0, 2, 3]
        ))
    }

    func unpinShowcaseBadge(badgeId: Int) async throws -> ProfileBadgeShowcaseResponse {
        try await send(Endpoint(
            method: .post,
            path: "profile/preference/badge/showcase/unpin/\(badgeId)",
            allowedCodes: [0, 2, 3]
        ))
    }

    func reorderShowcaseBadges(ids: [Int]) async throws -> ProfileBadgeShowcaseResponse {
        struct ReorderRequest: Encodable, Sendable { let ids: [Int] }
        return try await send(Endpoint(
            method: .post,
            path: "profile/preference/badge/showcase/reorder",
            body: .json(ReorderRequest(ids: ids)),
            allowedCodes: [0, 2, 3]
        ))
    }

    func previewAchievement(code: String) async throws -> AchievementPreviewResponse {
        let encoded = code.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? code
        return try await send(Endpoint(path: "achievement/preview/\(encoded)", includesToken: false, allowedCodes: [0, 2, 3, 4, 5]))
    }

    func claimAchievement(code: String, badgeId: Int? = nil) async throws -> AchievementClaimResponse {
        let encoded = code.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? code
        var query: [String: String] = [:]
        if let badgeId { query["badge_id"] = String(badgeId) }
        return try await send(Endpoint(
            path: "achievement/get/\(encoded)",
            query: query,
            allowedCodes: [0, 2, 3, 4, 5, 6]
        ))
    }

    func selectPinnedSection(id: Int) async throws -> APIResult {
        struct SectionRequest: Encodable, Sendable { let id: Int }
        return try await send(Endpoint(
            method: .post,
            path: "profile/preference/section/edit",
            body: .json(SectionRequest(id: id))
        ))
    }

    func selectProfileTheme(id: Int) async throws -> APIResult {
        struct ThemeRequest: Encodable, Sendable { let id: Int }
        return try await send(Endpoint(
            method: .post,
            path: "profile/preference/themes/edit",
            body: .json(ThemeRequest(id: id)),
            allowedCodes: [0, 2, 3]
        ))
    }

    func sendFriendRequestDetailed(profileId: Int) async throws -> SendFriendRequestResponse {
        try await send(Endpoint(
            path: "profile/friend/request/send/\(profileId)",
            allowedCodes: [0, 2, 3, 4, 5, 6, 7, 8, 9]
        ))
    }

    func hideFriendRequest(profileId: Int) async throws -> APIResult {
        try await send(Endpoint(path: "profile/friend/request/hide/\(profileId)"))
    }

    func friendRecommendations() async throws -> Page<ProfileFriend> {
        try await send(Endpoint(path: "profile/friend/recommendations"))
    }

    func incomingFriendRequests(page: Int = 0) async throws -> Page<ProfileFriend> {
        try await send(Endpoint(path: "profile/friend/requests/in/\(page)"))
    }

    func outgoingFriendRequests(page: Int = 0) async throws -> Page<ProfileFriend> {
        try await send(Endpoint(path: "profile/friend/requests/out/\(page)"))
    }

    func profileVotedReleases(profileId: Int, page: Int = 0, sort: Int = 1) async throws -> Page<AnimeRelease> {
        try await send(Endpoint(
            path: "profile/vote/release/voted/\(profileId)/\(page)",
            query: ["sort": String(sort)]
        ))
    }

    func profileUnvotedReleases(page: Int = 0) async throws -> Page<AnimeRelease> {
        try await send(Endpoint(path: "profile/vote/release/unvoted/\(page)"))
    }

    func profileReleaseComments(profileId: Int, page: Int = 0, sort: Int = 1) async throws -> Page<ProfilePolymorphicComment> {
        try await send(Endpoint(
            path: "release/comment/all/profile/\(profileId)/\(page)",
            query: ["sort": String(sort)]
        ))
    }

    func profileCollectionComments(profileId: Int, page: Int = 0, sort: Int = 1) async throws -> Page<ProfilePolymorphicComment> {
        try await send(Endpoint(
            path: "collection/comment/all/profile/\(profileId)/\(page)",
            query: ["sort": String(sort)]
        ))
    }

    func profileArticleComments(profileId: Int, page: Int = 0, sort: Int = 1) async throws -> Page<ProfilePolymorphicComment> {
        try await send(Endpoint(
            path: "article/comment/all/profile/\(profileId)/\(page)",
            query: ["sort": String(sort)]
        ))
    }

    func profileRoleMembers(roleId: Int, page: Int = 0) async throws -> Page<ProfileRoleMember> {
        try await send(Endpoint(path: "role/all/\(page)/\(roleId)"))
    }

    func clearLoginHistory() async throws -> APIResult {
        try await send(Endpoint(method: .post, path: "profile/preference/login/history/delete"))
    }

    func profileReportReasons() async throws -> [ReleaseReportReason] {
        try await send(Endpoint(path: "report/profile/reasons"))
    }

    func reportProfile(profileId: Int, reasonId: Int, message: String) async throws -> APIResult {
        try await send(Endpoint(
            method: .post,
            path: "report/profile",
            body: .json(ReleaseCommentReportRequest(entityId: profileId, message: message, reason: reasonId))
        ))
    }

    func episodeTypes(releaseId: Int) async throws -> [Dubber] {
        let response: DubberListResponse = try await send(Endpoint(path: "episode/\(releaseId)"))
        return response.types
    }

    func episodeSources(releaseId: Int, typeId: Int) async throws -> [VideoSource] {
        let response: SourcesResponse = try await send(Endpoint(path: "episode/\(releaseId)/\(typeId)"))
        return response.sources
    }

    func episodes(releaseId: Int, typeId: Int, sourceId: Int) async throws -> [Episode] {
        try await episodes(releaseId: releaseId, typeId: typeId, sourceId: sourceId, sort: 1)
    }

    func episodes(releaseId: Int, typeId: Int, sourceId: Int, sort: Int) async throws -> [Episode] {
        let response: EpisodesResponse = try await send(Endpoint(
            path: "episode/\(releaseId)/\(typeId)/\(sourceId)",
            query: ["sort": String(sort)]
        ))
        return response.episodes
    }

    @discardableResult
    func pinDubber(releaseId: Int, typeId: Int) async throws -> APIResult {
        try await send(Endpoint(path: "type/pin/\(releaseId)/\(typeId)"))
    }

    @discardableResult
    func unpinDubber(releaseId: Int, typeId: Int) async throws -> APIResult {
        try await send(Endpoint(path: "type/unpin/\(releaseId)/\(typeId)"))
    }

    func episodeUpdates(releaseId: Int, page: Int = 0) async throws -> Page<EpisodeUpdateItem> {
        try await send(Endpoint(
            path: "episode/updates/\(releaseId)/\(page)",
            includesToken: false
        ))
    }

    func watchedEpisodes(releaseIDs: [Int]) async throws -> EpisodeWatchedResponse {
        var uniqueIDs: [Int] = []
        var seen: Set<Int> = []
        for id in releaseIDs where seen.insert(id).inserted {
            uniqueIDs.append(id)
        }
        guard !uniqueIDs.isEmpty else {
            return EpisodeWatchedResponse(code: 0, sources: [])
        }
        var allSources: [EpisodeWatchedResponse.WatchedSource] = []
        var index = 0
        while index < uniqueIDs.count {
            let end = min(index + 50, uniqueIDs.count)
            let chunk = uniqueIDs[index..<end].map(String.init).joined(separator: ",")
            let response: EpisodeWatchedResponse = try await send(Endpoint(
                path: "episode/watched",
                query: ["release_ids": chunk]
            ))
            allSources.append(contentsOf: response.sources)
            index = end
        }
        return EpisodeWatchedResponse(code: 0, sources: allSources)
    }

    func typeChannel(typeId: Int) async throws -> TypeChannelResponse {
        try await send(Endpoint(path: "type/\(typeId)/channel"))
    }

    @discardableResult
    func hideTypeWidget(typeId: Int, permanent: Bool) async throws -> APIResult {
        try await send(Endpoint(
            path: "type/widget/hide/\(typeId)",
            query: ["permanent": permanent ? "true" : "false"]
        ))
    }

    @discardableResult
    func unhideTypeWidget(typeId: Int) async throws -> APIResult {
        try await send(Endpoint(path: "type/widget/unhide/\(typeId)"))
    }

    func episodeTarget(releaseId: Int, sourceId: Int, position: Int) async throws -> Episode {
        let response: EpisodeTargetResponse = try await send(Endpoint(
            path: "episode/target/\(releaseId)/\(sourceId)/\(position)"
        ))
        guard let episode = response.episode else { throw AnixartError.missingData("episode") }
        return episode
    }

    /// The download variant of `episode/target` (`?download=true`). Codes 2 and
    /// 3 are answers, not transport failures, so they are allowed through and
    /// the caller decides what to say (live probe 03.12.2026: a guest gets 2).
    func episodeStoryboard(
        releaseId: Int,
        sourceId: Int,
        position: Int
    ) async throws -> EpisodeStoryboardResponse {
        try await send(Endpoint(
            path: "episode/storyboard/\(releaseId)/\(sourceId)/\(position)",
            includesToken: false
        ))
    }

    func episodeDownloadTarget(
        releaseId: Int,
        sourceId: Int,
        position: Int
    ) async throws -> EpisodeTargetResponse {
        try await send(Endpoint(
            path: "episode/target/\(releaseId)/\(sourceId)/\(position)",
            query: ["download": "true"],
            allowedCodes: [
                0,
                EpisodeTargetResponse.downloadRestrictedCode,
                EpisodeTargetResponse.downloadSourceRestrictedCode
            ]
        ))
    }

    func profileList(status: Int, page: Int = 0) async throws -> Page<AnimeRelease> {
        try await send(Endpoint(path: "profile/list/all/\(status)/\(page)"))
    }

    func favoriteReleases(page: Int = 0, sort: Int? = nil, filterAnnounce: Int? = nil) async throws -> Page<AnimeRelease> {
        var query: [String: String] = [:]
        if let sort { query["sort"] = "\(sort)" }
        if let filterAnnounce { query["filter_announce"] = "\(filterAnnounce)" }
        return try await send(Endpoint(path: "favorite/all/\(page)", query: query))
    }

    @discardableResult
    func addFavoriteRelease(releaseId: Int) async throws -> APIResult {
        try await send(Endpoint(path: "favorite/add/\(releaseId)"))
    }

    @discardableResult
    func deleteFavoriteRelease(releaseId: Int) async throws -> APIResult {
        try await send(Endpoint(path: "favorite/delete/\(releaseId)"))
    }

    func favoriteCollections(page: Int = 0) async throws -> Page<ProfileCollection> {
        try await send(Endpoint(path: "collectionFavorite/all/\(page)"))
    }

    @discardableResult
    func addFavoriteCollection(collectionId: Int) async throws -> APIResult {
        try await send(Endpoint(path: "collectionFavorite/add/\(collectionId)"))
    }

    @discardableResult
    func deleteFavoriteCollection(collectionId: Int) async throws -> APIResult {
        try await send(Endpoint(path: "collectionFavorite/delete/\(collectionId)"))
    }

    func collectionComments(collectionId: Int, page: Int = 0, sort: Int = 1) async throws -> Page<ReleaseComment> {
        try await send(Endpoint(
            path: "collection/comment/all/\(collectionId)/\(page)",
            query: ["sort": "\(sort)"]
        ))
    }

    func collectionCommentReplies(commentId: Int, page: Int = 0, sort: Int = 1) async throws -> Page<ReleaseComment> {
        try await send(Endpoint(
            method: .post,
            path: "collection/comment/replies/\(commentId)/\(page)",
            query: ["sort": "\(sort)"]
        ))
    }

    func addCollectionComment(collectionId: Int, request: CommentAddRequest) async throws -> CommentAddResponse {
        try await send(Endpoint(
            method: .post,
            path: "collection/comment/add/\(collectionId)",
            body: .json(request)
        ))
    }

    @discardableResult
    func deleteCollectionComment(commentId: Int) async throws -> APIResult {
        try await send(Endpoint(path: "collection/comment/delete/\(commentId)"))
    }

    @discardableResult
    func voteCollectionComment(commentId: Int, vote: Int) async throws -> APIResult {
        try await send(Endpoint(path: "collection/comment/vote/\(commentId)/\(vote)"))
    }

    @discardableResult
    func addBookmark(releaseId: Int, status: Int) async throws -> APIResult {
        try await send(Endpoint(path: "profile/list/add/\(status)/\(releaseId)"))
    }

    @discardableResult
    func deleteBookmark(releaseId: Int, status: Int) async throws -> APIResult {
        try await send(Endpoint(path: "profile/list/delete/\(status)/\(releaseId)"))
    }

    func history(page: Int = 0) async throws -> Page<AnimeRelease> {
        try await send(Endpoint(path: "history/\(page)"))
    }

    @discardableResult
    func addHistory(releaseId: Int, sourceId: Int, position: Int) async throws -> APIResult {
        try await send(Endpoint(path: "history/add/\(releaseId)/\(sourceId)/\(position)"))
    }

    @discardableResult
    func deleteHistory(releaseId: Int) async throws -> APIResult {
        try await send(Endpoint(path: "history/delete/\(releaseId)"))
    }

    @discardableResult
    func watchEpisode(releaseId: Int, sourceId: Int, position: Int) async throws -> APIResult {
        try await send(Endpoint(
            method: .post,
            path: "episode/watch/\(releaseId)/\(sourceId)/\(position)"
        ))
    }

    @discardableResult
    func unwatchEpisode(releaseId: Int, sourceId: Int, position: Int) async throws -> APIResult {
        try await send(Endpoint(
            method: .post,
            path: "episode/unwatch/\(releaseId)/\(sourceId)/\(position)"
        ))
    }

    @discardableResult
    func watchAllEpisodes(releaseId: Int, sourceId: Int) async throws -> APIResult {
        try await send(Endpoint(
            method: .post,
            path: "episode/watch/\(releaseId)/\(sourceId)"
        ))
    }

    @discardableResult
    func unwatchAllEpisodes(releaseId: Int, sourceId: Int) async throws -> APIResult {
        try await send(Endpoint(
            method: .post,
            path: "episode/unwatch/\(releaseId)/\(sourceId)"
        ))
    }

    func signIn(login: String, password: String) async throws -> SignInResponse {
        try await send(Endpoint(
            method: .post,
            path: "auth/signIn",
            body: .form(["login": login, "password": password]),
            includesToken: false
        ))
    }

    func createQr(device: String) async throws -> QrAuthResponse {
        try await send(Endpoint(
            method: .post,
            path: "auth/qr/create",
            body: .form(["device": device]),
            includesToken: false
        ))
    }

    func qrStatus(key: String, secret: String) async throws -> QrAuthResponse {
        try await send(Endpoint(
            method: .post,
            path: "auth/qr/status",
            body: .form(["key": key, "secret": secret]),
            includesToken: false,
            allowedCodes: [0, 2, 3, 4, 5, 6]
        ))
    }

    func openQr(key: String) async throws -> QrAuthResponse {
        try await send(Endpoint(
            method: .post,
            path: "auth/qr/open",
            body: .form(["key": key]),
            includesToken: true,
            allowedCodes: [0, 2, 3, 4, 5, 6]
        ))
    }

    func confirmQr(key: String, pin: String) async throws -> QrAuthResponse {
        try await send(Endpoint(
            method: .post,
            path: "auth/qr/confirm",
            body: .form(["key": key, "pin": pin]),
            includesToken: true,
            allowedCodes: [0, 2, 3, 4, 5, 6]
        ))
    }

    func declineQr(key: String) async throws -> QrAuthResponse {
        try await send(Endpoint(
            method: .post,
            path: "auth/qr/decline",
            body: .form(["key": key]),
            includesToken: true,
            allowedCodes: [0, 2, 3, 4, 5, 6]
        ))
    }

    private func send<T: Decodable & Sendable>(_ endpoint: Endpoint) async throws -> T {
        do {
            return try await request(endpoint)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            recordFailure(endpoint, error: error)
            throw error
        }
    }

    /// One record per failed user-facing call, not per mirror attempt: the
    /// diagnostics list is what the user saw fail, not the retry loop.
    private func recordFailure(_ endpoint: Endpoint, error: Error) {
        recordFailure(path: endpoint.path, host: baseURL.host ?? "-", error: error)
    }

    private func recordFailure(path: String, host: String, error: Error) {
        failures.append(APIFailureRecord(
            path: path,
            host: host,
            reason: Self.reason(for: error)
        ))
        if failures.count > Self.failureLimit {
            failures.removeFirst(failures.count - Self.failureLimit)
        }
    }

    private static func reason(for error: Error) -> String {
        switch error {
        case let error as AnixartError:
            switch error {
            case .invalidURL: "некорректный адрес"
            case .invalidResponse: "неизвестный ответ"
            case .httpStatus(let code): "HTTP \(code)"
            case .api(let code): "Anixart \(code)"
            case .missingData(let name): "нет поля \(name)"
            }
        case let error as URLError:
            switch error.code {
            case .notConnectedToInternet: "нет сети"
            case .timedOut: "таймаут"
            case .cannotFindHost: "хост не найден"
            case .cannotConnectToHost: "нет соединения"
            case .networkConnectionLost: "соединение потеряно"
            case .secureConnectionFailed: "TLS"
            default: "сеть (\(error.code.rawValue))"
            }
        default:
            String(describing: type(of: error))
        }
    }

    private func request<T: Decodable & Sendable>(_ endpoint: Endpoint) async throws -> T {
        guard endpoint.allowsRetry else {
            return try await perform(endpoint, baseURL: baseURL)
        }
        var lastError: Error?
        // Two rounds: the second only runs when the first failed in a way that
        // can be transient (mirror hiccup, WAF 400/429, gateway 5xx, bad body).
        // Anixart's edge rejects short bursts of requests, so a short pause and
        // one retry prevents the feed from showing a hard error for a blip.
        for attempt in 0..<2 {
            for candidate in candidateURLs() {
                do {
                    return try await perform(endpoint, baseURL: candidate)
                } catch is CancellationError {
                    throw CancellationError()
                } catch let error as AnixartError {
                    lastError = error
                    switch error {
                    case .api, .missingData:
                        throw error
                    case .httpStatus(let status) where !(status == 400 || status == 429 || status >= 500):
                        throw error
                    default:
                        continue
                    }
                } catch let urlError as URLError where !Self.isRetryableURLError(urlError) {
                    throw urlError
                } catch {
                    if Task.isCancelled { throw CancellationError() }
                    lastError = error
                }
            }
            guard Self.isRetryable(lastError), attempt == 0 else { break }
            try await Task.sleep(for: .milliseconds(700))
        }
        throw lastError ?? AnixartError.invalidResponse
    }

    private static func isRetryable(_ error: Error?) -> Bool {
        if let urlError = error as? URLError {
            return isRetryableURLError(urlError)
        }
        guard let error = error as? AnixartError else {
            return false
        }
        switch error {
        case .httpStatus(let status): return status == 400 || status == 429 || status >= 500
        case .invalidResponse, .invalidURL: return true
        case .api, .missingData: return false
        }
    }

    private static func isRetryableURLError(_ error: URLError) -> Bool {
        switch error.code {
        case .notConnectedToInternet, .cancelled, .badURL, .unsupportedURL,
             .dataNotAllowed, .internationalRoamingOff:
            return false
        default:
            return true
        }
    }

    private func candidateURLs() -> [URL] {
        ([baseURL] + mirrors).reduce(into: []) { result, url in
            if !result.contains(url) { result.append(url) }
        }
    }

    private func perform<T: Decodable & Sendable>(_ endpoint: Endpoint, baseURL: URL) async throws -> T {
        // Only the stable path and the mirror host are logged. Query items can
        // carry the account token, so they never reach the log.
        let startedAt = Date()
        let host = baseURL.host ?? "-"
        guard var components = URLComponents(url: baseURL.appendingPathComponent(endpoint.path), resolvingAgainstBaseURL: true) else {
            AnixraLog.api.error("invalid-url path=\(endpoint.path, privacy: .public) host=\(host, privacy: .public)")
            throw AnixartError.invalidURL
        }
        var query = endpoint.query
        if endpoint.includesToken, let token { query["token"] = token }
        if !query.isEmpty {
            components.queryItems = query.sorted(by: { $0.key < $1.key }).map { URLQueryItem(name: $0.key, value: $0.value) }
        }
        guard let url = components.url else { throw AnixartError.invalidURL }
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.httpMethod = endpoint.method.rawValue
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if endpoint.apiV2 { request.setValue("v2", forHTTPHeaderField: "API-Version") }

        switch endpoint.body {
        case .json(let value):
            request.httpBody = try encoder.encode(value)
            request.setValue("application/json; charset=UTF-8", forHTTPHeaderField: "Content-Type")
        case .form(let fields):
            let body = fields.sorted(by: { $0.key < $1.key }).map {
                "\(Self.formEscape($0.key))=\(Self.formEscape($0.value))"
            }.joined(separator: "&")
            request.httpBody = Data(body.utf8)
            request.setValue("application/x-www-form-urlencoded; charset=utf-8", forHTTPHeaderField: "Content-Type")
        case .multipart(let data, let boundary):
            request.httpBody = data
            request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        case nil:
            break
        }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            let elapsed = Int(Date().timeIntervalSince(startedAt) * 1000)
            AnixraLog.api.error("transport path=\(endpoint.path, privacy: .public) host=\(host, privacy: .public) ms=\(elapsed, privacy: .public) error=\(String(describing: type(of: error)), privacy: .public)")
            throw error
        }
        let elapsed = Int(Date().timeIntervalSince(startedAt) * 1000)
        guard let http = response as? HTTPURLResponse else {
            AnixraLog.api.error("non-http path=\(endpoint.path, privacy: .public) host=\(host, privacy: .public) ms=\(elapsed, privacy: .public)")
            throw AnixartError.invalidResponse
        }
        AnixraLog.api.debug("http path=\(endpoint.path, privacy: .public) host=\(host, privacy: .public) status=\(http.statusCode, privacy: .public) ms=\(elapsed, privacy: .public)")
        guard (200..<300).contains(http.statusCode) else { throw AnixartError.httpStatus(http.statusCode) }
        if !endpoint.allowedCodes.isEmpty,
           let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let code = object["code"] as? Int,
           !endpoint.allowedCodes.contains(code) {
            AnixraLog.api.error("api-code path=\(endpoint.path, privacy: .public) code=\(code, privacy: .public)")
            throw AnixartError.api(code: code)
        }
        do {
            return try decoder.decode(T.self, from: data)
        } catch {
            AnixraLog.api.error("decode path=\(endpoint.path, privacy: .public) error=\(String(describing: type(of: error)), privacy: .public) bytes=\(data.count, privacy: .public)")
            throw AnixartError.invalidResponse
        }
    }

    private static func isTrustedAPI(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https", let host = url.host?.lowercased() else { return false }
        return host == "anixsekai.com" || host.hasSuffix(".anixsekai.com")
    }

    private static func formEscape(_ value: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }
}
