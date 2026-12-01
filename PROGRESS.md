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


## Ограничения

- Sibnet / VK / RuTube / OK не имеют прямого потока — открываются во внешнем браузере.
- Заголовок `Sign` Android-приложения не воспроизводится; работает гостевой режим без него.
- Windows-машина без Xcode: единственная проверка сборки — GitHub Actions.
