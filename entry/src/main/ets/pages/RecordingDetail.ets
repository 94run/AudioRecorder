import { router } from '@kit.ArkUI';
import { PlayerView } from '../components/PlayerView';
import { PreferencesManager } from '../utils/PreferencesManager';
import type { Recording } from '../data/models';

@Entry
@Component
struct RecordingDetail {
  @State recording: Recording | null = null;

  aboutToAppear() {
    this.loadRecording();
  }

  async loadRecording() {
    const params = router.getParams() as Record<string, string>;
    const id = params?.id;
    const list = await PreferencesManager.getRecordingList();
    const found = list.find(r => r.id === id) || null;
    this.recording = found;
  }

  build() {
    Column({ space: 0 }) {
      if (!this.recording) {
        Column() {
          Text('录音不存在')
            .fontSize(16)
            .fontColor($r('app.color.text_secondary'))
        }
        .width('100%')
        .height('100%')
        .justifyContent(FlexAlign.Center)
      } else {
        PlayerView({
          recording: this.recording
        })
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.background'))
  }
}
