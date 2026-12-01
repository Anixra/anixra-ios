import Foundation
import Testing
@testable import Anixra

@Suite("Community feed")
struct CommunityTests {
    /// The feed body is a versioned block document; the card shows the text the
    /// document carries, in document order, and skips links and images.
    @Test("Article text is extracted from the block document in order")
    func articleText() throws {
        let json = """
        {
          "code": 0,
          "articles": [
            {
              "id": 42,
              "creation_date": 1700000000,
              "comment_count": 3,
              "repost_count": 1,
              "vote_count": 9,
              "is_pinned": true,
              "author": { "id": 7, "login": "mikan", "avatar": "https://example.com/a.jpg" },
              "payload": {
                "version": "2.26.5",
                "blocks": [
                  { "type": "header", "text": "Весенний сезон" },
                  { "type": "paragraph", "text": "Первый абзац." },
                  { "type": "media", "url": "https://example.com/i.jpg" },
                  { "type": "paragraph", "text": "Второй абзац." }
                ]
              }
            }
          ]
        }
        """.data(using: .utf8)!

        let feed = try JSONDecoder().decode(CommunityFeedResponse.self, from: json)
        #expect(feed.code == 0)
        let article = try #require(feed.articles.first)
        #expect(article.id == 42)
        #expect(article.author?.login == "mikan")
        #expect(article.commentCount == 3)
        #expect(article.isPinned)
        #expect(article.text == "Весенний сезон\nПервый абзац.\nВторой абзац.")
    }

    @Test("A guest feed answer decodes to an empty list")
    func guestAnswer() throws {
        let feed = try JSONDecoder().decode(
            CommunityFeedResponse.self,
            from: Data(#"{"code":401}"#.utf8)
        )
        #expect(feed.code == 401)
        #expect(feed.articles.isEmpty)
    }
}
