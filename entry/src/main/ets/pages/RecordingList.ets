import { router } from '@kit.ArkUI';
import { NavigationHeader } from '../components/NavigationHeader';
import { RecordingItem } from '../components/RecordingItem';
import { PreferencesManager } from '../utils/PreferencesManager';
import { CloudManager } from '../utils/CloudManager';
import { FileManager } from '../utils/FileManager';
import type { Recording, UserState } from '../data/models';

@Entry
@Component
struct RecordingList {
  @State recordingList: Recording[] = [];
  @State userState: UserState = { loggedIn: false, accountName: '', avatar: '' };

  aboutToAppear() {
    this.loadRecordings();
    this.loadUserState();
  }

  async loadRecordings() {
    const list = await PreferencesManager.getRecordingList();
    this.recordingList = list;
  }

  async loadUserState() {
    const state = await CloudManager.getUserState();
    this.userState = state;
  }

  onBack() {
    router.back();
  }

  onCloudClick() {
    router.pushUrl({ url: 'pages/CloudLogin' });
  }

  onRecordingClick(recording: Recording) {
    router.pushUrl({
      url: `pages/RecordingDetail?id=${recording.id}`
    });
  }

  async deleteRecording(recording: Recording) {
    try {
      // 从列表中删除
      const index = this.recordingList.findIndex(item => item.id === recording.id);
      if (index !== -1) {
        this.recordingList.splice(index, 1);
        await PreferencesManager.saveRecordingList(this.recordingList);
      }
      
      // 删除文件
      await FileManager.deleteFile(recording.filePath);
    } catch (err) {
      console.error('Failed to delete recording:', err);
    }
  }

  @Builder
  swipeActionEnd(recording: Recording) {
    Row() {
      Button('收听')
        .width(80)
        .height('100%')
        .backgroundColor($r('app.color.primary_color'))
        .fontColor(Color.White)
        .fontSize(14)
        .onClick(() => {
          this.onRecordingClick(recording);
        })
      
      Button('删除')
        .width(80)
        .height('100%')
        .backgroundColor($r('app.color.delete_red'))
        .fontColor(Color.White)
        .fontSize(14)
        .onClick(() => {
          this.deleteRecording(recording);
        })
    }
  }

  build() {
    Column({ space: 0 }) {
      NavigationHeader({
        title: $r('app.string.title_recording_list'),
        showBack: true,
        onBack: () => {
          this.onBack();
        }
      })

      Column({ space: 8 }) {
        Row({ space: 12 }) {
          Image($r('app.media.ic_cloud'))
            .width(32)
            .height(32)
            .fillColor($r('app.color.cloud_blue'))

          Column({ space: 2 }) {
            Text(this.userState.loggedIn ? this.userState.accountName : $r('app.string.text_not_logged_in'))
              .fontSize(16)
              .fontColor($r('app.color.text_primary'))
              .fontWeight(FontWeight.Medium)

            Text($r('app.string.text_login_huawei'))
              .fontSize(12)
              .fontColor($r('app.color.text_secondary'))
          }
          .flexGrow(1)

          Image($r('app.media.ic_arrow_right'))
            .width(20)
            .height(20)
            .fillColor($r('app.color.text_secondary'))
        }
        .width('100%')
        .height(64)
        .padding({ left: 16, right: 16 })
        .backgroundColor($r('app.color.button_background'))
        .onClick(() => {
          this.onCloudClick();
        })
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 16 })

      List({ space: 8 }) {
        ForEach(this.recordingList, (recording: Recording) => {
          ListItem() {
            RecordingItem({
              recording: recording,
              onItemClick: () => {
                this.onRecordingClick(recording);
              }
            })
          }
          .swipeAction({
            end: {
              builder: () => {
                this.swipeActionEnd(recording);
              }
            }
          })
        })

        if (this.recordingList.length === 0) {
          ListItem() {
            Column() {
              Text('暂无录音')
                .fontSize(14)
                .fontColor($r('app.color.text_secondary'))
            }
            .width('100%')
            .height(100)
            .justifyContent(FlexAlign.Center)
          }
        }
      }
      .width('100%')
      .flexGrow(1)
      .padding({ left: 8, right: 8 })
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.background'))
  }
}
