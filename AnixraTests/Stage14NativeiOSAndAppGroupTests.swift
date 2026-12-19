import Foundation
import Testing
@testable import Anixra

@Suite("Stage 14: GBox-safe App Group, Widgets, Background Notifications & Spotlight")
struct Stage14NativeiOSAndAppGroupTests {
    private func makeMobileProvision(groups: [String]) -> Data {
        let groupItems = groups.map { "<string>\($0)</string>" }.joined(separator: "\n")
        let plist = """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0">
        <dict>
            <key>Entitlements</key>
            <dict>
                <key>com.apple.security.application-groups</key>
                <array>
                    \(groupItems)
                </array>
            </dict>
        </dict>
        </plist>
        """
        var blob = Data([0x30, 0x82, 0x01, 0x00, 0x06, 0x09]) // synthetic PKCS#7 prefix
        blob.append(Data(plist.utf8))
        blob.append(Data([0xA0, 0x03, 0x02, 0x01, 0x01])) // synthetic trailing signature bytes
        return blob
    }

    @Test("extractAppGroups parses single and multiple GBox groups from CMS-wrapped plist")
    func extractAppGroupsFromMobileProvision() {
        let single = makeMobileProvision(groups: ["group.app.anixra.ios"])
        #expect(AnixraSharedContainer.extractAppGroups(fromMobileProvisionData: single) == ["group.app.anixra.ios"])

        let multi = makeMobileProvision(groups: [
            "  group.com.gbox.shared  ",
            "group.com.gbox.shared",
            "",
            "group.app.anixra.custom",
        ])
        #expect(AnixraSharedContainer.extractAppGroups(fromMobileProvisionData: multi) == [
            "group.com.gbox.shared",
            "group.app.anixra.custom",
        ])

        #expect(AnixraSharedContainer.extractAppGroups(fromMobileProvisionData: Data()).isEmpty)
        #expect(AnixraSharedContainer.extractAppGroups(fromMobileProvisionData: Data("not a plist".utf8)).isEmpty)
    }

    @Test("Shared container strictly isolates every namespace under <base>/Anixra/<module>/")
    func namespaceIsolationAndClear() throws {
        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("anixra-stage14-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let container = AnixraSharedContainer(
            baseURL: tempRoot,
            appGroupID: "group.com.gbox.shared",
            mode: .appGroup,
            detectedProfileGroups: ["group.com.gbox.shared"]
        )

        let continueSnapshot = WidgetContinueWatchingSnapshot(
            items: [WidgetContinueItem(id: 101, title: "Фрирен", episodeLabel: "Серия 5", progress: 0.5, updatedAt: Date(timeIntervalSince1970: 1_700_000_000))],
            updatedAt: Date(timeIntervalSince1970: 1_700_000_000)
        )
        let bgState = BackgroundNotificationState(lastNotifiedUnreadCount: 4, lastCheckedAt: Date(timeIntervalSince1970: 1_700_000_010))
        let spotState = SpotlightIndexState(indexedCount: 12, lastIndexedAt: Date(timeIntervalSince1970: 1_700_000_020))

        #expect(container.write(continueSnapshot, to: .widgets, fileName: WidgetSnapshotFile.continueWatching))
        #expect(container.write(bgState, to: .background, fileName: BackgroundRefreshManager.stateFileName))
        #expect(container.write(spotState, to: .spotlight, fileName: SpotlightIndexer.stateFileName))

        for namespace in AnixraStorageNamespace.allCases {
            let dirPath = container.directoryURL(for: namespace).path
            #expect(dirPath.contains("/Anixra/\(namespace.rawValue)"))
        }

        // Unrelated app file in the shared GBox root must remain untouched.
        let otherAppFile = tempRoot.appendingPathComponent("other-app.json")
        try Data("{}".utf8).write(to: otherAppFile)

        // Clearing one namespace must not affect others or the shared root.
        container.clear(namespace: .background)
        #expect(container.read(BackgroundNotificationState.self, from: .background, fileName: BackgroundRefreshManager.stateFileName) == nil)
        #expect(container.read(WidgetContinueWatchingSnapshot.self, from: .widgets, fileName: WidgetSnapshotFile.continueWatching) == continueSnapshot)
        #expect(container.read(SpotlightIndexState.self, from: .spotlight, fileName: SpotlightIndexer.stateFileName) == spotState)
        #expect(FileManager.default.fileExists(atPath: otherAppFile.path))
    }

    @Test("Widget snapshots round-trip and widget deep links route cleanly")
    func widgetSnapshotsAndDeepLinks() {
        let schedule = WidgetScheduleSnapshot(
            weekday: 6,
            weekdayTitle: "Пятница",
            items: [
                WidgetScheduleItem(id: 77, title: "Дандадан", episodeSummary: "9 из 12 эп.", grade: 4.8, category: "Сериал"),
            ],
            updatedAt: Date(timeIntervalSince1970: 1_700_000_100)
        )

        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("anixra-widget-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let container = AnixraSharedContainer(baseURL: tempRoot, appGroupID: nil, mode: .localFallback)
        #expect(container.write(schedule, to: .widgets, fileName: WidgetSnapshotFile.schedule))
        #expect(container.read(WidgetScheduleSnapshot.self, from: .widgets, fileName: WidgetSnapshotFile.schedule) == schedule)

        #expect(AnixartLinkRouter.resolve(WidgetDeepLinks.releaseURL(id: 42)) == .route(.release(42)))
        #expect(AnixartLinkRouter.resolve(WidgetDeepLinks.scheduleURL) == .route(.schedule))
        #expect(AnixartLinkRouter.resolve(WidgetDeepLinks.notificationsURL) == .route(.notifications))
        #expect(AnixartLinkRouter.resolve(WidgetDeepLinks.bookmarksURL) == .tab(.bookmarks))
    }

    @Test("BackgroundNotificationState alerts only on unread increase and resets on zero")
    func backgroundNotificationDelta() {
        var state = BackgroundNotificationState()
        #expect(state.evaluate(unreadCount: 0) == nil)
        #expect(state.evaluate(unreadCount: 2) == 2)
        #expect(state.evaluate(unreadCount: 2) == nil)
        #expect(state.evaluate(unreadCount: 5) == 5)
        #expect(state.evaluate(unreadCount: 3) == nil)
        #expect(state.lastNotifiedUnreadCount == 3)
        #expect(state.evaluate(unreadCount: 0) == nil)
        #expect(state.lastNotifiedUnreadCount == 0)
        #expect(state.evaluate(unreadCount: 1) == 1)
    }

    @Test("SpotlightIndexer unique identifier round-trips positive release IDs")
    func spotlightIdentifiers() {
        let id = SpotlightIndexer.uniqueIdentifier(for: 20927)
        #expect(id == "anixra-release-20927")
        #expect(SpotlightIndexer.releaseID(fromUniqueIdentifier: id) == 20927)
        #expect(SpotlightIndexer.releaseID(fromUniqueIdentifier: "other-app-20927") == nil)
        #expect(SpotlightIndexer.releaseID(fromUniqueIdentifier: "anixra-release-0") == nil)
        #expect(SpotlightIndexer.releaseID(fromUniqueIdentifier: "anixra-release-abc") == nil)
    }

    @Test("extractAppGroups parses Mach-O CSMAGIC_EMBEDDED_ENTITLEMENTS even without mobileprovision")
    func extractAppGroupsFromCodeSignature() {
        let plist = """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0">
        <dict>
            <key>com.apple.security.application-groups</key>
            <array>
                <string>group.com.gbox.signed</string>
                <string>group.com.gbox.signed</string>
            </array>
        </dict>
        </plist>
        """
        let plistBytes = Data(plist.utf8)
        let totalLength = UInt32(8 + plistBytes.count)

        var binary = Data([0xCF, 0xFA, 0xED, 0xFE, 0x0C, 0x00]) // synthetic Mach-O prefix
        binary.append(Data([0xFA, 0xDE, 0x71, 0x71]))           // CSMAGIC_EMBEDDED_ENTITLEMENTS
        binary.append(Data([
            UInt8((totalLength >> 24) & 0xFF),
            UInt8((totalLength >> 16) & 0xFF),
            UInt8((totalLength >> 8) & 0xFF),
            UInt8(totalLength & 0xFF),
        ]))
        binary.append(plistBytes)
        // Trailing false-positive magic bytes with invalid length must be skipped cleanly.
        binary.append(Data([0xFA, 0xDE, 0x71, 0x71, 0xFF, 0xFF, 0xFF, 0xFF]))

        #expect(AnixraSharedContainer.extractAppGroups(fromCodeSignatureData: binary) == ["group.com.gbox.signed"])
        #expect(AnixraSharedContainer.extractAppGroups(fromCodeSignatureData: Data()).isEmpty)
        #expect(AnixraSharedContainer.extractAppGroups(fromCodeSignatureData: Data([0xFA, 0xDE, 0x71, 0x71, 0x00, 0x00, 0x00, 0x04])).isEmpty)
    }

    @Test("DiagnosticsReport includes App Group storage summary when present")
    func diagnosticsReportIncludesStorageSummary() {
        let report = DiagnosticsReport(
            appVersion: "1.0.0",
            build: "1",
            apiVersionCode: AnixartAPIClient.versionCode,
            mirrorHost: "api.anixsekai.com",
            mirrorCount: 3,
            account: "гость",
            failures: [],
            storageSummary: "App Group (group.com.gbox.shared)"
        )
        #expect(report.text().contains("Хранилище: App Group (group.com.gbox.shared)"))
    }

    @Test("AppSettingsStore persists background notifications and Spotlight toggles")
    @MainActor
    func settingsPersistence() {
        let suiteName = "app.anixra.tests.stage14.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = AppSettingsStore(defaults: defaults, systemAlternateIconName: nil)
        #expect(store.backgroundNotificationsEnabled == false)
        #expect(store.spotlightIndexingEnabled == false)

        store.setBackgroundNotificationsEnabled(true)
        store.setSpotlightIndexingEnabled(true)

        let reloaded = AppSettingsStore(defaults: defaults, systemAlternateIconName: nil)
        #expect(reloaded.backgroundNotificationsEnabled == true)
        #expect(reloaded.spotlightIndexingEnabled == true)
    }
}
