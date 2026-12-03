import Foundation

/// The downloads index: one JSON file, written atomically, so a crash never
/// leaves half a list. No database — the list is small and this file is the
/// source of truth for what the app may play offline.
struct OfflineDownloadIndex: Sendable {
    let directory: URL
    let fileURL: URL

    init(directory: URL) {
        self.directory = directory
        fileURL = directory.appendingPathComponent("index.json")
    }

    func load() -> [OfflineDownloadRecord] {
        guard let data = try? Data(contentsOf: fileURL) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode([OfflineDownloadRecord].self, from: data)) ?? []
    }

    func save(_ records: [OfflineDownloadRecord]) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(records)
        // `.atomic` writes to a temporary file and renames it, so an
        // interrupted save cannot truncate the index.
        try data.write(to: fileURL, options: .atomic)
    }

    /// A record may outlive its file: the system can purge the downloads
    /// container, and an interrupted delete can remove the asset first. A row
    /// that claims "downloaded" without a file would fail at play time, so the
    /// state is corrected here — with a reason the user can see.
    static func reconciled(
        _ records: [OfflineDownloadRecord],
        fileExists: (String) -> Bool
    ) -> [OfflineDownloadRecord] {
        records.map { record in
            var record = record
            switch record.state {
            case .completed:
                guard let fileName = record.fileName, fileExists(fileName) else {
                    record.state = .failed
                    record.progress = 0
                    record.bytes = 0
                    record.fileName = nil
                    record.error = "Файл загрузки не найден: возможно, система удалила его."
                    return record
                }
            case .queued, .downloading:
                // Nothing can still be downloading after a cold start.
                record.state = .failed
                record.progress = 0
                record.error = "Загрузка прервалась. Нажмите, чтобы повторить."
            case .failed:
                break
            }
            return record
        }
    }
}
