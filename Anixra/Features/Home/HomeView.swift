import SwiftUI
import UIKit

enum HomeSection: String, CaseIterable, Identifiable {
    case latest, ongoing, announced, completed, schedule
    var id: String { rawValue }
    var title: String {
        switch self {
        case .latest: "Последнее"
        case .ongoing: "Онгоинги"
        case .announced: "Анонсы"
        case .completed: "Завершённые"
        case .schedule: "Расписание"
        }
    }
    var statusId: Int? {
        switch self {
        case .completed: 1
        case .ongoing: 2
        case .announced: 3
        default: nil
        }
    }
}

@Observable
@MainActor
final class HomeViewModel {
    var section: HomeSection = .latest
    private(set) var releases: [AnimeRelease] = []
    private(set) var schedule: ScheduleResponse?
    private(set) var isLoading = false
    private(set) var isLoadingMore = false
    var errorMessage: String?

    private let api: AnixartAPIClient
    private var page = 0
    private var totalPages = 1

    init(api: AnixartAPIClient) { self.api = api }

    func load() async {
        guard !isLoading else { return }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            if section == .schedule {
                schedule = try await api.schedule()
            } else {
                page = 0
                var filter = FilterRequest()
                filter.statusId = section.statusId
                let result = try await api.filter(filter, page: page)
                releases = result.content
                totalPages = result.totalPageCount
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func select(_ newSection: HomeSection) async {
        guard section != newSection else { return }
        section = newSection
        releases = []
        schedule = nil
        errorMessage = nil
        await load()
    }

    func loadMore() async {
        guard !isLoadingMore, !isLoading, section != .schedule, page + 1 < totalPages else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }
        do {
            var filter = FilterRequest()
            filter.statusId = section.statusId
            let result = try await api.filter(filter, page: page + 1)
            page += 1
            releases.append(contentsOf: result.content)
            totalPages = result.totalPageCount
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

struct HomeView: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var model: HomeViewModel?

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 20) {
                if let record = continueWatching {
                    continueCarousel(record)
                }
                sectionPicker
                if let model {
                    content(model)
                } else {
                    ProgressView().frame(maxWidth: .infinity).padding(.top, 60)
                }
            }
            .padding(.bottom, 20)
        }
        .navigationTitle("Anixra")
        // iOS 26's inline-large title keeps the prominent title in the toolbar
        // instead of reserving the tall legacy large-title band, so the feed
        // starts right under the status area and stays consistent with Search.
        .toolbarTitleDisplayMode(.inlineLarge)
        .refreshable { await model?.load() }
        .task {
            guard model == nil else { return }
            model = HomeViewModel(api: environment.api)
            await model?.load()
        }
    }

    /// The Android "Последнее" tab opens with a continue-watching strip above the feed.
    private var continueWatching: WatchRecord? {
        environment.library.history.first
    }

    private func continueCarousel(_ record: WatchRecord) -> some View {
        let percent = record.duration > 0
            ? min(1, max(0, record.position / record.duration))
            : 0
        let episodeLabel = record.episode.name.isEmpty
            ? "Серия \(record.episode.position)"
            : "Серия \(record.episode.position) · \(record.episode.name)"
        return VStack(alignment: .leading, spacing: 10) {
            Text("Продолжить просмотр")
                .font(.headline)
                .padding(.horizontal)
            NavigationLink(value: record.release.id) {
                HStack(spacing: 12) {
                    PosterImage(url: record.release.imageURL)
                        .frame(width: 92, height: 128)
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                    VStack(alignment: .leading, spacing: 6) {
                        Text(record.release.title)
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(2)
                        Text(episodeLabel)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        if percent > 0 {
                            ProgressView(value: percent)
                                .tint(.indigo)
                        }
                        Text(percent > 0 ? "Просмотрено \(Int(percent * 100))%" : "Смотреть с начала")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                    Spacer(minLength: 0)
                }
                .padding(12)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18))
            }
            .buttonStyle(.plain)
            .padding(.horizontal)
        }
    }

    private var sectionPicker: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(HomeSection.allCases) { section in
                    Button {
                        guard let model, model.section != section else { return }
                        Task { await model.select(section) }
                    } label: {
                        Text(section.title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(model?.section == section ? .white : .primary)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 9)
                            .background {
                                if model?.section == section {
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
        // Inset the scrollable content instead of the ScrollView itself: the
        // chips scroll edge-to-edge and keep the same 16pt gutter as the grid.
        .contentMargins(.horizontal, 16, for: .scrollContent)
    }

    @ViewBuilder
    private func content(_ model: HomeViewModel) -> some View {
        if model.section == .schedule {
            if let schedule = model.schedule {
                ScheduleView(schedule: schedule)
            } else if model.isLoading {
                ProgressView().frame(maxWidth: .infinity).padding(.top, 60)
            }
        } else {
            ReleaseGrid(releases: model.releases)
            if model.isLoadingMore {
                ProgressView().frame(maxWidth: .infinity)
            } else if !model.releases.isEmpty {
                Color.clear.frame(height: 1).task { await model.loadMore() }
            }
        }
        if model.isLoading, model.releases.isEmpty, model.schedule == nil {
            ProgressView().frame(maxWidth: .infinity).padding(.top, 60)
        }
        if let message = model.errorMessage, model.releases.isEmpty, model.schedule == nil {
            ErrorRetryView(message: message) { Task { await model.load() } }
        }
    }
}

private struct ScheduleView: View {
    let schedule: ScheduleResponse
    @State private var weekday = Calendar.current.component(.weekday, from: Date())
    private let days = [
        (2, "Пн"), (3, "Вт"), (4, "Ср"), (5, "Чт"), (6, "Пт"), (7, "Сб"), (1, "Вс"),
    ]

    var body: some View {
        VStack(spacing: 18) {
            Picker("День недели", selection: $weekday) {
                ForEach(days, id: \.0) { day in
                    Text(day.1).tag(day.0)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal)
            ReleaseGrid(releases: schedule.releases(for: weekday))
        }
    }
}
