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
    @State private var showAuth = false

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                accountHeader
                    .padding(.horizontal)
                picker
                    .padding(.horizontal)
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
        .navigationTitle("Закладки")
        .toolbarTitleDisplayMode(.inlineLarge)
        .refreshable { await model?.synchronize(environment) }
        .sheet(isPresented: $showAuth) {
            AuthView()
        }
        .task {
            guard model == nil else { return }
            model = BookmarksViewModel()
            await model?.synchronize(environment)
        }
    }

    @ViewBuilder
    private var accountHeader: some View {
        let session = environment.session
        HStack(spacing: 12) {
            PosterImage(url: session.profile.map { URL(string: $0.avatar) } ?? nil)
                .frame(width: 52, height: 52)
                .clipShape(Circle())
            VStack(alignment: .leading, spacing: 3) {
                Text(session.profile?.login ?? "Гостевой режим")
                    .font(.headline)
                Text(session.isSignedIn ? "Закладки синхронизируются с Anixart" : "Списки и история хранятся локально")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if session.isSignedIn {
                Button("Выйти", role: .destructive) { session.logout() }
            } else {
                Button("Войти") { showAuth = true }
                    .buttonStyle(.borderedProminent)
            }
        }
        .padding(14)
        // Plain fill, not glass: this card holds a button, and a glass
        // surface wrapping an interactive control reads as nested glass.
        .background(Color(uiColor: .secondarySystemFill), in: RoundedRectangle(cornerRadius: 18))
    }

    private var picker: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(BookmarksViewModel.Tab.allCases) { tab in
                    Button {
                        model?.tab = tab
                    } label: {
                        Text(tab.title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(model?.tab == tab ? .white : .primary)
                            .padding(.horizontal, 13)
                            .padding(.vertical, 8)
                            .background {
                                if model?.tab == tab {
                                    Capsule().fill(.indigo)
                                } else {
                                    Capsule().fill(.ultraThinMaterial)
                                }
                            }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    @ViewBuilder
    private func content(_ model: BookmarksViewModel) -> some View {
        if model.tab == .history {
            let records = environment.library.history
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
        NavigationLink(value: record.release.id) {
            HStack(spacing: 12) {
                PosterImage(url: record.release.imageURL)
                    .frame(width: 74, height: 104)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                VStack(alignment: .leading, spacing: 6) {
                    Text(record.release.title).font(.body.weight(.semibold)).lineLimit(2)
                    Text(record.episode.name.isEmpty ? "Серия \(record.episode.position)" : record.episode.name)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Text(record.position.formatted(.number.precision(.fractionLength(0))) + " сек")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(.tertiary)
            }
            .padding(10)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18))
        }
        .buttonStyle(.plain)
        .padding(.horizontal)
    }

    private func empty(_ title: String, _ message: String) -> some View {
        ContentUnavailableView(title, systemImage: "bookmark", description: Text(message))
            .frame(maxWidth: .infinity, minHeight: 260)
    }
}
