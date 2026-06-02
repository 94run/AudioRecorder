import { hilog } from '@kit.PerformanceAnalysisKit';
import { PreferencesManager } from './PreferencesManager';
import type { UserState, Recording } from '../data/models';

const DOMAIN = 0x0000;

export class CloudManager {
  static async login(): Promise<boolean> {
    try {
      const userState: UserState = {
        loggedIn: true,
        accountName: '华为云用户',
        avatar: ''
      };
      await PreferencesManager.saveUserState(userState);
      hilog.info(DOMAIN, 'CloudManager', 'Cloud login success');
      return true;
    } catch (err) {
      hilog.error(DOMAIN, 'CloudManager', 'Failed to login: %{public}s', JSON.stringify(err));
      return false;
    }
  }

  static async logout(): Promise<void> {
    try {
      const userState: UserState = {
        loggedIn: false,
        accountName: '',
        avatar: ''
      };
      await PreferencesManager.saveUserState(userState);
      hilog.info(DOMAIN, 'CloudManager', 'Cloud logout success');
    } catch (err) {
      hilog.error(DOMAIN, 'CloudManager', 'Failed to logout: %{public}s', JSON.stringify(err));
    }
  }

  static async uploadRecording(recording: Recording): Promise<boolean> {
    try {
      hilog.info(DOMAIN, 'CloudManager', 'Uploading recording: %{public}s', recording.id);
      await new Promise<void>(resolve => setTimeout(resolve, 2000));
      return true;
    } catch (err) {
      hilog.error(DOMAIN, 'CloudManager', 'Failed to upload recording: %{public}s', JSON.stringify(err));
      return false;
    }
  }

  static async getUserState(): Promise<UserState> {
    return PreferencesManager.getUserState();
  }
}
