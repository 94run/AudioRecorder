import { router } from '@kit.ArkUI';
import { AudioRecorderManager } from '../utils/AudioRecorderManager';
import { PreferencesManager } from '../utils/PreferencesManager';
import type { Recording } from '../data/models';

@Entry
@Component
struct ScreenOffPage {
  @State duration: number = 0;
  @State formattedDuration: string = '00:00';
  @StorageProp('topRectHeight') topRectHeight: number = 0;
  @StorageProp('bottomRectHeight') bottomRectHeight: number = 0;

  aboutToAppear() {
    this.duration = AudioRecorderManager.getDuration();
    this.updateDuration();
    AudioRecorderManager.setOnDurationUpdate((duration: number) => {
      this.duration = duration;
      this.updateDuration();
    });
  }

  updateDuration() {
    const mins = Math.floor(this.duration / 60);
    const secs = this.duration % 60;
    this.formattedDuration = `${mins.toString().padStart(2, '0')}:${secs.toString().padStart(2, '0')}`;
  }

  onTap() {
    router.back();
  }

  async onStop() {
    const recording = await AudioRecorderManager.stopRecording();
    if (recording) {
      await this.saveRecording(recording);
    }
    router.pushUrl({ url: 'pages/RecordingList' });
  }

  async saveRecording(recording: Recording) {
    const list = await PreferencesManager.getRecordingList();
    list.unshift(recording);
    await PreferencesManager.saveRecordingList(list);
  }

  build() {
    Column({ space: 0 }) {
      Stack({ alignContent: Alignment.Center }) {
        Circle({ width: 60, height: 60 })
          .fill($r('app.color.primary_color'))
          .opacity(0.3)

        Image($r('app.media.ic_microphone'))
          .width(24)
          .height(24)
          .fillColor($r('app.color.primary_color'))
      }
      .width('100%')
      .flexGrow(1)

      Column({ space: 8 }) {
        Text(this.formattedDuration)
          .fontSize(24)
          .fontColor($r('app.color.text_primary'))
          .fontWeight(FontWeight.Lighter)

        Text($r('app.string.text_recording'))
          .fontSize(14)
          .fontColor($r('app.color.text_secondary'))
      }
      .width('100%')
      .height(80)
      .justifyContent(FlexAlign.Center)
    }
    .width('100%')
    .height('100%')
    .padding({ top: this.getUIContext().px2vp(this.topRectHeight), bottom: this.getUIContext().px2vp(this.bottomRectHeight) })
    .backgroundColor('#0A0A0A')
    .onClick(() => {
      this.onTap();
    })
    .gesture(
      LongPressGesture({ repeat: false })
        .onAction(() => {
          this.onStop();
        })
    )
  }
}
