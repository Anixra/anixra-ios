import SwiftUI

/// Lists channels and blogs whose new-article notifications are turned off
/// (`GET channel/notifications/disabled`, new in Anixart 11).
struct SilentSubscriptionsView: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var channels: [FeedChannel] = []
    @State private var isLoading = false
    @State private var isLoadingMore = false
    @State private var hasMore = false
    @State private var busyIDs: Set<Int> = []
    @State private var errorMessage: String?
    @State private var noticeMessage: String?
    @State private var authMode: AuthMode?

    var body: some View {
        Group {
            if !environment.session.isSignedIn {
                ContentUnavailableView {
                    Label("Нужен вход", systemImage: "person.crop.circle")
                } description: {
                    Text("Войдите в аккаунт, чтобы управлять уведомлениями отдельных каналов и блогов.")
                } actions: {
                    Button("Войти") { authMode = .password }
                        .buttonStyle(.borderedProminent)
                }
            } else if isLoading && channels.isEmpty {
                ProgressView("Загрузка…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let errorMessage, channels.isEmpty {
                ErrorRetryView(message: errorMessage) {
                    Task { await load(reset: true) }
                }
            } else if channels.isEmpty {
                ContentUnavailableView(
                    "Все подписки со звуком",
                    systemImage: "bell.badge",
                    description: Text("Здесь появятся каналы и блоги, у которых вы отключили уведомления о новых записях.")
                )
            } else {
                List {
                    if let errorMessage {
                        Section {
                            Text(errorMessage)
                                .font(.footnote)
                                .foregroundStyle(.red)
                        }
                    }
                    Section {
                        ForEach(channels) { channel in
                            channelRow(channel)
                                .onAppear {
                                    if channel.id == channels.last?.id, hasMore {
                                        Task { await load(reset: false) }
                                    }
                                }
                        }
                    } footer: {
                        if let noticeMessage {
                            Text(noticeMessage)
                        } else {
                            Text("Нажмите на колокольчик, чтобы снова получать уведомления о новых записях канала.")
                        }
                    }
                    if isLoadingMore {
                        HStack {
                            Spacer()
                            ProgressView()
                            Spacer()
                        }
                    }
                }
            }
        }
        .navigationTitle("Тихие подписки")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await load(reset: true) }
        .task {
            if channels.isEmpty {
                await load(reset: true)
            }
        }
        .sheet(item: $authMode) { mode in
            AuthView(initialMode: mode)
                .environment(environment)
                .environment(environment.session)
        }
    }

    private func channelRow(_ channel: FeedChannel) -> some View {
        HStack(spacing: 12) {
            NavigationLink(value: AppRoute.channel(channel.id)) {
                HStack(spacing: 12) {
                    ProfileAvatar(url: channel.avatarURL, animationURL: channel.avatarAnimationURL, size: 42)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 4) {
                            Text(channel.title)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                            if channel.isVerified {
                                Image(systemName: "checkmark.seal.fill")
                                    .font(.caption2)
                                    .foregroundStyle(Color.accentColor)
                            }
                        }
                        Text(channel.isBlog ? "Блог" : "Канал · \(channel.subscriberCount) подп.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
            }
            .buttonStyle(.plain)

            Spacer(minLength: 4)

            Button {
                Task { await enableNotifications(for: channel) }
            } label: {
                if busyIDs.contains(channel.id) {
                    ProgressView()
                        .controlSize(.small)
                } else {
                    Image(systemName: "bell.badge")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Color.accentColor)
                }
            }
            .buttonStyle(.borderless)
            .disabled(busyIDs.contains(channel.id))
            .accessibilityLabel("Включить уведомления для \(channel.title)")
        }
    }

    private func load(reset: Bool) async {
        guard environment.session.isSignedIn else { return }
        if reset {
            guard !isLoading else { return }
            isLoading = true
            errorMessage = nil
        } else {
            guard !isLoadingMore, hasMore else { return }
            isLoadingMore = true
        }
        defer {
            if reset { isLoading = false } else { isLoadingMore = false }
        }
        let last = reset ? nil : channels.last
        do {
            let page = try await environment.api.disabledNotificationChannels(
                afterTitle: last?.title,
                afterId: last?.id
            )
            if reset {
                channels = page.content
            } else {
                let existing = Set(channels.map(\.id))
                channels.append(contentsOf: page.content.filter { !existing.contains($0.id) })
            }
            hasMore = page.content.count >= 25
        } catch {
            if !(error is CancellationError) {
                errorMessage = descriptiveMessage(for: error)
            }
        }
    }

    private func enableNotifications(for channel: FeedChannel) async {
        busyIDs.insert(channel.id)
        errorMessage = nil
        defer { busyIDs.remove(channel.id) }
        do {
            let response = try await environment.api.enableChannelNotifications(channelId: channel.id)
            guard response.code == 0 else {
                errorMessage = ChannelNotificationsResponse.errorMessage(for: response.code)
                return
            }
            AnixraHaptics.success()
            withAnimation(.snappy) {
                channels.removeAll { $0.id == channel.id }
            }
            if !response.isArticleNotificationsEnabled {
                noticeMessage = "Уведомления канала включены, но общие уведомления о записях выключены в настройках."
            } else {
                noticeMessage = "Уведомления для «\(channel.title)» включены."
            }
        } catch {
            errorMessage = descriptiveMessage(for: error)
        }
    }
}
