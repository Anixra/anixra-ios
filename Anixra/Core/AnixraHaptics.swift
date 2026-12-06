import Nuke
import Photos
import SwiftUI
import UIKit

/// Centralized native iOS Taptic Engine haptic vocabulary using persistent
/// pre-warmed generators so every action has a crisp, distinct tactile signature
/// (automatically respects Settings → Sounds & Haptics → System Haptics).
@MainActor
enum AnixraHaptics {
    private static let rigidGenerator = UIImpactFeedbackGenerator(style: .rigid)
    private static let mediumGenerator = UIImpactFeedbackGenerator(style: .medium)
    private static let softGenerator = UIImpactFeedbackGenerator(style: .soft)
    private static let lightGenerator = UIImpactFeedbackGenerator(style: .light)
    private static let notificationGenerator = UINotificationFeedbackGenerator()

    // MARK: - Dock & Navigation

    /// Subtle touch-down cushion when placing a finger on the Liquid Glass dock.
    static func dockTouchDown() {
        softGenerator.impactOccurred(intensity: 0.48)
        softGenerator.prepare()
    }

    /// Tactile detent tick each time the Liquid Glass lens slides over a new tab slot.
    static func dockBubbleSlide() {
        rigidGenerator.impactOccurred(intensity: 0.66)
        rigidGenerator.prepare()
    }

    /// Re-tapping the already-open tab in the dock (popping to root vs already at root).
    static func dockRetap(isAtRoot: Bool) {
        if isAtRoot {
            softGenerator.impactOccurred(intensity: 0.54)
            softGenerator.prepare()
        } else {
            mediumGenerator.impactOccurred(intensity: 0.72)
            mediumGenerator.prepare()
        }
    }

    /// Distinct tactile signatures for the iOS 26 Liquid Glass dock:
    /// - Content tabs (Главная / Обзор / Моё / Лента): crisp mechanical detent.
    /// - Search tab (expanding the glass search bar): deeper elastic press.
    static func dockTab(isSearch: Bool) {
        if isSearch {
            mediumGenerator.impactOccurred(intensity: 0.88)
            mediumGenerator.prepare()
        } else {
            rigidGenerator.impactOccurred(intensity: 0.76)
            rigidGenerator.prepare()
        }
    }

    /// Playful, confident click for the "Ещё случайный" dock accessory / Random tile.
    static func dockRandomRoll() {
        rigidGenerator.impactOccurred(intensity: 0.92)
        rigidGenerator.prepare()
    }

    /// Sub-tab / glass segmented pill / filter chip switch (gentler than the main dock).
    static func tabSwitch() {
        rigidGenerator.impactOccurred(intensity: 0.56)
        rigidGenerator.prepare()
    }

    // MARK: - Semantic Content Actions

    /// Upvote, add to favorites, subscribe.
    static func voteUp() {
        mediumGenerator.impactOccurred(intensity: 0.76)
        mediumGenerator.prepare()
    }

    /// Downvote — physically softer and lower than upvote.
    static func voteDown() {
        softGenerator.impactOccurred(intensity: 0.64)
        softGenerator.prepare()
    }

    /// Removing a vote, unfavoriting, unsubscribing — light release.
    static func voteClear() {
        softGenerator.impactOccurred(intensity: 0.42)
        softGenerator.prepare()
    }

    /// Saving a release into a bookmark list.
    static func bookmark() {
        mediumGenerator.impactOccurred(intensity: 0.78)
        mediumGenerator.prepare()
    }

    /// 1...5 star release rating: subtly scales reward feel with star count.
    static func starRating(_ stars: Int) {
        let clamped = min(max(stars, 1), 5)
        let intensity = 0.48 + Double(clamped) * 0.095
        mediumGenerator.impactOccurred(intensity: intensity)
        mediumGenerator.prepare()
    }

    /// Starting playback ("Смотреть" / "Продолжить просмотр").
    static func watchStart() {
        mediumGenerator.impactOccurred(intensity: 0.85)
        mediumGenerator.prepare()
    }

    /// Discrete player gestures/buttons (±10s skip, skip opening, next/prev episode).
    static func playerAction() {
        lightGenerator.impactOccurred(intensity: 0.72)
        lightGenerator.prepare()
    }

    /// Crossing the swipe-down dismiss threshold in full-screen media viewer.
    static func lightboxThreshold() {
        softGenerator.impactOccurred(intensity: 0.68)
        softGenerator.prepare()
    }

    // MARK: - General Primitives

    static func selection() {
        tabSwitch()
    }

    static func light() {
        lightGenerator.impactOccurred(intensity: 0.72)
        lightGenerator.prepare()
    }

    static func medium() {
        mediumGenerator.impactOccurred(intensity: 0.85)
        mediumGenerator.prepare()
    }

    static func success() {
        notificationGenerator.notificationOccurred(.success)
        notificationGenerator.prepare()
    }

    static func error() {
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
