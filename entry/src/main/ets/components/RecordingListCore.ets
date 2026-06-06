import { router, ArcList, ArcListItem, ComponentContent, LengthMetrics, UIContext } from '@kit.ArkUI';
import { NavigationHeader } from '../components/NavigationHeader';
import { RecordingItem } from '../components/RecordingItem';
import { QrCodeDialog } from '../components/QrCodeDialog';
import { PreferencesManager } from '../utils/PreferencesManager';
import { CloudManager } from '../utils/CloudManager';
import { FileManager } from '../utils/FileManager';
import { DeviceUtils } from '../utils/DeviceUtils';
import { picker, fileIo as fs } from '@kit.CoreFileKit';
import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import type { Recording, UserState } from '../data/models';

// 录音列表核心组件（可复用）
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

@Component
export struct RecordingListCore {
  @State recordingList: Recording[] = [];
  @State userState: UserState = { loggedIn: false, accountName: '', avatar: '' };
  @StorageProp('topRectHeight') topRectHeight: number = 0;
  @StorageProp('bottomRectHeight') bottomRectHeight: number = 0;
  // 二维码弹窗状态
  @State showQrCode: boolean = false;
  @State selectedRecording: Recording | null = null;
  private context: UIContext = this.getUIContext();
  // 是否显示导航头（在 Swiper 中使用时可以隐藏）
  showNavigation: boolean = true;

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

  onRecordingClick(recording: Recording) {
    // 点击直接跳转到播放界面
    router.pushUrl({
      url: 'pages/RecordingDetail',
      params: {
        id: recording.id
      }
    });
  }

  // 显示二维码弹窗，扫码传输到手机
  onTransferRecording(recording: Recording) {
    this.selectedRecording = recording;
    this.showQrCode = true;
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
      // 手表端显示"传到手机"（绿色），手机端显示"保存"（绿色）
      Button(DeviceUtils.shouldUseArcList() ? '分享' : '保存')
        .width(60)
        .height('100%')
        .backgroundColor($r('app.color.play_green'))
        .fontColor(Color.White)
        .fontSize(14)
        .borderRadius({topLeft:0,topRight:0,bottomLeft:0,bottomRight:0})
        .onClick(() => {
          this.onTransferRecording(recording);
          // if (DeviceUtils.shouldUseArcList()) {
          //   // 手表端：碰一碰传到手机
          //
          // } else {
          //   // 手机端：保存
          //   this.saveRecording(recording);
          // }
        })
      
      // 删除按钮
      Button('删除')
        .width(60)
        .height('100%')
        .backgroundColor($r('app.color.delete_red'))
        .fontColor(Color.White)
        .fontSize(14)
        .borderRadius({topLeft:0,topRight: 65, bottomRight: 65, bottomLeft: 0})
        .onClick(() => {
          this.deleteRecording(recording);
        })
    }
    // 手表端：整个Row容器右侧圆角65，配合clip裁剪实现只有右侧圆角效果
    // 手机端：直角
    .borderRadius(DeviceUtils.shouldUseArcList() ? { topRight: 65, bottomRight: 65 } : 0)
    .clip(true)
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      // 主内容
      Column({ space: 0 }) {
      // 固定标题区域（手机/平板显示，手表隐藏）
      // 在 Swiper 中使用时可以通过 showNavigation 控制是否显示
      if (!DeviceUtils.shouldUseArcList() && this.showNavigation) {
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
            .clip(true)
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
              .height('100%')
              .justifyContent(FlexAlign.Center)
              .alignItems(HorizontalAlign.Center)
            }
            .borderRadius(65)
            .width('90%')
            .height('100px')
            .backgroundColor($r('app.color.button_background'))
          }
        }
        .id('arcList')
        .space(LengthMetrics.px(10))
        .width('100%')
        .layoutWeight(1)
        .focusable(true)
        .focusOnTouch(true)
        .defaultFocus(true)
        .onAppear(()=>{
          try {
            this.getUIContext().getFocusController().requestFocus('arcList');
          } catch (error) {
            // TODO: Implement error handling.
          }
        })
      } else {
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

    // 二维码下载弹窗（覆盖层）
    if (this.showQrCode) {
      QrCodeDialog({
        visible: this.showQrCode,
        recording: this.selectedRecording,
        onClose: () => {
          this.showQrCode = false;
        }
      })
    }
  }
  .width('100%')
  .height('100%')
  }
}
