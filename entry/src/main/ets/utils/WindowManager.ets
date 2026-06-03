import { window } from '@kit.ArkUI';
import { common } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';

const DOMAIN = 0x0000;
const TAG = 'WindowManager';

/**
 * 窗口管理器
 * 负责管理沉浸式状态栏和导航栏
 */
export class WindowManager {
  private static mainWindow: window.Window | null = null;
  private static isImmersiveSet: boolean = false;

  /**
   * 设置主窗口引用
   */
  static setMainWindow(mainWindow: window.Window): void {
    WindowManager.mainWindow = mainWindow;
    WindowManager.setupImmersiveMode();
  }

  /**
   * 设置沉浸式模式
   */
  static async setupImmersiveMode(): Promise<void> {
    if (!WindowManager.mainWindow) {
      hilog.warn(DOMAIN, TAG, 'mainWindow is null, cannot setup immersive mode');
      return;
    }

    try {
      // 1. 设置全屏布局
      await WindowManager.mainWindow.setWindowLayoutFullScreen(true);
      
      // 2. 设置系统栏为透明背景 + 白色内容
      const sysBarProps: window.SystemBarProperties = {
        statusBarColor: '#00000000',
        navigationBarColor: '#00000000',
        statusBarContentColor: '#FFFFFF',
        navigationBarContentColor: '#FFFFFF'
      };
      await WindowManager.mainWindow.setWindowSystemBarProperties(sysBarProps);

      // 3. 获取并存储避让区域高度
      const topRect = WindowManager.mainWindow.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM).topRect;
      const bottomRect = WindowManager.mainWindow.getWindowAvoidArea(window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR).bottomRect;
      AppStorage.setOrCreate('topRectHeight', topRect.height);
      AppStorage.setOrCreate('bottomRectHeight', bottomRect.height);

      // 4. 注册避让区变化监听
      WindowManager.mainWindow.on('avoidAreaChange', (data) => {
        if (data.type === window.AvoidAreaType.TYPE_SYSTEM) {
          AppStorage.setOrCreate('topRectHeight', data.area.topRect.height);
        } else if (data.type === window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR) {
          AppStorage.setOrCreate('bottomRectHeight', data.area.bottomRect.height);
        }
      });

      WindowManager.isImmersiveSet = true;
      hilog.info(DOMAIN, TAG, 'Immersive mode setup successfully');
    } catch (err) {
      hilog.error(DOMAIN, TAG, 'Failed to setup immersive mode: %{public}s', JSON.stringify(err));
    }
  }

  /**
   * 确保沉浸式模式已设置
   * 如果未设置，则重新设置
   */
  static async ensureImmersiveMode(): Promise<void> {
    if (!WindowManager.isImmersiveSet || !WindowManager.mainWindow) {
      hilog.warn(DOMAIN, TAG, 'Immersive mode not set, attempting to re-setup');
      return;
    }
    
    // 重新设置系统栏属性以确保生效
    try {
      const sysBarProps: window.SystemBarProperties = {
        statusBarColor: '#00000000',
        navigationBarColor: '#00000000',
        statusBarContentColor: '#FFFFFF',
        navigationBarContentColor: '#FFFFFF'
      };
      await WindowManager.mainWindow.setWindowSystemBarProperties(sysBarProps);
      hilog.info(DOMAIN, TAG, 'Immersive mode re-applied successfully');
    } catch (err) {
      hilog.error(DOMAIN, TAG, 'Failed to re-apply immersive mode: %{public}s', JSON.stringify(err));
    }
  }

  /**
   * 获取主窗口
   */
  static getMainWindow(): window.Window | null {
    return WindowManager.mainWindow;
  }
}
