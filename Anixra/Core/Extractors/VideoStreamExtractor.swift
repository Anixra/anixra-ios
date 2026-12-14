import Foundation

enum VideoStreamKind: String, Codable, Sendable {
    case hls, mp4, web
}

struct StreamTimeRange: Codable, Sendable, Hashable {
    var start: Double?
    var stop: Double?
}

struct VideoStream: Sendable, Hashable, Identifiable {
    var id: String { "\(quality)-\(url.absoluteString)" }
    var quality: String
    var url: URL
    var headers: [String: String]
    var kind: VideoStreamKind
    var opening: StreamTimeRange?
    var ending: StreamTimeRange?

    var height: Int { Int(quality.filter(\.isNumber)) ?? 0 }
}

protocol VideoStreamExtractor: Sendable {
    func extract(from url: URL) async throws -> [VideoStream]
}

enum ExtractorError: LocalizedError, Sendable {
    case invalidLink
    case invalidResponse
    case httpStatus(Int)
    case noStreams

    var errorDescription: String? {
        switch self {
        case .invalidLink: "Ссылка плеера имеет неизвестный формат"
        case .invalidResponse: "Не удалось разобрать ответ видеоисточника"
        case .httpStatus(let code): "Видеоисточник вернул HTTP \(code)"
        case .noStreams: "Для серии нет доступных потоков"
        }
    }
}

struct VideoExtractorResolver: Sendable {
    private let kodik = KodikExtractor()
    private let liberty = AniLibertyExtractor()
    private let sibnet = SibnetExtractor()
    private let rutube = RuTubeExtractor()
    private let ok = OKExtractor()
    private let mailru = MailRuExtractor()
    private let sovet = SovetRomanticaExtractor()
    private let studiomir = StudioMirExtractor()
    private let allvideo = AllVideoExtractor()
    private let vkvideo = VKVideoExtractor()
    private let myvi = MyviExtractor()
    private let fallback = WebFallbackExtractor()

    func streams(for url: URL) async throws -> [VideoStream] {
        let host = url.host?.lowercased() ?? ""
        if ["kodik.cc", "kodik.info", "aniqit.com", "kodikplayer.com"].contains(host) {
            return try await kodik.extract(from: url)
        }
        if ["anilibria.tv", "new.anilib.one", "anixart.libria.fun", "anilibria.top", "aniliberty.top"].contains(host) {
            return try await liberty.extract(from: url)
        }
        if host == "vk.com" || host.hasSuffix(".vk.com") || host == "vkvideo.ru" || host.hasSuffix(".vkvideo.ru") {
            do {
                return try await vkvideo.extract(from: url)
            } catch {
                return try await fallback.extract(from: url)
            }
        }
        if ["secvideo1.online", "csst.online", "sstrge.online"].contains(host) || host.contains("cdnvideohub") {
            do {
                return try await allvideo.extract(from: url)
            } catch {
                return try await fallback.extract(from: url)
            }
        }
        if host.contains("sibnet.ru") {
            return try await sibnet.extract(from: url)
        }
        if host.contains("rutube.ru") {
            return try await rutube.extract(from: url)
        }
        if host == "ok.ru" || host.hasSuffix(".ok.ru") {
            return try await ok.extract(from: url)
        }
        if host.contains("mail.ru") {
            return try await mailru.extract(from: url)
        }
        if host.contains("sovetromantica.com") {
            return try await sovet.extract(from: url)
        }
        if host.contains("studiomir.club") {
            return try await studiomir.extract(from: url)
        }
        if host == "myvi.top" || host.hasSuffix(".myvi.top") {
            return try await myvi.extract(from: url)
        }
        return try await fallback.extract(from: url)
    }
}
