import Foundation
import AppKit
import BarTidyCore

/// Manages BarTidy's sentinel NSStatusItems with seamless Bartender-style visuals:
/// - `toggleItem`: solid three dots (•••) when collapsed, hollow three circles (○○○) when expanded;
///   can be freely Cmd+Dragged anywhere in the Shown section (e.g. next to Wi-Fi).
/// - `hiddenSpacerItem`: 5000pt when collapsed (pushes Hidden items offscreen), 0pt (invisible, zero gap)
///   when expanded so hidden items sit flush next to the leftmost Shown item.
/// - `alwaysHiddenSpacerItem`: optional 3rd-zone barrier.
@MainActor
public final class StatusBarController: NSObject {
    public static let collapsedSpacerLength: CGFloat = 5_000
    public static let expandedSpacerLength: CGFloat = 6
    /// macOS 27 only: remove the hidden spacer while expanded. Set `removeHiddenSpacerWhenExpanded` to NO to disable.
    static let removesHiddenSpacerWhenExpanded: Bool = {
        UserDefaults.standard.object(forKey: "removeHiddenSpacerWhenExpanded") as? Bool ?? true
    }()
    public static let movingAnchorSpacerLength: CGFloat = 12
    /// Toggle content width: the ~17pt dot row keeps ~2.4pt per side, matching system items like Wi-Fi.
    /// macOS adds the system status item spacing on top of this, just as for every other item.
    public static let toggleLength: CGFloat = 22
    /// Clearance below the hosted menu bar's width limit for a single item (half the screen width on macOS 27).
    public static let hostedSpacerLimitMargin: CGFloat = 8
    /// Measured on macOS 27.3: with the notch ending at 956.5, icons stay in the bar down to x = 1002 and fold at 998.
    private static let hostedOverflowMargin: CGFloat = 44
    /// Assumed per-item selection padding when it cannot be measured (the toggle itself is folded away).
    public static let fallbackHostedItemPadding: CGFloat = 32

    /// Time MenuBarAgent gets to lay out one spacer change before the next.
    private static let spacerLayoutDelay: TimeInterval = 0.02
    /// How often to look for a new spacer in the bar before going on without it.
    private nonisolated static let spacerLayoutAttempts = 8

    public static let toggleAutosaveName = "BarTidy.Toggle"
    public static let hiddenSpacerAutosaveName = "BarTidy.HiddenSpacer"
    public static let alwaysHiddenSpacerAutosaveName = "BarTidy.AlwaysHiddenSpacer"
    /// Autosave names of the fill spacers, by the name of the zone spacer each one follows.
    private static let fillSpacerAutosaveNames = [
        hiddenSpacerAutosaveName: "BarTidy.FillSpacer",
        alwaysHiddenSpacerAutosaveName: "BarTidy.AlwaysHiddenFillSpacer"
    ]

    private let statusBar = NSStatusBar.system
    private var toggleItem: NSStatusItem!
    private var hiddenSpacerItem: NSStatusItem!
    private var alwaysHiddenSpacerItem: NSStatusItem?
    /// macOS 27: second barriers left of the zone spacers, by the zone spacer's autosave name. Only in the bar while needed.
    private var fillSpacerItems: [String: NSStatusItem] = [:]
    /// macOS 27: length of the hidden zone's fill spacer while that zone opens or closes; nil when none is needed.
    private var fillGuardLength: CGFloat?
    /// Bar width that spacer takes.
    private var fillGuardWidth: CGFloat = 0
    /// How much narrower the always-hidden spacer is while only the Hidden zone is open. Without that room, the « button
    /// flashes when the zone closes.
    private var alwaysHiddenSpareWidth: CGFloat = 0
    private var gapItems: [String: NSStatusItem] = [:]
    private var showsZoneDividers = false

    private var hoverMonitorTimer: Timer?
    private var isMovingAnchorActive: Bool = false

    public private(set) var isHiddenExpanded: Bool = false
    public private(set) var isAlwaysHiddenExpanded: Bool = false
    /// The Popup Bar counts as expanded for the toggle icon, though the spacers stay collapsed.
    private var isPopupBarShown = false

    public var onToggleClick: ((_ includeAlwaysHidden: Bool) -> Void)?
    public var onRightClickMenu: ((_ sender: NSStatusBarButton) -> Void)?
    public var onHoverEnter: (() -> Void)?
    /// macOS 27+: called before the hidden spacer goes back into the bar at its saved position.
    public var onHiddenSpacerWillReturn: (() -> Void)?
    /// macOS 27+: called before a fill spacer goes into the bar, with the key of the zone spacer it follows.
    /// Returns whether it has a saved position to go to.
    public var onFillSpacerWillAppear: ((_ spacerKey: String) -> Bool)?

    public override init() {
        super.init()
    }

    public func setup(alwaysHiddenEnabled: Bool, hoverEnabled: Bool, showsZoneDividers: Bool, language: AppLanguage = .system) {
        self.showsZoneDividers = showsZoneDividers
        if #available(macOS 27, *) {
            MenuBarAgentLayout.adoptOwnPositions(item: Self.hiddenSpacerAutosaveName)
        }
        let toggle = statusBar.statusItem(withLength: Self.toggleLength)
        toggle.autosaveName = Self.toggleAutosaveName
        if let button = toggle.button {
            button.target = self
            button.action = #selector(handleToggleClicked(_:))
            button.sendAction(on: [.leftMouseDown, .rightMouseUp])
            button.toolTip = L10n.text(.statusTooltip, lang: language)
        }
        self.toggleItem = toggle

        let hiddenSpacer = statusBar.statusItem(withLength: Self.collapsedSpacerLength)
        hiddenSpacer.autosaveName = Self.hiddenSpacerAutosaveName
        if let btn = hiddenSpacer.button {
            btn.appearsDisabled = true
            btn.title = ""
        }
        self.hiddenSpacerItem = hiddenSpacer

        configureAlwaysHiddenSpacer(enabled: alwaysHiddenEnabled)
        updateHoverTracking(enabled: hoverEnabled)
        applyExpansionVisuals()
    }

    public func updateTooltip(language: AppLanguage) {
        toggleItem?.button?.toolTip = L10n.text(.statusTooltip, lang: language)
    }

    public func configureAlwaysHiddenSpacer(enabled: Bool) {
        if enabled {
            if alwaysHiddenSpacerItem == nil {
                let spacer = statusBar.statusItem(withLength: Self.collapsedSpacerLength)
                spacer.autosaveName = Self.alwaysHiddenSpacerAutosaveName
                if let btn = spacer.button {
                    btn.appearsDisabled = true
                    btn.title = ""
                }
                alwaysHiddenSpacerItem = spacer
            }
        } else if let existing = alwaysHiddenSpacerItem {
            statusBar.removeStatusItem(existing)
            alwaysHiddenSpacerItem = nil
            isAlwaysHiddenExpanded = false
        }
        applyExpansionVisuals()
    }

    public func setZoneDividers(shown: Bool) {
        guard shown != showsZoneDividers else { return }
        showsZoneDividers = shown
        applyExpansionVisuals()
    }

    /// macOS 27+: makes the menu bar show exactly these gaps. A new gap appears at its saved position.
    public func syncGaps(_ gaps: [MenuBarGap]) {
        let wanted = Set(gaps.map(\.id))
        for (id, item) in gapItems where !wanted.contains(id) {
            statusBar.removeStatusItem(item)
            gapItems[id] = nil
        }
        for gap in gaps {
            let item = gapItems[gap.id] ?? makeGapItem(gap)
            item.length = gap.width
            item.button?.image = GapImage.image(for: gap)
        }
    }

    private func makeGapItem(_ gap: MenuBarGap) -> NSStatusItem {
        let item = statusBar.statusItem(withLength: gap.width)
        item.autosaveName = gap.autosaveName
        (item.button?.cell as? NSButtonCell)?.highlightsBy = []
        gapItems[gap.id] = item
        return item
    }

    /// macOS 27+: a gap's key in MenuBarAgent's saved positions.
    public func menuBarAgentKey(of gap: MenuBarGap) -> String? {
        Bundle.main.bundleIdentifier.map { MenuBarAgentLayout.statusKey(bundleID: $0, autosaveName: gap.autosaveName) }
    }

    public func screenFrameCG(of gap: MenuBarGap) -> CGRect? {
        gapItems[gap.id].flatMap { $0.button?.accessibilityFrame() }.map(appKitToCGRect)
    }

    public func updateHoverTracking(enabled: Bool) {
        hoverMonitorTimer?.invalidate()
        hoverMonitorTimer = nil

        guard enabled else { return }
        var wasInside = false
        hoverMonitorTimer = Timer.scheduledTimer(withTimeInterval: 0.18, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, let rect = self.toggleScreenFrameCG() else { return }
                guard let cursor = CursorGuard.currentCursorLocation() else { return }
                let inside = rect.insetBy(dx: -4, dy: -4).contains(cursor)
                if inside && !wasInside {
                    self.onHoverEnter?()
                }
                wasInside = inside
            }
        }
    }

    /// Sets the logical expansion state of the two sentinel spacers.
    /// Pass `forMovingAnchor: true` only during background Cmd+Drag moves so spacers expose a 12pt geometric anchor.
    public func setExpanded(hidden: Bool, alwaysHidden: Bool, forMovingAnchor: Bool = false) {
        self.isHiddenExpanded = hidden
        self.isAlwaysHiddenExpanded = alwaysHidden && (alwaysHiddenSpacerItem != nil)
        self.isMovingAnchorActive = forMovingAnchor
        applyExpansionVisuals()
    }

    /// Switches the toggle between ••• and ○○○ while the Popup Bar is open.
    public func setPopupBarShown(_ shown: Bool) {
        isPopupBarShown = shown
        updateToggleIcon()
    }

    /// Resets all spacers to 0pt prior to app quit so macOS immediately reveals all items.
    public func resetAllSpacersForTermination() {
        hoverMonitorTimer?.invalidate()
        hoverMonitorTimer = nil
        hiddenSpacerItem?.length = 0
        fillSpacerItems.values.forEach { $0.length = 0 }
        alwaysHiddenSpacerItem?.length = 0
    }

    /// Returns window IDs owned by BarTidy's sentinel NSStatusItems so the scanner excludes them.
    public func ownWindowIDs() -> Set<CGWindowID> {
        var ids: Set<CGWindowID> = []
        for item in [toggleItem, hiddenSpacerItem, alwaysHiddenSpacerItem] {
            // macOS 27 hosts status items out of process and reports a sentinel windowNumber (2^32).
            if let num = item?.button?.window?.windowNumber, num > 0, let id = CGWindowID(exactly: num) {
                ids.insert(id)
            }
        }
        return ids
    }

    /// The toggle's on-screen rect in CG coordinates. The status window's frame can be stale on macOS 27
    /// (hosted items), so the button's accessibility frame is preferred; it matches the item's real slot.
    public func toggleScreenFrameCG() -> CGRect? {
        if let button = toggleItem?.button {
            let axFrame = button.accessibilityFrame()
            if axFrame.width > 0 && axFrame.height > 0 {
                return appKitToCGRect(axFrame)
            }
        }
        guard let window = toggleItem?.button?.window else { return nil }
        return appKitToCGRect(window.frame)
    }

    /// The bar width the toggle takes up. Up to macOS 26 that is its window, 7pt wider than the button on each side.
    public func toggleSlotFrameCG() -> CGRect? {
        isHostedMenuBar() ? toggleScreenFrameCG() : toggleScreenFrameAppKit().map(appKitToCGRect)
    }

    public func toggleScreenFrameAppKit() -> CGRect? {
        toggleItem?.button?.window?.frame
    }

    /// Whether the ••• toggle is actually visible to the user: not occluded (e.g. disallowed in the menu bar
    /// or hidden by another menu bar manager), on some screen, and not sitting under a camera notch.
    public func isToggleVisibleToUser() -> Bool {
        guard let window = toggleItem?.button?.window else { return false }
        // An auto-hidden menu bar reports its windows as occluded; only trust occlusion while it is shown.
        if NSMenu.menuBarVisible() && !window.occlusionState.contains(.visible) {
            return false
        }
        let frame = window.frame
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(CGPoint(x: frame.midX, y: frame.midY)) }) else {
            return false
        }
        guard let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea else {
            return true
        }
        // Derive the notch from the widths of the unobscured corners, independent of their coordinate origin.
        let notchRange = (screen.frame.minX + left.width)...(screen.frame.maxX - right.width)
        return !(notchRange.contains(frame.minX) || notchRange.contains(frame.maxX))
    }

    /// Where the room for status items starts on the main display: right of the notch, or its middle without one,
    /// since app menus take a different width in every app.
    public func statusItemLeadingEdge() -> CGFloat? {
        guard let screen = NSScreen.screens.first else { return nil }
        return screen.auxiliaryTopRightArea.map { screen.frame.maxX - $0.width } ?? screen.frame.midX
    }

    /// Where macOS stops drawing status items on the display with the toggle: right of the notch or of the front app's
    /// menus, whichever reaches further. macOS 27 folds icons a little earlier to keep room for its « button.
    public func expansionLeadingEdge() -> CGFloat? {
        let toggle = toggleScreenFrameAppKit() ?? .zero
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(CGPoint(x: toggle.midX, y: toggle.midY)) })
            ?? NSScreen.screens.first else {
            return nil
        }
        let notch = screen.auxiliaryTopRightArea.map { screen.frame.maxX - $0.width }
        let menus = HostedMenuBarReader.appMenusTrailingEdge().flatMap { (screen.frame.minX...screen.frame.maxX).contains($0) ? $0 : nil }
        let edge = [notch, menus].compactMap { $0 }.max() ?? screen.frame.midX
        return isHostedMenuBar() ? edge + Self.hostedOverflowMargin : edge
    }

    /// macOS 27+ hosts status items in MenuBarAgent; they report a window number outside the 32-bit CGWindowID range.
    /// macOS 26 reports such numbers too, but still draws the items in ordinary windows, owned by Control Center.
    public func isHostedMenuBar() -> Bool {
        guard #available(macOS 27, *) else { return false }
        guard let number = toggleItem?.button?.window?.windowNumber else { return false }
        return CGWindowID(exactly: number) == nil
    }

    /// macOS 27+: keys of BarTidy's spacers in MenuBarAgent's saved positions, i.e. the zone boundaries.
    public func menuBarAgentAnchors() -> MenuBarAgentLayout.ZoneAnchors? {
        guard let bundleID = Bundle.main.bundleIdentifier else { return nil }
        return MenuBarAgentLayout.ZoneAnchors(
            hiddenSpacerKey: MenuBarAgentLayout.statusKey(bundleID: bundleID, autosaveName: Self.hiddenSpacerAutosaveName),
            alwaysHiddenSpacerKey: alwaysHiddenSpacerItem == nil
                ? nil
                : MenuBarAgentLayout.statusKey(bundleID: bundleID, autosaveName: Self.alwaysHiddenSpacerAutosaveName)
        )
    }

    /// macOS 27+: keys of the fill spacers in MenuBarAgent's saved positions, by the key of the zone spacer each one follows.
    public func menuBarAgentFillSpacerKeys() -> [String: String] {
        guard let bundleID = Bundle.main.bundleIdentifier else { return [:] }
        return Dictionary(uniqueKeysWithValues: Self.fillSpacerAutosaveNames.map { spacer, fill in
            (MenuBarAgentLayout.statusKey(bundleID: bundleID, autosaveName: spacer),
             MenuBarAgentLayout.statusKey(bundleID: bundleID, autosaveName: fill))
        })
    }

    /// macOS 27+: key of the ••• toggle in MenuBarAgent's saved positions.
    public func menuBarAgentToggleKey() -> String? {
        Bundle.main.bundleIdentifier.map { MenuBarAgentLayout.statusKey(bundleID: $0, autosaveName: Self.toggleAutosaveName) }
    }

    public func currentGeometry() -> SpacerGeometry {
        let primaryScreen = NSScreen.screens.first
        let primaryBounds = primaryScreen?.frame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        let screenCG = CGRect(x: 0, y: 0, width: primaryBounds.width, height: primaryBounds.height)

        func liveCGRect(for item: NSStatusItem?) -> CGRect? {
            guard let window = item?.button?.window else { return nil }
            if window.windowNumber > 0,
               let id = CGWindowID(exactly: window.windowNumber),
               let wsRect = CGSBridge.shared.screenRect(for: id) {
                return wsRect
            }
            return appKitToCGRect(window.frame)
        }

        return SpacerGeometry(
            screenBounds: screenCG,
            toggleFrame: liveCGRect(for: toggleItem),
            hiddenSpacerFrame: liveCGRect(for: hiddenSpacerItem),
            alwaysHiddenSpacerFrame: liveCGRect(for: alwaysHiddenSpacerItem),
            isHiddenExpanded: isHiddenExpanded,
            isAlwaysHiddenExpanded: isAlwaysHiddenExpanded
        )
    }

    /// Bartender-style solid three dots (•••) when collapsed, hollow three circles (○○○) when expanded.
    private func updateToggleIcon() {
        guard let button = toggleItem?.button else {
            return
        }
        button.image = Self.makeThreeDotsIcon(hollow: isHiddenExpanded || isAlwaysHiddenExpanded || isPopupBarShown)
        button.title = ""
    }

    private func applyExpansionVisuals() {
        updateToggleIcon()
        guard guardHiddenIconsWithFillSpacer() else {
            finishExpansion()
            return
        }
        whenLaidOut(slotWidth: fillGuardLength == nil ? nil : fillGuardWidth) { [weak self] in
            guard let self else { return }
            self.applySpacers()
            let hiddenSpacerWidth = self.collapsedLength(for: self.toggleItem) + self.hostedItemPadding()
            self.whenLaidOut(slotWidth: self.isHiddenExpanded ? nil : hiddenSpacerWidth) { [weak self] in
                self?.finishExpansion()
            }
        }
    }

    private func finishExpansion() {
        if !isHiddenExpanded {
            alwaysHiddenSpareWidth = 0
        }
        applySpacers()
        syncFillSpacers()
    }

    /// Runs `action` once MenuBarAgent has had time to lay out the last change.
    /// - Parameter slotWidth: Also waits until a slot this wide is in the bar, since a new item takes longer at times.
    private func whenLaidOut(slotWidth: CGFloat?, attemptsLeft: Int = spacerLayoutAttempts, _ action: @escaping @MainActor () -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.spacerLayoutDelay) { [weak self] in
            guard let self else { return }
            let isLaidOut = slotWidth.map { width in
                HostedMenuBarReader.readBarLayout().slots.contains { abs($0.width - width) <= 1 }
            } ?? true
            if isLaidOut || attemptsLeft <= 1 {
                action()
            } else {
                self.whenLaidOut(slotWidth: slotWidth, attemptsLeft: attemptsLeft - 1, action)
            }
        }
    }

    private func applySpacers() {
        let openLen = isMovingAnchorActive ? Self.movingAnchorSpacerLength : Self.expandedSpacerLength

        // macOS 27 only: remove the hidden spacer while expanded instead of shrinking it.
        if Self.removesHiddenSpacerWhenExpanded, isHostedMenuBar() {
            syncHiddenSpacerPresence()
        }

        // Hidden spacer: 0pt seamless invisible divider when expanded, 5000pt barrier when collapsed.
        if let hiddenBtn = hiddenSpacerItem?.button {
            hiddenSpacerItem.length = isHiddenExpanded ? openLen : collapsedLength(for: hiddenSpacerItem)
            hiddenBtn.title = ""
            hiddenBtn.image = dividerImage(isExpanded: isHiddenExpanded, width: openLen)
            hiddenBtn.appearsDisabled = hiddenBtn.image == nil
        }

        // Always-hidden spacer
        if let alwaysSpacer = alwaysHiddenSpacerItem, let alwaysBtn = alwaysSpacer.button {
            alwaysSpacer.length = isAlwaysHiddenExpanded ? openLen : collapsedLength(for: alwaysSpacer) - alwaysHiddenSpareWidth
            alwaysBtn.title = ""
            alwaysBtn.image = dividerImage(isExpanded: isAlwaysHiddenExpanded, width: openLen)
            alwaysBtn.appearsDisabled = alwaysBtn.image == nil
        }
    }

    /// While the user ⌘-drags an icon on macOS 27 the lines always show, so the zones can be told apart.
    private func dividerImage(isExpanded: Bool, width: CGFloat) -> NSImage? {
        guard isExpanded, showsZoneDividers || (isMovingAnchorActive && isHostedMenuBar()) else { return nil }
        return GapImage.divider(width: width)
    }

    /// macOS 27: the hidden spacer is removed only for a user expansion. Layout moves need it present
    /// (they expand temporarily with `forMovingAnchor` and read its frame), so it is kept there, and also to draw a divider.
    private func syncHiddenSpacerPresence() {
        if isHiddenExpanded && !isMovingAnchorActive && !showsZoneDividers {
            if let spacer = hiddenSpacerItem {
                statusBar.removeStatusItem(spacer)
                hiddenSpacerItem = nil
            }
            return
        }
        guard hiddenSpacerItem == nil else { return }
        onHiddenSpacerWillReturn?()
        let spacer = statusBar.statusItem(withLength: Self.collapsedSpacerLength)
        spacer.autosaveName = Self.hiddenSpacerAutosaveName
        spacer.button?.appearsDisabled = true
        spacer.button?.title = ""
        hiddenSpacerItem = spacer
    }

    /// macOS 27: MenuBarAgent lays the bar out after every single spacer change, so when the hidden spacer and a wide fill
    /// spacer come or go, hidden icons jump to the far left in between. While the hidden spacer changes, the fill spacer is
    /// therefore only as wide as the room left of it, so the icons appear and go close to their place.
    /// Narrowing the hidden spacer instead would make the system « button flash.
    /// - Returns: Whether the fill spacer changed, so the hidden spacer has to wait until that is laid out.
    private func guardHiddenIconsWithFillSpacer() -> Bool {
        let name = Self.hiddenSpacerAutosaveName
        guard isHostedMenuBar(), hasScreenWithoutNotch, !isMovingAnchorActive,
              isHiddenExpanded == (fillSpacerItems[name] != nil), let toggle = toggleScreenFrameCG(),
              let leadingEdge = expansionLeadingEdge() else {
            return false
        }
        if isHiddenExpanded {
            // The narrowest icon takes just the padding, so this much is enough to leave no room for any.
            let padding = hostedItemPadding()
            let slotWidth = collapsedLength(for: toggleItem) + padding
            let spacerEdge = HostedMenuBarReader.readBarLayout().slots.first { $0.width >= slotWidth - 1 }?.minX ?? toggle.minX - slotWidth
            let room = spacerEdge - (leadingEdge - Self.hostedOverflowMargin)
            fillGuardLength = room > padding ? max(0, room - 2 * padding + Self.hostedSpacerLimitMargin) : nil
            fillGuardWidth = fillGuardLength.map { $0 + padding } ?? 0
            // The always-hidden spacer and its fill spacer only have to reach past the left end of the screen together.
            let screenEdge = toggleItem.button?.window?.screen?.frame.minX ?? 0
            let neededWidth = spacerEdge - screenEdge + Self.hostedOverflowMargin
            alwaysHiddenSpareWidth = fillGuardLength == nil ? 0 : max(0, slotWidth - neededWidth)
        } else {
            guard hiddenSpacerItem.map({ $0.length <= Self.expandedSpacerLength }) ?? true else { return false }
            onHiddenSpacerWillReturn?()
        }
        setFillSpacer(besideSpacer: name, length: fillGuardLength)
        return true
    }

    /// macOS 27: a spacer can be half the screen wide at most. With few icons and no notch, that leaves room at its left
    /// where the icons it hides would show, so a second one takes that room. It stays when there are many icons, or hidden
    /// ones would show for a moment when several apps quit.
    public func syncFillSpacers() {
        let hasRoom = isHostedMenuBar() && hasScreenWithoutNotch
        setFillSpacer(
            besideSpacer: Self.hiddenSpacerAutosaveName,
            length: hasRoom && !isHiddenExpanded ? collapsedLength(for: toggleItem) : nil
        )
        setFillSpacer(
            besideSpacer: Self.alwaysHiddenSpacerAutosaveName,
            length: hasRoom && !isAlwaysHiddenExpanded && alwaysHiddenSpacerItem != nil ? collapsedLength(for: toggleItem) : nil
        )
    }

    private var hasScreenWithoutNotch: Bool {
        NSScreen.screens.contains { $0.auxiliaryTopRightArea == nil }
    }

    /// Adds, resizes or (with a nil length) removes the fill spacer of a zone spacer.
    private func setFillSpacer(besideSpacer spacerName: String, length: CGFloat?) {
        guard let length else {
            if let spacer = fillSpacerItems.removeValue(forKey: spacerName) {
                statusBar.removeStatusItem(spacer)
            }
            return
        }
        if let spacer = fillSpacerItems[spacerName] {
            spacer.length = length
            return
        }
        guard let bundleID = Bundle.main.bundleIdentifier,
              onFillSpacerWillAppear?(MenuBarAgentLayout.statusKey(bundleID: bundleID, autosaveName: spacerName)) == true else {
            return
        }
        let spacer = statusBar.statusItem(withLength: length)
        spacer.autosaveName = Self.fillSpacerAutosaveNames[spacerName]
        spacer.button?.appearsDisabled = true
        spacer.button?.title = ""
        fillSpacerItems[spacerName] = spacer
    }

    /// Bar width the hidden spacer takes while the Hidden zone is open, including the padding macOS adds.
    /// It is 0 on macOS 27 unless a divider is drawn, because the spacer is out of the bar then.
    public func openedHiddenSpacerWidth() -> CGFloat {
        if isHostedMenuBar() {
            let staysInBar = showsZoneDividers || !Self.removesHiddenSpacerWhenExpanded
            return staysInBar ? Self.expandedSpacerLength + hostedItemPadding() : 0
        }
        return openedSpacerWidthInWindow()
    }

    /// Bar width the always-hidden spacer takes while its zone is open. Unlike the hidden spacer, it always stays in the bar.
    public func openedAlwaysHiddenSpacerWidth() -> CGFloat {
        isHostedMenuBar() ? Self.expandedSpacerLength + hostedItemPadding() : openedSpacerWidthInWindow()
    }

    /// Up to macOS 26: the hidden spacer. On macOS 27 a collapsed one may be folded behind «, which says nothing about room.
    public func hiddenSpacerWindowFrame() -> CGRect? {
        isHostedMenuBar() ? nil : currentGeometry().hiddenSpacerFrame
    }

    /// Up to macOS 26: width of an opened spacer's window, which is wider than its length just like the toggle's.
    private func openedSpacerWidthInWindow() -> CGFloat {
        let toggleWidth = toggleItem?.button?.window?.frame.width ?? Self.toggleLength
        return Self.expandedSpacerLength + max(0, toggleWidth - Self.toggleLength)
    }

    /// macOS 27 lays out status items in MenuBarAgent and drops any item whose slot (length plus the system
    /// selection padding) is wider than half the screen, so a collapsed spacer there must stay just under that
    /// limit: it then overflows into the system « menu together with every item to its left.
    /// Older systems keep the 5000pt offscreen push.
    private func collapsedLength(for item: NSStatusItem) -> CGFloat {
        guard isHostedMenuBar(), let screen = item.button?.window?.screen ?? NSScreen.main else {
            return Self.collapsedSpacerLength
        }
        let limit = (screen.frame.width / 2).rounded(.down) - Self.hostedSpacerLimitMargin - hostedItemPadding()
        return min(Self.collapsedSpacerLength, limit)
    }

    /// Measures the padding MenuBarAgent adds around every item from the slot holding the ••• toggle.
    private func hostedItemPadding() -> CGFloat {
        guard let toggleFrame = toggleScreenFrameCG(),
              let slot = HostedMenuBarReader.readBarLayout().slots.first(where: { $0.minX <= toggleFrame.midX && toggleFrame.midX < $0.maxX }),
              slot.width > Self.toggleLength else {
            return Self.fallbackHostedItemPadding
        }
        return slot.width - Self.toggleLength
    }

    /// Crisp vector template image: three horizontal dots (solid when collapsed, hollow rings when expanded).
    private static func makeThreeDotsIcon(hollow: Bool) -> NSImage {
        let size = NSSize(width: 20, height: 18)
        let image = NSImage(size: size, flipped: false) { _ in
            let diameter: CGFloat = hollow ? 4.2 : 4.0
            let spacing: CGFloat = 2.6
            let totalWidth = diameter * 3 + spacing * 2
            let startX = (size.width - totalWidth) / 2.0
            let y = (size.height - diameter) / 2.0

            NSColor.labelColor.set()
            for i in 0..<3 {
                let x = startX + CGFloat(i) * (diameter + spacing)
                let rect = NSRect(x: x, y: y, width: diameter, height: diameter)
                let path = NSBezierPath(ovalIn: rect)
                if hollow {
                    path.lineWidth = 1.15
                    path.stroke()
                } else {
                    path.fill()
                }
            }
            return true
        }
        image.isTemplate = true
        return image
    }

    @objc private func handleToggleClicked(_ sender: NSStatusBarButton) {
        guard let event = NSApp.currentEvent else {
            onToggleClick?(false)
            return
        }
        // macOS 27 delivers clicks without their modifier keys, so the keyboard is asked as well.
        let modifiers = event.modifierFlags.union(NSEvent.modifierFlags)
        if event.type == .rightMouseUp || modifiers.contains(.control) {
            onRightClickMenu?(sender)
            return
        }
        // Allow native Cmd+Drag repositioning of BarTidy's ••• icon anywhere in the Shown section.
        if modifiers.contains(.command) {
            return
        }
        let optionHeld = modifiers.contains(.option)
        onToggleClick?(optionHeld)
    }

    private func appKitToCGRect(_ rect: CGRect) -> CGRect {
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 900
        return CGRect(
            x: rect.origin.x,
            y: primaryHeight - rect.origin.y - rect.height,
            width: rect.width,
            height: rect.height
        )
    }
}
