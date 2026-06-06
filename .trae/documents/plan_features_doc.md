# 录音机应用功能介绍文档（第一期 5/11）— 编写计划

## 1. Summary

为 AudioRecorder（鸿蒙 Watch5 录音机）编写一份**产品功能介绍** md 文档，作为对外/对内的功能说明材料。本期先覆盖用户提供的 **5 张演示图**对应的核心功能，后续拿到剩下 6 张图后再追加章节；为了后续无缝衔接，文档结构会按"功能"维度组织，**每一节只对应一个图**，未来直接 append 即可。

- 输出文件：`d:\projects\AudioRecorder\FEATURES.md`（与 `DEVELOPMENT_DOC.md`、`设计规范文档.md` 同级）
- 章节粒度：每个功能一节，标题、图占位、卖点描述、关键交互/技术亮点、对应源文件位置
- 图引用方式：使用相对路径占位 `![xxx](images/xxx.png)`，用户把图放到 `d:\projects\AudioRecorder\images\` 后即可直接预览

---

## 2. Current State Analysis

### 2.1 已有的相关文档

- `d:\projects\AudioRecorder\DEVELOPMENT_DOC.md` — 偏开发视角（页面清单、API、状态管理、测试）
- `d:\projects\AudioRecorder\设计规范文档.md` — 偏 UI 设计规范（颜色、字号、组件尺寸）
- `d:\projects\AudioRecorder\项目结构报告.md` — 架构报告（已机器生成 JSON）
- `d:\projects\AudioRecorder\BUG_FIX_TODO.md` / `MODIFICATION_PLAN.md` — 任务类文档

**没有面向产品/用户的功能介绍文档**，本计划正好补齐这一块。

### 2.2 本期 5 张图对应的功能（已逐一对照源码确认）

| 图序 | 演示界面 | 实际功能 | 关键源文件 |
| --- | --- | --- | --- |
| 图 1 | 主界面：红色大圆麦克风 + "点击开始录音" | **一键录音入口**：点击大按钮 → 权限检查 → 跳转录音页 → 自动开始录音 | `pages/MainPage.ets`、`components/MicrophoneButton.ets`、`utils/AudioRecorderManager.ets` |
| 图 2 | 录音列表：圆形列表项，含名称/日期/时长 | **录音文件管理**：`ArcList` 弧形列表 + 列表项，持久化用 Preferences | `pages/MainPage.ets`（Swiper 第二页）、`components/RecordingListCore.ets`、`components/RecordingItem.ets`、`utils/PreferencesManager.ets` |
| 图 3 | 列表项左滑：绿色"分享" + 红色"删除" | **滑动快捷操作**：`swipeAction` 端部操作区，绿色为分享（手表→手机），红色为删除 | `components/RecordingListCore.ets`（`swipeActionEnd`） |
| 图 4 | 扫码传输：手表展示二维码 | **跨设备传输**：手表端启动局域网 HTTP 服务，生成二维码供手机扫码下载录音 | `pages/QrCodeShare.ets`、`components/QrCodeDialog.ets`、`utils/TransferManager.ets` |
| 图 5 | 扫码传输 - 下载中：环形进度 + 百分比 | **实时传输反馈**：圆形 `Progress` + 状态机（WAITING/TRANSFERRING/SUCCESS/FAILED/TIMEOUT），TCP 内核反压控制进度准确性 | `components/QrCodeDialog.ets`（`ProgressRingView`）、`utils/TransferManager.ets`（分块传输/预热包/探测包） |

### 2.3 关键代码事实（用于写文档时的"亮点"提炼，不写实现细节）

- **录音格式**：AAC 编码 + M4A 容器（`avProfile` + `avConfig`），采样率 48kHz、码率 112kbps，单声道
- **后台录音**：`backgroundTaskManager` 长时任务 + `ohos.permission.KEEP_BACKGROUND_RUNNING`，避免息屏中断
- **列表渲染**：手表使用 `ArcList/ArcListItem`（API 18+，适配圆形屏幕），手机/平板使用普通 `List`
- **滑动操作**：`swipeAction({ end })`，手表端右侧圆角 65 配合 `clip` 实现环形裁剪
- **二维码传输**：手表端启动 TCP HTTP 服务（端口 8080），浏览器直接 `GET /download` 下载，文件名 RFC 5987 编码
- **进度准确性**：`sendBufferSize=16KB` + `TCPNoDelay=true` + 预热包(4KB) + 探测包(16KB) 三段式把"手表推得太快"问题彻底解决
- **状态机**：`IDLE/STARTING/WAITING/TRANSFERRING/SUCCESS/FAILED/TIMEOUT`，不同状态自动控制屏幕常亮

---

## 3. Proposed Changes

### 3.1 新增文件

#### `d:\projects\AudioRecorder\FEATURES.md`

按产品功能维度组织，**结构骨架**如下（执行时填具体内容）：

```markdown
# AudioRecorder 录音机 · 功能介绍

> 面向 HUAWEI WATCH 5（HarmonyOS 6.1 / API 23）的智能录音应用  
> 本文为产品功能介绍文档，后续章节会随版本迭代持续更新。

## 目录

1. [一键录音](#1-一键录音)
2. [录音文件管理](#2-录音文件管理)
3. [滑动快捷操作](#3-滑动快捷操作)
4. [跨设备传输（手表 → 手机）](#4-跨设备传输手表--手机)
5. [实时传输反馈](#5-实时传输反馈)

---

## 1. 一键录音

![一键录音主界面](images/01_main_tap_to_record.png)

**功能描述**
- 主界面采用醒目的 96vp 红色大圆按钮 + 麦克风图标，圆形屏幕黄金占比
- 副标题"点击开始录音"明确引导
- 点击按钮 **<100ms** 进入录音页：先路由跳转，再异步检查麦克风权限，再启动录音引擎
- 权限缺失时弹出系统授权对话框，拒绝则自动退回

**亮点**
- 按下视觉反馈：缩小至 0.95 + 透明度 0.8，80ms 回弹
- 录音以 **AAC / M4A** 格式保存（48kHz / 112kbps / 单声道），体积小、音质高
- 启动录音时自动申请**后台长时任务**，即使手表息屏也不中断
- 点击与权限申请并行进行，感知零延迟

**对应源码**  
`entry/src/main/ets/pages/MainPage.ets` · `components/MicrophoneButton.ets` · `utils/AudioRecorderManager.ets`

---

## 2. 录音文件管理

![录音列表界面](images/02_recording_list.png)

**功能描述**
- 主界面右滑进入列表，圆形屏幕使用 **ArcList 弧形列表** 完美贴合表盘
- 列表项展示：录音名称 / 录制日期 / 时长（mm:ss）
- 列表数据通过 **Preferences** 持久化到本地，重启不丢失
- 空列表友好提示"暂无录音"

**亮点**
- 列表项采用胶囊形（borderRadius 65），与圆形表盘视觉统一
- 麦克风小图标 + 红色（#E53935）点缀，符合手表端深色主题
- 支持 `LazyForEach` 风格渲染（ForEach + key 稳定），滚动流畅
- 点击任意录音项进入播放详情页

**对应源码**  
`components/RecordingListCore.ets` · `components/RecordingItem.ets` · `utils/PreferencesManager.ets`

---

## 3. 滑动快捷操作

![列表项滑动操作](images/03_swipe_actions.png)

**功能描述**
- 列表项支持**右滑（end 方向）** 露出操作区
- **绿色"分享"**：将录音文件传到手机（手表端）/ 保存到本地（手机端）
- **红色"删除"**：二次确认前先从列表中移除并删除本地文件

**亮点**
- 操作按钮 60vp 宽，刚好够指尖点击，符合手表端可点击区域 ≥ 48vp 规范
- 手表端列表项右侧**圆角 65 + clip 裁剪**，与 ArcList 弧度自然衔接
- 删除即时从 `Preferences` 同步清除记录 + 物理删除 `.m4a` 文件
- 绿色（#43A047）+ 红色（#E53935）对比强烈，一眼区分安全/危险操作

**对应源码**  
`components/RecordingListCore.ets` 中 `swipeActionEnd` 构建器

---

## 4. 跨设备传输（手表 → 手机）

![扫码传输界面](images/04_qr_code_share.png)

**功能描述**
- 在列表上选择"分享"后进入独立路由页（避免手表右滑系统 back 手势冲突）
- 自动获取手表当前局域网 IP（如 192.168.x.x），启动内置 HTTP 服务
- 生成 **120×120vp** 高对比度白底二维码 + 提示"请用手机扫描上方二维码 / 确保手机与手表在同一网络"
- 手机扫码 → 浏览器直接打开下载链接 → 触发文件下载
- **1 分钟** 内无人扫码自动超时并清理资源

**亮点**
- 零依赖：纯 HarmonyOS `socket.TCPSocketServer` + `QRCode` 组件实现，不依赖第三方 App
- 文件名按 **RFC 5987** 规则编码（`filename*=UTF-8''…`），中文文件名不乱码
- Content-Disposition 同时给出 `filename` + `filename*`，兼容老旧浏览器
- 全程屏幕常亮，避免用户扫码中途手表息屏

**对应源码**  
`pages/QrCodeShare.ets` · `components/QrCodeDialog.ets` · `utils/TransferManager.ets`

---

## 5. 实时传输反馈

![传输进度界面](images/05_transfer_progress.png)

**功能描述**
- 手机扫码后立即切换为**圆形进度图**（140×140vp，环形粗 8px）
- 中心显示**"下载中"** 状态 + **实时百分比**（蓝色 #2D7DFF）
- 三段式传输：**预热包(4KB) → 探测包(16KB) → 流式推流(16KB/chunk)**
- 预热包先发 4KB 触发浏览器渲染下载 UI，固定 1.5s 等待，再探测浏览器是否真在读数据
- 完成后变绿（#22C55E）满环 + "下载完成"

**亮点**
- 通过 `sendBufferSize=16KB` + `TCPNoDelay=true` 让内核 TCP 反压**真实反映**已发送字节
- 探测包机制：浏览器未响应自动判定为失败，避免卡 99%
- 状态机完整：`STARTING / WAITING / TRANSFERRING / SUCCESS / FAILED / TIMEOUT`
- 传输中点击屏幕**不响应**（防误触中断大文件），完成后才提示"点击屏幕返回"
- 分块大小按文件大小动态选择（16KB / 64KB / 128KB），平衡内存与吞吐

**对应源码**  
`components/QrCodeDialog.ets` 中 `ProgressRingView` · `utils/TransferManager.ets` 分块传输逻辑

---

> 后续章节预告：剩余 6 张图对应功能正在整理中…
```

### 3.2 占位目录

不创建新目录。`images/` 目录**由用户放置真实图片文件时自行创建**（计划里只写相对路径，不实际创建目录/文件）。

### 3.3 不修改任何已有文件

- 不动 `DEVELOPMENT_DOC.md` / `设计规范文档.md` / 任何 `.ets` 源码
- 不动 `package.json` / `module.json5` 等配置
- 不动 `images/` 目录是否存在（占位即可）

---

## 4. Assumptions & Decisions

| 假设/决策 | 说明 |
| --- | --- |
| **文件命名** | `FEATURES.md`，与 `DEVELOPMENT_DOC.md` / `BUG_FIX_TODO.md` 风格统一（中文项目） |
| **图序约定** | 文档章节顺序与用户给出图的顺序严格一致：1.一键录音 → 2.录音列表 → 3.滑动操作 → 4.扫码传输 → 5.传输进度 |
| **图命名** | 占位文件名 `01_main_tap_to_record.png` ~ `05_transfer_progress.png`，**带序号 + 功能关键词**，方便用户重命名 |
| **不嵌入真实图片** | 用户后续会把 5 张图放到 `images/` 下，md 用相对路径引用即可 |
| **风格统一** | 每节都按 **功能描述 → 亮点 → 对应源码** 三段式，方便后续 6 张图直接 append |
| **不写实现细节** | 用户选了"产品功能介绍"，因此不贴 `avProfile` 配置、TCP socket 代码等实现层细节，只点出技术关键词作为亮点 |
| **章节可扩展性** | 顶部 `## 目录` 预留 5 个锚点；后续追加 6 节时，目录、节序号都能顺序追加，无需大改 |
| **语言** | 与用户输入一致：中文 |
| **不写 emoji** | 遵循全局"非用户要求不写 emoji"原则 |
| **章节标题用 H2（##）** | 让用户后续可折叠大纲 |

---

## 5. Verification Steps

执行计划完成后，做以下三步验证（**只读**）：

1. **位置检查**  
   - 用 `Glob` 确认 `d:\projects\AudioRecorder\FEATURES.md` 存在
   
2. **结构检查**  
   - `Read` 该文件，确认包含：
     - 顶部标题 + 目录
     - 5 个二级章节，每节包含：图占位、`功能描述`、`亮点`、`对应源码`
     - 每节图占位路径为相对路径 `images/0x_*.png`
   
3. **锚点可点**  
   - 确认目录中的 5 个锚点链接（`#1-一键录音` 等）与实际 H2 标题中的 anchor 一致（中文用 `-` 连接）
   - 不一致时调整目录行

4. **可选：图片占位提醒**  
   - 在文末追加一行小字（如 `> 📷 提示：请将对应演示图放置于 images/ 目录，文件名与占位一致`）  
   - **说明**：上一条违反"不写 emoji"原则 → 改为 `> 提示：请将对应演示图放置于 images/ 目录，文件名与占位一致。`

---

**计划版本**: v1.0  
**创建日期**: 2026-06-06  
**范围**: 仅 5/11 张图对应功能；剩余 6 张图后续单独追加
