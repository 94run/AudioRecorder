@Component
export struct MicrophoneButton {
  @State isPressed: boolean = false;
  onButtonClick: () => void = () => {};
  onLongPress: () => void = () => {};

  build() {
    Column({ space: 8 }) {
      Stack({ alignContent: Alignment.Center }) {
        Circle({ width: 96, height: 96 })
          .fill($r('app.color.primary_color'))
          .opacity(this.isPressed ? 0.8 : 1)
          .scale({ x: this.isPressed ? 0.95 : 1, y: this.isPressed ? 0.95 : 1 })
          .animation({ duration: 100, curve: Curve.EaseOut })

        Image($r('app.media.luyin'))
          .width(40)
          .height(40)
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
        // 立即触发回调，避免 setTimeout 100ms 延迟
        this.onButtonClick();
        // 视觉反馈独立于回调，使用更短的回弹时间
        this.isPressed = true;
        setTimeout(() => {
          this.isPressed = false;
        }, 80);
      })
    }
  }
}
