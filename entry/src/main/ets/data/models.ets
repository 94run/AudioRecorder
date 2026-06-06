export interface Recording {
  id: string;
  name: string;
  duration: number;
  filePath: string;
  createdAt: string;
  uploaded: boolean;
  size: number;
  // 录音过程中按 ~10Hz 采样的音量包络（0-100），用于播放时还原"过去+未来 5 秒"波形
  // 老录音可能缺失该字段，播放页应回退到模拟波形
  amplitudes?: number[];
}

export interface UserState {
  loggedIn: boolean;
  accountName: string;
  avatar: string;
}

export interface RecordingState {
  isRecording: boolean;
  currentDuration: number;
  currentFilePath: string;
}
