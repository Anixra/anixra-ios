import Foundation

struct KodikExtractor: VideoStreamExtractor {
    static let browserUserAgent = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/96.0.4664.45 Safari/537.36"
    private static let endpoint = "https://kodikres.com/api/video-links"
    private static let publicClientKey = "56a768d08f43091901c44b54fe970049"
    private let customSession: URLSession?
    private var session: URLSession { customSession ?? ProxySessionProvider.shared.session }

    init(session: URLSession? = nil) {
        self.customSession = session
    }

    func extract(from url: URL) async throws -> [VideoStream] {
        guard let requestURL = Self.resolverURL(for: url) else { throw ExtractorError.invalidLink }
        var request = URLRequest(url: requestURL, timeoutInterval: 20)
        request.setValue(Self.browserUserAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("text/html,application/xhtml+xml,application/xml;q=0.9,image/avif,image/webp,image/apng,*/*;q=0.8", forHTTPHeaderField: "Accept")
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw ExtractorError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else { throw ExtractorError.httpStatus(http.statusCode) }
        return try Self.parse(data: data, originalURL: url)
    }

    static func resolverURL(for original: URL, endpoint: String? = nil) -> URL? {
        let baseEndpoint = endpoint ?? ExtractorConfigStore.shared.snapshot().kodikVideoLinksURL
        let absolute = original.absoluteString
        let parts = absolute.components(separatedBy: "d=")
        var link = parts[0]
        if !link.isEmpty { link.removeLast() }
        link = link.replacingOccurrences(of: "https://", with: "//")
        var result = "\(baseEndpoint)?p=\(publicClientKey)&link=\(link)"
        if parts.count > 1 {
            result += "&d=" + parts.dropFirst().joined(separator: "d=")
        }
        return URL(string: result)
    }

    static func parse(data: Data, originalURL: URL) throws -> [VideoStream] {
        let payload: KodikPayload
        do {
            payload = try JSONDecoder().decode(KodikPayload.self, from: data)
        } catch {
            throw ExtractorError.invalidResponse
        }
        let headers = [
            "User-Agent": browserUserAgent,
            "Referer": originalURL.absoluteString,
        ]
        let streams = try payload.links.flatMap { quality, sources -> [VideoStream] in
            try sources.map { source in
                let url = try decodeSource(source.src, relativeTo: originalURL)
                let kind: VideoStreamKind = url.absoluteString.contains(".mp4") && !url.absoluteString.contains(":hls:") ? .mp4 : .hls
                return VideoStream(quality: quality + "p", url: url, headers: headers, kind: kind, opening: nil, ending: nil)
            }
        }
        guard !streams.isEmpty else { throw ExtractorError.noStreams }
        return streams.sorted { $0.height > $1.height }
    }

    static func decodeSource(_ source: String, relativeTo baseURL: URL?) throws -> URL {
        var value = source.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "\\/", with: "/")
        if !value.hasPrefix("http://"), !value.hasPrefix("https://"), !value.hasPrefix("//"), !value.hasPrefix("/") {
            let rotated = value.map { character -> Character in
                guard character.isASCII, character.isLetter, let scalar = character.unicodeScalars.first else { return character }
                let offset: UInt32 = scalar.value <= 90 ? 65 : 97
                return Character(UnicodeScalar((scalar.value - offset + 18) % 26 + offset)!)
            }
            guard let data = Data(base64Encoded: String(rotated)), let decoded = String(data: data, encoding: .utf8) else {
                throw ExtractorError.invalidLink
            }
            value = decoded.replacingOccurrences(of: "\\/", with: "/")
        }
        if value.hasPrefix("//") { value = "https:" + value }
        value = value.replacingOccurrences(of: ":hls:hls.m3u8", with: ":hls:manifest.m3u8")
        let url = value.hasPrefix("/") ? URL(string: value, relativeTo: baseURL)?.absoluteURL : URL(string: value)
        guard let url, let scheme = url.scheme, ["http", "https"].contains(scheme) else {
            throw ExtractorError.invalidLink
        }
        return url
    }
}

private struct KodikPayload: Decodable {
    var links: [String: [KodikSource]]

    enum CodingKeys: String, CodingKey { case links }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let values = try container.decode([String: KodikLinkValue].self, forKey: .links)
        links = values.mapValues(\.sources)
    }
}

private enum KodikLinkValue: Decodable {
    case single(KodikSource)
    case multiple([KodikSource])

    var sources: [KodikSource] {
        switch self {
        case .single(let source): [source]
        case .multiple(let sources): sources
        }
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let source = try? container.decode(KodikSource.self) {
            self = .single(source)
        } else {
            self = .multiple(try container.decode([KodikSource].self))
        }
    }
}

private struct KodikSource: Decodable {
    var src: String
    var type: String?

    private struct AnyKey: CodingKey {
        var stringValue: String
        var intValue: Int?
        init?(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { self.intValue = intValue; stringValue = String(intValue) }
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: AnyKey.self)
        let sourceKey = container.allKeys.first { $0.stringValue.lowercased() == "src" }
        let typeKey = container.allKeys.first { $0.stringValue.lowercased() == "type" }
        guard let sourceKey else { throw ExtractorError.invalidResponse }
        src = try container.decode(String.self, forKey: sourceKey)
        type = try typeKey.flatMap { try container.decodeIfPresent(String.self, forKey: $0) }
    }
}
