import { fileIo as fs } from '@kit.CoreFileKit';
import { common } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import type { Recording } from '../data/models';

const DOMAIN = 0x0000;
const RECORDING_DIR = 'audio_recorder';

export class FileManager {
  static async getRecordingDirectory(): Promise<string> {
    try {
      const context = getContext() as common.UIAbilityContext;
      const filesDir = context.filesDir;
      const recordingDir = `${filesDir}/${RECORDING_DIR}`;
      const exists = await fs.access(recordingDir);
      if (!exists) {
        await fs.mkdir(recordingDir);
      }
      return recordingDir;
    } catch (err) {
      hilog.error(DOMAIN, 'FileManager', 'Failed to get recording directory: %{public}s', JSON.stringify(err));
      throw new Error('Failed to get recording directory: ' + JSON.stringify(err));
    }
  }

  static async createRecordingFile(extension: string = 'm4a'): Promise<string> {
    try {
      const dir = await FileManager.getRecordingDirectory();
      const timestamp = Date.now();
      const fileName = `recording_${timestamp}.${extension}`;
      const filePath = `${dir}/${fileName}`;
      const file = await fs.open(filePath, fs.OpenMode.READ_WRITE | fs.OpenMode.CREATE);
      await fs.close(file.fd);
      return filePath;
    } catch (err) {
      hilog.error(DOMAIN, 'FileManager', 'Failed to create recording file: %{public}s', JSON.stringify(err));
      throw new Error('Failed to create recording file: ' + JSON.stringify(err));
    }
  }

  static async openFileFd(filePath: string): Promise<number> {
    const file = await fs.open(filePath, fs.OpenMode.READ_WRITE);
    return file.fd;
  }

  static async closeFileFd(fd: number): Promise<void> {
    await fs.close(fd);
  }

  static async getFileSize(filePath: string): Promise<number> {
    try {
      const stat = await fs.stat(filePath);
      return stat.size;
    } catch (err) {
      hilog.error(DOMAIN, 'FileManager', 'Failed to get file size: %{public}s', JSON.stringify(err));
      return 0;
    }
  }

  static async deleteFile(filePath: string): Promise<void> {
    try {
      await fs.unlink(filePath);
    } catch (err) {
      hilog.error(DOMAIN, 'FileManager', 'Failed to delete file: %{public}s', JSON.stringify(err));
      throw new Error('Failed to create recording file: ' + JSON.stringify(err));
    }
  }

  static formatFileSize(bytes: number): string {
    if (bytes < 1024) return `${bytes} B`;
    if (bytes < 1024 * 1024) return `${(bytes / 1024).toFixed(1)} KB`;
    return `${(bytes / (1024 * 1024)).toFixed(2)} MB`;
  }

  static formatDuration(seconds: number): string {
    // 先取整再计算，兼容浮点秒（如播放模式 12.345s）和整数秒
    const totalSecs = Math.floor(seconds);
    if (totalSecs >= 3600) {
      // 1 小时及以上：H:MM:SS（H 不补零，MM/SS 补零）
      // 例：3600 → "1:00:00"；7325 → "2:02:05"
      const hours = Math.floor(totalSecs / 3600);
      const mins = Math.floor((totalSecs % 3600) / 60);
      const secs = totalSecs % 60;
      return `${hours}:${mins.toString().padStart(2, '0')}:${secs.toString().padStart(2, '0')}`;
    }
    // 1 小时以下：MM:SS（向后兼容）
    const mins = Math.floor(totalSecs / 60);
    const secs = totalSecs % 60;
    return `${mins.toString().padStart(2, '0')}:${secs.toString().padStart(2, '0')}`;
  }

  static formatDateTime(timestamp: string): string {
    const date = new Date(timestamp);
    const year = date.getFullYear();
    const month = (date.getMonth() + 1).toString().padStart(2, '0');
    const day = date.getDate().toString().padStart(2, '0');
    const hours = date.getHours().toString().padStart(2, '0');
    const mins = date.getMinutes().toString().padStart(2, '0');
    return `${year}/${month}/${day} ${hours}:${mins}`;
  }

  static generateId(): string {
    return Date.now().toString(36) + Math.random().toString(36).substr(2);
  }

  static async scanRecordings(): Promise<Recording[]> {
    try {
      const dir = await FileManager.getRecordingDirectory();
      const files = await fs.listFile(dir);
      const recordings: Recording[] = [];

      for (const fileName of files) {
        if (fileName.endsWith('.m4a') || fileName.endsWith('.wav')) {
          const filePath = `${dir}/${fileName}`;
          const size = await FileManager.getFileSize(filePath);
          const createdAt = new Date().toISOString();
          const ext = fileName.endsWith('.wav') ? '.wav' : '.m4a';
          
          recordings.push({
            id: FileManager.generateId(),
            name: fileName.replace(ext, ''),
            duration: 0,
            filePath,
            createdAt,
            uploaded: false,
            size
          });
        }
      }

      recordings.sort((a, b) => new Date(b.createdAt).getTime() - new Date(a.createdAt).getTime());
      return recordings;
    } catch (err) {
      hilog.error(DOMAIN, 'FileManager', 'Failed to scan recordings: %{public}s', JSON.stringify(err));
      return [];
    }
  }
}
