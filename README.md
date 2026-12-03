<div align="center">

# BarTidy

**A lightweight, open-source macOS menu bar manager with a self-healing Watchdog.**

[English](README.md) · [简体中文](README.zh-CN.md)

[![macOS](https://img.shields.io/badge/macOS-14.0%2B-007AFF?style=flat-square&logo=apple)](https://github.com/3499623985/BarTidy/releases)
[![Swift](https://img.shields.io/badge/Swift-5.9%20%2F%206-F05138?style=flat-square&logo=swift)](https://swift.org)
[![CI](https://github.com/3499623985/BarTidy/actions/workflows/ci.yml/badge.svg)](https://github.com/3499623985/BarTidy/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/3499623985/BarTidy?style=flat-square)](https://github.com/3499623985/BarTidy/releases/latest)
[![License: MIT](https://img.shields.io/badge/License-MIT-green.svg?style=flat-square)](LICENSE)

</div>

---

## Why BarTidy?

A notorious annoyance with many macOS menu bar managers is that **when a background app quits and relaunches, its menu bar icon silently disappears behind the hidden spacer** — forcing you to quit and reopen the menu bar manager just to get the icon back.

**BarTidy** is built from scratch in pure Swift (AppKit + SwiftUI) specifically to keep the three essentials rock-solid — **Shown**, **Hidden**, and **Always Hidden** — while eliminating lost icons after app restarts:

- **Stable Cross-Restart Identity**: Identifies items by `(bundleIdentifier, itemIndex, hintTitle)` instead of ephemeral `CGWindowID`s.
- **Self-Healing Watchdog (`rescueOnly`)**: Listens to `NSWorkspace` app launch/terminate events and automatically rescues relaunched apps trapped offscreen behind a collapsed spacer, without disturbing your Hidden/Always Hidden icons.
- **Zero-Flicker Draft Layout Editor**: Drag icons live with spring animations across three simulated menu bar strips, then click **Apply** to commit the minimal-diff move set (computed via Longest Common Subsequence).
- **Two Reveal Modes**:
  - **Expand in Menu Bar**: Instant toggle (`•••` ↔ `○○○`) with a clean `6pt` breathing gap and smart cursor-aware auto-collapse.
  - **Secondary Popup Bar**: Apple continuous-corner (`Squircle`) frosted-glass bar below the menu bar with 1:1 native-scale `ScreenCaptureKit` icon previews and cursor-guarded click forwarding.
- **5 Built-in Languages (Live Switching)**: Follow System, 简体中文, 繁體中文, English, 日本語, 한국어.
- **Clean Exit**: Automatically resets all sentinel spacers to `0pt` before terminating so zero icons are ever left stranded.

---

## Installation

### Download DMG (Recommended)

1. Download the latest `BarTidy-*-macos-universal.dmg` (Apple Silicon + Intel) from [**GitHub Releases**](https://github.com/3499623985/BarTidy/releases/latest).
2. Open the `.dmg` and drag **BarTidy.app** into **Applications**.
3. Launch **BarTidy** from Applications.
   - *Note*: Since community builds are ad-hoc signed unless notarized with an Apple Developer ID, on first launch macOS may show an unverified developer notice. Right-click `BarTidy.app` → **Open**, or run:
     ```bash
     xattr -cr /Applications/BarTidy.app
     ```

### Build from Source

Requires **macOS 14.0+** and **Apple Command Line Tools** (full Xcode is not required):

```bash
git clone https://github.com/3499623985/BarTidy.git
cd BarTidy

# Run zero-dependency core self-tests (works with Command Line Tools only)
swift run BarTidySelfTest

# Run XCTest suite (requires Xcode)
swift test

# Build native .app bundle
./scripts/build-app.sh release

# Build installable Universal DMG (arm64 + x86_64) + SHA256SUMS.txt
./scripts/build-dmg.sh --universal
```

> **Tip for local developers**: To preserve macOS Accessibility & Screen Recording permissions across rebuilds, create a self-signed Code Signing certificate in Keychain Access and build with `SIGN_IDENTITY="Your Cert Name" ./scripts/build-app.sh release`.

---

## Architecture

```
BarTidy
├── Sources/BarTidyCore/          # Pure logic & macOS system bridges (testable library)
│   ├── Models.swift              # 3-zone model, stable MenuBarItemIdentity, Preferences
│   ├── Localization.swift        # Compile-time checked 5-language dictionary (97 keys)
│   ├── SectionClassifier.swift   # Spacer geometry classification & safe Cmd+Drag drop points
│   ├── LayoutDiffPlanner.swift   # LCS minimal-diff move planner for batch apply
│   ├── ReconcilerEngine.swift    # Self-healing Watchdog state machine + circuit breakers
│   ├── CGSBridge.swift           # Safe dlsym wrapper for CoreGraphics Services (graceful fallback)
│   ├── MenuBarScanner.swift      # Layer-25 status window enumeration (including offscreen items)
│   ├── CursorGuard.swift         # Scoped background cursor hide/detach/restore guard
│   ├── IconMover.swift           # Guarded Cmd+Drag engine with Command flagsChanged
│   ├── ClickForwarder.swift      # 12ms cursor-hidden click forwarding for Popup Bar
│   └── IconCaptureEngine.swift   # ScreenCaptureKit Retina capture + graceful app-icon fallback
└── Sources/BarTidy/              # macOS AppKit + SwiftUI application
    ├── StatusBarController.swift # Three sentinel NSStatusItems (••• / ○○○, spacers)
    ├── WatchdogCoordinator.swift # NSWorkspace launch/terminate & display change observers
    ├── AppState.swift            # Single source of truth & draft edit commit pipeline
    ├── LayoutManagerView.swift   # Live spring-animated 3-strip drag editor
    ├── PopupBarPanel.swift       # Apple Squircle glass secondary menu bar panel
    └── SettingsView.swift        # Language, reveal mode, auto-heal, and permissions UI
```

---

## Permissions & Privacy

BarTidy makes **zero network requests**, collects **zero telemetry**, and runs **100% locally**:

- **Accessibility** *(required for moving & click forwarding)*: Used solely to perform `⌘+Drag` layout syncing, forward Popup Bar clicks, and rescue offscreen relaunched app icons.
- **Screen Recording** *(optional)*: Used solely via `ScreenCaptureKit` to capture crisp live previews of menu bar icons for the Layout Manager and Popup Bar. Without it, BarTidy gracefully falls back to application icons.

---

## Contributing & License

Contributions, bug reports, and ideas are welcome! See [CONTRIBUTING.md](CONTRIBUTING.md) and [SECURITY.md](SECURITY.md).

Released under the [MIT License](LICENSE).
