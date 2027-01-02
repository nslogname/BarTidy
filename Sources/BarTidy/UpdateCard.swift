import AppKit
import SwiftUI
import BarTidyCore

/// ••• 下方的新版本卡片。不抢焦点，一会儿没人理会就自己收起，••• 上的圆点仍然保留。
@MainActor
final class UpdateCardPanel: NSPanel {
    private static let lifetime: Duration = .seconds(20)
    private static let gap: CGFloat = 8
    private static let screenMargin: CGFloat = 10
    private static let fadeDuration: TimeInterval = 0.22
    private static let slideDistance: CGFloat = 8

    private unowned let appState: AppState
    private var closeTask: Task<Void, Never>?

    init(release: ReleaseInfo, appState: AppState) {
        self.appState = appState
        super.init(contentRect: .zero, styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: false)
        isFloatingPanel = true
        level = .statusBar
        backgroundColor = .clear
        isOpaque = false
        hasShadow = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .transient, .ignoresCycle]
        contentView = NSHostingView(rootView: UpdateCardView(release: release, appState: appState) { [weak self] isHovered in
            self?.closeTask?.cancel()
            if !isHovered {
                self?.scheduleClose()
            }
        })
    }

    /// - Parameter anchor: ••• 的位置，AppKit 坐标。
    func show(below anchor: CGRect) {
        guard let contentView else { return }
        contentView.layoutSubtreeIfNeeded()
        let size = contentView.fittingSize
        let screen = NSScreen.screens.first { $0.frame.intersects(anchor) } ?? NSScreen.main
        let bounds = (screen?.visibleFrame ?? anchor).insetBy(dx: Self.screenMargin, dy: 0)
        let x = max(bounds.minX, min(anchor.midX - size.width / 2, bounds.maxX - size.width))
        let target = NSRect(x: x, y: anchor.minY - size.height - Self.gap, width: size.width, height: size.height)

        let slides = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        setFrame(target.offsetBy(dx: 0, dy: slides ? Self.slideDistance : 0), display: true)
        alphaValue = 0
        orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = Self.fadeDuration
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            animator().alphaValue = 1
            animator().setFrame(target, display: true)
        }
        scheduleClose()
    }

    func dismiss() {
        closeTask?.cancel()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = Self.fadeDuration
            animator().alphaValue = 0
        } completionHandler: {
            MainActor.assumeIsolated { self.close() }
        }
    }

    private func scheduleClose() {
        closeTask = Task { [weak self] in
            try? await Task.sleep(for: Self.lifetime)
            guard !Task.isCancelled else { return }
            self?.appState.hideUpdateCard()
        }
    }
}

private struct UpdateCardView: View {
    private static let width: CGFloat = 308
    private static let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)

    let release: ReleaseInfo
    let appState: AppState
    let onHover: (Bool) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 42, height: 42)
                VStack(alignment: .leading, spacing: 3) {
                    Text(appState.tf(.updateAvailableFormat, release.version.description))
                        .font(.system(size: 13.5, weight: .semibold))
                    Text("\(appState.t(.labelCurrentVersion)) v\(appState.currentVersionString)")
                        .font(.system(size: 11.5).monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            HStack(spacing: 8) {
                Button(appState.t(.btnSkipVersion)) { appState.skipNewRelease() }
                    .buttonStyle(.plain)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
                Button(appState.t(.btnLater)) { appState.hideUpdateCard() }
                    .buttonStyle(CardButtonStyle(isProminent: false))
                Button(appState.t(.btnViewUpdate)) { appState.openUpdateWindow() }
                    .buttonStyle(CardButtonStyle(isProminent: true))
            }
        }
        .padding(14)
        .frame(width: Self.width)
        .background(CardBackdrop())
        .clipShape(Self.shape)
        .overlay(Self.shape.strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.5))
        .onHover(perform: onHover)
    }
}

/// 卡片从不成为主窗口，系统按钮在里面会显示为灰色，所以自己画。
private struct CardButtonStyle: ButtonStyle {
    let isProminent: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(isProminent ? Color.white : Color.primary)
            .padding(.horizontal, 12)
            .padding(.vertical, 5)
            .background(Capsule().fill(isProminent ? Color.accentColor : Color.primary.opacity(0.09)))
            .opacity(configuration.isPressed ? 0.7 : 1)
            .contentShape(Capsule())
    }
}

private struct CardBackdrop: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .popover
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}
