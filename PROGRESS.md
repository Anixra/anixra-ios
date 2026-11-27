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
- [x] CI: добавлена джоба `screenshots` — boot симулятора iOS 26, сборка `.app` для симулятора, установка, запуск, снимок экрана в light и dark, загрузка artifact `Anixra-screenshots` + `app.log`.
- [ ] Сверка Kodik/AniLiberty на реальном воспроизведении в AVPlayer (симулятор/устройство).
- [ ] Полный QR-цикл: scan + confirm (live now только create/status).
- [ ] Финальный аудит.

## Ограничения

- Sibnet / VK / RuTube / OK не имеют прямого потока — открываются во внешнем браузере.
- Заголовок `Sign` Android-приложения не воспроизводится; работает гостевой режим без него.
- Windows-машина без Xcode: единственная проверка сборки — GitHub Actions.
