# Suno 官方 MCP 提交工作流（首选路径）

当运行环境存在已连接的 Suno 官方 MCP（`pi mcp list` 显示 `suno: connected`）时，提交、跟踪全部走 MCP 工具，**不开浏览器**。仅当 MCP 不可用（未连接、未登录、工具调用失败）时才降级到 `submission-workflow.md` 的浏览器流程。

## 前置条件

1. 项目根目录 `.pi/mcp.json` 已配置 suno server（本仓库已内置）。
2. OAuth 已登录：`pi mcp list` 显示 `suno: connected, 63 tools`。显示 `needs sign-in` 时执行：

```bash
bash scripts/suno-proxy.sh pi mcp login suno
```

该命令会打开浏览器授权页（ShadowsocksX-NG 需处于**全局模式**，PAC 模式下浏览器可能打不开授权页），用户在浏览器完成 Suno 登录后回调自动完成。token 由 pi 存储在 `~/.pi/agent/mcp-auth.json` 并自动刷新，**skill 不读取、不展示、不持久化该 token**。

3. Markdown 已通过 `pnpm validate` / `pnpm validate:album`。
4. 用户已明确授权本次 credits 消耗：单曲一次 `audio-create`（每次调用生成 2 首歌），或专辑逐曲的确切次数。

## 网络与代理

Suno API 需要外网。代理由 `scripts/suno-proxy.sh` 精准注入：

- 脚本自动检测 ShadowsocksX-NG 的 privoxy(1087)/ss-local(1086)；未就绪时明确报错退出（exit 3），提示用户打开 ShadowsocksX-NG。
- `NO_PROXY` 排除内网域名（`.qihoo.net` 等），只有 suno.com 走代理。
- 浏览器授权页要求 ShadowsocksX-NG 为**全局模式**（PAC 模式曾导致授权页被拦）。

pi 会话内的 MCP 连接继承启动时的代理环境。若会话启动时代理未开导致 suno 连接失败，打开 ShadowsocksX-NG（全局模式）后在会话中重连，或重启会话。

## MCP 工具映射

| 动作 | 工具 | 说明 |
|---|---|---|
| 提交生成 | `audio-create` | Custom 模式：`lyrics` + `style` + `title`；每次调用生成 2 首歌，消耗 credits |
| 等待生成 | `audio-wait` | 传 `ids`（本次返回的全部 clip ID），约 50 秒一轮；仍 pending 就再调一次 |
| 核对状态 | `audio-retrieve` | 按 clip ID 查 `status`；`streaming` 即可播放，`complete` 为完成 |
| **听辨验收** | `audio-listen` / `audio-listen-wait` | 让 Suno 音乐代理真实听歌并回答（是否有人声、乐器、旋律突出度、鼓点轻重、hook 形态、情绪）。实测**不消耗 credits**，是无人声/质量验收的首选手段 |
| 查积分 | `account-usage` | 只读，不消耗 |

**禁止使用 `audio-download`**：它会消耗下载积分并扣减下载次数。音频下载一律走 `download-workflow.md` 的外部下载器（不消耗积分）。

## 无 harness 原生工具时的直连调用

若当前会话的 codemode/MCP 网关未加载项目级 suno server（常见于 server 是在会话启动后才配置的），可用 `scripts/suno-call.sh` 直连同一官方端点：

```bash
bash scripts/suno-call.sh account-usage '{}'
bash scripts/suno-call.sh audio-create "$(cat args.json)"
```

该脚本：读 pi 的 `~/.pi/agent/mcp-auth.json` 取 token；过期时用 `refresh_token` 自动续期并**回写同一文件**（与 pi 共享凭证）；通过 `scripts/suno-proxy.sh` 同款的 privoxy 代理访问。它仍然只是官方 MCP 协议的薄封装，不绕过授权与计费。

## 提交流程

### 1. 闸门确认

- `pnpm validate <song.md>` 通过。
- `audio-create` 的调用次数与用户授权一致（单曲 1 次；专辑 = 曲目数，逐曲执行）。
- 不存在未核对的 `unknown_submission_state`。

### 2. 调用 audio-create（Custom 模式）

每次提交必须生成新的 `idempotency_key`（如 `suno-<批次slug>-<曲目序号>-<随机后缀>`）；**仅在超时或错误后重试同一次提交时复用同一个 key**，避免重复扣费生成第二组。

```jsonc
{
  "idempotency_key": "<本次调用的唯一 key>",
  "lyrics": "<song.md 的「歌词」部分，含技术标签，≤5000 字符>",
  "style": "<song.md 的「Style」部分，英文，≤1000 字符>",
  "title": "<song.md 的「歌名」>"
}
```

约束：

- `description` 与 `lyrics`/`style` 互斥：本 skill 永远用 Custom 模式（自有歌词），**不传 `description`**。
- 不主动传 `controls`（需要 plan 的 advanced-controls 权限，403 即停）。
- 响应中的 clip ID 是后续所有操作的事实源；记录真实 ID，不猜测。

### 2.1 纯器乐（要求完全无人声）

**不要用 `instrumental: true`**：Suno 的器乐模式会较大程度忽略歌词区的结构标签，导致 verse/chorus/bridge 失控。本 skill 采用「非器乐模式 + 纯标签歌词」方案：

- `lyrics` 只放**结构标签 + 器乐编配描述**，一行可唱音节都不写（禁止 `La—`、`ooh—`、`Ding—` 这类无字人声拟声，那也是人声）；
- `style` 明确写 `fully instrumental with no vocals and no singing`；
- 不要指望 `negative_style`：**Free plan 不支持**，传了会返回 `feature_not_on_plan`（"its voice, sliders, excluded styles or Max Mode"）；
- 旋律钩子必须由乐器承担（如 `dizi and soft synth lead in unison`、`layered guzheng arpeggios`）；
- 提交后用 `audio-listen` 问 "Are there any vocals or singing?" 验证 `has_vocals: false` —— 这是唯一可信的无人声验收，不要凭猜测。

实测（2026-12-11，v6-mini / Free plan）：两首歌均 `has_vocals: false`，且 download.ai-suno.com 解析卡片也标注「纯音乐」。

### 3. 等待与核对

1. 用返回的全部 `clip_ids` 调一次 `audio-wait`（`ids` 数组，≤12 个）。
2. 约 50 秒仍 pending 则再次 `audio-wait`；或改用 `audio-retrieve` 逐 clip 核对。
3. `status` 到 `complete`（或 `streaming` 且用户只需试听）后记录每个 clip 的 ID 与 `song_url`。
4. 任一 clip `error`：停止专辑剩余曲目，报告失败原因，不自动重试。

### 4. 持久化

与浏览器流程相同的批次目录结构：

```
outputs/<timestamp>-<slug>/
  song.md
  manifest.json
```

manifest 的 `suno` 段写入 `channel: "mcp"`、clipIds；`tracks` 状态机与浏览器流程一致（`pending → complete → downloaded`）。**manifest 不写入任何 token、认证头或个人信息。**

### 5. 下载音频（外部下载器，不变）

生成完成后按 `download-workflow.md` 执行。此路径不消耗积分。

**无需浏览器访问 suno**：download.ai-suno.com 接受 `https://suno.com/song/<clipId>` 页面链接并在**服务端**解析，因此不需要登录态、不需要打开 Suno 页面取分享链接，也不依赖系统代理（该站点直连可达）。仅当解析失败时才回退到 Share → Copy link 的分享链接。

### 6. 听辨验收

用户要求评估质量、或需要确认无人声时，用 `audio-listen` + `audio-listen-wait`。建议让它返回 JSON，字段固定便于比对，例如：

```
Are there any vocals or singing? Answer yes or no. Then judge: is the lead melody
prominent and catchy? Are the drums and electronic elements light or heavy?
Answer in JSON with fields has_vocals, melody_prominence (1-5), drums_weight (1-5),
hook_description, mood.
```

改版对比（例如"旋律更突出、鼓更轻、减少高级和弦"）时，用同一组问题分别问 v1 与新版本，把分数与描述并列汇报，比主观描述更可信。

### 7. 交付到网盘（可选，用户要求时）

用户要求上传时用 `dupan` CLI（需已 `dupan login`）：

```bash
dupan up <本地文件...> /目标目录/     # 多个文件时最后一个参数视为云端目录
dupan ls /目标目录/                  # 上传后核验大小
```

上传前先 `dupan ls` 检查目标目录是否存在同名文件；`mkdir` 只能在根目录建一级目录。

## 失败与降级

- **401 / `sign in to Suno to use this server`**：token 过期。pi 会话内会自动刷新；`scripts/suno-call.sh` 也会自动刷新。若刷新返回 `invalid_client`，是因为 refresh 请求缺 `client_id` —— 必须从 access token 的 JWT payload 里取 `client_id`（形如 `https://pi.dev/oauth/<id>/client.json`）一并提交；同时要用浏览器 UA，否则 Cloudflare 返回 `error code: 1010`。仍失败则重新 `bash scripts/suno-proxy.sh pi mcp login suno`。
- **403（权限/plan 不足）**：报告具体错误（如 controls 需要 advanced-controls，`negative_style` 需要付费 plan），不绕过。
- **超时/结果不明**：复用同一 `idempotency_key` 重试一次；仍不明则标记 `unknown_submission_state`，用 `audio-retrieve` 或让用户在 suno.com 曲库核对，**不得当作未消耗 credits**。
- **MCP 整体不可用**：明确告知用户后降级到 `submission-workflow.md` 浏览器流程（此时必须重新走 doctor 闸门与浏览器确认）。

## 专辑

与单曲相同，但逐曲执行第 2-5 步：每曲一次 `audio-create`（各自独立 `idempotency_key`），完成并记录 manifest 后再进入下一曲。任一曲失败立即停止。交付前向用户报告每曲的 clip ID 与状态。

## 实测参考（2026-12-11，Free plan / v6-mini）

- `account-usage`：`credits_remaining` 600 起；一次 `audio-create`（2 首）扣 10；`download_credits_remaining` 7 未变动（未用 `audio-download`）。
- 时长：同一 prompt 两次生成分别 197.5s / 209.3s，说明时长不可精确控制。
- `negative_style` 在 Free plan 报 `feature_not_on_plan`。
- `audio-listen` 返回 `has_vocals`、`melody_prominence`、`drums_weight` 等，实测可用于版本对比且未见扣费。
- 下载的 M4A 是 **Opus-in-MP4**：macOS `afinfo` 显示的 duration 为 0（不支持该组合），需用 packet 数校验完整性（Opus 20ms/包，即 `packets × 0.02 = 秒`）。播放需 VLC/IINA/Chrome；如需通用兼容可让下载器改导 MP3。