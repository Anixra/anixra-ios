# 00. Исходное состояние и этап инвентаризации

## Источники и степень уверенности
- Anixart Android: 36 пользовательских скриншотов, версия 11 BETA 3 (26111702) показана в настройках. Основной референс функциональности.
- Anixra: запись IMG_6950.MP4 (~5:58), пользовательские замечания о сборке: только один огромный continue card, Toggle выходит за экран, пустая social feed и вложенный круг профиля, мигание поиска при повторном входе, неудовлетворительные профиль/настройки, нет комментариев релиза, коллекция показывает три тайтла. Градиент релиза пользователь просит сохранить.
- AniLiberty: IMG_6951.MP4 (~2:55), дизайнерский референс: компактная карусель продолжения, маленький постер слева, последний элемент — история, функциональные настройки и разные карточки. Другой стек, док/плеер не копировать.
- Публичные файлы репозитория просмотрены 02.12.2026; веб-кэш отдаёт несовпадающие редакции (например, SearchView со старой локальной моделью, PROGRESS с глобальной). Не утверждать, что старый код точно присутствует в текущем HEAD. Прямой git clone не выполнен (DNS недоступен). Сборка не запускалась.

## Индекс исходных Android-референсов (имена photo_N_2026-12-02_12-26-52.*)
| Номера | Содержание |
|---|---|
| 1–9 | Главная: Аниме, Моя вкладка, меню настройки, Дунхуа, Последнее, Онгоинги, Анонсы, Завершённые, Фильмы/OVA (см. подпись каждого кадра) |
| 10–12 | Главная/настройки: OVA и основные группы настроек, нижняя часть |
| 13 | Обзор: баннер, пять быстрых действий и подборка |
| 14–16 | Коллекции, история, избранное |
| 17–21 | Статусы закладок, пустые состояния, сортировка и количество |
| 22 | Уведомления и разрешения |
| 23–25 | Профиль, статистика, активность |
| 26–28 | Моя лента, Свежее, управление каналами |
| 29–36 | Релиз: hero, действия, кадры, видео, оценки, детали, коллекции, комментарии |
Примечание: точное соответствие ранних номеров проверять по изображению; в приложенных файлах порядок отличается от порядка вывода в чате. Личные данные не выкладывать публично.

## Подтверждённые в доступных редакциях кода проблемы
| Код/док | Наблюдение | Действие |
|---|---|---|
| HomeView.swift, continueWatching | `environment.library.history.first`, постер 92×128, NavigationLink в релиз | Группировка по релизу, компактная карусель, прямой resume |
| DiscoverView.swift, sheet collection | `CollectionDetailView(... releases: collection.releasesPreview)` | Маршрут по collectionID, отдельный paged repository |
| LocalLibraryStore.swift, WatchRecord.id | release/source/position | Миграция канонического прогресса; серверные отметки по source хранить отдельно |
| LocalLibraryStore.swift, mergeRemote | добавляет отсутствующее, не обновляет существующее | сверка снимков и очередь мутаций, scope аккаунта |
| DOCS_API §14, PROGRESS фаза 11 | guest code 401, упрощённый текст payload | авторизованный fixture, typed blocks, честные auth/error состояния |
| PROGRESS фаза Player 2.0 | один AVPlayer, PiP, портретные панели 72%, сброс времени перед replace | сохранить менеджер, доработать компоновку и стабильный display snapshot |
| PROGRESS фаза 11 | 5 вкладок, Search role, общая модель в environment | проверка actual HEAD, убрать лишние загрузки без отката |

## Gate 0 — команды агента
```sh
git status --short
git rev-parse HEAD
git log -8 --oneline
git ls-files Anixra AnixraTests .github/workflows
rg -n 'releasesPreview|history\.first|mergeRemote|struct WatchRecord|struct SearchTabView|class SearchViewModel|class PlayerManager|class AppRouter|ProfileAvatar' Anixra
rg -n 'collection|comment|feed/|notification|favorite|badge|profile/' DOCS_API.md Anixra/Core
```
Если rg нет, использовать git grep. Зафиксировать результаты в HANDOFF и матрице. Найти actual Xcode scheme через `xcodebuild -list`; симулятор через `xcrun simctl list devices available`. Сохранить исходные тесты, скриншоты тёмной и светлой темы, результаты реального smoke test (если доступны).

### Правило доказательности
Разделять уровни: R — увидено в Android; U — подтверждено пользователем/записью iOS; C — подтверждено исходником конкретного SHA; D — заявлено документацией; L — live read подтверждён; T — тест fixture; V — реальный iPhone. Ни один D или T сам по себе не означает V. Состояние «неизвестно» не равно «не реализовано». Не выдавать наблюдение из старого веб-кэша за факт HEAD.

### Ссылки на источники
- https://github.com/Anixra/anixra-ios
- https://github.com/Anixra/anixra-ios/blob/main/DOCS_API.md
- https://github.com/Anixra/anixra-ios/blob/main/FEATURES_11BETA.md
- https://github.com/Anixra/anixra-ios/blob/main/PROGRESS.md
- https://github.com/Anixra/anixra-ios/blob/main/Anixra/Features/Home/HomeView.swift
- https://github.com/Anixra/anixra-ios/blob/main/Anixra/Features/Discover/DiscoverView.swift
- https://github.com/Anixra/anixra-ios/blob/main/Anixra/Core/Storage/LocalLibraryStore.swift
- https://github.com/Anixra/anixra-ios/blob/main/Anixra/Core/AppRouter.swift
