import { TransferManager, TransferState, TransferProgress } from '../utils/TransferManager';
import type { Recording } from '../data/models';

/**
 * 二维码下载弹窗（手表端）
 *
 * UI 状态机：
 *   STARTING / WAITING       → 加载动画
 *   WAITING + URL 就绪       → 显示二维码（等待手机扫码）
 *   TRANSFERRING             → 圆形进度图（实时百分比 + 蓝色环 #2D7DFF）
 *   SUCCESS                  → 圆形进度图（100% + 绿色环 #22C55E）
 *   FAILED                   → 圆形进度图（红色环 #FF4D4F + 取消提示）
 *   TIMEOUT                  → 圆形进度图（红色环 #FF4D4F + 1分钟无扫码提示）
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
  @Local isClosing: boolean = false;           // 防重入：避免多次点击触发多次关闭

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
    // 防重入：避免用户连点/双击触发多次 stopServer 和 onClose
    if (this.isClosing) {
      return;
    }
    this.isClosing = true;
    try {
      await this.stopAndCleanup();
      this.onClose();
      this.resetState();
    } finally {
      this.isClosing = false;
    }
  }

  /**
   * 是否为"任务结束"状态
   * 仅这 3 种状态支持点击屏幕中心返回录音列表：
   *   - SUCCESS   → 传输完成
   *   - FAILED    → 传输失败 / 浏览器取消下载
   *   - TIMEOUT   → 1 分钟内无人扫码，提示用户重新分享
   * 其他状态（STARTING / WAITING / TRANSFERRING）点击不响应，
   * 防止误操作中断传输流程
   */
  private isTerminalState(): boolean {
    return this.currentState === TransferState.SUCCESS
      || this.currentState === TransferState.FAILED
      || this.currentState === TransferState.TIMEOUT;
  }

  // ==================== 视觉计算 ====================

  private shouldShowProgressRing(): boolean {
    return this.currentState === TransferState.TRANSFERRING
      || this.currentState === TransferState.SUCCESS
      || this.currentState === TransferState.FAILED
      || this.currentState === TransferState.TIMEOUT;
  }

  /** 进度环主色（前景填充色） */
  private getRingColor(): string {
    switch (this.currentState) {
      case TransferState.TRANSFERRING:
        return COLOR_DOWNLOADING;
      case TransferState.SUCCESS:
        return COLOR_COMPLETE;
      case TransferState.FAILED:
      case TransferState.TIMEOUT:
        return COLOR_CANCELLED;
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
      case TransferState.TRANSFERRING:
        return '下载中';
      case TransferState.SUCCESS:
        return '下载完成';
      case TransferState.FAILED:
        return '浏览器已\n取消下载！';
      case TransferState.TIMEOUT:
        return '扫码超时\n请重新分享！';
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
      .backgroundColor($r('app.color.button_background'))
      .justifyContent(FlexAlign.Center)
      .alignItems(HorizontalAlign.Center)
      // 注意：外层 Column 不再注册全局 onClick
      // 关闭行为下沉到 ProgressRingView 中，仅在终止状态（SUCCESS/FAILED）响应点击
      // 防止 STARTING/WAITING/TRANSFERRING 阶段被误触关闭
      // 返回上层路由由外层 QrCodeShare 页通过系统 back 手势 / onClose 统一处理，
      // 这里不再注册自定义 PanGesture，避免与手表系统 back（右滑）冲突导致退出应用
    }
  }

  /**
   * 圆形下载进度图
   * 布局：标题(正上方) + 140x140 圆环（内部含状态文字 + 可选百分比）+ 终止状态提示
   *
   * 交互：仅在 SUCCESS / FAILED 状态下点击屏幕（任意位置）触发 closeDialog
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
            .fontSize(16)
            .fontColor(Color.White)
            .fontWeight(FontWeight.Regular)
            .textAlign(TextAlign.Center)
            .maxLines(2)
            .lineHeight(32)

          if (this.shouldShowPercent()) {
            Text(`${this.percent}%`)
              .fontSize(24)
              .fontColor(this.getRingColor())
              .fontWeight(FontWeight.Bold)
              .textAlign(TextAlign.Center)
              .margin({ top: 4 })
          }
        }
        .alignItems(HorizontalAlign.Center)
        .width('75%')
        .padding({ left: 4, right: 4 })
      }
      .width(160)
      .height(160)

      // 终止状态：显示"点击屏幕返回"提示，给用户明确的操作引导
      if (this.isTerminalState()) {
        Text('点击屏幕返回')
          .fontSize(12)
          .fontColor($r('app.color.text_secondary'))
          .textAlign(TextAlign.Center)
          .margin({ top: -12 })
          .animation({ duration: 200, curve: Curve.EaseIn })
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Center)
    // 关键交互：仅在终止状态响应点击
    // 进行中状态（TRANSFERRING）点击无效，
    // 防止用户误触中断 100MB 大文件传输
    .onClick(() => {
      if (this.isTerminalState()) {
        this.closeDialog();
      }
    })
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
    // WAITING 状态不响应点击（用户应在手机上操作）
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
    // STARTING 状态不响应点击（IP 获取中，避免中断）
  }
}
