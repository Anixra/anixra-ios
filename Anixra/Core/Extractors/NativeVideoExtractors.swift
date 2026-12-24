import Foundation

// MARK: - Shared Regex / HTTP Helpers

private enum ExtractorHTTP {
    static func fetchString(
        url: URL,
        headers: [String: String] = [:],
        session: URLSession
    ) async throws -> (String, HTTPURLResponse) {
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.setValue(KodikExtractor.browserUserAgent, forHTTPHeaderField: "User-Agent")
        for (key, value) in headers {
            request.setValue(value, forHTTPHeaderField: key)
        }
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw ExtractorError.invalidResponse
        }
        guard (200..<300).contains(http.statusCode) else {
            throw ExtractorError.httpStatus(http.statusCode)
        }
        guard let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .ascii) else {
            throw ExtractorError.invalidResponse
        }
        return (text, http)
    }

    static func firstCapture(pattern: String, in text: String, options: NSRegularExpression.Options = []) -> [String]? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: options) else { return nil }
        let range = NSRange(text.startIndex..., in: text)
        guard let match = regex.firstMatch(in: text, range: range) else { return nil }
        return (0..<match.numberOfRanges).compactMap { index in
            let r = match.range(at: index)
            guard r.location != NSNotFound, let swiftRange = Range(r, in: text) else { return nil }
            return String(text[swiftRange])
        }
    }

    static func allCaptures(pattern: String, in text: String, options: NSRegularExpression.Options = []) -> [[String]] {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: options) else { return [] }
        let range = NSRange(text.startIndex..., in: text)
        return regex.matches(in: text, range: range).map { match in
            (0..<match.numberOfRanges).map { index in
                let r = match.range(at: index)
                guard r.location != NSNotFound, let swiftRange = Range(r, in: text) else { return "" }
                return String(text[swiftRange])
            }
        }
    }
}

// MARK: - Sibnet

struct SibnetExtractor: VideoStreamExtractor {
    private let customSession: URLSession?
    private var session: URLSession { customSession ?? ProxySessionProvider.shared.session }

    init(session: URLSession? = nil) {
        self.customSession = session
    }

    func extract(from url: URL) async throws -> [VideoStream] {
        let userAgent = ExtractorConfigStore.shared.snapshot().sibnetUserAgent
        let (html, _) = try await ExtractorHTTP.fetchString(
            url: url,
            headers: ["User-Agent": userAgent],
            session: session
        )
        let parsed = try Self.parse(html: html, originalURL: url)
        guard let first = parsed.first else { throw ExtractorError.noStreams }

        let headers = [
            "User-Agent": userAgent,
            "Referer": url.absoluteString,
        ]
        // Follow up to 2 redirects manually with Referer preserved, matching
        // Android SibnetParser so AVPlayer receives the direct CDN MP4 URL.
        let redirectDelegate = SibnetNoRedirectDelegate()
        var currentURL = first.url
        for hop in 0..<2 {
            var req = URLRequest(url: currentURL, timeoutInterval: 20)
            req.setValue(userAgent, forHTTPHeaderField: "User-Agent")
            if hop == 0 {
                req.setValue(url.absoluteString, forHTTPHeaderField: "Referer")
            }
            guard let (_, response) = try? await session.data(for: req, delegate: redirectDelegate),
                  let http = response as? HTTPURLResponse,
                  (300..<400).contains(http.statusCode),
                  let location = http.value(forHTTPHeaderField: "Location"),
                  let resolved = Self.cleanCDNURL(location, relativeTo: currentURL) else {
                break
            }
            currentURL = resolved
        }
        return [VideoStream(
            quality: first.quality,
            url: currentURL,
            headers: headers,
            kind: first.kind,
            opening: nil,
            ending: nil
        )]
    }

    static func cleanCDNURL(_ rawLocation: String, relativeTo base: URL) -> URL? {
        var cleaned = rawLocation.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.hasPrefix("//") {
            cleaned = "https:" + cleaned
        }
        cleaned = cleaned.replacingOccurrences(of: ":443", with: "")
        if cleaned.hasPrefix("/") {
            return URL(string: cleaned, relativeTo: base)?.absoluteURL
        }
        return URL(string: cleaned)
    }

    static func parse(html: String, originalURL: URL) throws -> [VideoStream] {
        guard let captures = ExtractorHTTP.firstCapture(pattern: #"src:\s*"(.*?)""#, in: html),
              captures.count > 1 else {
            throw ExtractorError.noStreams
        }
        let path = captures[1].trimmingCharacters(in: .whitespacesAndNewlines)
        let resolved: URL?
        if path.hasPrefix("http://") || path.hasPrefix("https://") {
            resolved = URL(string: path)
        } else if path.hasPrefix("//") {
            resolved = URL(string: "https:" + path)
        } else {
            resolved = URL(string: "https://video.sibnet.ru" + (path.hasPrefix("/") ? path : "/\(path)"))
        }
        guard let streamURL = resolved else { throw ExtractorError.invalidLink }
        let headers = [
            "User-Agent": KodikExtractor.browserUserAgent,
            "Referer": originalURL.absoluteString,
        ]
        return [VideoStream(
            quality: "Default",
            url: streamURL,
            headers: headers,
            kind: .mp4,
            opening: nil,
            ending: nil
        )]
    }
}

// MARK: - RuTube

struct RuTubeExtractor: VideoStreamExtractor {
    private let customSession: URLSession?
    private var session: URLSession { customSession ?? ProxySessionProvider.shared.session }

    init(session: URLSession? = nil) {
        self.customSession = session
    }

    func extract(from url: URL) async throws -> [VideoStream] {
        guard let (videoID, privateKey) = Self.extractVideoID(from: url.absoluteString) else {
            throw ExtractorError.invalidLink
        }
        var apiString = "https://rutube.ru/api/play/options/\(videoID)/?no_404=true&referer&pver=v2"
        if let privateKey, !privateKey.isEmpty {
            apiString += "&p=\(privateKey)"
        }
        guard let apiURL = URL(string: apiString) else { throw ExtractorError.invalidLink }
        let headers = ["Referer": "https://rutube.ru/"]
        let (optionsJSON, _) = try await ExtractorHTTP.fetchString(url: apiURL, headers: headers, session: session)
        let m3u8URL = try Self.extractMasterM3U8URL(from: Data(optionsJSON.utf8))
        let (m3u8Text, _) = try await ExtractorHTTP.fetchString(url: m3u8URL, headers: headers, session: session)
        return try Self.parseM3U8(m3u8Text, fallbackURL: m3u8URL)
    }

    static func extractVideoID(from rawURL: String) -> (String, String?)? {
        if let match = ExtractorHTTP.firstCapture(
            pattern: #"rutube\.ru/video/private/([a-f0-9]{32})/?(?:\?p=([^&]+))?"#,
            in: rawURL
        ), match.count > 1 {
            let key = match.count > 2 && !match[2].isEmpty ? match[2] : nil
            return (match[1], key)
        }
        let patterns = [
            #"rutube\.ru/video/([a-f0-9]{32})"#,
            #"rutube\.ru/play/embed/([a-f0-9]{32})"#,
            #"rutube\.ru/shorts/([a-f0-9]{32})"#,
        ]
        for pattern in patterns {
            if let match = ExtractorHTTP.firstCapture(pattern: pattern, in: rawURL), match.count > 1 {
                return (match[1], nil)
            }
        }
        return nil
    }

    static func extractMasterM3U8URL(from data: Data) throws -> URL {
        struct PlayOptions: Decodable {
            struct Detail: Decodable { var type: String? }
            struct LiveStreams: Decodable { var hls: String? }
            struct VideoBalancer: Decodable { var m3u8: String? }

            var detail: Detail?
            var liveStreams: LiveStreams?
            var videoBalancer: VideoBalancer?

            enum CodingKeys: String, CodingKey {
                case detail
                case liveStreams = "live_streams"
                case videoBalancer = "video_balancer"
            }
        }

        let payload = try JSONDecoder().decode(PlayOptions.self, from: data)
        if payload.detail != nil || !(payload.liveStreams?.hls ?? "").isEmpty {
            throw ExtractorError.noStreams
        }
        guard let raw = payload.videoBalancer?.m3u8, let url = URL(string: raw) else {
            throw ExtractorError.noStreams
        }
        return url
    }

    static func parseM3U8(_ content: String, fallbackURL: URL) throws -> [VideoStream] {
        let lines = content.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }
        var streams: [VideoStream] = []
        let headers = [
            "User-Agent": KodikExtractor.browserUserAgent,
            "Referer": "https://rutube.ru/",
        ]
        for index in lines.indices {
            let line = lines[index]
            guard line.hasPrefix("#EXT-X-STREAM-INF:") else { continue }
            guard let res = ExtractorHTTP.firstCapture(pattern: #"RESOLUTION=(\d+)x(\d+)"#, in: line),
                  res.count > 2,
                  let width = Int(res[1]),
                  let height = Int(res[2]),
                  index + 1 < lines.count else { continue }
            let nextLine = lines[index + 1]
            guard !nextLine.isEmpty, !nextLine.hasPrefix("#"), let variantURL = URL(string: nextLine, relativeTo: fallbackURL)?.absoluteURL else { continue }
            let maxSide = max(width, height)
            let quality: String? = switch maxSide {
            case 3840...: "2160p"
            case 2560...: "1440p"
            case 1920...: "1080p"
            case 1280...: "720p"
            case 854...: "480p"
            case 640...: "360p"
            default: nil
            }
            if let quality {
                streams.append(VideoStream(quality: quality, url: variantURL, headers: headers, kind: .hls, opening: nil, ending: nil))
            }
        }
        if streams.isEmpty {
            return [VideoStream(quality: "Default", url: fallbackURL, headers: headers, kind: .hls, opening: nil, ending: nil)]
        }
        return streams.sorted { $0.height > $1.height }
    }
}

// MARK: - OK.ru

struct OKExtractor: VideoStreamExtractor {
    private let customSession: URLSession?
    private var session: URLSession { customSession ?? ProxySessionProvider.shared.session }

    init(session: URLSession? = nil) {
        self.customSession = session
    }

    func extract(from url: URL) async throws -> [VideoStream] {
        let userAgent = ExtractorConfigStore.shared.snapshot().sibnetUserAgent
        let (html, _) = try await ExtractorHTTP.fetchString(
            url: url,
            headers: ["User-Agent": userAgent],
            session: session
        )
        let parsed = try Self.parse(html: html, originalURL: url)
        guard let first = parsed.first else { throw ExtractorError.noStreams }

        let headers = [
            "User-Agent": userAgent,
            "Referer": url.absoluteString,
        ]
        // Follow up to 2 redirects manually with Referer preserved, matching
        // Android SibnetParser so AVPlayer receives the direct CDN MP4 URL.
        let redirectDelegate = SibnetNoRedirectDelegate()
        var currentURL = first.url
        for hop in 0..<2 {
            var req = URLRequest(url: currentURL, timeoutInterval: 20)
            req.setValue(userAgent, forHTTPHeaderField: "User-Agent")
            if hop == 0 {
                req.setValue(url.absoluteString, forHTTPHeaderField: "Referer")
            }
            guard let (_, response) = try? await session.data(for: req, delegate: redirectDelegate),
                  let http = response as? HTTPURLResponse,
                  (300..<400).contains(http.statusCode),
                  let location = http.value(forHTTPHeaderField: "Location"),
                  let resolved = Self.cleanCDNURL(location, relativeTo: currentURL) else {
                break
            }
            currentURL = resolved
        }
        return [VideoStream(
            quality: first.quality,
            url: currentURL,
            headers: headers,
            kind: first.kind,
            opening: nil,
            ending: nil
        )]
    }

    static func cleanCDNURL(_ rawLocation: String, relativeTo base: URL) -> URL? {
        var cleaned = rawLocation.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.hasPrefix("//") {
            cleaned = "https:" + cleaned
        }
        cleaned = cleaned.replacingOccurrences(of: ":443", with: "")
        if cleaned.hasPrefix("/") {
            return URL(string: cleaned, relativeTo: base)?.absoluteURL
        }
        return URL(string: cleaned)
    }

    static func parse(html: String, originalURL: URL) throws -> [VideoStream] {
        guard let optionsMatch = ExtractorHTTP.firstCapture(pattern: #"data-options="(.*?)""#, in: html),
              optionsMatch.count > 1 else {
            throw ExtractorError.noStreams
        }
        let decoded = optionsMatch[1]
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "\\\"", with: "\"")
            .replacingOccurrences(of: "\\\\", with: "\\")
        guard decoded.contains("\"provider\":\"UPLOADED_ODKL\""),
              !decoded.contains("\"is_live\":true") else {
            throw ExtractorError.noStreams
        }
        let qualityMap: [String: String] = [
            "low": "360p",
            "sd": "480p",
            "hd": "720p",
            "full": "1080p",
            "quad": "1440p",
            "ultra": "2160p",
        ]
        let headers = [
            "User-Agent": KodikExtractor.browserUserAgent,
            "Referer": originalURL.absoluteString,
        ]
        let matches = ExtractorHTTP.allCaptures(pattern: #""name":"(\w+)".*?"url":"(.*?)""#, in: decoded)
        let streams = matches.compactMap { match -> VideoStream? in
            guard match.count > 2,
                  let quality = qualityMap[match[1]] else { return nil }
            let rawURL = match[2].replacingOccurrences(of: "\\u0026", with: "&")
            guard rawURL.hasPrefix("http"),
                  !rawURL.contains("disallowed"),
                  let streamURL = URL(string: rawURL) else { return nil }
            let kind: VideoStreamKind = rawURL.contains(".m3u8") ? .hls : .mp4
            return VideoStream(quality: quality, url: streamURL, headers: headers, kind: kind, opening: nil, ending: nil)
        }
        guard !streams.isEmpty else { throw ExtractorError.noStreams }
        return streams.sorted { $0.height > $1.height }
    }
}

// MARK: - Mail.ru

struct MailRuExtractor: VideoStreamExtractor {
    private let customSession: URLSession?
    private var session: URLSession { customSession ?? ProxySessionProvider.shared.session }

    init(session: URLSession? = nil) {
        self.customSession = session
    }

    func extract(from url: URL) async throws -> [VideoStream] {
        guard let match = ExtractorHTTP.firstCapture(pattern: #"embed/([0-9]+)"#, in: url.absoluteString),
              match.count > 1,
              let metaURL = URL(string: "https://my.mail.ru/+/video/meta/\(match[1])") else {
            throw ExtractorError.invalidLink
        }
        let (jsonText, response) = try await ExtractorHTTP.fetchString(url: metaURL, session: session)
        let cookie = response.value(forHTTPHeaderField: "Set-Cookie") ?? ""
        return try Self.parse(data: Data(jsonText.utf8), cookie: cookie, originalURL: url)
    }

    static func parse(data: Data, cookie: String, originalURL: URL) throws -> [VideoStream] {
        struct Meta: Decodable {
            struct Video: Decodable {
                var key: String
                var url: String
            }
            var videos: [Video]
        }
        let meta = try JSONDecoder().decode(Meta.self, from: data)
        var headers = [
            "User-Agent": KodikExtractor.browserUserAgent,
            "Referer": originalURL.absoluteString,
        ]
        if !cookie.isEmpty {
            headers["Cookie"] = cookie
        }
        let streams = meta.videos.compactMap { video -> VideoStream? in
            let quality: String?
            if video.key.contains("1080") { quality = "1080p" }
            else if video.key.contains("720") { quality = "720p" }
            else if video.key.contains("480") { quality = "480p" }
            else if video.key.contains("360") { quality = "360p" }
            else { quality = nil }
            guard let quality else { return nil }
            let raw = video.url.hasPrefix("//") ? "https:" + video.url : video.url
            guard let streamURL = URL(string: raw) else { return nil }
            return VideoStream(quality: quality, url: streamURL, headers: headers, kind: .mp4, opening: nil, ending: nil)
        }
        guard !streams.isEmpty else { throw ExtractorError.noStreams }
        return streams.sorted { $0.height > $1.height }
    }
}

// MARK: - SovetRomantica

struct SovetRomanticaExtractor: VideoStreamExtractor {
    private let customSession: URLSession?
    private var session: URLSession { customSession ?? ProxySessionProvider.shared.session }

    init(session: URLSession? = nil) {
        self.customSession = session
    }

    func extract(from url: URL) async throws -> [VideoStream] {
        let (html, _) = try await ExtractorHTTP.fetchString(url: url, session: session)
        guard let match = ExtractorHTTP.firstCapture(pattern: #""file":"(.*?)""#, in: html),
              match.count > 1,
              let m3u8URL = URL(string: match[1].replacingOccurrences(of: "\\/", with: "/")) else {
            throw ExtractorError.noStreams
        }
        let (playlist, _) = try await ExtractorHTTP.fetchString(url: m3u8URL, session: session)
        return try Self.parseM3U8(playlist, masterURL: m3u8URL, originalURL: url)
    }

    static func parseM3U8(_ content: String, masterURL: URL, originalURL: URL) throws -> [VideoStream] {
        let headers = [
            "User-Agent": KodikExtractor.browserUserAgent,
            "Referer": originalURL.absoluteString,
        ]
        let matches = ExtractorHTTP.allCaptures(pattern: #"RESOLUTION=.*x(\d+)\r?\n([^\r\n]+)"#, in: content)
        let allowed = Set(["360", "480", "720", "1080"])
        let streams = matches.compactMap { match -> VideoStream? in
            guard match.count > 2, allowed.contains(match[1]) else { return nil }
            guard let streamURL = URL(string: match[2].trimmingCharacters(in: .whitespaces), relativeTo: masterURL)?.absoluteURL else {
                return nil
            }
            return VideoStream(quality: match[1] + "p", url: streamURL, headers: headers, kind: .hls, opening: nil, ending: nil)
        }
        if streams.isEmpty {
            return [VideoStream(quality: "Default", url: masterURL, headers: headers, kind: .hls, opening: nil, ending: nil)]
        }
        return streams.sorted { $0.height > $1.height }
    }
}

// MARK: - StudioMir

struct StudioMirExtractor: VideoStreamExtractor {
    private static let apiKey = "80b2d3e9c4ff27eb2e924c4d38f7daec"
    private let customSession: URLSession?
    private var session: URLSession { customSession ?? ProxySessionProvider.shared.session }

    init(session: URLSession? = nil) {
        self.customSession = session
    }

    func extract(from url: URL) async throws -> [VideoStream] {
        let raw = url.absoluteString
        guard let aniMatch = ExtractorHTTP.firstCapture(pattern: #"[?&]ani=(\d+)"#, in: raw),
              aniMatch.count > 1,
              let epMatch = ExtractorHTTP.firstCapture(pattern: #"[&?]ep=(\d+)"#, in: raw),
              epMatch.count > 1,
              let episodeNumber = Int(epMatch[1]),
              let apiURL = URL(string: "https://api.studiomir.club/api?ani=\(aniMatch[1])&apikey=\(Self.apiKey)") else {
            throw ExtractorError.invalidLink
        }
        let (jsonText, _) = try await ExtractorHTTP.fetchString(url: apiURL, session: session)
        return try Self.parse(data: Data(jsonText.utf8), episode: episodeNumber, originalURL: url)
    }

    static func parse(data: Data, episode: Int, originalURL: URL) throws -> [VideoStream] {
        struct StudioMirResponse: Decodable {
            struct Players: Decodable {
                var tsm: [TsmEpisode]?
            }
            var players: Players?
        }
        struct TsmEpisode: Decodable {
            struct Hls: Decodable {
                var hls720: String?
                var hls1080: String?
                var hls2160: String?

                enum CodingKeys: String, CodingKey {
                    case hls720 = "720"
                    case hls1080 = "1080"
                    case hls2160 = "2160"
                }
            }
            var episode: Int
            var type: String?
            var url: String?
            var hls: Hls?
        }

        let items = try JSONDecoder().decode([StudioMirResponse].self, from: data)
        let episodes = items.first?.players?.tsm?.filter { $0.episode == episode } ?? []
        let chosen = episodes.first(where: { $0.type == "TV" })
            ?? episodes.first(where: { $0.type != "TR" })
            ?? episodes.first
        guard let chosen else { throw ExtractorError.noStreams }

        let headers = [
            "User-Agent": KodikExtractor.browserUserAgent,
            "Referer": originalURL.absoluteString,
        ]
        var streams: [VideoStream] = []
        let candidates = [
            ("2160p", chosen.hls?.hls2160),
            ("1080p", chosen.hls?.hls1080),
            ("720p", chosen.hls?.hls720),
        ]
        for (quality, rawURL) in candidates {
            if let rawURL, !rawURL.isEmpty, let streamURL = URL(string: rawURL) {
                streams.append(VideoStream(quality: quality, url: streamURL, headers: headers, kind: .hls, opening: nil, ending: nil))
            }
        }
        if streams.isEmpty, let fallback = chosen.url, !fallback.isEmpty, let url = URL(string: fallback) {
            let kind: VideoStreamKind = fallback.contains(".m3u8") ? .hls : .mp4
            streams.append(VideoStream(quality: "Default", url: url, headers: headers, kind: kind, opening: nil, ending: nil))
        }
        guard !streams.isEmpty else { throw ExtractorError.noStreams }
        return streams
    }
}

// MARK: - AllVideo / CVH (secvideo1.online, csst.online, sstrge.online)

struct AllVideoExtractor: VideoStreamExtractor {
    private let customSession: URLSession?
    private var session: URLSession { customSession ?? ProxySessionProvider.shared.session }

    init(session: URLSession? = nil) {
        self.customSession = session
    }

    func extract(from url: URL) async throws -> [VideoStream] {
        let userAgent = ExtractorConfigStore.shared.snapshot().sibnetUserAgent
        let (html, _) = try await ExtractorHTTP.fetchString(
            url: url,
            headers: ["User-Agent": userAgent],
            session: session
        )
        let parsed = try Self.parse(html: html, originalURL: url)
        guard let first = parsed.first else { throw ExtractorError.noStreams }

        let headers = [
            "User-Agent": userAgent,
            "Referer": url.absoluteString,
        ]
        // Follow up to 2 redirects manually with Referer preserved, matching
        // Android SibnetParser so AVPlayer receives the direct CDN MP4 URL.
        let redirectDelegate = SibnetNoRedirectDelegate()
        var currentURL = first.url
        for hop in 0..<2 {
            var req = URLRequest(url: currentURL, timeoutInterval: 20)
            req.setValue(userAgent, forHTTPHeaderField: "User-Agent")
            if hop == 0 {
                req.setValue(url.absoluteString, forHTTPHeaderField: "Referer")
            }
            guard let (_, response) = try? await session.data(for: req, delegate: redirectDelegate),
                  let http = response as? HTTPURLResponse,
                  (300..<400).contains(http.statusCode),
                  let location = http.value(forHTTPHeaderField: "Location"),
                  let resolved = Self.cleanCDNURL(location, relativeTo: currentURL) else {
                break
            }
            currentURL = resolved
        }
        return [VideoStream(
            quality: first.quality,
            url: currentURL,
            headers: headers,
            kind: first.kind,
            opening: nil,
            ending: nil
        )]
    }

    static func cleanCDNURL(_ rawLocation: String, relativeTo base: URL) -> URL? {
        var cleaned = rawLocation.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.hasPrefix("//") {
            cleaned = "https:" + cleaned
        }
        cleaned = cleaned.replacingOccurrences(of: ":443", with: "")
        if cleaned.hasPrefix("/") {
            return URL(string: cleaned, relativeTo: base)?.absoluteURL
        }
        return URL(string: cleaned)
    }

    static func parse(html: String, originalURL: URL) throws -> [VideoStream] {
        guard let fileMatch = ExtractorHTTP.firstCapture(pattern: #"file:\s*"([^"]+)""#, in: html),
              fileMatch.count > 1 else {
            throw ExtractorError.noStreams
        }
        let rawList = fileMatch[1].trimmingCharacters(in: .whitespacesAndNewlines)
        guard !rawList.isEmpty else { throw ExtractorError.noStreams }

        let headers = [
            "User-Agent": KodikExtractor.browserUserAgent,
            "Referer": originalURL.absoluteString,
        ]
        let matches = ExtractorHTTP.allCaptures(pattern: #"\[([0-9]+p)\]([^,]+)"#, in: rawList)
        var streams: [VideoStream] = []
        for match in matches where match.count > 2 {
            let quality = match[1]
            let rawURL = match[2].trimmingCharacters(in: .whitespacesAndNewlines)
            if let streamURL = URL(string: rawURL) {
                let kind: VideoStreamKind = rawURL.lowercased().contains(".m3u8") ? .hls : .mp4
                streams.append(VideoStream(quality: quality, url: streamURL, headers: headers, kind: kind, opening: nil, ending: nil))
            }
        }
        if streams.isEmpty, let directURL = URL(string: rawList) {
            let kind: VideoStreamKind = rawList.lowercased().contains(".m3u8") ? .hls : .mp4
            return [VideoStream(quality: "Default", url: directURL, headers: headers, kind: kind, opening: nil, ending: nil)]
        }
        guard !streams.isEmpty else { throw ExtractorError.noStreams }
        return streams.sorted { $0.height > $1.height }
    }
}

// MARK: - VK Video (vk.com / vkvideo.ru)

private final class SibnetNoRedirectDelegate: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}

struct VKVideoExtractor: VideoStreamExtractor {
    private static let mobileClientID = "51552953"
    private static let mobileClientSecret = "qgr0yWwXCrsxA1jnRtRX"
    private static let mobileUserAgent = "com.vk.vkvideo.prod/822 (iPhone, iOS 16.7.7, iPhone10,4, Scale/2.0) SAK/1.119"
    private let customSession: URLSession?
    private var session: URLSession { customSession ?? ProxySessionProvider.shared.session }

    init(session: URLSession? = nil) {
        self.customSession = session
    }

    func extract(from url: URL) async throws -> [VideoStream] {
        if let identity = Self.extractVideoIdentity(from: url),
           let apiStreams = try? await extractViaMobileAPI(identity: identity, originalURL: url),
           !apiStreams.isEmpty {
            return apiStreams
        }
        let headers = [
            "Referer": "https://vkvideo.ru/",
            "Accept-Language": "ru-RU,ru;q=0.9,en;q=0.8",
        ]
        let (html, _) = try await ExtractorHTTP.fetchString(url: url, headers: headers, session: session)
        return try Self.parse(html: html, originalURL: url)
    }

    static func extractVideoIdentity(from url: URL) -> (ownerID: String, videoID: String, accessKey: String?)? {
        let raw = url.absoluteString
        let decoded = raw.removingPercentEncoding ?? raw

        if decoded.contains("video_ext.php"),
           let oidMatch = ExtractorHTTP.firstCapture(pattern: #"[?&]oid=(-?\d+)"#, in: decoded),
           oidMatch.count > 1,
           let idMatch = ExtractorHTTP.firstCapture(pattern: #"[?&]id=(\d+)"#, in: decoded),
           idMatch.count > 1 {
            let hashMatch = ExtractorHTTP.firstCapture(pattern: #"[?&]hash=([a-f0-9]+)"#, in: decoded)
            let accessKey = (hashMatch?.count ?? 0) > 1 ? hashMatch?[1] : nil
            return (oidMatch[1], idMatch[1], accessKey)
        }

        if let match = ExtractorHTTP.firstCapture(
            pattern: #"(?:video|clip)(-?\d+)_(\d+)(?:_([a-f0-9]+))?"#,
            in: decoded
        ), match.count > 2 {
            let accessKey = match.count > 3 && !match[3].isEmpty ? match[3] : nil
            return (match[1], match[2], accessKey)
        }

        if let zMatch = ExtractorHTTP.firstCapture(pattern: #"[?&]z=([^&]+)"#, in: raw),
           zMatch.count > 1 {
            let zDecoded = zMatch[1].removingPercentEncoding ?? zMatch[1]
            if let match = ExtractorHTTP.firstCapture(
                pattern: #"(?:video|clip)(-?\d+)_(\d+)(?:_([a-f0-9]+))?"#,
                in: zDecoded
            ), match.count > 2 {
                let accessKey = match.count > 3 && !match[3].isEmpty ? match[3] : nil
                return (match[1], match[2], accessKey)
            }
        }
        return nil
    }

    private func extractViaMobileAPI(
        identity: (ownerID: String, videoID: String, accessKey: String?),
        originalURL: URL
    ) async throws -> [VideoStream] {
        let deviceID = UUID().uuidString.uppercased()
        var tokenComponents = URLComponents(string: "https://oauth.vk.com/oauth/get_anonym_token")
        tokenComponents?.queryItems = [
            URLQueryItem(name: "client_id", value: Self.mobileClientID),
            URLQueryItem(name: "client_secret", value: Self.mobileClientSecret),
            URLQueryItem(name: "device_id", value: deviceID),
        ]
        guard let tokenURL = tokenComponents?.url else { throw ExtractorError.invalidLink }

        var tokenRequest = URLRequest(url: tokenURL, timeoutInterval: 20)
        tokenRequest.setValue(Self.mobileUserAgent, forHTTPHeaderField: "User-Agent")
        let (tokenData, tokenResp) = try await session.data(for: tokenRequest)
        guard let http = tokenResp as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw ExtractorError.invalidResponse
        }
        struct TokenResponse: Decodable { var token: String? }
        guard let anonToken = try JSONDecoder().decode(TokenResponse.self, from: tokenData).token,
              !anonToken.isEmpty else {
            throw ExtractorError.invalidResponse
        }

        var videoSpec = "\(identity.ownerID)_\(identity.videoID)"
        if let accessKey = identity.accessKey, !accessKey.isEmpty {
            videoSpec += "_\(accessKey)"
        }
        guard let videoURL = URL(string: "https://api.vk.com/method/video.get") else {
            throw ExtractorError.invalidLink
        }
        var form = URLComponents()
        form.queryItems = [
            URLQueryItem(name: "anonymous_token", value: anonToken),
            URLQueryItem(name: "device_id", value: deviceID),
            URLQueryItem(name: "lang", value: "en"),
            URLQueryItem(name: "v", value: "5.244"),
            URLQueryItem(name: "videos", value: videoSpec),
        ]
        var videoRequest = URLRequest(url: videoURL, timeoutInterval: 20)
        videoRequest.httpMethod = "POST"
        videoRequest.setValue(Self.mobileUserAgent, forHTTPHeaderField: "User-Agent")
        videoRequest.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        videoRequest.httpBody = Data((form.percentEncodedQuery ?? "").utf8)

        let (videoData, videoResp) = try await session.data(for: videoRequest)
        guard let vHttp = videoResp as? HTTPURLResponse, (200..<300).contains(vHttp.statusCode) else {
            throw ExtractorError.invalidResponse
        }
        return try Self.parseMobileAPI(data: videoData, originalURL: originalURL)
    }

    static func parseMobileAPI(data: Data, originalURL: URL) throws -> [VideoStream] {
        struct Payload: Decodable {
            struct Body: Decodable {
                struct Item: Decodable {
                    var files: [String: String]?
                }
                var items: [Item]?
            }
            var response: Body?
        }

        let payload = try JSONDecoder().decode(Payload.self, from: data)
        guard let files = payload.response?.items?.first?.files else {
            throw ExtractorError.noStreams
        }

        let headers = [
            "User-Agent": KodikExtractor.browserUserAgent,
            "Referer": originalURL.absoluteString,
        ]
        let keys: [(key: String, quality: String)] = [
            ("mp4_2160", "2160p"),
            ("mp4_1440", "1440p"),
            ("mp4_1080", "1080p"),
            ("mp4_720", "720p"),
            ("mp4_480", "480p"),
            ("mp4_360", "360p"),
        ]
        var streams: [VideoStream] = []
        for entry in keys {
            if let raw = files[entry.key], !raw.isEmpty, let streamURL = URL(string: raw) {
                streams.append(VideoStream(quality: entry.quality, url: streamURL, headers: headers, kind: .mp4, opening: nil, ending: nil))
            }
        }
        if streams.isEmpty, let hlsRaw = files["hls"], !hlsRaw.isEmpty, let hlsURL = URL(string: hlsRaw) {
            streams.append(VideoStream(quality: "Auto", url: hlsURL, headers: headers, kind: .hls, opening: nil, ending: nil))
        }
        guard !streams.isEmpty else { throw ExtractorError.noStreams }
        return streams
    }

    static func parse(html: String, originalURL: URL) throws -> [VideoStream] {
        let headers = [
            "User-Agent": KodikExtractor.browserUserAgent,
            "Referer": originalURL.absoluteString,
        ]
        var streams: [VideoStream] = []
        let mp4Keys: [(pattern: String, quality: String)] = [
            (#""(?:url|mp4_)2160"\s*:\s*"(https?:[^"]+)""#, "2160p"),
            (#""(?:url|mp4_)1440"\s*:\s*"(https?:[^"]+)""#, "1440p"),
            (#""(?:url|mp4_)1080"\s*:\s*"(https?:[^"]+)""#, "1080p"),
            (#""(?:url|mp4_)720"\s*:\s*"(https?:[^"]+)""#, "720p"),
            (#""(?:url|mp4_)480"\s*:\s*"(https?:[^"]+)""#, "480p"),
            (#""(?:url|mp4_)360"\s*:\s*"(https?:[^"]+)""#, "360p"),
            (#""(?:url|mp4_)240"\s*:\s*"(https?:[^"]+)""#, "240p"),
        ]
        var seenQualities: Set<String> = []
        for entry in mp4Keys {
            if let match = ExtractorHTTP.firstCapture(pattern: entry.pattern, in: html),
               match.count > 1 {
                let unescaped = match[1].replacingOccurrences(of: #"\/"#, with: "/")
                if let streamURL = URL(string: unescaped), seenQualities.insert(entry.quality).inserted {
                    streams.append(VideoStream(quality: entry.quality, url: streamURL, headers: headers, kind: .mp4, opening: nil, ending: nil))
                }
            }
        }
        if streams.isEmpty,
           let hlsMatch = ExtractorHTTP.firstCapture(pattern: #""hls(?:_ondemand)?"\s*:\s*"(https?:[^"]+)""#, in: html),
           hlsMatch.count > 1 {
            let unescaped = hlsMatch[1].replacingOccurrences(of: #"\/"#, with: "/")
            if let hlsURL = URL(string: unescaped) {
                streams.append(VideoStream(quality: "Auto", url: hlsURL, headers: headers, kind: .hls, opening: nil, ending: nil))
            }
        }
        guard !streams.isEmpty else { throw ExtractorError.noStreams }
        return streams.sorted { $0.height > $1.height }
    }
}

// MARK: - Myvi (myvi.top)

struct MyviExtractor: VideoStreamExtractor {
    private let customSession: URLSession?
    private var session: URLSession { customSession ?? ProxySessionProvider.shared.session }

    init(session: URLSession? = nil) {
        self.customSession = session
    }

    func extract(from url: URL) async throws -> [VideoStream] {
        let (html, _) = try await ExtractorHTTP.fetchString(url: url, session: session)
        return try Self.parse(html: html, originalURL: url)
    }

    static func parse(html: String, originalURL: URL) throws -> [VideoStream] {
        guard let match = ExtractorHTTP.firstCapture(
            pattern: #"CreatePlayer\("v=(.*?)\\u0026"#,
            in: html
        ), match.count > 1 else {
            throw ExtractorError.noStreams
        }
        let encoded = match[1].trimmingCharacters(in: .whitespacesAndNewlines)
        let decoded = (encoded.removingPercentEncoding ?? encoded)
            .replacingOccurrences(of: "\\/", with: "/")
        let resolved = decoded.hasPrefix("//") ? "https:" + decoded : decoded
        guard let streamURL = URL(string: resolved) else { throw ExtractorError.invalidLink }
        let kind: VideoStreamKind = resolved.lowercased().contains(".m3u8") ? .hls : .mp4
        let headers = [
            "User-Agent": KodikExtractor.browserUserAgent,
            "Referer": originalURL.absoluteString,
        ]
        return [VideoStream(
            quality: "Default",
            url: streamURL,
            headers: headers,
            kind: kind,
            opening: nil,
            ending: nil
        )]
    }
}
