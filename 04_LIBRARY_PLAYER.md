# 04. Библиотека, история, продолжение просмотра и плеер

## LIB — модель и синхронизация
Android 14–21: Коллекции / История / Избранное / Смотрю / В планах / Просмотрено / Отложено / Брошено. Сохранить именно эту структуру (подленты, не 8 основных tabs). В каждой категории — серверный/локальный total, сортировка, menu, пагинация и корректный empty state. Избранное независимо от статуса. Сортировка по добавлению, обновлению, названию, рейтингу — сверить доступные режимы API; локальную сортировку применять ко всей локальной библиотеке, не к одной серверной странице. Действие случайного выбора из списка — подтвердить в Android/API. Для пустых коллекций дать переход к каталогу и создание. Для обычного списка — объяснение. Сохранять общий `ReleaseListRow` и `ReleasePosterCard`.

```swift
struct LibraryEntry: Codable, Sendable {
    let releaseID: Int
    var status: BookmarkStatus?
    var isFavorite: Bool
    var updatedAt: Date
}
struct EpisodeProgressKey: Codable, Hashable, Sendable {
    let releaseID: Int
    let episodePosition: Int // заменить типом position из actual DTO, если дробные
}
struct EpisodeProgress: Codable, Sendable {
    let key: EpisodeProgressKey
    var dubberID: Int?
    var sourceID: Int?
    var seconds: Double
    var duration: Double?
    var updatedAt: Date
    var completed: Bool
}
```
Если сервер имеет особые номера/спешлы, сохранять стабильный episode key; не усекать дробные значения. Серверные отметки `sourceID/position` — отдельный transport key, не ID строки истории. Не смешивать server watched state и локальный resume position, если API не предоставляет последнее.

Миграция `local.history.v1` и `local.positions.v1`: backup до записи; сгруппировать по release/episode, выбрать наиболее свежую валидную запись (не максимальные секунды, пользователь мог перемотать назад); сохранить оригинальные server source keys отдельно, последнюю конфигурацию озвучки/источника, timestamp; валидация finite, duration>0 для процентов, clamp seconds. Незавершённый импорт не уничтожает старое. Повторный запуск миграции идемпотентен. Не удалять старые данные без успешной проверки. Если 200-записный лимит старого хранилища мешает истории, убрать тихое усечение или дать явную retention-настройку; восстановить уже потерянное невозможно без серверных данных.

Signed-in: загрузить страницы списка/избранного/истории, различать частичный и полный снимок. Не удалять локальные записи при неполном ответе, не делать union навсегда (старый mergeRemote лишь добавлял). Полный server snapshot authoritative для статусов/избранного при отсутствии pending mutation; local unsynced operations replay в порядке, with rollback/reconcile при ошибке. Если нет server timestamps, не придумывать LWW — authoritative server + явная очередь локальных действий. History объединять по каноническому ключу, server history может быть per-release — адаптер не выдумывает позицию. При первом входе предложить импорт гостевой библиотеки с понятной политикой конфликтов, не загружать молча в чужой аккаунт. Logout не уничтожает гостевые данные, private cache очищается. Проверить синхронизацию Android ↔ iOS на тестовом аккаунте, не на реальной большой библиотеке владельца.

## HIS — продолжение просмотра
Отказаться от `history.first`. На Главной rail нескольких уникальных релизов, по времени последнего просмотренного эпизода; исключить завершённые без следующей доступной серии, анонсы/заблокированные, не показывать неизвестную позицию как процент. Если последняя серия завершена и следующая подтверждена — «Следующая серия», иначе скрыть или дать переход к релизу в истории. Повторный просмотр с начала не считается completion автоматически. Предложенный лимит rail 12, полная история всегда доступна; без скрытого ограничения полной истории. Карточка 76–88 pt, ширина ~80% контейнера, постер 44–48×66–72, title 1–2 строки, «Серия 3 · 19:40 / 24:09», progress bar, play. Последняя карточка — история. Нажатие на основную область открывает плеер напрямую, меню — страница релиза/удаление из продолжения. Скрытие из продолжения не удаляет прогресс, если пользователь явно не выбрал удаление. 
```
Продолжить просмотр
[poster | название / серия / шкала | ▶] [следующая ...] [Вся история →]
```
```swift
ScrollView(.horizontal) {
    LazyHStack(spacing: 10) {
        ForEach(model.resumeEntries) { entry in
            Button { coordinator.resume(entry) } label: { ContinueWatchingCard(entry: entry) }
                .buttonStyle(.plain)
                .containerRelativeFrame(.horizontal, count: 5, span: 4, spacing: 10)
        }
        WatchHistoryLink()
    }.scrollTargetLayout()
}.scrollTargetBehavior(.viewAligned).scrollIndicators(.hidden)
```
История в библиотеке: одна строка на релиз как в Android, последняя серия, озвучка, время/дата, просмотренный статус, при tap — релиз или явная play-кнопка (прямое продолжение обязательно на главной); отдельный список эпизодов при необходимости. Формат `m:ss`/`h:mm:ss`, локализованная дата. Не выводить «258 сек». Удаление per release и clear all с подтверждением; серверные мутации только при разрешении. 

## PLY — сохранить Anixra Player 2.0, не переписывать
PROGRESS фаза Player 2.0 заявляет стабильный AVPlayer, транзакционную замену item, PiP и preferences. В пользовательской записи воспроизведение и PiP видны. Начать с проверки actual HEAD, не возвращать `PlaybackSelectionView` как обязательный шаг и не заменять кастомный UI на AVPlayerViewController. Сохранить текущий coordinator, AVPlayerLayer, resume, opening skip, auto next, quality, ориентацию. Исправлять UX и интеграцию.

### Компоновка
```
ПОРТРЕТ                      LANDSCAPE
[назад  название   PiP ⚙]     [назад / название  PiP ⚙]
[видео 16:9 + controls]       [        video          ]
[таймлайн в нижней части]     [   −10   ▶/Ⅱ   +10      ]
[название / серия]           [time ━━━━━━━ duration  ]
[Серии][Озвучка]              [серии озвучка источник 720p next]
[Источник][Качество]         [панель справа по запросу]
[Список эпизодов / next]
```
Портрет: видеоповерхность сверху в исходных пропорциях (16:9 fallback до загрузки), timeline привязан к видео, параметры под видео; всё ниже может прокручиваться. Landscape: полноэкранное видео, независимые top/center/bottom overlays, кнопки не уезжают в горизонтальный скролл; при компактном размере часть второстепенных действий в настройки, но серии/озвучка/источник/качество доступны сразу. Название «Серия 1» форматируется один раз; не дублировать префикс из episode.name. 44×44 hit targets, центр 68, ±10 52, градиенты только при controls. Автоскрытие 3 с, не на паузе, scrubbing, ошибке, открытой панели или buffer. Lock показывает только доступное разблокирование, не блокирует системный PiP/выход. Системные жесты не перехватываются поверх toolbar.

**Критический нюанс:** не переносить PlayerSurface через if/else так, чтобы SwiftUI уничтожала AVPlayerLayer и PiP контроллер на каждом повороте. Один stable surface в корневом ZStack с размером/позиционированием по geometry, portrait/landscape controls — разные views поверх/рядом. При необходимости UIKit host стабильно владеет слоем; не пересоздавать сессию. При портрете `.resizeAspect`, landscape `.resizeAspect` по умолчанию и `.resizeAspectFill` только по действию. Сохранять preference масштабирования landscape отдельно. Не применять заполнение экрана портрета.

### Панели
Портрет: compact sheets/overlay по размеру содержимого: header 48 + N×48 + safeArea, max ~70% доступной высоты, ScrollView только для длинного списка, Dynamic Type увеличивает строки; landscape side panel до 340 pt/55%. Не ставить всем панелям 72% высоты. Выбор источника с одним вариантом не должен занимать 2/3 экрана. `Toggle` для binary, `Picker` для speed, list checkmark для выбранной озвучки/качества, `LazyVGrid` для эпизодов, отображать watched/partial и активный. Кнопки только реальных возможностей. Параметры не закрывают плеер.

### Смена потоков и Timeline
Оставить одну сессию, `replaceCurrentItem`; хранить `PlaybackDisplaySnapshot` отдельно от фактического AVPlayerItem metrics. При смене качества/озвучки того же эпизода сохранять отображение позиции/длительности предыдущего потока с состоянием «Подготовка» (не подставлять старую шкалу как новую). При смене эпизода старое время не показывать как позицию нового. Не ставить старую позицию под новый ключ истории. Новый item readyToPlay + seek completion + актуальный operationID → commit; новый duration clamp, сохранить пользовательское намерение play/pause и скорость. При ошибке rollback к рабочему item и старой позиции, иначе явный failed/retry. Не обещать zero-black-frame при replace; минимизировать вспышки через стабильный чёрный фон, держать старое видео до commit где возможно, без фальшивых кадров. Белый кадр проверить на исходном видео. PiP availability transient: не удалять кнопку при подготовке, disable и accessibility hint; если active PiP — не detach layer. 

```swift
struct PlaybackDisplaySnapshot {
    let episodeKey: EpisodeProgressKey
    var position: Double
    var duration: Double?
    var isTransitioning: Bool
}
// На операции хранить предыдущий snapshot. Отбрасывать поздние KVO/seek
// callbacks по item identity + operationID. Не обновлять UI timeline из
// старого item после commit; на scrub не перезаписывать previewTime.
```
Проверить сеть: последовательность API по DOCS_API §5; fresh target на новый запуск/истечение; реальный поток только от разрешённого провайдера; неподдерживаемый веб-источник — честный fallback с объяснением; не подделывать headers/DRM/подписи. Не использовать фиксированные IDs озвучки. Выбор следующей серии из реального списка. Порог 90% — существующая политика, проверить короткие эпизоды/эндинг/повторный просмотр; не маркировать просмотр при отмене или ошибке.

### PiP, AirPlay, аудио
`AVPictureInPictureController` и его delegate, один stable layer, владение coordinator в AppEnvironment. В active PiP основное приложение доступно для навигации; компактная индикация «Вернуться / Остановить», при повторном входе в тот же релиз восстановить существующую сессию. При открытии другого релиза явное решение о завершении старого, не два player. Background audio, AVAudioSession interruptions, headphones unplug, AirPlay при фактической поддержке. Restore completion после показа UI, не преждевременно. Не требовать несуществующих системных entitlements в unsigned IPA; проверить на подписанном устройстве.

## Приёмка
LIB01 — favorite и статус независимы, все списки, сортировка, большой каталог 1167+ элементов (fixture). LIB02 — вход/выход/смена аккаунта, remote status change/delete, ошибки, офлайн. HIS01 — 3+ тайтла, compact rail + history, tap запускает правильный эпизод. HIS02 — смена 2 озвучек/источников не создаёт дубликат, миграция и reset корректны. PLY01 — portrait и landscape, все основные параметры видны, видео не обрезано в портрете. PLY02 — seek, quality/source/dubber switch, rollback, быстрое переключение. PLY03 — PiP start/background/restore/stop на iPhone и после поворота, одна сессия. PLY04 — auto next, resume, progress, pause/speed, ошибки и отсутствие бесконечного loading; тест каждого реально поддерживаемого провайдера. PLY05 — adaptive menus, lock, VoiceOver и scrub.

## Ссылки
https://github.com/Anixra/anixra-ios/blob/main/PROGRESS.md
https://github.com/Anixra/anixra-ios/blob/main/Anixra/Core/Storage/LocalLibraryStore.swift
https://developer.apple.com/documentation/avfoundation/avplayer
https://developer.apple.com/documentation/avfoundation/avplayerlayer
https://developer.apple.com/documentation/avkit/adopting-picture-in-picture-in-a-custom-player
https://developer.apple.com/documentation/avkit/avroutepickerview
https://developer.apple.com/documentation/avfaudio/avaudiosession
https://developer.apple.com/documentation/uikit/uiwindowscene
