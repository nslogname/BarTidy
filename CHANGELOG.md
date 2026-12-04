# Changelog

All notable changes to **BarTidy** will be documented in this file.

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
