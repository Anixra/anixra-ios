import SwiftUI
import UIKit

@Observable
@MainActor
final class CommunityViewModel {
    enum Phase: Equatable {
        case idle
        case loading
        case loaded
        /// `feed/latest` answers `{"code": 401}` for a guest: the feed is only
        /// visible to a signed-in account.
        case needsSignIn
        case failed(String)
    }

    private static let requestTimeout: Double = 30

    private(set) var articles: [CommunityArticle] = []
    private(set) var phase: Phase = .idle
    private let api: AnixartAPIClient

    init(api: AnixartAPIClient) { self.api = api }

    func load(refresh: Bool = false) async {
        if phase == .loading, !refresh { return }
        phase = .loading
        let api = self.api
        do {
            let response = try await withTimeout(seconds: Self.requestTimeout) {
                try await api.communityFeed()
            }
            articles = response.articles
            phase = .loaded
        } catch {
            if error is CancellationError || Task.isCancelled {
                phase = articles.isEmpty ? .idle : .loaded
                return
            }
            if let apiError = error as? AnixartError, case .api(401) = apiError {
                phase = .needsSignIn
                return
            }
            phase = .failed(descriptiveMessage(for: error))
        }
    }
}

/// The "Сообщество" tab: posts of the community feed. The API serves it only
/// to a signed-in account, so a guest gets the same sign-in card the official
/// app shows instead of an empty list.
struct CommunityView: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var model: CommunityViewModel?
    @State private var authMode: AuthMode?
    @State private var opened: CommunityArticle?

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                if let model {
                    content(model)
                } else {
                    ProgressView()
                        .frame(maxWidth: .infinity, minHeight: 320)
                }
            }
            .padding(.bottom, 28)
        }
        .refreshable { await model?.load(refresh: true) }
        .navigationTitle("Сообщество")
        .toolbarTitleDisplayMode(.inlineLarge)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink(value: AppRoute.profile(nil)) {
                    ProfileAvatar(url: environment.session.profile.flatMap { URL(string: $0.avatar) })
                }
                .accessibilityLabel("Профиль")
            }
        }
        .task {
            if model == nil { model = CommunityViewModel(api: environment.api) }
            await model?.load()
        }
        .onChange(of: environment.session.isSignedIn) { _, _ in
            Task { await model?.load(refresh: true) }
        }
        .sheet(item: $authMode) { mode in
            AuthView(initialMode: mode)
                .environment(environment)
                .environment(environment.session)
        }
        .sheet(item: $opened) { article in
            ArticleSheet(article: article)
        }
    }

    @ViewBuilder
    private func content(_ model: CommunityViewModel) -> some View {
        switch model.phase {
        case .needsSignIn:
            signInCard
        case .failed(let message) where model.articles.isEmpty:
            ErrorRetryView(message: message) {
                Task { await model.load(refresh: true) }
            }
            .frame(maxWidth: .infinity, minHeight: 320)
        default:
            if model.articles.isEmpty, model.phase == .loading {
                ProgressView("Загрузка сообщества")
                    .frame(maxWidth: .infinity, minHeight: 320)
            } else if model.articles.isEmpty {
                ContentUnavailableView(
                    "Пока тихо",
                    systemImage: "person.3",
                    description: Text("В сообществе ещё нет записей")
                )
                .frame(maxWidth: .infinity, minHeight: 300)
            } else {
                ForEach(model.articles) { article in
                    Button {
                        opened = article
                    } label: {
                        CommunityCard(article: article)
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 16)
                }
            }
        }
    }

    private var signInCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Image(systemName: "person.3.fill")
                    .font(.title2)
                    .foregroundStyle(.indigo)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Сообщество Anixart")
                        .font(.headline)
                    Text("Записи каналов и блогов видны после входа: лента сообщества открывается только аккаунту.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            HStack(spacing: 10) {
                Button {
                    authMode = .password
                } label: {
                    Text("Войти").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                Button {
                    authMode = .qr
                } label: {
                    Text("QR-код").frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }
            .controlSize(.large)
        }
        .padding(18)
        .background(
            Color(uiColor: .secondarySystemGroupedBackground),
            in: RoundedRectangle(cornerRadius: 20, style: .continuous)
        )
        .padding(.horizontal, 16)
        .padding(.top, 8)
    }
}

private struct CommunityCard: View {
    let article: CommunityArticle

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                ProfileAvatar(url: article.author?.avatarURL, size: 32)
                VStack(alignment: .leading, spacing: 1) {
                    Text(article.author?.login ?? "Сообщество")
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                    Text(Self.relative(article.creationDate))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                if article.isPinned {
                    Image(systemName: "pin.fill")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            if !article.text.isEmpty {
                Text(article.text)
                    .font(.subheadline)
                    .lineLimit(8)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack(spacing: 16) {
                Label("\(article.voteCount)", systemImage: "arrow.up")
                Label("\(article.commentCount)", systemImage: "bubble.right")
                Label("\(article.repostCount)", systemImage: "arrow.2.squarepath")
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .labelStyle(.titleAndIcon)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(
            Color(uiColor: .secondarySystemGroupedBackground),
            in: RoundedRectangle(cornerRadius: 18, style: .continuous)
        )
    }

    private static func relative(_ timestamp: Int) -> String {
        guard timestamp > 0 else { return "" }
        let date = Date(timeIntervalSince1970: TimeInterval(timestamp))
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = Locale(identifier: "ru_RU")
        formatter.unitsStyle = .short
        return formatter.localizedString(for: date, relativeTo: Date())
    }
}

private struct ArticleSheet: View {
    let article: CommunityArticle
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 10) {
                        ProfileAvatar(url: article.author?.avatarURL, size: 40)
                        Text(article.author?.login ?? "Сообщество")
                            .font(.headline)
                    }
                    Text(article.text.isEmpty ? "У этой записи нет текста" : article.text)
                        .font(.body)
                        .textSelection(.enabled)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(20)
            }
            .navigationTitle("Запись")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Закрыть") { dismiss() }
                }
            }
        }
    }
}
