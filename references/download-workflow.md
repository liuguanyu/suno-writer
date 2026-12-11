# 音频下载工作流（外部下载器）

歌曲生成完成后，音频一律通过外部下载器 https://download.ai-suno.com/ 获取；不再使用 Suno 页面内的 Download / WAV 转换链路，**也不使用 Suno 官方 MCP 的 `audio-download` 工具（它消耗下载积分并扣减下载次数）**。

## 范围与默认值

- 格式：M4A、MP3、WAV 三选一。
- 默认下载 **M4A**（原声，极速直下）。只有用户明确要求 MP3 或 WAV 时才改选对应格式。
- 每个 clip 单独走一遍完整流程（取链接 → 解析 → 下载），不批量混贴。
- 下载不消耗 Suno credits，也不扣下载次数；首选路径不需要 Suno 登录态。

## 流程

### 1. 取得歌曲链接（二选一）

**首选（无需登录、无需浏览器访问 Suno）**：直接使用 `https://suno.com/song/<clipId>`。download.ai-suno.com 会在**服务端**解析该链接，因此不需要 Suno 登录态，也不依赖系统代理（该站点直连可达）。clipId 来自 manifest，不得猜测或拼接。

**回退（仅当上面解析失败）**：在浏览器打开 `https://suno.com/song/<clipId>`（需登录态），点 **Share** → **Copy link**，取回 `https://suno.com/s/<code>` 短链接。若跳转登录页，提示用户手动登录。

### 2. 在 download.ai-suno.com 解析

1. 打开 `https://download.ai-suno.com/`（每个 clip 都重新打开或点击"清空"后重新粘贴，避免残留上一首）。
2. 在占位为「粘贴歌曲 ID、suno.com/song/... 或歌单链接」的文本框粘贴链接（可用"粘贴"按钮从剪贴板填充）。
3. 点击 **解析歌曲**。
4. 等待解析完成：页面出现「已提取歌曲 ID，解析完成。」文案，歌曲卡片标题与 **✓ 已解析** 标记同时出现。
5. 核对卡片标题与 manifest 中的歌曲标题一致；不一致时停止并报告，不继续下载。
6. 顺带记录卡片上的元信息：时长与**「纯音乐」标记**（它是无人声验收的第二个独立证据，可与 `audio-listen` 互相印证）。

### 3. 下载

1. 默认点击 **M4A** 按钮（按钮文案「M4A 原声 / 极速直下」）；用户指定时改点 **MP3**（320K，本地转码）或 **WAV**（PCM 无损，本地转码）。
2. 捕获下载事件。文件名形如 `"<歌曲名>.m4a"` / `"<歌曲名>.mp3"` / `"<歌曲名>.wav"`，URL 为 `blob:https://download.ai-suno.com/...`，由页面本地生成。
3. 把下载文件保存到批次目录 `outputs/<批次目录>/`，文件名保持「歌曲名.扩展名」；同一首两个 clip 的歌曲名可能完全相同，必须按 clip 顺序重命名（如 `01-<歌曲名>.m4a`、`02-<歌曲名>.m4a`）或写入不同子目录，避免互相覆盖。

### 4. 回写 manifest

每个 clip 下载成功后，把对应 track 更新为：

```json
{ "index": 1, "clipId": "<clip-1>", "status": "downloaded", "file": "01-<歌曲名>.m4a", "format": "m4a", "url": "https://suno.com/song/<clip-1>", "sha256": "<文件 sha256>" }
```

全部完成且无警告时，把 manifest 的 `status` 更新为 `completed` 并写入 `completedAt`。

## 成功判据

- 解析成功：「✓ 已解析」标记 + 卡片标题与 manifest 标题一致。
- 下载成功：捕获到下载事件且落盘文件存在、大小大于 0。**下载按钮没有持久的"已下载"状态，不得用按钮 UI 状态判断成功**，必须以下载事件 + 文件校验为准。
- 完整性校验：用 Opus packet 数反算时长（`packets × 0.02 = 秒`）并与 manifest 的 `durationSeconds` 比对（实测完全吻合）。Suno 的 M4A 是 **Opus-in-MP4**，macOS `afinfo` 读出的 duration 恒为 0，不能据此判断文件损坏。

## 交付到网盘（可选）

用户要求时用 `dupan` CLI 上传：

```bash
dupan up <文件...> /音乐/suno/<专辑>/     # 最后一个参数非本地路径时视为云端目录
dupan ls /音乐/suno/<专辑>/             # 上传后核验大小与本地一致
```

上传前先 `dupan ls` 确认无同名覆盖；`dupan mkdir` 只能在根目录建一级目录。

## 失败与边界

- 解析报错（未找到歌曲/解析失败）：可能是歌曲私有、未发布、链接失效或 ID 错误。不自动重试，报告用户；可让用户在 Suno 确认该 clip 可见性后重试一次。
- 解析超时：等待至多 60 秒；超时后刷新一次页面重试一次，仍失败则停止并报告。
- 下载中 MP3/WAV 为浏览器本地转码（实测约 2~25 秒），保持页面打开；转码完成前不要关闭或刷新页面。
- 批量下载时任一 clip 失败：停止剩余下载，已下载的部分保留并回写 manifest，转入 `recovery-workflow.md`。
- 不读取、记录或持久化 Suno 的 `Authorization`、Cookie、browser token、device ID；只使用页面 UI 交互。

## 实测参考

### 2026-12-08（公开歌曲）

示例歌曲 `suno.com/song/250539ae-7d60-4cc3-bd96-f712001a3602`（公开歌曲，1 分 17 秒）：

- Share → Copy link 生成 `https://suno.com/s/...` 短链接，下载器解析成功。
- M4A 原声直下约 1 秒；WAV 本地转码约 2 秒；MP3 320K 本地转码约 21 秒。
- 下载文件名 `<歌曲名>.m4a` 等，blob URL，本地生成，无服务端中转。

### 2026-12-11（自己生成的歌曲，无需登录）

用 `https://suno.com/song/<clipId>` 直接解析自己的未分享作品成功，共四首：

- 不需要打开 Suno 页面、不需要登录态、不需要系统代理；站点直连可达。
- 卡片同时给出时长与「纯音乐」标记，可与 `audio-listen` 互相印证无人声。
- 下载后 M4A 为 Opus-in-MP4；用 packet 数反算时长与 MCP 返回的 `durationSeconds` 完全吻合（197.5s / 209.3s / 186.7s / 180.0s）。
- `dupan up` 上传百度网盘：四首一次传入多文件 + 云盘目录，云端 `ls` 核验大小一致。
