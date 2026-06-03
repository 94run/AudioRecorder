import { router } from '@kit.ArkUI';
import { RecordingItem } from '../components/RecordingItem';
import { PreferencesManager } from '../utils/PreferencesManager';
import { CloudManager } from '../utils/CloudManager';
import type { Recording, UserState } from '../data/models';

@Component
export struct RecordingListContent {
  @State recordingList: Recording[] = [];
  @State userState: UserState = { loggedIn: false, accountName: '', avatar: '' };
  @StorageProp('topRectHeight') topRectHeight: number = 0;
  @StorageProp('bottomRectHeight') bottomRectHeight: number = 0;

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

  onRecordingClick(recording: Recording) {
    // 点击直接跳转到播放界面
    router.pushUrl({
      url: `pages/RecordingDetail?id=${recording.id}`
    });
  }

  build() {
    Column({ space: 0 }) {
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
        }, (recording: Recording) => recording.id)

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
      .layoutWeight(1)
      .padding({ left: 8, right: 8 })
    }
    .width('100%')
    .height('100%')
    .padding({ top: this.getUIContext().px2vp(this.topRectHeight), bottom: this.getUIContext().px2vp(this.bottomRectHeight) })
  }
}