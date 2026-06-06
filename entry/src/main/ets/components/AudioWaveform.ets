/**
 * 音频波形组件
 *
 * 支持两种模式：
 * - recording：实时录音模式。左侧真实柱（28 Column）+ 中间红线 + 右侧"幽灵"装饰柱（24 Column）。
 *              依赖 @State bars / ghostBars。
 * - playback：播放模式。基于已录制的振幅包络，使用 Canvas + CanvasRenderingContext2D 直接绘制：
 *              单一 Canvas（共 WINDOW_BAR_COUNT=78 根柱 = 39 过去 + 39 未来），
 *              过去柱 globalAlpha=1.0，未来柱 globalAlpha=0.6，越界柱不绘制（globalAlpha=0），
 *              红色中线指示器作为 Stack 叠加层压在 Canvas 中央。
 *
 * 布局：
 * - 录音模式：左 Row（真实柱）+ 中 Stack（红色指示器）+ 右 Row（幽灵柱）
 * - 播放模式：外层 Stack 包裹（单 Canvas 波形 + 居中定位的红色指示器叠加层）
 *
 * 性能说明（播放模式）：
 * - Canvas 内部状态不走 @State 响应式，无 78 元素追踪
 * - 1 次 clearRect + 78 次 fillRect，无属性级动画
 * - 重绘入口：Canvas onReady / onAreaChange / onPositionChange / onPlaybackChange / onDurationChange
 */

/**
 * 播放窗口数据：heights[i] = 第 i 根柱的高度(vp)，opacities[i] = 第 i 根柱的 globalAlpha
 * ArkTS 不支持对象字面量作为类型声明 + 不支持解构赋值，故独立成 class
 */
class PlaybackWindow {
  heights: number[] = [];
  opacities: number[] = [];
}

@Component
export struct AudioWaveform {
  // 模式
  @Prop @Watch('onModeChange') mode: 'recording' | 'playback' = 'recording';

  // 录音模式：实时音量（0-100）
  @Prop @Watch('onVolumeChange') currentVolume: number = 0;

  // 播放模式：振幅包络数据（约 10Hz 采样），undefined/空数组时回退到装饰波形
  @Prop @Watch('onPlaybackChange') amplitudes?: number[];

  // 播放模式：当前播放位置（秒）
  @Prop @Watch('onPositionChange') currentPosition: number = 0;

  // 播放模式：录音总时长（秒），用于在播放端反推真实采样率，
  // 消除录音端 30ms×3 ≈ 11.11Hz 与硬编码 10Hz 之间的累积时间偏差
  @Prop @Watch('onDurationChange') duration: number = 0;

  // 录音模式：左侧真实柱
  @State bars: number[] = [];
  // 录音模式：右侧幽灵柱
  @State ghostBars: number[] = [];

  // 播放模式：Canvas 渲染上下文（不走 @State 响应式，避免 78 元素追踪开销）
  private canvasSettings: RenderingContextSettings = new RenderingContextSettings(true);
  private canvasContext: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.canvasSettings);
  // Canvas 柱布局常量（与原 Column 方案保持视觉一致）
  private readonly barWidth: number = 1.5;              // 单根柱宽(vp)
  private readonly barGap: number = 1;                  // 柱间距(vp)

  // 尺寸常量（设计稿规范）
  private readonly barCount: number = 28;            // 中间竖线左侧真实柱数（录音模式）
  private readonly ghostBarCount: number = 24;        // 中间竖线右侧"幽灵"柱数（录音模式）
  private readonly maxHeight: number = 56;           // 真实柱最大柱高(vp)
  private readonly minHeight: number = 6;            // 真实柱最小柱高(vp)
  private readonly ghostMinHeight: number = 4;       // 幽灵柱最小柱高(vp)
  private readonly ghostMaxHeight: number = 12;      // 幽灵柱最大柱高(vp)
  private readonly sideGap: number = 6;              // 左右柱与指示器的间距(vp)
  private readonly edgePadding: number = 14;         // 波形图与屏幕左右边缘的间距(vp)
  private readonly SAMPLE_RATE: number = 10;         // 振幅采样率（Hz，fallback 用）
  private readonly FUTURE_DURATION: number = 5;      // 未来预测时长（秒）

  // 播放模式：单窗口模型常量（39 过去 + 39 未来）
  private readonly WINDOW_BAR_COUNT: number = 78;     // 39 过去 + 39 未来
  private readonly HALF_WINDOW: number = 39;         // WINDOW_BAR_COUNT / 2

  private prevVolume: number = 0;
  private ghostScrollOffset: number = 0;             // 幽灵柱滚动偏移（每次更新 +1）

  // 颜色常量
  private static readonly COLOR_BAR: string = '#FFFFFF';       // 波形柱颜色（白色）
  private static readonly COLOR_INDICATOR: string = '#FF3B30'; // 红线指示器

  aboutToAppear(): void {
    // 录音模式状态初始化
    this.bars = new Array(this.barCount).fill(this.minHeight);
    this.refreshGhostBars();
    // 播放模式由 Canvas onReady 自动触发首次绘制
  }

  /** 模式变化回调 */
  onModeChange(): void {
    if (this.mode === 'playback') {
      this.drawPlaybackBars();
    } else {
      this.refreshGhostBars();
    }
  }

  /** 录音模式：声音数据更新回调：左侧真实柱更新 + 右侧幽灵柱左移 */
  onVolumeChange(): void {
    if (this.mode !== 'recording') {
      return;
    }

    // 1. 平滑处理真实音量（系数更低以提高对声音变化的响应）
    const smoothFactor: number = 0.4;
    const smoothedVolume: number =
      this.prevVolume * (1 - smoothFactor) + this.currentVolume * smoothFactor;
    this.prevVolume = smoothedVolume;

    // 2. 更新左侧真实柱：push 到数组末尾（中间竖线位置），shift 丢弃最左
    const normalizedVolume: number = Math.min(100, Math.max(0, smoothedVolume));
    const barHeight: number =
      this.minHeight + (normalizedVolume / 100) * (this.maxHeight - this.minHeight);
    const newBars: number[] = [...this.bars];
    newBars.shift();
    newBars.push(barHeight);
    this.bars = newBars;

    // 3. 推进幽灵柱滚动偏移（整组重算高度，呈现正弦波向左流动）
    this.ghostScrollOffset++;
    this.refreshGhostBars();
  }

  /** 播放模式：振幅数据变化回调 */
  onPlaybackChange(): void {
    if (this.mode === 'playback') {
      this.drawPlaybackBars();
    }
  }

  /** 播放模式：当前位置变化回调 */
  onPositionChange(): void {
    if (this.mode === 'playback') {
      this.drawPlaybackBars();
    }
  }

  /** 播放模式：录音时长变化回调（duration 改变后会重新推算有效采样率） */
  onDurationChange(): void {
    if (this.mode === 'playback') {
      this.drawPlaybackBars();
    }
  }

  /**
   * 振幅（0-100）→ 柱高（vp）
   */
  private calculateBarHeight(amplitude: number): number {
    const normalized: number = Math.min(100, Math.max(0, amplitude));
    return this.minHeight + (normalized / 100) * (this.maxHeight - this.minHeight);
  }

  /**
   * 计算播放窗口数据（不触碰 @State，纯计算）：
   * - 整条 Row 共 WINDOW_BAR_COUNT 根柱（默认 78 = 39 过去 + 39 未来）
   * - 第 i 根柱对应的振幅索引：sampleIndex = currentSampleIndex - (HALF_WINDOW - 1 - i)
   *   i=0 → 最早过去；i=HALF_WINDOW-1 → 当前；i=HALF_WINDOW → 下一刻；i=WINDOW_BAR_COUNT-1 → 最远未来
   * - 高度：若 sampleIndex 在 [0, amplitudes.length) 内则用真实振幅；越界则填 minHeight
   * - opacity：越界 → 0（不展示）；过去区（i < HALF_WINDOW）→ 1.0；未来区（i ≥ HALF_WINDOW）→ 0.6
   * - 无振幅数据 fallback：所有柱填充 ghost 装饰值 + opacity = 0.4
   *
   * 关键：用振幅数组长度与录音总时长反推真实采样率，
   * 消除录音端 30ms×3 ≈ 11.11Hz 与硬编码 SAMPLE_RATE=10Hz 之间的累积偏差。
   * 公式：每秒有多少个采样 = 总采样数 / 总秒数
   */
  private computePlaybackWindow(): PlaybackWindow {
    const heights: number[] = new Array(this.WINDOW_BAR_COUNT);
    const opacities: number[] = new Array(this.WINDOW_BAR_COUNT);

    if (!this.amplitudes || this.amplitudes.length === 0) {
      // 无振幅数据：使用 ghost 装饰柱填充（用 currentPosition 推进相位）
      const fallbackOffset: number = Math.floor(this.currentPosition * this.SAMPLE_RATE);
      for (let i = 0; i < this.WINDOW_BAR_COUNT; i++) {
        heights[i] = this.ghostBarHeightAt(i, fallbackOffset);
        opacities[i] = 0.4;
      }
    } else {
      // 关键修复：实时反推真实采样率（取代硬编码 10Hz）
      // 录音端 30ms × 3 = 90ms 抽样 → 实际 ≈ 11.11Hz
      // 之前的 currentSampleIndex = floor(t × 10) 会在 60s 处偏差约 6 秒
      const effectiveSampleRate: number = this.duration > 0
        ? this.amplitudes.length / this.duration
        : this.SAMPLE_RATE;

      const currentSampleIndex: number = Math.floor(this.currentPosition * effectiveSampleRate);

      for (let i = 0; i < this.WINDOW_BAR_COUNT; i++) {
        const sampleIndex: number = currentSampleIndex - (this.HALF_WINDOW - 1 - i);
        if (sampleIndex < 0 || sampleIndex >= this.amplitudes.length) {
          // 越界柱：高度填 minHeight，opacity = 0（不展示）
          heights[i] = this.minHeight;
          opacities[i] = 0;
        } else {
          heights[i] = this.calculateBarHeight(this.amplitudes[sampleIndex]);
          opacities[i] = i < this.HALF_WINDOW ? 1.0 : 0.6;
        }
      }
    }

    // ArkTS：return 显式 class 实例，不直接 return 字面量
    const result: PlaybackWindow = new PlaybackWindow();
    result.heights = heights;
    result.opacities = opacities;
    return result;
  }

  /**
   * 播放模式 Canvas 绘制：
   * - 入口：Canvas onReady / onAreaChange / onPositionChange / onPlaybackChange / onDurationChange
   * - 流程：clearRect → computePlaybackWindow → 循环 fillRect（每根柱按 opacity 设 globalAlpha）
   * - 布局：78 根柱水平居中（与原 Column 方案视觉一致：1.5vp 宽 + 1vp 间距）
   * - 性能：1 次 clearRect + 78 次 fillRect，无属性动画，无 @State 追踪
   */
  private drawPlaybackBars(): void {
    const ctx: CanvasRenderingContext2D = this.canvasContext;
    if (!ctx) {
      return;
    }
    const totalWidth: number = ctx.width;
    const totalHeight: number = ctx.height;
    if (totalWidth <= 0 || totalHeight <= 0) {
      return;
    }

    // 清空画布
    ctx.clearRect(0, 0, totalWidth, totalHeight);

    // ArkTS：显式成员访问，禁用解构赋值
    const window: PlaybackWindow = this.computePlaybackWindow();
    const heights: number[] = window.heights;
    const opacities: number[] = window.opacities;

    // 柱布局计算：总宽 = 78*1.5vp + 77*1vp = 194vp
    const totalBarsWidth: number = this.WINDOW_BAR_COUNT * this.barWidth + (this.WINDOW_BAR_COUNT - 1) * this.barGap;
    const startX: number = (totalWidth - totalBarsWidth) / 2;

    ctx.fillStyle = AudioWaveform.COLOR_BAR;
    for (let i = 0; i < this.WINDOW_BAR_COUNT; i++) {
      const opacity: number = opacities[i];
      if (opacity <= 0) {
        continue; // 越界柱不绘制
      }
      const x: number = startX + i * (this.barWidth + this.barGap);
      const barH: number = heights[i];
      const y: number = (totalHeight - barH) / 2;
      ctx.globalAlpha = opacity;
      ctx.fillRect(x, y, this.barWidth, barH);
    }
    ctx.globalAlpha = 1.0;
  }

  /**
   * 幽灵柱高度：index + scrollOffset 作为正弦波相位，
   * 每次 scrollOffset++ 时整组波形相位统一前进，形成"向左滚动"视觉。
   */
  private ghostBarHeightAt(index: number, offset: number): number {
    const phase: number = (index + offset) * 0.45;
    const wave: number = (Math.sin(phase) + 1) / 2;
    return this.ghostMinHeight + wave * (this.ghostMaxHeight - this.ghostMinHeight);
  }

  /** 幽灵柱透明度（录音模式）：从指示器向右侧线性渐隐（中间亮，右端隐没） */
  private ghostBarOpacityAt(index: number): number {
    const total: number = this.ghostBarCount;
    const ratio: number = index / (total - 1);
    return 0.6 * (1 - ratio);
  }

  /** 刷新幽灵柱数组（重新计算所有柱高度） */
  private refreshGhostBars(): void {
    const newGhostBars: number[] = new Array(this.ghostBarCount);
    for (let i = 0; i < this.ghostBarCount; i++) {
      newGhostBars[i] = this.ghostBarHeightAt(i, this.ghostScrollOffset);
    }
    this.ghostBars = newGhostBars;
  }

  build() {
    Column() {
      Row() {
        if (this.mode === 'playback') {
          // 播放模式：Canvas 直接绘制（单组件，1 次 clearRect + 78 次 fillRect）
          Stack({ alignContent: Alignment.TopStart }) {
            // Canvas 波形（78 根柱通过 fillRect 居中绘制）
            Canvas(this.canvasContext)
              .width('100%')
              .height(this.maxHeight)
              .onReady(() => this.drawPlaybackBars())
              .onAreaChange(() => this.drawPlaybackBars())

            // 红色指示器叠加层（居中）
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
            .position({ x: '50%', y: 0 })
            .markAnchor({ x: 3, y: 0 })
          }
          .width('100%')
          .height(this.maxHeight)
        } else {
          // 录音模式：左 Row（真实柱）+ 中 Stack（红色指示器）+ 右 Row（幽灵柱）
          // 左半屏：音波柱（最新柱紧贴指示器）
          Row({ space: 2 }) {
            ForEach(this.bars, (item: number) => {
              Column()
                .width(2)
                .height(item)
                .backgroundColor(AudioWaveform.COLOR_BAR)
                .borderRadius(1)
                .animation({ duration: 30, curve: Curve.EaseOut })
            })
          }
          .height(this.maxHeight)
          .layoutWeight(1)
          .alignItems(VerticalAlign.Center)
          .justifyContent(FlexAlign.End)
          .padding({ right: this.sideGap }) // 与指示器保持距离

          // 中间竖直参考线指示器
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

          // 右半屏：装饰性"幽灵"柱（左对齐，正弦波从指示器向右侧渐隐、滚动）
          Row({ space: 2 }) {
            ForEach(this.ghostBars, (item: number, index: number) => {
              Column()
                .width(2)
                .height(item)
                .backgroundColor(AudioWaveform.COLOR_BAR)
                .borderRadius(1)
                .opacity(this.ghostBarOpacityAt(index))
                .animation({ duration: 30, curve: Curve.EaseOut })
            })
          }
          .height(this.maxHeight)
          .layoutWeight(1)
          .alignItems(VerticalAlign.Center)
          .justifyContent(FlexAlign.Start)
          .padding({ left: this.sideGap })
        }
      }
      .width('100%')
      .height(this.maxHeight)
    }
    .width('100%')
    .height(this.maxHeight)
    .padding({ left: this.edgePadding, right: this.edgePadding }) // 波形图与屏幕左右两边留出更宽间距
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
  }
}
