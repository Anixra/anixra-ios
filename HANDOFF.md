# HANDOFF — Anixra (iOS 26+, Этап 9: Визуальная полировка, UIKit-карусель, анимированные аватары и уведомления)

- **Дата / ветка:** 13.12.2026 / `main` (после базового коммита `08d19c3`).
- **Агентная среда:** `AGENTS.md`, `docs/ENGINEERING_NOTES.md`, `.agents/skills/*` (`anixra-ios26-ui`, `anixra-api-apk`, `anixra-ci-release`).

## Что реализовано в текущей итерации (Этап 9)

1. **Кнопка профиля в шапке в стиле App Store (iOS 26) и анимированные аватары/обложки:**
   - Новый компонент `ToolbarProfileButton` (`36pt`, `.sharedBackgroundVisibility(.hidden)` + `ToolbarSpacer(.fixed, placement: .topBarTrailing)`) применён на всех 5 корневых вкладках (`HomeView`, `DiscoverView`, `BookmarksView`, `CommunityView`, `SearchView`).
   - `AnimatedMediaViews.swift` (`LoopingMediaVideoView` + `AnimatedImageDecoder` на `ImageIO` для GIF/WebP/APNG + `AnimatedOrStaticImage`) интегрирован в `ProfileAvatar`, обложки профиля/канала и посты с автоматической паузой при энергосбережении или `Reduce Motion`.
   - Декодирование `avatar_animation` / `cover_animation` / `channel_badge_url` поддержано в `Profile`, `ProfileDetail`, `ProfileSnippet`, `FeedChannel`, `FeedChannelCompact`.

2. **Полная пересборка карусели «Интересное» в UIKit и фикс повторного тапа в «Обзор»:**
   - `InterestingCarouselView` (`DiscoverView.swift`) переведён с SwiftUI `ZStack` + `DragGesture` на нативный UIKit `UICollectionView` (`CenteredCarouselFlowLayout`, бесконечное виртуальное кольцо `×400` с тихой рецентрацией, единая клиппированная ячейка `InterestingCarouselCell` с прямой загрузкой `ImagePipeline.shared`, прогресс-баром на 8с и `LoopingMediaVideoView` только на активном слайде).
   - Корневой контейнер `DiscoverView` переведён с `LazyVStack` на `VStack`, что устраняет дрейф оценки высоты при ретапе по вкладке «Обзор» в доке — скролл до самого верха и снятие размытия шапки происходят с первого нажатия.

3. **Плавающие Liquid Glass капсульные уведомления (`AnixraGlassToast`) и полноразмерные информационные шиты:**
   - Добавлен `AnixraToastCenter` в `AppEnvironment` и `AnixraGlassToastOverlay` в `RootTabView` (`.glassEffect(.regular.interactive(), in: .capsule)`, автоскрытие, свайп вверх, опциональная кнопка «Подробнее»).
   - Краткие ошибки/успехи и предупреждения (копирование, сохранение в Фото, нехватка репутации, подписки, уведомления) переведены на стеклянные капсулы.
   - Половинные `.medium` информационные шиты (`ReputationUpgradeSheet`, `ImproveReputationInfoSheet`, `ProfileReputationSheet`, `ProfileBadgeDetailSheet`, `ProfileHealthSheet` и др.) переведены на `.presentationDetents([.large])`; `ImproveReputationInfoSheet` оформлен карточками с иконками.

4. **Посты «Ленты», спойлеры, профиль блога и семантический Taptic Engine:**
   - В `ArticleMediaGridView` и `ArticleInlineCarouselView` убраны серые боковые поля (`.scaledToFit()` заменён на full-bleed `.scaledToFill()` с безопасным клампом пропорций), выровнены 50/50 коллажи `.threeBigLeft` и бейдж `GIF`.
   - В `AnixartHTMLFormatter` и `ArticleBlockView` добавлены инлайн-спойлеры (`<spoiler>`, `<tg-spoiler>`, `<span class="spoiler">`, `||...||`) с раскрытием по тапу и тактильным откликом, карточные цитаты, полнокарточные ссылки-эмбеды, снят конфликт жеста `.onTapGesture` с ссылками/эмбедами, добавлена быстрая кнопка «Подписаться» в ленте «Свежее» и блоге чужого профиля (`ProfileView`), унифицирована `CommunityArticleRowCard` (поиск по постам).
   - Расширен `AnixraHaptics` (навигационные пуши в `AppNavigation`, `chipToggle`, `carouselSnap`, `primaryCTA`, `favoriteToggle`, `bookmarkChange`, `sheetPresent`, `copyOrShare`, `spoilerReveal`, `warning`).

5. **Удаление и очистка уведомлений (`DOCS_API` §19 / `NotificationApi.java`):**
   - Поддержаны `GET notification/delete/all` и все 9 одиночных эндпоинтов удаления по `NotificationKind.deletePath(id:)` с контекстным меню удаления на строке, кнопкой «Очистить все» в меню тулбара и подтверждением через системный `.alert`.

## Что проверять на устройстве после зелёного CI

- Размер и посадку круглой кнопки профиля `36pt` в верхнем правом углу всех 5 вкладок.
- Плавность 120Hz и синхронность рамки/картинки в «Интересное» (включая бесконечное пролистывание вправо и влево), а также мгновенный подъём вверх с 1-го ретапа на вкладке «Обзор».
- Работу анимированных GIF/MP4 аватаров, полноразмерных постов без серых полос, раскрытие спойлеров и стеклянных тостов с «Подробнее».
- Удаление одиночных уведомлений и полную очистку в `NotificationsView`.
