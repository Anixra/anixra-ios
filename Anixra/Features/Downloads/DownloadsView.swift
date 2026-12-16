import SwiftUI

/// Everything the app has downloaded, grouped by release. A row is the real
/// state of one episode: queued, downloading with a live fraction, on disk with
/// its size, or failed with the reason and a retry. Nothing here is a preview
/// of a feature — a row exists only after the server allowed the download.
struct DownloadsView: View {
    /// `nil` is the whole library; a release id narrows the screen to it.
    var releaseID: Int? = nil

    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        Group {
            if visibleRecords.isEmpty {
                ContentUnavailableView(
                    "Загрузок нет",
                    systemImage: "arrow.down.circle",
                    description: Text("Скачайте серии из списка серий релиза — они будут доступны без сети.")
                )
            } else {
                list
            }
        }
        .navigationTitle("Загрузки")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            if environment.session.isSignedIn {
                await environment.downloads.syncWatchedPositions(using: environment.api)
            }
        }
        .refreshable {
            if environment.session.isSignedIn {
                await environment.downloads.syncWatchedPositions(using: environment.api)
            }
        }
    }

    private var visibleRecords: [OfflineDownloadRecord] {
        guard let releaseID else { return environment.downloads.records }
        return environment.downloads.records.filter { $0.key.releaseId == releaseID }
    }

    private var list: some View {
        List {
            ForEach(groups) { group in
                Section {
                    ForEach(group.records) { record in
                        row(record)
                    }
                } header: {
                    Text(group.title)
                }
            }
            Section {
                LabeledContent("На диске") {
                    Text(OfflineDownloadRecord.formatted(bytes: visibleRecords.reduce(0) { $0 + $1.bytes }))
                }
            } footer: {
                Text("Загрузки хранятся локально в контейнере приложения, а отметки просмотра синхронизируются с сервером при наличии сети.")
            }
        }
    }

    private func isWatched(_ record: OfflineDownloadRecord) -> Bool {
        if environment.downloads.isServerWatched(record.key) { return true }
        return environment.library.history.contains {
            $0.release.id == record.key.releaseId
                && $0.episode.position == record.key.position
                && $0.isCompleted
        }
    }

    private func row(_ record: OfflineDownloadRecord) -> some View {
        let watched = isWatched(record)
        return Button {
            play(record)
        } label: {
            HStack(alignment: .top, spacing: 12) {
                PosterImage(url: URL(string: record.releaseImage))
                    .frame(width: 46, height: 62)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(episodeTitle(record))
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        if watched {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.caption)
                                .foregroundStyle(Color.accentColor)
                                .accessibilityLabel("Просмотрено")
                        }
                    }
                    Text([record.dubberName, record.sourceName]
                        .filter { !$0.isEmpty }
                        .joined(separator: " · "))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    status(record, watched: watched)
                }
                Spacer(minLength: 0)
                if record.state == .completed {
                    Image(systemName: "play.circle.fill")
                        .font(.title3)
                        .foregroundStyle(.tint)
                }
            }
            .padding(.vertical, 2)
        }
        .buttonStyle(.plain)
        .disabled(record.state != .completed)
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            Button(role: .destructive) {
                environment.downloads.delete(record.key)
            } label: {
                Label("Удалить", systemImage: "trash")
            }
            if record.state == .downloading || record.state == .queued {
                Button {
                    environment.downloads.cancel(record.key)
                } label: {
                    Label("Отменить", systemImage: "xmark")
                }
                .tint(.orange)
            }
            if record.state == .failed {
                Button {
                    environment.downloads.retry(record.key)
                } label: {
                    Label("Повторить", systemImage: "arrow.clockwise")
                }
                .tint(.indigo)
            }
        }
        .contextMenu {
            if record.state == .completed {
                Button {
                    play(record)
                } label: {
                    Label("Смотреть офлайн", systemImage: "play.fill")
                }
            }
            if record.state == .failed {
                Button {
                    environment.downloads.retry(record.key)
                } label: {
                    Label("Повторить", systemImage: "arrow.clockwise")
                }
            }
            Button(role: .destructive) {
                environment.downloads.delete(record.key)
            } label: {
                Label("Удалить", systemImage: "trash")
            }
        }
    }

    @ViewBuilder
    private func status(_ record: OfflineDownloadRecord, watched: Bool) -> some View {
        switch record.state {
        case .queued:
            Text("В очереди")
                .font(.caption)
                .foregroundStyle(.secondary)
        case .downloading:
            VStack(alignment: .leading, spacing: 3) {
                ProgressView(value: record.progress)
                    .tint(.indigo)
                Text("Скачиваем \(Int(record.progress * 100))%")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
        case .completed:
            let parts = ["Скачано", record.formattedSize, watched ? "Просмотрено" : nil]
                .compactMap { $0 }
            Text(parts.joined(separator: " · "))
                .font(.caption)
                .foregroundStyle(.secondary)
        case .failed:
            Text(record.error ?? "Загрузка не удалась")
                .font(.caption)
                .foregroundStyle(.orange)
                .lineLimit(2)
        }
    }

    private func episodeTitle(_ record: OfflineDownloadRecord) -> String {
        PlayerEpisodeTitle.subtitle(position: record.key.position, name: record.episodeName)
    }

    /// Plays the exact source that was downloaded: the player would otherwise
    /// pick the user's preferred voice-over, which may not be on disk.
    private func play(_ record: OfflineDownloadRecord) {
        guard record.state == .completed else { return }
        environment.playback.preferences.setPreferredDubber(record.dubberID)
        environment.playback.preferences.setPreferredSource(record.key.sourceId)
        environment.playback.present(
            release: AnimeRelease(
                id: record.key.releaseId,
                titleRu: record.releaseTitle,
                image: record.releaseImage
            ),
            preferredEpisode: record.key.position
        )
    }

    private struct ReleaseGroup: Identifiable {
        let releaseID: Int
        let title: String
        let records: [OfflineDownloadRecord]
        var id: Int { releaseID }
    }

    private var groups: [ReleaseGroup] {
        Dictionary(grouping: visibleRecords, by: \.key.releaseId)
            .map { releaseID, records in
                ReleaseGroup(
                    releaseID: releaseID,
                    title: records.first?.releaseTitle ?? "Релиз \(releaseID)",
                    records: records.sorted { $0.createdAt > $1.createdAt }
                )
            }
            .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }
}

extension OfflineDownloadRecord {
    /// One place for byte formatting, so the settings row and the list agree.
    static func formatted(bytes: Int64) -> String {
        guard bytes > 0 else { return "0 МБ" }
        return ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}
