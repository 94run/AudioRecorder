import { media } from '@kit.MediaKit';
import { fileIo as fs } from '@kit.CoreFileKit';
import { hilog } from '@kit.PerformanceAnalysisKit';

const DOMAIN = 0x0000;
const TAG = 'AudioManager';

/**
 * 录音播放管理器
 * 使用 AVPlayer 播放本地音频文件
 * 参考：https://device.harmonyos.com/cn/docs/apiref/harmonyos-guides/using-avplayer-for-playback
 */
export class AudioManager {
  private static avPlayer: media.AVPlayer | null = null;
  private static currentFilePath: string = '';
  private static currentFd: number = -1;
  private static onStateChange: ((state: string) => void) | null = null;

  /**
   * 设置状态变化回调
   */
  static setOnStateChange(callback: ((state: string) => void) | null): void {
    AudioManager.onStateChange = callback;
  }

  /**
   * 播放指定路径的音频文件
   */
  static async play(filePath: string): Promise<void> {
    try {
      // 如果是同一个文件且正在播放，暂停
      if (AudioManager.currentFilePath === filePath && AudioManager.avPlayer) {
        const state = AudioManager.avPlayer.state;
        if (state === 'playing') {
          await AudioManager.avPlayer.pause();
          return;
        } else if (state === 'paused') {
          await AudioManager.avPlayer.play();
          return;
        }
      }

      // 释放旧的播放器
      await AudioManager.release();

      // 打开文件获取 fd（AVPlayer 需要 fd:// 格式播放本地文件）
      const file = await fs.open(filePath, fs.OpenMode.READ_WRITE);
      AudioManager.currentFd = file.fd;

      // 创建新的 AVPlayer 实例
      AudioManager.avPlayer = await media.createAVPlayer();
      AudioManager.currentFilePath = filePath;

      // 监听状态变化
      AudioManager.avPlayer.on('stateChange', (state: string, reason: media.StateChangeReason) => {
        hilog.info(DOMAIN, TAG, 'State changed: %{public}s, reason: %{public}s', state, reason);

        if (AudioManager.onStateChange) {
          AudioManager.onStateChange(state);
        }

        switch (state) {
          case 'initialized':
            // 资源设置完成，准备播放
            AudioManager.avPlayer?.prepare();
            break;
          case 'prepared':
            // 准备完成，开始播放
            AudioManager.avPlayer?.play();
            break;
          case 'completed':
            // 播放完成
            hilog.info(DOMAIN, TAG, 'Playback completed');
            break;
          case 'error':
            hilog.error(DOMAIN, TAG, 'Player error');
            AudioManager.release();
            break;
        }
      });

      // 监听错误
      AudioManager.avPlayer.on('error', (err) => {
        hilog.error(DOMAIN, TAG, 'AVPlayer error: %{public}s', JSON.stringify(err));
        AudioManager.release();
      });

      // 设置音频源（使用 fd:// 格式）
      AudioManager.avPlayer.url = 'fd://' + AudioManager.currentFd;
      hilog.info(DOMAIN, TAG, 'Playing: %{public}s', filePath);
    } catch (err) {
      hilog.error(DOMAIN, TAG, 'Failed to play: %{public}s', JSON.stringify(err));
      await AudioManager.release();
      throw new Error(JSON.stringify(err));
    }
  }

  /**
   * 暂停播放
   */
  static async pause(): Promise<void> {
    if (AudioManager.avPlayer && AudioManager.avPlayer.state === 'playing') {
      await AudioManager.avPlayer.pause();
    }
  }

  /**
   * 恢复播放
   */
  static async resume(): Promise<void> {
    if (AudioManager.avPlayer && AudioManager.avPlayer.state === 'paused') {
      await AudioManager.avPlayer.play();
    }
  }

  /**
   * 停止播放
   */
  static async stop(): Promise<void> {
    if (AudioManager.avPlayer) {
      try {
        const state = AudioManager.avPlayer.state;
        if (state === 'playing' || state === 'paused') {
          await AudioManager.avPlayer.stop();
        }
      } catch (err) {
        hilog.warn(DOMAIN, TAG, 'Stop error: %{public}s', JSON.stringify(err));
      }
    }
  }

  /**
   * 释放播放器资源
   */
  static async release(): Promise<void> {
    if (AudioManager.avPlayer) {
      try {
        AudioManager.avPlayer.off('stateChange');
        AudioManager.avPlayer.off('error');

        const state = AudioManager.avPlayer.state;
        if (state === 'playing' || state === 'paused') {
          await AudioManager.avPlayer.stop();
        }
        await AudioManager.avPlayer.release();
      } catch (err) {
        hilog.warn(DOMAIN, TAG, 'Release error: %{public}s', JSON.stringify(err));
      }
      AudioManager.avPlayer = null;
      AudioManager.currentFilePath = '';
      // 关闭文件描述符
      if (AudioManager.currentFd !== -1) {
        try {
          fs.closeSync(AudioManager.currentFd);
        } catch (err) {
          hilog.warn(DOMAIN, TAG, 'Close fd error: %{public}s', JSON.stringify(err));
        }
        AudioManager.currentFd = -1;
      }
    }
  }

  /**
   * 获取当前播放状态
   */
  static getState(): string {
    if (AudioManager.avPlayer) {
      return AudioManager.avPlayer.state;
    }
    return 'idle';
  }

  /**
   * 是否正在播放指定文件
   */
  static isPlayingFile(filePath: string): boolean {
    return AudioManager.currentFilePath === filePath &&
      AudioManager.avPlayer !== null &&
      AudioManager.avPlayer.state === 'playing';
  }

  /**
   * 是否暂停了指定文件
   */
  static isPausedFile(filePath: string): boolean {
    return AudioManager.currentFilePath === filePath &&
      AudioManager.avPlayer !== null &&
      AudioManager.avPlayer.state === 'paused';
  }
}
