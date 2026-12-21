<div align="center">

<img src="docs/images/app-icon.png" width="112" height="112" alt="BarTidy App Icon" />

# BarTidy

**A lightweight, open-source macOS menu bar manager in pure Swift. It keeps every icon in the zone you chose, including after an app quits and relaunches.**

[English](README.md) · [简体中文](README.zh-CN.md)

[![macOS](https://img.shields.io/badge/macOS-14.0%2B-007AFF?style=flat-square&logo=apple)](https://github.com/nslogname/BarTidy/releases)
[![Swift](https://img.shields.io/badge/Swift-5.9%20%2F%206-F05138?style=flat-square&logo=swift)](https://swift.org)
[![CI](https://github.com/nslogname/BarTidy/actions/workflows/ci.yml/badge.svg)](https://github.com/nslogname/BarTidy/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/nslogname/BarTidy?style=flat-square)](https://github.com/nslogname/BarTidy/releases/latest)
[![License: MIT](https://img.shields.io/badge/License-MIT-green.svg?style=flat-square)](LICENSE)

</div>

---

<table>
  <tr>
    <td width="25%" valign="top">
      <h3>🎯 3-Zone Control</h3>
      Sort items into <b>Shown</b>, <b>Hidden</b> and <b>Always Hidden</b>, switched with a <code>•••</code> / <code>○○○</code> toggle.
    </td>
    <td width="25%" valign="top">
      <h3>🩺 Self-Healing</h3>
      When an app relaunches and its icon lands offscreen, BarTidy moves it back into the zone you assigned.
    </td>
    <td width="25%" valign="top">
      <h3>✨ Layout Manager</h3>
      Rearrange icons with live previews of the real menu bar, then press <b>Apply</b> once. Only the moves that are needed are made.
    </td>
    <td width="25%" valign="top">
      <h3>🧭 Version-Aware · 5 Languages</h3>
      Separate code paths for macOS 14/15, 26 and 27. EN / 简中 / 繁中 / 日本語 / 한국어, switchable live.
    </td>
  </tr>
  <tr>
    <td width="25%" valign="top">
      <h3>👁 Icon Change Alerts</h3>
      Watch a hidden icon by app identity. A badge, red dot, color, shape, or state change puts that real icon back on the main menu bar for a set time, or until it looks default again.
    </td>
    <td width="25%" valign="top">
      <h3>🪪 Look-alike Icons Stay Separate</h3>
      Two copies of the same app keep distinct keys. Watching one WeChat never reveals the other just because the glyphs match.
    </td>
  </tr>
</table>

> **Compatibility at a glance:** the maintainer has tested BarTidy on **macOS 27.3** only. The macOS 14/15 and 26 paths are implemented but not yet verified on hardware. See [macOS Version Differences & Known Issues](#macos-version-differences--known-issues).

---

## Visual Preview

### Reveal Modes

<p align="center">
  <img src="docs/images/reveal-modes.png" alt="BarTidy collapsed, inline expanded and Popup Bar reveal modes" width="100%" />
  <br />
  <sub><b>Top:</b> collapsed menu bar with the <code>•••</code> toggle. <b>Middle:</b> inline expansion, shown as <code>○○○</code>. <b>Bottom:</b> the Popup Bar, a floating panel that suits notch screens.</sub>
</p>

### Layout Manager (Live Menu Bar Icon Capture)

<p align="center">
  <img src="docs/images/layout-manager.png" alt="BarTidy Layout Manager with captured menu bar icons" width="100%" />
  <br />
  <sub>Previews are captured from the real menu bar. Rearranging happens in the editor only, until you click <b>Apply</b>.</sub>
</p>

---

## Why BarTidy?

Many menu bar managers share one failure mode:

> **When a background app quits and relaunches, its new status item can appear on the far side of the collapsed spacer, pushed offscreen. The icon seems to vanish until you restart the manager.**

BarTidy watches for this and corrects it:

```mermaid
flowchart LR
    A["App quits"] --> B["Watchdog forgets the old window ID<br/>and resets its retry backoff"]
    B --> C["App relaunches<br/>(new window ID)"]
    C --> D["MenuBarScanner reads all items, including offscreen ones"]
    D --> E{"Should be Shown,<br/>but trapped offscreen?"}
    E -- "Yes" --> F["Briefly expand the spacer and move the icon back"]
    E -- "No (Hidden / Always Hidden)" --> G["Nothing is touched"]
    F --> H["Collapse again"]
```

### Key Safeguards

- **Stable identity.** Items are tracked by bundle ID, index and title hint, not by the ephemeral `CGWindowID` or PID.
- **Background rescue only moves what should be Shown.** Hidden and Always Hidden items are left alone while collapsed.
- **Circuit breakers.** Inconsistent window frames are rejected, and runaway mass moves are stopped, so the cursor is not hijacked.
- **Bounded retries.** Failed moves back off (`1s → 2s → 4s → 8s → 30s`) and reset when the owning app relaunches.
- **Clean exit.** Quitting keeps Hidden spacers collapsed until the process ends, so a relaunch does not first expand every hidden icon.
- **One copy at a time.** A second launch hands off to the running copy and opens its Settings window instead of starting another.

---

## Quick Controls

| Action | Behavior |
|---|---|
| **Left-click `•••`** | Show or hide the Hidden zone (inline, or in the Popup Bar, depending on Reveal Mode). The icon becomes `○○○` while it is open. On a secondary display, Popup Bar opens on that display and Hidden items stay off every native bar. If the Popup Bar is already open, clicking `•••` on another display moves it there. |
| **`Option` + left-click `•••`** | Also reveal the **Always Hidden** zone. |
| **Right-click `•••`** | Menu: **Self-Heal** (`⌘R`), **Check for Updates** (`⌘U`), **Settings** (`⌘,`), **Quit** (`⌘Q`). |
| **`⌘` + drag `•••`** | Move BarTidy's own icon anywhere in the Shown zone. macOS performs the drag. |
| **Drag in Layout Manager** | Reorder icons. Nothing changes in the menu bar until you click **Apply**. |
| **Right-click an icon in Layout Manager** | Nudge it left or right, or send it to Shown / Hidden / Always Hidden. System items such as Clock and Control Center are fixed. |
| **Click an icon in the Popup Bar** | Forward the click to the real icon on the display that opened the Popup Bar. The right-click menu offers left, right and `Option`-click. If **Auto-collapse after a Popup Bar click** is on, a Hidden icon returns to Hidden after the click. If it is off, that icon stays on the main bar until you collapse or turn the switch back on. If the click cannot be delivered, the icon still returns to Hidden. |

---

## Settings

| Tab | Section | Options |
|---|---|---|
| **Layout** | — | Edit the zones with live previews, then **Apply**. A notice appears when spacing is tight. |
| **General** | Display & Expansion | Language · Reveal Mode (Inline / Popup Bar) · Icon Style (Captured / App icon) · Enable Always Hidden Zone · Auto-expand on hover · Auto-collapse delay · Auto-collapse after a Popup Bar click |
| | Icon Change Alerts | Watch selected items · Show for a duration (10 s–60 min) or keep showing until the icon looks default again · Save current icons as the default look |
| | Self-Healing Watchdog | Rescue offscreen icons when apps relaunch · Default zone for new apps |
| | System Integration | Launch at login · Menu bar icon spacing (System default / Comfortable / Compact / Tight) |
| | Software Updates | Check for updates on launch |
| **Permissions** | — | Accessibility and Screen Recording status, plus the event log (info, healed, warning, error) |

---

## Supported Languages

Switch under **General → Display & Expansion → Language**. The change takes effect immediately.

- **Follow System**
- **English**
- **简体中文**
- **繁體中文**
- **日本語**
- **한국어**

Every localization key must have a translation in all five languages. The self-test fails otherwise, and CI runs the self-test on every build.

---

## Icon Change Alerts

Use this when an icon should stay hidden until its look changes. The change can be a WeChat unread badge, a red dot, a color or shape switch, or another status glyph. BarTidy then puts **that** real icon back on the main menu bar so you can see it without opening the Hidden zone. Unwatched items keep their saved zones.

### What you need

1. **Accessibility** and **Screen Recording**. Watching compares live menu bar glyphs. Without both grants, the watch loop does not reveal anything.
2. Put the item in **Hidden** or **Always Hidden** if you want it off the main bar until it changes. A watched item that is already Shown stays Shown; the alert is most useful for folded items.
3. Open **Settings → General → Icon Change Alerts**.

### How to watch an icon

1. Open **Layout**, refresh if needed, then return to Settings. The watch list shows every movable menu bar item.
2. Turn on the item you want to watch. The saved choice is the item's identity key, not its picture.
3. Choose a show mode:
   - **Show for a duration.** The slider runs from **10 seconds** to **60 minutes**, in 10-second steps. The default is **30 seconds**. After that time the icon goes back to its previous zone even if it still looks different.
   - **Keep showing until it looks default again.** The icon stays on the main bar until it matches the saved default look.
4. Leave the icon in the look you treat as normal, then click **Save current icons as the default look**. If you never save one, the first usable sample becomes the baseline.
5. When the watched icon later differs from that baseline, BarTidy moves it to **Shown**. When the alert ends, it returns to the zone it came from, unless you changed that item's layout rule in the meantime.

Timed mode does **not** immediately show the same mismatch again after the duration ends. The icon has to match the default look once, then change again, before another timed reveal starts. Always-show does not use that wait: a still-changed icon stays visible.

BarTidy checks watched icons about every 2.5 seconds. A watch capture does not expand the Hidden zone and does not open the `«` overflow. If a watched Hidden icon is no longer painted, BarTidy briefly shows only that watched icon to capture it, then hides it again when it still matches the default look.

On more than one display, Hidden items stay off every native menu bar. The Hidden spacer stays at least 36pt under half of the narrowest screen. A short second spacer sits on the Hidden side of that divider and still fits on the narrow display. Each wider display also gets its own overflow spacer. Clicking `•••` on a secondary display opens the Popup Bar on that display. If the Popup Bar is already open, clicking `•••` on another display moves it to that display. A click in that Popup Bar is forwarded to the same item's replica on that display. If the item was Hidden, BarTidy reveals only that icon for the click. With auto-collapse on, BarTidy waits for the target's standard menus and submenus to close before restoring the icon. Clicking the target on another display renews protection. Custom panels may not be recognized. With auto-collapse off, it stays on the main bar. The native Hidden zone stays collapsed. If the forward fails, the item still returns to Hidden. After launch, BarTidy keeps Hidden items collapsed and does not expand the bar just to refresh previews.

### How to tell look-alike icons apart

Two apps can draw the same glyph. Dual WeChat is the usual case:

| Copy | Typical app | Bundle ID | Watch key |
|---|---|---|---|
| First WeChat | `WeChat.app` | `com.tencent.xinWeChat` | `com.tencent.xinWeChat#0` |
| Second WeChat | `WeChat2.app` | `com.tencent.xinWeChat2` | `com.tencent.xinWeChat2#0` |
| Third WeChat, if installed | `WeChat3.app` | `com.tencent.xinWeChat3` | `com.tencent.xinWeChat3#0` |

Settings labels duplicates as `WeChat #1`, `WeChat #2`, and so on, numbered by bundle identity so the labels stay stable. The watch itself uses the key in the table, plus the item's process ID when it reads a folded glyph or accessibility title.

Watch **only** the copy you care about. If WeChat #1 is watched and hidden, a badge change on WeChat #2 must not reveal WeChat #2, and must not treat WeChat #1 as changed just because the two icons look alike. Reverse the watch and the same rule applies.

If one app owns several status items, the key also includes the item index or a unique title hint, for example `com.example.app#0` and `com.example.app#1`.

### How BarTidy decides that an icon changed

1. Prefer a usable live crop of **that** item, compared with the saved PNG baseline. The glyph is cropped out of the menu-bar padding first, so the same icon captured from a 30pt secondary bar and a 33pt built-in bar still matches. Transparent padding around the glyph is ignored, so a red dot, recolor, reshaped glyph, or other visible difference on the icon itself counts as changed. A tiny fill drift does not. A single mismatch waits for one confirming sample before the icon is revealed.
2. If **that** process's accessibility title changed, treat the icon as changed even when a partial crop still looks like the baseline. The title of a look-alike sibling is ignored. This covers state text that the crop can miss.
3. If the folded crop is empty or only a neighbor sliver, compare the accessibility title of **that** process, such as an unread count.
4. If a folded item still has neither a live crop nor a title, BarTidy briefly shows only that watched icon, captures it by identity, and hides it again when it still matches. Timed alerts can still expire. With a title-only baseline, record the normal image manually; the first later image might already show a badge.

Baselines live under `~/Library/Application Support/BarTidy/IconWatchBaselines/`: a PNG of the default look, plus a `.sig` sidecar for the saved title. They stay on this Mac.

### Limits

- Icon change alerts have been exercised on macOS 27. The same settings exist on older systems, but those paths have not been verified on hardware.
- macOS can stop exposing both pixels and titles for fully folded icons. BarTidy then samples those watched icons by briefly showing only them. A cached preview is not a live signal. Instances sharing a system position key cannot reliably move independently. Ambiguous instances use process and launch-time keys on cold scans. Reselect them after relaunching. Title-only monitoring misses visual changes without a title change; record a normal visible icon.
- The comparator ignores uniform border backgrounds and near-black/white template inversion. Intentional monochrome inversion may also be ignored; complex backgrounds can still trigger alerts.
- 0.2.7 (build 23): Click a hidden icon once. BarTidy temporarily reveals it on the native bar, waits for a stable position on the same display, and sends one click. If no stable replica is found, it cancels rather than clicking a neighbor. Standard menus and submenus keep the item visible. With auto-collapse on, the item returns near its original neighbors on dismissal. With it off, selecting another icon restores the previous manual target, not active watch alerts. The Popup Bar resizes as previews load and scrolls horizontally when necessary. The hosted hidden section follows saved order across restarts. On macOS 27, applying changed positions restarts MenuBarAgent and may briefly interrupt the menu bar (8-second cooldown). Temporary reveals and alerts do not restart it.
- Always Hidden items need the Always Hidden zone enabled. If that zone is off when an alert ends, the item returns to Hidden.
- Quitting BarTidy keeps Hidden spacers collapsed until the process exits. After BarTidy is gone, macOS may show those icons again until BarTidy is launched.

---

## Installation

### Option 1: Homebrew Cask (Recommended)

```bash
brew install --cask --no-quarantine nslogname/tap/bartidy
```

Upgrade or remove later with:

```bash
brew upgrade --cask bartidy
brew uninstall --cask bartidy
```

### Option 2: Installer DMG

1. Download `BarTidy-*-macos-universal.dmg` (**Apple Silicon and Intel**) from [**GitHub Releases**](https://github.com/nslogname/BarTidy/releases/latest).
2. Open the DMG and drag **BarTidy.app** into **Applications**.
3. Launch **BarTidy**.
   - The release DMG is signed with a Developer ID certificate and notarized by Apple, so it opens without extra steps.

### Option 3: Build from Source

Requires **macOS 14.0+** and **Apple Command Line Tools**. Full Xcode is needed only for XCTest.

```bash
git clone https://github.com/nslogname/BarTidy.git
cd BarTidy

# Self-tests (works with Command Line Tools only)
swift run BarTidySelfTest

# XCTest suite (requires Xcode)
swift test

# Release .app bundle -> dist/BarTidy.app
./scripts/build-app.sh release

# Universal installer DMG (arm64 + x86_64) + SHA256SUMS.txt
./scripts/build-dmg.sh --universal

# Local install: release build, replace /Applications/BarTidy.app, relaunch
./scripts/install-local.sh
```

> **Developer tip (keep Accessibility across rebuilds):** macOS ties the Accessibility grant to the app's code signature. `scripts/build-app.sh` signs with your `Developer ID Application` identity when one is installed, and otherwise with a self-signed `BarTidy Local Dev` certificate (created in Keychain Access), so the grant survives rebuilds. For that local identity the script reads the certificate from the login keychain at build time and pins the designated requirement to the bundle identifier plus that certificate leaf. No certificate file or fingerprint is stored in the repository, so a clone on another Mac still compiles. Ad-hoc signatures (`-`) change with every build and lose the grant.

---

## macOS Version Differences & Known Issues

BarTidy chooses its code path at runtime from the macOS version. Each path is listed below with its verification status.

| macOS | How status items are read | How icon previews are captured | Verified on hardware |
|---|---|---|---|
| **14 / 15** | One window per status item (`CGWindowList`), owned by the app that created it. Moves use synthesized `⌘`+drag | ScreenCaptureKit, one capture per item window | **No** |
| **26** | All status item windows belong to Control Center. BarTidy matches each window's position against Accessibility items to find the real owner, so **Accessibility permission is required**. Items whose owner cannot be matched are skipped | One capture per item window | **No** |
| **27** | MenuBarAgent draws every item in one bar window. Items are read through Accessibility (`AXExtrasMenuBar`), and folded items get stable synthetic IDs. Moves go through MenuBarAgent's saved positions (`TrailingItemPreferredPositions`) | One capture of the bar window, cropped per item | **Yes (27.3)** |

**Icon spacing presets** write the global `NSStatusItemSpacing` and `NSStatusItemSelectionPadding` keys. Each app reads them at launch, so apps must relaunch before the change shows. Settings can relaunch them for you, after a confirmation. On macOS 27, system items (Wi-Fi, Clock, Control Center, Focus) keep fixed spacing and ignore these keys.

### Known issues (macOS 27)

- **Misrouted tooltips.** While BarTidy is running, resting the cursor on `«` or near `•••` can open the tooltip of another app's folded icon (seen with JetBrains Toolbox). That app never receives the mouse-exit event, so the tooltip stays. The root cause is not yet known. BarTidy closes these tooltips automatically, usually within 0.4–4 seconds.
- **Live Activity pill.** The system "Accessibility Service" indicator is always visible and cannot be folded.
- **No Always Hidden in the Popup Bar.** Always Hidden items are reached with `Option`+click on `•••`, or managed in the Layout Manager.
- **Popup Bar clicks on folded items** reveal only the clicked icon, forward the click, then put it back. This has not been checked for every app.
- **Crowded notch screens.** With many icons, some are folded behind `«`, and the Popup Bar lists only the Hidden zone.
- **Tight spacing** (below 8 pt) makes captured previews pick up the edges of neighboring icons.
- **System item spacing is fixed.** Wi-Fi, Clock, Battery and Control Center keep their spacing on macOS 27. Neither BarTidy nor the global spacing keys change it, and no public API controls it.
- **Blank previews.** An icon folded since the last scan may show its app icon, or a blank, until it has been shown once.

### Temporary workarounds

- **Misrouted tooltip:** move the cursor away and wait a few seconds. Do not click it.
- **Blank or cropped previews:** expand the menu bar once (`«` or the Popup Bar). Or set **Settings → General → Icon Style → App icon**.
- **Spacing looks wrong:** choose **System default**, then relaunch the affected apps, or log out and back in.
- **Popup Bar click does nothing:** expand the zone with `«` and click the icon in the menu bar.
- **Crowded notch:** move rarely used icons into the Hidden zone in the Layout Manager, or quit some menu bar apps.
- **Two BarTidy windows or icons:** quit every copy, then open BarTidy once. Newer builds prevent a second copy from running.

---

## Architecture

```
BarTidy
├── Sources/BarTidyCore/                 # Pure logic and system wrappers (testable)
│   ├── Models.swift                     # Zones, item identity, backward-compatible preferences
│   ├── Localization.swift               # Translation table for 5 languages
│   ├── SectionClassifier.swift          # Zone classification from spacer geometry; Cmd+Drag targets
│   ├── LayoutDiffPlanner.swift          # LCS diff: the fewest moves for a batch Apply
│   ├── ReconcilerEngine.swift           # Watchdog state machine, backoff and circuit breakers
│   ├── MenuBarScanner.swift             # Reads status items for macOS 14/15, 26 and 27
│   ├── HostedMenuBarReader.swift        # macOS 27: Accessibility reader for the hosted bar
│   ├── MenuBarAgentLayout.swift         # macOS 27: saved-position planner and zone anchors
│   ├── MenuBarSpacing.swift             # Icon spacing presets and their global keys
│   ├── StrayTooltipSweeper.swift        # Closes misrouted tooltips (macOS 27)
│   ├── IconMover.swift                  # Cmd+Drag moves (macOS 14/15/26)
│   ├── IconCaptureEngine.swift          # Icon previews, disk cache, app-icon fallback
│   ├── IconWatch.swift                  # Watch duration, glyph compare, reveal sessions, baselines
│   ├── ClickForwarder.swift             # Popup Bar click forwarding
│   ├── CursorGuard.swift                # Hides and restores the cursor around synthetic input
│   ├── CGSBridge.swift                  # dlsym wrappers for CoreGraphics Services
│   ├── PermissionManager.swift          # Accessibility and Screen Recording status
│   ├── PreferencesStore.swift           # Loads and saves preferences.json
│   ├── UpdateChecker.swift              # GitHub Releases update check
│   └── ReleaseNotesParser.swift         # Renders release notes for the update window
├── Sources/BarTidy/                     # AppKit and SwiftUI shell
│   ├── AppDelegate.swift                # Launch, reopen and termination
│   ├── SingleInstance.swift             # Hands a second launch off to the running copy
│   ├── StatusBarController.swift        # Toggle and spacer status items
│   ├── WatchdogCoordinator.swift        # Launch, terminate and display-change observers
│   ├── AppState.swift                   # Single source of truth and the Apply pipeline
│   ├── LayoutManagerView.swift          # Layout editor with live previews
│   ├── PopupBarPanel.swift              # Popup Bar panel
│   ├── SettingsView.swift               # Settings window
│   ├── MenuBarAppRelauncher.swift       # Relaunches menu bar apps after a spacing change
│   └── UpdateWindow.swift               # Update window
├── Sources/BarTidySelfTest/main.swift   # Self-test runner (Command Line Tools only)
└── Tests/BarTidyCoreTests/              # XCTest suite
```

Bug fixes in classification, reconciliation or move planning add a regression check to **both** the self-test and the XCTest suite.

---

## Permissions & Privacy

BarTidy has **no telemetry**. Its only network requests check GitHub Releases for updates, automatically or on demand. Disable automatic checks under **Settings → General → Software Updates**.

- **Accessibility** (required for moving icons, Popup Bar clicks, reading items on macOS 26 and 27, and icon change alerts): used to synthesize `⌘`+drag moves and clicks, read the menu bar layout, rescue offscreen icons, and move a watched item when its icon changes.
- **Screen Recording** (required for icon change alerts; otherwise optional): used by ScreenCaptureKit for previews of menu bar icons and for comparing a watched glyph with its saved default look. Without it, BarTidy shows app icons or SF Symbols, and icon change alerts stay idle.

What BarTidy writes to disk:

- `~/Library/Application Support/BarTidy/preferences.json`: settings, zone assignments, watched item keys, show mode and duration.
- `~/Library/Application Support/BarTidy/IconWatchBaselines/`: default-look captures for watched icons.
- `~/Library/Caches/BarTidy/MenuBarIcons/`: cached icon previews.
- On macOS 27: the saved positions in `~/Library/Group Containers/com.apple.MenuBar/Library/Preferences/com.apple.MenuBar.plist`, when you apply a layout.
- When you pick an icon spacing preset: the global keys `NSStatusItemSpacing` and `NSStatusItemSelectionPadding`. **System default** removes them.

---

## FAQ

**Can I run BarTidy alongside Bartender, Ice or Hidden Bar?**
No. Two spacer-based managers compete for menu bar space. Quit the others before launching BarTidy.

**Why can't Clock or Control Center be moved?**
macOS does not allow `Clock` and `Control Center` (`BentoBox`) to be moved with `⌘`+drag. BarTidy marks them as system-fixed.

**What happens to hidden icons if I quit BarTidy?**
No. Quitting keeps Hidden spacers collapsed until the process ends. After BarTidy is gone, macOS may show those icons again until BarTidy is launched.

**Why is Always Hidden missing from the Popup Bar?**
The Popup Bar shows the Hidden zone only. Use `Option`+click on `•••` to reveal Always Hidden, or manage those items in the Layout Manager.

**I changed the icon spacing, but nothing moved. Why?**
Apps read the spacing at launch. Relaunch them from Settings, or log out and back in. On macOS 27, system items such as Wi-Fi and Clock keep their fixed spacing.

**Why do my icons show app icons instead of their menu bar glyphs?**
Screen Recording is not granted, or the item has not been shown since the last scan. Grant Screen Recording, or expand the menu bar once.

**Why does a second launch just open Settings?**
BarTidy allows one running copy. A second launch hands off to the first and brings up its Settings window.

**I have two WeChat icons that look the same. How do I watch only one?**
Open **Settings → General → Icon Change Alerts** and turn on only `WeChat #1` or only `WeChat #2`. Those labels follow bundle identity (`com.tencent.xinWeChat` versus `com.tencent.xinWeChat2`), not the picture. Watching one copy does not reveal the other when the unwatched copy's badge changes.

**A watched icon hid after the duration, but it still looks different. Why didn't it come back?**
Timed mode hides the icon when the duration ends, even if it still differs from the default look. It can appear again only after it first matches the default look and then changes. Use **Keep showing until it looks default again** if you want it to stay visible for the whole mismatch.

**How do I change what “normal” looks like?**
Put the watched icons in the look you want as the baseline, then click **Save current icons as the default look**.

---

## Roadmap

- [ ] Verify macOS 14/15 and 26 on real hardware
- [ ] Find the root cause of misrouted tooltips on macOS 27
- [ ] Reach Always Hidden items from the Popup Bar
- [ ] Global keyboard shortcut to toggle the Hidden zone, or open Quick Search
- [x] Homebrew Cask tap (`brew install --cask nslogname/tap/bartidy`)
- [x] Icon spacing presets (in development, not yet released)

---

## Acknowledgements & Inspiration

BarTidy's interaction design and core ideas (the three-zone layout **Shown / Hidden / Always Hidden**, the solid and hollow dot toggle `•••` / `○○○`, the secondary floating bar, and the simulated drag-and-drop editor) are inspired by [**Bartender**](https://www.macbartender.com/).

Thanks to the Bartender creators for pioneering this style of menu bar experience.

- **Independent implementation:** BarTidy is written from scratch in pure Swift. It contains no code, assets or trademarks from Bartender, and it is not affiliated with or endorsed by Bartender or Surtees Studios.
- For a full-featured commercial suite with triggers, styling, widgets and presets, please support the original **Bartender**.

Thanks to the [**LINUX DO**](https://linux.do) community for feedback and support.

---

## Contributing & License

Pull requests, bug reports and feature ideas are welcome. See [CONTRIBUTING.md](CONTRIBUTING.md), [CHANGELOG.md](CHANGELOG.md) and [SECURITY.md](SECURITY.md).

Released under the [MIT License](LICENSE).
