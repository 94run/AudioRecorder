import { router, ArcList, ArcListItem, ComponentContent, LengthMetrics, UIContext } from '@kit.ArkUI';
import { NavigationHeader } from '../components/NavigationHeader';
import { RecordingItem } from '../components/RecordingItem';
import { PreferencesManager } from '../utils/PreferencesManager';
import { CloudManager } from '../utils/CloudManager';
import { FileManager } from '../utils/FileManager';
import { DeviceUtils } from '../utils/DeviceUtils';
import { picker, fileIo as fs } from '@kit.CoreFileKit';
import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import type { Recording, UserState } from '../data/models';

// 录音操作弹窗
@CustomDialog
struct RecordingActionDialog {
  controller: CustomDialogController;
  recordingName: string = '';
  onListen?: () => void;
  onSave?: () => void;
  onDelete?: () => void;

  build() {
    Column({ space: 0 }) {
      // 录音名称
      Text(this.recordingName)
        .fontSize(18)
        .fontColor($r('app.color.text_primary'))
        .fontWeight(FontWeight.Medium)
        .lineHeight(26)
        .width('100%')
        .textAlign(TextAlign.Center)

      // 收听
      Row({ space: 12 }) {
        Image($r('app.media.ic_play'))
          .width(22)
          .height(22)
          .fillColor($r('app.color.play_green'))

        Text($r('app.string.text_listen'))
          .fontSize(16)
          .fontColor($r('app.color.text_primary'))
          .flexGrow(1)
      }
      .width('100%')
      .height(52)
      .padding({ left: 16, right: 16 })
      .margin({ top: 24 })
      .borderRadius(12)
      .backgroundColor($r('app.color.button_background'))
      .onClick(() => {
        this.controller.close();
        this.onListen?.();
      })

      // 保存到本地
      Row({ space: 12 }) {
        Image($r('app.media.ic_save'))
          .width(22)
          .height(22)
          .fillColor(Color.Orange)

        Text($r('app.string.text_save_local'))
          .fontSize(16)
          .fontColor($r('app.color.text_primary'))
          .flexGrow(1)
      }
      .width('100%')
      .height(52)
      .padding({ left: 16, right: 16 })
      .margin({ top: 8 })
      .borderRadius(12)
      .backgroundColor($r('app.color.button_background'))
      .onClick(() => {
        this.controller.close();
        this.onSave?.();
      })

      // 删除
      Row({ space: 12 }) {
        Image($r('app.media.ic_delete'))
          .width(22)
          .height(22)
          .fillColor($r('app.color.delete_red'))

        Text($r('app.string.text_delete_recording'))
          .fontSize(16)
          .fontColor($r('app.color.delete_red'))
          .flexGrow(1)
      }
      .width('100%')
      .height(52)
      .padding({ left: 16, right: 16 })
      .margin({ top: 8 })
      .borderRadius(12)
      .backgroundColor($r('app.color.button_background'))
      .onClick(() => {
        this.controller.close();
        this.onDelete?.();
      })
    }
    .width('100%')
    .padding(24)
    .backgroundColor(Color.White)
    .borderRadius(20)
  }
}

// 录音列表
@Builder
function arcListHeaderBuilder() {
  Column() {
    Text($r('app.string.title_recording_list'))
      .fontColor($r('app.color.text_primary'))
      .fontSize(18)
      .fontWeight(FontWeight.Medium)
  }
  .width('100%')
  .height(50)
  .justifyContent(FlexAlign.Center)
  .alignItems(HorizontalAlign.Center)
}

@Entry
@Component
struct RecordingList {
  @State recordingList: Recording[] = [];
  @State userState: UserState = { loggedIn: false, accountName: '', avatar: '' };
  @StorageProp('topRectHeight') topRectHeight: number = 0;
  @StorageProp('bottomRectHeight') bottomRectHeight: number = 0;
  @State recordingActionsDialog: CustomDialogController | null = null;
  private context: UIContext = this.getUIContext();



  private arcListHeader: ComponentContent<Object> = new ComponentContent(this.context, wrapBuilder(arcListHeaderBuilder));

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

  // 显示录音操作弹窗
  showRecordingActions(recording: Recording) {
    const displayName = recording.name.replace('recording_', '') || '录音';
    this.recordingActionsDialog = new CustomDialogController({
      builder: RecordingActionDialog({
        recordingName: displayName,
        onListen: () => {
          router.pushUrl({
            url: `pages/RecordingDetail?id=${recording.id}`
          });
        },
        onSave: () => {
          this.saveRecording(recording);
        },
        onDelete: () => {
          this.deleteRecording(recording);
        }
      }),
      autoCancel: true,
      customStyle: true,
      alignment: DialogAlignment.Center
    });
    this.recordingActionsDialog.open();
  }

  onRecordingClick(recording: Recording) {
    // 点击时显示弹窗
    this.showRecordingActions(recording);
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

  // 保存录音到本地
  async saveRecording(recording: Recording) {
    try {
      const context = getContext(this) as common.UIAbilityContext;
      const documentPicker = new picker.DocumentViewPicker(context);

      // 统一使用 .m4a 扩展名（与录音格式一致）
      const fileName = recording.name.replace('recording_', '') + '.m4a';

      const uris: Array<string> = await documentPicker.save({
        newFileNames: [fileName],
        fileSuffixChoices: ['音频文件|.m4a']
      });

      if (uris.length > 0) {
        const destUri: string = uris[0];
        
        // 使用读写方式复制文件（picker 返回的是 content URI）
        const srcFile = fs.openSync(recording.filePath, fs.OpenMode.READ_ONLY);
        const destFile = fs.openSync(destUri, fs.OpenMode.WRITE_ONLY | fs.OpenMode.CREATE);
        
        const stat = fs.statSync(recording.filePath);
        const buffer = new ArrayBuffer(stat.size);
        fs.readSync(srcFile.fd, buffer);
        fs.writeSync(destFile.fd, buffer);
        
        fs.closeSync(srcFile);
        fs.closeSync(destFile);
        
        this.getUIContext().getPromptAction().showToast({
          message: $r('app.string.text_save_success'),
          duration: 2000
        });
      }
    } catch (err) {
      const error: BusinessError = err as BusinessError;
      if (error.code !== 13900042) {
        this.getUIContext().getPromptAction().showToast({
          message: $r('app.string.text_save_failed'),
          duration: 2000
        });
      }
    }
  }

  @Builder
  swipeActionEnd(recording: Recording) {
    Row() {
      Button('收听')
        .width(80)
        .height('100%')
        .backgroundColor($r('app.color.play_green'))
        .fontColor(Color.White)
        .fontSize(14)
        .borderRadius(0)
        .onClick(() => {
          this.onRecordingClick(recording);
        })
      
      Button('删除')
        .width(80)
        .height('100%')
        .backgroundColor($r('app.color.delete_red'))
        .fontColor(Color.White)
        .fontSize(14)
        .borderRadius(0)
        .onClick(() => {
          this.deleteRecording(recording);
        })
    }
  }

  build() {
    Column({ space: 0 }) {
      // 固定标题区域（手机/平板显示，手表隐藏）
      if (!DeviceUtils.shouldUseArcList()) {
        NavigationHeader({
          title: $r('app.string.title_recording_list'),
          showBack: true,
          onBack: () => {
            this.onBack();
          }
        })
      }

      // 可滚动区域（录音列表）
      // 根据设备类型选择列表组件：手表使用 ArcList，手机/平板使用 List
      if (DeviceUtils.shouldUseArcList()) {
        ArcList({ header: this.arcListHeader }) {
          // 云账号区域暂时隐藏
          // ArcListItem() {
          //   ...
          // }

          ForEach(this.recordingList, (recording: Recording) => {
            ArcListItem() {
              RecordingItem({
                recording: recording,
                onItemClick: () => {
                  this.onRecordingClick(recording);
                }
              })
            }
            .borderRadius(65)
            .width('90%')
            .height('130px')
            .backgroundColor($r('app.color.button_background'))
            .swipeAction({
              end: {
                builder: () => {
                  this.swipeActionEnd(recording);
                }
              }
            })
          }, (recording: Recording) => recording.id)

          if (this.recordingList.length === 0) {
            ArcListItem() {
              Column() {
                Text('暂无录音')
                  .fontSize(14)
                  .fontColor($r('app.color.text_secondary'))
              }
              .width('100%')
              .height(100)
              .justifyContent(FlexAlign.Center)
            }
            .borderRadius(65)
            .width('90%')
            .height('100px')
            .backgroundColor($r('app.color.button_background'))
          }
        }
        .space(LengthMetrics.px(10))
        .width('100%')
        .layoutWeight(1)
      } else {
        List({ space: 8 }) {
          // 云账号区域暂时隐藏
          // ListItem() {
          //   ...
          // }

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
    }
    .width('100%')
    .height('100%')
    .padding({ top: this.getUIContext().px2vp(this.topRectHeight), bottom: this.getUIContext().px2vp(this.bottomRectHeight) })
    .backgroundColor($r('app.color.background'))
  }
}
