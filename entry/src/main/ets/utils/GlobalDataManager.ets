/**
 * 全局数据管理器（单例）
 *
 * 对齐 music-client 的 Pinia Store：用户会话、最近播放、服务端配置。
 */
import { ApiService } from '../api/ApiService';
import { AudioManager } from './AudioManager';
import { HttpUtil } from './HttpUtil';
import { StorageUtil } from './StorageUtil';
import { TrackModel, UserInfo } from '../types/common';

export class GlobalDataManager {
  private static instance: GlobalDataManager | null = null;

  private userInfo: UserInfo | null = null;
  private isLoggedIn: boolean = false;
  private recentPlayHistory: TrackModel[] = [];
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
    const history = await StorageUtil.getObject<TrackModel[]>('recent_history', null);
    if (history) {
      this.recentPlayHistory = history;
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
        return true;
      }
      await this.clearLoginStatus();
      return false;
    } catch (error) {
      console.warn('校验登录状态时网络异常，保留本地会话');
      return this.isLoggedIn;
    }
  }

  // ========== 最近播放 ==========

  getRecentPlayHistory(): TrackModel[] {
    return this.recentPlayHistory;
  }

  async addRecentPlay(track: TrackModel): Promise<void> {
    this.recentPlayHistory = this.recentPlayHistory.filter((item: TrackModel) => item.id !== track.id);
    this.recentPlayHistory.unshift(track);
    if (this.recentPlayHistory.length > 100) {
      this.recentPlayHistory = this.recentPlayHistory.slice(0, 100);
    }
    await StorageUtil.putObject<TrackModel[]>('recent_history', this.recentPlayHistory);
  }

  async removeRecentPlay(id: string): Promise<void> {
    this.recentPlayHistory = this.recentPlayHistory.filter((item: TrackModel) => item.id !== id);
    await StorageUtil.putObject<TrackModel[]>('recent_history', this.recentPlayHistory);
  }

  async clearRecentPlay(): Promise<void> {
    this.recentPlayHistory = [];
    await StorageUtil.remove('recent_history');
  }
}