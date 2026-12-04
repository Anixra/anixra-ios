import Foundation
import SwiftUI

/// Safe, pure-Swift inline HTML to `AttributedString` converter for Anixart
/// article blocks (`<b>`, `<i>`, `<u>`, `<s>`, `<code>`, `<a href>`, `<br>`, `<p>`).
/// Unknown tags are stripped cleanly; markup is never executed.
enum AnixartHTMLFormatter {
    static func attributedString(from rawHTML: String) -> AttributedString {
        guard !rawHTML.isEmpty else { return AttributedString() }
        // Fast path when there are no HTML tags or entities.
        if !rawHTML.contains("<") && !rawHTML.contains("&") {
            return applyHashtagLinks(to: AttributedString(rawHTML))
        }

        var result = AttributedString()
        var isBold = false
        var isItalic = false
        var isUnderline = false
        var isStrike = false
        var isCode = false
        var activeLink: URL?

        func appendSegment(_ text: String) {
            let decoded = decodeEntities(text)
            guard !decoded.isEmpty else { return }
            var piece = AttributedString(decoded)
            var intent: InlinePresentationIntent = []
            if isBold { intent.insert(.stronglyEmphasized) }
            if isItalic { intent.insert(.emphasized) }
            if isCode { intent.insert(.code) }
            if !intent.isEmpty {
                piece.inlinePresentationIntent = intent
            }
            if isUnderline {
                piece.underlineStyle = .single
            }
            if isStrike {
                piece.strikethroughStyle = .single
            }
            if let activeLink {
                piece.link = activeLink
            }
            result.append(piece)
        }

        var index = rawHTML.startIndex
        while index < rawHTML.endIndex {
            if rawHTML[index] == "<", let close = rawHTML[index...].firstIndex(of: ">") {
                let tagContent = String(rawHTML[rawHTML.index(after: index)..<close])
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                let lower = tagContent.lowercased()

                if lower == "br" || lower == "br/" || lower == "br /" {
                    appendSegment("\n")
                } else if lower == "/p" || lower == "/div" {
                    if !result.characters.isEmpty && result.characters.last != "\n" {
                        appendSegment("\n")
                    }
                } else if lower == "b" || lower == "strong" {
                    isBold = true
                } else if lower == "/b" || lower == "/strong" {
                    isBold = false
                } else if lower == "i" || lower == "em" {
                    isItalic = true
                } else if lower == "/i" || lower == "/em" {
                    isItalic = false
                } else if lower == "u" {
                    isUnderline = true
                } else if lower == "/u" {
                    isUnderline = false
                } else if lower == "s" || lower == "del" || lower == "strike" {
                    isStrike = true
                } else if lower == "/s" || lower == "/del" || lower == "/strike" {
                    isStrike = false
                } else if lower == "code" {
                    isCode = true
                } else if lower == "/code" {
                    isCode = false
                } else if lower.hasPrefix("a ") || lower == "a" {
                    activeLink = extractHref(from: tagContent)
                } else if lower == "/a" {
                    activeLink = nil
                }

                index = rawHTML.index(after: close)
            } else {
                let nextTag = rawHTML[index...].firstIndex(of: "<") ?? rawHTML.endIndex
                appendSegment(String(rawHTML[index..<nextTag]))
                index = nextTag
            }
        }

        return applyHashtagLinks(to: result)
    }

    /// Highlights standalone `#hashtag` tokens without overwriting explicit `<a href>` links.
    static func applyHashtagLinks(to input: AttributedString) -> AttributedString {
        let plain = String(input.characters)
        guard plain.contains("#"),
              let regex = try? NSRegularExpression(pattern: #"(?:^|(?<=[\s(\["«]))#([\p{L}\p{N}_]{2,40})"#) else {
            return input
        }
        var output = input
        let nsPlain = plain as NSString
        let matches = regex.matches(in: plain, range: NSRange(location: 0, length: nsPlain.length))
        for match in matches {
            guard match.numberOfRanges > 1,
                  let swiftRange = Range(match.range, in: plain),
                  let tagRange = Range(match.range(at: 1), in: plain),
                  let attrStart = AttributedString.Index(swiftRange.lowerBound, within: output),
                  let attrEnd = AttributedString.Index(swiftRange.upperBound, within: output) else {
                continue
            }
            let attrSliceRange = attrStart..<attrEnd
            guard output[attrSliceRange].link == nil else { continue }
            let tag = String(plain[tagRange])
            if let encoded = tag.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
               let url = URL(string: "anixra://hashtag/\(encoded)") {
                output[attrSliceRange].link = url
            }
        }
        return output
    }

    static func plainText(from rawHTML: String) -> String {
        String(attributedString(from: rawHTML).characters)
    }

    static func decodeEntities(_ text: String) -> String {
        guard text.contains("&") else { return text }
        var output = text
        let named: [(String, String)] = [
            ("&nbsp;", " "),
            ("&amp;", "&"),
            ("&lt;", "<"),
            ("&gt;", ">"),
            ("&quot;", "\""),
            ("&#39;", "'"),
            ("&apos;", "'"),
            ("&mdash;", "—"),
            ("&ndash;", "–"),
            ("&laquo;", "«"),
            ("&raquo;", "»"),
            ("&hellip;", "…"),
        ]
        for (entity, replacement) in named {
            output = output.replacingOccurrences(of: entity, with: replacement)
        }
        return decodeNumericEntities(output)
    }

    private static func decodeNumericEntities(_ text: String) -> String {
        guard text.contains("&#"),
              let regex = try? NSRegularExpression(pattern: #"&#(x[0-9a-fA-F]+|[0-9]+);"#) else {
            return text
        }
        let nsText = text as NSString
        let matches = regex.matches(in: text, range: NSRange(location: 0, length: nsText.length))
        guard !matches.isEmpty else { return text }

        let result = NSMutableString(string: text)
        for match in matches.reversed() {
            let body = nsText.substring(with: match.range(at: 1))
            let scalarValue: UInt32?
            if body.hasPrefix("x") || body.hasPrefix("X") {
                scalarValue = UInt32(body.dropFirst(), radix: 16)
            } else {
                scalarValue = UInt32(body, radix: 10)
            }
            if let scalarValue, let scalar = UnicodeScalar(scalarValue) {
                result.replaceCharacters(in: match.range, with: String(scalar))
            }
        }
        return result as String
    }

    private static func extractHref(from tag: String) -> URL? {
        let pattern = #"href\s*=\s*["']([^"']+)["']"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else {
            return nil
        }
        let range = NSRange(tag.startIndex..., in: tag)
        guard let match = regex.firstMatch(in: tag, range: range),
              match.numberOfRanges > 1,
              let urlRange = Range(match.range(at: 1), in: tag) else {
            return nil
        }
        let raw = decodeEntities(String(tag[urlRange]))
        guard let url = URL(string: raw),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else {
            return nil
        }
        return url
    }
}
