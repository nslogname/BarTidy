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
    /// Assumed per-item selection padding when it cannot be measured (the toggle itself is folded away).
    public static let fallbackHostedItemPadding: CGFloat = 32

    public static let toggleAutosaveName = "BarTidy.Toggle"
    public static let hiddenSpacerAutosaveName = "BarTidy.HiddenSpacer"
    public static let alwaysHiddenSpacerAutosaveName = "BarTidy.AlwaysHiddenSpacer"
    public static let hiddenFillAutosavePrefix = "BarTidy.HiddenFill."
    public static let narrowHiddenFillAutosaveName = "BarTidy.HiddenFill.narrow"

    private let statusBar = NSStatusBar.system
    private var toggleItem: NSStatusItem!
    private var hiddenSpacerItem: NSStatusItem!
    private var alwaysHiddenSpacerItem: NSStatusItem?
    /// Near-half spacers for displays wider than the narrowest one. Dropped automatically on narrower screens.
    private var overflowFillItems: [NSStatusItem] = []
    /// Short spacer that survives on the narrowest display and sits left of HiddenSpacer.
    private var narrowFillItem: NSStatusItem?

    private var hoverMonitorTimer: Timer?
    private var replicaCacheTimer: Timer?
    private var hostedToggleClickMonitor: Any?
    private var hostedToggleLocalClickMonitor: Any?
    private var hostedToggleEventTap: CFMachPort?
    private var hostedToggleEventTapSource: CFRunLoopSource?
    private var cachedToggleReplicasCG: [CGRect] = []
    private var clickGate = ToggleClickGate()
    private var pendingNativeEcho: TimeInterval?
    private var isMovingAnchorActive: Bool = false

    public private(set) var isHiddenExpanded: Bool = false
    public private(set) var isAlwaysHiddenExpanded: Bool = false
    /// The Popup Bar counts as expanded for the toggle icon, though the spacers stay collapsed.
    private var isPopupBarShown = false

    public var onMenuBarMouseDown: ((CGPoint) -> Void)?
    public var onToggleClick: ((_ includeAlwaysHidden: Bool, _ clickAppKit: CGPoint?) -> Void)?
    public var onRightClickMenu: ((_ sender: NSStatusBarButton) -> Void)?
    public var onHoverEnter: ((_ clickAppKit: CGPoint) -> Bool)?

    public override init() {
        super.init()
    }

    public func setup(alwaysHiddenEnabled: Bool, hoverEnabled: Bool, language: AppLanguage = .system) {
        let toggle = statusBar.statusItem(withLength: Self.toggleLength)
        toggle.autosaveName = Self.toggleAutosaveName
        if let button = toggle.button {
            button.target = self
            button.action = #selector(handleToggleClicked(_:))
            button.sendAction(on: [.leftMouseDown, .rightMouseUp])
        }
        self.toggleItem = toggle
        updateAccessibility(language: language)
        installHostedToggleClickMonitor()
        startToggleReplicaCache()

        // Start narrow so macOS 27 does not drop an oversized item before the hosted length is applied.
        let hiddenSpacer = statusBar.statusItem(withLength: Self.movingAnchorSpacerLength)
        hiddenSpacer.autosaveName = Self.hiddenSpacerAutosaveName
        if let btn = hiddenSpacer.button {
            btn.appearsDisabled = true
            btn.title = ""
        }
        self.hiddenSpacerItem = hiddenSpacer

        configureAlwaysHiddenSpacer(enabled: alwaysHiddenEnabled)
        updateHoverTracking(enabled: hoverEnabled)
        applyExpansionVisuals()
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(screenParametersChanged),
            name: NSApplication.didChangeScreenParametersNotification,
            object: nil
        )
    }

    @objc private func screenParametersChanged() {
        cachedToggleReplicasCG.removeAll()
        applyExpansionVisuals()
        refreshToggleReplicaCache()
    }

    public func updateAccessibility(language: AppLanguage) {
        guard let button = toggleItem?.button else { return }
        button.toolTip = nil
        button.setAccessibilityLabel("BarTidy")
        button.setAccessibilityHelp(L10n.text(.statusTooltip, lang: language))
    }

    public func configureAlwaysHiddenSpacer(enabled: Bool) {
        if enabled {
            if alwaysHiddenSpacerItem == nil {
                let spacer = statusBar.statusItem(withLength: Self.movingAnchorSpacerLength)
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

    public func updateHoverTracking(enabled: Bool) {
        hoverMonitorTimer?.invalidate()
        hoverMonitorTimer = nil

        guard enabled else { return }
        var lastReplicaKey: String?
        hoverMonitorTimer = Timer.scheduledTimer(withTimeInterval: 0.18, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                guard let cursor = CursorGuard.currentCursorLocation() else { return }
                let hit = self.toggleHoverRectsCG().first { $0.insetBy(dx: -4, dy: -4).contains(cursor) }
                let replicaKey = hit.map { "\(Int($0.minX.rounded())):\(Int($0.minY.rounded()))" }
                if let replicaKey, replicaKey != lastReplicaKey {
                    let primaryHeight = NSScreen.screens.first?.frame.height ?? 900
                    let clickAppKit = CGPoint(x: cursor.x, y: primaryHeight - cursor.y)
                    if self.onHoverEnter?(clickAppKit) == true {
                        lastReplicaKey = replicaKey
                    }
                } else {
                    lastReplicaKey = replicaKey
                }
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

    /// Stops hover tracking and keeps Hidden spacers collapsed until the process exits.
    /// Expanding spacers on quit made every hidden icon flash back onto the menu bar
    /// during a relaunch, before the next BarTidy process could collapse them again.
    public func resetAllSpacersForTermination() {
        hoverMonitorTimer?.invalidate()
        hoverMonitorTimer = nil
        replicaCacheTimer?.invalidate()
        replicaCacheTimer = nil
        isHiddenExpanded = false
        isAlwaysHiddenExpanded = false
        isMovingAnchorActive = false
        applyExpansionVisuals()
    }

    /// Returns window IDs owned by BarTidy's sentinel NSStatusItems so the scanner excludes them.
    public func ownWindowIDs() -> Set<CGWindowID> {
        var ids: Set<CGWindowID> = []
        for item in [toggleItem, hiddenSpacerItem, alwaysHiddenSpacerItem, narrowFillItem] + overflowFillItems.map({ Optional($0) }) {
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

    public func toggleScreenFrameAppKit() -> CGRect? {
        toggleItem?.button?.window?.frame
    }

    /// Toggle slots on every hosted menu bar. A secondary display draws its own replica, so hover
    /// and the Popup Bar have to hit the replica under the cursor rather than the primary window frame.
    public func toggleHoverRectsCG() -> [CGRect] {
        if !cachedToggleReplicasCG.isEmpty {
            return cachedToggleReplicasCG
        }
        refreshToggleReplicaCache()
        if !cachedToggleReplicasCG.isEmpty {
            return cachedToggleReplicasCG
        }
        if let rect = toggleScreenFrameCG() {
            return [rect]
        }
        return []
    }

    private func startToggleReplicaCache() {
        replicaCacheTimer?.invalidate()
        refreshToggleReplicaCache()
        replicaCacheTimer = Timer.scheduledTimer(withTimeInterval: 0.45, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, !self.isPopupBarShown else {
                    self?.reenableHostedToggleEventTapIfNeeded()
                    return
                }
                self.refreshToggleReplicaCache()
                self.reenableHostedToggleEventTapIfNeeded()
            }
        }
    }

    private func refreshToggleReplicaCache() {
        let pid = ProcessInfo.processInfo.processIdentifier
        let replicas = HostedMenuBarReader.readHostedSlots(includingWideSlots: true).compactMap { slot -> CGRect? in
            guard slot.pid == pid,
                  HostedMenuBarMetrics.isToggleReplicaWidth(slot.frame.width),
                  slot.frame.height > 0 else {
                return nil
            }
            return slot.frame
        }
        cachedToggleReplicasCG = HostedMenuBarMetrics.refreshedToggleReplicas(
            previous: cachedToggleReplicasCG,
            latest: replicas
        )
    }

    /// True when `point` in AppKit coordinates sits on any hosted ••• replica.
    public func isToggleReplica(atAppKit point: CGPoint) -> Bool {
        guard NSScreen.screens.contains(where: { abs($0.frame.maxY - point.y) <= 64 }) else { return false }
        refreshToggleReplicaCache()
        return toggleHoverRectsAppKit().contains { $0.insetBy(dx: -6, dy: -6).contains(point) }
    }

    private func reenableHostedToggleEventTapIfNeeded() {
        guard let hostedToggleEventTap, !CGEvent.tapIsEnabled(tap: hostedToggleEventTap) else { return }
        CGEvent.tapEnable(tap: hostedToggleEventTap, enable: true)
    }

    /// Hosted secondary bars do not always deliver the replica click to the primary NSStatusItem.
    /// Catch those clicks so Popup Bar can open, close, or move to the display that was clicked.
    /// The click location is captured immediately: a later MainActor hop must not re-read a cursor
    /// that has already moved to another display.
    private func installHostedToggleClickMonitor() {
        if let hostedToggleClickMonitor {
            NSEvent.removeMonitor(hostedToggleClickMonitor)
            self.hostedToggleClickMonitor = nil
        }
        if let hostedToggleLocalClickMonitor {
            NSEvent.removeMonitor(hostedToggleLocalClickMonitor)
            self.hostedToggleLocalClickMonitor = nil
        }
        // Left clicks are handled by the session event tap. NSEvent monitors plus the
        // NSStatusItem action were delivering the same click twice and immediately closing
        // the Popup Bar that the first delivery had just opened.
        installHostedToggleEventTap()
        if hostedToggleEventTap == nil {
            installHostedToggleFallbackMonitors()
        }
    }

    /// Session event taps see HID clicks that NSEvent global monitors can miss, including replica
    /// clicks that never reach the primary NSStatusItem.
    private func installHostedToggleEventTap() {
        if let hostedToggleEventTap {
            CGEvent.tapEnable(tap: hostedToggleEventTap, enable: false)
            if let hostedToggleEventTapSource {
                CFRunLoopRemoveSource(CFRunLoopGetMain(), hostedToggleEventTapSource, .commonModes)
            }
            self.hostedToggleEventTap = nil
            self.hostedToggleEventTapSource = nil
        }
        let mask = CGEventMask(1 << CGEventType.leftMouseDown.rawValue)
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .listenOnly,
            eventsOfInterest: mask,
            callback: { _, type, event, refcon in
                guard let refcon else { return Unmanaged.passUnretained(event) }
                let controller = Unmanaged<StatusBarController>.fromOpaque(refcon).takeUnretainedValue()
                if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                    if let tap = controller.hostedToggleEventTap {
                        CGEvent.tapEnable(tap: tap, enable: true)
                    }
                    return Unmanaged.passUnretained(event)
                }
                guard type == .leftMouseDown, !event.flags.contains(.maskControl) else { return Unmanaged.passUnretained(event) }
                let location = event.location
                let timestamp = ProcessInfo.processInfo.systemUptime
                let sourcePID = event.getIntegerValueField(.eventSourceUnixProcessID)
                let optionHeld = event.flags.contains(.maskAlternate)
                let commandHeld = event.flags.contains(.maskCommand)
                let handle = {
                    controller.handleHostedToggleCGClick(
                        locationCG: location, timestamp: timestamp,
                        optionHeld: optionHeld,
                        commandHeld: commandHeld,
                        sourcePID: sourcePID
                    )
                }
                if Thread.isMainThread {
                    MainActor.assumeIsolated(handle)
                } else {
                    DispatchQueue.main.async {
                        MainActor.assumeIsolated(handle)
                    }
                }
                return Unmanaged.passUnretained(event)
            },
            userInfo: refcon
        ) else {
            NSLog("BarTidy tap failed")
            return
        }
        hostedToggleEventTap = tap
        NSLog("BarTidy tap installed")
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        hostedToggleEventTapSource = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
    }

    /// Used only when the session tap cannot be created. Left clicks then still need a monitor,
    /// because a secondary-display replica does not always reach the primary NSStatusItem.
    private func installHostedToggleFallbackMonitors() {
        hostedToggleClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
            self?.handleHostedToggleMouseDown(event)
        }
        hostedToggleLocalClickMonitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
            self?.handleHostedToggleMouseDown(event)
            return event
        }
    }

    private func handleHostedToggleCGClick(locationCG: CGPoint, timestamp: TimeInterval, optionHeld: Bool, commandHeld: Bool, sourcePID: Int64 = 0) {
        guard !commandHeld else { return }
        onMenuBarMouseDown?(locationCG)
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 900
        let point = CGPoint(x: locationCG.x, y: primaryHeight - locationCG.y)
        let hit = isToggleReplica(atAppKit: point)
        NSLog("BarTidy tap click x=%.1f y=%.1f hit=%d src=%lld", locationCG.x, locationCG.y, hit ? 1 : 0, sourcePID)
        guard hit else { return }
        fireToggleClick(optionHeld: optionHeld, clickAppKit: point, eventTimestamp: timestamp)
    }

    private func handleHostedToggleMouseDown(_ event: NSEvent) {
        let mouse = Self.appKitPoint(for: event)
        let optionHeld = event.modifierFlags.contains(.option)
        let commandHeld = !event.modifierFlags.intersection([.command, .control]).isEmpty
        let timestamp = event.timestamp
        let handle: @MainActor () -> Void = { [weak self] in
            guard let self, !commandHeld else { return }
            self.onMenuBarMouseDown?(CGPoint(x: mouse.x, y: (NSScreen.screens.first?.frame.maxY ?? 900) - mouse.y))
            guard self.isToggleReplica(atAppKit: mouse) else { return }
            self.fireToggleClick(optionHeld: optionHeld, clickAppKit: mouse, eventTimestamp: timestamp)
        }
        if Thread.isMainThread {
            MainActor.assumeIsolated(handle)
        } else {
            DispatchQueue.main.async {
                MainActor.assumeIsolated(handle)
            }
        }
    }

    private func fireToggleClick(optionHeld: Bool, clickAppKit: CGPoint?, eventTimestamp: TimeInterval?) {
        if let eventTimestamp, let clickAppKit,
           !clickGate.accept(timestamp: eventTimestamp, point: clickAppKit) { return }
        pendingNativeEcho = ProcessInfo.processInfo.systemUptime
        NSLog("BarTidy fire toggle x=%.1f y=%.1f", clickAppKit?.x ?? -1, clickAppKit?.y ?? -1)
        // Event-tap callbacks can run on the main thread. Ordering the Popup Bar
        // while that callback is still on the stack can leave the panel on screen.
        DispatchQueue.main.async { [weak self] in
            self?.onToggleClick?(optionHeld, clickAppKit)
        }
    }

    /// AppKit frames of every hosted ••• replica, used to keep outside-click dismissal from treating
    /// a secondary-display toggle as a click outside the Popup Bar.
    public func toggleHoverRectsAppKit() -> [CGRect] {
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 900
        return toggleHoverRectsCG().map { replica in
            CGRect(
                x: replica.origin.x,
                y: primaryHeight - replica.origin.y - replica.height,
                width: replica.width,
                height: replica.height
            )
        }
    }

    /// AppKit frame of the toggle replica on the display that currently contains the cursor.
    public func toggleScreenFrameAppKitForCursor() -> CGRect? {
        toggleScreenFrameAppKit(containing: NSEvent.mouseLocation)
    }

    /// AppKit frame of the toggle replica on the display that contains `point`.
    public func toggleScreenFrameAppKit(containing point: CGPoint) -> CGRect? {
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(point, $0.frame, false) }) else {
            return toggleScreenFrameAppKit()
        }
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 900
        let screenCG = DisplayGeometry.cgRect(fromAppKit: screen.frame, primaryMaxY: primaryHeight)
        if let replica = toggleHoverRectsCG().first(where: { DisplayGeometry.isInMenuBarBand($0, screenCG: screenCG) }) {
            return CGRect(
                x: replica.origin.x,
                y: primaryHeight - replica.origin.y - replica.height,
                width: replica.width,
                height: replica.height
            )
        }
        if let frame = toggleScreenFrameAppKit(), screen.frame.intersects(frame) {
            return frame
        }
        return CGRect(x: point.x - 12, y: screen.frame.maxY - 28, width: 24, height: 24)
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

    /// macOS 27+ hosts status items in MenuBarAgent. Window numbers can still fit in CGWindowID, so the
    /// running MenuBarAgent process is the reliable signal; older systems keep per-item layer-25 windows.
    public func isHostedMenuBar() -> Bool {
        if NSWorkspace.shared.runningApplications.contains(where: {
            $0.bundleIdentifier == HostedMenuBarReader.menuBarAgentBundleID
        }) {
            return true
        }
        guard let number = toggleItem?.button?.window?.windowNumber, number > 0 else { return false }
        return CGWindowID(exactly: number) == nil
    }

    /// Recreates the Hidden spacer when a collapsed bar no longer has a live divider.
    /// User expansion still removes the spacer; layout restore must put it back before zones can be enforced.
    public func ensureHiddenSpacerPresent() {
        guard !isHiddenExpanded || isMovingAnchorActive else { return }
        if hiddenSpacerNeedsRecreate() {
            if let spacer = hiddenSpacerItem {
                statusBar.removeStatusItem(spacer)
                hiddenSpacerItem = nil
            }
            let spacer = statusBar.statusItem(withLength: Self.movingAnchorSpacerLength)
            spacer.autosaveName = Self.hiddenSpacerAutosaveName
            spacer.button?.appearsDisabled = true
            spacer.button?.title = ""
            hiddenSpacerItem = spacer
        }
        applyExpansionVisuals()
    }

    /// Autosave names of the overflow fillers currently installed, narrow fill first.
    public func overflowFillAutosaveNames() -> [String] {
        var names: [String] = []
        if let narrow = narrowFillItem?.autosaveName {
            names.append(narrow)
        }
        names.append(contentsOf: overflowFillItems.compactMap(\.autosaveName))
        return names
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

        if isHostedMenuBar(), let hosted = hostedSpacerFrames(on: screenCG) {
            return SpacerGeometry(
                screenBounds: screenCG,
                toggleFrame: hosted.toggle ?? toggleScreenFrameCG() ?? liveCGRect(for: toggleItem),
                hiddenSpacerFrame: hosted.hidden ?? liveCGRect(for: hiddenSpacerItem),
                alwaysHiddenSpacerFrame: hosted.alwaysHidden ?? liveCGRect(for: alwaysHiddenSpacerItem),
                isHiddenExpanded: isHiddenExpanded,
                isAlwaysHiddenExpanded: isAlwaysHiddenExpanded
            )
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

    /// Hosted NSStatusItem windows can report a stale off-bar frame. MenuBarAgent slots are the live geometry.
    private func hostedSpacerFrames(on screenCG: CGRect) -> (toggle: CGRect?, hidden: CGRect?, alwaysHidden: CGRect?)? {
        let pid = ProcessInfo.processInfo.processIdentifier
        let slots = HostedMenuBarReader.readHostedSlots(includingWideSlots: true).filter { slot in
            slot.pid == pid && DisplayGeometry.itemBelongs(to: slot.barFrame, item: slot.frame)
                && abs(slot.barFrame.minX - screenCG.minX) < 1
                && abs(slot.barFrame.minY - screenCG.minY) < 1
        }
        guard !slots.isEmpty else { return nil }
        let toggle = slots.first { HostedMenuBarMetrics.isToggleReplicaWidth($0.frame.width) }?.frame
            ?? toggleScreenFrameCG()
        let wide = slots.filter { $0.frame.width >= 80 }.sorted { $0.frame.minX > $1.frame.minX }
        let hidden = wide.first?.frame
        let spacerWidth = hidden?.width ?? 0
        let alwaysHidden = wide.dropFirst().last { abs($0.frame.width - spacerWidth) <= 24 }?.frame
        return (toggle, hidden, alwaysHidden)
    }

    /// Bartender-style solid three dots (•••) when collapsed, hollow three circles (○○○) when expanded.
    private func updateToggleIcon() {
        guard let button = toggleItem?.button else {
            return
        }
        button.image = Self.makeThreeDotsIcon(hollow: isHiddenExpanded || isAlwaysHiddenExpanded || isPopupBarShown)
        button.title = ""
        button.setAccessibilityExpanded(isHiddenExpanded || isAlwaysHiddenExpanded || isPopupBarShown)
    }

    private func applyExpansionVisuals() {
        updateToggleIcon()

        let openLen = isMovingAnchorActive ? Self.movingAnchorSpacerLength : Self.expandedSpacerLength

        // macOS 27 only: remove the hidden spacer while expanded instead of shrinking it.
        if Self.removesHiddenSpacerWhenExpanded, isHostedMenuBar() {
            syncHiddenSpacerPresence()
        }

        // Hidden spacer: 0pt seamless invisible divider when expanded, 5000pt barrier when collapsed.
        if let hiddenBtn = hiddenSpacerItem?.button {
            hiddenSpacerItem.length = isHiddenExpanded ? openLen : collapsedLength()
            hiddenBtn.title = ""
        }

        // Always-hidden spacer
        if let alwaysSpacer = alwaysHiddenSpacerItem, let alwaysBtn = alwaysSpacer.button {
            alwaysSpacer.length = isAlwaysHiddenExpanded ? openLen : collapsedLength()
            alwaysBtn.title = ""
        }

        syncOverflowFillItems()
    }

    /// Installs one near-half spacer per wider display so Hidden items overflow there too.
    private func syncOverflowFillItems() {
        let shouldShow = isHostedMenuBar() && !isHiddenExpanded && !isMovingAnchorActive
        let screenWidths = NSScreen.screens.map(\.frame.width)
        let padding = hostedItemPadding()
        let lengths = shouldShow
            ? HostedMenuBarMetrics.overflowFillLengths(
                screenWidths: screenWidths,
                padding: padding,
                margin: Self.hostedSpacerLimitMargin,
                maximum: Self.collapsedSpacerLength,
                minimum: Self.movingAnchorSpacerLength
            )
            : []
        let widths = Array(Set(screenWidths.filter { $0 > 0 })).sorted()
        let fillWidths = shouldShow ? Array(widths.dropFirst()) : []
        let narrowLength = shouldShow
            ? HostedMenuBarMetrics.narrowOverflowFillLength(
                screenWidths: screenWidths,
                padding: padding,
                margin: Self.hostedSpacerLimitMargin,
                maximum: Self.collapsedSpacerLength,
                minimum: Self.movingAnchorSpacerLength
            )
            : nil
        if let narrowLength {
            if narrowFillItem == nil {
                let item = statusBar.statusItem(withLength: Self.movingAnchorSpacerLength)
                item.autosaveName = Self.narrowHiddenFillAutosaveName
                item.button?.appearsDisabled = true
                item.button?.title = ""
                narrowFillItem = item
            }
            narrowFillItem?.length = narrowLength
            narrowFillItem?.button?.title = ""
        } else if let existing = narrowFillItem {
            statusBar.removeStatusItem(existing)
            narrowFillItem = nil
        }

        if overflowFillItems.count != fillWidths.count
            || zip(overflowFillItems, fillWidths).contains(where: { item, width in
                item.autosaveName != Self.hiddenFillAutosaveName(screenWidth: width)
            }) {
            for item in overflowFillItems {
                statusBar.removeStatusItem(item)
            }
            overflowFillItems = fillWidths.map { width in
                let item = statusBar.statusItem(withLength: Self.movingAnchorSpacerLength)
                item.autosaveName = Self.hiddenFillAutosaveName(screenWidth: width)
                item.button?.appearsDisabled = true
                item.button?.title = ""
                return item
            }
        }

        for (item, length) in zip(overflowFillItems, lengths) {
            item.length = length
            item.button?.title = ""
        }
    }

    public static func hiddenFillAutosaveName(screenWidth: CGFloat) -> String {
        "\(hiddenFillAutosavePrefix)\(Int(screenWidth.rounded()))"
    }

    /// macOS 27: the hidden spacer is removed only for a user expansion. Layout moves need it present
    /// (they expand temporarily with `forMovingAnchor` and read its frame), so it is kept there.
    private func syncHiddenSpacerPresence() {
        if isHiddenExpanded && !isMovingAnchorActive {
            if let spacer = hiddenSpacerItem {
                statusBar.removeStatusItem(spacer)
                hiddenSpacerItem = nil
            }
            return
        }
        guard hiddenSpacerItem == nil else { return }
        let spacer = statusBar.statusItem(withLength: Self.movingAnchorSpacerLength)
        spacer.autosaveName = Self.hiddenSpacerAutosaveName
        spacer.button?.appearsDisabled = true
        spacer.button?.title = ""
        hiddenSpacerItem = spacer
    }

    /// True when the collapsed Hidden spacer is missing, detached, or dropped from MenuBarAgent.
    private func hiddenSpacerNeedsRecreate() -> Bool {
        guard let item = hiddenSpacerItem else { return true }
        if item.button == nil { return true }
        guard isHostedMenuBar() else {
            return item.button?.window == nil
        }
        let visible = HostedMenuBarReader.readVisibleEntries(of: [ProcessInfo.processInfo.processIdentifier])
        let expected = 2 + (alwaysHiddenSpacerItem == nil ? 0 : 1) + overflowFillItems.count + (narrowFillItem == nil ? 0 : 1)
        guard visible.count < expected else { return false }
        guard let key = menuBarAgentAnchors()?.hiddenSpacerKey else { return true }
        return MenuBarAgentLayout.readPositions()[key] == nil
    }

    /// macOS 27 lays out status items in MenuBarAgent and drops any item whose slot (length plus the system
    /// selection padding) is wider than half the screen, so a collapsed spacer there must stay just under that
    /// limit: it then overflows into the system « menu together with every item to its left.
    /// The Hidden spacer itself uses the narrowest attached display so it is never dropped. Wider displays
    /// get their own overflow fillers, which macOS drops on the narrower screens.
    /// Older systems keep the 5000pt offscreen push.
    private func collapsedLength() -> CGFloat {
        guard isHostedMenuBar() else {
            return Self.collapsedSpacerLength
        }
        return HostedMenuBarMetrics.collapsedSpacerLength(
            screenWidths: NSScreen.screens.map(\.frame.width),
            padding: hostedItemPadding(),
            margin: Self.hostedSpacerLimitMargin,
            maximum: Self.collapsedSpacerLength,
            minimum: Self.movingAnchorSpacerLength
        )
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
        // The session tap already sees every hosted replica click. Native delivery can
        // arrive before the tap hop and toggle the Popup Bar a second time, which
        // closes a panel that just opened or leaves it on the previous display.
        if let tap = hostedToggleEventTap, CGEvent.tapIsEnabled(tap: tap),
           NSApp.currentEvent?.type != .rightMouseUp,
           NSApp.currentEvent?.modifierFlags.contains(.control) != true {
            NSLog("BarTidy native click suppressed")
            return
        }
        NSLog("BarTidy native click handled tap=%d", hostedToggleEventTap == nil ? 0 : 1)
        // Hosted actions can arrive as synthetic events after the tap has already toggled.
        // Only suppress a matching native echo, never a subsequent physical mouse-down.
        if let pendingNativeEcho, NSApp.currentEvent?.type != .rightMouseUp,
           NSApp.currentEvent?.modifierFlags.contains(.control) != true,
           ProcessInfo.processInfo.systemUptime - pendingNativeEcho < 2 {
            self.pendingNativeEcho = nil
            return
        }
        guard let event = NSApp.currentEvent, event.type == .leftMouseDown || event.type == .rightMouseUp else {
            onToggleClick?(false, NSEvent.mouseLocation)
            return
        }
        if event.type == .rightMouseUp || event.modifierFlags.contains(.control) {
            onRightClickMenu?(sender)
            return
        }
        // Allow native Cmd+Drag repositioning of BarTidy's ••• icon anywhere in the Shown section.
        if event.modifierFlags.contains(.command) {
            return
        }
        reenableHostedToggleEventTapIfNeeded()
        fireToggleClick(
            optionHeld: event.modifierFlags.contains(.option),
            clickAppKit: Self.appKitPoint(for: event),
            eventTimestamp: event.timestamp
        )
        pendingNativeEcho = nil
    }

    /// AppKit point of a mouse event. Prefer the event's own CoreGraphics location so a click
    /// that just warped the cursor is not judged from a stale `NSEvent.mouseLocation`.
    private static func appKitPoint(for event: NSEvent) -> CGPoint {
        if let cg = event.cgEvent?.location {
            let primaryHeight = NSScreen.screens.first?.frame.height ?? 900
            return CGPoint(x: cg.x, y: primaryHeight - cg.y)
        }
        return NSEvent.mouseLocation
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
