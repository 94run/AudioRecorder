@Component
export struct AudioWaveform {
  @Prop @Watch('onVolumeChange') currentVolume: number = 0;
  @State bars: number[] = [];
  private readonly barCount = 20;
  private readonly maxHeight = 50;
  private readonly minHeight = 5;

  aboutToAppear() {
    // 初始化所有柱子为最小高度
    this.bars = new Array(this.barCount).fill(this.minHeight);
  }

  onVolumeChange() {
    // 根据音量生成波形
    const normalizedVolume = Math.min(100, Math.max(0, this.currentVolume));
    const targetHeight = this.minHeight + (normalizedVolume / 100) * (this.maxHeight - this.minHeight);
    
    // 生成新的波形数据，中间高两边低
    const newBars: number[] = [];
    for (let i = 0; i < this.barCount; i++) {
      // 计算位置权重，中间位置权重最大
      const position = i / (this.barCount - 1);
      const centerWeight = 1 - Math.abs(position - 0.5) * 1.5;
      
      // 添加随机波动使波形更自然
      const randomFactor = 0.7 + Math.random() * 0.6;
      
      // 计算最终高度
      const height = targetHeight * centerWeight * randomFactor;
      newBars.push(Math.max(this.minHeight, Math.min(this.maxHeight, height)));
    }
    
    this.bars = newBars;
  }

  build() {
    Row({ space: 3 }) {
      ForEach(this.bars, (height: number, index: number) => {
        Column() {
          Blank()
          Column()
            .width(4)
            .height(height)
            .backgroundColor($r('app.color.primary_color'))
            .borderRadius(2)
            .animation({ duration: 80, curve: Curve.EaseOut })
        }
        .height(60)
      })
    }
    .width('100%')
    .justifyContent(FlexAlign.Center)
  }
}
