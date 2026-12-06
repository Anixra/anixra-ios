# HANDOFF — Anixra 2.2 (Этап 7 завершён, готов к живой полировке и Этапу 8)

- **Дата / ветка / HEAD SHA:** 06.12.2026 / `main` / `411c9d7` (CI `47652547852` — 100% зелёный: `resolve`, `build`, `Test`, `Anixra-unsigned.ipa`, `release`).
- **Агентная среда:** обновлены `AGENTS.md`, `docs/ENGINEERING_NOTES.md` и добавлены тематические workspace-скиллы в `.agents/skills/` (`anixra-ios26-ui`, `anixra-api-apk`, `anixra-ci-release`).

## Что полностью реализовано на Этапе 7 (Модули 1–5 + полировка с устройства)

1. **Модуль 1 — Навигация, док, ссылки Anixart и Поиск 3.0 (`Stage7Module1NavigationSearchTests.swift`):**
   - Живой поиск по ленте и `#хэштегам` через `POST search/feed/{page}`, режим **«Везде»** (`SearchScope.all`), постоянная панель чипов областей поиска, контекстный поиск в каналах/друзьях/коллекциях.
   - `AnixartLinkRouter` для внутренних ссылок `anixart.tv` / `anixsekai.com` / `anixart://` + подтверждение сторонних ссылок.
   - Плавное сворачивание дока (`.tabBarMinimizeBehavior(.onScrollDown)`) + настройка стартовой и «Моей» вкладки на Главной.
2. **Модуль 2 — Обзор, карусель «Интересное», Расписание, Хаб коллекций и «Моё» (`Stage7Module2DiscoverBookmarksTests.swift`):**
   - Центрированная карусель `Интересное` (`InterestingCarouselView` с симметричными `24pt` полями, `scrollPosition(anchor: .center)`, `.viewAligned(limitBehavior: .always)`, зацикленным MP4-видео `image_animation`, 8с таймером).
   - Вкладка «Моё» с плавающим Liquid Glass баром `[Списки | История | Коллекции]`, drag-reorder списков с закреплённым «Избранным», богатыми карточками истории (тап по карточке сразу запускает плеер, удаление локальной и серверной истории, системный `.alert` очистки локальной истории).
   - Подстраницы `ScheduleScreenView`, `CollectionsHubView`, избранное и комментарии в `CollectionDetailView`.
3. **Модуль 3 — Карточка релиза, комментарии, озвучки/экстракторы и док случайного релиза (`Stage7Module3ReleaseCommentsExternalTests.swift`):**
   - Редизайн `ReleaseDetailView` с сохранением ambient-градиента, возрастным рейтингом, 4 плитками действий, франшизой, звёздной оценкой, интерактивным превью комментариев, «Где посмотреть» (`ReleaseStreamingPlatformsSheet`).
   - Исправлено декодирование Jackson `@JsonIdentityInfo` (`"type": 2`), добавлены нативные экстракторы `AllVideoExtractor` (CVH) и `VKVideoExtractor`, 5-состояний `WatchAccess`, новая неоновая иконка `AppIcon-1024.png`.
   - Умный автовыбор плеера и озвучки (`PlaybackSelectionPolicy`: больше серий → выше приоритет; субтитры ниже озвучек и визуально отделены).
   - Кнопка «Ещё случайный» встроена нативным Liquid Glass блоком в док через iOS 26.1+ `.tabViewBottomAccessory(isEnabled:)`.
4. **Модуль 4 — Сообщество, лента, редактор Editor.js, каналы и блог (`Stage7Module4CommunityFeedTests.swift`):**
   - Плавающий Liquid Glass бар `[Моя лента | Свежее | ☆+]`, свайпы между вкладками без `TabView(.page)`, фильтр периода `0..5`, коралловая точка непрочитанного (48ч), 5 вариантов фото-коллажа `ArticleMediaLayout`, вложенные репосты, популярный комментарий, полное меню `•••`.
   - Детальный пост (`ArticleDetailView`) с листаемой адаптивной каруселью `ArticleInlineCarouselView`, выделением/копированием текста, сортировкой/ответами/модерацией комментариев.
   - Полноценный редактор всех 7 блоков Editor.js (`ArticleEditorSheet`) с загрузкой медиа на `editor.anixsekai.com/content/upload` и embed-превью; управление каналами и блогом (`ChannelManagementViews.swift`).
   - Обновлённый iOS 26 Liquid Glass `MediaLightboxView` (исходные пропорции, свайп между фото, свайп вниз для закрытия через responder-chain `UIViewController.view`, `nonisolated` `ImageDownloadHelper` для PhotoKit) и семантическая тактильная отдача `AnixraHaptics` (включая перетаскивание пузырька и ретап в доке).
5. **Модуль 5 — Профиль 3.0, витрина, значки, друзья, роли и блог в профиле (`Stage7Module5Profile3Tests.swift`):**
   - Ambient-градиент обложки блога (`GET channel/blog/{id}`) / размытого аватара, нативное `Menu` прямо на аватаре, интерактивные статус/репутация/роли/значки, точная APK-математика `friend_status` (`0/1/2`), 6-вкладочная тематическая витрина с закреплением секций и выбором темы, `ProfileVotesView`, `ProfileCommentsView`, `ProfileFriendsView` (входящие/исходящие/рекомендации + безопасный встроенный поиск без `.searchable`), `ProfileBadgesView` + промокоды достижений, лента личного блога прямо в профиле.

## Среда проверки и известные ограничения

- На локальной машине (Windows) нет Xcode; сборка, Swift Testing и `.ipa` проверяются исключительно на macOS runner'е GitHub Actions (`gh run watch`).
- Живые авторизованные мутации (создание поста/блога, заявки в друзья, значки, темы) проверяются владельцем на реальном iPhone с опубликованного GitHub Release.

## Что делать дальше

- Продолжать живое тестирование свежих сборок на iPhone и дошлифовку по замечаниям владельца.
- Перед любыми изменениями UI/API/CI сверяться с `AGENTS.md`, `.agents/skills/*` и `docs/ENGINEERING_NOTES.md`, чтобы не словить повторно уже решённые iOS 26 / Swift 6 / APK грабли.
