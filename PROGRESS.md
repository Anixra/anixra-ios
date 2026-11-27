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
- [ ] Перезапуск CI для подтверждения исправления пустых экранов.

## Фаза 4 — Паритет с Android (функциональный)

- [x] **ReleaseDetail**: раскрывающийся original/alternative title (тап, как в `item_release_hero.xml`), карточка «Продолжить просмотр» с серией и процентом под кнопкой Смотреть, строка счётчиков «Голосов / В избранном / Смотрят» из `item_release_about.xml`, описание 3 строки + Подробнее (как в Android).
- [x] **Home**: полоса «Продолжить просмотр» над секциями, если в истории есть запись — постер, название, серия, процент.
- [x] **Player/Search/Bookmarks/Settings**: аудит против §2 `FEATURES_11BETA.md` — выбор озвучки/source/episode, PiP, качество, resume, skip opening, gostevой режим, зеркала, вход/QR уже реализованы; новых пробелов по спецификации MVP нет.
- [ ] Сверка Kodik/AniLiberty на реальном воспроизведении в AVPlayer (симулятор/устройство).
- [ ] Полный QR-цикл: scan + confirm (live now только create/status).
- [ ] Иконка приложения: CI выдаёт варнинг `AppIcon has 3 unassigned children`.
- [ ] Финальный аудит.

## Ограничения

- Sibnet / VK / RuTube / OK не имеют прямого потока — открываются во внешнем браузере.
- Заголовок `Sign` Android-приложения не воспроизводится; работает гостевой режим без него.
- Windows-машина без Xcode: единственная проверка сборки — GitHub Actions.
