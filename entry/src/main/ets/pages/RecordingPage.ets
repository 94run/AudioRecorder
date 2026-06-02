import { router } from '@kit.ArkUI';
import { AudioWaveform } from '../components/AudioWaveform';
import { AudioRecorderManager } from '../utils/AudioRecorderManager';
import { PreferencesManager } from '../utils/PreferencesManager';
import type { Recording } from '../data/models';

@Entry
@Component
struct RecordingPage {
  @State duration: number = 0;
  @State formattedDuration: string = '00:00';
  @State isRecordingActive: boolean = false;

  aboutToAppear() {
    AudioRecorderManager.setOnDurationUpdate((duration: number) => {
      this.duration = duration;
      this.updateDuration();
    });
    this.startRecording();
  }

  aboutToDisappear() {
    if (this.isRecordingActive) {
      AudioRecorderManager.pauseRecording();
    }
  }

  updateDuration() {
    const mins = Math.floor(this.duration / 60);
    const secs = this.duration % 60;
    this.formattedDuration = `${mins.toString().padStart(2, '0')}:${secs.toString().padStart(2, '0')}`;
  }

  async startRecording() {
    try {
      await AudioRecorderManager.startRecording();
      this.isRecordingActive = true;
    } catch (err) {
      console.error('Failed to start recording:', err);
      router.back();
    }
  }

  async stopRecording() {
    try {
      const recording = await AudioRecorderManager.stopRecording();
      this.isRecordingActive = false;
      if (recording) {
        await this.saveRecording(recording);
      }
      router.pushUrl({ url: 'pages/RecordingList' });
    } catch (err) {
      console.error('Failed to stop recording:', err);
      router.back();
    }
  }

  goToScreenOff() {
    router.pushUrl({ url: 'pages/ScreenOffPage' });
  }

  async saveRecording(recording: Recording) {
    const list = await PreferencesManager.getRecordingList();
    list.unshift(recording);
    await PreferencesManager.saveRecordingList(list);
  }

  build() {
    Column({ space: 0 }) {
      Row() {
        Text($r('app.string.text_recording'))
          .fontSize(18)
          .fontColor($r('app.color.text_primary'))
          .fontWeight(FontWeight.Medium)
      }
      .width('100%')
      .height(80)
      .justifyContent(FlexAlign.Center)
      .padding({ top: 20 })

      Column({ space: 32 }) {
        Stack({ alignContent: Alignment.Center }) {
          Circle({ width: 100, height: 100 })
            .fill($r('app.color.primary_color'))
            .opacity(0.2)

          Image($r('app.media.ic_microphone'))
            .width(40)
            .height(40)
            .fillColor($r('app.color.primary_color'))
        }

        AudioWaveform()
          .width('80%')
      }
      .width('100%')
      .flexGrow(1)
      .justifyContent(FlexAlign.Center)
      .alignItems(HorizontalAlign.Center)

      Column({ space: 16 }) {
        Text(this.formattedDuration)
          .fontSize(28)
          .fontColor($r('app.color.text_primary'))
          .fontWeight(FontWeight.Light)

        Row({ space: 16 }) {
          Button($r('app.string.text_stop_recording'))
            .width('55%')
            .height(44)
            .backgroundColor($r('app.color.primary_color'))
            .fontSize(14)
            .fontColor(Color.White)
            .borderRadius(22)
            .onClick(() => {
              this.stopRecording();
            })

          Button('息屏')
            .width('35%')
            .height(44)
            .backgroundColor($r('app.color.button_background'))
            .fontSize(14)
            .fontColor($r('app.color.text_primary'))
            .borderRadius(22)
            .onClick(() => {
              this.goToScreenOff();
            })
        }
      }
      .width('100%')
      .height(120)
      .justifyContent(FlexAlign.Center)
      .alignItems(HorizontalAlign.Center)
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.background'))
  }
}
