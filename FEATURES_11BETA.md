# Anixart 11 BETA 3 — карта функциональности и экранов

Источники: `AndroidManifest.xml`, fragments/layouts/models официального APK, `values/strings.xml`, живые ответы API. Версия подтверждена: **11 BETA 3 (26111702)**.

## 1. Официальная навигация

APK использует `StartActivity` → `MainActivity`, плавающий `FloatingTabBar`, вложенные `CommonTabsFragment`/`HomeTabFragment`. Основные разделы в коде: главная/каталог, Discover, поиск, закладки/профиль, настройки; отдельные Activity: Auth, Release/WebPlayer, SwiftPlayer, Embed, KodikAd, Update.

Основные возможности по packages/resources:

- Главная: обновления/фильтруемые списки, continue watching, top, watching, discover, расписание, recommendations, коллекции.
- Поиск: релизы, профили, коллекции, избранное, история, лента, статьи, каналы.
- Релиз: hero, watch, список пользователя, избранное, комментарии, подписка, коллекции, оценки, связанные и рекомендованные, видеоматериалы.
- Просмотр: озвучка → источник → серия, встроенный SwiftPlayer, WebPlayer/Embed, внешний плеер, загрузки, watch history.
- Профиль: списки, история, друзья, избранное, коллекции, видео, достижения/badges, оценки, настройки приватности и уведомлений.
- Настройки: основные, воспроизведение, загрузки, уведомления, тема/иконки, аккаунт/безопасность, данные.

## 2. Переработанная страница релиза 11 BETA 3

Подтверждено `fragment_release.xml`, `item_release_hero.xml`, `item_release_about.xml`, `item_release_details.xml`, `item_release_franchise*.xml`, carousel models.

Порядок и композиция:

1. Полноэкранный vertical scroll с back/more поверх контента и pull-to-refresh.
2. **Hero:** фоновый постер 340dp с fade; по центру крупный постер 200×300dp, radius 30dp, опциональная poster animation.
3. Центрированные русский title и раскрываемый original/alternative title.
4. Факты в строку: рейтинг со звездой, число серий, сезон.
5. Основная кнопка **Смотреть** / дата анонса / недоступно / заблокировано; подпись о новой серии/продолжении.
6. Плитки: список, избранное, комментарии; при доступности подписка и коллекции.
7. Описание с тремя строками и More/Collapse; genre chips.
8. Детали: страна, сезон, эпизоды, расписание, жанры, студия, режиссёр, автор, исходник.
9. Скриншоты/анимации, связанная франшиза и related releases, recommended releases.
10. Ниже в официальном: оценки, видео, комментарии, коллекции и дополнительные действия (MVP выносит социальные блоки в Backlog).

Выбор просмотра — отдельный flow: тип/студия озвучки (`Dubber`) → источник (`Source`) → эпизоды (`Episode`) → свежая target-ссылка → SwiftPlayer. В плеере есть native controls, качество, PiP, история/позиции, загрузки; opening timing зависит от провайдера.

## 3. MVP Anixra 1.0

### Home
- Первый экран сразу после запуска, без login gate.
- Полоса **Продолжить просмотр** над секциями, если в истории есть запись: постер, название, серия и процент просмотра с переходом в ReleaseDetail.
- Вкладки **Последнее / Онгоинги / Анонсы / Завершённые** на `POST /filter/0`.
- Пагинация, pull-to-refresh, сетка постеров, ошибка + retry.
- **Расписание** на `/schedule`, дни недели и карточки релизов.

### Search
- Живой поиск с debounce через `/search/releases/{page}`.
- Фильтры: статус, категория, жанры (multi-select, режим any/exclude), годы от/до, озвучки `/type/all`, сортировка.
- Единая сетка результатов и переход на ReleaseDetail.

### ReleaseDetail
- Повторяет информационную иерархию redesign: фоновый постер + градиент + крупная карточка, название, раскрывающийся original/alternative title, рейтинг, факты, жанры, описание (3 строки + More), скриншоты, детали, related/recommended.
- **Продолжить просмотр**: если по релизу есть запись в истории, под кнопкой Смотреть показывается карточка с последней серией, процентом просмотра и переходом к выбору серии.
- **Счётчики**: голоса, избранное, смотрят — как `item_release_about.xml`, показываются только при ненулевом значении.
- Watch native sheet: **Студия озвучки → Источник → Серия**, loading/empty/error на каждом шаге.
- Kodik и AniLiberty в нативном AVPlayer; остальные источники честно открываются как web fallback.
- Добавление/удаление локального списка; при активном аккаунте — server mutation.

### Player
- AVPlayerViewController, HLS headers, выбор качества, PiP, AirPlay.
- Resume position по release/source/episode; skip opening при наличии таймкодов.
- Локальная история и optional history mutation после входа.

### Bookmarks
- Вкладки Смотрю / В планах / Просмотрено / Отложено / Брошено и История.
- Guest: JSON persistence на устройстве, полноценные add/remove/history без аккаунта.
- Signed in: чтение списков/истории API и синхронизация пользовательских действий.
- Опциональный вход login/password или QR; никакой блокировки guest controls.

### Settings
- Авто/ручной выбор HTTPS API mirror, `/config/urls` refresh.
- Account status, login/logout, QR login.
- Nuke memory+disk cache clear, размер кэша/подтверждение.
- Информация о версии Anixra и API branch.

### UX / Liquid Glass
- Тёмная тема по умолчанию; системные материалы и SF Symbols.
- Нижняя навигация — системный `TabView(selection:)` с `.tabItem`: плавающий Liquid Glass-бар iOS 26, стеклянная капсула активной вкладки, системные анимации и нижняя safe area. Без `UITabBarAppearance`, `toolbarBackground` и самодельных контейнеров; контент честно прокручивается под стеклом.
- Крупные заголовки Home/Search/Bookmarks/Settings — `.toolbarTitleDisplayMode(.inlineLarge)` (iOS 26): заголовок в тулбаре без tall large-title полосы, единая верхняя сетка отступов.
- Карточки аниме: `Color.clear.aspectRatio(2:3)` задаёт геометрию, постер `scaledToFill` + `clipped`, название в две строки; intrinsic-размер изображения не меняет сетку. Адаптивные колонки 150…220 pt.
- ReleaseDetail: один непрерывный размытый фон, уходящий в `systemBackground` и под navigation bar; системная кнопка «Назад» с Liquid Glass и свайп-жестом, без кастомных кругов.
- Дополнительные панели используют `.ultraThinMaterial` только там, где внутри нет других кнопок.
- CI-скриншоты: четыре вкладки, Home в тёмной/светлой теме, ReleaseDetail в тёмной/светлой теме и повтор Home/ReleaseDetail на втором размере экрана (`ANIXRA_INITIAL_TAB`, `ANIXRA_INITIAL_RELEASE`).

## 4. Backlog v1.1+

- Комментарии, replies/votes/spoilers и редактор комментариев.
- Друзья, заявки, профили других пользователей, social links, приватность.
- Коллекции: просмотр/создание/редактирование/favorite, каналы, статьи и лента.
- Уведомления, subscriptions, badges/achievements, рейтинг пользователя и sponsor features.
- Discover recommendations/watching hub и персональные подборки.
- Загрузки серий, фоновые HLS downloads и офлайн-библиотека.
- Остальные native extractors: Sibnet, VK, RuTube, OK, Myvi, StudioMir, SovetRomantica.
- Пользовательские темы, alternate icons, Android TV-специфичные функции (не применимо к iOS).
- OAuth Google/VK/Telegram/Yandex после отдельной проверки iOS redirect contract.

## 5. Осознанные отличия iOS MVP

- Вместо Android FloatingTabBar — собственный плоский стеклянный tab bar (без вложенного glass).
- Вместо Epoxy/XML — SwiftUI components, но с сохранением порядка Release redesign.
- Вместо SwiftPlayer/WebView — AVPlayer для проверенных direct streams; unsupported iframe открывается внешним браузером.
- Android-only Sign, package installer, external Android players, Firebase и AppMetrica не переносятся.
- Социальные функции не подмешиваются в MVP: карта официального APK шире выбранного пользователем MVP.
