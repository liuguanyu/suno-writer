# 中断与未知提交恢复

在任务中断、超时、进程退出、部分专辑失败，或点击 Create 后未获得可靠结果时读取。恢复的首要目标是避免重复消耗 credits。

## 状态分类

1. **已知 batch/clip ID**：可核对生成状态、重新下载音频，不需要再次 Create。
2. **尚未点击 Create**：不存在提交，可在重新 doctor 和重新确认后开始。
3. **已点击 Create，但没有可靠响应或结果**：标记 `unknown_submission_state`，不能推断成功或失败。
4. **专辑部分完成**：只以 album manifest 中逐曲状态为准，首个失败/未知曲目之后不得自动继续。

不要仅凭进程退出码、响应超时、页面仍显示表单或用户未看到新歌，就断言没有消耗 credits。

## 已知批次恢复

从已有 manifest 读取 batch 目录、batch ID、clip ID 与下载状态。CLI 已不提供 `pnpm resume`（旧的 CLI 轮询 + WAV 转换 + CDN 下载链路已废弃，且存在命令行暴露认证信息的安全隐患）。

MCP 路径（manifest `suno.channel == "mcp"`）的生成状态核对用 `audio-retrieve`（按 clip ID）或 `audio-wait`（批量 ids），不需要浏览器；下载仍按 `download-workflow.md` 在浏览器重走外部下载器流程。

恢复下载：对每个尚未 `downloaded` 的 track，按 `download-workflow.md` 在浏览器重新走一遍「Suno 取分享链接 → download.ai-suno.com 解析 → 下载 → 回写 manifest」流程。已 `downloaded` 且文件存在、大于 0 的 track 不重复下载。

不得根据标题、时间戳或 URL 重新拼接 ID；不得把另一个批次的 ID 写入当前 manifest。不读取、传递或持久化任何 Suno 认证信息。

## 未知状态处理

遇到 `unknown_submission_state`：

1. 立即停止自动重试和剩余专辑提交。
2. 保留现有 manifest、输出目录和可核验证据，不覆盖为 pending 或 failed。
3. 使用可靠通道核对本次提交对应的 clip 是否已生成：MCP 路径用 `audio-retrieve`/用户 suno.com 曲库核对；浏览器路径按 `browser-adapter.md` 在 Suno 页面核对。核对时优先依赖稳定 ID，标题、创建时间和 UI 可作为证据，但在不能唯一对应时仍保持未知。
4. 只有核对证明未创建，且提交闸门重新通过（浏览器路径：doctor `safeToSubmit=true`；MCP 路径：`suno: connected`），并由用户再次明确授权 credits 后，才允许重试。MCP 路径重试必须复用原 `idempotency_key`，避免重复扣费。
5. 若核对证明已创建，将实际 batch/clip ID 持久化后转为已知批次恢复（按 `download-workflow.md` 核对状态与下载），不能再次 Create。

## 专辑恢复

- 逐曲读取 album manifest，不从源 Markdown 重新推导已经提交的 batch ID。
- 已完成曲目不重复提交。
- 有已知 ID 的未完成曲目先恢复至终态。
- 存在未知曲目时停在该曲目，不自动从下一首继续。
- 要继续尚未提交的曲目，必须先消除所有更早曲目的未知状态，再重新 doctor，并让用户明确确认剩余提交数量。

## 向用户报告

报告应区分“确认已创建”“确认未创建”“状态未知”，列出对应 manifest/曲目和下一步。没有证据时不要声称 credits 为 0，也不要用安慰性措辞掩盖未知状态。
