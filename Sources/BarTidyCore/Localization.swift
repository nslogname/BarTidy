import Foundation

/// Supported UI languages for BarTidy.
public enum AppLanguage: String, Codable, CaseIterable, Identifiable, Sendable {
    case system
    case zhHans = "zh-Hans"
    case zhHant = "zh-Hant"
    case en
    case ja
    case ko

    public var id: String { rawValue }

    /// Native display name shown in the language picker (self-describing regardless of current language).
    public var pickerDisplayName: String {
        switch self {
        case .system: return L10n.text(.languageSystem, lang: Self.resolvedSystemLanguage())
        case .zhHans: return "简体中文"
        case .zhHant: return "繁體中文"
        case .en: return "English"
        case .ja: return "日本語"
        case .ko: return "한국어"
        }
    }

    /// Resolves `.system` to one of the 5 concrete languages.
    public var resolved: ResolvedLanguage {
        switch self {
        case .system: return Self.resolvedSystemLanguage()
        case .zhHans: return .zhHans
        case .zhHant: return .zhHant
        case .en: return .en
        case .ja: return .ja
        case .ko: return .ko
        }
    }

    public static func resolvedSystemLanguage() -> ResolvedLanguage {
        for code in Locale.preferredLanguages {
            let lower = code.lowercased()
            if lower.hasPrefix("zh-hant") || lower.hasPrefix("zh-tw") || lower.hasPrefix("zh-hk") || lower.hasPrefix("zh-mo") {
                return .zhHant
            }
            if lower.hasPrefix("zh") {
                return .zhHans
            }
            if lower.hasPrefix("ja") {
                return .ja
            }
            if lower.hasPrefix("ko") {
                return .ko
            }
            if lower.hasPrefix("en") {
                return .en
            }
        }
        return .en
    }
}

public enum ResolvedLanguage: String, CaseIterable, Sendable {
    case zhHans = "zh-Hans"
    case zhHant = "zh-Hant"
    case en
    case ja
    case ko
}

/// Compile-time checked localization keys covering the entire BarTidy UI.
public enum L10nKey: String, CaseIterable, Sendable {
    // App chrome
    case windowTitle
    case appSubtitle
    case tabLayout
    case tabGeneral
    case tabDiagnostics

    // Sections
    case sectionShownTitle
    case sectionShownSubtitle
    case sectionHiddenTitle
    case sectionHiddenSubtitle
    case sectionAlwaysHiddenTitle
    case sectionAlwaysHiddenSubtitle

    // Expand modes
    case expandInline
    case expandPopupBar

    // Layout manager
    case layoutHeaderTitle
    case layoutHeaderSubtitle
    case filterPlaceholder
    case refreshIcons
    case capturingIcons
    case rescueNow
    case newAppsBadge
    case dropHerePlaceholder
    case footerDefaultHint
    case footerDraftPending
    case footerSystemFixed
    case footerTotalCountFormat
    case buttonRevert
    case buttonApply
    case progressPreparing
    case progressApplyingFormat
    case permBannerScreenRecording
    case permBannerAccessibility
    case btnGrantScreenRecording
    case btnGrantAccessibility
    case tooltipSystemFixed
    case tooltipDraggable
    case menuSystemFixed
    case menuNudgeLeft
    case menuNudgeRight
    case menuMoveToShown
    case menuMoveToHidden
    case menuMoveToAlwaysHidden

    // General settings
    case sectionDisplayHeading
    case labelLanguage
    case languageSystem
    case labelExpandMode
    case toggleAlwaysHidden
    case toggleHoverExpand
    case togglePopupAutoCollapse
    case labelAutoCollapseDelay
    case autoCollapseOff
    case secondsFormat
    case sectionHealingHeading
    case toggleAutoHeal
    case labelDefaultNewItemSection
    case defaultShownRecommended
    case defaultHiddenOption
    case sectionSystemHeading
    case toggleLaunchAtLogin
    case spacingCustomizedTitle
    case spacingCustomizedDetailFormat
    case spacingValueDefault
    case btnRestoreSpacingDefaults
    case spacingRestoredNotice

    // Updates
    case sectionUpdatesHeading
    case toggleAutoCheckUpdates
    case labelCurrentVersion
    case btnCheckForUpdates
    case updateChecking
    case updateUpToDateFormat
    case updateAvailableFormat
    case updateFailedFormat
    case btnDownloadDMG
    case btnViewReleaseNotes
    case btnCopyBrewUpgrade
    case btnCopy
    case btnCopied
    case btnLater
    case btnOK
    case ctxCheckForUpdates
    case ctxUpdateAvailableFormat
    case updateAlertVersionDetailFormat
    case updateNotesHeading
    case updateUpToDateHeading
    case updateFailedHeading

    // Diagnostics & permissions
    case permAccessibilityTitle
    case permAccessibilityDetail
    case permScreenRecordingTitle
    case permScreenRecordingDetail
    case permGranted
    case permNotGranted
    case btnOpenSystemSettings
    case logsHeading
    case btnRefreshPermissions
    case btnRunSelfHeal

    // Context menu & tooltips
    case statusTooltip
    case ctxRescue
    case ctxOpenSettings
    case ctxQuit

    // Popup bar
    case popupEmpty
    case popupShowAlwaysHidden
    case popupHideAlwaysHidden
    case popupExpandInline
    case popupClickHint
    case popupLeftClick
    case popupRightClick
    case popupOptionClick

    // System status items
    case sysClock
    case sysControlCenter
    case sysWiFi
    case sysBattery
    case sysSound
    case sysBluetooth
    case sysFocusModes
    case sysNowPlaying
    case sysScreenMirroring
    case sysDisplay
    case sysAirDrop
    case sysKeyboardBrightness
    case sysUserSwitcher
    case sysAccessibilityShortcuts
    case sysHearing
    case sysInputMethod
    case sysGenericControlItemFormat
}

public enum L10n {
    public static func text(_ key: L10nKey, lang: AppLanguage) -> String {
        text(key, lang: lang.resolved)
    }

    public static func text(_ key: L10nKey, lang: ResolvedLanguage) -> String {
        table[key]?[lang] ?? table[key]?[.en] ?? key.rawValue
    }

    public static func format(_ key: L10nKey, lang: AppLanguage, _ args: CVarArg...) -> String {
        let fmt = text(key, lang: lang)
        return String(format: fmt, arguments: args)
    }

    public static let table: [L10nKey: [ResolvedLanguage: String]] = [
        // App chrome
        .windowTitle: [
            .zhHans: "BarTidy — 菜单栏布局与设置",
            .zhHant: "BarTidy — 選單列佈局與設定",
            .en: "BarTidy — Menu Bar Layout & Settings",
            .ja: "BarTidy — メニューバー設定",
            .ko: "BarTidy — 메뉴 막대 레이아웃 및 설정"
        ],
        .appSubtitle: [
            .zhHans: "开源轻量 macOS 菜单栏管理器 · 防丢图标自愈引擎",
            .zhHant: "開源輕量 macOS 選單列管理器 · 防遺失圖示自癒引擎",
            .en: "Lightweight open-source macOS menu bar manager · Self-healing Watchdog",
            .ja: "軽量オープンソース macOS メニューバー管理 · アイコン自動復旧エンジン",
            .ko: "가벼운 오픈소스 macOS 메뉴 막대 관리자 · 아이콘 자동 복구 엔진"
        ],
        .tabLayout: [
            .zhHans: "布局管理",
            .zhHant: "佈局管理",
            .en: "Layout",
            .ja: "レイアウト",
            .ko: "레이아웃"
        ],
        .tabGeneral: [
            .zhHans: "通用设置",
            .zhHant: "一般設定",
            .en: "General",
            .ja: "一般",
            .ko: "일반"
        ],
        .tabDiagnostics: [
            .zhHans: "权限与自愈",
            .zhHant: "權限與自癒",
            .en: "Permissions",
            .ja: "権限と診断",
            .ko: "권한 및 진단"
        ],

        // Sections
        .sectionShownTitle: [
            .zhHans: "始终显示",
            .zhHant: "始終顯示",
            .en: "Shown",
            .ja: "常に表示",
            .ko: "항상 표시"
        ],
        .sectionShownSubtitle: [
            .zhHans: "常驻菜单栏右侧，始终可见",
            .zhHant: "常駐選單列右側，始終可見",
            .en: "Pinned on the right side of the menu bar",
            .ja: "メニューバー右側に常時表示",
            .ko: "메뉴 막대 오른쪽에 항상 표시"
        ],
        .sectionHiddenTitle: [
            .zhHans: "折叠隐藏",
            .zhHant: "折疊隱藏",
            .en: "Hidden",
            .ja: "折りたたみ",
            .ko: "접어서 숨김"
        ],
        .sectionHiddenSubtitle: [
            .zhHans: "平时折叠，点击或悬停 BarTidy 图标时展示",
            .zhHant: "平時折疊，點擊或懸停 BarTidy 圖示時顯示",
            .en: "Collapsed until you click or hover the BarTidy icon",
            .ja: "通常は非表示、クリックまたはホバーで展開",
            .ko: "평소에는 숨겨지고 클릭 또는 호버 시 표시"
        ],
        .sectionAlwaysHiddenTitle: [
            .zhHans: "始终隐藏",
            .zhHant: "始終隱藏",
            .en: "Always Hidden",
            .ja: "常に非表示",
            .ko: "항상 숨김"
        ],
        .sectionAlwaysHiddenSubtitle: [
            .zhHans: "深度隐藏，仅在按住 Option 点击时展开",
            .zhHant: "深度隱藏，僅在按住 Option 點擊時展開",
            .en: "Deeply hidden; Option-click the BarTidy icon to reveal",
            .ja: "Option＋クリック時のみ表示",
            .ko: "Option+클릭 시에만 표시"
        ],

        // Expand modes
        .expandInline: [
            .zhHans: "原生菜单栏展开",
            .zhHant: "原生選單列展開",
            .en: "Expand in Menu Bar",
            .ja: "メニューバー内で展開",
            .ko: "메뉴 막대에서 바로 펼치기"
        ],
        .expandPopupBar: [
            .zhHans: "二级悬浮条（推荐刘海屏）",
            .zhHant: "二級懸浮列（推薦瀏海螢幕）",
            .en: "Secondary Popup Bar (Notch friendly)",
            .ja: "ポップアップバー（ノッチ画面向け）",
            .ko: "보조 팝업 막대 (노치 화면 권장)"
        ],

        // Layout manager
        .layoutHeaderTitle: [
            .zhHans: "菜单栏项目布局",
            .zhHant: "選單列項目佈局",
            .en: "Menu Bar Layout",
            .ja: "メニューバー項目の配置",
            .ko: "메뉴 막대 항목 배치"
        ],
        .layoutHeaderSubtitle: [
            .zhHans: "自由拖动调整顺序与分区（编辑期间不闪烁），排好后点击右下角「确定应用」。",
            .zhHant: "自由拖曳調整順序與分區（編輯期間不閃爍），排好後點擊右下角「確定套用」。",
            .en: "Drag icons freely without flicker, then click Apply to commit changes.",
            .ja: "ドラッグで自由に並び替え（編集中は点滅しません）。完了後に「適用」をクリック。",
            .ko: "깜빡임 없이 자유롭게 드래그하여 정렬한 뒤 오른쪽 아래 '적용'을 누르세요."
        ],
        .filterPlaceholder: [
            .zhHans: "过滤…",
            .zhHant: "篩選…",
            .en: "Filter…",
            .ja: "絞り込み…",
            .ko: "필터…"
        ],
        .refreshIcons: [
            .zhHans: "刷新图标",
            .zhHant: "重新整理圖示",
            .en: "Refresh",
            .ja: "更新",
            .ko: "새로고침"
        ],
        .capturingIcons: [
            .zhHans: "抓取中…",
            .zhHant: "擷取中…",
            .en: "Capturing…",
            .ja: "取得中…",
            .ko: "캡처 중…"
        ],
        .rescueNow: [
            .zhHans: "一键自愈",
            .zhHant: "一鍵自癒",
            .en: "Self-Heal",
            .ja: "自動復旧",
            .ko: "자동 복구"
        ],
        .newAppsBadge: [
            .zhHans: "新应用默认",
            .zhHant: "新應用預設",
            .en: "New Apps Default",
            .ja: "新規アプリの既定",
            .ko: "새 앱 기본 위치"
        ],
        .dropHerePlaceholder: [
            .zhHans: "拖动图标到此处",
            .zhHant: "拖曳圖示至此處",
            .en: "Drag icons here",
            .ja: "ここにアイコンをドラッグ",
            .ko: "여기로 아이콘을 드래그하세요"
        ],
        .footerDefaultHint: [
            .zhHans: "拖动图标经过其他图标即可实时让位排序，排完点击右下角「确定应用」。",
            .zhHant: "拖曳圖示經過其他圖示即可即時讓位排序，排完點擊右下角「確定套用」。",
            .en: "Drag across icons to reorder live, then click Apply to commit.",
            .ja: "アイコンを重ねてリアルタイムに並び替え、「適用」で反映します。",
            .ko: "다른 아이콘 위로 드래그하여 실시간 정렬한 뒤 '적용'을 클릭하세요."
        ],
        .footerDraftPending: [
            .zhHans: "有未应用的布局改动，排好后点击右侧「确定应用」。",
            .zhHant: "有未套用的佈局變更，排好後點擊右側「確定套用」。",
            .en: "Unapplied layout changes — click Apply when ready.",
            .ja: "未適用の変更があります。「適用」をクリックして反映してください。",
            .ko: "적용되지 않은 변경 사항이 있습니다. 준비되면 '적용'을 누르세요."
        ],
        .footerSystemFixed: [
            .zhHans: "（系统固定）",
            .zhHant: "（系統固定）",
            .en: "(System pinned)",
            .ja: "（システム固定）",
            .ko: "(시스템 고정)"
        ],
        .footerTotalCountFormat: [
            .zhHans: "共 %d 个菜单栏项目",
            .zhHant: "共 %d 個選單列項目",
            .en: "%d menu bar items",
            .ja: "全 %d 件のメニュー項目",
            .ko: "총 %d개 메뉴 막대 항목"
        ],
        .buttonRevert: [
            .zhHans: "还原",
            .zhHant: "還原",
            .en: "Revert",
            .ja: "元に戻す",
            .ko: "되돌리기"
        ],
        .buttonApply: [
            .zhHans: "确定应用",
            .zhHant: "確定套用",
            .en: "Apply",
            .ja: "適用",
            .ko: "적용"
        ],
        .progressPreparing: [
            .zhHans: "准备调整菜单栏…",
            .zhHant: "準備調整選單列…",
            .en: "Preparing menu bar…",
            .ja: "メニューバーを準備中…",
            .ko: "메뉴 막대 준비 중…"
        ],
        .progressApplyingFormat: [
            .zhHans: "正在应用 %d/%d…",
            .zhHant: "正在套用 %d/%d…",
            .en: "Applying %d/%d…",
            .ja: "適用中 %d/%d…",
            .ko: "적용 중 %d/%d…"
        ],
        .permBannerScreenRecording: [
            .zhHans: "授予「屏幕录制」后即可显示真实的菜单栏图标",
            .zhHant: "授予「螢幕錄製」後即可顯示真實的選單列圖示",
            .en: "Grant Screen Recording to display live menu bar icons",
            .ja: "「画面収録」を許可すると実際のメニューアイコンが表示されます",
            .ko: "'화면 기록' 권한을 허용하면 실제 메뉴 막대 아이콘이 표시됩니다"
        ],
        .permBannerAccessibility: [
            .zhHans: "授予「辅助功能」后即可在点击「确定应用」时自动同步顶部菜单栏",
            .zhHant: "授予「輔助使用」後即可在點擊「確定套用」時自動同步頂部選單列",
            .en: "Grant Accessibility to move icons and forward clicks",
            .ja: "「アクセシビリティ」を許可すると配置の適用やクリック転送が有効になります",
            .ko: "'손쉬운 사용' 권한을 허용하면 자동 정렬 및 클릭 전달이 작동합니다"
        ],
        .btnGrantScreenRecording: [
            .zhHans: "授权屏幕录制",
            .zhHant: "授權螢幕錄製",
            .en: "Grant Screen Recording",
            .ja: "画面収録を許可",
            .ko: "화면 기록 허용"
        ],
        .btnGrantAccessibility: [
            .zhHans: "授权辅助功能",
            .zhHant: "授權輔助使用",
            .en: "Grant Accessibility",
            .ja: "アクセシビリティを許可",
            .ko: "손쉬운 사용 허용"
        ],
        .tooltipSystemFixed: [
            .zhHans: "（系统固定）",
            .zhHant: "（系統固定）",
            .en: " (System pinned)",
            .ja: "（システム固定）",
            .ko: " (시스템 고정)"
        ],
        .tooltipDraggable: [
            .zhHans: " — 拖动排序或右键调整",
            .zhHant: " — 拖曳排序或右鍵調整",
            .en: " — Drag to reorder or right-click",
            .ja: " — ドラッグで並び替え、または右クリック",
            .ko: " — 드래그하여 정렬 또는 우클릭"
        ],
        .menuSystemFixed: [
            .zhHans: "系统固定项（不可移动）",
            .zhHant: "系統固定項目（無法移動）",
            .en: "System pinned (cannot be moved)",
            .ja: "システム固定項目（移動不可）",
            .ko: "시스템 고정 항목 (이동 불가)"
        ],
        .menuNudgeLeft: [
            .zhHans: "向左移一位",
            .zhHant: "向左移一位",
            .en: "Move Left",
            .ja: "左へ移動",
            .ko: "왼쪽으로 이동"
        ],
        .menuNudgeRight: [
            .zhHans: "向右移一位",
            .zhHant: "向右移一位",
            .en: "Move Right",
            .ja: "右へ移動",
            .ko: "오른쪽으로 이동"
        ],
        .menuMoveToShown: [
            .zhHans: "移至：始终显示",
            .zhHant: "移至：始終顯示",
            .en: "Move to Shown",
            .ja: "「常に表示」へ移動",
            .ko: "'항상 표시'로 이동"
        ],
        .menuMoveToHidden: [
            .zhHans: "移至：折叠隐藏",
            .zhHant: "移至：折疊隱藏",
            .en: "Move to Hidden",
            .ja: "「折りたたみ」へ移動",
            .ko: "'접어서 숨김'으로 이동"
        ],
        .menuMoveToAlwaysHidden: [
            .zhHans: "移至：始终隐藏",
            .zhHant: "移至：始終隱藏",
            .en: "Move to Always Hidden",
            .ja: "「常に非表示」へ移動",
            .ko: "'항상 숨김'으로 이동"
        ],

        // General settings
        .sectionDisplayHeading: [
            .zhHans: "展开与展示方式",
            .zhHant: "展開與顯示方式",
            .en: "Display & Expansion",
            .ja: "表示と展開",
            .ko: "표시 및 펼치기 방식"
        ],
        .labelLanguage: [
            .zhHans: "界面语言",
            .zhHant: "介面語言",
            .en: "Language",
            .ja: "言語",
            .ko: "언어"
        ],
        .languageSystem: [
            .zhHans: "跟随系统",
            .zhHant: "跟隨系統",
            .en: "Follow System",
            .ja: "システムに従う",
            .ko: "시스템 설정 따르기"
        ],
        .labelExpandMode: [
            .zhHans: "点击主图标时的展开模式",
            .zhHant: "點擊主圖示時的展開模式",
            .en: "Reveal Mode",
            .ja: "展開モード",
            .ko: "펼치기 모드"
        ],
        .toggleAlwaysHidden: [
            .zhHans: "启用第三区（始终隐藏）",
            .zhHant: "啟用第三區（始終隱藏）",
            .en: "Enable Always Hidden Zone",
            .ja: "「常に非表示」ゾーンを有効化",
            .ko: "'항상 숨김' 영역 사용"
        ],
        .toggleHoverExpand: [
            .zhHans: "鼠标悬停在主图标上自动展开",
            .zhHant: "滑鼠懸停在主圖示上自動展開",
            .en: "Auto-expand on hover",
            .ja: "アイコンへのホバーで自動展開",
            .ko: "아이콘에 마우스를 올리면 자동 펼치기"
        ],
        .togglePopupAutoCollapse: [
            .zhHans: "二级悬浮条点击图标后自动收起",
            .zhHant: "二級懸浮列點擊圖示後自動收合",
            .en: "Auto-collapse after clicking in Popup Bar",
            .ja: "ポップアップバーでクリック後に自動で閉じる",
            .ko: "팝업 막대에서 클릭 후 자동 접기"
        ],
        .labelAutoCollapseDelay: [
            .zhHans: "原地展开后自动折叠时间",
            .zhHant: "原地展開後自動折疊時間",
            .en: "Auto-collapse delay",
            .ja: "自動折りたたみの待機時間",
            .ko: "자동 접기 대기 시간"
        ],
        .autoCollapseOff: [
            .zhHans: "关闭",
            .zhHant: "關閉",
            .en: "Off",
            .ja: "オフ",
            .ko: "끔"
        ],
        .secondsFormat: [
            .zhHans: "%d 秒",
            .zhHant: "%d 秒",
            .en: "%ds",
            .ja: "%d 秒",
            .ko: "%d초"
        ],
        .sectionHealingHeading: [
            .zhHans: "防丢图标自愈策略",
            .zhHant: "防遺失圖示自癒策略",
            .en: "Self-Healing Watchdog",
            .ja: "アイコン自動復旧ポリシー",
            .ko: "아이콘 자동 복구 정책"
        ],
        .toggleAutoHeal: [
            .zhHans: "应用启动 / 重启时自动巡检并捞回错位图标",
            .zhHant: "應用啟動 / 重啟時自動巡檢並撈回錯位圖示",
            .en: "Automatically rescue offscreen icons when apps relaunch",
            .ja: "アプリ再起動時に見失ったアイコンを自動で復旧",
            .ko: "앱 재실행 시 화면 밖으로 밀린 아이콘 자동 복구"
        ],
        .labelDefaultNewItemSection: [
            .zhHans: "未配置规则的新应用默认放入",
            .zhHant: "未設定規則的新應用預設放入",
            .en: "Default zone for new apps",
            .ja: "新規アプリの既定ゾーン",
            .ko: "새 앱의 기본 위치"
        ],
        .defaultShownRecommended: [
            .zhHans: "始终显示（推荐）",
            .zhHant: "始終顯示（推薦）",
            .en: "Shown (Recommended)",
            .ja: "常に表示（推奨）",
            .ko: "항상 표시 (권장)"
        ],
        .defaultHiddenOption: [
            .zhHans: "折叠隐藏",
            .zhHant: "折疊隱藏",
            .en: "Hidden",
            .ja: "折りたたみ",
            .ko: "접어서 숨김"
        ],
        .sectionSystemHeading: [
            .zhHans: "系统集成",
            .zhHant: "系統整合",
            .en: "System Integration",
            .ja: "システム連携",
            .ko: "시스템 통합"
        ],
        .toggleLaunchAtLogin: [
            .zhHans: "登录 macOS 时自动启动 BarTidy",
            .zhHant: "登入 macOS 時自動啟動 BarTidy",
            .en: "Launch BarTidy at login",
            .ja: "ログイン時に BarTidy を自動起動",
            .ko: "macOS 로그인 시 BarTidy 자동 실행"
        ],
        .spacingCustomizedTitle: [
            .zhHans: "菜单栏图标间距已被修改",
            .zhHant: "選單列圖示間距已被修改",
            .en: "Menu bar icon spacing has been modified",
            .ja: "メニューバーのアイコン間隔が変更されています",
            .ko: "메뉴 막대 아이콘 간격이 변경되어 있습니다"
        ],
        .spacingCustomizedDetailFormat: [
            .zhHans: "当前间距 %@、内边距 %@（通常由其他菜单栏工具写入），可能导致图标挤在一起或间距不均。",
            .zhHant: "目前間距 %@、內距 %@（通常由其他選單列工具寫入），可能導致圖示擠在一起或間距不均。",
            .en: "Current spacing %@, padding %@ (usually set by another menu bar tool). Icons may look cramped or unevenly spaced.",
            .ja: "現在の間隔 %@、余白 %@（通常は他のメニューバーツールが設定）。アイコンが詰まったり間隔が不揃いになることがあります。",
            .ko: "현재 간격 %@, 여백 %@ (보통 다른 메뉴 막대 도구가 설정함). 아이콘이 붙어 보이거나 간격이 고르지 않을 수 있습니다."
        ],
        .spacingValueDefault: [
            .zhHans: "默认",
            .zhHant: "預設",
            .en: "default",
            .ja: "既定",
            .ko: "기본값"
        ],
        .btnRestoreSpacingDefaults: [
            .zhHans: "恢复系统默认间距",
            .zhHant: "恢復系統預設間距",
            .en: "Restore System Default Spacing",
            .ja: "システム既定の間隔に戻す",
            .ko: "시스템 기본 간격으로 복원"
        ],
        .spacingRestoredNotice: [
            .zhHans: "已恢复系统默认间距，注销并重新登录后对所有图标生效。",
            .zhHant: "已恢復系統預設間距，登出並重新登入後對所有圖示生效。",
            .en: "System default spacing restored. Log out and back in for it to apply to all icons.",
            .ja: "既定の間隔に戻しました。すべてのアイコンに反映するには、ログアウトして再ログインしてください。",
            .ko: "시스템 기본 간격으로 복원했습니다. 모든 아이콘에 적용하려면 로그아웃 후 다시 로그인하세요."
        ],

        // Diagnostics & permissions
        .permAccessibilityTitle: [
            .zhHans: "辅助功能（Accessibility）",
            .zhHant: "輔助使用（Accessibility）",
            .en: "Accessibility",
            .ja: "アクセシビリティ",
            .ko: "손쉬운 사용"
        ],
        .permAccessibilityDetail: [
            .zhHans: "用于跨区移动图标、二级悬浮条点击转发以及应用重启后自动捞回图标。",
            .zhHant: "用於跨區移動圖示、二級懸浮列點擊轉發以及應用重啟後自動撈回圖示。",
            .en: "Required to reorder menu bar icons, forward Popup Bar clicks, and rescue relaunched apps.",
            .ja: "アイコン移動、ポップアップバーのクリック転送、再起動時の自動復旧に必要です。",
            .ko: "아이콘 이동, 팝업 막대 클릭 전달 및 앱 재실행 시 자동 복구에 필요합니다."
        ],
        .permScreenRecordingTitle: [
            .zhHans: "屏幕录制（Screen Recording）",
            .zhHant: "螢幕錄製（Screen Recording）",
            .en: "Screen Recording",
            .ja: "画面収録",
            .ko: "화면 기록"
        ],
        .permScreenRecordingDetail: [
            .zhHans: "用于通过 ScreenCaptureKit 抓取真实菜单栏图标预览；未授予时自动降级显示应用图标。",
            .zhHant: "用於透過 ScreenCaptureKit 擷取真實選單列圖示預覽；未授予時自動降級顯示應用圖示。",
            .en: "Captures crisp live previews of menu bar icons via ScreenCaptureKit; falls back to app icons if unset.",
            .ja: "ScreenCaptureKit で実際のアイコン画像を取得します（未許可時はアプリアイコンを表示）。",
            .ko: "ScreenCaptureKit으로 실제 메뉴 막대 아이콘을 캡처합니다 (미허용 시 앱 아이콘 표시)."
        ],
        .permGranted: [
            .zhHans: "已授权",
            .zhHant: "已授權",
            .en: "Granted",
            .ja: "許可済み",
            .ko: "허용됨"
        ],
        .permNotGranted: [
            .zhHans: "未授权",
            .zhHant: "未授權",
            .en: "Not Granted",
            .ja: "未許可",
            .ko: "미허용"
        ],
        .btnOpenSystemSettings: [
            .zhHans: "前往系统设置授权",
            .zhHant: "前往系統設定授權",
            .en: "Open System Settings",
            .ja: "システム設定を開く",
            .ko: "시스템 설정 열기"
        ],
        .logsHeading: [
            .zhHans: "自愈 Watchdog 实时日志",
            .zhHant: "自癒 Watchdog 即時日誌",
            .en: "Watchdog Activity Log",
            .ja: "Watchdog アクティビティログ",
            .ko: "Watchdog 실시간 로그"
        ],
        .btnRefreshPermissions: [
            .zhHans: "刷新权限状态",
            .zhHant: "重新整理權限狀態",
            .en: "Refresh Status",
            .ja: "状態を更新",
            .ko: "권한 상태 새로고침"
        ],
        .btnRunSelfHeal: [
            .zhHans: "立即自愈巡检",
            .zhHant: "立即自癒巡檢",
            .en: "Run Self-Heal",
            .ja: "今すぐ復旧チェック",
            .ko: "지금 자동 복구 실행"
        ],

        // Context menu & tooltips
        .statusTooltip: [
            .zhHans: "BarTidy — 左键展开/折叠，Option+左键显示全部，右键打开菜单",
            .zhHant: "BarTidy — 左鍵展開/折疊，Option+左鍵顯示全部，右鍵開啟選單",
            .en: "BarTidy — Click to toggle, Option-click to show all, Right-click for menu",
            .ja: "BarTidy — クリックで開閉、Option+クリックで全表示、右クリックでメニュー",
            .ko: "BarTidy — 클릭하여 펼치기/접기, Option+클릭 전체 표시, 우클릭 메뉴"
        ],
        .ctxRescue: [
            .zhHans: "一键自愈",
            .zhHant: "一鍵自癒",
            .en: "Self-Heal",
            .ja: "自動復旧",
            .ko: "자동 복구"
        ],
        .ctxOpenSettings: [
            .zhHans: "设置…",
            .zhHant: "設定…",
            .en: "Settings…",
            .ja: "設定…",
            .ko: "설정…"
        ],
        .ctxQuit: [
            .zhHans: "退出 BarTidy",
            .zhHant: "結束 BarTidy",
            .en: "Quit BarTidy",
            .ja: "BarTidy を終了",
            .ko: "BarTidy 종료"
        ],

        // Popup bar
        .popupEmpty: [
            .zhHans: "折叠区暂无图标",
            .zhHant: "折疊區暫無圖示",
            .en: "No hidden icons",
            .ja: "折りたたまれた項目はありません",
            .ko: "숨겨진 아이콘 없음"
        ],
        .popupShowAlwaysHidden: [
            .zhHans: "显示始终隐藏区",
            .zhHant: "顯示始終隱藏區",
            .en: "Show Always Hidden items",
            .ja: "「常に非表示」を表示",
            .ko: "'항상 숨김' 항목 표시"
        ],
        .popupHideAlwaysHidden: [
            .zhHans: "收起始终隐藏区",
            .zhHant: "收合始終隱藏區",
            .en: "Hide Always Hidden items",
            .ja: "「常に非表示」を隠す",
            .ko: "'항상 숨김' 항목 숨기기"
        ],
        .popupExpandInline: [
            .zhHans: "在顶部菜单栏原地展开",
            .zhHant: "在頂部選單列原地展開",
            .en: "Expand in menu bar",
            .ja: "メニューバー内で展開",
            .ko: "메뉴 막대에서 바로 펼치기"
        ],
        .popupClickHint: [
            .zhHans: " — 左键点击，右键菜单，Option+左键可选点击",
            .zhHant: " — 左鍵點擊，右鍵選單，Option+左鍵可選點擊",
            .en: " — Click, Right-click, or Option-click",
            .ja: " — クリック / 右クリック / Option+クリック",
            .ko: " — 클릭, 우클릭 또는 Option+클릭"
        ],
        .popupLeftClick: [
            .zhHans: "左键点击此图标",
            .zhHant: "左鍵點擊此圖示",
            .en: "Left Click",
            .ja: "左クリック",
            .ko: "왼쪽 클릭"
        ],
        .popupRightClick: [
            .zhHans: "右键点击此图标",
            .zhHant: "右鍵點擊此圖示",
            .en: "Right Click",
            .ja: "右クリック",
            .ko: "오른쪽 클릭"
        ],
        .popupOptionClick: [
            .zhHans: "Option + 左键点击",
            .zhHant: "Option + 左鍵點擊",
            .en: "Option + Click",
            .ja: "Option + クリック",
            .ko: "Option + 클릭"
        ],

        // System status items
        .sysClock: [
            .zhHans: "系统时钟", .zhHant: "系統時鐘", .en: "Clock", .ja: "時計", .ko: "시계"
        ],
        .sysControlCenter: [
            .zhHans: "控制中心", .zhHant: "控制中心", .en: "Control Center", .ja: "コントロールセンター", .ko: "제어 센터"
        ],
        .sysWiFi: [
            .zhHans: "Wi-Fi", .zhHant: "Wi-Fi", .en: "Wi-Fi", .ja: "Wi-Fi", .ko: "Wi-Fi"
        ],
        .sysBattery: [
            .zhHans: "电池", .zhHant: "電池", .en: "Battery", .ja: "バッテリー", .ko: "배터리"
        ],
        .sysSound: [
            .zhHans: "声音", .zhHant: "聲音", .en: "Sound", .ja: "サウンド", .ko: "사운드"
        ],
        .sysBluetooth: [
            .zhHans: "蓝牙", .zhHant: "藍牙", .en: "Bluetooth", .ja: "Bluetooth", .ko: "Bluetooth"
        ],
        .sysFocusModes: [
            .zhHans: "专注模式", .zhHant: "專注模式", .en: "Focus", .ja: "集中モード", .ko: "집중 모드"
        ],
        .sysNowPlaying: [
            .zhHans: "播放中", .zhHant: "播放中", .en: "Now Playing", .ja: "再生中", .ko: "지금 재생 중"
        ],
        .sysScreenMirroring: [
            .zhHans: "屏幕镜像", .zhHant: "螢幕鏡像輸出", .en: "Screen Mirroring", .ja: "画面ミラーリング", .ko: "화면 미러링"
        ],
        .sysDisplay: [
            .zhHans: "显示器", .zhHant: "顯示器", .en: "Display", .ja: "ディスプレイ", .ko: "디스플레이"
        ],
        .sysAirDrop: [
            .zhHans: "隔空投送", .zhHant: "AirDrop", .en: "AirDrop", .ja: "AirDrop", .ko: "AirDrop"
        ],
        .sysKeyboardBrightness: [
            .zhHans: "键盘亮度", .zhHant: "鍵盤亮度", .en: "Keyboard Brightness", .ja: "キーボードの輝度", .ko: "키보드 밝기"
        ],
        .sysUserSwitcher: [
            .zhHans: "快速用户切换", .zhHant: "快速切換使用者", .en: "Fast User Switching", .ja: "ファストユーザスイッチ", .ko: "빠른 사용자 전환"
        ],
        .sysAccessibilityShortcuts: [
            .zhHans: "辅助功能", .zhHant: "輔助使用", .en: "Accessibility", .ja: "アクセシビリティ", .ko: "손쉬운 사용"
        ],
        .sysHearing: [
            .zhHans: "听觉", .zhHant: "聽覺", .en: "Hearing", .ja: "聴覚", .ko: "청각"
        ],
        .sysInputMethod: [
            .zhHans: "输入法", .zhHant: "輸入法", .en: "Input Sources", .ja: "入力ソース", .ko: "입력 소스"
        ],
        .sysGenericControlItemFormat: [
            .zhHans: "系统控制项 #%d", .zhHant: "系統控制項 #%d", .en: "System Control #%d", .ja: "システム項目 #%d", .ko: "시스템 항목 #%d"
        ],

        // Updates
        .sectionUpdatesHeading: [
            .zhHans: "软件更新",
            .zhHant: "軟體更新",
            .en: "Software Updates",
            .ja: "ソフトウェアアップデート",
            .ko: "소프트웨어 업데이트"
        ],
        .toggleAutoCheckUpdates: [
            .zhHans: "启动时自动检查更新",
            .zhHant: "啟動時自動檢查更新",
            .en: "Automatically check for updates on launch",
            .ja: "起動時に自動でアップデートを確認",
            .ko: "실행 시 자동으로 업데이트 확인"
        ],
        .labelCurrentVersion: [
            .zhHans: "当前版本",
            .zhHant: "目前版本",
            .en: "Current Version",
            .ja: "現在のバージョン",
            .ko: "현재 버전"
        ],
        .btnCheckForUpdates: [
            .zhHans: "检查更新",
            .zhHant: "檢查更新",
            .en: "Check for Updates",
            .ja: "アップデートを確認",
            .ko: "업데이트 확인"
        ],
        .updateChecking: [
            .zhHans: "正在检查更新…",
            .zhHant: "正在檢查更新…",
            .en: "Checking for updates…",
            .ja: "アップデートを確認中…",
            .ko: "업데이트 확인 중…"
        ],
        .updateUpToDateFormat: [
            .zhHans: "已是最新版本（v%@）",
            .zhHant: "已是最新版本（v%@）",
            .en: "You're up to date (v%@)",
            .ja: "最新バージョンです（v%@）",
            .ko: "최신 버전입니다 (v%@)"
        ],
        .updateAvailableFormat: [
            .zhHans: "发现新版本 v%@",
            .zhHant: "發現新版本 v%@",
            .en: "Update available: v%@",
            .ja: "新しいバージョン v%@ があります",
            .ko: "새 버전 v%@ 사용 가능"
        ],
        .updateFailedFormat: [
            .zhHans: "检查更新失败：%@",
            .zhHant: "檢查更新失敗：%@",
            .en: "Update check failed: %@",
            .ja: "アップデートの確認に失敗しました：%@",
            .ko: "업데이트 확인 실패: %@"
        ],
        .btnDownloadDMG: [
            .zhHans: "下载 DMG",
            .zhHant: "下載 DMG",
            .en: "Download DMG",
            .ja: "DMG をダウンロード",
            .ko: "DMG 다운로드"
        ],
        .btnViewReleaseNotes: [
            .zhHans: "查看发布页",
            .zhHant: "檢視發佈頁",
            .en: "View Release",
            .ja: "リリースページを開く",
            .ko: "릴리스 보기"
        ],
        .btnCopyBrewUpgrade: [
            .zhHans: "复制 brew 升级命令",
            .zhHant: "複製 brew 升級指令",
            .en: "Copy brew upgrade",
            .ja: "brew 更新コマンドをコピー",
            .ko: "brew 업그레이드 복사"
        ],
        .btnCopy: [
            .zhHans: "复制",
            .zhHant: "複製",
            .en: "Copy",
            .ja: "コピー",
            .ko: "복사"
        ],
        .btnCopied: [
            .zhHans: "已复制",
            .zhHant: "已複製",
            .en: "Copied",
            .ja: "コピー済み",
            .ko: "복사됨"
        ],
        .btnLater: [
            .zhHans: "稍后",
            .zhHant: "稍後",
            .en: "Later",
            .ja: "後で",
            .ko: "나중에"
        ],
        .btnOK: [
            .zhHans: "好",
            .zhHant: "好",
            .en: "OK",
            .ja: "OK",
            .ko: "확인"
        ],
        .ctxCheckForUpdates: [
            .zhHans: "检查更新…",
            .zhHant: "檢查更新…",
            .en: "Check for Updates…",
            .ja: "アップデートを確認…",
            .ko: "업데이트 확인…"
        ],
        .ctxUpdateAvailableFormat: [
            .zhHans: "发现新版本 v%@…",
            .zhHant: "發現新版本 v%@…",
            .en: "Update Available (v%@)…",
            .ja: "新しいバージョン v%@…",
            .ko: "새 버전 v%@…"
        ],
        .updateAlertVersionDetailFormat: [
            .zhHans: "当前版本：v%@ → 最新版本：v%@",
            .zhHant: "目前版本：v%@ → 最新版本：v%@",
            .en: "Current: v%@ → Latest: v%@",
            .ja: "現在：v%@ → 最新：v%@",
            .ko: "현재: v%@ → 최신: v%@"
        ],
        .updateNotesHeading: [
            .zhHans: "更新说明",
            .zhHant: "更新說明",
            .en: "Release Notes",
            .ja: "リリースノート",
            .ko: "릴리스 노트"
        ],
        .updateUpToDateHeading: [
            .zhHans: "已是最新版本",
            .zhHant: "已是最新版本",
            .en: "You're Up to Date",
            .ja: "最新バージョンです",
            .ko: "최신 버전입니다"
        ],
        .updateFailedHeading: [
            .zhHans: "检查更新失败",
            .zhHant: "檢查更新失敗",
            .en: "Update Check Failed",
            .ja: "アップデートの確認に失敗",
            .ko: "업데이트 확인 실패"
        ]
    ]
}
