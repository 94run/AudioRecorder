import { fs } from '@kit.ArkUI';
import { hilog } from '@kit.PerformanceAnalysisKit';
import type { Recording } from '../data/models';

const DOMAIN = 0x0000;
const RECORDING_DIR = 'audio_recorder';

export class FileManager {
  static async getRecordingDirectory(): Promise<string> {
    try {
      const context = getContext();
      const filesDir = await context.getFilesDir();
      const recordingDir = `${filesDir}/${RECORDING_DIR}`;
      const exists = await fs.access(recordingDir);
      if (!exists) {
        await fs.mkdir(recordingDir);
      }
      return recordingDir;
    } catch (err) {
      hilog.error(DOMAIN, 'FileManager', 'Failed to get recording directory: %{public}s', JSON.stringify(err));
      throw err;
    }
  }

  static async createRecordingFile(): Promise<string> {
    try {
      const dir = await this.getRecordingDirectory();
      const timestamp = Date.now();
      const fileName = `recording_${timestamp}.m4a`;
      const filePath = `${dir}/${fileName}`;
      const file = await fs.open(filePath, fs.OpenMode.READ_WRITE | fs.OpenMode.CREATE);
      await file.close();
      return filePath;
    } catch (err) {
      hilog.error(DOMAIN, 'FileManager', 'Failed to create recording file: %{public}s', JSON.stringify(err));
      throw err;
    }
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
      throw err;
    }
  }

  static formatFileSize(bytes: number): string {
    if (bytes < 1024) return `${bytes} B`;
    if (bytes < 1024 * 1024) return `${(bytes / 1024).toFixed(1)} KB`;
    return `${(bytes / (1024 * 1024)).toFixed(2)} MB`;
  }

  static formatDuration(seconds: number): string {
    const mins = Math.floor(seconds / 60);
    const secs = seconds % 60;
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
      const dir = await this.getRecordingDirectory();
      const files = await fs.listDir(dir);
      const recordings: Recording[] = [];

      for (const file of files) {
        if (file.name.endsWith('.m4a')) {
          const filePath = `${dir}/${file.name}`;
          const size = await this.getFileSize(filePath);
          const createdAt = file.modificationTime || new Date().toISOString();
          
          recordings.push({
            id: this.generateId(),
            name: file.name.replace('.m4a', ''),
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
