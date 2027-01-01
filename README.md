<div align="center">

<img src="docs/images/app-icon.png" width="112" height="112" alt="BarTidy App Icon" />

# BarTidy

**A lightweight, open-source macOS menu bar manager in pure Swift. It keeps every icon in the zone you chose, including after an app quits and relaunches.**

[English](README.md) · [简体中文](README.zh-CN.md)

[![macOS](https://img.shields.io/badge/macOS-14.0%2B-007AFF?style=flat-square&logo=apple)](https://github.com/nslogname/BarTidy/releases/latest)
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
</table>

> **Compatibility at a glance:** the maintainer uses BarTidy on **macOS 27.3** and has tested it on **macOS 15.6** and **26.6** in virtual machines. macOS 14 shares its code path with 15 but is not yet tested. See [macOS Version Differences & Known Issues](#macos-version-differences--known-issues).

---

## Visual Preview

### Reveal Modes

<p align="center">
  <img src="docs/images/reveal-modes.png" alt="BarTidy collapsed, inline expanded and Popup Bar reveal modes" width="100%" />
  <br />
  <sub><b>Top:</b> collapsed menu bar with the <code>•••</code> toggle. <b>Middle:</b> inline expansion, shown as <code>○○○</code>. <b>Bottom:</b> the Popup Bar, a floating panel for icons that do not fit in the menu bar.</sub>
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
- **Clean exit.** Quitting resets every spacer to `0pt`, so all icons are visible again.
- **One copy at a time.** A second launch hands off to the running copy and opens its Settings window instead of starting another.

---

## Quick Controls

| Action | Behavior |
|---|---|
| **Left-click `•••`** | Show or hide the Hidden zone (in the menu bar, or in the Popup Bar when the icons do not fit; see Reveal Mode). The icon becomes `○○○` while it is open. |
| **`Option` + left-click `•••`** | Also reveal the **Always Hidden** zone. In the Popup Bar its icons are on the left, before a thin divider. |
| **Global shortcut** | Does the same as a left-click on `•••`, from any app. Not set by default; record one under **Settings → General**. |
| **Right-click `•••`** | Menu: **Self-Heal** (`⌘R`), **Check for Updates** (`⌘U`), **Settings** (`⌘,`), **Quit** (`⌘Q`). The shortcuts also work in BarTidy's windows. |
| **`⌘` + drag `•••`** | Move BarTidy's own icon anywhere in the Shown zone. macOS performs the drag. |
| **`⌘` + drag any icon** | Every zone opens while you drag, so you can drop the icon into any of them. BarTidy remembers the zone. |
| **Drag in Layout Manager** | Reorder icons. Nothing changes in the menu bar until you click **Apply**. |
| **Right-click an icon in Layout Manager** | Nudge it left or right, or send it to Shown / Hidden / Always Hidden. System items such as Clock and Control Center are fixed. |
| **Click an icon in the Popup Bar** | Bring just this icon into the menu bar, click it there and put it back afterwards. The other icons stay hidden. The right-click menu offers left, right and `Option`-click. |

---

## Settings

| Tab | Section | Options |
|---|---|---|
| **Layout** | — | Edit the zones with live previews, then **Apply**. Sort a zone by name (↑↓) · Room left in the Shown zone · Options: Enable Always Hidden Zone, show every section while ⌘-dragging, dividers between zones · Gaps: empty space, lines, dots or symbols between icons (macOS 27+). A notice appears when spacing is tight. |
| **General** | Display & Expansion | Language · Reveal Mode (Automatic / Menu bar / Popup Bar) · Icon Style (Captured / App icon) · Auto-expand on hover · Global shortcut · “System & App Protection Override” indicator: hide / pill / icon (macOS 27.3+) · Auto-collapse delay · Auto-collapse after a Popup Bar click |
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

## Installation

### Option 1: Homebrew Cask (Recommended)

```bash
brew install --cask nslogname/tap/bartidy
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

Later versions install from within BarTidy: right-click `•••` → **Check for Updates** → **Update & Relaunch**. Version 0.2.6 and earlier need one manual install first.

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

> **Developer tip (keep Accessibility across rebuilds):** macOS ties the Accessibility grant to the app's code signature. `scripts/build-app.sh` signs with your `Developer ID Application` identity when one is installed, and otherwise with a self-signed `BarTidy Local Dev` certificate (created in Keychain Access), so the grant survives rebuilds. Ad-hoc signatures (`-`) change with every build and lose the grant.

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

- **Misrouted tooltips.** Icons that do not fit are stacked under `«` and still react to the cursor there, so touching `«` could open the tooltip of a folded app (seen with JetBrains Toolbox) about a second later, wherever the cursor was by then. BarTidy tries to cancel these tooltips before they open. Some still appear; BarTidy closes them, usually within a second or two.
- **“System & App Protection Override” indicator.** macOS shows it while any app uses Accessibility access, and BarTidy cannot fold it. On macOS 27.3+ choose under **General** whether to hide it, show it as a pill, or show it as an icon. When it is hidden and macOS brings the icon back, for example after a MenuBarAgent restart, it can show for a second or two before it is removed again. “Show pill” also clears the list of apps for which the pill was hidden, for example by Disbar.
- **Popup Bar clicks that open the whole zone.** If BarTidy cannot move the single icon, for example when an app has several unnamed icons on macOS 27, it opens the whole zone (and `«` if the icon does not fit) and clicks the icon there. This has not been checked for every app.
- **Crowded notch screens.** With many icons, some are folded behind `«`. The Popup Bar does not list folded icons of the Shown zone.
- **Tight spacing** (below 8 pt) makes captured previews pick up the edges of neighboring icons.
- **System item spacing is fixed.** Wi-Fi, Clock, Battery and Control Center keep their spacing on macOS 27. Neither BarTidy nor the global spacing keys change it, and no public API controls it.
- **Blank previews.** An icon folded since the last scan may show its app icon, or a blank, until it has been shown once.
- **New apps may open the Hidden zone once.** BarTidy saves the position of the **New Apps Default** marker for a new app as it launches, so its icon usually appears there at once. If no icon shows up within a few seconds, BarTidy opens the zone for about 1.5 seconds, because macOS may not register a new icon while it is collapsed. This also happens for apps without a menu bar icon. You can drag the marker anywhere in the Layout Manager; it does not affect apps whose icon has appeared before.
- **Default zone for new apps works on macOS 27 only.** On macOS 14-26, new icons stay where macOS puts them.
- **Icons covered by app menus only take a plain click.** On macOS 14-26, right-clicking or Option-clicking such an icon in the Popup Bar works like a normal click.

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
│   ├── OverflowTouchTracker.swift       # Tracks touches of « to cancel tooltips early (macOS 27)
│   ├── ProtectionIndicator.swift        # System & App Protection Override: hide / pill / icon (macOS 27.3+)
│   ├── StatusItemPopups.swift           # Finds open icon menus and popovers; auto-collapse waits for them
│   ├── StrayTooltipSweeper.swift        # Closes misrouted tooltips (macOS 27)
│   ├── IconMover.swift                  # Cmd+Drag moves (macOS 14/15/26)
│   ├── StatusWindowMover.swift          # Moves a single hidden icon without opening its zone (macOS 14/15/26)
│   ├── StatusWindowOwners.swift         # Which app drew each icon window (macOS 26)
│   ├── GlobalShortcut.swift             # Key combination of the global shortcut
│   ├── IconCaptureEngine.swift          # Icon previews, disk cache, app-icon fallback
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
│   ├── PermissionGuideView.swift        # Guide shown while a permission is missing
│   ├── PopupBarPanel.swift              # Popup Bar panel
│   ├── IconRevealer.swift               # Brings one hidden icon out for a Popup Bar click and puts it back
│   ├── GlobalHotKey.swift               # Registers the global shortcut with macOS
│   ├── ShortcutRecorder.swift           # Records the global shortcut in Settings
│   ├── SettingsView.swift               # Settings window
│   ├── MenuBarAppRelauncher.swift       # Relaunches menu bar apps after a spacing change
│   ├── UpdateInstaller.swift            # Installs updates in place through Sparkle
│   ├── UpdateInstallViews.swift         # Update progress and buttons
│   └── UpdateWindow.swift               # Update window
├── Sources/BarTidySelfTest/main.swift   # Self-test runner (Command Line Tools only)
└── Tests/BarTidyCoreTests/              # XCTest suite
```

Bug fixes in classification, reconciliation or move planning add a regression check to **both** the self-test and the XCTest suite.

---

## Permissions & Privacy

BarTidy has **no telemetry**. It only connects to GitHub: to check for updates on launch, which can be turned off under **Settings → General → Software Updates**, and to download an update when you choose to install it.

While a permission is missing, BarTidy opens a guide on launch that shows how to grant it.

- **Accessibility** (called **System & App Protection Override** since macOS 27.3; required for moving icons, Popup Bar clicks, and reading items on macOS 26 and 27): used to synthesize `⌘`+drag moves and clicks, read the menu bar layout, and rescue offscreen icons.
- **Menu bar layout access** (macOS 27, required for moving icons): macOS keeps the icon order in a protected folder. BarTidy opens a window where you click **Allow** once; Full Disk Access is not needed.
- **Screen Recording** (optional): used by ScreenCaptureKit for previews of menu bar icons. Without it, BarTidy shows app icons or SF Symbols.

What BarTidy writes to disk:

- `~/Library/Application Support/BarTidy/preferences.json`: settings and zone assignments.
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
BarTidy resets every spacer to `0pt` on exit, so all icons are visible again.

**Why is Always Hidden missing from the Popup Bar?**
A normal click shows the Hidden zone only. `Option`+click `•••` to see Always Hidden as well.

**I changed the icon spacing, but nothing moved. Why?**
Apps read the spacing at launch. Relaunch them from Settings, or log out and back in. On macOS 27, system items such as Wi-Fi and Clock keep their fixed spacing.

**Why do my icons show app icons instead of their menu bar glyphs?**
Screen Recording is not granted, or the item has not been shown since the last scan. Grant Screen Recording, or expand the menu bar once.

**Why does a second launch just open Settings?**
BarTidy allows one running copy. A second launch hands off to the first and brings up its Settings window.

---

## Roadmap

- [x] Verify macOS 15 and 26 in virtual machines
- [ ] Verify macOS 14
- [ ] Stop misrouted tooltips from opening at all on macOS 27
- [x] Reach Always Hidden items from the Popup Bar
- [x] Global keyboard shortcut to toggle the Hidden zone
- [ ] Global keyboard shortcut to open Quick Search
- [x] Homebrew Cask tap (`brew install --cask nslogname/tap/bartidy`)
- [x] Icon spacing presets

---

## Acknowledgements & Inspiration

BarTidy's interaction design and core ideas (the three-zone layout **Shown / Hidden / Always Hidden**, the solid and hollow dot toggle `•••` / `○○○`, the secondary floating bar, and the simulated drag-and-drop editor) are inspired by [**Bartender**](https://www.macbartender.com/).

Thanks to the Bartender creators for pioneering this style of menu bar experience.

- **Independent implementation:** BarTidy is written from scratch in pure Swift. It contains no code, assets or trademarks from Bartender, and it is not affiliated with or endorsed by Bartender or Surtees Studios.
- For a full-featured commercial suite with triggers, styling, widgets and presets, please support the original **Bartender**.

The way BarTidy hides the “System & App Protection Override” icon comes from [**Disbar**](https://github.com/stuible/disbar) by Josh Stuible (MIT License).

Updates are installed by [**Sparkle**](https://sparkle-project.org) (MIT License).

Thanks to the [**LINUX DO**](https://linux.do) community for feedback and support.

---

## Contributing & License

Pull requests, bug reports and feature ideas are welcome. See [CONTRIBUTING.md](CONTRIBUTING.md), [CHANGELOG.md](CHANGELOG.md) and [SECURITY.md](SECURITY.md).

Released under the [MIT License](LICENSE).
