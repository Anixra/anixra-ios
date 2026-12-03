# 08. Матрица функционального паритета и приёмка

Статусы на момент проектирования: U — проблема/работа наблюдалась в iOS-записи или сообщена владельцем; D — заявлено текущей документацией; R — функция видна в Android; ? — не проверено. Это не итоговый результат разработки. Агент обновляет статус после проверки HEAD: DONE (с доказательствами), PARTIAL, FAIL, BLOCKED_API, BLOCKED_PLATFORM, NOT_TESTED. Не рассчитывать процент готовности по числу экранов; каждая строка имеет собственный gate.

| ID | Возможность | Стартовый статус | ТЗ | Проверка |
|---|---|---|---|---|
| D01–06 | Native Liquid Glass, пять вкладок, toolbar, темы, Safe Area | U: стекло есть, двойной круг профиля | 02 | UI / device |
| CAT01 | Последнее / онгоинги / анонсы / завершённые | D, полнота ? | 03 | fixture + live |
| CAT01b | Аниме / дунхуа / фильмы / OVA | R, iOS ? | 03 | контракт + live |
| CAT02 | Пагинация, отдельные snapshots | D, регрессии U | 03 | race + UI |
| CAT03 | Моя вкладка, вкладка по умолчанию | R, iOS ? | 03 | restart / live |
| SRC01 | Native search tab, без мигания при возврате | U | 03 | UI + request spy |
| SRC02 | Поиск, debounce, сохранение query/scroll | D/U | 03 | race + UI |
| SRC03 | Профили, коллекции, посты, каналы, история/избранное в поиске | D оригинала, iOS ? | 03 | contract + auth |
| FLT01 | Toggle и адаптивность | U: overflow | 03 | UI compact / Dynamic Type |
| FLT02 | Расширенные поля, режимы, озвучки | D/U partial | 03 | request fixture + live |
| DSC01 | Баннеры, популярное, рандом, быстрые действия | R / iOS partial | 03 | route + live |
| DSC02 | Расписание, рекомендации, обсуждения и комментарии | D partial | 03 | guest + auth |
| COL01 | Полные коллекции и пагинация | U: 3 тайтла | 03 | count + multi-page |
| COL02 | Избранные коллекции, CRUD, добавление релиза | R, iOS ? | 03 | authorized test |
| LIB01 | 5 статусов, favorite независимо, сортировка, counts | D/R partial | 04 | 1167 fixture + live |
| LIB02 | Синхронизация, изоляция аккаунтов | D, полнота ? | 04 | authorized test |
| HIS01 | Продолжение нескольких тайтлов, прямой resume | U: один | 04 | device / UI |
| HIS02 | История без дублей, миграция, формат времени | U | 04 | migration + race |
| PLY01 | Portrait/landscape, controls, fit/fill | D: layout + double tap; U: device | 04 | device |
| PLY02 | Смена озвучек/источника/качества, rollback | U/D partial | 04 | fixture + real media |
| PLY03 | PiP и восстановление | U работает | 04 | signed device |
| PLY04 | Resume, auto next, скорость, skip OP/ED, AirPlay | D: OP/ED + AirPlay; U: device | 04 | provider capabilities + device |
| PLY05 | Меню по содержимому, lock, accessibility | D: VoiceOver scrub + lock; U: device | 04 | UI |
| REL01 | Hero/градиент, primary action, анонсы/запреты | U partial | 05 | screenshots / fixture |
| REL02 | Статусы, favorite, оценки, распределения, collection | R/D partial | 05 | auth + live |
| REL03 | Кадры, видео, детали, значки, связанные и рекомендации | R/D partial | 05 | live / UI |
| CMT01 | Preview/all, threads, пагинация, episode metadata | U отсутствуют | 05 | contract + read |
| CMT02 | Спойлеры, права, переходы профиля | R, iOS ? | 05 | fixture + UI |
| CMT03 | Комментарии: write/reply/vote/edit/delete/report | R/часть ? | 05 | authorized test |
| SOC01 | Auth и реальная лента, ошибки вместо пустоты | U: чтение реализовано (этап 6, `a9ff5fe`); гость `{"code":401}` → карточка входа, ошибка авторизованного запроса не «Пока тихо»; авторизованное чтение — NOT_TESTED | 06 | authorized live read |
| SOC02 | My/fresh, media/rich text, author/channel, unknown blocks | R/D: реализовано (этап 6) — «Моя лента»/«Свежее», типизированные блоки, media/embed, unknown → unsupported | 06 | fixture + тесты `CommunityTests` |
| SOC03 | Подписки, реакции, каналы, редактор, публикации | R/часть: чтение каналов и подписок реализовано; мутации (подписка, реакции, редактор, публикации) — BLOCKED_API/NOT_TESTED | 06 | authorized test |
| PRF01 | Header, графики, counts, приватность | U partial, чтение реализовано (этап 5, `6daab9b`) | 06 | screenshot + fixture; own/other/private — NOT_TESTED без тестового аккаунта |
| PRF02 | Табы, рейтинги, коллекции, badges, история, посты | R/D partial, друзья и badges с пагинацией реализованы (этап 5) | 06 | fixture + тесты `Stage5ProfileTests`; auth + pagination — NOT_TESTED |
| PRF03 | Редактирование, друзья, заявки, блокировки | R/часть ? чтение друзей реализовано; редактирование/заявки/блокировки — BLOCKED_API/NOT_TESTED | 06 | authorized test (нет тестового аккаунта, контракты мутаций live не подтверждены) |
| SET01 | Рабочие настройки плеера, каталога и персонализации | U мало функций | 07 | persisted behavior |
| SET02 | Тема, иконки, вид списка, default tab | R/D partial | 07 | device/restart |
| AUTH01 | Гость, вход, QR, выход, безопасность | D, QR full ? | 07 | auth + device |
| NTF01 | Inbox, unread, фильтры, routing | R, iOS ? | 07 | API read + auth |
| NTF02 | Push iOS | platform dependency | 07 | backend + signed device |
| DWN01 | Offline media разрешённых источников | R, iOS ? | 07 | device/offline |
| DAT01 | Импорт, экспорт, кэш, диагностика, обновления | D partial | 07 | migration/security |

## Статус на 03.12.2026 (HEAD после этапа 8)

Правило этого файла: статус ставится после проверки HEAD, и «DONE» без доказательства не ставится. Ниже — фактическое состояние; «код» значит реализовано и покрыто тестами/CI, но живого устройства или аккаунта не было.

| ID | Статус | Доказательство / что мешает |
|---|---|---|
| D01–06 | DONE (код) | системные `TabView`/`NavigationStack`/`Toolbar`, тема, 44 pt; визуальная сверка на устройстве — NOT_TESTED |
| CAT01, CAT01b, CAT02, CAT03 | DONE | подленты и «Моя вкладка» на фикстурах и гостевых live-чтениях; `HomeViewModel` держит отдельные снапшоты |
| SRC01, SRC02 | DONE | `5cf4a57` + CI 46765757088: кэш по ключу, якорь при refresh, без мигания |
| SRC03 | PARTIAL | поиск релизов работает; профили/коллекции/посты/каналы в поиске не реализованы |
| FLT01 | DONE | `944353e`, снимки крупного Dynamic Type |
| FLT02 | PARTIAL | расширенные поля и озвучки есть; часть режимов не проверена live |
| DSC01, DSC02 | DONE | обзор, быстрые действия, расписание |
| COL01 | DONE | полный список по id, пагинация |
| COL02 | BLOCKED_API | избранные коллекции и CRUD требуют тестового аккаунта |
| LIB01 | DONE | 5 статусов, favorite, сортировка, counts |
| LIB02 | NOT_TESTED | синхронизация и изоляция аккаунтов без тестового аккаунта |
| HIS01, HIS02 | DONE | канонический прогресс, компактное продолжение, миграция |
| PLY01, PLY02, PLY04, PLY05 | DONE (код) | `6a1940f`…`6880435`; живое видео — NOT_TESTED |
| PLY03 | NOT_TESTED | PiP и восстановление только на подписанном iPhone |
| REL01, REL03 | DONE | hero/градиент, кадры, связанные и рекомендации |
| REL02 | PARTIAL | оценки и распределения читаются; запись оценки — BLOCKED_API |
| CMT01, CMT02 | DONE | preview/all, ответы, спойлеры, переходы |
| CMT03 | BLOCKED_API | write/reply/vote/edit/delete/report — мутации |
| SOC01 | DONE (код) | лента, 401 → вход; авторизованное чтение — NOT_TESTED |
| SOC02 | DONE | типизированные блоки, media/embed, unknown → unsupported |
| SOC03 | BLOCKED_API | подписки, реакции, редактор, публикации |
| PRF01, PRF02 | DONE | `6daab9b`, друзья и badges с пагинацией |
| PRF03 | BLOCKED_API | редактирование, заявки, блокировки |
| SET01, SET02 | DONE | `5218c5a`, `20910de`, `b0d16f4` |
| AUTH01 | DONE, кроме QR confirm | вход по паролю и QR create/status live; scan + confirm — NOT_TESTED |
| NTF01 | DONE (код) | `2e30d0a`, `e18f255`; live-чтение — NOT_TESTED |
| NTF02 | BLOCKED_PLATFORM | APNs без серверной подписи |
| DWN01 | DONE (код) | `1defb6a`; живое скачивание аккаунтом с правом и офлайн на устройстве — NOT_TESTED |
| DAT01 | DONE | `20910de`, `b0d16f4`, тесты |

Сквозные сценарии E01–E15: E01–E05, E09 (чтение), E12, E13 (без push), E15 покрыты тестами и CI-снимками; E06–E08, E10, E11, E14 требуют устройства и тестового аккаунта — этап 9.

## Обязательные сквозные сценарии
| Сценарий | Шаги | Ожидаемый результат |
|---|---|---|
| E01 Каталог | cold launch, 3 страницы, быстро 5 смен подлент, refresh, return | правильный filter, нет дублей/скачков, cache и scroll сохранены |
| E02 Поиск | открыть пустой query, переключить табы 10 раз, ввести 5 быстрых запросов, открыть релиз и вернуться | нет мигания, лишних fetch; только актуальные результаты, прежний anchor |
| E03 Фильтры | маленький экран, large text, exclude toggle, 402 dubbers, cancel/apply/reset | нет overflow, cancel не меняет applied, один fetch на apply |
| E04 Коллекция | открыть preview с 3 элементами и total >3, прокрутить до конца | полный список, count и cursor, нет дубликатов |
| E05 История | 3 релиза, 2 источника одной серии, смена качества, restart | несколько компактных карточек, 1 запись канонического прогресса на эпизод, resume правильный |
| E06 Player | старт, seek, сменить качество/озвучку/серии, ошибка сети, recover, rotate | один player, не зависает, позиция корректна, UI без обрезки |
| E07 PiP | start PiP, свернуть, открыть каталог, restore, rotate, stop, открыть другой релиз | один player, не теряется текущий прогресс, PiP системный |
| E08 Account | guest, sign-in test, server change на Android, refresh iOS, logout, другой аккаунт | синхронизация и приватность, no silent data loss |
| E09 Comments | открыть title, preview, all, next page, replies, spoiler, написать тест, vote, удалить своё | реальная серверная операция, rollback, counts и draft корректны |
| E10 Social | guest, sign-in, my/fresh, post media, profile, follow, test publication, error | корректные payload blocks, права и auth; нет ложного empty |
| E11 Profile | own/other/private, tabs, edit, friends, charts | privacy не нарушается, статистика реальная, avatar toolbar обновляется |
| E12 Preferences | сменить вид списка/тему/quality/auto-next/default tab, restart | фактическое изменение поведения, persisted state |
| E13 Notifications | denied/allowed, inbox, filter, unread, route | server inbox отдельно от APNs, no fabricated push |
| E14 Download | разрешённый поток, Wi-Fi-only, background, restart, offline, delete | корректный прогресс и воспроизведение, не обходить provider restrictions |
| E15 Regression | предыдущие исправленные карточки, back, Liquid Glass, gradient, PiP | сохранены, нет двойных кругов и пустых safe area |

## Тестовая инфраструктура
Unit (Swift Testing): pure mapping, nullable decoding, page policy, merge/migration, progress calculation, selection, permission logic. Mock transport: deterministic responses, stale delayed response, 200/code=401, 403, malformed body, 429, empty, network timeout, cancellation; assert request payload/headers redacted, no repeat mutation. XCUITest: accessibility identifiers стабильны (`tab.search`, `home.section.*`, `filter.excludeGenres`, `continue.<id>`, `player.quality`, `collection.list`, `comment.compose`, `profile.header`); не завязываться на конкретную локализацию в селекторах. Fixture-only mode в test scheme; никогда не оставлять mock данные в release. Snapshot/screenshot: small/large phone, iPad при поддержке, light/dark, крупный Dynamic Type, keyboard, Reduce Transparency; no fixed sleep как единственная синхронизация. Проверка реальных устройств: signed iPhone, network transitions, PiP, orientation, background, media/permissions. Если нет устройства — NOT_TESTED.

Измеряемые критерии: 0 лишних запросов на 10 повторных входов в уже загруженный Search без refresh/TTL; 0 дубликатов canonical IDs; 0 необработанных ошибок/вечных loading; минимум 44 pt hit targets; 0 выходов Toggle/карточек за bounds; 0 секретов в logs/fixture; 100% подтверждённых acceptance cases должны пройти перед заявлением паритета. Базовый performance замер до/после (launch, scroll hitches, memory, request count); абсолютный FPS/latency не обещать без замеров. Использовать Instruments, network stub, XCTest metrics. 

Документация: https://developer.apple.com/documentation/testing ; https://developer.apple.com/documentation/xcuiautomation ; https://developer.apple.com/documentation/xctest ; https://developer.apple.com/documentation/xcode/improving-your-app-s-performance ; https://developer.apple.com/design/human-interface-guidelines/accessibility
