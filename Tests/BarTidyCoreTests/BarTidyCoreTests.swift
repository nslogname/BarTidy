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

    func testPeriodicCheckRescuesShownIconWithoutARelaunchAndBacksOff() {
        // Arrange: a Shown icon that slipped into the Hidden zone although its app never relaunched.
        let engine = ReconcilerEngine()
        var prefs = BarTidyPreferences()
        let identity = MenuBarItemIdentity(ownerKey: "com.example.vpn", itemIndex: 0)
        prefs.itemRules[identity.persistenceKey] = .shown
        func icon(isOffscreen: Bool) -> MenuBarItemSnapshot {
            MenuBarItemSnapshot(
                windowID: 3003, pid: 99, bundleIdentifier: "com.example.vpn", ownerName: "VPN", windowTitle: "Item-0",
                identity: identity, frame: CGRect(x: isOffscreen ? -4100 : 1300, y: 0, width: 24, height: 24),
                isOffscreen: isOffscreen, isSystemImmovable: false, currentSection: isOffscreen ? .hidden : .shown
            )
        }
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        func rescues(after seconds: TimeInterval, isOffscreen: Bool = true, isPeriodic: Bool = true) -> Int {
            let now = start.addingTimeInterval(seconds)
            let plan = engine.planActions(
                items: [icon(isOffscreen: isOffscreen)], preferences: prefs, geometry: makeCollapsedGeometry(),
                now: now, rescueOnly: true, isPeriodic: isPeriodic
            )
            plan.actions.forEach { engine.recordRescueAttempt(for: $0.item.identity, at: now) }
            return plan.actions.count
        }

        // Act & Assert: rescued at once, then at growing intervals while it does not stay.
        XCTAssertFalse(engine.hasPendingWork)
        XCTAssertEqual(rescues(after: 0), 1)
        XCTAssertTrue(engine.hasPendingWork, "没捞回的图标还要重试，不能跳过定时检查")
        XCTAssertEqual(rescues(after: 6), 0)
        XCTAssertEqual(rescues(after: 30), 1)
        XCTAssertEqual(rescues(after: 60), 0)
        XCTAssertEqual(rescues(after: 90), 1)
        // Other triggers do not wait.
        XCTAssertEqual(rescues(after: 96, isPeriodic: false), 1)
        // Seen in place again: the next disappearance is handled at once.
        XCTAssertEqual(rescues(after: 102, isOffscreen: false), 0)
        XCTAssertFalse(engine.hasPendingWork)
        XCTAssertEqual(rescues(after: 108), 1)
    }

    func testNewIconWithoutARuleIsRescuedAgainWhenTheFirstTryFailed() {
        let engine = ReconcilerEngine()
        let prefs = BarTidyPreferences()
        let icon = MenuBarItemSnapshot(
            windowID: 3003, pid: 99, bundleIdentifier: "com.example.vpn", ownerName: "VPN", windowTitle: "Item-0",
            identity: MenuBarItemIdentity(ownerKey: "com.example.vpn", itemIndex: 0), frame: CGRect(x: -4100, y: 0, width: 24, height: 24),
            isOffscreen: true, isSystemImmovable: false, currentSection: .hidden
        )
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        func rescues(_ items: [MenuBarItemSnapshot], after seconds: TimeInterval) -> Int {
            let now = start.addingTimeInterval(seconds)
            let plan = engine.planActions(items: items, preferences: prefs, geometry: makeCollapsedGeometry(), now: now, rescueOnly: true, isPeriodic: true)
            plan.actions.forEach { engine.recordRescueAttempt(for: $0.item.identity, at: now) }
            return plan.actions.count
        }

        XCTAssertEqual(rescues([], after: 0), 0, "baseline")
        XCTAssertEqual(rescues([icon], after: 6), 1)
        XCTAssertEqual(rescues([icon], after: 12), 0)
        XCTAssertEqual(rescues([icon], after: 36), 1)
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
        XCTAssertEqual(decoded.iconStyle, .captured)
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

    func testHidingProtectionIndicatorOnlyChangesItsOwnEntry() {
        let icon: [String: Any] = ["bundle": ["_0": ProtectionIndicator.bundleID]]
        let other: [String: Any] = ["bundle": ["_0": "com.example.app"]]
        let list: [Any] = [other, ["isAllowed": true, "note": "kept"], icon, ["isAllowed": true, "location": icon]]
        let updated = ProtectionIndicator.list(list, settingAllowed: false)
        let expected: [Any] = [other, ["isAllowed": true, "note": "kept"], icon, ["isAllowed": false, "location": icon]]
        XCTAssertEqual(updated as NSArray?, expected as NSArray)
        XCTAssertNil(ProtectionIndicator.list([other, ["isAllowed": true]], settingAllowed: false), "no entry, no write")
        XCTAssertNil(ProtectionIndicator.list([icon], settingAllowed: false), "odd list is refused")
        XCTAssertNil(ProtectionIndicator.list([icon, ["allowed": true]], settingAllowed: false), "unknown entry format is refused")
    }

    func testProtectionIndicatorStyleFollowsSystemPillSetting() {
        XCTAssertEqual(ProtectionIndicator.style(hidesIcon: true, isPillAllowed: false), .hidden)
        XCTAssertEqual(ProtectionIndicator.style(hidesIcon: false, isPillAllowed: false), .icon)
        XCTAssertEqual(ProtectionIndicator.style(hidesIcon: true, isPillAllowed: true), .pill, "turned on in System Settings")
    }

    func testPermissionGuideOpensOnlyWhileAPermissionIsMissing() {
        func status(_ accessibility: Bool, _ screenRecording: Bool) -> PermissionManager.Status {
            PermissionManager.Status(accessibilityGranted: accessibility, screenRecordingGranted: screenRecording)
        }
        var prefs = BarTidyPreferences()
        XCTAssertFalse(status(true, true).needsGuide(preferences: prefs))
        XCTAssertTrue(status(true, false).needsGuide(preferences: prefs))
        prefs.skipsScreenRecording = true
        XCTAssertFalse(status(true, false).needsGuide(preferences: prefs))
        XCTAssertTrue(status(false, true).needsGuide(preferences: prefs), "Accessibility cannot be skipped for good")
        let withoutLayout = PermissionManager.Status(accessibilityGranted: true, screenRecordingGranted: true, layoutAccessGranted: false)
        XCTAssertTrue(withoutLayout.needsGuide(preferences: prefs), "macOS 27 cannot arrange icons without layout access")
        XCTAssertFalse(withoutLayout.canArrangeIcons)
        prefs.skipsScreenRecording = false
        prefs.iconStyle = .appIcon
        XCTAssertFalse(status(true, false).needsGuide(preferences: prefs), "app icons need no Screen Recording")
    }

    func testStatusItemPopupsHoldBackAutoCollapse() {
        let display = CGRect(x: 0, y: 0, width: 1728, height: 1117)
        let lowerDisplay = CGRect(x: 0, y: 1117, width: 1920, height: 1080)
        func window(_ id: CGWindowID, layer: Int, _ frame: CGRect) -> StatusItemPopups.Window {
            StatusItemPopups.Window(windowNumber: id, pid: 10, layer: layer, frame: frame)
        }
        let popover = window(1, layer: 3, CGRect(x: 1074, y: 34, width: 456, height: 985))
        let menu = window(2, layer: 101, CGRect(x: 1145, y: -41, width: 345, height: 374))
        // macOS 15: menus have no invisible margins there, so one with a single item is this low.
        let singleItemMenu = window(9, layer: 101, CGRect(x: 1214, y: 25, width: 97, height: 32))
        let popoverOnLowerDisplay = window(3, layer: 25, CGRect(x: 900, y: 1141, width: 226, height: 176))
        let others = [
            window(4, layer: 3, CGRect(x: 1291, y: 33, width: 22, height: 1)),
            window(5, layer: 0, CGRect(x: 1298, y: 33, width: 430, height: 987)),
            window(6, layer: 103, CGRect(x: 1243, y: 40, width: 120, height: 44)),
            window(7, layer: 25, CGRect(x: 0, y: 0, width: 1728, height: 1117)),
            window(8, layer: 3, CGRect(x: 600, y: 500, width: 300, height: 300))
        ]
        let all = [popover, menu, singleItemMenu, popoverOnLowerDisplay] + others
        let found = StatusItemPopups.popups(in: all, displays: [display, lowerDisplay], ignoring: [])
        XCTAssertEqual(found, [popover, menu, singleItemMenu, popoverOnLowerDisplay], "no helpers, app windows, tooltips or overlays")
        let sinceExpansion = StatusItemPopups.popups(in: all, displays: [display, lowerDisplay], ignoring: [1, 3])
        XCTAssertEqual(sinceExpansion, [menu, singleItemMenu], "windows open before the expansion do not count")
    }

    func testOverflowTooltipsArePreventedWhenTheCursorTouchesTheStack() {
        let stack = CGRect(x: 985, y: 0, width: 27, height: 33)
        XCTAssertEqual(StrayTooltipSweeper.cursorCrossed(stack, from: CGPoint(x: 1000, y: 16), to: CGPoint(x: 1000, y: 16)), true, "resting on «")
        XCTAssertEqual(StrayTooltipSweeper.cursorCrossed(stack, from: CGPoint(x: 1100, y: 20), to: CGPoint(x: 746, y: 20)), true, "sweeping across « between samples")
        XCTAssertEqual(StrayTooltipSweeper.cursorCrossed(stack, from: CGPoint(x: 1100, y: 300), to: CGPoint(x: 746, y: 300)), false, "passing far below «")
        XCTAssertEqual(StrayTooltipSweeper.cursorCrossed(stack, from: CGPoint(x: 1300, y: 16), to: CGPoint(x: 1100, y: 16)), false, "staying on other icons")
    }

    func testStrayTooltipIsDismissedAgainWhenItStaysOpen() {
        let now = Date()
        XCTAssertEqual(StrayTooltipSweeper.needsDismissal(lastDismissal: nil, now: now), true, "never dismissed")
        XCTAssertEqual(StrayTooltipSweeper.needsDismissal(lastDismissal: now.addingTimeInterval(-0.4), now: now), false, "still fading out")
        XCTAssertEqual(StrayTooltipSweeper.needsDismissal(lastDismissal: now.addingTimeInterval(-1.5), now: now), true, "still open after a click")
    }

    func testStrayTooltipsAreThoseNotUnderTheirOwnIcon() {
        let tips = [
            StrayTooltipSweeper.TooltipWindow(windowNumber: 1, pid: 10, frame: CGRect(x: 1393, y: 32, width: 106, height: 21)),
            StrayTooltipSweeper.TooltipWindow(windowNumber: 2, pid: 20, frame: CGRect(x: 1300, y: 32, width: 80, height: 21)),
            StrayTooltipSweeper.TooltipWindow(windowNumber: 3, pid: 30, frame: CGRect(x: 600, y: 32, width: 80, height: 21)),
            StrayTooltipSweeper.TooltipWindow(windowNumber: 4, pid: 40, frame: CGRect(x: 600, y: 500, width: 80, height: 21)),
            StrayTooltipSweeper.TooltipWindow(windowNumber: 5, pid: 50, frame: CGRect(x: 600, y: 32, width: 80, height: 21))
        ]
        // 10: folded item; 20: tooltip under its visible icon; 30: frontmost app; 40: far below the bar; 50: no status item;
        // 60: misrouted hover, tooltip at the « button (996) while its icon is visible at 660
        let misrouted = StrayTooltipSweeper.TooltipWindow(windowNumber: 6, pid: 60, frame: CGRect(x: 996, y: 40, width: 106, height: 21))
        let visible: [pid_t: [CGRect]] = [20: [CGRect(x: 1290, y: 4, width: 24, height: 24)], 60: [CGRect(x: 660, y: 4, width: 24, height: 24)]]
        let strays = StrayTooltipSweeper.strays(in: tips + [misrouted], statusItemOwners: [10, 20, 30, 40, 60], visibleItemFrames: visible, frontmostPID: 30)
        XCTAssertEqual(strays.map(\.windowNumber), [1, 6])
    }

    func testMisroutedTooltipBelowBarIsStrayOnlyWhileCursorIsElsewhere() {
        let visible: [pid_t: [CGRect]] = [20: [CGRect(x: 1290, y: 4, width: 24, height: 24)]]
        let belowBar = StrayTooltipSweeper.TooltipWindow(windowNumber: 7, pid: 20, frame: CGRect(x: 1290, y: 56, width: 106, height: 21))
        let onIcon = StrayTooltipSweeper.TooltipWindow(windowNumber: 8, pid: 20, frame: CGRect(x: 1290, y: 32, width: 106, height: 21))

        let misrouted = StrayTooltipSweeper.strays(in: [belowBar], statusItemOwners: [20], visibleItemFrames: visible, frontmostPID: 30, cursor: CGPoint(x: 1451, y: 12))
        XCTAssertEqual(misrouted.map(\.windowNumber), [7])

        let genuine = StrayTooltipSweeper.strays(in: [onIcon], statusItemOwners: [20], visibleItemFrames: visible, frontmostPID: 30, cursor: CGPoint(x: 1302, y: 16))
        XCTAssertTrue(genuine.isEmpty)
    }

    func testTooltipFarBelowBarIsStrayOnlyWhenItsAppHasNoWindow() {
        let farBelow = StrayTooltipSweeper.TooltipWindow(windowNumber: 9, pid: 20, frame: CGRect(x: 1243, y: 142, width: 105, height: 21))
        let cursor = CGPoint(x: 1086, y: 888)

        let windowless = StrayTooltipSweeper.strays(in: [farBelow], statusItemOwners: [20], visibleItemFrames: [:], frontmostPID: 30, cursor: cursor, windowOwners: [30])
        XCTAssertEqual(windowless.map(\.windowNumber), [9])

        let fromOwnWindow = StrayTooltipSweeper.strays(in: [farBelow], statusItemOwners: [20], visibleItemFrames: [:], frontmostPID: 30, cursor: cursor, windowOwners: [20, 30])
        XCTAssertTrue(fromOwnWindow.isEmpty)

        let notAStatusItemApp = StrayTooltipSweeper.strays(in: [farBelow], statusItemOwners: [], visibleItemFrames: [:], frontmostPID: 30, cursor: cursor, windowOwners: [30])
        XCTAssertTrue(notAStatusItemApp.isEmpty)
    }

    func testOverflowTouchOutlivesTheOverflowButton() {
        let stack = HostedMenuBarReader.OverflowStack(frame: CGRect(x: 982, y: 0, width: 30, height: 33), pids: [10, 20])
        let onStack = CGPoint(x: 1000, y: 16), away = CGPoint(x: 737, y: 14), t0 = Date(timeIntervalSince1970: 1_000)

        // Touched, then Hidden collapsed and « vanished: the tooltip opened 3s later (observed on 2026-12-28).
        var collapsed = OverflowTouchTracker()
        collapsed.update(stack: stack)
        collapsed.track(cursor: onStack, isExpanded: true, now: t0)
        XCTAssertEqual(collapsed.takePIDsToCancel(now: t0), [10, 20], "touching « cancels the stacked apps' tooltips")
        XCTAssertEqual(collapsed.takePIDsToCancel(now: t0.addingTimeInterval(0.1)), [], "no second click right away")
        collapsed.update(stack: nil)
        collapsed.track(cursor: away, isExpanded: false, now: t0.addingTimeInterval(3))
        XCTAssertEqual(collapsed.takePIDsToCancel(now: t0.addingTimeInterval(3)), [10, 20], "still cancelled 3s later without «")
        XCTAssertEqual(collapsed.takePIDsToCancel(now: t0.addingTimeInterval(6)), [], "stops once no tooltip is expected")

        // « comes back under a resting cursor: caught before the next reading, but not while everything is collapsed.
        var expanding = OverflowTouchTracker()
        expanding.update(stack: stack)
        expanding.update(stack: nil)
        expanding.track(cursor: onStack, isExpanded: false, now: t0)
        XCTAssertEqual(expanding.takePIDsToCancel(now: t0), [], "resting there while collapsed is no touch")
        expanding.track(cursor: onStack, isExpanded: true, now: t0)
        XCTAssertEqual(expanding.takePIDsToCancel(now: t0), [10, 20], "expansion under the cursor counts as a touch")
    }

    func testEmptyHostedCropIsNotAVisibleIcon() {
        func rgbaImage(alphaAt index: Int?) -> CGImage {
            var pixels = [UInt8](repeating: 0, count: 4 * 4 * 4)
            if let index {
                pixels[index * 4 + 3] = 255
            }
            let context = CGContext(data: &pixels, width: 4, height: 4, bitsPerComponent: 8, bytesPerRow: 16,
                                    space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            return context.makeImage()!
        }
        XCTAssertFalse(ScreenCapture.hasVisiblePixels(rgbaImage(alphaAt: nil)))
        XCTAssertTrue(ScreenCapture.hasVisiblePixels(rgbaImage(alphaAt: 9)))
    }

    func testSystemItemsHaveTheirOwnNameAndSymbol() throws {
        let controlCenter = try XCTUnwrap(SystemMenuItems.meta(
            isControlCenter: true, bundleID: "com.apple.controlcenter", title: "BentoBox"
        ))
        let shortcuts = try XCTUnwrap(SystemMenuItems.meta(
            isControlCenter: true, bundleID: "com.apple.controlcenter", title: "Shortcuts"
        ))
        XCTAssertEqual(shortcuts.key, .sysShortcuts)
        XCTAssertNotEqual(shortcuts.symbol, controlCenter.symbol, "it must not look like a second Control Center")

        let timeMachine = try XCTUnwrap(SystemMenuItems.meta(
            isControlCenter: false, bundleID: "com.apple.systemuiserver", title: "TimeMachineMenuExtra.TMMenuExtraHost"
        ))
        XCTAssertEqual(timeMachine.key, .sysTimeMachine)

        // macOS 26 uses other titles.
        XCTAssertEqual(SystemMenuItems.meta(
            isControlCenter: true, bundleID: "com.apple.controlcenter", title: "BentoBox-0"
        )?.key, .sysControlCenter)
        XCTAssertEqual(SystemMenuItems.meta(
            isControlCenter: false, bundleID: "com.apple.systemuiserver", title: "com.apple.menuextra.TimeMachine"
        )?.key, .sysTimeMachine)
        XCTAssertTrue(["BentoBox", "BentoBox-0"].allSatisfy(WindowMenuBarScanner.isImmovableControlCenterItem))
        XCTAssertFalse(WindowMenuBarScanner.isImmovableControlCenterItem(title: "Shortcuts"))

        for symbol in [shortcuts.symbol, timeMachine.symbol] {
            XCTAssertNotNil(NSImage(systemSymbolName: symbol, accessibilityDescription: nil), symbol)
        }
        XCTAssertNil(SystemMenuItems.meta(isControlCenter: false, bundleID: "com.example.app", title: "Shortcuts"))
    }

    func testIconCopyDoesNotDependOnTheSourceBuffer() throws {
        let side = 4
        let byteCount = side * side * 4
        let buffer = UnsafeMutableRawPointer.allocate(byteCount: byteCount, alignment: 16)
        defer { buffer.deallocate() }
        func sharedImage(space: CGColorSpace, bitmapInfo: CGImageAlphaInfo) throws -> CGImage {
            buffer.initializeMemory(as: UInt8.self, repeating: 255, count: byteCount)
            let provider = try XCTUnwrap(
                CGDataProvider(dataInfo: nil, data: buffer, size: byteCount, releaseData: { _, _, _ in })
            )
            return try XCTUnwrap(CGImage(
                width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 32,
                bytesPerRow: side * 4, space: space, bitmapInfo: CGBitmapInfo(rawValue: bitmapInfo.rawValue),
                provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent
            ))
        }

        let displayP3 = try XCTUnwrap(CGColorSpace(name: CGColorSpace.displayP3))
        let shared = try sharedImage(space: displayP3, bitmapInfo: .premultipliedLast)
        let owned = try XCTUnwrap(ScreenCapture.ownedCopy(of: shared))
        buffer.initializeMemory(as: UInt8.self, repeating: 0, count: byteCount)
        XCTAssertTrue(ScreenCapture.hasVisiblePixels(owned), "the copy keeps its pixels after the buffer is reused")
        XCTAssertEqual(owned.width, side)
        XCTAssertEqual(owned.height, side)
        XCTAssertEqual(owned.colorSpace?.name, CGColorSpace.displayP3)

        let cmyk = try sharedImage(space: CGColorSpaceCreateDeviceCMYK(), bitmapInfo: .none)
        XCTAssertEqual(ScreenCapture.ownedCopy(of: cmyk)?.colorSpace?.name, CGColorSpace.sRGB)
    }

    func testMenuBarSpacingPresetsApplyAndMatch() {
        let domain = "com.bartidy.xctest.spacingpreset" as CFString
        defer {
            let byHost = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Preferences/ByHost")
            for name in (try? FileManager.default.contentsOfDirectory(atPath: byHost.path)) ?? [] where name.hasPrefix("\(domain as String).") {
                try? FileManager.default.removeItem(at: byHost.appendingPathComponent(name))
            }
        }
        XCTAssertTrue(MenuBarSpacing.apply(.compact, applicationID: domain))
        XCTAssertEqual(MenuBarSpacing.currentOverrides(applicationID: domain), MenuBarSpacingOverrides(spacing: 8, selectionPadding: 8))
        XCTAssertTrue(MenuBarSpacing.apply(.system, applicationID: domain))
        XCTAssertFalse(MenuBarSpacing.currentOverrides(applicationID: domain).isCustomized)

        XCTAssertEqual(MenuBarSpacingPreset.matching(MenuBarSpacingOverrides(spacing: nil, selectionPadding: nil)), .system)
        XCTAssertEqual(MenuBarSpacingPreset.matching(MenuBarSpacingOverrides(spacing: 4, selectionPadding: 4)), .tight)
        XCTAssertNil(MenuBarSpacingPreset.matching(MenuBarSpacingOverrides(spacing: 0, selectionPadding: 8)))
        XCTAssertNil(MenuBarSpacingPreset.matching(MenuBarSpacingOverrides(spacing: 10, selectionPadding: 10)))
        XCTAssertTrue(MenuBarSpacingOverrides(spacing: 4, selectionPadding: 4).isCramped)
        XCTAssertFalse(MenuBarSpacingOverrides(spacing: 8, selectionPadding: 8).isCramped)
        XCTAssertFalse(MenuBarSpacingOverrides(spacing: nil, selectionPadding: nil).isCramped)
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
        XCTAssertGreaterThan(SemVer("v0.2.4.1")!, SemVer("0.2.4")!)
        XCTAssertEqual(SemVer("0.2.4.1")!.description, "0.2.4.1")
        XCTAssertNil(SemVer("0.2.4.1.1"))

        let payload = """
        [{
          "tag_name": "v0.2.0",
          "html_url": "https://github.com/nslogname/BarTidy/releases/tag/v0.2.0",
          "body": "Built-in update checker.",
          "assets": [
            {"name": "BarTidy-0.2.0-macos-universal.dmg", "browser_download_url": "https://example.com/BarTidy-0.2.0-macos-universal.dmg"},
            {"name": "appcast.xml", "browser_download_url": "https://example.com/v0.2.0/appcast.xml"}
          ]
        }]
        """.data(using: .utf8)!

        let release = try XCTUnwrap(UpdateChecker.parseReleases(data: payload).first)
        XCTAssertEqual(release.version, SemVer("0.2.0"))
        XCTAssertEqual(release.dmgDownloadURL?.lastPathComponent, "BarTidy-0.2.0-macos-universal.dmg")
        XCTAssertEqual(release.appcastURL?.absoluteString, "https://example.com/v0.2.0/appcast.xml")
        XCTAssertEqual(
            UpdateChecker.evaluate(currentVersion: "0.1.0", release: release),
            .updateAvailable(current: SemVer("0.1.0")!, release: release)
        )
        XCTAssertEqual(
            UpdateChecker.evaluate(currentVersion: "0.2.0", release: release),
            .upToDate(current: SemVer("0.2.0")!)
        )
        XCTAssertEqual(
            UpdateChecker.evaluate(currentVersion: "0.3.0", release: release),
            .upToDate(current: SemVer("0.3.0")!),
            "an installed version newer than the latest release is the one to report"
        )
    }

    func testUpdateCheckerOffersOnlyReleasesTheCurrentMacOSCanRun() throws {
        let payload = """
        [
          {"tag_name": "v1.0.3", "html_url": "https://example.com/v1.0.3"},
          {"tag_name": "v2.1.0", "html_url": "https://example.com/v2.1.0"},
          {"tag_name": "v3.0.0", "html_url": "https://example.com/v3.0.0"},
          {"tag_name": "v1.0.10", "html_url": "https://example.com/v1.0.10"},
          {"tag_name": "v1.9.0", "html_url": "https://example.com/v1.9.0", "prerelease": true},
          {"tag_name": "v1.8.0", "html_url": "https://example.com/v1.8.0", "draft": true},
          {"tag_name": "test-build", "html_url": "https://example.com/test-build"}
        ]
        """.data(using: .utf8)!

        let releases = try UpdateChecker.parseReleases(data: payload)

        XCTAssertEqual(releases.map(\.tagName), ["v1.0.3", "v2.1.0", "v3.0.0", "v1.0.10"])
        XCTAssertTrue(releases.allSatisfy { $0.appcastURL == nil })
        for osMajor in [14, 15, 26] {
            XCTAssertEqual(UpdateChecker.latestCompatible(in: releases, osMajor: osMajor)?.tagName, "v1.0.10")
        }
        XCTAssertEqual(UpdateChecker.latestCompatible(in: releases, osMajor: 27)?.tagName, "v2.1.0")
        XCTAssertEqual(UpdateChecker.latestCompatible(in: releases, osMajor: 28)?.tagName, "v2.1.0")

        let onlyNewer = releases.filter { $0.version.major > 1 }
        XCTAssertNil(UpdateChecker.latestCompatible(in: onlyNewer, osMajor: 26))
    }

    func testNewItemPlacementPutsUnseenIconsAtTheMarker() {
        let marker = NewItemPlacement.markerKey
        let fresh = "status:new::Item-0"
        let anchors = MenuBarAgentLayout.ZoneAnchors(hiddenSpacerKey: "hidden", alwaysHiddenSpacerKey: "always")
        let positions = ["module:Clock": 0, "status:a::Item-0": 100, "status:b::Item-0": 200, "hidden": 300, "status:h::Item-0": 400, "always": 500]
        let agentKeys = ["a#0": "status:a::Item-0", "b#0": "status:b::Item-0", "h#0": "status:h::Item-0", "new#0": fresh]
        func place(_ keys: [String], at position: Int, layout: [String], section: MenuBarSection) -> [String]? {
            NewItemPlacement.order(
                placing: keys,
                layout: layout,
                section: section,
                agentKeys: agentKeys,
                positions: positions.merging(keys.map { ($0, position) }) { $1 },
                anchors: anchors
            )
        }
        func item(_ key: String, x: CGFloat, section: MenuBarSection) -> MenuBarItemSnapshot {
            MenuBarItemSnapshot(
                windowID: 1, pid: 1, bundleIdentifier: key, ownerName: key, windowTitle: "",
                identity: MenuBarItemIdentity(ownerKey: key), frame: CGRect(x: x, y: 0, width: 20, height: 24),
                isOffscreen: false, isSystemImmovable: false, currentSection: section, menuBarAgentKey: "status:\(key)::Item-0"
            )
        }
        XCTAssertEqual(NewItemPlacement.keyToReserve(bundleID: "new", positions: positions, known: []), fresh, "a never seen app gets its default key reserved")
        XCTAssertEqual(NewItemPlacement.keyToReserve(bundleID: "a", positions: positions, known: []), nil, "an app with a saved position is left alone")
        XCTAssertEqual(NewItemPlacement.keyToReserve(bundleID: "old", positions: positions, known: ["status:old::Named"]), nil, "an app known under any name is left alone")
        XCTAssertEqual(NewItemPlacement.order(placing: [fresh], layout: [marker, "b#0", "a#0"], section: .shown, agentKeys: agentKeys, positions: positions, anchors: anchors), ["module:Clock", "status:a::Item-0", "status:b::Item-0", fresh, "hidden", "status:h::Item-0", "always"], "a key without a position yet goes to the marker")
        XCTAssertEqual(NewItemPlacement.insertingMarker(into: ["x#0", "a#0", "b#0"], saved: ["a#0", marker, "b#0"], section: .hidden), ["x#0", "a#0", marker, "b#0"], "marker keeps its saved right neighbor")
        XCTAssertEqual(NewItemPlacement.insertingMarker(into: ["a#0", "x#0"], saved: ["a#0", marker, "gone#0"], section: .hidden), ["a#0", marker, "x#0"], "marker falls back to its left neighbor")
        XCTAssertEqual([NewItemPlacement.insertingMarker(into: ["a#0"], saved: [], section: .shown), NewItemPlacement.insertingMarker(into: ["a#0"], saved: [], section: .hidden)], [[marker, "a#0"], ["a#0", marker]], "marker without saved neighbors sits next to the spacer")
        XCTAssertEqual(NewItemPlacement.newKeys(positions: positions.merging([fresh: 50, "status:quit::Item-0": 60, "module:New": 70]) { $1 }, known: Set(positions.keys), runningBundleIDs: ["new", "a", "b"]), [fresh], "only unseen icons of running apps are new")
        XCTAssertEqual(place([fresh], at: 50, layout: ["b#0", marker, "a#0"], section: .shown), ["module:Clock", "status:a::Item-0", fresh, "status:b::Item-0", "hidden", "status:h::Item-0", "always"], "a new app lands between the marker's neighbors")
        XCTAssertEqual(place([fresh], at: 50, layout: ["h#0", marker], section: .hidden), ["module:Clock", "status:a::Item-0", "status:b::Item-0", "hidden", fresh, "status:h::Item-0", "always"], "a new app reaches the Hidden zone")
        XCTAssertEqual(place([fresh], at: 50, layout: [marker], section: .alwaysHidden), ["module:Clock", "status:a::Item-0", "status:b::Item-0", "hidden", "status:h::Item-0", "always", fresh], "an empty section uses the edge next to the spacer")
        XCTAssertEqual(place(["status:h::Item-1"], at: 50, layout: ["b#0", marker, "a#0"], section: .shown), ["module:Clock", "status:a::Item-0", "status:b::Item-0", "hidden", "status:h::Item-0", "status:h::Item-1", "always"], "a second icon joins its app's section")
        XCTAssertEqual(NewItemPlacement.undoingDrift(in: ["status:a::Item-0": 124, "status:b::Item-0": 324, "hidden": 300, fresh: 90], previous: positions), ["status:a::Item-0": 100, "status:b::Item-0": 200, "hidden": 300, fresh: 90], "registering an icon cannot push Shown icons past the spacer")
        XCTAssertEqual(NewItemPlacement.isApplied(items: [item("a", x: 900, section: .shown), item("b", x: 800, section: .shown)], positions: positions, isCollapsed: true), true, "icons in saved order count as applied")
        XCTAssertEqual(NewItemPlacement.isApplied(items: [item("a", x: 800, section: .shown), item("b", x: 900, section: .shown)], positions: positions, isCollapsed: true), false, "icons out of saved order need a restart")
        XCTAssertEqual(NewItemPlacement.isApplied(items: [item("a", x: 900, section: .shown), item("h", x: 700, section: .hidden)], positions: positions, isCollapsed: true), false, "a Hidden icon still visible while collapsed needs a restart")
    }

    func testFillSpacersFollowTheirZoneSpacers() {
        let fillKeys = ["HS": "F1", "AH": "F2"]
        XCTAssertEqual(MenuBarAgentLayout.order(["a", "HS", "h", "F1", "AH", "x"], placingFillSpacers: fillKeys), ["a", "HS", "F1", "h", "AH", "F2", "x"])
        XCTAssertEqual(MenuBarAgentLayout.order(["a", "HS", "h"], placingFillSpacers: fillKeys), ["a", "HS", "F1", "h"])
        XCTAssertEqual(MenuBarAgentLayout.order(["a", "h"], placingFillSpacers: fillKeys), ["a", "h"])
    }

    func testAppsOutsideApplicationsAreSavedUnderTheirExecutableName() {
        // Arrange: MenuBarAgent saves "Tool" for ~/Applications/Tool.app; the entry under its bundle ID is stale.
        let aliases = AgentKeyAliases().updated(with: [
            .init(bundleID: "com.example.tool", executableName: "Tool", path: "/Users/me/Applications/Tool.app"),
            .init(bundleID: "com.example.chat", executableName: "Chat", path: "/Applications/Sub/Chat.app"),
            .init(bundleID: "com.apple.campo", executableName: "campo", path: "/System/Library/CoreServices/campo.app")
        ])
        let saved = ["module:Clock": 0, "status:Tool::Item-0": 325, "status:com.example.tool::Item-0": 349, "status:com.example.chat::Item-0": 40, "status:Other::Item-0": 50]

        // Act
        let positions = aliases.reading(saved)

        // Assert
        XCTAssertEqual(positions, ["module:Clock": 0, "status:com.example.tool::Item-0": 325, "status:com.example.chat::Item-0": 40, "status:Other::Item-0": 50])
        XCTAssertEqual(aliases.writing(positions), ["module:Clock": 0, "status:Tool::Item-0": 325, "status:com.example.chat::Item-0": 40, "status:Other::Item-0": 50])
        XCTAssertTrue(aliases.reading(["status:Tool::Item-0"]).contains("status:com.example.tool::Item-0"), "known before its app ran")

        XCTAssertEqual(aliases.reading(["status:com.example.tool::Item-0": 349]), [:], "a stale entry alone does not count either")

        // Moving the app keeps its positions under the name MenuBarAgent looks for now.
        let tool = AgentKeyAliases.App(bundleID: "com.example.tool", executableName: "Tool", path: "/Users/me/Applications/Tool.app")
        XCTAssertEqual(
            aliases.handingOver(tool, item: "Item-0", in: ["status:com.example.tool::Item-0": 349, "status:com.example.tool::Item-1": 350, "module:Clock": 0]),
            ["status:Tool::Item-0": 349, "status:Tool::Item-1": 350, "module:Clock": 0]
        )
        XCTAssertNil(aliases.handingOver(tool, item: "Item-0", in: saved), "already saved under the current name")

        // Moved into /Applications and relaunched: the bundle ID counts again.
        let moved = aliases.updated(with: [.init(bundleID: "com.example.tool", executableName: "Tool", path: "/Applications/Tool.app")])
        XCTAssertEqual(moved.reading(saved), saved)
        XCTAssertEqual(moved.writing(saved), saved)
    }

    func testHiddenIconsReturnBehindTheSpacerAfterRenumbering() {
        // Bluetooth appeared while the Hidden zone was open, so the spacer was not renumbered with the others.
        let previous = ["module:Clock": 0, "status:a::Item-0": 179, "HS": 642, "status:h::Item-0": 956, "status:i::Item-0": 969, "status:quit::Item-0": 473]
        let current = ["module:Clock": 0, "module:Bluetooth": 179, "status:a::Item-0": 195, "HS": 642, "status:h::Item-0": 446, "status:i::Item-0": 602, "status:quit::Item-0": 537]
        let anchors = MenuBarAgentLayout.ZoneAnchors(hiddenSpacerKey: "HS", alwaysHiddenSpacerKey: nil)
        let undone = NewItemPlacement.undoingSpacerDrift(in: current, previous: previous, anchors: anchors)
        XCTAssertEqual(undone?.order, ["module:Clock", "module:Bluetooth", "status:a::Item-0", "status:quit::Item-0", "HS", "status:h::Item-0", "status:i::Item-0"])
        XCTAssertEqual(undone?.positions, previous)
        XCTAssertNil(NewItemPlacement.undoingSpacerDrift(in: previous.mapValues { $0 + 16 }, previous: previous, anchors: anchors))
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

    func testHostedClassificationIgnoresStaleCollapsedSpacers() {
        let collapsed = SpacerGeometry(
            screenBounds: screenBounds,
            toggleFrame: CGRect(x: 1320, y: 0, width: 24, height: 24),
            hiddenSpacerFrame: CGRect(x: 1180, y: 0, width: 856, height: 24),
            alwaysHiddenSpacerFrame: CGRect(x: 1020, y: 0, width: 856, height: 24),
            isHiddenExpanded: false,
            isAlwaysHiddenExpanded: false
        )
        let hiddenOnly = SpacerGeometry(
            screenBounds: screenBounds,
            toggleFrame: CGRect(x: 1320, y: 0, width: 24, height: 24),
            hiddenSpacerFrame: CGRect(x: 1180, y: 0, width: 8, height: 24),
            alwaysHiddenSpacerFrame: CGRect(x: 1150, y: 0, width: 856, height: 24),
            isHiddenExpanded: true,
            isAlwaysHiddenExpanded: false
        )
        let visible = CGRect(x: 1100, y: 4, width: 24, height: 24)
        XCTAssertEqual(SectionClassifier.classifyHosted(itemFrame: visible, geometry: collapsed), .shown)
        XCTAssertEqual(SectionClassifier.classifyHosted(itemFrame: visible, geometry: hiddenOnly), .hidden)
        XCTAssertEqual(SectionClassifier.classifyHosted(itemFrame: CGRect(x: 940, y: 4, width: 24, height: 24), geometry: makeExpandedGeometry()), .alwaysHidden)
    }

    func testHostedSyntheticWindowIDsAreStableAndFlagged() {
        let id = MenuItemSnapshots.syntheticWindowID(pid: 4242, persistenceKey: "com.example.app#0")
        XCTAssertEqual(id, MenuItemSnapshots.syntheticWindowID(pid: 4242, persistenceKey: "com.example.app#0"))
        XCTAssertNotEqual(id, MenuItemSnapshots.syntheticWindowID(pid: 4243, persistenceKey: "com.example.app#0"))
        XCTAssertNotEqual(id & 0x8000_0000, 0)
    }

    func testIconNeverGetsTheSlotOfACollapsedSpacer() {
        let slots = [CGRect(x: 555, y: 0, width: 856, height: 30), CGRect(x: 1411, y: 0, width: 44, height: 30)]
        XCTAssertEqual(HostedMenuBarReader.slot(ofIconAt: CGRect(x: 1412, y: 0, width: 42, height: 30), in: slots), slots[1])
        XCTAssertNil(HostedMenuBarReader.slot(ofIconAt: CGRect(x: 1300, y: 0, width: 56, height: 30), in: slots))
    }

    func testFoldedIconFollowsItsAppThroughARelaunch() {
        let item = MenuBarItemSnapshot(
            windowID: 1, pid: 4242, bundleIdentifier: "com.example.app", ownerName: "App", windowTitle: "",
            identity: MenuBarItemIdentity(ownerKey: "com.example.app"), frame: CGRect(x: 1100, y: 4, width: 24, height: 24), isOffscreen: true,
            isSystemImmovable: false, currentSection: .hidden
        )
        XCTAssertEqual(HostedMenuBarScanner.currentPID(of: item, running: [(4242, "com.example.app"), (4243, "com.example.app")], takenPIDs: [4242]), 4242)
        XCTAssertEqual(HostedMenuBarScanner.currentPID(of: item, running: [(77, "com.other.app"), (4300, "com.example.app")], takenPIDs: [4242, 77]), 4300)
        XCTAssertNil(HostedMenuBarScanner.currentPID(of: item, running: [(4243, "com.example.app")], takenPIDs: [4242, 4243]))
        XCTAssertNil(HostedMenuBarScanner.currentPID(of: item, running: [], takenPIDs: [4242]))
    }

    func testTahoeHostedWindowsMatchTheItemTheyDraw() {
        let items = [CGRect(x: 1000, y: 0, width: 24, height: 24), CGRect(x: 1024, y: 0, width: 30, height: 24), CGRect(x: -600, y: 0, width: 22, height: 24)]
        XCTAssertEqual(AccessibilityItems.indexOfItem(drawnBy: CGRect(x: 1023, y: 0, width: 32, height: 24), in: items), 1)
        XCTAssertEqual(AccessibilityItems.indexOfItem(drawnBy: CGRect(x: -600, y: 0, width: 22, height: 24), in: items), 2)
        XCTAssertNil(AccessibilityItems.indexOfItem(drawnBy: CGRect(x: 1200, y: 0, width: 22, height: 24), in: items))
    }

    func testStatusWindowKeepsItsAppWhileIconsSlide() {
        var owners = StatusWindowOwners()
        let start = Date(timeIntervalSince1970: 0)
        func owner(_ found: pid_t?, after seconds: TimeInterval, running: Set<pid_t> = [10, 20]) -> pid_t? {
            owners.owner(of: 1, found: found, now: start.addingTimeInterval(seconds)) { running.contains($0) }
        }

        XCTAssertEqual(owner(10, after: 0), 10)
        XCTAssertEqual(owner(20, after: 1), 10, "a neighbor's stale position does not count")
        XCTAssertEqual(owner(nil, after: 1.1), 10, "a busy app is remembered")
        XCTAssertEqual(owner(10, after: 1.2), 10)
        XCTAssertEqual(owner(20, after: 5), 10, "the earlier mix-up is forgotten")
        XCTAssertEqual(owner(20, after: 6.1), 20, "a lasting finding corrects a wrong first one")
        XCTAssertNil(owner(nil, after: 7, running: [10]), "an app that quit is forgotten")
    }

    func testMenuBarAgentPositionsChangeAsLittleAsPossible() {
        typealias Slot = MenuBarAgentLayout.Slot
        XCTAssertEqual(MenuBarAgentLayout.plannedPositions(for: [
            Slot(key: "clock", position: 10, isFixed: true), Slot(key: "b", position: 30, isFixed: false),
            Slot(key: "c", position: 20, isFixed: false), Slot(key: "d", position: 40, isFixed: false)
        ]), ["c": 35])
        XCTAssertEqual(MenuBarAgentLayout.plannedPositions(for: [
            Slot(key: "clock", position: 0, isFixed: true), Slot(key: "b", position: 16, isFixed: false), Slot(key: "new", position: nil, isFixed: false)
        ]), ["new": 32])
        XCTAssertEqual(MenuBarAgentLayout.plannedPositions(for: [
            Slot(key: "clock", position: 0, isFixed: true), Slot(key: "b", position: 5, isFixed: false),
            Slot(key: "cc", position: 6, isFixed: true), Slot(key: "c", position: 3, isFixed: false)
        ]), ["c": 22])
        XCTAssertTrue(MenuBarAgentLayout.plannedPositions(for: [
            Slot(key: "a", position: 10, isFixed: false), Slot(key: "b", position: 20, isFixed: false)
        ]).isEmpty)
        XCTAssertTrue(MenuBarAgentLayout.plannedPositions(for: [
            Slot(key: "clock", position: 0, isFixed: true), Slot(key: "battery", position: 201, isFixed: false),
            Slot(key: "aldente", position: 201, isFixed: false), Slot(key: "surge", position: 243, isFixed: false),
            Slot(key: "stale", position: 438, isFixed: false), Slot(key: "len", position: 438, isFixed: false)
        ]).isEmpty)
        let positions = ["status:com.example::Item-1": 500, "status:com.example::Item-0": 300, "status:com.example.other::Item-0": 100]
        XCTAssertEqual(MenuBarAgentLayout.statusKeys(forBundleID: "com.example", in: positions),
                       ["status:com.example::Item-0", "status:com.example::Item-1"])
    }

    func testIconsMovedBackTogetherKeepTheirOrder() {
        let anchors = MenuBarAgentLayout.ZoneAnchors(hiddenSpacerKey: "spacer", alwaysHiddenSpacerKey: nil)
        XCTAssertEqual(MenuBarAgentLayout.order(moving: ["c": .hidden, "a": .hidden, "b": .hidden], in: ["x", "c", "a", "b", "spacer", "y"], anchors: anchors),
                       ["x", "spacer", "c", "a", "b", "y"])
        XCTAssertEqual(MenuBarAgentLayout.order(moving: ["c": .shown, "a": .shown], in: ["x", "spacer", "c", "a", "y"], anchors: anchors),
                       ["x", "c", "a", "spacer", "y"])
    }

    func testStaleMenuBarAgentKeysAreNotTakenForAnIconsKey() {
        func key(_ app: String, _ name: String = "Item-0") -> String { MenuBarAgentLayout.statusKey(bundleID: app, autosaveName: name) }
        func icons(_ apps: [String]) -> [AgentKeyMatcher.Icon] { apps.map { AgentKeyMatcher.Icon(bundleID: $0) } }
        let saved = [
            key("shown"): 235, key("clean", "Pinned"): 809, key("jdk"): 1019, key("qq"): 1070,
            key("tiny"): 1079, key("clean"): 1087, key("toolbox"): 1096
        ]
        var matcher = AgentKeyMatcher()
        XCTAssertEqual(matcher.match(icons(["shown", "jdk", "qq", "tiny", "clean", "toolbox"]), positions: saved)[4], .init(key: key("clean")))
        XCTAssertEqual(matcher.match(icons(["clean"]), positions: saved)[0], .init(key: key("clean")), "Neighbors are folded, the proof stays")
        XCTAssertEqual(matcher.match(icons(["shown", "jdk", "toolbox", "clean", "tiny"]), positions: saved)[3], .init(key: key("clean")), "Nothing fits, the proof stays")
        XCTAssertEqual(matcher.match(icons(["shown", "clean", "jdk"]), positions: saved, isOrderReliable: false)[1], .init(key: key("clean")), "A doubtful order refutes nothing")
        let chain = saved.merging([key("web", "a"): 700, key("web", "b"): 1080, key("clean"): 1075]) { $1 }
        XCTAssertEqual(matcher.match(icons(["shown", "clean", "web", "toolbox"]), positions: chain)[2], .init(key: key("web", "b")), "A proven icon is a neighbor")
        var renamed = saved
        renamed[key("clean", "New")] = 1090
        XCTAssertEqual(matcher.match(icons(["clean"]), positions: renamed)[0].alternates.count, 2, "Another saved key voids the proof")

        let paired = [key("web", "a"): 300, key("web", "b"): 900]
        _ = matcher.match(icons(["web", "web"]), positions: paired)
        XCTAssertEqual(matcher.match(icons(["web"]), positions: paired)[0], .init(key: key("web", "a")), "The folded second icon keeps its key")
    }

    func testMenuBarAgentKeysThatCannotBeToldApartMoveTogether() {
        func key(_ app: String, _ name: String = "Item-0") -> String { MenuBarAgentLayout.statusKey(bundleID: app, autosaveName: name) }
        let saved = [key("shown"): 307, key("web", "a"): 857, key("web", "b"): 985, key("web", "c"): 1002, key("web", "d"): 1011, key("jdk"): 1019]
        var matcher = AgentKeyMatcher()
        let matches = matcher.match(["shown", "web", "web", "jdk"].map { AgentKeyMatcher.Icon(bundleID: $0) }, positions: saved)
        XCTAssertEqual(Set(matches[1...2].flatMap { [$0.key!] + $0.alternates }), Set(["a", "b", "c", "d"].map { key("web", $0) }))
        XCTAssertEqual(
            MenuBarAgentLayout.order(["x", "lead", "y"], keepingTogether: ["lead": ["late", "early"]], positions: ["early": 1, "x": 5, "lead": 7, "y": 9, "late": 20]),
            ["x", "early", "lead", "late", "y"]
        )
    }

    func testMenuBarAgentOrdersFollowZonesAndDrafts() {
        let anchors = MenuBarAgentLayout.ZoneAnchors(hiddenSpacerKey: "HS", alwaysHiddenSpacerKey: "AHS")
        XCTAssertEqual(
            MenuBarAgentLayout.order(moving: ["a": .hidden, "x": .shown, "y": .alwaysHidden], in: ["clock", "a", "HS", "x", "AHS", "y", "z"], anchors: anchors),
            ["clock", "x", "HS", "a", "AHS", "y", "z"]
        )
        XCTAssertEqual(MenuBarAgentLayout.order(
            draft: [.shown: ["p", "q"], .hidden: ["h1", "h2"], .alwaysHidden: ["z"]],
            agentKeys: ["p": "P", "q": "Q", "h1": "H1", "h2": "H2", "z": "Z"],
            anchors: anchors, toggleKey: "T", positions: ["Q": 10, "T": 20, "P": 30]
        ), ["Q", "T", "P", "HS", "H2", "H1", "AHS", "Z"])
    }

    func testToggleStaysBetweenItsNeighborsWhenAnIconChangesZone() {
        let anchors = MenuBarAgentLayout.ZoneAnchors(hiddenSpacerKey: "HS", alwaysHiddenSpacerKey: "AHS")
        let keys = ["a": "A", "s": "S", "x": "X"]
        XCTAssertEqual(MenuBarAgentLayout.order(
            draft: [.shown: ["s", "a", "x"]], agentKeys: keys, anchors: anchors, toggleKey: "T",
            positions: ["A": 10, "T": 20, "S": 30, "HS": 40, "X": 50, "AHS": 60]
        ), ["X", "A", "T", "S", "HS", "AHS"])
        XCTAssertEqual(MenuBarAgentLayout.order(
            draft: [.shown: ["s", "a"], .hidden: ["x"]], agentKeys: keys, anchors: anchors, toggleKey: "T",
            positions: ["X": 5, "A": 10, "T": 20, "S": 30, "HS": 40, "AHS": 60]
        ), ["A", "T", "S", "HS", "X", "AHS"])
    }

    func testEachNewVersionIsAnnouncedOnceAndCanBeSkipped() {
        var prefs = BarTidyPreferences()
        let (old, new) = (SemVer("1.2.0")!, SemVer("1.3.0")!)
        XCTAssertTrue(UpdateReminder.showsCard(for: old, preferences: prefs))
        prefs.announcedUpdateVersion = "1.2.0"
        XCTAssertFalse(UpdateReminder.showsCard(for: old, preferences: prefs))
        XCTAssertTrue(UpdateReminder.showsBadge(for: old, preferences: prefs), "The badge stays after the card")
        prefs.skippedUpdateVersion = "1.2.0"
        XCTAssertFalse(UpdateReminder.showsBadge(for: old, preferences: prefs))
        XCTAssertTrue(UpdateReminder.showsCard(for: new, preferences: prefs), "Skipping a version does not skip the next one")
        let now = Date(timeIntervalSince1970: 0)
        XCTAssertLessThan(UpdateReminder.nextCheck(after: now, succeeded: false), UpdateReminder.nextCheck(after: now, succeeded: true))
    }

    // 回归：应用布局时只给在场的图标编号，没在运行的应用因此换了位置甚至分区。
    func testAppsThatAreNotRunningKeepTheirPlaceWhenADraftIsApplied() {
        let anchors = MenuBarAgentLayout.ZoneAnchors(hiddenSpacerKey: "HS", alwaysHiddenSpacerKey: "AHS")
        let positions = ["A": 10, "T": 20, "gone1": 25, "S": 30, "HS": 40, "gone2": 45, "X": 50, "gone3": 55, "gone4": 56, "Y": 58, "AHS": 60, "gone5": 70]
        func order(_ draft: [MenuBarSection: [String]]) -> [String] {
            MenuBarAgentLayout.order(draft: draft, agentKeys: ["a": "A", "s": "S", "x": "X", "y": "Y"], anchors: anchors, toggleKey: "T", positions: positions)
        }
        XCTAssertEqual(order([.shown: ["s", "a"], .hidden: ["y", "x"]]), positions.sorted { $0.value < $1.value }.map(\.key), "An unchanged draft moves nothing")
        XCTAssertEqual(
            order([.shown: ["s", "a"], .hidden: ["x", "y"]]),
            ["A", "T", "gone1", "S", "HS", "gone2", "Y", "X", "gone3", "gone4", "AHS", "gone5"], "They follow the icon on their right"
        )
        XCTAssertEqual(
            order([.shown: ["s", "a"], .hidden: ["y"], .alwaysHidden: ["x"]]),
            ["A", "T", "gone1", "S", "HS", "gone2", "gone3", "gone4", "Y", "AHS", "gone5", "X"], "They stay in their zone when that icon leaves it"
        )
    }

    private func layoutItem(_ name: String, x: CGFloat, width: CGFloat = 24, section: MenuBarSection, isOffscreen: Bool = false, isFixed: Bool = false, isCovered: Bool = false) -> MenuBarItemSnapshot {
        MenuBarItemSnapshot(
            windowID: 1, pid: 1, bundleIdentifier: name, ownerName: name, windowTitle: "",
            identity: MenuBarItemIdentity(ownerKey: name), frame: CGRect(x: x, y: 0, width: width, height: 24),
            isOffscreen: isOffscreen, isSystemImmovable: isFixed, currentSection: section, isCoveredByMenus: isCovered
        )
    }

    func testPreviewOfAnIconCoveredByAPillIsRejected() {
        let item = layoutItem("p", x: 352, width: 55, section: .hidden)
        func crop(pillX: CGFloat, width: CGFloat = 47.5) -> CGRect? {
            HostedIconCapturer.cropFrame(for: item, layout: HostedMenuBarReader.BarLayout(
                slots: [CGRect(x: 352, y: 0, width: 55, height: 30), CGRect(x: 407, y: 0, width: 38, height: 30)],
                liveActivities: [CGRect(x: pillX, y: 1.5, width: width, height: 27)]
            ))
        }
        XCTAssertNil(crop(pillX: 390))
        // Far wider than the icon, reaching past it on both sides.
        XCTAssertNil(crop(pillX: 270, width: 200))
        XCTAssertNil(crop(pillX: 300, width: 200))
        XCTAssertEqual(crop(pillX: 405), CGRect(x: 352, y: 0, width: 53, height: 30))
    }

    func testManualDragsAcrossZonesBecomeRules() {
        let toHidden = layoutItem("a", x: 1100, section: .hidden)
        let toAlways = layoutItem("b", x: 940, section: .alwaysHidden, isOffscreen: true)
        let stays = layoutItem("c", x: 1240, section: .shown)
        let folded = layoutItem("d", x: 1240, section: .alwaysHidden, isOffscreen: true)
        let new = layoutItem("e", x: 1100, section: .hidden)
        let relaunched = layoutItem("f", x: 1100, section: .hidden)
        var preferences = BarTidyPreferences()
        preferences.itemRules = [relaunched.id: .shown]
        let clock = layoutItem("clock", x: 1100, section: .shown, isFixed: true)
        let previous: [String: MenuBarSection] = [
            toHidden.id: .shown, toAlways.id: .hidden, stays.id: .shown, folded.id: .alwaysHidden, clock.id: .shown
        ]
        let items = [toHidden, toAlways, stays, folded, new, relaunched, clock]
        XCTAssertEqual(
            ManualMoves.rules(items: items, previous: previous, preferences: preferences),
            [toHidden.id: .hidden, toAlways.id: .alwaysHidden, new.id: .hidden]
        )
    }

    func testDropsKeepIconsOfQuitAppsInTheirZone() {
        let anchors = MenuBarAgentLayout.ZoneAnchors(hiddenSpacerKey: "HS", alwaysHiddenSpacerKey: "AHS")
        let previous = ["a": 100, "quitShown": 500, "HS": 600, "h": 700, "quitHidden": 800, "AHS": 900]
        let current = ["a": 420, "quitShown": 500, "HS": 300, "h": 400, "quitHidden": 800, "AHS": 450]
        XCTAssertEqual(
            ManualMoves.drifted(previous: previous, current: current, present: ["a", "h"], anchors: anchors),
            ["quitShown": .shown, "quitHidden": .hidden]
        )
        XCTAssertTrue(ManualMoves.drifted(previous: previous, current: previous, present: [], anchors: anchors).isEmpty)
    }

    func testSortingAStripKeepsFixedIconsAndTheMarkerInPlace() {
        let keys = ["w", "marker", "a2", "s", "a1", "clock"]
        let names = ["w": "WeChat", "a2": "app 10", "a1": "App 2", "s": "Surge"]
        XCTAssertEqual(DraftSorter.sorted(keys, names: names, ascending: true), ["a1", "marker", "a2", "s", "w", "clock"])
        XCTAssertEqual(DraftSorter.sorted(keys, names: names, ascending: false), ["w", "marker", "s", "a2", "a1", "clock"])
        XCTAssertEqual(DraftSorter.sorted(["q1", "q2"], names: ["q1": "QQ", "q2": "QQ"], ascending: false), ["q1", "q2"])
    }

    func testShownZoneRoomFollowsTheDraft() {
        let shown = [layoutItem("a", x: 1200, section: .shown), layoutItem("b", x: 1224, section: .shown), layoutItem("w", x: 1248, width: 72, section: .shown)]
        let hidden = layoutItem("h", x: 1100, width: 48, section: .hidden)
        let folded = layoutItem("f", x: 1240, section: .shown, isOffscreen: true)
        func room(_ items: [MenuBarItemSnapshot], _ draft: [String], edge: CGFloat = 1000) -> Int? {
            ShownZoneRoom.remainingIcons(items: items, draftShown: draft, toggleFrame: CGRect(x: 1320, y: 0, width: 24, height: 24), leadingEdge: edge)
        }
        let live = shown.map(\.id)
        XCTAssertEqual(room(shown + [hidden], live), 8)
        XCTAssertEqual(room(shown + [hidden], live + [hidden.id]), 6)
        XCTAssertEqual(room(shown + [hidden], [shown[0].id, shown[1].id]), 11)
        XCTAssertEqual(room(shown + [folded], live + [folded.id], edge: 1190), 0)
        XCTAssertNil(room([hidden], []))
    }

    func testHiddenZoneOpensInTheBarOnlyWhenItFits() {
        let shown = [layoutItem("a", x: 1200, section: .shown), layoutItem("b", x: 1224, section: .shown)]
        let hidden = layoutItem("h", x: 0, width: 48, section: .hidden, isOffscreen: true)
        let dropped = layoutItem("s", x: 1240, section: .shown, isOffscreen: true)
        func fits(_ items: [MenuBarItemSnapshot], spacer: CGFloat = 0, edge: CGFloat) -> Bool {
            ShownZoneRoom.hiddenZoneFits(items: items, toggleFrame: CGRect(x: 1320, y: 0, width: 24, height: 24), spacerWidth: spacer, leadingEdge: edge)
        }
        XCTAssertTrue(fits(shown + [hidden], edge: 1152))
        XCTAssertFalse(fits(shown + [hidden], edge: 1153))
        XCTAssertTrue(fits(shown + [hidden], spacer: 22, edge: 1130))
        XCTAssertFalse(fits(shown + [hidden], spacer: 22, edge: 1131))
        XCTAssertFalse(fits(shown + [dropped], edge: 0))
        XCTAssertTrue(ShownZoneRoom.hiddenZoneFits(items: [], toggleFrame: nil, spacerWidth: 0, leadingEdge: 1000))
    }

    func testAlwaysHiddenIconsNeedRoomOnlyWhenTheyAreOpenedToo() {
        let items = [
            layoutItem("a", x: 1200, section: .shown),
            layoutItem("h", x: 0, width: 48, section: .hidden, isOffscreen: true),
            layoutItem("z", x: 0, width: 30, section: .alwaysHidden, isOffscreen: true)
        ]
        func fits(edge: CGFloat, zones: Set<MenuBarSection>) -> Bool {
            ShownZoneRoom.hiddenZoneFits(items: items, toggleFrame: nil, spacerWidth: 0, leadingEdge: edge, zones: zones)
        }
        XCTAssertTrue(fits(edge: 1152, zones: [.hidden]))
        XCTAssertFalse(fits(edge: 1152, zones: [.hidden, .alwaysHidden]))
        XCTAssertTrue(fits(edge: 1122, zones: [.hidden, .alwaysHidden]))
    }

    func testNoRoomWhileShownIconsReachUnderTheAppMenus() {
        let items = [
            layoutItem("a", x: 1200, section: .shown),
            layoutItem("h", x: 0, width: 48, section: .hidden, isOffscreen: true)
        ]
        func fits(spacerEnd: CGFloat) -> Bool {
            let spacer = CGRect(x: spacerEnd - 4900, y: 0, width: 4900, height: 24)
            return ShownZoneRoom.hiddenZoneFits(items: items, toggleFrame: nil, hiddenSpacerFrame: spacer, spacerWidth: 0, leadingEdge: 1152)
        }
        XCTAssertTrue(fits(spacerEnd: 1200))
        XCTAssertFalse(fits(spacerEnd: 1100), "the scan leaves out covered icons between 1100 and 1200")
    }

    func testSingleIconLeavesItsZoneAndGoesBackToItsPlace() {
        let order = ["clock", "a", "HS", "h1", "h2", "AHS"]
        let out = MenuBarAgentLayout.order(order, placing: "h2", leftOf: false, "HS")
        XCTAssertEqual(out, ["clock", "a", "h2", "HS", "h1", "AHS"])
        XCTAssertEqual(out.flatMap { MenuBarAgentLayout.order($0, placing: "h2", leftOf: true, "h1") }, order)
        XCTAssertNil(MenuBarAgentLayout.order(order, placing: "h1", leftOf: true, "gone"))
    }

    func testNeighborsOfAnOffscreenIconAreFound() {
        let windows = [(1, 0, 20), (2, 20, 30), (3, 50, 5000)].map { id, x, width in
            StatusWindowMover.StatusWindow(id: CGWindowID(id), pid: 1, frame: CGRect(x: x - 3000, y: 0, width: width, height: 24))
        }
        XCTAssertEqual(StatusWindowMover.neighbor(of: windows[1], on: .right, in: windows)?.id, 3)
        XCTAssertEqual(StatusWindowMover.neighbor(of: windows[1], on: .left, in: windows)?.id, 1)
        XCTAssertNil(StatusWindowMover.neighbor(of: windows[2], on: .right, in: windows))
        XCTAssertEqual(StatusWindowMover.window(at: CGRect(x: -2980.5, y: 0, width: 30, height: 24), in: windows)?.id, 2)
    }

    func testGlobalShortcutIsShownLikeInMenus() {
        XCTAssertEqual(GlobalShortcut(keyCode: 11, modifiers: [.command, .control, .shift], character: "b").displayName, "⌃⇧⌘B")
        XCTAssertEqual(GlobalShortcut(keyCode: 49, modifiers: .option, character: " ").displayName, "⌥Space")
        XCTAssertEqual(GlobalShortcut(keyCode: 96, modifiers: [], character: "\u{F708}").displayName, "F5")
    }

    func testGlobalShortcutRefusesKeysNeededForTyping() {
        XCTAssertTrue(GlobalShortcut(keyCode: 11, modifiers: .option, character: "b").isUsable)
        XCTAssertTrue(GlobalShortcut(keyCode: 96, modifiers: [], character: "").isUsable)
        XCTAssertFalse(GlobalShortcut(keyCode: 11, modifiers: .shift, character: "b").isUsable)
        XCTAssertFalse(GlobalShortcut(keyCode: 49, modifiers: [], character: " ").isUsable)
    }

    func testGlobalShortcutSurvivesSaving() throws {
        var preferences = BarTidyPreferences()
        XCTAssertNil(try JSONDecoder().decode(BarTidyPreferences.self, from: Data("{}".utf8)).toggleShortcut)
        preferences.toggleShortcut = GlobalShortcut(keyCode: 11, modifiers: [.command, .option], character: "b")
        XCTAssertEqual(try JSONDecoder().decode(BarTidyPreferences.self, from: JSONEncoder().encode(preferences)), preferences)
    }

    func testSpacersThatHaveNotMovedYetAreNotSettled() {
        // Frames measured on macOS 26 right after a collapse and 0.13 s later.
        func geometry(always: CGRect, hidden: CGRect, open: Bool) -> SpacerGeometry {
            SpacerGeometry(
                screenBounds: CGRect(x: 0, y: 0, width: 1728, height: 1016), toggleFrame: CGRect(x: 1340, y: 0, width: 38, height: 30),
                hiddenSpacerFrame: hidden, alwaysHiddenSpacerFrame: always, isHiddenExpanded: open, isAlwaysHiddenExpanded: open
            )
        }
        func frame(_ x: CGFloat, _ width: CGFloat) -> CGRect { CGRect(x: x, y: 0, width: width, height: 30) }
        XCTAssertFalse(SectionClassifier.hasSettled(geometry(always: frame(1184, 5016), hidden: frame(1318, 5016), open: false)))
        XCTAssertTrue(SectionClassifier.hasSettled(geometry(always: frame(-8804, 5016), hidden: frame(-3676, 5016), open: false)))
        XCTAssertFalse(SectionClassifier.hasSettled(geometry(always: frame(-8804, 22), hidden: frame(-3676, 22), open: true)))
        XCTAssertTrue(SectionClassifier.hasSettled(geometry(always: frame(1184, 22), hidden: frame(1318, 22), open: true)))
    }

    func testIconsCoveredByMenusKeepTheirOrder() {
        // macOS 26 moves the covered "d" in front of "e"; "n" is new.
        let covered = layoutItem("d", x: 1205, section: .hidden, isOffscreen: true, isCovered: true)
        let rest = [layoutItem("e", x: 1243, section: .hidden), layoutItem("c", x: 1279, section: .hidden), layoutItem("n", x: 1300, section: .hidden)]
        func order(_ items: [MenuBarItemSnapshot]) -> [String] {
            LiveOrder.sorted(items, settledKeys: ["e", "d", "c"].map { layoutItem($0, x: 0, section: .hidden).id }).map(\.ownerName)
        }
        XCTAssertEqual(order([covered] + rest), ["n", "e", "d", "c"])
        XCTAssertEqual(order(rest.reversed()), ["e", "c", "n"])
    }

    func testOldDefaultRevealModeBecomesAutomatic() throws {
        func mode(_ json: String) throws -> ExpandPresentationMode {
            try JSONDecoder().decode(BarTidyPreferences.self, from: Data(json.utf8)).expandMode
        }
        XCTAssertEqual(try mode("{}"), .automatic)
        XCTAssertEqual(try mode(#"{"expandMode":"inline"}"#), .automatic)
        XCTAssertEqual(try mode(#"{"expandMode":"alwaysInline"}"#), .inline)
        XCTAssertEqual(try mode(#"{"expandMode":"popupBar"}"#), .popupBar)
    }

    func testGapsSurviveSavingAndAreNotIcons() throws {
        var preferences = BarTidyPreferences()
        XCTAssertTrue(try JSONDecoder().decode(BarTidyPreferences.self, from: Data("{}".utf8)).gaps.isEmpty)
        let gap = MenuBarGap(width: 20, mark: .symbol, symbolName: "leaf.fill", color: .green)
        preferences.gaps = [gap]
        preferences.showsZoneDividers = true
        let decoded = try JSONDecoder().decode(BarTidyPreferences.self, from: JSONEncoder().encode(preferences))
        XCTAssertEqual(decoded, preferences)
        XCTAssertEqual(gap.autosaveName, "BarTidy.Gap.\(gap.id)")

        let icon = layoutItem("a", x: 1200, section: .shown)
        let gapItem = MenuBarItemSnapshot(
            windowID: 2, pid: 1, bundleIdentifier: nil, ownerName: "", windowTitle: "", identity: gap.identity,
            frame: CGRect(x: 1224, y: 0, width: 80, height: 24), isOffscreen: false, isSystemImmovable: false, currentSection: .shown
        )
        XCTAssertTrue(gapItem.isGap)
        XCTAssertFalse(icon.isGap)
        XCTAssertEqual(gapItem.id, gap.persistenceKey)
        // A wide gap takes room but does not count as a typical icon.
        XCTAssertEqual(ShownZoneRoom.remainingIcons(items: [icon, gapItem], draftShown: [icon.id, gapItem.id], toggleFrame: nil, leadingEdge: 1080), 5)
    }

    func testExpandsWhileDraggingDefaultsToOn() throws {
        XCTAssertTrue(try JSONDecoder().decode(BarTidyPreferences.self, from: Data("{}".utf8)).expandsWhileDragging)
    }

    func testMenuBarSystemIsHostedFromMacOS27On() {
        for version in [14, 15, 16, 26] {
            XCTAssertEqual(MenuBarSystem(majorVersion: version), .window)
        }
        for version in [27, 28] {
            XCTAssertEqual(MenuBarSystem(majorVersion: version), .hosted)
        }
    }

    func testWindowMenuBarTraits() {
        for version in [14, 15] {
            let traits = WindowMenuBarTraits(majorVersion: version)
            XCTAssertFalse(traits.controlCenterOwnsWindows)
            XCTAssertTrue(traits.capturesHiddenIcons)
            XCTAssertFalse(traits.makesRoomBeforeRelease)
        }
        // Binaries built with an older SDK may see macOS 26 as 16.
        for version in [16, 26] {
            let traits = WindowMenuBarTraits(majorVersion: version)
            XCTAssertTrue(traits.controlCenterOwnsWindows)
            XCTAssertFalse(traits.capturesHiddenIcons)
            XCTAssertTrue(traits.makesRoomBeforeRelease)
        }
    }

    func testDeadlineReturnsTheResultOfWorkThatFinishesInTime() async throws {
        let value = try await Deadline.run(seconds: 5) { 7 }
        XCTAssertEqual(value, 7)
    }

    func testDeadlineGivesUpOnWorkThatNeverFinishes() async {
        do {
            _ = try await Deadline.run(seconds: 0.05) {
                await withUnsafeContinuation { (_: UnsafeContinuation<Int, Never>) in }
            }
            XCTFail("Expected Deadline.Exceeded")
        } catch {
            XCTAssertTrue(error is Deadline.Exceeded)
        }
    }
}
