#!/usr/bin/env bash
# 在 WSL 的 Ubuntu 里跑：装 Swift 6.4、usbmuxd、xtool。
set -euo pipefail

echo "== 系统依赖 =="
sudo apt-get update
sudo apt-get install -y curl git unzip ca-certificates libicu-dev usbmuxd libimobiledevice-utils

echo "== Swift 6.4 =="
if command -v swift >/dev/null 2>&1; then
  swift --version
else
  # 官方推荐用 swiftly 管理工具链：https://swift.org/install/linux
  curl -fsSL https://download.swift.org/swiftly/linux/swiftly-x86_64.tar.gz -o /tmp/swiftly.tar.gz
  tar -xzf /tmp/swiftly.tar.gz -C /tmp
  sudo mv /tmp/swiftly /usr/local/bin/
  swift sdk install --help >/dev/null 2>&1 || true
  swiftly init --assume-yes --quiet-shell-followup
  swiftly install latest --use
  source "$HOME/.local/share/swiftly/env.sh"
fi
swift --version

echo "== xtool =="
# 最高星、专门做“无 Xcode 构建 iOS app”的项目：https://github.com/xtool-org/xtool
ARCH="$(uname -m)"
if [ "$ARCH" != "x86_64" ] && [ "$ARCH" != "aarch64" ]; then
  echo "未知架构：$ARCH" >&2; exit 1
fi
sudo curl -fL "https://github.com/xtool-org/xtool/releases/latest/download/xtool-${ARCH}.AppImage" -o /usr/local/bin/xtool
sudo chmod +x /usr/local/bin/xtool
xtool --help | head -5

cat <<'MSG'

环境就绪。接下来：

  1) 在 Windows 浏览器里登录 developer.apple.com 下载 Xcode 27.1 的 Xcode.xip
     （Apple 不允许脚本匿名下载，这一步只能你本人做）
  2) bash scripts/build-ipa.sh

MSG
