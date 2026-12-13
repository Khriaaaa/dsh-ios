#!/usr/bin/env bash
# 在 WSL 的 Ubuntu 里跑：把本仓库构建成 iOS 应用并装到真机。
set -euo pipefail
cd "$(dirname "$0")/.."

command -v swift >/dev/null || { echo "先跑 bash scripts/wsl-bootstrap.sh" >&2; exit 1; }
command -v xtool >/dev/null || { echo "先跑 bash scripts/wsl-bootstrap.sh" >&2; exit 1; }

echo "== 1. xtool 一次性配置 =="
# 会问两件事：登录方式（免费 Apple ID 选 Password；付费开发者选 API Key）
# 以及 Xcode.xip 的路径。配置结果落在 xtool 自己的配置目录里，只需做一次。
if ! xtool sdk list >/dev/null 2>&1; then
  xtool setup
fi

echo "== 2. 设备检查（USB 需要先 usbipd attach）=="
xtool devices || {
  echo "没看到设备。Windows 侧管理员窗口：usbipd list → usbipd bind → usbipd attach --wsl" >&2
  exit 1
}

echo "== 3. 构建并安装 =="
# DshIos 是 Package.swift 里的可执行 target，bundle id 在 xtool.yml。
xtool dev --help >/dev/null 2>&1 && xtool dev || {
  echo "xtool dev 不可用，改用 build + install：" >&2
  xtool build
  xtool install .build/DshIos.ipa || ls -la .build
}

echo "完成。"
