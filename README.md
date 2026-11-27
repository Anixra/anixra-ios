# Anixra iOS

Нативный клиент Anixart 11 BETA 3 для iOS 26+ (`app.anixra.ios`).

## Стек

- Swift 6, SwiftUI, MVVM на `@Observable`
- URLSession, Codable (tolerant decoders)
- AVPlayer / AVKit
- Nuke / NukeUI для изображений
- XcodeGen (`project.yml` → `Anixra.xcodeproj`), без ручного `.pbxproj`

## Структура

- `Anixra/Core/Network` — `AnixartAPIClient`
- `Anixra/Core/Models` — API-модели
- `Anixra/Core/Extractors` — Kodik, AniLiberty, web-fallback
- `Anixra/Core/Player` — AVPlayer
- `Anixra/Core/Storage` — закладки, история, Keychain
- `Anixra/Features` — Home, Search, ReleaseDetail, Bookmarks, Settings
- `AnixraTests` — Swift Testing на фикстурах из живых ответов
- `DOCS_API.md`, `FEATURES_11BETA.md`, `PROGRESS.md` — контракт API, карта экранов, прогресс

## Сборка

```sh
brew install xcodegen
xcodegen generate
open Anixra.xcodeproj
```

Unsigned IPA собирается в GitHub Actions (`.github/workflows/build-ios.yml`) и публикуется как artifact `Anixra-unsigned-ipa` на каждом прогоне вкладки **Actions** для `main`.

Скачать последний:

```sh
gh run download -R Anixra/anixra-ios -n Anixra-unsigned-ipa
```

или кликом: https://github.com/Anixra/anixra-ios/actions/workflows/build-ios.yml → последний успешный run → раздел **Artifacts** внизу страницы.

## Статус сборки

Первый зелёный прогон: run [`46012980356`](https://github.com/Anixra/anixra-ios/actions/runs/46012980356) — 9 тестов в 2 suites pass, IPA ≈1.04 МБ загружен.

## Ограничения

- Гостевой режим работает без входа; вход и QR необязательны.
- Источники без прямого потока (Sibnet, VK, RuTube, OK) открываются во внешнем браузере.
- Локально на Windows Xcode нет: компиляция и тесты подтверждаются только в CI, AVPlayer Kodik/AniLiberty на реальном воспроизведении ещё не сверены.
