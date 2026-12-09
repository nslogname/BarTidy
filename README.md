<div align="center">

<img src="docs/images/app-icon.png" width="112" height="112" alt="BarTidy App Icon" />

# BarTidy

**A lightweight, open-source macOS menu bar manager built in pure Swift — with a Self-Healing Watchdog that never loses icons after app restarts.**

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
      Organize menu bar items into <b>Shown</b>, <b>Hidden</b>, and <b>Always Hidden</b> with Bartender-style <code>•••</code> / <code>○○○</code> toggle and a clean <code>6pt</code> gap.
    </td>
    <td width="25%" valign="top">
      <h3>🩺 Self-Healing Watchdog</h3>
      Solves the notorious "app quits & relaunches → icon disappears" bug by rescuing trapped offscreen icons automatically.
    </td>
    <td width="25%" valign="top">
      <h3>✨ Zero-Flicker Editor</h3>
      Reorder live with spring animations across 3 simulated strips, then click <b>Apply</b> once using an LCS minimal-diff batch move.
    </td>
    <td width="25%" valign="top">
      <h3>🌍 Pure Swift · 5 Languages</h3>
      ~1.5 MB Universal binary (Apple Silicon + Intel), zero telemetry, instant live switching across <b>EN / 简中 / 繁中 / 日本語 / 한국어</b>.
    </td>
  </tr>
</table>

---

## Visual Preview

### Two Native Reveal Modes

<p align="center">
  <img src="docs/images/reveal-modes.png" alt="BarTidy Collapsed, Inline Expanded, and Secondary Popup Bar modes" width="100%" />
  <br />
  <sub><b>Top:</b> Clean collapsed menu bar (<code>•••</code>). <b>Middle:</b> Seamless inline expand (<code>○○○</code>) with a subtle <code>6pt</code> gap. <b>Bottom:</b> Apple continuous-corner (Squircle) frosted Popup Bar ideal for MacBook Notch screens.</sub>
</p>

### Draft Layout Manager (Live Menu Bar Icon Capture)

<p align="center">
  <img src="docs/images/layout-manager.png" alt="BarTidy 3-zone visual layout manager with live captured macOS menu bar icons" width="100%" />
  <br />
  <sub>Real 1:1 <code>ScreenCaptureKit</code> icon strips for Shown, Hidden, and Always Hidden. Drag freely without touching the real menu bar until you click <b>Apply</b>.</sub>
</p>

---

## Why BarTidy? (The Problem It Solves)

Many macOS menu bar managers suffer from an infuriating failure mode:

> **When a background app quits and relaunches, its new status item spawns on the left side of the collapsed spacer (pushed off-screen) and silently vanishes — forcing you to quit and reopen the menu bar manager just to get the icon back.**

BarTidy was built from the ground up to eliminate this permanently:

```mermaid
flowchart LR
    A["App Quits"] --> B["Watchdog clears stale CGWindowID<br/>& resets retry backoff"]
    B --> C["App Relaunches<br/>(New CGWindowID)"]
    C --> D["MenuBarScanner scans with .optionAll<br/>(detects offscreen layer-25 windows)"]
    D --> E{"Expected Shown<br/>yet trapped offscreen?"}
    E -- "Yes" --> F["rescueOnly Watchdog temporarily<br/>expands spacer & rescues icon to Shown"]
    E -- "No (Hidden / Always Hidden)" --> G["Zero intervention<br/>(zero flicker, zero cursor hijack)"]
    F --> H["Restores collapsed state cleanly"]
```

### Key Engineering Safeguards
- **Stable Identity Keys**: Items are tracked by `(bundleIdentifier, itemIndex, hintTitle)` instead of ephemeral `CGWindowID` or PID.
- **Passive `rescueOnly` Background Mode**: Never disturbs Hidden or Always Hidden icons while collapsed; only rescues offscreen items that belong in Shown.
- **Circuit Breakers**: Rejects transient/inconsistent WindowServer frames and aborts runaway mass-moves, so your mouse cursor is never hijacked.
- **Never Permanently Blacklists**: Failed moves use bounded exponential backoff (`1s → 2s → 4s → 8s → 30s`) and reset immediately on app restart.
- **Clean Termination**: Resets all sentinel spacers to `0pt` on quit so macOS immediately reveals every icon.

---

## Quick Controls & Interactions

| Action | Behavior |
|---|---|
| **Left-click `•••`** | Toggle Hidden items (Inline expand or Secondary Popup Bar) |
| **`Option` + Left-click `•••`** | Reveal **all** items including **Always Hidden** |
| **Right-click `•••`** | Clean 3-item menu: **Self-Heal** (`⌘R`), **Open Settings** (`⌘,`), **Quit** (`⌘Q`) |
| **`⌘` + Drag `•••`** | Freely reposition the BarTidy icon anywhere in the Shown zone (e.g. next to Wi-Fi) |
| **Drag in Layout Manager** | Live spring-animated reordering with zero layout shift; click **Apply** in the footer to commit |
| **Right-click icon in Layout Manager** | Move left/right one slot or send directly to Shown / Hidden / Always Hidden |
| **Click in Popup Bar** | 12ms cursor-hidden click forwarding (supports Left-click, Right-click, and `Option`+Click) |

---

## Supported Languages (Instant Live Switching)

Switch languages anytime under **General → Language** with zero restart required:

- **Follow System** (automatic detection)
- **English**
- **简体中文** (Simplified Chinese)
- **繁體中文** (Traditional Chinese)
- **日本語** (Japanese)
- **한국어** (Korean)

All **97 UI localization keys × 5 languages (485 strings)** are verified for 100% completeness on every CI build.

---

## Installation

### Option 1: Install via Homebrew Cask (Recommended)

```bash
brew install --cask --no-quarantine nslogname/tap/bartidy
```

To upgrade or uninstall later:

```bash
brew upgrade --cask bartidy
brew uninstall --cask bartidy
```

### Option 2: Download Installer DMG

1. Download `BarTidy-*-macos-universal.dmg` (**Apple Silicon + Intel**) from [**GitHub Releases**](https://github.com/nslogname/BarTidy/releases/latest).
2. Double-click the `.dmg` and drag **BarTidy.app** into **Applications**.
3. Launch **BarTidy**.
   - *First-launch Gatekeeper note*: Community builds are ad-hoc signed rather than notarized with a paid Apple Developer ID. If macOS says the developer cannot be verified, right-click **BarTidy.app → Open**, or run once in Terminal:
     ```bash
     xattr -cr /Applications/BarTidy.app
     ```

### Option 3: Build from Source

Requires **macOS 14.0+** and **Apple Command Line Tools** (full Xcode is not required):

```bash
git clone https://github.com/nslogname/BarTidy.git
cd BarTidy

# Run zero-dependency self-tests (23 checks, works with Command Line Tools only)
swift run BarTidySelfTest

# Run XCTest suite (requires Xcode)
swift test

# Build native .app bundle
./scripts/build-app.sh release

# Build Universal installer DMG (arm64 + x86_64) + SHA256SUMS.txt
./scripts/build-dmg.sh --universal
```

> **Developer Tip (Keep TCC Permissions Across Rebuilds)**: macOS ties Accessibility permissions for ad-hoc apps to their binary hash (`cdhash`). Create a local self-signed Code Signing certificate in Keychain Access (e.g. `BarTidy Local Dev`), and `scripts/build-app.sh` will automatically detect and sign with it so permissions persist across every rebuild.

---

## Architecture

```
BarTidy
├── Sources/BarTidyCore/          # Pure, testable core library
│   ├── Models.swift              # 3-zone model, stable identity, backward-compatible prefs
│   ├── Localization.swift        # Compile-time checked 5-language dictionary (97 keys)
│   ├── SectionClassifier.swift   # Spacer geometry classification & safe Cmd+Drag targets
│   ├── LayoutDiffPlanner.swift   # LCS minimal-diff move planner for batch Apply
│   ├── ReconcilerEngine.swift    # Self-healing Watchdog state machine + circuit breakers
│   ├── CGSBridge.swift           # Safe dlsym wrapper for CoreGraphics Services
│   ├── MenuBarScanner.swift      # Layer-25 status window scanner (including offscreen)
│   ├── CursorGuard.swift         # Scoped cursor hide/detach/restore guard (defer-safe)
│   ├── IconMover.swift           # Guarded Cmd+Drag engine with Command flagsChanged
│   ├── ClickForwarder.swift      # 12ms cursor-hidden click forwarding for Popup Bar
│   └── IconCaptureEngine.swift   # ScreenCaptureKit Retina capture + app-icon fallback
└── Sources/BarTidy/              # AppKit + SwiftUI application shell
    ├── StatusBarController.swift # Three sentinel NSStatusItems (••• / ○○○, spacers)
    ├── WatchdogCoordinator.swift # NSWorkspace launch/terminate & display observers
    ├── AppState.swift            # Single source of truth & draft-edit commit pipeline
    ├── LayoutManagerView.swift   # Live spring-animated 3-strip draft editor
    ├── PopupBarPanel.swift       # Apple Squircle glass secondary menu bar panel
    └── SettingsView.swift        # Language, reveal mode, auto-heal, and permissions UI
```

---

## Permissions & Privacy

BarTidy collects **zero telemetry** and runs entirely on your Mac. Its only network activity is an update check against GitHub Releases (`api.github.com`), run on launch by default and disabled via **Automatically check for updates on launch** in Settings:

- **Accessibility** *(required for moving & click forwarding)*: Used strictly to perform `⌘+Drag` layout syncing, forward Popup Bar clicks, and rescue offscreen relaunched app icons.
- **Screen Recording** *(optional)*: Used strictly via `ScreenCaptureKit` to capture crisp 1:1 previews of menu bar icons. Without it, BarTidy gracefully falls back to application icons and SF Symbols.

---

## FAQ

**Can I run BarTidy alongside Bartender / Ice / Hidden Bar?**  
No — running two spacer-based menu bar managers simultaneously causes their spacers to compete for menu bar space. Quit any existing menu bar manager before launching BarTidy.

**Why can't Clock or Control Center be moved?**  
macOS restricts `Clock` and `Control Center` (`BentoBox`) from being reordered via `⌘+Drag`. BarTidy automatically detects and marks them as system-pinned.

**What happens if I quit BarTidy while icons are hidden?**  
BarTidy resets every sentinel spacer to `0pt` inside `applicationWillTerminate`, immediately restoring all menu bar icons.

---

## Roadmap

- [ ] Global keyboard shortcut to toggle Hidden items or open Quick Search
- [x] Homebrew Cask tap (`brew install --cask nslogname/tap/bartidy`)

---

## Acknowledgements & Inspiration

BarTidy's interaction design and core architectural ideas — including the three-zone layout (**Shown / Hidden / Always Hidden**), the solid/hollow three-dot (`•••` / `○○○`) toggle indicator, the secondary floating bar, and the simulated menu bar drag-and-drop editor — are heavily inspired by [**Bartender**](https://www.macbartender.com/).

Huge respect and thanks to the **Bartender** creators and team for pioneering such an iconic macOS menu bar experience.

- **Independent Open-Source Implementation**: BarTidy is written from scratch in pure Swift as a minimal, open-source project focused strictly on the three core needs (showing, folding, and hiding items) plus a self-healing Watchdog for relaunched apps. It contains no proprietary code, assets, or trademarks from Bartender and is not affiliated with or endorsed by Bartender or Surtees Studios.
- If you want a full-featured commercial menu bar suite (triggers, custom menu bar styling, widgets, presets, and more), please support the original **Bartender**.

Thanks to the [**LINUX DO**](https://linux.do) community for the feedback, suggestions, and support.

---

## Contributing & License

Pull requests, bug reports, and feature ideas are welcome! See [CONTRIBUTING.md](CONTRIBUTING.md), [CHANGELOG.md](CHANGELOG.md), and [SECURITY.md](SECURITY.md).

Released under the [MIT License](LICENSE).
