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
  @State currentVolume: number = 0;
  private readonly skipSeconds: number = 15;

  aboutToAppear(): void {
    this.initPlayer();
  }

  aboutToDisappear(): void {
    AudioPlayerManager.setOnAmplitudeUpdate(null);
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
        if (!playing) {
          this.currentVolume = 0;
        }
      });

      AudioPlayerManager.setOnPlayComplete(() => {
        this.isPlaying = false;
        this.currentTime = this.totalDuration;
        this.currentVolume = 0;
      });

      // 监听播放振幅更新，归一化到 0-100 供波形组件使用
      // amplitudeUpdate 返回 double[]（API 13+/Native C: OH_AVPlayerOnAmplitudeUpdateCallback）
      // 每个元素为对应声道的归一化电平值，范围约 0.0 ~ 1.0
      AudioPlayerManager.setOnAmplitudeUpdate((amplitudes: number[]) => {
        if (amplitudes.length > 0) {
          // double 类型，范围约 0.0~1.0，直接乘以 100 映射到 0-100
          const raw = Math.abs(amplitudes[0]);
          this.currentVolume = Math.min(100, Math.max(0, raw * 100));
        }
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
      Column({ space: 8 }) {
        AudioWaveform({ currentVolume: this.isPlaying ? this.currentVolume : 0 })
          .width('85%')

        Text(FileManager.formatDuration(this.currentTime))
          .fontSize(12)
          .fontColor($r('app.color.waveform_played'))
          .width('100%')
          .textAlign(TextAlign.Center)
      }
      .width('100%')
      .padding({ top: 8 })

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
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.background'))
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP])
  }
}
