import { socket } from '@kit.NetworkKit';
import { connection } from '@kit.NetworkKit';
import { fileIo as fs } from '@kit.CoreFileKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { WindowManager } from './WindowManager';
import type { Recording } from '../data/models';

/**
 * 传输状态枚举
 */
export enum TransferState {
  IDLE = 'idle',
  STARTING = 'starting',           // 正在启动服务
  WAITING = 'waiting',             // 等待扫码连接
  TRANSFERRING = 'transferring',   // 传输中
  SUCCESS = 'success',             // 传输完成
  FAILED = 'failed',               // 失败（文件传输过程中出错 / 浏览器取消）
  TIMEOUT = 'timeout'              // 扫码超时（页面展示1分钟内无人扫码）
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
 *   2. 返回 downloadUrl（http://192.168.x.x:8080/download，二维码内容）
 *   3. 手机扫码 → 浏览器直接请求 /download → 手表响应文件流
 *   4. 传输完成自动关闭服务
 */
export class TransferManager {
  private static instance: TransferManager;

  // HTTP 服务配置
  private readonly SERVER_PORT: number = 8080;
  private readonly SCAN_TIMEOUT_MS: number = 60000;  // 1分钟：扫码页面等待扫码超时
  private readonly TIMEOUT_MS: number = 120000;     // 2分钟：用户已扫码但未操作的兜底超时
  // 分块传输：根据文件大小动态调整 chunk，平衡手表内存与吞吐
  private readonly CHUNK_SIZE_SMALL: number = 16384;     // 16KB  - 小文件（< 5MB）
  private readonly CHUNK_SIZE_MEDIUM: number = 65536;    // 64KB  - 中等文件（5MB - 50MB）
  private readonly CHUNK_SIZE_LARGE: number = 131072;    // 128KB - 大文件（> 50MB）
  private readonly SMALL_FILE_THRESHOLD: number = 5 * 1024 * 1024;   // 5MB
  private readonly LARGE_FILE_THRESHOLD: number = 50 * 1024 * 1024;  // 50MB
  private readonly PROGRESS_INTERVAL_MS: number = 200; // 进度上报最小间隔（避免 UI 频繁刷新）

  // 传输时序控制（核心：解决"手表推得太快"问题）
  private readonly PREWARM_SIZE: number = 4096;               // 预热包：4KB（先发一小块触发浏览器渲染下载 UI）
  private readonly PREWARM_WAIT_MS: number = 1500;            // 预热后等待：1500ms（让浏览器有时间渲染下载 UI）
  private readonly PROBE_SIZE: number = 16384;                // 探测包：16KB（与 STREAM_SEND_BUFFER 对齐，触发内核反压）
  private readonly PROBE_FAST_MS: number = 1000;              // 探测 send() 耗时阈值：> 1s = 浏览器未在读数据
  private readonly STREAM_SEND_BUFFER: number = 16384;        // 内核 TCP 发送缓冲：16KB
  private readonly STREAM_CHUNK_SIZE: number = 16384;         // 推流 chunk：16KB（与 sendBufferSize 对齐）

  // 状态
  private currentState: TransferState = TransferState.IDLE;
  private tcpServer: socket.TCPSocketServer | null = null;
  private currentRecording: Recording | null = null;
  private localIp: string = '';
  private timerId: number = -1;
  private lastProgressEmit: number = 0;
  private screenOnActive: boolean = false;   // 是否处于屏幕常亮状态
  private transferInProgress: boolean = false; // 是否正处于文件传输流程中
  private clientCancelled: boolean = false;    // 浏览器侧是否已断开（用户点取消/网络中断）
  private transferCompleted: boolean = false;  // 所有字节是否已成功 send() 回调（用于区分"下载完成"和"用户取消"）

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

      // 设置扫码超时自动关闭（1分钟）
      // 此为"等待扫码"阶段的超时：QR 码已展示，但 1 分钟内无手机扫码连接
      this.timerId = setTimeout(() => {
        // 先发超时事件（让 UI 更新），再 stop（关屏幕常亮 + 释放资源）
        this.emitState(TransferState.TIMEOUT, '扫码超时\n请重新分享！');
        this.stopServer();
      }, this.SCAN_TIMEOUT_MS);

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
   * 构建二维码 URL（直接下载入口）
   *
   * 流程：手表展示 QR 码 → 手机扫码 → 浏览器直接打开 `/download`
   *       → 服务端响应 audio/mp4 + Content-Disposition: attachment
   *       → 浏览器弹出下载/保存对话框，开始接收文件流
   */
  private buildDownloadUrl(): string {
    if (!this.localIp || this.localIp.length === 0) {
      return '';
    }
    return `http://${this.localIp}:${this.SERVER_PORT}/download`;
  }

  /**
   * 根据文件大小动态选择 chunk 大小
   *
   * 策略（三档分段，平衡手表内存与传输吞吐）：
   *   - < 5MB   → 16KB   小文件用小块，减少末段浪费
   *   - 5–50MB  → 64KB   中等文件均衡（默认值）
   *   - > 50MB  → 128KB  大文件用大块，减少 syscall 次数提升吞吐
   *
   * 约束：单 chunk 内存占用峰值约 chunkSize + TCP 发送缓冲，
   *       即使是 128KB 在手表设备上也完全可接受。
   */
  private getChunkSize(fileSize: number): number {
    if (fileSize < this.SMALL_FILE_THRESHOLD) {
      return this.CHUNK_SIZE_SMALL;
    }
    if (fileSize < this.LARGE_FILE_THRESHOLD) {
      return this.CHUNK_SIZE_MEDIUM;
    }
    return this.CHUNK_SIZE_LARGE;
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

    // 关键：调小内核 TCP 发送缓冲 + 关闭 Nagle
    // 目的：让 watch 的 send() 真正被网络反压控制
    //   - sendBufferSize = 16KB：每条连接的内核缓冲只能塞 16KB
    //     一旦浏览器读得慢，缓冲塞满，send() 就会阻塞 / 延迟回调
    //     watch 的 sentTotal 才能真实反映"已到达浏览器的字节"
    //   - TCPNoDelay = true：关闭 Nagle，避免小包合并造成进度卡顿
    // 这两个是"进度 % 显示准确"的核心机制
    await this.applyServerSocketOptions();
  }

  /**
   * 设置服务端 socket 选项（继承到每个连接）
   */
  private applyServerSocketOptions(): Promise<void> {
    return new Promise<void>((resolve: () => void, reject: (e: Error) => void) => {
      const opts: socket.TCPExtraOptions = {
        sendBufferSize: this.STREAM_SEND_BUFFER,
        receiveBufferSize: this.STREAM_SEND_BUFFER,
        TCPNoDelay: true,
        keepAlive: true
      };
      this.tcpServer!.setExtraOptions(opts, (err: BusinessError) => {
        if (err) {
          console.warn(`[TransferManager] setExtraOptions 失败: ${err.message}`);
          // 失败不致命：回退到默认缓冲
          resolve();
        } else {
          console.info(`[TransferManager] socket 选项已设置: sendBufferSize=${this.STREAM_SEND_BUFFER}B, TCPNoDelay=true`);
          resolve();
        }
      });
    });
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
      // 关键：仅在"未完成传输"时才算取消。
      // - transferCompleted=true：所有字节都 send() 成功了，浏览器主动关闭连接（HTTP Connection: close 正常行为），不算取消
      // - transferCompleted=false：传输中途断开（用户取消/网络中断），才算取消
      if (!this.transferCompleted) {
        this.clientCancelled = true;
      }
    });
    conn.on('error', (err: Error) => {
      console.error('[TransferManager] 客户端连接错误:', err.message);
      this.clientCancelled = true;
    });
  }

  /**
   * 解析 HTTP GET 请求并响应
   * - GET /download   → 触发文件传输
   * - 其他路径        → 404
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

    // 路由分发：仅 /download 触发文件传输，其他路径 404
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

    // 重置浏览器取消标志（确保本次传输开始时标志干净）
    this.clientCancelled = false;
    this.transferCompleted = false;  // 重置传输完成标志

    // 重置超时计时器（用户已开始操作，重新计时 2 分钟）
    // 注意：这里用 TIMEOUT_MS（2分钟）而非常亮的 SCAN_TIMEOUT_MS（1分钟），
    // 因为用户已经进入下载阶段，应给予更充裕的时间完成操作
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
        `Content-Disposition: attachment; filename="${fileName}"; filename*=UTF-8''${this.encodeUtf8FileName(fileName)}`,
        `Content-Length: ${fileSize}`,
        'Connection: close',
        'Access-Control-Allow-Origin: *',
        '\r\n'
      ];
      const headerStr = headers.join('\r\n');

      // 发送响应头
      const headerBytes = this.stringToUint8Array(headerStr);
      await this.sendToSocket(conn, headerBytes.buffer as ArrayBuffer);

      // 打开文件（后续分块读取用）
      const fileFd = fs.openSync(filePath, fs.OpenMode.READ_ONLY);

      // ===== 第一阶段：发送预热包 =====
      // 目的：浏览器一旦收到 body 的第一个字节，下载 UI 才会真正弹出
      //       （仅响应头还不够，很多浏览器要看到 body 才会触发下载）
      // 策略：先发 4KB 预热包 → 固定等待 1500ms（让浏览器渲染 UI）
      //       → 回压探测（让内核 TCP 反压告诉我们浏览器是否在读）
      // 小文件（≤ 4KB）退化处理：预热包就是整个文件
      const prewarmLen = Math.min(this.PREWARM_SIZE, fileSize);
      const prewarmBuffer = new ArrayBuffer(prewarmLen);
      fs.readSync(fileFd.fd, prewarmBuffer, { offset: 0, length: prewarmLen });
      // 关键：极小文件（fileSize ≤ 4KB）场景下，预热包就已经发完整个文件
      // 必须在 await sendToSocket 之前就标记 transferCompleted=true
      // 否则 await 期间浏览器关闭连接 → close handler 看到 transferCompleted=false
      // → 误判为"用户取消"
      if (prewarmLen >= fileSize) {
        this.transferCompleted = true;
        console.info(`[TransferManager] 极小文件：预热包将发完全部 ${fileSize}B，标记 transferCompleted=true`);
      }
      await this.sendToSocket(conn, prewarmBuffer);
      console.info(`[TransferManager] 预热包已发送: ${prewarmLen}B，等待 ${this.PREWARM_WAIT_MS}ms`);

      // 关键：预热包也要计入进度并立即上报（修复"小文件卡 66%" bug）
      // 不上报的话，对一个 30KB 文件，用户在 1.5s 等待期间看到的还是 0%
      const prewarmPercent = Math.round(prewarmLen / fileSize * 100);
      this.emitProgress(prewarmPercent, `准备中... ${prewarmPercent}%`);

      // 固定等待：让浏览器有时间渲染下载 UI
      // 期间如果 conn.on('close') 触发，clientCancelled 会被置 true
      await new Promise<void>((resolve: () => void) => setTimeout(resolve, this.PREWARM_WAIT_MS));

      // ===== 第二阶段：判断是否被取消 =====
      if (this.clientCancelled) {
        console.info('[TransferManager] 预热阶段浏览器断开（用户取消），终止传输');
        try { fs.closeSync(fileFd); } catch (e) { /* 忽略 */ }
        // 注意：不主动发响应（连接已断），直接 FAILED 让 UI 进入失败态
        this.emitState(TransferState.FAILED, '浏览器已取消下载');
        return;
      }

      // ===== 第三阶段：回压探测（核心：让内核反压告诉我们浏览器是否在读）=====
      // 原理：内核 TCP 发送缓冲 = 16KB（STREAM_SEND_BUFFER）。
      //       预热包 4KB 已占用 4KB，缓冲内剩余可用空间 = 12KB。
      //       探测包 = 16KB → 故意超过剩余空间，让 send() 在内核缓冲填满后阻塞：
      //         - 浏览器正在读数据 → 内核缓冲有出有进 → send() 几十 ms 内回调
      //         - 浏览器未响应/卡死/未决定保存 → send() 长时间阻塞或直接失败
      // 优点：不依赖固定等待时间猜测浏览器状态；由内核滑动窗口 + 浏览器读取速率共同决定
      const probeOffset = prewarmLen;
      const probeLen = Math.min(this.PROBE_SIZE, fileSize - probeOffset);
      let probeCost = 0;
      let probeOk = true;

      if (probeLen > 0) {
        const probeBuffer = new ArrayBuffer(probeLen);
        fs.readSync(fileFd.fd, probeBuffer, { offset: probeOffset, length: probeLen });
        // 关键：必须在 await sendToSocket 之前就标记 transferCompleted=true（如果探测包=剩余文件）
        // 否则 await 期间浏览器关闭连接 → close handler 看到 transferCompleted=false → 误判
        if (prewarmLen + probeLen >= fileSize) {
          this.transferCompleted = true;
          console.info(`[TransferManager] 小文件：探测包将发完全部剩余 ${probeLen}B，标记 transferCompleted=true`);
        }
        const probeStart = Date.now();
        try {
          await this.sendToSocket(conn, probeBuffer);
          probeCost = Date.now() - probeStart;
          console.info(`[TransferManager] 探测包 send() 耗时: ${probeCost}ms (阈值 ${this.PROBE_FAST_MS}ms)`);
        } catch (e) {
          // send() 失败 = 连接已断（用户取消 / 网络中断）
          console.info('[TransferManager] 探测包 send() 失败（连接已断）');
          this.clientCancelled = true;
          probeOk = false;
        }
      } else {
        // 文件剩余不足探测包大小（如整个文件 ≤ 4KB），跳过探测
        console.info('[TransferManager] 文件较小，跳过探测');
      }

      // 关键：探测包也要计入进度并立即上报（修复"小文件卡 66%" bug）
      // 30KB 文件：预热包 13% + 探测包 53% = 66% 进度此时正确显示
      // 54.5KB 文件：预热包 7% + 探测包 29% = 36% 进度此时正确显示
      const probePercent = Math.round((prewarmLen + probeLen) / fileSize * 100);
      this.emitProgress(probePercent, `浏览器连接就绪 ${probePercent}%`);

      if (this.clientCancelled) {
        console.info('[TransferManager] 探测阶段浏览器断开（用户取消），终止传输');
        try { fs.closeSync(fileFd); } catch (e) { /* 忽略 */ }
        this.emitState(TransferState.FAILED, '浏览器已取消下载');
        return;
      }

      if (probeOk && probeLen > 0 && probeCost > this.PROBE_FAST_MS) {
        // 探测耗时过长 = 浏览器没在读数据
        console.warn(`[TransferManager] 浏览器未就绪（探测 ${probeCost}ms > ${this.PROBE_FAST_MS}ms）`);
        try { fs.closeSync(fileFd); } catch (e) { /* 忽略 */ }
        this.emitState(TransferState.FAILED, '浏览器未响应，请重试');
        return;
      }

      // ===== 第四阶段：流式推流 =====
      // 起点：预热包 + 探测包（探测包按实际发送长度计入进度）
      // 关键设计：
      //   1. chunk 大小 = 16KB，与内核 sendBufferSize 一致
      //      → send() 返回时表示数据已离开用户空间进入内核缓冲
      //         当内核缓冲满（浏览器读得慢），send() 回调会被反压
      //         → sentTotal 真实反映"已离开 watch 的字节"
      //   2. await 每块 → 强制串行化，慢端自动降速
      //   3. 循环内检查 clientCancelled → 浏览器关闭连接时立即停止
      const transferredBefore = prewarmLen + probeLen;
      let offset = transferredBefore;       // 文件读位置（从探测包末尾之后开始）
      let sentTotal = transferredBefore;    // 进度基准 = 预热包 + 探测包
      const streamChunk = this.STREAM_CHUNK_SIZE;

      while (offset < fileSize) {
        // 循环中检查取消：浏览器侧断开立即跳出
        if (this.clientCancelled) {
          console.info(`[TransferManager] 推流阶段检测到浏览器断开，终止 @ ${offset}/${fileSize}`);
          break;
        }

        const readLen = Math.min(streamChunk, fileSize - offset);
        const buffer = new ArrayBuffer(readLen);
        fs.readSync(fileFd.fd, buffer, { offset: offset, length: readLen });

        // 关键：如果是最后一块，必须在 await sendToSocket 之前就标记 transferCompleted=true
        // 否则 await 期间浏览器关闭连接（HTTP Connection: close 正常行为）→
        // close handler 看到 transferCompleted=false → 误判为"用户取消"
        if (offset + readLen >= fileSize) {
          this.transferCompleted = true;
          console.info(`[TransferManager] 最后一块：${readLen}B，发完即标记 transferCompleted=true`);
        }

        await this.sendToSocket(conn, buffer);
        offset += readLen;
        sentTotal += readLen;

        // 节流上报进度（每 200ms 一次）
        const now = Date.now();
        if (now - this.lastProgressEmit >= this.PROGRESS_INTERVAL_MS || sentTotal >= fileSize) {
          this.lastProgressEmit = now;
          const percent = Math.round(sentTotal / fileSize * 100);
          this.emitProgress(percent, `传输中... ${percent}%`);
        }
      }

      try { fs.closeSync(fileFd); } catch (e) { /* 忽略 */ }

      // ===== 结束判断：成功 vs 取消 =====
      // 关键修复：用 transferCompleted 替代"!clientCancelled"判断
      // - transferCompleted=true：所有字节都 send() 成功，浏览器关闭连接是正常行为
      // - transferCompleted=false && clientCancelled=true：传输中途断开 = 用户取消
      if (!this.transferCompleted && this.clientCancelled) {
        console.info('[TransferManager] 传输因浏览器断开而中止');
        this.emitState(TransferState.FAILED, '浏览器已取消下载');
        return;
      }

      // 关键修复：显式上报 100% 进度，再切到 SUCCESS 状态
      // 不再依赖 UI 端 computeTargetPercent 的 override（避免 UI 16ms 节流导致动画被跳过的 race）
      this.emitProgress(100, '传输完成！');
      // 正常完成 → 关闭屏幕常亮、进入 SUCCESS 态
      this.emitState(TransferState.SUCCESS, '传输完成！');

      // 延迟后自动关闭服务
      setTimeout(() => {
        this.stopServer();
      }, 3000);

    } catch (err) {
      console.error('[TransferManager] 读取文件失败:', err);
      // 关键修复：如果异常发生时 transferCompleted=true（最后一块 send 时连接被关闭）
      // 实际下载已完成，不应该报 FAILED，应该走 SUCCESS
      if (this.transferCompleted) {
        console.info('[TransferManager] 异常时发现 transferCompleted=true，视为下载完成');
        this.emitProgress(100, '传输完成！');
        this.emitState(TransferState.SUCCESS, '传输完成！');
        setTimeout(() => {
          this.stopServer();
        }, 3000);
        return;
      }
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
   * 把文件名按 RFC 5987 规则做 percent-encoding
   * 用于 HTTP 响应头 `filename*=UTF-8''<encoded>`，让浏览器正确显示中文文件名
   *
   * 例： "测试.m4a" → "%E6%B5%8B%E8%AF%95.m4a"
   */
  private encodeUtf8FileName(name: string): string {
    const bytes: Uint8Array = this.stringToUint8Array(name);
    let out: string = '';
    for (let i = 0; i < bytes.length; i++) {
      const b: number = bytes[i];
      // RFC 5987 unreserved: ALPHA / DIGIT / "!" / "#" / "$" / "&" / "+" / "-" / "." / "^" / "_" / "`" / "|"
      const isUnreserved: boolean =
        (b >= 0x30 && b <= 0x39) ||  // 0-9
        (b >= 0x41 && b <= 0x5A) ||  // A-Z
        (b >= 0x61 && b <= 0x7A) ||  // a-z
        b === 0x21 || b === 0x23 || b === 0x24 || b === 0x26 ||
        b === 0x2B || b === 0x2D || b === 0x2E || b === 0x5E ||
        b === 0x5F || b === 0x60 || b === 0x7C;
      if (isUnreserved) {
        out += String.fromCharCode(b);
      } else {
        out += '%' + b.toString(16).toUpperCase().padStart(2, '0');
      }
    }
    return out;
  }

  /**
   * 发送简单 HTTP 响应（错误页等）
   *
   * 重要：Content-Length 必须是 body 的 UTF-8 字节数，不能用 JS 字符串的 .length
   *       （.length 返回 UTF-16 code units 数，对中文会偏小，
   *        浏览器读到一半就以为收完了，导致页面截断 / 解析失败）
   */
  private sendResponse(
    conn: socket.TCPSocketConnection,
    statusCode: number,
    statusText: string,
    body: string,
    isHtml: boolean
  ): void {
    const contentType: string = isHtml ? 'text/html; charset=utf-8' : 'text/plain';
    // 先把 body 编码成 UTF-8 字节，用 .length 拿到真实字节数
    const bodyBytes: Uint8Array = this.stringToUint8Array(body);
    const response: string[] = [
      `HTTP/1.1 ${statusCode} ${statusText}`,
      `Content-Type: ${contentType}`,
      `Content-Length: ${bodyBytes.length}`,
      'Connection: close',
      '\r\n',
      body
    ];
    const data: Uint8Array = this.stringToUint8Array(response.join('\r\n'));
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
   * 字符串转 Uint8Array（手动实现 UTF-8 编码）
   *
   * 原实现错误地把 `charCodeAt(i)` 当单字节写入：
   *   - "手" = U+624B，charCodeAt 返回 0x624B
   *   - 写入单字节后变成 0x4B ('K')，中文字符完全丢失
   *   - 浏览器按 UTF-8 解码 → 乱码 / 豆腐方块
   *
   * 正确做法：按 UTF-8 规则把码点拆成 1~4 字节
   *   - U+0000 ~ U+007F  → 1 字节
   *   - U+0080 ~ U+07FF  → 2 字节
   *   - U+0800 ~ U+FFFF  → 3 字节（含绝大多数中文 CJK）
   *   - U+10000 ~ U+10FFFF → 4 字节（emoji 等，需处理代理对）
   */
  private stringToUint8Array(str: string): Uint8Array {
    // 第一遍：扫描计算 UTF-8 编码所需字节数
    let byteLen: number = 0;
    for (let i = 0; i < str.length; i++) {
      const code: number = str.charCodeAt(i);
      if (code < 0x80) {
        byteLen += 1;
      } else if (code < 0x800) {
        byteLen += 2;
      } else if (code >= 0xD800 && code <= 0xDBFF) {
        // 高代理 + 低代理 → 4 字节
        byteLen += 4;
        i++; // 跳过低代理
      } else {
        byteLen += 3;
      }
    }

    // 第二遍：实际编码
    const result: Uint8Array = new Uint8Array(new ArrayBuffer(byteLen));
    let pos: number = 0;
    for (let i = 0; i < str.length; i++) {
      const code: number = str.charCodeAt(i);
      if (code < 0x80) {
        result[pos++] = code;
      } else if (code < 0x800) {
        result[pos++] = 0xC0 | (code >> 6);
        result[pos++] = 0x80 | (code & 0x3F);
      } else if (code >= 0xD800 && code <= 0xDBFF) {
        // 代理对 → 码点 → 4 字节 UTF-8
        const high: number = code;
        const low: number = str.charCodeAt(++i);
        const codePoint: number = 0x10000 + ((high & 0x3FF) << 10) + (low & 0x3FF);
        result[pos++] = 0xF0 | (codePoint >> 18);
        result[pos++] = 0x80 | ((codePoint >> 12) & 0x3F);
        result[pos++] = 0x80 | ((codePoint >> 6) & 0x3F);
        result[pos++] = 0x80 | (codePoint & 0x3F);
      } else {
        result[pos++] = 0xE0 | (code >> 12);
        result[pos++] = 0x80 | ((code >> 6) & 0x3F);
        result[pos++] = 0x80 | (code & 0x3F);
      }
    }
    return result;
  }

  /**
   * 更新状态并通知回调
   * 同时根据状态自动控制屏幕常亮（详见 applyScreenOnPolicy）：
   *   - 进入 WAITING / TRANSFERRING    → 保持常亮
   *   - 进入 SUCCESS / FAILED / IDLE   → 关闭常亮
   *   - 其他状态                       → 不主动干预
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
   * 设计思路：用户点击分享后，进入"找手机→扫码→等待传输"的完整流程，
   *          全程需要看着手表屏幕，因此从分享开始就一直保持屏幕常亮。
   *
   * 状态机策略：
   *   - STARTING                              → 保持系统默认（IP 获取非常短暂）
   *   - WAITING / TRANSFERRING                → 开启常亮
   *   - SUCCESS / FAILED / TIMEOUT / IDLE     → 关闭常亮（任务结束）
   *
   * 幂等保护：screenOnActive 标志位避免重复调用 setWindowKeepScreenOn
   */
  private applyScreenOnPolicy(state: TransferState): void {
    // 分享全流程需要屏幕常亮
    const shouldKeepOn =
      state === TransferState.WAITING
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