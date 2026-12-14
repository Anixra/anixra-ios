import SwiftUI

/// Official streaming platforms & external/third-party source finder for a release,
/// modelled on Android's `ReleaseStreamingPlatformFragment` + `ReleaseStreamingPlatformUiController`.
/// Shows verified platforms from `GET release/streaming/platform/{id}` (merged with
/// `GET video/release/{id}`), offers searching third-party dubbers/sources when allowed,
/// and provides quick external service checks (Кинопоиск, VK Видео, Rutube, Shikimori).
struct ReleaseStreamingPlatformsSheet: View {
    struct ExternalService: Identifiable, Sendable {
        let id: String
        let name: String
        let subtitle: String
        let systemImage: String
        let tint: Color
        let url: URL
    }

    let release: AnimeRelease
    let initialPlatforms: [ReleaseStreamingPlatform]
    let onOpenThirdPartyEpisodes: () -> Void

    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    @State private var platforms: [ReleaseStreamingPlatform] = []
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var showsThirdPartyConfirm = false
    @AppStorage("streaming.thirdPartyConfirmed.v1") private var thirdPartyConfirmed = false

    var body: some View {
        NavigationStack {
            List {
                if let note = release.restrictionNote, !note.isEmpty {
                    Section {
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: "info.circle.fill")
                                .foregroundStyle(.orange)
                                .padding(.top, 2)
                            Text(note)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                Section {
                    if isLoading && platforms.isEmpty {
                        HStack(spacing: 10) {
                            ProgressView()
                            Text("Ищем официальные площадки…")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    } else if platforms.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            Label("Официальные сервисы не найдены", systemImage: "tv.slash")
                                .font(.subheadline.weight(.semibold))
                            Text("К сожалению, не удалось найти официальные проверенные стриминговые сервисы для этого тайтла.")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                            if let errorMessage {
                                Text(errorMessage)
                                    .font(.caption)
                                    .foregroundStyle(.red)
                            }
                        }
                        .padding(.vertical, 4)
                    } else {
                        ForEach(platforms) { platform in
                            Button {
                                if let url = platform.targetURL {
                                    openURL(url)
                                }
                            } label: {
                                HStack(spacing: 12) {
                                    if let iconURL = platform.iconURL {
                                        PosterImage(url: iconURL)
                                            .frame(width: 36, height: 36)
                                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                    } else {
                                        Image(systemName: "play.tv.fill")
                                            .font(.title3)
                                            .foregroundStyle(Color.accentColor)
                                            .frame(width: 36, height: 36)
                                            .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                    }
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(platform.name)
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(.primary)
                                        Text("Официальный источник")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Image(systemName: "arrow.up.right")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.tertiary)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                } header: {
                    Text("Официальные платформы")
                }

                Section {
                    if release.isThirdPartyPlatformsDisabled {
                        VStack(alignment: .leading, spacing: 6) {
                            Label("Сторонние источники ограничены", systemImage: "hand.raised.fill")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.orange)
                            Text("Некоторые результаты могут быть недоступны в вашем регионе в соответствии с требованиями правообладателей.")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 4)
                    } else {
                        Button {
                            if thirdPartyConfirmed {
                                environment.playback.preferences.markThirdPartyUnlocked(for: release.id)
                                dismiss()
                                onOpenThirdPartyEpisodes()
                            } else {
                                showsThirdPartyConfirm = true
                            }
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "magnifyingglass.circle.fill")
                                    .font(.title2)
                                    .foregroundStyle(Color.accentColor)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Искать другие варианты")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(.primary)
                                    Text("Из непроверенных источников (озвучки и плееры)")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.tertiary)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                } header: {
                    Text("Другие источники")
                }

                Section {
                    ForEach(Self.externalSearchServices(for: release)) { service in
                        Button {
                            openURL(service.url)
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: service.systemImage)
                                    .font(.headline)
                                    .foregroundStyle(service.tint)
                                    .frame(width: 32, height: 32)
                                    .background(service.tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(service.name)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(.primary)
                                    Text(service.subtitle)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName: "arrow.up.right")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.tertiary)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                } header: {
                    Text("Проверить на внешних сервисах")
                } footer: {
                    Text("Ссылки откроются во внешнем браузере после подтверждения.")
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Где посмотреть")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Закрыть") { dismiss() }
                }
            }
            .alert("Подтверждение", isPresented: $showsThirdPartyConfirm) {
                Button("Да, искать") {
                    thirdPartyConfirmed = true
                    environment.playback.preferences.markThirdPartyUnlocked(for: release.id)
                    dismiss()
                    onOpenThirdPartyEpisodes()
                }
                Button("Отмена", role: .cancel) {}
            } message: {
                Text("Искать непроверенные источники с видео в свободном доступе в сети Интернет для ознакомления? Администрация приложения никак не связана с размещением и распространением контента.")
            }
            .task {
                await loadPlatforms()
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func loadPlatforms() async {
        platforms = initialPlatforms
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            let page = try await environment.api.releaseStreamingPlatforms(releaseId: release.id)
            var merged = page.content
            for item in initialPlatforms where !merged.contains(where: { $0.url == item.url || ($0.id > 0 && $0.id == item.id) }) {
                merged.append(item)
            }
            platforms = merged
        } catch {
            if !(error is CancellationError) && platforms.isEmpty {
                errorMessage = descriptiveMessage(for: error)
            }
        }
    }

    nonisolated static func externalSearchServices(for release: AnimeRelease) -> [ExternalService] {
        let query = release.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let encoded = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed), !encoded.isEmpty else {
            return []
        }
        var list: [ExternalService] = []
        if let kp = URL(string: "https://www.kinopoisk.ru/index.php?kp_query=\(encoded)") {
            list.append(ExternalService(
                id: "kinopoisk",
                name: "Кинопоиск",
                subtitle: "Найти «\(query)» на Кинопоиске",
                systemImage: "film.fill",
                tint: .orange,
                url: kp
            ))
        }
        if let vk = URL(string: "https://vkvideo.ru/?q=\(encoded)") {
            list.append(ExternalService(
                id: "vkvideo",
                name: "VK Видео",
                subtitle: "Поиск серий и озвучек в VK Видео",
                systemImage: "play.rectangle.fill",
                tint: .blue,
                url: vk
            ))
        }
        if let rutube = URL(string: "https://rutube.ru/search/?query=\(encoded)") {
            list.append(ExternalService(
                id: "rutube",
                name: "Rutube",
                subtitle: "Поиск видео на Rutube",
                systemImage: "play.square.fill",
                tint: .indigo,
                url: rutube
            ))
        }
        if let shiki = URL(string: "https://shikimori.one/animes?search=\(encoded)") {
            list.append(ExternalService(
                id: "shikimori",
                name: "Shikimori",
                subtitle: "Карточка, отзывы и связи франшизы",
                systemImage: "sparkles.tv",
                tint: .purple,
                url: shiki
            ))
        }
        return list
    }
}
