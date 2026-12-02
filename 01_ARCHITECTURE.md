# 01. Архитектура, API и состояния

## 1. Слои и владение
Сохранить существующий AppEnvironment, AppRouter, AnixartAPIClient (actor), LocalLibraryStore, SessionStore, PlaybackCoordinator и существующие SwiftUI модели. Выделять новые слои лишь там, где появляются независимые домены. Ни один View не делает URLSession или парсинг JSON. Предлагаемая структура (сопоставить с HEAD):
```
Core/Network/        APIClient, endpoint descriptors, error mapping
Core/Models/         DTO и mapping к domain
Core/Storage/        LibraryStore, Preferences, AccountScopedCache
Core/Player/         существующий AVPlayer engine, resolver, PiP
Core/AppRouter.swift per-tab routes, deep links, presentation
Features/Home/       каталог, MyFeed, ContinueWatching
Features/Search/     search, Filters, shared results
Features/Discover/   hub, schedule, collections
Features/ReleaseDetail/ hero, sections, rating, details
Features/Comments/   threads, composer, actions
Features/Community/  feed, ArticleRenderer, editor, channels
Features/Profile/    header, statistics, tabs, friends, editing
Features/Bookmarks/  library, history, favorites
Features/Settings/   user-facing settings, diagnostics
Features/Notifications/ inbox, settings
Features/Downloads/  authorized offline media
Components/          cards, empty/error, layouts, formatting
```
`@MainActor @Observable` модели UI, `actor` сетевой/дисковый слой, `Sendable` DTO. Владелец модели долгоживущий environment или стабильный @State контейнер; экран не создаёт модель при каждом body. Dependency injection API protocol для тестов; без глобального singleton, кроме системных API. Состояния данных разделить по accountID/guest, query, filter, sort и domain scope. Не хранить UIKit/AVFoundation объекты в Codable моделях.

## 2. Единый паттерн paged list
Разделять initial, refresh, append. Снимок хранит items, page/cursor, hasMore, anchor, последнюю ошибку и generation. Refresh не уничтожает items. Нельзя считать любой HTTP 200 успехом: проверять доменный code. Ниже шаблон; адаптировать к существующим FeedSnapshot/таймаутам.
```swift
struct PageResult<Item: Sendable>: Sendable {
    var items: [Item]
    var nextPage: Int?  // вычисляется адаптером конкретного API
}
@MainActor @Observable
final class PagedState<Item: Identifiable & Sendable> where Item.ID: Hashable {
    private(set) var items: [Item] = []
    private(set) var isInitialLoading = false
    private(set) var isRefreshing = false
    private(set) var isAppending = false
    private(set) var error: String?
    private(set) var appendError: String?
    private(set) var nextPage: Int? = 0
    private var generation = UUID()
    private var task: Task<Void, Never>?
    func reload(fetch: @escaping @Sendable (Int) async throws -> PageResult<Item>) {
        task?.cancel()
        let token = UUID(); generation = token
        isAppending = false; appendError = nil; error = nil
        isInitialLoading = items.isEmpty; isRefreshing = !items.isEmpty
        task = Task { [weak self] in
            guard let self else { return }
            defer {
                if generation == token { isInitialLoading = false; isRefreshing = false }
            }
            do {
                let result = try await fetch(0)
                guard !Task.isCancelled, generation == token else { return }
                var seen = Set<Item.ID>()
                items = result.items.filter { seen.insert($0.id).inserted }
                nextPage = result.nextPage
            } catch is CancellationError {} catch {
                if generation == token, !Task.isCancelled { self.error = error.localizedDescription }
            }
        }
    }
}
```
Append: guard `!isInitialLoading && !isRefreshing && !isAppending && nextPage != nil`; запомнить page и generation, по успеху обновить имеющиеся ID и добавить новые в серверном порядке, продвинуть cursor только после успеха; при отсутствии новых ID/непродвигающемся cursor остановить цикл и логировать аномалию; повтор — тот же page. Сбросить append flag только для соответствующего generation. Ошибка refresh не скрывает старый контент. Для нового query отдельный snapshot, старые результаты можно оставить визуально как предыдущие (не давать им считаться новыми), либо показать skeleton только если нет кэша. На смене account сбросить приватный scope и отменить запросы.

Пагинация не универсальна: `/filter` начинает с 0 и документирован размер 25; `discover/watching` в документации доступна только страница 1, нельзя использовать общий `page=0` и обещать произвольное число страниц. Учитывать ненадёжные total counts; короткая страница завершает только если это подтверждено контрактом. Ограничить повторы пустых/дублирующихся страниц. Для авторизованной выдачи не переиспользовать guest кэш.

## 3. Контракт API (репозиторий, а не новая live проверка)
| Область | Документированный путь и особенности |
|---|---|
| Конфигурация | GET /config/urls, /config/toggles с version_code=26111702, is_beta=true |
| Каталог | POST /filter/{page}?extended_mode=true, content и поля пагинации |
| Поиск релизов | POST /search/releases/{page}, API-Version:v2, query/search_by, releases |
| Озвучки | GET /type/all, types |
| Расписание | GET /schedule |
| Релиз | GET /release/{id}?extended_mode=true&details=true |
| Связанные | GET /related/{relatedId}/{page}, API-Version:v2 |
| Воспроизведение | GET /episode/{releaseId}, /episode/{releaseId}/{typeId}, /episode/{releaseId}/{typeId}/{sourceId}?sort=0, /episode/target/{releaseId}/{sourceId}/{position} |
| История | GET /history/{page}, /history/add/{releaseId}/{sourceId}/{position}, /history/delete/{releaseId} |
| Отметки серий | POST /episode/watch/{releaseId}/{sourceId}/{position}, /episode/unwatch/... (уточнить варианты) |
| Списки | GET /profile/list/all/{status}/{page}, /profile/list/add/{status}/{releaseId}, /profile/list/delete/{status}/{releaseId} |
| Профиль | GET /profile/{id}, /profile/info, /profile/social/{id} (последние требуют token по документации) |
| Обзор | GET /discover/hub; POST /discover/watching/1 (особенность mirror) |
| Лента | GET /feed/latest, документированы также feed/latest/all/{page}, feed/all/{page}; авторизованная схема требует проверки |
| Вход | POST /auth/signIn; POST /auth/qr/create, /auth/qr/status |
Auth: существующий query token, не Bearer; хранить Keychain. Сохранять имеющийся transport и allowlist официальных HTTPS зеркал. Не добавлять неподтверждённую Android-подпись. API-Version только где подтверждён. Не повторять мутации автоматически при неоднозначном timeout; сначала reconcile. Повторы чтения ограничены, с учётом Retry-After и jitter. Ошибки 401/403 не переключают зеркало. Редактировать URL для логов без query/секретов. Не передавать token сторонним host/redirect.

## 4. Исследование отсутствующих API (обязательный контракт перед UI)
Collection detail + contents + favorite/create/edit/delete/add/remove, release comment list/thread/vote/write/edit/delete/report, grade, rating distribution, badges, related video, favorites, notifications, profile editing/friends/privacy, channels/articles/subscriptions, advanced search targets, custom tabs, download permissions — всё это отдельные задачи проверки. Не использовать догадку `/collection/{id}` как фактический endpoint. Изучить существующие refs и официально доступные материалы/документацию; на собственном тестовом аккаунте с разрешением выполнить read-only проверку. Для мутаций использовать тестовый объект и явное согласие, затем удалить тестовый объект при необходимости. При отсутствии разрешённого контракта — статус BLOCKED_API, без обхода защит.

Шаблон записи `DOCS_API.md`:
```
Capability | endpoint/method | auth | headers | body/query | pagination
Success response sanitized fixture | empty | permission error | validation
Observed date | evidence/commit | idempotency | mutation rollback | limits
```
Fixture сохранять без токенов, секретных query, личных данных; с неизвестным блоком, null, отсутствующим полем, доменной ошибкой. Tolerant decoder не должен скрывать отсутствие обязательного ID или превращать ошибку в пустой список. Тестировать неизвестные enum cases. Ввести typed ApiError (transport, http, domain, decoding, unauthorized, forbidden, unavailable, cancelled). UI локализует сообщения.

## 5. Хранилище и синхронизация
Отдельные домены: preferences (UserDefaults), секреты (Keychain), крупная библиотека/история (существующее хранилище за протоколом; при доказанной необходимости SwiftData с миграцией), кэш изображений Nuke, временный network cache. Не переходить на SwiftData только ради моды. Миграция сначала backup, декодирование старого формата, нормализация, atomic write, сверка counts/keys, только потом версия схемы. Не уничтожать старый формат до подтверждения. Account-scoped guest/remote state; на logout очистить приватные cache и задачи, guest данные не раскрывать другому аккаунту. Merge policy подробно в 04.

## Документация
https://github.com/Anixra/anixra-ios/blob/main/DOCS_API.md
https://developer.apple.com/documentation/foundation/urlsession
https://developer.apple.com/documentation/swiftui/model-data
https://developer.apple.com/documentation/swiftdata
https://developer.apple.com/documentation/security/keychain-services
https://developer.apple.com/documentation/os/logger
