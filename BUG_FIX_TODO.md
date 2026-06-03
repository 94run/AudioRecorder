# AudioRecorder 应用 Bug 修复待办清单

**创建日期**: 2026-06-03  
**项目**: AudioRecorder  
**状态**: 待处理  

---

## 问题概述

当前应用已实现基本录音功能，但存在以下三个主要问题需要修复：

1. 录音结束后，录音页面状态未清空
2. 主页面无法左右滑动切换到录音列表页面
3. 录音列表页面缺少左滑操作功能（收听、删除），且点击录音无法进入播放页面

---

## 待办清单

### 任务1：修复录音结束后页面状态未清空问题

**文件**: `entry/src/main/ets/pages/RecordingPage.ets`

**问题描述**：
- 录音结束后，页面状态（如时长、波形等）没有重置
- 用户体验：再次进入录音页面时可能显示上次的状态

**解决方案**：
- [ ] 在 `stopRecording()` 方法中添加状态重置逻辑
- [ ] 重置 `duration`、`formattedDuration`、`isRecordingActive`、`isPaused`、`currentVolume` 等状态变量
- [ ] 清除 AudioRecorderManager 的回调设置

**参考代码修改**：
```typescript
async stopRecording() {
  try {
    const recording = await AudioRecorderManager.stopRecording();
    this.isRecordingActive = false;
    
    // 重置状态
    this.duration = 0;
    this.formattedDuration = '00:00';
    this.isPaused = false;
    this.currentVolume = 0;
    
    if (recording) {
      await this.saveRecording(recording);
    }
    router.pushUrl({ url: 'pages/RecordingList' });
  } catch (err) {
    console.error('Failed to stop recording:', err);
    router.back();
  }
}
```

**优先级**: 高

---

### 任务2：修复Swiper左右滑动切换问题

**文件**: `entry/src/main/ets/pages/MainPage.ets`

**问题描述**：
- 主页面的 Swiper 组件无法正常左右滑动
- 用户无法从录音页面切换到录音列表页面

**可能原因及解决方案**：

1. **手势冲突检查**：
   - [ ] 检查是否有组件遮挡了 Swiper 的滑动区域
   - [ ] 确认 MicrophoneButton 组件是否阻止了手势传播
   - [ ] 检查 `hitTestBehavior` 设置

2. **Swiper 配置检查**：
   - [ ] 确认 `disableSwipe` 属性是否被误设为 true
   - [ ] 检查 `loop` 属性设置（当前为 false，应正确）
   - [ ] 确认子组件数量和布局

3. **参考 HarmonyOS 官方文档**：
   - 使用 `nestedScroll` 处理嵌套滚动冲突
   - 检查组件层级是否正确

**参考配置**：
```typescript
Swiper(this.swiperController) {
  // 第一页：录音主界面
  Column() { ... }
  .width('100%')
  .height('100%')
  .hitTestBehavior(HitTestMode.Transparent) // 确保不阻止手势
  
  // 第二页：录音列表
  RecordingListContent()
}
.index(this.currentSwiperIndex)
.indicator(false)
.loop(false)
.duration(300)
.curve(Curve.EaseOut)
.onChange((index: number) => {
  this.currentSwiperIndex = index;
})
```

**优先级**: 高

---

### 任务3：为录音列表添加左滑操作功能

**文件**: 
- `entry/src/main/ets/pages/RecordingList.ets`
- `entry/src/main/ets/components/RecordingItem.ets`

**问题描述**：
- 录音列表项不支持左滑操作（无法弹出收听和删除选项）
- 需要使用 HarmonyOS 的 `swipeAction` 功能

**解决方案**：

1. **修改 RecordingItem 组件**：
   - [ ] 添加 `swipeAction` 属性配置
   - [ ] 创建收听和删除的 Builder 函数
   - [ ] 实现收听和删除的回调逻辑

2. **修改 RecordingList 页面**：
   - [ ] 为每个 ListItem 添加 swipeAction 配置
   - [ ] 实现删除录音功能（从列表和存储中删除）
   - [ ] 实现收听功能（跳转到播放页面）

**参考实现**：

```typescript
// 在 RecordingItem 组件中添加 swipeAction
@Builder
swipeEnd() {
  Row() {
    Button('收听')
      .width(80)
      .height('100%')
      .backgroundColor($r('app.color.play_green'))
      .onClick(() => {
        // 跳转到播放页面
        router.pushUrl({
          url: `pages/RecordingDetail?id=${this.recording.id}`
        });
      })
    
    Button('删除')
      .width(80)
      .height('100%')
      .backgroundColor($r('app.color.delete_red'))
      .onClick(() => {
        // 删除录音
        this.onDelete();
      })
  }
}

// 在 ListItem 上使用 swipeAction
ListItem() {
  // 原有内容
}
.swipeAction({
  end: {
    builder: () => { this.swipeEnd() },
    actionAreaDistance: 80
  }
})
```

**优先级**: 中

---

### 任务4：修复录音项点击事件

**文件**: 
- `entry/src/main/ets/components/RecordingItem.ets`
- `entry/src/main/ets/pages/RecordingList.ets`

**问题描述**：
- 点击录音列表项无法跳转到播放页面
- 需要确保点击事件正确传递和处理

**解决方案**：

1. **检查 RecordingItem 组件**：
   - [ ] 确认 `onItemClick` 回调是否正确传递
   - [ ] 检查 onClick 事件绑定

2. **检查 RecordingList 页面**：
   - [ ] 确认 `onRecordingClick` 方法实现
   - [ ] 检查路由跳转是否正确

3. **参考当前实现**：

```typescript
// RecordingItem 组件中的点击事件
.onClick(() => {
  this.onItemClick(); // 确保这个回调被调用
})

// RecordingList 页面中的点击处理
onRecordingClick(recording: Recording) {
  router.pushUrl({
    url: `pages/RecordingDetail?id=${recording.id}`
  });
}
```

**优先级**: 中

---

## 实施计划

### 第一阶段：基础功能修复（预计时间：2小时）

1. **任务1**：修复录音结束后状态清空问题
   - 修改 RecordingPage.ets
   - 测试录音结束后状态是否正确重置

2. **任务4**：修复录音项点击事件
   - 检查并修复 RecordingItem 组件
   - 测试点击录音项能否正常跳转

### 第二阶段：交互功能增强（预计时间：3小时）

3. **任务3**：实现左滑操作功能
   - 修改 RecordingItem 组件
   - 实现收听和删除功能
   - 测试左滑操作

4. **任务2**：修复Swiper滑动问题
   - 检查并修复手势冲突
   - 测试左右滑动切换

### 第三阶段：测试和优化（预计时间：1小时）

5. **全面测试**：
   - 测试所有修复的功能
   - 检查边界情况和错误处理
   - 优化用户体验

---

## 技术参考

### HarmonyOS 相关文档

1. **Swiper 组件**：
   - 使用 `disableSwipe` 控制滑动
   - 使用 `nestedScroll` 处理嵌套滚动
   - 参考：https://developer.huawei.com/consumer/cn/doc/harmonyos-references-V5/ts-container-swiper-V5

2. **ListItem swipeAction**：
   - 使用 `swipeAction` 实现左滑操作
   - 参考：https://developer.huawei.com/consumer/cn/doc/harmonyos-references-V5/ts-container-list-item-V5

3. **状态管理**：
   - 使用 `@State` 管理组件状态
   - 使用 `aboutToAppear` 和 `aboutToDisappear` 生命周期

### 项目结构

```
entry/src/main/ets/
├── components/
│   ├── AudioWaveform.ets      # 波形显示组件
│   ├── MicrophoneButton.ets   # 麦克风按钮组件
│   ├── NavigationHeader.ets   # 导航头组件
│   └── RecordingItem.ets      # 录音列表项组件
├── pages/
│   ├── MainPage.ets           # 主页面（Swiper容器）
│   ├── RecordingList.ets      # 录音列表页面
│   ├── RecordingPage.ets      # 录音页面
│   └── RecordingDetail.ets    # 录音详情/播放页面
└── utils/
    ├── AudioRecorderManager.ets  # 录音管理工具
    └── PreferencesManager.ets    # 偏好设置管理
```

---

## 验收标准

### 功能验收

1. **录音结束后状态清空**：
   - 录音结束后，时长显示重置为 00:00
   - 波形显示停止
   - 再次进入录音页面时显示初始状态

2. **Swiper 滑动功能**：
   - 可以从录音页面左右滑动到录音列表页面
   - 滑动流畅，无卡顿
   - 指示器正确显示当前位置

3. **录音列表左滑操作**：
   - 左滑录音项显示"收听"和"删除"按钮
   - 点击"收听"跳转到播放页面
   - 点击"删除"删除录音并更新列表

4. **录音项点击功能**：
   - 点击录音项正常跳转到播放页面
   - 播放页面显示正确的录音信息

### 性能验收

1. **内存使用**：无内存泄漏
2. **响应速度**：操作响应时间 < 300ms
3. **稳定性**：连续操作10次无崩溃

---

## 备注

- 所有修改需要遵循 HarmonyOS 开发规范
- 使用 ArkTS 语法和 ArkUI 组件
- 确保 API 兼容性（API 12+）
- 添加适当的错误处理和日志记录

---

**最后更新**: 2026-06-03  
**负责人**: [待填写]  
**预计完成时间**: [待填写]