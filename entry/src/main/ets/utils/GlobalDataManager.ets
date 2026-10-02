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
import { FavoriteStore } from './FavoriteStore';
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
  /** 本轮已累计的实际播放时长（毫秒）；**上报不清零**，见 reportedThisCycle */
  private playedMs: number = 0;
  /** 上一次进度位置，用于算增量与识别 seek / 重播 */
  private lastProgressMs: number = 0;
  /**
   * 本轮是否已上报。
   * **只在 `beginPlayRound()`（真正开启新一次播放）里复位** —— 这是「一次播放只计一次」的保证。
   *
   * ⚠ 历史教训（2026-10-02，被后端审计抓出）：曾用「上报后清零 playedMs」代替这个标记，
   * 结果同一轮里每累计 30 秒就又满足阈值再报一次 ——
   * 一首 318 秒的歌会被计约 10 次，直接把 `play_count` 放大 10 倍、污染热度榜。
   * 契约 §2 的「每次达标都计数」指的是**每一次播放**（一次播放 = 实际播放 ≥30 秒或播完），
   * 不是「每累计 30 秒」。
   */
  private reportedThisCycle: boolean = false;
  /**
   * 本轮是否已因「播完」上报过。
   * 专防「停在结尾」时每帧都判定为播完而重复上报；与 reportedThisCycle 互补。
   */
  private endCycleReported: boolean = false;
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
   * 应用启动时恢复本地会话与服务器配置。
   *
   * ⚠ 只有**整段跑完**才置 initialized=true：此前先置位再 await，
   * 中途任何一步抛错（如 Preferences 不可用）都会让本次启动的基础设施永久缺失，
   * 而且再也不会重试。现在失败时保持未初始化，下次调用可重来。
   */
  async initialize(): Promise<void> {
    // 启动流程中可能被多处调用，这里保证只执行一次
    if (this.initialized) {
      return;
    }
    try {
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
        // 冷启动恢复会话时也要建一次收藏集合（公共列表红心靠它比对，见 §8 第 11 条）
        await this.syncFavoriteSongs();
      }
      this.initialized = true;
    } catch (error) {
      // 不置 initialized：允许下一次（如页面再次进入时）重试
      console.error('初始化失败，将在下次调用时重试: ' + JSON.stringify(error));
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
    // 同时拉一次「我的喜欢」建立本地集合 —— 公共列表接口的 likeStatus 恒为 0
    // （契约 §8 第 11 条），红心状态要靠这个集合在客户端比对
    await this.syncFavoriteSongs();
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
    FavoriteStore.getInstance().clear();
    await StorageUtil.remove('token');
    await StorageUtil.remove('user_info');
  }

  // ========== 我的喜欢（委托 FavoriteStore） ==========

  /** 该曲是否已被我收藏：本地集合优先，服务端 likeStatus 也认（契约 §8 第 11 条） */
  isFavoriteSong(songId: number, serverLikeStatus?: number | null): boolean {
    return FavoriteStore.getInstance().isFavorite(songId, serverLikeStatus);
  }

  /** 拉取「我的喜欢」建立本地集合；未登录直接跳过 */
  async syncFavoriteSongs(): Promise<boolean> {
    if (!this.isLoggedIn || !HttpUtil.hasToken()) {
      return false;
    }
    return await FavoriteStore.getInstance().sync();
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
        // 冷启动恢复会话时也要补一次收藏集合（否则公共列表红心全是空心）
        if (!FavoriteStore.getInstance().isLoaded()) {
          await this.syncFavoriteSongs();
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
   * 轨道变化：本地最近播放 + （真换歌时）开启新一轮计时。
   *
   * ⚠ **只在曲目真的变了时才重置计时**。
   * `notifyTrack` 有 3 个触发点：播放开始、收藏态刷新（setLikeStatus）、
   * 退出登录清态（clearAllLikeStatus）。后两者也会发 onTrackChange，
   * 若无条件重置，用户在第 25 秒点一下红心就会把计时清零，
   * 反复点收藏能让这首歌**永远达不到 30 秒阈值**（HANDOFF 7.5 记的就是这个坑）。
   */
  private onTrackChanged(track: TrackModel): void {
    this.applyLocalHistory(track);
    if (track.id !== this.roundTrackId) {
      this.beginPlayRound(track.id);
    }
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

  /** 开启新一轮播放计时（唯一复位 reportedThisCycle 的地方） */
  private beginPlayRound(trackId: string): void {
    this.roundTrackId = trackId;
    this.playedMs = 0;
    this.lastProgressMs = 0;
    this.endCycleReported = false;
    this.reportedThisCycle = false;
  }

  /**
   * 累计实际播放时长并在达标时上报。
   *
   * 两个上报条件（契约 §2「取先到者」）：
   *   1. 本轮累计实际播放 ≥ 30 秒
   *   2. 播放完成（到结尾）
   * 两者都受 `reportedThisCycle` 约束 —— **一次播放只计一次**。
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

    // 进度回退且落到开头 = 同一首从头重播（单曲循环 / 手动 seek 回开头）→ 开新一轮。
    // 必须这样处理：AudioManager 的单曲循环走 seekTo(0) + restartCurrent()，
    // **不发 onTrackChange**，否则第二轮永远不会被计数（但那次是"一次播放"）。
    if (delta <= 0 && this.lastProgressMs > 1000 && currentTime < 1000) {
      this.beginPlayRound(track.id);
      this.lastProgressMs = currentTime;
      return;
    }
    this.lastProgressMs = currentTime;
    // 其余进度回退或跳变（拖动进度条）都不计入
    if (delta <= 0 || delta > GlobalDataManager.SEEK_JUMP_MS) {
      return;
    }
    this.playedMs += delta;

    // 条件 1：累计达标（本轮只报一次）
    if (!this.reportedThisCycle && this.playedMs >= GlobalDataManager.PLAY_REPORT_THRESHOLD_MS) {
      this.reportOnce();
      return;
    }
    // 条件 2：播完（同样本轮只报一次）
    if (duration > 0 && currentTime >= duration - 300) {
      if (!this.endCycleReported) {
        this.endCycleReported = true;
        this.reportOnce();
      }
    } else if (duration > 0 && currentTime < duration - 1000) {
      // 离开结尾（seek 回中间）→ 允许下次到结尾再报
      this.endCycleReported = false;
    }
  }

  /**
   * 上报当前轮（幂等：`reportedThisCycle` 保证一轮只报一次）。
   *
   * ⚠ 这里**不清零 playedMs**、也不复位标记 —— 复位只发生在 `beginPlayRound()`。
   * 清零会让"同一轮继续播放"再次满足阈值而重复计数。
   * 重播/切歌之所以每轮都能计数，靠的是 `beginPlayRound()` 复位标记，不是清零计时。
   */
  private reportOnce(): void {
    if (this.roundTrackId.length === 0 || this.reportedThisCycle) {
      return;
    }
    this.reportedThisCycle = true;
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