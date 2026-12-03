import SwiftUI

@Observable
@MainActor
final class BookmarksViewModel {
    enum Tab: String, CaseIterable, Identifiable {
        case history, watching, planned, completed, postponed, dropped
        var id: String { rawValue }
        var title: String {
            switch self {
            case .history: "История"
            case .watching: BookmarkStatus.watching.title
            case .planned: BookmarkStatus.planned.title
            case .completed: BookmarkStatus.completed.title
            case .postponed: BookmarkStatus.postponed.title
            case .dropped: BookmarkStatus.dropped.title
            }
        }
        var status: BookmarkStatus? {
            switch self {
            case .history: nil
            case .watching: .watching
            case .planned: .planned
            case .completed: .completed
            case .postponed: .postponed
            case .dropped: .dropped
            }
        }
    }

    var tab: Tab = .history
    private(set) var isLoading = false
    var errorMessage: String?

    func synchronize(_ environment: AppEnvironment) async {
        guard !isLoading else { return }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            await environment.synchronizeBookmarks()
            if environment.session.isSignedIn {
                _ = try await environment.api.history(page: 0)
            }
        } catch {
            errorMessage = "Локальные данные доступны, сервер недоступен: \(error.localizedDescription)"
        }
    }
}

struct BookmarksView: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var model: BookmarksViewModel?

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                // Account management lives in the profile page now. This tab is
                // only the user's local lists, so no profile/auth card takes
                // space here.
                picker
                if let model {
                    content(model)
                    if let message = model.errorMessage {
                        Text(message)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal)
                    }
                } else {
                    ContentUnavailableView("Загрузка…", systemImage: "bookmark",
                                          description: Text("Подготавливаем ваши списки"))
                        .frame(maxWidth: .infinity, minHeight: 260)
                }
            }
            .padding(.bottom, 20)
        }
        .scrollEdgeEffectStyle(.soft, for: .top)
        .navigationTitle("Закладки")
        .toolbarTitleDisplayMode(.inlineLarge)
        .refreshable { await model?.synchronize(environment) }
        .task {
            guard model == nil else { return }
            model = BookmarksViewModel()
            await model?.synchronize(environment)
        }
    }

    private var picker: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) {
                    ForEach(BookmarksViewModel.Tab.allCases) { tab in
                        Button {
                            model?.tab = tab
                        } label: {
                            Text(tab.title)
                                .anixraFilterChip(isSelected: model?.tab == tab)
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(model?.tab == tab ? .isSelected : [])
                    }
                }
            }
        }
        .contentMargins(.horizontal, 16, for: .scrollContent)
    }

    @ViewBuilder
    private func content(_ model: BookmarksViewModel) -> some View {
        if model.tab == .history {
            let records = environment.library.latestHistoryByRelease
            if records.isEmpty {
                empty("История пуста", "Начните просмотр, и серия появится здесь")
            }
            ForEach(records) { record in
                historyRow(record)
            }
        } else if let status = model.tab.status {
            let records = environment.library.bookmarks.filter { $0.status == status }
            if records.isEmpty {
                empty(status.title, "Добавьте релиз со страницы аниме")
            }
            ReleaseGrid(releases: records.map(\.release))
        }
    }

    private func historyRow(_ record: WatchRecord) -> some View {
        NavigationLink(value: AppRoute.release(record.release.id)) {
            HStack(spacing: 12) {
                PosterImage(url: record.release.imageURL)
                    .frame(width: 74, height: 104)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                VStack(alignment: .leading, spacing: 6) {
                    Text(record.release.title).font(.body.weight(.semibold)).lineLimit(2)
                    Text(record.episode.name.isEmpty ? "Серия \(record.episode.position)" : record.episode.name)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Text(record.duration > 0
                         ? "Серия \(record.episode.position) · \(AnixraFormatters.clock(record.position)) / \(AnixraFormatters.clock(record.duration))"
                         : "Серия \(record.episode.position)")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(.tertiary)
            }
            .padding(10)
            .anixraCardSurface(cornerRadius: 18)
        }
        .buttonStyle(.plain)
        .padding(.horizontal)
    }

    private func empty(_ title: String, _ message: String) -> some View {
        ContentUnavailableView(title, systemImage: "bookmark", description: Text(message))
            .frame(maxWidth: .infinity, minHeight: 260)
    }
}
