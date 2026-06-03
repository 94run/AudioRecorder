import { router } from '@kit.ArkUI';
import { NavigationHeader } from '../components/NavigationHeader';
import { CloudManager } from '../utils/CloudManager';

@Entry
@Component
struct CloudLogin {
  @State isLoggingIn: boolean = false;
  @StorageProp('topRectHeight') topRectHeight: number = 0;
  @StorageProp('bottomRectHeight') bottomRectHeight: number = 0;

  onBack() {
    router.back();
  }

  async onLogin() {
    this.isLoggingIn = true;
    const success = await CloudManager.login();
    if (success) {
      router.back();
    }
    this.isLoggingIn = false;
  }

  build() {
    Column({ space: 0 }) {
      NavigationHeader({
        title: $r('app.string.title_cloud_login'),
        showBack: true,
        onBack: () => {
          this.onBack();
        }
      })

      Column({ space: 24 }) {
        Stack({ alignContent: Alignment.Center }) {
          Circle({ width: 80, height: 80 })
            .fill($r('app.color.button_background'))

          Image($r('app.media.ic_cloud'))
            .width(40)
            .height(40)
            .fillColor($r('app.color.cloud_blue'))
        }

        Column({ space: 8 }) {
          Text($r('app.string.text_login_huawei'))
            .fontSize(18)
            .fontColor($r('app.color.text_primary'))
            .fontWeight(FontWeight.Medium)

          Text($r('app.string.text_login_desc'))
            .fontSize(12)
            .fontColor($r('app.color.text_secondary'))
            .textAlign(TextAlign.Center)
        }
        .width('80%')
        .alignItems(HorizontalAlign.Center)

        Button(this.isLoggingIn ? '登录中...' : $r('app.string.text_login'))
          .width('70%')
          .height(44)
          .backgroundColor($r('app.color.cloud_blue'))
          .fontSize(16)
          .fontColor(Color.White)
          .borderRadius(22)
          .enabled(!this.isLoggingIn)
          .onClick(() => {
            this.onLogin();
          })
      }
      .width('100%')
      .flexGrow(1)
      .justifyContent(FlexAlign.Center)
      .alignItems(HorizontalAlign.Center)
    }
    .width('100%')
    .height('100%')
    .padding({ top: this.getUIContext().px2vp(this.topRectHeight), bottom: this.getUIContext().px2vp(this.bottomRectHeight) })
    .backgroundColor($r('app.color.background'))
  }
}
