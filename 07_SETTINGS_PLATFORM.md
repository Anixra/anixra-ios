# 07. Настройки, авторизация, уведомления, загрузки и платформа

## SET — реальные настройки, не диагностическая страница
Android 11–12: тема, уведомления, воспроизведение, загрузки, внешний вид, данные/память, дополнительно, помощь, правила, обновления, ошибка. Адаптировать в нативный `List(.insetGrouped)`/`Form`, строки с SF Symbols, коротким пояснением и NavigationLink. Профиль и настройки доступны отдельно из root toolbar. Не копировать Android-рекламу и APK updater. Не показывать опции, которые ничего не меняют. Настройки должны быть доступными и гостю.

| Группа | Реальные параметры / связь с кодом |
|---|---|
| Аккаунт | SessionStore: guest, login/password, QR, sign-out, профиль, безопасность/приватность по подтверждённому API |
| Тема | system/light/dark → preferredColorScheme на уровне root, не фиксировать тёмную глобально |
| Уведомления | категории server settings, unread, permission state, APNs при наличии backend |
| Воспроизведение | PlaybackPreferences: preferred dubber/source/quality, speed, autoplay, auto-next, auto-PiP, ориентация, skip opening/ending по данным, ±seek interval при реализации |
| Загрузки | качество, только Wi-Fi, доступное место, управление очередью/удаление — после рабочего download engine |
| Внешний вид | list/grid, default home section, My tab, default bookmark tab, настройки порядка/видимости списков при согласовании, альтернативные иконки при наличии assets |
| Данные и память | раздельно cache, история, закладки, импорт/экспорт, storage sizes, sync status |
| Дополнительно | официальные HTTPS mirrors, refresh config, сетевые параметры, редактируемая диагностика, privacy |
| Помощь | поддержка, правила сообщества, лицензии, версия/build, репозиторий, сообщить об ошибке |

Единый `AppPreferences` с typed enum, ключи версии и дефолты. Не создавать отдельные конфликтующие `@AppStorage` в разных views. Переиспользовать PlaybackPreferences и мигрировать настройки, не сбрасывать существующие. Сохранение наблюдаемо; на изменение theme/list style/filters обновляется только нужный View, не весь environment. Для выбора языка менять поддерживаемые локализации/системную настройку, а не фиктивный Picker. Иконки только через `UIApplication.setAlternateIconName` с реально включёнными icon assets и текущей поддержкой. Тёмная/светлая темы используют system colors. Предпочитаемое качество должно реально влиять на resolver, если нет нужного потока — честный fallback по политике и показываемое значение. Ориентация не нарушает PiP. Загрузка только Wi-Fi — реальная конфигурация сессии. Переключатель auto-PiP не равен немедленному старту PiP. Ручная смена озвучки влияет на preferences согласно явно описанному scope (глобально или per release).
```swift
Form {
    Section("Воспроизведение") {
        Toggle("Следующая серия автоматически", isOn: $preferences.autoNext)
        Toggle("Автоматический Picture-in-Picture", isOn: $preferences.autoPiP)
        Picker("Качество", selection: $preferences.preferredQuality) {
            ForEach(supportedPreferenceOptions) { option in Text(option.title).tag(option.value) }
        }
        NavigationLink("Предпочтительная озвучка") { DubberPreferenceView() }
    }
}
```
Это шаблон; текущие свойства сверить. Предпочтение «авто» означает выбор resolver, а не фиктивный ABR режим для источника. В плеере показывать Auto только при реальной поддержке ABR. Не вкладывать Toggle в Button/HStack фиксированной ширины; label переносится.

## AUTH — аккаунт и приватность
Сохранить текущий flow `/auth/signIn`, `/auth/qr/create`/`status` по DOCS_API. QR polling учитывает expiry/interval, cancellation, app lifecycle, expired/denied/429, не сохранять пароль. Полный цикл QR ещё требует подтверждения на устройстве. После входа atomically обновить token/profile, scoped caches, invalidate guest recommendations, синхронизировать библиотеку по 04. При 401 не бесконечно переподключаться и не маскировать пустым; различать отсутствующую/истекшую авторизацию. Безопасное сохранение Keychain, не отправлять token на сторонние hosts. Для функций account settings, смены пароля, сессий, привязок и удаления аккаунта проверить official API/ссылки; не имитировать успешное изменение. Если нет API, дать безопасный проверенный переход к официальному управлению аккаунтом. Не требовать login для guest-supported функций.

## NTF — уведомления
Референс Android 22: отдельный экран, filter, clear, settings и два разных предупреждения (permission и server subscription). Развести inbox от push: внутренний серверный список уведомлений не требует APNs, если API доступен; системный push требует APNs provider backend, подписанного App ID и entitlement. Не заявлять, что iOS push заработает через Android FCM token. Сначала подтвердить list/count/read/delete/filter/category endpoints и action target, auth. `NotificationsViewModel` paged snapshot, unread badge (actual server count), mark-read при явном открытии, mark-all/clear только по подтверждённым методам; mass delete confirm. Типы: новые эпизоды/релизы, публикации, ответы/комментарии, дружба и иные подтверждённые категории. Переход через route по ID; неизвестный тип — текст без мёртвой кнопки. Guest prompt. UI нативные Menu filter, toolbar settings/clear. Состояние permission читать через `UNUserNotificationCenter.current().notificationSettings()`; requestAuthorization только в момент выбора; denied → системные настройки, не повторять запрос. APNs: только после проверки серверной регистрации/удаления device token; в текущей unsigned CI сборке полноценная проверка не гарантируется. Если backend нет, статус BLOCKED_PLATFORM/API, inbox сохраняется. Не обещать надёжные фоновые polling/local notifications при отсутствии server support.

## DWN — загрузки и offline
Оригинал имеет downloads. Паритет требует разрешённого загрузочного механизма, а не копирования Android downloader. DOCS_API упоминает target `download=true`, source `is_download_disabled`; сначала подтвердить доступ и правила провайдера/форматы. Соблюдать запреты на скачивание, DRM и авторизацию; если источник разрешает только streaming, отключить download с объяснением. MP4 через background URLSession download tasks, HLS offline через AVAssetDownloadURLSession там, где asset/provider позволяет; не собирать защищённые сегменты в обход ограничений. Статусы queued/resolving/downloading/paused/completed/failed/cancelled/expired; реальный прогресс (indeterminate если неизвестный total), limit concurrency 2 по умолчанию, Wi-Fi-only при выборе, cancel/delete, retry fresh authorized target, восстановление после рестарта, storage estimate и disk-full. Метаданные keyed account/release/episode/source/quality, не сохранять публично signed URL, offline file path relative. Файлы в app sandbox, не backup крупных media, cache purge не удаляет downloads. Список загрузок и путь к player; offline без сети, history update по 04; при logout проверить требования к лицензии/аккаунту, не раскрывать private downloads. Не обещать всех провайдеров: capability matrix отдельно. Не показывать «Скачано» до проверки фактической playable asset. Не делать фоновую загрузку на основе long-running Task вместо поддерживаемого системного API.

## DAT — данные и сервисные функции
Cache UI показывает реальный размер Nuke disk/memory если поддерживается, очистка с подтверждением; не удаляет Keychain, библиотеку, preferences или downloads. Импорт/экспорт закладок в согласованном формате: сначала исследовать формат Anixart, дополнительно собственный versioned JSON (release IDs, status, favorite, optional history — явно), `fileImporter/fileExporter`, ограничение размера, preview counts/conflicts, backup, транзакционная запись, подтверждение перед server upload. Не включать токены, пароли, подписанные URL. Если формат оригинала не подтверждён, маркировать только Anixra format. Диагностика экспортирует sanitized logs с user preview; удалять идентификаторы сессий, персональные данные и полный URL. Обновления: текущий CI unsigned IPA, проверка GitHub release version без установки автоматически, отображать официальный канал распространения; не выдавать iOS обновление за Android APK. При App Store публикации проверить актуальные правила и права на контент, UGC, приватность и распространение.

## Приёмка
SET01 — каждая настройка реально меняет поведение и переживает restart; SET02 — theme, list/grid, default tabs, no layout overflow; AUTH01 — guest/login/logout/QR, 401, cache isolation; NTF01 — inbox/filter/clear/route/unread, guest/error; NTF02 — APNs только при backend и signed device test; DWN01 — разрешённый MP4/HLS, restart, network, cancel, storage, offline playback; DAT01 — импорт/экспорт и cache purge без потери данных, sanitized logs. BLOCKED_API/PLATFORM фиксировать явно.

## Ссылки
https://github.com/Anixra/anixra-ios/blob/main/DOCS_API.md
https://developer.apple.com/documentation/swiftui/form
https://developer.apple.com/documentation/swiftui/toggle
https://developer.apple.com/documentation/usernotifications/registering-your-app-with-apns
https://developer.apple.com/documentation/usernotifications/unusernotificationcenter
https://developer.apple.com/documentation/avfoundation/avassetdownloadurlsession
https://developer.apple.com/documentation/foundation/urlsession
https://developer.apple.com/documentation/uikit/uiapplication/setalternateiconname(_:completionhandler:)
https://developer.apple.com/app-store/review/guidelines/
