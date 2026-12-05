import Foundation
import Testing
@testable import Anixra

@Suite("Stage 4 Discover, Community HTML & Multi-Search")
struct Stage4DiscoverCommunitySearchTests {
    @Test("AnixartHTMLFormatter parses inline HTML tags and entities cleanly")
    func htmlFormatterParsesTagsAndEntities() {
        let html = #"<b>Привет</b> &amp; <i>мир</i>! &#34;Цитата&#34; &#x1f3c7;&#x1f3fb;<br><a href="https://anixart.tv">Ссылка</a> &mdash; <script>alert(1)</script><code>ok</code>"#
        let attributed = AnixartHTMLFormatter.attributedString(from: html)
        let plain = String(attributed.characters)

        #expect(plain == "Привет & мир! \"Цитата\" 🏇🏻\nСсылка — alert(1)ok")
        #expect(!plain.contains("<b>"))
        #expect(!plain.contains("<a "))
        #expect(!plain.contains("&amp;"))

        let hasLink = attributed.runs.contains { $0.link == URL(string: "https://anixart.tv") }
        #expect(hasLink)
    }

    @Test("AnixartHTMLFormatter rejects non-http(s) links")
    func htmlFormatterRejectsUnsafeSchemes() {
        let html = #"<a href="javascript:alert(1)">Tap</a>"#
        let attributed = AnixartHTMLFormatter.attributedString(from: html)
        #expect(String(attributed.characters) == "Tap")
        #expect(!attributed.runs.contains { $0.link != nil })
    }

    @Test("ArticlesSearchRequest and ChannelsSearchRequest encode snake_case keys")
    func searchRequestsEncoding() throws {
        let articleReq = ArticlesSearchRequest(channelId: 42, query: "манга")
        let articleJSON = try JSONSerialization.jsonObject(with: JSONEncoder().encode(articleReq)) as? [String: Any]
        #expect(articleJSON?["channel_id"] as? Int == 42)
        #expect(articleJSON?["query"] as? String == "манга")

        let channelReq = ChannelsSearchRequest(query: "студия", permission: nil, isBlog: true, isSubscribed: false)
        let channelJSON = try JSONSerialization.jsonObject(with: JSONEncoder().encode(channelReq)) as? [String: Any]
        #expect(channelJSON?["query"] as? String == "студия")
        #expect(channelJSON?["is_blog"] as? Bool == true)
        #expect(channelJSON?["is_subscribed"] as? Bool == false)
    }

    @Test("SearchScope covers universal and all five Anixart search scopes")
    func searchScopes() {
        #expect(SearchScope.allCases.map(\.title) == ["Везде", "Релизы", "Коллекции", "Каналы", "Лента", "Люди"])
    }

    @Test("ArticleMediaItem uses width/height aspectRatio clamped for SwiftUI")
    func mediaAspectRatio() throws {
        let wideJSON = #"{"id":"1","url":"https://example.com/a.jpg","width":1920,"height":1080}"#
        let wide = try JSONDecoder().decode(ArticleMediaItem.self, from: Data(wideJSON.utf8))
        #expect(abs(wide.aspectRatio - (16.0 / 9.0)) < 0.01)

        let extremeTallJSON = #"{"id":"2","url":"https://example.com/b.jpg","width":200,"height":1000}"#
        let tall = try JSONDecoder().decode(ArticleMediaItem.self, from: Data(extremeTallJSON.utf8))
        #expect(tall.aspectRatio == 0.6)
    }
}
