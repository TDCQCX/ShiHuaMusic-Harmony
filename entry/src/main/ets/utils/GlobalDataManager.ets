/**
 * 全局数据管理器（单例）
 *
 * 对齐 music-client 的 Pinia Store：用户会话、最近播放、服务端配置。
 *
 * 最近播放采用「本地缓存 + 云端同步」：
 * - 本机始终保留一份缓存，离线也能看最近播放；
 * - 登录后拉取云端历史并以云端为准（换设备后仍能看到）；
 * - 上报挂在 AudioManager 的 onTrackChange 上（本类构造时注册一次）：
 *   底部播放器的下一首 / 上一首、自然播完自动切歌、播放队列点选都会触发，
 *   因此覆盖全部切歌路径；同一首歌用 lastReportedSongId 折叠重复回调，
 *   失败只记日志，绝不阻断播放链路。
 */
import { ApiService } from '../api/ApiService';
import { AudioManager, TrackChangeListener } from './AudioManager';
import { AudioDeviceWatcher } from './AudioDeviceWatcher';
import { DownloadManager } from './DownloadManager';
import { HttpUtil } from './HttpUtil';
import { NetworkWatcher } from './NetworkWatcher';
import { StorageUtil } from './StorageUtil';
import { TrackMapper } from './TrackMapper';
import { PlayHistory, TrackModel, UserInfo, historyItems } from '../types/common';

export class GlobalDataManager {
  private static instance: GlobalDataManager | null = null;

  private userInfo: UserInfo | null = null;
  private isLoggedIn: boolean = false;
  private recentPlayHistory: TrackModel[] = [];
  /** 当前 recentPlayHistory 是否来自云端（登录后拉取成功） */
  private historyFromCloud: boolean = false;
  private initialized: boolean = false;
  private audioManager: AudioManager;
  /** 已注册轨道变化监听，避免重复注册 */
  private trackListenerRegistered: boolean = false;
  /** 最近一次已上报的曲目，避免「列表点击」与「轨道变化」重复上报同一首 */
  private lastReportedSongId: string = '';

  /**
   * 轨道变化监听：消费 AudioManager 已经广播的 onTrackChange。
   * 底部播放器的下一首 / 上一首、自然播完自动切歌、播放队列点选都会触发
   * notifyTrack，因此这里能覆盖全部切歌路径，不依赖各页面手动调用。
   */
  private trackChangeListener: TrackChangeListener = (track: TrackModel) => {
    this.onTrackChanged(track);
  };

  private constructor() {
    this.audioManager = AudioManager.getInstance();
    this.registerTrackListener();
  }

  /** 只注册一次：单例构造时执行，重复调用直接忽略 */
  private registerTrackListener(): void {
    if (this.trackListenerRegistered) {
      return;
    }
    this.trackListenerRegistered = true;
    this.audioManager.onTrackChange(this.trackChangeListener);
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
   * 轨道变化：本地置顶 + 云端上报。
   * 仅消费 AudioManager 广播出来的事件，不改动它的状态机与切歌逻辑。
   */
  private onTrackChanged(track: TrackModel): void {
    this.applyLocalHistory(track).then(() => {
      this.reportPlayOnce(track.id);
    });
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

  /**
   * 上报播放，同一首歌只报一次。
   *
   * AudioManager 的 notifyTrack 既在「真正开始播放」时触发，也会在
   * 收藏态刷新 / 退出登录清态时触发；再加上列表页的 addRecentPlay，
   * 同一首歌会出现多次回调。这里用 lastReportedSongId 折叠掉重复回调，
   * 保证一首歌在一个播放轮次里只上报一次（后端只更新 playTime、累加 playCount）。
   * 手动重播同一首歌会再次上报，播放次数正常递增。
   */
  private reportPlayOnce(songId: string): void {
    if (songId === this.lastReportedSongId) {
      return;
    }
    this.lastReportedSongId = songId;
    this.reportPlayToCloud(songId);
  }

  /** 上报播放到云端；未登录直接跳过，失败静默，绝不抛出以免影响播放 */
  private async reportPlayToCloud(songId: string): Promise<void> {
    if (!this.isLoggedIn || !HttpUtil.hasToken()) {
      return;
    }
    const numericId: number = Number(songId);
    if (isNaN(numericId) || numericId <= 0) {
      return;
    }
    try {
      await ApiService.recordPlay(numericId);
    } catch (error) {
      console.warn('上报播放记录失败: ' + JSON.stringify(error));
    }
  }

  /**
   * 删除单条记录：本地立即生效；已登录则同时删除云端，失败不影响本地结果。
   */
  async removeRecentPlay(id: string): Promise<void> {
    this.recentPlayHistory = this.recentPlayHistory.filter((item: TrackModel) => item.id !== id);
    // 删掉的正是最近上报过的曲目时放开去重，允许它下次播放重新计入历史
    if (id === this.lastReportedSongId) {
      this.lastReportedSongId = '';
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