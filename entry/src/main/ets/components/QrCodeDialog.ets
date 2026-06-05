import { TransferManager, TransferState, TransferProgress } from '../utils/TransferManager';
import type { Recording } from '../data/models';
import { LengthMetricsUnit, LengthUnit } from '@kit.ArkUI';

/**
 * 二维码下载弹窗（手表端）
 * 显示下载链接二维码，手机扫码即可下载录音文件
 *
 * 使用方式：
 *   QrCodeDialog({ visible: $showQrCode, recording: selectedRecording })
 */
@ComponentV2
export struct QrCodeDialog {
  @Param visible: boolean = false;
  @Param recording: Recording | null = null;
  @Event onClose: () => void = () => {};

  @Local qrUrl: string = '';
  @Local statusMessage: string = '';
  @Local currentState: TransferState = TransferState.IDLE;
  @Local isUrlReady: boolean = false;  // ✅ 新增URL就绪标志


  aboutToAppear(): void {
    if (this.visible && this.recording) {
      this.isUrlReady = false;
      this.startDownloadService();
    }
  }

  async startDownloadService(): Promise<void> {
    if (!this.recording) {
      return;
    }

    const manager = TransferManager.getInstance();
    const url = await manager.startServer(this.recording, (progress: TransferProgress) => {
      this.statusMessage = progress.message;
      this.currentState = progress.state;
      // ✅ 只在有效URL时更新
      if (progress.downloadUrl && progress.downloadUrl.length > 0) {
        this.qrUrl = progress.downloadUrl;
        this.isUrlReady = true;
      }
    });

    if (url && url.length > 0) {
      this.qrUrl = url;
      this.isUrlReady = true;
    }
  }

  async closeDialog(): Promise<void> {
    await TransferManager.getInstance().stopServer();
    this.onClose();
    this.qrUrl = '';
    this.statusMessage = '';
    this.currentState = TransferState.IDLE;
  }

  build() {
    // 全屏遮罩 + 二维码面板
    if (this.visible) {
      Column({ space: 12 }) {
      // 标题
      Text('扫码传输')
        .fontColor($r('app.color.text_primary'))
        .fontSize(18)
        .fontWeight(FontWeight.Bold)

      // 二维码区域
      Column({ space: 8 }) {
        if (this.isUrlReady && this.qrUrl.length > 0) {
          QRCode(this.qrUrl)
            .width(100)
            .height(100)
            .color('#000000')
            .backgroundColor('#FFFFFF')
        } else {
          // 加载中占位
          LoadingProgress()
            .width(50)
            .height(50)
          Text(this.statusMessage)
            .fontSize(14)
        }
      }
      .width(120)
      .height(120)
      .borderRadius(16)
      .backgroundColor(Color.White)
      .justifyContent(FlexAlign.Center)
      .alignItems(HorizontalAlign.Center)
      .margin({top: -5})

      // 状态提示文字
      Text(this.getStatusText())
        .fontColor($r('app.color.text_secondary'))
        .fontSize(12)
        .textAlign(TextAlign.Center)
        .maxLines(2)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .margin({top: -5})
    }
    .width('100%')
    .height('100%')
    .padding(20)
    .borderRadius(24)
    .backgroundColor($r('app.color.button_background'))
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
    // 点击遮罩关闭
    .onClick(() => {
      this.closeDialog();
    })
    }
  }

  private getStatusText(): string {
    switch (this.currentState) {
      case TransferState.STARTING:
        return '正在获取网络地址...';
      case TransferState.WAITING:
        return '请用手机扫描上方二维码\n确保手机与手表在同一网络';
      case TransferState.TRANSFERRING:
        return this.statusMessage;
      case TransferState.SUCCESS:
        return '传输完成！';
      case TransferState.FAILED:
        return this.statusMessage;
      default:
        return this.statusMessage;
    }
  }
}
