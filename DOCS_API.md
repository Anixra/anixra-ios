# Anixart API — проверенный контракт 11 BETA 3

Документ основан на `resources/AndroidManifest.xml` и исходниках JADX приложенного APK, открытых AnixDart/AnixartJS/AniX и guest-запросах от 26.11.2026. Непроверенные возможности не включены в реализацию.

## 1. Версия, транспорт и заголовки

- APK: `versionName = 11 BETA 3`, `versionCode = 26111702`.
- Основной API: `https://api-s.anixsekai.com/` (`StartPresenter`, `ConstantNetFetcher`, расшифрованная настройка Retrofit).
- Резервный URL, полученный живым `/config/urls`: `https://api.anixsekai.com/`.
- Формат User-Agent из `DaggerApp_HiltComponents…`:
  `AnixartApp/11 BETA 3-26111702 (Android %s; SDK %s; %s; %s %s; %s)`.
- Anixra отправляет синтетический, неперсональный экземпляр этого формата с Android 15 / SDK 35 / arm64-v8a / emulator. Живые guest-запросы с ним вернули HTTP 200.
- `Accept: application/json`; JSON POST: `Content-Type: application/json; charset=UTF-8`; auth: `application/x-www-form-urlencoded`.
- Авторизация: `?token=…`. Это не Bearer token. Отсутствие token — штатный guest mode.
- `API-Version: v2` точно требуется для `search/releases/*` и `related/*`. Не добавляется глобально.
- APK добавляет `Sign`, `X-Media-Session`, `X-Codec-Profile`. `Sign` использует Android package signature и SDK; iOS-подпись Android APK не существует. Все перечисленные ниже guest-чтения прошли без этих заголовков, поэтому Anixra их не подделывает.
- Таймауты APK: 10 секунд на API; iOS использует 20 секунд для устойчивости сети.

### Динамические зеркала

При старте и из Settings вызывается `/config/urls`. Сохраняются только HTTPS URL с хостом `anixsekai.com` или его поддоменом. При transport error/5xx клиент перебирает текущий и резервные адреса. Ошибка доменного API (`code != 0`) не вызывает перебор.

## 2. Конфигурация

| Метод | Путь и query | Ответ / применение |
|---|---|---|
| GET | `/config/urls?version_code=26111702&is_beta=true` | `api_urls: [String]`, `should_use_mirror_urls`, `*_auth_available`, `consent_required`; live HTTP 200 |
| GET | `/config/toggles?version_code=26111702&is_beta=true&is_api_alt=false` | feature toggles, `kodikVideoLinksUrl`, URL плеера и API; live HTTP 200 |
| GET | `/config/anixplayer` | конфиг отдельного AnixPlayer; в MVP не нужен |

`/config/toggles` может дополнительно принимать `token`. Поля ответа не типизируются жёстко: сервер может добавлять toggles.

## 3. Каталог, поиск и фильтры

### `POST /filter/{page}?extended_mode=true`

Страницы начинаются с 0, по 25 элементов в проверенном ответе. JSON body (`null` допустимы):

```json
{
  "country": null, "category_id": null,
  "genres": [], "genres_mode": null, "is_genres_exclude_mode_enabled": false,
  "profile_list_exclusions": [], "types": [], "studio": null,
  "source": null, "start_year": null, "end_year": null, "season": null,
  "episodes_from": null, "episodes_to": null,
  "episode_duration_from": null, "episode_duration_to": null,
  "status_id": null, "age_ratings": [], "sort": 0
}
```

- `status_id`: `1` завершён, `2` онгоинг, `3` анонс; `null` + `sort=0` — последние обновления.
- `types`: ID озвучек из `/type/all`.
- `category_id`: `1` сериал, `2` фильм, `3` OVA, `4` дорама.
- `sort`: `0` дата обновления desc, `1` рейтинг desc, `2` год desc, `3` популярность desc, `4…7` соответствующие asc-варианты.
- `season`: `1` зима, `2` весна, `3` лето, `4` осень.
- Возрастные рейтинги: `1…5` = `0+/6+/12+/16+/18+`.

Ответ: `{code, content: [Release], total_count, total_page_count, current_page}`. Live `filter/0`, фильтры status 1/2/3: HTTP 200, `code=0`.

Живая особенность зеркала (проверено 26.11.2026): страницы 0, 1 и 2 отдают по 25 разных релизов, но `total_count=25`, `total_page_count=0`, `current_page=0` на каждой. Поэтому клиент не доверяет счётчикам: конец ленты — короткая/пустая страница или страница без новых id; `total_page_count` учитывается только при значении > 0. Запросы последовательные, страницы с 0, дубликаты по `id` отбрасываются. Всплеск запросов может дать HTTP 400 от edge: клиент делает паузу 700 мс и один повтор.

### Поиск

`POST /search/releases/{page}` с `API-Version: v2`:

```json
{"query":"Frieren","searchBy":0}
```

Ответ 11 BETA 3: `{code, related, releases: [Release]}` — не `content`. Live HTTP 200, `code=0` (проверено повторно 05.12.2026: Jackson/AnixDart используют camelCase `searchBy`).

Дополнительные эндпоинты поиска (проверены live гостем 05.12.2026 на `api-s.anixsekai.com`, HTTP 200, `code=0`):

- `POST /search/collections/{page}` — тело `{"query": "...", "searchBy": 0}` → `Page<ProfileCollection>` (`code, content, total_count, total_page_count, current_page`).
- `POST /search/profiles/{page}` — тело `{"query": "...", "searchBy": 0}` → `Page<ProfileSnippet>`.
- `POST /search/channels/{page}` — тело `ChannelsSearchRequest {query, permission?, is_blog?, is_subscribed?}` → `Page<FeedChannel>`.
- `POST /search/feed/{page}` — глобальный поиск по ленте, каналам, блогам и `#хэштегам` (`FeedSearchPresenter`), тело `{"query": "...", "searchBy": 0|1}` → `FeedSearchResponse {code, tags: Page<String>?, channels: Page<FeedChannel>?, blogs: Page<FeedChannel>?, articles: Page<CommunityArticle>?}`. Работает в гостевом режиме (`code=0`).
- `POST /search/articles/{page}` — поиск записей **строго внутри конкретного канала** (`ArticlesSearchRequest {channel_id, query}`); при `channel_id=0` возвращает пустой массив, поэтому для глобального поиска постов используется `/search/feed/{page}`, а `/search/articles/{page}` — на странице канала.
- `POST /search/profileCollections/{p_id}/{page}` и `POST /search/profile/friends/{p_id}/{page}` — контекстный поиск по коллекциям и друзьям профиля.

Совместная серверная фильтрация text+filter не подтверждена: `/search/releases` получает только `query`/`searchBy`. В Anixra применение фильтра явно очищает текст, сбрасывает область поиска на релизы и открывает `/filter/0`. Размер страницы текстового поиска не подтверждён, поэтому конец определяется пустой страницей или отсутствием новых id; клиент не предполагает фиксированные 20 результатов.

### Прочее

- `GET /type/all` — `{code, types: [Dubber]}`; справочник озвучек для фильтра. Некоторые `icon` и `workers` равны `null`.
- `GET /schedule` — `{code, monday: [Release], … sunday: [Release]}`; live HTTP 200.
- `GET /related/{relatedId}/{page}` — pageable Release, token опционален, `API-Version: v2`.

## 4. Релиз

`GET /release/{id}?extended_mode=true&details=true` (+ опциональный token). Ответ `{code, release: Release}`. Live release 20927: HTTP 200, `code=0`.

Используемые поля Release:

- `id`, `poster`, `image`, `title_ru`, `title_original`, `title_alt`;
- `year` (строка или null), `country`, `genres` (строка через запятую), `studio`, `source`, `author`, `director`, `description`, `note`;
- `category: {id,name}`, `status: {id,name}|null`, `status_id`, `season`, `broadcast`, `duration`;
- `rating`, `grade`, `vote_count`, `favorites_count`, `watching_count`;
- `episodes_total`, `episodes_released` (nullable), `release_date`, `episode_last_update`;
- `screenshot_images`, `screenshot_animations`, `related`, `related_releases`, `recommended_releases`;
- `is_play_disabled`, `is_view_blocked`, `is_adult`, `is_deleted`, `profile_list_status`.

Модели iOS применяют безопасные defaults к отсутствующим count/bool/array-полям и nullable к реально nullable полям. Вложенные Release в Episode/Related могут иметь неполный набор и дублирующиеся `@id`; `@id` Jackson игнорируется, domain id = `id`.

Вариант `GET /release/{id}?details=false&extended_mode=true` существует, но MVP использует полный detail.

## 5. Цепочка эпизодов

1. `GET /episode/{releaseId}` (+ token) → `{code, types: [Dubber]}` — студии озвучки.
2. `GET /episode/{releaseId}/{typeId}` → `{code, sources: [Source]}` — источники выбранной озвучки.
3. `GET /episode/{releaseId}/{typeId}/{sourceId}?sort=0` (+ token) → `{code, episodes: [Episode]}`.
4. `GET /episode/target/{releaseId}/{sourceId}/{position}` → `{code, episode: Episode}` — свежая подписанная ссылка. Для download есть `?download=true`, iOS streaming его не использует.

Проверено live: release `20927` → type `93` FumoDub → source `113` Kodik → episode 1 → kodikres HLS 360/480/720. Второй живой набор: release `20817` → 12 озвучек; type `10` → source `10` Kodik → 10 серий; type `365` → sources `412` Kodik / `413` Liberty. `episode/target/20817/10/1` отдаёт свежую подписанную ссылку; Kodik-манифест `orange.cloud2.solodcdn.com` скачивается с browser UA + Referer (HTTP 200).

Клиент делает каждый шаг отдельным состоянием с таймаутом и retry, а target-ссылку запрашивает заново при каждом запуске серии. Пустые массивы — явные empty-состояния; ошибка экстрактора не оставляет интерфейс в загрузке.

Anixra Player 2.0 проходит эту цепочку автоматически: сохранённая озвучка → её первый/сохранённый источник → серия из истории (или первая по `position`) → свежий `episode/target` → поток из экстрактора по сохранённому качеству. Смена озвучки, источника, серии или качества — транзакция: новый вариант сначала резолвится и готовится в AVPlayer, и только после `readyToPlay` становится выбранным; при ошибке возвращается прежний рабочий поток. Предпочтения хранятся стабильными id (`typeId`, `sourceId`, `quality`), подписанные ссылки не сохраняются. Панель качества показывает только те потоки, которые вернул экстрактор; «Auto» не синтезируется.

Dubber: `id,name,icon?,workers?,is_sub,channel_id?,episodes_count,view_count,pinned,quality`.
Source: `id,type: Dubber,name,episodes_count,quality,is_download_disabled?,download_speed_limit?`.
Episode: `releaseId/sourceId` **или** `release_id/source_id`, `position`, `name`, `url`, `iframe`, `addedDate` **или** `added_date`, `quality`, `is_filler`, `is_watched`, `playback_position?`; вложенные `release` и `source` необязательны для плеера.

### Серверные отметки (только после входа)

- `POST /episode/watch/{releaseId}/{sourceId}/{position}?token=…`;
- `POST /episode/unwatch/…` с position или без;
- `GET /history/{page}`, `GET /history/add/{releaseId}/{sourceId}/{position}`, `GET /history/delete/{releaseId}`.

В guest mode отметки и позиции хранятся только локально.

## 6. Закладки и профиль

- `GET /profile/list/all/{status}/{page}?token=…`;
- `GET /profile/list/add/{status}/{releaseId}?token=…`;
- `GET /profile/list/delete/{status}/{releaseId}?token=…`.
- Статусы: `1` Смотрю, `2` В планах, `3` Просмотрено, `4` Отложено, `5` Брошено. `0` встречается как пустой статус, но не является отдельной пользовательской вкладкой.

Все три вызова существуют в APK и AnixDart. Мутации вызываются только при наличии token; локальная коллекция работает всегда.

## 7. Авторизация

### Логин/пароль

`POST /auth/signIn`, form URL encoded: `login`, `password`. Успех: `{code:0, profile, profileToken:{id,token}}`. Пароль не сохраняется; token хранится в iOS Keychain.

### QR

Все запросы form URL encoded:

1. `POST /auth/qr/create` — `device`. Ответ включает `key`, `secret`, `pin`, `expires_in`, `poll_interval`.
2. Показать QR с `https://anixart-app.com/sign-in/qr?key={key}` (deep link `/sign-in/qr` подтверждён manifest; точная query формируется по AnixDart/UI QR, при отсутствии scanner на iOS также показывается key/PIN текстом).
3. Poll `POST /auth/qr/status` — `key`, `secret` с серверным `poll_interval`, без token.
4. Успешный status содержит `status`, `profile`, `profileToken`.

Проверено live: create → HTTP 200, `key`/`secret`/`pin`/`expires_in`/`poll_interval`; status до подтверждения → `{"code":0,"status":0}`; неверный `secret` → `{"code":2}`.

Коды `code` в status (enum APK `ProfileQrStatus`/`QrAuthError`):
- `status` 0 — ожидание, 1 — отсканирован, 2 — подтверждён.
- ошибки `code`: 2 — истёк, 3 — отклонён, 4 — слишком много попыток, 5 — неверный PIN, 6 — слишком много запросов.

`open/confirm/decline` — операции уже авторизованного устройства для подтверждения другого QR, в MVP не нужны. Ошибки и истечение QR прекращают polling.

## 8. Kodik — фактический алгоритм APK 11 BETA 3

Источники: `parser/kodik/KodikParser.java` + расшифровка LSParanoid, подтверждение `kodikres.com` HTTP 200.

1. Взять свежий `episode.url` из `/episode/target`.
2. Разделить по первому `d=`. Убрать последний символ левой части (`?` или `/`), заменить `https://` на `//`.
3. GET:
   `https://kodikres.com/api/video-links?p=56a768d08f43091901c44b54fe970049&link={left}&d={right}`.
   `p` — публичный client key из APK, не личный секрет. Query формируется без повторного кодирования подписанных полей.
4. Request headers: desktop Chrome User-Agent и browser Accept. APK parser default Chrome/86; player Chrome/96. Anixra использует Chrome/96 для extraction и playback.
5. Ответ: `links` → качество (`360`,`480`,`720`,`1080`) → `{Src,Type}` (legacy: массив `{src,type}`).
6. `//` дополняется `https:`. Для playback `:hls:hls.m3u8` заменяется на `:hls:manifest.m3u8`. Живой ответ уже содержит `manifest.m3u8`.
7. Legacy ветка AnixartJS: если src не URL и не `/`, сделать ROT18 только для ASCII-букв, затем Base64 decode. Это backward compatibility, не текущий live формат.
8. Playback headers: `User-Agent: Mozilla/5.0 … Chrome/96.0.4664.45 Safari/537.36`, `Referer: episode.url`; Cookie добавляется только если провайдер его вернул (Kodik не возвращает).

Пример реального src: `//cloud2.solodcdn.com/.../720.mp4:hls:manifest.m3u8`.

## 9. AniLiberty / AniLibria

Источники: `parser/anilibria/AniLibriaParser.java`, `parser/anilibria/entity/*`, AnixartJS.

1. Из episode URL извлечь query `id` (число) и `ep` (ordinal серии).
2. GET `https://anilibria.top/api/v1/anime/releases/{id}` с browser User-Agent.
3. В `episodes` найти `ordinal == ep`.
4. Вернуть непустые `hls_1080`, `hls_720`, `hls_480`; это прямые `.m3u8`.
5. `opening.start/stop` и `ending.start/stop` (seconds, nullable) сохраняются для skip opening; ending — для будущего UI.
6. Playback: desktop browser User-Agent, Referer = исходный episode URL.

APK называет класс AniLibriaParser, UI/API ветка 11 — AniLiberty. AnixartJS использует `aniliberty.top`; официальный APK 11 BETA 3 — `anilibria.top`, поэтому последний является основным в Anixra.

## 10. Web fallback

Для Sibnet, VK, RuTube, OK и неизвестных iframe нельзя выдумывать extractor. Anixra сохраняет исходный URL и предлагает открыть его в браузере. Прямые `https` `.m3u8`/`.mp4` могут быть переданы AVPlayer. Полноценные остальные extractor-алгоритмы — Backlog, не скрытая подмена WebView-плеером.

## 11. Проверенные fixture-файлы

Сырые ответы: `_refs/fixtures/` (gitignored). В test bundle включены уменьшенные, но не изменённые по схеме копии filter/detail/types/sources/episodes/config/schedule. Подписанный target с IP и query-секретами в репозиторий не копируется; extractor tests используют синтетический Kodik response по реальной схеме и публичный исходный URL.

## 12. Профиль

`GET profile/{id}` — работает гостем (HTTP 200, `code = 0`), токен опционален. Ответ:

- `profile` — объект, `is_my_profile` — bool.
- Поля профиля (snake_case): `id`, `login`, `avatar`, `status`, `rating_score`, `register_date`, `is_verified`, `is_sponsor`, `is_online`, `is_private`, `is_counts_hidden`.
- Счётчики: `watching_count`, `plan_count`, `completed_count`, `hold_on_count`, `dropped_count`, `favorite_count`, `collection_count`, `friend_count`, `comment_count`, `video_count`, `watched_episode_count`, `badge_count`.
- Коллекции внутри профиля: `badges_preview[]`, `friends_preview[]`, `collections_preview[]`, `history[]` (полные `Release`), `preferred_genres[]` / `preferred_audiences[]` / `preferred_themes[]` вида `{name, percentage}`.
- `badges_preview[]`: `id`, `name`, `description`, `rarity`, `image_url`, `image_small_url`, `image_preview_url` (PNG предпросмотр декодируется стабильнее WebP).
- `friends_preview[]`: `id`, `login`, `avatar`, `friend_count`, `is_online`, `is_verified`.
- `collections_preview[]`: `id`, `title`, `description`, `image`, `release_count`, `favorites_count`, `comment_count`, `creator`, `releases_preview[]`.

`GET profile/info` и `GET profile/social/{id}` гостем отвечают `code = 401`; свои настройки и соцсети не показываются без токена.

Живая проверка 26.11.2026: `profile/1` (официальный аккаунт, `is_counts_hidden = true`) и `profile/1599555` (обычный пользователь: 610 просмотрено, 8 значков, 3 друга, 3 коллекции, 5 тайтлов истории, жанры с процентами) — оба 200.

## 13. Обзор (Discover)

`GET discover/hub` — работает гостем (HTTP 200, `code = 0`), один запрос на весь экран:

- `watching[]` — 25 `Release`.
- `recommendations[]` — для гостя пустой; заполняется только с токеном.
- `discussing[]` — 5 `Release`.
- `interesting[]` — баннеры `{id, title, description, image, image_animation, type, action, is_hidden}`; `type = 1` кладёт id релиза в `action`.
- `collections[]` — 11 коллекций с `releases_preview[]`, `release_count`, `favorites_count`, `comment_count`, `creator`.
- `comments[]` — 10 последних комментариев: `{id, message, timestamp, profile, release}`, где `release` — полный объект релиза.
- `recommendations_page`, `collections_page`, `collections_page_count`.

Дополнительно проверено (живая проба 01.12.2026, тело `{}`):
- `POST discover/watching/1` — HTTP 200, 60 323 байта. `discover/watching/0`, `/2`, `/3` — 404: зеркало отдаёт только страницу 1, поэтому «показать ещё» не строится.
- `POST discover/recommendations/{page}` — 404 гостем (в APK — `code = 401`).

`feed/latest`, `feed/latest/all/{page}`, `feed/all/{page}` — HTTP 200 с телом `{"code": 401}` без токена: лента только для вошедшего аккаунта.

## 14. Лента сообщества

Контракт сверен с AnixDart `FeedApi` / `ChannelApi`, AnixartJS `feed.ts` / `channel.ts` и APK. Живая гостевая проба 03.12.2026 (тот же User-Agent, что в §1): все три ленточных эндпоинта вернули HTTP 200 и тело `{"code": 401}` — список статей гостю не отдаётся, поэтому в приложении это карточка входа, а не пустая лента.

Три разных эндпоинта, а не один:

- `GET feed/latest` — **не список**. В AnixDart это `LatestArticleResponse {code, articleId}`, в AnixartJS — `ILatestArticleResponse`; отдаёт только id самой свежей статьи.
- `GET feed/latest/all/{page}` — «Свежее»: `Page<Article>` (`code, content[], total_count, total_page_count, current_page`), страницы с 0.
- `GET feed/all/{page}` — «Моя лента»: `GET` с query `date` (всегда отправляется, по умолчанию `0`; AnixartJS: без `date` сервер возвращает пустой ответ) и необязательным `channel_id`. Ответ — тот же `Page<Article>`.

Поля записи (`Article`): `@id` и `id`, `channel` (обязателен), `author` (профильный сниппет `{id, login, avatar, ...}` или null), `repost_article` (объект, id или null), `payload`, `creation_date` и `last_update_date` (unix), `comment_count`, `repost_count`, `vote_count`, `vote`, `contains_repost_article`, `is_signed`, `is_pinned`, `is_muted`, `is_deleted`, `has_delete_enforcement`, `popular_comment`.

`payload` — версионированный документ `{version, blocks[], time, block_count, is_collapse_available, is_expand_available}`. Каждый блок — `{id, type, name, data}`, семь типов и точные формы `data`:

- `paragraph` — `{text, text_length}`;
- `header` — `{text, text_length, level}`;
- `quote` — `{text, caption, alignment, text_length, caption_length}`;
- `list` — `{style, items[], item_count}`, `style` — `ordered`/`unordered`;
- `media` — `{items: [{id, url, hash, width, height}], item_count}`;
- `embed` — `{url, hash, embed, width, height, image, title, service, site_name, description}`, `embed` может быть null для обычной ссылки;
- `delimiter` — `{}`.

AnixDart бросает `FormatException` на неизвестный тип блока. Клиент так не делает: неизвестный или битый блок остаётся видимым как `unsupported` и не ломает запись. Разметка из `text` (HTML вида `<b>`, `<a href>`) не исполняется и показывается простым текстом; `embed` не запускается сам — ссылка открывается только явным действием.

Каналы (только чтение, контракты из AnixDart `ChannelApi`):

- `GET channel/{id}` — `{code, channel, suggestion_count}`.
- `POST channel/all/{page}` — страница каналов.
- `GET channel/subscription/all/{page}` — подписки вошедшего аккаунта, страницы с 0.
- `POST channel/{id}/article/all/{page}` — статьи канала, POST без тела, страницы с 0.

Поля канала (`Channel`): `id`, `title`, `description`, `cover`, `avatar`, `permission`, `article_count`, `subscriber_count`, `creation_date`, `last_update_date`, `is_blog`, `is_commenting_enabled`, `is_article_suggestion_enabled`, `is_episode_channel_widget_enabled`, `is_linked_to_type`, `recent_article_count`, `is_verified`, `is_deleted`, `blog_profile_id`, `is_subscribed`, `is_muted`, `is_blocked`, `is_perm_blocked`, `is_creator`, `is_administrator_or_higher`, `channel_badge_name`, `channel_badge_url`, `avatar_animation`, `cover_animation`. Компактная форма в статье (`ChannelCompact`) несёт `id, title, description, cover, avatar, avatar_animation, cover_animation, is_blog, badge_name/channel_badge_name, badge_url/channel_badge_url, ...`; фикстуры присылают только `{id}`, поэтому остальные поля имеют значения по умолчанию.

Мутации каналов и статей — подписка/отписка (`POST channel/subscribe/{id}`, `/unsubscribe`), реакции, создание/редактирование/удаление записи, управление каналом — в приложении не реализованы: контракты live не проверены, тестового аккаунта нет (SOC03).

## 15. Озвучки

`GET type/all` — 402 озвучки; экран выбора строится лениво (`List`), а не 402 `Toggle` сразу.

## 16. Коллекции и случайный релиз

Проверено вживую 03.12.2026 (гость, тот же User-Agent, что в §1):

- `GET /collection/{id}` — `{code, collection, watching_count, plan_count, completed_count, hold_on_count, dropped_count}`. Коллекция 366143: `code=0`, `release_count=100`, `releases=[]`, `releases_preview` — 3 тайтла. Поля коллекции: `id`, `creator` (полный профиль), `title`, `description`, `image`, `is_private`, `is_deleted`, `is_favorite`, `comment_count`, `favorites_count`, `release_count`. Невалидный id (0, 999999999) — `code=2`.
- `GET /collection/{id}/releases/{page}` — `{code, content: [Release], total_count, total_page_count, current_page}`, страницы с 0, по 25. Коллекция 366143: страницы 0–3 — по 25 разных релизов, страница 4 — пустая; `total_count=100`, `total_page_count=0` (врёт, как у `/filter` §3). Конец — короткая/пустая страница или страница без новых id.
- `GET /collection/all/{page}?previous_page={prev}&where=1&sort={sort}` — полный каталог публичных коллекций (`CollectionListPresenter`, проверено вживую гостем 05.12.2026: HTTP 200, `code=0`, 25 коллекций на странице, `total_count=2489`). Значения `sort`: `3` популярные за сезон, `2` за год, `1` за всё время, `5` новые, `6` случайные (для `sort=6` стартовый `previous_page=-1`).
- `GET /release/random?extended_mode=true` — `{code, release}`; живая проба вернула `code=0`, релиз id 17231. В AnixDart есть также `/release/collection/{id}/random`, `/release/random/favorite` и `/release/random/profile/list/{profileId}/{status}` — вживую не проверялись.
- `country` в `/filter/0` фильтрует строго: запрос `country=Япония` вернул только Японию, `country=Китай` — только Китай (в обеих выборках `category_id=1`). Поэтому подленты «Аниме»/«Дунхуа» — это `country`, а не `category_id`.
- `genres_mode` по AnixDart: `0` — все жанры, `1` — любой из выбранных, `2` — исключить. Как оно соотносится с отдельным флагом `is_genres_exclude_mode_enabled` в теле `/filter`, вживую не проверялось — до проверки в UI не разводить.

## 17. Комментарии релиза (чтение)

Проверено вживую 03.12.2026 (гость, тот же User-Agent, что в §1):

- `GET /release/comment/all/{releaseId}/{page}?sort=1` — `{code, content, total_count, total_page_count, current_page}`, страницы с 0, по 25. Релиз 20927: `code=0`, `total_count=74`, страницы 0 и 1 — по 25 комментариев.
- Поля комментария: `id`, `profile`, `message`, `timestamp`, `type`, `vote`, `release`, `parent_comment_id`, `vote_count`, `likes_count`, `is_spoiler`, `is_edited`, `is_deleted`, `is_reply`, `reply_count`, `can_like`, `posted_at_episode`.
- `GET /release/comment/replies/{commentId}/{page}?sort=2` — та же форма страницы; для комментария 15381245 вернул 1 ответ.
- Запись (add/edit/delete/vote) гостем не проверялась и на чужом аккаунте не тестируется: CMT03 — NOT_TESTED до тестового аккаунта.

## 18. Профиль: друзья, значки, списки, коллекции, видео, динамика

Проверено вживую 03.12.2026 (гость, тот же User-Agent, что в §1), профиль 1599555:

- `GET /profile/friend/all/{id}/{page}` — `{code, content, total_count, total_page_count, current_page}`; страница 0 — 7 друзей, `total_count=7`. Поля друга: `id`, `login`, `avatar`, `friend_count`, `is_online`, `is_verified`, `is_sponsor`, `friend_status` (у всех 2), `badge_id/badge_name/badge_url/badge_type` (могут быть null).
- `GET /profile/{id}/badge/list` — `{code, sections[], recent[], showcased[], total_count}`; секции `{id, title, count, content[]}`, `total_count=36`. Значок несёт те же поля, что в фикстуре профиля, плюс `category {id, title}`, `is_owned`, `is_showcased`, `ownership_percentage`.
- `GET /profile/{id}/badge/list/{categoryId}/{page}` — страница значков секции: категория 1, страница 0 — 25 из `total_count=34`.
- `GET /profile/list/all/{profileId}/{status}/{page}` — чужие списки гостем: статус 1 — 17 релизов (`total_count=17`), статус 3 — 25 из 610. Статусы — те же 1–5, что у `BookmarkStatus`.
- `GET /collection/all/profile/{id}/{page}` — страница 0: 21 коллекция (`total_count=21`), форма совпадает с `ProfileCollection` (создатель — полный профиль, декодируется lossy).
- `GET /video/profile/{id}/{page}` — `code=0`, пустой список при `video_count=0`: эндпоинт рабочий, форма видео вживую не подтверждена.
- `profile` несёт также `watched_time` (200294, минуты: 8486 серий × ~24 мин), `watch_dynamics[]` — `{id, day, count, timestamp}`, 31 запись вразнобой по времени (клиент сортирует по `timestamp`), `subscription_count`, `friend_status` (гостю null).
- Не подтверждено: `GET /profile/vote/release/voted/{id}/{page}` гостю возвращает HTTP 200 с пустым телом (и с `?sort=0`) — экран оценок по нему не строится, PRF02 в этой части NOT_TESTED. `GET /profile/social/{id}` гостем — `{"code": 401}`, соцсети только с токеном.
- Мутации друзей (send/remove/hide/requests), редактирование профиля, приватность и showcase значков — только контракты AnixDart, вживую не проверены и на чужом аккаунте не тестируются: PRF03 — NOT_TESTED до тестового аккаунта.

## 19. Уведомления (чтение)

Гостевая проба 03.12.2026 (тот же User-Agent, что в §1) — все пути существуют: HTTP 200 и тело `{"code": 401}`. То есть 404 нет, нужен токен; ни один список гостем не читается. В приложении 401 на этих экранах — приглашение войти, а не пустой список.

| Путь | Что отдаёт (контракт AnixDart) |
|---|---|
| `GET /notification/count` | `{code, count}` |
| `GET /notification/all/{page}` | `Page<CommonProfileNotification>` — сводная лента |
| `GET /notification/episodes/{page}` | `Page<ProfileEpisodeNotification>` |
| `GET /notification/friends/{page}` | `Page<ProfileFriendNotification>` |
| `GET /notification/articles/{page}` | `Page<ProfileArticleNotification>` |
| `GET /notification/releaseComments/{page}` | `Page<ProfileCommentNotification<ReleaseCommentCompact>>` |
| `GET /notification/collectionComments/{page}` | `Page<ProfileCommentNotification<CollectionCommentCompact>>` |
| `GET /notification/article/comments/{page}` | `Page<ProfileCommentNotification<ArticleCommentCompact>>` |
| `GET /notification/related/release/{page}` | `Page<ProfileRelatedReleaseNotification>` |
| `GET /profile/preference/notification/my` | `{code, is_*_enabled…, status_preferences[], type_preferences[]}` |
| `GET /profile/preference/notification/release/all/{page}` | `Page<Release>` — релизы с включёнными уведомлениями |

Общие поля уведомления: `type` (`friend`, `episode`, `releaseComment`, `collectionComment`, `myCollection`, `article`, `articleComment`, `myArticle`, `relatedRelease`), `id`, `timestamp`, `is_new`, `is_pushed`, плюс полезная нагрузка по типу: `profile`, `status` (`REQUEST`/`ACCEPT`), `comment`/`parent_comment`, `article`, `release`, `episode` (`EpisodeCompact`). Страницы — с 0, как у остальных `Page`-эндпоинтов.

Уточнения из APK 11 BETA 3 (`ProfileNotification` с `@JsonSubTypes`, `NotificationApi`, `NotificationsPresenter`):

- `all` — полиморфная лента: `type` выбирает подкласс, поэтому каждый элемент несёт свою нагрузку, а не только `id`. Официальное приложение грузит её одним запросом; отдельные пути нужны для вкладок фильтра.
- `myCollection` отдаёт комментарий под ключом `collection_comment`, `myArticle` — под `article_comment`; у `releaseComment`/`collectionComment`/`articleComment` — `comment` и `parent_comment`.
- В `CommentCompact` id вложенного объекта — camelCase `embeddableId`, плюс `embeddableTitle`; у статьи ещё `embeddableDescription`.
- `relatedRelease.release` может быть объектом `ReleaseCompact` или голым числом (`EntityReference`).
- Фильтр «Только ответы» в приложении — это слияние трёх лент: `releaseComments`, `collectionComments`, `articleComments`; сортировка по `timestamp` по убыванию.

Мутации — `GET /notification/read`, `GET /notification/delete/all`, и 9 одиночных эндпоинтов удаления по типам (`NotificationApi.java:42-67`: `notification/friend/delete/{id}`, `notification/episode/delete/{id}`, `notification/releaseComment/delete/{id}`, `notification/collectionComment/delete/{id}`, `notification/my/collection/comment/delete/{id}`, `notification/article/delete/{id}`, `notification/articleComment/delete/{id}`, `notification/my/article/comment/delete/{id}`, `notification/related/release/delete/{id}`), правки предпочтений (`.../edit`, POST `.../status/edit`, `.../type/edit`, `.../release/type/edit`). Push (APNs) без серверной подписи — BLOCKED_PLATFORM; inbox от него не зависит.

Источник контракта: AnixDart `lib/src/api/notification/*`, `lib/src/models/notification/{types,enums}.dart`. Проба — `_refs/notification_probe.py`, результат — `_refs/notification_probe.json`.

## 20. Загрузки серий (офлайн)

Живая гостевая проба 03.12.2026 (`_refs/download_probe.py`, `_refs/download_probe_sources.py`, результат `_refs/download_probe.json`):

| Запрос | Ответ гостю |
|---|---|
| `GET /episode/target/20927/113/1` | HTTP 200, `code: 0`, `episode` с `url` (Kodik) |
| `GET /episode/target/20927/113/1?download=true` | HTTP 200, `code: 2`, `episode` нет |
| `GET /episode/sources/20927/{type}` | `is_download_disabled: false`, `download_speed_limit: 0` |

То есть флаг источника разрешает скачивание, а отказ даёт аккаунт: `code 2` — `DOWNLOAD_RESTRICTED` (`EpisodeTargetResponse.DOWNLOAD_RESTRICTED`), `code 3` — `DOWNLOAD_SOURCE_RESTRICTED`. Все проверенные источники релиза 20927 (Kodik, три разных озвучки) ответили гостю одинаково — 2, поэтому это ограничение аккаунта, а не провайдера. Право на скачивание у вошедшего аккаунта вживую не проверено: DL — NOT_TESTED до тестового аккаунта.

Ответ с `download=true`: `{code, episode, download_speed_limit}`. `download_speed_limit` — байты в секунду после умножения на 1024 в APK (`EpisodeLinkResolver`); 0 — без ограничения. `episode.url` — тот же адрес, что у обычного target, и его разбирает существующий экстрактор (`VideoStream`).

Как это делает APK 11 BETA 3: `EpisodeApi.episodeDownloadTarget` → `EpisodeLinkResolver` (парсит HLS-мастер, выбирает вариант по `requestedQuality`) → `EpisodeFileDownloader` (HLS: сегменты на диск) → `EpisodeDownloadStorage` (Room) → `OfflinePlayback`. Загрузка идёт только для HLS; прогрессивный MP4 официальное приложение не скачивает.

Клиент: `Anixra/Core/Offline/*` — `OfflineDownloadResolver` (target + выбор лучшего HLS-варианта), `AssetDownloadTransport` (`AVAssetDownloadURLSession`, системная загрузка презентации), `OfflineDownloadManager` (очередь, индекс `Application Support/AnixraDownloads/index.json`, прогресс, отмена, удаление), `OfflineAwarePlaybackResolver` (скачанная серия играет локальный файл, остальные — из сети; без сети списки озвучек/источников/серий собираются из индекса). Экран — «Загрузки» (`AppRoute.downloads(Int?)`), вход из Settings и с карточки релиза.

## 21. Этап 7 (Модуль 3) — Уточнённые контракты релиза, избранного и внешних платформ

Живые гостевые пробы 05–06.12.2026 + APK 11 BETA 3:

- `GET /release/{id}`:
  - `age_rating`: `1` = `0+`, `2` = `6+`, `3` = `12+`, `4` = `16+`, `5` = `18+`.
  - `my_vote` (основной ключ в `Release.java`) / `your_vote` (legacy fallback).
  - `episode_last_update`: смешанный snake/camel JSON — `last_episode_update_date`, `last_episode_update_name`, `last_episode_source_update_id`, `last_episode_source_update_name`, `last_episode_type_update_id`, **`lastEpisodeTypeUpdateName`** (camelCase, проверено live на `release/20817`).
  - `related.id` (> 1) — ID франшизы для `GET /related/{relatedId}/0` (`API-Version: v2`, проверено live на `related/846/0` → 7 частей).
  - `related_count`, `collection_count`, `is_third_party_platforms_disabled`, `can_torlook_search`, `restriction_note`.
- `GET /favorite/add/{releaseId}` и `GET /favorite/delete/{releaseId}` — добавление/удаление релиза в избранное (`FavoriteApi.java`).
- `GET /release/streaming/platform/{releaseId}` — список официальных стриминговых площадок (`Page<ReleaseStreamingPlatform>`, проверено live `HTTP 200, code=0`); дополняется `streaming_platforms` из `GET /video/release/{releaseId}`.
- `GET /collectionFavorite/add/{id}` / `delete/{id}` и `GET /collection/comment/all/{id}/{page}?sort={1|2|3}` (`HTTP 200, code=0` live), `POST /collection/comment/add/{id}`, `GET /collection/comment/vote/{commentId}/{vote}`, `GET /collection/comment/delete/{commentId}`.
- `GET /discover/hub` → `interesting[].image_animation`: прямая ссылка на зацикленный `.mp4`-баннер (проверено live на 16 баннерах).

## 22. Этап 7 (Модуль 4) — Лента, статьи, редактор Editor.js, каналы и блог

Сверено по APK 11 BETA 3 (`FeedApi`, `ArticleApi`, `ArticleSuggestionApi`, `ArticleCommentApi`, `ChannelApi`, `BlogApi`, `ReportApi`, `ContentServerClient`):

- **Лента и фильтры:**
  - `GET /feed/all/{page}?date={0..5}&channel_id={id?}` (`0=Последнее`, `1=24 часа`, `2=Неделя`, `3=Месяц`, `4=Год`, `5=Всё время`).
  - `GET /feed/latest/all/{page}` — вкладка «Свежее».
  - Коралловая точка непрочитанного у канала в «Моей ленте» вычисляется клиентски: `last_article_date > lastSeen && (now - last_article_date) < 172800` (48 ч).
- **Статьи и репосты:**
  - `POST /article/create/{channelId}`, `POST /article/edit/{articleId}` (`{repost_article_id, payload: {time, version: "2.26.5", block_count, blocks}, is_signed}`). Код `13` — требуется улучшить профиль (создать блог).
  - Репост без комментария — `POST /article/create/{channelId}` с `repost_article_id` и пустым `blocks: []`; если цель сама репост без текста, пересылается `repost_article.id`.
  - `POST /article/delete/{id}`, `GET /article/edit/pinned/{id}?is_pinned=true|false`, `GET /article/mute/{id}`, `GET /article/unmute/{id}`, `GET /article/vote/{id}/{0|1|2}`, `POST /article/votes/{id}/{page}?sort={0|1|2}`, `GET /article/reposts/{id}/{page}?sort=1`.
  - **Предложка:** `POST /article/suggestion/all/{page}` (`{channel_id}`), `POST /article/suggestion/create/{channelId}`, `POST /article/suggestion/publish/{id}?is_signed=true|false`, `POST /article/suggestion/delete/{id}`.
- **Редактор и контент-сервер (`https://editor.anixsekai.com`):**
  - `GET /channel/{channelId}/editor/available?is_suggestion=...&is_edit_mode=...` → `media_upload_token`.
  - `GET /channel/editor/available/all` → доступные пользователю блог и каналы.
  - `POST https://editor.anixsekai.com/content/upload` (`Authorization: Bearer <media_upload_token>`, multipart часть `"file"`).
  - `GET https://editor.anixsekai.com/embed/{youtube|link}?url=...` (`Authorization: Bearer <media_upload_token>`).
- **Каналы, блог и модерация:**
  - `GET /channel/subscription/all/{page}?sort=1`, `GET /channel/subscription/count`, `GET /channel/recommendations/{page}?is_blog=...&exclude_subscribed=...`, `POST /channel/all/{page}` (`{permission, is_blog, is_subscribed, sort}`).
  - `GET /channel/blog/{profileId}`, `POST /channel/blog/create` (код `2` — недостаточный уровень репутации).
  - `POST /channel/create`, `POST /channel/edit/{id}`, `POST /channel/delete/{id}`, `POST /channel/avatar/upload/{id}` (multipart `"image"`), `POST /channel/cover/upload/{id}` (multipart `"image"`), `POST /channel/cover/delete/{id}`, `POST /channel/mute/{id}`, `POST /channel/unmute/{id}`, `GET /channel/mute/all/{page}`.
  - `POST /channel/{id}/permission/all/{page}`, `POST /channel/{id}/permission/manage`, `GET /channel/{id}/block/all/{page}`, `POST /channel/{id}/block/manage`, `POST /search/channel/{id}/subscribers/{page}`.
- **Комментарии к статьям и жалобы:**
  - `GET /article/comment/all/{articleId}/{page}?sort={1|2|3}`, `GET /article/comment/all/{articleId}/popular`, `POST /article/comment/replies/{id}/{page}?sort=2`, `POST /article/comment/add/{articleId}`, `POST /article/comment/edit/{id}`, `GET /article/comment/delete/{id}`, `GET /article/comment/vote/{id}/{vote}`, `POST /article/comment/votes/{id}/{page}?sort={0|1|2}`.
  - `GET /report/{article|channel|comment/article}/reasons` + `POST /report/{article|channel|comment/article}`.

## 23. Этап 7 (Модуль 5) — Профиль 3.0, витрина, значки, друзья и роли

Сверено по APK 11 BETA 3 (`Profile.java`, `ProfileFragment`, `ProfileShowcaseModelGroup`, `ProfileFriendsState`, `ProfilePreferenceApi`, `ProfileFriendApi`, `ProfileVoteApi`, `ProfileReleaseCommentApi`, `ProfileCollectionCommentApi`, `ProfileArticleCommentApi`, `ProfileRoleApi`, `AchievementApi`, `ReportApi`):

- **Профиль и обложка блога:**
  - `GET /profile/{id}` загружается параллельно с `GET /channel/blog/{id}` (обложка `cover` и флаг блога принадлежат `Channel`, не `Profile`).
  - Поля Профиля 3.0: `avatar_animation` (также пробрасывается в сессионный `Profile` и `ProfileSnippet`), `privilege_level`, `rating_score`, `last_activity_time`, `is_stats_hidden`, `is_counts_hidden`, `is_social_hidden`, `is_friend_requests_disallowed`, `is_incognito`, `is_banned`, `is_perm_banned`, `ban_expires`, `ban_reason`, `is_blocked`, `is_me_blocked`, `is_deleted`, `is_deletion_requested`, `deletion_delete_at`, `pinned_section_id` (`0..5`), `theme_enabled`, `theme_gradient_start_color`, `theme_gradient_end_color`, `theme_background_url`, `theme_background_alpha`, `roles[]`, `comments_preview[]` (полиморфные: релиз / коллекция / статья), `votes[]`, `release_videos_preview[]`, `badge` (с fallback на плоские `badge_id`/`badge_name`/`badge_type`/`badge_url`).
- **Витрина (6 разделов) и темы:**
  - `pinned_section_id`: `0=Статистика`, `1=Оценки`, `2=Коллекции`, `3=Комментарии`, `4=Видео`, `5=Значки`. Приватность: `is_stats_hidden` скрывает `0, 1`; `is_counts_hidden` скрывает `2, 3, 4`; `5` (Значки) виден всегда.
  - `POST /profile/preference/section/edit` (`{"id": N}`), `POST /profile/preference/themes/edit` (`{"id": N}`); список `available_themes`, `selected_theme_id`, `pinned_section_id` и `channel_id` возвращаются из `GET /profile/preference/my`.
- **Значки и промокоды:**
  - `GET /profile/preference/badge/edit/{id}`, `GET /profile/preference/badge/remove`.
  - `POST /profile/preference/badge/showcase/pin/{id}` (код `3` — максимум 3 значка на витрине), `POST /profile/preference/badge/showcase/unpin/{id}`, `POST /profile/preference/badge/showcase/reorder` (`{"ids":[...]}`).
  - `GET /achievement/preview/{code}` (без токена), `GET /achievement/get/{code}?badge_id={id}` (коды `0, 2..6`).
- **Друзья и заявки:**
  - Точная формула направления `friend_status` из `ProfileFriendsState`: `2` = друг; `0` = младший ID отправил старшему; `1` = старший ID отправил младшему. Входящая ⇔ `(status == 1 && myId < otherId) || (status == 0 && myId >= otherId)`.
  - `GET /profile/friend/request/send/{id}` (отправка и принятие входящей; коды `0/2/3` — успех, `4..9` — ошибки), `GET /profile/friend/request/hide/{id}` (отклонить входящую), `GET /profile/friend/request/remove/{id}` (отменить исходящую / удалить из друзей).
  - `GET /profile/friend/recommendations`, `GET /profile/friend/requests/in/{count}` / `all/{page}`, `GET /profile/friend/requests/out/{count}` / `all/{page}`.
- **Оценки, комментарии, роли и безопасность:**
  - `GET /profile/vote/release/voted/{id}/{page}?sort={1..6}`, `GET /profile/vote/release/unvoted/{page}`.
  - `GET /profile/comment/release/all/{id}/{page}?sort={1|2|3}`, `GET /profile/comment/collection/all/{id}/{page}?sort={1|2|3}`, `GET /profile/comment/article/all/{id}/{page}?sort={1|2|3}`.
  - `GET /profile/role/all/{roleId}/{page}`, `POST /profile/preference/login/history/delete`, `GET /report/profile/reasons` + `POST /report/profile`.



