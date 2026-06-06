import { media } from '@kit.MediaKit';
import { fileIo as fs } from '@kit.CoreFileKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { backgroundTaskManager } from '@kit.BackgroundTasksKit';
import { wantAgent, WantAgent } from '@kit.AbilityKit';
import { common } from '@kit.AbilityKit';
import { FileManager } from './FileManager';
import type { Recording } from '../data/models';

const DOMAIN = 0x0000;
const TAG = 'AudioRecorderManager';

/**
 * 音频录制管理器
 * 使用 AVRecorder 实现（官方推荐的录音方式）
 * 支持长时任务，避免后台录音被系统中断
 * 参考：https://developer.huawei.com/consumer/cn/doc/harmonyos-guides/using-avrecorder-for-recording
 * 参考：https://developer.huawei.com/consumer/cn/doc/harmonyos-guides/continuous-task
 */
export class AudioRecorderManager {
  private static avRecorder: media.AVRecorder | null = null;
  private static isRecording = false;
  private static isPaused = false;
  private static duration = 0;
  private static durationInterval: number | null = null;
  private static amplitudeInterval: number | null = null;
  private static onDurationUpdate: ((duration: number) => void) | null = null;
  private static onVolumeUpdate: ((volume: number) => void) | null = null;
  private static currentFilePath = '';
  private static currentFd: number = -1;
  private static context: common.UIAbilityContext | null = null;
  // 录制时累积的振幅包络，按 SAMPLE_DIVIDER 抽样后约 10Hz
  private static recordedAmplitudes: number[] = [];
  private static amplitudeSampleCounter: number = 0;
  private static readonly SAMPLE_DIVIDER: number = 3;

  /**
   * 设置上下文（用于申请长时任务）
   */
  static setContext(context: common.UIAbilityContext): void {
    AudioRecorderManager.context = context;
  }

  static getIsRecording(): boolean {
    return AudioRecorderManager.isRecording;
  }

  static getDuration(): number {
    return AudioRecorderManager.duration;
  }

  static setOnDurationUpdate(callback: ((duration: number) => void) | null): void {
    AudioRecorderManager.onDurationUpdate = callback;
  }

  static setOnVolumeUpdate(callback: ((volume: number) => void) | null): void {
    AudioRecorderManager.onVolumeUpdate = callback;
  }

  /**
   * 申请长时任务（后台录音）
   */
  private static async startBackgroundTask(): Promise<void> {
    if (!AudioRecorderManager.context) {
      hilog.warn(DOMAIN, TAG, 'Context not set, skipping background task');
      return;
    }

    try {
      const wantAgentInfo: wantAgent.WantAgentInfo = {
        wants: [
          {
            bundleName: AudioRecorderManager.context.applicationInfo.name,
            abilityName: AudioRecorderManager.context.abilityInfo.name
          }
        ],
        actionType: wantAgent.OperationType.START_ABILITY,
        requestCode: 0,
        actionFlags: [wantAgent.WantAgentFlags.UPDATE_PRESENT_FLAG]
      };

      const wantAgentObj: WantAgent = await wantAgent.getWantAgent(wantAgentInfo);
      await backgroundTaskManager.startBackgroundRunning(
        AudioRecorderManager.context,
        ["audioRecording"],
        wantAgentObj
      );
      hilog.info(DOMAIN, TAG, 'Background task started');
    } catch (err) {
      hilog.warn(DOMAIN, TAG, 'Failed to start background task: %{public}s', JSON.stringify(err));
    }
  }

  /**
   * 取消长时任务
   */
  private static async stopBackgroundTask(): Promise<void> {
    if (!AudioRecorderManager.context) {
      return;
    }

    try {
      await backgroundTaskManager.stopBackgroundRunning(AudioRecorderManager.context);
      hilog.info(DOMAIN, TAG, 'Background task stopped');
    } catch (err) {
      hilog.warn(DOMAIN, TAG, 'Failed to stop background task: %{public}s', JSON.stringify(err));
    }
  }

  static async startRecording(): Promise<string> {
    hilog.info(DOMAIN, TAG, 'startRecording called');

    if (AudioRecorderManager.isRecording) {
      hilog.warn(DOMAIN, TAG, 'Already recording');
      return '';
    }

    try {
      // 1. 创建录音文件
      const filePath = await FileManager.createRecordingFile('m4a');
      AudioRecorderManager.currentFilePath = filePath;
      hilog.info(DOMAIN, TAG, 'File created: %{public}s', filePath);

      // 2. 打开文件获取 fd
      const file = fs.openSync(filePath, fs.OpenMode.READ_WRITE | fs.OpenMode.CREATE);
      AudioRecorderManager.currentFd = file.fd;
      hilog.info(DOMAIN, TAG, 'File opened, fd: %{public}d', file.fd);

      // 3. 创建 AVRecorder 实例
      AudioRecorderManager.avRecorder = await media.createAVRecorder();
      hilog.info(DOMAIN, TAG, 'AVRecorder created');

      // 4. 配置录制参数
      const avProfile: media.AVRecorderProfile = {
        audioBitrate: 112000,      // 音频比特率
        audioChannels: 1,           // 单声道
        audioCodec: media.CodecMimeType.AUDIO_AAC, // AAC 编码
        audioSampleRate: 48000,    // 采样率
        fileFormat: media.ContainerFormatType.CFT_MPEG_4A // M4A 封装格式
      };

      const avConfig: media.AVRecorderConfig = {
        audioSourceType: media.AudioSourceType.AUDIO_SOURCE_TYPE_MIC, // 麦克风输入
        profile: avProfile,
        url: 'fd://' + AudioRecorderManager.currentFd.toString()
      };

      // 5. 注册状态变化回调（用于获取音量信息）
      AudioRecorderManager.avRecorder.on('stateChange', (state: media.AVRecorderState, reason: media.StateChangeReason) => {
        hilog.info(DOMAIN, TAG, 'AVRecorder state changed to: %{public}s, reason: %{public}s', state, reason);

        if (state === 'started') {
          AudioRecorderManager.isRecording = true;
          AudioRecorderManager.isPaused = false;
        } else if (state === 'paused') {
          AudioRecorderManager.isPaused = true;
        } else if (state === 'stopped') {
          AudioRecorderManager.isRecording = false;
          AudioRecorderManager.isPaused = false;
        }
      });

      // 6. 注册错误回调
      AudioRecorderManager.avRecorder.on('error', (error: BusinessError) => {
        hilog.error(DOMAIN, TAG, 'AVRecorder error: %{public}d, %{public}s', error.code, error.message);
      });

      // 7. 准备录制
      await AudioRecorderManager.avRecorder.prepare(avConfig);
      hilog.info(DOMAIN, TAG, 'AVRecorder prepared');

      // 8. 开始录制
      await AudioRecorderManager.avRecorder.start();
      hilog.info(DOMAIN, TAG, 'AVRecorder started');

      // 9. 申请长时任务（支持后台录音）
      await AudioRecorderManager.startBackgroundTask();

      // 10. 启动时长计时器
      AudioRecorderManager.duration = 0;
      AudioRecorderManager.durationInterval = setInterval(() => {
        AudioRecorderManager.duration++;
        if (AudioRecorderManager.onDurationUpdate) {
          AudioRecorderManager.onDurationUpdate(AudioRecorderManager.duration);
        }
      }, 1000);

      // 10.5 重置振幅采样状态（新录音开始）
      AudioRecorderManager.recordedAmplitudes = [];
      AudioRecorderManager.amplitudeSampleCounter = 0;

      // 11. 启动振幅轮询（30ms 间隔，使用平方根曲线放大低声压，使波形对小声更敏感）
      AudioRecorderManager.amplitudeInterval = setInterval(() => {
        if (AudioRecorderManager.avRecorder && AudioRecorderManager.isRecording && !AudioRecorderManager.isPaused) {
          AudioRecorderManager.avRecorder.getAudioCapturerMaxAmplitude().then((amplitude: number) => {
            if (AudioRecorderManager.onVolumeUpdate) {
              // amplitude 范围 0-32768，使用 sqrt 曲线归一化到 0-100：
              // 线性归一化时普通说话（振幅 3k-8k）只映射到 9-24%，柱高不明显；
              // sqrt 后映射到 30-49%，波峰清晰可见。
              const rawRatio: number = amplitude / 32768;
              const amplified: number = Math.sqrt(rawRatio);
              const normalizedVolume: number = Math.min(100, amplified * 100);
              AudioRecorderManager.onVolumeUpdate(normalizedVolume);

              // 抽样保存到 recordedAmplitudes（每 SAMPLE_DIVIDER 次保存一次，约 10Hz），
              // 供播放时基于真实数据回放"过去+未来 5 秒"波形。
              AudioRecorderManager.amplitudeSampleCounter++;
              if (AudioRecorderManager.amplitudeSampleCounter % AudioRecorderManager.SAMPLE_DIVIDER === 0) {
                AudioRecorderManager.recordedAmplitudes.push(normalizedVolume);
              }
            }
          }).catch((err: BusinessError) => {
            hilog.warn(DOMAIN, TAG, 'Failed to get amplitude: %{public}s', JSON.stringify(err));
          });
        }
      }, 30);

      hilog.info(DOMAIN, TAG, 'Recording started successfully');
      return filePath;
    } catch (err) {
      hilog.error(DOMAIN, TAG, 'Failed to start recording: %{public}s', JSON.stringify(err));
      await AudioRecorderManager.cleanup();
      throw new Error('Failed to start recording: ' + JSON.stringify(err));
    }
  }

  static async stopRecording(): Promise<Recording | null> {
    hilog.info(DOMAIN, TAG, 'stopRecording called');

    if (!AudioRecorderManager.isRecording && !AudioRecorderManager.avRecorder) {
      hilog.warn(DOMAIN, TAG, 'Not recording');
      return null;
    }

    try {
      // 停止计时器
      if (AudioRecorderManager.durationInterval) {
        clearInterval(AudioRecorderManager.durationInterval);
        AudioRecorderManager.durationInterval = null;
      }
      if (AudioRecorderManager.amplitudeInterval) {
        clearInterval(AudioRecorderManager.amplitudeInterval);
        AudioRecorderManager.amplitudeInterval = null;
      }

      // 取消长时任务
      await AudioRecorderManager.stopBackgroundTask();

      // 停止 AVRecorder
      if (AudioRecorderManager.avRecorder) {
        const state = AudioRecorderManager.avRecorder.state;
        if (state === 'started' || state === 'paused') {
          await AudioRecorderManager.avRecorder.stop();
          hilog.info(DOMAIN, TAG, 'AVRecorder stopped');
        }

        // 重置
        await AudioRecorderManager.avRecorder.reset();
        hilog.info(DOMAIN, TAG, 'AVRecorder reset');
      }

      // 获取文件大小（在关闭文件之前）
      const fileSize = await FileManager.getFileSize(AudioRecorderManager.currentFilePath);

      // 关闭文件
      if (AudioRecorderManager.currentFd !== -1) {
        try {
          fs.close(AudioRecorderManager.currentFd);
          hilog.info(DOMAIN, TAG, 'File closed');
        } catch (err) {
          hilog.warn(DOMAIN, TAG, 'File close error: %{public}s', JSON.stringify(err));
        }
        AudioRecorderManager.currentFd = -1;
      }

      // 释放 AVRecorder（必须在关闭文件之后）
      if (AudioRecorderManager.avRecorder) {
        await AudioRecorderManager.avRecorder.release();
        hilog.info(DOMAIN, TAG, 'AVRecorder released');
        AudioRecorderManager.avRecorder = null;
      }

      const recording: Recording = {
        id: FileManager.generateId(),
        name: `recording_${Date.now()}`,
        duration: AudioRecorderManager.duration,
        filePath: AudioRecorderManager.currentFilePath,
        createdAt: new Date().toISOString(),
        uploaded: false,
        size: fileSize,
        // 附加本次录音的振幅包络（约 10Hz），供播放时还原波形
        amplitudes: AudioRecorderManager.recordedAmplitudes.slice()
      };

      AudioRecorderManager.isRecording = false;
      AudioRecorderManager.isPaused = false;
      AudioRecorderManager.duration = 0;
      AudioRecorderManager.recordedAmplitudes = [];
      AudioRecorderManager.amplitudeSampleCounter = 0;

      hilog.info(DOMAIN, TAG, 'Recording stopped, size: %{public}d', fileSize);
      return recording;
    } catch (err) {
      hilog.error(DOMAIN, TAG, 'Failed to stop recording: %{public}s', JSON.stringify(err));
      await AudioRecorderManager.cleanup();
      return null;
    }
  }

  static async pauseRecording(): Promise<void> {
    hilog.info(DOMAIN, TAG, 'pauseRecording called');

    if (!AudioRecorderManager.isRecording || !AudioRecorderManager.avRecorder) {
      return;
    }

    // 状态机前置检查：只有在 started 状态才能暂停
    if (AudioRecorderManager.avRecorder.state !== 'started') {
      hilog.warn(DOMAIN, TAG, 'Cannot pause: AVRecorder is not in started state');
      return;
    }

    try {
      await AudioRecorderManager.avRecorder.pause();
      hilog.info(DOMAIN, TAG, 'Recording paused');

      // 暂停计时器
      if (AudioRecorderManager.durationInterval) {
        clearInterval(AudioRecorderManager.durationInterval);
        AudioRecorderManager.durationInterval = null;
      }
      if (AudioRecorderManager.amplitudeInterval) {
        clearInterval(AudioRecorderManager.amplitudeInterval);
        AudioRecorderManager.amplitudeInterval = null;
      }

      // 通知音量为0
      if (AudioRecorderManager.onVolumeUpdate) {
        AudioRecorderManager.onVolumeUpdate(0);
      }
    } catch (err) {
      hilog.error(DOMAIN, TAG, 'Failed to pause recording: %{public}s', JSON.stringify(err));
    }
  }

  static async resumeRecording(): Promise<void> {
    hilog.info(DOMAIN, TAG, 'resumeRecording called');

    if (!AudioRecorderManager.isPaused || !AudioRecorderManager.avRecorder) {
      return;
    }

    // 状态机前置检查：只有在 paused 状态才能恢复
    if (AudioRecorderManager.avRecorder.state !== 'paused') {
      hilog.warn(DOMAIN, TAG, 'Cannot resume: AVRecorder is not in paused state');
      return;
    }

    try {
      await AudioRecorderManager.avRecorder.resume();
      hilog.info(DOMAIN, TAG, 'Recording resumed');

      // 恢复计时器
      AudioRecorderManager.durationInterval = setInterval(() => {
        AudioRecorderManager.duration++;
        if (AudioRecorderManager.onDurationUpdate) {
          AudioRecorderManager.onDurationUpdate(AudioRecorderManager.duration);
        }
      }, 1000);

      // 恢复振幅轮询（30ms 间隔，sqrt 曲线放大低声压）
      AudioRecorderManager.amplitudeInterval = setInterval(() => {
        if (AudioRecorderManager.avRecorder && AudioRecorderManager.isRecording && !AudioRecorderManager.isPaused) {
          AudioRecorderManager.avRecorder.getAudioCapturerMaxAmplitude().then((amplitude: number) => {
            if (AudioRecorderManager.onVolumeUpdate) {
              const rawRatio: number = amplitude / 32768;
              const amplified: number = Math.sqrt(rawRatio);
              const normalizedVolume: number = Math.min(100, amplified * 100);
              AudioRecorderManager.onVolumeUpdate(normalizedVolume);

              // 同样抽样记录到 recordedAmplitudes（恢复后继续累计）
              AudioRecorderManager.amplitudeSampleCounter++;
              if (AudioRecorderManager.amplitudeSampleCounter % AudioRecorderManager.SAMPLE_DIVIDER === 0) {
                AudioRecorderManager.recordedAmplitudes.push(normalizedVolume);
              }
            }
          }).catch((err: BusinessError) => {
            hilog.warn(DOMAIN, TAG, 'Failed to get amplitude: %{public}s', JSON.stringify(err));
          });
        }
      }, 30);
    } catch (err) {
      hilog.error(DOMAIN, TAG, 'Failed to resume recording: %{public}s', JSON.stringify(err));
    }
  }

  private static async cleanup() {
    hilog.info(DOMAIN, TAG, 'Cleanup started');

    // 停止计时器
    if (AudioRecorderManager.durationInterval) {
      clearInterval(AudioRecorderManager.durationInterval);
      AudioRecorderManager.durationInterval = null;
    }
    if (AudioRecorderManager.amplitudeInterval) {
      clearInterval(AudioRecorderManager.amplitudeInterval);
      AudioRecorderManager.amplitudeInterval = null;
    }

    // 关闭文件
    if (AudioRecorderManager.currentFd !== -1) {
      try {
        fs.close(AudioRecorderManager.currentFd);
        hilog.info(DOMAIN, TAG, 'File closed');
      } catch (err) {
        hilog.warn(DOMAIN, TAG, 'File close error: %{public}s', JSON.stringify(err));
      }
      AudioRecorderManager.currentFd = -1;
    }

    // 释放 AVRecorder（必须在关闭文件之后）
    if (AudioRecorderManager.avRecorder) {
      try {
        const state = AudioRecorderManager.avRecorder.state;
        if (state === 'started' || state === 'paused') {
          await AudioRecorderManager.avRecorder.stop();
        }
        await AudioRecorderManager.avRecorder.release();
        hilog.info(DOMAIN, TAG, 'AVRecorder released');
      } catch (err) {
        hilog.warn(DOMAIN, TAG, 'AVRecorder release error: %{public}s', JSON.stringify(err));
      }
      AudioRecorderManager.avRecorder = null;
    }

    AudioRecorderManager.isRecording = false;
    AudioRecorderManager.isPaused = false;

    hilog.info(DOMAIN, TAG, 'Cleanup completed');
  }
}