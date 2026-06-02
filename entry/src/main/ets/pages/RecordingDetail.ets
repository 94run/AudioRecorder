import { router } from '@kit.ArkUI';
import { NavigationHeader } from '../components/NavigationHeader';
import { PreferencesManager } from '../utils/PreferencesManager';
import { FileManager } from '../utils/FileManager';
import { CloudManager } from '../utils/CloudManager';
import type { Recording } from '../data/models';

@Entry
@Component
struct RecordingDetail {
  @State recording: Recording | null = null;
  @State isPlaying: boolean = false;
  @State isUploading: boolean = false;
  @State isUploaded: boolean = false;

  aboutToAppear() {
    this.loadRecording();
  }

  async loadRecording() {
    const params = router.getParams() as Record<string, string>;
    const id = params?.id;
    const list = await PreferencesManager.getRecordingList();
    const found = list.find(r => r.id === id) || null;
    this.recording = found;
    if (found) {
      this.isUploaded = found.uploaded;
    }
  }

  onBack() {
    router.back();
  }

  async onUpload() {
    if (!this.recording || this.isUploaded) return;
    this.isUploading = true;
    const success = await CloudManager.uploadRecording(this.recording);
    if (success) {
      this.isUploaded = true;
      const list = await PreferencesManager.getRecordingList();
      const index = list.findIndex(r => r.id === this.recording?.id);
      if (index !== -1) {
        list[index].uploaded = true;
        await PreferencesManager.saveRecordingList(list);
      }
    }
    this.isUploading = false;
  }

  async onDelete() {
    if (!this.recording) return;
    try {
      await FileManager.deleteFile(this.recording.filePath);
      const list = await PreferencesManager.getRecordingList();
      const filtered = list.filter(r => r.id !== this.recording?.id);
      await PreferencesManager.saveRecordingList(filtered);
      router.back();
    } catch (err) {
      console.error('Failed to delete recording:', err);
    }
  }

  onPlay() {
    this.isPlaying = !this.isPlaying;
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
        NavigationHeader({
          title: $r('app.string.title_recording_detail'),
          showBack: true,
          onBack: () => {
            this.onBack();
          }
        })

        Column({ space: 24 }) {
          Column({ space: 4 }) {
            Text(this.recording.name.replace('recording_', '') || '录音')
              .fontSize(20)
              .fontColor($r('app.color.text_primary'))
              .fontWeight(FontWeight.Medium)

            Row({ space: 16 }) {
              Text(FileManager.formatDateTime(this.recording.createdAt))
                .fontSize(14)
                .fontColor($r('app.color.text_secondary'))

              Text(FileManager.formatDuration(this.recording.duration))
                .fontSize(14)
                .fontColor($r('app.color.text_secondary'))

              Text(FileManager.formatFileSize(this.recording.size))
                .fontSize(14)
                .fontColor($r('app.color.text_secondary'))
            }
          }
          .width('100%')
          .padding({ left: 16, right: 16 })

          Column({ space: 12 }) {
            Row({ space: 12 }) {
              Image($r('app.media.ic_cloud'))
                .width(24)
                .height(24)
                .fillColor($r('app.color.cloud_blue'))

              Text($r('app.string.text_upload_to_cloud'))
                .fontSize(14)
                .fontColor($r('app.color.text_primary'))
                .flexGrow(1)

              if (this.isUploaded) {
                Text('已上传')
                  .fontSize(12)
                  .fontColor($r('app.color.text_secondary'))
              } else {
                Text(this.isUploading ? '上传中...' : $r('app.string.text_upload'))
                  .fontSize(14)
                  .fontColor($r('app.color.cloud_blue'))
              }
            }
            .width('100%')
            .height(56)
            .padding({ left: 16, right: 16 })
            .backgroundColor($r('app.color.button_background'))
            .onClick(() => {
              if (!this.isUploaded && !this.isUploading) {
                this.onUpload();
              }
            })

            Row({ space: 12 }) {
              Image($r('app.media.ic_delete'))
                .width(24)
                .height(24)
                .fillColor($r('app.color.delete_red'))

              Text($r('app.string.text_delete_recording'))
                .fontSize(14)
                .fontColor($r('app.color.text_primary'))
                .flexGrow(1)

              Text($r('app.string.text_delete'))
                .fontSize(14)
                .fontColor($r('app.color.delete_red'))
            }
            .width('100%')
            .height(56)
            .padding({ left: 16, right: 16 })
            .backgroundColor($r('app.color.button_background'))
            .onClick(() => {
              this.onDelete();
            })

            Row({ space: 12 }) {
              Image($r('app.media.ic_play'))
                .width(24)
                .height(24)
                .fillColor($r('app.color.play_green'))

              Text($r('app.string.text_play_recording'))
                .fontSize(14)
                .fontColor($r('app.color.text_primary'))
                .flexGrow(1)

              Text(this.isPlaying ? '暂停' : $r('app.string.text_play'))
                .fontSize(14)
                .fontColor($r('app.color.play_green'))
            }
            .width('100%')
            .height(56)
            .padding({ left: 16, right: 16 })
            .backgroundColor($r('app.color.button_background'))
            .onClick(() => {
              this.onPlay();
            })
          }
          .width('100%')
          .padding({ left: 16, right: 16 })
        }
        .width('100%')
        .flexGrow(1)
        .justifyContent(FlexAlign.Start)
        .padding({ top: 24 })
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.background'))
  }
}
