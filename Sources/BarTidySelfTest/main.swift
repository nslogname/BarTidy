import Foundation
import AppKit
import CoreGraphics
import BarTidyCore

private var passed = 0
private var failed = 0

private func check(_ condition: @autoclosure () -> Bool, _ message: String) {
    if condition() {
        passed += 1
        print("  [PASS] \(message)")
    } else {
        failed += 1
        fputs("  [FAIL] \(message)\n", stderr)
    }
}

let screenBounds = CGRect(x: 0, y: 0, width: 1512, height: 982)

let expandedGeo = SpacerGeometry(
    screenBounds: screenBounds,
    toggleFrame: CGRect(x: 1320, y: 0, width: 24, height: 24),
    hiddenSpacerFrame: CGRect(x: 1180, y: 0, width: 14, height: 24),
    alwaysHiddenSpacerFrame: CGRect(x: 1020, y: 0, width: 14, height: 24),
    isHiddenExpanded: true,
    isAlwaysHiddenExpanded: true
)

let collapsedGeo = SpacerGeometry(
    screenBounds: screenBounds,
    toggleFrame: CGRect(x: 1320, y: 0, width: 24, height: 24),
    hiddenSpacerFrame: CGRect(x: -8800, y: 0, width: 10_000, height: 24),
    alwaysHiddenSpacerFrame: CGRect(x: -18_820, y: 0, width: 10_000, height: 24),
    isHiddenExpanded: false,
    isAlwaysHiddenExpanded: false
)

print("Running BarTidyCore self-tests...")

// 1. Three-zone classification
check(
    SectionClassifier.classify(itemFrame: CGRect(x: 1240, y: 0, width: 24, height: 24), geometry: expandedGeo) == .shown,
    "Shown item classified right of hiddenSpacer"
)
check(
    SectionClassifier.classify(itemFrame: CGRect(x: 1100, y: 0, width: 24, height: 24), geometry: expandedGeo) == .hidden,
    "Hidden item classified between hiddenSpacer and alwaysHiddenSpacer"
)
check(
    SectionClassifier.classify(itemFrame: CGRect(x: 940, y: 0, width: 24, height: 24), geometry: expandedGeo) == .alwaysHidden,
    "AlwaysHidden item classified left of alwaysHiddenSpacer"
)

// 2. Drop points
if let shownDrop = SectionClassifier.dropPoint(for: .shown, geometry: expandedGeo),
   let hiddenDrop = SectionClassifier.dropPoint(for: .hidden, geometry: expandedGeo),
   let alwaysDrop = SectionClassifier.dropPoint(for: .alwaysHidden, geometry: expandedGeo) {
    check(shownDrop.x > expandedGeo.hiddenSpacerFrame!.maxX, "Shown drop point is right of hiddenSpacer")
    check(hiddenDrop.x < expandedGeo.hiddenSpacerFrame!.minX && hiddenDrop.x > expandedGeo.alwaysHiddenSpacerFrame!.maxX, "Hidden drop point lies inside Hidden zone")
    check(alwaysDrop.x < expandedGeo.alwaysHiddenSpacerFrame!.minX, "AlwaysHidden drop point is left of alwaysHiddenSpacer")
} else {
    check(false, "Drop points computed")
}

// 3. Core pain point: App quits & relaunches with new WindowID trapped offscreen -> auto-rescued
do {
    let engine = ReconcilerEngine()
    var prefs = BarTidyPreferences()
    prefs.autoHealOnAppLaunch = true
    prefs.defaultSectionForNewItems = .shown

    let id = MenuBarItemIdentity(ownerKey: "com.example.chat", itemIndex: 0)
    let t0 = Date(timeIntervalSince1970: 1_700_000_000)

    engine.recordMoveOutcome(
        for: id,
        outcome: .failedDidNotMove(before: CGRect(x: 1100, y: 0, width: 24, height: 24), after: CGRect(x: 1100, y: 0, width: 24, height: 24)),
        at: t0
    )
    check(engine.currentRetryRecord(for: id) != nil, "Backoff recorded on failed move")

    engine.handleAppTerminated(ownerKey: "com.example.chat")
    check(engine.currentRetryRecord(for: id) == nil, "App termination clears stale backoff immediately")

    let t1 = t0.addingTimeInterval(2.0)
    engine.handleAppLaunched(ownerKey: "com.example.chat", at: t1)

    let trapped = MenuBarItemSnapshot(
        windowID: 2002,
        pid: 9999,
        bundleIdentifier: "com.example.chat",
        ownerName: "ChatApp",
        windowTitle: "Item-0",
        identity: id,
        frame: CGRect(x: -9100, y: 0, width: 24, height: 24),
        isOffscreen: true,
        isSystemImmovable: false,
        currentSection: .hidden
    )

    let plan = engine.planActions(items: [trapped], preferences: prefs, geometry: collapsedGeo, now: t1.addingTimeInterval(0.5))
    check(plan.needsTemporaryExpand, "Rescue plan requests temporary spacer expand")
    check(plan.actions.count == 1 && plan.actions[0].destination == .shown && plan.actions[0].reason == .rescuedRelaunchedApp, "Trapped relaunched app scheduled for automatic rescue to Shown")
}

// 4. Bounded backoff (never permanently blacklists)
do {
    let engine = ReconcilerEngine(maxFastAttempts: 2)
    let id = MenuBarItemIdentity(ownerKey: "com.example.vpn", itemIndex: 0)
    let dummy = CGRect(x: 1000, y: 0, width: 22, height: 22)
    let base = Date(timeIntervalSince1970: 1_700_000_000)

    engine.recordMoveOutcome(for: id, outcome: .failedDidNotMove(before: dummy, after: dummy), at: base)
    engine.recordMoveOutcome(for: id, outcome: .failedDidNotMove(before: dummy, after: dummy), at: base.addingTimeInterval(2))
    engine.recordMoveOutcome(for: id, outcome: .failedDidNotMove(before: dummy, after: dummy), at: base.addingTimeInterval(5))

    var prefs = BarTidyPreferences()
    prefs.itemRules[id.persistenceKey] = .hidden
    let snap = MenuBarItemSnapshot(
        windowID: 3001, pid: 555, bundleIdentifier: "com.example.vpn", ownerName: "VPN", windowTitle: "",
        identity: id, frame: CGRect(x: 1250, y: 0, width: 22, height: 22),
        isOffscreen: false, isSystemImmovable: false, currentSection: .shown
    )

    let duringCooldown = engine.planActions(items: [snap], preferences: prefs, geometry: expandedGeo, now: base.addingTimeInterval(10))
    check(duringCooldown.actions.isEmpty, "Item respects backoff during cooldown")

    let afterCooldown = engine.planActions(items: [snap], preferences: prefs, geometry: expandedGeo, now: base.addingTimeInterval(40))
    check(afterCooldown.actions.count == 1, "Item becomes eligible again after 30s cooldown (never permanently blacklisted)")
}

// 5. PreferencesStore round-trip
do {
    let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let url = tmp.appendingPathComponent("preferences.json")
    defer { try? FileManager.default.removeItem(at: tmp) }

    let store = PreferencesStore(fileURL: url)
    var prefs = BarTidyPreferences()
    prefs.expandMode = .inline
    prefs.hoverToExpand = true
    prefs.autoCollapseSeconds = 12
    prefs.itemRules["com.example.app#0"] = .alwaysHidden

    check(store.save(prefs), "PreferencesStore atomic save succeeded")
    check(store.load() == prefs, "PreferencesStore load matches saved preferences")
}

// 6. Regression: touching spacers (0px gap) must NOT drop .hidden past alwaysHiddenSpacer.midX
do {
    let touchingGeo = SpacerGeometry(
        screenBounds: screenBounds,
        toggleFrame: CGRect(x: 1044, y: 0, width: 22, height: 37),
        hiddenSpacerFrame: CGRect(x: 1024, y: 0, width: 20, height: 37),
        alwaysHiddenSpacerFrame: CGRect(x: 1004, y: 0, width: 20, height: 37),
        isHiddenExpanded: true,
        isAlwaysHiddenExpanded: true
    )
    if let hiddenDrop = SectionClassifier.dropPoint(for: .hidden, geometry: touchingGeo) {
        check(
            hiddenDrop.x > touchingGeo.alwaysHiddenSpacerFrame!.midX && hiddenDrop.x <= touchingGeo.hiddenSpacerFrame!.minX,
            "Touching spacers drop .hidden strictly between alwaysHiddenSpacer.midX and hiddenSpacer.minX"
        )
    } else {
        check(false, "Touching spacers produced valid .hidden dropPoint")
    }
}

// 6b. Intra-section rightmost drop point lands right of rightmost movable item and stays left of Clock / spacer
do {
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

    check(
        SectionClassifier.intraSectionRightmostDropPoint(for: .shown, movingWindowID: 102, liveItems: all, geometry: expandedGeo) == nil,
        "Already-rightmost movable item in Shown returns nil (skip move)"
    )
    if let pt = SectionClassifier.intraSectionRightmostDropPoint(for: .shown, movingWindowID: 101, liveItems: all, geometry: expandedGeo) {
        check(pt.x > shownRight.frame.midX && pt.x < clock.frame.minX, "Shown rightmost drop lands between rightmost movable item and Clock")
    } else {
        check(false, "Shown rightmost drop produced valid point")
    }
    if let pt = SectionClassifier.intraSectionRightmostDropPoint(for: .hidden, movingWindowID: 201, liveItems: all, geometry: expandedGeo) {
        check(pt.x > hiddenRight.frame.midX && pt.x <= expandedGeo.hiddenSpacerFrame!.minX - 2.0, "Hidden rightmost drop lands right of rightmost hidden item and left of hiddenSpacer")
    } else {
        check(false, "Hidden rightmost drop produced valid point")
    }
}

// 7. Regression: Circuit breaker aborts mass runaway moves on transient spacer glitch
do {
    let engine = ReconcilerEngine(maxUnruledRescuesPerPass: 3)
    var prefs = BarTidyPreferences()
    prefs.autoHealOnAppLaunch = true
    prefs.defaultSectionForNewItems = .shown

    var bogusOffscreenItems: [MenuBarItemSnapshot] = []
    for i in 0..<10 {
        let x: CGFloat = -4200.0 - CGFloat(i) * 30.0
        let snap = MenuBarItemSnapshot(
            windowID: UInt32(5000 + i),
            pid: Int32(7000 + i),
            bundleIdentifier: "com.example.app\(i)",
            ownerName: "App\(i)",
            windowTitle: "",
            identity: MenuBarItemIdentity(ownerKey: "com.example.app\(i)", itemIndex: 0),
            frame: CGRect(x: x, y: 0, width: 22, height: 37),
            isOffscreen: true,
            isSystemImmovable: false,
            currentSection: .hidden
        )
        bogusOffscreenItems.append(snap)
    }
    // Establish the startup baseline first so the 10 items count as newly created windows.
    _ = engine.planActions(items: [], preferences: prefs, geometry: collapsedGeo)
    let plan = engine.planActions(items: bogusOffscreenItems, preferences: prefs, geometry: collapsedGeo)
    check(plan.actions.isEmpty, "Circuit breaker blocks runaway mass-rescue (>3 unruled items at once)")
}

// 7b. Regression: the periodic check rescues a Shown icon whose app never relaunched, without grabbing the cursor over and over
do {
    let engine = ReconcilerEngine()
    var prefs = BarTidyPreferences()
    let id = MenuBarItemIdentity(ownerKey: "com.example.vpn", itemIndex: 0)
    prefs.itemRules[id.persistenceKey] = .shown
    let collapsed = SpacerGeometry(
        screenBounds: CGRect(x: 0, y: 0, width: 1728, height: 1117),
        toggleFrame: CGRect(x: 1500, y: 0, width: 24, height: 24),
        hiddenSpacerFrame: CGRect(x: -3800, y: 0, width: 5_000, height: 24),
        alwaysHiddenSpacerFrame: CGRect(x: -8820, y: 0, width: 5_000, height: 24),
        isHiddenExpanded: false,
        isAlwaysHiddenExpanded: false
    )
    let trapped = MenuBarItemSnapshot(
        windowID: 3003, pid: 99, bundleIdentifier: "com.example.vpn", ownerName: "VPN", windowTitle: "Item-0",
        identity: id, frame: CGRect(x: -8700, y: 0, width: 24, height: 24),
        isOffscreen: true, isSystemImmovable: false, currentSection: .hidden
    )
    let start = Date(timeIntervalSince1970: 1_700_000_000)
    let counts = [0.0, 6, 30, 60, 90].map { seconds -> Int in
        let now = start.addingTimeInterval(seconds)
        let plan = engine.planActions(items: [trapped], preferences: prefs, geometry: collapsed, now: now, rescueOnly: true, isPeriodic: true)
        plan.actions.forEach { engine.recordRescueAttempt(for: $0.item.identity, at: now) }
        return plan.actions.count
    }
    check(counts == [1, 0, 1, 0, 1], "Periodic check rescues a trapped Shown icon at growing intervals")
    check(engine.hasPendingWork, "An icon waiting for its next rescue keeps the periodic check running")
}

// 7e. macOS 27: the second barrier stays directly left of the hidden spacer
check(MenuBarAgentLayout.order(["a", "HS", "h", "F1", "AH", "x"], placingFillSpacers: ["HS": "F1", "AH": "F2"]) == ["a", "HS", "F1", "h", "AH", "F2", "x"], "Fill spacers follow their zone spacers")

// 7c. Regression: macOS 27 saves apps outside /Applications under their executable name
do {
    let aliases = AgentKeyAliases().updated(with: [
        .init(bundleID: "com.example.tool", executableName: "Tool", path: "/Users/me/Applications/Tool.app"),
        .init(bundleID: "com.example.chat", executableName: "Chat", path: "/Applications/Chat.app")
    ])
    let saved = ["status:Tool::Item-0": 325, "status:com.example.tool::Item-0": 349, "status:com.example.chat::Item-0": 40]
    let positions = aliases.reading(saved)
    check(positions == ["status:com.example.tool::Item-0": 325, "status:com.example.chat::Item-0": 40], "AgentKeyAliases: reads the entry macOS uses")
    check(aliases.writing(positions) == ["status:Tool::Item-0": 325, "status:com.example.chat::Item-0": 40], "AgentKeyAliases: writes under the name macOS looks for")
}

// 8. Regression: rescueOnly background mode never touches Hidden/AlwaysHidden items (prevents flicker loops)
do {
    let engine = ReconcilerEngine()
    var prefs = BarTidyPreferences()
    prefs.alwaysHiddenEnabled = true
    let hiddenId = MenuBarItemIdentity(ownerKey: "com.example.hiddenapp", itemIndex: 0)
    prefs.itemRules[hiddenId.persistenceKey] = .hidden

    // Even if collapsed coordinates look like alwaysHidden, background rescueOnly must produce 0 moves.
    let collapsedHiddenSnap = MenuBarItemSnapshot(
        windowID: 6001, pid: 8001, bundleIdentifier: "com.example.hiddenapp",
        ownerName: "HiddenApp", windowTitle: "", identity: hiddenId,
        frame: CGRect(x: -9000, y: 0, width: 22, height: 37),
        isOffscreen: true, isSystemImmovable: false, currentSection: .alwaysHidden
    )
    let bgPlan = engine.planActions(items: [collapsedHiddenSnap], preferences: prefs, geometry: collapsedGeo, rescueOnly: true)
    check(bgPlan.actions.isEmpty, "Background rescueOnly never disturbs Hidden/AlwaysHidden items (zero flicker)")
}

// 9. LayoutDiffPlanner minimal-diff (LCS) reordering test
do {
    let live: [MenuBarSection: [String]] = [
        .shown: ["a", "b", "c", "d"],
        .hidden: ["e", "f"],
        .alwaysHidden: []
    ]
    // Only move "d" to the front of shown -> LCS is ["a","b","c"], so only 1 move needed!
    let draft: [MenuBarSection: [String]] = [
        .shown: ["d", "a", "b", "c"],
        .hidden: ["e", "f"],
        .alwaysHidden: []
    ]
    let steps = LayoutDiffPlanner.planMinimalMoves(liveSections: live, draftSections: draft)
    check(steps.count == 1 && steps[0].itemKey == "d" && steps[0].beforeItemKey == "a", "LCS planner reduces single-item reorder to 1 move")

    // Cross-section move: move "b" into hidden before "f"
    let crossDraft: [MenuBarSection: [String]] = [
        .shown: ["a", "c", "d"],
        .hidden: ["e", "b", "f"],
        .alwaysHidden: []
    ]
    let crossSteps = LayoutDiffPlanner.planMinimalMoves(liveSections: live, draftSections: crossDraft)
    check(crossSteps.contains(where: { $0.itemKey == "b" && $0.destinationSection == .hidden }), "Cross-section diff schedules moved item cleanly")
    check(!crossSteps.contains(where: { $0.itemKey == "a" || $0.itemKey == "c" || $0.itemKey == "d" }), "Unchanged items in original section are untouched")
}

// 10. Localization completeness across all 5 languages (zh-Hans, zh-Hant, en, ja, ko) & legacy JSON compatibility
do {
    var missingCount = 0
    for key in L10nKey.allCases {
        for lang in ResolvedLanguage.allCases {
            let val = L10n.table[key]?[lang] ?? ""
            if val.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                fputs("  Missing translation: \(key.rawValue) [\(lang.rawValue)]\n", stderr)
                missingCount += 1
            }
        }
    }
    check(missingCount == 0, "All \(L10nKey.allCases.count) L10n keys have complete translations in all 5 languages")

    // Verify legacy preferences.json without `language` field decodes cleanly without losing rules
    let legacyJSON = """
    {"version":1,"itemRules":{"com.example.app#0":"hidden"},"defaultSectionForNewItems":"shown"}
    """.data(using: .utf8)!
    if let decoded = try? JSONDecoder().decode(BarTidyPreferences.self, from: legacyJSON) {
        check(decoded.language == .system && decoded.itemRules["com.example.app#0"] == .hidden, "Legacy preferences.json without language field decodes cleanly")
        check(decoded.iconStyle == .captured, "Legacy preferences.json defaults to captured menu bar glyphs")
    } else {
        check(false, "Legacy preferences.json decoded cleanly")
    }
}

// Hiding the Protection Override icon only touches its own entry in Control Center's list
do {
    let icon: [String: Any] = ["bundle": ["_0": ProtectionIndicator.bundleID]]
    let other: [String: Any] = ["bundle": ["_0": "com.example.app"]]
    let list: [Any] = [other, ["isAllowed": true, "note": "kept"], icon, ["isAllowed": true, "location": icon]]
    let updated = ProtectionIndicator.list(list, settingAllowed: false)
    let expected: [Any] = [other, ["isAllowed": true, "note": "kept"], icon, ["isAllowed": false, "location": icon]]
    check(updated.map { ($0 as NSArray).isEqual(to: expected) } == true, "ProtectionIndicator: only the icon's own entry changes")
    check(ProtectionIndicator.list([other, ["isAllowed": true]], settingAllowed: false) == nil, "ProtectionIndicator: no entry, no write")
    check(ProtectionIndicator.list([icon], settingAllowed: false) == nil, "ProtectionIndicator: odd list is refused")
    check(ProtectionIndicator.list([icon, ["allowed": true]], settingAllowed: false) == nil, "ProtectionIndicator: unknown entry format is refused")
    check(ProtectionIndicator.style(hidesIcon: true, isPillAllowed: false) == .hidden, "ProtectionIndicator: icon hidden, pill off")
    check(ProtectionIndicator.style(hidesIcon: false, isPillAllowed: false) == .icon, "ProtectionIndicator: pill off shows the icon")
    check(ProtectionIndicator.style(hidesIcon: true, isPillAllowed: true) == .pill, "ProtectionIndicator: a pill turned on in System Settings wins")
}

// The permission guide opens for Accessibility every time, for Screen Recording only until it is skipped
do {
    func status(_ accessibility: Bool, _ screenRecording: Bool) -> PermissionManager.Status {
        PermissionManager.Status(accessibilityGranted: accessibility, screenRecordingGranted: screenRecording)
    }
    var prefs = BarTidyPreferences()
    check(!status(true, true).needsGuide(preferences: prefs), "PermissionGuide: nothing missing, no guide")
    check(status(true, false).needsGuide(preferences: prefs), "PermissionGuide: Screen Recording missing")
    prefs.skipsScreenRecording = true
    check(!status(true, false).needsGuide(preferences: prefs), "PermissionGuide: Screen Recording skipped")
    check(status(false, true).needsGuide(preferences: prefs), "PermissionGuide: Accessibility cannot be skipped for good")
    let withoutLayout = PermissionManager.Status(accessibilityGranted: true, screenRecordingGranted: true, layoutAccessGranted: false)
    check(withoutLayout.needsGuide(preferences: prefs) && !withoutLayout.canArrangeIcons, "PermissionGuide: layout access missing on macOS 27")
    prefs.skipsScreenRecording = false
    prefs.iconStyle = .appIcon
    check(!status(true, false).needsGuide(preferences: prefs), "PermissionGuide: app icons need no Screen Recording")
}

// Menus and popovers opened from an icon hold back auto-collapse
do {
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
    check(found == [popover, menu, singleItemMenu, popoverOnLowerDisplay], "StatusItemPopups: menus and popovers under a menu bar, no helpers, app windows, tooltips or overlays")
    let sinceExpansion = StatusItemPopups.popups(in: all, displays: [display, lowerDisplay], ignoring: [1, 3])
    check(sinceExpansion == [menu, singleItemMenu], "StatusItemPopups: windows open before the expansion do not count")
}

// Icons stacked under « get a mouse enter from any cursor path over it
do {
    let stack = CGRect(x: 985, y: 0, width: 27, height: 33)
    check(StrayTooltipSweeper.cursorCrossed(stack, from: CGPoint(x: 1000, y: 16), to: CGPoint(x: 1000, y: 16)) == true, "StrayTooltipSweeper: resting on «")
    check(StrayTooltipSweeper.cursorCrossed(stack, from: CGPoint(x: 1100, y: 20), to: CGPoint(x: 746, y: 20)) == true, "StrayTooltipSweeper: sweeping across « between samples")
    check(StrayTooltipSweeper.cursorCrossed(stack, from: CGPoint(x: 1100, y: 300), to: CGPoint(x: 746, y: 300)) == false, "StrayTooltipSweeper: passing far below «")
    check(StrayTooltipSweeper.cursorCrossed(stack, from: CGPoint(x: 1300, y: 16), to: CGPoint(x: 1100, y: 16)) == false, "StrayTooltipSweeper: staying on other icons")
}

// Stray tooltips that stay open are clicked away again
do {
    let now = Date()
    check(StrayTooltipSweeper.needsDismissal(lastDismissal: nil, now: now) == true, "StrayTooltipSweeper: never dismissed")
    check(StrayTooltipSweeper.needsDismissal(lastDismissal: now.addingTimeInterval(-0.4), now: now) == false, "StrayTooltipSweeper: still fading out")
    check(StrayTooltipSweeper.needsDismissal(lastDismissal: now.addingTimeInterval(-1.5), now: now) == true, "StrayTooltipSweeper: still open after a click")
}

// macOS 27+: placement of new apps' icons
do {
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
    check(NewItemPlacement.keyToReserve(bundleID: "new", positions: positions, known: []) == fresh, "NewItemPlacement: a never seen app gets its default key reserved")
    check(NewItemPlacement.keyToReserve(bundleID: "a", positions: positions, known: []) == nil, "NewItemPlacement: an app with a saved position is left alone")
    check(NewItemPlacement.keyToReserve(bundleID: "old", positions: positions, known: ["status:old::Named"]) == nil, "NewItemPlacement: an app known under any name is left alone")
    check(NewItemPlacement.order(placing: [fresh], layout: [marker, "b#0", "a#0"], section: .shown, agentKeys: agentKeys, positions: positions, anchors: anchors) == ["module:Clock", "status:a::Item-0", "status:b::Item-0", fresh, "hidden", "status:h::Item-0", "always"], "NewItemPlacement: a key without a position yet goes to the marker")
    check(NewItemPlacement.insertingMarker(into: ["x#0", "a#0", "b#0"], saved: ["a#0", marker, "b#0"], section: .hidden) == ["x#0", "a#0", marker, "b#0"], "NewItemPlacement: marker keeps its saved right neighbor")
    check(NewItemPlacement.insertingMarker(into: ["a#0", "x#0"], saved: ["a#0", marker, "gone#0"], section: .hidden) == ["a#0", marker, "x#0"], "NewItemPlacement: marker falls back to its left neighbor")
    check([NewItemPlacement.insertingMarker(into: ["a#0"], saved: [], section: .shown), NewItemPlacement.insertingMarker(into: ["a#0"], saved: [], section: .hidden)] == [[marker, "a#0"], ["a#0", marker]], "NewItemPlacement: marker without saved neighbors sits next to the spacer")
    check(NewItemPlacement.newKeys(positions: positions.merging([fresh: 50, "status:quit::Item-0": 60, "module:New": 70]) { $1 }, known: Set(positions.keys), runningBundleIDs: ["new", "a", "b"]) == [fresh], "NewItemPlacement: only unseen icons of running apps are new")
    check(place([fresh], at: 50, layout: ["b#0", marker, "a#0"], section: .shown) == ["module:Clock", "status:a::Item-0", fresh, "status:b::Item-0", "hidden", "status:h::Item-0", "always"], "NewItemPlacement: a new app lands between the marker's neighbors")
    check(place([fresh], at: 50, layout: ["h#0", marker], section: .hidden) == ["module:Clock", "status:a::Item-0", "status:b::Item-0", "hidden", fresh, "status:h::Item-0", "always"], "NewItemPlacement: a new app reaches the Hidden zone")
    check(place([fresh], at: 50, layout: [marker], section: .alwaysHidden) == ["module:Clock", "status:a::Item-0", "status:b::Item-0", "hidden", "status:h::Item-0", "always", fresh], "NewItemPlacement: an empty section uses the edge next to the spacer")
    check(place(["status:h::Item-1"], at: 50, layout: ["b#0", marker, "a#0"], section: .shown) == ["module:Clock", "status:a::Item-0", "status:b::Item-0", "hidden", "status:h::Item-0", "status:h::Item-1", "always"], "NewItemPlacement: a second icon joins its app's section")
    check(NewItemPlacement.undoingDrift(in: ["status:a::Item-0": 124, "status:b::Item-0": 324, "hidden": 300, fresh: 90], previous: positions) == ["status:a::Item-0": 100, "status:b::Item-0": 200, "hidden": 300, fresh: 90], "NewItemPlacement: registering an icon cannot push Shown icons past the spacer")
    // Bluetooth appeared while the Hidden zone was open, so the spacer was not renumbered with the others.
    let beforeBluetooth = ["module:Clock": 0, "status:a::Item-0": 179, "HS": 642, "status:h::Item-0": 956, "status:i::Item-0": 969, "status:quit::Item-0": 473]
    let afterBluetooth = ["module:Clock": 0, "module:Bluetooth": 179, "status:a::Item-0": 195, "HS": 642, "status:h::Item-0": 446, "status:i::Item-0": 602, "status:quit::Item-0": 537]
    let spacer = MenuBarAgentLayout.ZoneAnchors(hiddenSpacerKey: "HS", alwaysHiddenSpacerKey: nil)
    let undone = NewItemPlacement.undoingSpacerDrift(in: afterBluetooth, previous: beforeBluetooth, anchors: spacer)
    check(undone?.order == ["module:Clock", "module:Bluetooth", "status:a::Item-0", "status:quit::Item-0", "HS", "status:h::Item-0", "status:i::Item-0"]
        && undone?.positions == beforeBluetooth, "Spacer drift: Hidden icons return behind the spacer, the new icon keeps its neighbors")
    check(NewItemPlacement.undoingSpacerDrift(in: beforeBluetooth.mapValues { $0 + 16 }, previous: beforeBluetooth, anchors: spacer) == nil,
          "Spacer drift: renumbering that keeps every icon on its side is left alone")
    check(NewItemPlacement.isApplied(items: [item("a", x: 900, section: .shown), item("b", x: 800, section: .shown)], positions: positions, isCollapsed: true) == true, "NewItemPlacement: icons in saved order count as applied")
    check(NewItemPlacement.isApplied(items: [item("a", x: 800, section: .shown), item("b", x: 900, section: .shown)], positions: positions, isCollapsed: true) == false, "NewItemPlacement: icons out of saved order need a restart")
    check(NewItemPlacement.isApplied(items: [item("a", x: 900, section: .shown), item("h", x: 700, section: .hidden)], positions: positions, isCollapsed: true) == false, "NewItemPlacement: a Hidden icon still visible while collapsed needs a restart")
}

// 新版本提示
do {
    var prefs = BarTidyPreferences()
    let (old, new) = (SemVer("1.2.0")!, SemVer("1.3.0")!)
    check(UpdateReminder.showsCard(for: old, preferences: prefs) && UpdateReminder.showsBadge(for: old, preferences: prefs), "Update hint: a new version gets a card and a badge")
    prefs.announcedUpdateVersion = "1.2.0"
    check(!UpdateReminder.showsCard(for: old, preferences: prefs) && UpdateReminder.showsBadge(for: old, preferences: prefs), "Update hint: the card shows once, the badge stays")
    prefs.skippedUpdateVersion = "1.2.0"
    check(!UpdateReminder.showsBadge(for: old, preferences: prefs) && UpdateReminder.showsCard(for: new, preferences: prefs), "Update hint: skipping a version does not skip the next one")
    let now = Date(timeIntervalSince1970: 0)
    check(UpdateReminder.nextCheck(after: now, succeeded: false) < UpdateReminder.nextCheck(after: now, succeeded: true), "Update hint: a failed check is retried sooner")
}

// 11. UpdateChecker SemVer & GitHub Releases JSON parsing tests
do {
    check(SemVer("v0.1.1")! > SemVer("0.1.0")!, "SemVer detects patch bump (v0.1.1 > 0.1.0)")
    check(SemVer("0.2.0")! > SemVer("0.1.9")!, "SemVer detects minor bump (0.2.0 > 0.1.9)")
    check(SemVer("1.0.0")! > SemVer("1.0.0-beta.1")!, "SemVer ranks stable release higher than prerelease")
    check(SemVer("v0.2.4.1") != nil && SemVer("0.2.4.1")! > SemVer("0.2.4")!, "SemVer accepts a four-part hotfix tag (v0.2.4.1 > 0.2.4)")
    check(SemVer("0.2.4.1")!.description == "0.2.4.1", "SemVer keeps the fourth component in its description")
    check(SemVer("0.2.4.2")! > SemVer("0.2.4.1")! && SemVer("0.2.5")! > SemVer("0.2.4.9")!, "SemVer orders the fourth component after patch")
    check(SemVer("0.2.4.1.1") == nil, "SemVer rejects more than four components")
    check(SemVer("not-a-version") == nil, "SemVer rejects invalid version strings")

    let sampleJSON = """
    [{
      "tag_name": "v0.2.0",
      "html_url": "https://github.com/nslogname/BarTidy/releases/tag/v0.2.0",
      "body": "Added built-in update checker.",
      "published_at": "2026-12-04T02:00:00Z",
      "assets": [
        {"name": "SHA256SUMS.txt", "browser_download_url": "https://example.com/SHA256SUMS.txt"},
        {"name": "BarTidy-0.2.0-macos-universal.dmg", "browser_download_url": "https://example.com/BarTidy-0.2.0-macos-universal.dmg"},
        {"name": "appcast.xml", "browser_download_url": "https://example.com/v0.2.0/appcast.xml"}
      ]
    }]
    """.data(using: .utf8)!
    if let release = try? UpdateChecker.parseReleases(data: sampleJSON).first {
        check(release.version == SemVer("0.2.0"), "UpdateChecker parses tag_name into SemVer")
        check(release.dmgDownloadURL?.lastPathComponent == "BarTidy-0.2.0-macos-universal.dmg", "UpdateChecker locates .dmg asset URL")
        check(release.appcastURL?.absoluteString == "https://example.com/v0.2.0/appcast.xml", "UpdateChecker locates the appcast Sparkle installs from")
        if case .updateAvailable(_, let rel) = UpdateChecker.evaluate(currentVersion: "0.1.0", release: release) {
            check(rel.tagName == "v0.2.0", "UpdateChecker reports updateAvailable when remote > local")
        } else {
            check(false, "UpdateChecker reports updateAvailable when remote > local")
        }
        if case .upToDate = UpdateChecker.evaluate(currentVersion: "0.2.0", release: release) {
            check(true, "UpdateChecker reports upToDate when remote == local")
        } else {
            check(false, "UpdateChecker reports upToDate when remote == local")
        }
        check(UpdateChecker.evaluate(currentVersion: "0.3.0", release: release) == .upToDate(current: SemVer("0.3.0")!),
              "UpdateChecker reports the installed version when it is newer than the latest release")
    } else {
        check(false, "UpdateChecker parsed valid GitHub release JSON")
    }

    let versionLinesJSON = """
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
    let versionLines = (try? UpdateChecker.parseReleases(data: versionLinesJSON)) ?? []
    check(versionLines.allSatisfy { $0.appcastURL == nil }, "UpdateChecker: releases without an appcast have no appcast URL")
    check(versionLines.map(\.tagName) == ["v1.0.3", "v2.1.0", "v3.0.0", "v1.0.10"], "UpdateChecker skips drafts, prereleases and non-version tags")
    check([14, 15, 26].allSatisfy { UpdateChecker.latestCompatible(in: versionLines, osMajor: $0)?.tagName == "v1.0.10" }, "UpdateChecker keeps macOS 14-26 on the newest 1.x release")
    check([27, 28].allSatisfy { UpdateChecker.latestCompatible(in: versionLines, osMajor: $0)?.tagName == "v2.1.0" }, "UpdateChecker offers 2.x, and no unknown later line, on macOS 27+")
    check(UpdateChecker.latestCompatible(in: versionLines.filter { $0.version.major > 1 }, osMajor: 26) == nil, "UpdateChecker offers nothing when no release runs on this macOS")

    let sampleNotes = """
    ## BarTidy v0.2.1

    ### Installation
    1. Download `BarTidy.dmg`
       ```bash
       xattr -cr /Applications/BarTidy.app
       ```
    - Done
    """
    let parsedBlocks = ReleaseNotesParser.parse(sampleNotes)
    check(
        parsedBlocks == [
            .heading(level: 2, text: "BarTidy v0.2.1"),
            .heading(level: 3, text: "Installation"),
            .numberedItem(number: 1, text: "Download `BarTidy.dmg`"),
            .codeBlock(language: "bash", code: "xattr -cr /Applications/BarTidy.app"),
            .bulletItem(text: "Done")
        ],
        "ReleaseNotesParser parses headings, lists, and dedented code blocks"
    )
    check(ReleaseNotesParser.formatPublishedDate("2026-12-04T06:00:00Z") == "2026-12-04", "ReleaseNotesParser formats ISO-8601 published_at date")
}

// 12. CGSBridge live availability check on macOS host
check(CGSBridge.shared.isAvailable, "CGSBridge dynamically resolved CoreGraphics private symbols")

// 13. Regression: moving an item into Shown as its rightmost movable item needs a follow-up intra-section step
do {
    let live: [MenuBarSection: [String]] = [.shown: ["a", "b"], .hidden: ["c", "e"], .alwaysHidden: []]
    let toShownEnd: [MenuBarSection: [String]] = [.shown: ["a", "b", "c"], .hidden: ["e"], .alwaysHidden: []]
    let steps = LayoutDiffPlanner.planMinimalMoves(liveSections: live, draftSections: toShownEnd)
    check(
        steps.filter { $0.itemKey == "c" }.count == 2
            && steps.last == LayoutMoveStep(itemKey: "c", destinationSection: .shown, beforeItemKey: nil),
        "Cross-section move to the rightmost Shown slot schedules a follow-up rightmost placement"
    )

    let liveB: [MenuBarSection: [String]] = [.shown: ["a", "b"], .hidden: ["e"], .alwaysHidden: []]
    let toHiddenEnd: [MenuBarSection: [String]] = [.shown: ["a"], .hidden: ["e", "b"], .alwaysHidden: []]
    let hiddenSteps = LayoutDiffPlanner.planMinimalMoves(liveSections: liveB, draftSections: toHiddenEnd)
    check(
        hiddenSteps == [
            LayoutMoveStep(itemKey: "b", destinationSection: .hidden, beforeItemKey: nil),
            LayoutMoveStep(itemKey: "b", destinationSection: .hidden, beforeItemKey: nil)
        ],
        "Cross-section move to the rightmost Hidden slot gets a verifying follow-up step"
    )
}

// 14. Regression: the first pass after BarTidy launches must not yank unruled Hidden items back to Shown
do {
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
    let startupPlan = engine.planActions(items: [manuallyHidden], preferences: prefs, geometry: collapsedGeo)
    check(startupPlan.actions.isEmpty, "Startup baseline pass leaves unruled Hidden items in place")

    let newcomer = MenuBarItemSnapshot(
        windowID: 7102, pid: 9102, bundleIdentifier: "com.example.newcomer", ownerName: "Newcomer", windowTitle: "",
        identity: MenuBarItemIdentity(ownerKey: "com.example.newcomer"),
        frame: CGRect(x: -4130, y: 0, width: 22, height: 24),
        isOffscreen: true, isSystemImmovable: false, currentSection: .hidden
    )
    let laterPlan = engine.planActions(items: [manuallyHidden, newcomer], preferences: prefs, geometry: collapsedGeo, rescueOnly: true)
    check(laterPlan.actions.map { $0.item.windowID } == [7102], "Status items created after the baseline are still rescued")
}

// 18. Menu bar spacing override detection & restore (uses a throwaway preferences domain, never the global one)
do {
    let domain = "com.bartidy.selftest.spacing" as CFString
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
    check(detected == MenuBarSpacingOverrides(spacing: 0, selectionPadding: 8) && detected.isCustomized, "Spacing overrides detected (including a zero value and a string-typed value)")
    check(MenuBarSpacing.restoreSystemDefaults(applicationID: domain), "Restoring spacing defaults succeeds")
    check(!MenuBarSpacing.currentOverrides(applicationID: domain).isCustomized, "Spacing overrides cleared after restore")
}

// 18b. Spacing presets write both keys, clear them for the system default, and map values back to a preset
do {
    let domain = "com.bartidy.selftest.spacingpreset" as CFString
    defer {
        let byHost = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Preferences/ByHost")
        for name in (try? FileManager.default.contentsOfDirectory(atPath: byHost.path)) ?? [] where name.hasPrefix("\(domain as String).") {
            try? FileManager.default.removeItem(at: byHost.appendingPathComponent(name))
        }
    }
    check(MenuBarSpacing.apply(.compact, applicationID: domain)
          && MenuBarSpacing.currentOverrides(applicationID: domain) == MenuBarSpacingOverrides(spacing: 8, selectionPadding: 8),
          "Compact preset writes 8 to both spacing keys")
    check(MenuBarSpacing.apply(.system, applicationID: domain) && !MenuBarSpacing.currentOverrides(applicationID: domain).isCustomized,
          "System preset removes the spacing keys")
    check(MenuBarSpacingPreset.matching(MenuBarSpacingOverrides(spacing: nil, selectionPadding: nil)) == .system
          && MenuBarSpacingPreset.matching(MenuBarSpacingOverrides(spacing: 4, selectionPadding: 4)) == .tight
          && MenuBarSpacingPreset.matching(MenuBarSpacingOverrides(spacing: 0, selectionPadding: 8)) == nil
          && MenuBarSpacingPreset.matching(MenuBarSpacingOverrides(spacing: 10, selectionPadding: 10)) == nil,
          "Spacing values map back to presets, other values count as custom")
    check(MenuBarSpacingOverrides(spacing: 4, selectionPadding: 4).isCramped
          && !MenuBarSpacingOverrides(spacing: 8, selectionPadding: 8).isCramped
          && !MenuBarSpacingOverrides(spacing: nil, selectionPadding: nil).isCramped,
          "Only spacing below 8 counts as cramped")
}

// 18c. Regression: system items must not pass for Control Center or for a nameless SystemUIServer icon
do {
    let controlCenter = SystemMenuItems.meta(isControlCenter: true, bundleID: "com.apple.controlcenter", title: "BentoBox")
    let shortcuts = SystemMenuItems.meta(isControlCenter: true, bundleID: "com.apple.controlcenter", title: "Shortcuts")
    check(shortcuts?.key == .sysShortcuts && shortcuts?.symbol != controlCenter?.symbol,
          "The Shortcuts item has its own name and symbol")
    check(SystemMenuItems.meta(isControlCenter: true, bundleID: "com.apple.controlcenter", title: "BentoBox-0")?.key == .sysControlCenter,
          "Control Center is recognized on macOS 26")
    check(["BentoBox", "BentoBox-0"].allSatisfy(WindowMenuBarScanner.isImmovableControlCenterItem) && !WindowMenuBarScanner.isImmovableControlCenterItem(title: "Shortcuts"),
          "Control Center is fixed in place, the Shortcuts item is not")
    let timeMachine = SystemMenuItems.meta(
        isControlCenter: false, bundleID: "com.apple.systemuiserver", title: "TimeMachineMenuExtra.TMMenuExtraHost"
    )
    check(timeMachine?.key == .sysTimeMachine, "The Time Machine item is recognized")
    check(SystemMenuItems.meta(isControlCenter: false, bundleID: "com.apple.systemuiserver", title: "com.apple.menuextra.TimeMachine")?.key == .sysTimeMachine,
          "The Time Machine item is recognized on macOS 26")
    check(SystemMenuItems.meta(isControlCenter: false, bundleID: "com.example.app", title: "Shortcuts") == nil,
          "Another app's item with the same title is not a system item")
    let symbols = [shortcuts?.symbol, timeMachine?.symbol].compactMap { $0 }
    check(symbols.count == 2 && symbols.allSatisfy { NSImage(systemSymbolName: $0, accessibilityDescription: nil) != nil },
          "The symbols of the system items exist")
}

// 18d. Regression: an empty crop (folded or undrawn hosted item) must not count as a captured icon
do {
    func rgbaImage(alphaAt index: Int?) -> CGImage {
        var pixels = [UInt8](repeating: 0, count: 4 * 4 * 4)
        if let index {
            pixels[index * 4 + 3] = 255
        }
        let context = CGContext(data: &pixels, width: 4, height: 4, bitsPerComponent: 8, bytesPerRow: 16,
                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        return context.makeImage()!
    }
    check(!ScreenCapture.hasVisiblePixels(rgbaImage(alphaAt: nil)), "A fully transparent crop has no visible pixels")
    check(ScreenCapture.hasVisiblePixels(rgbaImage(alphaAt: 9)), "A crop with one opaque pixel is visible")
}

// 18e. Regression: a kept capture must not depend on the buffer macOS handed out
do {
    let side = 4
    let byteCount = side * side * 4
    let buffer = UnsafeMutableRawPointer.allocate(byteCount: byteCount, alignment: 16)
    defer { buffer.deallocate() }
    func sharedImage(space: CGColorSpace, bitmapInfo: CGImageAlphaInfo) -> CGImage {
        buffer.initializeMemory(as: UInt8.self, repeating: 255, count: byteCount)
        let provider = CGDataProvider(dataInfo: nil, data: buffer, size: byteCount, releaseData: { _, _, _ in })!
        return CGImage(width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 32,
                       bytesPerRow: side * 4, space: space, bitmapInfo: CGBitmapInfo(rawValue: bitmapInfo.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
    }
    let shared = sharedImage(space: CGColorSpace(name: CGColorSpace.displayP3)!, bitmapInfo: .premultipliedLast)
    let owned = ScreenCapture.ownedCopy(of: shared)
    buffer.initializeMemory(as: UInt8.self, repeating: 0, count: byteCount)
    check(owned.map(ScreenCapture.hasVisiblePixels) == true, "An icon copy keeps its pixels after the source buffer is reused")
    check(owned?.width == side && owned?.height == side && owned?.colorSpace?.name == CGColorSpace.displayP3,
          "An icon copy keeps the size and color space")
    let cmyk = sharedImage(space: CGColorSpaceCreateDeviceCMYK(), bitmapInfo: .none)
    check(ScreenCapture.ownedCopy(of: cmyk)?.colorSpace?.name == CGColorSpace.sRGB,
          "An image in an unsupported color space is copied as sRGB")
}

// 18d. macOS 27: only tooltips right under the bar, from apps whose status items are all folded, count as stray
do {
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
    check(strays.map(\.windowNumber) == [1, 6], "Stray tooltips: folded owner's and misrouted (far from its visible icon) are caught, genuine ones kept")

    // Misrouted tooltip under a visible icon, just below the bar (y≈56), while the cursor is on the toggle: stray.
    // Same tooltip while the cursor is actually over that icon: genuine, kept.
    let belowBar = StrayTooltipSweeper.TooltipWindow(windowNumber: 7, pid: 20, frame: CGRect(x: 1290, y: 56, width: 106, height: 21))
    let onIcon = StrayTooltipSweeper.TooltipWindow(windowNumber: 8, pid: 20, frame: CGRect(x: 1290, y: 32, width: 106, height: 21))
    let toggleCursor = CGPoint(x: 1451, y: 12)
    let iconCursor = CGPoint(x: 1302, y: 16)
    let misroutedNow = StrayTooltipSweeper.strays(in: [belowBar], statusItemOwners: [20], visibleItemFrames: visible, frontmostPID: 30, cursor: toggleCursor)
    check(misroutedNow.map(\.windowNumber) == [7], "Stray tooltip below the bar is caught when the cursor is not over its owner's icon")
    let genuineNow = StrayTooltipSweeper.strays(in: [onIcon], statusItemOwners: [20], visibleItemFrames: visible, frontmostPID: 30, cursor: iconCursor)
    check(genuineNow.isEmpty, "Genuine tooltip under its icon is kept while the cursor is over that icon")

    // Misrouted tooltip far below the bar (y≈142): only an app without windows can have opened it for its status item.
    let farBelow = StrayTooltipSweeper.TooltipWindow(windowNumber: 9, pid: 20, frame: CGRect(x: 1243, y: 142, width: 105, height: 21))
    let awayCursor = CGPoint(x: 1086, y: 888)
    let windowless = StrayTooltipSweeper.strays(in: [farBelow], statusItemOwners: [20], visibleItemFrames: [:], frontmostPID: 30, cursor: awayCursor, windowOwners: [30])
    check(windowless.map(\.windowNumber) == [9], "Tooltip far below the bar is stray when its app has no window")
    let fromOwnWindow = StrayTooltipSweeper.strays(in: [farBelow], statusItemOwners: [20], visibleItemFrames: [:], frontmostPID: 30, cursor: awayCursor, windowOwners: [20, 30])
    check(fromOwnWindow.isEmpty, "Tooltip far below the bar is kept when its app has a window open")
    let notAStatusItemApp = StrayTooltipSweeper.strays(in: [farBelow], statusItemOwners: [], visibleItemFrames: [:], frontmostPID: 30, cursor: awayCursor, windowOwners: [30])
    check(notAStatusItemApp.isEmpty, "Tooltip of an app without status items is kept")
}

// 16b. Regression: tooltips of icons under « are still cancelled after « disappeared
do {
    let stack = HostedMenuBarReader.OverflowStack(frame: CGRect(x: 982, y: 0, width: 30, height: 33), pids: [10, 20])
    let onStack = CGPoint(x: 1000, y: 16), away = CGPoint(x: 737, y: 14), t0 = Date(timeIntervalSince1970: 1_000)

    // Touched, then Hidden collapsed and « vanished: the tooltip opened 3s later (observed on 2026-12-28).
    var collapsed = OverflowTouchTracker()
    collapsed.update(stack: stack)
    collapsed.track(cursor: onStack, isExpanded: true, now: t0)
    check(collapsed.takePIDsToCancel(now: t0) == [10, 20], "OverflowTouchTracker: touching « cancels the stacked apps' tooltips")
    check(collapsed.takePIDsToCancel(now: t0.addingTimeInterval(0.1)) == [], "OverflowTouchTracker: no second click right away")
    collapsed.update(stack: nil)
    collapsed.track(cursor: away, isExpanded: false, now: t0.addingTimeInterval(3))
    check(collapsed.takePIDsToCancel(now: t0.addingTimeInterval(3)) == [10, 20], "OverflowTouchTracker: still cancelled 3s later without «")
    check(collapsed.takePIDsToCancel(now: t0.addingTimeInterval(6)) == [], "OverflowTouchTracker: stops once no tooltip is expected")

    // « comes back under a resting cursor: caught before the next reading, but not while everything is collapsed.
    var expanding = OverflowTouchTracker()
    expanding.update(stack: stack)
    expanding.update(stack: nil)
    expanding.track(cursor: onStack, isExpanded: false, now: t0)
    check(expanding.takePIDsToCancel(now: t0) == [], "OverflowTouchTracker: resting there while collapsed is no touch")
    expanding.track(cursor: onStack, isExpanded: true, now: t0)
    check(expanding.takePIDsToCancel(now: t0) == [10, 20], "OverflowTouchTracker: expansion under the cursor counts as a touch")
}

// 17. Regression: cross-section drop points land at the intended zone edge, not one slot past the flush neighbor
do {
    let hiddenSpacer = expandedGeo.hiddenSpacerFrame!
    let alwaysSpacer = expandedGeo.alwaysHiddenSpacerFrame!
    let lastHidden = CGRect(x: hiddenSpacer.minX - 22, y: 0, width: 22, height: 24)
    let firstShown = CGRect(x: hiddenSpacer.maxX, y: 0, width: 22, height: 24)
    let lastAlwaysHidden = CGRect(x: alwaysSpacer.minX - 22, y: 0, width: 22, height: 24)
    if let hiddenDrop = SectionClassifier.dropPoint(for: .hidden, geometry: expandedGeo),
       let shownDrop = SectionClassifier.dropPoint(for: .shown, geometry: expandedGeo),
       let alwaysDrop = SectionClassifier.dropPoint(for: .alwaysHidden, geometry: expandedGeo) {
        check(hiddenDrop.x > lastHidden.midX && hiddenDrop.x < hiddenSpacer.midX, "Hidden drop lands right of the flush last Hidden item (becomes last, not second-to-last)")
        check(alwaysDrop.x > lastAlwaysHidden.midX && alwaysDrop.x < alwaysSpacer.midX, "AlwaysHidden drop lands right of the flush last AlwaysHidden item")
        check(shownDrop.x > hiddenSpacer.midX && shownDrop.x < firstShown.midX, "Shown drop lands left of the flush first Shown item")
    } else {
        check(false, "Edge drop points computed")
    }
}

// 16. Regression: a rule saved under the index key is still enforced after the item gains a hint title
do {
    let engine = ReconcilerEngine()
    var prefs = BarTidyPreferences()
    prefs.itemRules["com.example.hinted#0"] = .hidden
    let hinted = MenuBarItemSnapshot(
        windowID: 7201, pid: 9201, bundleIdentifier: "com.example.hinted", ownerName: "Hinted", windowTitle: "Status",
        identity: MenuBarItemIdentity(ownerKey: "com.example.hinted", itemIndex: 0, hintTitle: "Status"),
        frame: CGRect(x: 1240, y: 0, width: 22, height: 24),
        isOffscreen: false, isSystemImmovable: false, currentSection: .shown
    )
    let plan = engine.planActions(items: [hinted], preferences: prefs, geometry: expandedGeo)
    check(
        plan.actions.count == 1 && plan.actions[0].destination == .hidden && plan.actions[0].reason == .enforcingUserRule,
        "Index-key fallback rule is enforced as an explicit rule"
    )
}

// 15. Regression: corrupt preferences are backed up instead of being silently overwritten
do {
    let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let url = tmp.appendingPathComponent("preferences.json")
    defer { try? FileManager.default.removeItem(at: tmp) }
    try? FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)

    let corrupt = Data(#"{"itemRules":{"com.example.app#0":"futureSection"}}"#.utf8)
    try? corrupt.write(to: url)
    let store = PreferencesStore(fileURL: url)
    check(store.load() == BarTidyPreferences(), "Undecodable preferences fall back to defaults")
    check((try? Data(contentsOf: store.corruptBackupURL)) == corrupt, "Undecodable preferences are preserved in a backup file")
}

// macOS 27 hosted menu bar: classification and synthetic window IDs

// An app that renamed its icon leaves a stale key behind (macOS 27)
do {
    func key(_ app: String, _ name: String = "Item-0") -> String { MenuBarAgentLayout.statusKey(bundleID: app, autosaveName: name) }
    func icons(_ apps: [String]) -> [AgentKeyMatcher.Icon] { apps.map { AgentKeyMatcher.Icon(bundleID: $0) } }
    let saved = [
        key("shown"): 235, key("clean", "Pinned"): 809, key("jdk"): 1019, key("qq"): 1070,
        key("tiny"): 1079, key("clean"): 1087, key("toolbox"): 1096
    ]
    let anchors = MenuBarAgentLayout.ZoneAnchors(hiddenSpacerKey: "spacer", alwaysHiddenSpacerKey: nil)
    check(MenuBarAgentLayout.order(moving: ["c": .hidden, "a": .hidden, "b": .hidden], in: ["x", "c", "a", "b", "spacer", "y"], anchors: anchors)
        == ["x", "spacer", "c", "a", "b", "y"], "Icons moved back to Hidden together keep their order")
    check(MenuBarAgentLayout.order(moving: ["c": .shown, "a": .shown], in: ["x", "spacer", "c", "a", "y"], anchors: anchors)
        == ["x", "c", "a", "spacer", "y"], "Icons moved back to Shown together keep their order")
    var matcher = AgentKeyMatcher()
    let bar = icons(["shown", "jdk", "qq", "tiny", "clean", "toolbox"])
    check(matcher.match(bar, positions: saved)[4] == .init(key: key("clean")), "Stale key: the icon's neighbors tell which key it uses")
    check(matcher.match(icons(["clean"]), positions: saved)[0] == .init(key: key("clean")), "Stale key: the proven key is kept while the neighbors are folded")
    check(matcher.match(icons(["shown", "jdk", "toolbox", "clean", "tiny"]), positions: saved)[3] == .init(key: key("clean")), "Stale key: the proven key is kept while nothing fits")
    check(matcher.match(icons(["shown", "clean", "jdk"]), positions: saved, isOrderReliable: false)[1] == .init(key: key("clean")), "Stale key: a doubtful order does not refute the proven key")
    let chain = saved.merging([key("web", "a"): 700, key("web", "b"): 1080, key("clean"): 1075]) { $1 }
    check(matcher.match(icons(["shown", "clean", "web", "toolbox"]), positions: chain)[2] == .init(key: key("web", "b")), "Stale key: an icon with a proven key counts as a neighbor")
    var renamed = saved
    renamed[key("clean", "New")] = 1090
    check(matcher.match(icons(["clean"]), positions: renamed)[0].alternates.count == 2, "Stale key: another saved key voids the proof")

    let twins = [key("shown"): 307, key("web", "a"): 857, key("web", "b"): 985, key("web", "c"): 1002, key("web", "d"): 1011, key("jdk"): 1019]
    let unclear = matcher.match(icons(["shown", "web", "web", "jdk"]), positions: twins)
    check(Set(unclear[1...2].flatMap { [$0.key!] + $0.alternates }) == Set(["a", "b", "c", "d"].map { key("web", $0) }), "Stale key: keys that cannot be told apart are all kept with the icons")

    let paired = [key("web", "a"): 300, key("web", "b"): 900]
    _ = matcher.match(icons(["web", "web"]), positions: paired)
    check(matcher.match(icons(["web"]), positions: paired)[0] == .init(key: key("web", "a")), "Stale key: a folded second icon keeps its own key")

    check(MenuBarAgentLayout.order(["x", "lead", "y"], keepingTogether: ["lead": ["late", "early"]], positions: ["early": 1, "x": 5, "lead": 7, "y": 9, "late": 20])
        == ["x", "early", "lead", "late", "y"], "Stale key: uncertain keys move together")
}
do {
    let staleCollapsedSpacer = CGRect(x: 1180, y: 0, width: 856, height: 24)
    let hostedCollapsed = SpacerGeometry(
        screenBounds: screenBounds,
        toggleFrame: CGRect(x: 1320, y: 0, width: 24, height: 24),
        hiddenSpacerFrame: staleCollapsedSpacer,
        alwaysHiddenSpacerFrame: CGRect(x: 1020, y: 0, width: 856, height: 24),
        isHiddenExpanded: false,
        isAlwaysHiddenExpanded: false
    )
    let hostedHiddenOnly = SpacerGeometry(
        screenBounds: screenBounds,
        toggleFrame: CGRect(x: 1320, y: 0, width: 24, height: 24),
        hiddenSpacerFrame: CGRect(x: 1180, y: 0, width: 8, height: 24),
        alwaysHiddenSpacerFrame: CGRect(x: 1150, y: 0, width: 856, height: 24),
        isHiddenExpanded: true,
        isAlwaysHiddenExpanded: false
    )
    let visible = CGRect(x: 1100, y: 4, width: 24, height: 24)
    check(SectionClassifier.classifyHosted(itemFrame: visible, geometry: hostedCollapsed) == .shown,
          "Hosted: any visible item is Shown while Hidden is collapsed, despite the stale spacer frame")
    check(SectionClassifier.classifyHosted(itemFrame: visible, geometry: hostedHiddenOnly) == .hidden,
          "Hosted: a visible item is never Always Hidden while that zone is collapsed")
    check(SectionClassifier.classifyHosted(itemFrame: CGRect(x: 940, y: 4, width: 24, height: 24), geometry: expandedGeo) == .alwaysHidden,
          "Hosted: fully expanded geometry classifies Always Hidden normally")

    let idA = MenuItemSnapshots.syntheticWindowID(pid: 4242, persistenceKey: "com.example.app#0")
    check(idA == MenuItemSnapshots.syntheticWindowID(pid: 4242, persistenceKey: "com.example.app#0")
          && idA != MenuItemSnapshots.syntheticWindowID(pid: 4243, persistenceKey: "com.example.app#0"),
          "Hosted: synthetic window IDs are stable per item and distinct per instance")
    check(idA & 0x8000_0000 != 0,
          "Hosted: synthetic window IDs never look like real WindowServer IDs")

    // Regression: an icon still reported at its old place while its zone closed got the collapsed spacer's width.
    let barSlots = [CGRect(x: 555, y: 0, width: 856, height: 30), CGRect(x: 1411, y: 0, width: 44, height: 30)]
    check(HostedMenuBarReader.slot(ofIconAt: CGRect(x: 1412, y: 0, width: 42, height: 30), in: barSlots) == barSlots[1],
          "Hosted: an icon gets the exact frame of its slot")
    check(HostedMenuBarReader.slot(ofIconAt: CGRect(x: 1300, y: 0, width: 56, height: 30), in: barSlots) == nil,
          "Hosted: an icon never gets the frame of a collapsed spacer")

    // Regression: a folded icon was forgotten when its app was relaunched, as the new process never showed it to Accessibility.
    let foldedItem = MenuBarItemSnapshot(
        windowID: idA, pid: 4242, bundleIdentifier: "com.example.app", ownerName: "App", windowTitle: "",
        identity: MenuBarItemIdentity(ownerKey: "com.example.app"), frame: visible, isOffscreen: true,
        isSystemImmovable: false, currentSection: .hidden
    )
    check(HostedMenuBarScanner.currentPID(of: foldedItem, running: [(4242, "com.example.app"), (4243, "com.example.app")], takenPIDs: [4242]) == 4242,
          "Hosted: a folded icon keeps its process while that runs")
    check(HostedMenuBarScanner.currentPID(of: foldedItem, running: [(77, "com.other.app"), (4300, "com.example.app")], takenPIDs: [4242, 77]) == 4300,
          "Hosted: a folded icon follows its app to the new process after a relaunch")
    check(HostedMenuBarScanner.currentPID(of: foldedItem, running: [(4243, "com.example.app")], takenPIDs: [4242, 4243]) == nil
          && HostedMenuBarScanner.currentPID(of: foldedItem, running: [], takenPIDs: [4242]) == nil,
          "Hosted: a second instance is no relaunch, and the icon of an app that quit has no process")

    // macOS 26: Control Center-hosted windows are attributed to the AX item they draw, nearest center first.
    let tahoeItems = [CGRect(x: 1000, y: 0, width: 24, height: 24), CGRect(x: 1024, y: 0, width: 30, height: 24), CGRect(x: -600, y: 0, width: 22, height: 24)]
    check(AccessibilityItems.indexOfItem(drawnBy: CGRect(x: 1023, y: 0, width: 32, height: 24), in: tahoeItems) == 1,
          "Tahoe: a window bleeding into its neighbor still matches its own item")
    check(AccessibilityItems.indexOfItem(drawnBy: CGRect(x: -600, y: 0, width: 22, height: 24), in: tahoeItems) == 2,
          "Tahoe: offscreen hidden windows match their offscreen items")
    check(AccessibilityItems.indexOfItem(drawnBy: CGRect(x: 1200, y: 0, width: 22, height: 24), in: tahoeItems) == nil,
          "Tahoe: windows without an item stay unresolved")
    var windowOwners = StatusWindowOwners()
    let ownersStart = Date(timeIntervalSince1970: 0)
    func windowOwner(_ found: pid_t?, after seconds: TimeInterval, running: Set<pid_t> = [10, 20]) -> pid_t? {
        windowOwners.owner(of: 1, found: found, now: ownersStart.addingTimeInterval(seconds)) { running.contains($0) }
    }
    check(windowOwner(10, after: 0) == 10 && windowOwner(20, after: 1) == 10 && windowOwner(nil, after: 1.1) == 10 && windowOwner(10, after: 1.2) == 10,
          "Tahoe: a window keeps its app while icons slide past each other")
    check(windowOwner(20, after: 5) == 10 && windowOwner(20, after: 6.1) == 20, "Tahoe: a lasting finding corrects a wrong first one")
    check(windowOwner(nil, after: 7, running: [10]) == nil, "Tahoe: an app that quit is forgotten")

    // macOS 27: MenuBarAgent positions (larger = further left) are rewritten with the fewest changes.
    typealias Slot = MenuBarAgentLayout.Slot
    let swap = MenuBarAgentLayout.plannedPositions(for: [
        Slot(key: "clock", position: 10, isFixed: true), Slot(key: "b", position: 30, isFixed: false),
        Slot(key: "c", position: 20, isFixed: false), Slot(key: "d", position: 40, isFixed: false)
    ])
    check(swap == ["c": 35], "MenuBarAgent: only the out-of-order item gets a new position")
    check(MenuBarAgentLayout.plannedPositions(for: [
        Slot(key: "clock", position: 0, isFixed: true), Slot(key: "b", position: 16, isFixed: false), Slot(key: "new", position: nil, isFixed: false)
    ]) == ["new": 32], "MenuBarAgent: items without a position are appended to the left")
    check(MenuBarAgentLayout.plannedPositions(for: [
        Slot(key: "clock", position: 0, isFixed: true), Slot(key: "b", position: 5, isFixed: false),
        Slot(key: "cc", position: 6, isFixed: true), Slot(key: "c", position: 3, isFixed: false)
    ]) == ["c": 22], "MenuBarAgent: fixed items bound the positions on each side")
    check(MenuBarAgentLayout.plannedPositions(for: [
        Slot(key: "a", position: 10, isFixed: false), Slot(key: "b", position: 20, isFixed: false)
    ]).isEmpty, "MenuBarAgent: an order that already holds writes nothing")
    check(MenuBarAgentLayout.plannedPositions(for: [
        Slot(key: "clock", position: 0, isFixed: true), Slot(key: "battery", position: 201, isFixed: false),
        Slot(key: "aldente", position: 201, isFixed: false), Slot(key: "surge", position: 243, isFixed: false),
        Slot(key: "stale", position: 438, isFixed: false), Slot(key: "len", position: 438, isFixed: false)
    ]).isEmpty, "MenuBarAgent: items sharing a position are left alone")
    let agentPositions = ["status:com.example::Item-1": 500, "status:com.example::Item-0": 300, "status:com.example.other::Item-0": 100]
    check(MenuBarAgentLayout.statusKeys(forBundleID: "com.example", in: agentPositions) == ["status:com.example::Item-0", "status:com.example::Item-1"],
          "MenuBarAgent: an app's keys are listed right to left without matching longer bundle IDs")
    let agentAnchors = MenuBarAgentLayout.ZoneAnchors(hiddenSpacerKey: "HS", alwaysHiddenSpacerKey: "AHS")
    check(MenuBarAgentLayout.order(moving: ["a": .hidden, "x": .shown, "y": .alwaysHidden], in: ["clock", "a", "HS", "x", "AHS", "y", "z"], anchors: agentAnchors)
          == ["clock", "x", "HS", "a", "AHS", "y", "z"],
          "MenuBarAgent: zone moves land next to the spacer they cross")
    check(MenuBarAgentLayout.order(
        draft: [.shown: ["p", "q"], .hidden: ["h1", "h2"], .alwaysHidden: ["z"]],
        agentKeys: ["p": "P", "q": "Q", "h1": "H1", "h2": "H2", "z": "Z"],
        anchors: agentAnchors, toggleKey: "T", positions: ["Q": 10, "T": 20, "P": 30]
    ) == ["Q", "T", "P", "HS", "H2", "H1", "AHS", "Z"], "MenuBarAgent: a draft becomes a right-to-left order and the toggle keeps its neighbors")
    let toggleKeys = ["a": "A", "s": "S", "x": "X"]
    check(MenuBarAgentLayout.order(
        draft: [.shown: ["s", "a", "x"]], agentKeys: toggleKeys, anchors: agentAnchors, toggleKey: "T",
        positions: ["A": 10, "T": 20, "S": 30, "HS": 40, "X": 50, "AHS": 60]
    ) == ["X", "A", "T", "S", "HS", "AHS"], "MenuBarAgent: an icon moved to Shown does not push the toggle past another icon")
    check(MenuBarAgentLayout.order(
        draft: [.shown: ["s", "a"], .hidden: ["x"]], agentKeys: toggleKeys, anchors: agentAnchors, toggleKey: "T",
        positions: ["X": 5, "A": 10, "T": 20, "S": 30, "HS": 40, "AHS": 60]
    ) == ["A", "T", "S", "HS", "X", "AHS"], "MenuBarAgent: the toggle stays in place when that icon goes back to Hidden")
    // 回归：应用布局时只给在场的图标编号，没在运行的应用因此换了位置甚至分区。
    let withAbsent = ["A": 10, "T": 20, "gone1": 25, "S": 30, "HS": 40, "gone2": 45, "X": 50, "gone3": 55, "gone4": 56, "Y": 58, "AHS": 60, "gone5": 70]
    func orderWithAbsent(_ draft: [MenuBarSection: [String]]) -> [String] {
        MenuBarAgentLayout.order(draft: draft, agentKeys: ["a": "A", "s": "S", "x": "X", "y": "Y"], anchors: agentAnchors, toggleKey: "T", positions: withAbsent)
    }
    check(orderWithAbsent([.shown: ["s", "a"], .hidden: ["y", "x"]]) == withAbsent.sorted { $0.value < $1.value }.map(\.key),
          "MenuBarAgent: an unchanged draft moves nothing")
    check(orderWithAbsent([.shown: ["s", "a"], .hidden: ["x", "y"]]) == ["A", "T", "gone1", "S", "HS", "gone2", "Y", "X", "gone3", "gone4", "AHS", "gone5"],
          "MenuBarAgent: apps that are not running follow the icon on their right")
    check(orderWithAbsent([.shown: ["s", "a"], .hidden: ["y"], .alwaysHidden: ["x"]]) == ["A", "T", "gone1", "S", "HS", "gone2", "gone3", "gone4", "Y", "AHS", "gone5", "X"],
          "MenuBarAgent: apps that are not running stay in their zone when that icon leaves it")
}

// Menu bar drags, strip sorting and room in the Shown zone
do {
    func layoutItem(_ name: String, x: CGFloat, width: CGFloat = 24, section: MenuBarSection, isOffscreen: Bool = false, isFixed: Bool = false, isCovered: Bool = false) -> MenuBarItemSnapshot {
        MenuBarItemSnapshot(
            windowID: 1, pid: 1, bundleIdentifier: name, ownerName: name, windowTitle: "",
            identity: MenuBarItemIdentity(ownerKey: name), frame: CGRect(x: x, y: 0, width: width, height: 24),
            isOffscreen: isOffscreen, isSystemImmovable: isFixed, currentSection: section, isCoveredByMenus: isCovered
        )
    }
    // Regression: on a full bar a pill covered half an icon, and the cut-off picture replaced the good one.
    let pillItem = layoutItem("p", x: 352, width: 55, section: .hidden)
    func pillCrop(_ pillX: CGFloat, width: CGFloat = 47.5) -> CGRect? {
        HostedIconCapturer.cropFrame(for: pillItem, layout: HostedMenuBarReader.BarLayout(
            slots: [CGRect(x: 352, y: 0, width: 55, height: 30), CGRect(x: 407, y: 0, width: 38, height: 30)],
            liveActivities: [CGRect(x: pillX, y: 1.5, width: width, height: 27)]
        ))
    }
    check(pillCrop(390) == nil, "Previews: an icon covered by a pill keeps its old picture")
    check(pillCrop(270, width: 200) == nil && pillCrop(300, width: 200) == nil, "Previews: an icon under a pill much wider than itself keeps its old picture")
    check(pillCrop(405) == CGRect(x: 352, y: 0, width: 53, height: 30), "Previews: a pill in an icon's margin is cut off")
    let toHidden = layoutItem("a", x: 1100, section: .hidden)
    let toAlways = layoutItem("b", x: 940, section: .alwaysHidden, isOffscreen: true)
    let folded = layoutItem("d", x: 1240, section: .alwaysHidden, isOffscreen: true)
    let new = layoutItem("e", x: 1100, section: .hidden)
    let relaunched = layoutItem("f", x: 1100, section: .hidden)
    var dragPreferences = BarTidyPreferences()
    dragPreferences.itemRules = [relaunched.id: .shown]
    let clock = layoutItem("clock", x: 1100, section: .shown, isFixed: true)
    let moved = [toHidden, toAlways, folded, new, relaunched, clock]
    let previous: [String: MenuBarSection] = [toHidden.id: .shown, toAlways.id: .hidden, folded.id: .alwaysHidden, clock.id: .shown]
    check(ManualMoves.rules(items: moved, previous: previous, preferences: dragPreferences) == [toHidden.id: .hidden, toAlways.id: .alwaysHidden, new.id: .hidden],
          "Drag: an icon dropped in another zone gets that zone as its rule")

    check(ManualMoves.drifted(
        previous: ["a": 100, "quitShown": 500, "HS": 600, "h": 700, "quitHidden": 800, "AHS": 900],
        current: ["a": 420, "quitShown": 500, "HS": 300, "h": 400, "quitHidden": 800, "AHS": 450],
        present: ["a", "h"],
        anchors: MenuBarAgentLayout.ZoneAnchors(hiddenSpacerKey: "HS", alwaysHiddenSpacerKey: "AHS")
    ) == ["quitShown": .shown, "quitHidden": .hidden], "Drag: icons of quit apps keep their zone after a drop")

    let keys = ["w", "marker", "a2", "s", "a1", "clock"]
    let names = ["w": "WeChat", "a2": "app 10", "a1": "App 2", "s": "Surge"]
    check(DraftSorter.sorted(keys, names: names, ascending: true) == ["a1", "marker", "a2", "s", "w", "clock"],
          "Sort: A to Z leaves fixed icons and the marker in place")
    check(DraftSorter.sorted(keys, names: names, ascending: false) == ["w", "marker", "s", "a2", "a1", "clock"],
          "Sort: Z to A leaves fixed icons and the marker in place")

    let shown = [layoutItem("a", x: 1200, section: .shown), layoutItem("b", x: 1224, section: .shown), layoutItem("w", x: 1248, width: 72, section: .shown)]
    let hidden = layoutItem("h", x: 1100, width: 48, section: .hidden)
    let toggle = CGRect(x: 1320, y: 0, width: 24, height: 24)
    check(ShownZoneRoom.remainingIcons(items: shown + [hidden], draftShown: shown.map(\.id), toggleFrame: toggle, leadingEdge: 1000) == 8,
          "Room: free width is counted in icons of typical width")
    check(ShownZoneRoom.remainingIcons(items: shown + [hidden], draftShown: shown.map(\.id) + [hidden.id], toggleFrame: toggle, leadingEdge: 1000) == 6,
          "Room: an icon added in the draft takes its own width")
    check(ShownZoneRoom.remainingIcons(items: shown, draftShown: shown.map(\.id), toggleFrame: toggle, leadingEdge: 1210) == 0,
          "Room: a full bar has no room")
    let always = layoutItem("z", x: 1000, width: 30, section: .alwaysHidden)
    check(ShownZoneRoom.hiddenZoneFits(items: shown + [hidden, always], toggleFrame: toggle, spacerWidth: 0, leadingEdge: 1122, zones: [.hidden, .alwaysHidden])
          && !ShownZoneRoom.hiddenZoneFits(items: shown + [hidden, always], toggleFrame: toggle, spacerWidth: 0, leadingEdge: 1123, zones: [.hidden, .alwaysHidden])
          && ShownZoneRoom.hiddenZoneFits(items: shown + [hidden, always], toggleFrame: toggle, spacerWidth: 0, leadingEdge: 1152),
          "Reveal: Always Hidden icons need room only when they are opened too")
    check(!ShownZoneRoom.hiddenZoneFits(items: shown + [hidden], toggleFrame: toggle, hiddenSpacerFrame: CGRect(x: -3800, y: 0, width: 4900, height: 24), spacerWidth: 0, leadingEdge: 1152),
          "Reveal: no room while Shown icons reach under the app menus")
    let dropped = layoutItem("s", x: 1240, section: .shown, isOffscreen: true)
    check(ShownZoneRoom.hiddenZoneFits(items: shown + [hidden], toggleFrame: toggle, spacerWidth: 0, leadingEdge: 1152), "Reveal: a zone that just fits opens in the bar")
    check(!ShownZoneRoom.hiddenZoneFits(items: shown + [hidden], toggleFrame: toggle, spacerWidth: 0, leadingEdge: 1153), "Reveal: a zone 1pt too wide does not fit")
    check(ShownZoneRoom.hiddenZoneFits(items: shown + [hidden], toggleFrame: toggle, spacerWidth: 22, leadingEdge: 1130)
          && !ShownZoneRoom.hiddenZoneFits(items: shown + [hidden], toggleFrame: toggle, spacerWidth: 22, leadingEdge: 1131),
          "Reveal: the opened spacer takes room too")
    check(!ShownZoneRoom.hiddenZoneFits(items: shown + [dropped], toggleFrame: toggle, spacerWidth: 0, leadingEdge: 0), "Reveal: no room once a Shown icon is dropped")
    check(ShownZoneRoom.hiddenZoneFits(items: [], toggleFrame: nil, spacerWidth: 0, leadingEdge: 1000), "Reveal: without a scan the zone opens in the bar")
    // Frames measured on macOS 26 right after a collapse and 0.13 s later.
    func spacers(always: CGRect, hidden: CGRect, open: Bool) -> SpacerGeometry {
        SpacerGeometry(
            screenBounds: CGRect(x: 0, y: 0, width: 1728, height: 1016), toggleFrame: CGRect(x: 1340, y: 0, width: 38, height: 30),
            hiddenSpacerFrame: hidden, alwaysHiddenSpacerFrame: always, isHiddenExpanded: open, isAlwaysHiddenExpanded: open
        )
    }
    func spacerFrame(_ x: CGFloat, _ width: CGFloat) -> CGRect { CGRect(x: x, y: 0, width: width, height: 30) }
    check(!SectionClassifier.hasSettled(spacers(always: spacerFrame(1184, 5016), hidden: spacerFrame(1318, 5016), open: false))
          && SectionClassifier.hasSettled(spacers(always: spacerFrame(-8804, 5016), hidden: spacerFrame(-3676, 5016), open: false)),
          "Settled: collapsed spacers that have not moved yet")
    check(!SectionClassifier.hasSettled(spacers(always: spacerFrame(-8804, 22), hidden: spacerFrame(-3676, 22), open: true))
          && SectionClassifier.hasSettled(spacers(always: spacerFrame(1184, 22), hidden: spacerFrame(1318, 22), open: true)),
          "Settled: opened spacers that have not moved yet")
    // macOS 26 moves the covered "d" in front of "e".
    let coveredZone = [layoutItem("d", x: 1205, section: .hidden, isOffscreen: true, isCovered: true),
                       layoutItem("e", x: 1243, section: .hidden), layoutItem("c", x: 1279, section: .hidden)]
    let settled = ["e", "d", "c"].map { layoutItem($0, x: 0, section: .hidden).id }
    check(LiveOrder.sorted(coveredZone, settledKeys: settled).map(\.ownerName) == ["e", "d", "c"], "Order: icons covered by menus keep their places")
    check(LiveOrder.sorted(Array(coveredZone.dropFirst()), settledKeys: settled.reversed()).map(\.ownerName) == ["e", "c"],
          "Order: visible icons go by their frames")
    let savedMode: (String) -> ExpandPresentationMode? = {
        (try? JSONDecoder().decode(BarTidyPreferences.self, from: Data($0.utf8)))?.expandMode
    }
    check(savedMode("{}") == .automatic && savedMode(#"{"expandMode":"inline"}"#) == .automatic, "Reveal: the old default becomes automatic")
    check(savedMode(#"{"expandMode":"popupBar"}"#) == .popupBar && savedMode(#"{"expandMode":"alwaysInline"}"#) == .inline,
          "Reveal: a mode chosen by hand is kept")
    var gapPreferences = BarTidyPreferences()
    gapPreferences.gaps = [MenuBarGap(width: 20, mark: .symbol, symbolName: "leaf.fill", color: .green)]
    gapPreferences.showsZoneDividers = true
    check((try? JSONDecoder().decode(BarTidyPreferences.self, from: JSONEncoder().encode(gapPreferences))) == gapPreferences,
          "Gap: width, mark, symbol and color survive saving")
    check((try? JSONDecoder().decode(BarTidyPreferences.self, from: Data("{}".utf8)))?.gaps == [], "Gap: older preferences have none")
    let gapItem = MenuBarItemSnapshot(
        windowID: 2, pid: 1, bundleIdentifier: nil, ownerName: "", windowTitle: "",
        identity: MenuBarItemIdentity(ownerKey: "bartidy.gap", hintTitle: gapPreferences.gaps[0].id),
        frame: CGRect(x: 1224, y: 0, width: 80, height: 24), isOffscreen: false, isSystemImmovable: false, currentSection: .shown
    )
    check(gapItem.isGap && gapItem.id == gapPreferences.gaps[0].persistenceKey && !shown[0].isGap, "Gap: told apart from icons")
    check(ShownZoneRoom.remainingIcons(items: [shown[0], gapItem], draftShown: [shown[0].id, gapItem.id], toggleFrame: nil, leadingEdge: 1080) == 5,
          "Gap: takes room without counting as a typical icon")
    let rightToLeft = ["clock", "a", "HS", "h1", "h2", "AHS"]
    let out = MenuBarAgentLayout.order(rightToLeft, placing: "h2", leftOf: false, "HS")
    check(out == ["clock", "a", "h2", "HS", "h1", "AHS"] && out.flatMap { MenuBarAgentLayout.order($0, placing: "h2", leftOf: true, "h1") } == rightToLeft
          && MenuBarAgentLayout.order(rightToLeft, placing: "h1", leftOf: true, "gone") == nil,
          "Reveal: a single icon leaves its zone and goes back to its place")
    let statusWindows = [(1, 0, 20), (2, 20, 30), (3, 50, 5000)].map { id, x, width in
        StatusWindowMover.StatusWindow(id: CGWindowID(id), pid: 1, frame: CGRect(x: x - 3000, y: 0, width: width, height: 24))
    }
    check(StatusWindowMover.neighbor(of: statusWindows[1], on: .right, in: statusWindows)?.id == 3
          && StatusWindowMover.neighbor(of: statusWindows[1], on: .left, in: statusWindows)?.id == 1
          && StatusWindowMover.neighbor(of: statusWindows[2], on: .right, in: statusWindows) == nil,
          "Reveal: an offscreen icon's neighbors are found")
    let shortcut = GlobalShortcut(keyCode: 11, modifiers: [.command, .control, .shift], character: "b")
    check(shortcut.displayName == "⌃⇧⌘B" && GlobalShortcut(keyCode: 49, modifiers: .option, character: " ").displayName == "⌥Space"
          && GlobalShortcut(keyCode: 96, modifiers: [], character: "\u{F708}").displayName == "F5", "Shortcut: shown like in menus")
    check(shortcut.isUsable && GlobalShortcut(keyCode: 96, modifiers: [], character: "").isUsable
          && !GlobalShortcut(keyCode: 11, modifiers: .shift, character: "b").isUsable && !GlobalShortcut(keyCode: 49, modifiers: [], character: " ").isUsable,
          "Shortcut: keys needed for typing are refused")
    var shortcutPreferences = BarTidyPreferences()
    shortcutPreferences.toggleShortcut = shortcut
    check((try? JSONDecoder().decode(BarTidyPreferences.self, from: JSONEncoder().encode(shortcutPreferences))) == shortcutPreferences
          && (try? JSONDecoder().decode(BarTidyPreferences.self, from: Data("{}".utf8)))?.toggleShortcut == nil,
          "Shortcut: survives saving, and older preferences have none")
    check((try? JSONDecoder().decode(BarTidyPreferences.self, from: Data("{}".utf8)))?.expandsWhileDragging == true,
          "Drag: older preferences reveal the zones by default")
}

do {
    check([14, 15, 16, 26].allSatisfy { MenuBarSystem(majorVersion: $0) == .window } && [27, 28].allSatisfy { MenuBarSystem(majorVersion: $0) == .hosted },
          "Menu bar system: icons are hosted from macOS 27 on")
    check([14, 15].allSatisfy { version in
        let traits = WindowMenuBarTraits(majorVersion: version)
        return !traits.controlCenterOwnsWindows && traits.capturesHiddenIcons && !traits.makesRoomBeforeRelease
    }, "Menu bar system: macOS 14 and 15 have none of the macOS 26 traits")
    check([16, 26].allSatisfy { version in
        let traits = WindowMenuBarTraits(majorVersion: version)
        return traits.controlCenterOwnsWindows && !traits.capturesHiddenIcons && traits.makesRoomBeforeRelease
    }, "Menu bar system: macOS 26 is recognized, also when it is reported as 16")
}

do {
    var values: [Int?] = []
    Task { @MainActor in
        values.append(try? await Deadline.run(seconds: 5) { 7 })
        values.append(try? await Deadline.run(seconds: 0.05) {
            await withUnsafeContinuation { (_: UnsafeContinuation<Int, Never>) in }
        })
    }
    let giveUp = Date().addingTimeInterval(3)
    while values.count < 2, Date() < giveUp {
        RunLoop.main.run(until: Date().addingTimeInterval(0.01))
    }
    check(values.count == 2 && values[0] == 7, "Deadline: returns the result of work that finishes in time")
    check(values.count == 2 && values[1] == nil, "Deadline: gives up on work that never finishes")
}

print("Summary: \(passed) passed, \(failed) failed.")
exit(failed == 0 ? 0 : 1)
