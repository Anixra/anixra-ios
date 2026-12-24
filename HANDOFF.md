# HANDOFF — Anixra (iOS 26+, Этап 17: Офлайн-режим, Quick Actions, AppIntents и паритет Anixart 11.1)

- **Дата / ветка:** 24.12.2026 / `main` (после базового коммита `f3661f4`).
- **Версия API:** **Anixart 11.1 (`versionCode = 26122006`, `AnixartApp/11.1-26122006`)**.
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
   - `NetworkMonitor` (`NWPathMonitor`) + неблокирующий баннер `OfflineStatusBanner` на Главной и в «Моё» с быстрым переходом в «Загрузки» (локальные списки, история и офлайн-серии работают без сетевых ошибок).
   - 4 ярлыка быстрого доступа с иконки приложения (`UIApplicationShortcutItems` + `AnixraSceneDelegate` для холодного и тёплого запуска): *Продолжить просмотр*, *Поиск*, *Расписание*, *Случайное аниме*.
   - 4 шортката Siri / Команд (`AnixraAppIntents.swift`, `AnixraShortcutsProvider`), использующих общий `AppQuickActionCenter`.

## Осознанные исключения (не планируются)

- Экраны авторизации/входа (`AuthView`) не трогаем.
- Dynamic Island и Live Activity не добавляются.
- Адаптация под iPad и тема «Глубокий чёрный» не требуются.
- Релизный тег `v1.0.0` не ставим без явного запроса владельца (публикация идёт в rolling `preview`).

## Что проверять на устройстве после зелёного CI

- Отключение интернета (Авиарежим): появление компактной плашки `OfflineStatusBanner` на Главной и в «Моё», плавный переход в «Загрузки» и отсутствие шумных сетевых ошибок.
- Долгое нажатие на иконку Anixra: все 4 пункта Quick Actions в холодном и тёплом запуске.
- Приложение «Команды» (Shortcuts): наличие всех 4 команд Anixra и их запуск.
