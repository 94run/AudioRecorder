@Component
export struct MicrophoneButton {
  @State isPressed: boolean = false;
  onButtonClick: () => void = () => {};
  onLongPress: () => void = () => {};

  build() {
    Column({ space: 8 }) {
      Stack({ alignContent: Alignment.Center }) {
        Circle({ width: 120, height: 120 })
          .fill($r('app.color.primary_color'))
          .opacity(this.isPressed ? 0.8 : 1)
          .scale({ x: this.isPressed ? 0.95 : 1, y: this.isPressed ? 0.95 : 1 })
          .animation({ duration: 100, curve: Curve.EaseOut })

        Image($r('app.media.ic_microphone'))
          .width(50)
          .height(50)
          .fillColor(Color.White)
      }
      .gesture(
        LongPressGesture({ repeat: false })
          .onAction(() => {
            this.onLongPress();
          })
          .onActionEnd(() => {
            // 长按结束
          })
      )
      .onClick(() => {
        this.isPressed = true;
        setTimeout(() => {
          this.isPressed = false;
          this.onButtonClick();
        }, 100);
      })
    }
  }
}
