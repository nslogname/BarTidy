# 菜单栏按系统拆分：实施规划

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 把 macOS 14–26（窗口式）和 macOS 27（MenuBarAgent 托管式）的菜单栏处理拆成两套互不引用的实现，改一边时另一边的代码一行都不动。

**Architecture:** 共享流程（`AppState`）只描述「做什么」，通过 `MenuBarBackend` 协议交给启动时选定的一套实现去做。间隔器、扫描、截图、单图标移出各自也分成两份。规则由脚本在 CI 里检查，不靠自觉。

**Tech Stack:** Swift 5.9、SwiftPM、AppKit；不新增依赖。

**Spec:** 本文第 1–3 节。

## Global Constraints

- 只搬代码，不改行为：延时、重试次数、日志文字、偏好文件格式、autosaveName 全部原样保留。
- 重构期间不修 Bug、不加功能；发现问题记到第 6 节，拆完再单独处理。
- 每个任务单独提交，可以单独回退；每次提交都能编译，release 构建零警告，SelfTest 和 XCTest 全过。
- 新增测试按项目约定写两份：`Sources/BarTidySelfTest/main.swift` 和 `Tests/BarTidyCoreTests/BarTidyCoreTests.swift`。
- 单个文件不超过 800 行（`Localization.swift` 是翻译表，除外）。

---

## 1. 现状：为什么牵一发动全身

| 位置 | 现状 |
|---|---|
| `AppState.swift` | 2374 行。只给 27 用的有 26 个函数、539 行；另有 22 处 `isHostedMenuBar()` 判断散在共享流程里 |
| `StatusBarController.swift` | 622 行，11 处版本判断；27 的间隔器编排和 14–26 的共用同一组私有状态 |
| `MenuBarScanner.swift` | 一个 `scan()` 装了两套扫描，状态字段也混放 |
| `IconCaptureEngine.swift` | 一个循环里先试窗口截图，再试裁剪整条菜单栏 |
| `HostedMenuBarReader.swift` | 名字像 27 专用，但 26 认窗口归属、14–26 算菜单边界也靠它。**这是最隐蔽的一处耦合** |
| macOS 26 的特例 | 分散在 3 个文件，用了两种写法判断版本 |

已实测（27.3.1 虚拟机）：27 上状态项从创建那一刻起就是托管的，窗口编号不会中途变化。26 的窗口编号同样超出 32 位，所以只有系统版本能区分 26 和 27。结论：**实现可以在启动时按系统版本选定一次，之后不再判断。**

## 2. 目标结构

```
AppState（共享流程：开关、草稿、Popup Bar、设置）
   │ 只认识协议
   ├── MenuBarBackend ──┬── WindowMenuBar   14–26
   │                    └── HostedMenuBar   27+
   └── StatusBarController（•••、悬停、右键）
          └── SpacerLayout ──┬── WindowSpacerLayout
                             └── HostedSpacerLayout
```

```
Sources/BarTidyCore/
  MenuBarSystem.swift          唯一判断「14–26 还是 27」的地方
  AccessibilityItems.swift     两套共用的辅助功能读取（从 HostedMenuBarReader 拆出）
  MenuItemSnapshots.swift      两套共用的 RawItem → 快照、命名、系统图标表
  IconCache.swift              两套共用的图标缓存、兜底图标
  Window/  WindowMenuBarScanner  WindowIconCapture  WindowMenuBarTraits
           StatusWindowMover  StatusWindowOwners  IconMover
  Hosted/  HostedMenuBarScanner  HostedIconCapture  HostedMenuBarReader
           MenuBarAgentLayout  AgentKeyMatcher  AgentKeyAliases  NewItemPlacement
           ManualMoves+Drift  OverflowTouchTracker  StrayTooltipSweeper  ProtectionIndicator
Sources/BarTidy/
  MenuBarBackend.swift         协议 + 按系统选择实现
  MenuBarContext.swift         实现能向 AppState 要的东西（窄接口）
  Window/  WindowMenuBar  WindowSpacerLayout  WindowIconRevealer
  Hosted/  HostedMenuBar  HostedSpacerLayout  HostedIconRevealer
           AgentPositions  NewItemPlacer  TooltipSweep  ProtectionIndicatorControl
  AppState.swift  AppState+Draft  AppState+PopupBar  AppState+Settings
```

### 四条规则（由 `scripts/check-version-split.sh` 在 CI 检查）

1. 系统版本判断只允许出现在 `MenuBarSystem.swift`、`WindowMenuBarTraits.swift`、`PermissionManager.swift`、`UpdateChecker.swift`；`Hosted/ProtectionIndicator.swift` 可以区分 27 的小版本。
2. `Window/` 不得出现 `Hosted/` 里的类型名，反之亦然。
3. 共享文件不得出现 `MenuBarAgentLayout`、`HostedMenuBarReader`、`StatusWindowMover`、`IconMover`。例外只有 `PermissionManager.swift`（检查布局文件权限）。`NewItemPlacement.markerKey` 和 `ProtectionIndicator` 的样式会存进偏好文件，共享代码可以用。
4. 共享流程里某一步两边不一样时，在协议里加一个方法，两边各写各的；**不给共享代码加版本开关参数**。

协议扩展里不写默认实现：默认实现等于又一份共享代码，新增方法时编译器也不会提醒另一边。

### 有意保持共享的部分

身份（`MenuBarItemIdentity`）、偏好文件、规则、`ReconcilerEngine`、草稿编辑、界面：用户从 26 升到 27 要沿用同一份设置。这些文件改动后三个系统都要测。

### 没有采用的做法

- **做成两个 App 或两个 SwiftPM target**：共享代码要再拆第三个 target，访问级别全部要改，收益只是把规则 2 从脚本检查变成编译检查。等 2.x 分支真正开始时再考虑。
- **基类 + 子类覆盖**：14–26 的行为写进基类后，改基类又会影响 27，正是现在的问题。

## 3. 测试经验 → 归属

每条都要原样搬到指定文件，注释一起搬。「场景」是验收时必须通过的脚本场景。

### 只属于 14–26（`Window/`）

| 经验 | 归属 | 场景 |
|---|---|---|
| 15 拖动后邻居滑动约 0.3 秒，连续 4 次不动才算停 | `WindowMenuBar.waitForIconsToStop` | `apply` |
| 每拖一次间隔器都会移位，下一步前重读；几何异常就停 | `WindowMenuBar.carryOut` | `apply` |
| 同一应用的多个实例用窗口编号锁定，只在一批内有效 | `WindowMenuBar.applyDraft` | `two` |
| 应用退出后 macOS 忘记位置，重开后图标落在显示区 | `WindowIconRevealer.returnStrays` | `quit` `relaunch` |
| 被应用菜单盖住的图标不能用 ⌘ 拖动 | `WindowMenuBar.finish` | `menus` |
| 后台应用的启动退出要单独监视 | `WindowMenuBar.appsChanged` | `relaunch` |

### 只属于 26（`WindowMenuBarTraits`，14/15 走不到）

| 经验 | 特性字段 | 场景 |
|---|---|---|
| 窗口都归控制中心，按辅助功能位置认主人 | `controlCenterOwnsWindows` | `order` |
| 拒绝截取隐藏图标（-3811），尝试还会吞掉下一次点击 | `capturesHiddenIcons` | `quietclicks` |
| 松手前有时让位、有时不让位，两个落点轮换 | `alternatesReleasePoint` | `reveal` |

### 只属于 27（`Hosted/`）

| 经验 | 归属 | 场景 |
|---|---|---|
| 图标滑动约 0.35 秒，期间已报告最终位置；等 450 ms | `HostedMenuBar.showAllForPreview` | `barbadge` |
| 截取菜单栏会吞掉下一次点击；打开 Popup Bar 时只扫描不截图 | `HostedMenuBar.refreshPopupIcons` | `quietclicks` |
| 间隔器最宽半个屏幕；无刘海时要补位间隔器 | `HostedSpacerLayout` | `zones` `fullbar` |
| 收起展开要分步，等系统排完再动下一个，否则图标从最左飘过来 | `HostedSpacerLayout.apply` | `toggle` 加录屏 |
| 写位置失败或未生效时重启 MenuBarAgent，有冷却时间 | `HostedMenuBar` | `apply` |
| 新图标预留位置、漂移撤销 | `NewItemPlacer`、`AgentPositions` | `first` |
| 折叠副本要跟随重开应用的新 PID | `HostedMenuBarScanner` | `relaunch` |
| 同一应用的多个未命名图标只能靠顺序区分，不能单独移出 | `HostedMenuBar.canReveal` | `two` |
| « 里的工具提示会停在屏幕上 | `TooltipSweep` | 27 手动核对 |
| 实时活动胶囊盖住图标，边距 7 pt | `HostedIconCapture` | SelfTest |

### 共享流程（`AppState`，改动后三个系统全测）

| 经验 | 场景 |
|---|---|
| 最后一个图标归位时按 •••，要等它放完，不能丢这次点击 | `race` |
| 归位要等菜单关闭、鼠标离开、应用不在最前面 | `late` `heldmenu` |
| 自己发出的 ⌘ 拖动不能当成用户拖动 | `apply` |
| 整理期间 `isReconciling` 挡住其他操作 | `context` `outdraft` |

## Review Focus

没有现成场景覆盖、拆分时最容易出错的五处：

1. **启动顺序**：27 的补位间隔器回调在 `setup()` 之后才接上，所以启动时不会建补位间隔器。顺序变了，首次启动图标会乱跳。→ 任务 4
2. **实现与 `AppState` 互相持有**：用 `unowned`，否则退出时间隔器可能来不及归零，图标留在屏幕外。→ 任务 5
3. **定时检查的先后**：权限 → 放新图标 → 救回丢失图标 → 补位间隔器。→ 任务 7
4. **整理中途出错提前返回**：`isReconciling` 必须复位，否则 ••• 从此点不动。→ 任务 6
5. **macOS 26 升级到 27**：同一份偏好换实现后规则仍然有效。→ 任务 5

---

## 4. 任务

每个任务都以同一组检查结束，下文简称「**基础检查**」：

```bash
swift build --product BarTidySelfTest && swift run --skip-build BarTidySelfTest   # 0 failed
swift test                                                                        # 0 failures
swift build -c release 2>&1 | rg -c "warning:"                                    # 无输出
./scripts/check-version-split.sh                                                  # OK
git add -N . && git diff --color-moved=dimmed-zebra HEAD                                          # 非搬动的行逐条说明原因
```

### Task 1: 护栏

**Files:** Create `scripts/check-version-split.sh`、`scripts/test-scope.sh`；Modify `.github/workflows/ci.yml`；仓库外 Modify `~/.bartidy-vm/st.sh`、`prefs.sh`、`inst.sh`

**Interfaces — Produces:**
- `check-version-split.sh`：检查四条规则中的 1–3。文件顶部有一份「尚未拆完的文件」清单，每个任务删掉自己拆完的那几行，任务 9 清空。
- `test-scope.sh [<git 范围>]`：列出改动要测的系统。`Window/` → `14-15 26`；`WindowMenuBarTraits` → `26`；`Hosted/` → `27`；其他 `Sources/` → 全部；只改文档 → 不用测。

- [ ] 写两个脚本；在临时副本的 `Window/` 文件里写入 `HostedMenuBarReader`，确认检查失败并指出行号
- [ ] CI 在 SelfTest 之后运行检查脚本
- [ ] 虚拟机脚本按主机加锁（`mkdir /tmp/bt-lock-<host>`，记录 PID）。同一台机器上第二个脚本直接报错退出；持有者已不存在时自动解锁。上次「27 点击全丢」就是两个脚本重叠造成的
- [ ] 确认基线：1.1.0 的结果已有（15：140 项通过；26、27、本机 0 失败），代码没变，不重跑
- [ ] 基础检查，提交 `chore: check that menu bar code stays split by macOS version`

### Task 2: 版本只判断一次

**Files:** Create `BarTidyCore/MenuBarSystem.swift`、`Window/WindowMenuBarTraits.swift`；Modify `StatusBarController.swift:289`、`MenuBarScanner.swift:135`、`StatusWindowMover.swift:123`、`AppState.swift:1032`

**Interfaces — Produces:**
```swift
public enum MenuBarSystem { case window, hosted
    public init(majorVersion: Int)                 // 27 起为 .hosted
    public static let current: MenuBarSystem }
public struct WindowMenuBarTraits: Sendable {
    public let controlCenterOwnsWindows, capturesHiddenIcons, alternatesReleasePoint: Bool
    public init(majorVersion: Int)
    public static let current: WindowMenuBarTraits }
```

- [ ] 先写测试：14、15、26 → `.window`，27、28 → `.hosted`；特性 14/15 = `false, true, false`，26 = `true, false, true`
- [ ] 实现；`isHostedMenuBar()` 改为返回 `MenuBarSystem.current == .hosted`
- [ ] 基础检查，提交。虚拟机：27 跑 `part1`，15 跑 `part1`

### Task 3: 拆 Core（扫描、截图、辅助功能读取）

**Files:** 按第 2 节结构新建 `AccessibilityItems`、`MenuItemSnapshots`、`IconCache`、两个扫描器、两个截图类；把已有的专用文件移进 `Window/`、`Hosted/`；删除 `MenuBarScanner.swift`、`IconCaptureEngine.swift`

**Interfaces — Produces:**
```swift
// AccessibilityItems：Entry、readVisibleEntries(excluding:)、readVisibleEntries(of:)、indexOfItem、pressItem、appMenusTrailingEdge
// HostedMenuBarReader：只留 MenuBarAgent 相关（栏布局、«、重启、合成窗口编号）
public final class WindowMenuBarScanner { func scan(geometry:language:ownPID:ownWindowIDs:) -> [MenuBarItemSnapshot] }
public final class HostedMenuBarScanner { func scan(entries:geometry:language:ownPID:anchors:gaps:) -> [MenuBarItemSnapshot] }
public protocol IconCapturing { func capture(_ items: [MenuBarItemSnapshot]) async -> [String: CapturedMenuItemIcon] }
public enum IconSide { case left, right }          // 取代 StatusWindowMover.Side，两边都在用
```

- [ ] 依次搬：辅助功能读取 → 快照 → 扫描器 → 截图，每搬一个就编译一次
- [ ] 任务 5 之前，`AppState.scanCurrentItems` 暂时按系统二选一调用两个扫描器，截图同理
- [ ] `resolveLiveFrame` 保持一个共享函数：它按图标自身的编号选择读法，不看系统版本
- [ ] 测试只改类型名，断言一条不动
- [ ] 基础检查，分两次提交（扫描、截图）。虚拟机：15、26、27 跑 `order zones popup quietclicks barbadge`

### Task 4: 拆间隔器

**Files:** Create `SpacerLayout.swift`、`Window/WindowSpacerLayout.swift`、`Hosted/HostedSpacerLayout.swift`；Modify `StatusBarController.swift`

**Interfaces — Produces:**
```swift
@MainActor final class ZoneItems {                 // 三个状态项和展开状态，只存数据
    var toggle, hiddenSpacer, alwaysHiddenSpacer: NSStatusItem?
    var isHiddenExpanded, isAlwaysHiddenExpanded, isMovingAnchorActive, showsZoneDividers: Bool }
@MainActor protocol SpacerLayout: AnyObject {
    func apply()                                   // 展开状态变化之后
    func toggleSlotFrame() -> CGRect?
    func expansionLeadingEdge() -> CGFloat?
    func hiddenSpacerWindowFrame() -> CGRect?
    func openedHiddenSpacerWidth() -> CGFloat
    func openedAlwaysHiddenSpacerWidth() -> CGFloat }
```
`HostedSpacerLayout` 另有：`syncGaps`、`syncFillSpacers`、各种 agent key、`onFillSpacerWillAppear`、`onHiddenSpacerWillReturn`。

- [ ] `WindowSpacerLayout.apply()` 就是现在 14–26 实际走到的路径：设长度、画分隔线，没有等待
- [ ] `HostedSpacerLayout` 整段搬入分步编排和补位逻辑
- [ ] 保持启动顺序：`setup()` → `syncGaps` → 接回调（Review Focus 1）
- [ ] 退出时 `resetAllSpacersForTermination` 两边都归零
- [ ] 基础检查，提交。虚拟机：15、26、27 跑 `zones toggle context` 和 `first`；27 另外录屏，逐帧对比展开和收起，确认没有飘移闪烁

### Task 5: 后端接口与读取

**Files:** Create `MenuBarBackend.swift`、`MenuBarContext.swift`、`Window/WindowMenuBar.swift`、`Hosted/HostedMenuBar.swift`；Modify `AppState.swift`

**Interfaces — Produces:**
```swift
@MainActor protocol MenuBarBackend: AnyObject {
    // 读取（本任务）
    func scan() -> [MenuBarItemSnapshot]
    func leftToRight(_ items: [MenuBarItemSnapshot], settledKeys: [String]) -> [MenuBarItemSnapshot]
    func addingMarker(to order: [MenuBarSection: [String]]) -> [MenuBarSection: [String]]
    func waitForSpacers(atLeast minimum: UInt64) async
    func showAllForPreview() async                 // 等图标画好；27 还会打开 «
    func endPreview()
    func refreshPopupIcons(_ shown: [MenuBarItemSnapshot]) async
    func iconApps() -> Set<String>
    // 写入（任务 6）
    func applyDraft() async
    func carryOut(_ plan: ReconcilePlan, trigger: String, rescueOnly: Bool, capturesPreviews: Bool) async
    func trustsManualMoves() -> Bool
    // 单个图标与事件（任务 7）
    var revealer: any IconRevealing { get }
    func canReveal(_ item: MenuBarItemSnapshot) -> Bool
    func prepareClick(on item: MenuBarItemSnapshot) async -> MenuBarItemSnapshot
    func start()
    func appsChanged(launched: Set<NSRunningApplication>, quit: Set<NSRunningApplication>) async
    func periodicCheck() async
    func dragBegan()
    func dragEnded(present: [MenuBarItemSnapshot])
    func zonesOpened()
}
@MainActor protocol MenuBarContext: AnyObject      // AppState 实现；成员取自依赖统计
    // preferences items draftOrder permissions isReconciling applyProgressText（读写）
    // isHiddenExpanded isAlwaysHiddenExpanded isPopupBarVisible isMenuBarDragActive isMenuBarIdle（只读）
    // setZones(hidden:alwaysHidden:forMovingAnchor:) refreshItemsOnly() syncDraftFromLive(force:)
    // performPreviewRefresh() captureIcons(of:) reconcileAndRefresh(...) log(_:_:) t(_:)
```

协议只放本任务的方法，后两组随任务 6、7 加入。每个方法都注明**返回时保证什么**，例如 `waitForSpacers`：返回后间隔器位置可信。

- [ ] `AppState` 在 `init` 里用 `MenuBarSystem.current` 选实现；这是唯一选择点
- [ ] 两个实现对 `MenuBarContext` 用 `unowned`（Review Focus 2）
- [ ] 测试（Review Focus 5）：一份 1.1.0 的 26 偏好文件解码后，规则、顺序、默认分区不变
- [ ] 基础检查，提交。虚拟机：15、26、27 跑 `part1`

### Task 6: 写入（Apply、归位、新图标）

**Files:** Modify 两个 `*MenuBar.swift`；Create `Hosted/AgentPositions.swift`、`Hosted/NewItemPlacer.swift`、`Hosted/ManualMoves+Drift.swift`

**Interfaces — Produces:**
```swift
@MainActor final class AgentPositions {            // 唯一写系统位置文件的地方
    func write(_ order: [String], positions: [String: Int], saved: [String]) -> [String: Int]?
    func saveFillSpacer(besideSpacer key: String) -> Bool
    func rememberBeforeDrag(); func restoreDrift(present: [MenuBarItemSnapshot]); func undoSpacerDrift() -> Bool }
@MainActor final class NewItemPlacer {
    func placeIfNeeded() async; func reserve(for bundleID: String) async; func release(ofApps: [String]) }
```

- [ ] `applyDraftChanges` 里保存规则、检查权限的部分留在 `AppState`，之后只调用 `backend.applyDraft()`
- [ ] `reconcileAndRefresh` 里扫描、规划留在 `AppState`，之后只调用 `backend.carryOut(...)`
- [ ] `isReconciling` 的设置和复位与搬动前逐处对照，每条提前返回的路径都要复位（Review Focus 4）
- [ ] 间隔（gap）的添加删除搬入 `HostedMenuBar`；视图改为看 `appState.gapEditor != nil`
- [ ] 基础检查，分两次提交（14–26、27）。虚拟机：三个系统跑 `part2`，27 加跑 `first`

### Task 7: 单图标移出、事件、27 专属功能

**Files:** Create `IconRevealing.swift`、两个 `*IconRevealer.swift`、`Hosted/TooltipSweep.swift`、`Hosted/ProtectionIndicatorControl.swift`；Delete `IconRevealer.swift`；Modify `SettingsView.swift:293`

**Interfaces — Produces:**
```swift
@MainActor protocol IconRevealing: AnyObject {
    var revealedItem: MenuBarItemSnapshot? { get }
    func reveal(_ item: MenuBarItemSnapshot, besideToggle: Bool) async -> Bool
    func putBack() async -> Bool
    func returnStrays(_ items: [MenuBarItemSnapshot]) async -> [MenuBarItemSnapshot]
    func forgetIfMovedByUser() }
```

- [ ] 拆开 `Spot` 枚举的两半；等待松开鼠标的函数两边共用
- [ ] `putBackTask`、归位时机留在 `AppState`
- [ ] 定时检查和应用启停的先后顺序原样保留（Review Focus 3）；清理工具提示、保护指示器搬入各自文件
- [ ] 设置页改为看 `appState.protectionIndicator != nil`，不再判断系统版本
- [ ] 基础检查，提交。虚拟机：三个系统跑 `part1`、`race`、`late`、`quit`；27 手动核对工具提示和保护指示器

### Task 8: 给 AppState 瘦身

**Files:** Create `AppState+Draft.swift`、`AppState+PopupBar.swift`、`AppState+Settings.swift`、`StatusMenu.swift`

- [ ] 纯搬动成扩展文件，视图不用改；只为跨文件访问去掉必要的 `private`
- [ ] 每个文件不超过 800 行
- [ ] 基础检查，提交。虚拟机：27 跑 `part1`（不含版本相关代码，任务 9 会全量跑）

### Task 9: 收尾

- [ ] 删除 `isHostedMenuBar()`；清空检查脚本的「尚未拆完」清单
- [ ] 更新 `CLAUDE.md` 架构一节、`CONTRIBUTING.md`：四条规则、改动范围对应的测试范围、「修一个系统的问题前，先在其他系统复现一次」
- [ ] 全量回归：15、26、27 的 `part1`–`part3` 加 `race`，本机 `host.sh`
- [ ] 独立审查整个分支，重点看 Review Focus 五条和非搬动的行
- [ ] 提交 `docs: describe the menu bar split`

## 5. 验收标准

1. `AppState`、`StatusBarController` 里没有系统版本判断，检查脚本通过且没有待拆清单。
2. 15、26、27、本机全部场景 0 失败，与 1.1.0 基线一致。
3. 演练：随意改一个 `Hosted/` 文件，`test-scope.sh` 只输出 `27`；改一个 `Window/` 文件，27 的代码没有变化。
4. 除 `Localization.swift` 外，没有超过 800 行的文件。

测不到的：macOS 14（没有虚拟机，与 15 走同一条代码路径）、多显示器。

## 6. 已知问题（本次不改）

- 14–26：菜单栏很满时，被盖住的显示区图标在布局管理器里没有格子。
- 关闭「点击后自动收起」时，图标移出期间布局管理器不列出新图标。
