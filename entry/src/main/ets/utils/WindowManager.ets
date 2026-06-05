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
  // 跟踪当前屏幕常亮状态：true=常亮已开启、false=已恢复休眠
  // 用于避免对 setWindowKeepScreenOn 的重复调用 + 业务层做幂等判断
  private static currentKeepScreenOn: boolean = false;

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

  /**
   * 设置屏幕常亮（用于文件传输等需要长时间保持屏幕点亮的场景）
   * 规范使用：仅在必要场景（文件传输、视频播放等）下开启；
   *          场景结束后必须恢复为 false，避免被系统识别为非规范使用
   *
   * 幂等性：如果当前状态与目标状态相同，会跳过实际调用，避免无意义的 IPC
   *
   * @param on true=保持屏幕常亮，false=恢复系统默认休眠策略
   */
  static async setKeepScreenOn(on: boolean): Promise<void> {
    if (!WindowManager.mainWindow) {
      hilog.warn(DOMAIN, TAG, 'mainWindow is null, cannot setKeepScreenOn');
      return;
    }
    // 幂等：状态未变化时跳过系统调用
    if (WindowManager.currentKeepScreenOn === on) {
      hilog.info(DOMAIN, TAG, `setKeepScreenOn(${on}) skipped (already in this state)`);
      return;
    }
    try {
      await WindowManager.mainWindow.setWindowKeepScreenOn(on);
      WindowManager.currentKeepScreenOn = on;
      hilog.info(DOMAIN, TAG, `setKeepScreenOn(${on}) success`);
    } catch (err) {
      hilog.error(DOMAIN, TAG, `setKeepScreenOn(${on}) failed: %{public}s`, JSON.stringify(err));
    }
  }

  /**
   * 强制关闭屏幕常亮（业务层兜底）
   * 与 setKeepScreenOn(false) 行为一致，但语义更明确，调用方明确知道是「兜底复位」
   * 用于：服务异常退出、App 退后台、组件销毁等需要无条件恢复系统休眠策略的场景
   */
  static async forceResetKeepScreenOn(): Promise<void> {
    if (!WindowManager.mainWindow) {
      return;
    }
    if (!WindowManager.currentKeepScreenOn) {
      return; // 已经是关闭状态，无需操作
    }
    try {
      await WindowManager.mainWindow.setWindowKeepScreenOn(false);
      WindowManager.currentKeepScreenOn = false;
      hilog.info(DOMAIN, TAG, 'forceResetKeepScreenOn success (screen-on cleared)');
    } catch (err) {
      hilog.error(DOMAIN, TAG, `forceResetKeepScreenOn failed: %{public}s`, JSON.stringify(err));
    }
  }

  /**
   * 查询当前是否处于屏幕常亮状态（业务层判断用）
   */
  static isKeepScreenOn(): boolean {
    return WindowManager.currentKeepScreenOn;
  }
}
