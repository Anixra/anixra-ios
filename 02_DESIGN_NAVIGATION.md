# 02. Дизайн и навигация

## Неизменяемые решения
Нативный iOS 26, существующие акцент, иконка и градиент страницы тайтла (в том числе под контентом). Не копировать Android-рекламу, нижнюю системную полосу Android, Android-меню и кастомный док AniLiberty. Плеер — единственное крупное исключение для собственных controls. Общая тема: системная, светлая, тёмная. Все поверхности адаптивные; #8180FF — ориентир, использовать текущий AccentColor, не дублировать. Dynamic Type, VoiceOver, Reduce Motion, достаточный контраст, 44 pt hit target; тестировать Reduce Transparency отдельно, а не считать системное непрозрачное стекло багом.

## Навигационная карта
```
Главная     Обзор       Закладки      Лента        Поиск (отдельный role)
  |          |            |             |              |
каталог    подборки     списки       публикации     результаты/фильтры
  └──────────┴────────────┴─────────────┴──────────────┘
    общие push: релиз / коллекция / профиль / канал / комментарии
    общие push: настройки / уведомления / расписание / все результаты
    sheet: фильтр, сортировка, редактор короткой формы, выбор статуса
    fullScreenCover: Anixra Player, полноэкранная галерея
```
Порядок четырёх основных вкладок как у Android: Главная, Обзор, Закладки, Лента. Пятая — системный Search. Переупорядочить имеющийся AppTab, не создавать второй router. Tab bar на корневых экранах, на дочерних полноэкранных страницах скрывать нативно (проектное решение iOS, в Android бар остаётся). Проверить возврат и swipe-back; если пользователь позже захочет бар на деталях, менять единую route policy. Настройки и уведомления открываются из общей шапки корневых вкладок, профиль по аватару; отдельная вкладка настроек не нужна. Фильтр остаётся доступен из ленты/поиска. Не перегружать шапку двумя входами в поиск.

```swift
// Встроить в текущий RootTabView, а не создавать новый root.
TabView(selection: $router.tab) {
    Tab("Главная", systemImage: "house", value: AppTab.home) { HomeStack() }
    Tab("Обзор", systemImage: "safari", value: AppTab.discover) { DiscoverStack() }
    Tab("Закладки", systemImage: "bookmark", value: AppTab.bookmarks) { LibraryStack() }
    Tab("Лента", systemImage: "rectangle.stack", value: AppTab.community) { CommunityStack() }
    Tab(value: AppTab.search, role: .search) { SearchStack() }
}
```
Сигнатуру Tab и место `.searchable` сверить с Xcode 26 и текущим рабочим SearchTabView (не дублировать searchable на нескольких уровнях). Отдельный `NavigationStack(path:)` на таб, типизированные `AppRoute` с ID, стабильные модели и paths в environment/scene. На дочернем destination `.toolbarVisibility(.hidden, for: .tabBar)`; проверить фактическое распространение visibility. Не уничтожать TabView. Deep link валидирует route и ID, открывает правильный экран; не принимать произвольный URL как доверенную команду. PiP restore через единый coordinator.

## Toolbar
```
[Anixra / заголовок]       [фильтр при необходимости] [⚙] [🔔] [аватар]
```
Нативные `ToolbarItem`/`ToolbarItemGroup`; при нехватке ширины оставить аватар и критические действия, второстепенные — в Menu, не скрывать профиль случайным overflow. Размер аватара 24–28 pt внутри системного hit target. Для изображения аватара `clipShape(Circle())` только к изображению, никаких внешних `Circle().fill`, `.glassEffect`, обводки, `.padding` вокруг уже системного контрола. Гостевой символ `person.crop.circle` без дополнительного фона. Системная кнопка назад через NavigationStack; никаких вложенных кругов.

## Токены и компоненты
| Токен | Значение (pt) |
|---|---|
| Поля экрана | 16, адаптивно на iPad |
| Промежутки внутри карточки | 8–12 |
| Между секциями | 20–24 |
| Постер | 2:3, радиус 10–14 |
| Крупная карточка | радиус 16–20 |
| Строка каталога | постер 96–104 × 144–156; текст 16–17/13–14 |
| Компактный постер в карусели | ширина 106–124, высота 1.5× |
| Continue card | 76–88 высота, ~80% контейнера, постер 44–48 |
| Заголовки секций | .title3/.headline, семантический Dynamic Type |
| Подписи | .subheadline/.caption, Color.secondary |

Компоненты `ReleasePosterCard`, `ReleaseListRow`, `FeaturedReleaseCard`, `ContinueWatchingCard`, `SectionHeader`, `EmptyState`, `InlineRetry`, `AvatarImage`, `FilterRow`, `StatusPill`. Nuke placeholder того же размера, `scaledToFill` + ограничивающий frame + clipped, независимо от исходного aspect. Текст в строке каталога — 2 строки заголовка, 1 метаданных, 3–4 описания; для больших шрифтов перестраивать в вертикальную компоновку, не уменьшать шрифт. Сетка — две адаптивные колонки на телефоне, больше на широком экране. Не копировать карточку под каждую секцию.

```swift
HStack(alignment: .top, spacing: 12) {
    PosterImage(url: release.imageURL)
        .frame(width: 100, height: 150)
        .clipped().clipShape(RoundedRectangle(cornerRadius: 12))
    VStack(alignment: .leading, spacing: 6) {
        Text(release.title).font(.headline).lineLimit(2)
        ReleaseMetadataRow(release: release)
        Text(release.descriptionText).font(.subheadline)
            .foregroundStyle(Color.secondary).lineLimit(4)
    }.frame(maxWidth: .infinity, alignment: .leading)
    ReleaseActionsMenu(release: release)
}
```
Не помещать кнопку меню внутрь другой Button/NavigationLink с конкурирующими действиями; разделить основные и вторичные hit targets. Метаданные: число вышедших/всего, рейтинг 1–5, анонс/дата, отдельный favorite, статус пользователя. Не показывать неизвестное значение как 0. Цвет статуса + текст, не только цвет.

## Приёмка D01–D06
D01 системное стекло на всех root; D02 отдельный Search role; D03 профиль/фильтры без двойного круга, аватар и back доступны; D04 нет наложений карточек, Safe Area и широких пустот; D05 состояние каждого таба и его scroll anchor сохранено; D06 светлая/тёмная тема, 320–440 pt и iPad, крупный Dynamic Type, VoiceOver.

## Ссылки
https://developer.apple.com/documentation/technologyoverviews/adopting-liquid-glass
https://developer.apple.com/documentation/swiftui/enhancing-your-app-content-with-tab-navigation
https://developer.apple.com/videos/play/wwdc2025/323/
https://developer.apple.com/documentation/swiftui/navigationstack
https://developer.apple.com/documentation/swiftui/scrollposition
https://developer.apple.com/design/human-interface-guidelines/accessibility
