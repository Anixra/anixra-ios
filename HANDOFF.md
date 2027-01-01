# HANDOFF — Anixra (iOS 26+, Этап 25: информативные локальные уведомления с обложками и прямым переходом)

- **Дата / ветка:** 01.01.2027 / `main` (после Этапа 24 `9243c82` / CI `53012550794`).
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

10. **Этап 20 — Паритет Anixart 11.2 / 11.3 (`26122809`, `890c4b6`, CI `52758036093`):**
    - `Episode.segments` (`EpisodeSegment`) + `GET episode/storyboard/{releaseId}/{sourceId}/{position}` (`EpisodeStoryboard`).
    - Цветная подсветка сегментов на `PlayerTimeline`, автопропуск отмеченных опенингов/эндингов (`never` / `setting` / `always`), режим «Авто» (эвристика APK 11.3) и «Своё время» (`30–180 с`), превью-кадр storyboard при скраббинге, автоскролл к текущей серии.

11. **Этап 21 — Двусторонняя синхронизация истории и «Продолжить просмотр» (`80fe6ad`):**
    - `LocalLibraryStore.syncRemoteHistory(_:)`: безопасное слияние серверной истории (`GET history/0` и `release.lastViewEpisode`) с локальной историей без потери локальных секунд/длительности и без удаления локальных записей вне страницы 0.
    - `AppEnvironment.synchronizeHistory(force:)` с троттлингом 30 с, предварительным `watchSync.flushIfNeeded()` и обновлением виджета `ContinueWatchingWidget`.
    - Подключено на старте и при возврате в foreground (`AnixraApp`), в pull-to-refresh и при входе на Главной (`HomeView`), в `BookmarksView.load(...)` и в `ReleaseDetailViewModel.load(...)`.
    - Юнит-тесты в `AnixraTests/Stage21HistorySyncTests.swift`.

12. **Этап 22 / 22.1 — Нативный Liquid Glass редизайн и полировка плеера (`a76d709`, `27d7334`, CI `52985887070`):**
    - Контролы и оверлеи переведены на `GlassEffectContainer`, `.glassEffect(...)`, `.buttonStyle(.glass)` / `.buttonStyle(.glassProminent)`, `.contentTransition(.symbolEffect(.replace))`, с явным белым контрастом текста.
    - Время вынесено впритык над крупной полосой прогресса (`7 → 12 pt`) с Liquid Glass капсулой-линзой прокрутчика и скорректированным смещением storyboard-превью.
    - Симметричный центральный ряд `⏮ [↺N] [⏸] [↻N] ⏭` в портрете и ландшафте; ручной пропуск перенесён вниз компактной капсулой `⏩ +Nс` и скрывается, если у серии есть размеченные сегменты.
    - Вместо тяжёлой панели настроек в верхней капсуле нативное `Menu` (Скорость, Таймер сна, Субтитры, `Toggle` автопропуска/автоперехода, Системный и Веб-плеер) + inline-бейджи активной скорости/таймера; Источник и Качество — inline `Menu` прямо на чипах.
    - Затемнение под боковой панелью вынесено на отдельный `.transition(.opacity)` слой в `AnixraPlayerView` (больше не выезжает «заслонкой»); блокировка перенесена в правый нижний угол без скрима и автоскрывается через 2.5 с.

13. **Этап 22.2 — Автопрочтение уведомлений и синхронизация наклейки (badge) iOS (`06952dd`):**
    - `BackgroundRefreshManager.syncForegroundUnreadCount` и `runBackgroundCheck` синхронизируют системный `UNUserNotificationCenter.current().setBadgeCount(...)` и очищают доставленные уведомления при нуле непрочитанных.
    - `NotificationBadgeStore.onUnreadChanged` подключён в `AppEnvironment` к `syncForegroundUnreadCount`.
    - `NotificationsView` / `NotificationsViewModel.markReadSilently()`: автоотметка прочитанным через 2 с после открытия списка, при тапе по любому уведомлению и при выходе с экрана; `.indigo` на экране входа заменён на `Color.accentColor`.
    - Юнит-тесты в `AnixraTests/Stage22NotificationReadAndBadgeTests.swift`.

14. **Этап 23 — Встроенный QR-сканер и подтверждение входа по QR (`AuthApi.java` APK 11.3, `9eded8e`, CI `53001846156`):**
    - `AnixartAPIClient`: добавлены `openQr(key:)`, `confirmQr(key:pin:)`, `declineQr(key:)` (`POST auth/qr/open|confirm|decline`); в `QrAuthResponse` добавлены `device` и `countryCode` (`country_code`).
    - `AnixartLinkRouter`: добавлен `case qrAuth(String)` (`/sign-in/qr?key=...` на `anixart-app.com`, `anixart://`, `anixra://`) и фильтр `isAllowedQrTarget(_:)`.
    - `QrScannerSheet` (камера `AVCaptureSession` в Swift 6 safe координаторе + «Из буфера» + «Ввести ссылку» + `NSCameraUsageDescription`) и `QrAuthConfirmSheet` (карточка устройства, PIN, подтверждение/отклонение с обработкой кодов 2–6).
    - Кнопка «Войти на другом устройстве (QR)» в `SettingsView` → `Аккаунт`.
    - Юнит-тесты в `AnixraTests/Stage23QrScannerAndAuthTests.swift`.

15. **Этап 24 — Карточка заметки релиза, бейджи качества/новинки и визуальный выбор при первом просмотре (`9243c82`, CI `53012550794`):**
    - `Episode.swift`: добавлен `Episode.qualityBadgeLabel(for:)` (`1 → "1080p"`, `2 → "2K"`, `3 → "4K"`, иначе `nil`, по APK 11.3 `QualityBadge.java`) и computed `qualityBadge` на `Dubber`, `VideoSource`, `Episode`.
    - `AnimeRelease.swift` и `AppearancePreferences.swift`: декодирование/кодирование `note_background_color_light`, `note_text_color_light`, `note_background_color_dark`, `note_text_color_dark`, поддержка `#AARRGGBB` в `color(fromHex:)`, и `EpisodeUpdate.matchesDubber(_:now:)` / `matchesSource(_:now:)` (окно 14 дней).
    - `ReleaseDetailView.swift`: добавлена карточка `releaseNoteCard` прямо под блоком кнопок действий (с цветами API или `.anixraCardSurface`); при первом просмотре («Смотреть», `resumeEpisode == nil`) открывается обновлённый `ReleaseEpisodesSheet`, при продолжении («Продолжить») — прямой запуск воспроизведения в 1 тап. `ReleaseStreamingPlatformsSheet` сохранён для потенциального релиза в App Store.
    - `ReleaseEpisodesSheet.swift`: кнопка истории обновлений (`clock.arrow.circlepath` → существующий `ReleaseEpisodeUpdatesSheet`), горизонтальная лента видимых карточек озвучек (аватар студии, `qualityBadge`, `НОВИНКА`, `СУБТИТРЫ`, кол-во серий и просмотров) + `Menu` «Все (N)», строка источников (показывается всегда) с `qualityBadge` и `НОВИНКА`, а также `qualityBadge` на карточке серии.
    - Юнит-тесты в `AnixraTests/Stage24ReleaseNoteAndSelectionTests.swift`.

16. **Этап 25 — Информативные локальные уведомления с обложками и прямыми переходами (`BackgroundRefreshManager.swift`, `AnixraApp.swift`):**
    - Вместо сухого «Новых уведомлений: N» `runBackgroundCheck()` теперь запрашивает `GET notification/all/0`, дедуплицирует по `lastDeliveredIDs` (до 60 ID, обратно совместимо со старым `notifications_state.json`) и отправляет до 5 новых непрочитанных уведомлений с заголовком, подзаголовком, текстом, `threadIdentifier` по типу, миниатюрой постера/аватара (`UNNotificationAttachment` через `ProxySessionProvider`, таймаут 5 с, лимит 4 МБ) и фолбэком на сводку, если список пуст.
    - `BackgroundNotificationFormatter`: единое форматирование для всех 5 типов (`episode`, `relatedRelease`, `comment` с защитой спойлеров, `friend`, `article`).
    - Прямой роутинг по тапу на баннер (`onOpenRoute` + `userInfo(for:)` / `parseRoute(from:)`): релиз, комментарии, коллекция, запись, профиль или список уведомлений.
    - Юнит-тесты в `AnixraTests/Stage25RichNotificationsTests.swift`.

## Осознанные исключения (не планируются)

- Экраны авторизации/входа (`AuthView`) не трогаем.
- Dynamic Island и Live Activity не добавляются.
- Адаптация под iPad и тема «Глубокий чёрный» не требуются.
- Релизный тег `v1.0.0` не ставим без явного запроса владельца (публикация идёт в rolling `preview`).

## Что проверять на устройстве после зелёного CI

- Двусторонняя синхронизация истории: посмотреть серию в официальном Android Anixart → pull-to-refresh на Главной (или перезапуск) в Anixra → карточка должна появиться в «Продолжить просмотр» и в виджете с актуальной серией, не сбрасывая локальные секунды на той же серии.
- Этап 20 (плеер 11.3): цветные сегменты опенингов/эндингов на таймлайне, автопропуск, превью-кадр storyboard при перемотке на Kodik, режимы «Авто» / «Своё время» (30–180 с) в настройках.
- При желании проверить также карточку релиза: обновление `lastViewEpisode` при открытии тайтла синхронизирует локальное состояние.
