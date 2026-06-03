import { router } from '@kit.ArkUI';
import { abilityAccessCtrl, common, Permissions } from '@kit.AbilityKit';
import { MicrophoneButton } from '../components/MicrophoneButton';
import { RecordingListContent } from './RecordingListContent';

@Entry
@Component
struct MainPage {
  @State currentTime: string = '';
  @State currentSwiperIndex: number = 0;
  private timerInterval: number = -1;
  private swiperController: SwiperController = new SwiperController();

  aboutToAppear() {
    this.updateTime();
    this.timerInterval = setInterval(() => {
      this.updateTime();
    }, 1000);
  }

  aboutToDisappear() {
    if (this.timerInterval !== -1) {
      clearInterval(this.timerInterval);
      this.timerInterval = -1;
    }
  }

  updateTime() {
    const now = new Date();
    const hours = now.getHours().toString().padStart(2, '0');
    const mins = now.getMinutes().toString().padStart(2, '0');
    this.currentTime = `${hours}:${mins}`;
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
    router.pushUrl({ url: 'pages/RecordingPage' });
  }

  build() {
    Column({ space: 0 }) {
      Swiper(this.swiperController) {
        // 第一页：录音主界面
        Column({ space: 0 }) {
          Row() {
            Text(this.currentTime)
              .fontSize(24)
              .fontColor($r('app.color.text_primary'))
              .fontWeight(FontWeight.Lighter)
          }
          .width('100%')
          .height(80)
          .justifyContent(FlexAlign.Center)
          .padding({ top: 20 })

          Column({ space: 16 }) {
            Text($r('app.string.title_recording'))
              .fontSize(20)
              .fontColor($r('app.color.text_primary'))
              .fontWeight(FontWeight.Medium)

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
          .flexGrow(1)
          .justifyContent(FlexAlign.Center)
          .alignItems(HorizontalAlign.Center)

          Row() {
            Image($r('app.media.ic_arrow_right'))
              .width(24)
              .height(24)
              .fillColor($r('app.color.text_secondary'))
          }
          .width('100%')
          .height(60)
          .justifyContent(FlexAlign.End)
          .padding({ right: 20 })
        }
        .width('100%')
        .height('100%')
        .backgroundColor($r('app.color.background'))
        .hitTestBehavior(HitTestMode.Transparent)

        // 第二页：录音列表
        RecordingListContent()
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
  }
}
