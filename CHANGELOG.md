# Changelog

All notable changes to **BarTidy** will be documented in this file.

## [0.1.0] - 2026-12-03

### Added
- **Three-zone menu bar management**: Shown, Hidden, and Always Hidden zones driven by sentinel `NSStatusItem` spacers with Bartender-style solid/hollow three-dot (`•••` / `○○○`) toggle icon and clean `6pt` expanded gap.
- **Self-healing Watchdog (`ReconcilerEngine`)**: Stable cross-restart item identity, `NSWorkspace` launch/terminate monitoring, `rescueOnly` background mode, and circuit breakers to rescue relaunched apps trapped behind collapsed spacers without flickering.
- **Draft Layout Editor**: Zero-flicker simulated menu bar strips with live spring-animated drag reordering, right-click nudging, and LCS minimal-diff batch apply.
- **Secondary Popup Bar**: Apple continuous-corner (`Squircle`) glass panel with 1:1 `ScreenCaptureKit` icon previews and cursor-guarded click forwarding.
- **5-language live localization**: Follow System, 简体中文, 繁體中文, English, 日本語, and 한국어.
- **Universal DMG packaging & GitHub Actions**: Automated CI testing and Universal (`arm64` + `x86_64`) `.dmg` release builds with `SHA256SUMS.txt`.
