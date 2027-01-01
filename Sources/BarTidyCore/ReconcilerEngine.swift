import Foundation
import CoreGraphics

public enum ReconcileReason: Equatable, Sendable {
    /// A newly launched or relaunched app spawned its status item trapped behind a collapsed spacer or offscreen.
    case rescuedRelaunchedApp
    /// Aligning an item's live position with the user's configured section rule.
    case enforcingUserRule
}

public struct ReconcileAction: Equatable, Sendable {
    public let item: MenuBarItemSnapshot
    public let destination: MenuBarSection
    public let reason: ReconcileReason

    public init(item: MenuBarItemSnapshot, destination: MenuBarSection, reason: ReconcileReason) {
        self.item = item
        self.destination = destination
        self.reason = reason
    }
}

public struct ReconcilePlan: Equatable, Sendable {
    public let actions: [ReconcileAction]
    /// True when at least one action targets an offscreen/hidden item, so spacers must temporarily collapse to narrow width first.
    public let needsTemporaryExpand: Bool

    public init(actions: [ReconcileAction], needsTemporaryExpand: Bool) {
        self.actions = actions
        self.needsTemporaryExpand = needsTemporaryExpand
    }
}

/// Self-healing state machine designed specifically to eliminate the classic
/// "app quit & relaunch -> status icon disappears behind collapsed spacer" bug,
/// while protecting the user from runaway mass-moves during transient spacer layout frames.
public final class ReconcilerEngine {
    public struct RetryRecord: Equatable, Sendable {
        public var attempts: Int
        public var nextEligibleDate: Date

        public init(attempts: Int, nextEligibleDate: Date) {
            self.attempts = attempts
            self.nextEligibleDate = nextEligibleDate
        }
    }

    private var knownWindowIDsByOwner: [String: Set<CGWindowID>] = [:]
    private var recentlyRelaunchedOwners: [String: Date] = [:]
    private var retryRecords: [String: RetryRecord] = [:]
    /// Rescues of icons that have not been seen in place since. Only slows down the periodic check.
    private var rescueAttempts: [String: RetryRecord] = [:]
    /// False until the first consistent pass records the windows that already existed when BarTidy started.
    /// Those windows are the user's existing layout, not newly spawned items, so they must not count as brand new.
    private var hasEstablishedBaseline = false

    /// Wait before the periodic check rescues the same icon again; doubles each time up to the maximum. An icon may
    /// never stay, for example on a full menu bar, and every rescue takes over the cursor.
    private static let periodicRescueDelay: TimeInterval = 30
    private static let maxPeriodicRescueDelay: TimeInterval = 1800

    /// Maximum consecutive auto-retries before pausing for a longer cooldown (never permanent).
    public let maxFastAttempts: Int
    /// Window after an app launches during which new windows are treated as relaunch rescues.
    public let relaunchGraceWindow: TimeInterval
    /// Circuit breaker: never auto-move more than this many unruled items in a single pass
    /// (protects against transient WindowServer frames misclassifying the whole menu bar).
    public let maxUnruledRescuesPerPass: Int

    public init(
        maxFastAttempts: Int = 4,
        relaunchGraceWindow: TimeInterval = 15.0,
        maxUnruledRescuesPerPass: Int = 3
    ) {
        self.maxFastAttempts = maxFastAttempts
        self.relaunchGraceWindow = relaunchGraceWindow
        self.maxUnruledRescuesPerPass = maxUnruledRescuesPerPass
    }

    /// Call when `NSWorkspace.didTerminateApplicationNotification` fires.
    public func handleAppTerminated(ownerKey: String) {
        knownWindowIDsByOwner.removeValue(forKey: ownerKey)
        clearBackoff(forOwner: ownerKey)
    }

    /// Call when `NSWorkspace.didLaunchApplicationNotification` fires.
    public func handleAppLaunched(ownerKey: String, at now: Date = Date()) {
        recentlyRelaunchedOwners[ownerKey] = now
        clearBackoff(forOwner: ownerKey)
    }

    /// 还有图标在等重试，或应用刚启动、图标可能还没出现。这时即使菜单栏没有变化，也要继续检查。
    public var hasPendingWork: Bool {
        !retryRecords.isEmpty || !rescueAttempts.isEmpty || !recentlyRelaunchedOwners.isEmpty
    }

    /// Clears all backoff timers (e.g. when user clicks "Rescan & Rescue All").
    public func resetAllBackoffs() {
        retryRecords.removeAll()
        rescueAttempts.removeAll()
    }

    /// Call for every rescue that is about to run, whatever its outcome.
    public func recordRescueAttempt(for identity: MenuBarItemIdentity, at now: Date = Date()) {
        let attempts = (rescueAttempts[identity.persistenceKey]?.attempts ?? 0) + 1
        let delay = min(Self.periodicRescueDelay * pow(2, Double(attempts - 1)), Self.maxPeriodicRescueDelay)
        rescueAttempts[identity.persistenceKey] = RetryRecord(attempts: attempts, nextEligibleDate: now.addingTimeInterval(delay))
    }

    /// Records the outcome of executing a move action to drive bounded exponential backoff.
    public func recordMoveOutcome(
        for identity: MenuBarItemIdentity,
        outcome: IconMoveOutcome,
        at now: Date = Date()
    ) {
        let key = identity.persistenceKey
        switch outcome {
        case .moved:
            retryRecords.removeValue(forKey: key)
        case .skippedUserInteracting:
            let prev = retryRecords[key]?.attempts ?? 0
            retryRecords[key] = RetryRecord(attempts: prev, nextEligibleDate: now.addingTimeInterval(2.0))
        case .missingAccessibilityPermission, .skippedImmovable:
            retryRecords[key] = RetryRecord(attempts: 1, nextEligibleDate: now.addingTimeInterval(15.0))
        case .skippedOffscreen, .failedToCreateEvents, .failedDidNotMove:
            let nextAttempts = (retryRecords[key]?.attempts ?? 0) + 1
            let delay: TimeInterval
            if nextAttempts <= maxFastAttempts {
                delay = pow(2.0, Double(nextAttempts - 1))
            } else {
                delay = 30.0
            }
            retryRecords[key] = RetryRecord(attempts: nextAttempts, nextEligibleDate: now.addingTimeInterval(delay))
        }
    }

    public func currentRetryRecord(for identity: MenuBarItemIdentity) -> RetryRecord? {
        retryRecords[identity.persistenceKey]
    }

    /// Evaluates current menu bar snapshots against user preferences and produces a safe reconciliation plan.
    /// - Parameter rescueOnly: When true (used for all background/automatic Watchdog triggers), ONLY rescues
    ///   items that should be `.shown` yet are genuinely trapped `isOffscreen == true`. Never touches hidden/alwaysHidden items.
    /// - Parameter isPeriodic: True for the timer's checks, which wait longer each time an icon does not stay rescued.
    public func planActions(
        items: [MenuBarItemSnapshot],
        preferences: BarTidyPreferences,
        geometry: SpacerGeometry,
        now: Date = Date(),
        rescueOnly: Bool = false,
        isPeriodic: Bool = false
    ) -> ReconcilePlan {
        // Circuit breaker 1: never act on an inconsistent/mid-transition spacer layout.
        guard SectionClassifier.isGeometryConsistent(geometry) else {
            return ReconcilePlan(actions: [], needsTemporaryExpand: false)
        }

        recentlyRelaunchedOwners = recentlyRelaunchedOwners.filter { _, launchTime in
            now.timeIntervalSince(launchTime) <= relaunchGraceWindow
        }

        var actions: [ReconcileAction] = []
        var unruledRescueCount = 0
        var needsExpand = false

        for item in items {
            let ownerKey = item.identity.ownerKey
            let previousIDs = knownWindowIDsByOwner[ownerKey] ?? []
            let isBrandNewWindow = hasEstablishedBaseline && !previousIDs.contains(item.windowID)
            // A new icon that is still out of sight stays new, so that a rescue that failed is tried again.
            if !isBrandNewWindow || !item.isOffscreen {
                knownWindowIDsByOwner[ownerKey, default: []].insert(item.windowID)
            }

            guard !item.isSystemImmovable else { continue }

            if let record = retryRecords[item.identity.persistenceKey], now < record.nextEligibleDate {
                continue
            }

            let explicitRule = preferences.explicitRule(for: item.identity)
            let desired = preferences.desiredSection(for: item.identity)
            let isRelaunched = recentlyRelaunchedOwners[ownerKey] != nil

            // Background Watchdog mode: strictly rescue items that WANT to be .shown but are trapped offscreen!
            if rescueOnly {
                if item.currentSection == .shown && !item.isOffscreen {
                    rescueAttempts.removeValue(forKey: item.identity.persistenceKey)
                }
                if isPeriodic, let record = rescueAttempts[item.identity.persistenceKey], now < record.nextEligibleDate {
                    continue
                }
                if desired == .shown && item.isOffscreen {
                    if explicitRule == .shown || (preferences.autoHealOnAppLaunch && (isRelaunched || isBrandNewWindow)) {
                        if explicitRule == nil { unruledRescueCount += 1 }
                        actions.append(ReconcileAction(item: item, destination: .shown, reason: .rescuedRelaunchedApp))
                        needsExpand = true
                    }
                }
                continue
            }

            // Full alignment mode (explicit user "Rescue All"): enforce user rules cleanly.
            if let explicitRule {
                let effectiveDesired: MenuBarSection = (explicitRule == .alwaysHidden && !preferences.alwaysHiddenEnabled)
                    ? .hidden
                    : explicitRule

                // Note: in full alignment mode (startup / explicit sync), evaluate hidden vs alwaysHidden cleanly
                // using WindowServer coordinates (now sourced from CGSBridge directly).

                if item.currentSection != effectiveDesired || (effectiveDesired == .shown && item.isOffscreen) {
                    let reason: ReconcileReason = (effectiveDesired == .shown && (isRelaunched || item.isOffscreen))
                        ? .rescuedRelaunchedApp
                        : .enforcingUserRule
                    actions.append(ReconcileAction(item: item, destination: effectiveDesired, reason: reason))
                    if item.isOffscreen || !geometry.isHiddenExpanded || !geometry.isAlwaysHiddenExpanded {
                        needsExpand = true
                    }
                }
                continue
            }

            if preferences.autoHealOnAppLaunch && desired == .shown && item.isOffscreen {
                if isRelaunched || isBrandNewWindow {
                    unruledRescueCount += 1
                    actions.append(ReconcileAction(item: item, destination: .shown, reason: .rescuedRelaunchedApp))
                    needsExpand = true
                }
            }
        }
        hasEstablishedBaseline = true

        // Circuit breaker 2: if a sudden wave of unruled items all appear offscreen simultaneously,
        // assume a transient spacer/display glitch and abort to prevent hijacking the user's cursor.
        if unruledRescueCount > maxUnruledRescuesPerPass {
            return ReconcilePlan(actions: [], needsTemporaryExpand: false)
        }

        return ReconcilePlan(actions: actions, needsTemporaryExpand: needsExpand)
    }

    private func clearBackoff(forOwner ownerKey: String) {
        let prefix = "\(ownerKey)#"
        retryRecords = retryRecords.filter { key, _ in !key.hasPrefix(prefix) }
        rescueAttempts = rescueAttempts.filter { key, _ in !key.hasPrefix(prefix) }
    }
}
