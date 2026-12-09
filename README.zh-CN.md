<div align="center">

<img src="docs/images/app-icon.png" width="112" height="112" alt="BarTidy 图标" />

# BarTidy

**开源、轻量的纯 Swift macOS 菜单栏管理工具 —— 内置防丢图标自愈 Watchdog，彻底告别应用重启后图标消失。**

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
      <h3>🎯 三区清爽管理</h3>
      支持 <b>始终显示</b>、<b>折叠隐藏</b>、<b>始终隐藏</b> 三大分区，采用 <code>•••</code> ↔ <code>○○○</code> 状态图标与清爽 <code>6pt</code> 呼吸留白。
    </td>
    <td width="25%" valign="top">
      <h3>🩺 防丢图标自愈</h3>
      专治「后台 App 退出重开后图标失踪，必须重启菜单栏工具才恢复」的顽疾，自动捞回被困离屏图标。
    </td>
    <td width="25%" valign="top">
      <h3>✨ 草稿编辑 0 闪烁</h3>
      三条仿真菜单栏实时弹簧跟手排序，拖动全程不闪屏；点击 <b>确定应用</b> 通过 LCS 最小差分一次同步。
    </td>
    <td width="25%" valign="top">
      <h3>🌍 纯 Swift · 5 种语言</h3>
      仅 ~1.5 MB Universal 通用包，零遥测，内置 <b>简中 / 繁中 / EN / 日本語 / 한국어</b> 实时秒切。
    </td>
  </tr>
</table>

---

## 效果预览

### 两种原生展开模式

<p align="center">
  <img src="docs/images/reveal-modes.png" alt="BarTidy 折叠态、原地展开态与二级毛玻璃悬浮条预览" width="100%" />
  <br />
  <sub><b>上：</b>清爽折叠态（实心 <code>•••</code>）。<b>中：</b>无缝原地展开（空心 <code>○○○</code> + <code>6pt</code> 透明留白）。<b>下：</b>苹果原生连续曲率圆角（Squircle）二级悬浮条，专为刘海屏优化。</sub>
</p>

### 草稿布局管理（真实菜单栏图标 1:1 抓取）

<p align="center">
  <img src="docs/images/layout-manager.png" alt="BarTidy 三栏可视化布局管理界面" width="100%" />
  <br />
  <sub>基于 <code>ScreenCaptureKit</code> 1:1 原比例呈现真实菜单栏图标，拖动排布全程 0 闪烁、0 上下跳动，排好后点击右下角「确定应用」一次性生效。</sub>
</p>

---

## 为什么做 BarTidy？

许多 macOS 菜单栏管理工具都有一个非常令人头疼的问题：

> **某个常驻菜单栏的 App 退出再重新打开后，新图标落在了超宽隐藏隔板左侧（被挤到屏幕之外）并彻底消失——只能把菜单栏工具退出再重开一次，图标才会回来。**

BarTidy 针对这一核心痛点设计了完整的自愈闭环：

```mermaid
flowchart LR
    A["应用退出"] --> B["Watchdog 清理旧 CGWindowID<br/>并立即清空退避计数"]
    B --> C["应用重新启动<br/>（分配新 CGWindowID）"]
    C --> D["MenuBarScanner 以 .optionAll 扫描<br/>（连离屏的 layer-25 图标也看得见）"]
    D --> E{"期望始终显示<br/>却被困在屏幕外？"}
    E -- "是" --> F["rescueOnly 自动临时展开隔板<br/>将新图标捞回常显区"]
    E -- "否（本就在折叠/隐藏区）" --> G["静默不干预<br/>（0 闪烁、绝不抢鼠标）"]
    F --> H["平滑恢复折叠状态"]
```

### 核心工程保障
- **稳定跨重启身份键**：用 `(bundleIdentifier, itemIndex, hintTitle)` 追踪图标归属，不绑死易变的 `CGWindowID` 或 PID。
- **静默 `rescueOnly` 后台模式**：平时零轮询干预；应用启动触发的自愈只抢救掉到屏幕外的「始终显示」图标，绝不打扰折叠区与始终隐藏区。
- **双重熔断保护**：隔板过渡帧不一致或瞬态批量错位时直接熔断跳过，绝不劫持用户鼠标。
- **永不永久拉黑**：移动失败仅做有限指数退避（`1s → 2s → 4s → 8s → 30s`），应用重启即刻归零重试。
- **退出零残留**：应用退出前在 `applicationWillTerminate` 中自动将全部哨兵隔板归零，立即释放所有图标。

---

## 常用交互与快捷键

| 操作 | 效果 |
|---|---|
| **左键点击 `•••`** | 展开 / 折叠「折叠隐藏」区（原地展开或弹出二级悬浮条） |
| **`Option` + 左键点击 `•••`** | 展开**全部**图标（含「始终隐藏」区） |
| **右键点击 `•••`** | 极简三项菜单：**一键自愈**（`⌘R`）、**打开布局与设置**（`⌘,`）、**退出 BarTidy**（`⌘Q`） |
| **按住 `⌘` 拖拽 `•••`** | 将 BarTidy 主图标自由摆放在常显区任意位置（例如放在 Wi-Fi 左侧） |
| **布局管理中拖拽图标** | 实时弹簧跟手让位排序，无闪烁无跳动；排好后点右下角 **「确定应用」** 批量同步 |
| **右键布局管理中的图标** | 向左/向右微调一位，或直接移至始终显示 / 折叠隐藏 / 始终隐藏 |
| **点击二级悬浮条图标** | 12ms 后台隐身光标无感点击转发（支持左键、右键、`Option`+左键） |

---

## 多语言即时切换

在 **「通用设置 → 界面语言」** 中随时切换，无需重启瞬间全局生效：

- **跟随系统**（自动识别 macOS 首选语言）
- **简体中文**
- **繁體中文**
- **English**
- **日本語**
- **한국어**

全部 **97 个界面词条 × 5 种语言（485 条翻译）** 均纳入自动化自测，每次 CI 自动校验零漏译。

---

## 安装方式

### 方式一：Homebrew 一键安装（推荐）

```bash
brew install --cask --no-quarantine nslogname/tap/bartidy
```

后续升级或卸载：

```bash
brew upgrade --cask bartidy
brew uninstall --cask bartidy
```

### 方式二：直接下载 DMG 安装包

1. 前往 [**GitHub Releases**](https://github.com/nslogname/BarTidy/releases/latest) 下载最新的 `BarTidy-*-macos-universal.dmg`（同时支持 Apple Silicon 与 Intel Mac）。
2. 双击打开 `.dmg`，将 **BarTidy.app** 拖入 **Applications（应用程序）**。
3. 首次启动提示说明：开源社区版本默认使用 ad-hoc 签名（未经付费 Apple Developer ID 公证），首次打开若提示“无法验证开发者”，右键点击 **BarTidy.app → 打开**，或在终端执行一次：
   ```bash
   xattr -cr /Applications/BarTidy.app
   ```

### 方式三：从源码编译

仅需 **macOS 14.0+** 与 **Apple Command Line Tools**（无需安装完整 Xcode）：

```bash
git clone https://github.com/nslogname/BarTidy.git
cd BarTidy

# 运行零依赖核心自测（23 项检查，纯 Command Line Tools 即可跑）
swift run BarTidySelfTest

# 若已安装完整 Xcode，也可运行 XCTest 套件
swift test

# 编译本地 .app 包
./scripts/build-app.sh release

# 打包 Universal 通用安装 DMG（arm64 + x86_64）及 SHA256SUMS.txt
./scripts/build-dmg.sh --universal
```

> **本地开发者防掉权限贴士**：macOS 会按 ad-hoc 签名的二进制哈希绑定辅助功能权限。可在「钥匙串访问」创建一个本地自签名代码签名证书（如命名为 `BarTidy Local Dev`），`scripts/build-app.sh` 会自动识别并用其签名，以后无论怎么改代码重编都不会再掉授权。

---

## 权限与隐私

BarTidy **零统计遥测、不收集任何使用数据**，所有功能均在本地运行。唯一的联网行为是向 GitHub 查询新版本（`api.github.com` 的 Releases 接口），默认在启动时检查，可在设置中关闭「启动时自动检查更新」：

- **辅助功能（Accessibility）**：仅用于在点击「确定应用」时模拟 `⌘+拖拽` 同步菜单栏、转发二级悬浮条点击，以及应用重启后自动捞回离屏图标。
- **屏幕录制（Screen Recording，可选）**：仅用于通过 `ScreenCaptureKit` 截取菜单栏真实图标缩略图；未授权时自动优雅降级显示应用图标和系统符号。

---

## 常见问题（FAQ）

**可以和 Bartender / Ice / Hidden Bar 同时运行吗？**  
不建议同时运行。两款菜单栏隔板类工具同时存在会互相抢占菜单栏空间，使用 BarTidy 前请先退出其他同类工具。

**为什么系统时钟和控制中心不能拖动？**  
macOS 系统限制了 `时钟` 和 `控制中心` 不能通过 `⌘+拖拽` 移动位置，BarTidy 会自动将其识别并标记为“系统固定”。

**如果我在折叠状态下直接退出 BarTidy，隐藏的图标会丢吗？**  
不会。BarTidy 在退出生命周期中会自动把所有哨兵隔板重置为 `0pt`，所有图标都会立即回到可视区。

---

## 后续计划（Roadmap）

- [ ] 全局快捷键一键展开/折叠或快速搜索菜单栏图标
- [x] Homebrew Cask 一键安装支持（`brew install --cask nslogname/tap/bartidy`）

---

## 致谢与灵感来源

BarTidy 的核心交互形态与设计思路——包括「始终显示 / 折叠隐藏 / 始终隐藏」三区模型、实心/空心三点（`•••` / `○○○`）切换图标、二级悬浮条，以及仿真菜单栏拖拽布局管理——均深度借鉴并受启发于优秀的 macOS 菜单栏工具 [**Bartender**](https://www.macbartender.com/)。

在此向 **Bartender** 的作者与团队致以诚挚的敬意与感谢，感谢他们为 macOS 菜单栏管理树立了极具标杆意义的交互范式。

- **独立开源实现声明**：BarTidy 是在开源精神下使用纯 Swift 从零独立编写的轻量实现，聚焦于「展示 / 折叠 / 隐藏」三大核心能力及应用重启防丢图标自愈机制；本项目不包含任何 Bartender 的闭源源码、资源或商标，亦与 Bartender / Surtees Studios 无任何隶属或官方关联。
- 如果你需要更丰富的商业级特性（如触发器、菜单栏样式美化、小组件、多套预设等），非常推荐支持正版 **Bartender**。

感谢 [**LINUX DO**](https://linux.do) 社区佬友们的反馈、建议与支持。

---

## 参与贡献与许可

欢迎提交 Issue 或 Pull Request！详见 [CONTRIBUTING.md](CONTRIBUTING.md)、[CHANGELOG.md](CHANGELOG.md) 与 [SECURITY.md](SECURITY.md)。

本项目基于 [MIT License](LICENSE) 开源。
