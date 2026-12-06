---
name: anixra-ios26-ui
description: >-
  Anixra iOS 26 Liquid Glass, SwiftUI navigation, ScrollView, lightbox, carousel,
  PhotoKit, and Taptic Engine (AnixraHaptics) rules and pitfalls. Use whenever
  editing views, navigation stacks, floating glass bars, sheets/menus, carousels,
  or media viewers in Anixra.
---

# Anixra iOS 26 Liquid Glass & SwiftUI Playbook

## Hard Rules (Verified on Real iOS 26 Device)

1. **Direct Root `ScrollView` Only:**
   - NEVER wrap a root `ScrollView` inside `TabView(.page)` inside a `NavigationStack`. It breaks scroll-edge translucent nav bars and produces opaque black strips under floating glass bars and the bottom dock.
   - NEVER place an opaque `LinearGradient(..., systemBackground)` behind floating `safeAreaInset` Liquid Glass bars.

2. **`.searchable(...)` Deadlock Prevention (`Tab(role: .search)`):**
   - NEVER attach `.searchable(...)` to views pushed inside a `NavigationStack` of a non-search tab when the root `TabView` contains `Tab(role: .search)`. On iOS 26 this deadlocks the main thread during push transitions (total app freeze).
   - On pushed screens (`ProfileFriendsView`, `ProfileCollectionsView`, etc.), use an inline capsule search bar (`HStack` + `magnifyingglass` + `TextField` + clear button) inside `ScrollView`, paired with `.toolbarVisibility(.hidden, for: .tabBar)`.

3. **`.confirmationDialog` vs `Menu` and `.alert`:**
   - On iOS 26, `.confirmationDialog` attached to a root `ScrollView` renders as a giant Liquid Glass speech-bubble popover anchored to the center of the screen.
   - For actions on a specific element (avatar, cover, card), wrap the element itself in a native `Menu { ... } label: { ... }` with SF Symbol labels.
   - For destructive confirmations (clear history, delete item), use `.alert(...)`.

4. **Layout & Image Geometry:**
   - NEVER put `.padding(.horizontal, ...)` outside `.containerRelativeFrame(.horizontal)` inside a vertical `ScrollView` (overflows horizontally).
   - NEVER apply unconstrained `.scaledToFill()` on `LazyImage` inside a `ZStack`. Wrap in `Color.clear.aspectRatio(...).overlay { PosterImage(...) }.clipped()` or `Color.black.overlay { ... }.clipped()`.
   - For centered snap carousels (`InterestingCarouselView`), use symmetric horizontal padding (`24pt`), explicit card width (`width - 48`), `.scrollPosition(id:, anchor: .center)`, and `.scrollTargetBehavior(.viewAligned(limitBehavior: .always))`.

5. **Lightbox & PhotoKit (`MediaLightboxView`, `ImageDownloadHelper`):**
   - Preserve aspect ratio with `.scaledToFit()`; keep horizontal paging on native `TabView(.page)` and attach vertical swipe-down dismiss via UIKit responder-chain `UIPanGestureRecognizer` on `UIViewController.view` (vertical-dominant filter so it never blocks horizontal paging or pinch zoom).
   - `ImageDownloadHelper` MUST stay `nonisolated` — calling `PHPhotoLibrary.shared().performChanges` from `@MainActor` crashes in Swift 6 (`_dispatch_assert_queue_fail`). Both `NSPhotoLibraryAddUsageDescription` and `NSPhotoLibraryUsageDescription` must remain in `project.yml`.

6. **Dock & Taptic Engine (`AnixraHaptics`):**
   - Keep `AppRoute.randomRelease.keepsTabBarVisible == true` so iOS 26.1+ `.tabViewBottomAccessory(isEnabled:)` integrates «Ещё случайный» natively into the dock (`.expanded` / `.inline` in the center gap).
   - Use semantic methods on `AnixraHaptics` (`dockTouchDown`, `dockBubbleSlide`, `dockRetap`, `dockTab`, `tabSwitch`, `voteUp/Down/Clear`, `bookmark`, `starRating`, `watchStart`, `playerAction`, `lightboxThreshold`, `success`, `error`) — never spam weak generic haptics.

7. **Swift 6 Type-Checker Guardrail:**
   - Never stack 10+ `.sheet` / `.alert` / `.confirmationDialog` / `.onChange` modifiers in one `body`. Split into 2–3 small `private var` layers and keep large headers broken into small `private func` views.
