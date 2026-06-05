import { socket } from '@kit.NetworkKit';
import { connection } from '@kit.NetworkKit';
import { fileIo as fs } from '@kit.CoreFileKit';
import type { Recording } from '../data/models';

/**
 * 传输状态枚举
 */
export enum TransferState {
  IDLE = 'idle',
  STARTING = 'starting',       // 正在启动服务
  WAITING = 'waiting',         // 等待扫码连接
  TRANSFERRING = 'transferring', // 传输中
  SUCCESS = 'success',         // 传输完成
  FAILED = 'failed'            // 失败
}

/**
 * 传输进度信息
 */
export interface TransferProgress {
  state: TransferState;
  message: string;
  downloadUrl: string; // 二维码内容
}

/**
 * 局域网文件传输管理器
 * 手表端启动简易 HTTP 服务，生成二维码供手机扫码下载录音文件
 *
 * 流程：
 *   1. startServer(recording) → 获取本机 IP → 启动 TCP 服务监听端口
 *   2. 返回 downloadUrl（如 http://192.168.x.x:8080/）
 *   3. 手机扫码 → 浏览器发起 GET 请求 → 手表响应文件数据
 *   4. 传输完成自动关闭服务
 */
export class TransferManager {
  private static instance: TransferManager;

  // HTTP 服务配置
  private readonly SERVER_PORT: number = 8080;
  private readonly TIMEOUT_MS: number = 120000; // 2分钟超时自动关闭

  // 状态
  private currentState: TransferState = TransferState.IDLE;
  private tcpServer: socket.TCPSocketServer | null = null;
  private currentRecording: Recording | null = null;
  private localIp: string = '';
  private timerId: number = -1;

  // 回调
  private progressCallback: ((progress: TransferProgress) => void) | null = null;

  static getInstance(): TransferManager {
    if (!TransferManager.instance) {
      TransferManager.instance = new TransferManager();
    }
    return TransferManager.instance;
  }

  getState(): TransferState {
    return this.currentState;
  }

  /**
   * 启动 HTTP 文件下载服务并返回下载链接
   */
  async startServer(
    recording: Recording,
    onProgress?: (progress: TransferProgress) => void
  ): Promise<string> {
    if (this.currentState !== TransferState.IDLE) {
      console.warn('[TransferManager] 已有服务运行中');
      return this.buildDownloadUrl();
    }

    this.progressCallback = onProgress ?? null;
    this.currentRecording = recording;

    try {
      // 第一步：获取本机 IP 地址
      this.emitState(TransferState.STARTING, '正在获取网络地址...');
      this.localIp = await this.getLocalIpAddress();
      if (!this.localIp) {
        throw new Error('无法获取设备IP，请检查网络连接');
      }

      // 第二步：启动 TCP 服务
      this.emitState(TransferState.WAITING, '等待手机扫码...');
      await this.startHttpServer();

      // 设置超时自动关闭
      this.timerId = setTimeout(() => {
        this.stopServer();
        this.emitState(TransferState.FAILED, '等待超时，请重试');
      }, this.TIMEOUT_MS);

      const downloadUrl = this.buildDownloadUrl();
      // 确保URL有效才返回
      if (!downloadUrl || downloadUrl.length === 0) {
        throw new Error('生成的下载链接无效');
      }
      return downloadUrl;
    } catch (error) {
      console.error(`[TransferManager] 启动失败: ${error}`);
      this.emitState(TransferState.FAILED, '启动失败，请重试');
      this.cleanup();
      return '';
    }
  }

  /**
   * 停止服务
   */
  async stopServer(): Promise<void> {
    if (this.timerId !== -1) {
      clearTimeout(this.timerId);
      this.timerId = -1;
    }
    try {
      if (this.tcpServer) {
        await this.tcpServer.close();
        this.tcpServer = null;
      }
    } catch (err) {
      console.warn('[TransferManager] 关闭服务异常:', err);
    }
    this.cleanup();
  }

  // ==================== 内部方法 ====================

  /**
   * 获取设备局域网 IP 地址
   * 注意：手表设备默认网络可能是蓝牙（通过手机共享），蓝牙网络的 linkAddresses 可能不包含可用 IPv4
   * 因此需要遍历所有网络，优先选择 WiFi/以太网类型的网络
   */
  private async getLocalIpAddress(): Promise<string> {
    // 策略1：先尝试遍历所有网络，优先找 WiFi/以太网的 IPv4 地址
    try {
      const allNets = await connection.getAllNets();
      if (allNets && allNets.length > 0) {
        for (let i = 0; i < allNets.length; i++) {
          const ip = await this.tryGetIpFromNetHandle(allNets[i]);
          if (ip) {
            console.info(`[TransferManager] 从网络${allNets[i].netId}获取到IP: ${ip}`);
            return ip;
          }
        }
      }
    } catch (e) {
      console.warn('[TransferManager] getAllNets 获取失败，回退到默认网络:', e);
    }

    // 策略2：回退到 getDefaultNet（原有逻辑）
    try {
      const netHandle = await connection.getDefaultNet();
      if (netHandle.netId === 0) {
        throw new Error('无网络连接');
      }
      const ip = await this.tryGetIpFromNetHandle(netHandle);
      if (ip) {
        return ip;
      }
    } catch (e) {
      console.error('[TransferManager] 获取默认网络失败:', e);
    }

    throw new Error('未找到可用IP地址');
  }

  /**
   * 从指定 NetHandle 尝试提取 IPv4 地址
   */
  private async tryGetIpFromNetHandle(netHandle: connection.NetHandle): Promise<string> {
    try {
      const props = await connection.getConnectionProperties(netHandle);
      if (!props || !props.linkAddresses || props.linkAddresses.length === 0) {
        return '';
      }
      for (let i = 0; i < props.linkAddresses.length; i++) {
        const addr = props.linkAddresses[i].address;
        // family: 1=IPv4, 2=IPv6；排除链路本地地址(169.254.x.x)
        if (addr.family === 1 && addr.address && !addr.address.startsWith('169.254.')) {
          return addr.address;
        }
      }
    } catch (e) {
      console.warn(`[TransferManager] 网络${netHandle.netId}获取属性失败:`, e);
    }
    return '';
  }

  /**
   * 构建 HTTP 下载 URL
   */
  private buildDownloadUrl(): string {
    // 确保localIp有效且不为空
    if (!this.localIp || this.localIp.length === 0) {
      return '';
    }
    return `http://${this.localIp}:${this.SERVER_PORT}/download`;
  }

  /**
   * 启动 TCP HTTP 服务
   */
  private async startHttpServer(): Promise<void> {
    this.tcpServer = socket.constructTCPSocketServerInstance();

    // 监听客户端连接
    this.tcpServer.on('connect', (conn: socket.TCPSocketConnection) => {
      this.handleClientConnection(conn);
    });

    // 监听错误
    this.tcpServer.on('error', (err: Error) => {
      console.error('[TransferManager] Socket 错误:', err.message);
    });

    // 绑定并开始监听
    let listenAddr: socket.NetAddress = {
      address: '0.0.0.0',
      port: this.SERVER_PORT,
      family: 1 // IPv4
    };
    await this.tcpServer.listen(listenAddr);
    console.info(`[TransferManager] HTTP 服务已启动: ${this.localIp}:${this.SERVER_PORT}`);
  }

  /**
   * 处理客户端连接（解析 HTTP 请求并发送文件）
   */
  private handleClientConnection(conn: socket.TCPSocketConnection): void {
    conn.on('message', (info: socket.SocketMessageInfo) => {
      this.handleHttpRequest(conn, info.message);
    });
    conn.on('close', () => {
      console.info('[TransferManager] 客户端已断开');
    });
    conn.on('error', (err: Error) => {
      console.error('[TransferManager] 客户端连接错误:', err.message);
    });
  }

  /**
   * 解析 HTTP GET 请求并响应文件数据
   */
  private async handleHttpRequest(conn: socket.TCPSocketConnection, rawData: ArrayBuffer): Promise<void> {
    // 将接收到的数据转为字符串解析 HTTP 请求
    const uint8Data = new Uint8Array(rawData);
    let requestStr = '';
    for (let i = 0; i < uint8Data.length; i++) {
      requestStr += String.fromCharCode(uint8Data[i]);
    }

    console.info(`[TransferManager] 收到请求:\n${requestStr.substring(0, 200)}`);

    // 解析请求行：GET /download HTTP/1.1
    const lines = requestStr.split('\r\n');
    if (lines.length === 0) {
      this.sendResponse(conn, 400, 'Bad Request', '', false);
      return;
    }

    const requestLine = lines[0]; // e.g., "GET /download HTTP/1.1"
    const parts = requestLine.split(' ');
    if (parts.length < 2 || parts[0] !== 'GET') {
      this.sendResponse(conn, 405, 'Method Not Allowed', '', false);
      return;
    }

    const path = parts[1];

    // 只处理 /download 路径
    if (path !== '/download') {
      this.sendResponse(conn, 404, 'Not Found', '<html><body>404 Not Found</body></html>', true);
      return;
    }

    // 检查是否有待发送的录音文件
    if (!this.currentRecording || !this.currentRecording.filePath) {
      this.sendResponse(conn, 500, 'Internal Server Error', '<html><body>No file available</body></html>', true);
      return;
    }

    // 开始传输文件
    this.emitState(TransferState.TRANSFERRING, '正在传输...');

    try {
      const filePath = this.currentRecording.filePath;
      const fileName = this.currentRecording.name + '.m4a';

      // 打开文件获取大小
      const stat = fs.statSync(filePath);
      const fileSize = stat.size;

      // 构造 HTTP 响应头
      const headers: string[] = [
        'HTTP/1.1 200 OK',
        'Content-Type: audio/mp4',
        `Content-Disposition: attachment; filename="${fileName}"`,
        `Content-Length: ${fileSize}`,
        'Connection: close',
        'Access-Control-Allow-Origin: *',
        '\r\n'
      ];
      const headerStr = headers.join('\r\n');

      // 发送响应头
      const headerBytes = this.stringToUint8Array(headerStr);
      await this.sendToSocket(conn, headerBytes.buffer as ArrayBuffer);

      // 流式发送文件内容（分块读取避免内存溢出）
      const CHUNK_SIZE = 8192; // 8KB 每块
      const fileFd = fs.openSync(filePath, fs.OpenMode.READ_ONLY);
      let offset = 0;
      let sentTotal = 0;

      while (offset < fileSize) {
        const readLen = Math.min(CHUNK_SIZE, fileSize - offset);
        const buffer = new ArrayBuffer(readLen);
        fs.readSync(fileFd.fd, buffer, { offset: offset, length: readLen });
        await this.sendToSocket(conn, buffer);
        offset += readLen;
        sentTotal += readLen;

        // 更新进度
        const percent = Math.round(sentTotal / fileSize * 100);
        this.emitState(TransferState.TRANSFERRING, `传输中... ${percent}%`);
      }

      fs.closeSync(fileFd);

      // 传输完成
      console.info(`[TransferManager] 文件传输完成: ${fileName} (${fileSize} bytes)`);
      this.emitState(TransferState.SUCCESS, '传输完成！');

      // 延迟后自动关闭服务
      setTimeout(() => {
        this.stopServer();
      }, 3000);

    } catch (err) {
      console.error('[TransferManager] 读取文件失败:', err);
      this.sendResponse(conn, 500, 'Internal Server Error', '<html><body>File read error</body></html>', true);
      this.emitState(TransferState.FAILED, '传输失败');
    }
  }

  /**
   * 发送简单 HTTP 响应（错误页等）
   */
  private sendResponse(
    conn: socket.TCPSocketConnection,
    statusCode: number,
    statusText: string,
    body: string,
    isHtml: boolean
  ): void {
    const contentType = isHtml ? 'text/html; charset=utf-8' : 'text/plain';
    const response: string[] = [
      `HTTP/1.1 ${statusCode} ${statusText}`,
      `Content-Type: ${contentType}`,
      `Content-Length: ${body.length}`,
      'Connection: close',
      '\r\n',
      body
    ];
    const data = this.stringToUint8Array(response.join('\r\n'));
    conn.send({ data: data.buffer as ArrayBuffer });
  }

  /**
   * 向 socket 发送数据（Promise 封装）
   */
  private sendToSocket(conn: socket.TCPSocketConnection, data: ArrayBuffer): Promise<void> {
    return new Promise<void>((resolve, reject) => {
      conn.send({ data: data }, (err: Error) => {
        if (err) {
          reject(err);
        } else {
          resolve();
        }
      });
    });
  }

  /**
   * 字符串转 Uint8Array（ArkTS 不支持 TextEncoder）
   */
  private stringToUint8Array(str: string): Uint8Array {
    const result = new Uint8Array(new ArrayBuffer(str.length));
    for (let i = 0; i < str.length; i++) {
      result[i] = str.charCodeAt(i);
    }
    return result;
  }

  /**
   * 更新状态并通知回调
   */
  // Line 363-373 改进
  private emitState(state: TransferState, message: string): void {
    this.currentState = state;
    if (this.progressCallback) {
      const url = this.buildDownloadUrl();

      // ✅ 只在URL有效且非STARTING状态时传递
      const validUrl = (url && url.length > 0 && state !== TransferState.STARTING)
        ? url
        : '';

      this.progressCallback({
        state: state,
        message: message,
        downloadUrl: validUrl
      });
    }
  }

  /**
   * 清理资源
   */
  private cleanup(): void {
    this.currentState = TransferState.IDLE;
    this.currentRecording = null;
    this.localIp = '';
    this.progressCallback = null;
    this.tcpServer = null;
  }
}
