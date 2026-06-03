import { deviceInfo } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';

const DOMAIN = 0x0000;
const TAG = 'DeviceUtils';

/**
 * 设备类型工具类
 * 用于检测当前设备类型，以便选择合适的UI组件
 */
export class DeviceUtils {
  private static cachedDeviceType: string | null = null;

  /**
   * 获取设备类型
   * 返回值：'phone' | 'tablet' | 'wearable' | 'liteWearable' | 'tv' | 'car' 等
   */
  static getDeviceType(): string {
    if (DeviceUtils.cachedDeviceType) {
      return DeviceUtils.cachedDeviceType;
    }

    try {
      DeviceUtils.cachedDeviceType = deviceInfo.deviceType;
      hilog.info(DOMAIN, TAG, 'Device type: %{public}s', DeviceUtils.cachedDeviceType);
    } catch (err) {
      hilog.error(DOMAIN, TAG, 'Failed to get device type: %{public}s', JSON.stringify(err));
      DeviceUtils.cachedDeviceType = 'unknown';
    }

    return DeviceUtils.cachedDeviceType;
  }

  /**
   * 判断是否为可穿戴设备（手表）
   */
  static isWearable(): boolean {
    const deviceType = DeviceUtils.getDeviceType();
    return deviceType === 'wearable' || deviceType === 'liteWearable';
  }

  /**
   * 判断是否为手机
   */
  static isPhone(): boolean {
    return DeviceUtils.getDeviceType() === 'phone';
  }

  /**
   * 判断是否为平板
   */
  static isTablet(): boolean {
    return DeviceUtils.getDeviceType() === 'tablet';
  }

  /**
   * 判断是否应该使用 ArcList（圆形屏幕设备）
   */
  static shouldUseArcList(): boolean {
    return DeviceUtils.isWearable();
  }
}
