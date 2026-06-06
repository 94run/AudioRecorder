import type { Recording } from '../data/models';
import { FileManager } from '../utils/FileManager';
import { DeviceUtils } from '../utils/DeviceUtils';

@Component
export struct RecordingItem {
  recording: Recording = { id: '', name: '', duration: 0, filePath: '', createdAt: '', uploaded: false, size: 0 };
  onItemClick: () => void = () => {};
  @State isPressed: boolean = false;

  build() {
    Row({ space: 4 }) {
      Stack({ alignContent: Alignment.Center }) {
        Circle()
          .width(24)
          .height(24)
          .fill($r('app.color.button_background'))

        Image($r('app.media.luyin'))
          .width(14)
          .height(14)
          .fillColor($r('app.color.primary_color'))
      }

      Column({ space: 10 }) {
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
    .width('95%')
    .height(DeviceUtils.shouldUseArcList() ? '100%' : 72)
    .padding({ left: 4, right: 8 })
    .borderRadius(DeviceUtils.shouldUseArcList() ? 65 : 0)
    .clip(DeviceUtils.shouldUseArcList())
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
