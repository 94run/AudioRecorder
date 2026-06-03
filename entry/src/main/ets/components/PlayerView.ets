import { router } from '@kit.ArkUI';
import type { Recording } from '../data/models';
import { FileManager } from '../utils/FileManager';
import { AudioPlayerManager } from '../utils/AudioPlayerManager';

@Component
export struct PlayerView {
  @Prop recording: Recording;
  @State isPlaying: boolean = false;
  @State currentTime: number = 0;
  @State totalDuration: number = 0;
  @State waveformBars: number[] = [];
  private readonly barCount: number = 50;
  private readonly skipSeconds: number = 15;

  aboutToAppear(): void {
    this.generateWaveform();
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

  private generateWaveform(): void {
    const bars: number[] = [];
    for (let i = 0; i < this.barCount; i++) {
      const position = i / this.barCount;
      const centerWeight = 0.3 + Math.sin(position * Math.PI) * 0.5;
      const randomFactor = 0.5 + Math.random() * 0.5;
      const height = 12 + centerWeight * randomFactor * 30;
      bars.push(height);
    }
    this.waveformBars = bars;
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
      Stack({ alignContent: Alignment.TopStart }) {
        Stack() {
          Circle()
            .width(40)
            .height(40)
            .fill($r('app.color.control_button_bg'))

          Image($r('app.media.ic_arrow_left'))
            .width(20)
            .height(20)
            .fillColor($r('app.color.text_primary'))
        }
        .margin({ top: 40, left: 12 })
        .onClick(() => this.onBack())

        Text(this.recording.name.replace('recording_', '') || '录音')
          .fontSize(18)
          .fontColor($r('app.color.text_primary'))
          .fontWeight(FontWeight.Medium)
          .width(280)
          .textAlign(TextAlign.Center)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.MARQUEE })
          .marqueeOptions({ start: true, step: 3, loop: -1 })
          .position({ x: 93, y: 46 })
      }
      .width('100%')
      .height(80)

      // 波形 + 当前时间
      Column({ space: 8 }) {
        Row({ space: 1 }) {
          ForEach(this.waveformBars, (height: number) => {
            Column() {
              Blank()
              Column()
                .width(3)
                .height(height)
                .backgroundColor($r('app.color.waveform_unplayed'))
                .borderRadius(2)
            }
            .height(45)
          })
        }
        .width('100%')
        .padding({ left: 16, right: 16 })
        .justifyContent(FlexAlign.Center)

        Text(FileManager.formatDuration(this.currentTime))
          .fontSize(12)
          .fontColor($r('app.color.waveform_played'))
          .width('100%')
          .textAlign(TextAlign.Center)
      }
      .width('100%')
      .padding({ top: 8 })

      // 播放控制按钮
      Row({ space: 24 }) {
        Stack() {
          Circle()
            .width(48)
            .height(48)
            .fill($r('app.color.control_button_bg'))

          Text('◀◀')
            .fontSize(14)
            .fontColor($r('app.color.text_primary'))
        }
        .onClick(() => this.onSkipBackward())

        Stack() {
          Circle()
            .width(70)
            .height(70)
            .fill($r('app.color.primary_color'))

          if (this.isPlaying) {
            Row({ space: 5 }) {
              Column()
                .width(5)
                .height(24)
                .backgroundColor(Color.White)
                .borderRadius(3)

              Column()
                .width(5)
                .height(24)
                .backgroundColor(Color.White)
                .borderRadius(3)
            }
          } else {
            Text('▶')
              .fontSize(28)
              .fontColor(Color.White)
              .margin({ left: 3 })
          }
        }
        .onClick(() => this.onPlayPause())

        Stack() {
          Circle()
            .width(48)
            .height(48)
            .fill($r('app.color.control_button_bg'))

          Text('▶▶')
            .fontSize(14)
            .fontColor($r('app.color.text_primary'))
        }
        .onClick(() => this.onSkipForward())
      }
      .width('100%')
      .justifyContent(FlexAlign.Center)
      .padding({ top: 24, bottom: 40 })
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.background'))
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP])
  }
}
