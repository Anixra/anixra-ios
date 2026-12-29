import Foundation
import Nuke
import Observation
import UIKit

/// Fetches, caches, and crops Kodik storyboard sprite sheets for live scrubbing
/// thumbnail previews inside `PlayerTimeline` (Anixart 11.3 parity).
@Observable
@MainActor
final class StoryboardFrameLoader {
    private(set) var storyboard: EpisodeStoryboard?
    private(set) var previewImage: UIImage?

    @ObservationIgnored private var cachedSheets: [Int: CGImage] = [:]
    @ObservationIgnored private var lastFrameIndex: Int?
    @ObservationIgnored private var fetchTask: Task<Void, Never>?
    @ObservationIgnored private var loadTask: Task<Void, Never>?
    @ObservationIgnored private var prefetchTask: Task<Void, Never>?
    private static let maxCachedSheets = 6

    func reset() {
        fetchTask?.cancel()
        fetchTask = nil
        loadTask?.cancel()
        loadTask = nil
        prefetchTask?.cancel()
        prefetchTask = nil
        storyboard = nil
        previewImage = nil
        cachedSheets.removeAll()
        lastFrameIndex = nil
    }

    func clearPreview() {
        loadTask?.cancel()
        loadTask = nil
        previewImage = nil
        lastFrameIndex = nil
    }

    func loadMetadata(api: AnixartAPIClient, releaseId: Int, sourceId: Int, position: Int) {
        reset()
        fetchTask = Task { @MainActor [weak self] in
            guard let response = try? await api.episodeStoryboard(
                releaseId: releaseId,
                sourceId: sourceId,
                position: position
            ),
                  !Task.isCancelled,
                  let board = response.storyboard,
                  board.hasFrames else {
                return
            }
            self?.storyboard = board
        }
    }

    func updatePreview(time: Double, duration: Double) {
        guard let storyboard, storyboard.hasFrames, duration.isFinite, duration > 0 else {
            return
        }
        let frame = storyboard.frameAt(
            positionMs: Int(max(0, time) * 1000),
            durationMs: Int(duration * 1000)
        )
        guard frame != lastFrameIndex else { return }
        lastFrameIndex = frame

        let sheetIndex = frame / storyboard.framesPerSheet
        if let cg = cachedSheets[sheetIndex] {
            cropAndDisplay(cg, frame: frame, storyboard: storyboard)
            prefetchSheetIfNeeded(sheetIndex + 1, storyboard: storyboard)
            return
        }

        guard let url = storyboard.sheetURL(number: sheetIndex) else { return }
        loadTask?.cancel()
        loadTask = Task { @MainActor [weak self] in
            guard let image = try? await ImagePipeline.shared.image(for: url),
                  let cg = image.cgImage,
                  !Task.isCancelled,
                  let self,
                  self.storyboard == storyboard else {
                return
            }
            self.storeSheet(cg, at: sheetIndex)
            if self.lastFrameIndex == frame {
                self.cropAndDisplay(cg, frame: frame, storyboard: storyboard)
            }
            self.prefetchSheetIfNeeded(sheetIndex + 1, storyboard: storyboard)
        }
    }

    private func cropAndDisplay(_ sheet: CGImage, frame: Int, storyboard: EpisodeStoryboard) {
        let rect = storyboard.cropRect(
            forFrame: frame,
            sheetSize: CGSize(width: sheet.width, height: sheet.height)
        )
        if let cropped = sheet.cropping(to: rect.integral) {
            previewImage = UIImage(cgImage: cropped)
        }
    }

    private func storeSheet(_ sheet: CGImage, at index: Int) {
        cachedSheets[index] = sheet
        if cachedSheets.count > Self.maxCachedSheets,
           let furthest = cachedSheets.keys.max(by: { abs($0 - index) < abs($1 - index) }) {
            cachedSheets.removeValue(forKey: furthest)
        }
    }

    private func prefetchSheetIfNeeded(_ index: Int, storyboard: EpisodeStoryboard) {
        guard cachedSheets[index] == nil, let url = storyboard.sheetURL(number: index) else { return }
        prefetchTask?.cancel()
        prefetchTask = Task { @MainActor [weak self] in
            guard let image = try? await ImagePipeline.shared.image(for: url),
                  let cg = image.cgImage,
                  !Task.isCancelled,
                  let self,
                  self.storyboard == storyboard else {
                return
            }
            self.storeSheet(cg, at: index)
        }
    }
}
