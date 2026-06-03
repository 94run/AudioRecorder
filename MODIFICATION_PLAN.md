# AudioRecorder 修改方案

## 问题清单

| 序号 | 问题 | 严重程度 | 涉及文件 |
|---|---|---|---|
| 1 | 没有沉浸式状态栏和底栏 | 高 | `EntryAbility.ets` |
| 2 | 录音列表中的录音无法播放 | 高 | `RecordingDetail.ets`, `AudioManager.ets`(新建) |
| 3 | 录音列表左滑收听icon背景色应为绿色 | 中 | `RecordingList.ets`, `RecordingListContent.ets` |

---

## 问题分析与修改方案

### 1. 沉浸式状态栏和底栏

**问题分析**：EntryAbility 中未设置窗口全屏布局，状态栏和导航栏使用系统默认样式，与应用深色背景不协调。

**技术方案**：在 `onWindowStageCreate` 中调用窗口全屏 API。

**核心 API**（参考官方文档）：
- `window.WindowStage.getMainWindowSync()` — 获取主窗口实例
- `Window.setWindowLayoutFullScreen(true)` — 设置窗口布局全屏，内容延伸到状态栏/导航栏区域
- `Window.setWindowSystemBarProperties()` — 设置系统栏属性（背景色、文字颜色）

**官方文档**：[开发应用沉浸式效果](https://developer.huawei.com/consumer/cn/doc/harmonyos-guides-V14/arkts-develop-apply-immersive-effects-V14)

**修改文件**：
- [EntryAbility.ets](entry/src/main/ets/entryability/EntryAbility.ets) — 添加沉浸式窗口配置

---

### 2. 录音播放功能

**问题分析**：`RecordingDetail.ets` 中 `onPlay()` 方法仅切换了 `isPlaying` 状态布尔值，但未实际调用音频播放 API。

**技术方案**：使用 `media.AVPlayer` 播放本地 WAV 文件。

**核心 API**（参考官方文档）：
- `media.createAVPlayer()` — 创建 AVPlayer 实例
- `avPlayer.url = filePath` — 设置本地文件路径（应用沙箱路径）
- `avPlayer.on('stateChange')` — 监听状态变化驱动播放流程
- `avPlayer.prepare()` — 准备播放
- `avPlayer.play()` / `avPlayer.pause()` — 播放/暂停
- `avPlayer.stop()` / `avPlayer.release()` — 停止/释放资源

**播放状态机**：`idle → initialized → prepared → playing ↔ paused → completed`

**官方文档**：[使用AVPlayer播放音频(ArkTS)](https://device.harmonyos.com/cn/docs/apiref/harmonyos-guides/using-avplayer-for-playback)

**修改文件**：
- [AudioManager.ets](entry/src/main/ets/utils/AudioManager.ets) — **新建**，封装 AVPlayer 播放逻辑
- [RecordingDetail.ets](entry/src/main/ets/pages/RecordingDetail.ets) — 接入 AudioManager 实现实际播放

---

### 3. 左滑收听按钮背景色

**问题分析**：`swipeActionEnd` 中"收听"按钮使用 `$r('app.color.primary_color')`（红色 #E53935），应改为 `$r('app.color.play_green')`（绿色 #43A047）。

**修改文件**：
- [RecordingList.ets](entry/src/main/ets/pages/RecordingList.ets) — 修改收听按钮颜色
- [RecordingListContent.ets](entry/src/main/ets/pages/RecordingListContent.ets) — 同步修改

---

## 修改清单

| 序号 | 操作 | 文件 | 修改内容 |
|---|---|---|---|
| 1 | 修改 | `entry/src/main/ets/entryability/EntryAbility.ets` | 添加 `setWindowLayoutFullScreen` + `setWindowSystemBarProperties` |
| 2 | 新建 | `entry/src/main/ets/utils/AudioManager.ets` | 封装 AVPlayer 播放/暂停/停止/释放 |
| 3 | 修改 | `entry/src/main/ets/pages/RecordingDetail.ets` | 接入 AudioManager 实现播放功能 |
| 4 | 修改 | `entry/src/main/ets/pages/RecordingList.ets` | 收听按钮颜色改为绿色 |
| 5 | 修改 | `entry/src/main/ets/pages/RecordingListContent.ets` | 收听按钮颜色改为绿色 |
