import { audio } from '@kit.ArkUI';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { FileManager } from './FileManager';
import type { Recording } from '../data/models';

const DOMAIN = 0x0000;

export class AudioRecorderManager {
  private static recorder: audio.AudioRecorder | null = null;
  private static isRecording = false;
  private static duration = 0;
  private static durationInterval: number | null = null;
  private static onDurationUpdate: ((duration: number) => void) | null = null;
  private static currentFilePath = '';

  static getIsRecording(): boolean {
    return this.isRecording;
  }

  static getDuration(): number {
    return this.duration;
  }

  static setOnDurationUpdate(callback: (duration: number) => void): void {
    this.onDurationUpdate = callback;
  }

  static async startRecording(): Promise<string> {
    if (this.isRecording) return '';

    try {
      const filePath = await FileManager.createRecordingFile();
      this.currentFilePath = filePath;

      const config: audio.AudioRecorderConfig = {
        audioSource: audio.SourceType.MIC,
        format: audio.Format.MPEG_4,
        encoder: audio.AudioEncoder.AAC,
        sampleRate: audio.AudioSamplingRate.SAMPLE_RATE_44100,
        channels: audio.AudioChannel.CHANNEL_1,
        bitRate: 128000,
        filePath
      };

      this.recorder = await audio.createAudioRecorder();
      await this.recorder.prepare(config);
      await this.recorder.start();

      this.isRecording = true;
      this.duration = 0;

      this.durationInterval = setInterval(() => {
        this.duration++;
        if (this.onDurationUpdate) {
          this.onDurationUpdate(this.duration);
        }
      }, 1000) as unknown as number;

      hilog.info(DOMAIN, 'AudioRecorderManager', 'Recording started: %{public}s', filePath);
      return filePath;
    } catch (err) {
      hilog.error(DOMAIN, 'AudioRecorderManager', 'Failed to start recording: %{public}s', JSON.stringify(err));
      throw err;
    }
  }

  static async stopRecording(): Promise<Recording | null> {
    if (!this.isRecording || !this.recorder) return null;

    try {
      if (this.durationInterval) {
        clearInterval(this.durationInterval);
        this.durationInterval = null;
      }

      await this.recorder.stop();
      await this.recorder.release();
      this.recorder = null;

      const size = await FileManager.getFileSize(this.currentFilePath);
      const recording: Recording = {
        id: FileManager.generateId(),
        name: `recording_${Date.now()}`,
        duration: this.duration,
        filePath: this.currentFilePath,
        createdAt: new Date().toISOString(),
        uploaded: false,
        size
      };

      this.isRecording = false;
      this.duration = 0;

      hilog.info(DOMAIN, 'AudioRecorderManager', 'Recording stopped: %{public}s', JSON.stringify(recording));
      return recording;
    } catch (err) {
      hilog.error(DOMAIN, 'AudioRecorderManager', 'Failed to stop recording: %{public}s', JSON.stringify(err));
      this.isRecording = false;
      this.duration = 0;
      return null;
    }
  }

  static async pauseRecording(): Promise<void> {
    if (!this.isRecording || !this.recorder) return;
    try {
      await this.recorder.pause();
      if (this.durationInterval) {
        clearInterval(this.durationInterval);
        this.durationInterval = null;
      }
      hilog.info(DOMAIN, 'AudioRecorderManager', 'Recording paused');
    } catch (err) {
      hilog.error(DOMAIN, 'AudioRecorderManager', 'Failed to pause recording: %{public}s', JSON.stringify(err));
    }
  }

  static async resumeRecording(): Promise<void> {
    if (!this.recorder) return;
    try {
      await this.recorder.resume();
      this.isRecording = true;
      this.durationInterval = setInterval(() => {
        this.duration++;
        if (this.onDurationUpdate) {
          this.onDurationUpdate(this.duration);
        }
      }, 1000) as unknown as number;
      hilog.info(DOMAIN, 'AudioRecorderManager', 'Recording resumed');
    } catch (err) {
      hilog.error(DOMAIN, 'AudioRecorderManager', 'Failed to resume recording: %{public}s', JSON.stringify(err));
    }
  }
}
