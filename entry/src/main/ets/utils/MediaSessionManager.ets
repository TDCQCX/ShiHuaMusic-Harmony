/**
 * 媒体会话管理（avSession）
 *
 * 负责通知栏 / 锁屏 / 播控中心的媒体控制：
 * - 播放 / 暂停 / 上一首 / 下一首 / 进度跳转 / 循环模式 / 收藏
 * - 播放队列同步（播控中心可展示并选择列表中的曲目）
 * - 点击通知卡片唤起应用（setLaunchAbility）
 */
import { avSession } from '@kit.AVSessionKit';
import { Want, wantAgent, WantAgent } from '@kit.AbilityKit';
import { AppContext } from './AppContext';
import { SafeUtil } from './SafeUtil';
import { HttpUtil } from './HttpUtil';
import { PlayMode, PlayerState, TrackModel } from '../types/common';

/** 与 AppScope/app.json5 保持一致，用于通知栏点击唤起 */
const BUNDLE_NAME: string = 'com.tdcqcx.ShiHuaMusic';
const ABILITY_NAME: string = 'EntryAbility';

export class MediaSessionManager {
  private static instance: MediaSessionManager | null = null;
  private session: avSession.AVSession | null = null;
  private currentTrack: TrackModel | null = null;
  private currentState: PlayerState = PlayerState.STOPPED;
  private currentMode: PlayMode = PlayMode.ORDER;
  private lastPositionMs: number = 0;
  /** 播放队列缓存：用于同步到播控中心并计算 activeItemId */
  private queue: TrackModel[] = [];
  private currentIndex: number = -1;
  private launchAbilityReady: boolean = false;

  // 命令回调（由 AudioManager 注册）
  onPlayCommand: (() => void) | null = null;
  onPauseCommand: (() => void) | null = null;
  onNextCommand: (() => void) | null = null;
  onPreviousCommand: (() => void) | null = null;
  onStopCommand: (() => void) | null = null;
  onSeekCommand: ((positionMs: number) => void) | null = null;
  onLoopModeCommand: ((mode: avSession.LoopMode, isTarget: boolean) => void) | null = null;
  onToggleFavoriteCommand: (() => void) | null = null;
  /** 播控中心点选列表项 */
  onSkipToQueueItemCommand: ((index: number) => void) | null = null;

  private constructor() {
  }

  static getInstance(): MediaSessionManager {
    if (MediaSessionManager.instance === null) {
      MediaSessionManager.instance = new MediaSessionManager();
    }
    return MediaSessionManager.instance;
  }

  /**
   * 创建媒体会话（幂等）
   */
  async createSession(): Promise<void> {
    if (this.session !== null) {
      return;
    }
    const context = AppContext.getContext();
    if (context === null) {
      return;
    }
    try {
      const session = await avSession.createAVSession(context, 'ShiHuaMusic', 'audio');
      this.session = session;
      session.on('play', () => {
        if (this.onPlayCommand) {
          this.onPlayCommand();
        }
      });
      session.on('pause', () => {
        if (this.onPauseCommand) {
          this.onPauseCommand();
        }
      });
      session.on('stop', () => {
        if (this.onStopCommand) {
          this.onStopCommand();
        }
      });
      session.on('playNext', () => {
        if (this.onNextCommand) {
          this.onNextCommand();
        }
      });
      session.on('playPrevious', () => {
        if (this.onPreviousCommand) {
          this.onPreviousCommand();
        }
      });
      // 通知栏/播控中心拖动进度条
      session.on('seek', (time: number) => {
        if (this.onSeekCommand) {
          this.onSeekCommand(time);
        }
      });
      session.on('setLoopMode', (mode: avSession.LoopMode) => {
        if (this.onLoopModeCommand) {
          this.onLoopModeCommand(mode, false);
        }
      });
      session.on('setTargetLoopMode', (mode: avSession.LoopMode) => {
        if (this.onLoopModeCommand) {
          this.onLoopModeCommand(mode, true);
        }
      });
      session.on('toggleFavorite', () => {
        if (this.onToggleFavoriteCommand) {
          this.onToggleFavoriteCommand();
        }
      });
      // 播控中心选择播放队列中的某一项
      session.on('skipToQueueItem', (itemId: number) => {
        if (this.onSkipToQueueItemCommand) {
          this.onSkipToQueueItemCommand(itemId);
        }
      });
      session.on('commonCommand', (command: string, args: Record<string, Object>) => {
        console.info('媒体会话通用命令: ' + command + ' ' + JSON.stringify(args));
      });
      await session.activate();
      // 让点击通知卡片能回到应用
      await this.applyLaunchAbility();
      // 若会话创建晚于首次播放，补推一次队列
      if (this.queue.length > 0) {
        await this.pushQueue();
      }
    } catch (error) {
      console.error('创建媒体会话失败: ' + JSON.stringify(error));
    }
  }

  /**
   * 设置点击通知栏卡片时唤起的 Ability。
   * 仅在会话对象就绪时设置一次。
   */
  private async applyLaunchAbility(): Promise<void> {
    if (this.session === null || this.launchAbilityReady) {
      return;
    }
    try {
      const want: Want = {
        bundleName: BUNDLE_NAME,
        abilityName: ABILITY_NAME
      };
      const info: wantAgent.WantAgentInfo = {
        wants: [want],
        operationType: wantAgent.OperationType.START_ABILITY,
        requestCode: 0,
        wantAgentFlags: [wantAgent.WantAgentFlags.UPDATE_PRESENT_FLAG]
      };
      const agent: WantAgent = await wantAgent.getWantAgent(info);
      await this.session.setLaunchAbility(agent);
      this.launchAbilityReady = true;
    } catch (error) {
      console.error('设置会话唤起能力失败: ' + JSON.stringify(error));
    }
  }

  /**
   * 同步播放队列到播控中心
   */
  async setQueue(tracks: TrackModel[], currentIndex: number): Promise<void> {
    this.queue = tracks.slice();
    this.currentIndex = currentIndex;
    if (this.session === null) {
      return;
    }
    await this.pushQueue();
  }

  /**
   * 仅更新当前曲目下标（用于 activeItemId 高亮）
   */
  updateCurrentIndex(index: number): void {
    this.currentIndex = index;
  }

  private async pushQueue(): Promise<void> {
    if (this.session === null) {
      return;
    }
    try {
      const items: avSession.AVQueueItem[] = [];
      for (let i = 0; i < this.queue.length; i++) {
        const track = this.queue[i];
        const description: avSession.AVMediaDescription = {
          assetId: track.id,
          title: track.title,
          artist: track.artist,
          albumTitle: track.album,
          // 时长字段在会话中为毫秒
          duration: track.duration,
          mediaImage: SafeUtil.hasText(track.cover) ? HttpUtil.mediaUrl(track.cover, true) : undefined
        };
        const item: avSession.AVQueueItem = {
          itemId: i,
          description: description
        };
        items.push(item);
      }
      await this.session.setAVQueueItems(items);
      await this.session.setAVQueueTitle('诗华音乐 · 播放列表');
    } catch (error) {
      console.error('同步播放队列失败: ' + JSON.stringify(error));
    }
  }

  /**
   * 更新媒体信息与播放状态（AudioManager 播放/切歌时调用）
   */
  async updateSession(track: TrackModel, state: PlayerState, mode: PlayMode): Promise<void> {
    await this.createSession();
    if (this.session === null) {
      return;
    }
    this.currentTrack = track;
    this.currentState = state;
    this.currentMode = mode;
    try {
      const metadata: avSession.AVMetadata = {
        assetId: track.id,
        title: track.title,
        artist: track.artist,
        album: track.album,
        duration: track.duration,
        mediaImage: SafeUtil.hasText(track.cover) ? HttpUtil.mediaUrl(track.cover, true) : undefined
      };
      await this.session.setAVMetadata(metadata);
      await this.updatePlaybackState();
    } catch (error) {
      console.error('更新媒体会话失败: ' + JSON.stringify(error));
    }
  }

  /**
   * 仅更新播放状态（暂停/继续/进度时调用）
   */
  async updateState(state: PlayerState, positionMs: number = 0): Promise<void> {
    if (this.session === null) {
      return;
    }
    this.currentState = state;
    this.lastPositionMs = positionMs;
    try {
      const playbackState: avSession.AVPlaybackState = {
        state: MediaSessionManager.mapState(state),
        isFavorite: this.currentTrack !== null && this.currentTrack.likeStatus === 1,
        activeItemId: this.currentIndex,
        position: {
          elapsedTime: positionMs,
          updateTime: Date.now()
        },
        loopMode: MediaSessionManager.mapLoopMode(this.currentMode)
      };
      await this.session.setAVPlaybackState(playbackState);
    } catch (error) {
      console.error('更新播放状态失败: ' + JSON.stringify(error));
    }
  }

  async release(): Promise<void> {
    if (this.session !== null) {
      try {
        await this.session.destroy();
      } catch (error) {
        console.error('释放媒体会话失败: ' + JSON.stringify(error));
      }
      this.session = null;
      this.launchAbilityReady = false;
    }
  }

  private async updatePlaybackState(): Promise<void> {
    if (this.session === null) {
      return;
    }
    try {
      const playbackState: avSession.AVPlaybackState = {
        state: MediaSessionManager.mapState(this.currentState),
        isFavorite: this.currentTrack !== null && this.currentTrack.likeStatus === 1,
        activeItemId: this.currentIndex,
        loopMode: MediaSessionManager.mapLoopMode(this.currentMode)
      };
      await this.session.setAVPlaybackState(playbackState);
    } catch (error) {
      console.error('更新播放状态失败: ' + JSON.stringify(error));
    }
  }

  private static mapState(state: PlayerState): avSession.PlaybackState {
    switch (state) {
      case PlayerState.PLAYING:
        return avSession.PlaybackState.PLAYBACK_STATE_PLAY;
      case PlayerState.PAUSED:
        return avSession.PlaybackState.PLAYBACK_STATE_PAUSE;
      case PlayerState.COMPLETED:
        return avSession.PlaybackState.PLAYBACK_STATE_COMPLETED;
      case PlayerState.ERROR:
        return avSession.PlaybackState.PLAYBACK_STATE_ERROR;
      case PlayerState.STOPPED:
        return avSession.PlaybackState.PLAYBACK_STATE_STOP;
      default:
        return avSession.PlaybackState.PLAYBACK_STATE_INITIAL;
    }
  }

  private static mapLoopMode(mode: PlayMode): avSession.LoopMode {
    switch (mode) {
      case PlayMode.SINGLE:
        return avSession.LoopMode.LOOP_MODE_SINGLE;
      case PlayMode.LOOP:
        return avSession.LoopMode.LOOP_MODE_LIST;
      case PlayMode.SHUFFLE:
        return avSession.LoopMode.LOOP_MODE_SHUFFLE;
      case PlayMode.ORDER:
      default:
        return avSession.LoopMode.LOOP_MODE_SEQUENCE;
    }
  }

  /**
   * 同步循环模式到通知栏。
   * 必须先更新 currentMode 再推送状态，否则通知栏图标停留在旧模式。
   */
  async updateLoopMode(mode: PlayMode): Promise<void> {
    this.currentMode = mode;
    if (this.session === null) {
      return;
    }
    try {
      const playbackState: avSession.AVPlaybackState = {
        state: MediaSessionManager.mapState(this.currentState),
        isFavorite: this.currentTrack !== null && this.currentTrack.likeStatus === 1,
        activeItemId: this.currentIndex,
        position: {
          elapsedTime: this.lastPositionMs,
          updateTime: Date.now()
        },
        loopMode: MediaSessionManager.mapLoopMode(this.currentMode)
      };
      await this.session.setAVPlaybackState(playbackState);
    } catch (error) {
      console.error('更新循环模式失败: ' + JSON.stringify(error));
    }
  }

  /**
   * 通知栏循环模式命令 → 内部播放模式
   */
  static mapToPlayMode(mode: avSession.LoopMode): PlayMode {
    switch (mode) {
      case avSession.LoopMode.LOOP_MODE_SINGLE:
        return PlayMode.SINGLE;
      case avSession.LoopMode.LOOP_MODE_LIST:
        return PlayMode.LOOP;
      case avSession.LoopMode.LOOP_MODE_SHUFFLE:
        return PlayMode.SHUFFLE;
      case avSession.LoopMode.LOOP_MODE_SEQUENCE:
      default:
        return PlayMode.ORDER;
    }
  }
}
