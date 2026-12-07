import Foundation
import SwiftUI
import UniformTypeIdentifiers

/// The export side of the bookmark backup: the bytes go through the system
/// document picker, so the user picks the destination and the app leaves no
/// temporary file behind.
struct BookmarkArchiveDocument: FileDocument {
    static let readableContentTypes: [UTType] = [.json, .commaSeparatedText, .plainText]

    var data: Data

    init(data: Data) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else {
            throw CocoaError(.fileReadCorruptFile)
        }
        self.data = data
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

enum BookmarkExportFormat: String, CaseIterable, Identifiable, Sendable {
    case json
    case csv
    case txt

    var id: String { rawValue }

    var contentType: UTType {
        switch self {
        case .json: .json
        case .csv: .commaSeparatedText
        case .txt: .plainText
        }
    }

    var fileExtension: String { rawValue }

    func encode(bookmarks: [BookmarkRecord]) throws -> Data {
        switch self {
        case .json:
            return try BookmarkArchive(bookmarks: bookmarks).encoded()
        case .csv:
            return Data(Self.buildCSV(bookmarks).utf8)
        case .txt:
            return Data(Self.buildTXT(bookmarks).utf8)
        }
    }

    static func buildCSV(_ bookmarks: [BookmarkRecord]) -> String {
        var lines = ["id,title,original_title,status,year,grade"]
        for item in bookmarks.sorted(by: { $0.updatedAt > $1.updatedAt }) {
            let r = item.release
            let fields = [
                String(r.id),
                escapeCSV(r.title),
                escapeCSV(r.titleOriginal ?? ""),
                escapeCSV(item.status.title),
                escapeCSV(r.year ?? ""),
                r.grade > 0 ? String(format: "%.1f", r.grade) : ""
            ]
            lines.append(fields.joined(separator: ","))
        }
        return lines.joined(separator: "\n") + "\n"
    }

    static func buildTXT(_ bookmarks: [BookmarkRecord]) -> String {
        let grouped = Dictionary(grouping: bookmarks, by: \.status)
        var blocks: [String] = []
        for status in BookmarkStatus.allCases {
            guard let items = grouped[status], !items.isEmpty else { continue }
            var lines = ["=== \(status.title) (\(items.count)) ==="]
            for item in items.sorted(by: { $0.release.title.localizedCompare($1.release.title) == .orderedAscending }) {
                let year = item.release.year.map { " (\($0))" } ?? ""
                lines.append("• \(item.release.title)\(year) — https://anixart.tv/release/\(item.release.id)")
            }
            blocks.append(lines.joined(separator: "\n"))
        }
        return blocks.joined(separator: "\n\n") + "\n"
    }

    private static func escapeCSV(_ value: String) -> String {
        let escaped = value.replacingOccurrences(of: "\"", with: "\"\"")
        if escaped.contains(",") || escaped.contains("\"") || escaped.contains("\n") {
            return "\"\(escaped)\""
        }
        return escaped
    }
}
