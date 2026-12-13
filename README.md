# DSH iOS — 原生客户端 + 协议手册

目标：**界面是原生的、按 iOS 习惯做的；引擎是真的 DeepSeek Harness，不是仿的。**

这个仓库给出的是一条能落地的路线和它的地基，而不是又一版换皮：

| 现有选择 | 引擎 | 界面 | 许可 |
|---|---|---|---|
| [fish-pocket](https://github.com/imsai-sh/fish-pocket) | 官方 dsh 原样跑（MIT） | 自己的 SwiftUI，风格另成一派 | MIT |
| [OpenMinis](https://github.com/OpenMinis/OpenMinis) | 自研 Swift agent loop | 你说喜欢的那套 UI | GPL-3.0 |
| **本仓库** | **官方 dsh（远程 Host 或手机内 Host 都能连）** | **照 OpenMinis 的交互重写** | **自己的** |

关键结论：**“OpenMinis 的 UI + dsh 的引擎”不该通过 fork OpenMinis 实现**——那样整包被 GPL-3.0 传染，且要拆掉它自研的 agent loop。正确的做法是保留 UI 设计、丢掉它的引擎，前端只认一份渲染模型：

```swift
ChatMessage { role, blocks: [text | reasoning | tool | notice] }
```

只要引擎能把事件投影成这个形状，UI 与引擎就彻底解耦。本仓库把这层投影写好了。

---

## 目录

```
Sources/
  DshKit/            引擎侧：协议、传输、投影（不依赖 UI，可单测）
    JSON.swift           JSON 值类型（字面量、下标、编码）
    EngineClient.swift   POST /api/<method> + 启动令牌换 cookie
    StreamMux.swift      /api/remote.mux 上的 WebSocket 多路复用
    SessionEvent.swift   snapshot / event / assistant-stream 三种帧
    DshEngine.swift      聊天够用的 11 个方法
    ChatModel.swift      UI 渲染模型
    ChatProjection.swift 事件 → UI 模型（这层是全仓库的核心）
    UserQuestion.swift   ask_user_question 的解析与答复
  DshUI/             SwiftUI 视图，纯数据驱动，不认识引擎
    Theme.swift          间距/字号/颜色 token
    ChatScreen.swift     会话页
    AssistantMessageView.swift  正文、思考折叠、状态点
    ToolCardView.swift   工具卡（折叠/展开、参数、输出、子调用）
    QuestionCardView.swift 提问卡（单选/多选/自由输入）
    ComposerBar.swift    输入栏（运行中变停止键）
    SessionListView.swift 会话列表
  DshApp/            最小可跑 App：连接、会话、跟随
Tests/
  DshKitTests/ProjectionTests.swift   用真实事件形状测投影
docs/
  PROTOCOL.md        协议手册（有出处，不是猜的）
  api-schemas.json   从 Host 自己的声明里抽出来的参数 Schema
tools/
  probe.mjs          协议探针，可对任何 DSH Host 跑
```

## 协议手册

`docs/PROTOCOL.md` 里写清了：

- 信封格式、启动令牌换 cookie、`args` 按参数名分层（最常见的错）、401 的表现；
- `/api/remote.mux` 的 `open/item/cancel` 与 `item/end/error`；
- `session/follow` 的三种帧：开场 `snapshot`、稳定 `event`、直播 `assistant-stream`；
- 每种事件的 `data` 形状与工具 `meta` 的形状；
- 一条从冷启动到回答结束的完整时序。

事实来源是三处可核对的实现，不是逆向猜测：Host 自己的端点声明与 JSON Schema、Host 的类型定义、以及一个已上架 MIT 客户端的调用形态。

## 快速开始（需要 Mac + Xcode 15+）

```bash
brew install xcodegen          # 或已有则跳过
cd dsh-ios
xcodegen generate              # 读 project.yml 生成 DshMobile.xcodeproj
open DshMobile.xcodeproj
```

在电脑上起一个 DSH Host（桌面端就在跑，地址形如 `http://127.0.0.1:9923`）。App 第一次启动会打开连接页：

- **地址**：`http://<电脑 IP>:9923`（模拟器可用 `127.0.0.1`，真机要用局域网 IP，并允许“本地网络”权限）
- **启动令牌**：Host 启动时打印的地址里 `?token=` 后面那段；回环地址通常免填

连上后会列出会话，点进去就是聊天页；发一句话，事件会实时投影成正文、思考块和工具卡。

没有 Mac 的话，先看 [BUILD-WINDOWS.md](BUILD-WINDOWS.md)：里面是这台 Windows 上的实测状态、三条可走的路（xtool / theos / Actions）和一键脚本。也可以直接用仓库自带的 `.github/workflows/ios-build.yml`：推到 GitHub 就会在 macOS runner 上跑 `swift test` + `xcodebuild`，编译错误直接出在 CI 日志里，这是我在 Windows 上验不到的那部分的替代手段。

不用 Xcode 也能先验的东西：

```bash
node --check tools/probe.mjs                        # 探针语法
node tools/probe.mjs --host http://127.0.0.1:9923 --token <token>   # 打印会话与首页事件
swift test                                          # 投影层单测（需 Swift 工具链）
```

## 已完成

- 协议手册 + 参数 Schema 抽取（`docs/PROTOCOL.md`、`docs/api-schemas.json`）
- 传输层：鉴权、unary 调用、WebSocket 多路复用（含取消、重连、背压边界）
- 帧解码：`snapshot` / `event` / `assistant-stream`，区分 append 与改写
- 投影层：用户消息、正文、思考、工具卡（含 `run_code` 子调用）、提问卡、重试提示、压缩提示、失败原因、token 用量
- **提问闭环**：`ask_user_question` 渲染成卡片 → `userQuestions/answer` 回传 → `tool/result` 关闭卡片（协议来自 `@deepseek-ai/dsh-user-questions` 自己的声明）
- SwiftUI：会话列表、聊天页、工具卡、输入栏、连接页
- 投影层单测，事件形状取自真实引擎输出
- 结构自检（16 个源文件括号/字符串平衡）

## 还没做（明确的边界）

| 缺口 | 说明 |
|---|---|
| **未在 Xcode 里编译过** | 工作环境是 Windows，没有 Swift 工具链。已做括号/字符串结构自检，但没有类型检查。第一次在 Mac 上打开时预期要修几处编译错误 |
| **直播帧的 delta 形状** | `assistant-stream` 的 `chunk` 是 provider 原始增量，本项目只按常见字段（`text`/`textDelta`/`delta.text`）兜底解析；未知形状直接忽略，等 `assistant/message` 落定 |
| **工具卡只覆盖常见 meta** | `read/edit/grep/glob/bash/web_*` 之外的形状会退化成纯文本输出 |
| **未接** | 附件上传、终端、工作区文件树、模型选择器、块级 Markdown（标题/列表/代码块按行内渲染，代码靠工具卡兜底） |
| **令牌存在 UserDefaults** | 上线前换 Keychain |

## 下一步三步

1. **在 Mac 上编译**，优先跑 `swift test`（投影层不依赖 UI，最快能绿）。
2. **接审批与提问**：`session/follow` 之外还有 `userQuestions/answer`、`userQuestions/attachWait`，这是“Agent 停下来问你”的那条链路，聊天体验里权重很高。
3. **换成手机内 Host**：若不想依赖电脑，把 [fish-pocket](https://github.com/imsai-sh/fish-pocket) 的 `engine/`（官方 dsh + `subprocess-ios` + `just-bash` + 路径视图）搬进 App，本仓库的 `DshKit` 一行不用改——它只认 `origin`。这就是“同一份前端，既能连电脑也能连自己”。

## 许可

本仓库代码为原创（见 `NOTICE.md` 的出处与引用范围）。参照 fish-pocket 的 MIT 实现保留了行为语义；界面参考 OpenMinis 的公开设计但未复制其代码，因此不受 GPL-3.0 约束。若你选择 fork OpenMinis 并替换引擎，那份派生作品才继承 GPL-3.0。
