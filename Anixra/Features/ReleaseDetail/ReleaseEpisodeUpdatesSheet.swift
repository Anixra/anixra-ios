import SwiftUI

/// History of episode/voiceover updates for a release (`GET /episode/updates/{releaseId}/{page}`).
struct ReleaseEpisodeUpdatesSheet: View {
    let releaseID: Int
    let releaseTitle: String

    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss
    @State private var items: [EpisodeUpdateItem] = []
    @State private var nextPage = 0
    @State private var hasMore = false
    @State private var isLoading = false
    @State private var isLoadingMore = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Group {
                if isLoading && items.isEmpty {
                    ProgressView("Загружаем историю обновлений…")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let errorMessage, items.isEmpty {
                    ErrorRetryView(message: errorMessage) {
                        Task { await load(reset: true) }
                    }
                } else if items.isEmpty {
                    ContentUnavailableView(
                        "История пуста",
                        systemImage: "clock.arrow.circlepath",
                        description: Text("Для этого релиза пока нет записей об обновлениях серий.")
                    )
                } else {
                    list
                }
            }
            .navigationTitle("История обновлений")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Закрыть") { dismiss() }
                }
            }
            .refreshable {
                await load(reset: true)
            }
            .task {
                if items.isEmpty {
                    await load(reset: true)
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private var list: some View {
        List {
            if !releaseTitle.isEmpty {
                Section {
                    Text(releaseTitle)
                        .font(.subheadline.weight(.semibold))
                }
            }
            Section {
                ForEach(items) { item in
                    row(item)
                        .onAppear {
                            if item.id == items.last?.id, hasMore {
                                Task { await loadMore() }
                            }
                        }
                }
                if isLoadingMore {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                }
            }
        }
    }

    private func row(_ item: EpisodeUpdateItem) -> some View {
        let subtitle = [
            item.lastEpisodeTypeUpdateName,
            item.lastEpisodeSourceUpdateName
        ]
        .filter { !$0.isEmpty }
        .joined(separator: " · ")

        return HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(item.lastEpisodeUpdateName.isEmpty ? "Обновление серии" : item.lastEpisodeUpdateName)
                    .font(.subheadline.weight(.medium))
                if !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 8)
            if item.lastEpisodeUpdateDate > 0 {
                Text(AnixraFormatters.relativeDate(unixSeconds: item.lastEpisodeUpdateDate))
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .multilineTextAlignment(.trailing)
            }
        }
        .padding(.vertical, 2)
    }

    private func load(reset: Bool) async {
        if reset {
            nextPage = 0
        }
        guard !isLoading else { return }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            let page = try await environment.api.episodeUpdates(releaseId: releaseID, page: 0)
            items = page.content
            nextPage = 1
            hasMore = page.content.count >= 25
        } catch {
            if items.isEmpty {
                errorMessage = descriptiveMessage(for: error)
            }
        }
    }

    private func loadMore() async {
        guard hasMore, !isLoading, !isLoadingMore else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }
        let pageNumber = nextPage
        do {
            let page = try await environment.api.episodeUpdates(releaseId: releaseID, page: pageNumber)
            let existing = Set(items.map(\.id))
            let fresh = page.content.filter { !existing.contains($0.id) }
            items.append(contentsOf: fresh)
            nextPage = pageNumber + 1
            hasMore = page.content.count >= 25 && !fresh.isEmpty
        } catch {
            hasMore = false
        }
    }
}
