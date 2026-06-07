import { router } from '@kit.ArkUI';
import { AudioWaveform } from '../components/AudioWaveform';
import { AudioRecorderManager } from '../utils/AudioRecorderManager';
import { PreferencesManager } from '../utils/PreferencesManager';
import { DeviceUtils } from '../utils/DeviceUtils';
import { WindowManager } from '../utils/WindowManager';
import type { Recording } from '../data/models';

@Entry
@Component
struct RecordingPage {
  @State duration: number = 0;
  @State formattedDuration: string = '00:00';
  @State isRecordingActive: boolean = false;
  @State isPaused: boolean = false;
  @State currentVolume: number = 0;
  @StorageProp('topRectHeight') topRectHeight: number = 0;
  @StorageProp('bottomRectHeight') bottomRectHeight: number = 0;

  aboutToAppear() {
    // 设置时长更新回调
    AudioRecorderManager.setOnDurationUpdate((duration: number) => {
      this.duration = duration;
      this.updateDuration();
    });
    
    // 设置音量更新回调
    AudioRecorderManager.setOnVolumeUpdate((volume: number) => {
      this.currentVolume = volume;
    });
    
    // 录音已经在 MainPage 开始，这里只需要标记状态
    this.isRecordingActive = true;
    this.isPaused = false;
  }

  aboutToDisappear() {
    // 清除回调，避免组件销毁后仍被 AudioRecorderManager 调用
    AudioRecorderManager.setOnDurationUpdate(null);
    AudioRecorderManager.setOnVolumeUpdate(null);
  }

  onBackPress(): boolean {
    if (this.isRecordingActive && !this.isPaused) {
      // 正在录音：最小化应用，录音在后台继续
      const mainWindow = WindowManager.getMainWindow();
      if (mainWindow) {
        mainWindow.minimize();
      }
      return true;
    } else if (this.isRecordingActive && this.isPaused) {
      // 录音暂停：结束录音并保存，导航到列表页
      this.stopRecording();
      return true;
    }
    // 未在录音：使用默认返回逻辑
    return false;
  }

  updateDuration() {
    const totalSeconds: number = this.duration;
    const hours: number = Math.floor(totalSeconds / 3600);
    const mins: number = Math.floor((totalSeconds % 3600) / 60);
    const secs: number = totalSeconds % 60;
    // 超过 60 分钟（3600s）时切换为 H:MM:SS 格式
    if (hours > 0) {
      this.formattedDuration =
        `${hours}:${mins.toString().padStart(2, '0')}:${secs.toString().padStart(2, '0')}`;
    } else {
      this.formattedDuration =
        `${mins.toString().padStart(2, '0')}:${secs.toString().padStart(2, '0')}`;
    }
  }

  async pauseRecording() {
    try {
      await AudioRecorderManager.pauseRecording();
      this.isPaused = true;
    } catch (err) {
      console.error('Failed to pause recording:', err);
    }
  }

  async resumeRecording() {
    try {
      await AudioRecorderManager.resumeRecording();
      this.isPaused = false;
    } catch (err) {
      console.error('Failed to resume recording:', err);
    }
  }

  async stopRecording() {
    try {
      const recording = await AudioRecorderManager.stopRecording();
      this.isRecordingActive = false;
      
      // 重置所有状态
      this.duration = 0;
      this.formattedDuration = '00:00';
      this.isPaused = false;
      this.currentVolume = 0;
      
      // 清除回调设置
      AudioRecorderManager.setOnDurationUpdate(null);
      AudioRecorderManager.setOnVolumeUpdate(null);
      
      if (recording) {
        await this.saveRecording(recording);
      }
      // 使用 replaceUrl 替换当前页面，这样从列表返回时会回到首页而不是录音页面
      router.replaceUrl({ url: 'pages/RecordingList' });
    } catch (err) {
      console.error('Failed to stop recording:', err);
      router.back();
    }
  }

  async saveRecording(recording: Recording) {
    const list = await PreferencesManager.getRecordingList();
    list.unshift(recording);
    await PreferencesManager.saveRecordingList(list);
  }

  build() {
    Stack() {
      // 底层背景
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor($r('app.color.background'))

      // 主内容区域
      Column({ space: 0 }) {
        // 中间内容区域 - 声波和时间
        // 顶部留白小于底部留白，使波形整体向下偏移，比例更协调
        Column({ space: 16 }) {
          // 实时波形
          AudioWaveform({ currentVolume: this.isPaused ? 0 : this.currentVolume })

          // 录音时长
          Text(this.formattedDuration)
            .fontSize(DeviceUtils.shouldUseArcList() ? 24 : 28)
            .fontColor($r('app.color.text_primary'))
            .fontWeight(FontWeight.Lighter)
            .opacity(this.isPaused ? 0.6 : 1)
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Start)
        .alignItems(HorizontalAlign.Center)
        .padding({ top: DeviceUtils.shouldUseArcList() ? 30 : 60 })

        // 底部按钮区域
        Row({ space: 12 }) {
          // 暂停/继续按钮
          Button(this.isPaused ? '继续' : '暂停')
            .width('40%')
            .height(DeviceUtils.shouldUseArcList() ? 36 : 40)
            .backgroundColor(this.isPaused ? $r('app.color.play_green') : $r('app.color.button_background'))
            .fontSize(13)
            .fontColor(this.isPaused ? Color.White : $r('app.color.text_primary'))
            .borderRadius(18)
            .onClick(() => {
              if (this.isPaused) {
                this.resumeRecording();
              } else {
                this.pauseRecording();
              }
            })

          // 停止按钮
          Button($r('app.string.text_stop_recording'))
            .width('40%')
            .height(DeviceUtils.shouldUseArcList() ? 36 : 40)
            .backgroundColor($r('app.color.primary_color'))
            .fontSize(13)
            .fontColor(Color.White)
            .borderRadius(18)
            .onClick(() => {
              this.stopRecording();
            })
        }
        .width('90%')
        .height(DeviceUtils.shouldUseArcList() ? 50 : 60)
        .justifyContent(FlexAlign.Center)
        .alignItems(VerticalAlign.Center)
        .margin({ bottom: DeviceUtils.shouldUseArcList() ? 30 : 0 }) // 手表端上移20px，避免icon被遮挡
      }
      .width('100%')
      .height('100%')
      .padding({
        top: this.getUIContext().px2vp(this.topRectHeight),
        bottom: this.getUIContext().px2vp(this.bottomRectHeight)
      })
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.background'))
  }
}
