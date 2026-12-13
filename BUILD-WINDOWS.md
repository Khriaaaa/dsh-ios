# 在这台 Windows 上编出 .ipa

先把结论放在前面，免得你按错方向折腾：

> **没有任何项目能在“没有 Apple 账号、没有管理员权限”的 Windows 上直接产出可安装的 ipa。**
> 不是工具不够，是 Apple 的两道门：iOS SDK 只能从 Xcode 里拿（要 Apple ID 登录），
> 装 WSL / Swift / MSVC 要管理员。这台机器两样都不满足。

下面是实测过的现状，和三条真正能走通的路。

## 这台机器的实测状态

| 项 | 状态 |
|---|---|
| 管理员权限 | **否**（`IsInRole(Administrator)` = False） |
| WSL | 未安装任何发行版（`wsl -l -v` 报“不存在”），`wsl --install` 需管理员 |
| Swift | 未安装（winget 里有 `Swift.Toolchain 6.4.3`，机器级 MSI，需管理员） |
| Visual Studio / MSVC | 未安装（Swift for Windows 依赖它） |
| Docker | 未安装 |
| 磁盘 | C: 剩 122.6 GB |
| 虚拟化 | HypervisorPresent = True（WSL2 可用） |

## 路线一：xtool（★17,975，首选）

[xtool-org/xtool](https://github.com/xtool-org/xtool) — *Cross-platform Xcode replacement. Build and deploy iOS apps with SwiftPM on Linux, Windows, and macOS.* MIT。

这是目前星最多、也最对口的项目：用 SwiftPM 直接产出 iOS 应用，自带签名、装机和 Apple 开发者服务交互。

**它的 Windows 支持 = 通过 WSL**（官方安装文档明确写了 “on Linux or Windows via WSL”），并且需要：

1. WSL2 + Ubuntu（管理员 + 可能要重启）
2. Swift 6.4 工具链（在 Ubuntu 里装）
3. **Xcode 27.1 的 Xcode.xip**（在浏览器登录 developer.apple.com 下载，任何脚本都绕不过）
4. usbmuxd + usbipd（把 iPhone 从 Windows 挂进 WSL）

仓库里已经把这条路的脚本写好了：

```powershell
# 1) 管理员 PowerShell，装 WSL2 + Ubuntu（可能要重启）
powershell -ExecutionPolicy Bypass -File scripts\setup-windows.ps1

# 2) 进 Ubuntu
wsl
cd /mnt/d/Harness/dsh-ios
bash scripts/wsl-bootstrap.sh     # Swift 6.4 + usbmuxd + xtool

# 3) 浏览器登录 Apple 下载 Xcode.xip，然后
bash scripts/build-ipa.sh
```

设备接入（Windows 侧另一个管理员窗口）：

```powershell
winget install --id Microsoft.USBIPD
usbipd list
usbipd bind --busid <BUSID>
usbipd attach --wsl --busid <BUSID>
```

## 路线二：theos（★4,964）/ TheosWin（★31）

[theos/theos](https://github.com/theos/theos) 是 iOS 越狱生态的老牌跨平台构建套件；[CacheW/TheosWin](https://github.com/CacheW/TheosWin) 是把它搬到 Windows 原生（不走 WSL）的包装。

- 好处：tweak / dylib / 简单 app 都能编，不依赖 Xcode 本体。
- 代价：仍然要一份 iOS SDK（社区常用抽取版），**SwiftUI 支持不可靠**，本项目是纯 SwiftUI，不适合走这条。
- 只在你要做越狱插件时才有意义。

## 路线三：GitHub Actions 的 macOS runner（零本地依赖）

仓库里的 `.github/workflows/ios-build.yml` 就是这条路：推到 GitHub 触发 `swift test` + `xcodebuild`，产物从 Actions 里下载。

唯一障碍是权限：当前 `gh` 的 OAuth token scope 是 `gist, read:org, repo`，**没有 `workflow`**，所以 GitHub 拒绝推送 workflow 文件。补法是本人交互执行一次：

```bash
gh auth refresh -s workflow
```

## 把 ipa 装到手机上（不需要 Mac）

| 工具 | 星 | 说明 |
|---|---|---|
| [claration/impactor](https://github.com/claration/impactor) | 4,082 | 跨平台侧载，功能最全 |
| [nab138/iloader](https://github.com/nab138/iloader) | 5,885 | 面向小白的侧载器 |
| [SignTools/SignTools](https://github.com/SignTools/SignTools) | 2,277 | 自托管签名服务 |
| [Dadoum/Sideloader](https://github.com/Dadoum/Sideloader) | 1,124 | 命令行侧载 |

共同前提：你的 Apple ID（免费账号可用，证书 7 天有效，需在 iPhone 上开“开发者模式”并信任证书）。

## 一句话的选择

- 想**最快拿到能装进手机的 app**、且愿意登录一次 Apple 账号 → 路线一（脚本已备好）。
- 不想碰 Apple 账号、只是想验证代码能编 → 路线三（先补 `workflow` scope）。
- 只想做越狱插件 → 路线二。
