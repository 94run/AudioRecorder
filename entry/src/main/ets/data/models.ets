export interface Recording {
  id: string;
  name: string;
  duration: number;
  filePath: string;
  createdAt: string;
  uploaded: boolean;
  size: number;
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
