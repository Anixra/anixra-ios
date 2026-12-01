import Foundation

/// `GET feed/latest` — the community feed of article posts.
///
/// The live mirror answers `{"code": 401}` without a token, so the screen only
/// requests it for a signed-in session and shows the sign-in card otherwise.
struct CommunityFeedResponse: Decodable, Sendable {
    var code: Int = 0
    var articles: [CommunityArticle] = []

    enum CodingKeys: String, CodingKey {
        case code, articles
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        code = c.decodeLossyInt(forKey: .code)
        articles = c.decodeLossyArray(CommunityArticle.self, forKey: .articles)
    }
}

/// One post. The fields are the ones the APK's `Article` entity carries; the
/// body lives in a versioned block document (`payload`), so `text` is a
/// best-effort plain-text extraction of those blocks (see `JSONValue.articleText`).
struct CommunityArticle: Decodable, Sendable, Identifiable, Hashable {
    var id: Int
    var author: ProfileSnippet?
    var creationDate: Int
    var commentCount: Int
    var repostCount: Int
    var voteCount: Int
    var vote: Int
    var isPinned: Bool
    var text: String

    enum CodingKeys: String, CodingKey {
        case id, author, vote, text, payload
        case creationDate = "creation_date"
        case commentCount = "comment_count"
        case repostCount = "repost_count"
        case voteCount = "vote_count"
        case isPinned = "is_pinned"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.decodeLossyInt(forKey: .id)
        author = try? c.decodeIfPresent(ProfileSnippet.self, forKey: .author)
        creationDate = c.decodeLossyInt(forKey: .creationDate)
        commentCount = c.decodeLossyInt(forKey: .commentCount)
        repostCount = c.decodeLossyInt(forKey: .repostCount)
        voteCount = c.decodeLossyInt(forKey: .voteCount)
        vote = c.decodeLossyInt(forKey: .vote)
        isPinned = c.decodeDefault(Bool.self, forKey: .isPinned, default: false)
        let payload = try? c.decodeIfPresent(JSONValue.self, forKey: .payload)
        text = payload?.articleText ?? ""
    }
}

/// A JSON document kept in its original order. The article payload is a list
/// of typed blocks whose schema is versioned, and only a live response can
/// confirm every block type, so the feed reads the text the document carries
/// instead of guessing a full block renderer.
indirect enum JSONValue: Decodable, Sendable {
    case string(String)
    case number(Double)
    case bool(Bool)
    case null
    case array([JSONValue])
    case object([(key: String, value: JSONValue)])

    init(from decoder: Decoder) throws {
        if let container = try? decoder.container(keyedBy: DynamicKey.self) {
            var pairs: [(String, JSONValue)] = []
            for key in container.allKeys {
                let value = try container.decode(JSONValue.self, forKey: key)
                pairs.append((key.stringValue, value))
            }
            self = .object(pairs)
            return
        }
        if var container = try? decoder.unkeyedContainer() {
            var items: [JSONValue] = []
            while !container.isAtEnd {
                items.append(try container.decode(JSONValue.self))
            }
            self = .array(items)
            return
        }
        let single = try decoder.singleValueContainer()
        if single.decodeNil() {
            self = .null
        } else if let value = try? single.decode(String.self) {
            self = .string(value)
        } else if let value = try? single.decode(Bool.self) {
            self = .bool(value)
        } else if let value = try? single.decode(Double.self) {
            self = .number(value)
        } else {
            self = .null
        }
    }

    /// Plain text of an article body: every string under a text-carrying key,
    /// in document order. Links, images and formatting are not reproduced.
    var articleText: String {
        var lines: [String] = []
        collectText(into: &lines)
        return lines.joined(separator: "\n")
    }

    private static let textKeys: Set<String> = [
        "text", "title", "caption", "quote", "description", "content", "name",
    ]

    private func collectText(into lines: inout [String]) {
        switch self {
        case .array(let items):
            for item in items { item.collectText(into: &lines) }
        case .object(let pairs):
            for pair in pairs {
                if Self.textKeys.contains(pair.key) {
                    if case .string(let value) = pair.value {
                        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !trimmed.isEmpty { lines.append(trimmed) }
                        continue
                    }
                }
                pair.value.collectText(into: &lines)
            }
        case .string, .number, .bool, .null:
            break
        }
    }
}

private struct DynamicKey: CodingKey {
    var stringValue: String
    var intValue: Int?

    init?(stringValue: String) { self.stringValue = stringValue }
    init?(intValue: Int) {
        self.stringValue = String(intValue)
        self.intValue = intValue
    }
}
