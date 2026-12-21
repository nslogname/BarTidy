<div align="center">

<img src="docs/images/app-icon.png" width="112" height="112" alt="BarTidy 应用图标" />

# BarTidy

**纯 Swift 编写的轻量开源 macOS 菜单栏管理工具。图标会一直待在你指定的区域，即使应用退出后重新启动也一样。**

[English](README.md) · [简体中文](README.zh-CN.md)

[![macOS](https://img.shields.io/badge/macOS-14.0%2B-007AFF?style=flat-square&logo=apple)](https://github.com/nslogname/BarTidy/releases)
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
  <tr>
    <td width="25%" valign="top">
      <h3>👁 图标变化提醒</h3>
      按应用身份监视隐藏图标。角标、红点、颜色、形状或状态变化后，真实图标会回到主菜单栏，可按时长显示，或一直显示到恢复默认外观。
    </td>
    <td width="25%" valign="top">
      <h3>🪪 相同图标不串号</h3>
      同一应用的多个副本各有独立身份键。监视其中一个微信时，不会因为图标长得一样而露出另一个。
    </td>
  </tr>
</table>

> **兼容性概览：** 作者目前只在 **macOS 27.3** 上做过真机测试。macOS 14/15 和 26 的处理路径已经实现，但尚未在真机上验证。详见 [不同 macOS 版本的处理方式与已知问题](#不同-macos-版本的处理方式与已知问题)。

---

## 效果预览

### 两种展开方式

<p align="center">
  <img src="docs/images/reveal-modes.png" alt="BarTidy 收起、原地展开和 Popup Bar 三种状态" width="100%" />
  <br />
  <sub><b>上：</b>收起状态，显示 <code>•••</code> 按钮。<b>中：</b>原地展开，按钮变为 <code>○○○</code>。<b>下：</b>Popup Bar，一个悬浮面板，适合刘海屏。</sub>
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
- **干净退出。** 退出时隐藏隔板保持收起，直到进程结束，这样重新启动时不会先把所有隐藏图标展开。
- **同一时间只运行一个副本。** 再次启动时会把已运行的副本调到前台，打开它的设置窗口，而不是再开一个。

---

## 常用操作

| 操作 | 行为 |
|---|---|
| **左键点击 `•••`** | 展开或收起「隐藏」区（原地展开，或在 Popup Bar 中显示，取决于展开方式设置）。展开时按钮变为 `○○○`。在副屏上点击时，二级悬浮条出现在该副屏，各屏原生菜单栏都继续收起隐藏图标。如果悬浮条已经打开，再点另一块屏幕上的 `•••`，悬浮条会移到那块屏幕。 |
| **`Option` + 左键点击 `•••`** | 同时展开 **始终隐藏** 区。 |
| **右键点击 `•••`** | 菜单：**自动修复**（`⌘R`）、**检查更新**（`⌘U`）、**设置**（`⌘,`）、**退出**（`⌘Q`）。 |
| **`⌘` + 拖动 `•••`** | 把 BarTidy 自己的图标拖到常显区的任意位置，由 macOS 完成拖动。 |
| **布局管理器中拖动** | 调整图标顺序。点击 **应用** 之前，真实菜单栏不会变化。 |
| **布局管理器中右键图标** | 左右微调一格，或移到 常显 / 隐藏 / 始终隐藏。时钟、控制中心等系统图标位置固定。 |
| **点击 Popup Bar 中的图标** | 把点击转发到打开这条二级悬浮条的那块屏幕上的真实图标。右键菜单提供左键、右键和 `Option`+左键三种点击。如果打开了 **Popup Bar 点击后自动收起**，隐藏图标点完会回到隐藏区。如果关掉这项，这枚图标会留在主菜单栏，直到你收起或重新打开该开关。如果这次转发失败，图标仍会回到隐藏区。 |

---

## 设置

| 标签页 | 分区 | 选项 |
|---|---|---|
| **布局管理** | — | 实时预览下编辑各区图标，然后点击 **应用**。间距过紧时会出现提示。 |
| **通用设置** | 展开与展示方式 | 语言 · 展开方式（原生菜单栏展开 / 二级悬浮条）· 图标显示方式（菜单栏截图 / 始终使用 App 图标）· 启用第三区（始终隐藏）· 鼠标悬停自动展开 · 自动收起延迟 · Popup Bar 点击后自动收起 |
| | 图标变化提醒 | 勾选要监视的图标 · 按时长显示（10 秒到 60 分钟）或一直显示到恢复默认外观 · 把当前图标存为默认外观 |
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

## 图标变化提醒

适合希望图标平时藏起来、外观一变就看见的情况。变化可以是微信未读角标、红点、颜色或形状切换，或其他状态图形。变化后，BarTidy 会把**那一个**真实图标放回主菜单栏，不必先展开隐藏区。未监视的图标仍停在原来的区域。

### 需要准备什么

1. **辅助功能**和**屏幕录制**。监视要比较真实菜单栏图形。两项权限缺一不可，否则监视循环不会露出图标。
2. 如果希望图标在变化前不出现在主菜单栏，先把它放到 **隐藏** 或 **始终隐藏**。已经在常显区的图标会继续留在常显区；这个功能对折叠起来的图标最有用。
3. 打开 **设置 → 通用设置 → 图标变化提醒**。

### 怎么盯一个图标

1. 先打开 **布局管理**，必要时刷新图标，再回到设置。监视列表会列出所有可移动的菜单栏项目。
2. 打开要监视的那一项。保存下来的是该项目的身份键，不是它的截图。
3. 选择显示方式：
   - **按时长显示。** 滑杆从 **10 秒** 到 **60 分钟**，步进 10 秒，默认 **30 秒**。到时后图标回到原来的区域，即使外观仍未恢复。
   - **一直显示，直到恢复默认外观。** 图标会留在主菜单栏，直到重新匹配已保存的默认外观。
4. 让图标保持你认定的正常样子，再点 **把当前图标存为默认外观**。如果从未保存，第一次可用采样会成为默认外观。
5. 之后只要被监视的图标与默认外观不同，BarTidy 就会把它移到 **常显**。提醒结束后，它回到原来的区域；如果这期间你改过该图标的布局规则，则以新规则为准。

按时长显示在到时收回后，**不会**因为同一次尚未恢复的变化立刻再露出来。必须先回到默认外观，之后再变化，才会开始下一次定时露出。一直显示没有这个等待：只要还没恢复，就会继续留在主菜单栏。

BarTidy 大约每 2.5 秒检查一次被监视的图标。监视截取不会展开隐藏区，也不会打开 `«` 溢出菜单。如果被监视的隐藏图标已经不再绘制，BarTidy 只短暂露出这一枚被监视图标来截取，外观仍与默认一致时再收回。

接了多块屏幕时，隐藏图标应在每一块原生菜单栏上都收起。隐藏隔板至少比最窄屏幕的一半再短 36pt。隐藏隔板左侧还有一条较短的隔板，窄屏也能放下。更宽的屏幕各自再放一条溢出隔板。在副屏上点击 `•••` 时，二级悬浮条出现在该副屏。如果悬浮条已经打开，再点另一块屏幕上的 `•••`，悬浮条会移到那块屏幕。在这条悬浮条里点图标，会转发到同一项在该屏上的副本。如果该图标本来是隐藏的，BarTidy 只暂时露出这一枚。打开自动收起时，会等目标应用的标准菜单和子菜单窗口关闭再收回；再次点击任意屏幕上的目标会重新检查。自绘浮窗可能无法识别；关掉时，这枚图标留在主菜单栏。原生隐藏区保持收起。如果转发失败，这枚图标仍会回到隐藏区。启动后 BarTidy 会继续收起隐藏图标，不会为了刷新预览而展开整栏。

### 怎么区分长得一样的图标

两个应用可以画出同一枚图标。双开微信就是常见情况：

| 副本 | 常见应用 | Bundle ID | 监视键 |
|---|---|---|---|
| 第一个微信 | `WeChat.app` | `com.tencent.xinWeChat` | `com.tencent.xinWeChat#0` |
| 第二个微信 | `WeChat2.app` | `com.tencent.xinWeChat2` | `com.tencent.xinWeChat2#0` |
| 如已安装的第三个微信 | `WeChat3.app` | `com.tencent.xinWeChat3` | `com.tencent.xinWeChat3#0` |

设置里会把重名项标成 `微信 #1`、`微信 #2` 这样的名字，并按 bundle 身份编号，所以标签是稳定的。真正监视时用的是上表中的键；读取折叠图标或辅助功能标题时，还会核对这一项自己的进程 ID。

只打开你要盯的那一个副本。如果监视并隐藏了微信 #1，微信 #2 的角标变化绝不能把微信 #2 露出来，也不能因为两枚图标长得像，就把微信 #1 当成已经变化。反过来只盯微信 #2 时，规则相同。

如果同一个应用有多个状态栏项目，身份键还会带上项目序号或唯一标题提示，例如 `com.example.app#0` 和 `com.example.app#1`。

### BarTidy 如何判断图标变了

1. 优先使用**这一项**自己的可用实时截图，与保存的 PNG 默认外观比较。比较前会先裁出图标本身，所以同一枚图标从 30pt 副屏菜单栏和 33pt 主屏菜单栏截到的图仍算相同。比较时忽略图标周围的透明空白，所以红点、改色、改形，或其他落在图标本身上的可见差异，都算变化。很轻的填色漂移不算。单次不一致会再等一次确认采样，然后才露出图标。
2. 如果**这一进程**的辅助功能标题变了，即使局部截图仍像默认外观，也判定为已变化。长得像的另一个副本的标题不会拿来用。这能覆盖截图容易漏掉的状态文字。
3. 如果折叠后的截图是空的，或只裁到相邻图标的一条边，就比较**这一进程**的辅助功能标题，例如未读数字。
4. 折叠后若仍没有实时图像和标题，BarTidy 只短暂露出这一枚被监视图标，按身份截取；外观仍一致时再收回。已有的定时提醒仍会到期。只有标题基线时，不会自动把后续首次取得的图像当作默认图，请在正常状态下手动重录。

默认外观保存在 `~/Library/Application Support/BarTidy/IconWatchBaselines/`：一张默认外观 PNG，以及记录标题的 `.sig` 旁路文件。这些文件只留在本机。

### 限制

- 图标变化提醒已在 macOS 27 上实际操作过。旧系统也有同样的设置，但那些路径尚未在真机上验证。
- macOS 完全折叠图标后，可能不再提供实时像素和标题。这时 BarTidy 只短暂露出这些被监视图标来采样。缓存预览不是实时信号。共用系统位置键的实例无法保证独立移动；冷启动遇到同一应用的多个进程时，按进程及启动时间临时区分，重启应用后可能要重新选择。仅标题监视不会识别无标题变化的红点，请在图标正常可见时重录。
- 比较器会忽略纯色边框背景和近似黑白反转；主动黑白换色也可能被忽略，复杂背景仍可能误报。
- 0.2.7（构建 23）：单击一次悬浮条里的隐藏图标，BarTidy 会在原生菜单栏临时露出该图标，等它在当前屏幕的位置稳定后自动点击一次。若找不到稳定的同屏图标，则取消转发，避免误点邻项。标准菜单和子菜单打开期间保留图标；开启自动收起后，菜单关闭时会尽量恢复原来的相邻顺序。关闭自动收起时，选择下一项会收起上一个手动目标，不影响仍在提醒的项目。悬浮条随预览加载调整宽度，空间不足时可以横向滚动。托管模式下隐藏区在重启后按已保存的顺序排列。 在 macOS 27 上，应用变更的位置会重启 MenuBarAgent，菜单栏可能短暂闪烁（冷却 8 秒）。临时显示和提醒不会触发重启。
- 始终隐藏的图标需要先启用始终隐藏区。如果提醒结束时该区已关闭，图标会回到隐藏区。
- 退出 BarTidy 时隐藏隔板保持收起，直到进程结束。BarTidy 退出后，系统可能再次显示这些图标，直到重新启动 BarTidy。

---

## 安装

### 方式一：Homebrew Cask（推荐）

```bash
brew install --cask --no-quarantine nslogname/tap/bartidy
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

> **开发者提示（重新编译后保留辅助功能授权）：** macOS 把辅助功能授权绑定到应用的代码签名上。`scripts/build-app.sh` 检测到已安装的 `Developer ID Application` 证书时会优先用它签名；没有的话，会用你在「钥匙串访问」里创建的自签名证书 `BarTidy Local Dev` 签名。这样授权在重新编译后仍然保留。使用该本地身份时，脚本在构建时从登录钥匙串读取证书，并把指定要求固定为 bundle identifier 加上该证书叶子。仓库里不保存证书文件或指纹，所以别人在另一台 Mac 上 clone 之后仍然可以编译。ad-hoc 签名（`-`）每次构建都会变，授权会失效。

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

- **错位的提示框。** BarTidy 运行时，鼠标停在 `«` 或 `•••` 附近，可能弹出另一个应用的折叠图标提示框（实测是 JetBrains Toolbox）。该应用收不到鼠标离开事件，提示框会一直挂着。根因尚未找到。BarTidy 会自动关闭这类提示框，通常在 0.4–4 秒内。
- **实时活动胶囊。** 系统的「无障碍服务」指示器始终可见，无法折叠。
- **Popup Bar 中没有「始终隐藏」区。** 始终隐藏的图标可以用 `Option` + 点击 `•••` 展开，或在布局管理器中管理。
- **Popup Bar 点击折叠图标。** 只暂时露出被点的那一枚，再转发点击，然后收回。尚未对每个应用都做过验证。
- **刘海屏图标拥挤。** 图标很多时，部分图标会被折叠到 `«` 后面，Popup Bar 只列出「隐藏」区的图标。
- **间距过紧**（低于 8pt）时，截取的预览会带上相邻图标的边缘。
- **系统图标间距固定。** 在 macOS 27 上，Wi-Fi、时钟、电池和控制中心的间距不会改变。BarTidy 和全局间距键都无法调整它，目前也没有公开接口。
- **预览空白。** 上次扫描后才被折叠的图标，在显示过一次之前，可能显示 App 图标或空白。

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
│   ├── StrayTooltipSweeper.swift        # 关闭错位的提示框（macOS 27）
│   ├── IconMover.swift                  # Cmd+拖动移动（macOS 14/15/26）
│   ├── IconCaptureEngine.swift          # 图标预览、磁盘缓存、App 图标回退
│   ├── IconWatch.swift                  # 监视时长、图形比较、露出会话与默认外观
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
│   ├── PopupBarPanel.swift              # Popup Bar 面板
│   ├── SettingsView.swift               # 设置窗口
│   ├── MenuBarAppRelauncher.swift       # 间距改动后重新启动菜单栏应用
│   └── UpdateWindow.swift               # 更新窗口
├── Sources/BarTidySelfTest/main.swift   # 自测程序（仅需 Command Line Tools）
└── Tests/BarTidyCoreTests/              # XCTest 测试套件
```

修复分区判断、修复逻辑或移动规划的 Bug 时，需要在 **自测程序** 和 **XCTest** 两处都添加回归用例。

---

## 权限与隐私

BarTidy **不收集任何遥测数据**。它唯一的网络请求是自动或手动检查 GitHub Releases 更新。自动检查可以在 **设置 → 通用设置 → 软件更新** 中关闭。

- **辅助功能**（移动图标、Popup Bar 点击、在 macOS 26、27 上读取图标，以及图标变化提醒时需要）：用于模拟 `⌘` + 拖动和点击、读取菜单栏布局、修复屏幕外的图标，以及在图标变化时移动被监视的项目。
- **屏幕录制**（图标变化提醒需要；其他功能可选）：ScreenCaptureKit 用它截取菜单栏图标预览，并比较被监视图标与已保存的默认外观。没有这个权限时，BarTidy 改用 App 图标或 SF Symbols，图标变化提醒也不会工作。

BarTidy 会写入以下位置：

- `~/Library/Application Support/BarTidy/preferences.json`：设置、分区信息、监视的图标键、显示方式和时长。
- `~/Library/Application Support/BarTidy/IconWatchBaselines/`：被监视图标的默认外观。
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
不会。退出时隐藏隔板保持收起，直到进程结束。BarTidy 退出后，系统可能再次显示这些图标，直到重新启动 BarTidy。

**为什么 Popup Bar 里没有「始终隐藏」区？**
Popup Bar 只显示「隐藏」区。要展开「始终隐藏」区，请用 `Option` + 点击 `•••`，或在布局管理器中管理这些图标。

**改了图标间距，为什么没有变化？**
应用只在启动时读取间距。可以在设置中重启它们，或注销后重新登录。在 macOS 27 上，Wi-Fi、时钟等系统图标的间距仍然固定。

**为什么我的图标显示的是 App 图标，而不是菜单栏里的图形？**
要么没有授予屏幕录制权限，要么该图标自上次扫描后还没有显示过。授予屏幕录制权限，或先把菜单栏展开一次。

**为什么第二次启动只会打开设置窗口？**
BarTidy 同一时间只允许运行一个副本。第二次启动会把请求交给第一个副本，由它打开设置窗口。

**我有两个看起来一样的微信图标，怎样只盯其中一个？**
打开 **设置 → 通用设置 → 图标变化提醒**，只打开 `微信 #1` 或只打开 `微信 #2`。这些标签按 bundle 身份区分（`com.tencent.xinWeChat` 与 `com.tencent.xinWeChat2`），不按图片区分。只监视其中一个时，另一个的角标变化不会把它露出来。

**按时长显示结束后，图标明明还不一样，为什么没有再出来？**
按时长显示会在到时后收回，即使图标仍与默认外观不同。只有先回到默认外观、之后再变化，才会再次露出。如果希望整段差异期间都看得见，请改用 **一直显示，直到恢复默认外观**。

**怎样改“正常样子”？**
把被监视的图标调成你要当作基准的样子，再点 **把当前图标存为默认外观**。

---

## 后续计划（Roadmap）

- [ ] 在真机上验证 macOS 14/15 和 26
- [ ] 找出 macOS 27 上错位提示框的根因
- [ ] 支持从 Popup Bar 访问「始终隐藏」区的图标
- [ ] 全局快捷键一键展开或收起「隐藏」区，或打开快速搜索
- [x] Homebrew Cask 一键安装（`brew install --cask nslogname/tap/bartidy`）
- [x] 图标间距预设（开发中，尚未发布）

---

## 致谢与灵感来源

BarTidy 的交互设计和核心思路（三区布局 **常显 / 隐藏 / 始终隐藏**、实心与空心的 `•••` / `○○○` 切换按钮、二级悬浮条，以及模拟拖放的布局编辑器）受到 [**Bartender**](https://www.macbartender.com/) 的启发。

感谢 Bartender 的开发者开创了这种菜单栏体验。

- **独立实现：** BarTidy 使用纯 Swift 从零编写，不包含 Bartender 的任何代码、素材或商标，也不隶属于 Bartender 或 Surtees Studios，也未获得它们的背书。
- 如果你需要功能完整的商业套件（触发器、样式定制、小组件、预设等），请支持原版 **Bartender**。

感谢 [**LINUX DO**](https://linux.do) 社区提供的反馈与支持。

---

## 参与贡献与许可

欢迎提交 Pull Request、问题反馈和功能建议。详见 [CONTRIBUTING.md](CONTRIBUTING.md)、[CHANGELOG.md](CHANGELOG.md) 和 [SECURITY.md](SECURITY.md)。

基于 [MIT 许可证](LICENSE) 发布。
