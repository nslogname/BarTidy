import SwiftUI
import BarTidyCore

/// 展开与外观页：点击 ••• 后图标显示在哪里、怎么收起、用什么样的图标。
struct ExpansionPane: View {
    @ObservedObject var appState: AppState

    private var language: AppLanguage { appState.preferences.language }

    var body: some View {
        Form {
            Section(appState.t(.labelExpandMode)) {
                HStack(alignment: .top, spacing: 12) {
                    ForEach(ExpandPresentationMode.allCases) { mode in
                        ExpandModeCard(
                            mode: mode, title: mode.localizedTitle(lang: language), detail: detail(of: mode),
                            isSelected: appState.preferences.expandMode == mode
                        ) {
                            appState.preferences.expandMode = mode
                        }
                    }
                }
                .padding(.vertical, 6)
            }

            Section {
                Toggle(appState.t(.toggleHoverExpand), isOn: $appState.preferences.hoverToExpand)
                LabeledContent {
                    ShortcutRecorder(appState: appState)
                } label: {
                    Text(appState.t(.labelToggleShortcut))
                    if appState.isToggleShortcutRejected {
                        Text(appState.t(.shortcutTaken))
                            .foregroundStyle(.red)
                    }
                }
                if appState.preferences.expandMode != .inline {
                    Toggle(appState.t(.togglePopupAutoCollapse), isOn: $appState.preferences.collapseAfterPopupClick)
                }
                if appState.preferences.expandMode != .popupBar {
                    autoCollapseRow
                }
            }

            Section {
                Picker(appState.t(.labelIconStyle), selection: $appState.preferences.iconStyle) {
                    ForEach(MenuBarIconStyle.allCases) { style in
                        Text(style.localizedTitle(lang: language)).tag(style)
                    }
                }
                if appState.hasProtectionIndicator {
                    protectionIndicatorPicker
                }
            }
        }
        .formStyle(.grouped)
    }

    private var autoCollapseRow: some View {
        LabeledContent(appState.t(.labelAutoCollapseDelay)) {
            HStack {
                // 不用 step：它会在滑块下面画出一排刻度。
                Slider(value: Binding(
                    get: { appState.preferences.autoCollapseSeconds },
                    set: { seconds in
                        if seconds.rounded() != appState.preferences.autoCollapseSeconds {
                            appState.preferences.autoCollapseSeconds = seconds.rounded()
                        }
                    }
                ), in: 0...30)
                .frame(width: 180)
                Text(
                    appState.preferences.autoCollapseSeconds == 0
                        ? appState.t(.autoCollapseOff)
                        : appState.tf(.secondsFormat, Int(appState.preferences.autoCollapseSeconds))
                )
                .monospacedDigit()
                .frame(width: 54, alignment: .trailing)
            }
        }
    }

    private var protectionIndicatorPicker: some View {
        Picker(selection: Binding(
            get: { appState.protectionIndicatorStyle },
            set: { style in Task { await appState.setProtectionIndicatorStyle(style) } }
        )) {
            ForEach(ProtectionIndicatorStyle.allCases) { style in
                Text(style.localizedTitle(lang: language)).tag(style)
            }
        } label: {
            Text(appState.t(.labelProtectionIndicator))
            Text(appState.t(.protectionIndicatorHint))
        }
        .disabled(appState.isChangingProtectionIndicator)
        .onAppear { appState.refreshProtectionIndicatorStyle() }
    }

    private func detail(of mode: ExpandPresentationMode) -> String {
        switch mode {
        case .automatic: return appState.t(.expandAutomaticDetail)
        case .inline: return appState.t(.expandInlineDetail)
        case .popupBar: return appState.t(.expandPopupBarDetail)
        }
    }
}

/// 带示意图的展开方式选项。
private struct ExpandModeCard: View {
    private static let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)

    let mode: ExpandPresentationMode
    let title: String
    let detail: String
    let isSelected: Bool
    let onSelect: () -> Void

    var body: some View {
        Button(action: onSelect) {
            VStack(alignment: .leading, spacing: 8) {
                ExpandModeArt(mode: mode)
                    .clipShape(Self.shape)
                    .overlay(Self.shape.strokeBorder(Color.primary.opacity(0.1), lineWidth: 1))
                    .padding(3)
                    .overlay(
                        RoundedRectangle(cornerRadius: 13, style: .continuous)
                            .strokeBorder(isSelected ? Color.accentColor : Color.clear, lineWidth: 2.5)
                    )
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 12.5, weight: isSelected ? .semibold : .medium))
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 4)
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityHint(detail)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// 示意图：亮点是展开后露出的隐藏图标，出现在菜单栏里、悬浮条里，或者两处都可能。
private struct ExpandModeArt: View {
    private static let revealedCount = 3
    private static let shownCount = 2
    private static let dotSize: CGFloat = 6
    private static let barColor = Color(white: 0.13)

    let mode: ExpandPresentationMode

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.primary.opacity(0.07)
            VStack(alignment: .trailing, spacing: 7) {
                HStack(spacing: 5) {
                    Spacer()
                    if mode != .popupBar {
                        revealedDots
                    }
                    Image(systemName: "ellipsis")
                        .font(.system(size: 9, weight: .bold))
                    ForEach(0..<Self.shownCount, id: \.self) { _ in
                        Circle().fill(.white.opacity(0.45)).frame(width: Self.dotSize, height: Self.dotSize)
                    }
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 8)
                .frame(height: 16)
                .background(Self.barColor)

                if mode != .inline {
                    revealedDots
                        .padding(.horizontal, 8)
                        .frame(height: 17)
                        .background { popupCapsule }
                        .padding(.trailing, 14)
                }
            }
        }
        .frame(height: 74)
        .accessibilityHidden(true)
    }

    /// 自动模式只在放不下时才用悬浮条，所以画成虚线。
    @ViewBuilder
    private var popupCapsule: some View {
        if mode == .automatic {
            Capsule().strokeBorder(Color.primary.opacity(0.4), style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
        } else {
            Capsule().fill(Self.barColor)
        }
    }

    private var revealedDots: some View {
        HStack(spacing: 5) {
            ForEach(0..<Self.revealedCount, id: \.self) { _ in
                Circle().fill(Color.accentColor).frame(width: Self.dotSize, height: Self.dotSize)
            }
        }
    }
}
