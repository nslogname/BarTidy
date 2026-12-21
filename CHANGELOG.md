# Changelog

All notable changes to **BarTidy** will be documented in this file.

## [0.2.7] - Unreleased

Build 26: Every version surface (check-for-updates panel, settings header and General page) now reads both `CFBundleShortVersionString` and `CFBundleVersion` from the running bundle and shows `0.2.7 (26)`-style strings. The up-to-date panel no longer displays the remote release tag as the current version when upstream has not published the local version yet; update comparison keeps using the bundle marketing version. The hosted scan keeps a status item whose extras bar is momentarily anchored to another display, instead of silently dropping it when its owner has no copy on the preferred bar (intermittently hid items like LunarBar or Clipy from the layout list on multi-display setups). Finish the ScreenCaptureKit crash fix: whole menu-bar-window captures are copied into self-owned bitmaps before the next capture can recycle their buffer, a failed copy no longer falls back to the shared image, and saved baselines load as plain self-owned bitmaps instead of lazily-decoded ImageIO images whose decode-cache entry could be freed before a later draw (`rip_image_data_key_is_equal`, SIGSEGV).

Build 24: Stop periodically moving folded icons onto every display for sampling. Keep explicit baseline capture, live glyph and title comparisons, and use an in-memory Dock badge reference for unambiguous single-item apps. A fully folded item with no readable signal cannot report visual-only changes. Fix a crash (SIGSEGV in `CGContextDrawImage`) caused by drawing ScreenCaptureKit captures whose shared buffer macOS had recycled; live captures are now copied into self-owned bitmaps before any `await`. Folded layout repair now follows a rule's matching key that still sits outside its destination zone, so an app whose item re-registered under a new key (an old key left inside the destination) is no longer masked as already placed.

Build 23: Retain the upstream macOS 27 MenuBarAgent restart for explicit layout changes, with an eight-second cooldown. Temporary reveals, background reconciliation and watch updates use readiness checks without restarting the system menu bar.

Build 22: Keep the hosted Popup Bar and hidden layout draft in saved order across startup scans. Resize the open panel when the first item list arrives.

Build 21: One click in the Popup Bar temporarily reveals the chosen icon and forwards one click to its stable replica on the same display. The native menu opens from the menu bar, not from a copy. When auto-collapse is enabled, the item returns near its original neighbors after standard menus and submenus close. The panel resizes as previews load and shifts to fit the display. Hosted layout changes now check readiness instead of waiting fixed intervals. Background accessibility reads keep the click handler independent of full discovery scans. Layout drafts exclude temporary reveals so applying an unrelated change does not pin those items.

Build 16: A second click during restoration can re-show the same target. Missing replica frames are retained per display for at most two seconds. Duplicate names are numbered after merging folded and visible icons. Standard menu windows protect a forwarded icon during interaction. Restoration checks the owner, click generation and resulting section. Timed alerts can expire without a screenshot; accessibility failures defer restoration. Title-only baselines are labeled.

Removed the toggle tooltip, retained accessibility help, separated manual reveals from concurrent alerts, and scoped click deduplication and tooltip checks to their display. Per-process capture indices are independent of persistence keys. Small inset badges and neutral theme inversion have regression coverage.

### Added
- **Icon change alerts**: Settings → General → **Icon Change Alerts** can watch selected menu bar items. When a watched icon no longer matches its saved default look — including a red dot, color, shape, state, or unread badge — BarTidy puts that real icon back on the main menu bar without expanding the whole bar. **Show for a duration** keeps it visible from 10 seconds to 60 minutes (default 30 seconds) and then hides it again, even if the icon still looks different. **Keep showing until it looks default again** leaves it on the main bar until the icon matches the saved look. **Save current icons as the default look** records a new baseline. Each watched item is judged on its own identity.
- **Identity-based watching**: Each watched item is tracked by its persistence key (`bundle id` plus item index or title hint), not by how the glyph looks. Two look-alike icons, such as two WeChat copies, stay separate: a change on the unwatched copy does not reveal it, and does not hide or show the watched copy by mistake.
- **Hidden-item sampling without unfolding the bar**: Watch captures read MenuBarAgent slots by process ID and reject empty crops or neighbor slivers. Missing pixels alone never move a watched item during periodic checks.

### Changed
- **Screen Recording is required for icon change alerts**: Previews can still fall back to app icons, but watching a live glyph needs both Accessibility and Screen Recording.
- **Local self-signed builds pin identifier and certificate leaf**: `build-app.sh` looks up the local signing certificate at build time and writes a designated requirement of bundle identifier plus that certificate leaf. The fingerprint is not stored in the repository. Local rebuilds omit the hardened runtime so MenuBarAgent preferences stay readable. A clone without this Mac's certificate still compiles and can sign ad-hoc or with another identity.

### Fixed
- **Hidden and Always Hidden items bouncing back to Shown**: Layout apply and reconcile now move the item that is actually on the bar, including aliases such as a hosted extra whose saved MenuBarAgent key differs from the bundle ID. HiddenSpacer is restored when it is missing, so Hidden and Always Hidden stay collapsed after Apply, after reopening Layout, and after relaunch.
- **Watch capture flashing folded icons**: Periodic watch captures no longer expand the Hidden zone or open the overflow just to sample a glyph. Only watched items that still have no live crop are shown, and matching items return to their saved zone after the sample.
- **Secondary display showed the native Hidden items**: The Hidden spacer stays at least 36pt under half of the narrowest attached display, so macOS does not drop it or paint the next Hidden item on top of it. A short second spacer sits on the Hidden side of that divider and still fits on the narrow display. Each wider display also gets its own near-half overflow spacer, placed further into the Hidden zone and dropped by macOS on narrower screens.
- **Popup Bar opened on the wrong display**: Clicking or hovering `•••` on a secondary display now opens the Popup Bar on that display. Clicking `•••` on another display while the Popup Bar is open moves it to that display instead of leaving it behind or dismissing it. The click location is locked when the button goes down, so a later cursor move cannot send the panel to the wrong screen.
- **Secondary-display Popup clicks missed the real icon**: Click forwarding now uses the display that opened the Popup Bar, picks that display's replica of the same item, and collapses again if the click cannot be delivered. A main-screen rectangle no longer rejects negative or off-primary coordinates.
- **Popup clicks expanded the native Hidden zone**: Clicking an icon in the Popup Bar no longer lengthens every Hidden spacer. BarTidy reveals only that item if it was concealed, forwards the click on the trigger display, then puts the item back. Overflow fillers stay immediately left of HiddenSpacer, so a Hidden item cannot sit in the visible gap beside the divider.
- **Hosted menu bar slots mixed across displays**: Slot visibility and icon crops now match the containing bar in both X and Y, so a stacked or secondary bar is not dropped by a global `y ≈ 0` check and is not cropped from another screen.
- **Watch crop missed a badge**: A changed process-specific title now counts as a mismatch even when a partial crop still looks like the baseline.
- **Small glyph changes were averaged away**: Pixel comparison now ignores transparent crop padding, so a red dot, recolor, or reshaped glyph is not diluted below the threshold. A tiny fill drift still matches.
- **Hidden items flashed after launch or app restart**: Startup no longer expands Hidden just to refresh previews. Background rescue now puts a Hidden or Always Hidden item back if it reappears on the Shown side, including after a managed app relaunches. Unknown samples interrupt mismatch confirmation without extending a timed alert. Hover and `•••` clicks replace stale replica frames instead of keeping a previous display's slots. **Auto-collapse after clicking in Popup Bar** again controls whether the clicked hidden icon stays on the main bar.
- **Watched icons revealed after restart even when they had not changed**: The same glyph captured from a 30pt secondary bar and a 33pt built-in bar is aligned before comparison, so bar-height padding is not treated as a new badge. A single mismatch waits for one confirming sample. Quitting BarTidy keeps Hidden spacers collapsed, so a relaunch does not expand every hidden icon first.

## [0.2.6] - 2026-12-21

### Fixed
- **Layout changes did not take effect on macOS 27**: MenuBarAgent reads saved item positions only when it starts, so moving an icon into the Hidden zone and applying the layout updated the saved positions but left the icon where it was. BarTidy now restarts MenuBarAgent after it writes positions that changed. The menu bar flickers for a few seconds on apply, and repeated restarts are limited to one every 8 seconds. If the restart fails, the log asks you to log out and back in.

## [0.2.5] - 2026-12-19

### Added
- **Hidden divider removed while expanded (macOS 27)**: On the hosted menu bar, the hidden spacer is removed while the Hidden zone is expanded and recreated when it collapses, so nothing is left to hover or click. The gap before the first Shown item drops from about 33pt to about 11pt. Layout moves still keep the spacer, since they read its position. Disable with `defaults write com.bartidy.app removeHiddenSpacerWhenExpanded -bool NO`.

### Changed
- **Local builds use Developer ID when available**: `build-app.sh` signs with the `Developer ID Application` identity if one is installed, so Accessibility and Screen Recording grants survive reinstalls. It falls back to `BarTidy Local Dev`, then ad-hoc.

### Fixed
- **Update check rejected four-part versions**: The version parser accepted at most three components, so `v0.2.4.1` failed with "Invalid release version tag". The fourth component is now read as a revision. Versions already installed as 0.2.4.1 need a one-time manual update to 0.2.5.
- **Hover-to-expand did nothing on macOS 27**: The toggle's on-screen rect came from its status window, which reports a stale frame on hosted menu bars. It now uses the button's accessibility frame. The same rect also picks the slot used for padding.
- **Misrouted tooltips below the bar**: A tooltip of a folded app's icon is dismissed when the cursor is not over that app's icon, including tooltips up to 90pt below the bar. Genuine tooltips are kept while the cursor stays on the icon.

## [0.2.4] - 2026-12-19

### Added
- **macOS 27 hosted menu bar support (`HostedMenuBarReader`, `MenuBarAgentLayout`)**: On macOS 27, status items are drawn by MenuBarAgent in one bar window. BarTidy now reads the visible items through Accessibility, gives folded items stable synthetic IDs, and reads and writes item order in the MenuBarAgent position preferences.
- **Menu bar spacing presets**: Settings → General → "Menu bar icon spacing" offers System default / Comfortable / Compact / Tight. Applying a preset writes `NSStatusItemSpacing` and `NSStatusItemSelectionPadding` and reads them back to verify. Apps that own menu bar items are relaunched only after confirmation, through a graceful quit (never a force quit).
- **Single-instance guard (`SingleInstance`)**: A second launch hands off to the running instance, which opens its Settings window, and then exits. `scripts/install-local.sh` waits for the old process to exit before launching the new one.
- **Stray tooltip sweeper (`StrayTooltipSweeper`)**: Dismisses AppKit tooltip windows that appear under the wrong item (for example, a folded app's tooltip shown near the `•••` toggle).
- **Developer ID packaging (`scripts/notarize.sh`)**: Builds, signs, notarizes, staples and verifies a Universal DMG.

### Changed
- **Popup Bar controls**: Removed the 👁 and ↔ buttons. The Popup Bar now shows only the hidden section.
- **Toggle icon while Popup Bar is open**: The `•••` toggle shows the hollow `○○○` icon while the Popup Bar is open.
- **Spacing notice in Layout Manager**: Shown when the spacing is cramped and icons are captured.
- **Universal build**: `build-app.sh --universal` uses a separate SwiftPM scratch path per architecture, since newer SwiftPM writes both slices to the same bin directory.
- **Developer ID signing**: `build-app.sh` adds the hardened runtime and a secure timestamp for `Developer ID Application` identities, and no longer falls back silently to an unsigned runtime.

### Fixed
- **Popup Bar showed only some icons**: Folded items were captured as transparent images and cached. Transparent crops are now rejected, the items are rescanned before capture, and blank cached icons are not reused.

### Known Issues
- The root cause of hover tooltips being misrouted to a folded app's item is not confirmed. The sweeper only dismisses them, within about 0.4 seconds.
- macOS 14, 15 and 26 behaviour has not been verified on hardware. See the README "macOS Version Differences & Known Issues" section.

## [0.2.3] - 2026-12-08

### Added
- **Menu bar spacing check (`MenuBarSpacing`)**: Settings → General → System Integration now detects leftover `NSStatusItemSpacing` / `NSStatusItemSelectionPadding` overrides (usually written by other menu bar tools, causing cramped or uneven icons) and offers a one-click **Restore System Default Spacing** button. BarTidy never writes custom spacing values.

### Changed
- **Tighter `•••` toggle**: The toggle status item is now 22pt wide (was 24pt), giving the same ~2.5pt side padding as system items like Wi-Fi.

### Fixed
- **Item dropped at the end of a zone landed second-to-last**: Cross-section drop points now stay within 2pt of the spacer edge, so an item moved to the end of Hidden / Always Hidden (or the start of Shown) lands in place on the first apply instead of crossing the flush neighbor's midpoint. Cross-section moves also get a follow-up placement step that is skipped when the item already sits in place.
- **Manually hidden items pulled back to Shown on launch**: The first reconcile pass after BarTidy starts now records existing windows as a baseline instead of treating every item as a newly spawned window.
- **Preferences lost on decode failure**: An unreadable `preferences.json` is moved to `preferences.json.bak` (and logged) before defaults are used, so the next save can no longer overwrite the user's rules.
- **Index-key rules ignored during full alignment**: Rules saved under `owner#index` are now enforced as explicit rules after the item gains a hint title, matching the existing fallback in `desiredSection`.
- **Duplicate identities for multi-instance apps**: Items of the same app sharing a window title fall back to index keys, and Popup Bar click forwarding targets the exact window first.
- **Toggle undone mid-operation**: Expand/collapse clicks are ignored while a reconcile, layout apply, or preview refresh is restoring its own expansion state.
- Reconcile moves re-read spacer geometry before each drag, an interrupted layout apply is logged as incomplete, and auto-collapse detects the menu bar on whichever display the cursor is on.

### Removed
- Dropped "configurable icon spacing" and "per-display profiles" from the roadmap.

## [0.2.2] - 2026-12-04

### Changed
- **Redesigned Update Window (`UpdateWindow`)**: Replaced the plain `NSAlert` update dialog with a native macOS SwiftUI window featuring a transparent titlebar, version transition pills (`current → latest`), publication date, an inline `brew upgrade --cask bartidy` copy bar with live feedback, and unified compact cards for up-to-date and error states.
- **Markdown Release Notes Rendering (`ReleaseNotesParser`)**: Added a zero-dependency Markdown block parser and inline formatter so GitHub release notes render cleanly with headings, lists, bold/inline code, and scrollable copyable code blocks instead of raw truncated Markdown text.

## [0.2.1] - 2026-12-04

### Changed
- **Redesigned App Icon**: Updated the macOS application icon to a Swiss minimalist stacked-bar design.

### Fixed
- **Multi-instance icon reordering (e.g. dual QQ)**: Locked each planned `persistenceKey` to its concrete `CGWindowID` during `applyDraftChanges()`, preventing multi-instance apps from swapping `#0` / `#1` identities mid-batch and bouncing back to their original positions.
- **Intra-section rightmost drop point**: Added `SectionClassifier.intraSectionRightmostDropPoint` so dragging an item to the rightmost movable slot of Shown, Hidden, or Always Hidden lands accurately (staying left of system-pinned items like Clock and sentinel spacers) while preserving touching-spacer safety for cross-section moves.

## [0.2.0] - 2026-12-04

### Added
- **Built-in Update Checker (`UpdateChecker`)**: Pure-Swift GitHub Releases API check with semantic version comparison, direct `.dmg` download link, release notes preview, and one-click `brew upgrade --cask bartidy` copy.
- **Update UI across 5 languages**: Added Settings → Software Updates section (current version, manual check, optional non-intrusive auto-check on launch), header update badge, and menu bar right-click **"Check for Updates…"** item.
- **Local trusted install helper (`scripts/install-local.sh`)**: Automates building and installing with a locally trusted code-signing identity to preserve macOS TCC permissions across local rebuilds.

### Fixed
- **Crash after sleep/wake or app relaunch (`SIGTRAP`)**: Replaced `Dictionary(uniqueKeysWithValues:)` calls in `MenuBarScanner`, `AppState`, and `IconCaptureEngine` with safe key deduplication and valid-PID filtering (`pid > 0`), preventing assertion crashes when `NSWorkspace.shared.runningApplications` transiently reports duplicate PIDs.

### Changed
- Shortened the right-click context menu Settings item to concise Apple-standard labels (`设置…` / `設定…` / `Settings…` / `設定…` / `설정…`).

## [0.1.0] - 2026-12-03

### Added
- **Three-zone menu bar management**: Shown, Hidden, and Always Hidden zones driven by sentinel `NSStatusItem` spacers with Bartender-style solid/hollow three-dot (`•••` / `○○○`) toggle icon and clean `6pt` expanded gap.
- **Self-healing Watchdog (`ReconcilerEngine`)**: Stable cross-restart item identity, `NSWorkspace` launch/terminate monitoring, `rescueOnly` background mode, and circuit breakers to rescue relaunched apps trapped behind collapsed spacers without flickering.
- **Draft Layout Editor**: Zero-flicker simulated menu bar strips with live spring-animated drag reordering, right-click nudging, and LCS minimal-diff batch apply.
- **Secondary Popup Bar**: Apple continuous-corner (`Squircle`) glass panel with 1:1 `ScreenCaptureKit` icon previews and cursor-guarded click forwarding.
- **5-language live localization**: Follow System, 简体中文, 繁體中文, English, 日本語, and 한국어.
- **Universal DMG packaging & GitHub Actions**: Automated CI testing and Universal (`arm64` + `x86_64`) `.dmg` release builds with `SHA256SUMS.txt`.
