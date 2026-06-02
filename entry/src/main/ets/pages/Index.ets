import { router } from '@kit.ArkUI';
import { common } from '@kit.AbilityKit';
import { PreferencesManager } from '../utils/PreferencesManager';

@Entry
@Component
struct Index {
  @State isLoading: boolean = true;
  private context: common.UIAbilityContext = getContext(this) as common.UIAbilityContext;

  aboutToAppear() {
    this.initializeApp();
  }

  async initializeApp() {
    await PreferencesManager.init(this.context);
    router.replaceUrl({ url: 'pages/MainPage' });
  }

  build() {
    Column() {
      Text($r('app.string.EntryAbility_label'))
        .fontSize(18)
        .fontColor($r('app.color.text_primary'))
        .fontWeight(FontWeight.Medium)

      LoadingProgress()
        .width(40)
        .height(40)
        .color($r('app.color.primary_color'))
        .margin({ top: 16 })
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.background'))
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
  }
}
