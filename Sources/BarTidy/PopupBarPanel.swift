import Foundation
import AppKit
import SwiftUI
import BarTidyCore

/// Floating secondary menu bar (Popup Bar) styled with authentic Apple continuous-curvature rounded corners,
/// crisp 1:1 native-scale menu bar icons, subtle glass rim highlight, and clean rounded shadow.
@MainActor
public final class PopupBarPanel: NSPanel {
    private weak var appState: AppState?
    private var outsideClickMonitor: Any?
    private var localKeyMonitor: Any?

    public init(appState: AppState) {
        self.appState = appState
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 320, height: 40),
            styleMask: [.nonactivatingPanel, .borderless, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )

        isFloatingPanel = true
        level = .statusBar
        backgroundColor = .clear
        isOpaque = false
        hasShadow = true
        isMovable = false
        hidesOnDeactivate = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]

        let hosting = NSHostingView(rootView: PopupBarContentView(appState: appState))
        hosting.wantsLayer = true
        hosting.layer?.backgroundColor = NSColor.clear.cgColor
        contentView = hosting
    }

    public func show(anchoredTo toggleRectAppKit: CGRect?) {
        contentView?.layoutSubtreeIfNeeded()
        let fitting = contentView?.fittingSize ?? NSSize(width: 320, height: 40)
        let width = max(180, min(fitting.width, 760))
        let height: CGFloat = 40

        let screen = NSScreen.main ?? NSScreen.screens.first
        let visibleFrame = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 875)
        let fullFrame = screen?.frame ?? visibleFrame

        let originX: CGFloat
        let originY: CGFloat
        if let anchor = toggleRectAppKit {
            // Right-edge biased around toggle, strictly clamped inside screen margins
            let preferredX = anchor.maxX - width + 40
            originX = max(visibleFrame.minX + 10, min(preferredX, visibleFrame.maxX - width - 10))
            originY = anchor.minY - height - 6
        } else {
            originX = visibleFrame.maxX - width - 12
            originY = fullFrame.maxY - 37 - height - 6
        }

        setFrame(NSRect(x: originX, y: originY, width: width, height: height), display: true)
        invalidateShadow()
        orderFrontRegardless()
        _ = CGSBridge.shared.setStickyWindowTag(windowNumber: windowNumber, enabled: true)
        installDismissMonitors()
    }

    public func hidePanel() {
        removeDismissMonitors()
        orderOut(nil)
    }

    private func installDismissMonitors() {
        removeDismissMonitors()
        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.isVisible else { return }
                let mouseLoc = NSEvent.mouseLocation
                if let toggleRect = self.appState?.statusBar.toggleScreenFrameAppKit(),
                   toggleRect.insetBy(dx: -4, dy: -4).contains(mouseLoc) {
                    return
                }
                if !self.frame.contains(mouseLoc) {
                    self.appState?.hidePopupBar()
                }
            }
        }
        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == 53 { // Escape
                self?.appState?.hidePopupBar()
                return nil
            }
            return event
        }
    }

    private func removeDismissMonitors() {
        if let monitor = outsideClickMonitor {
            NSEvent.removeMonitor(monitor)
            outsideClickMonitor = nil
        }
        if let monitor = localKeyMonitor {
            NSEvent.removeMonitor(monitor)
            localKeyMonitor = nil
        }
    }
}

/// Pure Apple continuous-corner (Squircle) visual effect backdrop with zero rectangular border artifacts.
private struct GlassBackdropView: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .hudWindow
        view.blendingMode = .behindWindow
        view.state = .active
        view.wantsLayer = true
        view.layer?.cornerRadius = 11
        view.layer?.cornerCurve = .continuous
        view.layer?.masksToBounds = true
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}

private struct PopupBarContentView: View {
    @ObservedObject var appState: AppState
    @State private var showAlwaysHidden = false

    private var displayedItems: [MenuBarItemSnapshot] {
        appState.orderedItems(in: .hidden) + (showAlwaysHidden ? appState.orderedItems(in: .alwaysHidden) : [])
    }

    private let cornerShape = RoundedRectangle(cornerRadius: 11, style: .continuous)

    var body: some View {
        HStack(spacing: 2) {
            if displayedItems.isEmpty {
                HStack(spacing: 6) {
                    Image(systemName: "menubar.rectangle")
                        .foregroundStyle(.white.opacity(0.75))
                    Text(appState.t(.popupEmpty))
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.75))
                }
                .padding(.horizontal, 14)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 2) {
                        ForEach(displayedItems) { item in
                            PopupIconButton(
                                item: item,
                                language: appState.preferences.language,
                                icon: appState.itemIcons[item.identity.persistenceKey],
                                onClick: { clickType in
                                    Task {
                                        await appState.forwardPopupClick(to: item, clickType: clickType)
                                    }
                                }
                            )
                        }
                    }
                    .padding(.horizontal, 8)
                }
            }

            Rectangle()
                .fill(Color.white.opacity(0.18))
                .frame(width: 1, height: 16)
                .padding(.horizontal, 4)

            HStack(spacing: 6) {
                if appState.preferences.alwaysHiddenEnabled {
                    Button {
                        showAlwaysHidden.toggle()
                    } label: {
                        Image(systemName: showAlwaysHidden ? "eye.slash" : "eye")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.white.opacity(0.85))
                            .frame(width: 24, height: 24)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(showAlwaysHidden ? appState.t(.popupHideAlwaysHidden) : appState.t(.popupShowAlwaysHidden))
                }

                Button {
                    appState.expandAllInline()
                } label: {
                    Image(systemName: "arrow.left.and.right")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.white.opacity(0.85))
                        .frame(width: 24, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(appState.t(.popupExpandInline))
            }
            .padding(.trailing, 8)
        }
        .frame(height: 40)
        .background {
            ZStack {
                GlassBackdropView()
                // Subtle dark tint boosts contrast for crisp white menu bar icons
                cornerShape
                    .fill(Color.black.opacity(0.28))
            }
        }
        .clipShape(cornerShape)
        .overlay {
            // Subtle Apple-style continuous inner glass rim highlight
            cornerShape
                .strokeBorder(Color.white.opacity(0.22), lineWidth: 0.75)
        }
    }
}

private struct PopupIconButton: View {
    let item: MenuBarItemSnapshot
    let language: AppLanguage
    let icon: CapturedMenuItemIcon?
    let onClick: (ForwardedClickType) -> Void
    @State private var isHovered = false

    // Render live menu bar captures at 34pt height (1:1 native menu bar glyph scale!)
    private var renderHeight: CGFloat {
        guard let icon else { return 20 }
        return icon.isLiveMenuBarCapture ? 34 : 20
    }

    private var renderWidth: CGFloat {
        guard let icon else { return 22 }
        if icon.isLiveMenuBarCapture {
            let ratio = icon.logicalSize.width / max(icon.logicalSize.height, 1)
            return max(22, min(190, renderHeight * ratio))
        }
        return 22
    }

    var body: some View {
        Group {
            if let icon {
                Image(nsImage: icon.image)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .frame(width: renderWidth, height: renderHeight)
                    .shadow(color: .black.opacity(0.25), radius: 1, x: 0, y: 0.5)
            } else {
                Image(systemName: "app.dashed")
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 18, height: 18)
                    .foregroundStyle(.white)
            }
        }
        .padding(.horizontal, 4)
        .frame(height: 32)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(isHovered ? Color.white.opacity(0.22) : Color.clear)
        )
        .onHover { isHovered = $0 }
        .help("\(item.displayName)\(L10n.text(.popupClickHint, lang: language))")
        .onTapGesture {
            let optionHeld = NSEvent.modifierFlags.contains(.option)
            onClick(optionHeld ? .optionLeftClick : .leftClick)
        }
        .contextMenu {
            Button(L10n.text(.popupLeftClick, lang: language)) { onClick(.leftClick) }
            Button(L10n.text(.popupRightClick, lang: language)) { onClick(.rightClick) }
            Button(L10n.text(.popupOptionClick, lang: language)) { onClick(.optionLeftClick) }
        }
    }
}
