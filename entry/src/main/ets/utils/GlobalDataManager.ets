/**
 * 全局数据管理器（单例）
 *
 * 对齐 music-client 的 Pinia Store：用户会话、最近播放、服务端配置。
 *
 * 最近播放采用「本地缓存 + 云端同步」：
 * - 本机始终保留一份缓存，离线也能看最近播放；
 * - 登录后拉取云端历史并以云端为准（换设备后仍能看到）；
 * - **本地历史**挂在 AudioManager 的 onTrackChange 上（构造时注册一次）：
 *   底部播放器的下一首 / 上一首、自然播完自动切歌、播放队列点选都会触发。
 *
 * **播放上报**（契约 §2）挂在 **onProgress 的累计时长**上，与轨道变化解耦：
 * - 一次「播放」= 实际播放时长 ≥ 30 秒，或播放完成（取先到者）；
 * - 登录走 `/history/recordPlay`（写个人历史 + 累加全站热度），
 *   匿名走 `/song/reportPlay`（只累加全站热度）；
 * - 连续重播同一首，每次达标都计数（旧的「同曲只算一次」语义已废弃）；
 * - 不挂在 trackChange 上的原因：notifyTrack 有 3 个触发点
 *   （播放开始 / 收藏态刷新 / 退出登录清态），挂上去会把收藏动作误记成播放。
 */
import { ApiService } from '../api/ApiService';
import { AudioManager, ProgressListener, TrackChangeListener } from './AudioManager';
import { AudioDeviceWatcher } from './AudioDeviceWatcher';
import { DownloadManager } from './DownloadManager';
import { HttpUtil } from './HttpUtil';
import { NetworkWatcher } from './NetworkWatcher';
import { StorageUtil } from './StorageUtil';
import { TrackMapper } from './TrackMapper';
import { PlayHistory, TrackModel, UserInfo, historyItems } from '../types/common';

export class GlobalDataManager {
  private static instance: GlobalDataManager | null = null;

  /**
   * 上报阈值：实际播放 ≥ 30 秒即算一次「播放」。
   * 来源：增量契约 §2「播放上报口径」（2026-10-02 冻结），四端一致。
   */
  private static readonly PLAY_REPORT_THRESHOLD_MS: number = 30000;
  /**
   * 进度跳变阈值：单次 timeUpdate 的位移超过它视为 seek，不累加。
   * 取值理由：正常 timeUpdate 间隔约 100ms，位移不会超过 1 秒；
   * 2 秒足够把「拖动进度条」与「正常播放」区分开，又不会误伤卡顿后的补偿帧。
   */
  private static readonly SEEK_JUMP_MS: number = 2000;

  private userInfo: UserInfo | null = null;
  private isLoggedIn: boolean = false;
  private recentPlayHistory: TrackModel[] = [];
  /** 当前 recentPlayHistory 是否来自云端（登录后拉取成功） */
  private historyFromCloud: boolean = false;
  private initialized: boolean = false;
  private audioManager: AudioManager;
  /** 已注册轨道变化监听，避免重复注册 */
  private trackListenerRegistered: boolean = false;
  private progressListenerRegistered: boolean = false;

  // ===== 播放上报的计时状态（契约 §2） =====
  /** 本轮已累计的实际播放时长（毫秒） */
  private playedMs: number = 0;
  /** 上一次进度位置，用于算增量与识别 seek */
  private lastProgressMs: number = 0;
  /** 本轮是否已上报，避免同一轮反复上报 */
  private reportedThisRound: boolean = false;
  /** 本轮对应的曲目 id，换歌即开新一轮 */
  private roundTrackId: string = '';

  /**
   * 轨道变化监听：消费 AudioManager 已经广播的 onTrackChange。
   * 只负责**本地最近播放**（置顶 + 落盘），不在这里上报云端 ——
   * 上报改由进度累计触发（见 onPlaybackProgress）。
   */
  private trackChangeListener: TrackChangeListener = (track: TrackModel) => {
    this.onTrackChanged(track);
  };

  /**
   * 进度监听：累计实际播放时长，满 30 秒上报一次（契约 §2）。
   * 只读 AudioManager 广播出来的进度，不触碰它的状态机。
   */
  private progressListener: ProgressListener = (currentTime: number, duration: number) => {
    this.onPlaybackProgress(currentTime, duration);
  };

  private constructor() {
    this.audioManager = AudioManager.getInstance();
    this.registerTrackListener();
    this.registerProgressListener();
  }

  /** 只注册一次：单例构造时执行，重复调用直接忽略 */
  private registerTrackListener(): void {
    if (this.trackListenerRegistered) {
      return;
    }
    this.trackListenerRegistered = true;
    this.audioManager.onTrackChange(this.trackChangeListener);
  }

  private registerProgressListener(): void {
    if (this.progressListenerRegistered) {
      return;
    }
    this.progressListenerRegistered = true;
    this.audioManager.onProgress(this.progressListener);
  }

  static getInstance(): GlobalDataManager {
    if (GlobalDataManager.instance === null) {
      GlobalDataManager.instance = new GlobalDataManager();
    }
    return GlobalDataManager.instance;
  }

  /**
   * 应用启动时恢复本地会话与服务器配置
   */
  async initialize(): Promise<void> {
    // 启动流程中可能被多处调用，这里保证只执行一次
    if (this.initialized) {
      return;
    }
    this.initialized = true;
    await HttpUtil.loadServerConfig();
    // 已下载清单与音频设备监听都属于「与应用同生命周期」的基础设施，
    // 在这里初始化，保证它们先于任何播放建立
    await DownloadManager.getInstance().initialize();
    AudioDeviceWatcher.getInstance().start();
    NetworkWatcher.getInstance().start();
    const token: string = await StorageUtil.getString('token', '');
    if (token) {
      HttpUtil.setToken(token);
    }
    const savedUser = await StorageUtil.getObject<UserInfo>('user_info', null);
    if (savedUser) {
      this.userInfo = savedUser;
      this.isLoggedIn = true;
    }
    const history = await StorageUtil.getObject<TrackModel[]>(GlobalDataManager.HISTORY_CACHE_KEY, null);
    if (history) {
      this.recentPlayHistory = history;
    }
    // 已登录则尝试用云端历史覆盖本地缓存；失败保持本地方案可用
    if (this.isLoggedIn) {
      await this.syncHistoryFromCloud();
    }
  }

  getAudioManager(): AudioManager {
    return this.audioManager;
  }

  getUserInfo(): UserInfo | null {
    return this.userInfo;
  }

  getIsLoggedIn(): boolean {
    return this.isLoggedIn;
  }

  getToken(): string {
    return HttpUtil.getToken();
  }

  /** 用户头像地址（后端字段为 userAvatar） */
  getAvatar(): string {
    const info = this.userInfo;
    if (info && info.userAvatar) {
      return info.userAvatar;
    }
    return '';
  }

  async setLoginStatus(userInfo: UserInfo, token: string): Promise<void> {
    this.userInfo = userInfo;
    this.isLoggedIn = true;
    HttpUtil.setToken(token);
    await StorageUtil.putString('token', token);
    await StorageUtil.putObject<UserInfo>('user_info', userInfo);
    // 登录后立即拉取云端历史，使换设备场景能马上看到记录
    await this.syncHistoryFromCloud();
  }

  async updateUserInfo(userInfo: UserInfo): Promise<void> {
    this.userInfo = userInfo;
    if (this.isLoggedIn) {
      await StorageUtil.putObject<UserInfo>('user_info', userInfo);
    }
  }

  async clearLoginStatus(): Promise<void> {
    this.userInfo = null;
    this.isLoggedIn = false;
    this.historyFromCloud = false;
    HttpUtil.clearToken();
    // 与参考实现一致：退出后清空列表中的收藏态，避免残留高亮
    this.audioManager.clearAllLikeStatus();
    await StorageUtil.remove('token');
    await StorageUtil.remove('user_info');
  }

  /**
   * 校验登录状态：网络异常时保留本地会话，避免误登出
   */
  async checkLoginStatus(): Promise<boolean> {
    if (!this.isLoggedIn || !HttpUtil.hasToken()) {
      return false;
    }
    try {
      const result = await ApiService.getUserInfo();
      if (result.code === 0 && result.data) {
        this.userInfo = result.data;
        await StorageUtil.putObject<UserInfo>('user_info', result.data);
        if (!this.historyFromCloud) {
          await this.syncHistoryFromCloud();
        }
        return true;
      }
      await this.clearLoginStatus();
      return false;
    } catch (error) {
      console.warn('校验登录状态时网络异常，保留本地会话');
      return this.isLoggedIn;
    }
  }

  // ========== 最近播放（本地缓存 + 云端同步） ==========

  private static readonly HISTORY_CACHE_KEY: string = 'recent_history';
  /** 本地缓存上限：云端负责完整历史，本地只兜底最近若干条 */
  private static readonly HISTORY_LOCAL_LIMIT: number = 100;
  /** 云端同步条数：换设备后先给出最近这些条 */
  private static readonly HISTORY_SYNC_SIZE: number = 100;

  getRecentPlayHistory(): TrackModel[] {
    return this.recentPlayHistory;
  }

  /**
   * 从云端拉取最近播放并覆盖本地缓存。
   * 未登录或请求失败时静默返回 false，保持本地数据可用。
   */
  async syncHistoryFromCloud(): Promise<boolean> {
    if (!this.isLoggedIn || !HttpUtil.hasToken()) {
      this.historyFromCloud = false;
      return false;
    }
    try {
      const result = await ApiService.getPlayHistory({
        pageNum: 1,
        pageSize: GlobalDataManager.HISTORY_SYNC_SIZE,
        keyword: undefined
      });
      if (result.code === 0) {
        const items: PlayHistory[] = historyItems(result.data);
        this.recentPlayHistory = TrackMapper.fromPlayHistories(items);
        this.historyFromCloud = true;
        await this.cacheHistoryLocally();
        return true;
      }
      return false;
    } catch (error) {
      // 云端不可用时继续用本地缓存，不打断任何播放链路
      console.warn('同步云端播放历史失败，继续使用本地缓存: ' + JSON.stringify(error));
      return false;
    }
  }

  /**
   * 只更新本地缓存（列表页点击播放时调用）。
   *
   * 云端上报不在这里做：轨道变化监听 onTrackChanged 会在播放真正开始时
   * 统一上报，从而覆盖「下一首 / 上一首 / 自然播完自动切歌 / 队列点选」
   * 等所有路径。若这里也上报，同一首歌会被记两次。
   */
  async addRecentPlay(track: TrackModel): Promise<void> {
    await this.applyLocalHistory(track);
  }

  /**
   * 轨道变化：只做本地最近播放（置顶 + 落盘）。
   *
   * **不在这里上报云端**：契约 §2 的口径是「实际播放满 30 秒或播完」，
   * 而上报由 onPlaybackProgress 按累计时长触发。若这里也上报，
   * 切歌瞬间就会计数，30 秒阈值形同虚设。
   */
  private onTrackChanged(track: TrackModel): void {
    this.applyLocalHistory(track);
    // 换歌 → 开启新一轮计时（上一轮未达标则作废，符合"实际播放"语义）
    this.beginPlayRound(track.id);
  }

  /** 本地缓存：去重 + 置顶 + 限长，并落盘 */
  private async applyLocalHistory(track: TrackModel): Promise<void> {
    this.recentPlayHistory = this.recentPlayHistory.filter((item: TrackModel) => item.id !== track.id);
    this.recentPlayHistory.unshift(track);
    if (this.recentPlayHistory.length > GlobalDataManager.HISTORY_LOCAL_LIMIT) {
      this.recentPlayHistory = this.recentPlayHistory.slice(0, GlobalDataManager.HISTORY_LOCAL_LIMIT);
    }
    await this.cacheHistoryLocally();
  }

  // ========== 播放上报（契约 §2：实际播放 ≥ 30 秒或播完） ==========

  /** 开启新一轮播放计时 */
  private beginPlayRound(trackId: string): void {
    this.roundTrackId = trackId;
    this.playedMs = 0;
    this.lastProgressMs = 0;
    this.reportedThisRound = false;
  }

  /**
   * 累计实际播放时长并在达标时上报。
   *
   * @param currentTime 当前播放位置（毫秒）
   * @param duration 总时长（毫秒），用于判断是否播完
   */
  private onPlaybackProgress(currentTime: number, duration: number): void {
    const track: TrackModel | null = this.audioManager.getCurrentTrack();
    if (track === null) {
      return;
    }
    // 切歌与进度回调的到达顺序不保证，以当前曲目为准兜底开新一轮
    if (track.id !== this.roundTrackId) {
      this.beginPlayRound(track.id);
      this.lastProgressMs = currentTime;
      return;
    }
    const delta: number = currentTime - this.lastProgressMs;
    this.lastProgressMs = currentTime;
    // 进度回退（重播/回退）或跳变（拖动进度条）都不计入
    if (delta <= 0 || delta > GlobalDataManager.SEEK_JUMP_MS) {
      return;
    }
    this.playedMs += delta;
    if (this.playedMs >= GlobalDataManager.PLAY_REPORT_THRESHOLD_MS) {
      this.reportOnce();
      return;
    }
    // 播完也算一次（契约 §2「取先到者」），处理时长为 0 或异常短的情况
    if (duration > 0 && currentTime >= duration - 300) {
      this.reportOnce();
    }
  }

  /** 本轮上报一次（幂等：同一轮只报一次） */
  private reportOnce(): void {
    if (this.reportedThisRound || this.roundTrackId.length === 0) {
      return;
    }
    this.reportedThisRound = true;
    this.reportPlayToCloud(this.roundTrackId);
  }

  /**
   * 上报播放到云端（契约 §2）。
   *
   * - 已登录 → `/history/recordPlay`（写个人历史 + 累加全站热度）
   * - 未登录 → `/song/reportPlay`（只累加全站热度）
   *
   * 失败只记日志、绝不抛出：上报是旁路，不能影响播放。
   * 匿名通道被节流时后端**仍返回 code:0**，这里不需要也不应该去判断。
   */
  private async reportPlayToCloud(songId: string): Promise<void> {
    const numericId: number = Number(songId);
    if (isNaN(numericId) || numericId <= 0) {
      return;
    }
    try {
      if (this.isLoggedIn && HttpUtil.hasToken()) {
        await ApiService.recordPlay(numericId);
      } else {
        await ApiService.reportPlay(numericId);
      }
    } catch (error) {
      console.warn('上报播放失败（不影响播放）: ' + JSON.stringify(error));
    }
  }

  /**
   * 删除单条记录：本地立即生效；已登录则同时删除云端，失败不影响本地结果。
   */
  async removeRecentPlay(id: string): Promise<void> {
    this.recentPlayHistory = this.recentPlayHistory.filter((item: TrackModel) => item.id !== id);
    // 删掉的正是本轮计时的曲目时重置本轮，允许它下次播放重新计数
    if (id === this.roundTrackId) {
      this.beginPlayRound('');
    }
    await this.cacheHistoryLocally();
    if (!this.isLoggedIn || !HttpUtil.hasToken()) {
      return;
    }
    const numericId: number = Number(id);
    if (isNaN(numericId) || numericId <= 0) {
      return;
    }
    try {
      await ApiService.deleteHistory(numericId);
    } catch (error) {
      console.warn('删除云端播放记录失败: ' + JSON.stringify(error));
    }
  }

  /**
   * 清空记录：本地立即清空；已登录则同时清空云端，失败不影响本地结果。
   */
  async clearRecentPlay(): Promise<void> {
    this.recentPlayHistory = [];
    await StorageUtil.remove(GlobalDataManager.HISTORY_CACHE_KEY);
    if (!this.isLoggedIn || !HttpUtil.hasToken()) {
      return;
    }
    try {
      await ApiService.clearHistory();
    } catch (error) {
      console.warn('清空云端播放记录失败: ' + JSON.stringify(error));
    }
  }

  private async cacheHistoryLocally(): Promise<void> {
    await StorageUtil.putObject<TrackModel[]>(GlobalDataManager.HISTORY_CACHE_KEY, this.recentPlayHistory);
  }
}