import SwiftUI
import BarTidyCore

/// 设置窗口：左边选页面，右边是内容；缺少权限时先显示授权引导。
struct SettingsRootView: View {
    private static let sidebarWidth: CGFloat = 216
    private static let guideTitle = "BarTidy"

    @ObservedObject var appState: AppState
    @State private var selectedPane = lastPane
    /// 窗口关闭后视图会释放，再次打开时回到上次的页面。
    private static var lastPane: SettingsPane = .layout

    /// 窗口刚打开时的标题，和第一个显示的页面一致。
    static func initialTitle(for appState: AppState) -> String {
        appState.isShowingPermissionGuide ? guideTitle : lastPane.title(lang: appState.preferences.language)
    }

    var body: some View {
        Group {
            if appState.isShowingPermissionGuide {
                PermissionGuideView(appState: appState)
                    .navigationTitle(Self.guideTitle)
            } else {
                splitView
            }
        }
        .frame(minWidth: 820, minHeight: 460)
        .onChange(of: selectedPane) { _, pane in Self.lastPane = pane }
    }

    private var splitView: some View {
        NavigationSplitView(columnVisibility: .constant(.all)) {
            sidebar
                .toolbar(removing: .sidebarToggle)
                .navigationSplitViewColumnWidth(min: Self.sidebarWidth, ideal: Self.sidebarWidth, max: Self.sidebarWidth)
        } detail: {
            detail
                .navigationTitle(selectedPane.title(lang: appState.preferences.language))
                .toolbar {
                    // 每页都有按钮，标题栏的高度才不会随页面变化。
                    ToolbarItem(placement: .primaryAction) { rescueButton }
                }
        }
        .navigationSplitViewStyle(.balanced)
    }

    private var rescueButton: some View {
        Button {
            Task { await appState.rescueAllIconsNow() }
        } label: {
            Label(appState.t(.rescueNow), systemImage: "lifepreserver")
        }
        .help(appState.t(.rescueNow))
        .disabled(appState.isReconciling)
    }

    private var sidebar: some View {
        // 点空白处会传入 nil，这时保留当前页面。
        List(selection: Binding<SettingsPane?>(get: { selectedPane }, set: { selectedPane = $0 ?? selectedPane })) {
            ForEach(SettingsPane.allCases) { pane in
                Label {
                    Text(pane.title(lang: appState.preferences.language))
                        .padding(.leading, 4)
                } icon: {
                    SidebarIcon(pane: pane)
                }
                .padding(.vertical, 3)
                .tag(pane)
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .top, spacing: 6) { brand }
        .safeAreaInset(edge: .bottom) {
            if let release = appState.hintedRelease {
                SidebarUpdateCard(release: release, appState: appState)
            }
        }
    }

    private var brand: some View {
        HStack(spacing: 10) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .interpolation(.high)
                .frame(width: 36, height: 36)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text("BarTidy")
                    .font(.system(size: 14, weight: .semibold))
                Text("v\(appState.currentVersionString)")
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 4)
    }

    @ViewBuilder
    private var detail: some View {
        switch selectedPane {
        case .layout: LayoutPane(appState: appState)
        case .expansion: ExpansionPane(appState: appState)
        case .general: GeneralPane(appState: appState)
        case .permissions: PermissionsPane(appState: appState)
        case .about: AboutPane(appState: appState)
        }
    }
}

enum SettingsPane: String, CaseIterable, Identifiable {
    case layout
    case expansion
    case general
    case permissions
    case about

    var id: String { rawValue }

    var symbolName: String {
        switch self {
        case .layout: return "menubar.rectangle"
        case .expansion: return "ellipsis"
        case .general: return "gearshape.fill"
        case .permissions: return "checkmark.shield.fill"
        case .about: return "info"
        }
    }

    var color: Color {
        switch self {
        case .layout: return .blue
        case .expansion: return .orange
        case .general: return .gray
        case .permissions: return .green
        case .about: return .teal
        }
    }

    func title(lang: AppLanguage) -> String {
        switch self {
        case .layout: return L10n.text(.tabLayout, lang: lang)
        case .expansion: return L10n.text(.tabExpansion, lang: lang)
        case .general: return L10n.text(.tabGeneral, lang: lang)
        case .permissions: return L10n.text(.tabDiagnostics, lang: lang)
        case .about: return L10n.text(.tabAbout, lang: lang)
        }
    }
}

private struct SidebarIcon: View {
    let pane: SettingsPane

    var body: some View {
        Image(systemName: pane.symbolName)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: 22, height: 22)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(pane.color.gradient))
            .accessibilityHidden(true)
    }
}

/// 侧边栏底部的新版本入口。
private struct SidebarUpdateCard: View {
    let release: ReleaseInfo
    let appState: AppState

    var body: some View {
        Button {
            appState.openUpdateWindow()
        } label: {
            HStack(spacing: 9) {
                Image(systemName: "arrow.down.circle.fill")
                    .font(.system(size: 18))
                    .foregroundStyle(Color.accentColor)
                VStack(alignment: .leading, spacing: 1) {
                    Text(appState.tf(.updateAvailableFormat, release.version.description))
                        .font(.system(size: 11.5, weight: .semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                    Text(appState.t(.btnViewUpdate))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.accentColor.opacity(0.12)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(12)
    }
}
