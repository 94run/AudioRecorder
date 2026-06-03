import { audio } from '@kit.AudioKit';
import { fileIo as fs } from '@kit.CoreFileKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { FileManager } from './FileManager';
import type { Recording } from '../data/models';

const DOMAIN = 0x0000;
const TAG = 'AudioRecorderManager';

export class AudioRecorderManager {
  private static audioCapturer: audio.AudioCapturer | null = null;
  private static isRecording = false;
  private static duration = 0;
  private static durationInterval: number | null = null;
  private static onDurationUpdate: ((duration: number) => void) | null = null;
  private static onVolumeUpdate: ((volume: number) => void) | null = null;
  private static currentFilePath = '';
  private static currentFd: number = -1;
  private static totalDataSize = 0;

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

  static async startRecording(): Promise<string> {
    hilog.info(DOMAIN, TAG, 'startRecording called');
    
    if (AudioRecorderManager.isRecording) {
      hilog.warn(DOMAIN, TAG, 'Already recording');
      return '';
    }

    try {
      // 创建录音文件
      const filePath = await FileManager.createRecordingFile('wav');
      AudioRecorderManager.currentFilePath = filePath;
      hilog.info(DOMAIN, TAG, 'File created: %{public}s', filePath);

      // 打开文件
      const file = await fs.open(filePath, fs.OpenMode.READ_WRITE | fs.OpenMode.CREATE);
      AudioRecorderManager.currentFd = file.fd;
      hilog.info(DOMAIN, TAG, 'File opened, fd: %{public}d', file.fd);

      // 写入WAV文件头（占位）
      await AudioRecorderManager.writeWavHeader(0);
      hilog.info(DOMAIN, TAG, 'WAV header written');

      // 创建AudioCapturer
      hilog.info(DOMAIN, TAG, 'Creating AudioCapturer...');
      
      const audioCapturerInfo: audio.AudioCapturerInfo = {
        source: audio.SourceType.SOURCE_TYPE_MIC,
        capturerFlags: 0
      };

      const audioStreamInfo: audio.AudioStreamInfo = {
        samplingRate: audio.AudioSamplingRate.SAMPLE_RATE_48000,
        channels: audio.AudioChannel.CHANNEL_1,
        sampleFormat: audio.AudioSampleFormat.SAMPLE_FORMAT_S16LE,
        encodingType: audio.AudioEncodingType.ENCODING_TYPE_RAW
      };

      const capturerOptions: audio.AudioCapturerOptions = {
        streamInfo: audioStreamInfo,
        capturerInfo: audioCapturerInfo
      };

      AudioRecorderManager.audioCapturer = await audio.createAudioCapturer(capturerOptions);
      hilog.info(DOMAIN, TAG, 'AudioCapturer created, state: %{public}s', AudioRecorderManager.audioCapturer.state);

      // 注册音频数据读取回调（使用官方推荐的方式）
      AudioRecorderManager.audioCapturer.on('readData', (buffer: ArrayBuffer) => {
        if (!AudioRecorderManager.isRecording || !buffer || buffer.byteLength === 0) {
          return;
        }

        try {
          // 复制 buffer 数据（官方推荐：录音框架回调给出的内存生命周期不应被业务长期持有）
          const bufferCopy = new Uint8Array(buffer.byteLength);
          bufferCopy.set(new Uint8Array(buffer));

          // 计算音量
          const volume = AudioRecorderManager.calculateVolume(buffer);
          if (AudioRecorderManager.onVolumeUpdate) {
            AudioRecorderManager.onVolumeUpdate(volume);
          }

          // 使用同步写入文件（避免异步写入导致的数据顺序问题）
          if (AudioRecorderManager.currentFd !== -1) {
            fs.writeSync(AudioRecorderManager.currentFd, bufferCopy.buffer);
            AudioRecorderManager.totalDataSize += buffer.byteLength;
          }
        } catch (err) {
          hilog.warn(DOMAIN, TAG, 'Process audio data error: %{public}s', JSON.stringify(err));
        }
      });
      hilog.info(DOMAIN, TAG, 'readData callback registered');

      // 检查 AudioCapturer 状态
      const state = AudioRecorderManager.audioCapturer.state;
      const validStates = [
        audio.AudioState.STATE_PREPARED,
        audio.AudioState.STATE_PAUSED,
        audio.AudioState.STATE_STOPPED
      ];
      if (!validStates.includes(state)) {
        hilog.error(DOMAIN, TAG, 'Invalid state for start: %{public}s', state);
        throw new Error(`Invalid AudioCapturer state: ${state}`);
      }

      // 启动AudioCapturer
      await AudioRecorderManager.audioCapturer.start();
      hilog.info(DOMAIN, TAG, 'AudioCapturer started, state: %{public}s', AudioRecorderManager.audioCapturer.state);

      AudioRecorderManager.isRecording = true;
      AudioRecorderManager.duration = 0;
      AudioRecorderManager.totalDataSize = 0;

      // 启动时长计时器
      AudioRecorderManager.durationInterval = setInterval(() => {
        AudioRecorderManager.duration++;
        if (AudioRecorderManager.onDurationUpdate) {
          AudioRecorderManager.onDurationUpdate(AudioRecorderManager.duration);
        }
      }, 1000);

      hilog.info(DOMAIN, TAG, 'Recording started successfully');
      return filePath;
    } catch (err) {
      hilog.error(DOMAIN, TAG, 'Failed to start recording: %{public}s', JSON.stringify(err));
      await AudioRecorderManager.cleanup();
      throw new Error('Failed to start recording: ' + JSON.stringify(err));
    }
  }

  private static async writeWavHeader(dataSize: number): Promise<void> {
    const header = new ArrayBuffer(44);
    const view = new DataView(header);

    const sampleRate = 48000;
    const channels = 1;
    const bitsPerSample = 16;
    const byteRate = sampleRate * channels * bitsPerSample / 8;
    const blockAlign = channels * bitsPerSample / 8;

    // RIFF chunk
    view.setUint8(0, 0x52);  // 'R'
    view.setUint8(1, 0x49);  // 'I'
    view.setUint8(2, 0x46);  // 'F'
    view.setUint8(3, 0x46);  // 'F'
    view.setUint32(4, 36 + dataSize, true);
    view.setUint8(8, 0x57);  // 'W'
    view.setUint8(9, 0x41);  // 'A'
    view.setUint8(10, 0x56); // 'V'
    view.setUint8(11, 0x45); // 'E'

    // fmt chunk
    view.setUint8(12, 0x66); // 'f'
    view.setUint8(13, 0x6D); // 'm'
    view.setUint8(14, 0x74); // 't'
    view.setUint8(15, 0x20); // ' '
    view.setUint32(16, 16, true);
    view.setUint16(20, 1, true);
    view.setUint16(22, channels, true);
    view.setUint32(24, sampleRate, true);
    view.setUint32(28, byteRate, true);
    view.setUint16(32, blockAlign, true);
    view.setUint16(34, bitsPerSample, true);

    // data chunk
    view.setUint8(36, 0x64); // 'd'
    view.setUint8(37, 0x61); // 'a'
    view.setUint8(38, 0x74); // 't'
    view.setUint8(39, 0x61); // 'a'
    view.setUint32(40, dataSize, true);

    await fs.write(AudioRecorderManager.currentFd, header);
  }

  private static calculateVolume(buffer: ArrayBuffer): number {
    const dataView = new DataView(buffer);
    let sum = 0;
    const sampleCount = Math.floor(buffer.byteLength / 2);

    for (let i = 0; i < sampleCount; i++) {
      const sample = dataView.getInt16(i * 2, true);
      sum += sample * sample;
    }

    const rms = Math.sqrt(sum / sampleCount);
    return Math.min(100, Math.max(0, (rms / 32768) * 100 * 4));
  }

  private static async cleanup() {
    hilog.info(DOMAIN, TAG, 'Cleanup started');
    
    if (AudioRecorderManager.durationInterval) {
      clearInterval(AudioRecorderManager.durationInterval);
      AudioRecorderManager.durationInterval = null;
    }

    if (AudioRecorderManager.audioCapturer) {
      try {
        const state = AudioRecorderManager.audioCapturer.state;
        hilog.info(DOMAIN, TAG, 'AudioCapturer state: %{public}s', state);
        
        if (state === audio.AudioState.STATE_RUNNING || state === audio.AudioState.STATE_PAUSED) {
          await AudioRecorderManager.audioCapturer.stop();
        }
        await AudioRecorderManager.audioCapturer.release();
        hilog.info(DOMAIN, TAG, 'AudioCapturer released');
      } catch (err) {
        hilog.warn(DOMAIN, TAG, 'AudioCapturer release error: %{public}s', JSON.stringify(err));
      }
      AudioRecorderManager.audioCapturer = null;
    }

    if (AudioRecorderManager.currentFd !== -1) {
      try {
        await fs.close(AudioRecorderManager.currentFd);
        hilog.info(DOMAIN, TAG, 'File closed');
      } catch (err) {
        hilog.warn(DOMAIN, TAG, 'File close error: %{public}s', JSON.stringify(err));
      }
      AudioRecorderManager.currentFd = -1;
    }
    
    hilog.info(DOMAIN, TAG, 'Cleanup completed');
  }

  static async stopRecording(): Promise<Recording | null> {
    hilog.info(DOMAIN, TAG, 'stopRecording called');
    
    if (!AudioRecorderManager.isRecording) {
      hilog.warn(DOMAIN, TAG, 'Not recording');
      return null;
    }

    try {
      // 停止定时器
      if (AudioRecorderManager.durationInterval) {
        clearInterval(AudioRecorderManager.durationInterval);
        AudioRecorderManager.durationInterval = null;
      }

      // 停止AudioCapturer
      if (AudioRecorderManager.audioCapturer) {
        // 取消注册readData回调
        try {
          AudioRecorderManager.audioCapturer.off('readData');
          hilog.info(DOMAIN, TAG, 'readData callback unregistered');
        } catch (err) {
          hilog.warn(DOMAIN, TAG, 'off readData error: %{public}s', JSON.stringify(err));
        }
        
        await AudioRecorderManager.audioCapturer.stop();
        await AudioRecorderManager.audioCapturer.release();
        AudioRecorderManager.audioCapturer = null;
      }

      // 更新WAV头中的数据大小
      if (AudioRecorderManager.currentFd !== -1) {
        await fs.close(AudioRecorderManager.currentFd);
        
        const file = await fs.open(AudioRecorderManager.currentFilePath, fs.OpenMode.READ_WRITE);
        AudioRecorderManager.currentFd = file.fd;
        
        await AudioRecorderManager.writeWavHeader(AudioRecorderManager.totalDataSize);
        await fs.close(AudioRecorderManager.currentFd);
        AudioRecorderManager.currentFd = -1;
      }

      const fileSize = await FileManager.getFileSize(AudioRecorderManager.currentFilePath);
      
      const recording: Recording = {
        id: FileManager.generateId(),
        name: `recording_${Date.now()}`,
        duration: AudioRecorderManager.duration,
        filePath: AudioRecorderManager.currentFilePath,
        createdAt: new Date().toISOString(),
        uploaded: false,
        size: fileSize
      };

      AudioRecorderManager.isRecording = false;
      AudioRecorderManager.duration = 0;

      hilog.info(DOMAIN, TAG, 'Recording stopped, size: %{public}d', fileSize);
      return recording;
    } catch (err) {
      hilog.error(DOMAIN, TAG, 'Failed to stop recording: %{public}s', JSON.stringify(err));
      AudioRecorderManager.isRecording = false;
      AudioRecorderManager.duration = 0;
      await AudioRecorderManager.cleanup();
      return null;
    }
  }

  static async pauseRecording(): Promise<void> {
    hilog.info(DOMAIN, TAG, 'pauseRecording called');
    
    if (!AudioRecorderManager.isRecording) return;
    
    try {
      if (AudioRecorderManager.audioCapturer) {
        // 取消注册readData回调
        try {
          AudioRecorderManager.audioCapturer.off('readData');
          hilog.info(DOMAIN, TAG, 'readData callback unregistered');
        } catch (err) {
          hilog.warn(DOMAIN, TAG, 'off readData error: %{public}s', JSON.stringify(err));
        }
        await AudioRecorderManager.audioCapturer.stop();
      }
      
      if (AudioRecorderManager.durationInterval) {
        clearInterval(AudioRecorderManager.durationInterval);
        AudioRecorderManager.durationInterval = null;
      }
      
      hilog.info(DOMAIN, TAG, 'Recording paused');
    } catch (err) {
      hilog.error(DOMAIN, TAG, 'Failed to pause recording: %{public}s', JSON.stringify(err));
    }
  }

  static async resumeRecording(): Promise<void> {
    hilog.info(DOMAIN, TAG, 'resumeRecording called');
    
    if (!AudioRecorderManager.audioCapturer) return;
    
    try {
      // 重新注册音频数据读取回调
      AudioRecorderManager.audioCapturer.on('readData', (buffer: ArrayBuffer) => {
        if (!AudioRecorderManager.isRecording || !buffer || buffer.byteLength === 0) {
          return;
        }

        try {
          // 计算音量
          const volume = AudioRecorderManager.calculateVolume(buffer);
          if (AudioRecorderManager.onVolumeUpdate) {
            AudioRecorderManager.onVolumeUpdate(volume);
          }

          // 写入文件
          if (AudioRecorderManager.currentFd !== -1) {
            fs.write(AudioRecorderManager.currentFd, buffer).then(() => {
              AudioRecorderManager.totalDataSize += buffer.byteLength;
            }).catch((err: Error) => {
              hilog.warn(DOMAIN, TAG, 'Write file error: %{public}s', JSON.stringify(err));
            });
          }
        } catch (err) {
          hilog.warn(DOMAIN, TAG, 'Process audio data error: %{public}s', JSON.stringify(err));
        }
      });

      await AudioRecorderManager.audioCapturer.start();
      AudioRecorderManager.isRecording = true;

      AudioRecorderManager.durationInterval = setInterval(() => {
        AudioRecorderManager.duration++;
        if (AudioRecorderManager.onDurationUpdate) {
          AudioRecorderManager.onDurationUpdate(AudioRecorderManager.duration);
        }
      }, 1000);

      hilog.info(DOMAIN, TAG, 'Recording resumed');
    } catch (err) {
      hilog.error(DOMAIN, TAG, 'Failed to resume recording: %{public}s', JSON.stringify(err));
    }
  }
}
