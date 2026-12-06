# Engineering Notes — База знаний и найденных граблей Anixra (iOS 26 / Swift 6 / Anixart 11 BETA 3)

Этот документ фиксирует все важные технические особенности, баги с реального устройства и проверенные решения, найденные в ходе разработки Anixra. Перед изменением соответствующих подсистем обязательно сверяться с этим списком.

---

## 1. iOS 26 Liquid Glass, `TabView` и `NavigationStack`

### 1.1. `TabView(.page)` поверх корневого `ScrollView` ломает Liquid Glass (`e0dd9b1` → фикс `380d2cd`)
- **Симптом:** на экране Ленты под верхней плавающей панелью и под нижним системным доком появилась непрозрачная чёрная полоса, заголовок перестал быть матовым/прозрачным при скролле, а панель потеряла стеклянные анимации.
- **Причина:** обёртка корневого `ScrollView` в `TabView(.page)` внутри `NavigationStack` перехватывает scroll-edge tracking у UIKit/SwiftUI — `UINavigationBar` и `UITabBar` больше не видят скроллируемый контент под собой.
- **Решение:** корневой `ScrollView` всегда должен быть прямым корнем экрана. Переключение вкладок свайпом делать поверх `ScrollView` (аккуратным горизонтальным `DragGesture` / распознавателем с порогом и приоритетом вертикального скролла) без `TabView(.page)` и без непрозрачного `LinearGradient(..., systemBackground)` под плавающей Liquid Glass пилюлей.

### 1.2. Deadlock (полное зависание приложения) при `.searchable(...)` на пушащемся экране (`ae4d4a7`)
- **Симптом:** нажатие «Друзья и заявки» в Профиле ничего не открывало и намертво вешало всё приложение.
- **Причина:** в iOS 26, когда корневой `TabView` использует `Tab(role: .search)`, пуш дочернего экрана с `.searchable(...)` в `NavigationStack` другой вкладки (особенно при видимом tab bar) вызывает deadlock в системном координаторе перехода между `Tab(role: .search)` и `UISearchController`.
- **Решение:** НЕ вешать `.searchable(...)` на пушащиеся дочерние экраны (`ProfileFriendsView`, `ProfileCollectionsView` и т.п.). Использовать встроенную капсулу поиска (`HStack` + `TextField` + кнопка очистки) прямо внутри `ScrollView` + `.toolbarVisibility(.hidden, for: .tabBar)` и прямой `environment.router.push(...)`.

### 1.3. `.confirmationDialog` на корневом `ScrollView` в iOS 26 (`ae4d4a7`, `411c9d7`)
- **Симптом:** при нажатии на аватар профиля или корзину очистки истории в тулбаре вылезал огромный странный Liquid Glass пузырёк со стрелкой, растущей из центра экрана, с красными/акцентными кнопками.
- **Причина:** в iOS 26 `.confirmationDialog` превратился в поповер, привязанный к view, на котором он висит. Если повесить его на корневой `ScrollView`, якорем становится центр экрана.
- **Решение:**
  - Для меню действий конкретного элемента (аватар, обложка, карточка) — оборачивать сам элемент в нативный `Menu { ... } label: { ... }` (открывается аккуратно рядом с элементом с SF Symbols).
  - Для подтверждения деструктивных действий (очистка локальной истории и т.д.) — использовать системный `.alert`.

### 1.4. `.containerRelativeFrame(.horizontal)` + `.padding(.horizontal, 16)` (`ae4d4a7`)
- **Симптом:** горизонтальный перелив контента, смещение постов влево, сломанные края карточек.
- **Причина:** `.containerRelativeFrame(.horizontal)` задаёт ширину = ширине экрана; внешний `.padding(.horizontal, 16)` добавляет ещё `32pt`, из-за чего содержимое `ScrollView` становится шире экрана.
- **Решение:** либо ставить `.padding(.horizontal, 16)` **внутри** `.containerRelativeFrame(.horizontal)`, либо использовать обычное `.padding(.horizontal, 16)` на `LazyVStack` без `.containerRelativeFrame(.horizontal)`. Для центрирования блоков внутри `ScrollView` гарантировать `frame(minWidth: 0, maxWidth: .infinity)`.

### 1.5. Кнопка «Ещё случайный» в системном доке (`9d0b35f`)
- **Решение:** в `AnixraApp.swift` используется iOS 26.1+ `.tabViewBottomAccessory(isEnabled:)` + `@Environment(\.tabViewBottomAccessoryPlacement)`. В обычном состоянии (`.expanded`) это нативная стеклянная панель над доком, а при сворачивании дока при скролле (`.inline`) она автоматически перетекает в зазор между двумя боковыми кнопками. На iOS 26.0 предусмотрен fallback `.buttonStyle(.glassProminent)`. При этом `AppRoute.randomRelease` возвращает `keepsTabBarVisible = true`.

### 1.6. Центрирование карусели «Интересное» в Обзоре (`fb9f806`)
- **Симптом:** при автопрокрутке карточки прилипали то к левому, то к правому краю, а при ручном свайпе — к левому.
- **Причина:** асимметричные отступы и `scrollTargetBehavior` без явного `anchor: .center`.
- **Решение (`InterestingCarouselView`):** симметричные горизонтальные поля (`24pt`), фиксированная ширина карточки `width - 48`, `.scrollPosition(id: $activeID, anchor: .center)` и `.scrollTargetBehavior(.viewAligned(limitBehavior: .always))`.

---

## 2. Медиа, Лайтбокс, PhotoKit и Swift 6 Concurrency

### 2.1. Краш при сохранении фото в PhotoKit в Swift 6 (`380d2cd` → фикс `1112119`)
- **Симптом:** приложение вылетало при нажатии «Сохранить» в лайтбоксе и контекстном меню фото.
- **Причина:** вызов `PHPhotoLibrary.shared().performChanges` из `@MainActor`-типа нарушает строгую проверку очередей Swift 6 (`_dispatch_assert_queue_fail`), плюс отсутствовал ключ `NSPhotoLibraryUsageDescription` (кроме `NSPhotoLibraryAddUsageDescription`).
- **Решение:** `ImageDownloadHelper` в `AnixraHaptics.swift` сделан строго `nonisolated`; в `project.yml` прописаны оба ключа (`NSPhotoLibraryAddUsageDescription` и `NSPhotoLibraryUsageDescription`).

### 2.2. Растягивание фото и блокировка свайпов в `MediaLightboxView` (`e0dd9b1` → `380d2cd` → `1112119` → `eb388a2`)
- **Грабли 1 (растягивание):** `LazyImage` с `.scaledToFill()` в `ZStack` без ограничивающего контейнера раздувал геометрию под исходный размер битмапа, и фото «уплывало» с огромным зумом. **Фикс:** для фона использовать `Color.black.overlay { ... }.clipped()`, для основного фото — `.scaledToFit()` внутри явного `GeometryReader` / `frame`.
- **Грабли 2 (не листалось свайпом):** SwiftUI `DragGesture` на корневом контейнере перехватывал горизонтальные свайпы у `TabView(.page)`. **Фикс:** горизонтальное листание отдано нативному `TabView(.page)`, а для свайпа вниз (закрытие лайтбокса) сделан UIKit-мост, который проходит по responder chain до `UIViewController.view` и вешает `UIPanGestureRecognizer` с фильтром вертикального направления (`abs(vy) > abs(vx)`), не мешая ни горизонтальному пейджингу, ни pinch-to-zoom.

### 2.3. Переполнение Swift Type-Checker на Xcode 26 (`6541b82` → фикс `8f79a6e`)
- **Симптом:** `the compiler is unable to type-check this expression in reasonable time` на `ProfileView.body`.
- **Причина:** 18 модификаторов подряд (`.confirmationDialog`, `.photosPicker`, `.onChange`, `.sheet`, `.alert`, `.fullScreenCover`) в одном `body`.
- **Решение:** дробить `body` на 2–3 компактных `private var` (`baseScrollView`, `profileWithDialogs`, `body`) и выносить сложные секции (`heroHeader`) в мелкие `private func`.

---

## 3. Тактильная отдача (Taptic Engine — `AnixraHaptics.swift`)

- **Находка:** дефолтный `UIImpactFeedbackGenerator(style: .light)` / `.sensoryFeedback(.selection)` на iPhone ощущается слишком слабо и в системном доке не ловит перетаскивание «пузырька» (liquid glass pill drag) и повторный тап по уже открытой вкладке.
- **Решение (`AnixraHaptics.swift`, `AnixraApp.swift` — `eb388a2`, `fb9f806`):**
  - Создан семантический словарь откликов с усиленной интенсивностью и предпрогревом генераторов (`dockTouchDown`, `dockBubbleSlide`, `dockRetap(isAtRoot:)`, `dockTab(isSearch:)`, `dockRandomRoll`, `tabSwitch`, `voteUp`, `voteDown`, `voteClear`, `bookmark`, `starRating(_:)`, `watchStart`, `playerAction`, `lightboxThreshold`, `success`, `error`).
  - В `DockHapticsBridge` подключён прозрачный UIKit-перехватчик жестов на `UITabBar` (без приватных API и без изменения внешнего вида), который даёт чёткий отклик при касании, скольжении пузырька по вкладкам и ретапе по активной вкладке (с возвратом в корень стека).

---

## 4. API Anixart 11 BETA 3 и особенности Android APK (`_refs/apk_src`)

### 4.1. Jackson `@JsonIdentityInfo` — целочисленные back-references (`48f2bd0`)
- **Симптом:** «сервер вернул неизвестный ответ» при выборе другой озвучки (например, AniLiberty) или источника.
- **Причина:** бэкенд Anixart сериализует повторяющиеся объекты (`type`, `channel`, `source`) через Jackson `@JsonIdentityInfo` — первый раз приходит полный JSON-объект, а второй раз просто число (например `"type": 2` или `"channel": 55`).
- **Решение:** кастомные `init(from:)` в `VideoSource`, `SourcesResponse`, `CommunityArticle` и т.д. должны уметь декодировать как объект, так и `Int` back-reference (и подставлять резолвленный объект из кэша текущего ответа).

### 4.2. Смешанный camelCase и snake_case в живых ответах API
- `episode_last_update` в `GET /release/{id}` содержит смешанные ключи: `last_episode_update_date` (snake_case), но **`lastEpisodeTypeUpdateName`** (camelCase — проверено live на `release/20817`).
- `SearchRequest` требует camelCase **`searchBy`**, а глобальный поиск по ленте/хэштегам идёт через **`POST search/feed/{page}`** (а не `search/articles/{page}` с `channel_id=0`).
- `GET /release/{id}` использует `my_vote` (основной ключ) и `your_vote` (legacy fallback).

### 4.3. Плеер, экстракторы и умный автовыбор (`48f2bd0`, `f1b752b`, `9d0b35f`)
- **Экстракторы:** кроме `KodikExtractor`, `AniLibertyExtractor` и `Sibnet`, добавлены нативные `AllVideoExtractor` (CVH) и `VKVideoExtractor`, а также многоступенчатый Kodik-first fallback с тостом уведомления (`notice` + `scheduleNoticeDismiss()`).
- **Доступ к просмотру:** 5 состояний `AnimeRelease.WatchAccess` (доступно / заблокировано / отключено / внешние площадки / нет серий) — никогда не показывать сломанный плеер там, где контент ограничен; открывать «Где посмотреть» (`GET release/streaming/platform/{id}`).
- **Автовыбор озвучки и плеера (`PlaybackSelectionPolicy`):**
  - Если у тайтла есть история просмотра — восстанавливается последняя озвучка/источник (per-release память в `PlaybackPreferences`).
  - Если тайтл не смотрели: сортировка по убыванию количества серий (`episodesCount`); при равенстве для источников — `Kodik → Liberty/AniLibria → Sibnet → VK`, для озвучек — по просмотрам.
  - **Субтитры всегда имеют самый низкий приоритет** (даже если серий больше!) и визуально отделяются в секцию «Субтитры» в `ReleaseEpisodesSheet` и `DubberPanel`.
- **Важно:** `PlaybackCoordinator.present` принимает `preferredEpisode: Int?` (номер/позицию серии), а не `Episode?`; у `AnimeRelease` проверяется локальная история в `LocalLibraryStore`, а не несуществующий `lastViewTimestamp` (`869a2b1`).

### 4.4. Сообщество, лента и редактор Editor.js (`568a79c`)
- **Контент-сервер редактора:** загрузка фото идёт на `POST https://editor.anixsekai.com/content/upload` (multipart `"file"`), embed-превью — на `GET https://editor.anixsekai.com/embed/{youtube|link}?url=...` с `Authorization: Bearer <media_upload_token>`, полученным из `GET /channel/{channelId}/editor/available`.
- **Коллажи:** ровно 5 вариантов `ArticleMediaGridVariant` (`single`, `twoStacked`, `twoRow`, `threeBigTop`, `threeBigLeft`) по соотношению сторон фото (как в APK `ArticleMediaLayout`).
- **Точка непрочитанного в «Моей ленте»:** вычисляется клиентски (`ChannelLastSeenStore`): `last_article_date > lastSeen && (now - last_article_date) < 172800` (48 ч).
- **Код `13` при создании поста:** требуется улучшить профиль (создать личный блог через `POST /channel/blog/create`).

### 4.5. Профиль 3.0 (`6541b82`)
- **Обложка и блог:** `Profile.java` НЕ содержит `cover` и `is_blog` — они приходят из `GET /channel/blog/{profileId}`, который всегда грузится параллельно с `GET /profile/{id}`.
- **Точная формула `friend_status` (`ProfileFriendRelation.resolve`):**
  - `2` = друг;
  - `0` = младший ID отправил старшему;
  - `1` = старший ID отправил младшему;
  - входящая заявка ⇔ `(status == 1 && myID < targetID) || (status == 0 && myID >= targetID)`.
- **Эндпоинты заявок:** `GET /profile/friend/request/send/{id}` используется И для отправки, И для принятия входящей (коды `0/2/3` = успех, `4..9` = конкретные ошибки); `hide/{id}` отклоняет входящую; `remove/{id}` отменяет исходящую или удаляет из друзей.
- **Витрина (`pinned_section_id: 0..5`):** `0=Статистика, 1=Оценки, 2=Коллекции, 3=Комментарии, 4=Видео, 5=Значки`. Приватность на чужом профиле: `is_stats_hidden` скрывает `0, 1`; `is_counts_hidden` скрывает `2, 3, 4`; `5` (Значки) виден всегда.
- **Значки и роли:** `POST profile/preference/badge/showcase/pin/{id}` (код `3` = лимит 3 значка); `GET achievement/preview/{code}` (без токена) + `GET achievement/get/{code}?badge_id=`; `ProfileRoleMember` декодирует и обёртку `{id, profile}`, и плоский объект профиля.

---

## 5. Среда разработки (Windows PowerShell 5.1 → GitHub Actions macOS CI)

- На локальной машине Windows используется **PowerShell 5.1** (не `pwsh` и не bash):
  - НЕ использовать `&&` / `||` — использовать `;` и проверять `$LASTEXITCODE`.
  - Для рекурсивного поиска по Swift-файлам использовать `Get-ChildItem -Path Anixra, AnixraTests -Recurse -Filter *.swift | Select-String ...` (в PS 5.1 `Select-String -Path Anixra\**\*.swift` НЕ рекурсивен!).
- После каждого `git push origin main` запускать фоновый сторож `gh run watch` по `git rev-parse HEAD` с `NotificationTimeoutSeconds: 420–480`. При падении вытаскивать ошибки через `gh run view <id> --log-failed | Select-String -Pattern "error:|FAILED"`.
