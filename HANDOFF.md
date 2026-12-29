# HANDOFF — Anixra (iOS 26+, Этап 20: Паритет Anixart 11.3, аудит #1–#17, арка профиля и синхронизация закладок)

- **Дата / ветка:** 29.12.2026 / `main` (после базового коммита `6f0ecac`).
- **Версия API:** **Anixart 11.3 (`versionCode = 26122809`, `AnixartApp/11.3-26122809`)**.
- **Агентная среда:** `AGENTS.md`, `docs/ENGINEERING_NOTES.md`, `.agents/skills/*` (`anixra-ios26-ui`, `anixra-api-apk`, `anixra-ci-release`).

## Текущее состояние (Этапы 10–17)

1. **Настройки 2.0, иконки Никсеи, зимнее оформление и Sentry/Better Stack:**
   - Переструктурированы настройки с нативными подстраницами, пикерами, лимитом кэша Nuke, энергосбережением (`isLowPowerModeEnabled`), прокси `HTTP/SOCKS5`, пингом зеркал и диагностикой.
   - Обновлён набор иконок Никсеи и сестёр с синхронизацией акцентных цветов и защитой от ложных ошибок `setAlternateIconName` при переподписи сертификатом.
   - Добавлена отключаемая зимняя тема (снежинки с уважением к энергосбережению, текстурированные сугробы и гирлянды).
   - Подключён Better Stack Error Tracking через Sentry SDK (`ANIXRA_SENTRY_DSN` из секрета CI) с кнопкой теста в «Диагностике».

2. **Визуальная полировка, UIKit-карусель и Профиль 3.0 (Этап 9):**
   - Кнопка профиля `44pt` Liquid Glass (`ToolbarProfileButton`), анимированные аватары/обложки (`GIF/WebP/APNG/MP4`), бесконечная UIKit-карусель «Интересное», стеклянные уведомления (`AnixraGlassToast`), полноэкранные инфо-шиты и пошаговый возврат/скролл вверх по ретапу вкладок дока.

3. **Плеер, экстракторы и паритет Android 11 BETA 3 (Этапы 10–13):**
   - Доведены экстракторы и WebPlayer-фолбэк, сохранение источника/озвучки, батч-загрузки и синхронизация просмотров, жесты яркости/громкости, AirPlay, серверный поиск, списки случайных релизов, жалобы, апелляции и экспорт.

4. **Нативная экосистема iOS и GBox-изоляция (Этап 14 / 14.1 / 14.2):**
   - `AnixraSharedContainer`: динамическое определение App Group (включая чтение `LC_CODE_SIGNATURE` из Mach-O при удалённом `embedded.mobileprovision` в GBox) со строгой изоляцией путей `<container>/Anixra/{widgets,background,spotlight,preferences}/`.
   - Виджеты `AnixraWidgets` (`ContinueWatchingWidget`, `TodayScheduleWidget`), фоновая проверка уведомлений (`BGAppRefreshTask`) и опциональная индексация `CoreSpotlight` (по умолчанию выключена) с кешированными миниатюрами постеров.

5. **Паритет Anixart v11 Final (`26121907`, Этап 15):**
   - Управление уведомлениями отдельных каналов (`POST channel/notifications/disable|enable/{id}`, `GET channel/notifications/disabled`), экран `SilentSubscriptionsView`, клиентская группировка уведомлений (`NotificationStackBuilder`) и мультивыбор в `AddToCollectionSheet`.

6. **Паритет Anixart v11.1 (`26122006`, Этап 16 / 16.1 / 16.2 / 16.3):**
   - Баннеры Главной `GET config/bulletins` (`BulletinCardView`, «Твои итоги 2026») с полноэкранным встроенным браузером `AnixraInAppWebSheet` и перехватом `anixart://`, `anixra://` и Android `intent://`.
   - Диплинки `anixart://achievement?code=...`, `anixart://profile`, `anixart://badges`, русификация редкости значков (`uncommon` → «Необычный») и поля «Почему получен», раздел «Значки профиля» в `ProfileEditView`, а также защита `canPersistProgress` в `PlayerViewModel`.

7. **Этап 17 — Офлайн-режим, Quick Actions и Siri Shortcuts (`AppIntents`):**
   - `NetworkMonitor` (`NWPathMonitor`) + неблокирующий баннер `OfflineStatusBanner` на Главной и в «Моё» с быстрым переходом в «Загрузки».
   - 4 ярлыка быстрого доступа (`UIApplicationShortcutItems` + `AnixraSceneDelegate`) и 4 шортката Siri / Команд (`AnixraShortcutsProvider`).

8. **Этап 18 — Предрелизный аудит (`#1–#17`, `fde6ec0`, CI `51676551238`):**
   - Офлайн-фолбэк `CachedPlaybackResolver.episodes`, отмена `startTask` в `OfflineDownloadManager`, очистка/изоляция `WatchSyncQueue` + фикс реентерабельности актора, безопасные ретраи `POST`, синхронная инициализация прокси/токена, замена `.confirmationDialog` на `.alert`, поддержка `downloadQuality`, откат закладок, единый `ProxySessionProvider` для 11 экстракторов и обновлений, санитизация `ErrorTracking`, буфер уведомлений, удаление `DubberPickerView.swift` и `recordHistory`.

9. **Этап 19 — Визуал Anixart 11.1 и синхронизация закладок (`6f0ecac`, CI `51751031680`):**
   - Полукруглая диаграмма-арка `ProfileListArcChart` + шит «Как работает статистика», 5-я плитка «Фильтр» в «Обзоре», плашки статуса и `.contextMenu` на карточках/строках релизов, авторитетный `LocalLibraryStore.syncRemoteSnapshots(_:)`.

10. **Этап 20 — Паритет Anixart 11.2 / 11.3 (`26122809`):**
    - `Episode.segments` (`EpisodeSegment`) + `GET episode/storyboard/{releaseId}/{sourceId}/{position}` (`EpisodeStoryboard`).
    - Цветная подсветка сегментов на `PlayerTimeline`, автопропуск отмеченных опенингов/эндингов (`never` / `setting` / `always`), режим «Авто» (эвристика APK 11.3) и «Своё время» (`30–180 с`), превью-кадр storyboard при скраббинге, автоскролл к текущей серии.

## Осознанные исключения (не планируются)

- Экраны авторизации/входа (`AuthView`) не трогаем.
- Dynamic Island и Live Activity не добавляются.
- Адаптация под iPad и тема «Глубокий чёрный» не требуются.
- Релизный тег `v1.0.0` не ставим без явного запроса владельца (публикация идёт в rolling `preview`).

## Что проверять на устройстве после зелёного CI

- Отключение интернета (Авиарежим): появление компактной плашки `OfflineStatusBanner` на Главной и в «Моё», плавный переход в «Загрузки» и отсутствие шумных сетевых ошибок.
- Долгое нажатие на иконку Anixra: все 4 пункта Quick Actions в холодном и тёплом запуске.
- Приложение «Команды» (Shortcuts): наличие всех 4 команд Anixra и их запуск.
