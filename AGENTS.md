# AGENTS — правила и среда разработки Anixra (iOS 26+)

> Рабочее пространство настроено под Antigravity: всегда загружается этот `AGENTS.md`, а подробные тематические гайды и грабли лежат в `.agents/skills/*` (подгружаются по задаче) и в `docs/ENGINEERING_NOTES.md`.

## 1. Продукт и приоритеты

- **Цель:** функциональный паритет с Android **Anixart 11 BETA 3**, но с нативным iOS 26 дизайном и UX (не Android-порт пиксель в пиксель).
- **Пользовательские решения приоритетны:** сохранить размытый градиент под контентом релиза и профиля, фиолетовый/пользовательский акцент (`Color.accentColor`), новую неоновую иконку (`AppIcon-1024.png`), собственный плеер (`AVPlayerLayer` + свои контролы), системный PiP и нативный **iOS 26 Liquid Glass**.
- **Референс плотности и компоновки:** AniLiberty (читабельно, без лишнего шума, без обрезания контента).
- **Репозиторий и ссылки:** https://github.com/Anixra/anixra-ios · [Adopting Liquid Glass](https://developer.apple.com/documentation/technologyoverviews/adopting-liquid-glass) · [WWDC25 Session 323](https://developer.apple.com/videos/play/wwdc2025/323/).

## 2. Стек и архитектура (не менять без согласования)

- **Язык и SDK:** Swift 6 strict concurrency (`SWIFT_STRICT_CONCURRENCY: complete`), SwiftUI, `@Observable` MVVM, iOS 26.0+ deployment target, bundle ID `app.anixra.ios`.
- **Сборка и зависимости:** `XcodeGen` (`project.yml`), существующий `actor AnixartAPIClient` (`URLSession`), `Nuke` / `NukeUI` (`LazyImage` / `PosterImage`), `Swift Testing` (`AnixraTests`).
- **Не дублировать** уже существующие модели, роутер (`AppRouter` / `AppRoute`), хранилища (`LocalLibraryStore`, `PlaybackPreferences`, `HomePreferences`, `ChannelLastSeenStore`) и плеер (`AnixraPlayerView` / `PlaybackCoordinator`).
- **Стейт и асинхронность:** сохранять уже показанный контент при refresh, отменять устаревшие задачи, привязывать ответы к ключу запроса и поколению (`generation`), разделять `initial / refresh / append / error / empty`. Никогда не терять историю или закладки при миграции.

## 3. Обязательные правила iOS 26 Liquid Glass и SwiftUI (критические грабли!)

Подробности с примерами — в `.agents/skills/anixra-ios26-ui/SKILL.md` и `docs/ENGINEERING_NOTES.md`. Краткий свод запретов:

1. **Только нативные системные компоненты:** `TabView`, `Tab(role: .search)`, `NavigationStack`, `Toolbar`, `Toggle`, `Picker`, `Menu`, `Form`, `GlassEffectContainer`, `.glassEffect(...)`. Не имитировать стекло вручную, не вкладывать круг с фоном в `ToolbarItem`, не использовать приватные API, глобальные `UITabBarAppearance`, отключение Liquid Glass или отрицательные padding для скрытия багов.
2. **НЕ оборачивать корневой `ScrollView` в `TabView(.page)` внутри `NavigationStack`:** это ломает scroll-edge навигацию, даёт чёрную подложку под верхними пилюлями и чёрную полосу под нижним Liquid Glass доком. Корневой `ScrollView` всегда прямой потомок экрана!
3. **НЕ ставить `.searchable(...)` на пушащиеся экраны внутри `NavigationStack` обычных вкладок, когда в `TabView` есть `Tab(role: .search)`:** в iOS 26 это вызывает **deadlock главного потока (полное зависание приложения)** при переходе. На дочерних экранах (Друзья, Коллекции и т.д.) использовать встроенную капсулу поиска внутри `ScrollView` + `.toolbarVisibility(.hidden, for: .tabBar)`.
4. **НЕ вешать `.confirmationDialog` на корневой `ScrollView`:** в iOS 26 это рендерится как гигантский поповер со стрелкой из центра экрана. Для действий на конкретном элементе (аватар, карточка) использовать нативный `Menu` прямо на элементе; для подтверждения деструктивных действий (очистка истории, удаление) — системный `.alert`.
5. **НЕ ставить `.padding(.horizontal, ...)` снаружи `.containerRelativeFrame(.horizontal)`** внутри вертикального `ScrollView` — это раздувает ширину контента больше экрана и ломает верстку/свайпы.
6. **НЕ ставить ничем не ограниченный `.scaledToFill()` на `LazyImage` в `ZStack`** — сначала фиксирующий контейнер `Color.clear.aspectRatio(...).overlay { PosterImage(...) }.clipped()`, иначе исходные пиксели картинки раздувают геометрию.
7. **НЕ подкладывать непрозрачный `LinearGradient(..., systemBackground)`** под плавающие Liquid Glass бары (`safeAreaInset`), иначе контент перестаёт красиво уходить под стекло.

## 4. Swift 6 Strict Concurrency и производительность компилятора

1. **`PHPhotoLibrary.shared().performChanges` нельзя вызывать из `@MainActor`-типа:** в Swift 6 это крашит рантайм (`_dispatch_assert_queue_fail`). Хелперы сохранения медиа (`ImageDownloadHelper`) должны быть строго `nonisolated`.
2. **Дробить длинные `body` и цепочки модификаторов (10+ `.sheet`/`.alert`/`.confirmationDialog`):** на Xcode 26 Swift type-checker падает с `unable to type-check this expression in reasonable time`. Выносить логически связанные блоки в `private var` / `private func`.
3. **Указывать `NSPhotoLibraryAddUsageDescription` и `NSPhotoLibraryUsageDescription`** в `project.yml` для любых операций сохранения в Фото.

## 5. API Anixart 11 BETA 3, APK-сверка и безопасность

Подробности — в `DOCS_API.md` и `.agents/skills/anixra-api-apk/SKILL.md`:

- **Ничего не выдумывать:** не придумывать endpoint, ключ JSON, код ответа, ID категории/страницы, наличие потока или доступность функции. Сначала верификация по `_refs/apk_src` или live-запросу, затем модель, тест, UI.
- **Ошибки и права:** при 401 показать вход, при 403 ограничения, при ошибке сети — retry; пустой экран только при подтверждённом пустом ответе. Учитывать приватность профилей, ограничения источников и права ролей. Не обходить подписи, блокировки и DRM. Не тестировать реальные мутации на чужом аккаунте.
- **Секреты:** только Keychain / локальные секреты CI; не класть в промпты, фикстуры, Git, логи и HAR. Очищать `token` и подписанные URL из диагностик. Личные скриншоты не публиковать.
- **Плеер:** осознанное исключение из системного UI (`AVPlayerLayer` + свои контролы). Не ломать PiP/AudioSession, не пересоздавать `AVPlayer` при смене качества/ориентации; уважать политику автовыбора (`PlaybackSelectionPolicy`: больше серий → озвучки выше субтитров, субтитры визуально отделены).

## 6. Процесс работы, Git и CI

1. **Перед началом работы:** проверить `git status --short`, `git rev-parse HEAD`, изучить `HANDOFF.md`, `PROGRESS.md`, `DOCS_API.md`, `project.yml` и релевантные исходники/тесты. Не удалять чужие изменения. Не делать force-push.
2. **Один модуль / одна логическая задача за раз:** реализация → юнит-тесты → статическая проверка → небольшой чистый коммит → обновление `PROGRESS.md` / `HANDOFF.md` / `DOCS_API.md`. Не добавлять фиктивные кнопки и не выдавать компиляцию за live-проверку.
3. **Автоконтроль CI после каждого пуша (обязательно):** на Windows нет локального Xcode, поэтому агент сам запускает фоновый сторож `gh run watch <id> --exit-status` по `HEAD` SHA и ведёт прогон до 100% зелёного (`Test` + `.ipa` + `release`). При падении сам забирает логи через `gh run view <id> --log-failed`, чинит и перезапускает CI — владельца не просят смотреть CI.

## 7. Карта знаний проекта

- `HANDOFF.md` — текущее состояние ветки, завершённые этапы, активный SHA и что проверять дальше.
- `PROGRESS.md` — хронология всех этапов и модулей.
- `DOCS_API.md` — все верифицированные контракты API (§1–§23).
- `docs/ENGINEERING_NOTES.md` — полная база найденных граблей, причин и архитектурных решений с коммитами.
- `.agents/skills/anixra-ios26-ui/SKILL.md` — гайд по iOS 26 Liquid Glass, навигации, лайтбоксу, каруселям и Taptic Engine.
- `.agents/skills/anixra-api-apk/SKILL.md` — гайд по особенностям API/APK, Jackson `@id`, плеерам/экстракторам, Ленте и Профилю 3.0.
- `.agents/skills/anixra-ci-release/SKILL.md` — гайд по Windows PowerShell 5.1 + GitHub Actions CI + XcodeGen.
