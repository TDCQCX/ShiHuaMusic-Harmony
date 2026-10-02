/**
 * 音频播放引擎（单例）
 *
 * 基于 AVPlayer，对齐 music-client 的播放行为：
 * - 顺序 / 随机 / 列表循环 / 单曲循环
 * - 播放/暂停/上一首/下一首/进度跳转/音量/音质
 * - 播放列表增删、持久化与恢复
 * - 与系统媒体会话（通知栏 / 锁屏 / 播控中心）双向同步
 *
 * 关键修复：
 * 1. 播放结束只在一个入口处理（此前 stateChange、timeUpdate 兜底与 UI 监听
 *    三方同时调用 next()，导致一次播完连跳 2~3 首）。
 * 2. 引擎内部不再触发「切歌」，只广播 COMPLETED；由此处统一决定下一首。
 * 3. 音量在每次设置媒体源后重新下发（AVPlayer 切换音源会重置音量）。
 */
import { media } from '@kit.MediaKit';
import { avSession } from '@kit.AVSessionKit';
import { ApiService } from '../api/ApiService';
import { BusinessError } from '@kit.BasicServicesKit';
import { MediaSessionManager } from './MediaSessionManager';
import { StorageUtil } from './StorageUtil';
import { DownloadManager } from './DownloadManager';
import { FavoriteStore } from './FavoriteStore';
import { PlayMode, PlayerState, TrackModel } from '../types/common';

export type PlayStatusListener = (isPlaying: boolean) => void;
export type ProgressListener = (currentTime: number, duration: number) => void;
export type TrackChangeListener = (track: TrackModel, index: number) => void;
export type StateListener = (state: PlayerState) => void;
export type PlayModeListener = (mode: PlayMode) => void;
export type TrackListListener = (tracks: TrackModel[], currentIndex: number) => void;
export type ErrorListener = (message: string) => void;

export class AudioManager {
  private static instance: AudioManager | null = null;

  private avPlayer: media.AVPlayer | null = null;
  private trackList: TrackModel[] = [];
  private currentIndex: number = -1;
  private playerState: PlayerState = PlayerState.STOPPED;
  private playMode: PlayMode = PlayMode.ORDER;
  private currentTime: number = 0;
  private duration: number = 0;
  private volume: number = 100;
  private quality: string = 'exhigh';
  private prepared: boolean = false;

  /** 防止重复处理「播放结束」 */
  private playEndHandled: boolean = false;
  /** 已排定的结束处理，避免 100ms 轮询重复触发 */
  private playEndScheduled: boolean = false;
  /**
   * 播放令牌：每次发起新的播放/切歌都会自增。
   * 异步流程（prepare、waitForState、播放结束回调）完成后比对令牌，
   * 若已被更新的请求取代则直接放弃，避免快速连点时旧流程覆盖新状态。
   */
  private playToken: number = 0;
  /** 正在切歌（仅用于防止 UI 重复触发同一操作） */
  private switching: boolean = false;

  private mediaSession: MediaSessionManager = MediaSessionManager.getInstance();
  private lastSessionUpdateTime: number = 0;

  private playListeners: PlayStatusListener[] = [];
  private progressListeners: ProgressListener[] = [];
  private trackListeners: TrackChangeListener[] = [];
  private stateListeners: StateListener[] = [];
  private playModeListeners: PlayModeListener[] = [];
  private trackListListeners: TrackListListener[] = [];
  private errorListeners: ErrorListener[] = [];

  /**
   * 连续播放失败计数：达到阈值自动跳到下一首。
   * 单曲地址损坏时若只提示不跳过，用户会卡在同一首上反复点播放。
   * 成功播放一首后清零（见 play() 与 restartCurrent()）。
   */
  private consecutiveFailures: number = 0;
  /** 已排定的自动跳过，避免 error 事件与 failWith 重复触发 */
  private autoSkipScheduled: boolean = false;

  private constructor() {
  }

  static getInstance(): AudioManager {
    if (AudioManager.instance === null) {
      AudioManager.instance = new AudioManager();
    }
    return AudioManager.instance;
  }

  /**
   * 恢复上次的播放设置与播放列表（应用启动时调用）
   */
  async restore(): Promise<void> {
    this.volume = this.clamp(await StorageUtil.getNumber('audio_volume', 100), 0, 100);
    this.quality = await StorageUtil.getString('audio_quality', 'exhigh');
    this.playMode = (await StorageUtil.getNumber('audio_play_mode', PlayMode.ORDER)) as PlayMode;
    const savedList = await StorageUtil.getObject<TrackModel[]>('audio_track_list', null);
    const savedIndex = await StorageUtil.getNumber('audio_current_index', -1);
    if (savedList && savedList.length > 0) {
      this.trackList = savedList;
      this.currentIndex = savedIndex >= 0 && savedIndex < savedList.length ? savedIndex : 0;
      this.notifyTrackList();
    }
  }

  // ========== 播放列表管理 ==========

  setTrackList(list: TrackModel[], index: number = 0): void {
    this.trackList = list.slice();
    if (list.length === 0) {
      this.currentIndex = -1;
    } else {
      this.currentIndex = index >= 0 && index < list.length ? index : 0;
    }
    this.persistTrackList();
    this.notifyTrackList();
    // 同步播放队列到通知栏/播控中心，使系统面板可以展示列表
    this.mediaSession.setQueue(this.trackList, this.currentIndex);
  }

  /** 清空所有曲目的收藏态（退出登录时调用） */
  clearAllLikeStatus(): void {
    this.trackList.forEach((track: TrackModel) => track.likeStatus = 0);
    this.notifyTrackList();
    const current: TrackModel | null = this.getCurrentTrack();
    if (current !== null) {
      this.notifyTrack(current, this.currentIndex);
    }
  }

  getTrackList(): TrackModel[] {
    return this.trackList;
  }

  getCurrentIndex(): number {
    return this.currentIndex;
  }

  setCurrentIndex(index: number): void {
    if (index >= 0 && index < this.trackList.length) {
      this.currentIndex = index;
    }
  }

  deleteTrack(id: string): void {
    const index = this.trackList.findIndex((track: TrackModel) => track.id === id);
    if (index < 0) {
      return;
    }
    const removingCurrent: boolean = index === this.currentIndex;
    this.trackList.splice(index, 1);
    if (this.trackList.length === 0) {
      this.currentIndex = -1;
      this.stop();
    } else if (index < this.currentIndex) {
      this.currentIndex--;
    } else if (removingCurrent) {
      this.currentIndex = Math.min(index, this.trackList.length - 1);
      this.play();
    }
    this.persistTrackList();
    this.notifyTrackList();
    this.mediaSession.setQueue(this.trackList, this.currentIndex);
  }

  clearTrackList(): void {
    this.playToken++;
    this.trackList = [];
    this.currentIndex = -1;
    this.currentTime = 0;
    this.duration = 0;
    this.stop();
    this.persistTrackList();
    this.notifyTrackList();
    this.mediaSession.setQueue(this.trackList, this.currentIndex);
    this.notifyProgress(0, 0);
  }

  /**
   * 统一更新歌曲收藏状态，同步播放列表、音乐页与系统媒体会话。
   *
   * **这是全应用收藏状态的唯一汇聚点**（5 个页面 + 播控中心命令 + SongUtil 都调它），
   * 因此在这里同步维护 `FavoriteStore` 的本地收藏集合 ——
   * 契约 §8 第 11 条说公共列表接口的 `likeStatus` 恒为 0，红心要靠这个集合比对；
   * 漏掉这一步的话，用户刚收藏的歌在榜单/搜索里仍是空心（要重新登录才更新）。
   */
  setLikeStatus(songId: number, status: number): void {
    FavoriteStore.getInstance().setFavorite(songId, status === 1);
    let currentChanged: boolean = false;
    this.trackList.forEach((track: TrackModel) => {
      if (Number(track.id) === songId) {
        track.likeStatus = status;
        if (this.trackList[this.currentIndex] === track) {
          currentChanged = true;
        }
      }
    });
    this.notifyTrackList();
    if (currentChanged) {
      const track = this.getCurrentTrack();
      if (track) {
        this.notifyTrack(track, this.currentIndex);
        this.mediaSession.updateSession(track, this.playerState, this.playMode);
      }
    }
  }

  // ========== 播放控制 ==========

  async play(index?: number): Promise<void> {
    if (index !== undefined && index >= 0 && index < this.trackList.length) {
      this.currentIndex = index;
    }
    if (this.trackList.length === 0 || this.currentIndex < 0) {
      return;
    }
    // 领取本次播放令牌：后续任何一步若发现令牌已过期，说明用户已切到别的歌
    const token: number = ++this.playToken;
    const track = this.trackList[this.currentIndex];
    await this.ensurePlayer();
    if (this.avPlayer === null || token !== this.playToken) {
      return;
    }
    await this.resolveTrackUrl(track);
    if (token !== this.playToken) {
      return;
    }
    const source: string = this.playbackUrl(track);
    if (!source) {
      this.failWith('无法获取播放地址');
      return;
    }
    try {
      this.switching = true;
      await this.switchTrack(source);
      if (token !== this.playToken) {
        return;
      }
      await this.avPlayer.play();
      await this.waitForState(this.avPlayer, 'playing', 3000);
      if (token !== this.playToken) {
        return;
      }
      this.playerState = PlayerState.PLAYING;
      this.playEndHandled = false;
      this.playEndScheduled = false;
      // 本次播放成功：清空连续失败计数与跳过标记
      this.consecutiveFailures = 0;
      this.autoSkipScheduled = false;
      this.notifyPlay(true);
      this.notifyState(this.playerState);
      this.notifyTrack(track, this.currentIndex);
      // 先同步当前下标，再推送媒体信息，避免播控中心高亮滞后一首
      this.mediaSession.updateCurrentIndex(this.currentIndex);
      this.mediaSession.updateSession(track, PlayerState.PLAYING, this.playMode);
      this.persistTrackList();
    } catch (error) {
      if (token === this.playToken) {
        this.failWith('播放失败，请稍后重试');
        this.scheduleAutoSkip();
      }
      console.error('播放失败: ' + JSON.stringify(error));
    } finally {
      if (token === this.playToken) {
        this.switching = false;
      }
    }
  }

  async pause(): Promise<void> {
    try {
      if (this.avPlayer !== null && this.playerState === PlayerState.PLAYING) {
        await this.avPlayer.pause();
        this.playerState = PlayerState.PAUSED;
        this.notifyPlay(false);
        this.notifyState(this.playerState);
        this.mediaSession.updateState(PlayerState.PAUSED, this.currentTime);
      }
    } catch (error) {
      console.error('暂停失败: ' + JSON.stringify(error));
    }
  }

  async resume(): Promise<void> {
    try {
      if (this.avPlayer !== null && this.playerState === PlayerState.PAUSED) {
        await this.avPlayer.play();
        this.playerState = PlayerState.PLAYING;
        this.notifyPlay(true);
        this.notifyState(this.playerState);
        this.mediaSession.updateState(PlayerState.PLAYING, this.currentTime);
      }
    } catch (error) {
      console.error('恢复播放失败: ' + JSON.stringify(error));
    }
  }

  async togglePlayPause(): Promise<void> {
    if (this.switching) {
      return;
    }
    if (this.playerState === PlayerState.PLAYING) {
      await this.pause();
    } else if (this.playerState === PlayerState.PAUSED) {
      await this.resume();
    } else {
      await this.play();
    }
  }

  async stop(): Promise<void> {
    this.playToken++;
    try {
      if (this.avPlayer !== null) {
        await this.releasePlayer();
      }
      this.playerState = PlayerState.STOPPED;
      this.prepared = false;
      this.notifyPlay(false);
    } catch (error) {
      console.error('停止播放失败: ' + JSON.stringify(error));
    }
  }

  /** 下一首（顺序/列表循环/随机） */
  async next(): Promise<void> {
    if (this.trackList.length === 0 || this.switching) {
      return;
    }
    await this.moveTo(this.currentIndex + 1);
  }

  /** 上一首 */
  async previous(): Promise<void> {
    if (this.trackList.length === 0 || this.switching) {
      return;
    }
    // 播放超过 3 秒时，「上一首」先回到本曲开头（与主流播放器一致）
    if (this.currentTime > 3000) {
      await this.seekTo(0);
      return;
    }
    await this.moveTo(this.currentIndex - 1);
  }

  /**
   * 移动到目标下标：统一处理随机与边界，避免各处重复实现
   */
  private async moveTo(rawIndex: number): Promise<void> {
    const total: number = this.trackList.length;
    if (total === 0) {
      return;
    }
    if (this.playMode === PlayMode.SHUFFLE) {
      if (total === 1) {
        this.currentIndex = 0;
      } else {
        let randomIndex: number = this.currentIndex;
        while (randomIndex === this.currentIndex) {
          randomIndex = Math.floor(Math.random() * total);
        }
        this.currentIndex = randomIndex;
      }
    } else if (this.playMode === PlayMode.LOOP) {
      this.currentIndex = (rawIndex % total + total) % total;
    } else {
      // 顺序 / 单曲：边界处回环，避免播到末尾直接停止
      this.currentIndex = (rawIndex % total + total) % total;
    }
    await this.play();
  }

  async seekTo(positionMs: number): Promise<void> {
    if (this.avPlayer === null || !this.prepared) {
      return;
    }
    try {
      const target: number = this.clamp(positionMs, 0, Math.max(0, this.duration));
      this.avPlayer.seek(target, media.SeekMode.SEEK_CLOSEST);
      this.currentTime = target;
      this.playEndHandled = false;
      this.playEndScheduled = false;
      this.notifyProgress(this.currentTime, this.duration);
      this.mediaSession.updateState(this.playerState, this.currentTime);
    } catch (error) {
      console.error('跳转进度失败: ' + JSON.stringify(error));
    }
  }

  // ========== 音量 / 音质 / 循环模式 ==========

  setVolume(volume: number): void {
    this.volume = this.clamp(volume, 0, 100);
    this.applyVolume();
    StorageUtil.putNumber('audio_volume', this.volume);
  }

  private applyVolume(): void {
    if (this.avPlayer !== null && this.prepared) {
      try {
        this.avPlayer.setVolume(this.volume / 100);
      } catch (error) {
        console.error('设置音量失败: ' + JSON.stringify(error));
      }
    }
  }

  getVolume(): number {
    return this.volume;
  }

  setQuality(quality: string): void {
    this.quality = quality;
    StorageUtil.putString('audio_quality', quality);
  }

  getQuality(): string {
    return this.quality;
  }

  setPlayMode(mode: PlayMode): void {
    if (this.playMode === mode) {
      return;
    }
    this.playMode = mode;
    StorageUtil.putNumber('audio_play_mode', mode);
    this.mediaSession.updateLoopMode(mode);
    this.notifyPlayMode(mode);
  }

  getPlayMode(): PlayMode {
    return this.playMode;
  }

  /** 循环模式切换顺序：顺序 -> 随机 -> 列表循环 -> 单曲循环 */
  static nextMode(mode: PlayMode): PlayMode {
    switch (mode) {
      case PlayMode.ORDER:
        return PlayMode.SHUFFLE;
      case PlayMode.SHUFFLE:
        return PlayMode.LOOP;
      case PlayMode.LOOP:
        return PlayMode.SINGLE;
      case PlayMode.SINGLE:
      default:
        return PlayMode.ORDER;
    }
  }

  static getModeLabel(mode: PlayMode): string {
    switch (mode) {
      case PlayMode.SHUFFLE:
        return '随机播放';
      case PlayMode.LOOP:
        return '列表循环';
      case PlayMode.SINGLE:
        return '单曲循环';
      case PlayMode.ORDER:
      default:
        return '顺序播放';
    }
  }

  // ========== 状态查询 ==========

  getCurrentTrack(): TrackModel | null {
    if (this.currentIndex < 0 || this.currentIndex >= this.trackList.length) {
      return null;
    }
    return this.trackList[this.currentIndex];
  }

  getPlayerState(): PlayerState {
    return this.playerState;
  }

  isPlaying(): boolean {
    return this.playerState === PlayerState.PLAYING;
  }

  getCurrentTime(): number {
    return this.currentTime;
  }

  getDuration(): number {
    return this.duration;
  }

  // ========== 事件订阅 ==========

  onPlay(listener: PlayStatusListener): void {
    this.playListeners.push(listener);
  }

  offPlay(listener: PlayStatusListener): void {
    this.removeListener(this.playListeners, listener);
  }

  onProgress(listener: ProgressListener): void {
    this.progressListeners.push(listener);
  }

  offProgress(listener: ProgressListener): void {
    this.removeListener(this.progressListeners, listener);
  }

  onTrackChange(listener: TrackChangeListener): void {
    this.trackListeners.push(listener);
  }

  offTrackChange(listener: TrackChangeListener): void {
    this.removeListener(this.trackListeners, listener);
  }

  onState(listener: StateListener): void {
    this.stateListeners.push(listener);
  }

  offState(listener: StateListener): void {
    this.removeListener(this.stateListeners, listener);
  }

  onPlayMode(listener: PlayModeListener): void {
    this.playModeListeners.push(listener);
  }

  offPlayMode(listener: PlayModeListener): void {
    this.removeListener(this.playModeListeners, listener);
  }

  onTrackList(listener: TrackListListener): void {
    this.trackListListeners.push(listener);
  }

  offTrackList(listener: TrackListListener): void {
    this.removeListener(this.trackListListeners, listener);
  }

  /** 播放失败通知：界面据此提示用户（自动跳过由内核自己做） */
  onError(listener: ErrorListener): void {
    this.errorListeners.push(listener);
  }

  offError(listener: ErrorListener): void {
    this.removeListener(this.errorListeners, listener);
  }

  private removeListener<T>(listeners: T[], listener: T): void {
    const index = listeners.indexOf(listener);
    if (index > -1) {
      listeners.splice(index, 1);
    }
  }

  // ========== 内部实现 ==========

  private async ensurePlayer(): Promise<void> {
    if (this.avPlayer !== null) {
      return;
    }
    try {
      this.avPlayer = await this.createPlayer();
    } catch (error) {
      this.avPlayer = null;
      console.error('初始化播放器失败: ' + JSON.stringify(error));
    }
  }

  private async createPlayer(): Promise<media.AVPlayer> {
    let player: media.AVPlayer;
    try {
      player = await media.createAVPlayer();
    } catch (error) {
      console.error('创建 AVPlayer 失败: ' + JSON.stringify(error));
      throw error as Error;
    }
    this.setupEvents(player);
    this.bindMediaSessionCommands();
    return player;
  }

  private bindMediaSessionCommands(): void {
    this.mediaSession.onPlayCommand = () => {
      this.playFromSession();
    };
    this.mediaSession.onPauseCommand = () => {
      this.pauseFromSession();
    };
    this.mediaSession.onNextCommand = () => {
      this.next();
    };
    this.mediaSession.onPreviousCommand = () => {
      this.previous();
    };
    this.mediaSession.onSeekCommand = (positionMs: number) => {
      this.seekTo(positionMs);
    };
    this.mediaSession.onLoopModeCommand = (mode: avSession.LoopMode, isTarget: boolean) => {
      const current: PlayMode = MediaSessionManager.mapToPlayMode(mode);
      this.setPlayMode(isTarget ? current : AudioManager.nextMode(current));
    };
    this.mediaSession.onToggleFavoriteCommand = () => {
      this.toggleFavoriteFromSession();
    };
    this.mediaSession.onStopCommand = () => {
      this.stop();
    };
    // 播控中心点选播放列表中的某一项
    this.mediaSession.onSkipToQueueItemCommand = (index: number) => {
      if (index >= 0 && index < this.trackList.length) {
        this.play(index);
      }
    };
  }

  private setupEvents(player: media.AVPlayer): void {
    player.on('stateChange', (state: media.AVPlayerState) => {
      if (state === 'playing') {
        this.playerState = PlayerState.PLAYING;
        this.notifyPlay(true);
        this.mediaSession.updateState(PlayerState.PLAYING, this.currentTime);
      } else if (state === 'paused') {
        this.playerState = PlayerState.PAUSED;
        this.notifyPlay(false);
        this.mediaSession.updateState(PlayerState.PAUSED, this.currentTime);
      } else if (state === 'completed') {
        this.playerState = PlayerState.COMPLETED;
        this.notifyPlay(false);
        this.mediaSession.updateState(PlayerState.COMPLETED, this.duration);
        this.schedulePlayEnd();
      } else if (state === 'stopped') {
        this.playerState = PlayerState.STOPPED;
        this.notifyPlay(false);
      } else if (state === 'error') {
        this.playerState = PlayerState.ERROR;
        this.notifyPlay(false);
      }
      this.notifyState(this.playerState);
    });

    player.on('timeUpdate', (time: number) => {
      this.currentTime = time;
      this.notifyProgress(this.currentTime, this.duration);
      const now: number = Date.now();
      if (now - this.lastSessionUpdateTime > 1000) {
        this.lastSessionUpdateTime = now;
        this.mediaSession.updateState(this.playerState, this.currentTime);
      }
      this.checkPlayEnd();
    });

    player.on('durationUpdate', (duration: number) => {
      this.duration = duration;
      this.notifyProgress(this.currentTime, this.duration);
    });

    player.on('error', (error: BusinessError) => {
      console.error('播放错误: ' + JSON.stringify(error));
      this.playerState = PlayerState.ERROR;
      this.notifyPlay(false);
      this.notifyState(this.playerState);
      this.notifyError('播放出错，正在尝试下一首');
      // 流地址损坏等运行时错误同样计入连续失败，与 play() 的 catch 共用一套自动跳过
      this.scheduleAutoSkip();
    });
  }

  /**
   * 切换音源：reset -> setMediaSource -> prepare
   * （idle 状态不能 reset；不处于 idle 时必须 reset 才能重新设置媒体源）
   */
  private async switchTrack(url: string): Promise<void> {
    if (this.avPlayer === null) {
      this.avPlayer = await this.createPlayer();
    }
    const player: media.AVPlayer = this.avPlayer;
    try {
      if (player.state !== 'idle') {
        await player.reset();
      }
      this.prepared = false;
      this.currentTime = 0;
      this.duration = 0;
      await player.setMediaSource(media.createMediaSourceWithUrl(url));
      if (!await this.waitForState(player, 'initialized', 5000)) {
        throw new Error('音频源初始化超时');
      }
      await player.prepare();
      if (!await this.waitForState(player, 'prepared', 8000)) {
        throw new Error('音频准备超时');
      }
      this.prepared = true;
      // 切换音源会重置音量，需要重新下发
      this.applyVolume();
    } catch (error) {
      throw error as Error;
    }
  }

  private waitForState(player: media.AVPlayer, target: media.AVPlayerState, timeoutMs: number): Promise<boolean> {
    return new Promise<boolean>((resolve: (value: boolean) => void) => {
      if (player.state === target) {
        resolve(true);
        return;
      }
      let settled: boolean = false;
      const handler = (state: media.AVPlayerState) => {
        if (state === target && !settled) {
          settled = true;
          player.off('stateChange', handler);
          clearTimeout(timer);
          resolve(true);
        }
      };
      const timer = setTimeout(() => {
        if (!settled) {
          settled = true;
          player.off('stateChange', handler);
          resolve(false);
        }
      }, timeoutMs);
      player.on('stateChange', handler);
    });
  }

  private async releasePlayer(): Promise<void> {
    if (this.avPlayer === null) {
      return;
    }
    const player: media.AVPlayer = this.avPlayer;
    this.avPlayer = null;
    try {
      player.off('stateChange');
      player.off('timeUpdate');
      player.off('durationUpdate');
      player.off('error');
      await player.release();
    } catch (error) {
      console.error('释放播放器失败: ' + JSON.stringify(error));
    }
  }

  /**
   * 播放结束时决定下一首：
   * 单曲循环重播本曲，其余情况按列表顺序前进。
   * 整个流程只在这里发生一次。
   */
  private schedulePlayEnd(): void {
    if (this.playEndHandled || this.playEndScheduled) {
      return;
    }
    this.playEndScheduled = true;
    const token: number = this.playToken;
    setTimeout(async () => {
      this.playEndScheduled = false;
      if (this.playEndHandled) {
        return;
      }
      // 期间用户已手动切歌，则这次「播完」回调作废
      if (token !== this.playToken) {
        return;
      }
      this.playEndHandled = true;
      if (this.playMode === PlayMode.SINGLE) {
        await this.seekTo(0);
        await this.restartCurrent();
      } else {
        await this.next();
      }
    }, 120);
  }

  private async restartCurrent(): Promise<void> {
    try {
      if (this.avPlayer !== null && this.prepared) {
        await this.avPlayer.play();
        this.playerState = PlayerState.PLAYING;
        this.playEndHandled = false;
        this.notifyPlay(true);
      } else {
        await this.play();
      }
    } catch (error) {
      console.error('单曲循环重播失败: ' + JSON.stringify(error));
      await this.play();
    }
  }

  /**
   * 兜底检测：部分设备/流地址不派发 completed 事件，
   * 通过 timeUpdate 判断是否已到结尾。
   */
  private checkPlayEnd(): void {
    if (this.playEndHandled || this.playEndScheduled || this.avPlayer === null) {
      return;
    }
    if (this.playerState !== PlayerState.PLAYING) {
      return;
    }
    if (this.duration > 0 && this.currentTime >= this.duration - 250) {
      this.schedulePlayEnd();
    }
  }

  /**
   * 确保曲目有可播放地址。
   *
   * SongVO 已直接返回完整 audioUrl，正常情况无需额外请求；
   * 仅当地址缺失时提示错误，避免调用不存在的接口。
   *
   * 已下载的曲目优先使用沙箱内的本地文件（真离线）：
   * 命中时会覆盖 track.url 为 `file://` + 沙箱绝对路径。
   */
  private async resolveTrackUrl(track: TrackModel): Promise<void> {
    const numericId: number = Number(track.id);
    if (!isNaN(numericId) && numericId > 0) {
      const localPath: string | null = DownloadManager.getInstance().getLocalPath(numericId);
      if (localPath !== null) {
        track.offlinePath = 'file://' + localPath;
      }
    }
    if (track.url && track.url.length > 0) {
      return;
    }
    console.warn('曲目缺少播放地址: ' + track.id);
  }

  /** 实际用于播放的地址：已下载的曲目走本地文件 */
  private playbackUrl(track: TrackModel): string {
    return track.offlinePath && track.offlinePath.length > 0 ? track.offlinePath : track.url;
  }

  private async playFromSession(): Promise<void> {
    try {
      if (this.avPlayer !== null && (this.avPlayer.state === 'paused' ||
        this.avPlayer.state === 'prepared' || this.avPlayer.state === 'completed')) {
        await this.avPlayer.play();
        this.playerState = PlayerState.PLAYING;
        this.notifyPlay(true);
        this.mediaSession.updateState(PlayerState.PLAYING, this.currentTime);
      } else {
        await this.play();
      }
    } catch (error) {
      console.error('通知栏播放失败: ' + JSON.stringify(error));
    }
  }

  private async pauseFromSession(): Promise<void> {
    await this.pause();
  }

  private async toggleFavoriteFromSession(): Promise<void> {
    const track = this.getCurrentTrack();
    if (track === null) {
      return;
    }
    const songId: number = Number(track.id);
    const nextStatus: number = track.likeStatus === 1 ? 0 : 1;
    try {
      const result = nextStatus === 1
        ? await ApiService.collectSong(songId)
        : await ApiService.cancelCollectSong(songId);
      if (result.code === 0) {
        this.setLikeStatus(songId, nextStatus);
      }
    } catch (error) {
      console.error('通知栏收藏失败: ' + JSON.stringify(error));
    }
  }

  /**
   * 应用退出时释放底层资源。
   * 不释放 AVPlayer 与 AVSession 会导致后台仍持有音频焦点与媒体会话。
   */
  async release(): Promise<void> {
    this.playToken++;
    try {
      if (this.avPlayer !== null) {
        await this.releasePlayer();
      }
      await this.mediaSession.release();
      this.playerState = PlayerState.STOPPED;
      this.prepared = false;
      this.notifyPlay(false);
    } catch (error) {
      console.error('释放播放资源失败: ' + JSON.stringify(error));
    }
  }

  /**
   * 把指定曲目插到当前曲目之后（「下一首播放」）。
   *
   * 注意：只改队列顺序并持久化，**不主动触发播放**，否则会打断当前播放。
   * 若目标曲目已在队列中，先移除原位置再插入，避免出现重复条目。
   *
   * @returns 插入后的下标；目标无效时返回 -1
   */
  insertNext(track: TrackModel): number {
    if (this.trackList.length === 0 || this.currentIndex < 0) {
      this.setTrackList([track], 0);
      return 0;
    }
    const existing: number = this.trackList.findIndex((item: TrackModel) => item.id === track.id);
    if (existing === this.currentIndex) {
      return this.currentIndex;
    }
    if (existing >= 0) {
      this.trackList.splice(existing, 1);
      if (existing < this.currentIndex) {
        this.currentIndex--;
      }
    }
    const insertAt: number = this.currentIndex + 1;
    this.trackList.splice(insertAt, 0, track);
    this.persistTrackList();
    this.notifyTrackList();
    this.mediaSession.setQueue(this.trackList, this.currentIndex);
    return insertAt;
  }

  /**
   * 调整队列顺序（播放队列抽屉的拖动排序）。
   * 拖动的可能是当前正在播放的曲目，因此要同步修正 currentIndex。
   */
  moveTrack(from: number, to: number): void {
    const total: number = this.trackList.length;
    if (from < 0 || from >= total || to < 0 || to >= total || from === to) {
      return;
    }
    const moved: TrackModel = this.trackList[from];
    const playing: TrackModel | null = this.getCurrentTrack();
    this.trackList.splice(from, 1);
    this.trackList.splice(to, 0, moved);
    // 下标跟随正在播放的曲目走，避免拖完之后高亮错位
    if (playing !== null) {
      const fixed: number = this.trackList.findIndex((item: TrackModel) => item.id === playing.id);
      if (fixed >= 0) {
        this.currentIndex = fixed;
      }
    }
    this.persistTrackList();
    this.notifyTrackList();
    this.mediaSession.setQueue(this.trackList, this.currentIndex);
  }

  private failWith(message: string): void {
    this.playerState = PlayerState.ERROR;
    this.notifyPlay(false);
    this.notifyState(this.playerState);
    this.notifyError(message);
    console.error(message);
  }

  /**
   * 播放失败时自动跳过。
   *
   * 为什么需要：曲目地址损坏（后端 404 / 对象存储缺文件）时，
   * 若只提示不跳过，用户会卡在同一首歌上反复点播放 —— 体验上等同于卡死。
   *
   * 阈值 2 的原因：单次失败可能只是网络抖动，立刻跳歌过于激进；
   * 连续两次仍失败说明这首歌确实播不了。
   * 成功播放后会清零计数（见 play() 与 restartCurrent()）。
   *
   * 同一次播放尝试只会计一次：AVPlayer 的 error 事件与 play() 的 catch
   * 可能对同一次失败都触发，按 playToken 折叠掉重复计数。
   */
  private scheduleAutoSkip(): void {
    if (this.countedFailureToken === this.playToken && this.playToken !== 0) {
      return;
    }
    this.countedFailureToken = this.playToken;
    this.consecutiveFailures++;
    if (this.consecutiveFailures < AudioManager.MAX_CONSECUTIVE_FAILURES) {
      return;
    }
    if (this.autoSkipScheduled) {
      return;
    }
    if (this.trackList.length <= 1) {
      // 队列里只有一首，跳过没有意义，保持提示即可
      this.consecutiveFailures = 0;
      return;
    }
    this.autoSkipScheduled = true;
    this.consecutiveFailures = 0;
    const token: number = this.playToken;
    setTimeout(async () => {
      this.autoSkipScheduled = false;
      // 期间用户已手动操作（切歌/暂停）则放弃本次跳过
      if (token !== this.playToken) {
        return;
      }
      console.warn('连续播放失败，自动跳到下一首');
      await this.next();
    }, 300);
  }

  /** 连续失败达到该次数后自动跳过 */
  private static readonly MAX_CONSECUTIVE_FAILURES: number = 2;
  /** 已计入失败的播放令牌，避免同一次失败被 error 事件与 catch 重复计数 */
  private countedFailureToken: number = -1;

  private persistTrackList(): void {
    StorageUtil.putObject<TrackModel[]>('audio_track_list', this.trackList);
    StorageUtil.putNumber('audio_current_index', this.currentIndex);
  }

  private clamp(value: number, min: number, max: number): number {
    if (isNaN(value)) {
      return min;
    }
    return Math.max(min, Math.min(max, value));
  }

  // ========== 事件广播 ==========

  private notifyPlay(isPlaying: boolean): void {
    this.playListeners.forEach((listener: PlayStatusListener) => listener(isPlaying));
  }

  private notifyProgress(currentTime: number, duration: number): void {
    this.progressListeners.forEach((listener: ProgressListener) => listener(currentTime, duration));
  }

  private notifyTrack(track: TrackModel, index: number): void {
    this.trackListeners.forEach((listener: TrackChangeListener) => listener(track, index));
  }

  private notifyState(state: PlayerState): void {
    this.stateListeners.forEach((listener: StateListener) => listener(state));
  }

  private notifyPlayMode(mode: PlayMode): void {
    this.playModeListeners.forEach((listener: PlayModeListener) => listener(mode));
  }

  private notifyTrackList(): void {
    this.trackListListeners.forEach((listener: TrackListListener) => listener(this.trackList, this.currentIndex));
  }

  private notifyError(message: string): void {
    this.errorListeners.forEach((listener: ErrorListener) => listener(message));
  }
}