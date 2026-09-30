/**
 * 全局数据管理器（单例）
 *
 * 对齐 music-client 的 Pinia Store：用户会话、最近播放、服务端配置。
 *
 * 最近播放采用「本地缓存 + 云端同步」：
 * - 本机始终保留一份缓存，离线也能看最近播放；
 * - 登录后拉取云端历史并以云端为准（换设备后仍能看到）；
 * - 播放时上报 /history/recordPlay，失败只记日志，绝不阻断播放链路。
 */
import { ApiService } from '../api/ApiService';
import { AudioManager } from './AudioManager';
import { HttpUtil } from './HttpUtil';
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

  private constructor() {
    this.audioManager = AudioManager.getInstance();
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
   * 记录一次播放。
   * 本地缓存立即更新（界面无感），云端上报失败仅记日志，不影响播放。
   */
  async addRecentPlay(track: TrackModel): Promise<void> {
    this.recentPlayHistory = this.recentPlayHistory.filter((item: TrackModel) => item.id !== track.id);
    this.recentPlayHistory.unshift(track);
    if (this.recentPlayHistory.length > GlobalDataManager.HISTORY_LOCAL_LIMIT) {
      this.recentPlayHistory = this.recentPlayHistory.slice(0, GlobalDataManager.HISTORY_LOCAL_LIMIT);
    }
    await this.cacheHistoryLocally();
    await this.reportPlayToCloud(track.id);
  }

  /** 上报播放到云端；失败静默，绝不抛出以免影响播放 */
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