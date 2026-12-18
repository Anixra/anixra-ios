import Foundation

/// Logical storage areas strictly isolated inside `<container>/Anixra/<namespace>/`.
/// Keeping every subsystem in its own subfolder ensures Anixra modules never collide
/// with one another or with unrelated apps that share the same GBox App Group.
enum AnixraStorageNamespace: String, CaseIterable, Sendable {
    case widgets = "widgets"
    case background = "background"
    case spotlight = "spotlight"
    case preferences = "preferences"
}

enum AnixraContainerMode: String, Sendable {
    case appGroup
    case localFallback

    var title: String {
        switch self {
        case .appGroup: "App Group"
        case .localFallback: "Локальный контейнер"
        }
    }
}

struct AnixraContainerDiagnostics: Equatable, Sendable {
    let mode: AnixraContainerMode
    let appGroupID: String?
    let detectedProfileGroups: [String]
    let anixraRootPath: String
}

/// Resolves the shared storage root dynamically so sideloaded builds signed by GBox,
/// ESign, AltStore, or SideStore automatically discover whatever App Group ID is
/// embedded in their provisioning profile without hardcoding a developer Team ID.
///
/// When no App Group entitlement is present (for example on Simulator or unsigned
/// CI builds), it gracefully falls back to the app's own `Application Support/Anixra`.
final class AnixraSharedContainer: Sendable {
    static let shared = AnixraSharedContainer()

    let mode: AnixraContainerMode
    let appGroupID: String?
    let detectedProfileGroups: [String]
    let anixraRootURL: URL

    var diagnostics: AnixraContainerDiagnostics {
        AnixraContainerDiagnostics(
            mode: mode,
            appGroupID: appGroupID,
            detectedProfileGroups: detectedProfileGroups,
            anixraRootPath: anixraRootURL.path
        )
    }

    init(bundle: Bundle = .main, fileManager: FileManager = .default) {
        let profileGroups = Self.profileAppGroupIDs(bundle: bundle, fileManager: fileManager)
        let candidates = Self.candidateAppGroupIDs(bundle: bundle, profileGroups: profileGroups)

        var resolvedGroupID: String?
        var resolvedBaseURL: URL?

        for groupID in candidates {
            guard let containerURL = fileManager.containerURL(forSecurityApplicationGroupIdentifier: groupID) else {
                continue
            }
            let rootURL = containerURL.appendingPathComponent("Anixra", isDirectory: true)
            do {
                try fileManager.createDirectory(at: rootURL, withIntermediateDirectories: true)
                resolvedGroupID = groupID
                resolvedBaseURL = containerURL
                break
            } catch {
                continue
            }
        }

        if let resolvedGroupID, let resolvedBaseURL {
            self.mode = .appGroup
            self.appGroupID = resolvedGroupID
            self.detectedProfileGroups = profileGroups
            self.anixraRootURL = resolvedBaseURL.appendingPathComponent("Anixra", isDirectory: true)
        } else {
            let fallbackBase = (try? fileManager.url(
                for: .applicationSupportDirectory,
                in: .userDomainMask,
                appropriateFor: nil,
                create: true
            )) ?? fileManager.temporaryDirectory
            let rootURL = fallbackBase.appendingPathComponent("Anixra", isDirectory: true)
            try? fileManager.createDirectory(at: rootURL, withIntermediateDirectories: true)
            self.mode = .localFallback
            self.appGroupID = nil
            self.detectedProfileGroups = profileGroups
            self.anixraRootURL = rootURL
        }
    }

    /// Testable initializer allowing isolated temporary directory verification.
    init(
        baseURL: URL,
        appGroupID: String?,
        mode: AnixraContainerMode,
        detectedProfileGroups: [String] = []
    ) {
        self.mode = mode
        self.appGroupID = appGroupID
        self.detectedProfileGroups = detectedProfileGroups
        self.anixraRootURL = baseURL.appendingPathComponent("Anixra", isDirectory: true)
    }

    func directoryURL(for namespace: AnixraStorageNamespace) -> URL {
        anixraRootURL.appendingPathComponent(namespace.rawValue, isDirectory: true)
    }

    func fileURL(for namespace: AnixraStorageNamespace, fileName: String) -> URL {
        directoryURL(for: namespace).appendingPathComponent(fileName, isDirectory: false)
    }

    @discardableResult
    func write<T: Encodable>(
        _ value: T,
        to namespace: AnixraStorageNamespace,
        fileName: String,
        fileManager: FileManager = .default
    ) -> Bool {
        let dir = directoryURL(for: namespace)
        do {
            try fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            let data = try encoder.encode(value)
            let destination = dir.appendingPathComponent(fileName, isDirectory: false)
            try data.write(to: destination, options: [.atomic])
            return true
        } catch {
            return false
        }
    }

    func read<T: Decodable>(
        _ type: T.Type,
        from namespace: AnixraStorageNamespace,
        fileName: String
    ) -> T? {
        let url = fileURL(for: namespace, fileName: fileName)
        guard let data = try? Data(contentsOf: url) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(type, from: data)
    }

    func clear(namespace: AnixraStorageNamespace, fileManager: FileManager = .default) {
        let dir = directoryURL(for: namespace)
        try? fileManager.removeItem(at: dir)
    }

    // MARK: - Dynamic Provisioning Profile Discovery

    /// Parses the embedded XML plist from a PKCS#7-wrapped `embedded.mobileprovision`
    /// binary blob and returns `Entitlements["com.apple.security.application-groups"]`.
    nonisolated static func extractAppGroups(fromMobileProvisionData data: Data) -> [String] {
        guard !data.isEmpty,
              let startMarker = "<plist".data(using: .ascii),
              let endMarker = "</plist>".data(using: .ascii),
              let startRange = data.range(of: startMarker),
              let endRange = data.range(of: endMarker, in: startRange.lowerBound..<data.endIndex)
        else {
            return []
        }

        let plistData = data.subdata(in: startRange.lowerBound..<endRange.upperBound)
        guard let root = try? PropertyListSerialization.propertyList(from: plistData, options: [], format: nil),
              let dict = root as? [String: Any],
              let entitlements = dict["Entitlements"] as? [String: Any],
              let groups = entitlements["com.apple.security.application-groups"] as? [String]
        else {
            return []
        }

        return deduplicatedTrimmed(groups)
    }

    nonisolated static func profileAppGroupIDs(
        bundle: Bundle = .main,
        fileManager: FileManager = .default
    ) -> [String] {
        var collected: [String] = []

        if let ownProfileURL = bundle.url(forResource: "embedded", withExtension: "mobileprovision"),
           let data = try? Data(contentsOf: ownProfileURL) {
            collected.append(contentsOf: extractAppGroups(fromMobileProvisionData: data))
        }

        // If running inside an embedded app extension (`.appex`), also inspect the
        // host `.app` bundle's provisioning profile as a fallback.
        if bundle.bundleURL.pathExtension.lowercased() == "appex" {
            let hostProfileURL = bundle.bundleURL
                .deletingLastPathComponent() // PlugIns/
                .deletingLastPathComponent() // Anixra.app/
                .appendingPathComponent("embedded.mobileprovision")
            if fileManager.fileExists(atPath: hostProfileURL.path),
               let data = try? Data(contentsOf: hostProfileURL) {
                collected.append(contentsOf: extractAppGroups(fromMobileProvisionData: data))
            }
        }

        return deduplicatedTrimmed(collected)
    }

    nonisolated static func candidateAppGroupIDs(
        bundle: Bundle = .main,
        profileGroups: [String]? = nil
    ) -> [String] {
        var candidates = profileGroups ?? profileAppGroupIDs(bundle: bundle)

        if let infoGroups = bundle.object(forInfoDictionaryKey: "AnixraAppGroupIDs") as? [String] {
            candidates.append(contentsOf: infoGroups)
        }

        let rawBundleID = bundle.bundleIdentifier ?? "app.anixra.ios"
        let baseBundleID = rawBundleID.hasSuffix(".widgets")
            ? String(rawBundleID.dropLast(".widgets".count))
            : rawBundleID
        candidates.append("group.\(baseBundleID)")

        return deduplicatedTrimmed(candidates)
    }

    private nonisolated static func deduplicatedTrimmed(_ values: [String]) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for raw in values {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, seen.insert(trimmed).inserted else { continue }
            result.append(trimmed)
        }
        return result
    }
}
