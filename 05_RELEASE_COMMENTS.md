# 05. Страница тайтла, оценки, дополнительные материалы и комментарии

## REL — экран релиза
Референс Android 29–36. **Не менять имеющийся градиент фона**; пользователь прямо отменил предложение ограничить фон hero. Сохранить текущий большой центральный постер, нативные back/more и фон под контентом. Исправлять лишь подтверждённые layout дефекты. Порядок:
```
[Hero: фон, poster, title RU + age, раскрываемый original/alt]
[рейтинг + count] [вышло / всего + duration] [сезон + статус]
[Смотреть / Продолжить / Следующая серия / дата / недоступно]
[новая серия · озвучка · источник или локальный resume]
[Статус] [Избранное/count] [Комментарии/count] [В коллекцию]
[Описание 3 строки → ещё] [жанры]
[Кадры] [Видео: трейлеры / превью / OP / ED]
[Оценки и списки пользователей]
[Подробности] [значки] [в коллекциях / добавить]
[Связанные] [Рекомендуем] [Комментарии preview + все]
[композер]
```
Учитывать `is_play_disabled/is_view_blocked/is_deleted/is_adult`, не обходить ограничения. Скрыть пустые опциональные секции только после достоверного ответа; ошибка отдельно. Primary action не дублировать карточкой прогресса. Показ новой серии только при подтверждённом latest episode metadata; resume из локальной/серверной истории, если доступна. При нажатии сразу открывается собственный плеер. В анонсе показать дату/сезон из ответа, не подставлять произвольную. Оценка 1–5, не шкала 10. Независимые статус/избранное/оценка/коллекция. Плитка комментариев скроллит к preview или открывает all; не и то, и другое в одной операции. Контекстное меню релиза: share, refresh, дополнительные проверенные действия (подписка, скрытие/жалоба при поддержке); не обещать неподтверждённое. Все мутации single source of truth в library store и rollback.

Декомпозиция `ReleaseDetailView` → ReleaseHero, ReleaseFacts, ReleasePrimaryAction, ReleaseActionsGrid, DescriptionSection, ScreenshotRail, ReleaseVideosSection, RatingStatisticsSection, ReleaseDetailsSection, RelatedRail, ReleaseCollectionsSection, ReleaseCommentsPreview. `ReleaseDetailViewModel(releaseID)` стабилен; `.task(id: releaseID)` cancel + generation, не смешивать данные другого релиза. Независимые подзапросы (рейтинг, комментарии) лениво при необходимости, ошибка одной секции не скрывает остальные. Отдельный state для expanded title/description. `ScrollViewReader`/anchors. Основной `/release/{id}?extended_mode=true&details=true` известен; опциональные поля `year`, `status`, `episodes_total` nullable. Не вставлять фиктивные данные.

### Статистика
Среднее и vote_count из сервера; распределение оценок по 1–5 только из проверенного массива. Для бара `fraction = total > 0 ? Double(count)/Double(total) : 0`. Если распределение отсутствует — только среднее/count, не выводить фальшивый график. Личная оценка интерактивный `Picker`/звёзды, auth guard, сохранение/изменение/удаление по проверенному API, ошибка rollback. Для «В списках у людей» отдельные counts по категориям, не складывать favorite со статусами. Суммарная сегментная полоса + легенда, 0-count не получает визуальную ширину. Swift Charts для активности; обычные Capsule для распределения.
```swift
GeometryReader { proxy in
    HStack(spacing: 0) {
        ForEach(segments) { segment in
            Rectangle().fill(segment.color)
                .frame(width: proxy.size.width * segment.fraction)
        }
    }.clipShape(Capsule())
}.frame(height: 8)
```
Фракции нормализовать по подтверждённым числам; accessibility label с количеством/процентом.

### Детали и медиа
Страна, сезон, серии, длительность, день выхода, студия, режиссёр, автор, первоисточник, жанры. Строки label/value с переносом, никакого выхода за край. Интерактивность студии/автора/первоисточника и жанров — только при наличии соответствующего поиска или фильтра. Кадры: горизонтальный LazyHStack с 16:9, fullscreen gallery, pinch/zoom, swipe; изображения Nuke, no unbounded prefetch. Видео: трейлеры, превью, OP, ED, иные категории из ответа; показать all, исходный provider, использовать существующий player если поток совместим, иначе явный web fallback; PiP не обещать для неподдерживаемых web. Badge detail, список релизов/коллекций, содержащих тайтл — подтвердить API. Связанные: реальный порядок, текущая часть выделена, не вычислять сезон из индекса. Recommended — обычные компактные постеры.

## CMT — комментарии (P1, отсутствуют в записи Anixra)
Референс 34–36: популярные и актуальные комментарии внизу, автор/аватар/значки, timestamp, текст, отметка «на момент выхода N серии», голоса вверх/вниз, reply, число ответов, composer со spoiler и правилами. На странице показать несколько preview (например 5), отдельный экран all с пагинацией и сортировкой по доступным режимам; preview не выдавать за весь список. Не подменять release comments свежими комментариями discover/hub.

```swift
struct CommentKey: Hashable, Sendable {
    let context: CommentContext // release, collection, article: различать ID namespaces
    let id: Int
}
struct CommentPresentation: Identifiable {
    let id: CommentKey
    let author: AuthorPresentation
    let message: String
    let createdAt: Date?
    let episodeAtPublication: Int?
    var score: Int?
    var myVote: VoteState?
    var replyCount: Int?
    var isSpoiler: Bool
}
protocol CommentRepository: Sendable {
    func page(context: CommentContext, sort: CommentSort, page: Int) async throws -> PageResult<CommentDTO>
    func replies(to: CommentKey, page: Int) async throws -> PageResult<CommentDTO>
}
```
Это domain-шаблон, не выдуманные HTTP-методы. Исследовать endpoints read/write/vote/reply/edit/delete/report, auth, ограничения длины, кодировку спойлеров, сортировку и pagination, серверные ошибки. `CommentsViewModel` хранит page state по context и отдельный thread snapshot по parent id. Загружать ответы только при раскрытии, не N+1 запрос на каждый row. Автор tap → профиль. Относительные даты локализованы, точное время доступно. Вложенность UI ограничить визуально 1–2 уровня, более глубокая цепочка отдельным экраном, не терять связи parent. Не дублировать comment ID при paginate. Спойлер скрывается до explicit reveal, VoiceOver не читает скрытый текст. Не рендерить HTML/скрипты из пользовательского текста; безопасные ссылки с проверкой схемы. 

Composer: `TextEditor`/multiline TextField, draft scoped по context и parent, `FocusState`, toolbar кнопки send/cancel, `safeAreaInset(edge:.bottom)` для клавиатуры; disable send при пустом тексте/неподтверждённом auth/отправке; ограничение длины по контракту. Spoiler toggle, reply target и cancel reply; правила — проверенная официальная ссылка или экран. После успеха insert server object, обновить count, очистить draft; после ошибки сохранить текст, не дублировать отправку. Guest читает если API позволяет, при write/vote — понятный вход; после auth не отправлять draft автоматически. Optimistic vote с previous state и reconcile, блокировать повтор на один comment до ответа, не применять счётчик локально как серверную истину. Context menu edit/delete только собственных, report/block если поддержано, destructive confirm. Для потенциальной App Store публикации проверить требования к UGC/moderation и действующие правила платформы.

## Приёмка
REL01 — hero и градиент не изменены, все состояния primary action; REL02 — независимые favorite/status/grade/collection, реальная статистика, пустые поля без 0; REL03 — gallery, videos, links, related; CMT01 — preview и all, минимум 2 страницы, threads, номер серии; CMT02 — guest/auth/error/empty/403, корректный spoiler, profile route; CMT03 — write/reply/vote/edit/delete/report (в пределах подтверждённого API) на тестовом аккаунте, rollback и сохранение draft. Если endpoint недоступен, статус BLOCKED_API, не отмечать done.

## Ссылки
https://github.com/Anixra/anixra-ios/blob/main/DOCS_API.md
https://github.com/Anixra/anixra-ios/blob/main/FEATURES_11BETA.md
https://developer.apple.com/documentation/swiftui/scrollviewreader
https://developer.apple.com/documentation/swiftui/texteditor
https://developer.apple.com/documentation/charts
https://developer.apple.com/app-store/review/guidelines/
