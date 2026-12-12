# DSH 客户端协议（逆向整理，可直接对着写原生 App）

本文是实现一个**原生 iOS 客户端**所需的全部线上契约。所有结论都有出处，不是猜的：

| 证据 | 位置 | 用途 |
|---|---|---|
| Host 自己的端点声明 + JSON Schema | `node_modules/@deepseek-ai/dsh-api-session-controller/lib/typert.host.js`（已抽取为 `docs/api-schemas.json`） | 方法名、参数名、必填字段、流式与否 |
| Host 的类型定义（源码） | `dsh-api-session-controller/src/types.ts` | `session/follow` 的帧结构与 assistant 流 |
| 一个已上架的 MIT 客户端 | fish-pocket `app/DshIOS/Core/EngineClient.swift`、`StreamMux.swift` | 信封格式、鉴权、多路复用实现细节 |
| 一个已上架客户端的真实事件样例 | fish-pocket `app/DshIOS/Models/TimelineFixture.swift` | 每种事件的字段形状 |

版本基线：Host `0.2.2-rc.3`（本机安装），客户端实践 `0.2.2-rc.5`（fish-pocket）。两者端点集合一致。

---

## 1. 传输：一个 HTTP 端点 + 一条 WebSocket

### 1.1 鉴权

Host 启动时会打印带 token 的本地地址。客户端：

1. `GET {origin}/?token=<launch-token>` → `303`，响应头 `Set-Cookie: <name>=<value>; ...`
2. 取 `Set-Cookie` 分号前那段，之后**每个请求都显式带上 `Cookie: <pair>`**；WebSocket 握手同样带上。
3. 不带 cookie 调用任何 `/api/*` 一律 `401 unauthorized`（已实测）。

要点：`URLSessionConfiguration.httpShouldSetCookies = false`，自己管 cookie；重定向要拦掉（`willPerformHTTPRedirection` 返回 `nil`），否则 303 会把 cookie 丢掉。

### 1.2 普通调用（unary）

```
POST {origin}/api/{method}
content-type: application/json

{
  "type": "client-request",
  "rpcId": "<uuid>",
  "method": "session/list",
  "payload": { "args": { ... } }
}
```

响应：

```jsonc
// 成功
{ "result": { "ok": true, "value": <JSON> } }
// 失败
{ "result": { "ok": false, "error": { "code": "...", "message": "..." } } }
```

**坑（最容易错的一条）**：`args` 是按**参数名**分层的。Host 侧参数名几乎都是 `request`（`session/list` 是 `_request`），所以真实调用长这样：

```jsonc
// session/prompt
{ "type":"client-request", "rpcId":"…", "method":"session/prompt",
  "payload": { "args": { "request": {
      "requestId": "…", "sessionId": "…", "mode": "queue",
      "content": [ { "type":"text", "text":"你好" } ],
      "clientTimeZone": "Asia/Shanghai" } } } }

// session/list（参数名是 _request）
payload.args = { "_request": {} }
```

### 1.3 流（stream）

所有流式端点共用一条 WebSocket：`{ws|wss}://{host}/api/remote.mux`。一条连接上多路复用任意多条逻辑流。

客户端 → Host：

```jsonc
{ "type":"open",   "streamId":"<uuid>", "endpoint":"session/follow", "payload": { "args": { "request": { … } } } }
{ "type":"item",   "streamId":"<uuid>", "value": <JSON> }   // 双向流的输入，如终端按键
{ "type":"cancel", "streamId":"<uuid>" }                    // 消费者停止时
```

Host → 客户端：

```jsonc
{ "type":"item",  "streamId":"<uuid>", "value": <JSON> }
{ "type":"end",   "streamId":"<uuid>" }
{ "type":"error", "streamId":"<uuid>", "error": { "code":"…", "message":"…" } }
```

要点：
- 每条逻辑流一个 `streamId`（小写 UUID），按 id 分发到各自的 `AsyncThrowingStream`。
- 消费者取消迭代 → 发 `cancel`（否则 Host 上那条流一直开着）。
- socket 断开 → 该连接上所有流以错误结束；下一条 `open` 自动重连。
- `maximumMessageSize` 要放大（fish-pocket 用 64 MiB），长会话快照会很大。

---

## 2. 端点表（聊天够用的最小集）

完整 schema 见 `docs/api-schemas.json`。`mode` 为 `stream` 的走 1.3，其余走 1.2。

| 方法 | mode | 参数 | 说明 |
|---|---|---|---|
| `session/list` | unary | `_request:{cursor?}` | 列出所有可见会话（不唤醒 agent） |
| `session/create` | unary | `request:{workspaceId? , cwd?, sessionId?, agentPreset?}` | 新建会话，返回会话 id |
| `session/page` | unary | `request:{address, throughSeq?, beforeSeq?, maxMessages?, turnWindow?}` | 冷启动读历史页（向前翻） |
| `session/follow` | **stream** | `request:{address, activate?, assistantStream?, maxMessages?, turnWindow?}` | 实时跟随一条会话 |
| `session/prompt` | unary | `request:{requestId, sessionId, mode:"queue"\|"steer", content[], clientTimeZone?}` | 发一句话（或排队/插话） |
| `session/cancel` | unary | `request:{sessionId}` | 中止当前回合 |
| `session/rename` | unary | `request:{sessionId, title}` | 改标题 |
| `session/modelCatalog` | unary | — | 可选模型列表 |
| `session/selectModel` | unary | `request:{sessionId, provider, model, reasoningEffort?}` | 给会话选模型 |
| `session/projections` | unary | `request:{sessionId}` | 读投影（模型选择、用量、队列等） |
| `session/attachment` | unary | `request:{sessionId, …}` | 取附件图片 |

`address` 有两种：

```jsonc
{ "kind":"session",   "sessionId":"…" }
{ "kind":"subagent",  "parentSessionId":"…", "childSessionId":"…", "mode":"one-shot|continuable|unknown" }
```

`content` 每项：

```jsonc
{ "type":"text",  "text":"…" }
{ "type":"image", "mediaType":"image/png|jpeg|webp|gif", "data":"<base64>", "name":"…" }
{ "type":"file",  "receiptId":"…" }
```

---

## 3. `session/follow` 的三种帧

`open` 之后 item 的 `value` 只可能是这三类：

### 3.1 开场快照（第一帧，必有）

```jsonc
{ "type":"snapshot",
  "header":       { … },
  "cursor":       72,                       // 本次覆盖到的最后 seq
  "records":      [ { "type":"event", "event": { … } } ],
  "hasMore":      true,                     // 更早的历史要用 session/page 往前翻
  "projections":  { … },
  "assistantStream": { "revision": 3, "activeAttempt": { … } }   // 只在 assistantStream:true 时
}
```

### 3.2 稳定事件

```jsonc
{ "type":"event", "event": { "type":"turn/start", "seq":73, "time":1794662436148, "data":{ … }, "surfaceOp": … } }
```
`seq` 单调；`time` 是**毫秒**。`surfaceOp` 非 `"append"` 时表示这是对历史的改写（裁剪/替换），UI 应忽略而不是追加。

### 3.3 助手直播帧（`assistantStream:true` 才有）

```jsonc
{ "type":"assistant-stream", "frame": { "type":"start", "attemptId":"…", "revision":3, "turn":1, "step":1, "startedAfterSeq":72 } }
{ "type":"assistant-stream", "frame": { "type":"chunk", "attemptId":"…", "revision":3, "index":0, "time":…, "chunk": { … } } }
{ "type":"assistant-stream", "frame": { "type":"end",   "attemptId":"…", "revision":3, "index":9,
    "outcome": { "kind":"committed", "eventType":"assistant/message", "seq":80 } } }
```

`chunk` 是**模型流的原始增量**（provider delta）。`end.outcome.kind`：
- `committed` → 随后会来一条 `assistant/message`，以那条为准（权威）；
- `abandoned` → 这次尝试作废，把已经画出来的直播文本丢掉。

实现建议：直播帧只用来**先画**，`assistant/message` 到了就整体替换。这样 provider 增量形状变了也不会画错。

---

## 4. 事件表（稳定事件，`data` 的形状）

来源：fish-pocket `Timeline.swift` 的解码分支 + `TimelineFixture.swift` 的真实样例。

| `type` | `data` 关键字段 | 用途 |
|---|---|---|
| `user/message` | `content:[{type:"text",text}\|{type:"image",attachment}\|{type:"file",attachment}]`, `source:{kind}`, `id?` | 用户消息。`source.kind` 可能是 `user` / `compact-checkpoint` / `user-question-reply` … |
| `turn/start` | `turn` | 回合开始，置 running |
| `step/start` `step/end` | `step`, `turn` | 步边界 |
| `assistant/message` | `turn`, `step`, `message:{id, role:"assistant", content:[…], source:{provider,model}}`, `usage:{inputTokens,outputTokens,cacheReadTokens,cacheWriteTokens,reasoningTokens,totalTokens}` | **权威**的助手消息 |
| `tool/result` | `turn`, `step`, `message:{toolCallId, source:{kind:"tool",callId}, content:[{type:"text",text}], isError}`, `meta?`, `error?` | 工具结果，按 `callId` 配对 |
| `tool/ptc-dispatch-start` / `tool/ptc-dispatch` | `rootCallId`, `parentCallId`, `subCallId`, `name`, `arguments`, `content`, `meta`, `isError` | `run_code` 里的子工具调用 |
| `turn/end` | `turn`, `reason:{kind:"completed"\|"max-tokens"\|"error"\|"aborted"…, error?:{code,message}}` | 回合结束，拿失败原因 |
| `session/title` | `title` | 自动标题 |
| `llm/retry` | `retryId`, `turn`, `step`, `retry`, `maxRetries`, `delayMs`, `failure:{code,message}` | 重试提示条 |
| `command/run` / `command/done` | `commandId`, `name` / 结果 | 斜杠命令 |
| `compaction/summary` / `compaction/end` | `compactionId`, `summary`, `shadowedSeqs`, `shadowedTokenCount` | 上下文压缩卡 |
| `todo/write` | `todos:[{content,status}]` | 待办卡片 |
| `deliverables/presented` | `turn`, `files:[{path,description}]` | 产物卡片 |
| `agent/inbox/spliced` | `target:"next-turn"\|"next-step"` | 队列变化 |

### `assistant/message.content` 的每个块

```jsonc
{ "type":"reasoning", "text":"…" }                                        // 思考
{ "type":"text",      "text":"…" }                                        // 正文
{ "type":"tool-call", "id":"call_1", "name":"bash", "arguments":"{\"command\":\"ls\"}" }  // arguments 是 JSON 字符串！
```

### `tool/result.meta` 的常见形状（决定工具卡怎么画）

| 工具 | `meta` |
|---|---|
| `read` | `{path, offset, totalLines, lang, lines:[{number,text}]}` |
| `edit` | `{path, diffs:[{path, oldText, newText}]}` |
| `write` | `{operation:"create"\|"update", path, diffs}` |
| `grep` | `{shape:"matches", truncated, total, files:[{path, matches:[{lineNumber,line}]}]}` |
| `glob` | `{shape:"paths", truncated, total, paths:[…]}` |
| `bash` | `{cwd}`（输出在 content 文本里，含 `[exit code: N]`） |
| `web_search` | `{truncated, answer, sources:[{url,title,snippet,publishedAt}]}` |
| `web_fetch` | `{url, statusCode, truncated}` |

---

## 5. 一条完整时序（从冷启动到回答）

```
POST session/list                       → 会话行
（用户点进某会话）
WS open session/follow
  ← snapshot{records:[…], cursor:72, hasMore:true}     ← 先渲染历史
  （往上翻）
POST session/page{beforeSeq:…}          → {records, hasMore}
POST session/prompt{requestId, sessionId, content:[text]}   → 受理
  ← event user/message{seq:73}
  ← event turn/start{data:{turn:1}}
  ← assistant-stream frame start / chunk … chunk / end(committed)
  ← event assistant/message{message:{content:[reasoning, tool-call]}}
  ← event tool/result{message:{toolCallId, content:[text]}}
  ← event assistant/message{message:{content:[text]}}
  ← event turn/end{reason:{kind:"completed"}}
```

中止：`POST session/cancel{requestId:{sessionId}}`，随后会收到 `turn/end{reason.kind:"aborted"}`。

---

## 6. 用户提问（Agent 停下来问你）

模型调用 `ask_user_question` 时，`assistant/message` 里会出现一个普通的 `tool-call` 块，
只是它在等到答复之前**没有** `tool/result`。参数形状：

```jsonc
{ "questions": [
    { "id": "q1", "question": "用哪个方案？", "header": "方案",
      "options": [ { "label": "A", "description": "…" }, { "label": "B" } ],
      "multi_select": false, "allows_custom": true }
] }
```

答复走两个端点（来自 `@deepseek-ai/dsh-user-questions`）：

| 方法 | mode | 参数 | 返回 |
|---|---|---|---|
| `userQuestions/answer` | unary | `{agentId, callId, answer:{answers:[{id, selected:[label], custom?}]}}` | `boolean`：问题是否仍在等待（真正的记录是随后那条 `user/reply` 消息与 `tool/result`） |
| `userQuestions/attachWait` | **stream** | `{agentId, callId}` | `{remainingMs}`，限时提问的倒计时；关流即释放占用 |

要点：
- `agentId` 传**会话 id**，`callId` 传那个 `ask_user_question` 工具调用的 id（这是上架客户端的实际用法）。
- 答复之后不要自己把卡片抹掉：等 `tool/result{message.toolCallId == callId}`，那是权威的关闭信号。
- 卡片关闭前不要再让用户发普通消息，否则会话顺序会乱。

## 7. 本仓库的对应实现

| 协议部分 | 文件 |
|---|---|
| 信封 + 鉴权 + unary | `Sources/DshKit/EngineClient.swift` |
| WS 多路复用 | `Sources/DshKit/StreamMux.swift` |
| 三种帧的解码 | `Sources/DshKit/SessionEvent.swift` |
| 上面 11 个方法 | `Sources/DshKit/DshEngine.swift` |
| 事件 → UI 模型 | `Sources/DshKit/ChatProjection.swift` |
| 提问与答复 | `Sources/DshKit/UserQuestion.swift`、`DshEngine.answer(…)`、`DshUI/QuestionCardView.swift` |
| 探针对照工具 | `tools/probe.mjs`（`node tools/probe.mjs --host … --token …`） |
