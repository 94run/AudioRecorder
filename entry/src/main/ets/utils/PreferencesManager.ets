import { preferences } from '@kit.ArkUI';
import { hilog } from '@kit.PerformanceAnalysisKit';
import type { Recording, UserState } from '../data/models';

const DOMAIN = 0x0000;
const PREFERENCES_NAME = 'audio_recorder_prefs';
const RECORDING_LIST_KEY = 'recording_list';
const USER_STATE_KEY = 'user_state';

export class PreferencesManager {
  private static preferences: preferences.Preferences | null = null;

  static async init(): Promise<void> {
    if (!this.preferences) {
      try {
        this.preferences = await preferences.getPreferences(PREFERENCES_NAME);
      } catch (err) {
        hilog.error(DOMAIN, 'PreferencesManager', 'Failed to init preferences: %{public}s', JSON.stringify(err));
      }
    }
  }

  static async saveRecordingList(recordingList: Recording[]): Promise<void> {
    if (!this.preferences) return;
    try {
      await this.preferences.put(RECORDING_LIST_KEY, JSON.stringify(recordingList));
      await this.preferences.flush();
    } catch (err) {
      hilog.error(DOMAIN, 'PreferencesManager', 'Failed to save recording list: %{public}s', JSON.stringify(err));
    }
  }

  static async getRecordingList(): Promise<Recording[]> {
    if (!this.preferences) return [];
    try {
      const data = await this.preferences.get(RECORDING_LIST_KEY, '[]');
      return JSON.parse(data as string);
    } catch (err) {
      hilog.error(DOMAIN, 'PreferencesManager', 'Failed to get recording list: %{public}s', JSON.stringify(err));
      return [];
    }
  }

  static async saveUserState(userState: UserState): Promise<void> {
    if (!this.preferences) return;
    try {
      await this.preferences.put(USER_STATE_KEY, JSON.stringify(userState));
      await this.preferences.flush();
    } catch (err) {
      hilog.error(DOMAIN, 'PreferencesManager', 'Failed to save user state: %{public}s', JSON.stringify(err));
    }
  }

  static async getUserState(): Promise<UserState> {
    if (!this.preferences) return { loggedIn: false, accountName: '', avatar: '' };
    try {
      const data = await this.preferences.get(USER_STATE_KEY, '{}');
      const state = JSON.parse(data as string);
      return {
        loggedIn: state.loggedIn || false,
        accountName: state.accountName || '',
        avatar: state.avatar || ''
      };
    } catch (err) {
      hilog.error(DOMAIN, 'PreferencesManager', 'Failed to get user state: %{public}s', JSON.stringify(err));
      return { loggedIn: false, accountName: '', avatar: '' };
    }
  }
}
