@Component
export struct NavigationHeader {
  title: ResourceStr = '';
  showBack: boolean = true;
  onBack: () => void = () => {};

  build() {
    Row({ space: 12 }) {
      if (this.showBack) {
        Image($r('app.media.ic_arrow_left'))
          .width(24)
          .height(24)
          .fillColor($r('app.color.text_primary'))
          .onClick(() => {
            this.onBack();
          })
      } else {
        Blank()
          .width(24)
      }

      Text(this.title)
        .fontSize(18)
        .fontColor($r('app.color.text_primary'))
        .fontWeight(FontWeight.Medium)
        .flexGrow(1)

      Blank()
        .width(24)
    }
    .width('100%')
    .height(56)
    .padding({ left: 16, right: 16 })
    .backgroundColor($r('app.color.background'))
  }
}
