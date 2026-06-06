import { router } from '@kit.ArkUI';
import type { Recording } from '../data/models';
import { FileManager } from '../utils/FileManager';
import { AudioPlayerManager } from '../utils/AudioPlayerManager';
import { AudioWaveform } from './AudioWaveform';

@Component
export struct PlayerView {
  @Prop recording: Recording;
  @State isPlaying: boolean = false;
  @State currentTime: number = 0;
  @State totalDuration: number = 0;
  private readonly skipSeconds: number = 15;

  aboutToAppear(): void {
    this.initPlayer();
  }

  aboutToDisappear(): void {
    AudioPlayerManager.releasePlayer();
  }

  private async initPlayer(): Promise<void> {
    try {
      await AudioPlayerManager.initializePlayer(this.recording.filePath);

      AudioPlayerManager.setOnTimeUpdate((time: number) => {
        this.currentTime = time;
      });

      AudioPlayerManager.setOnStateChange((playing: boolean) => {
        this.isPlaying = playing;
      });

      AudioPlayerManager.setOnPlayComplete(() => {
        this.isPlaying = false;
        this.currentTime = this.totalDuration;
      });

      this.totalDuration = AudioPlayerManager.getTotalDuration();
    } catch (err) {
      console.error('Failed to initialize player:', err);
    }
  }

  async onPlayPause(): Promise<void> {
    if (this.isPlaying) {
      await AudioPlayerManager.pause();
    } else {
      await AudioPlayerManager.play();
    }
  }

  async onSkipBackward(): Promise<void> {
    const newTime = Math.max(0, this.currentTime - this.skipSeconds);
    await AudioPlayerManager.seekTo(newTime);
  }

  async onSkipForward(): Promise<void> {
    const newTime = Math.min(this.totalDuration, this.currentTime + this.skipSeconds);
    await AudioPlayerManager.seekTo(newTime);
  }

  onBack(): void {
    router.back();
  }

  build(): void {
    Column({ space: 0 }) {
      // 返回按钮 + 文件名（跑马灯）
      Row({ space: 12 }) {
        Stack({ alignContent: Alignment.Center }) {
          Circle()
            .width(32)
            .height(32)
            .fill($r('app.color.control_button_bg'))

          Image($r('app.media.ic_arrow_left'))
            .width(14)
            .height(14)
            .fillColor($r('app.color.text_primary'))
        }
        .onClick(() => this.onBack())

        Text(this.recording.name.replace('recording_', '') || '录音')
          .fontSize(18)
          .fontColor($r('app.color.text_primary'))
          .fontWeight(FontWeight.Medium)
          .flexGrow(1)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.MARQUEE })
          .marqueeOptions({ start: true, step: 3, loop: -1 })
          .textAlign(TextAlign.Center)
      }
      .width('85%')
      .height(80)
      .padding({ top: 30, left: 12, right: 12 })

      // 实时波形 + 当前时间
      // 播放模式：基于录音时记录的振幅包络，
      // 左侧显示已播放的历史，右侧显示未来 5 秒的预测波形
      // duration 用于在 AudioWaveform 内部反推真实采样率
      Column({ space: 8 }) {
        AudioWaveform({
          mode: 'playback',
          amplitudes: this.recording.amplitudes,
          currentPosition: this.currentTime,
          duration: this.recording.duration
        })
          .width('85%')

        Text(FileManager.formatDuration(this.currentTime))
          .fontSize(12)
          .fontColor($r('app.color.waveform_played'))
          .width('100%')
          .textAlign(TextAlign.Center)
      }
      .width('100%')
      .padding({ top: 8 })
      .margin({ top: -10 })  // 波形区域上移 10vp，避开顶部拥挤并对齐控制按钮

      // 播放控制按钮
      Row({ space: 16 }) {
        Stack({ alignContent: Alignment.Center }) {
          Circle()
            .width(32)
            .height(32)
            .fill($r('app.color.control_button_bg'))

          Image($r('app.media.houtui_15s'))
            .width(16)
            .height(16)
            .fillColor($r('app.color.text_primary'))
        }
        .onClick(() => this.onSkipBackward())

        Stack({ alignContent: Alignment.Center }) {
          Circle()
            .width(48)
            .height(48)
            .fill(this.isPlaying ? $r('app.color.waveform_played') : $r('app.color.play_green'))

          if (this.isPlaying) {
            Image($r('app.media.zanting'))
              .width(22)
              .height(22)
              .fillColor(Color.White)
          } else {
            Image($r('app.media.bofang'))
              .width(22)
              .height(22)
              .fillColor(Color.White)
          }
        }
        .onClick(() => this.onPlayPause())

        Stack({ alignContent: Alignment.Center }) {
          Circle()
            .width(32)
            .height(32)
            .fill($r('app.color.control_button_bg'))

          Image($r('app.media.qianjin_15s'))
            .width(16)
            .height(16)
            .fillColor($r('app.color.text_primary'))
        }
        .onClick(() => this.onSkipForward())
      }
      .width('100%')
      .justifyContent(FlexAlign.Center)
      .padding({ top: 14, bottom: 40 })
      .margin({ top: -10 })  // 控制按钮上移 10vp，避开系统导航条/手势条遮挡
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.background'))
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP])
  }
}
