import Foundation
import AppKit
import SwiftUI
import BarTidyCore

/// Manages a single, reusable native SwiftUI update window for BarTidy.
@MainActor
public final class UpdateWindowController: NSObject, NSWindowDelegate {
    private var window: NSWindow?

    public override init() {
        super.init()
    }

    public func present(result: UpdateCheckResult, appState: AppState) {
        let rootView = UpdateWindowView(
            result: result,
            appState: appState,
            onDismiss: { [weak self] in
                self?.close()
            }
        )

        let targetWidth: CGFloat = {
            if case .updateAvailable = result { return 476 }
            return 370
        }()

        let hosting = NSHostingController(rootView: rootView)

        if let existing = window {
            existing.contentViewController = hosting
            resizeAndCenter(window: existing, hosting: hosting, width: targetWidth)
            NSApp.activate(ignoringOtherApps: true)
            existing.makeKeyAndOrderFront(nil)
            return
        }

        let win = NSWindow(contentViewController: hosting)
        win.styleMask = [.titled, .closable, .fullSizeContentView]
        win.titlebarAppearsTransparent = true
        win.titleVisibility = .hidden
        win.isMovableByWindowBackground = true
        win.isReleasedWhenClosed = false
        win.standardWindowButton(.miniaturizeButton)?.isHidden = true
        win.standardWindowButton(.zoomButton)?.isHidden = true
        win.delegate = self
        self.window = win

        resizeAndCenter(window: win, hosting: hosting, width: targetWidth)
        NSApp.activate(ignoringOtherApps: true)
        win.makeKeyAndOrderFront(nil)
    }

    public func close() {
        window?.close()
    }

    private func resizeAndCenter(window: NSWindow, hosting: NSHostingController<UpdateWindowView>, width: CGFloat) {
        hosting.view.layoutSubtreeIfNeeded()
        let fitting = hosting.view.fittingSize
        let resolvedHeight = max(fitting.height, 180)
        window.setContentSize(NSSize(width: width, height: resolvedHeight))
        window.center()
    }
}

public struct UpdateWindowView: View {
    let result: UpdateCheckResult
    @ObservedObject var appState: AppState
    let onDismiss: () -> Void

    public init(result: UpdateCheckResult, appState: AppState, onDismiss: @escaping () -> Void) {
        self.result = result
        self.appState = appState
        self.onDismiss = onDismiss
    }

    public var body: some View {
        switch result {
        case .updateAvailable(let current, let release):
            UpdateAvailableContentView(
                current: current,
                release: release,
                appState: appState,
                installer: appState.updateInstaller,
                onDismiss: onDismiss
            )
            .frame(width: 476)

        case .upToDate(_, let latest):
            CompactUpdateStatusView(
                badgeSystemName: "checkmark.circle.fill",
                badgeColor: .green,
                title: appState.t(.updateUpToDateHeading),
                subtitle: nil,
                versionLabel: appState.t(.labelCurrentVersion),
                versionBadge: "v\(latest.description)",
                secondaryButtonTitle: nil,
                primaryButtonTitle: appState.t(.btnOK),
                onSecondary: nil,
                onPrimary: onDismiss
            )
            .frame(width: 370)

        case .failed(let message):
            CompactUpdateStatusView(
                badgeSystemName: "exclamationmark.triangle.fill",
                badgeColor: .orange,
                title: appState.t(.updateFailedHeading),
                subtitle: message,
                versionLabel: nil,
                versionBadge: nil,
                secondaryButtonTitle: appState.t(.btnViewReleaseNotes),
                primaryButtonTitle: appState.t(.btnOK),
                onSecondary: {
                    appState.openURL(appState.releasesPageURL)
                    onDismiss()
                },
                onPrimary: onDismiss
            )
            .frame(width: 370)
        }
    }
}

// MARK: - Update Available Layout

private struct UpdateAvailableContentView: View {
    let current: SemVer
    let release: ReleaseInfo
    @ObservedObject var appState: AppState
    @ObservedObject var installer: UpdateInstaller
    let onDismiss: () -> Void

    @State private var isHoveringReleaseLink = false

    private var parsedBlocks: [ReleaseNotesBlock] {
        let raw = ReleaseNotesParser.parse(release.releaseNotes)
        // Drop a leading heading that merely repeats the app name & version shown in the header.
        if let first = raw.first, case .heading(_, let text) = first {
            let lowered = text.lowercased()
            if lowered.contains("bartidy") && lowered.contains(release.version.description.lowercased()) {
                return Array(raw.dropFirst())
            }
        }
        return raw
    }

    private var publishedDateLabel: String? {
        ReleaseNotesParser.formatPublishedDate(release.publishedAt)
    }

    private var notesScrollHeight: CGFloat {
        let count = parsedBlocks.count
        if count <= 3 { return 120 }
        if count <= 6 { return 180 }
        return 228
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Header
            HStack(alignment: .center, spacing: 14) {
                AppIconView(size: 56)

                VStack(alignment: .leading, spacing: 6) {
                    Text(appState.tf(.updateAvailableFormat, release.version.description))
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(.primary)

                    HStack(spacing: 6) {
                        VersionPill(text: "v\(current.description)", isAccent: false)
                        Image(systemName: "arrow.right")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.tertiary)
                        VersionPill(text: "v\(release.version.description)", isAccent: true)

                        if let dateLabel = publishedDateLabel {
                            Spacer(minLength: 4)
                            Text(dateLabel)
                                .font(.system(size: 11).monospacedDigit())
                                .foregroundStyle(.tertiary)
                        }
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.top, 24)
            .padding(.horizontal, 22)
            .padding(.bottom, 16)

            // Release Notes Card
            if !parsedBlocks.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 5) {
                        Image(systemName: "doc.text")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(.secondary)
                        Text(appState.t(.updateNotesHeading))
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.secondary)
                        Spacer()
                    }
                    .padding(.horizontal, 13)
                    .padding(.vertical, 8)
                    .background(Color.primary.opacity(0.03))

                    Divider()
                        .opacity(0.55)

                    ScrollView(.vertical, showsIndicators: true) {
                        VStack(alignment: .leading, spacing: 7) {
                            ForEach(Array(parsedBlocks.enumerated()), id: \.offset) { index, block in
                                ReleaseNotesBlockView(block: block, isFirst: index == 0)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(13)
                    }
                    .frame(height: notesScrollHeight)
                }
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color(nsColor: .controlBackgroundColor))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(Color.primary.opacity(0.09), lineWidth: 1)
                )
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .padding(.horizontal, 22)
                .padding(.bottom, 12)
            }

            // Homebrew Quick Upgrade Bar
            HStack(spacing: 8) {
                Image(systemName: "terminal")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)

                Text(UpdateChecker.homebrewUpgradeCommand)
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundStyle(.primary.opacity(0.85))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .textSelection(.enabled)

                Spacer(minLength: 4)

                Button {
                    appState.copyBrewUpgradeCommand()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: appState.copiedBrewCommand ? "checkmark" : "doc.on.doc")
                            .font(.system(size: 10, weight: .semibold))
                        Text(appState.copiedBrewCommand ? appState.t(.btnCopied) : appState.t(.btnCopy))
                            .font(.system(size: 11, weight: .medium))
                    }
                    .foregroundStyle(appState.copiedBrewCommand ? Color.green : Color.secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(appState.copiedBrewCommand ? Color.green.opacity(0.12) : Color.primary.opacity(0.06))
                    )
                }
                .buttonStyle(.plain)
                .animation(.easeInOut(duration: 0.15), value: appState.copiedBrewCommand)
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.primary.opacity(0.04))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(Color.primary.opacity(0.08), lineWidth: 1)
            )
            .padding(.horizontal, 22)
            .padding(.bottom, 16)

            Divider()

            if installer.phase != .idle {
                UpdateProgressRow(appState: appState, installer: installer)
                    .padding(.horizontal, 22)
                    .padding(.vertical, 12)
            }

            // Footer Action Bar
            HStack(spacing: 10) {
                if release.dmgDownloadURL != nil {
                    Button {
                        appState.openURL(release.releaseURL)
                    } label: {
                        HStack(spacing: 3) {
                            Text(appState.t(.btnViewReleaseNotes))
                            Image(systemName: "arrow.up.right")
                                .font(.system(size: 10, weight: .semibold))
                        }
                        .font(.system(size: 12))
                        .foregroundStyle(isHoveringReleaseLink ? Color.accentColor : Color.secondary)
                    }
                    .buttonStyle(.plain)
                    .onHover { hovering in
                        isHoveringReleaseLink = hovering
                    }
                }

                Spacer()

                Button(appState.t(.btnLater)) {
                    onDismiss()
                }
                .keyboardShortcut(.cancelAction)
                .controlSize(.regular)

                if release.dmgDownloadURL != nil {
                    UpdateButtons(release: release, appState: appState, installer: installer, onDownload: onDismiss)
                } else {
                    Button(appState.t(.btnViewReleaseNotes)) {
                        appState.openURL(release.releaseURL)
                        onDismiss()
                    }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                }
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 13)
            .background(Color.primary.opacity(0.02))
        }
    }
}

// MARK: - Compact Status Layout (Up to Date / Error)

private struct CompactUpdateStatusView: View {
    let badgeSystemName: String
    let badgeColor: Color
    let title: String
    let subtitle: String?
    let versionLabel: String?
    let versionBadge: String?
    let secondaryButtonTitle: String?
    let primaryButtonTitle: String
    let onSecondary: (() -> Void)?
    let onPrimary: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .center, spacing: 14) {
                ZStack(alignment: .bottomTrailing) {
                    AppIconView(size: 52)
                    Image(systemName: badgeSystemName)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(badgeColor)
                        .background(
                            Circle()
                                .fill(Color(nsColor: .windowBackgroundColor))
                                .padding(-1.5)
                        )
                        .offset(x: 4, y: 4)
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text(title)
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(.primary)

                    if let versionBadge {
                        HStack(spacing: 6) {
                            if let versionLabel {
                                Text(versionLabel)
                                    .font(.system(size: 12))
                                    .foregroundStyle(.secondary)
                            }
                            VersionPill(text: versionBadge, isAccent: false)
                        }
                    }

                    if let subtitle {
                        Text(subtitle)
                            .font(.system(size: 12.5))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .textSelection(.enabled)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.top, 26)
            .padding(.horizontal, 22)
            .padding(.bottom, 18)

            Divider()

            HStack(spacing: 10) {
                if let secondaryTitle = secondaryButtonTitle, let onSecondary {
                    Button(secondaryTitle, action: onSecondary)
                        .controlSize(.regular)
                }
                Spacer()
                Button(primaryButtonTitle, action: onPrimary)
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                    .controlSize(.regular)
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 12)
            .background(Color.primary.opacity(0.02))
        }
        .onExitCommand(perform: onPrimary)
    }
}

// MARK: - Release Notes Block Views

private struct ReleaseNotesBlockView: View {
    let block: ReleaseNotesBlock
    let isFirst: Bool

    var body: some View {
        switch block {
        case .heading(let level, let text):
            inlineMarkdownText(text)
                .font(.system(size: level <= 2 ? 13.5 : 12.5, weight: .semibold))
                .foregroundStyle(.primary)
                .padding(.top, isFirst ? 0 : 6)

        case .paragraph(let text):
            inlineMarkdownText(text)
                .font(.system(size: 12.5))
                .foregroundStyle(.primary.opacity(0.86))
                .lineSpacing(2.5)
                .fixedSize(horizontal: false, vertical: true)

        case .bulletItem(let text):
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Text("•")
                    .font(.system(size: 12.5, weight: .bold))
                    .foregroundStyle(.tertiary)
                inlineMarkdownText(text)
                    .font(.system(size: 12.5))
                    .foregroundStyle(.primary.opacity(0.86))
                    .lineSpacing(2.5)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.leading, 2)

        case .numberedItem(let number, let text):
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("\(number).")
                    .font(.system(size: 12, weight: .medium).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .frame(minWidth: 16, alignment: .trailing)
                inlineMarkdownText(text)
                    .font(.system(size: 12.5))
                    .foregroundStyle(.primary.opacity(0.86))
                    .lineSpacing(2.5)
                    .fixedSize(horizontal: false, vertical: true)
            }

        case .codeBlock(_, let code):
            CodeSnippetCard(code: code)
                .padding(.vertical, 2)
        }
    }

    private func inlineMarkdownText(_ raw: String) -> Text {
        let options = AttributedString.MarkdownParsingOptions(
            interpretedSyntax: .inlineOnlyPreservingWhitespace
        )
        if let attributed = try? AttributedString(markdown: raw, options: options) {
            return Text(attributed)
        }
        return Text(raw)
    }
}

private struct CodeSnippetCard: View {
    let code: String
    @State private var copied = false

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                Text(code)
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundStyle(.primary.opacity(0.9))
                    .textSelection(.enabled)
                    .padding(.vertical, 8)
                    .padding(.leading, 10)
            }

            Button {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(code, forType: .string)
                copied = true
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 1_800_000_000)
                    copied = false
                }
            } label: {
                Image(systemName: copied ? "checkmark" : "doc.on.doc")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(copied ? Color.green : Color.secondary)
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.top, 4)
            .padding(.trailing, 4)
        }
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(Color.primary.opacity(0.055))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .stroke(Color.primary.opacity(0.08), lineWidth: 1)
        )
    }
}

private struct AppIconView: View {
    let size: CGFloat

    var body: some View {
        let iconImage: NSImage = NSApp.applicationIconImage ?? NSImage(named: NSImage.applicationIconName) ?? NSImage()
        Image(nsImage: iconImage)
            .resizable()
            .interpolation(.high)
            .frame(width: size, height: size)
            .shadow(color: .black.opacity(0.14), radius: 4, x: 0, y: 2)
    }
}

private struct VersionPill: View {
    let text: String
    let isAccent: Bool

    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: isAccent ? .semibold : .medium, design: .monospaced))
            .foregroundStyle(isAccent ? Color.accentColor : Color.secondary)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(
                Capsule()
                    .fill(isAccent ? Color.accentColor.opacity(0.18) : Color.primary.opacity(0.07))
            )
            .overlay(
                Capsule()
                    .stroke(isAccent ? Color.accentColor.opacity(0.28) : Color.clear, lineWidth: 0.5)
            )
    }
}
