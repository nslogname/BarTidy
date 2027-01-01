#!/bin/bash
# 列出改动需要在哪些 macOS 版本上测试。
# 用法：test-scope.sh [git 范围]，默认是未提交的改动。
set -euo pipefail

cd "$(dirname "$0")/.."

files=$({ git diff --name-only "${1:-HEAD}"; [[ $# -gt 0 ]] || git ls-files --others --exclude-standard; } | sort -u)
scope=""
while IFS= read -r file; do
    case $file in
        */Window/WindowMenuBarTraits.swift) scope+="26 " ;;
        */Window/*.swift) scope+="15 26 " ;;
        */Hosted/*.swift) scope+="27 " ;;
        Sources/BarTidySelfTest/*) ;;
        Sources/*|Resources/*|Package.*) scope+="15 26 27 " ;;
    esac
done <<< "$files"

[[ -n $scope ]] || { echo "不用在虚拟机上测试"; exit 0; }
echo "需要测试：$(tr ' ' '\n' <<< "$scope" | sed '/^$/d' | sort -u | paste -sd ' ' -)"
