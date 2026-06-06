import { router } from '@kit.ArkUI';
import { QrCodeDialog } from '../components/QrCodeDialog';
import type { Recording } from '../data/models';

/**
 * 二维码分享页（独立路由）
 *
 * 选用独立路由而不是 Dialog 覆盖层的原因：
 *   手表端"右滑"是系统 back 手势（直接退出应用到桌面）。
 *   用 Dialog + 自定义 PanGesture 必然与系统 back 冲突：
 *   - 自定义手势能关闭弹窗
 *   - 但系统层依然把同一次右滑识别为 back → 退出应用
 *
 * 改为独立路由后：
 *   - 系统 back 手势（实体返回键 / 右滑）天然地 router.back() 回列表
 *   - 弹窗内的"点击屏幕返回"也走 onClose → router.back()
 *   - 不需要任何自定义手势拦截
 */
@Entry
@Component
struct QrCodeShare {
  @State recording: Recording | null = null;
  // 让出系统安全区（顶部状态栏 / 底部手势区），参考 RecordingListCore 的做法
  @StorageProp('topRectHeight') topRectHeight: number = 0;
  @StorageProp('bottomRectHeight') bottomRectHeight: number = 0;

  aboutToAppear() {
    const params = router.getParams() as Record<string, Object>;
    this.recording = (params?.recording as Recording) ?? null;
  }

  build() {
    if (this.recording) {
      // 全屏展示：让 QrCodeDialog 填满安全区以内的所有空间
      // 不再额外包一层 Column / Blank / 页面级 padding，避免内容被反复缩进
      QrCodeDialog({
        visible: true,
        recording: this.recording,
        onClose: () => {
          router.back();
        }
      })
        // 整个页面的背景与 QrCodeDialog 一致，避免让出安全区后看到不协调的色块
        .backgroundColor($r('app.color.button_background'))
        .padding({
          top: this.getUIContext().px2vp(this.topRectHeight),
          bottom: this.getUIContext().px2vp(this.bottomRectHeight)
        })
    } else {
      // 参数缺失：直接返回列表
      Column() {
        Text('录音不存在')
          .fontSize(16)
          .fontColor($r('app.color.text_secondary'))
      }
      .width('100%')
      .height('100%')
      .justifyContent(FlexAlign.Center)
      .alignItems(HorizontalAlign.Center)
      .onAppear(() => {
        setTimeout(() => {
          router.back();
        }, 500);
      })
    }
  }
}
