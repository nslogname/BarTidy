<div align="center">

<img src="docs/images/app-icon.png" width="112" height="112" alt="BarTidy 应用图标" />

# BarTidy

**纯 Swift 编写的轻量开源 macOS 菜单栏管理工具。图标会一直待在你指定的区域，即使应用退出后重新启动也一样。**

[English](README.md) · [简体中文](README.zh-CN.md)

[![macOS](https://img.shields.io/badge/macOS-14.0%2B-007AFF?style=flat-square&logo=apple)](https://github.com/nslogname/BarTidy/releases/latest)
[![Swift](https://img.shields.io/badge/Swift-5.9%20%2F%206-F05138?style=flat-square&logo=swift)](https://swift.org)
[![CI](https://github.com/nslogname/BarTidy/actions/workflows/ci.yml/badge.svg)](https://github.com/nslogname/BarTidy/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/nslogname/BarTidy?style=flat-square)](https://github.com/nslogname/BarTidy/releases/latest)
[![License: MIT](https://img.shields.io/badge/License-MIT-green.svg?style=flat-square)](LICENSE)

</div>

---

<table>
  <tr>
    <td width="25%" valign="top">
      <h3>🎯 三区管理</h3>
      把图标分到 <b>常显</b>、<b>隐藏</b>、<b>始终隐藏</b> 三个区域，用 <code>•••</code> / <code>○○○</code> 按钮切换展开与收起。
    </td>
    <td width="25%" valign="top">
      <h3>🩺 自动修复</h3>
      应用重新启动后，图标如果落到屏幕外，BarTidy 会把它移回你设定的区域。
    </td>
    <td width="25%" valign="top">
      <h3>✨ 布局管理器</h3>
      用真实菜单栏的实时截图拖动排列，点一次 <b>应用</b> 即可提交，只执行必要的移动。
    </td>
    <td width="25%" valign="top">
      <h3>🧭 适配多个系统 · 5 种语言</h3>
      macOS 14/15、26、27 各有独立的处理路径。支持 简体中文 / 繁體中文 / English / 日本語 / 한국어，可即时切换。
    </td>
  </tr>
</table>

> **兼容性概览：** 作者日常在 **macOS 27.3** 上使用 BarTidy，并在虚拟机里测试过 **macOS 15.6** 和 **26.6**。macOS 14 与 15 共用同一套处理路径，但尚未测试。详见 [不同 macOS 版本的处理方式与已知问题](#不同-macos-版本的处理方式与已知问题)。

---

## 效果预览

### 两种展开方式

<p align="center">
  <img src="docs/images/reveal-modes.png" alt="BarTidy 收起、原地展开和 Popup Bar 三种状态" width="100%" />
  <br />
  <sub><b>上：</b>收起状态，显示 <code>•••</code> 按钮。<b>中：</b>原地展开，按钮变为 <code>○○○</code>。<b>下：</b>Popup Bar，一个悬浮面板，用来显示菜单栏放不下的图标。</sub>
</p>

### 布局管理器（实时截取真实菜单栏图标）

<p align="center">
  <img src="docs/images/layout-manager.png" alt="BarTidy 布局管理器与截取的菜单栏图标" width="100%" />
  <br />
  <sub>预览图来自真实菜单栏。在编辑器里的排列只是草稿，点击 <b>应用</b> 之前不会改动真实菜单栏。</sub>
</p>

---

## 为什么做 BarTidy？

很多菜单栏管理工具都有同一个问题：

> **后台应用退出后重新启动，它的新图标可能出现在已收起隔板的另一侧，被推到屏幕外。图标看起来消失了，直到重启管理工具才会回来。**

BarTidy 会监测这种情况并自动纠正：

```mermaid
flowchart LR
    A["应用退出"] --> B["守护进程忘掉旧的窗口 ID<br/>并重置重试退避"]
    B --> C["应用重新启动<br/>（新的窗口 ID）"]
    C --> D["MenuBarScanner 读取全部图标，包括屏幕外的"]
    D --> E{"应该在常显区，<br/>却被困在屏幕外？"}
    E -- "是" --> F["短暂展开隔板，把图标移回来"]
    E -- "否（隐藏 / 始终隐藏）" --> G["不做任何改动"]
    F --> H["重新收起"]
```

### 主要保障

- **稳定的身份识别。** 图标按 Bundle ID、序号和标题提示来识别，而不是易变的 `CGWindowID` 或进程 PID。
- **后台修复只移动应该常显的图标。** 收起状态下，隐藏区和始终隐藏区的图标不会被碰。
- **熔断保护。** 不一致的窗口坐标会被拒绝，失控的批量移动会被中止，鼠标不会被劫持。
- **有限次重试。** 移动失败时按 `1s → 2s → 4s → 8s → 30s` 退避，所属应用重新启动后立即重置。
- **干净退出。** 退出时把所有隔板重置为 `0pt`，图标全部恢复可见。
- **同一时间只运行一个副本。** 再次启动时会把已运行的副本调到前台，打开它的设置窗口，而不是再开一个。

---

## 常用操作

| 操作 | 行为 |
|---|---|
| **左键点击 `•••`** | 展开或收起「隐藏」区（在菜单栏展开，放不下时用 Popup Bar，可在展开方式中修改）。展开时按钮变为 `○○○`。 |
| **`Option` + 左键点击 `•••`** | 同时展开 **始终隐藏** 区。在 Popup Bar 中，它的图标排在左侧，用一条细线隔开。 |
| **全局快捷键** | 在任何应用里都等同于左键点击 `•••`。默认未设置，可在 **设置 → 通用设置** 中录制。 |
| **右键点击 `•••`** | 菜单：**自动修复**（`⌘R`）、**检查更新**（`⌘U`）、**设置**（`⌘,`）、**退出**（`⌘Q`）。这些快捷键在 BarTidy 的窗口里也能用。 |
| **`⌘` + 拖动 `•••`** | 把 BarTidy 自己的图标拖到常显区的任意位置，由 macOS 完成拖动。 |
| **`⌘` + 拖动任意图标** | 拖动时自动展开所有区域，可直接放进任意一区，BarTidy 会记住。 |
| **布局管理器中拖动** | 调整图标顺序。点击 **应用** 之前，真实菜单栏不会变化。 |
| **布局管理器中右键图标** | 左右微调一格，或移到 常显 / 隐藏 / 始终隐藏。时钟、控制中心等系统图标位置固定。 |
| **点击 Popup Bar 中的图标** | 只把这一个图标移到菜单栏并点击，用完再放回去，其他图标保持隐藏。右键菜单提供左键、右键和 `Option`+左键三种点击。 |

---

## 设置

| 标签页 | 分区 | 选项 |
|---|---|---|
| **布局管理** | — | 实时预览下编辑各区图标，然后点击 **应用**。按名称排序某一区（↑↓）· 常显区剩余空间 · 选项：启用第三区（始终隐藏）、⌘ 拖动时展开所有分区、分区分隔线 · 间隔：在图标之间加空白、竖线、圆点或符号（macOS 27 及以上）。间距过紧时会出现提示。 |
| **通用设置** | 展开与展示方式 | 语言 · 展开方式（自动 / 菜单栏 / 悬浮条）· 图标显示方式（菜单栏截图 / 始终使用 App 图标）· 鼠标悬停自动展开 · 全局快捷键 · 「系统与App保护覆盖」提示：隐藏 / 胶囊 / 图标（macOS 27.3 及以上）· 自动收起延迟 · Popup Bar 点击后自动收起 |
| | 防丢图标自愈策略 | 应用重新启动后修复屏幕外的图标 · 新应用的默认区域 |
| | 系统集成 | 登录时启动 · 菜单栏图标间距（系统默认 / 适中 / 紧凑 / 极紧凑） |
| | 软件更新 | 启动时检查更新 |
| **权限与自愈** | — | 辅助功能与屏幕录制的授权状态，以及事件日志（信息、已修复、警告、错误） |

---

## 支持的语言

在 **通用设置 → 展开与展示方式 → 语言** 中切换，立即生效。

- **跟随系统**
- **English**
- **简体中文**
- **繁體中文**
- **日本語**
- **한국어**

每个本地化词条都必须在五种语言中都有译文。缺少译文时自测会失败，而 CI 每次构建都会运行自测。

---

## 安装

### 方式一：Homebrew Cask（推荐）

```bash
brew install --cask nslogname/tap/bartidy
```

之后升级或卸载：

```bash
brew upgrade --cask bartidy
brew uninstall --cask bartidy
```

### 方式二：安装包 DMG

1. 从 [**GitHub Releases**](https://github.com/nslogname/BarTidy/releases/latest) 下载 `BarTidy-*-macos-universal.dmg`（同时支持 **Apple 芯片和 Intel**）。
2. 打开 DMG，把 **BarTidy.app** 拖进 **应用程序**。
3. 启动 **BarTidy**。
   - 发布的 DMG 使用 Developer ID 证书签名，并经过 Apple 公证，无需额外操作即可打开。

之后的新版本可以在 BarTidy 里直接安装：右键点击 `•••` → **检查更新** → **更新并重启**。0.2.6 及更早的版本需要先手动安装一次。

### 方式三：从源码编译

需要 **macOS 14.0+** 和 **Apple Command Line Tools**。只有 XCTest 需要完整的 Xcode。

```bash
git clone https://github.com/nslogname/BarTidy.git
cd BarTidy

# 自测（仅需 Command Line Tools）
swift run BarTidySelfTest

# XCTest 测试套件（需要 Xcode）
swift test

# Release 版 .app -> dist/BarTidy.app
./scripts/build-app.sh release

# 通用安装包 DMG（arm64 + x86_64）+ SHA256SUMS.txt
./scripts/build-dmg.sh --universal

# 本机安装：Release 构建，替换 /Applications/BarTidy.app，并重新启动
./scripts/install-local.sh
```

> **开发者提示（重新编译后保留辅助功能授权）：** macOS 把辅助功能授权绑定到应用的代码签名上。`scripts/build-app.sh` 检测到已安装的 `Developer ID Application` 证书时会优先用它签名；没有的话，会用你在「钥匙串访问」里创建的自签名证书 `BarTidy Local Dev` 签名。这样授权在重新编译后仍然保留。ad-hoc 签名（`-`）每次构建都会变，授权会失效。

---

## 不同 macOS 版本的处理方式与已知问题

BarTidy 运行时根据 macOS 版本选择处理路径。下表列出各路径及其验证状态。

| macOS | 如何读取菜单栏图标 | 如何截取图标预览 | 真机验证 |
|---|---|---|---|
| **14 / 15** | 每个图标一个窗口（`CGWindowList`），归属于创建它的应用。移动时使用模拟的 `⌘` + 拖动 | ScreenCaptureKit，逐个图标窗口截取 | **否** |
| **26** | 所有图标窗口都归控制中心所有。BarTidy 通过窗口位置与辅助功能中的图标进行匹配，找出真正的所属应用，因此**需要辅助功能权限**。无法匹配归属的图标会被跳过 | 逐个图标窗口截取 | **否** |
| **27** | MenuBarAgent 把所有图标画在同一个菜单栏窗口中。通过辅助功能读取（`AXExtrasMenuBar`），折叠的图标会分配稳定的合成 ID。移动通过 MenuBarAgent 保存的位置表（`TrailingItemPreferredPositions`）完成 | 对菜单栏窗口截取一次，再按图标裁剪 | **是（27.3）** |

**图标间距预设**写入全局的 `NSStatusItemSpacing` 和 `NSStatusItemSelectionPadding` 两个键。每个应用只在启动时读取这两个值，所以应用需要重新启动后改动才会显示。设置中可以在确认后替你重启这些应用。在 macOS 27 上，系统图标（Wi-Fi、时钟、控制中心、专注模式）的间距是固定的，不会受这两个键影响。

### 已知问题（macOS 27）

- **错位的提示框。** 放不下的图标会叠在 `«` 下面，仍能感应到鼠标。所以鼠标碰到 `«` 约 1 秒后，可能在鼠标当时的位置弹出某个折叠应用的提示框（实测是 JetBrains Toolbox）。BarTidy 会尽量在弹出前取消；仍有少数会弹出来，一般一两秒内自动关闭。
- **「系统与App保护覆盖」提示。** 有应用使用辅助功能权限时，macOS 会一直显示它，BarTidy 无法折叠它。macOS 27.3 及以上可以在**通用设置**中选择隐藏、显示胶囊或显示图标。选择隐藏后，macOS 重新放回图标时（例如 MenuBarAgent 重启后），可能会先显示一两秒再被移除。选择「显示胶囊」时，还会清空「不显示胶囊的应用」名单（例如 Disbar 写入的名单）。
- **Popup Bar 点击有时会展开整个分区。** 无法单独移动某个图标时（例如 macOS 27 上同一应用有多个未命名的图标），BarTidy 会展开整个分区（放不下时还会打开 `«`）再点击。尚未对每个应用都做过验证。
- **刘海屏图标拥挤。** 图标很多时，部分图标会被折叠到 `«` 后面，Popup Bar 不会列出常显区里被折叠的图标。
- **间距过紧**（低于 8pt）时，截取的预览会带上相邻图标的边缘。
- **系统图标间距固定。** 在 macOS 27 上，Wi-Fi、时钟、电池和控制中心的间距不会改变。BarTidy 和全局间距键都无法调整它，目前也没有公开接口。
- **预览空白。** 上次扫描后才被折叠的图标，在显示过一次之前，可能显示 App 图标或空白。
- **新应用首次出现时，隐藏区可能会展开一次。** 新应用启动时，BarTidy 会先为它保存「新应用默认」标记处的位置，所以图标通常会直接出现在那里。如果几秒内没有看到图标，隐藏区会展开约 1.5 秒，因为收起时 macOS 可能不登记新图标；没有菜单栏图标的应用也会触发。标记可以在布局管理器里拖到任意位置，对以前出现过图标的应用不起作用。
- **「未配置规则的新应用默认放入」只在 macOS 27 上生效。** 在 macOS 14–26 上，新图标会留在系统放置的位置。
- **被应用菜单盖住的图标只支持普通点击。** 在 macOS 14–26 上，从 Popup Bar 右键或 `⌥` 点击这类图标，效果等同于普通点击。

### 临时补救措施

- **错位的提示框：** 把鼠标移开，等几秒。不要点击它。
- **预览空白或被裁切：** 先把菜单栏展开一次（点击 `«` 或 Popup Bar）。或者在 **设置 → 通用设置 → 图标显示方式 → 始终使用 App 图标**。
- **间距不对：** 选择 **系统默认**，然后重启相关应用，或注销后重新登录。
- **Popup Bar 点击没有反应：** 先用 `«` 展开，再直接点击菜单栏里的图标。
- **刘海屏拥挤：** 在布局管理器中把不常用的图标移到「隐藏」区，或退出部分菜单栏应用。
- **出现两个 BarTidy 窗口或图标：** 退出所有副本，然后只打开一次 BarTidy。新版本已防止重复启动。

---

## 项目结构

```
BarTidy
├── Sources/BarTidyCore/                 # 纯逻辑与系统接口封装（可测试）
│   ├── Models.swift                     # 分区、图标身份、向后兼容的偏好设置
│   ├── Localization.swift               # 五种语言的译文表
│   ├── SectionClassifier.swift          # 根据隔板位置判断分区；Cmd+拖动的目标位置
│   ├── LayoutDiffPlanner.swift          # LCS 差异算法：批量应用时移动次数最少
│   ├── ReconcilerEngine.swift           # 守护进程状态机、退避与熔断
│   ├── MenuBarScanner.swift             # 读取 macOS 14/15、26、27 的状态栏图标
│   ├── HostedMenuBarReader.swift        # macOS 27：通过辅助功能读取托管菜单栏
│   ├── MenuBarAgentLayout.swift         # macOS 27：保存位置的规划与分区锚点
│   ├── MenuBarSpacing.swift             # 图标间距预设及其全局键
│   ├── OverflowTouchTracker.swift       # 记录鼠标碰到 «，提前取消提示框（macOS 27）
│   ├── ProtectionIndicator.swift        # 「系统与App保护覆盖」：隐藏 / 胶囊 / 图标（macOS 27.3 及以上）
│   ├── StatusItemPopups.swift           # 识别图标打开的菜单和弹窗，自动收起会等它们关闭
│   ├── StrayTooltipSweeper.swift        # 关闭错位的提示框（macOS 27）
│   ├── IconMover.swift                  # Cmd+拖动移动（macOS 14/15/26）
│   ├── StatusWindowMover.swift          # 不展开分区，单独移动一个隐藏图标（macOS 14/15/26）
│   ├── StatusWindowOwners.swift         # 记录每个图标窗口属于哪个应用（macOS 26）
│   ├── GlobalShortcut.swift             # 全局快捷键的按键组合
│   ├── IconCaptureEngine.swift          # 图标预览、磁盘缓存、App 图标回退
│   ├── ClickForwarder.swift             # Popup Bar 点击转发
│   ├── CursorGuard.swift                # 模拟输入前后隐藏并恢复光标
│   ├── CGSBridge.swift                  # CoreGraphics Services 的 dlsym 封装
│   ├── PermissionManager.swift          # 辅助功能与屏幕录制的授权状态
│   ├── PreferencesStore.swift           # 读写 preferences.json
│   ├── UpdateChecker.swift              # 通过 GitHub Releases 检查更新
│   └── ReleaseNotesParser.swift         # 为更新窗口渲染发行说明
├── Sources/BarTidy/                     # AppKit 与 SwiftUI 外壳
│   ├── AppDelegate.swift                # 启动、重新打开与退出
│   ├── SingleInstance.swift             # 把第二次启动转交给已运行的副本
│   ├── StatusBarController.swift        # 切换按钮与隔板状态项
│   ├── WatchdogCoordinator.swift        # 应用启动、退出与显示器变化的监听
│   ├── AppState.swift                   # 唯一的数据源，以及「应用」流程
│   ├── LayoutManagerView.swift          # 带实时预览的布局编辑器
│   ├── PermissionGuideView.swift        # 缺少权限时显示的授权引导页
│   ├── PopupBarPanel.swift              # Popup Bar 面板
│   ├── IconRevealer.swift               # 点击 Popup Bar 时单独移出一个图标，用完放回
│   ├── GlobalHotKey.swift               # 向 macOS 注册全局快捷键
│   ├── ShortcutRecorder.swift           # 设置里的快捷键录制框
│   ├── SettingsView.swift               # 设置窗口
│   ├── MenuBarAppRelauncher.swift       # 间距改动后重新启动菜单栏应用
│   ├── UpdateInstaller.swift            # 通过 Sparkle 直接安装更新
│   ├── UpdateInstallViews.swift         # 更新进度和按钮
│   └── UpdateWindow.swift               # 更新窗口
├── Sources/BarTidySelfTest/main.swift   # 自测程序（仅需 Command Line Tools）
└── Tests/BarTidyCoreTests/              # XCTest 测试套件
```

修复分区判断、修复逻辑或移动规划的 Bug 时，需要在 **自测程序** 和 **XCTest** 两处都添加回归用例。

---

## 权限与隐私

BarTidy **不收集任何遥测数据**。它只连接 GitHub：启动时检查更新（可以在 **设置 → 通用设置 → 软件更新** 中关闭），以及在你选择安装时下载更新。

缺少权限时，BarTidy 启动后会直接打开授权引导页。

- **辅助功能**（macOS 27.3 起叫**系统与App保护覆盖**；移动图标、Popup Bar 点击、以及在 macOS 26、27 上读取图标时需要）：用于模拟 `⌘` + 拖动和点击、读取菜单栏布局，以及修复屏幕外的图标。
- **菜单栏布局访问**（macOS 27，移动图标时需要）：macOS 把图标顺序保存在受保护的文件夹里。BarTidy 会打开一个窗口，点一次「允许」就行，不需要「完全磁盘访问」。
- **屏幕录制**（可选）：ScreenCaptureKit 用它截取菜单栏图标的预览。没有这个权限时，BarTidy 改用 App 图标或 SF Symbols。

BarTidy 会写入以下位置：

- `~/Library/Application Support/BarTidy/preferences.json`：设置和分区信息。
- `~/Library/Caches/BarTidy/MenuBarIcons/`：缓存的图标预览。
- macOS 27 上，应用布局时会写入 `~/Library/Group Containers/com.apple.MenuBar/Library/Preferences/com.apple.MenuBar.plist` 中保存的位置。
- 选择图标间距预设时，会写入全局键 `NSStatusItemSpacing` 和 `NSStatusItemSelectionPadding`。选择 **系统默认** 会删除它们。

---

## 常见问题（FAQ）

**可以和 Bartender、Ice、Hidden Bar 同时运行吗？**
不可以。两个基于隔板的工具会争抢菜单栏空间。启动 BarTidy 前请退出其他同类工具。

**为什么系统时钟和控制中心不能拖动？**
macOS 不允许用 `⌘` + 拖动移动 `时钟` 和 `控制中心`（`BentoBox`）。BarTidy 会把它们标记为「系统固定」。

**退出 BarTidy 时，隐藏的图标会丢失吗？**
不会。退出时 BarTidy 会把所有隔板重置为 `0pt`，图标全部恢复可见。

**为什么 Popup Bar 里没有「始终隐藏」区？**
普通点击只显示「隐藏」区。用 `Option` + 点击 `•••`，就会同时显示「始终隐藏」区。

**改了图标间距，为什么没有变化？**
应用只在启动时读取间距。可以在设置中重启它们，或注销后重新登录。在 macOS 27 上，Wi-Fi、时钟等系统图标的间距仍然固定。

**为什么我的图标显示的是 App 图标，而不是菜单栏里的图形？**
要么没有授予屏幕录制权限，要么该图标自上次扫描后还没有显示过。授予屏幕录制权限，或先把菜单栏展开一次。

**为什么第二次启动只会打开设置窗口？**
BarTidy 同一时间只允许运行一个副本。第二次启动会把请求交给第一个副本，由它打开设置窗口。

---

## 后续计划（Roadmap）

- [x] 在虚拟机里验证 macOS 15 和 26
- [ ] 验证 macOS 14
- [ ] 让 macOS 27 上错位的提示框完全不再弹出
- [x] 支持从 Popup Bar 访问「始终隐藏」区的图标
- [x] 全局快捷键一键展开或收起「隐藏」区
- [ ] 全局快捷键打开快速搜索
- [x] Homebrew Cask 一键安装（`brew install --cask nslogname/tap/bartidy`）
- [x] 图标间距预设

---

## 致谢与灵感来源

BarTidy 的交互设计和核心思路（三区布局 **常显 / 隐藏 / 始终隐藏**、实心与空心的 `•••` / `○○○` 切换按钮、二级悬浮条，以及模拟拖放的布局编辑器）受到 [**Bartender**](https://www.macbartender.com/) 的启发。

感谢 Bartender 的开发者开创了这种菜单栏体验。

- **独立实现：** BarTidy 使用纯 Swift 从零编写，不包含 Bartender 的任何代码、素材或商标，也不隶属于 Bartender 或 Surtees Studios，也未获得它们的背书。
- 如果你需要功能完整的商业套件（触发器、样式定制、小组件、预设等），请支持原版 **Bartender**。

隐藏「系统与App保护覆盖」图标的方法来自 Josh Stuible 的 [**Disbar**](https://github.com/stuible/disbar)（MIT 许可证）。

更新安装由 [**Sparkle**](https://sparkle-project.org)（MIT 许可证）完成。

感谢 [**LINUX DO**](https://linux.do) 社区提供的反馈与支持。

---

## 参与贡献与许可

欢迎提交 Pull Request、问题反馈和功能建议。详见 [CONTRIBUTING.md](CONTRIBUTING.md)、[CHANGELOG.md](CHANGELOG.md) 和 [SECURITY.md](SECURITY.md)。

基于 [MIT 许可证](LICENSE) 发布。
