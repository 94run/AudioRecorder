import { TransferManager, TransferState, TransferProgress } from '../utils/TransferManager';
import type { Recording } from '../data/models';

/**
 * 二维码下载弹窗（手表端）
 *
 * UI 状态机：
 *   STARTING / WAITING       → 加载动画
 *   WAITING + URL 就绪      → 显示二维码（等待手机扫码）
 *   READY_TO_DOWNLOAD       → 圆形进度图（手机已连接，等待用户点击下载）
 *   TRANSFERRING            → 圆形进度图（实时百分比 + 蓝色环 #2D7DFF）
 *   SUCCESS                 → 圆形进度图（100% + 绿色环 #22C55E）
 *   FAILED                  → 圆形进度图（红色环 #FF4D4F + 取消提示）
 *
 * 设计规范（来自设计稿）：
 *   - 圆形进度图尺寸：width=140, height=140（严格）
 *   - 进度条粗细：约 8px（140px 半径的 12% ≈ 8.4px）
 *   - 标题"扫码传输"位于圆形图正上方，保持原有样式（fontSize=18, Bold）
 *   - 进度百分比（32px → 缩放到 20px）颜色与进度环同色
 */

// 动画时长：进度变化的过渡时间（ms）
const ANIM_DURATION_MS: number = 300;
// 进度环粗细：140 / 2 * 12% ≈ 8.4px，取 8px
const RING_STROKE_WIDTH_VP: number = 8;
// 状态颜色（按设计稿）
const COLOR_DOWNLOADING: string = '#2D7DFF';   // 下载中 - 蓝
const COLOR_COMPLETE: string = '#22C55E';      // 完成 - 绿
const COLOR_CANCELLED: string = '#FF4D4F';     // 取消/失败 - 红
const COLOR_DEFAULT: string = '#3A3A3C';       // 默认/未开始 - 灰
const COLOR_RING_TRACK: string = '#1F2937';    // 进度环底色（深灰）

@ComponentV2
export struct QrCodeDialog {
  @Param visible: boolean = false;
  @Param recording: Recording | null = null;
  @Event onClose: () => void = () => {};

  @Local qrUrl: string = '';
  @Local statusMessage: string = '';
  @Local currentState: TransferState = TransferState.IDLE;
  @Local isUrlReady: boolean = false;
  @Local percent: number = 0;                 // 当前显示的百分比（用于文字）
  @Local animatedPercent: number = 0;          // 驱动 Progress 动画的目标值
  @Local fileName: string = '';
  @Local lastUpdateTime: number = 0;           // 节流：避免 1 帧内多次更新

  aboutToAppear(): void {
    if (this.visible && this.recording) {
      this.resetState();
      this.startDownloadService();
    }
  }

  aboutToDisappear(): void {
    // 兜底：组件销毁时强制关闭屏幕常亮（保险，正常流程 stopServer 也会处理）
    this.stopAndCleanup();
  }

  private resetState(): void {
    this.qrUrl = '';
    this.statusMessage = '';
    this.fileName = '';
    this.percent = 0;
    this.animatedPercent = 0;
    this.currentState = TransferState.IDLE;
    this.isUrlReady = false;
    this.lastUpdateTime = 0;
  }

  async startDownloadService(): Promise<void> {
    if (!this.recording) {
      return;
    }

    const manager = TransferManager.getInstance();
    const url = await manager.startServer(this.recording, (progress: TransferProgress) => {
      // 1) 状态/提示文本
      this.statusMessage = progress.message;
      const prevState = this.currentState;
      this.currentState = progress.state;
      if (progress.fileName) {
        this.fileName = progress.fileName;
      }

      // 2) URL 就绪标记
      if (progress.downloadUrl && progress.downloadUrl.length > 0) {
        this.qrUrl = progress.downloadUrl;
        this.isUrlReady = true;
      }

      // 3) 计算本次需要动画到的目标值
      const targetPercent = this.computeTargetPercent(progress.state, progress.percent);

      // 4) 帧节流：同一帧内多个回调只更新一次，避免 animateTo 抖动
      const now = Date.now();
      const needAnimate = targetPercent !== this.animatedPercent
        || this.currentState !== prevState;
      if (needAnimate && (now - this.lastUpdateTime >= 16)) {
        this.lastUpdateTime = now;
        this.animatePercentChange(targetPercent);
      }
    });

    if (url && url.length > 0) {
      this.qrUrl = url;
      this.isUrlReady = true;
    }
  }

  /**
   * 使用 animateTo 触发百分比平滑过渡
   * 注：Progress 组件的 value 变化会在 animateTo 上下文中自动插值过渡
   */
  private animatePercentChange(target: number): void {
    animateTo({ duration: ANIM_DURATION_MS, curve: Curve.EaseInOut }, () => {
      this.animatedPercent = target;
      this.percent = target;
    });
  }

  /**
   * 计算环形应该显示的百分比
   * - SUCCESS → 100（绿色满环）
   * - FAILED  → 100（红色满环，符合设计稿"取消"状态的完整红圈）
   * - 其他    → rawPercent（限制在 0~100）
   */
  private computeTargetPercent(state: TransferState, rawPercent: number): number {
    if (state === TransferState.SUCCESS || state === TransferState.FAILED) {
      return 100;
    }
    if (rawPercent < 0) {
      return 0;
    }
    if (rawPercent > 100) {
      return 100;
    }
    return Math.round(rawPercent);
  }

  private async stopAndCleanup(): Promise<void> {
    try {
      await TransferManager.getInstance().stopServer();
    } catch (e) {
      // ignore
    }
  }

  async closeDialog(): Promise<void> {
    await this.stopAndCleanup();
    this.onClose();
    this.resetState();
  }

  // ==================== 视觉计算 ====================

  private shouldShowProgressRing(): boolean {
    return this.currentState === TransferState.READY_TO_DOWNLOAD
      || this.currentState === TransferState.TRANSFERRING
      || this.currentState === TransferState.SUCCESS
      || this.currentState === TransferState.FAILED;
  }

  /** 进度环主色（前景填充色） */
  private getRingColor(): string {
    switch (this.currentState) {
      case TransferState.TRANSFERRING:
        return COLOR_DOWNLOADING;
      case TransferState.SUCCESS:
        return COLOR_COMPLETE;
      case TransferState.FAILED:
        return COLOR_CANCELLED;
      case TransferState.READY_TO_DOWNLOAD:
      default:
        return COLOR_DEFAULT;
    }
  }

  /** 是否在环形中心展示百分比文字 */
  private shouldShowPercent(): boolean {
    return this.currentState === TransferState.TRANSFERRING
      || this.currentState === TransferState.SUCCESS;
  }

  /** 环形中心的状态描述（位于标题正下方） */
  private getCenterStatusText(): string {
    switch (this.currentState) {
      case TransferState.READY_TO_DOWNLOAD:
        return '请在浏览器\n点击下载！';
      case TransferState.TRANSFERRING:
        return '下载中';
      case TransferState.SUCCESS:
        return '下载完成';
      case TransferState.FAILED:
        return '浏览器已经\n取消下载！';
      default:
        return '';
    }
  }

  // ==================== UI 渲染 ====================

  build() {
    if (this.visible) {
      Column({ space: 0 }) {
        if (this.shouldShowProgressRing()) {
          this.ProgressRingView()
        } else if (this.isUrlReady && this.qrUrl.length > 0) {
          this.QrCodeView()
        } else {
          this.LoadingView()
        }
      }
      .width('100%')
      .height('100%')
      .padding(20)
      .borderRadius(24)
      .backgroundColor($r('app.color.button_background'))
      .justifyContent(FlexAlign.Center)
      .alignItems(HorizontalAlign.Center)
      // 点击空白区域关闭
      .onClick(() => {
        this.closeDialog();
      })
    }
  }

  /**
   * 圆形下载进度图
   * 布局：标题(正上方) + 140x140 圆环（内部含状态文字 + 可选百分比）
   */
  @Builder
  ProgressRingView() {
    Column({ space: 12 }) {
      // 标题：保持原有样式，定位在圆形图正上方
      Text('扫码传输')
        .fontColor($r('app.color.text_primary'))
        .fontSize(18)
        .fontWeight(FontWeight.Bold)
        .textAlign(TextAlign.Center)
        .width('100%')

      // 圆形进度图（严格 140x140）
      // Stack 仅支持 alignContent（在构造函数中设置），不接 justifyContent/alignItems
      Stack({ alignContent: Alignment.Center }) {
        // 进度环本体
        Progress({
          value: this.animatedPercent,
          total: 100,
          type: ProgressType.Ring
        })
          .width(140)
          .height(140)
          .style({ strokeWidth: RING_STROKE_WIDTH_VP })
          .color(this.getRingColor())
          .backgroundColor(COLOR_RING_TRACK)

        // 环形中心文字（状态 + 可选百分比）
        Column({ space: 4 }) {
          Text(this.getCenterStatusText())
            .fontSize(13)
            .fontColor(Color.White)
            .fontWeight(FontWeight.Regular)
            .textAlign(TextAlign.Center)
            .maxLines(2)
            .lineHeight(16)

          if (this.shouldShowPercent()) {
            Text(`${this.percent}%`)
              .fontSize(20)
              .fontColor(this.getRingColor())
              .fontWeight(FontWeight.Bold)
              .textAlign(TextAlign.Center)
              .margin({ top: 2 })
          }
        }
        .alignItems(HorizontalAlign.Center)
        .width('75%')
        .padding({ left: 4, right: 4 })
      }
      .width(160)
      .height(160)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Center)
    // 禁止子元素点击穿透到外层关闭
    .onClick(() => {})
  }

  /**
   * QR 码视图（WAITING 状态，URL 已就绪但手机尚未扫码）
   */
  @Builder
  QrCodeView() {
    Column({ space: 12 }) {
      Text('扫码传输')
        .fontColor($r('app.color.text_primary'))
        .fontSize(18)
        .fontWeight(FontWeight.Bold)
        .textAlign(TextAlign.Center)
        .width('100%')

      Column({ space: 8 }) {
        QRCode(this.qrUrl)
          .width(100)
          .height(100)
          .color('#000000')
          .backgroundColor('#FFFFFF')
      }
      .width(120)
      .height(120)
      .borderRadius(16)
      .backgroundColor(Color.White)
      .justifyContent(FlexAlign.Center)
      .alignItems(HorizontalAlign.Center)
      .margin({top: -5})

      Text('请用手机扫描上方二维码\n确保手机与手表在同一网络')
        .fontSize(12)
        .fontColor($r('app.color.text_secondary'))
        .textAlign(TextAlign.Center)
        .maxLines(2)
        .lineHeight(16)
        .margin({top: -5})
    }
    .width('100%')
    .alignItems(HorizontalAlign.Center)
    .onClick(() => {})
  }

  /**
   * 加载视图（STARTING 状态）
   */
  @Builder
  LoadingView() {
    Column({ space: 12 }) {
      Text('扫码传输')
        .fontColor($r('app.color.text_primary'))
        .fontSize(18)
        .fontWeight(FontWeight.Bold)
        .textAlign(TextAlign.Center)
        .width('100%')

      LoadingProgress()
        .width(40)
        .height(40)
        .color($r('app.color.text_primary'))

      Text(this.statusMessage || '正在准备...')
        .fontSize(13)
        .fontColor($r('app.color.text_secondary'))
        .textAlign(TextAlign.Center)
        .maxLines(2)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Center)
    .onClick(() => {})
  }
}
