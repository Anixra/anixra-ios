import Nuke
import Photos
import SwiftUI
import UIKit

/// Centralized native iOS Taptic Engine haptic triggers using persistent
/// pre-warmed generators so every tap feels crisp and immediate (automatically
/// respects Settings → Sounds & Haptics → System Haptics).
@MainActor
enum AnixraHaptics {
    private static let rigidGenerator = UIImpactFeedbackGenerator(style: .rigid)
    private static let mediumGenerator = UIImpactFeedbackGenerator(style: .medium)
    private static let notificationGenerator = UINotificationFeedbackGenerator()

    static func selection() {
        rigidGenerator.impactOccurred(intensity: 0.68)
        rigidGenerator.prepare()
    }

    static func light() {
        mediumGenerator.impactOccurred(intensity: 0.74)
        mediumGenerator.prepare()
    }

    static func medium() {
        rigidGenerator.impactOccurred(intensity: 0.96)
        rigidGenerator.prepare()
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
