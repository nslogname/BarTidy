#!/bin/bash
# 检查菜单栏代码的版本边界：14–26 的实现在 Window/，27 的在 Hosted/，两边互不引用，共享代码只认协议。
# 用法：check-version-split.sh [源码目录]
set -euo pipefail

cd "${1:-"$(dirname "$0")/../Sources"}"

# 尚未拆完的文件，拆完一个删一行；清空后不得再加。
PENDING=(
    BarTidy/AppState.swift
    BarTidy/IconRevealer.swift
    BarTidy/SettingsView.swift
    BarTidy/StatusBarController.swift
    BarTidyCore/AgentKeyAliases.swift
    BarTidyCore/AgentKeyMatcher.swift
    BarTidyCore/ClickForwarder.swift
    BarTidyCore/HostedMenuBarReader.swift
    BarTidyCore/IconCaptureEngine.swift
    BarTidyCore/IconMover.swift
    BarTidyCore/ManualMoves.swift
    BarTidyCore/MenuBarAgentLayout.swift
    BarTidyCore/MenuBarScanner.swift
    BarTidyCore/NewItemPlacement.swift
    BarTidyCore/OverflowTouchTracker.swift
    BarTidyCore/ProtectionIndicator.swift
    BarTidyCore/StatusWindowMover.swift
    BarTidyCore/StatusWindowOwners.swift
)
# 可以判断系统版本的文件。
VERSION_CHECKS='BarTidyCore/(MenuBarSystem|PermissionManager|UpdateChecker)\.swift|BarTidyCore/Window/WindowMenuBarTraits\.swift|BarTidyCore/Hosted/ProtectionIndicator\.swift'
# 共享代码不得直接使用的类型。
PRIVATE_TYPES='MenuBarAgentLayout|HostedMenuBarReader|StatusWindowMover|IconMover'
# 选择实现的文件，以及检查布局文件权限的文件。
PRIVATE_TYPES_ALLOWED='BarTidyCore/PermissionManager\.swift'

failed=0

# report <说明> <正则> <文件…>：列出违规的行，跳过注释和未拆完的文件。
report() {
    local message=$1 pattern=$2 file hits
    shift 2
    for file in "$@"; do
        [[ " ${PENDING[*]-} " == *" $file "* ]] && continue
        hits=$(grep -nE "$pattern" "$file" | grep -vE '^[0-9]+:[[:space:]]*//' || true)
        [[ -z $hits ]] && continue
        failed=1
        echo "✗ ${file}：${message}"
        echo "$hits" | sed 's/^/    /'
    done
}

# declared_types <目录名>：该目录里声明的顶层类型，用 | 连接。
declared_types() {
    find . -path "*/$1/*.swift" -exec cat {} + 2>/dev/null |
        sed -nE 's/^(@[A-Za-z]+ )?((public|final|private) )*(class|struct|enum|protocol|actor) ([A-Za-z0-9]+).*/\5/p' |
        sort -u | paste -sd '|' -
}

list() { find BarTidy BarTidyCore -name '*.swift' | sort | grep -E "$1" || true; }
list_except() { find BarTidy BarTidyCore -name '*.swift' | sort | grep -vE "$1" || true; }

report "不能在这里判断系统版本" '#available\(macOS|isOperatingSystemAtLeast|operatingSystemVersion' \
    $(list_except "^($VERSION_CHECKS)$")
report "共享代码只能通过协议使用它" "\\b($PRIVATE_TYPES)\\b" \
    $(list_except "/(Window|Hosted)/|^($PRIVATE_TYPES_ALLOWED)$")

hosted=$(declared_types Hosted)
window=$(declared_types Window)
[[ -n $hosted ]] && report "14–26 的代码用到了 27 的类型" "\\b($hosted)\\b" $(list '/Window/')
[[ -n $window ]] && report "27 的代码用到了 14–26 的类型" "\\b($window)\\b" $(list '/Hosted/')

[[ $failed -eq 0 ]] && echo "✓ 菜单栏代码的版本边界完好（未拆完：${#PENDING[@]} 个文件）"
exit "$failed"
