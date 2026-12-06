---
name: anixra-api-apk
description: >-
  Anixart 11 BETA 3 API and Android APK (_refs/apk_src) quirks, Jackson @id
  back-references, player extractors, episode-count auto-selection, Community
  Editor.js server, and Profile 3.0 contracts. Use whenever modifying models,
  AnixartAPIClient, player/extractors, feed/editor, or Profile 3.0.
---

# Anixra API & Android APK 11 BETA 3 Reference

Always verify any new endpoint or JSON key against `DOCS_API.md` and `_refs/apk_src` before coding.

## Critical JSON & Serialization Quirks

1. **Jackson `@JsonIdentityInfo` Integer Back-References:**
   - Anixart backend serializes repeated objects (`type`, `source`, `channel`, etc.) as full JSON objects on first appearance and bare `Int` IDs on subsequent appearances (e.g. `"type": 2`).
   - Always handle both object and `Int` back-reference decoding in custom `init(from:)` (`VideoSource`, `SourcesResponse`, `CommunityArticle`).

2. **Mixed snake_case / camelCase Keys:**
   - `GET /release/{id}` → `episode_last_update` uses `lastEpisodeTypeUpdateName` (camelCase) alongside snake_case siblings.
   - `SearchRequest` requires camelCase `searchBy`.
   - Global feed/hashtag search uses `POST search/feed/{page}` (`FeedSearchResponse {tags, channels, blogs, articles}`), NOT `search/articles/{page}` with `channel_id=0`.
   - Release vote key: `my_vote` (primary) with `your_vote` fallback.

## Player, Extractors & Auto-Selection

1. **Extractors & Fallback:**
   - Native extractors: `KodikExtractor`, `AniLibertyExtractor`, `AllVideoExtractor` (CVH), `VKVideoExtractor`, `Sibnet`, with multi-stage Kodik-first fallback and toast via `notice` + `scheduleNoticeDismiss()`.
   - Respect `AnimeRelease.WatchAccess` (5 states) and `ReleaseStreamingPlatformsSheet` (`GET release/streaming/platform/{id}`).
2. **Smart Auto-Selection (`PlaybackSelectionPolicy` + `PlaybackPreferences`):**
   - If the release has watch history (check `LocalLibraryStore`, NOT a nonexistent `lastViewTimestamp` property on `AnimeRelease`), restore the saved dubber/source.
   - If unwatched: sort by descending `episodesCount`; tie-break sources `Kodik → Liberty/AniLibria → Sibnet → VK`, dubbers by views.
   - **Subtitles ALWAYS rank below voice dubs**, even when subtitles have more episodes, and are visually separated into a «Субтитры» section in `ReleaseEpisodesSheet` and `DubberPanel`.
3. **Coordinator Signature:**
   - `PlaybackCoordinator.present` takes `preferredEpisode: Int?` (episode position), NOT `Episode?`.

## Community, Editor.js & Channels

- Upload media to `POST https://editor.anixsekai.com/content/upload` (multipart `"file"`) and embeds to `GET https://editor.anixsekai.com/embed/{youtube|link}?url=...` using `Authorization: Bearer <media_upload_token>` from `GET /channel/{id}/editor/available`.
- Unread coral dot on subscribed channels (`ChannelLastSeenStore`): `last_article_date > lastSeen && (now - last_article_date) < 172800` (48h).
- `ArticleMediaGridVariant`: 5 APK layouts (`single`, `twoStacked`, `twoRow`, `threeBigTop`, `threeBigLeft`).

## Profile 3.0 Contracts

- **Cover & Blog:** `Profile` does NOT hold blog `cover` or `is_blog` — fetch `GET /channel/blog/{profileId}` in parallel with `GET /profile/{id}`.
- **Exact `friend_status` Direction Math (`ProfileFriendRelation.resolve`):**
  - `2` = friend; `0` = lower ID sent to higher ID; `1` = higher ID sent to lower ID.
  - Incoming iff `(status == 1 && myID < targetID) || (status == 0 && myID >= targetID)`.
  - `GET /profile/friend/request/send/{id}` both sends AND accepts incoming requests (`code 0/2/3` ok, `4..9` specific errors).
- **Showcase (`pinned_section_id: 0..5`):** `0=Статистика, 1=Оценки, 2=Коллекции, 3=Комментарии, 4=Видео, 5=Значки`. `is_stats_hidden` hides `0, 1`; `is_counts_hidden` hides `2, 3, 4`; `5` always visible.
- **Role Members:** `ProfileRoleMember` decodes both `{id, profile: {...}}` and flat `ProfileFriend` payloads.
