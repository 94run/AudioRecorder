import { socket } from '@kit.NetworkKit';
import { connection } from '@kit.NetworkKit';
import { fileIo as fs } from '@kit.CoreFileKit';
import { WindowManager } from './WindowManager';
import type { Recording } from '../data/models';

/**
 * 传输状态枚举
 */
export enum TransferState {
  IDLE = 'idle',
  STARTING = 'starting',           // 正在启动服务
  WAITING = 'waiting',             // 等待扫码连接
  READY_TO_DOWNLOAD = 'ready',     // 手机已连接，等待用户在手机端点击下载
  TRANSFERRING = 'transferring',   // 传输中
  SUCCESS = 'success',             // 传输完成
  FAILED = 'failed'                // 失败
}

/**
 * 传输进度信息
 */
export interface TransferProgress {
  state: TransferState;
  message: string;
  downloadUrl: string;     // 二维码内容
  percent: number;         // 传输进度 0-100
  fileName: string;        // 待传输文件名（用于手机端展示）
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
  private readonly TIMEOUT_MS: number = 120000;   // 2分钟超时自动关闭
  private readonly CHUNK_SIZE: number = 65536;    // 64KB 每块，加大单次发送量提升大文件传输吞吐
  private readonly PROGRESS_INTERVAL_MS: number = 200; // 进度上报最小间隔（避免 UI 频繁刷新）

  // 状态
  private currentState: TransferState = TransferState.IDLE;
  private tcpServer: socket.TCPSocketServer | null = null;
  private currentRecording: Recording | null = null;
  private localIp: string = '';
  private timerId: number = -1;
  private lastProgressEmit: number = 0;
  private screenOnActive: boolean = false;   // 是否处于屏幕常亮状态
  private transferInProgress: boolean = false; // 是否正处于文件传输流程中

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
    this.transferInProgress = false;
    this.lastProgressEmit = 0;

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
        // 先发失败事件（让 UI 更新），再 stop（关屏幕常亮 + 释放资源）
        this.emitState(TransferState.FAILED, '等待超时，请重试');
        this.stopServer();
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
   * 解析 HTTP GET 请求并响应
   * - GET /           → 返回含「点击下载」按钮的 HTML 落地页（仅展示，不传输文件）
   * - GET /download   → 用户在手机端点击下载按钮后触发，真正开始文件传输
   */
  private async handleHttpRequest(conn: socket.TCPSocketConnection, rawData: ArrayBuffer): Promise<void> {
    // 将接收到的数据转为字符串解析 HTTP 请求
    const uint8Data = new Uint8Array(rawData);
    let requestStr = '';
    for (let i = 0; i < uint8Data.length; i++) {
      requestStr += String.fromCharCode(uint8Data[i]);
    }

    console.info(`[TransferManager] 收到请求:\n${requestStr.substring(0, 200)}`);

    // 解析请求行：GET /path HTTP/1.1
    const lines = requestStr.split('\r\n');
    if (lines.length === 0) {
      this.sendResponse(conn, 400, 'Bad Request', '', false);
      return;
    }

    const requestLine = lines[0];
    const parts = requestLine.split(' ');
    if (parts.length < 2 || parts[0] !== 'GET') {
      this.sendResponse(conn, 405, 'Method Not Allowed', '', false);
      return;
    }

    // 解析请求路径（去除 query string 和 fragment）
    const fullPath = parts[1];
    const pathOnly = fullPath.split('?')[0].split('#')[0];

    // 路由分发
    if (pathOnly === '/' || pathOnly === '/index.html') {
      // 落地页：展示 "请点击下载" 按钮，不真正传输文件
      this.handleLandingPage(conn);
      return;
    }

    if (pathOnly !== '/download') {
      this.sendResponse(conn, 404, 'Not Found', '<html><body>404 Not Found</body></html>', true);
      return;
    }

    // /download 才会真正开始文件传输
    // 检查是否有待发送的录音文件
    if (!this.currentRecording || !this.currentRecording.filePath) {
      this.sendResponse(conn, 500, 'Internal Server Error', '<html><body>No file available</body></html>', true);
      return;
    }

    // 防止用户多次点击 / 多次并发请求触发重复传输
    if (this.transferInProgress) {
      this.sendResponse(conn, 429, 'Too Many Requests',
        '<html><body><h3>文件正在传输中，请稍候...</h3></body></html>', true);
      return;
    }
    this.transferInProgress = true;

    // 重置超时计时器（用户已开始操作，重新计时 2 分钟）
    if (this.timerId !== -1) {
      clearTimeout(this.timerId);
    }
    this.timerId = setTimeout(() => {
      this.emitState(TransferState.FAILED, '传输超时，请重试');
      this.stopServer();
    }, this.TIMEOUT_MS);

    // 开始传输文件
    this.lastProgressEmit = 0;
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
      const fileFd = fs.openSync(filePath, fs.OpenMode.READ_ONLY);
      let offset = 0;
      let sentTotal = 0;

      while (offset < fileSize) {
        const readLen = Math.min(this.CHUNK_SIZE, fileSize - offset);
        const buffer = new ArrayBuffer(readLen);
        fs.readSync(fileFd.fd, buffer, { offset: offset, length: readLen });
        await this.sendToSocket(conn, buffer);
        offset += readLen;
        sentTotal += readLen;

        // 节流上报进度，避免大文件下频繁刷新导致手表端 UI 卡顿
        const now = Date.now();
        if (now - this.lastProgressEmit >= this.PROGRESS_INTERVAL_MS || sentTotal >= fileSize) {
          this.lastProgressEmit = now;
          const percent = Math.round(sentTotal / fileSize * 100);
          this.emitProgress(percent, `传输中... ${percent}%`);
        }
      }

      fs.closeSync(fileFd);

      // 传输完成 → emitState 内部 applyScreenOnPolicy(SUCCESS) 会自动关闭屏幕常亮
      this.emitState(TransferState.SUCCESS, '传输完成！');

      // 延迟后自动关闭服务
      setTimeout(() => {
        this.stopServer();
      }, 3000);

    } catch (err) {
      console.error('[TransferManager] 读取文件失败:', err);
      try {
        this.sendResponse(conn, 500, 'Internal Server Error', '<html><body>File read error</body></html>', true);
      } catch (e) {
        // conn 已断开，忽略
      }
      // emitState(FAILED) 内部 applyScreenOnPolicy(FAILED) 会自动关闭屏幕常亮
      this.emitState(TransferState.FAILED, '传输失败');
    } finally {
      this.transferInProgress = false;
      // 终极保险：无论上面路径怎么走，传输循环结束时强制关闭屏幕常亮
      // （应对 emitState 异常、状态机跳变等极端情况）
      WindowManager.forceResetKeepScreenOn();
    }
  }

  /**
   * 处理落地页请求：返回含「点击下载」按钮的 HTML
   * 命中此路径意味着手机浏览器已扫码进入，但用户尚未点击下载
   */
  private handleLandingPage(conn: socket.TCPSocketConnection): void {
    // 仅当还处于 WAITING 状态时切换为 READY_TO_DOWNLOAD，避免重复触发
    if (this.currentState === TransferState.WAITING) {
      this.emitState(TransferState.READY_TO_DOWNLOAD, '手机已连接，请在手机上点击下载');
    }
    // 重新计时 2 分钟（用户在浏览落地页）
    if (this.timerId !== -1) {
      clearTimeout(this.timerId);
    }
    this.timerId = setTimeout(() => {
      this.emitState(TransferState.FAILED, '等待超时，请重试');
      this.stopServer();
    }, this.TIMEOUT_MS);

    const fileName = this.currentRecording
      ? `${this.currentRecording.name}.m4a`
      : 'recording.m4a';

    // 简单中文 HTML，含样式化的「点击下载」按钮
    const html = `<!DOCTYPE html>
<html lang="zh-CN">
<head>
<meta charset="UTF-8">
<meta name="viewport" content="width=device-width,initial-scale=1.0,maximum-scale=1.0,user-scalable=no">
<title>手表文件下载</title>
<style>
  * { margin:0; padding:0; box-sizing:border-box; -webkit-tap-highlight-color:transparent; }
  html,body { width:100%; height:100%; }
  body {
    font-family: -apple-system, "PingFang SC", "Microsoft YaHei", sans-serif;
    background: linear-gradient(135deg, #1a1a1a 0%, #2a2a2a 100%);
    color: #fff;
    display: flex;
    flex-direction: column;
    align-items: center;
    justify-content: center;
    padding: 24px;
    min-height: 100vh;
  }
  .card {
    background: rgba(255,255,255,0.08);
    border-radius: 16px;
    padding: 28px 20px;
    width: 100%;
    max-width: 360px;
    text-align: center;
    backdrop-filter: blur(10px);
    box-shadow: 0 4px 24px rgba(0,0,0,0.3);
  }
  .icon {
    width: 64px; height: 64px;
    background: linear-gradient(135deg, #4facfe 0%, #00f2fe 100%);
    border-radius: 50%;
    margin: 0 auto 16px;
    display: flex;
    align-items: center;
    justify-content: center;
    font-size: 32px;
  }
  h1 { font-size: 18px; font-weight: 600; margin-bottom: 8px; }
  .filename {
    font-size: 13px;
    color: rgba(255,255,255,0.65);
    margin-bottom: 24px;
    word-break: break-all;
  }
  .download-btn {
    display: inline-block;
    background: linear-gradient(135deg, #4facfe 0%, #00f2fe 100%);
    color: #fff;
    text-decoration: none;
    padding: 14px 40px;
    border-radius: 30px;
    font-size: 16px;
    font-weight: 600;
    box-shadow: 0 4px 16px rgba(79,172,254,0.4);
    transition: transform 0.1s;
  }
  .download-btn:active { transform: scale(0.96); }
  .tip { font-size: 12px; color: rgba(255,255,255,0.5); margin-top: 16px; }
</style>
</head>
<body>
  <div class="card">
    <div class="icon">🎙️</div>
    <h1>手表录音文件</h1>
    <div class="filename">${this.escapeHtml(fileName)}</div>
    <a class="download-btn" href="/download" download>点击下载</a>
    <div class="tip">点击按钮将开始下载</div>
  </div>
</body>
</html>`;

    this.sendResponse(conn, 200, 'OK', html, true);
  }

  /**
   * HTML 实体转义，防止文件名中特殊字符破坏页面
   */
  private escapeHtml(s: string): string {
    let out = '';
    for (let i = 0; i < s.length; i++) {
      const c = s.charAt(i);
      switch (c) {
        case '&': out += '&amp;'; break;
        case '<': out += '&lt;'; break;
        case '>': out += '&gt;'; break;
        case '"': out += '&quot;'; break;
        case "'": out += '&#39;'; break;
        default: out += c;
      }
    }
    return out;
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
   * 同时根据状态自动控制屏幕常亮（详见 applyScreenOnPolicy）：
   *   - 进入 WAITING / READY_TO_DOWNLOAD / TRANSFERRING → 保持常亮
   *   - 进入 SUCCESS / FAILED / IDLE                  → 关闭常亮
   */
  private emitState(state: TransferState, message: string): void {
    this.currentState = state;
    this.applyScreenOnPolicy(state);

    if (this.progressCallback) {
      const url = this.buildDownloadUrl();
      // 只在URL有效且非STARTING状态时传递
      const validUrl = (url && url.length > 0 && state !== TransferState.STARTING)
        ? url
        : '';

      const fileName = this.currentRecording
        ? `${this.currentRecording.name}.m4a`
        : '';

      this.progressCallback({
        state: state,
        message: message,
        downloadUrl: validUrl,
        percent: 0,
        fileName: fileName
      });
    }
  }

  /**
   * 单独上报传输进度（不切换状态、不影响屏幕常亮策略）
   * 用于大文件分块传输时，节流刷新 UI 上的圆形进度图
   */
  private emitProgress(percent: number, message: string): void {
    if (!this.progressCallback) {
      return;
    }
    const url = this.buildDownloadUrl();
    const validUrl = (url && url.length > 0) ? url : '';
    const fileName = this.currentRecording
      ? `${this.currentRecording.name}.m4a`
      : '';
    this.progressCallback({
      state: this.currentState,
      message: message,
      downloadUrl: validUrl,
      percent: percent,
      fileName: fileName
    });
  }

  /**
   * 根据状态自动控制屏幕常亮
   *
   * 设计思路：用户点击分享后，进入"找手机→扫码→点击下载→等待传输"的完整流程，
   *          全程需要看着手表屏幕，因此从分享开始就一直保持屏幕常亮。
   *
   * 状态机策略：
   *   - STARTING            → 保持系统默认（IP 获取非常短暂，无需介入）
   *   - WAITING             → 开启常亮（QR 码已显示，等待用户找手机+扫码）
   *   - READY_TO_DOWNLOAD   → 保持常亮（手机已扫码，等待用户点下载）
   *   - TRANSFERRING        → 保持常亮（文件传输中）
   *   - SUCCESS / FAILED    → 关闭常亮（任务结束）
   *   - IDLE                → 关闭常亮（资源已清理）
   *
   * 幂等保护：screenOnActive 标志位避免重复调用 setWindowKeepScreenOn
   */
  private applyScreenOnPolicy(state: TransferState): void {
    // 分享全流程需要屏幕常亮
    const shouldKeepOn =
      state === TransferState.WAITING
      || state === TransferState.READY_TO_DOWNLOAD
      || state === TransferState.TRANSFERRING;

    if (shouldKeepOn) {
      if (!this.screenOnActive) {
        this.screenOnActive = true;
        WindowManager.setKeepScreenOn(true);
      }
    } else {
      // 任务结束（SUCCESS / FAILED / IDLE / STARTING）→ 关闭常亮
      if (this.screenOnActive) {
        this.screenOnActive = false;
        WindowManager.setKeepScreenOn(false);
      }
    }
  }

  /**
   * 清理资源
   */
  private cleanup(): void {
    // 兜底：无论何种清理路径都要关闭屏幕常亮，恢复系统默认休眠策略
    if (this.screenOnActive) {
      this.screenOnActive = false;
      WindowManager.setKeepScreenOn(false);
    }
    this.currentState = TransferState.IDLE;
    this.currentRecording = null;
    this.localIp = '';
    this.progressCallback = null;
    this.tcpServer = null;
    this.transferInProgress = false;
    this.lastProgressEmit = 0;
  }
}
