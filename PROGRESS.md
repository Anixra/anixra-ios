# Anixra iOS — прогресс

Нативный SwiftUI-клиент Anixart 11 BETA 3: `app.anixra.ios`, iOS 26+, гостевой режим, плеер AVPlayer, локальные закладки и история, опциональный вход и QR, unsigned IPA из CI.

## Фаза 1 — Research

- [x] `_refs/` добавлен в `.gitignore`.
- [x] Клонированы `AnixartJS`, `AnixDart`, `AniX-org/AniX`.
- [x] APK 11 BETA 3 декомпилирован JADX; `versionCode=26111702`, пакет `com.swiftsoft.anixartd`.
- [x] Строки LSParanoid расшифрованы; подтверждены User-Agent и endpoint-ы.
- [x] Guest-эндпоинты `https://api-s.anixsekai.com`: config, filter, release, schedule, type/all, search — HTTP 200, `code=0`.
- [x] Цепочка серии проверена live: type `93` → source `113` (Kodik) → episode `1` → target → kodikres HTTP 200, HLS 360/480/720.
- [x] QR live: create → `key`/`secret`/`pin`; status `{"code":0,"status":0}`; неверный secret → `{"code":2}`.
- [x] `DOCS_API.md` и `FEATURES_11BETA.md` написаны.

## Фаза 2 — Реализация

- [x] XcodeGen-спецификация `project.yml` (deployment target 26.0, Nuke 12+, тестовый таргет, фикстуры читаются из дерева источника через `#filePath`).
- [x] Сетевой слой `AnixartAPIClient` (actor): зеркала только `*.anixsekai.com`, query-токен, `API-Version: v2` для search/related.
- [x] Tolerant Codable-модели и фикстуры из живых ответов.
- [x] Экстракторы: Kodik (resolver + legacy ROT18/Base64), AniLiberty (`anilibria.top`), честный web-fallback.
- [x] AVPlayer: resume, пропуск опенинга, выбор качества.
- [x] SwiftUI: Home, Search, ReleaseDetail, PlaybackSelection, Bookmarks, Settings (вход и QR).
- [x] Локальное хранение закладок, истории и позиций; токен в Keychain.
- [x] Статическая проверка компиляции всех Swift-файлов (исправлен инициализатор `AnixartAPIClient`).

## Фаза 3 — Проверка

- [x] `.github/workflows/build-ios.yml`: `macos-26`, XcodeGen, тесты на симуляторе, сборка `generic/platform=iOS` без подписи, `Anixra-unsigned.ipa` как artifact.
- [x] Первый успешный прогон CI (run `46012980356`): 9 тестов в 2 suites — pass, unsigned `Anixra-unsigned.ipa` (≈1.04 МБ) загружен artifact. Ошибки компиляции первого прогона исправлены: `Episode.encode(to:)`, `PlaybackSelectionViewModel` без `Identifiable` + `sheet(isPresented:)`, `PlayerManager` (`AVURLAsset` headers / `AVMetadataIdentifier` / типизированный `CMTime`), `import Nuke` для `ImagePipeline`, `DubberListResponse` вместо несуществующего `DubbersResponse`, `ReleaseCategory.init(from:)` через прямые присваивания, безопасный `avatar` URL в `BookmarksView`.
- [x] Аудит вёрстки по скриншоту пользователя: устранена «пустая строка перед заголовком» (`.padding(.vertical)` → `.padding(.bottom, 20)` в Home/Search/Bookmarks), убран лишний `.background(Color(uiColor: .systemBackground))` с корневых `ScrollView` (конфликт с Liquid Glass), удалён дублирующий `.background` в `ReleaseDetailView`.
- [x] CI: джоба `screenshots` — boot симулятора iOS 26, сборка `.app` для симулятора, установка, снимки экрана, artifact `Anixra-screenshots` + `app.log`.
- [x] Тема больше не зафиксирована: удалены `.preferredColorScheme(.dark)` и `INFOPLIST_KEY_UIUserInterfaceStyle`, оформление следует системному. `Info.plist` стал явным файлом (URL-схема `anixra://`).
- [x] Скриншоты всех табов без тапов: `TabView(selection:)` + `anixra://tab/<home|search|bookmarks|settings>` и переменная `ANIXRA_INITIAL_TAB` при запуске через `simctl`; между сменами темы приложение перезапускается. Снимки: `01-home-dark`, `02-home-light`, `03-search-dark`, `04-bookmarks-dark`, `05-settings-dark`.
- [x] Пустые `04-bookmarks-dark`/`05-settings-dark` (≈278 КБ против ≈3.9 МБ): причина — на iOS 26 `TabView` со стартом на не-первом табе отрисовывает пустую страницу, не инициализируя остальные табы. Исправлено: `RootTabView` всегда стартует с `.home`, затем переключается на `ANIXRA_INITIAL_TAB` в `.task` через 300 мс. `BookmarksView` показывает `ContentUnavailableView` вместо голого `ProgressView` с `minHeight: 260`. В CI задержка перед снимком стала настраиваемой (14 с для home/search, 18 с для bookmarks/settings) и добавлена пауза 1 с перед `launch`.
- [x] Перезапуск CI `46037935848` выявил причину чёрных снимков: опечатка в bash-скрипте Capture screens (`}          snap() {` на одной строке → `syntax error near unexpected token 'snap'`), из-за которой джоба падала до первого снимка. Переписанный workflow с теми же `openurl`-переходами исправлен.

## Фаза 4 — Паритет с Android (функциональный)

- [x] **ReleaseDetail**: раскрывающийся original/alternative title (тап, как в `item_release_hero.xml`), карточка «Продолжить просмотр» с серией и процентом под кнопкой Смотреть, строка счётчиков «Голосов / В избранном / Смотрят» из `item_release_about.xml`, описание 3 строки + Подробнее (как в Android).
- [x] **Home**: полоса «Продолжить просмотр» над секциями, если в истории есть запись — постер, название, серия, процент.
- [x] **Player/Search/Bookmarks/Settings**: аудит против §2 `FEATURES_11BETA.md` — выбор озвучки/source/episode, PiP, качество, resume, skip opening, гостевой режим, зеркала, вход/QR уже реализованы; новых пробелов по спецификации MVP нет.
- [ ] Сверка Kodik/AniLiberty на реальном воспроизведении в AVPlayer (симулятор/устройство).
- [ ] Полный QR-цикл: scan + confirm (live сейчас только create/status).
- [x] Иконка приложения: `AppIcon-1024.png` прописан в `Contents.json` как universal 1024×1024 (варнинг `unassigned children` снят).
- [ ] Финальный аудит.

## Фаза 5 — Публикация (по образцу Noctwave/noctwave-app)

- [x] Единый `.github/workflows/build-ios.yml`: resolve → build+test → screenshots → release. Лишний `release-ipa.yml` удалён, чтобы не публиковать один релиз из двух пайплайнов.
- [x] `tools/versioning.py`: `resolve()`/compute_build_id()/next_dev_number()/next_prerelease_number(); версия берётся из `MARKETING_VERSION` в `project.yml`, dev-номер базы `1.0.0-dev.N` продолжается из названия rolling-релиза `preview`.
- [x] `tools/publish_release.py`: rolling prerelease `preview` с заменой ассета `Anixra-preview.ipa` (`--clobber`), стабильные `v1.0.0` и prerelease `v1.0.0-beta.N`/`-rc.N`; проверка IPA на `Payload/` и `DTPlatformName=iphoneos`.
- [x] `tools/make_site.py`: публичная страница `index.html` (карточки каналов, «Add to GBox/AltStore», прямая ссылка на IPA) + `apps.json` (AltStore/GBox source) + `version.json` на стабильном канале; `.nojekyll` для GitHub Pages.
- [x] `apps.json` публикует реальный размер IPA: `make_site.py --ipa dist/Anixra-unsigned.ipa` считает байты файла (раньше поле `size` было захардкожено нулём, и GBox/AltStore показывали 0 байт). Нет файла — предупреждение и `size: 0`, страница не падает.
- [x] `tools/make_appicon.py`: детерминированная генерация `AppIcon-1024.png` и `docs/appicon.png` (AI-генерация недоступна в этом окружении — `Invalid credential`).
- [x] gh-pages деплой через `peaceiris/actions-gh-pages@v4` с `keep_files: true` — источник `https://raw.githubusercontent.com/Anixra/anixra-ios/gh-pages/apps.json`.
- [x] Прогон `46134639560` зелёный целиком: resolve/build/screenshots/release. Rolling preview создан, gh-pages задеплоен, `apps.json` доступен по `https://raw.githubusercontent.com/Anixra/anixra-ios/gh-pages/apps.json`. Причина предыдущего 422 — короткий SHA в `--target`: `versioning.resolve()` теперь отдаёт `full_sha`.
- [x] Визуальные баги карточки аниме по скрину пользователя: устранены прочерки в facts (скрываются строки без данных), единая кнопка «Другие названия» (original + alt), fallback кадров через `screenshots` (ids → URL), убран висячий Divider в «О релизе». Нижний отступ под плавающий tab bar теперь даёт системный `TabView`, ручной `.safeAreaPadding` не нужен.
- [x] Пустой sheet «Смотреть»: модель создаётся до `showSelection = true`; контент sheet имеет fallback `ProgressView`; выдвижка показывает «ШАГ 1/2/3 ИЗ 3» и `ContentUnavailableView` с повтором вместо пустоты.

## Фаза 6 — Визуальный аудит (по фидбеку пользователя)

- [x] Карточка гостевого режима в `BookmarksView` больше не стеклянная (заменена на `secondarySystemFill`) — внутри неё есть кнопка «Войти».
- [x] Верхняя панель плеера: кнопки переведены на `.plain` с белым цветом вместо `.bordered` внутри стеклянного контейнера.
- [x] Оверлей загрузки в шите «Смотреть» больше не стеклянный на весь экран — полупрозрачный фон системы.
- [x] Deep-link `anixra://tab/<...>` сохранён для реальных пользователей. Для снимков CI выяснилось, что iOS 26 показывает системный диалог «Open in “Anixra”?» вместо доставки URL: переключение табов возвращено через `SIMCTL_CHILD_ANIXRA_INITIAL_TAB` при каждом запуске (с увеличенной задержкой на «усадку» SpringBoard).

## Фаза 7 — Возврат нативного Liquid Glass и починка вёрстки

Первопричины регрессий: кастомный `VStack`-бар из фазы 6 заменил системный `TabView` (непрозрачный прямоугольник и лишняя высота); `ReleaseCard` держал геометрию на intrinsic-размере `LazyImage`; `ReleaseDetailView` использовал кастомную кнопку `chevron.left` в `Circle` и фиксированный `frame(height: 500)` с `ignoresSafeArea`; Home/Search держали стандартный tall large-title.

- [x] `RootTabView` снова использует системный `TabView(selection:)` с `.tabItem`: плавающий Liquid Glass-бар, капсула активной вкладки, анимации и нижняя safe area — нативные. Никаких `UITabBarAppearance`, `toolbarBackground` и самодельных контейнеров. Старт всегда с Home, затем `ANIXRA_INITIAL_TAB` в `.task` (обход пустой страницы iOS 26).
- [x] `PosterImage` всегда заполняет предложенную область: `frame(maxWidth/maxHeight) + scaledToFill + clipped`, поэтому intrinsic-размер постера больше не влияет на вёрстку.
- [x] `ReleaseCard`: геометрию задаёт `Color.clear.aspectRatio(2:3)`, поверх — постер, градиент и текст; название `lineLimit(2)`, метаданные внутри карточки, единые отступы. `ReleaseGrid` — адаптивные колонки 150…220 pt с шагом 14/16.
- [x] `ReleaseDetailView`: один непрерывный `ambientBackground` (размытый постер → `systemBackground`), который уходит под navigation bar и не имеет второго градиента/полосы. Hero больше не имеет `frame(height: 500)` и `ignoresSafeArea`, поэтому пустота над постером убрана.
- [x] Возвращена системная кнопка «Назад»: удалены `navigationBarBackButtonHidden`, кастомный `ToolbarItem` и `chevron.left` внутри `Circle`; системный шеврон, Liquid Glass и свайп-жест работают штатно.
- [x] Home/Search/Bookmarks/Settings используют `.toolbarTitleDisplayMode(.inlineLarge)`: крупный заголовок в тулбаре iOS 26 без tall large-title полосы, единые верхние отступы.
- [x] Переключатели категорий Home прокручиваются edge-to-edge через `contentMargins(.horizontal, 16, for: .scrollContent)` вместо paddings на самом ScrollView.
- [x] Info.plist не содержит `UIDesignRequiresCompatibility` и переопределений `UIUserInterfaceStyle`; нативное оформление не отключается.
- [x] В CI добавлены снимки `ReleaseDetail` (тёмная/светлая тема) через `ANIXRA_INITIAL_RELEASE` и запуск на втором размере экрана (`08-home-compact`, `09-release-compact`); `Capture on a second screen size` не валит workflow, если второго симулятора нет.
- [x] Прогон `46590060560` зелёный целиком (resolve/build/screenshots/release), 9 тестов в 2 suites pass. Сверка снимков: панель совпадает с эталоном нативного Liquid Glass (плавающая капсула, стекло, контент под ним); карточки равные, 2:3, постеры обрезаны, длинные названия в 2 строки; на детальной странице фон непрерывный, без стыка и полосы, кнопка «Назад» — одна системная стеклянная; верхние отступы Home/Search уменьшены на высоту tall large-title.
- [ ] Не проверено автоматически: жест возврата свайпом и поведение при прокрутке (снимки статические, `simctl` не умеет свайпы). Оба поведения системные — кастомных перехватов нет.


## Фаза 8 — аккаунт в Settings, ленты Home и цепочка «Смотреть»

Первопричины:
1. Профиль/вход жили карточкой в `BookmarksView` (не в Home, но и не в Settings), поэтому управление аккаунтом было размазано по каталогу.
2. Лента Home останавливалась после первой страницы: `guard page + 1 < totalPages` верил `total_page_count`, а живое зеркало всегда отдаёт `0`. Вкладки не имели собственного состояния, ошибки глушились `try?`, а конец ленты не определялся.
3. Шит «Смотреть» создавал модель в `init` до показа, смешивал все стадии в одном `isLoading`/`isResolving`, не отменял старые ответы, не проверял пустые ответы и не обрабатывал статус AVPlayer. Отсюда пустой лист и вечная цепочка загрузки.

- [x] Аккаунт перенесён в `SettingsView` разделом **Аккаунт**: гость, вход по паролю, вход по QR, профиль с аватаром/логином/ID, выход. Из `BookmarksView` удалена карточка `accountHeader` и её `showAuth`; закладки и история работают без входа.
- [x] `HomeViewModel`: по одному `FeedSnapshot` на вкладку (releases, phase, nextPage, hasMore, loadingMore, error, anchor, generation). Загрузка страницы 0 при открытии/смене вкладки, автодогрузка по sentinel, дедупликация по id, защита от параллельных запросов, generation-токен против поздних ответов, остановка по короткой/пустой странице или отсутствию новых id, `total_page_count` только при > 0. Pull-to-refresh перезагружает страницу 0.
- [x] Home: состояния `idle/loading/loaded/empty/failed` с retry на каждой вкладке; отдельная ошибка догрузки с «Повторить»; восстановление позиции вкладки через `scrollPosition(id:)` + сохранённый anchor.
- [x] Search переведён на те же правила пагинации и общий таймаут; исправлена гонка `guard !isLoading`, из-за которой новая строка поиска могла не выполниться.
- [x] `withTimeout` (watchdog 30 с) и структурированные `AnixraLog` каналы (`api/catalog/playback/player`) без токенов, паролей и полных подписанных URL. Сетевой слой логирует путь, хост, HTTP-статус, код, размер тела и длительность; на 400/429/5xx делает паузу 700 мс и один повтор, отмену пробрасывает сразу.
- [x] Цепочка «Смотреть» переписана: модель создаётся до показа, шит открывается по `item:`, стадии `PlaybackStage` (`dubbers → sources → episodes`) с независимыми `PlaybackPhase`, явные empty/error/retry, `start()` из `.task`, а не из `init`. Перед каждым воспроизведением запрашивается свежий `/episode/target`; пустой/битый URL, пустые массивы и ошибки экстрактора дают терминальное состояние.
- [x] Web fallback: потоки `kind == .web` и известные iframe-провайдеры (Sibnet, VK, RuTube, OK, Mail.ru, YouTube, Dailymotion) не попадают в AVPlayer; предлагается внешний браузер с названием провайдера.
- [x] `PlayerManager`/`PlayerStateMachine`: подготовки item, `readyToPlay`, `timeControlStatus`, stalled и failed разделены; ошибка терминальна и не скрывается поздним `playing`; при смене качества старые наблюдатели и player освобождаются.
- [x] Тесты: `FeedAndPlaybackTests` — маппинг `status_id`, правило конца ленты (включая живой баг счётчиков), дедупликация, страницы 0/1/2, refresh, раздельные вкладки, защита от параллельной догрузки; полная цепочка озвучка→источник→серия→target→AVPlayer-item, пустые списки, ошибки каждой стадии, сбой экстрактора, web fallback, состояния плеера, таймаут.
- [x] CI-снимки дополнены: `10-home-ongoing`, `11-home-announced`, `12-home-completed` через `ANIXRA_INITIAL_SECTION` и `13-playback-dubbers` через `ANIXRA_OPEN_PLAYBACK`.
- [ ] Результат прогона CI и сверка снимков — ниже после проверки.


## Ограничения

- Sibnet / VK / RuTube / OK не имеют прямого потока — открываются во внешнем браузере.
- Заголовок `Sign` Android-приложения не воспроизводится; работает гостевой режим без него.
- Windows-машина без Xcode: единственная проверка сборки — GitHub Actions.


## Фаза 9 — поиск встроен в Главную, фильтры переверстаны в блоки

- Вкладка «Поиск» удалена; `RootTabView` теперь из трёх вкладок (Главная, Закладки, Настройки).
- Поиск живёт на Главной: кнопка-лупа в тулбаре разворачивает стеклянный оверлей (`SearchOverlay`) поверх ленты — `ultraThinMaterial` над задименным фидом, стеклянное поле ввода, кнопки «Фильтры» и «Закрыть». Переиспользуется `SearchViewModel` (дебаунс 450 мс, пагинация) и `ReleaseGrid`.
- Фильтры переверстаны из одного длинного `Form` (переполнение из ~90 жанров и полного списка озвучек) в блоки-карточки: «Основное» (меню-пикеры статус/тип/сортировка), раскрывающиеся «Годы и сезон», «Жанры», «Озвучки» (`DisclosureGroup`, свёрнуты по умолчанию, со сводкой количества).
- CI: `ANIXRA_OPEN_SEARCH`/`ANIXRA_OPEN_FILTERS` открывают оверлей и шит фильтров для снимков; `03-search-dark` теперь показывает оверлей, добавлен `14-filters-dark`.


## Фаза 9.1 — меню-строки фильтров и снимок поиска

- По снимку `14-filters-dark`: `Picker(.menu)` в карточке «Основное» терял подписи и рвал «Любой» на две строки. Заменено на строки `FilterMenuRow` (подпись слева, значение с шевроном справа, выбранный пункт с галкой); заголовки DisclosureGroup больше не окрашены в цвет ссылки.
- По снимку `03-search-dark`: автофокус в оверлее поднимал клавиатуру с подсказкой QuickPath и закрывал результаты. В режиме CI (`ANIXRA_OPEN_SEARCH=1`) фокус больше не ставится; в обычном режиме поле по-прежнему фокусируется.
- Публикация: `peaceiris` пушит gh-pages, но GitHub Pages на репо не включён (`GET /pages` → 404, apps.json → 404); шаг workflow пытается включить через GITHUB_TOKEN, но токен не имеет админки.
- В подписях контролов иерархические `.primary`/`.secondary` наследуют тинт, поэтому заголовки блоков и значения меню были индиго. Заменено на конкретные `Color.primary`/`Color.secondary`/`Color.tertiary`; «Сезон» переведён на `FilterMenuRow` — в фильтрах больше нет ни одного `Picker(.menu)`.


## Фаза 10 — профиль из шапки, Обзор, ленивый выбор озвучек

Запрос пользователя: повторить содержание официального приложения (главная, обзор, закладки, лента, профиль), но в iOS-стиле; профиль открывать с аватара в шапке; фильтр озвучек лагает и не листается.

- [x] Причина лагов фильтра: `/type/all` отдаёт **402** озвучки, а `FiltersView` строил все 402 `Toggle` в обычном `VStack` внутри `DisclosureGroup`. Вынесено в `DubberPickerView`: отдельный шит с ленивым `List`, `.searchable`, галками, счётчиком выбранных и «Сбросить/Готово». В фильтрах осталась одна строка «Выбрать из 402 озвучек».
- [x] Навигация: `RootTabView` — три вкладки (Главная, Обзор, Закладки); аватар в шапке Главной и Обзора открывает профиль. Settings больше не вкладка — шестерёнка в профиле.
- [x] Все пуши переведены на один `AppRoute` (`release`, `profile`, `settings`); `ReleaseCard`, «Продолжить просмотр» и история в закладках используют `AppRoute.release(id)`, поэтому профиль и релизы живут в одном стеке.
- [x] Профиль: `GET profile/{id}` (гостевой), hero с размытым аватаром и градиентом, аватар в кольце, логин с verified/sponsor, статус, рейтинг, «в сети», год регистрации; сетка счётчиков (5 списков + избранное/коллекции/друзья/комментарии), значки, друзья (переход на их профиль), коллекции (шит с `releases_preview`), история, любимые жанры. При `is_counts_hidden` — плашка вместо цифр.
- [x] Гость: карточка гостевого режима, вход по логину/паролю и QR, локальные счётчики закладок и истории.
- [x] Обзор: `GET discover/hub` одним запросом — «Смотрят сейчас», рекомендации (гостю — карточка входа, т.к. `discover/recommendations` отдаёт 401), «Интересное» (type 1 → релиз), «Коллекции недели» (шит с предпросмотром), «Обсуждают», «Свежие комментарии». Поиск доступен с Обзора тем же оверлеем.
- [x] Лента не добавлена: `feed/*` отдаёт гостю 401, а `Article.payload` — блочный; без токена и живого ответа контракт не проверить, поэтому вкладка скрыта (по выбору пользователя — до входа).
- [x] Модели: `ProfileDetail`, `ProfileBadge`, `ProfileFriend`, `ProfileCollection`, `ProfilePreference`, `DiscoverHub`, `DiscoverInteresting`, `DiscoverCollection`, `ReleaseComment` — все с lossy-декодированием и дефолтами. `ProfileDetailResponse`, `ProfileDetail` и `ProfileCollection` объявлены `Decodable`, а не `Codable`: в их `CodingKeys` есть ключи без одноимённых свойств (`votes`, `releases`), из-за чего синтез `Encodable` падал на компиляции тестов; кодировать их не нужно.
- [x] Тесты: `ProfileAndDiscoverTests` — декодирование живых fixture `discover_hub` и `profile_detail` (счётчики, значки, друзья, коллекции, история, жанры, превью коллекций, релиз внутри комментария).
- [x] CI: снимки `15-discover-dark`, `16-profile-dark` (реальный профиль 1599555), `05-settings-dark` (профиль → Settings), `17-dubbers-dark` (ленивый выбор озвучек); `ANIXRA_PROFILE_ID`, `ANIXRA_OPEN_SETTINGS`, `ANIXRA_OPEN_DUBBERS`.
- [x] Результат: прогон **46695488494** зелёный целиком (resolve/build/Test/screenshots/release), 33 теста pass, IPA ≈1.9 МБ, rolling preview и gh-pages обновлены. Две попытки до этого GitHub отменял сам («job was not acquired by Runner») — инфраструктура, не код. Снимки сверены: `15-discover-dark` — «Смотрят сейчас», гостевая карточка рекомендаций, «Интересное», «Коллекции недели»; `16-profile-dark` — hero, рейтинг 2 с 2021, счётчики 17/78/610/20/7/697, коллекции 21, друзья 7, комментарии 29, 8 486 серий, значки; `05-settings-dark` — «Аккаунт» с обоими входами, зеркало API, кэш; `17-dubbers-dark` — список 402 озвучек с поиском. Аватар профиля 1599555 — серверный `no_avatar.jpg`, заглушка корректна.


## Фаза 10.1 — профиль в шапке и размер IPA в apps.json

Отзыв пользователя по сборке 11 на устройстве: в шапке вместо профиля «три точки».

- [x] Причина: на iOS 26 при `.toolbarTitleDisplayMode(.inlineLarge)` заголовок занимает ведущий слот навбара, и `ToolbarItem(.topBarLeading)` с аватаром система убирает в overflow-меню «…» рядом с лупой. Аватар перенесён на `.topBarTrailing` после лупы в `HomeView` и `DiscoverView` (`9418e8a`); заголовок остаётся компактным.
- [x] `apps.json` публиковал `size: 0` — поле было захардкожено в `tools/make_site.py`. Теперь `--ipa dist/Anixra-unsigned.ipa` считает байты файла, без файла пишет 0 с предупреждением (`dc03807`).
- [x] Прогон **46717213592** зелёный целиком. Снимки сверены: `01-home-dark` и `15-discover-dark` — в капсуле «лупа + аватар», overflow-меню больше нет. `apps.json` отдаёт `size: 1943168` — совпадает с ассетом `Anixra-preview.ipa` (1 943 168 байт), версия `1.0.0-dev.12`.


## Фаза 11 — поиск в доке, фильтры в шапке, Сообщество

Запрос пользователя: в шапке вместо лупы — кнопка фильтра; поиск вынести в отдельный раскрывающийся элемент дока (для дока iOS есть специальный механизм); в профиле верх hero обрезается ровно и сам профиль пустой относительно официального; Обзор не закончен; нет страницы сообщества.

- [x] Поиск в доке: `TabView` переведён на iOS 26 API `Tab`, у поиска `role: .search` — система сама разворачивает элемент дока в строку поиска. Вкладок стало пять: Главная, Обзор, Сообщество, Закладки, Поиск. Вместо оверлея `SearchOverlay` — обычный `SearchTabView` с `.searchable`, сеткой результатов, догрузкой и кнопкой фильтров. Оверлей удалён.
- [x] Одно состояние поиска на приложение: `SearchViewModel` живёт в `AppEnvironment`, `AppTab`/`AppRouter` — в `Core/AppRouter.swift`. Фильтр из шапки Главной или Обзора открывает `FiltersView` на этом же состоянии, после «Применить» переключает вкладку на поиск и запускает выдачу.
- [x] Кнопка фильтра в шапке: `line.3.horizontal.decrease.circle(.fill)`, заполненная при активных фильтрах; обе иконки — trailing, т.к. `.inlineLarge` занимает ведущий слот.
- [x] Вкладка **Сообщество**: `GET feed/latest` отдаёт гостю HTTP 200 с `{"code": 401}`, поэтому без входа показывается карточка входа (логин/пароль и QR) с объяснением, а не пустой список. Вошедшему — карточки записей (автор, относительная дата, текст, голоса/комментарии/репосты, закреплённые), тап открывает запись целиком. `CommunityModels.swift` + `CommunityView.swift`.
- [x] `Article.payload` — блочный документ, а живого ответа с токеном нет. Поэтому текст записи извлекается best-effort (`JSONValue.articleText`: строки под ключами `text/title/caption/quote/description/content/name` в порядке блоков), без изображений, ссылок и разметки — выдуманный рендерер блоков не строится.
- [x] Профиль: hero-полоса теперь начинается с прозрачного верха и плавно уходит в фон (было ровное обрезание под навбаром); высота 210 pt. Добавлены секции «Аудитории» и «Темы» (`preferred_audiences`, `preferred_themes` — API отдавал их, но экран не показывал) и плитка «Видео» при `video_count > 0`.
- [x] Обзор: баннеры «Интересного» без `release_id` раньше не реагировали на тап — теперь открывают лист с полным текстом (`BannerSheet`).
- [x] Живая проверка пагинации Обзора (01.12.2026): `POST discover/watching/1` с `{}` → 200, а `watching/0`, `/2`, `/3` и `recommendations/{page}` → 404. Страниц больше одной нет, «показать ещё» не строится — выдумывать нечего.
- [x] Тесты: `CommunityTests` — извлечение текста из блочного payload в порядке блоков и гостевой ответ `{"code": 401}` → пустой список.
- [x] CI: `launch_search` теперь стартует вкладку `search` (а не Home с оверлеем), добавлен снимок `18-community-dark`; env `ANIXRA_OPEN_SEARCH` больше не нужен.
- [x] Результат: прогон **46732908430** зелёный целиком (resolve/build/screenshots/release), **35 тестов в 8 suites** pass, IPA ≈1.99 МБ, preview `1.0.0-dev.13` опубликован (apps.json `size: 2004427`). Снимки сверены: `01-home-dark` — в шапке кнопка фильтра и аватар, док из четырёх подписанных вкладок плюс отдельный кружок поиска; `03-search-dark` — док развернулся в строку «Аниме, жанр, студия», остальные вкладки свернулись, сетка результатов на месте; `14-filters-dark` и `17-dubbers-dark` — без изменений; `15-discover-dark` — кнопка фильтра в шапке, «Интересное» с текстом; `16-profile-dark` — верх hero плавно уходит в фон без ровного среза; `18-community-dark` — «Сообщество» с карточкой входа и пояснением; `08-home-compact` — пять элементов дока помещаются на втором размере экрана.


## Фаза 12 — Anixra Player 2.0

Запрос пользователя: собственный полноэкранный плеер по нажатию «Смотреть», без обязательного пошагового выбора и без интерфейса AVPlayerViewController; озвучка, источник, серия и качество меняются внутри плеера; стабильный AVPlayer, PiP, история, ориентация, тесты и скриншоты.

- [x] Структура: `Core/Player/` — `PlayerManager`, `PlaybackEngine` (протокол-шов для тестов), `PlayerState` (фазы, `LoadState`, панели, математика шкалы, формат времени), `PlayerSurface`, `PlaybackResolver` (+ `PlaybackSelectionPolicy`), `PlaybackPreferences`, `PictureInPictureManager`, `PlaybackCoordinator`, `PlayerOrientation`. `Features/Player/` — `AnixraPlayerView`, `PlayerViewModel`, `Components/`, `Panels/`.
- [x] Точка входа: `ReleaseDetailView` больше не открывает `PlaybackSelectionView`. Кнопка «Смотреть» и «Продолжить просмотр» вызывают `environment.playback.present(release:preferredEpisode:)`; `fullScreenCover` живёт в `RootTabView` на `PlaybackCoordinator.presentedRequest`, поэтому плеер открывается до сетевых запросов и переживает закрытие стека.
- [x] Стабильный плеер: один `AVPlayer` на сессию, `replaceCurrentItem` при смене серии/озвучки/источника/качества, снятие наблюдателей старого item, ожидание `readyToPlay` через continuation с таймаутом 20 с, восстановление позиции, возврат прежнего потока при ошибке нового.
- [x] Автовыбор: сохранённая озвучка → источник → серия из истории (или первая по `position`) → свежий `/episode/target` → поток по сохранённому качеству. Предпочтения хранятся стабильными id в `PlaybackPreferences`, прямые ссылки не сохраняются.
- [x] Транзакционные переключения: `PlaybackConfiguration` резолвится до замены item, выбор подтверждается после `readyToPlay`; у каждой операции свой `operationID`, поздний ответ не может заменить новый выбор. Ошибка переключения не убивает текущий поток: восстанавливается прежняя конфигурация на её собственной позиции, показывается уведомление. Если вернуть прежний поток тоже не удалось (или возвращаться некуда), фаза честно становится `failed`, а не «ready».
- [x] Фазы и загрузка: `loadingDubbers / loadingSources / loadingEpisodes / resolvingStream / preparing / ready / failed / ended`; буферизация и пауза — отдельно в `PlaybackSnapshot`. Свой текст на каждую ступень, таймауты 30/20 с, ошибка с «Повторить», «Другой источник» и «Закрыть»; кнопка закрытия доступна всегда. Сбой сети помечает сломанный шаг панели (`failed`), а не оставляет «Загрузка…».
- [x] Интерфейс: `PlayerSurface` на `AVPlayerLayer`; жесты одним/двумя касаниями по третям; центральные кнопки в центре безопасной области; верх (назад, название/серия, PiP, настройки); низ (пропуск опенинга по таймкодам, время, собственная шкала с буфером и перетаскиванием, чипы параметров, блокировка, следующая). Автоскрытие через 3 с на паузе/панели/перемотке/буферизации не срабатывает.
- [x] Панели: одна поверх видео, в портрете снизу (72% высоты), в ландшафте справа (340 pt / 55%); серии `LazyVGrid`, озвучки и источники из ответа API, качество только из реальных потоков (без выдуманного «Auto»), настройки — скорость 0.5×–2×, автопереход, авто-PiP, заполнение экрана.
- [x] PiP: `AVPictureInPictureController` на слое плеера, `canStartPictureInPictureAutomaticallyFromInline`, восстановление интерфейса через delegate; сессия принадлежит координатору, при активном PiP закрытие экрана не вызывает `shutdown()`.
- [x] Звук и фон: `AVAudioSession` `.playback`/`.moviePlayback`, `UIBackgroundModes: audio`, пауза при отключении наушников и на прерывании, возобновление по `.shouldResume`.
- [x] Ориентация: iPhone в Info.plist получил landscape left/right; остальное приложение портретное через `supportedInterfaceOrientations` делегата, плеер просит поворот `requestGeometryUpdate`, при закрытии возвращается портрет. Без приватных API.
- [x] История: сохранение каждые 5 с, перед сменой серии, при закрытии, в фон и по завершении; `LocalLibraryStore.position(releaseId:episode:)` переносит позицию между источниками одной серии. Автопереход и «Следующая серия» действительно запускают новую серию, а не оставляют её на паузе; отметка просмотра по порогу 90%.
- [x] Надёжность: `PlayerManager` сбрасывает время/длительность/буфер прежнего item перед заменой, не оживает после `shutdown()` и игнорирует завершение seek от уже заменённого item; автоскрытие управления включается в момент фактического старта воспроизведения (и после буферизации), а не в момент коммита, когда AVPlayer ещё на паузе.
- [x] Тесты: `PlayerCoreTests` — политика выбора (озвучка/источник/серия/качество/следующая), математика и формат шкалы, круговой рейс `PlaybackPreferences`, резолвер (web-only провайдер, свежий target, ошибка экстрактора), модель плеера (автовыбор, пустые озвучки, неудачное переключение с возвратом, неудачное переключение без рабочего резерва, гонка быстрых переключений, сохранение прогресса при смене серии и shutdown, автопереход с реальным стартом, ручная «следующая» после конца).
- [x] CI: вместо снимка старого шита — `13-player-controls`, `19-player-dubbers`, `20-player-episodes`, `21-player-settings`, `22-player-clean`, `23-player-landscape`; env `ANIXRA_PLAYER_PANEL`, `ANIXRA_PLAYER_HIDE_CONTROLS`, `ANIXRA_PLAYER_KEEP_CONTROLS`, `ANIXRA_PLAYER_FORCE_LANDSCAPE`. Скачиваемые артефакты по-прежнему не коммитятся.

## Этап 1 (Anixra 2.0) — навигация, Search, фильтры (gate D01–D06, SRC01–02, FLT01)

- [x] База: HEAD этапа 0 — `d51f342`, прогон 46765757088 зелёный (50 тестов). Порядок вкладок по референсу: Главная / Обзор / Закладки / Лента / Поиск (`role: .search`); внутренний ID `AppTab.community` и deep link `anixra://tab/community` сохранены, переименована только видимая подпись. Иконки вкладок — outline-варианты.
- [x] Push-роуты скрывают плавающий таб-бар через `.toolbarVisibility(.hidden, for: .tabBar)` в `appRouteDestinations()`; на снимке 06-release-dark таб-бара нет, одна системная кнопка «Назад».
- [x] Двойной круг аватара: `ProfileAvatar` — только изображение в круге, без диска `.ultraThinMaterial` и ручной обводки; декоративное кольцо осталось только в гостевом заголовке профиля. По ревью этапа: размер по умолчанию 32 → 26 pt (спецификация 02: 24–28 pt), гостевой глиф `person.crop.circle.fill` → `person.crop.circle`.
- [x] Search переписан вокруг `SearchKey` (нормализованный запрос + `FilterRequest.canonicalFingerprint` + target + accountScope): кэш снапшотов по ключу (лимит 6), фазы idle/loading/loaded/empty/failed, generation-guard, восстановление anchor по ключу, `beginLoad()` вне времени жизни view — повторный вход во вкладку стоит ноль запросов и не мигает. Гостевые снапшоты не переиспользуются после входа/выхода (`accountScope`).
- [x] Фильтры редактируют приватный `draft` и применяются только по «Применить»; лист — `List`/`Section`/`DisclosureGroup`/`FilterMenuRow`. Из Home/Discover/Search применение переключает на вкладку поиска и сворачивает поле поиска (`dismissSearch`).
- [x] Ревью этапа (статическое, по диффу `d51f342..5cf4a57`) нашло и закрыто в этом же этапе: (1) фильтр молча игнорировался при активном текстовом запросе — `/search/releases` не принимает фильтр, поэтому `applyAndSearch` явно очищает запрос и делает ровно один запрос `/filter/0` (зафиксировано в DOCS_API §3); (2) подписи фильтра противоречили контракту — исправлено по DOCS_API: статус 1 = «Завершён», 2 = «Выходит», тип 4 = «Дорама» (не «Спешл»), сортировка 0 = «По обновлению», 1 = «По оценке», 2 = «По году», 3 = «По популярности»; (3) устаревший `loadMore` держал флаг `isLoadingMore` и блокировал пагинацию нового ключа — флаг теперь принадлежит поколению, сбрасывается в `load`/`restore`/смене аккаунта, `activeLoadKey` не даёт отменить и потерять одноимённую загрузку; (4) дедуп внутри страницы пагинации через `HomeViewModel.unique`; (5) ошибка обновления при наличии контента была невидима — теперь сообщение и «Повторить обновление» над сеткой, контент сохраняется; (6) диапазон годов без валидации — `FilterRequest.hasValidYearRange`, «Применить» заблокирована и показывается подсказка при start > end; (7) anchor после refresh, указывающий на удалённый релиз, сбрасывается; (8) скелетон показывается и в фазе idle; (9) конец текстовой пагинации без выдуманного размера страницы 20 — пустая страница или страница без новых id; (10) коллизия разделителей в `canonicalFingerprint` для соседних текстовых полей — length-prefix кодирование.
- [x] Тесты `SearchStateTests`: fingerprint и нормализация ключа, повторный вход без запросов, round-trip кэша и anchor, изоляция аккаунтов на разных данных, ошибка refresh с сохранением контента, ровно один фильтрующий запрос при применении, дедуп внутри/между страницами и курсор для фильтра и текста, устаревший append на continuation-gates не сбрасывает флаг нового поколения и не дописывает данные. Без `Task.sleep` в синхронизации.
- [x] Проверка базы этапа: прогон 46861622434 (HEAD `5cf4a57`) зелёный целиком — resolve/build/screenshots/release, 56 тестов в 14 suites, опубликован preview `1.0.0-dev.16`. Снимки сверены: порядок вкладок и подпись «Лента», кнопка фильтра в шапке вместо лупы, разворот поиска в строку дока, профиль без среза градиента.
- [ ] Финальный прогон правок ревью: добавлены снимки 24-filters-genres-dark, 25-filters-genres-large-text (AX5, светлая тема) и 26-filters-compact-large-text — развёрнутые жанры с `Toggle` на крупном тексте и компактной ширине; `FiltersView` открывает жанры по `ANIXRA_OPEN_GENRES=1` только для снимков. Статус этапа — PARTIAL до зелёного прогона этого коммита и сверки 24/25/26.
- [ ] NOT_TESTED: интерактивные проверки, которые статические снимки не доказывают, — свайп-возврат, живая прокрутка под таб-баром, VoiceOver/Reduce Transparency на фильтрах; живой AVPlayer, PiP и полный QR-цикл на устройстве (долг фазы 12).



