# 需要：Windows 11、管理员 PowerShell、一次重启
# 这一步只做 Windows 侧：装 WSL2 + Ubuntu。Swift / usbmuxd / xtool 在 Ubuntu 里由 wsl-bootstrap.sh 装。
#
#   powershell -ExecutionPolicy Bypass -File scripts\setup-windows.ps1

$ErrorActionPreference = "Stop"

function Assert-Admin {
    $id = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = New-Object Security.Principal.WindowsPrincipal($id)
    if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
        Write-Host "需要管理员权限：右键 PowerShell → 以管理员身份运行，再执行本脚本。" -ForegroundColor Red
        exit 1
    }
}

Assert-Admin

Write-Host "== 1/3 检查 WSL ==" -ForegroundColor Cyan
$distros = & wsl.exe -l -q 2>$null
if ($LASTEXITCODE -eq 0 -and $distros) {
    Write-Host "已有 WSL 发行版：" ($distros -join ", ") -ForegroundColor Green
} else {
    Write-Host "安装 WSL2 + Ubuntu（可能需要重启）..." -ForegroundColor Yellow
    & wsl.exe --install -d Ubuntu --no-launch
    if ($LASTEXITCODE -ne 0) {
        Write-Host "--no-launch 不被支持，改用 wsl --install" -ForegroundColor Yellow
        & wsl.exe --install
    }
    Write-Host "如果提示重启，请重启后再运行本脚本（它会跳过已完成的步骤）。" -ForegroundColor Yellow
}

Write-Host "== 2/3 检查版本 ==" -ForegroundColor Cyan
& wsl.exe --version

Write-Host "== 3/3 下一步 ==" -ForegroundColor Cyan
Write-Host @"
在 Ubuntu 里执行（第一次会要你设用户名密码）：

  cd /mnt/d/Harness/dsh-ios
  bash scripts/wsl-bootstrap.sh      # 装 Swift 6.4 + usbmuxd + xtool
  bash scripts/build-ipa.sh          # 登录 Apple、指定 Xcode.xip、构建

设备连接（把 iPhone 挂进 WSL）：Windows 侧另开一个管理员窗口

  winget install --id Microsoft.USBIPD
  usbipd list
  usbipd bind --busid <你的设备 BUSID>
  usbipd attach --wsl --busid <你的设备 BUSID>
"@ -ForegroundColor Gray
