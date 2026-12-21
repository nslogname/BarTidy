import Foundation
import CoreGraphics
import XCTest
@testable import BarTidyCore

final class BarTidyCoreTests: XCTestCase {
    func testRepairDoesNotPushLiveItemsAcrossFixedSpacersForDormantKeys() throws {
        let anchors = MenuBarAgentLayout.ZoneAnchors(hiddenSpacerKey: "H", alwaysHiddenSpacerKey: "A")
        let fill = "status:example::BarTidy.HiddenFill.narrow"
        let positions = ["T": 10, "H": 13, fill: 14, "A": 17, "stale1": 11, "stale2": 12, "live": 16]
        let keys = MenuBarAgentLayout.repairKeys(active: ["live"], anchors: anchors, toggle: "T", positions: positions)
        let order = try XCTUnwrap(MenuBarAgentLayout.order(moving: ["live": .shown],
            in: MenuBarAgentLayout.currentOrder(of: keys, positions: positions), anchors: anchors))
        XCTAssertEqual(order, ["T", "live", "H", fill, "A"])
        let changes = MenuBarAgentLayout.plannedPositions(for: order.map {
            .init(key: $0, position: positions[$0], isFixed: $0 != "live")
        })
        XCTAssertEqual(changes, ["live": 11])
    }

    func testSavedHiddenOrderIgnoresDiscoveryOrderAndMissingKeys() {
        for live in [["c", "new", "a", "b"], ["b", "new", "c", "a"]] {
            XCTAssertEqual(LayoutDiffPlanner.savedOrder(live, keys: ["a", "missing", "b", "c", "a"], id: { $0 }),
                           ["a", "new", "b", "c"])
        }
    }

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

    func testBackgroundRescueOnlyRehidesLeakedHiddenItems() {
        let engine = ReconcilerEngine()
        var prefs = BarTidyPreferences()
        prefs.alwaysHiddenEnabled = true
        let hiddenId = MenuBarItemIdentity(ownerKey: "com.tencent.WeWorkMac", itemIndex: 0)
        prefs.itemRules[hiddenId.persistenceKey] = .hidden
        let leaked = MenuBarItemSnapshot(
            windowID: 6002, pid: 8002, bundleIdentifier: "com.tencent.WeWorkMac", ownerName: "WeWork",
            windowTitle: "", identity: hiddenId, frame: CGRect(x: 1106, y: 0, width: 36, height: 24),
            isOffscreen: false, isSystemImmovable: false, currentSection: .shown
        )

        let plan = engine.planActions(items: [leaked], preferences: prefs, geometry: makeCollapsedGeometry(), rescueOnly: true)
        XCTAssertEqual(plan.actions.count, 1)
        XCTAssertEqual(plan.actions.first?.destination, .hidden)
        XCTAssertFalse(plan.needsTemporaryExpand)

        let revealedPlan = engine.planActions(
            items: [leaked],
            preferences: prefs,
            geometry: makeCollapsedGeometry(),
            rescueOnly: true,
            revealedItemKeys: [hiddenId.persistenceKey]
        )
        XCTAssertTrue(revealedPlan.actions.isEmpty)
    }

    func testToggleReplicaCacheDropsStaleFrames() {
        let stale = [CGRect(x: 1184, y: 0, width: 36, height: 24)]
        XCTAssertTrue(HostedMenuBarMetrics.refreshedToggleReplicas(previous: stale, latest: []).isEmpty)
        let latest = [
            CGRect(x: 1184, y: 0, width: 36, height: 24),
            CGRect(x: -327, y: 0, width: 36, height: 24)
        ]
        XCTAssertEqual(HostedMenuBarMetrics.refreshedToggleReplicas(previous: stale, latest: latest), latest)
    }

    func testDistinctToggleClicksAndIndependentReveals() {
        var clicks = ToggleClickGate()
        let primary = CGPoint(x: 1234, y: 10)
        XCTAssertTrue(clicks.accept(timestamp: 12, point: primary))
        XCTAssertFalse(clicks.accept(timestamp: 12.0001, point: primary))
        XCTAssertFalse(clicks.accept(timestamp: 12.05, point: primary))
        XCTAssertTrue(clicks.accept(timestamp: 12.1, point: CGPoint(x: -300, y: 10)))
        XCTAssertTrue(clicks.accept(timestamp: 12.2, point: primary))
        var manual = PopupReveal()
        let watches: Set<String> = ["A", "B"]
        XCTAssertNil(manual.replace(with: "C", watches: watches))
        XCTAssertEqual(manual.replace(with: "D", watches: watches), "C")
        XCTAssertEqual(manual.protectedKeys(watches: watches), ["A", "B", "D"])
        XCTAssertNil(manual.replace(with: nil, watches: watches.union(["D"])))
        XCTAssertEqual(manual.protectedKeys(watches: watches), watches)
    }

    func testMenuAndSubmenuProtectAcrossPeriodicTicks() {
        var menu = MenuInteraction(pid: 123, key: "sample", now: 0)
        XCTAssertTrue(menu.isActive(menuVisible: false, now: 0.5))
        for time in [2.0, 6, 8, 12, 30, 60] {
            XCTAssertTrue(menu.isActive(menuVisible: true, now: time))
        }
        XCTAssertTrue(menu.isActive(menuVisible: false, now: 60.25))
        XCTAssertTrue(menu.isActive(menuVisible: true, now: 60.5))
        XCTAssertTrue(menu.isActive(menuVisible: nil, now: 62))
        menu.clicked(at: CGPoint(x: -350, y: 10), replicas: [CGRect(x: -360, y: 0, width: 32, height: 30)], now: 62.1)
        XCTAssertTrue(menu.isActive(menuVisible: false, now: 63))
        XCTAssertFalse(menu.isActive(menuVisible: false, now: 64))
    }

    func testRestoreRequiresFreshGenerationAndConfirmedTarget() {
        var menu = MenuInteraction(pid: 42, key: "fixture", now: 0)
        let original = menu.generation
        XCTAssertFalse(menu.confirmsRestore(started: original, ownerRunning: true, observedPID: nil, section: nil, destination: .hidden))
        XCTAssertTrue(menu.confirmsRestore(started: original, ownerRunning: false, observedPID: nil, section: nil, destination: .hidden))
        menu.clicked(at: CGPoint(x: -2400, y: 15), replicas: [CGRect(x: -2410, y: 0, width: 36, height: 30)], now: 12)
        XCTAssertFalse(menu.confirmsRestore(started: original, ownerRunning: true, observedPID: 42, section: .hidden, destination: .hidden))
        XCTAssertFalse(menu.confirmsRestore(started: menu.generation, ownerRunning: true, observedPID: 45, section: .hidden, destination: .hidden))
        XCTAssertTrue(menu.confirmsRestore(started: menu.generation, ownerRunning: true, observedPID: 42, section: .hidden, destination: .hidden))
    }

    func testPartialScreenScanAndReopenDuringWrite() {
        var menu = MenuInteraction(pid: 42, key: "fixture", now: 0)
        let screens = [CGRect(x: -1920, y: 0, width: 1920, height: 1080), screenBounds]
        let left = CGRect(x: -380, y: 0, width: 32, height: 30)
        let main = CGRect(x: 1130, y: 0, width: 32, height: 33)
        let point = CGPoint(x: -370, y: 15)
        menu.refreshReplicas([main, left], screens: screens, now: 0)
        let started = menu.generation
        menu.refreshReplicas([main], screens: screens, now: 1.4)
        menu.clicked(at: point, now: 1.4)
        XCTAssertTrue(menu.isActive(menuVisible: false, now: 1.6))
        XCTAssertTrue(menu.needsRevealAfterRestore(started: started, observedPID: 42, section: .hidden))
        XCTAssertTrue(menu.needsRevealAfterRestore(started: started, observedPID: nil, section: nil))
        XCTAssertFalse(menu.needsRevealAfterRestore(started: started, observedPID: 43, section: .hidden))
        XCTAssertFalse(menu.needsRevealAfterRestore(started: started, observedPID: 42, section: .shown))
        let renewed = menu.generation
        menu.refreshReplicas([main], screens: screens, now: 4)
        menu.clicked(at: point, now: 4)
        XCTAssertEqual(menu.generation, renewed)
        menu.refreshReplicas([left], screens: screens, now: 5)
        menu.clicked(at: point, now: 5.1)
        XCTAssertTrue(menu.needsRevealAfterRestore(started: renewed, observedPID: 42, section: .hidden))
    }

    func testReclick100msAfterWriteWithOnlyMainReplicaReported() {
        var menu = MenuInteraction(pid: 42, key: "target", now: 0)
        let left = CGRect(x: -3360, y: -224, width: 1440, height: 2560)
        let screens = [screenBounds, left]
        let replica = CGRect(x: -2200, y: -224, width: 32, height: 28)
        menu.refreshReplicas([replica], screens: screens, now: 0)
        let write = menu.generation
        menu.refreshReplicas([CGRect(x: 500, y: 0, width: 32, height: 28)], screens: screens, now: 1.8)
        menu.clicked(at: CGPoint(x: -2184, y: -210), now: 1.9)
        XCTAssertTrue(menu.needsRevealAfterRestore(started: write, observedPID: 42, section: .hidden))
        XCTAssertFalse(menu.confirmsRestore(started: write, ownerRunning: true, observedPID: 42,
                                           section: .hidden, destination: .hidden))
        XCTAssertTrue(menu.isActive(menuVisible: false, now: 2.5))
    }

    func testPopupRestorePreservesNeighborsAndUnrelatedMoves() {
        let anchors = MenuBarAgentLayout.ZoneAnchors(hiddenSpacerKey: "H", alwaysHiddenSpacerKey: "A")
        let original = ["H", "B", "T", "C", "A"]
        for (moved, expected) in [
            (["H", "T", "B", "C", "A"], original),
            (["H", "T", "D", "B", "C", "A"], ["H", "D", "B", "T", "C", "A"]),
            (["H", "T", "B", "A", "C"], ["H", "B", "T", "A", "C"]),
            (["H", "T", "A"], ["H", "T", "A"])
        ] {
            XCTAssertEqual(MenuBarAgentLayout.restoring("T", original: original, moved: moved, anchors: anchors), expected)
        }
    }

    func testDraftDoesNotPersistTemporaryWatchOrPopupPositions() {
        let draft = LayoutDiffPlanner.draftBaseline(
            live: [.shown: ["new", "popup", "watch", "private"], .hidden: ["left", "right"]],
            temporary: ["popup": .hidden, "watch": .hidden, "private": .alwaysHidden, "gone": .hidden],
            saved: ["hidden": ["left", "watch", "gone", "popup", "right"]])
        XCTAssertEqual(draft[.shown], ["new"])
        XCTAssertEqual(draft[.hidden], ["left", "watch", "popup", "right"])
        XCTAssertEqual(draft[.alwaysHidden], ["private"])
    }

    func testTooltipUsesLocalBarHeight() {
        let displays = [-980, 0, 980].map { CGRect(x: 0, y: $0, width: 1200, height: 980) }
        let tips = [-450, 1014, -946].map {
            StrayTooltipSweeper.TooltipWindow(windowNumber: 1, pid: 1, frame: CGRect(x: 25, y: $0, width: 50, height: 20))
        }
        let strays = StrayTooltipSweeper.strays(in: tips, statusItemOwners: [1], visibleItemFrames: [:],
                                               frontmostPID: nil, cursor: .zero, screens: displays)
        XCTAssertEqual(strays, Array(tips.dropFirst()))
    }

    func testIconWatchProbeWaitsForStartupSettleAndRequiresConfirmation() {
        let launched = Date(timeIntervalSince1970: 1_000)
        XCTAssertFalse(IconWatchProbePolicy.shouldEvaluate(launchedAt: launched, now: launched.addingTimeInterval(2)))
        XCTAssertTrue(IconWatchProbePolicy.shouldEvaluate(launchedAt: launched, now: launched.addingTimeInterval(8)))
        XCTAssertFalse(IconWatchProbePolicy.shouldRevealMismatch(previousMismatch: false, currentlyMatchesBaseline: false))
        XCTAssertTrue(IconWatchProbePolicy.shouldRevealMismatch(previousMismatch: true, currentlyMatchesBaseline: false))
        XCTAssertFalse(IconWatchProbePolicy.shouldRevealMismatch(previousMismatch: true, currentlyMatchesBaseline: true))
    }

    func testDockBadgeWatchSeparatesOwnersAndIgnoresMissingReads() {
        var watch = DockBadgeWatch()
        XCTAssertEqual(watch.matches(key: "a", label: ""), true)
        XCTAssertEqual(watch.matches(key: "b", label: "1"), true)
        XCTAssertEqual(watch.matches(key: "a", label: "1"), false)
        XCTAssertNil(watch.matches(key: "a", label: nil))
        XCTAssertEqual(watch.matches(key: "a", label: "1"), false)
        XCTAssertEqual(watch.matches(key: "b", label: "1"), true)
        XCTAssertEqual(watch.matches(key: "a", label: ""), true)
        watch.reset("a")
        XCTAssertEqual(watch.matches(key: "a", label: "3"), true)
    }

    func testOnlyManualBaselineRecordingCanProbeConcealedItems() {
        for section in MenuBarSection.allCases {
            for offscreen in [true, false] {
                XCTAssertFalse(IconWatchHiddenSamplePolicy.needsTemporaryReveal(isOffscreen: offscreen, section: section, hasLiveGlyph: false))
            }
        }
        XCTAssertTrue(IconWatchHiddenSamplePolicy.needsTemporaryReveal(isOffscreen: true, section: .hidden, hasLiveGlyph: false, manualBaseline: true))
        XCTAssertTrue(IconWatchHiddenSamplePolicy.needsTemporaryReveal(isOffscreen: false, section: .alwaysHidden, hasLiveGlyph: false, manualBaseline: true))
        XCTAssertFalse(IconWatchHiddenSamplePolicy.needsTemporaryReveal(isOffscreen: true, section: .hidden, hasLiveGlyph: true))
        XCTAssertFalse(IconWatchHiddenSamplePolicy.needsTemporaryReveal(isOffscreen: false, section: .shown, hasLiveGlyph: false))
    }

    func testOwnedBitmapCopyKeepsGlyphsComparableAndSelfOwned() throws {
        let glyph = try XCTUnwrap(solidImage(red: 24, green: 160, blue: 96))
        let copy = try XCTUnwrap(IconImageComparator.ownedBitmapCopy(glyph))
        XCTAssertEqual(copy.width, glyph.width)
        XCTAssertEqual(copy.height, glyph.height)
        XCTAssertEqual(copy.colorSpace?.model, .rgb)
        XCTAssertTrue(IconImageComparator.matches(glyph, copy), "A copy compares identical to its source")

        // A transparent menu-bar glyph must keep its alpha through the copy.
        var pixels = [UInt8](repeating: 0, count: 8 * 4 * 4)
        for row in 0..<4 {
            for column in 0..<8 {
                let offset = (row * 8 + column) * 4
                pixels[offset] = 200
                pixels[offset + 1] = 40
                pixels[offset + 2] = 60
                pixels[offset + 3] = UInt8(column < 3 ? 0 : 255)
            }
        }
        let glyphWithPadding = try XCTUnwrap(CGImage(
            width: 8, height: 4, bitsPerComponent: 8, bitsPerPixel: 32,
            bytesPerRow: 8 * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: CGDataProvider(data: Data(pixels) as CFData)!,
            decode: nil, shouldInterpolate: false, intent: .defaultIntent
        ))
        let paddedCopy = try XCTUnwrap(IconImageComparator.ownedBitmapCopy(glyphWithPadding))
        XCTAssertTrue(IconImageComparator.matches(glyphWithPadding, paddedCopy),
                      "Transparent padding survives the owned copy")
    }

    func testFoldedRuleUsesMisplacedKeyWhenIndexedKeyAlreadySatisfiesZone() {
        let anchors = MenuBarAgentLayout.ZoneAnchors(hiddenSpacerKey: "H", alwaysHiddenSpacerKey: "A")
        // Saved positions grow leftward: below H is shown, H...A is hidden, above A always hidden.
        let positions = ["T": 10, "H": 13, "A": 17, "stale": 12, "live": 20]
        // The indexed key already sits shown while its app's other key is trapped in the
        // always hidden zone — a stale key must not mask the folded item.
        XCTAssertEqual(MenuBarAgentLayout.agentKey(forRule: .shown, itemIndex: 0,
            keys: ["stale", "live"], positions: positions, anchors: anchors), "live")
        // Nothing contradicts the destination: the indexed key stands.
        XCTAssertEqual(MenuBarAgentLayout.agentKey(forRule: .shown, itemIndex: 0,
            keys: ["stale"], positions: positions, anchors: anchors), "stale")
        XCTAssertEqual(MenuBarAgentLayout.agentKey(forRule: .shown, itemIndex: 0,
            keys: ["live"], positions: positions, anchors: anchors), "live")
        // The indexed key itself is misplaced, so it stays chosen for the move.
        XCTAssertEqual(MenuBarAgentLayout.agentKey(forRule: .hidden, itemIndex: 1,
            keys: ["stale", "live"], positions: positions, anchors: anchors), "live")
        XCTAssertEqual(MenuBarAgentLayout.agentKey(forRule: nil, itemIndex: 1,
            keys: ["stale", "live"], positions: positions, anchors: anchors), "live")
        XCTAssertNil(MenuBarAgentLayout.agentKey(forRule: .shown, itemIndex: 2,
            keys: ["stale", "live"], positions: positions, anchors: anchors))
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
        XCTAssertFalse(IconCaptureEngine.hasVisiblePixels(rgbaImage(alphaAt: nil)))
        XCTAssertTrue(IconCaptureEngine.hasVisiblePixels(rgbaImage(alphaAt: 9)))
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

    func testUpToDateKeepsCurrentVersionWhenRemoteIsOlder() throws {
        // nslogname/BarTidy's latest published release can trail a local build (e.g. remote v0.2.6
        // while the app is 0.2.7). The result must stay "up to date" and keep the CURRENT version;
        // UI surfaces show the bundle version, never `latest`.
        let payload = """
        {
          "tag_name": "v0.2.6",
          "html_url": "https://github.com/nslogname/BarTidy/releases/tag/v0.2.6",
          "body": "",
          "assets": []
        }
        """.data(using: .utf8)!
        let release = try UpdateChecker.parseRelease(data: payload)
        XCTAssertEqual(
            UpdateChecker.evaluate(currentVersion: "0.2.7", release: release),
            .upToDate(current: SemVer("0.2.7")!, latest: SemVer("0.2.6")!)
        )
    }

    func testDisplayVersionCombinesBundleVersionAndBuild() {
        XCTAssertEqual(UpdateChecker.displayVersion(shortVersion: "0.2.7", buildNumber: "24"), "0.2.7 (24)")
        XCTAssertEqual(UpdateChecker.displayVersion(shortVersion: "0.2.7", buildNumber: ""), "0.2.7")
        XCTAssertEqual(UpdateChecker.displayVersion(shortVersion: "", buildNumber: "24"), "24")
        XCTAssertEqual(UpdateChecker.displayVersion(shortVersion: " 0.2.7 ", buildNumber: " 24 "), "0.2.7 (24)")
        XCTAssertEqual(UpdateChecker.displayVersion(shortVersion: "0.2.7 (24)", buildNumber: "24"), "0.2.7 (24)")
    }

    private func hostedEntry(_ bundleID: String, x: CGFloat, y: CGFloat) -> HostedMenuBarReader.Entry {
        HostedMenuBarReader.Entry(
            pid: pid_t(abs(bundleID.hashValue % 30000) + 100),
            bundleID: bundleID,
            ownerName: bundleID,
            identifier: "",
            accessibilityDescription: "",
            frame: CGRect(x: x, y: y, width: 30, height: 24)
        )
    }

    func testPreferredBarEntriesKeepsOwnersAnchoredToOtherDisplays() {
        // Three displays; every app reports the landscape bar except lunarbar, whose extras bar
        // momentarily points at the portrait bar. The scan must not silently lose lunarbar.
        let screens = [
            CGRect(x: 0, y: 0, width: 1512, height: 982),
            CGRect(x: -1920, y: -246, width: 1920, height: 1080),
            CGRect(x: -3360, y: -246, width: 1080, height: 1920)
        ]

        let landscape: [HostedMenuBarReader.Entry] = [
            hostedEntry("com.apple.MenuBarAgent", x: -60, y: -222),
            hostedEntry("net.domzilla.caffeine", x: -144, y: -222),
            hostedEntry("com.clipy-app.Clipy", x: -325, y: -222)
        ]
        let stray = hostedEntry("app.cyan.lunarbar", x: -2134, y: -222) // portrait bar
        let entries = landscape + [stray]

        let result = MenuBarScanner.preferredBarEntries(entries, screens: screens)
        let owners = result.map { $0.bundleID ?? $0.ownerName }
        XCTAssertEqual(Set(owners).count, result.count, "no owner may appear twice")
        XCTAssertTrue(owners.contains("app.cyan.lunarbar"), "an owner anchored to another display is kept, not dropped")
        XCTAssertEqual(result.count, landscape.count + 1)

        // Replicas on other displays stay deduplicated to the preferred bar's copies.
        let replica = hostedEntry("net.domzilla.caffeine", x: -2170, y: -222)
        let deduped = MenuBarScanner.preferredBarEntries(entries + [replica], screens: screens)
        XCTAssertEqual(deduped.filter { ($0.bundleID ?? $0.ownerName) == "net.domzilla.caffeine" }.count, 1)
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
        let id = HostedMenuBarReader.syntheticWindowID(pid: 4242, persistenceKey: "com.example.app#0")
        XCTAssertEqual(id, HostedMenuBarReader.syntheticWindowID(pid: 4242, persistenceKey: "com.example.app#0"))
        XCTAssertNotEqual(id, HostedMenuBarReader.syntheticWindowID(pid: 4243, persistenceKey: "com.example.app#0"))
        XCTAssertTrue(HostedMenuBarReader.isSynthetic(id))
        XCTAssertFalse(HostedMenuBarReader.isSynthetic(2002))
    }

    func testTahoeHostedWindowsMatchTheItemTheyDraw() {
        let items = [CGRect(x: 1000, y: 0, width: 24, height: 24), CGRect(x: 1024, y: 0, width: 30, height: 24), CGRect(x: -600, y: 0, width: 22, height: 24)]
        XCTAssertEqual(HostedMenuBarReader.indexOfItem(drawnBy: CGRect(x: 1023, y: 0, width: 32, height: 24), in: items), 1)
        XCTAssertEqual(HostedMenuBarReader.indexOfItem(drawnBy: CGRect(x: -600, y: 0, width: 22, height: 24), in: items), 2)
        XCTAssertNil(HostedMenuBarReader.indexOfItem(drawnBy: CGRect(x: 1200, y: 0, width: 22, height: 24), in: items))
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
        let named = [
            "status:orca-menu-bar::Item-0": 62,
            "status:Orca::Item-0": 501,
            "status:Google Chrome::Item-0": 176,
            "status:com.tencent.xinWeChat::Item-0": 247
        ]
        XCTAssertEqual(
            MenuBarAgentLayout.statusKeys(
                matching: MenuBarAgentLayout.identityAliases(bundleID: "com.stablyai.orca.menu-bar", ownerName: "Orca Menu Bar"),
                in: named
            ),
            ["status:orca-menu-bar::Item-0"]
        )
        XCTAssertEqual(
            MenuBarAgentLayout.statusKeys(
                matching: MenuBarAgentLayout.identityAliases(bundleID: "com.stablyai.orca", ownerName: "Orca"),
                in: named
            ),
            ["status:Orca::Item-0"]
        )
        XCTAssertEqual(
            MenuBarAgentLayout.statusKeys(
                matching: MenuBarAgentLayout.identityAliases(bundleID: "com.google.Chrome", ownerName: "Google Chrome"),
                in: named
            ),
            ["status:Google Chrome::Item-0"]
        )
        XCTAssertEqual(
            MenuBarAgentLayout.statusKeys(forBundleID: "com.tencent.xinWeChat", in: named),
            ["status:com.tencent.xinWeChat::Item-0"]
        )
    }

    func testMenuBarAgentOrdersFollowZonesAndDrafts() {
        let anchors = MenuBarAgentLayout.ZoneAnchors(hiddenSpacerKey: "HS", alwaysHiddenSpacerKey: "AHS")
        XCTAssertEqual(
            MenuBarAgentLayout.order(moving: ["a": .hidden, "x": .shown, "y": .alwaysHidden], in: ["clock", "a", "HS", "x", "AHS", "y", "z"], anchors: anchors),
            ["clock", "x", "HS", "a", "AHS", "y", "z"]
        )
        XCTAssertEqual(
            MenuBarAgentLayout.order(
                moving: ["wechat": .hidden],
                in: ["toggle", "HS", "status:com.bartidy.app::BarTidy.HiddenFill.narrow", "status:com.bartidy.app::BarTidy.HiddenFill.1920", "wechat", "AHS"],
                anchors: anchors
            ),
            ["toggle", "HS", "status:com.bartidy.app::BarTidy.HiddenFill.narrow", "status:com.bartidy.app::BarTidy.HiddenFill.1920", "wechat", "AHS"]
        )
        XCTAssertEqual(MenuBarAgentLayout.order(
            draft: [.shown: ["p", "q"], .hidden: ["h1", "h2"], .alwaysHidden: ["z"]],
            agentKeys: ["p": "P", "q": "Q", "h1": "H1", "h2": "H2", "z": "Z"],
            anchors: anchors, toggleKey: "T", positions: ["Q": 10, "T": 20, "P": 30]
        ), ["Q", "T", "P", "HS", "H2", "H1", "AHS", "Z"])
        XCTAssertEqual(
            MenuBarAgentLayout.missingAnchorPositions(
                anchors: anchors,
                toggleKey: "T",
                positions: ["T": 561, "AHS": 597, "WeChat": 247]
            ),
            ["HS": 581]
        )
        XCTAssertTrue(
            MenuBarAgentLayout.missingAnchorPositions(
                anchors: anchors,
                toggleKey: "T",
                positions: ["T": 561, "HS": 579, "AHS": 597]
            ).isEmpty
        )
        XCTAssertEqual(
            MenuBarAgentLayout.section(ofPosition: 660, positions: ["HS": 644, "WeChat": 660], anchors: anchors),
            .hidden
        )
        XCTAssertEqual(
            MenuBarAgentLayout.section(ofPosition: 660, positions: ["HS": 668, "WeChat": 660], anchors: anchors),
            .shown
        )
    }

    func testIconWatchDurationClampsToTensOfSecondsThroughTensOfMinutes() {
        XCTAssertEqual(IconWatchDuration.clamp(1), 10)
        XCTAssertEqual(IconWatchDuration.clamp(30), 30)
        XCTAssertEqual(IconWatchDuration.clamp(600), 600)
        XCTAssertEqual(IconWatchDuration.clamp(10_000), 3_600)
        XCTAssertEqual(IconWatchDuration.minimumSeconds, 10)
        XCTAssertEqual(IconWatchDuration.maximumSeconds, 3_600)
    }

    func testIconWatchPreferencesDecodeDefaultsAndClampDuration() throws {
        let decoded = try JSONDecoder().decode(BarTidyPreferences.self, from: Data("{}".utf8))
        XCTAssertEqual(decoded.watchedItemKeys, [])
        XCTAssertEqual(decoded.iconWatchShowMode, .timed)
        XCTAssertEqual(decoded.iconWatchDurationSeconds, IconWatchDuration.defaultSeconds)

        let stored = try JSONDecoder().decode(
            BarTidyPreferences.self,
            from: Data(#"{"watchedItemKeys":["com.tencent.xinWeChat#0"],"iconWatchShowMode":"always","iconWatchDurationSeconds":4}"#.utf8)
        )
        XCTAssertEqual(stored.watchedItemKeys, ["com.tencent.xinWeChat#0"])
        XCTAssertEqual(stored.iconWatchShowMode, .always)
        XCTAssertEqual(stored.iconWatchDurationSeconds, 10)
    }

    func testIconImageComparatorDetectsChangedGlyphs() throws {
        let baseline = try XCTUnwrap(solidImage(red: 20, green: 20, blue: 20))
        let same = try XCTUnwrap(solidImage(red: 20, green: 20, blue: 20))
        let changed = try XCTUnwrap(solidImage(red: 220, green: 40, blue: 40))
        XCTAssertTrue(IconImageComparator.matches(baseline, same))
        XCTAssertFalse(IconImageComparator.matches(baseline, changed))
        XCTAssertGreaterThan(IconImageComparator.difference(baseline, changed), IconImageComparator.defaultThreshold)
    }

    func testIconWatchRevealSessionEndsOnTimerMatchOrAlwaysMatch() {
        let started = Date(timeIntervalSince1970: 1_700_000_000)
        let timed = IconWatchRevealSession(
            itemKey: "com.tencent.xinWeChat#0",
            previousSection: .hidden,
            previousRule: .hidden,
            startedAt: started,
            expiresAt: started.addingTimeInterval(30)
        )
        XCTAssertFalse(timed.shouldEnd(now: started.addingTimeInterval(10), currentlyMatchesBaseline: false, mode: .timed))
        XCTAssertTrue(timed.shouldEnd(now: started.addingTimeInterval(10), currentlyMatchesBaseline: true, mode: .timed))
        XCTAssertTrue(timed.shouldEnd(now: started.addingTimeInterval(30), currentlyMatchesBaseline: false, mode: .timed))

        XCTAssertTrue(timed.shouldEnd(now: started.addingTimeInterval(31), currentlyMatchesBaseline: nil, mode: .timed))
        let always = IconWatchRevealSession(
            itemKey: "com.tencent.xinWeChat#0",
            previousSection: .hidden,
            previousRule: .hidden,
            startedAt: started,
            expiresAt: nil
        )
        XCTAssertFalse(always.shouldEnd(now: started.addingTimeInterval(3_600), currentlyMatchesBaseline: false, mode: .always))
        XCTAssertTrue(always.shouldEnd(now: started.addingTimeInterval(3_600), currentlyMatchesBaseline: true, mode: .always))
        XCTAssertTrue(always.shouldRestorePreviousZone(currentRule: .hidden))
        XCTAssertFalse(always.shouldRestorePreviousZone(currentRule: .shown))
    }

    func testHostedInstancesRetainKeysAcrossSwapsAndUseLocalSlots() {
        func raw(_ pid: pid_t, _ x: CGFloat, _ title: String = "") -> MenuBarScanner.RawItem {
            .init(windowID: nil, pid: pid, bundleID: "org.example.fixture", ownerName: "Fixture",
                  title: title, accessibilityDescription: nil, frame: CGRect(x: x, y: 0, width: 30, height: 24),
                  isOffscreen: false, isSystemImmovable: false, isControlCenter: false)
        }
        let first = MenuBarScanner.buildSnapshots(from: [raw(101, 500), raw(102, 450)], language: .system) { _ in .hidden }
        let swapped = MenuBarScanner.buildSnapshots(from: [raw(102, 500), raw(101, 450)], known: first,
                                                   language: .system) { _ in .hidden }
        let single = MenuBarScanner.buildSnapshots(from: [raw(102, 500)], known: first, language: .system) { _ in .hidden }
        XCTAssertEqual(single.first?.id, first.first { $0.pid == 102 }?.id)
        let cold = MenuBarScanner.buildSnapshots(from: [raw(102, 500), raw(203, 450)], language: .system) { _ in .hidden }
        XCTAssertEqual(single.first?.id, cold.first { $0.pid == 102 }?.id)
        XCTAssertFalse(first.contains { $0.id == cold.first { $0.pid == 203 }?.id })
        let titled = MenuBarScanner.buildSnapshots(from: [raw(102, 500, "Status")], language: .system) { _ in .hidden }
        let joined = MenuBarScanner.buildSnapshots(from: [raw(102, 500, "Status"), raw(101, 450, "Status")],
                                                  known: titled, language: .system) { _ in .hidden }
        XCTAssertEqual(joined.first { $0.pid == 102 }?.id, "org.example.fixture#Status")
        XCTAssertTrue(joined.first { $0.pid == 101 }?.identity.isProcessScoped == true)
        let labels = MenuBarItemSnapshot.distinguishingOwners(first.reversed())
        XCTAssertEqual(Set(labels.map(\.displayName)), ["Fixture #1", "Fixture #2"])
        XCTAssertEqual(labels.map(\.id), first.reversed().map(\.id))
        let slots = swapped.map { HostedMenuBarReader.HostedSlot(pid: $0.pid, frame: $0.frame,
            barFrame: screenBounds, identifier: "", role: "AXButton", title: String($0.pid)) }
        for item in swapped {
            XCTAssertEqual(item.id, first.first { $0.pid == item.pid }?.id)
            XCTAssertEqual(HostedMenuBarReader.frames(forPID: item.pid, itemIndex: item.processItemIndex, slots: slots).first?.frame, item.frame)
            XCTAssertEqual(HostedMenuBarReader.signal(forPID: item.pid, itemIndex: item.processItemIndex, slots: slots), String(item.pid))
        }
    }

    func testHostedWatchSlotsMatchByPIDRatherThanLookalikeIcons() {
        let wechat = HostedMenuBarReader.HostedSlot(
            pid: 3301,
            frame: CGRect(x: -1609, y: 0, width: 54, height: 30),
            barFrame: CGRect(x: -1920, y: 0, width: 1920, height: 30),
            identifier: "",
            role: "AXButton",
            title: " 10"
        )
        let wechat2 = HostedMenuBarReader.HostedSlot(
            pid: 3302,
            frame: CGRect(x: -158, y: 0, width: 52, height: 30),
            barFrame: CGRect(x: -1920, y: 0, width: 1920, height: 30),
            identifier: "",
            role: "AXButton",
            title: " 1"
        )
        let otherDisplay = HostedMenuBarReader.HostedSlot(
            pid: 3301,
            frame: CGRect(x: 854, y: 0, width: 54, height: 33),
            barFrame: CGRect(x: 0, y: 0, width: 1512, height: 33),
            identifier: "",
            role: "AXApplication",
            title: "微信"
        )
        let slots = [wechat, wechat2, otherDisplay]
        let watched = HostedMenuBarReader.frames(forPID: 3301, itemIndex: 0, slots: slots)
        XCTAssertEqual(watched.count, 2)
        XCTAssertTrue(watched.contains { $0.frame == wechat.frame && $0.barFrame == wechat.barFrame })
        XCTAssertTrue(watched.contains { $0.frame == otherDisplay.frame && $0.barFrame == otherDisplay.barFrame })
        XCTAssertFalse(watched.contains { $0.frame == wechat2.frame })
        let sibling = HostedMenuBarReader.frames(forPID: 3302, itemIndex: 0, slots: slots)
        XCTAssertEqual(sibling.map(\.frame), [wechat2.frame])
        XCTAssertEqual(HostedMenuBarReader.signal(forPID: 3301, itemIndex: 0, slots: slots), "10")
        XCTAssertEqual(HostedMenuBarReader.signal(forPID: 3302, itemIndex: 0, slots: slots), "1")
        XCTAssertNil(HostedMenuBarReader.signal(forPID: 3301, itemIndex: 0, slots: [otherDisplay]))
    }

    func testIconWatchObservationFallsBackToPIDTitleWhenCropIsMissing() throws {
        let baseline = try XCTUnwrap(solidImage(red: 20, green: 20, blue: 20))
        let changed = try XCTUnwrap(solidImage(red: 220, green: 40, blue: 40))
        XCTAssertEqual(
            IconWatchObservation.matchesBaseline(
                liveImage: changed,
                baselineImage: baseline,
                liveSignal: "10",
                baselineSignal: "3"
            ),
            false
        )
        XCTAssertEqual(
            IconWatchObservation.matchesBaseline(
                liveImage: baseline,
                baselineImage: baseline,
                liveSignal: "10",
                baselineSignal: "3"
            ),
            false
        )
        XCTAssertEqual(
            IconWatchObservation.matchesBaseline(
                liveImage: nil,
                baselineImage: baseline,
                liveSignal: "10",
                baselineSignal: "3"
            ),
            false
        )
        XCTAssertEqual(
            IconWatchObservation.matchesBaseline(
                liveImage: nil,
                baselineImage: baseline,
                liveSignal: "3",
                baselineSignal: "3"
            ),
            true
        )
        XCTAssertNil(
            IconWatchObservation.matchesBaseline(
                liveImage: nil,
                baselineImage: baseline,
                liveSignal: "10",
                baselineSignal: nil
            )
        )
    }

    func testUsableMenuBarGlyphRejectsNeighborSlivers() {
        func glyph(width: Int, opaque: Range<Int>) -> CGImage {
            var pixels = [UInt8](repeating: 0, count: width * 16 * 4)
            for x in opaque {
                for y in 4..<12 {
                    let offset = (y * width + x) * 4
                    pixels[offset] = 255
                    pixels[offset + 1] = 255
                    pixels[offset + 2] = 255
                    pixels[offset + 3] = 255
                }
            }
            let context = CGContext(
                data: &pixels,
                width: width,
                height: 16,
                bitsPerComponent: 8,
                bytesPerRow: width * 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )!
            return context.makeImage()!
        }
        XCTAssertFalse(IconCaptureEngine.isUsableMenuBarGlyph(glyph(width: 40, opaque: 36..<40)))
        XCTAssertTrue(IconCaptureEngine.isUsableMenuBarGlyph(glyph(width: 40, opaque: 8..<32)))
    }

    func testTimedWatchDoesNotImmediatelyRevealTheSameMismatchAgain() {
        XCTAssertTrue(IconWatchRevealGate.shouldStartReveal(
            currentlyMatchesBaseline: false,
            suppressedUntilMatch: false,
            mode: .timed
        ))
        XCTAssertFalse(IconWatchRevealGate.shouldStartReveal(
            currentlyMatchesBaseline: false,
            suppressedUntilMatch: true,
            mode: .timed
        ))
        XCTAssertTrue(IconWatchRevealGate.shouldStartReveal(
            currentlyMatchesBaseline: false,
            suppressedUntilMatch: true,
            mode: .always
        ))
        XCTAssertFalse(IconWatchRevealGate.shouldStartReveal(
            currentlyMatchesBaseline: true,
            suppressedUntilMatch: false,
            mode: .timed
        ))
        XCTAssertTrue(IconWatchRevealGate.shouldSuppressUntilMatch(mode: .timed, currentlyMatchesBaseline: false))
        XCTAssertFalse(IconWatchRevealGate.shouldSuppressUntilMatch(mode: .timed, currentlyMatchesBaseline: true))
        XCTAssertFalse(IconWatchRevealGate.shouldSuppressUntilMatch(mode: .always, currentlyMatchesBaseline: false))
    }

    func testCollapsedSpacerFitsTheNarrowestDisplay() {
        let padding: CGFloat = 32
        let length = HostedMenuBarMetrics.collapsedSpacerLength(
            screenWidths: [1512, 1920, 1080],
            padding: padding
        )
        XCTAssertEqual(length, (1080 / 2) - HostedMenuBarMetrics.hostedHalfWidthClearance - padding)
        XCTAssertLessThanOrEqual(length + padding, (1080 / 2) - HostedMenuBarMetrics.hostedHalfWidthClearance)
        XCTAssertLessThan(length, 1080 / 2)
        XCTAssertLessThan(
            HostedMenuBarMetrics.collapsedSpacerLength(screenWidths: [1920], padding: padding),
            1920 / 2
        )
        XCTAssertTrue(HostedMenuBarMetrics.isToggleReplicaWidth(22))
        XCTAssertTrue(HostedMenuBarMetrics.isToggleReplicaWidth(54))
        XCTAssertFalse(HostedMenuBarMetrics.isToggleReplicaWidth(6))
        XCTAssertFalse(HostedMenuBarMetrics.isToggleReplicaWidth(12))
        XCTAssertFalse(HostedMenuBarMetrics.isToggleReplicaWidth(500))
        XCTAssertEqual(
            HostedMenuBarMetrics.overflowFillLengths(screenWidths: [1512, 1920, 1080], padding: padding),
            [
                (1512 / 2) - HostedMenuBarMetrics.hostedHalfWidthClearance - padding,
                (1920 / 2) - HostedMenuBarMetrics.hostedHalfWidthClearance - padding
            ]
        )
        XCTAssertTrue(HostedMenuBarMetrics.overflowFillLengths(screenWidths: [1512], padding: padding).isEmpty)
        let narrowFill = HostedMenuBarMetrics.narrowOverflowFillLength(screenWidths: [1512, 1920, 1080], padding: padding)
        XCTAssertNotNil(narrowFill)
        XCTAssertLessThanOrEqual((narrowFill ?? 0) + padding, (1080 / 2) - HostedMenuBarMetrics.hostedHalfWidthClearance)
        XCTAssertGreaterThan(narrowFill ?? 0, 80)
        XCTAssertGreaterThan(
            HostedMenuBarMetrics.overflowFillLengths(screenWidths: [1512, 1920, 1080], padding: padding).last ?? 0,
            1080 / 2
        )
        XCTAssertLessThan(
            HostedMenuBarMetrics.overflowFillLengths(screenWidths: [1512, 1920, 1080], padding: padding).last ?? 0,
            1920 / 2
        )
    }

    func testSecondaryDisplayClickAndMenuBarBandStayOnTheTriggerScreen() {
        let main = CGRect(x: 0, y: 0, width: 1512, height: 982)
        let landscape = CGRect(x: -1920, y: 0, width: 1920, height: 1080)
        let vertical = CGRect(x: -3000, y: 0, width: 1080, height: 1920)
        let leftItem = CGRect(x: -158, y: 0, width: 24, height: 24)
        let rightItem = CGRect(x: 2000, y: 0, width: 24, height: 24)
        let stacked = CGRect(x: 100, y: -982, width: 24, height: 24)
        let stackedBar = CGRect(x: 0, y: -982, width: 1512, height: 33)

        XCTAssertTrue(SectionClassifier.isOffscreen(frame: leftItem, screenBounds: main))
        XCTAssertFalse(SectionClassifier.isOffscreen(frame: leftItem, onScreen: landscape))
        XCTAssertTrue(SectionClassifier.isOffscreen(frame: rightItem, screenBounds: main))
        XCTAssertFalse(DisplayGeometry.isOffscreenOnAllScreens(leftItem, screens: [main, landscape, vertical]))

        XCTAssertFalse(HostedMenuBarReader.isVisibleInMenuBar(CGRect(x: 40, y: 13, width: 24, height: 24), barFrame: CGRect(x: 0, y: 0, width: 1512, height: 33)))
        XCTAssertTrue(HostedMenuBarReader.isVisibleInMenuBar(CGRect(x: 40, y: 0, width: 24, height: 24), barFrame: CGRect(x: 0, y: 0, width: 1512, height: 33)))
        XCTAssertTrue(HostedMenuBarReader.isVisibleInMenuBar(stacked, barFrame: stackedBar))
        XCTAssertFalse(HostedMenuBarReader.isVisibleInMenuBar(stacked, barFrame: CGRect(x: 0, y: 0, width: 1512, height: 33)))
        XCTAssertTrue(DisplayGeometry.barsMatch(stackedBar, CGRect(x: 0, y: -982, width: 1512, height: 33)))
        XCTAssertFalse(DisplayGeometry.barsMatch(stackedBar, CGRect(x: 0, y: 0, width: 1512, height: 33)))
        XCTAssertTrue(DisplayGeometry.itemBelongs(to: landscape, item: leftItem))
        XCTAssertFalse(DisplayGeometry.itemBelongs(to: main, item: leftItem))

        let fillUpdates = MenuBarAgentLayout.overflowFillAnchorPositions(
            fillKeys: ["status:com.bartidy.app::BarTidy.HiddenFill.1512", "status:com.bartidy.app::BarTidy.HiddenFill.1920"],
            hiddenSpacerPosition: 581,
            alwaysHiddenSpacerPosition: 597,
            existing: [
                "status:com.bartidy.app::BarTidy.HiddenFill.1512": 587,
                "status:com.bartidy.app::BarTidy.HiddenFill.1920": 589
            ]
        )
        XCTAssertEqual(fillUpdates["status:com.bartidy.app::BarTidy.HiddenFill.1512"], 582)
        XCTAssertEqual(fillUpdates["status:com.bartidy.app::BarTidy.HiddenFill.1920"], 583)

        let pinned = MenuBarAgentLayout.positionsPinningHiddenFillers(
            fillKeys: [
                "status:com.bartidy.app::BarTidy.HiddenFill.narrow",
                "status:com.bartidy.app::BarTidy.HiddenFill.1512",
                "status:com.bartidy.app::BarTidy.HiddenFill.1920"
            ],
            anchors: MenuBarAgentLayout.ZoneAnchors(
                hiddenSpacerKey: "status:com.bartidy.app::BarTidy.HiddenSpacer",
                alwaysHiddenSpacerKey: "status:com.bartidy.app::BarTidy.AlwaysHiddenSpacer"
            ),
            positions: [
                "status:com.bartidy.app::BarTidy.HiddenSpacer": 581,
                "status:com.tencent.xinWeChat2::Item-0": 582,
                "status:com.bartidy.app::BarTidy.HiddenFill.narrow": 584,
                "status:com.bartidy.app::BarTidy.HiddenFill.1512": 585,
                "status:com.bartidy.app::BarTidy.HiddenFill.1920": 587,
                "status:com.bartidy.app::BarTidy.AlwaysHiddenSpacer": 597
            ]
        )
        XCTAssertEqual(pinned["status:com.bartidy.app::BarTidy.HiddenFill.narrow"], 582)
        XCTAssertEqual(pinned["status:com.bartidy.app::BarTidy.HiddenFill.1512"], 583)
        XCTAssertEqual(pinned["status:com.bartidy.app::BarTidy.HiddenFill.1920"], 584)
        XCTAssertEqual(pinned["status:com.tencent.xinWeChat2::Item-0"], 585)
    }

    func testInsetBadgeAndTheme() throws {
        func glyph(_ gray: CGFloat, _ background: CGFloat, badge: Int = 0, hole: Bool = false) throws -> CGImage {
            let c = try XCTUnwrap(CGContext(data: nil, width: 40, height: 40, bitsPerComponent: 8, bytesPerRow: 160,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            c.setFillColor(gray: background, alpha: 1)
            c.fill(CGRect(x: 0, y: 0, width: 40, height: 40))
            c.setFillColor(gray: gray, alpha: 1)
            c.fill(CGRect(x: 8, y: 8, width: 24, height: 24))
            if badge > 0 {
                c.setFillColor(red: 1, green: 0, blue: 0, alpha: 1)
                c.fillEllipse(in: CGRect(x: 31 - badge, y: 31 - badge, width: badge, height: badge))
            }
            if hole {
                c.setFillColor(gray: background, alpha: 1)
                c.fill(CGRect(x: 16, y: 16, width: 8, height: 8))
            }
            return try XCTUnwrap(c.makeImage())
        }
        let normal = try glyph(0.1, 0.7)
        XCTAssertTrue(try IconImageComparator.matches(normal, glyph(0.1, 0.9)))
        XCTAssertTrue(try IconImageComparator.matches(normal, glyph(0.9, 0.1)))
        for size in [2, 4, 6, 8] {
            XCTAssertFalse(try IconImageComparator.matches(normal, glyph(0.1, 0.7, badge: size)))
        }
        XCTAssertFalse(try IconImageComparator.matches(normal, glyph(0.1, 0.7, hole: true)))
    }

    func testIconWatchDetectsBadgeColorShapeAndStateChanges() throws {
        let baseline = try XCTUnwrap(watchGlyph(fill: (40, 40, 40), shape: .circle, badge: false))
        let same = try XCTUnwrap(watchGlyph(fill: (40, 40, 40), shape: .circle, badge: false))
        let redDot = try XCTUnwrap(watchGlyph(fill: (40, 40, 40), shape: .circle, badge: true))
        let recolored = try XCTUnwrap(watchGlyph(fill: (220, 40, 40), shape: .circle, badge: false))
        let reshaped = try XCTUnwrap(watchGlyph(fill: (40, 40, 40), shape: .square, badge: false))
        let nearSame = try XCTUnwrap(watchGlyph(fill: (42, 41, 40), shape: .circle, badge: false))

        XCTAssertTrue(IconImageComparator.matches(baseline, same))
        XCTAssertFalse(IconImageComparator.matches(baseline, redDot), "A red-dot badge must count as a change")
        XCTAssertFalse(IconImageComparator.matches(baseline, recolored), "A color change must count as a change")
        XCTAssertFalse(IconImageComparator.matches(baseline, reshaped), "A shape change must count as a change")
        XCTAssertTrue(IconImageComparator.matches(baseline, nearSame), "A tiny fill drift must not count as a theme-like false trigger")

        let shortBar = try XCTUnwrap(paddedWatchGlyph(fill: (40, 40, 40), shape: .circle, badge: false, canvasHeight: 30, glyphTop: 7))
        let tallBar = try XCTUnwrap(paddedWatchGlyph(fill: (40, 40, 40), shape: .circle, badge: false, canvasHeight: 33, glyphTop: 10))
        let tallBarBadge = try XCTUnwrap(paddedWatchGlyph(fill: (40, 40, 40), shape: .circle, badge: true, canvasHeight: 33, glyphTop: 10))
        XCTAssertTrue(
            IconImageComparator.matches(shortBar, tallBar),
            "The same glyph captured from a 30pt bar and a 33pt bar must still match"
        )
        XCTAssertFalse(
            IconImageComparator.matches(shortBar, tallBarBadge),
            "A badge on a taller menu-bar crop must still count as a change"
        )

        XCTAssertEqual(
            IconWatchObservation.matchesBaseline(
                liveImage: redDot,
                baselineImage: baseline,
                liveSignal: nil,
                baselineSignal: nil
            ),
            false
        )
        XCTAssertEqual(
            IconWatchObservation.matchesBaseline(
                liveImage: same,
                baselineImage: baseline,
                liveSignal: "idle",
                baselineSignal: "idle"
            ),
            true
        )
        XCTAssertEqual(
            IconWatchObservation.matchesBaseline(
                liveImage: same,
                baselineImage: baseline,
                liveSignal: "busy",
                baselineSignal: "idle"
            ),
            false,
            "A state title change must count even when the crop still looks the same"
        )
    }

    func testIconWatchBaselineStoreRoundTrip() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("BarTidyIconWatchTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = IconWatchBaselineStore(directory: directory)
        let image = try XCTUnwrap(solidImage(red: 12, green: 80, blue: 160))
        XCTAssertTrue(store.saveImage(image, for: "com.tencent.xinWeChat#0"))
        let loaded = try XCTUnwrap(store.loadImage(for: "com.tencent.xinWeChat#0"))
        XCTAssertTrue(IconImageComparator.matches(image, loaded))
        XCTAssertTrue(store.saveSignal(" 3 ", for: "com.tencent.xinWeChat#0"))
        XCTAssertEqual(store.loadSignal(for: "com.tencent.xinWeChat#0"), "3")
        XCTAssertTrue(store.saveSignal("1", for: "com.tencent.xinWeChat2#0"))
        XCTAssertEqual(store.loadSignal(for: "com.tencent.xinWeChat2#0"), "1")
        XCTAssertEqual(store.loadSignal(for: "com.tencent.xinWeChat#0"), "3")
    }

    func testReconcilerTreatsRevealedWatchItemsAsShown() {
        let engine = ReconcilerEngine()
        var prefs = BarTidyPreferences()
        prefs.itemRules["com.tencent.xinWeChat#0"] = .hidden
        let wechat = MenuBarItemSnapshot(
            windowID: 8801, pid: 3301, bundleIdentifier: "com.tencent.xinWeChat", ownerName: "WeChat", windowTitle: "",
            identity: MenuBarItemIdentity(ownerKey: "com.tencent.xinWeChat"),
            frame: CGRect(x: -4100, y: 0, width: 22, height: 24),
            isOffscreen: true, isSystemImmovable: false, currentSection: .hidden
        )
        _ = engine.planActions(items: [wechat], preferences: prefs, geometry: makeCollapsedGeometry(), rescueOnly: true)
        let plan = engine.planActions(
            items: [wechat],
            preferences: prefs,
            geometry: makeCollapsedGeometry(),
            rescueOnly: true,
            revealedItemKeys: ["com.tencent.xinWeChat#0"]
        )
        XCTAssertEqual(plan.actions.count, 1)
        XCTAssertEqual(plan.actions.first?.destination, .shown)
    }

    private enum WatchGlyphShape {
        case circle
        case square
    }

    private func watchGlyph(fill: (UInt8, UInt8, UInt8), shape: WatchGlyphShape, badge: Bool) -> CGImage? {
        paddedWatchGlyph(fill: fill, shape: shape, badge: badge, canvasHeight: 32, glyphTop: 8)
    }

    private func paddedWatchGlyph(
        fill: (UInt8, UInt8, UInt8),
        shape: WatchGlyphShape,
        badge: Bool,
        canvasHeight: Int,
        glyphTop: Int
    ) -> CGImage? {
        let width = 32
        let height = canvasHeight
        let count = width * height * 4
        let pixels = UnsafeMutablePointer<UInt8>.allocate(capacity: count)
        pixels.initialize(repeating: 0, count: count)
        defer { pixels.deallocate() }
        for y in 0..<height {
            for x in 0..<width {
                let dx = x - 14
                let dy = y - (glyphTop + 8)
                let inside: Bool
                switch shape {
                case .circle:
                    inside = dx * dx + dy * dy <= 64
                case .square:
                    inside = abs(dx) <= 8 && abs(dy) <= 8
                }
                let offset = (y * width + x) * 4
                if inside {
                    pixels[offset] = fill.0
                    pixels[offset + 1] = fill.1
                    pixels[offset + 2] = fill.2
                    pixels[offset + 3] = 255
                }
                if badge {
                    let bx = x - 24
                    let by = y - glyphTop
                    if bx * bx + by * by <= 16 {
                        pixels[offset] = 220
                        pixels[offset + 1] = 32
                        pixels[offset + 2] = 32
                        pixels[offset + 3] = 255
                    }
                }
            }
        }
        guard let context = CGContext(
            data: pixels,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }
        return context.makeImage()
    }

    private func solidImage(red: UInt8, green: UInt8, blue: UInt8) -> CGImage? {
        var pixel: [UInt8] = [red, green, blue, 255]
        guard let context = CGContext(
            data: &pixel,
            width: 1,
            height: 1,
            bitsPerComponent: 8,
            bytesPerRow: 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }
        return context.makeImage()
    }
}
