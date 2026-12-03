# 09. План реализации и контроль качества

> Состояние на 03.12.2026: этапы 0–8 закрыты кодом, этап 9 (общая приёмка и release candidate) не начат. Что именно сделано, чем доказано и что осталось живым тестом — `PROGRESS.md`, раздел «Итог плана Anixra 2.0»; передача — `HANDOFF.md`.

## Очерёдность (не привязана к обещанным срокам)
| Этап | Задачи | Зависимости | Gate выхода |
|---|---|---|---|
| 0 | Инвентаризация HEAD, baseline, подтверждение контрактов и regression cases | — | SHA, test/screenshot baseline, API gaps |
| 1 | Состояния/навигация, Toggle, Search flicker, shared cards | 0 | D01–06, SRC01–02, FLT01 |
| 2 | Библиотека и миграция истории, компактное продолжение, прямой resume | 0/1 | LIB/HIS, E05/E08 |
| 3 | Главная, все подленты, фильтры, Обзор, расписание, полные коллекции | 1 | CAT/FLT/DSC/COL01; COL02 по API |
| 4 | Страница тайтла, оценки, gallery, комментарии | 1–3, подтверждённые API | REL/CMT, E09 |
| 5 | Профиль, друзья, статистика, редактирование | 1/2, confirmed API | PRF, E11 |
| 6 | Социальная лента, typed article blocks, каналы и публикации | 4/5, authorized contracts | SOC, E10 |
| 7 | Полировка существующего плеера, portrait/landscape, PiP | 2 | PLY, E06/E07 |
| 8 | Настройки, данные, уведомления, разрешённые загрузки | предыдущие сервисы | SET/AUTH/NTF/DWN/DAT |
| 9 | Общая приёмка, все оставшиеся API/платформенные gaps, release candidate | 1–8 | матрица с evidence, E01–15 |

P0/P1: потеря данных/приватность, нерабочие ленты/коллекции, история, comments, реальный playback, бесконечная загрузка, мерцание/overflow. P2: профиль и настройки, оформление и плотность, дополнительные параметры плеера. Исследование API можно делать параллельно с независимым UI в отдельных ветках, но не кодировать выдуманный endpoint. Профиль и настройки — не косметические заглушки, завершать после реальных сервисов. Плеер работает по записи, поэтому не переписывать его в начале; исправления UX допускается выполнить раньше после стабилизации истории. APNs и offline — отдельные зависимости; не блокировать выпуск остальных функций, но не объявлять 100% паритет до решения.

## Работа с агентом и экономия контекста
Для каждого этапа отдельная сессия; передавать AGENTS + соответствующий MD + актуальные файлы API + HANDOFF. Не пересылать весь видеоархив и всю спецификацию в каждый запрос. Агент сначала возвращает краткий plan и список файлов; затем вносит изменения, пишет тесты, выполняет доступные проверки, обновляет HANDOFF. Отдельное ревью более сильной моделью по git diff, тестам и acceptance IDs, а не новый глобальный рефакторинг. Не запускать двух агентов одновременно на одном working tree. Малые commits, например `fix(search): retain cached snapshot on tab reentry`, `fix(collections): load full contents by id`; ветки по этапу, без force push. Не сливать с неподтверждённым build status.

## Команды и CI
```sh
git status --short
git rev-parse HEAD
xcodegen generate
xcodebuild -list
xcrun simctl list devices available
# Подставить фактическую scheme и UDID iOS 26, не угадывать:
xcodebuild -scheme "$SCHEME" -destination "platform=iOS Simulator,id=$SIM_UDID" test
xcodebuild -scheme "$SCHEME" -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build
```
Если запуск с Windows/Linux, не обещать local Xcode: использовать существующий `.github/workflows/build-ios.yml` и его реальную схему, не менять runner без причины. CI: unit + UI tests, build, screenshots, logs sanitized, upload unsigned IPA как отдельный artifact. Существующие screenshots hooks ANIXRA_* проверить и расширить для нового UI; не использовать публичный release binary для секретных test fixtures. GitHub Actions failures по runner/сети отделять от ошибок кода. Перед distribution проверять bundle ID, версию/build, XcodeGen, отсутствие личных данных и ключей, совместимость iOS 26. Сохранить build artifact и ссылки на run в HANDOFF. При signed-device проверке записать модель iPhone, OS, build SHA, network, provider capabilities и результат. 

## Definition of Done
1. Проблема воспроизведена или подтверждён источник требования.
2. Согласованный небольшой diff без лишнего рефакторинга.
3. API contract подтверждён (либо capability явно заблокирована), no fake UI.
4. Unit/fixture и нужные UI тесты пройдены, CI не скрывает failures.
5. Визуальный результат в обеих темах, адаптивность; live и device сценарии выполнены либо NOT_TESTED.
6. Нет регрессий предыдущих fixes, нет потери данных, no secrets.
7. Документация и HANDOFF обновлены, acceptance IDs имеют evidence.

## Стартовый промпт агенту
> Изучи AGENTS.md и docs/anixra-2.0/00_BASELINE.md. Зафиксируй фактический HEAD, сверь текущее состояние с 08_ACCEPTANCE.md, не переписывай уже работающие компоненты. Затем реализуй только этап 1 из 09_ROADMAP.md по 01_ARCHITECTURE.md, 02_DESIGN_NAVIGATION.md и части SRC/FLT из 03_CATALOG_DISCOVER.md. Исправь повторные загрузки и мигание Search, Toggle overflow и двойные круги toolbar. Сохрани Liquid Glass, градиент страницы тайтла, плеер и PiP. Добавь тесты, прогони доступную сборку, сделай скриншоты, обнови HANDOFF. Не переходи на этап 2 без отчёта. Не выдумывай API и не выдавай успешную компиляцию за device test.

Ссылки: https://github.com/Anixra/anixra-ios ; https://github.com/Anixra/anixra-ios/tree/main/.github/workflows ; https://github.com/yonaskolb/XcodeGen ; https://developer.apple.com/documentation/xcode ; https://developer.apple.com/documentation/testing
