# 03. Каталог, поиск, фильтры, обзор, коллекции

## CAT — главная
Референс Android 1–10: горизонтальный селектор Моя вкладка / Аниме / Дунхуа / Последнее / Онгоинги / Анонсы / Завершённые / Фильмы / OVA, закреплённая кнопка настройки слева, строки каталога. Сохранить компактное продолжение просмотра (04), по умолчанию над каталогом; не добавлять большой баннер в Главную. Расписание и крупные подборки — Обзор. `HomeSection` расширить, разделить статус, категорию и происхождение. В настройках сохранить выбранную вкладку по умолчанию, вид списка/сетки, параметры Моей вкладки, возможность сброса. Для пустой custom вкладки — объяснение и действие «Настроить».

| Подлента | Запрос |
|---|---|
| Последнее | status_id=null, sort=0 |
| Онгоинги | status_id=2 |
| Анонсы | status_id=3 |
| Завершённые | status_id=1 |
| Фильмы | category_id=2 |
| OVA | category_id=3 |
| Аниме / Дунхуа | Проверить реальные правила оригинала; country/category не угадывать |
| Моя вкладка | Сохранённый FilterRequest; сверить серверное/локальное хранение оригинала |
Переиспользовать имеющийся FeedSnapshot и общий pagination policy из 01. Ключ snapshot = section + фильтр + sort + account scope. Смена фильтра не должна менять данные предыдущего таба. ScrollViewReader/scrollPosition(id:) сохраняет anchor, прокручивает выбранную вкладку в видимую область. При смене вкладки — cache hit без скачка; refresh только явный или по TTL с сохранением контента. Предлагаемый TTL 5 минут, проверить нагрузку. Не делать скрытую загрузку всех 8 лент сразу.

```swift
HStack(spacing: 8) {
    Menu { /* default tab, configure custom tab */ } label: {
        Image(systemName: "slider.horizontal.3").frame(minWidth: 44, minHeight: 44)
    }
    ScrollView(.horizontal) {
        LazyHStack(spacing: 6) {
            ForEach(sections) { section in
                Button(section.title) { model.select(section) }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 12).frame(minHeight: 44)
                    .background(model.section == section ? Color.accentColor.opacity(0.25) : .clear,
                                in: Capsule())
                    .id(section.id)
                    .accessibilityAddTraits(model.section == section ? .isSelected : [])
            }
        }.scrollTargetLayout()
    }.scrollIndicators(.hidden)
}
```

## SRC — поиск и мерцание
Сохранить нативный `Tab(role: .search)` и `SearchViewModel` в AppEnvironment (если уже есть в HEAD). Не сбрасывать результаты на .onAppear, смену вкладки, фокус клавиатуры или простой возврат с релиза. Развести empty-query каталог, текущий query, applied filters, search target, account. Переход на вкладку вызывает `ensureLoaded` только при отсутствии snapshot. Debounce 350–450 ms исключительно при изменении ключа, cancel предыдущего запроса + generation guard. `onSubmit` не дублирует уже активный запрос. Cache keys нормализуются по пробелам, не ломают регистр там, где он важен. Явное очищение запроса — отдельное действие, возвращает cached browse. Сохранять scroll anchor. Не менять identity сетки `.id(UUID())`. Не показывать старые результаты как результаты нового запроса: если оставлены на фоне refresh, обозначить обновление и не смешивать страницы.

```swift
struct SearchKey: Hashable, Sendable {
    let query: String
    let filterFingerprint: String // стабильная канонизация DTO, не hashValue для диска
    let target: SearchTarget
    let accountScope: String
}
// Во View .task(id: model.requestKey) { await model.ensureLoaded() }
// В ensureLoaded: если snapshot загружен/идёт идентичный запрос — return.
// Для смены ключа: debounce, cancel, generation, fetch, commit только current key.
```
Расширить поиск до целей, подтверждённых картой APK: релизы, профили, коллекции, собственные избранное/история, публикации, статьи, каналы. Для каждого подтвердить endpoint и auth; скрывать недоступные цели или показать понятную причину. `/search/releases` в документации принимает query/search_by, фильтры не подтверждены. Не обещать серверный text+filter без проверки. Если API не умеет их совместить, предоставить явный режим поиска по названию или фильтр каталога; локальная фильтрация одной страницы недопустима как полная выдача. Уточнить поиск по оригинальному названию/прочим полям через search_by.

## FLT — фильтры
Структура: основной статус/тип/страна/сортировка; период и сезон; жанры include/exclude и any/all (точные semantics в API); студия, первоисточник, возраст, диапазоны серий и длительности; исключения пользовательских статусов; озвучки. В исходном DOCS_API §3 уже есть поля country, category_id, genres, genres_mode, is_genres_exclude_mode_enabled, profile_list_exclusions, types, studio, source, start_year, end_year, season, episodes_from/to, episode_duration_from/to, status_id, age_ratings, sort. Добавлять все поддерживаемые и проверенные поля, не угадывать enum. Draft отдельно от applied, «Сбросить» меняет draft, «Применить» коммитит один раз, cancel не меняет выдачу. Валидация min≤max, nullable сохраняется; доступный count только из реального API. Активный count учитывает все поля и mode flags. При входе с Главной — явный переход в Search или применение к Моей вкладке по выбранному действию, не смешивать.

**Баг Toggle за экран:** убрать HStack с Text+Spacer+Toggle фиксированной ширины/лишним padding. Использовать `Toggle(isOn: $draft.excludeGenres) { Text("Исключать выбранные жанры").fixedSize(horizontal: false, vertical: true) }` внутри ограниченного `Form`/`Section`, без `.fixedSize(horizontal: true)` на всей строке и без GeometryReader от ширины экрана. При крупном Dynamic Type label переносится; если строка не помещается, `ViewThatFits` с вертикальной альтернативой. Длинные списки в отдельном `List`, `.searchable`, multi-selection с checkmark; /type/all ~402 элемента по документации, не строить 402 Toggle в VStack. Показывать summary выбранных. Кнопка применить через `.safeAreaInset(edge: .bottom)` или toolbar, не перекрывать клавиатуру/последнюю строку.

## DSC — Обзор
```
[нативная шапка]
[горизонтальный редакционный баннер 16:9 + заголовок/описание]
[Популярное] [Расписание] [Коллекции] [Фильтр] [Рандом]
[Смотрят сейчас                         Показать все]
[постер] [постер] [постер] ...
[Рекомендации] [Коллекции недели] [Обсуждают] [Свежие комментарии]
```
Переставить existing DiscoverView sections: интересное наверх, скрывать `is_hidden`, `type=1` ведёт к релизу, остальные action разрешать только после проверки типа/URL; неизвестный тип — текстовая карточка, не мёртвый tap. Быстрые действия: популярное (проверенный sort=3 или специальный контракт оригинала), расписание по дням `/schedule`, коллекции, фильтр, случайный релиз (проверить endpoint/семантику, локальный random ограниченной выборки явно обозначить). Hub — один запрос, не запрос на каждую карточку. Auth recommendations — guest prompt без пустых гигантских секций. Горизонтальные rails компактны, единый SectionHeader. «Показать все» ведёт на полноценный список лишь если есть подтверждённый endpoint; /discover/watching в DOCS_API отмечена особенность страницы 1, не выдумывать pages 0/2. Расписание: текущий день по согласованному часовому поясу, переключение недели/дня, пустое/ошибка различаются. Свежий комментарий ведёт в конкретный release/thread.

## COL — коллекции (подтверждённый баг 3 тайтлов)
Развести `CollectionSummary` (id/title/cover/count/creator/preview) и `CollectionDetail` (метаданные + paged releases). Убрать передачу `releasesPreview` в detail как полного списка; маршрут `AppRoute.collection(id)` и загрузка по ID. Не использовать preview для вычисления total. В профиле и обзоре оставлять превью; в полном экране загрузить страницу 1/0 согласно проверенному контракту. Если API пока неизвестен, показать «Доступно только превью» и retry/статус, а не выдавать 3 за все. Пустая коллекция только после фактического ответа.

```swift
protocol CollectionRepository: Sendable {
    func detail(id: Int) async throws -> CollectionDetailDTO
    func releases(id: Int, page: Int) async throws -> PageResult<AnimeRelease>
}
// Это внутренний интерфейс, не утверждение HTTP endpoint.
```
Экран: cover, title, author (push profile), описание, count, favorite, share, меню (права владельца), список релизов, комментарии при доступности. Каталог коллекций: поиск, сортировка и пагинация по проверенному API, тематические/популярные подборки. Избранные коллекции в Закладках, создание и редактирование, добавление/удаление релиза, удаление собственной коллекции с подтверждением. Мутации по ID, optimistic update только с rollback; не сбрасывать весь список. Обновлять counts по ответу или перечитывать. Права приватности/доступности проверять. Исследовать точную схему до реализации (01).

## Приёмка
CAT01 — все 8 подлент показывают корректные данные, а не одинаковый локально отфильтрованный массив. CAT02 — подгрузка 3 страниц/конец без дублей, быстрые переключения и refresh без скачков. CAT03 — перезапуск сохраняет default tab и Мою вкладку. SRC01 — 10 циклов переключения в поиск без мерцания и без лишних запросов; SRC02 — быстрый ввод, устаревшие ответы не меняют результат, возврат с релиза сохраняет query/anchor. FLT01 — Toggle не выходит за экран на компактной ширине/крупном шрифте; FLT02 — cancel/reset/apply, 402 озвучки, корректные payload. DSC01 — баннеры и 5 действий работают, нет мёртвых кнопок; DSC02 — schedule и все доступные rails. COL01 — коллекция с заявленными >3 элементами реально загружает весь список, проверка 2+ страниц; COL02 — favorite, create/edit/add/remove, права, ошибки и rollback на тестовом аккаунте.

## Документация
https://github.com/Anixra/anixra-ios/blob/main/DOCS_API.md
https://github.com/Anixra/anixra-ios/blob/main/Anixra/Features/Discover/DiscoverView.swift
https://developer.apple.com/documentation/swiftui/scrollposition
https://developer.apple.com/documentation/swiftui/scrolltargetbehavior
https://developer.apple.com/documentation/swiftui/toggle
https://developer.apple.com/documentation/swiftui/viewthatfits
https://developer.apple.com/documentation/swiftui/enhancing-your-app-content-with-tab-navigation
