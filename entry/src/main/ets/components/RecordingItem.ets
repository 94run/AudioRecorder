import type { Recording } from '../data/models';
import { FileManager } from '../utils/FileManager';
import { DeviceUtils } from '../utils/DeviceUtils';

@Component
export struct RecordingItem {
  recording: Recording = { id: '', name: '', duration: 0, filePath: '', createdAt: '', uploaded: false, size: 0 };
  onItemClick: () => void = () => {};
  @State isPressed: boolean = false;

  build() {
    Row({ space: 12 }) {
      Column({ space: 4 }) {
        Image($r('app.media.ic_microphone'))
          .width(24)
          .height(24)
          .fillColor($r('app.color.primary_color'))
      }
      .width(48)
      .height(48)
      .backgroundColor($r('app.color.button_background'))
      .borderRadius(12)
      .justifyContent(FlexAlign.Center)
      .alignItems(HorizontalAlign.Center)

      Column({ space: 4 }) {
        Text(this.recording.name.replace('recording_', '') || '录音')
          .fontSize(16)
          .fontColor($r('app.color.text_primary'))
          .fontWeight(FontWeight.Medium)

        Row({ space: 8 }) {
          Text(FileManager.formatDateTime(this.recording.createdAt))
            .fontSize(12)
            .fontColor($r('app.color.text_secondary'))

          Text(FileManager.formatDuration(this.recording.duration))
            .fontSize(12)
            .fontColor($r('app.color.text_secondary'))
        }
      }
      .flexGrow(1)
    }
    .width('100%')
    .height(DeviceUtils.shouldUseArcList() ? '100%' : 72)
    .padding({ left: 16, right: 16 })
    .borderRadius(DeviceUtils.shouldUseArcList() ? 65 : 0)
    .backgroundColor(this.isPressed ? $r('app.color.button_background') : 'transparent')
    .onTouch((event) => {
      if (event.type === TouchType.Down) {
        this.isPressed = true;
      } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
        this.isPressed = false;
      }
    })
    .onClick(() => {
      this.onItemClick();
    })
  }
}
