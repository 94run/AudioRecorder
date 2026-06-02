# 鸿蒙Watch5录音机应用开发文档

## 1. 项目概述

### 1.1 项目背景
本项目为华为Watch5手表（鸿蒙6.1系统，API版本23）开发一款录音机应用，包含6个核心页面，支持录音、列表管理、云同步等功能。

### 1.2 设计规范
- 遵循鸿蒙手表应用设计规范
- 适配Watch5圆形屏幕（1.43英寸，466x466分辨率）
- 支持触控操作和侧边键交互

### 1.3 技术栈
- **语言**: ArkTS
- **框架**: HarmonyOS 6.1 (API 23)
- **UI组件**: ArkUI
- **状态管理**: @State/@Link/@Provide/@Consume
- **数据存储**: Preferences + 文件系统

---

## 2. 页面结构设计

### 2.1 页面清单

| 页面序号 | 页面名称 | 功能描述 | 文件路径 |
| :--- | :--- | :--- | :--- |
| 1 | 主界面 | 点击开始录音，显示麦克风按钮 | `pages/MainPage.ets` |
| 2 | 录音列表 | 展示所有录音文件，顶部显示华为云账号状态 | `pages/RecordingList.ets` |
| 3 | 云登录 | 华为云账号登录页面 | `pages/CloudLogin.ets` |
| 4 | 录音中 | 录音进行中界面，显示波形和时长 | `pages/RecordingPage.ets` |
| 5 | 息屏状态 | 低功耗录音状态显示 | `pages/ScreenOffPage.ets` |
| 6 | 录音详情 | 单个录音操作：上传、删除、播放 | `pages/RecordingDetail.ets` |

### 2.2 页面跳转关系

```
主界面 (MainPage)
    ↓ 点击录音按钮
录音中界面 (RecordingPage)
    ↓ 结束录音
录音列表 (RecordingList)
    ↓ 点击云账号
云登录 (CloudLogin)
    ↓ 点击录音项
录音详情 (RecordingDetail)
    ↓ 息屏触发
息屏状态 (ScreenOffPage)
```

---

## 3. 组件规划

### 3.1 公共组件

| 组件名称 | 功能描述 | 文件路径 |
| :--- | :--- | :--- |
| `MicrophoneButton` | 麦克风录音按钮，支持动画效果 | `components/MicrophoneButton.ets` |
| `AudioWaveform` | 音频波形可视化组件 | `components/AudioWaveform.ets` |
| `RecordingItem` | 录音列表项组件 | `components/RecordingItem.ets` |
| `NavigationHeader` | 通用导航头部 | `components/NavigationHeader.ets` |

### 3.2 工具类

| 工具类 | 功能描述 | 文件路径 |
| :--- | :--- | :--- |
| `AudioRecorderManager` | 录音管理工具 | `utils/AudioRecorderManager.ets` |
| `FileManager` | 文件管理工具 | `utils/FileManager.ets` |
| `CloudManager` | 云同步管理工具 | `utils/CloudManager.ets` |
| `PreferencesManager` | 偏好设置管理 | `utils/PreferencesManager.ets` |

---

## 4. 数据模型设计

### 4.1 录音文件模型

```typescript
interface Recording {
  id: string;           // 唯一标识
  name: string;         // 录音名称
  duration: number;     // 时长（秒）
  filePath: string;     // 文件路径
  createdAt: string;    // 创建时间
  uploaded: boolean;    // 是否已上传云
  size: number;         // 文件大小（字节）
}
```

### 4.2 用户状态模型

```typescript
interface UserState {
  loggedIn: boolean;    // 是否登录
  accountName: string;  // 账号名称
  avatar: string;       // 头像路径
}
```

---

## 5. 状态管理方案

### 5.1 全局状态

使用 `@Provide/@Consume` 实现跨组件状态共享：

- `currentRecording`: 当前正在录制的录音对象
- `recordingList`: 录音列表数据
- `userState`: 用户登录状态
- `isRecording`: 是否正在录音

### 5.2 状态存储

| 存储类型 | 存储内容 | 存储位置 |
| :--- | :--- | :--- |
| Preferences | 用户登录状态、录音列表元数据 | `/data/storage/el1/base/preferences/` |
| 文件系统 | 录音音频文件 | `/data/storage/el2/local/files/` |

---

## 6. 核心功能实现

### 6.1 录音功能

**流程设计**：
1. 用户点击麦克风按钮 → 调用 `AudioRecorderManager.start()`
2. 录音过程中定时更新录音时长和波形数据
3. 用户点击结束按钮 → 调用 `AudioRecorderManager.stop()`
4. 保存录音文件到本地存储
5. 更新录音列表

**关键API**：
- `@ohos.multimedia.audio.AudioRecorder` - 录音API
- `@ohos.file.fs` - 文件系统操作

### 6.2 录音列表

**功能设计**：
- 展示所有录音文件，按时间倒序排列
- 支持滑动删除操作
- 点击录音项进入详情页
- 顶部显示云账号登录状态

### 6.3 云同步

**功能设计**：
- 华为云账号登录/登出
- 录音文件上传到云端
- 云端文件同步到本地

---

## 7. UI设计规范

### 7.1 配色方案

| 颜色名称 | 颜色值 | 使用场景 |
| :--- | :--- | :--- |
| 主色调 | `#E53935` | 麦克风按钮、强调色 |
| 背景色 | `#121212` | 页面背景 |
| 文字主色 | `#FFFFFF` | 主要文字 |
| 文字次色 | `#9E9E9E` | 次要文字、时间 |
| 分割线 | `#212121` | 列表分割 |

### 7.2 字体规范

| 字体大小 | 使用场景 |
| :--- | :--- |
| 18fp | 页面标题 |
| 16fp | 列表标题 |
| 14fp | 时间、描述文字 |
| 12fp | 操作按钮文字 |

### 7.3 布局规范

- 圆角半径：16vp
- 元素间距：8vp-16vp
- 按钮最小点击区域：48vp × 48vp

---

## 8. 页面详细设计

### 8.1 主界面 (MainPage)

**布局结构**：
- 顶部：时间显示
- 中部："录音"标题 + 麦克风按钮（60%屏幕高度）
- 底部："点击开始录音"提示文字

**交互设计**：
- 点击麦克风按钮 → 跳转到录音中页面并开始录音
- 从右边缘滑动 → 进入录音列表页面

### 8.2 录音列表 (RecordingList)

**布局结构**：
- 顶部导航栏：返回按钮 + "录音列表"标题
- 云账号区域：显示头像和登录状态，可点击登录
- 列表区域：垂直列表展示录音项

**交互设计**：
- 点击云账号区域 → 跳转到云登录页面
- 点击录音项 → 跳转到录音详情页面
- 长按录音项 → 弹出操作菜单

### 8.3 云登录 (CloudLogin)

**布局结构**：
- 顶部导航栏：返回按钮 + "华为云账号"标题
- 用户头像区域（圆形）
- "登录华为云"提示文字
- "登录"按钮

**交互设计**：
- 点击登录按钮 → 调用华为账号登录API
- 登录成功 → 返回录音列表页面

### 8.4 录音中界面 (RecordingPage)

**布局结构**：
- 顶部：时间显示 + "录音中"标题
- 中部：麦克风图标 + 波形动画
- 底部：录音时长 + "结束录音"按钮

**交互设计**：
- 点击结束录音按钮 → 停止录音并保存
- 自动息屏 → 切换到息屏状态页面
- 侧边键操作 → 暂停/继续录音

### 8.5 息屏状态 (ScreenOffPage)

**布局结构**：
- 极简设计，深色背景
- 中心：小型麦克风图标
- 底部：录音时长 + "录音中"文字

**交互设计**：
- 点击屏幕 → 唤醒并返回录音中页面
- 侧边键 → 结束录音

### 8.6 录音详情 (RecordingDetail)

**布局结构**：
- 顶部导航栏：返回按钮 + 录音名称
- 录音信息：时间、时长、大小
- 操作按钮区域：上传、删除、播放

**交互设计**：
- 点击上传 → 上传到云端
- 点击删除 → 删除本地文件
- 点击播放 → 播放录音

---

## 9. 测试策略

### 9.1 单元测试

| 测试模块 | 测试内容 |
| :--- | :--- |
| AudioRecorderManager | 录音开始/停止、文件保存 |
| FileManager | 文件读写、列表获取 |
| PreferencesManager | 数据存储与读取 |

### 9.2 功能测试

| 测试场景 | 测试步骤 | 预期结果 |
| :--- | :--- | :--- |
| 录音功能 | 点击麦克风 → 录音 → 结束 | 录音文件成功保存 |
| 列表展示 | 进入录音列表页面 | 正确显示所有录音 |
| 云登录 | 点击登录按钮 | 成功登录华为云 |
| 录音播放 | 点击播放按钮 | 正常播放录音 |
| 删除功能 | 点击删除按钮 | 录音文件被删除 |

### 9.3 性能测试

- 录音启动时间 < 500ms
- 列表加载时间 < 300ms
- 页面切换时间 < 200ms

---

## 10. 目录结构

```
entry/src/main/ets/
├── entryability/
│   └── EntryAbility.ets
├── pages/
│   ├── MainPage.ets          # 主界面
│   ├── RecordingList.ets     # 录音列表
│   ├── CloudLogin.ets        # 云登录
│   ├── RecordingPage.ets     # 录音中
│   ├── ScreenOffPage.ets     # 息屏状态
│   └── RecordingDetail.ets   # 录音详情
├── components/
│   ├── MicrophoneButton.ets  # 麦克风按钮
│   ├── AudioWaveform.ets     # 波形组件
│   ├── RecordingItem.ets     # 列表项
│   └── NavigationHeader.ets  # 导航头部
├── utils/
│   ├── AudioRecorderManager.ets
│   ├── FileManager.ets
│   ├── CloudManager.ets
│   └── PreferencesManager.ets
└── data/
    └── models.ets            # 数据模型
```

---

## 11. 开发计划

| 阶段 | 时间 | 任务 |
| :--- | :--- | :--- |
| 第一阶段 | 第1-2天 | 环境搭建、基础配置 |
| 第二阶段 | 第3-4天 | 核心页面开发（主界面、录音中、录音列表） |
| 第三阶段 | 第5-6天 | 辅助页面开发（云登录、息屏、详情） |
| 第四阶段 | 第7-8天 | 组件封装、工具类开发 |
| 第五阶段 | 第9-10天 | 测试、优化、调试 |

---

## 12. 风险评估

| 风险点 | 风险等级 | 应对措施 |
| :--- | :--- | :--- |
| 录音权限申请失败 | 中 | 提供权限引导说明 |
| 文件存储异常 | 中 | 增加异常捕获和错误提示 |
| 云登录失败 | 低 | 提供重试机制 |
| 性能问题 | 低 | 优化列表渲染和文件操作 |
