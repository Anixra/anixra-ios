import Nuke
import Photos
import SwiftUI
import UIKit

/// Centralized native iOS haptic feedback triggers (automatically respects
/// the system's Settings → Sounds & Haptics → System Haptics toggle).
@MainActor
enum AnixraHaptics {
    static func selection() {
        let generator = UISelectionFeedbackGenerator()
        generator.selectionChanged()
    }

    static func light() {
        let generator = UIImpactFeedbackGenerator(style: .light)
        generator.impactOccurred()
    }

    static func medium() {
        let generator = UIImpactFeedbackGenerator(style: .medium)
        generator.impactOccurred()
    }

    static func success() {
        let generator = UINotificationFeedbackGenerator()
        generator.notificationOccurred(.success)
    }

    static func error() {
        let generator = UINotificationFeedbackGenerator()
        generator.notificationOccurred(.error)
    }
}

/// Downloads/reads an image through Nuke's shared pipeline and saves it to
/// the Photos library (`addOnly` permission) or copies it to the pasteboard.
@MainActor
enum ImageDownloadHelper {
    enum SaveError: LocalizedError {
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

    static func fetchImage(from url: URL?) async throws -> UIImage {
        guard let url else { throw SaveError.invalidURL }
        do {
            return try await ImagePipeline.shared.image(for: url)
        } catch {
            throw SaveError.downloadFailed
        }
    }

    static func saveToPhotos(url: URL?) async throws {
        let image = try await fetchImage(from: url)
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else {
            throw SaveError.permissionDenied
        }
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetChangeRequest.creationRequestForAsset(from: image)
        }
    }

    static func copyToPasteboard(url: URL?) async throws {
        let image = try await fetchImage(from: url)
        UIPasteboard.general.image = image
    }
}
