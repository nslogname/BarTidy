# Changelog

All notable changes to **BarTidy** will be documented in this file.

## [1.2.1] - 2027-01-02

### Fixed
- **False "icon not visible" message after unlocking (macOS 26 and earlier)**: when BarTidy started while the screen was locked or asleep, it reported that its icon could not be seen in the menu bar. It now checks only once the screen is in use.

## [1.2.0] - 2027-01-02

### Added
- **New version hints**: BarTidy now looks for a new version once a day, not only at startup. When there is one, ••• gets a small red dot and a card opens below it once, with View Update, Later and Skip This Version. The card does not take the focus and closes by itself.

### Changed
- **New app icon**: three dots sliding behind a panel, in black and white. It replaces the small drawing of a menu bar, which was hard to make out at small sizes. The installer window has matching colors.
- **New Settings window**: a sidebar with Layout, Reveal & Appearance, General, Permissions & Log and About replaces the three tabs. The reveal mode is picked from small pictures, the Layout Manager strips have a neutral dark look, Revert and Apply appear at the bottom while there are unapplied changes, and search and refresh are in the title bar.

- **Less work in the background**: while the menu bar stays the same, BarTidy no longer scans it again and again, and it closes the Settings window and the Popup Bar completely instead of keeping them around.
- **Shorter slide on macOS 27**: on screens without a notch, icons that open in the menu bar slide in from nearby, no longer from the far left.

### Fixed
- **Apps that were not running changed places after Apply (macOS 27)**: Apply only numbered the icons in the menu bar, so an app you started later could come back in another place or even another zone. It now keeps its zone and its place beside the same icon.

## [1.1.0] - 2027-01-02

### Added
- **Always Hidden in the Popup Bar**: `Option`+click ••• now shows the Always Hidden icons in the Popup Bar too, left of a thin divider. Before, this opened both zones in the menu bar, where the icons often did not fit.
- **Global shortcut**: open or close the Hidden zone from any app. Record it under Settings → General; none is set by default.

### Changed
- **Popup Bar clicks bring out only the icon you clicked**: it appears in the menu bar with its menu open and goes back a few seconds after you are done with it or leave its app. The other hidden icons stay hidden. Suggested by @wlzh in #1.

### Fixed
- **Icons mistaken for their neighbors on macOS 26**: when BarTidy checked the menu bar while icons were sliding, it could take one icon for another, show the wrong preview, or open the hidden zones for a moment.
- **Cut-off, overlapping or missing icon previews on macOS 27**: BarTidy took them while the icons were still sliding, so a preview could show part of the icon next to it. It now waits until the menu bar stands still, and keeps the old preview when a Live Activity pill covers the icon.
- **Hidden icons opened under the app menus (macOS 14-26)**: with so many Shown icons that some were covered by the front app's menus, Automatic mode still found room in the menu bar. It now uses the Popup Bar then.
- **Icons landing in the wrong zone (macOS 14-26)**: when BarTidy moved several icons in a row, at startup or with Apply, it did not wait for the menu bar to stop sliding, so Hidden icons could end up in Always Hidden.
- **Icons not moved on a full menu bar (macOS 14-26)**: when the opened zones did not fit beside the app menus, BarTidy left icons where they were without saying so, or moved them into the wrong zone. This affected Self-Heal, the alignment at startup and Apply.
- **Lost clicks (macOS 26 and 27)**: about one click in 25 on ••• or on an icon in the Popup Bar did nothing, because BarTidy captured the menu bar each time the Popup Bar opened and macOS can drop a click right after that. It no longer does that.
- **Old badges in the Popup Bar (macOS 26 and 27)**: after you read your messages, the Popup Bar went on showing the unread count. An icon you open from the Popup Bar now stays in the menu bar while its app is in front, and BarTidy updates its picture before hiding it again. Icons are also updated before an opened zone closes by itself.
- **Hidden icons missing after their app restarted (macOS 27)**: they were gone from the Popup Bar and the Layout Manager until the zone was opened in the menu bar.
- **Automatic mode using the Popup Bar despite enough room (macOS 27)**: BarTidy could take a hidden icon for as wide as the space it folds the zone with, and then never opened the zone in the menu bar again.

## [1.0.4] - 2026-12-30

### Fixed
- **⌘R, ⌘U and ⌘, in BarTidy's windows**: they only worked while the right-click menu of ••• was open. ⌘R now runs Self-Heal, ⌘U checks for updates and ⌘, opens Settings.
- **Shortcuts shown as a second Control Center**: the menu bar item of the Shortcuts app now has its own name and symbol. System items BarTidy does not know no longer use the Control Center symbol either.
- **Control Center on macOS 26** is now shown as pinned. macOS does not let it move, but BarTidy offered to move it and kept retrying.
- **Time Machine shown as a blank SystemUIServer icon** when its real icon cannot be captured: it now has its own name and symbol. On macOS 27, or without Screen Recording, macOS does not say which icon it is, so it gets a generic symbol instead.
- **Possible crash when drawing icon previews**: BarTidy kept screenshots in memory that macOS may reuse. It now copies each one right away. Reported by @wlzh in #1.
- **Version shown when BarTidy is up to date**: it is now the installed version instead of the latest release.

## [1.0.3] - 2026-12-30

### Fixed
- **Apply and Revert staying greyed out**: when the macOS screen capture service did not answer, BarTidy waited for it forever, which blocked the Layout Manager and the ••• icon and could leave hidden icons on show. BarTidy now stops waiting after a few seconds and uses the saved icons or the app icons, and the Watchdog log says so.
- **⌘Q and ⌘W in BarTidy's windows**: ⌘Q now quits BarTidy and ⌘W closes the window. Neither did anything before.

## [1.0.2] - 2026-12-30

### Added
- **Menu bar layout access (macOS 27)**: macOS 27 keeps the icon order in a protected folder. The permission guide, the Permissions tab and the Layout Manager now ask for access to it, which takes one click on Allow. Full Disk Access is not needed.
- **Installer window**: the DMG now opens with a background, an arrow to the Applications folder and BarTidy's own disk icon.
- **Release notes in Chinese and English**: the update window shows the Chinese text first and the English text below it.

### Fixed
- **Apply did nothing on macOS 27 (#2)**: without access to that folder, BarTidy could not move or hide any icon and did not say so. Apply now asks for the access.
- **Apps outside the Applications folder (macOS 27)**: macOS saves their icons under another name, so BarTidy could not move them. BarTidy itself could not arrange anything when it was installed in `~/Applications`.
- **Hidden icons still showing (macOS 27)**: on a display without a notch and with few icons, hidden icons appeared next to the app menus. The same happened to Always Hidden icons while the Hidden zone was open.
- **macOS 14-26: Shown icons that hide by themselves** — An icon from the Shown zone that slips into a hidden zone is now put back within seconds, even when its app did not relaunch. Before, it stayed hidden until you clicked Self-Heal or switched Spaces.
- **••• moving past other icons (macOS 27)**: moving an icon to Shown and back in the Layout Manager could leave the ••• icon one place further to the right.
- **Right-click menu of the ••• icon**: Self-Heal, its first item, could be folded away behind a small arrow.

## [1.0.1] - 2026-12-29

### Fixed
- **Icons shown in the wrong place and not moved by Apply (macOS 27)**: macOS keeps the saved position of an icon that its app has since renamed, and BarTidy could take that old entry for the icon's own. The Layout Manager then showed the icon in the wrong place, and Apply moved the old entry instead of the icon. BarTidy now tells them apart by the neighboring icons, and after Apply it checks where the icon ended up and corrects the move if needed (the menu bar then restarts more than once).
- **Hidden icons reordered after a relaunch (macOS 27)**: icons that BarTidy moved back into their zone together, e.g. after icons were ⌘-dragged while it was not running, ended up sorted by app identifier. They now keep their order.
- **Endless "preparing" spinner (macOS 27)**: after BarTidy moved icons back by itself, the Layout Manager kept showing the progress text and hid the Apply button.

## [1.0.0] - 2026-12-29

Starts the 1.x line for macOS 14 and later. A later 2.x line will require macOS 27; 1.x then continues for macOS 14-26 with fixes for serious bugs only.

### Added
- **Choose where new icons go (macOS 27)**: The "New Apps Default" label in the Layout Manager is now a marker you can drag into any zone, between any two icons. The icon of an app BarTidy has not seen before appears there, usually at once and even if the app creates it late; later manual moves are kept. An app that names its icon can take about 10 s longer. A further icon of a known app joins that app's other icons. MenuBarAgent is restarted only if the move did not take effect.

- **⌘-drag icons into any zone in the menu bar**: Every zone opens while you ⌘-drag an icon and closes again once the cursor leaves the menu bar. BarTidy now remembers the zone you drop an icon in; before, the next alignment moved it back. On macOS 27, icons of apps that are not running also keep their zone after a drop. You can turn off the opening under Layout → Options.
- **Gaps between icons (macOS 27)**: Layout → Gaps adds empty space to the menu bar, 1–80 pt wide, optionally with a line, dot or symbol in a color of your choice. Drag a gap between any icons in the Layout Manager and click Apply; width and style change at once. Gaps are not listed in the Popup Bar.
- **Automatic reveal mode**: BarTidy opens the Hidden zone in the menu bar when its icons fit and uses the Popup Bar only when they do not, for example beside a notch. This is the new default and also replaces the earlier "Expand in Menu Bar" setting; choose "Menu bar" to keep that behavior.
- **Zone dividers**: Layout → Options can show a line where the zones meet while they are open. On macOS 27 the lines always show while you ⌘-drag an icon with every zone open.
- **Sort a zone by name**: The ↑↓ menu of each zone in the Layout Manager sorts it A–Z or Z–A. Fixed system icons, gaps and the new-apps marker keep their places, and nothing changes in the menu bar until you click Apply.
- **Room left in the menu bar**: The Layout Manager shows about how many more icons fit into the Shown zone and updates while you edit.
- **Permission guide**: While a permission is missing, BarTidy opens a guide on launch with the steps for your macOS version and updates it as you grant access. Accessibility is required, so the guide returns on the next launch if you choose Later. Screen Recording is optional; continue without it and the guide no longer opens for it.
- **Choose how the “System & App Protection Override” indicator looks (macOS 27.3+)**: macOS keeps it in the menu bar while any app uses Accessibility access, including BarTidy, and never folds it. General settings now offers three choices: hide it, show the Live Activity pill, or show the icon. BarTidy changes nothing until you choose. While hidden, the icon is removed again when macOS brings it back, for example after a MenuBarAgent restart. The way the icon is removed comes from [Disbar](https://github.com/stuible/disbar) (MIT).

### Changed
- **Updates match your macOS version**: The update checker now lists GitHub releases and offers the newest one your macOS can run: 1.x on macOS 14-26, up to 2.x on macOS 27 and later. Drafts, prereleases and tags that are not versions are skipped. Versions before 1.0.0 do not have this check and may offer a 2.x release that macOS 14-26 cannot open, so update to 1.0.0 first.
- **Updates install themselves**: **Update & Relaunch** downloads the new version, checks its signature, replaces the app and reopens it, using [Sparkle](https://sparkle-project.org). You can cancel while it downloads; if it fails, you can still download the DMG. Versions before this one need one last manual install.
- **Icon spacing explains its limit on macOS 27**: The setting now says that it does not affect system icons such as Wi-Fi, Control Center and the clock.
- **Enable Always Hidden Zone moved**: It is now under Layout → Options instead of General.

### Fixed
- **Default zone for new apps had no effect on macOS 27**: Choosing Hidden did nothing, and icons of `LSUIElement` apps were never noticed because macOS posts no launch notification for them. Always Hidden can now be chosen too.
- **Names of folded apps popped up near the menu bar (macOS 27)**: Icons that do not fit are stacked under the « button, so touching it opened a folded app's tooltip, such as JetBrains Toolbox, about a second later. BarTidy now tries to cancel it before it opens, also for a few seconds after the zone collapsed and « disappeared; any that still appear are closed.
- **Misplaced tooltips stayed open (macOS 27)**: The tooltip of a folded app, such as JetBrains Toolbox, was never closed once that app had relaunched, for example after an update, was never retried when the first attempt failed, and was ignored when it opened more than 90pt below the top of the screen. All three cases are handled now, and tooltips are checked every 0.15 s while the cursor is near the menu bar and for 4 s after it leaves.
- **Auto-collapse closed the menu or popover you were using**: The Hidden zone collapsed a few seconds after the cursor left the menu bar, even while an icon's window was still open, which closed that window too. It now waits until the window is closed. Collapsing by hand still works at any time.
- **Icons of relaunched menu bar apps were not rescued (macOS 14-26)**: macOS posts no launch notification for `LSUIElement` apps, which most menu bar apps are, so an icon that came back behind the spacers stayed there until you used Self-Heal. BarTidy now notices these apps as well, and checks once more about 9 seconds after launch for apps that create their icon late.
- **Short menus did not hold back auto-collapse (macOS 14-26)**: A menu with a single item was not recognized as open, so the zone collapsed and took the menu with it.
- **Icons covered by app menus went missing (macOS 14-26)**: When the menus of the front app reach over an open zone, macOS stops drawing the icons there. BarTidy then left them out of the Popup Bar, and clicking one did nothing. They now stay in the list and open on click.
- **macOS 26 was treated like macOS 27**: BarTidy looked for the macOS 27 menu bar service, which macOS 26 does not have, and made its spacers too narrow to push icons off wide screens. macOS 26 now uses the same way of hiding and moving icons as macOS 14 and 15.
- **Icons counted in the wrong zone after launch (macOS 26)**: BarTidy read the icon positions before its spacers had moved, so the Hidden zone looked empty until the next refresh.
- **Popup Bar opened late (macOS 27)**: BarTidy asked every running app for its icons before the Popup Bar appeared, which took 0.5 s or more. It now opens at once and refreshes the icons in the background.
- **Hidden icons stayed in the menu bar after collapsing (macOS 27)**: When any new icon appeared while the Hidden zone was open, for example after turning on Bluetooth in the menu bar, macOS renumbered every icon except BarTidy's divider, which is out of the bar at that moment. Hidden icons then ended up on the wrong side of it. BarTidy now puts them back.
- **Popup Bar clicks did nothing for icons that do not fit (macOS 27)**: macOS folds such icons behind the « button even while their zone is open. BarTidy now opens « for the click, and forwards clicks sooner because it no longer asks every running app first.
- **A click opened the Popup Bar instead of closing the zones**: In Popup Bar mode, zones opened with an Option-click now close with one more click.
- **Layout Manager explained a marker that is not there (macOS 14-26)**: The hint about the new-apps marker now only shows on macOS 27.
- **Option-click did not open the Always Hidden zone (macOS 27)**: macOS delivers menu bar clicks without their modifier keys, so an Option-click only opened the Hidden zone. BarTidy now reads the keyboard as well.
- **Settings window went behind other windows after Apply (macOS 27)**: Restarting MenuBarAgent made macOS activate another app. The window now returns to the front.
- **New icons pushed Shown icons into the Hidden zone (macOS 27)**: MenuBarAgent raises the positions of neighboring icons when it registers a new one. BarTidy now puts them back.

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
