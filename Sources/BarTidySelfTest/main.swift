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

    let leakedHidden = MenuBarItemSnapshot(
        windowID: 6002, pid: 8002, bundleIdentifier: "com.example.hiddenapp",
        ownerName: "HiddenApp", windowTitle: "", identity: hiddenId,
        frame: CGRect(x: 1106, y: 0, width: 36, height: 24),
        isOffscreen: false, isSystemImmovable: false, currentSection: .shown
    )
    let leakPlan = engine.planActions(items: [leakedHidden], preferences: prefs, geometry: collapsedGeo, rescueOnly: true)
    check(leakPlan.actions.count == 1 && leakPlan.actions.first?.destination == .hidden,
          "Background rescueOnly puts a relaunched Hidden item back if it landed on Shown")
    check(!leakPlan.needsTemporaryExpand, "Rehiding a leaked Hidden item does not expand the bar")
    check(HostedMenuBarMetrics.refreshedToggleReplicas(previous: [CGRect(x: 10, y: 0, width: 36, height: 24)], latest: []).isEmpty,
          "An empty toggle replica scan drops stale hover frames")
    check(!IconWatchProbePolicy.shouldEvaluate(launchedAt: Date(timeIntervalSince1970: 100), now: Date(timeIntervalSince1970: 103)),
          "Watch comparisons wait out the startup settle window")
    check(!IconWatchProbePolicy.shouldRevealMismatch(previousMismatch: false, currentlyMatchesBaseline: false),
          "A single mismatch waits for one confirming sample")
    check(IconWatchProbePolicy.shouldRevealMismatch(previousMismatch: true, currentlyMatchesBaseline: false),
          "A second consecutive mismatch may reveal the watched icon")
    check(!IconWatchHiddenSamplePolicy.needsTemporaryReveal(isOffscreen: true, section: .hidden, hasLiveGlyph: false),
          "Periodic sampling never reveals a concealed icon with missing pixels")
    check(IconWatchHiddenSamplePolicy.needsTemporaryReveal(isOffscreen: true, section: .hidden, hasLiveGlyph: false, manualBaseline: true),
          "Manual baseline recording may temporarily show a concealed icon")
    check(!IconWatchHiddenSamplePolicy.needsTemporaryReveal(isOffscreen: false, section: .shown, hasLiveGlyph: false),
          "A shown watched icon is not moved just to sample it")
    check(!IconWatchHiddenSamplePolicy.needsTemporaryReveal(isOffscreen: true, section: .hidden, hasLiveGlyph: true),
          "A concealed watched icon with a live crop is not revealed for sampling")
}

do {
    var menu = MenuInteraction(pid: 42, key: "fixture", now: 0)
    let screens = [CGRect(x: -1920, y: 0, width: 1920, height: 1080),
                   CGRect(x: 0, y: 0, width: 1512, height: 982)]
    let left = CGRect(x: -380, y: 0, width: 32, height: 30)
    let main = CGRect(x: 1130, y: 0, width: 32, height: 33)
    let point = CGPoint(x: -370, y: 15)
    menu.refreshReplicas([main, left], screens: screens, now: 0)
    let started = menu.generation
    menu.refreshReplicas([main], screens: screens, now: 1.4)
    menu.clicked(at: point, now: 1.4)
    check(menu.isActive(menuVisible: false, now: 1.6),
          "A missing left replica is kept for two seconds so a left-screen click still renews protection")
    check(menu.needsRevealAfterRestore(started: started, observedPID: 42, section: .hidden),
          "A second click during restore requires the same target to be shown again")
    check(menu.needsRevealAfterRestore(started: started, observedPID: nil, section: nil),
          "A missing post-write sample still requires the same target to be shown again")
    check(!menu.needsRevealAfterRestore(started: started, observedPID: 43, section: .hidden),
          "A replacement process does not inherit the previous restore compensation")
    check(!menu.needsRevealAfterRestore(started: started, observedPID: 42, section: .shown),
          "Restore compensation is skipped when the target is already shown")
    let renewed = menu.generation
    menu.refreshReplicas([main], screens: screens, now: 4)
    menu.clicked(at: point, now: 4)
    check(menu.generation == renewed,
          "A left replica older than two seconds is not reused")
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
        // A remote older than the local build stays "up to date" and keeps the CURRENT version,
        // so the UI must read the displayed version from the bundle, never from `latest`.
        if let older = try? UpdateChecker.parseRelease(data: """
        {
          "tag_name": "v0.2.6",
          "html_url": "https://github.com/nslogname/BarTidy/releases/tag/v0.2.6",
          "body": "",
          "assets": []
        }
        """.data(using: .utf8)!) {
            if case .upToDate(let current, let latest) = UpdateChecker.evaluate(currentVersion: "0.2.7", release: older) {
                check(current.description == "0.2.7", "UpToDate keeps the current version when the remote release is older")
                check(latest.description == "0.2.6", "UpToDate still reports the remote version separately")
            } else {
                check(false, "UpToDate keeps the current version when the remote release is older")
            }
        } else {
            check(false, "UpdateChecker parsed older-release JSON")
        }

        check(UpdateChecker.displayVersion(shortVersion: "0.2.7", buildNumber: "24") == "0.2.7 (24)", "displayVersion combines marketing version and build number")
        check(UpdateChecker.displayVersion(shortVersion: "0.2.7", buildNumber: "") == "0.2.7", "displayVersion omits an empty build number")
        check(UpdateChecker.displayVersion(shortVersion: "", buildNumber: "24") == "24", "displayVersion falls back to the build number when the version is empty")
        check(UpdateChecker.displayVersion(shortVersion: " 0.2.7 ", buildNumber: " 24 ") == "0.2.7 (24)", "displayVersion trims whitespace from both parts")
        check(UpdateChecker.displayVersion(shortVersion: "0.2.7 (24)", buildNumber: "24") == "0.2.7 (24)", "displayVersion does not duplicate an embedded build number")
        check(!UpdateChecker.currentAppVersion.isEmpty, "currentAppVersion reads a version from the bundle Info.plist")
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

// 18c. Regression: an empty crop (folded or undrawn hosted item) must not count as a captured icon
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
    check(!IconCaptureEngine.hasVisiblePixels(rgbaImage(alphaAt: nil)), "A fully transparent crop has no visible pixels")
    check(IconCaptureEngine.hasVisiblePixels(rgbaImage(alphaAt: 9)), "A crop with one opaque pixel is visible")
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

    let idA = HostedMenuBarReader.syntheticWindowID(pid: 4242, persistenceKey: "com.example.app#0")
    check(idA == HostedMenuBarReader.syntheticWindowID(pid: 4242, persistenceKey: "com.example.app#0")
          && idA != HostedMenuBarReader.syntheticWindowID(pid: 4243, persistenceKey: "com.example.app#0"),
          "Hosted: synthetic window IDs are stable per item and distinct per instance")
    check(HostedMenuBarReader.isSynthetic(idA) && !HostedMenuBarReader.isSynthetic(2002),
          "Hosted: synthetic window IDs never look like real WindowServer IDs")

    // macOS 26: Control Center-hosted windows are attributed to the AX item they draw, nearest center first.
    let tahoeItems = [CGRect(x: 1000, y: 0, width: 24, height: 24), CGRect(x: 1024, y: 0, width: 30, height: 24), CGRect(x: -600, y: 0, width: 22, height: 24)]
    check(HostedMenuBarReader.indexOfItem(drawnBy: CGRect(x: 1023, y: 0, width: 32, height: 24), in: tahoeItems) == 1,
          "Tahoe: a window bleeding into its neighbor still matches its own item")
    check(HostedMenuBarReader.indexOfItem(drawnBy: CGRect(x: -600, y: 0, width: 22, height: 24), in: tahoeItems) == 2,
          "Tahoe: offscreen hidden windows match their offscreen items")
    check(HostedMenuBarReader.indexOfItem(drawnBy: CGRect(x: 1200, y: 0, width: 22, height: 24), in: tahoeItems) == nil,
          "Tahoe: windows without an item stay unresolved")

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
    let namedPositions = [
        "status:orca-menu-bar::Item-0": 62,
        "status:Orca::Item-0": 501,
        "status:Google Chrome::Item-0": 176
    ]
    check(MenuBarAgentLayout.statusKeys(
        matching: MenuBarAgentLayout.identityAliases(bundleID: "com.stablyai.orca.menu-bar", ownerName: "Orca Menu Bar"),
        in: namedPositions
    ) == ["status:orca-menu-bar::Item-0"],
          "MenuBarAgent: Orca Menu Bar matches its slug key when the bundle ID is absent")
    check(MenuBarAgentLayout.statusKeys(
        matching: MenuBarAgentLayout.identityAliases(bundleID: "com.google.Chrome", ownerName: "Google Chrome"),
        in: namedPositions
    ) == ["status:Google Chrome::Item-0"],
          "MenuBarAgent: Chrome matches its app-name key when the bundle ID is absent")
    let agentAnchors = MenuBarAgentLayout.ZoneAnchors(hiddenSpacerKey: "HS", alwaysHiddenSpacerKey: "AHS")
    check(MenuBarAgentLayout.order(moving: ["a": .hidden, "x": .shown, "y": .alwaysHidden], in: ["clock", "a", "HS", "x", "AHS", "y", "z"], anchors: agentAnchors)
          == ["clock", "x", "HS", "a", "AHS", "y", "z"],
          "MenuBarAgent: zone moves land next to the spacer they cross")
    check(MenuBarAgentLayout.order(
            moving: ["wechat": .hidden],
            in: ["toggle", "HS", "status:com.bartidy.app::BarTidy.HiddenFill.narrow", "wechat", "AHS"],
            anchors: agentAnchors
          ) == ["toggle", "HS", "status:com.bartidy.app::BarTidy.HiddenFill.narrow", "wechat", "AHS"],
          "MenuBarAgent: a Hidden move lands left of overflow fillers")
    check(MenuBarAgentLayout.order(
        draft: [.shown: ["p", "q"], .hidden: ["h1", "h2"], .alwaysHidden: ["z"]],
        agentKeys: ["p": "P", "q": "Q", "h1": "H1", "h2": "H2", "z": "Z"],
        anchors: agentAnchors, toggleKey: "T", positions: ["Q": 10, "T": 20, "P": 30]
    ) == ["Q", "T", "P", "HS", "H2", "H1", "AHS", "Z"], "MenuBarAgent: a draft becomes a right-to-left order and the toggle keeps its neighbors")
    check(MenuBarAgentLayout.missingAnchorPositions(
        anchors: agentAnchors, toggleKey: "T", positions: ["T": 561, "AHS": 597, "WeChat": 247]
    ) == ["HS": 581], "MenuBarAgent: a missing Hidden spacer is placed between the toggle and Always Hidden spacer")
    check(MenuBarAgentLayout.missingAnchorPositions(
        anchors: agentAnchors, toggleKey: "T", positions: ["T": 561, "HS": 579, "AHS": 597]
    ).isEmpty, "MenuBarAgent: existing spacer positions are left unchanged")
    check(MenuBarAgentLayout.section(ofPosition: 660, positions: ["HS": 644, "WeChat": 660], anchors: agentAnchors) == .hidden,
          "MenuBarAgent: an item left of the Hidden spacer stays hidden")
    check(MenuBarAgentLayout.section(ofPosition: 660, positions: ["HS": 668, "WeChat": 660], anchors: agentAnchors) == .shown,
          "MenuBarAgent: if the Hidden spacer jumps past an item, that item is Shown again")
}

func paddedGlyph(height: Int, top: Int, red: UInt8, badge: Bool = false) -> CGImage? {
    let width = 32
    let count = width * height * 4
    let pixels = UnsafeMutablePointer<UInt8>.allocate(capacity: count)
    pixels.initialize(repeating: 0, count: count)
    defer { pixels.deallocate() }
    for y in 0..<height {
        for x in 0..<width {
            let dx = x - 14
            let dy = y - (top + 8)
            let offset = (y * width + x) * 4
            if dx * dx + dy * dy <= 64 {
                pixels[offset] = red
                pixels[offset + 1] = 20
                pixels[offset + 2] = 20
                pixels[offset + 3] = 255
            }
            if badge {
                let bx = x - 24
                let by = y - top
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

func solidImage(red: UInt8, green: UInt8, blue: UInt8) -> CGImage? {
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

check(IconWatchDuration.clamp(1) == 10, "Icon watch duration clamps up to 10 seconds")
check(IconWatchDuration.clamp(600) == 600, "Icon watch duration keeps tens of minutes")
check(IconWatchDuration.clamp(10_000) == 3_600, "Icon watch duration clamps down to 60 minutes")

if let decoded = try? JSONDecoder().decode(BarTidyPreferences.self, from: Data("{}".utf8)) {
    check(decoded.watchedItemKeys.isEmpty, "Missing watch keys decode as empty")
    check(decoded.iconWatchShowMode == .timed, "Missing watch mode defaults to timed")
    check(decoded.iconWatchDurationSeconds == IconWatchDuration.defaultSeconds, "Missing watch duration defaults to 30 seconds")
} else {
    check(false, "Empty preferences JSON still decodes")
}

if let baseline = solidImage(red: 20, green: 20, blue: 20),
   let same = solidImage(red: 20, green: 20, blue: 20),
   let changed = solidImage(red: 220, green: 40, blue: 40) {
    check(IconImageComparator.matches(baseline, same), "Identical watched glyphs match")
    check(!IconImageComparator.matches(baseline, changed), "Changed watched glyphs do not match")
    if let shortBar = paddedGlyph(height: 30, top: 7, red: 20),
       let tallBar = paddedGlyph(height: 33, top: 10, red: 20),
       let tallBadge = paddedGlyph(height: 33, top: 10, red: 20, badge: true) {
        check(IconImageComparator.matches(shortBar, tallBar),
              "The same glyph still matches across 30pt and 33pt menu-bar crops")
        check(!IconImageComparator.matches(shortBar, tallBadge),
              "A badge on a taller menu-bar crop still counts as a change")
    } else {
        check(false, "Padded watched glyphs were created")
    }
    check(IconWatchObservation.matchesBaseline(liveImage: baseline, baselineImage: baseline, liveSignal: "10", baselineSignal: "3") == false,
          "A changed pid title overrides a crop that still looks like the baseline")
} else {
    check(false, "Solid test glyphs were created")
}

if let baseline = solidImage(red: 20, green: 20, blue: 20),
   let copy = IconImageComparator.ownedBitmapCopy(baseline),
   let changed = solidImage(red: 220, green: 40, blue: 40),
   let changedCopy = IconImageComparator.ownedBitmapCopy(changed) {
    check(IconImageComparator.matches(baseline, copy), "An owned copy of a capture still matches its source")
    check(!IconImageComparator.matches(copy, changedCopy), "Comparing owned copies still detects a changed glyph")
} else {
    check(false, "Owned bitmap copies were created")
}

let keyRuleAnchors = MenuBarAgentLayout.ZoneAnchors(hiddenSpacerKey: "H", alwaysHiddenSpacerKey: "A")
let keyRulePositions = ["T": 10, "H": 13, "A": 17, "stale": 12, "live": 20]
check(MenuBarAgentLayout.agentKey(forRule: .shown, itemIndex: 0,
      keys: ["stale", "live"], positions: keyRulePositions, anchors: keyRuleAnchors) == "live",
      "A folded rule follows the matching key trapped outside its destination zone")
check(MenuBarAgentLayout.agentKey(forRule: .shown, itemIndex: 0,
      keys: ["stale"], positions: keyRulePositions, anchors: keyRuleAnchors) == "stale",
      "A rule with no contradicting key keeps the indexed key")

do {
    let started = Date(timeIntervalSince1970: 1_700_000_000)
    let timed = IconWatchRevealSession(
        itemKey: "com.tencent.xinWeChat#0",
        previousSection: .hidden,
        previousRule: .hidden,
        startedAt: started,
        expiresAt: started.addingTimeInterval(30)
    )
    check(!timed.shouldEnd(now: started.addingTimeInterval(10), currentlyMatchesBaseline: false, mode: .timed),
          "Timed reveal stays up before expiry while the icon still differs")
    check(timed.shouldEnd(now: started.addingTimeInterval(30), currentlyMatchesBaseline: false, mode: .timed),
          "Timed reveal ends at the configured duration")
    let always = IconWatchRevealSession(
        itemKey: "com.tencent.xinWeChat#0",
        previousSection: .hidden,
        previousRule: .hidden,
        startedAt: started,
        expiresAt: nil
    )
    check(!always.shouldEnd(now: started.addingTimeInterval(3_600), currentlyMatchesBaseline: false, mode: .always),
          "Always-show stays revealed while the icon still differs")
    check(always.shouldEnd(now: started.addingTimeInterval(3_600), currentlyMatchesBaseline: true, mode: .always),
          "Always-show ends after the icon matches the baseline again")
    check(always.shouldRestorePreviousZone(currentRule: .hidden), "Reveal restores the previous zone when the rule is unchanged")
    check(!always.shouldRestorePreviousZone(currentRule: .shown), "Reveal leaves the item if the owner changed its layout rule")
    let wechatSlot = HostedMenuBarReader.HostedSlot(
        pid: 3301,
        frame: CGRect(x: -1609, y: 0, width: 54, height: 30),
        barFrame: CGRect(x: -1920, y: 0, width: 1920, height: 30),
        identifier: "",
        role: "AXButton",
        title: " 10"
    )
    let wechat2Slot = HostedMenuBarReader.HostedSlot(
        pid: 3302,
        frame: CGRect(x: -158, y: 0, width: 52, height: 30),
        barFrame: CGRect(x: -1920, y: 0, width: 1920, height: 30),
        identifier: "",
        role: "AXButton",
        title: " 1"
    )
    let namedOnlySlot = HostedMenuBarReader.HostedSlot(
        pid: 3301,
        frame: CGRect(x: 854, y: 0, width: 54, height: 33),
        barFrame: CGRect(x: 0, y: 0, width: 1512, height: 33),
        identifier: "",
        role: "AXApplication",
        title: "微信"
    )
    let watchedFrames = HostedMenuBarReader.frames(forPID: 3301, itemIndex: 0, slots: [wechatSlot, wechat2Slot])
    check(watchedFrames.map(\.frame) == [wechatSlot.frame],
          "Hidden watch capture matches the owning pid, not a lookalike icon")
    check(HostedMenuBarReader.frames(forPID: 3302, itemIndex: 0, slots: [wechatSlot, wechat2Slot]).map(\.frame) == [wechat2Slot.frame],
          "The sibling WeChat slot stays bound to its own pid")
    check(HostedMenuBarReader.signal(forPID: 3301, itemIndex: 0, slots: [wechatSlot, wechat2Slot, namedOnlySlot]) == "10",
          "Hidden watch title follows the watched pid, not the lookalike WeChat")
    check(HostedMenuBarReader.signal(forPID: 3302, itemIndex: 0, slots: [wechatSlot, wechat2Slot, namedOnlySlot]) == "1",
          "The sibling WeChat title stays bound to its own pid")
    check(HostedMenuBarReader.signal(forPID: 3301, itemIndex: 0, slots: [namedOnlySlot]) == nil,
          "An app-name wrapper is not treated as a drawn badge")
    check(IconWatchObservation.matchesBaseline(liveImage: nil, baselineImage: nil, liveSignal: "10", baselineSignal: "3") == false,
          "A folded icon can mismatch from its pid title when no crop is available")
    check(HostedMenuBarMetrics.collapsedSpacerLength(screenWidths: [1512, 1920, 1080], padding: 32) == 472,
          "Collapsed spacer stays under half the narrowest display")
    check(HostedMenuBarMetrics.collapsedSpacerLength(screenWidths: [1512, 1920, 1080], padding: 32) + 32
            <= (1080 / 2) - HostedMenuBarMetrics.hostedHalfWidthClearance,
          "Collapsed spacer slot stays clear of half the narrowest display")
    check(HostedMenuBarMetrics.overflowFillLengths(screenWidths: [1512, 1920, 1080], padding: 32) == [688, 892],
          "Wider displays get their own near-half overflow spacers")
    check((HostedMenuBarMetrics.narrowOverflowFillLength(screenWidths: [1512, 1920, 1080], padding: 32) ?? 0) + 32
            <= (1080 / 2) - HostedMenuBarMetrics.hostedHalfWidthClearance,
          "Narrow overflow fill survives on the narrowest display")
    check(HostedMenuBarMetrics.isToggleReplicaWidth(54),
          "A padded toggle replica is still treated as the hover target")
    check(!HostedMenuBarMetrics.isToggleReplicaWidth(500),
          "A collapsed spacer is not treated as the toggle")
    check(SectionClassifier.isOffscreen(frame: CGRect(x: -158, y: 0, width: 24, height: 24), screenBounds: screenBounds),
          "A landscape item is off the main screen bounds")
    check(!SectionClassifier.isOffscreen(frame: CGRect(x: -158, y: 0, width: 24, height: 24), onScreen: CGRect(x: -1920, y: 0, width: 1920, height: 1080)),
          "The same landscape item is on its own display")
    check(HostedMenuBarReader.isVisibleInMenuBar(CGRect(x: 80, y: -982, width: 24, height: 24), barFrame: CGRect(x: 0, y: -982, width: 1512, height: 33)),
          "A stacked display slot is kept when it belongs to its own bar")
    check(!HostedMenuBarReader.isVisibleInMenuBar(CGRect(x: 80, y: -982, width: 24, height: 24), barFrame: CGRect(x: 0, y: 0, width: 1512, height: 33)),
          "A stacked display slot is not mixed into the primary bar")
    check(MenuBarAgentLayout.overflowFillAnchorPositions(
            fillKeys: ["fill-a"],
            hiddenSpacerPosition: 581,
            alwaysHiddenSpacerPosition: 597,
            existing: ["fill-a": 567]
          )["fill-a"] == 582,
          "Overflow fillers move to the hidden side of HiddenSpacer")
    let pinnedFillers = MenuBarAgentLayout.positionsPinningHiddenFillers(
        fillKeys: ["status:com.bartidy.app::BarTidy.HiddenFill.narrow"],
        anchors: MenuBarAgentLayout.ZoneAnchors(hiddenSpacerKey: "HS", alwaysHiddenSpacerKey: "AHS"),
        positions: ["HS": 581, "wechat": 582, "status:com.bartidy.app::BarTidy.HiddenFill.narrow": 584, "AHS": 597]
    )
    check(pinnedFillers["status:com.bartidy.app::BarTidy.HiddenFill.narrow"] == 582,
          "Overflow fillers stay immediately left of HiddenSpacer")
    check(pinnedFillers["wechat"] == 583,
          "A Hidden item between the spacer and the filler is pushed further left")
    check(IconWatchObservation.matchesBaseline(liveImage: nil, baselineImage: nil, liveSignal: "3", baselineSignal: "3") == true,
          "A folded icon matches when its pid title is unchanged")
    check(IconWatchObservation.matchesBaseline(liveImage: nil, baselineImage: nil, liveSignal: "10", baselineSignal: nil) == nil,
          "A folded icon stays undecided until a baseline title or crop exists")
    check(IconWatchRevealGate.shouldStartReveal(currentlyMatchesBaseline: false, suppressedUntilMatch: false, mode: .timed),
          "Timed reveal starts for a new mismatch")
    check(!IconWatchRevealGate.shouldStartReveal(currentlyMatchesBaseline: false, suppressedUntilMatch: true, mode: .timed),
          "Timed reveal does not immediately restart for the same mismatch")
    check(IconWatchRevealGate.shouldStartReveal(currentlyMatchesBaseline: false, suppressedUntilMatch: true, mode: .always),
          "Always-show still reveals a suppressed timed mismatch")
    check(IconWatchRevealGate.shouldSuppressUntilMatch(mode: .timed, currentlyMatchesBaseline: false),
          "Timed expiry while still changed waits for the baseline to match again")
    check(!IconWatchRevealGate.shouldSuppressUntilMatch(mode: .always, currentlyMatchesBaseline: false),
          "Always-show does not suppress a still-changed icon")
}

do {
    let engine = ReconcilerEngine()
    var prefs = BarTidyPreferences()
    prefs.itemRules["com.tencent.xinWeChat#0"] = .hidden
    let wechat = MenuBarItemSnapshot(
        windowID: 8801, pid: 3301, bundleIdentifier: "com.tencent.xinWeChat", ownerName: "WeChat", windowTitle: "",
        identity: MenuBarItemIdentity(ownerKey: "com.tencent.xinWeChat"),
        frame: CGRect(x: -4100, y: 0, width: 22, height: 24),
        isOffscreen: true, isSystemImmovable: false, currentSection: .hidden
    )
    _ = engine.planActions(items: [wechat], preferences: prefs, geometry: collapsedGeo, rescueOnly: true)
    let plan = engine.planActions(
        items: [wechat],
        preferences: prefs,
        geometry: collapsedGeo,
        rescueOnly: true,
        revealedItemKeys: ["com.tencent.xinWeChat#0"]
    )
    check(plan.actions.count == 1 && plan.actions.first?.destination == .shown,
          "A revealed watched item is rescued onto the shown menu bar")
}

print("Summary: \(passed) passed, \(failed) failed.")
exit(failed == 0 ? 0 : 1)
