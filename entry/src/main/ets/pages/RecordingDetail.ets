import { router } from '@kit.ArkUI';
import { NavigationHeader } from '../components/NavigationHeader';
import { PreferencesManager } from '../utils/PreferencesManager';
import { FileManager } from '../utils/FileManager';
import { CloudManager } from '../utils/CloudManager';
import { AudioManager } from '../utils/AudioManager';
import { picker, fileIo as fs } from '@kit.CoreFileKit';
import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import type { Recording } from '../data/models';

@Entry
@Component
struct RecordingDetail {
  @State recording: Recording | null = null;
  @State isPlaying: boolean = false;
  @State isUploading: boolean = false;
  @State isUploaded: boolean = false;
  @State isSaving: boolean = false;
  @StorageProp('topRectHeight') topRectHeight: number = 0;
  @StorageProp('bottomRectHeight') bottomRectHeight: number = 0;

  aboutToAppear() {
    this.loadRecording();
    AudioManager.setOnStateChange((state: string) => {
      this.isPlaying = state === 'playing';
    });
  }

  aboutToDisappear() {
    AudioManager.release();
  }

  async loadRecording() {
    const params = router.getParams() as Record<string, string>;
    const id = params?.id;
    const list = await PreferencesManager.getRecordingList();
    const found = list.find(r => r.id === id) || null;
    this.recording = found;
    if (found) {
      this.isUploaded = found.uploaded;
      // 检查是否已在播放此文件
      this.isPlaying = AudioManager.isPlayingFile(found.filePath);
    }
  }

  onBack() {
    AudioManager.release();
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

  async onPlay() {
    if (!this.recording) return;
    try {
      await AudioManager.play(this.recording.filePath);
    } catch (err) {
      console.error('Failed to play recording:', err);
    }
  }

  async onSaveToLocal() {
    if (!this.recording || this.isSaving) return;
    this.isSaving = true;
    try {
      const context = getContext(this) as common.UIAbilityContext;
      const documentPicker = new picker.DocumentViewPicker(context);

      // 统一使用 .m4a 扩展名（与录音格式一致）
      const fileName = this.recording.name.replace('recording_', '') + '.m4a';

      // 调用系统保存对话框
      const uris: Array<string> = await documentPicker.save({
        newFileNames: [fileName],
        fileSuffixChoices: ['音频文件|.m4a']
      });

      if (uris.length > 0) {
        const destUri: string = uris[0];
        
        // 使用读写方式复制文件（picker 返回的是 content URI）
        const srcFile = fs.openSync(this.recording.filePath, fs.OpenMode.READ_ONLY);
        const destFile = fs.openSync(destUri, fs.OpenMode.WRITE_ONLY | fs.OpenMode.CREATE);
        
        const stat = fs.statSync(this.recording.filePath);
        const buffer = new ArrayBuffer(stat.size);
        fs.readSync(srcFile.fd, buffer);
        fs.writeSync(destFile.fd, buffer);
        
        fs.closeSync(srcFile);
        fs.closeSync(destFile);
        
        // 显示成功提示
        this.getUIContext().getPromptAction().showToast({
          message: $r('app.string.text_save_success'),
          duration: 2000
        });
      }
    } catch (err) {
      const error: BusinessError = err as BusinessError;
      console.error('Failed to save recording:', JSON.stringify(error));
      if (error.code !== 13900042) { // 用户取消不算错误
        this.getUIContext().getPromptAction().showToast({
          message: $r('app.string.text_save_failed'),
          duration: 2000
        });
      }
    } finally {
      this.isSaving = false;
    }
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

            Row({ space: 12 }) {
              Image($r('app.media.ic_save'))
                .width(24)
                .height(24)
                .fillColor('#FF9800')

              Text($r('app.string.text_save_local'))
                .fontSize(14)
                .fontColor($r('app.color.text_primary'))
                .flexGrow(1)

              Text(this.isSaving ? '保存中...' : $r('app.string.text_save'))
                .fontSize(14)
                .fontColor('#FF9800')
            }
            .width('100%')
            .height(56)
            .padding({ left: 16, right: 16 })
            .backgroundColor($r('app.color.button_background'))
            .onClick(() => {
              this.onSaveToLocal();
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
    .padding({ top: this.getUIContext().px2vp(this.topRectHeight), bottom: this.getUIContext().px2vp(this.bottomRectHeight) })
    .backgroundColor($r('app.color.background'))
  }
}
