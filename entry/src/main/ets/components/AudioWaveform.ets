/**
 * 音频波形组件
 *
 * 滑动窗口向左滚动，垂直居中显示（上下对称）
 */
@Component
export struct AudioWaveform {
  @Prop @Watch('onVolumeChange') currentVolume: number = 0;
  @State bars: number[] = [];

  // 尺寸常量（设计稿规范）
  private readonly barCount = 57;       // 总柱子数
  private readonly maxHeight = 56;      // 最大柱高(vp)
  private readonly minHeight = 6;       // 最小柱高(vp)
  private prevVolume: number = 0;

  // 颜色常量
  private static readonly COLOR_BAR: string = '#FFFFFF';     // 波形柱颜色（白色）
  private static readonly COLOR_INDICATOR: string = '#FF3B30'; // 红线指示器

  aboutToAppear(): void {
    this.bars = new Array(this.barCount).fill(this.minHeight);
  }

  /** 声音数据更新回调：滑动窗口向左滚动 */
  onVolumeChange(): void {
    const smoothFactor = 0.85;
    const smoothedVolume = this.prevVolume * (1 - smoothFactor) + this.currentVolume * smoothFactor;
    this.prevVolume = smoothedVolume;

    const normalizedVolume = Math.min(100, Math.max(0, smoothedVolume));
    const barHeight = this.minHeight + (normalizedVolume / 100) * (this.maxHeight - this.minHeight);

    // 标准滑动窗口：移除最左侧，新值从右侧进入
    const newBars: number[] = [...this.bars];
    newBars.shift();
    newBars.push(barHeight);
    this.bars = newBars;
  }

  build() {
    Column() {
      // 波形区域（居中展示）
      Stack({ alignContent: Alignment.Center }) {
        // 波形柱状图（垂直居中 → 上下对称）
        Row({ space: 2 }) {
          ForEach(this.bars, (item: number) => {
            Column()
              .width(2)
              .height(item)
              .backgroundColor(AudioWaveform.COLOR_BAR)
              .borderRadius(1)
          })
        }
        .width('100%')
        .height(this.maxHeight)
        .alignItems(VerticalAlign.Center)

        // 红色位置指示线（两端带圆点，向下延伸避免被声波遮挡）
        Stack() {
          Row()
            .width(1.5)
            .height(this.maxHeight + 2)
            .backgroundColor(AudioWaveform.COLOR_INDICATOR)
            .margin({ top: 3 })
          Circle()
            .width(5)
            .height(5)
            .fill(AudioWaveform.COLOR_INDICATOR)
            .position({ x: 0.5, y: this.maxHeight + 3 })
        }
        .width(6)
        .height(this.maxHeight + 10)
      }
      .width('100%')
      .height(this.maxHeight)
    }
    .width('100%')
    .height(this.maxHeight)
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
  }
}
