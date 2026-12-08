import Foundation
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
    } else {
        check(false, "Legacy preferences.json decoded cleanly")
    }
}

// 11. UpdateChecker SemVer & GitHub Releases JSON parsing tests
do {
    check(SemVer("v0.1.1")! > SemVer("0.1.0")!, "SemVer detects patch bump (v0.1.1 > 0.1.0)")
    check(SemVer("0.2.0")! > SemVer("0.1.9")!, "SemVer detects minor bump (0.2.0 > 0.1.9)")
    check(SemVer("1.0.0")! > SemVer("1.0.0-beta.1")!, "SemVer ranks stable release higher than prerelease")
    check(SemVer("not-a-version") == nil, "SemVer rejects invalid version strings")

    let sampleJSON = """
    {
      "tag_name": "v0.2.0",
      "html_url": "https://github.com/nslogname/BarTidy/releases/tag/v0.2.0",
      "body": "Added built-in update checker.",
      "published_at": "2026-12-04T02:00:00Z",
      "assets": [
        {"name": "SHA256SUMS.txt", "browser_download_url": "https://example.com/SHA256SUMS.txt"},
        {"name": "BarTidy-0.2.0-macos-universal.dmg", "browser_download_url": "https://example.com/BarTidy-0.2.0-macos-universal.dmg"}
      ]
    }
    """.data(using: .utf8)!
    if let release = try? UpdateChecker.parseRelease(data: sampleJSON) {
        check(release.version == SemVer("0.2.0"), "UpdateChecker parses tag_name into SemVer")
        check(release.dmgDownloadURL?.lastPathComponent == "BarTidy-0.2.0-macos-universal.dmg", "UpdateChecker locates .dmg asset URL")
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
    } else {
        check(false, "UpdateChecker parsed valid GitHub release JSON")
    }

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

print("Summary: \(passed) passed, \(failed) failed.")
exit(failed == 0 ? 0 : 1)
