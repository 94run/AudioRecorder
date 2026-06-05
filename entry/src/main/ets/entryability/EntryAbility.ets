import { AbilityConstant, UIAbility, Want } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { window } from '@kit.ArkUI';
import { WindowManager } from '../utils/WindowManager';

const DOMAIN = 0x0000;

export default class EntryAbility extends UIAbility {
  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    hilog.info(DOMAIN, 'AudioRecorder', '%{public}s', 'Ability onCreate');
  }

  onDestroy(): void {
    hilog.info(DOMAIN, 'AudioRecorder', '%{public}s', 'Ability onDestroy');
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    hilog.info(DOMAIN, 'AudioRecorder', '%{public}s', 'Ability onWindowStageCreate');

    // 获取主窗口并设置沉浸式状态栏
    const mainWindow = windowStage.getMainWindowSync();
    WindowManager.setMainWindow(mainWindow);

    windowStage.loadContent('pages/Index', (err) => {
      if (err.code) {
        hilog.error(DOMAIN, 'AudioRecorder', 'Failed to load content: %{public}s', JSON.stringify(err));
        return;
      }
      hilog.info(DOMAIN, 'AudioRecorder', 'Succeeded in loading the content.');
    });
  }

  onWindowStageDestroy(): void {
    hilog.info(DOMAIN, 'AudioRecorder', '%{public}s', 'Ability onWindowStageDestroy');
  }

  onForeground(): void {
    hilog.info(DOMAIN, 'AudioRecorder', '%{public}s', 'Ability onForeground');
    // 应用回到前台时，确保沉浸式模式生效
    WindowManager.ensureImmersiveMode();
  }

  onBackground(): void {
    hilog.info(DOMAIN, 'AudioRecorder', '%{public}s', 'Ability onBackground');
    // App 退后台时无条件关闭屏幕常亮，避免后台计时器在 setWindowKeepScreenOn(true) 状态下浪费手表电量
    WindowManager.forceResetKeepScreenOn();
  }
}
