import Nuke
import Photos
import SwiftUI
import UIKit

/// Centralized native iOS Taptic Engine haptic vocabulary using persistent
/// pre-warmed generators so every action has a crisp, distinct tactile signature
/// (automatically respects Settings → Sounds & Haptics → System Haptics).
@MainActor
enum AnixraHaptics {
    /// Controlled by `AppSettingsStore.hapticsEnabled` (defaults to `true`).
    static var isEnabled: Bool = true

    private static let rigidGenerator = UIImpactFeedbackGenerator(style: .rigid)
    private static let mediumGenerator = UIImpactFeedbackGenerator(style: .medium)
    private static let softGenerator = UIImpactFeedbackGenerator(style: .soft)
    private static let lightGenerator = UIImpactFeedbackGenerator(style: .light)
    private static let selectionGenerator = UISelectionFeedbackGenerator()
    private static let notificationGenerator = UINotificationFeedbackGenerator()

    private static func fire(_ generator: UIImpactFeedbackGenerator, intensity: CGFloat) {
        guard isEnabled else { return }
        generator.impactOccurred(intensity: intensity)
        generator.prepare()
    }

    // MARK: - Dock & Navigation

    /// Subtle touch-down cushion when placing a finger on the Liquid Glass dock.
    static func dockTouchDown() {
        fire(softGenerator, intensity: 0.48)
    }

    /// Tactile detent tick each time the Liquid Glass lens slides over a new tab slot.
    static func dockBubbleSlide() {
        fire(rigidGenerator, intensity: 0.66)
    }

    /// Re-tapping the already-open tab in the dock (popping to root vs already at root).
    static func dockRetap(isAtRoot: Bool) {
        if isAtRoot {
            fire(softGenerator, intensity: 0.54)
        } else {
            fire(mediumGenerator, intensity: 0.72)
        }
    }

    /// Distinct tactile signatures for the iOS 26 Liquid Glass dock:
    /// - Content tabs (Главная / Обзор / Моё / Лента): crisp mechanical detent.
    /// - Search tab (expanding the glass search bar): deeper elastic press.
    static func dockTab(isSearch: Bool) {
        if isSearch {
            fire(mediumGenerator, intensity: 0.88)
        } else {
            fire(rigidGenerator, intensity: 0.76)
        }
    }

    /// Playful, confident click for the "Ещё случайный" dock accessory / Random tile.
    static func dockRandomRoll() {
        fire(rigidGenerator, intensity: 0.92)
    }

    /// Pushing onto a detail screen (release card, collection, article, profile, channel, settings).
    static func navigationTap() {
        fire(lightGenerator, intensity: 0.56)
    }

    /// Sub-tab / glass segmented pill / filter chip switch (gentler than the main dock).
    static func tabSwitch() {
        fire(rigidGenerator, intensity: 0.56)
    }

    /// Filter chips, showcase sections, schedule day pills, sort options, and scope switches.
    static func chipToggle(isSelected: Bool = true) {
        guard isEnabled else { return }
        if isSelected {
            selectionGenerator.selectionChanged()
            selectionGenerator.prepare()
        } else {
            fire(softGenerator, intensity: 0.40)
        }
    }

    /// Subtle magnetic snap for "Интересное" carousel cards and full-screen gallery pages.
    static func carouselSnap() {
        fire(softGenerator, intensity: 0.54)
    }

    // MARK: - Semantic Content Actions

    /// Primary capsule CTAs ("Смотреть", "Продолжить", "Подписаться", "Добавить в друзья").
    static func primaryCTA() {
        fire(mediumGenerator, intensity: 0.84)
    }

    /// Upvote, subscribe confirmation.
    static func voteUp() {
        fire(mediumGenerator, intensity: 0.76)
    }

    /// Downvote — physically softer and lower than upvote.
    static func voteDown() {
        fire(softGenerator, intensity: 0.64)
    }

    /// Removing a vote, unfavoriting, unsubscribing — light release.
    static func voteClear() {
        fire(softGenerator, intensity: 0.42)
    }

    /// Toggling release or collection favorites.
    static func favoriteToggle(isFavorite: Bool) {
        if isFavorite {
            fire(rigidGenerator, intensity: 0.82)
        } else {
            fire(softGenerator, intensity: 0.42)
        }
    }

    /// Saving a release into a bookmark list (or clearing it).
    static func bookmark() {
        fire(mediumGenerator, intensity: 0.78)
    }

    /// Setting or removing a bookmark status.
    static func bookmarkChange(added: Bool) {
        if added {
            fire(mediumGenerator, intensity: 0.78)
        } else {
            fire(softGenerator, intensity: 0.44)
        }
    }

    /// Opening rich modal sheets, menus, or info popups.
    static func sheetPresent() {
        fire(softGenerator, intensity: 0.46)
    }

    /// Opening menus or pickers.
    static func menuOpen() {
        fire(softGenerator, intensity: 0.46)
    }

    /// Copying text, URLs, or invoking share confirmations.
    static func copyOrShare() {
        fire(rigidGenerator, intensity: 0.68)
    }

    /// Revealing an inline spoiler block or spoiler comment.
    static func spoilerReveal() {
        fire(softGenerator, intensity: 0.52)
    }

    /// 1...5 star release rating: subtly scales reward feel with star count.
    static func starRating(_ stars: Int) {
        let clamped = min(max(stars, 1), 5)
        let intensity = 0.48 + Double(clamped) * 0.095
        fire(mediumGenerator, intensity: intensity)
    }

    /// Starting playback ("Смотреть" / "Продолжить просмотр").
    static func watchStart() {
        fire(mediumGenerator, intensity: 0.85)
    }

    /// Discrete player gestures/buttons (±10s skip, skip opening, next/prev episode).
    static func playerAction() {
        fire(lightGenerator, intensity: 0.72)
    }

    /// Crossing the swipe-down dismiss threshold in full-screen media viewer.
    static func lightboxThreshold() {
        fire(softGenerator, intensity: 0.68)
    }

    // MARK: - General Primitives

    static func selection() {
        chipToggle(isSelected: true)
    }

    static func light() {
        fire(lightGenerator, intensity: 0.72)
    }

    static func medium() {
        fire(mediumGenerator, intensity: 0.85)
    }

    static func warning() {
        guard isEnabled else { return }
        notificationGenerator.notificationOccurred(.warning)
        notificationGenerator.prepare()
    }

    static func success() {
        guard isEnabled else { return }
        notificationGenerator.notificationOccurred(.success)
        notificationGenerator.prepare()
    }

    static func error() {
        guard isEnabled else { return }
        notificationGenerator.notificationOccurred(.error)
        notificationGenerator.prepare()
    }
}

/// Nonisolated image download & Photos library saver.
///
/// IMPORTANT: Kept strictly `nonisolated` (never `@MainActor`) because
/// `PHPhotoLibrary.shared().performChanges` invokes its closure on PhotoKit's
/// background queue — a `@MainActor`-isolated closure crashes in Swift 6 with
/// a runtime executor assertion (`_dispatch_assert_queue_fail`).
enum ImageDownloadHelper {
    enum SaveError: LocalizedError, Sendable {
        case invalidURL
        case permissionDenied
        case downloadFailed

        var errorDescription: String? {
            switch self {
            case .invalidURL: "Некорректная ссылка на изображение."
            case .permissionDenied: "Нет доступа к Фото. Разрешите добавление фото в Настройках."
            case .downloadFailed: "Не удалось загрузить изображение."
            }
        }
    }

    static func fetchImageData(from url: URL?) async throws -> (data: Data, image: UIImage) {
        guard let url else { throw SaveError.invalidURL }
        do {
            let (rawData, _) = try await ImagePipeline.shared.data(for: url)
            if let image = UIImage(data: rawData) {
                return (rawData, image)
            }
            let image = try await ImagePipeline.shared.image(for: url)
            guard let jpeg = image.jpegData(compressionQuality: 0.95) else {
                throw SaveError.downloadFailed
            }
            return (jpeg, image)
        } catch let err as SaveError {
            throw err
        } catch {
            throw SaveError.downloadFailed
        }
    }

    static func saveToPhotos(url: URL?) async throws {
        let (data, _) = try await fetchImageData(from: url)
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else {
            throw SaveError.permissionDenied
        }
        try await PHPhotoLibrary.shared().performChanges {
            let request = PHAssetCreationRequest.forAsset()
            request.addResource(with: .photo, data: data, options: nil)
        }
    }

    static func copyToPasteboard(url: URL?) async throws {
        let (_, image) = try await fetchImageData(from: url)
        await MainActor.run {
            UIPasteboard.general.image = image
        }
    }
}
