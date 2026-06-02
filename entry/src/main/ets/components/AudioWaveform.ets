@Component
export struct AudioWaveform {
  @State bars: number[] = [];
  isAnimating: boolean = true;
  private animationTimer: number = -1;

  aboutToAppear() {
    this.generateBars();
    if (this.isAnimating) {
      this.startAnimation();
    }
  }

  aboutToDisappear() {
    this.stopAnimation();
  }

  generateBars() {
    this.bars = Array.from({ length: 20 }, () => Math.random() * 30 + 10);
  }

  startAnimation() {
    this.animationTimer = setInterval(() => {
      this.bars = this.bars.map(() => Math.random() * 30 + 10);
    }, 100) as unknown as number;
  }

  stopAnimation() {
    if (this.animationTimer !== -1) {
      clearInterval(this.animationTimer);
      this.animationTimer = -1;
    }
  }

  build() {
    Row({ space: 3 }) {
      ForEach(this.bars, (height: number, index: number) => {
        Column() {
          Blank()
          Rectangle({ width: 4, height: height })
            .fill($r('app.color.primary_color'))
            .borderRadius(2)
            .animation({ duration: 100, curve: Curve.Linear })
        }
        .height(60)
      })
    }
    .width('100%')
    .justifyContent(FlexAlign.Center)
  }
}
