<div align="center">

# BarTidy

**开源、轻量的 macOS 原生菜单栏管理工具 · 内置防丢图标自愈 Watchdog。**

[English](README.md) · [简体中文](README.zh-CN.md)

[![macOS](https://img.shields.io/badge/macOS-14.0%2B-007AFF?style=flat-square&logo=apple)](https://github.com/3499623985/BarTidy/releases)
[![Swift](https://img.shields.io/badge/Swift-5.9%20%2F%206-F05138?style=flat-square&logo=swift)](https://swift.org)
[![CI](https://github.com/3499623985/BarTidy/actions/workflows/ci.yml/badge.svg)](https://github.com/3499623985/BarTidy/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/3499623985/BarTidy?style=flat-square)](https://github.com/3499623985/BarTidy/releases/latest)
[![License: MIT](https://img.shields.io/badge/License-MIT-green.svg?style=flat-square)](LICENSE)

</div>

---

## 为什么做 BarTidy？

不少 macOS 菜单栏管理工具都有一个很烦人的老毛病：**某个后台 App 退出再重新打开后，它的菜单栏图标会直接消失在折叠隔板后面，必须退出再重开菜单栏工具才能恢复。**

**BarTidy** 使用纯 Swift（AppKit + SwiftUI）从零编写，聚焦 **始终显示 / 折叠隐藏 / 始终隐藏** 三大核心功能，并专门针对重启丢图标做了系统级自愈设计：

- **稳定跨重启身份识别**：按 `(bundleIdentifier, itemIndex, hintTitle)` 追踪图标归属，不绑死易变的 `CGWindowID`。
- **防丢图标自愈 Watchdog（`rescueOnly`）**：监听 `NSWorkspace` 应用启停与屏幕变化，新启动的应用若意外被困在折叠隔板外会自动捞回可见区，且绝不打扰已折叠/隐藏的图标。
- **草稿编辑模式 + 实时跟手排序**：在三条仿真菜单栏横槽里自由拖动排布（全程 0 闪烁），点击右下角 **「确定应用」** 后基于最长公共子序列（LCS）以最少移动次数一次性同步到顶部菜单栏。
- **两种展开方式**：
  - **原生菜单栏展开**：实心三点 `•••` ↔ 空心三点 `○○○` 瞬间切换，展开自带清爽 `6pt` 透明呼吸留白，自动折叠倒计时会在鼠标停留在菜单栏时自动顺延。
  - **二级悬浮条（Popup Bar）**：苹果原生连续曲率圆角（Squircle）毛玻璃悬浮条，`ScreenCaptureKit` 1:1 等大高清图标预览 + 12ms 后台光标隐身无感点击转发。
- **5 种界面语言即时切换**：跟随系统、简体中文、繁體中文、English、日本語、한국어，无需重启秒级生效。
- **退出零残留**：退出前自动将所有隔板复位为 `0pt`，绝不残留隐藏图标。

---

## 安装使用

### 方式一：直接下载 DMG 安装包（推荐）

1. 前往 [**GitHub Releases**](https://github.com/3499623985/BarTidy/releases/latest) 下载最新的 `BarTidy-*-macos-universal.dmg`（支持 Apple Silicon 与 Intel）。
2. 双击打开 `.dmg`，将 **BarTidy.app** 拖入 **Applications（应用程序）** 文件夹。
3. 首次打开若 macOS 提示“无法验证开发者”（开源社区构建默认使用 ad-hoc 签名），可在应用上右键选择「打开」，或在终端执行一次：
   ```bash
   xattr -cr /Applications/BarTidy.app
   ```

### 方式二：从源码编译

仅需 **macOS 14.0+** 和 **Apple Command Line Tools**（无需安装完整 Xcode）：

```bash
git clone https://github.com/3499623985/BarTidy.git
cd BarTidy

# 运行零依赖核心自测（仅 Command Line Tools 即可运行）
swift run BarTidySelfTest

# 若已安装完整 Xcode，也可运行 XCTest 套件
swift test

# 编译本地 .app 包
./scripts/build-app.sh release

# 一键打包可安装的 Universal DMG（arm64 + x86_64）与 SHA256SUMS.txt
./scripts/build-dmg.sh --universal
```

> **本地开发小贴士**：在「钥匙串访问」创建本地自签名代码签名证书后，可通过 `SIGN_IDENTITY="证书名" ./scripts/build-app.sh release` 签名，以后无论重编多少次都不会掉辅助功能与屏幕录制权限。

---

## 权限与隐私

BarTidy **不联网、零遥测、完全本地运行**：

- **辅助功能（Accessibility）**：仅用于「确定应用」时模拟 `⌘+拖拽` 调整图标、二级悬浮条点击转发，以及应用重启后自动捞回离屏图标。
- **屏幕录制（Screen Recording，可选）**：仅用于通过 `ScreenCaptureKit` 截取菜单栏真实图标缩略图；未授权时自动优雅降级显示应用图标。

---

## 参与贡献与许可

欢迎提交 Issue 或 PR！详见 [CONTRIBUTING.md](CONTRIBUTING.md) 与 [SECURITY.md](SECURITY.md)。

本项目基于 [MIT License](LICENSE) 开源。
