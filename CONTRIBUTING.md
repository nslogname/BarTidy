# Contributing to BarTidy

Thank you for your interest in contributing to **BarTidy**!

## Development Setup

- macOS 14.0 (Sonoma) or newer
- Swift 5.9+ (Apple Command Line Tools or Xcode 15+)

## Useful Commands

```bash
# Run the fast zero-dependency self-test suite (23 checks)
swift run BarTidySelfTest

# Run XCTest suite (requires Xcode)
swift test

# Build release .app bundle
./scripts/build-app.sh release

# Build Universal installer DMG
./scripts/build-dmg.sh --universal
```

## Coding Guidelines

1. **Keep `BarTidyCore` pure and testable**: Put state machines, geometric classification, diff planning, localization, and persistence in `Sources/BarTidyCore`, and keep AppKit/SwiftUI glue in `Sources/BarTidy`.
2. **Zero compiler warnings**: Please verify `swift build -c release` completes cleanly with no warnings.
3. **Complete translations**: Any new UI string should be added to `L10nKey` and translated for all 5 supported languages (`zh-Hans`, `zh-Hant`, `en`, `ja`, `ko`). `BarTidySelfTest` enforces 100% translation completeness automatically.
4. **Never block `@MainActor`**: Synthetic mouse/keyboard event sequences (`IconMover`, `ClickForwarder`) must run off the main actor.
5. **Add regression tests**: Every bug fix to classification, reconciliation, or diff planning should include a corresponding test in both `Sources/BarTidySelfTest/main.swift` and `Tests/BarTidyCoreTests/BarTidyCoreTests.swift`.

## Pull Requests

- Keep PRs focused on a single feature or bug fix.
- Include clear steps to reproduce (for bug fixes) or screenshots (for UI changes).
