import Foundation
import CoreGraphics
import XCTest
@testable import BarTidyCore

final class BarTidyCoreTests: XCTestCase {
    private let screenBounds = CGRect(x: 0, y: 0, width: 1512, height: 982)

    private func makeExpandedGeometry() -> SpacerGeometry {
        SpacerGeometry(
            screenBounds: screenBounds,
            toggleFrame: CGRect(x: 1320, y: 0, width: 24, height: 24),
            hiddenSpacerFrame: CGRect(x: 1180, y: 0, width: 12, height: 24),
            alwaysHiddenSpacerFrame: CGRect(x: 1020, y: 0, width: 12, height: 24),
            isHiddenExpanded: true,
            isAlwaysHiddenExpanded: true
        )
    }

    private func makeCollapsedGeometry() -> SpacerGeometry {
        SpacerGeometry(
            screenBounds: screenBounds,
            toggleFrame: CGRect(x: 1320, y: 0, width: 24, height: 24),
            hiddenSpacerFrame: CGRect(x: -3800, y: 0, width: 5_000, height: 24),
            alwaysHiddenSpacerFrame: CGRect(x: -8820, y: 0, width: 5_000, height: 24),
            isHiddenExpanded: false,
            isAlwaysHiddenExpanded: false
        )
    }

    func testThreeZoneSectionClassificationWhenExpanded() {
        let geo = makeExpandedGeometry()
        XCTAssertEqual(SectionClassifier.classify(itemFrame: CGRect(x: 1240, y: 0, width: 24, height: 24), geometry: geo), .shown)
        XCTAssertEqual(SectionClassifier.classify(itemFrame: CGRect(x: 1100, y: 0, width: 24, height: 24), geometry: geo), .hidden)
        XCTAssertEqual(SectionClassifier.classify(itemFrame: CGRect(x: 940, y: 0, width: 24, height: 24), geometry: geo), .alwaysHidden)
    }

    func testTouchingSpacersDropPointDoesNotOvershootAlwaysHidden() throws {
        let touchingGeo = SpacerGeometry(
            screenBounds: screenBounds,
            toggleFrame: CGRect(x: 1044, y: 0, width: 22, height: 37),
            hiddenSpacerFrame: CGRect(x: 1024, y: 0, width: 20, height: 37),
            alwaysHiddenSpacerFrame: CGRect(x: 1004, y: 0, width: 20, height: 37),
            isHiddenExpanded: true,
            isAlwaysHiddenExpanded: true
        )
        let drop = try XCTUnwrap(SectionClassifier.dropPoint(for: .hidden, geometry: touchingGeo))
        XCTAssertGreaterThan(drop.x, touchingGeo.alwaysHiddenSpacerFrame!.midX)
        XCTAssertLessThanOrEqual(drop.x, touchingGeo.hiddenSpacerFrame!.minX)
    }

    func testIntraSectionRightmostDropPointForShownAndHidden() throws {
        let geo = makeExpandedGeometry()
        let shownLeft = MenuBarItemSnapshot(
            windowID: 101, pid: 10, bundleIdentifier: "com.example.a", ownerName: "A", windowTitle: "",
            identity: MenuBarItemIdentity(ownerKey: "com.example.a"),
            frame: CGRect(x: 1210, y: 0, width: 24, height: 24),
            isOffscreen: false, isSystemImmovable: false, currentSection: .shown
        )
        let shownRight = MenuBarItemSnapshot(
            windowID: 102, pid: 11, bundleIdentifier: "com.example.b", ownerName: "B", windowTitle: "",
            identity: MenuBarItemIdentity(ownerKey: "com.example.b"),
            frame: CGRect(x: 1240, y: 0, width: 24, height: 24),
            isOffscreen: false, isSystemImmovable: false, currentSection: .shown
        )
        let clock = MenuBarItemSnapshot(
            windowID: 103, pid: 12, bundleIdentifier: "com.apple.controlcenter", ownerName: "Clock", windowTitle: "Clock",
            identity: MenuBarItemIdentity(ownerKey: "com.apple.controlcenter", hintTitle: "Clock"),
            frame: CGRect(x: 1270, y: 0, width: 80, height: 24),
            isOffscreen: false, isSystemImmovable: true, currentSection: .shown
        )
        let hiddenLeft = MenuBarItemSnapshot(
            windowID: 201, pid: 20, bundleIdentifier: "com.example.c", ownerName: "C", windowTitle: "",
            identity: MenuBarItemIdentity(ownerKey: "com.example.c"),
            frame: CGRect(x: 1060, y: 0, width: 24, height: 24),
            isOffscreen: false, isSystemImmovable: false, currentSection: .hidden
        )
        let hiddenRight = MenuBarItemSnapshot(
            windowID: 202, pid: 21, bundleIdentifier: "com.example.d", ownerName: "D", windowTitle: "",
            identity: MenuBarItemIdentity(ownerKey: "com.example.d"),
            frame: CGRect(x: 1152, y: 0, width: 24, height: 24),
            isOffscreen: false, isSystemImmovable: false, currentSection: .hidden
        )
        let all = [shownLeft, shownRight, clock, hiddenLeft, hiddenRight]

        XCTAssertNil(SectionClassifier.intraSectionRightmostDropPoint(for: .shown, movingWindowID: 102, liveItems: all, geometry: geo))
        let shownDrop = try XCTUnwrap(SectionClassifier.intraSectionRightmostDropPoint(for: .shown, movingWindowID: 101, liveItems: all, geometry: geo))
        XCTAssertGreaterThan(shownDrop.x, shownRight.frame.midX)
        XCTAssertLessThan(shownDrop.x, clock.frame.minX)

        XCTAssertNil(SectionClassifier.intraSectionRightmostDropPoint(for: .hidden, movingWindowID: 202, liveItems: all, geometry: geo))
        let hiddenDrop = try XCTUnwrap(SectionClassifier.intraSectionRightmostDropPoint(for: .hidden, movingWindowID: 201, liveItems: all, geometry: geo))
        XCTAssertGreaterThan(hiddenDrop.x, hiddenRight.frame.midX)
        XCTAssertLessThanOrEqual(hiddenDrop.x, geo.hiddenSpacerFrame!.minX - 2.0)
    }

    func testRelaunchedAppTrappedOffscreenIsRescued() {
        let engine = ReconcilerEngine()
        var prefs = BarTidyPreferences()
        prefs.autoHealOnAppLaunch = true
        prefs.defaultSectionForNewItems = .shown

        let identity = MenuBarItemIdentity(ownerKey: "com.example.chat", itemIndex: 0)
        let t0 = Date(timeIntervalSince1970: 1_700_000_000)

        engine.recordMoveOutcome(
            for: identity,
            outcome: .failedDidNotMove(before: CGRect(x: 1100, y: 0, width: 24, height: 24), after: CGRect(x: 1100, y: 0, width: 24, height: 24)),
            at: t0
        )
        XCTAssertNotNil(engine.currentRetryRecord(for: identity))

        engine.handleAppTerminated(ownerKey: "com.example.chat")
        XCTAssertNil(engine.currentRetryRecord(for: identity))

        let t1 = t0.addingTimeInterval(2.0)
        engine.handleAppLaunched(ownerKey: "com.example.chat", at: t1)

        let trapped = MenuBarItemSnapshot(
            windowID: 2002, pid: 9999, bundleIdentifier: "com.example.chat", ownerName: "ChatApp",
            windowTitle: "Item-0", identity: identity, frame: CGRect(x: -4100, y: 0, width: 24, height: 24),
            isOffscreen: true, isSystemImmovable: false, currentSection: .hidden
        )

        let plan = engine.planActions(items: [trapped], preferences: prefs, geometry: makeCollapsedGeometry(), now: t1.addingTimeInterval(0.5), rescueOnly: true)
        XCTAssertTrue(plan.needsTemporaryExpand)
        XCTAssertEqual(plan.actions.count, 1)
        XCTAssertEqual(plan.actions[0].destination, .shown)
        XCTAssertEqual(plan.actions[0].reason, .rescuedRelaunchedApp)
    }

    func testBackgroundRescueOnlyNeverDisturbsHiddenItems() {
        let engine = ReconcilerEngine()
        var prefs = BarTidyPreferences()
        prefs.alwaysHiddenEnabled = true
        let hiddenId = MenuBarItemIdentity(ownerKey: "com.example.hidden", itemIndex: 0)
        prefs.itemRules[hiddenId.persistenceKey] = .hidden

        let snap = MenuBarItemSnapshot(
            windowID: 6001, pid: 8001, bundleIdentifier: "com.example.hidden", ownerName: "HiddenApp",
            windowTitle: "", identity: hiddenId, frame: CGRect(x: -9000, y: 0, width: 22, height: 37),
            isOffscreen: true, isSystemImmovable: false, currentSection: .alwaysHidden
        )

        let plan = engine.planActions(items: [snap], preferences: prefs, geometry: makeCollapsedGeometry(), rescueOnly: true)
        XCTAssertTrue(plan.actions.isEmpty)
    }

    func testCircuitBreakerBlocksMassRunawayMoves() {
        let engine = ReconcilerEngine(maxUnruledRescuesPerPass: 3)
        var prefs = BarTidyPreferences()
        prefs.autoHealOnAppLaunch = true
        prefs.defaultSectionForNewItems = .shown

        var items: [MenuBarItemSnapshot] = []
        for i in 0..<10 {
            items.append(MenuBarItemSnapshot(
                windowID: UInt32(5000 + i), pid: Int32(7000 + i),
                bundleIdentifier: "com.example.app\(i)", ownerName: "App\(i)", windowTitle: "",
                identity: MenuBarItemIdentity(ownerKey: "com.example.app\(i)", itemIndex: 0),
                frame: CGRect(x: -4200 - CGFloat(i) * 30, y: 0, width: 22, height: 37),
                isOffscreen: true, isSystemImmovable: false, currentSection: .hidden
            ))
        }
        // Establish the startup baseline first so the 10 items count as newly created windows.
        _ = engine.planActions(items: [], preferences: prefs, geometry: makeCollapsedGeometry(), rescueOnly: true)
        let plan = engine.planActions(items: items, preferences: prefs, geometry: makeCollapsedGeometry(), rescueOnly: true)
        XCTAssertTrue(plan.actions.isEmpty)
    }

    func testStartupBaselineDoesNotRescueUnruledHiddenItems() {
        let engine = ReconcilerEngine()
        var prefs = BarTidyPreferences()
        prefs.autoHealOnAppLaunch = true
        prefs.defaultSectionForNewItems = .shown

        let manuallyHidden = MenuBarItemSnapshot(
            windowID: 7101, pid: 9101, bundleIdentifier: "com.example.manual", ownerName: "Manual", windowTitle: "",
            identity: MenuBarItemIdentity(ownerKey: "com.example.manual"),
            frame: CGRect(x: -4100, y: 0, width: 22, height: 24),
            isOffscreen: true, isSystemImmovable: false, currentSection: .hidden
        )
        let startupPlan = engine.planActions(items: [manuallyHidden], preferences: prefs, geometry: makeCollapsedGeometry())
        XCTAssertTrue(startupPlan.actions.isEmpty)

        let newcomer = MenuBarItemSnapshot(
            windowID: 7102, pid: 9102, bundleIdentifier: "com.example.newcomer", ownerName: "Newcomer", windowTitle: "",
            identity: MenuBarItemIdentity(ownerKey: "com.example.newcomer"),
            frame: CGRect(x: -4130, y: 0, width: 22, height: 24),
            isOffscreen: true, isSystemImmovable: false, currentSection: .hidden
        )
        let laterPlan = engine.planActions(items: [manuallyHidden, newcomer], preferences: prefs, geometry: makeCollapsedGeometry(), rescueOnly: true)
        XCTAssertEqual(laterPlan.actions.map { $0.item.windowID }, [7102])
    }

    func testLayoutDiffPlannerMinimalMoves() {
        let live: [MenuBarSection: [String]] = [.shown: ["a", "b", "c", "d"], .hidden: ["e", "f"], .alwaysHidden: []]
        let draft: [MenuBarSection: [String]] = [.shown: ["d", "a", "b", "c"], .hidden: ["e", "f"], .alwaysHidden: []]
        let steps = LayoutDiffPlanner.planMinimalMoves(liveSections: live, draftSections: draft)
        XCTAssertEqual(steps.count, 1)
        XCTAssertEqual(steps[0].itemKey, "d")
        XCTAssertEqual(steps[0].beforeItemKey, "a")
    }

    func testIndexKeyFallbackRuleIsEnforcedAsExplicitRule() {
        let engine = ReconcilerEngine()
        var prefs = BarTidyPreferences()
        prefs.itemRules["com.example.hinted#0"] = .hidden
        let hinted = MenuBarItemSnapshot(
            windowID: 7201, pid: 9201, bundleIdentifier: "com.example.hinted", ownerName: "Hinted", windowTitle: "Status",
            identity: MenuBarItemIdentity(ownerKey: "com.example.hinted", itemIndex: 0, hintTitle: "Status"),
            frame: CGRect(x: 1240, y: 0, width: 22, height: 24),
            isOffscreen: false, isSystemImmovable: false, currentSection: .shown
        )
        let plan = engine.planActions(items: [hinted], preferences: prefs, geometry: makeExpandedGeometry())
        XCTAssertEqual(plan.actions.count, 1)
        XCTAssertEqual(plan.actions.first?.destination, .hidden)
        XCTAssertEqual(plan.actions.first?.reason, .enforcingUserRule)
    }

    func testCrossSectionMoveToShownEndSchedulesRightmostPlacement() {
        let live: [MenuBarSection: [String]] = [.shown: ["a", "b"], .hidden: ["c", "e"], .alwaysHidden: []]
        let toShownEnd: [MenuBarSection: [String]] = [.shown: ["a", "b", "c"], .hidden: ["e"], .alwaysHidden: []]
        let steps = LayoutDiffPlanner.planMinimalMoves(liveSections: live, draftSections: toShownEnd)
        XCTAssertEqual(steps.filter { $0.itemKey == "c" }.count, 2)
        XCTAssertEqual(steps.last, LayoutMoveStep(itemKey: "c", destinationSection: .shown, beforeItemKey: nil))

        let liveB: [MenuBarSection: [String]] = [.shown: ["a", "b"], .hidden: ["e"], .alwaysHidden: []]
        let toHiddenEnd: [MenuBarSection: [String]] = [.shown: ["a"], .hidden: ["e", "b"], .alwaysHidden: []]
        XCTAssertEqual(
            LayoutDiffPlanner.planMinimalMoves(liveSections: liveB, draftSections: toHiddenEnd),
            [
                LayoutMoveStep(itemKey: "b", destinationSection: .hidden, beforeItemKey: nil),
                LayoutMoveStep(itemKey: "b", destinationSection: .hidden, beforeItemKey: nil)
            ]
        )
    }

    func testCrossSectionDropPointsLandAtZoneEdgeNotPastFlushNeighbor() throws {
        let geo = makeExpandedGeometry()
        let hiddenSpacer = try XCTUnwrap(geo.hiddenSpacerFrame)
        let alwaysSpacer = try XCTUnwrap(geo.alwaysHiddenSpacerFrame)
        let lastHidden = CGRect(x: hiddenSpacer.minX - 22, y: 0, width: 22, height: 24)
        let firstShown = CGRect(x: hiddenSpacer.maxX, y: 0, width: 22, height: 24)
        let lastAlwaysHidden = CGRect(x: alwaysSpacer.minX - 22, y: 0, width: 22, height: 24)

        let hiddenDrop = try XCTUnwrap(SectionClassifier.dropPoint(for: .hidden, geometry: geo))
        XCTAssertGreaterThan(hiddenDrop.x, lastHidden.midX)
        XCTAssertLessThan(hiddenDrop.x, hiddenSpacer.midX)

        let alwaysDrop = try XCTUnwrap(SectionClassifier.dropPoint(for: .alwaysHidden, geometry: geo))
        XCTAssertGreaterThan(alwaysDrop.x, lastAlwaysHidden.midX)
        XCTAssertLessThan(alwaysDrop.x, alwaysSpacer.midX)

        let shownDrop = try XCTUnwrap(SectionClassifier.dropPoint(for: .shown, geometry: geo))
        XCTAssertGreaterThan(shownDrop.x, hiddenSpacer.midX)
        XCTAssertLessThan(shownDrop.x, firstShown.midX)
    }

    func testAllFiveLanguagesHaveCompleteTranslations() {
        for key in L10nKey.allCases {
            for lang in ResolvedLanguage.allCases {
                let value = L10n.table[key]?[lang] ?? ""
                XCTAssertFalse(value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, "Missing \(key.rawValue) for \(lang.rawValue)")
            }
        }
    }

    func testPreferencesStoreRoundTripAndLegacyCompatibility() throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let url = tmp.appendingPathComponent("preferences.json")
        defer { try? FileManager.default.removeItem(at: tmp) }

        let store = PreferencesStore(fileURL: url)
        var prefs = BarTidyPreferences()
        prefs.language = .ja
        prefs.expandMode = .popupBar
        prefs.itemRules["com.example.app#0"] = .alwaysHidden
        XCTAssertTrue(store.save(prefs))
        XCTAssertEqual(store.load(), prefs)

        let legacy = #"{"version":1,"itemRules":{"com.example.app#0":"hidden"}}"#.data(using: .utf8)!
        let decoded = try JSONDecoder().decode(BarTidyPreferences.self, from: legacy)
        XCTAssertEqual(decoded.language, .system)
        XCTAssertTrue(decoded.autoCheckForUpdates)
        XCTAssertEqual(decoded.itemRules["com.example.app#0"], .hidden)
    }

    func testMenuBarSpacingOverridesAreDetectedAndRestored() {
        // Throwaway preferences domain so the test never touches the real global domain.
        let domain = "com.bartidy.xctest.spacing" as CFString
        defer {
            let byHost = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Preferences/ByHost")
            for name in (try? FileManager.default.contentsOfDirectory(atPath: byHost.path)) ?? [] where name.hasPrefix("\(domain as String).") {
                try? FileManager.default.removeItem(at: byHost.appendingPathComponent(name))
            }
        }
        CFPreferencesSetValue(MenuBarSpacing.spacingKey as CFString, 0 as CFNumber, domain, kCFPreferencesCurrentUser, kCFPreferencesCurrentHost)
        CFPreferencesSetValue(MenuBarSpacing.selectionPaddingKey as CFString, "8" as CFString, domain, kCFPreferencesCurrentUser, kCFPreferencesCurrentHost)
        _ = CFPreferencesSynchronize(domain, kCFPreferencesCurrentUser, kCFPreferencesCurrentHost)

        let detected = MenuBarSpacing.currentOverrides(applicationID: domain)
        XCTAssertEqual(detected, MenuBarSpacingOverrides(spacing: 0, selectionPadding: 8))
        XCTAssertTrue(detected.isCustomized)
        XCTAssertTrue(MenuBarSpacing.restoreSystemDefaults(applicationID: domain))
        XCTAssertFalse(MenuBarSpacing.currentOverrides(applicationID: domain).isCustomized)
    }

    func testCorruptPreferencesAreBackedUpInsteadOfOverwritten() throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let url = tmp.appendingPathComponent("preferences.json")
        defer { try? FileManager.default.removeItem(at: tmp) }
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)

        let corrupt = Data(#"{"itemRules":{"com.example.app#0":"futureSection"}}"#.utf8)
        try corrupt.write(to: url)
        let store = PreferencesStore(fileURL: url)
        XCTAssertEqual(store.load(), BarTidyPreferences())
        XCTAssertEqual(try Data(contentsOf: store.corruptBackupURL), corrupt)
    }

    func testUpdateCheckerSemVerAndPayloadParsing() throws {
        XCTAssertGreaterThan(SemVer("v0.1.1")!, SemVer("0.1.0")!)
        XCTAssertGreaterThan(SemVer("0.2.0")!, SemVer("0.1.9")!)
        XCTAssertGreaterThan(SemVer("1.0.0")!, SemVer("1.0.0-beta.1")!)
        XCTAssertNil(SemVer("invalid"))

        let payload = """
        {
          "tag_name": "v0.2.0",
          "html_url": "https://github.com/nslogname/BarTidy/releases/tag/v0.2.0",
          "body": "Built-in update checker.",
          "assets": [
            {"name": "BarTidy-0.2.0-macos-universal.dmg", "browser_download_url": "https://example.com/BarTidy-0.2.0-macos-universal.dmg"}
          ]
        }
        """.data(using: .utf8)!

        let release = try UpdateChecker.parseRelease(data: payload)
        XCTAssertEqual(release.version, SemVer("0.2.0"))
        XCTAssertEqual(release.dmgDownloadURL?.lastPathComponent, "BarTidy-0.2.0-macos-universal.dmg")
        XCTAssertEqual(
            UpdateChecker.evaluate(currentVersion: "0.1.0", release: release),
            .updateAvailable(current: SemVer("0.1.0")!, release: release)
        )
        XCTAssertEqual(
            UpdateChecker.evaluate(currentVersion: "0.2.0", release: release),
            .upToDate(current: SemVer("0.2.0")!, latest: SemVer("0.2.0")!)
        )
    }

    func testReleaseNotesParserHandlesGitHubReleaseMarkdown() {
        let markdown = """
        ## BarTidy v0.2.1

        Universal macOS build (**Apple Silicon + Intel**, macOS 14.0+).

        ### Installation
        1. Download `BarTidy-0.2.1-macos-universal.dmg` below.
        2. Open the DMG and drag **BarTidy.app** into **Applications**.
           ```bash
           xattr -cr /Applications/BarTidy.app
           ```
        - Bonus bullet item
        """

        let blocks = ReleaseNotesParser.parse(markdown)
        XCTAssertEqual(blocks, [
            .heading(level: 2, text: "BarTidy v0.2.1"),
            .paragraph(text: "Universal macOS build (**Apple Silicon + Intel**, macOS 14.0+)."),
            .heading(level: 3, text: "Installation"),
            .numberedItem(number: 1, text: "Download `BarTidy-0.2.1-macos-universal.dmg` below."),
            .numberedItem(number: 2, text: "Open the DMG and drag **BarTidy.app** into **Applications**."),
            .codeBlock(language: "bash", code: "xattr -cr /Applications/BarTidy.app"),
            .bulletItem(text: "Bonus bullet item")
        ])

        XCTAssertEqual(ReleaseNotesParser.formatPublishedDate("2026-12-04T06:00:00Z"), "2026-12-04")
        XCTAssertNil(ReleaseNotesParser.formatPublishedDate("not-a-date"))
        XCTAssertNil(ReleaseNotesParser.formatPublishedDate(nil))
    }
}
