import { router } from '@kit.ArkUI';
import { abilityAccessCtrl, common, Permissions } from '@kit.AbilityKit';
import { MicrophoneButton } from '../components/MicrophoneButton';
import { RecordingListCore } from '../components/RecordingListCore';
import { AudioRecorderManager } from '../utils/AudioRecorderManager';

@Entry
@Component
struct MainPage {
  @State currentSwiperIndex: number = 0;
  private swiperController: SwiperController = new SwiperController();
  @StorageProp('topRectHeight') topRectHeight: number = 0;
  @StorageProp('bottomRectHeight') bottomRectHeight: number = 0;

  aboutToAppear() {
    // 设置 AudioRecorderManager 上下文（用于申请长时任务）
    const context = getContext() as common.UIAbilityContext;
    AudioRecorderManager.setContext(context);
  }

  async checkMicrophonePermission(): Promise<boolean> {
    try {
      const atManager = abilityAccessCtrl.createAtManager();
      const context = getContext() as common.UIAbilityContext;
      const tokenId = context.applicationInfo.accessTokenId;
      const result = await atManager.checkAccessToken(tokenId, 'ohos.permission.MICROPHONE');
      return result === abilityAccessCtrl.GrantStatus.PERMISSION_GRANTED;
    } catch (err) {
      console.error('Failed to check permission:', err);
      return false;
    }
  }

  async requestMicrophonePermission(): Promise<boolean> {
    try {
      const atManager = abilityAccessCtrl.createAtManager();
      const context = getContext() as common.UIAbilityContext;
      const permissions: Array<Permissions> = ['ohos.permission.MICROPHONE'];
      const result = await atManager.requestPermissionsFromUser(context, permissions);
      return result.authResults[0] === abilityAccessCtrl.GrantStatus.PERMISSION_GRANTED;
    } catch (err) {
      console.error('Failed to request permission:', err);
      return false;
    }
  }

  async onStartRecording() {
    const hasPermission = await this.checkMicrophonePermission();
    if (!hasPermission) {
      const granted = await this.requestMicrophonePermission();
      if (!granted) {
        console.error('Microphone permission denied');
        return;
      }
    }

    try {
      await AudioRecorderManager.startRecording();
      // 跳转到录音页面
      router.pushUrl({ url: 'pages/RecordingPage' });
    } catch (err) {
      console.error('Failed to start recording:', err);
    }
  }

  build() {
    Stack() {
      // 底层背景色，覆盖整个屏幕（包括系统栏区域）
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor($r('app.color.background'))

      // 主内容区域
      Column({ space: 0 }) {
        Swiper(this.swiperController) {
          // 第一页：录音主界面
          Column({ space: 0 }) {
            Column({ space: 16 }) {
              MicrophoneButton({
                onButtonClick: () => {
                  this.onStartRecording();
                }
              })

              Text($r('app.string.text_start_recording'))
                .fontSize(14)
                .fontColor($r('app.color.text_secondary'))
            }
            .width('100%')
            .height('100%')
            .justifyContent(FlexAlign.Center)
            .alignItems(HorizontalAlign.Center)
          }
          .width('100%')
          .height('100%')
          .backgroundColor($r('app.color.background'))
          .hitTestBehavior(HitTestMode.Transparent)

          // 第二页：录音列表
          RecordingListCore({ showNavigation: false })
        }
        .index(this.currentSwiperIndex)
        .indicator(false)
        .loop(false)
        .duration(300)
        .curve(Curve.EaseOut)
        .onChange((index: number) => {
          this.currentSwiperIndex = index;
        })
      }
      .width('100%')
      .height('100%')
      .padding({ top: this.getUIContext().px2vp(this.topRectHeight), bottom: this.getUIContext().px2vp(this.bottomRectHeight) })
    }
    .width('100%')
    .height('100%')
  }
}
