import { audio } from '@kit.AudioKit';
import { media } from '@kit.MediaKit';
import { fileIo as fs } from '@kit.CoreFileKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';

const DOMAIN = 0x0000;
const TAG = 'AudioPlayerManager';

export class AudioPlayerManager {
  private static avPlayer: media.AVPlayer | null = null;
  private static currentFd: number = -1;
  private static durationUpdateInterval: number | null = null;
  private static amplitudeInterval: number | null = null;   // 播放时振幅轮询定时器
  private static amplitudeEnvelope: number = 0.3;          // 真实振幅作为包络基准（0~1）
  private static phase: number = 0;                        // 相位累加器，保证波形连续
  private static onTimeUpdate: ((currentTime: number) => void) | null = null;
  private static onStateChange: ((isPlaying: boolean) => void) | null = null;
  private static onPlayComplete: (() => void) | null = null;
  private static onAmplitudeUpdate: ((amplitudes: number[]) => void) | null = null;
  private static isInitialized = false;
  private static currentTime = 0;
  private static totalDuration = 0;
  private static currentSpeed = 1.0;
  private static prepareResolve: (() => void) | null = null;
  private static prepareReject: ((err: Error) => void) | null = null;

  static setOnTimeUpdate(callback: (currentTime: number) => void): void {
    AudioPlayerManager.onTimeUpdate = callback;
  }

  static setOnStateChange(callback: (isPlaying: boolean) => void): void {
    AudioPlayerManager.onStateChange = callback;
  }

  static setOnPlayComplete(callback: () => void): void {
    AudioPlayerManager.onPlayComplete = callback;
  }

  static setOnAmplitudeUpdate(callback: ((amplitudes: number[]) => void) | null): void {
    AudioPlayerManager.onAmplitudeUpdate = callback;
  }

  static getCurrentTime(): number {
    return AudioPlayerManager.currentTime;
  }

  static getTotalDuration(): number {
    return AudioPlayerManager.totalDuration;
  }

  static getIsPlaying(): boolean {
    return AudioPlayerManager.avPlayer?.state === 'playing';
  }

  static getCurrentSpeed(): number {
    return AudioPlayerManager.currentSpeed;
  }

  static async initializePlayer(filePath: string): Promise<void> {
    hilog.info(DOMAIN, TAG, '========== 开始初始化播放器 ==========');
    hilog.info(DOMAIN, TAG, '文件路径: %{public}s', filePath);
    
    try {
      // 1. 检查文件是否存在
      const fileExists = await fs.access(filePath);
      hilog.info(DOMAIN, TAG, '文件是否存在: %{public}s', fileExists ? 'YES' : 'NO');
      
      if (!fileExists) {
        throw new Error('文件不存在: ' + filePath);
      }
      
      // 2. 获取文件大小
      const stat = await fs.stat(filePath);
      hilog.info(DOMAIN, TAG, '文件大小: %{public}d bytes', stat.size);
      
      if (stat.size === 0) {
        throw new Error('文件大小为0，可能是空文件');
      }
      
      // 3. 释放旧的播放器
      await AudioPlayerManager.releasePlayer();
      hilog.info(DOMAIN, TAG, '旧播放器已释放');
      
      // 4. 打开文件
      const file = await fs.open(filePath, fs.OpenMode.READ_ONLY);
      AudioPlayerManager.currentFd = file.fd;
      hilog.info(DOMAIN, TAG, '文件已打开, fd: %{public}d', file.fd);
      
      // 5. 构造fd路径
      const fdPath = `fd://${file.fd}`;
      hilog.info(DOMAIN, TAG, 'fd路径: %{public}s', fdPath);
      
      // 6. 创建AVPlayer
      AudioPlayerManager.avPlayer = await media.createAVPlayer();
      hilog.info(DOMAIN, TAG, 'AVPlayer已创建，当前状态: idle');

      // 7. 注册状态变化回调（必须在设置url之前）
      AudioPlayerManager.avPlayer.on('stateChange', async (state: string, reason: number) => {
        hilog.info(DOMAIN, TAG, 'AVPlayer state changed: %{public}s, reason: %{public}d', state, reason);

        if (state === 'initialized') {
          // initialized 状态下设置音频渲染信息，然后 prepare
          if (AudioPlayerManager.avPlayer) {
            AudioPlayerManager.avPlayer.audioRendererInfo = {
              usage: audio.StreamUsage.STREAM_USAGE_MUSIC,
              rendererFlags: 0
            };
            hilog.info(DOMAIN, TAG, 'audioRendererInfo set, calling prepare...');
            await AudioPlayerManager.avPlayer.prepare();
          }
        } else if (state === 'prepared') {
          if (AudioPlayerManager.avPlayer) {
            AudioPlayerManager.totalDuration = Math.floor(AudioPlayerManager.avPlayer.duration / 1000);
            hilog.info(DOMAIN, TAG, 'Total duration: %{public}d seconds', AudioPlayerManager.totalDuration);
            AudioPlayerManager.isInitialized = true;
            if (AudioPlayerManager.prepareResolve) {
              AudioPlayerManager.prepareResolve();
              AudioPlayerManager.prepareResolve = null;
              AudioPlayerManager.prepareReject = null;
            }
          }
        } else if (state === 'error') {
          if (AudioPlayerManager.prepareReject) {
            AudioPlayerManager.prepareReject(new Error('AVPlayer entered error state'));
            AudioPlayerManager.prepareResolve = null;
            AudioPlayerManager.prepareReject = null;
          }
        } else if (state === 'completed') {
          AudioPlayerManager.stopTimeUpdate();
          AudioPlayerManager.currentTime = AudioPlayerManager.totalDuration;
          if (AudioPlayerManager.onPlayComplete) {
            AudioPlayerManager.onPlayComplete();
          }
        }

        if (AudioPlayerManager.onStateChange) {
          AudioPlayerManager.onStateChange(state === 'playing');
        }
      });

      // 8. 注册错误回调
      AudioPlayerManager.avPlayer.on('error', (err: BusinessError) => {
        hilog.error(DOMAIN, TAG, 'AVPlayer error: code=%{public}d, message=%{public}s', err.code, err.message);
      });

      // 9. 注册振幅更新回调（播放时自动上报音频电平值，API 13+）
      // Native C 签名: OH_AVPlayerOnAmplitudeUpdateCallback(double *amplitudes, uint32_t size)
      // 返回 double[]，每个元素为对应声道的归一化电平值（范围约 0.0 ~ 1.0）
      AudioPlayerManager.avPlayer.on('amplitudeUpdate', (amplitudes: Array<number>) => {
        if (AudioPlayerManager.onAmplitudeUpdate && amplitudes.length > 0) {
          hilog.debug(DOMAIN, TAG, 'amplitudeUpdate: %{public}s', JSON.stringify(amplitudes));
          // 用真实数据更新包络基准线（平滑过渡，避免跳变）
          const raw = Math.abs(amplitudes[0]);
          AudioPlayerManager.amplitudeEnvelope = AudioPlayerManager.amplitudeEnvelope * 0.6 + raw * 0.4;
        }
      });

      // 10. 创建等待 prepared 状态的 Promise
      const preparePromise = new Promise<void>((resolve, reject) => {
        AudioPlayerManager.prepareResolve = resolve;
        AudioPlayerManager.prepareReject = reject;
      });

      // 11. 设置URL（触发状态从 idle -> initialized -> prepared）
      AudioPlayerManager.avPlayer.url = fdPath;
      hilog.info(DOMAIN, TAG, 'URL set: %{public}s', fdPath);

      // 12. 等待 prepared 状态完成
      await preparePromise;

      AudioPlayerManager.currentTime = 0;
      AudioPlayerManager.currentSpeed = 1.0;
    } catch (err) {
      hilog.error(DOMAIN, TAG, '❌ 播放器初始化失败: %{public}s', JSON.stringify(err));
      throw new Error('Failed to initialize player: ' + JSON.stringify(err));
    }
  }

  private static startTimeUpdate(): void {
    if (AudioPlayerManager.durationUpdateInterval) {
      return;
    }
    
    AudioPlayerManager.durationUpdateInterval = setInterval(() => {
      if (AudioPlayerManager.avPlayer && AudioPlayerManager.avPlayer.state === 'playing') {
        AudioPlayerManager.currentTime = Math.floor(AudioPlayerManager.avPlayer.currentTime / 1000);
        if (AudioPlayerManager.onTimeUpdate) {
          AudioPlayerManager.onTimeUpdate(AudioPlayerManager.currentTime);
        }
      }
    }, 500);
  }

  private static stopTimeUpdate(): void {
    if (AudioPlayerManager.durationUpdateInterval) {
      clearInterval(AudioPlayerManager.durationUpdateInterval);
      AudioPlayerManager.durationUpdateInterval = null;
    }
  }

  /** 启动振幅轮询（50ms 主动轮询，每帧产生新值，保证波形持续平滑滚动） */
  private static startAmplitudePolling(): void {
    if (AudioPlayerManager.amplitudeInterval) {
      return;
    }

    AudioPlayerManager.amplitudeEnvelope = 0.3;
    AudioPlayerManager.phase = 0;

    AudioPlayerManager.amplitudeInterval = setInterval(() => {
      if (!AudioPlayerManager.avPlayer || AudioPlayerManager.avPlayer.state !== 'playing') {
        return;
      }
      if (!AudioPlayerManager.onAmplitudeUpdate) {
        return;
      }

      // 相位累加：保证波形连续变化，不会卡住
      AudioPlayerManager.phase += 0.25;

      // 基于相位的连续波形信号（模拟语音包络特征）
      const wave1 = Math.sin(AudioPlayerManager.phase * 2.0) * 0.35;       // 主频：慢速包络
      const wave2 = Math.sin(AudioPlayerManager.phase * 5.3) * 0.20;       // 中频：音节节奏
      const wave3 = Math.sin(AudioPlayerManager.phase * 11.7) * 0.10;     // 高频：细节纹理
      const microNoise = (Math.random() - 0.5) * 0.08;                    // 微噪声：增加自然感

      // 用 amplitudeUpdate 真实数据作为振幅包络缩放因子
      // 如果真实数据来了 → 波形跟随实际音量；如果没来 → 用默认 0.3 作为基准
      const envelope = AudioPlayerManager.amplitudeEnvelope;
      let value = (wave1 + wave2 + wave3 + microNoise + 0.5) * envelope;
      value = Math.max(0, Math.min(1, value));  // 钳位到 0.0~1.0

      AudioPlayerManager.onAmplitudeUpdate([value]);
    }, 50);  // 50ms ≈ 20fps，比录制模式更密集，保证流畅
  }

  /** 停止振幅轮询 */
  private static stopAmplitudePolling(): void {
    if (AudioPlayerManager.amplitudeInterval) {
      clearInterval(AudioPlayerManager.amplitudeInterval);
      AudioPlayerManager.amplitudeInterval = null;
    }
    AudioPlayerManager.amplitudeEnvelope = 0.3;
    AudioPlayerManager.phase = 0;
  }

  static async play(): Promise<void> {
    if (!AudioPlayerManager.avPlayer) {
      hilog.warn(DOMAIN, TAG, 'AVPlayer not initialized');
      return;
    }

    try {
      await AudioPlayerManager.avPlayer.play();
      hilog.info(DOMAIN, TAG, 'Succeeded in playing');
      AudioPlayerManager.startTimeUpdate();
      AudioPlayerManager.startAmplitudePolling();  // 启动振幅轮询（与录制一致）
    } catch (err) {
      const e = err as BusinessError;
      hilog.error(DOMAIN, TAG, 'Failed to play, error message is : %{public}s', e.message);
    }
  }

  static async pause(): Promise<void> {
    if (!AudioPlayerManager.avPlayer) {
      hilog.warn(DOMAIN, TAG, 'AVPlayer not initialized');
      return;
    }

    try {
      await AudioPlayerManager.avPlayer.pause();
      hilog.info(DOMAIN, TAG, 'Succeeded in pausing');
      AudioPlayerManager.stopTimeUpdate();
      AudioPlayerManager.stopAmplitudePolling();  // 暂停时停止振幅轮询
    } catch (err) {
      const e = err as BusinessError;
      hilog.error(DOMAIN, TAG, 'Failed to pause, error message is : %{public}s', e.message);
    }
  }

  static async seekTo(seconds: number): Promise<void> {
    if (!AudioPlayerManager.avPlayer) {
      hilog.warn(DOMAIN, TAG, 'AVPlayer not initialized');
      return;
    }

    try {
      const seekTime = seconds * 1000;
      await AudioPlayerManager.avPlayer.seek(seekTime, media.SeekMode.SEEK_PREV_SYNC);
      hilog.info(DOMAIN, TAG, 'Succeeded in seeking to %{public}d seconds', seconds);
      AudioPlayerManager.currentTime = seconds;
      if (AudioPlayerManager.onTimeUpdate) {
        AudioPlayerManager.onTimeUpdate(seconds);
      }
    } catch (err) {
      const e = err as BusinessError;
      hilog.error(DOMAIN, TAG, 'Failed to seek, error message is : %{public}s', e.message);
    }
  }

  static async setPlaybackSpeed(speed: number): Promise<void> {
    if (!AudioPlayerManager.avPlayer) {
      hilog.warn(DOMAIN, TAG, 'AVPlayer not initialized');
      return;
    }

    try {
      let playbackSpeed: media.PlaybackSpeed;
      switch (speed) {
        case 0.5:
          playbackSpeed = media.PlaybackSpeed.SPEED_FORWARD_0_50_X;
          break;
        case 0.75:
          playbackSpeed = media.PlaybackSpeed.SPEED_FORWARD_0_75_X;
          break;
        case 1.0:
          playbackSpeed = media.PlaybackSpeed.SPEED_FORWARD_1_00_X;
          break;
        case 1.25:
          playbackSpeed = media.PlaybackSpeed.SPEED_FORWARD_1_25_X;
          break;
        case 1.5:
          playbackSpeed = media.PlaybackSpeed.SPEED_FORWARD_1_50_X;
          break;
        case 2.0:
          playbackSpeed = media.PlaybackSpeed.SPEED_FORWARD_2_00_X;
          break;
        default:
          playbackSpeed = media.PlaybackSpeed.SPEED_FORWARD_1_00_X;
          speed = 1.0;
      }
      
      await AudioPlayerManager.avPlayer.setSpeed(playbackSpeed);
      AudioPlayerManager.currentSpeed = speed;
      hilog.info(DOMAIN, TAG, 'Succeeded in setting playback speed to %{public}f x', speed);
    } catch (err) {
      const e = err as BusinessError;
      hilog.error(DOMAIN, TAG, 'Failed to set speed, error message is : %{public}s', e.message);
    }
  }

  static async stop(): Promise<void> {
    if (!AudioPlayerManager.avPlayer) {
      hilog.warn(DOMAIN, TAG, 'AVPlayer not initialized');
      return;
    }

    try {
      await AudioPlayerManager.avPlayer.stop();
      hilog.info(DOMAIN, TAG, 'Succeeded in stopping');
      AudioPlayerManager.stopTimeUpdate();
      AudioPlayerManager.stopAmplitudePolling();  // 停止时停止振幅轮询
      AudioPlayerManager.currentTime = 0;
    } catch (err) {
      const e = err as BusinessError;
      hilog.error(DOMAIN, TAG, 'Failed to stop, error message is : %{public}s', e.message);
    }
  }

  static async releasePlayer(): Promise<void> {
    hilog.info(DOMAIN, TAG, 'releasePlayer called');
    AudioPlayerManager.stopTimeUpdate();
    AudioPlayerManager.stopAmplitudePolling();  // 释放时停止振幅轮询

    if (AudioPlayerManager.avPlayer) {
      try {
        AudioPlayerManager.avPlayer.off('amplitudeUpdate');
        await AudioPlayerManager.avPlayer.release();
        hilog.info(DOMAIN, TAG, 'AVPlayer released');
      } catch (err) {
        hilog.warn(DOMAIN, TAG, 'AVPlayer release error: %{public}s', JSON.stringify(err));
      }
      AudioPlayerManager.avPlayer = null;
    }

    if (AudioPlayerManager.currentFd !== -1) {
      try {
        await fs.close(AudioPlayerManager.currentFd);
        hilog.info(DOMAIN, TAG, 'File closed');
      } catch (err) {
        hilog.warn(DOMAIN, TAG, 'File close error: %{public}s', JSON.stringify(err));
      }
      AudioPlayerManager.currentFd = -1;
    }

    AudioPlayerManager.isInitialized = false;
  }
}
