# Security & Privacy Policy

## Local-First Design

BarTidy is a local-first macOS utility:
- It sends **no analytics or telemetry**. It only connects to GitHub: an update check against the Releases API (`api.github.com`), run on launch by default and disabled via **Automatically check for updates on launch** in Settings, and the download of an update you choose to install.
- Updates are installed only if their EdDSA signature matches the public key built into the app.
- Settings are stored locally in `~/Library/Application Support/BarTidy/preferences.json`.
- **Accessibility** permission is used strictly for `⌘+Drag` menu bar ordering, click forwarding, and rescuing offscreen status items.
- **Screen Recording** permission is optional and used strictly via `ScreenCaptureKit` to render menu bar icon previews inside the app.

## Reporting a Vulnerability

If you discover a security issue, please report it privately via GitHub Security Advisories on this repository rather than opening a public issue.
