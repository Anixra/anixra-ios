# 06. Социальная лента, каналы, профиль и друзья

## SOC — настоящая лента, а не заглушка
Android 26–28: Моя лента / Свежее / управление каналами (звезда), горизонтальные авторы, публикации, подписка, написать. Переименовать UI «Сообщество» в «Лента», сохранив AppTab.community как внутренний ID для совместимости deep links. В DOCS_API §14 GET feed/latest требует token; HTTP 200 + code 401 — не пустой список. Отдельно проверить с разрешённым тестовым аккаунтом: фактический ответ, автор, channel, cursor, permissions, body version. У пользователя уже наблюдалась пустая лента даже при входе: проверить передачу токена, доменный код, DTO, фильтрацию lossy decoder, смену сессии, зеркало; не предполагать, что все проблемы вызваны guest mode. Ошибку авторизованного запроса не заменять «Пока тихо». Не запрашивать токен в чате.

Состояния root:
- guest: объяснение и вход, QR; остальные табы доступны;
- signed-in initial loading, cached/refresh, empty (успешный ответ с 0), failed/retry, forbidden;
- my feed, fresh, managed channels — отдельные snapshots и scroll positions;
- `feed/latest`, `feed/latest/all/{page}`, `feed/all/{page}` присутствуют в документации; подтвердить назначение и пагинацию, не угадывать соответствие табам.

```
[Anixra              ⚙  🔔  аватар]
[Моя лента] [Свежее] [Мои каналы]
[Последнее ⌄]                     [Все]
[аватар] [аватар] [аватар] ...
[автор / дата]          [Подписаться] [•••]
[заголовок / текст / медиа / ссылки]
[голоса] [комментарии] [репост] [ещё]
[Написать] (toolbar или компактное действие, без перекрытия таб-бара)
```
Не повторять двойной круг профиля: применить общий Toolbar из 02. Авторы/каналы в горизонтальном rail по фактическому ответу; красная точка только при серверном unread state, не придумывать stories. Сортировка и «Все» — проверить. Список `LazyVStack`, изображения ограничены шириной контейнера, layout стабильный при загрузке, сохранение anchor. Article detail открывается по ID; поддержать раскрытие длинных текстов без потери scroll.

### Блочный документ публикации
В документации `payload = {version, blocks[], time, block_count, is_collapse_available, is_expand_available}`. Возможные типы из APK: header, paragraph, media, quote, list, embed, delimiter, unsupported. Точные discriminator и shape должны быть подтверждены fixture с токеном; не использовать эвристику сбора всех строк JSON как конечный renderer. Определить typed DTO → presentation mapping. Не считать label / caption ссылкой. Сохранять порядок и ID блоков.
```swift
enum ArticleBlockPresentation {
    case heading(String)
    case paragraph(AttributedString)
    case media([MediaPresentation])
    case quote(String)
    case list([String])
    case embed(EmbedPresentation)
    case delimiter
    case unsupported(label: String)
}
// На уровне View: ForEach(document.blocks) { block in ArticleBlockView(block: block) }
// На уровне decoding: неизвестный block не ломает весь Article, но остаётся visible fallback.
```
Безопасное представление rich text: whitelist допустимой разметки, не запускать HTML/JS из post, URL только разрешённой схемы; media через Nuke с placeholders; неизвестный embed — безопасная ссылка/недоступно, не открывать автоматически. Tap на release link → AppRoute.release, author → profile/channel, внешние ссылки явно. Accessibility для изображений/ссылок. Ограничить размеры/длину payload, лениво загружать media, не терять post при одном испорченном блоке. Не загружать подозрительные произвольные файлы.

### Каналы, подписки и публикации
Сначала read: свежие/персональные посты, author/channel page, список подписок, managed channels. Затем подтверждённые операции: subscribe/unsubscribe, votes, repost/share, комментарии (общий модуль 05), report/block, создать канал, edit settings/privacy, publish/edit/delete post с ролями владельца. Точные методы, поля и форматы загрузки изображений — research gate 01; не изобретать. Для управляемых каналов empty state «Создать канал». Editor: draft в локальном scoped storage, header/paragraph/media/link/quote/list в пределах поддерживаемых блоков; PhotosPicker с минимальным разрешением, upload progress/cancel/error, удаление выбранных вложений, preview перед submit, не отправлять дважды. Отдельный выбор автора (личный профиль/канал) при доступных правах. Не сохранять токен в draft. Изменение follow/vote — optimistic с rollback; отправка/удаление — explicit, при timeout проверить сервер до retry. Запретить write если права отсутствуют, уважать block/private/moderation. Если App Store — проверить актуальные UGC guidelines и действующий механизм report/block/support, не выпускать социальный модуль без необходимой модерации.

## PRF — профиль
Android 23–25: banner, avatar на границе, online, login, значки/уровень, дата регистрации, bio, друзья, edit, вкладки, распределение списков, просмотренные серии, время, интересы, динамика, recent, посты. Полная переработка текущей сетки счётчиков, при этом реальная статистика. В профиле settings не подменяют социальные функции.
```
[баннер с плавным переходом в фон] [назад / поиск]
            [аватар 88–96 pt + online]
       [ник + подтверждённые значки]
        [дата регистрации / описание]
             [аватары друзей / count]
[Редактировать профиль] [•••]    или [Дружба / Подписка / •••]
[Статистика] [Оценки] [Коллекции] [другие вкладки]
[В списках: total и сегментная полоса + легенда]
[Серий просмотрено] [Время просмотра]
[Жанры / аудитории / тематики]
[Динамика просмотра: реальные дневные counts]
[Недавно просмотрено: компактная карусель]
[Все списки]
[Публикации / Написать]
```
Banner ориентир 160–210 pt, avatar 88–96, ring только декоративная часть профиля (не toolbar), overlap через ZStack/overlay с зарезервированной высотой; не делать отдельную гигантскую пустоту. Собственная страница и чужая используют общие компоненты с permission policy. Если реальный banner отсутствует, существующий градиент/размытый аватар; не подменять чужое изображение. Текст переносится, аватар fallback при отсутствии. Не выводить приватные поля. `is_counts_hidden`, `is_private`, `is_my_profile` учитываются до рендера; отсутствие counts ≠ 0. `ProfileDetail` из DOCS_API уже содержит counts, badges_preview, friends_preview, collections_preview, history, preferred_genres/audiences/themes. Эти массивы — превью, полный экран грузится отдельно. Общее время и график динамики — только из подтверждённых полей/статистического endpoint; не умножать все серии на 24 мин. Если сервер даёт оценочное время, обозначить ~. Не вычислять чужую активность из локальной истории.
```swift
struct ProfileSectionKey: Hashable { let profileID: Int; let tab: ProfileTab }
// ProfileViewModel хранится по ID; self permissions приходят от API.
// Header не исчезает при загрузке очередной вкладки.
```
Сегменты статусов использовать те же цвета/labels, что в 04. Swift Charts BarMark для фактических дат, доступная таблица/VoiceOver; 0 подписывается 0, не рисовать фиктивный столбец. Recent rail с реальной серией, если в API нет номера — не угадывать. Полные списки, favorites, ratings, collections, badges, friends, videos, posts — подтвердить наличие и endpoints по карте APK. Настройка/закрепление вкладок профиля (видно на Android) — исследовать storage и семантику; если это серверная настройка, не выдавать локальный вариант за синхронизируемый. Меню own profile: редактирование, приватность, account settings, share; other profile: запрос дружбы/принятие/отклонение/удаление, block/report, share по правам; подписку отличать от дружбы. Поиск пользователей ведёт в профиль. Гость может видеть публичный профиль по API, собственный guest profile показывает понятный вход и локальную библиотеку.

### Редактирование и социальные связи
Проверить поля login/display status, bio/avatar/banner, настройки приватности, список друзей и заявки, подписки и каналы. Состояние edit draft отдельно, валидировать длины/файлы по серверу, PhotosPicker для аватара, preview и подтверждение, обновление SessionStore и toolbar после success. Не позволять редактировать чужой профиль. FriendsView — пагинация и разные статусы запроса, handle conflict, retry. На logout не оставлять профиль старого аккаунта в toolbar или snapshot. Не открывать чужие приватные данные через запасные маршруты.

## Приёмка
SOC01 — guest 401 показывает вход, signed-in 200/code=0 показывает реальные посты, 401/403/timeout не маскируются. SOC02 — my/fresh, страницы, author route, длинный текст, медиа, ссылки, неизвестный блок. SOC03 — follow, vote, comments, publish, channels, own permissions; реальные мутации на разрешённом тестовом аккаунте. PRF01 — сравнить header и статистику с 23–25, theme, dynamic type, privacy. PRF02 — профиль чужого/своего/guest, табы и полнота списков. PRF03 — edit, friends, badges, profile refresh, logout без утечки. Непроверенные API блокируют отметку done, а не дают пустую заглушку.

## Ссылки
https://github.com/Anixra/anixra-ios/blob/main/DOCS_API.md
https://github.com/Anixra/anixra-ios/blob/main/FEATURES_11BETA.md
https://developer.apple.com/documentation/swiftui/photospicker
https://developer.apple.com/documentation/charts
https://developer.apple.com/documentation/foundation/attributedstring
https://developer.apple.com/app-store/review/guidelines/
