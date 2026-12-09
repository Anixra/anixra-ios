<div align="center">

<img src="docs/appicon.png" width="96" height="96" alt="Anixra" />

# Anixra

**Нативный open-source клиент Anixart для iOS 26+**

[![Build iOS](https://github.com/Anixra/anixra-ios/actions/workflows/build-ios.yml/badge.svg)](https://github.com/Anixra/anixra-ios/actions/workflows/build-ios.yml)
[![Platform](https://img.shields.io/badge/iOS-26.0%2B-000000?style=flat)](https://developer.apple.com/ios/)
[![Swift](https://img.shields.io/badge/Swift-6.0%20Strict-F05138?style=flat)](https://www.swift.org/)
[![Release](https://img.shields.io/badge/release-preview%20(.ipa)-AD78F9?style=flat)](https://github.com/Anixra/anixra-ios/releases)

[Страница установки](https://anixra.github.io/anixra-ios/) · [Релизы (.ipa)](https://github.com/Anixra/anixra-ios/releases) · [Документация API](DOCS_API.md) · [История изменений](PROGRESS.md)

</div>

---

Привет! Я **Никсея**, хранительница историй Anixra. Я собираю любимые тайтлы на одной орбите и помогаю тебе легко возвращаться к тому, на чём ты остановился.

**Anixra для iOS** — альтернативный бесплатный open-source клиент Anixart, созданный точечно под экосистему Apple на Swift 6, SwiftUI и нативном **iOS 26 Liquid Glass**. Дизайн, навигация, жесты и системная интеграция здесь устроены так, как это привычно и естественно на iPhone и iPad — без рекламы, лишнего шума и компромиссов в удобстве.

> [!NOTE]
> Доступен **гостевой режим без авторизации**: каталог, поиск, карточки релизов, локальная история просмотра и закладки работают сразу после установки. При желании можно войти и в свой аккаунт.

## Основные возможности

### Каталог, Обзор и Поиск
- **Главная:** настраиваемые вкладки, кастомная «Моя вкладка», выбор стартового раздела и быстрый переход к «Продолжить просмотр».
- **Обзор:** карусель «Интересное» с видео-баннерами (`image_animation`), расписание выхода серий, хаб коллекций, популярное и случайный релиз.
- **Поиск 3.0:** универсальный режим «Везде» (релизы, коллекции, каналы/блоги, лента, профили), поиск по `#хэштегам`, фильтрация каталога по жанрам, годам, странам, студиям и источникам.
- **Глубокие ссылки:** перехват ссылок `anixart.tv`, `anixsekai.com` и `anixart://` прямо внутри приложения.

### Карточка релиза и плеер
- **Карточка тайтла:** возрастной рейтинг, альтернативные названия, 3-колоночная сводка фактов, франшиза, оценки и списки, коллекции, интерактивные комментарии со спойлерами и голосованием, экран «Где посмотреть» для ограниченных релизов.
- **Два режима плеера:** собственный плеер на базе `AVPlayerLayer` с жестами и настраиваемыми контролами, либо системный полноэкранный `AVPlayerViewController` (с предварительным выбором озвучки, источника и серии); системный Picture-in-Picture, выбор качества и скорости, пропуск опенинга, офлайн-загрузки (включая режим «только по Wi-Fi»).
- **Источники и озвучки:** поддержка Kodik, AniLiberty, CVH (AllVideo), VK Видео и Sibnet, многоступенчатый fallback, умный автовыбор озвучки и источника по количеству серий с визуальным отделением субтитров.
- **Случайный релиз в доке:** нативный Liquid Glass блок «Ещё случайный» в нижней панели (`tabViewBottomAccessory` на iOS 26.1+).

### Сообщество, Лента и Каналы
- **Лента:** плавающая стеклянная панель (`Моя лента`, `Свежее`, `Каналы`), фильтр периода, индикатор непрочитанных записей каналов, 5 адаптивных сеток фото-коллажей, репосты, популярные комментарии, выделение и копирование текста.
- **Просмотр и редактор:** адаптивная карусель изображений, полноэкранный просмотрщик с Liquid Glass контролами, свайп-закрытием и сохранением в Фото; редактор всех 7 блоков Editor.js с загрузкой медиа и embed-превью.
- **Управление каналами и блогом:** создание и редактирование каналов, предложка, администраторы, чёрный список, подписчики и модерация комментариев.

### Профиль 3.0 и личная библиотека
- **Моё:** плавающая стеклянная панель (`Списки`, `История`, `Коллекции`), сортировка списков перетаскиванием, карточки истории с запуском воспроизведения в одно нажатие и удалением из истории.
- **Профиль 3.0:** обложка личного блога, 6-вкладочная тематическая витрина с закреплением секций и выбором темы, значки и активация достижений по коду, цветные роли и их участники, друзья/заявки/рекомендации, оценки, комментарии и лента блога.

### Нативная адаптация под iOS 26 и кастомизация
- Системные `TabView`, `Tab(role: .search)`, `NavigationStack`, `GlassEffectContainer`, `.glassEffect(...)`, `Menu`, `PhotosPicker` и `ShareLink`.
- Проработанная тактильная отдача Taptic Engine (`AnixraHaptics`) для навигации, дока, оценок и действий с контентом.
- **Персонализация:** светлая и тёмная тема, **13 иконок Никсеи** (палитра, расширенные версии и тематические «Кристалия» и «Пампкелия»), **11 акцентных цветов** + произвольный цвет, режим экономии энергии (с учётом iOS Low Power Mode), настройка прокси и опциональное новогоднее оформление.

## Установка

### Готовая сборка (`.ipa`)

Актуальные неподписанные сборки `Anixra-unsigned.ipa` автоматически собираются в GitHub Actions для каждого коммита в `main`:

1. **Веб-страница установки** (AltStore / SideStore / прямая загрузка):
   [anixra.github.io/anixra-ios](https://anixra.github.io/anixra-ios/)
2. **GitHub Releases:**
   [github.com/Anixra/anixra-ios/releases](https://github.com/Anixra/anixra-ios/releases)
3. **Через GitHub CLI:**
   ```sh
   gh run download -R Anixra/anixra-ios -n Anixra-unsigned-ipa
   ```

Установить `.ipa` на iPhone можно через **AltStore**, **SideStore**, **Sideloadly**, **TrollStore** или подписав собственным сертификатом разработчика в Xcode.

## Сборка из исходников

### Требования
- macOS с **Xcode 26** (iOS 26 SDK)
- **iOS 26.0+** (целевая платформа: iPhone и iPad)
- [XcodeGen](https://github.com/yonaskolb/XcodeGen) (файл `.xcodeproj` генерируется из `project.yml` и не хранится в Git)

### Команды

```sh
git clone https://github.com/Anixra/anixra-ios.git
cd anixra-ios

brew install xcodegen
xcodegen generate
open Anixra.xcodeproj
```

Запуск юнит-тестов из терминала:

```sh
xcodebuild test \
  -project Anixra.xcodeproj \
  -scheme Anixra \
  -destination 'platform=iOS Simulator,name=iPhone 16 Pro'
```

## Стек технологий

| Компонент | Решение |
| :--- | :--- |
| Язык | Swift 6 (`SWIFT_STRICT_CONCURRENCY: complete`) |
| Интерфейс | SwiftUI, `@Observable` MVVM, iOS 26 Liquid Glass |
| Сеть | `URLSession`, изолированный `actor AnixartAPIClient`, толерантные `Codable`-декодеры |
| Видео | `AVFoundation` / `AVKit` (`AVPlayerLayer`, системный PiP) |
| Изображения | [Nuke / NukeUI](https://github.com/kean/Nuke) (`>= 12.0.0`) |
| Хранилище | Keychain (токены), локальные JSON-хранилища истории, закладок и настроек |
| Сборка и тесты | XcodeGen (`project.yml`), Swift Testing (`AnixraTests`), GitHub Actions CI |

## Структура репозитория

| Путь | Назначение |
| :--- | :--- |
| `Anixra/Core/Network` | `AnixartAPIClient`, протоколы сервисов, таймауты и диагностика |
| `Anixra/Core/Models` | Модели API (релизы, эпизоды, лента, каналы, профиль 3.0, фильтры) |
| `Anixra/Core/Extractors` | Парсеры видеопотоков (Kodik, AniLiberty, AllVideo/CVH, VK, web-fallback) |
| `Anixra/Core/Player` | Координатор плеера, политика автовыбора озвучек и источников |
| `Anixra/Core/Offline` | Офлайн-загрузка серий и управление локальными файлами |
| `Anixra/Core/Storage` | Закладки, история просмотра, Keychain, настройки и архивы |
| `Anixra/Core/Formatting` | Форматирование дат, HTML-разметки комментариев и числительных |
| `Anixra/Features/*` | Экраны: `Home`, `Discover`, `Search`, `ReleaseDetail`, `Player`, `Bookmarks`, `Community`, `Profile`, `Notifications`, `Downloads`, `Settings`, `Shared` |
| `AnixraTests/` | 26 наборов юнит-тестов (Swift Testing) на декодеры, бизнес-логику и навигацию |
| `DOCS_API.md` | Верифицированные контракты API Anixart 11 BETA 3 |
| `PROGRESS.md` | Хронология реализованных этапов и модулей |
| `docs/ENGINEERING_NOTES.md` | Архитектурные решения и особенности iOS 26 / Swift 6 / API |

## Отказ от ответственности

Anixra — независимый некоммерческий проект с открытым исходным кодом. Приложение не связано с командой Anixart, не претендует на её товарные знаки и не размещает медиаконтент.
