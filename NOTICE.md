# 第三方与出处

## 协议实现

`Sources/DshKit/EngineClient.swift`、`Sources/DshKit/StreamMux.swift` 的调用形态与多路复用设计
参照 [fish-pocket](https://github.com/imsai-sh/fish-pocket) 的 `app/DshIOS/Core/EngineClient.swift`
与 `StreamMux.swift`（MIT License, Copyright © 2026 imsai-sh），为独立重写版本，保留其行为语义：
- `POST /api/<method>` + `client-request` 信封
- `GET /?token=` 换 cookie，显式携带、不跟随重定向
- `/api/remote.mux` 上 `open/item/cancel` 与 `item/end/error` 的多路复用

## 协议事实来源

方法名与参数 Schema 取自 DeepSeek Harness 本体
（`@deepseek-ai/dsh-api-session-controller`），事件形状取自同一套类型定义与 fish-pocket 的
`Timeline.swift` / `TimelineFixture.swift`。见 `docs/PROTOCOL.md` 的出处表。

## 设计

界面遵循的原生 iOS 聊天交互（无气泡的助手正文、折叠的工具卡、克制的间距）
参考 [OpenMinis](https://github.com/OpenMinis/OpenMinis)（GPL-3.0）的公开界面设计。
本项目**未复制其代码**：所有 Swift 文件为本仓库原创，因此本仓库不受 GPL 约束。
如果你选择直接 fork OpenMinis 并替换引擎，那份派生作品才继承 GPL-3.0。
