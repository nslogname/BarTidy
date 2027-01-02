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
    case expandAutomatic
    case expandModeHint
    case expandInline
    case expandPopupBar

    // Icon style
    case labelIconStyle
    case iconStyleCaptured
    case iconStyleAppIcon
    case spacingPreviewBleedHint

    // Layout manager
    case layoutHeaderTitle
    case layoutHeaderSubtitle
    case filterPlaceholder
    case refreshIcons
    case capturingIcons
    case rescueNow
    case newAppsBadge
    case newAppsBadgeHint
    case labelProtectionIndicator
    case protectionIndicatorHidden
    case protectionIndicatorPill
    case protectionIndicatorIcon
    case protectionIndicatorHint
    case protectionAccessMessage
    case protectionAccessAllow
    case dropHerePlaceholder
    case footerDefaultHint
    case gapsTitle
    case gapName
    case gapAdd
    case gapRemove
    case gapsHint
    case gapWidth
    case gapMark
    case gapMarkNone
    case gapMarkLine
    case gapMarkDot
    case gapMarkSymbol
    case gapColor
    case gapColorAutomatic
    case gapColorGray
    case gapColorRed
    case gapColorOrange
    case gapColorYellow
    case gapColorGreen
    case gapColorBlue
    case gapColorPurple
    case toggleZoneDividers
    case toggleZoneDividersHint
    case sortMenuHint
    case sortAscending
    case sortDescending
    case shownRoomFormat
    case shownRoomFull
    case shownRoomHint
    case layoutOptionsTitle
    case toggleExpandWhileDragging
    case toggleExpandWhileDraggingHint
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
    case labelToggleShortcut
    case shortcutNone
    case shortcutRecording
    case shortcutClear
    case shortcutTaken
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
    case labelMenuBarSpacing
    case spacingPresetSystem
    case spacingPresetComfortable
    case spacingPresetCompact
    case spacingPresetTight
    case spacingPresetCustomFormat
    case spacingValueDefault
    case spacingTightHint
    case spacingSystemItemsHint
    case btnRestoreSpacingDefaults
    case spacingPendingRelaunchNotice
    case btnRelaunchMenuBarApps
    case relaunchConfirmTitle
    case relaunchConfirmMessageFormat
    case relaunchConfirmButton
    case btnCancel
    case relaunchFailedFormat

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
    case btnUpdateNow
    case updatePhasePreparing
    case updatePhaseDownloading
    case updatePhaseExtracting
    case updatePhaseInstalling
    case updateInstallFailed
    case btnViewReleaseNotes
    case btnCopyBrewUpgrade
    case btnCopy
    case btnCopied
    case btnLater
    case btnViewUpdate
    case btnSkipVersion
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
    case permGuideTitle
    case permGuideSubtitle
    case permGuideRequired
    case permGuideOptional
    case permGuideOverrideTitle
    case permGuideOverrideSteps
    case permGuideAccessibilitySteps
    case permGuideScreenRecordingSteps
    case permGuideWaiting
    case permGuideLater
    case permGuideContinue
    case permLayoutTitle
    case permLayoutDetail
    case permLayoutSteps
    case permLayoutPanelMessage
    case btnAllowAccess
    case logsHeading
    case btnRefreshPermissions
    case btnRunSelfHeal

    // Context menu & tooltips
    case statusTooltip
    case toggleInvisibleTitle
    case toggleInvisibleDetail
    case ctxRescue
    case ctxOpenSettings
    case ctxQuit

    // Popup bar
    case popupEmpty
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
    case sysShortcuts
    case sysTimeMachine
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
        .expandAutomatic: [
            .zhHans: "自动",
            .zhHant: "自動",
            .en: "Automatic",
            .ja: "自動",
            .ko: "자동"
        ],
        .expandModeHint: [
            .zhHans: "自动：在菜单栏展开，图标放不下时改用悬浮条。",
            .zhHant: "自動：在選單列展開，圖示放不下時改用懸浮列。",
            .en: "Automatic uses the menu bar, or the Popup Bar when the icons don't fit.",
            .ja: "自動：メニューバーで展開し、収まらないときはポップアップバーに表示します。",
            .ko: "자동: 메뉴 막대에서 펼치고, 아이콘이 다 들어가지 않으면 팝업 막대를 사용합니다."
        ],
        .expandInline: [
            .zhHans: "菜单栏",
            .zhHant: "選單列",
            .en: "Menu bar",
            .ja: "メニューバー",
            .ko: "메뉴 막대"
        ],
        .expandPopupBar: [
            .zhHans: "悬浮条",
            .zhHant: "懸浮列",
            .en: "Popup Bar",
            .ja: "ポップアップバー",
            .ko: "팝업 막대"
        ],

        // Icon style
        .labelIconStyle: [
            .zhHans: "图标显示方式",
            .zhHant: "圖示顯示方式",
            .en: "Icon Style",
            .ja: "アイコンの表示方法",
            .ko: "아이콘 표시 방식"
        ],
        .iconStyleCaptured: [
            .zhHans: "菜单栏截图（需屏幕录制权限）",
            .zhHant: "選單列截圖（需螢幕錄製權限）",
            .en: "Menu Bar Glyphs (needs Screen Recording)",
            .ja: "メニューバーのキャプチャ（画面収録が必要）",
            .ko: "메뉴 막대 캡처 (화면 기록 권한 필요)"
        ],
        .iconStyleAppIcon: [
            .zhHans: "始终使用 App 图标",
            .zhHant: "一律使用 App 圖示",
            .en: "Always Use App Icons",
            .ja: "常に App アイコンを使用",
            .ko: "항상 앱 아이콘 사용"
        ],
        .spacingPreviewBleedHint: [
            .zhHans: "菜单栏图标间距已被修改，调小后图标预览会带上相邻图标的边缘。可恢复默认间距（注销后生效），或在设置中改用 App 图标。",
            .zhHant: "選單列圖示間距已被修改，調小後圖示預覽會帶到相鄰圖示的邊緣。可恢復預設間距（登出後生效），或在設定中改用 App 圖示。",
            .en: "Menu bar icon spacing has been modified. When it is tighter than usual, previews pick up the edges of neighboring icons. Restore the default spacing (applies after logging out) or switch to app icons in Settings.",
            .ja: "メニューバーのアイコン間隔が変更されています。狭くするとプレビューに隣のアイコンの端が写り込みます。既定の間隔に戻す（ログアウト後に反映）か、設定で App アイコンに切り替えてください。",
            .ko: "메뉴 막대 아이콘 간격이 변경되었습니다. 간격을 좁히면 미리보기에 옆 아이콘의 가장자리가 함께 찍힙니다. 기본 간격으로 복원하거나(로그아웃 후 적용) 설정에서 앱 아이콘으로 전환하세요."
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
        .labelProtectionIndicator: [
            .zhHans: "「系统与App保护覆盖」提示",
            .zhHant: "「覆蓋系統與App防護」提示",
            .en: "“System & App Protection Override” indicator",
            .ja: "「システムとアプリの保護の上書き」の表示",
            .ko: "'시스템 및 앱 보호 기능 오버라이드' 표시"
        ],
        .protectionIndicatorHidden: [
            .zhHans: "隐藏",
            .zhHant: "隱藏",
            .en: "Hide",
            .ja: "隠す",
            .ko: "숨기기"
        ],
        .protectionIndicatorPill: [
            .zhHans: "显示胶囊",
            .zhHant: "顯示膠囊",
            .en: "Show pill",
            .ja: "カプセルを表示",
            .ko: "캡슐 표시"
        ],
        .protectionIndicatorIcon: [
            .zhHans: "显示图标",
            .zhHant: "顯示圖示",
            .en: "Show icon",
            .ja: "アイコンを表示",
            .ko: "아이콘 표시"
        ],
        .protectionIndicatorHint: [
            .zhHans: "有应用使用辅助功能权限时，macOS 会一直显示它，BarTidy 自己也会触发。隐藏后不再提醒，仍可在系统设置中查看哪些应用有此权限。",
            .zhHant: "有應用程式使用輔助使用權限時，macOS 會一直顯示它，BarTidy 本身也會觸發。隱藏後不再提醒，仍可在系統設定中查看哪些應用程式有此權限。",
            .en: "macOS keeps it in the menu bar while any app uses Accessibility access, including BarTidy. Once hidden it no longer alerts you; System Settings still lists the apps with access.",
            .ja: "アクセシビリティ権限を使うアプリ（BarTidy を含む）があると、macOS はこれを表示し続けます。隠すと通知されなくなりますが、権限を持つアプリはシステム設定で確認できます。",
            .ko: "손쉬운 사용 권한을 쓰는 앱(BarTidy 포함)이 있으면 macOS가 이를 계속 표시합니다. 숨기면 더 이상 알려 주지 않지만, 권한이 있는 앱은 시스템 설정에서 확인할 수 있습니다."
        ],
        .protectionAccessMessage: [
            .zhHans: "请直接点「允许」选择这个 Preferences 文件夹。BarTidy 只修改控制中心菜单栏列表里这一个图标的设置。",
            .zhHant: "請直接按「允許」選擇這個 Preferences 檔案夾。BarTidy 只會修改控制中心選單列清單裡這一個圖示的設定。",
            .en: "Click Allow to choose this “Preferences” folder. BarTidy only changes this one icon's entry in Control Center's menu bar list.",
            .ja: "「許可」をクリックして、この「Preferences」フォルダを選択してください。BarTidy はコントロールセンターのメニューバーリストにあるこのアイコンの設定だけを変更します。",
            .ko: "'허용'을 클릭해 이 'Preferences' 폴더를 선택하세요. BarTidy는 제어 센터 메뉴 막대 목록에서 이 아이콘의 설정만 변경합니다."
        ],
        .protectionAccessAllow: [
            .zhHans: "允许",
            .zhHant: "允許",
            .en: "Allow",
            .ja: "許可",
            .ko: "허용"
        ],
        .newAppsBadgeHint: [
            .zhHans: "「新应用默认」只对第一次出现的应用生效，以前出现过的应用保持原位。",
            .zhHant: "「新應用預設」只對第一次出現的應用生效，以前出現過的應用保持原位。",
            .en: "“New Apps Default” only affects apps whose icon appears for the first time. Known apps keep their place.",
            .ja: "「新規アプリの既定」は初めて現れたアプリにのみ適用され、既知のアプリの位置は変わりません。",
            .ko: "'새 앱 기본 위치'는 처음 나타난 앱에만 적용되며, 기존 앱은 원래 위치를 유지합니다."
        ],
        .dropHerePlaceholder: [
            .zhHans: "拖动图标到此处",
            .zhHant: "拖曳圖示至此處",
            .en: "Drag icons here",
            .ja: "ここにアイコンをドラッグ",
            .ko: "여기로 아이콘을 드래그하세요"
        ],
        .sortMenuHint: [
            .zhHans: "按名称排序此分区",
            .zhHant: "按名稱排序此分區",
            .en: "Sort this section by name",
            .ja: "このゾーンを名前順に並べ替え",
            .ko: "이 영역을 이름순으로 정렬"
        ],
        .sortAscending: [
            .zhHans: "名称 A → Z",
            .zhHant: "名稱 A → Z",
            .en: "Name A → Z",
            .ja: "名前 A → Z",
            .ko: "이름 A → Z"
        ],
        .sortDescending: [
            .zhHans: "名称 Z → A",
            .zhHant: "名稱 Z → A",
            .en: "Name Z → A",
            .ja: "名前 Z → A",
            .ko: "이름 Z → A"
        ],
        .shownRoomFormat: [
            .zhHans: "还能放约 %d 个",
            .zhHant: "還能放約 %d 個",
            .en: "Room for about %d more",
            .ja: "あと約 %d 個",
            .ko: "약 %d개 더 가능"
        ],
        .shownRoomFull: [
            .zhHans: "已满",
            .zhHant: "已滿",
            .en: "Full",
            .ja: "満杯",
            .ko: "가득 참"
        ],
        .shownRoomHint: [
            .zhHans: "按现有图标的宽度估算；放不下的图标会被系统收起。",
            .zhHant: "依現有圖示的寬度估算；放不下的圖示會被系統收起。",
            .en: "Estimated from the width of your icons. macOS hides icons that do not fit.",
            .ja: "現在のアイコン幅からの目安です。入りきらないアイコンは macOS が隠します。",
            .ko: "현재 아이콘 너비로 추정한 값입니다. 들어가지 않는 아이콘은 macOS가 숨깁니다."
        ],
        .layoutOptionsTitle: [
            .zhHans: "选项",
            .zhHant: "選項",
            .en: "Options",
            .ja: "オプション",
            .ko: "옵션"
        ],
        .toggleExpandWhileDragging: [
            .zhHans: "按住 ⌘ 拖动菜单栏图标时展开所有分区",
            .zhHant: "按住 ⌘ 拖曳選單列圖示時展開所有分區",
            .en: "Show every section while ⌘-dragging a menu bar icon",
            .ja: "⌘ ドラッグ中はすべてのゾーンを表示",
            .ko: "⌘ 드래그 중 모든 영역 표시"
        ],
        .toggleExpandWhileDraggingHint: [
            .zhHans: "可以直接在菜单栏里把图标拖进任意分区，BarTidy 会记住。",
            .zhHant: "可以直接在選單列裡把圖示拖進任意分區，BarTidy 會記住。",
            .en: "Drop icons into any section right in the menu bar; BarTidy remembers where.",
            .ja: "メニューバー上で直接どのゾーンにも移動でき、BarTidy がその位置を記憶します。",
            .ko: "메뉴 막대에서 바로 원하는 영역으로 옮기면 BarTidy가 기억합니다."
        ],
        .gapsTitle: [
            .zhHans: "间隔",
            .zhHant: "間隔",
            .en: "Gaps",
            .ja: "間隔",
            .ko: "간격"
        ],
        .gapName: [
            .zhHans: "间隔",
            .zhHant: "間隔",
            .en: "Gap",
            .ja: "間隔",
            .ko: "간격"
        ],
        .gapAdd: [
            .zhHans: "添加间隔",
            .zhHant: "新增間隔",
            .en: "Add Gap",
            .ja: "間隔を追加",
            .ko: "간격 추가"
        ],
        .gapRemove: [
            .zhHans: "删除间隔",
            .zhHant: "刪除間隔",
            .en: "Remove Gap",
            .ja: "間隔を削除",
            .ko: "간격 삭제"
        ],
        .gapsHint: [
            .zhHans: "新间隔出现在「始终显示」最左侧，在上方拖到想要的位置后点「确定应用」。宽度和样式立即生效。",
            .zhHant: "新間隔出現在「始終顯示」最左側，在上方拖到想要的位置後點「確定套用」。寬度和樣式立即生效。",
            .en: "A new gap appears at the left end of Shown. Drag it into place above, then click Apply. Width and style change right away.",
            .ja: "新しい間隔は「常に表示」の左端に追加されます。上でドラッグして「適用」をクリックしてください。幅とスタイルはすぐに反映されます。",
            .ko: "새 간격은 '항상 표시'의 왼쪽 끝에 나타납니다. 위에서 원하는 위치로 드래그한 뒤 '적용'을 클릭하세요. 너비와 스타일은 바로 반영됩니다."
        ],
        .gapWidth: [
            .zhHans: "宽度",
            .zhHant: "寬度",
            .en: "Width",
            .ja: "幅",
            .ko: "너비"
        ],
        .gapMark: [
            .zhHans: "标记",
            .zhHant: "標記",
            .en: "Mark",
            .ja: "マーク",
            .ko: "표시"
        ],
        .gapMarkNone: [
            .zhHans: "空白",
            .zhHant: "空白",
            .en: "None",
            .ja: "なし",
            .ko: "없음"
        ],
        .gapMarkLine: [
            .zhHans: "竖线",
            .zhHant: "直線",
            .en: "Line",
            .ja: "縦線",
            .ko: "세로선"
        ],
        .gapMarkDot: [
            .zhHans: "圆点",
            .zhHant: "圓點",
            .en: "Dot",
            .ja: "ドット",
            .ko: "점"
        ],
        .gapMarkSymbol: [
            .zhHans: "符号",
            .zhHant: "符號",
            .en: "Symbol",
            .ja: "記号",
            .ko: "기호"
        ],
        .gapColor: [
            .zhHans: "颜色",
            .zhHant: "顏色",
            .en: "Color",
            .ja: "色",
            .ko: "색상"
        ],
        .gapColorAutomatic: [
            .zhHans: "自动",
            .zhHant: "自動",
            .en: "Automatic",
            .ja: "自動",
            .ko: "자동"
        ],
        .gapColorGray: [
            .zhHans: "灰色",
            .zhHant: "灰色",
            .en: "Gray",
            .ja: "グレー",
            .ko: "회색"
        ],
        .gapColorRed: [
            .zhHans: "红色",
            .zhHant: "紅色",
            .en: "Red",
            .ja: "レッド",
            .ko: "빨간색"
        ],
        .gapColorOrange: [
            .zhHans: "橙色",
            .zhHant: "橙色",
            .en: "Orange",
            .ja: "オレンジ",
            .ko: "주황색"
        ],
        .gapColorYellow: [
            .zhHans: "黄色",
            .zhHant: "黃色",
            .en: "Yellow",
            .ja: "イエロー",
            .ko: "노란색"
        ],
        .gapColorGreen: [
            .zhHans: "绿色",
            .zhHant: "綠色",
            .en: "Green",
            .ja: "グリーン",
            .ko: "초록색"
        ],
        .gapColorBlue: [
            .zhHans: "蓝色",
            .zhHant: "藍色",
            .en: "Blue",
            .ja: "ブルー",
            .ko: "파란색"
        ],
        .gapColorPurple: [
            .zhHans: "紫色",
            .zhHant: "紫色",
            .en: "Purple",
            .ja: "パープル",
            .ko: "보라색"
        ],
        .toggleZoneDividers: [
            .zhHans: "展开时在分区交界处显示分隔线",
            .zhHant: "展開時在分區交界處顯示分隔線",
            .en: "Show a line between sections while expanded",
            .ja: "展開中はゾーンの境目に線を表示",
            .ko: "펼친 동안 영역 사이에 선 표시"
        ],
        .toggleZoneDividersHint: [
            .zhHans: "方便看清哪些图标平时是隐藏的。",
            .zhHant: "方便看清哪些圖示平時是隱藏的。",
            .en: "Shows which icons are usually hidden.",
            .ja: "普段は隠れているアイコンを見分けやすくします。",
            .ko: "평소에 숨겨지는 아이콘을 구분하기 쉽습니다."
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
        .labelToggleShortcut: [
            .zhHans: "展开 / 收起的全局快捷键",
            .zhHant: "展開 / 收合的全域快速鍵",
            .en: "Global shortcut to show or hide",
            .ja: "開閉のグローバルショートカット",
            .ko: "펼치기/접기 전역 단축키"
        ],
        .shortcutNone: [
            .zhHans: "点击设置",
            .zhHant: "點擊設定",
            .en: "Record Shortcut",
            .ja: "クリックして設定",
            .ko: "클릭하여 설정"
        ],
        .shortcutRecording: [
            .zhHans: "请按下快捷键…",
            .zhHant: "請按下快速鍵…",
            .en: "Press keys…",
            .ja: "キーを押してください…",
            .ko: "키를 누르세요…"
        ],
        .shortcutClear: [
            .zhHans: "清除快捷键",
            .zhHant: "清除快速鍵",
            .en: "Clear Shortcut",
            .ja: "ショートカットを消去",
            .ko: "단축키 지우기"
        ],
        .shortcutTaken: [
            .zhHans: "这个组合已被系统占用，请换一个。",
            .zhHant: "這個組合已被系統占用，請換一個。",
            .en: "macOS already uses these keys. Choose different ones.",
            .ja: "このキーは macOS が使用しています。別のキーを選んでください。",
            .ko: "macOS에서 이미 사용하는 키입니다. 다른 키를 선택하세요."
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
        .labelMenuBarSpacing: [
            .zhHans: "菜单栏图标间距",
            .zhHant: "選單列圖示間距",
            .en: "Menu bar icon spacing",
            .ja: "メニューバーのアイコン間隔",
            .ko: "메뉴 막대 아이콘 간격"
        ],
        .spacingPresetSystem: [
            .zhHans: "系统默认",
            .zhHant: "系統預設",
            .en: "System default",
            .ja: "システム既定",
            .ko: "시스템 기본값"
        ],
        .spacingPresetComfortable: [
            .zhHans: "适中",
            .zhHant: "適中",
            .en: "Comfortable",
            .ja: "標準",
            .ko: "보통"
        ],
        .spacingPresetCompact: [
            .zhHans: "紧凑",
            .zhHant: "緊湊",
            .en: "Compact",
            .ja: "狭め",
            .ko: "좁게"
        ],
        .spacingPresetTight: [
            .zhHans: "极紧凑",
            .zhHant: "極緊湊",
            .en: "Tight",
            .ja: "最小",
            .ko: "매우 좁게"
        ],
        .spacingPresetCustomFormat: [
            .zhHans: "自定义（间距 %@、内边距 %@）",
            .zhHant: "自訂（間距 %@、內距 %@）",
            .en: "Custom (spacing %@, padding %@)",
            .ja: "カスタム（間隔 %@、余白 %@）",
            .ko: "사용자 지정 (간격 %@, 여백 %@)"
        ],
        .spacingSystemItemsHint: [
            .zhHans: "macOS 27 上，此设置对 Wi-Fi、控制中心和时钟等系统图标无效，它们的间距是固定的。",
            .zhHant: "在 macOS 27 上，此設定對 Wi-Fi、控制中心和時鐘等系統圖示無效，它們的間距是固定的。",
            .en: "On macOS 27, this does not affect system icons such as Wi-Fi, Control Center and the clock. Their spacing is fixed.",
            .ja: "macOS 27 では、Wi-Fi、コントロールセンター、時計などのシステムアイコンには適用されません。これらの間隔は固定です。",
            .ko: "macOS 27에서는 Wi-Fi, 제어 센터, 시계 등 시스템 아이콘에 적용되지 않습니다. 이 아이콘들의 간격은 고정되어 있습니다."
        ],
        .spacingTightHint: [
            .zhHans: "极紧凑时图标几乎相贴，截取的图标预览可能带上相邻图标的边缘。",
            .zhHant: "極緊湊時圖示幾乎相貼，擷取的圖示預覽可能帶上相鄰圖示的邊緣。",
            .en: "Icons nearly touch at this spacing, so captured previews may include the edges of neighboring icons.",
            .ja: "この間隔ではアイコン同士がほぼ接するため、取り込んだプレビューに隣のアイコンの端が写ることがあります。",
            .ko: "이 간격에서는 아이콘이 거의 붙어 있어 캡처한 미리보기에 옆 아이콘의 가장자리가 포함될 수 있습니다."
        ],
        .spacingPendingRelaunchNotice: [
            .zhHans: "间距已保存。菜单栏里的 App 重启后才会使用新间距，也可以注销并重新登录。",
            .zhHant: "間距已儲存。選單列中的 App 重新啟動後才會使用新間距，也可以登出並重新登入。",
            .en: "Spacing saved. Apps in the menu bar pick it up when they relaunch, or after you log out and back in.",
            .ja: "間隔を保存しました。メニューバーの App は再起動後に新しい間隔を使います。ログアウトして再ログインしても反映されます。",
            .ko: "간격을 저장했습니다. 메뉴 막대의 앱은 다시 실행하면 새 간격을 사용합니다. 로그아웃 후 다시 로그인해도 적용됩니다."
        ],
        .btnRelaunchMenuBarApps: [
            .zhHans: "立即重启菜单栏 App",
            .zhHant: "立即重新啟動選單列 App",
            .en: "Relaunch Menu Bar Apps",
            .ja: "メニューバーの App を再起動",
            .ko: "메뉴 막대 앱 다시 실행"
        ],
        .relaunchConfirmTitle: [
            .zhHans: "重启菜单栏 App？",
            .zhHant: "重新啟動選單列 App？",
            .en: "Relaunch menu bar apps?",
            .ja: "メニューバーの App を再起動しますか？",
            .ko: "메뉴 막대 앱을 다시 실행할까요?"
        ],
        .relaunchConfirmMessageFormat: [
            .zhHans: "将退出并重新打开：%@。随后 BarTidy 也会重启。有未保存内容的 App 可能会先询问你。",
            .zhHant: "將結束並重新開啟：%@。隨後 BarTidy 也會重新啟動。有未儲存內容的 App 可能會先詢問你。",
            .en: "These apps will quit and reopen: %@. BarTidy relaunches afterwards. Apps with unsaved changes may ask you first.",
            .ja: "次の App を終了して再度開きます：%@。その後 BarTidy も再起動します。未保存の内容がある App は確認を求めることがあります。",
            .ko: "다음 앱을 종료한 뒤 다시 엽니다: %@. 이후 BarTidy도 다시 실행됩니다. 저장하지 않은 내용이 있는 앱은 먼저 확인을 요청할 수 있습니다."
        ],
        .relaunchConfirmButton: [
            .zhHans: "重启",
            .zhHant: "重新啟動",
            .en: "Relaunch",
            .ja: "再起動",
            .ko: "다시 실행"
        ],
        .btnCancel: [
            .zhHans: "取消",
            .zhHant: "取消",
            .en: "Cancel",
            .ja: "キャンセル",
            .ko: "취소"
        ],
        .relaunchFailedFormat: [
            .zhHans: "这些 App 没有退出，请手动重启：%@",
            .zhHant: "這些 App 沒有結束，請手動重新啟動：%@",
            .en: "These apps did not quit; relaunch them yourself: %@",
            .ja: "次の App が終了しませんでした。手動で再起動してください：%@",
            .ko: "다음 앱이 종료되지 않았습니다. 직접 다시 실행하세요: %@"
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
        .permGuideTitle: [
            .zhHans: "完成授权，开始使用 BarTidy",
            .zhHant: "完成授權，開始使用 BarTidy",
            .en: "Allow Access to Get Started",
            .ja: "アクセスを許可して BarTidy を始める",
            .ko: "권한을 허용하고 BarTidy 시작하기"
        ],
        .permGuideSubtitle: [
            .zhHans: "BarTidy 需要以下权限来整理菜单栏，不会收集或上传任何数据。",
            .zhHant: "BarTidy 需要以下權限來整理選單列，不會收集或上傳任何資料。",
            .en: "BarTidy needs these permissions to tidy your menu bar. It never collects or uploads any data.",
            .ja: "メニューバーの整理には次の権限が必要です。データを収集・送信することはありません。",
            .ko: "메뉴 막대를 정리하려면 다음 권한이 필요합니다. 데이터를 수집하거나 전송하지 않습니다."
        ],
        .permGuideRequired: [
            .zhHans: "必需",
            .zhHant: "必要",
            .en: "Required",
            .ja: "必須",
            .ko: "필수"
        ],
        .permLayoutTitle: [
            .zhHans: "菜单栏布局访问",
            .zhHant: "選單列配置存取",
            .en: "Menu Bar Layout Access",
            .ja: "メニューバー配置へのアクセス",
            .ko: "메뉴 막대 배치 접근"
        ],
        .permLayoutDetail: [
            .zhHans: "macOS 27 把图标顺序保存在受保护的文件夹里，移动和隐藏图标需要访问它",
            .zhHant: "macOS 27 將圖示順序存放在受保護的檔案夾中，移動和隱藏圖示需要存取它",
            .en: "macOS 27 keeps the icon order in a protected folder. BarTidy needs it to move and hide icons.",
            .ja: "macOS 27 はアイコンの順序を保護されたフォルダに保存します。アイコンの移動と非表示に必要です",
            .ko: "macOS 27은 아이콘 순서를 보호된 폴더에 저장합니다. 아이콘을 옮기고 숨기려면 필요합니다"
        ],
        .permLayoutSteps: [
            .zhHans: "1. 点右边的「允许访问…」\n2. 在打开的窗口里直接点「允许」，不用选别的",
            .zhHant: "1. 按右邊的「允許存取…」\n2. 在打開的視窗中直接按「允許」，不需選擇其他項目",
            .en: "1. Click Allow Access… on the right\n2. In the window that opens, just click Allow; there is nothing to select",
            .ja: "1. 右の「アクセスを許可…」をクリック\n2. 開いたウインドウで、何も選ばずに「許可」をクリック",
            .ko: "1. 오른쪽의 '접근 허용…'을 클릭\n2. 열린 창에서 다른 항목을 선택하지 말고 '허용'을 클릭"
        ],
        .permLayoutPanelMessage: [
            .zhHans: "请直接点「允许」选择这个 Preferences 文件夹。BarTidy 只修改其中保存的菜单栏图标位置。",
            .zhHant: "請直接按「允許」選擇這個 Preferences 檔案夾。BarTidy 只會修改其中儲存的選單列圖示位置。",
            .en: "Click Allow to choose this “Preferences” folder. BarTidy only changes the menu bar icon positions saved in it.",
            .ja: "「許可」をクリックして、この「Preferences」フォルダを選択してください。BarTidy はここに保存されたメニューバーアイコンの位置だけを変更します。",
            .ko: "'허용'을 클릭해 이 'Preferences' 폴더를 선택하세요. BarTidy는 여기에 저장된 메뉴 막대 아이콘 위치만 변경합니다."
        ],
        .btnAllowAccess: [
            .zhHans: "允许访问…",
            .zhHant: "允許存取…",
            .en: "Allow Access…",
            .ja: "アクセスを許可…",
            .ko: "접근 허용…"
        ],
        .permGuideOptional: [
            .zhHans: "可选",
            .zhHant: "選用",
            .en: "Optional",
            .ja: "任意",
            .ko: "선택"
        ],
        .permGuideOverrideTitle: [
            .zhHans: "系统与App保护覆盖（原「辅助功能」）",
            .zhHant: "覆蓋系統與App防護（原「輔助使用」）",
            .en: "System & App Protection Override (formerly Accessibility)",
            .ja: "システムとアプリの保護の上書き（旧「アクセシビリティ」）",
            .ko: "시스템 및 앱 보호 기능 오버라이드(이전 '손쉬운 사용')"
        ],
        .permGuideOverrideSteps: [
            .zhHans: "1. 在系统设置中打开「系统与App保护覆盖」\n2. 点列表下方的「+」，选择并添加 BarTidy\n3. 点「覆盖系统保护」，确认后选「允许系统与App保护覆盖」",
            .zhHant: "1. 在系統設定中打開「覆蓋系統與App防護」\n2. 按列表下方的「+」，選擇並加入 BarTidy\n3. 按「覆蓋系統防護」，確認後選「允許覆蓋系統與App防護」",
            .en: "1. Open “System & App Protection Override” in System Settings\n2. Click + below the list, then choose and add BarTidy\n3. Click “Override System Protections”, confirm, then “Allow System & App Protection Override”",
            .ja: "1. システム設定で「システムとアプリの保護の上書き」を開く\n2. リストの下の「+」をクリックし、BarTidy を選んで追加\n3. 「システム保護を上書き」をクリックして確認し、「システムとアプリの保護の上書きを許可」を選択",
            .ko: "1. 시스템 설정에서 '시스템 및 앱 보호 기능 오버라이드' 열기\n2. 목록 아래의 '+'를 클릭하고 BarTidy를 선택해 추가\n3. '시스템 보호 기능 오버라이드'를 클릭해 확인한 뒤 '시스템 및 앱 보호 기능 오버라이드 허용' 선택"
        ],
        .permGuideAccessibilitySteps: [
            .zhHans: "在系统设置的「辅助功能」列表中打开 BarTidy 的开关；列表里没有时，点「+」添加。",
            .zhHant: "在系統設定的「輔助使用」列表中打開 BarTidy 的開關；列表中沒有時，按「+」加入。",
            .en: "Turn on BarTidy in the Accessibility list in System Settings. If it is not listed, click + to add it.",
            .ja: "システム設定の「アクセシビリティ」のリストで BarTidy をオンにします。リストにない場合は「+」で追加します。",
            .ko: "시스템 설정의 '손쉬운 사용' 목록에서 BarTidy를 켜세요. 목록에 없으면 '+'를 클릭해 추가하세요."
        ],
        .permGuideScreenRecordingSteps: [
            .zhHans: "在列表中打开 BarTidy 的开关。系统提示时，选择退出并重新打开 BarTidy 才会生效。",
            .zhHant: "在列表中打開 BarTidy 的開關。系統提示時，選擇結束並重新打開 BarTidy 才會生效。",
            .en: "Turn on BarTidy in the list. When macOS asks, quit and reopen BarTidy for it to take effect.",
            .ja: "リストで BarTidy をオンにします。確認が表示されたら、BarTidy を終了して開き直すと有効になります。",
            .ko: "목록에서 BarTidy를 켜세요. 시스템이 물으면 BarTidy를 종료했다가 다시 열어야 적용됩니다."
        ],
        .permGuideWaiting: [
            .zhHans: "等待授权…",
            .zhHant: "等待授權…",
            .en: "Waiting for access…",
            .ja: "許可を待っています…",
            .ko: "권한 허용 대기 중…"
        ],
        .permGuideLater: [
            .zhHans: "稍后",
            .zhHant: "稍後",
            .en: "Later",
            .ja: "後で",
            .ko: "나중에"
        ],
        .permGuideContinue: [
            .zhHans: "继续",
            .zhHant: "繼續",
            .en: "Continue",
            .ja: "続ける",
            .ko: "계속"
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
        .toggleInvisibleTitle: [
            .zhHans: "菜单栏中看不到 BarTidy 图标",
            .zhHant: "選單列中看不到 BarTidy 圖示",
            .en: "BarTidy's menu bar icon is not visible",
            .ja: "メニューバーに BarTidy のアイコンが表示されていません",
            .ko: "메뉴 막대에 BarTidy 아이콘이 보이지 않습니다"
        ],
        .toggleInvisibleDetail: [
            .zhHans: "图标可能被刘海遮挡、被其他菜单栏管理工具（如 Ice、Bartender）隐藏，或在「系统设置 › 菜单栏」中未被允许显示。请腾出菜单栏空间或调整上述设置。BarTidy 运行期间，再次打开 App 即可回到此设置窗口。",
            .zhHant: "圖示可能被瀏海遮住、被其他選單列管理工具（如 Ice、Bartender）隱藏，或在「系統設定 › 選單列」中未被允許顯示。請騰出選單列空間或調整上述設定。BarTidy 執行期間，再次開啟 App 即可回到此設定視窗。",
            .en: "The icon may be covered by the camera notch, hidden by another menu bar manager (such as Ice or Bartender), or not allowed in System Settings › Menu Bar. Free up menu bar space or adjust those settings. While BarTidy is running, open the app again to return to this window.",
            .ja: "アイコンがノッチに隠れているか、他のメニューバー管理ツール（Ice、Bartender など）に隠されているか、「システム設定 › メニューバー」で表示が許可されていない可能性があります。メニューバーの空きを作るか、これらの設定を確認してください。BarTidy の実行中にアプリをもう一度開くと、この設定ウインドウに戻れます。",
            .ko: "아이콘이 노치에 가려졌거나, 다른 메뉴 막대 관리 도구(Ice, Bartender 등)에 의해 숨겨졌거나, '시스템 설정 › 메뉴 막대'에서 표시가 허용되지 않았을 수 있습니다. 메뉴 막대 공간을 확보하거나 해당 설정을 확인하세요. BarTidy 실행 중 앱을 다시 열면 이 설정 창으로 돌아올 수 있습니다."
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
        .sysShortcuts: [
            .zhHans: "快捷指令", .zhHant: "捷徑", .en: "Shortcuts", .ja: "ショートカット", .ko: "단축어"
        ],
        .sysTimeMachine: [
            .zhHans: "时间机器", .zhHant: "時光機", .en: "Time Machine", .ja: "Time Machine", .ko: "Time Machine"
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
        .btnUpdateNow: [
            .zhHans: "更新并重启",
            .zhHant: "更新並重新啟動",
            .en: "Update & Relaunch",
            .ja: "アップデートして再起動",
            .ko: "업데이트 후 재실행"
        ],
        .updatePhasePreparing: [
            .zhHans: "正在准备更新…",
            .zhHant: "正在準備更新…",
            .en: "Preparing the update…",
            .ja: "アップデートを準備中…",
            .ko: "업데이트 준비 중…"
        ],
        .updatePhaseDownloading: [
            .zhHans: "正在下载…",
            .zhHant: "正在下載…",
            .en: "Downloading…",
            .ja: "ダウンロード中…",
            .ko: "다운로드 중…"
        ],
        .updatePhaseExtracting: [
            .zhHans: "正在校验并解压…",
            .zhHant: "正在驗證並解壓縮…",
            .en: "Verifying and extracting…",
            .ja: "検証して展開中…",
            .ko: "확인 및 압축 해제 중…"
        ],
        .updatePhaseInstalling: [
            .zhHans: "正在安装，BarTidy 即将重启…",
            .zhHant: "正在安裝，BarTidy 即將重新啟動…",
            .en: "Installing. BarTidy will relaunch shortly…",
            .ja: "インストール中。まもなく BarTidy が再起動します…",
            .ko: "설치 중입니다. 곧 BarTidy가 다시 실행됩니다…"
        ],
        .updateInstallFailed: [
            .zhHans: "自动更新失败，可以重试，或手动下载安装。",
            .zhHant: "自動更新失敗，可以重試，或手動下載安裝。",
            .en: "The update could not be installed. Try again, or download and install it yourself.",
            .ja: "アップデートをインストールできませんでした。もう一度試すか、手動でダウンロードしてインストールしてください。",
            .ko: "업데이트를 설치하지 못했습니다. 다시 시도하거나 직접 다운로드하여 설치하세요."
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
        .btnViewUpdate: [
            .zhHans: "查看更新",
            .zhHant: "檢視更新",
            .en: "View Update",
            .ja: "詳細を見る",
            .ko: "업데이트 보기"
        ],
        .btnSkipVersion: [
            .zhHans: "跳过此版本",
            .zhHant: "略過此版本",
            .en: "Skip This Version",
            .ja: "このバージョンをスキップ",
            .ko: "이 버전 건너뛰기"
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
