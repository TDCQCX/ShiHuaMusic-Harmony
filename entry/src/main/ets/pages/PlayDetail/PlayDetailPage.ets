/**
 * 全屏播放页
 *
 * 视觉：渐变背景 + 旋转黑胶唱片 + 动态频谱 + 底部控制区
 * 交互：进度拖动、播放/暂停、上一首/下一首、循环模式、收藏、评论
 */
import { ThemeUtil, Motion } from '../../utils/ThemeUtil';
import { SafeUtil } from '../../utils/SafeUtil';
import { NavUtil } from '../../utils/NavUtil';
import { ApiService } from '../../api/ApiService';
import { AudioManager } from '../../utils/AudioManager';
import { GlobalDataManager } from '../../utils/GlobalDataManager';
import { FormatUtil } from '../../utils/FormatUtil';
import { TrackMapper } from '../../utils/TrackMapper';
import { ImageSaver } from '../../utils/ImageSaver';
import { LyricShareCard } from '../../utils/LyricShareCard';
import { SpectrumUtil, SpectrumData } from '../../utils/SpectrumUtil';
import { ShareUtil } from '../../utils/ShareUtil';
import { LrcLine, PlayMode, Song, SongLyric, TrackModel } from '../../types/common';
import { LrcParser } from '../../utils/LrcParser';
import { NavBar } from '../../components/common/NavBar';
import { LoadingView } from '../../components/common/LoadingView';
import { displaySync } from '@kit.ArkGraphics2D';

@Entry
@Component
struct PlayDetailPage {
  /**
   * 订阅全局主题版本：系统深浅色变化或用户切换主题时，
   * 页面颜色 token 需要重新计算并重建 UI。
   */
  @StorageLink('themeVersion') themeVersion: number = 0;
  @State currentTrack: TrackModel | null = null;
  @State isPlaying: boolean = false;
  @State progress: number = 0;
  @State duration: number = 0;
  @State playMode: PlayMode = PlayMode.ORDER;
  @State likeStatus: number = 0;
  @State rotateAngle: number = 0;
  @State barSeed: number = 7;
  @State spectrumTick: number = 0;
  @State dragging: boolean = false;
  @State dragValue: number = 0;
  /** 唱片 / 歌词 双视图切换（点击黑胶唱片切换，与小程序端交互一致） */
  @State showLyric: boolean = false;
  @State lyricLines: LrcLine[] = [];
  @State lyricLoading: boolean = false;
  /** 当前高亮行下标；-1 表示未定位到（未到第一句或无时间轴） */
  @State currentLyricIndex: number = -1;
  /** 是否有时间轴：无时间轴时按纯文本滚动，不做高亮 */
  @State lyricSynced: boolean = false;
  /** 真实频谱数据；null 表示该曲无频谱或未加载完成（此时用模拟动画兜底） */
  @State spectrum: SpectrumData | null = null;
  /** 相似歌曲（契约 §3.7）；空数组表示没拉到或没有 */
  @State similarSongs: Song[] = [];
  /** 相似推荐抽屉 */
  @State showSimilar: boolean = false;

  private audioManager: AudioManager = AudioManager.getInstance();
  /** 歌词列表滚动控制器：用于让当前行居中 */
  private lyricScroller: Scroller = new Scroller();
  private globalData: GlobalDataManager = GlobalDataManager.getInstance();
  private rotateTimer: number = -1;
  private spectrumTimer: number = -1;
  /** displaySync 帧调度器；为 null 表示走 setInterval 兜底 */
  private spectrumSync: displaySync.DisplaySync | null = null;

  /* ------------------------------ 本地时钟（频谱补间） ------------------------------ */
  /*
   * 为什么需要：AVPlayer 的 timeUpdate 不是时钟，是事件（实测约 4Hz）。
   * 频谱数据是 20Hz（frameMs = 50），用 4Hz 的 currentTime 取帧等于丢掉 4/5 的帧，
   * 帧间插值也就无从谈起（位置本身都是跳的）→ 视觉上是阶跃跳变。
   * 做法：把 onProgress 当作「对表信号」，每帧用 Date.now() 推算此刻位置。
   *
   * ⚠ 这个时钟**只用于显示**。播放上报必须用真实 currentTime
   *   （契约 §2 的 30 秒口径，见 GlobalDataManager.onPlaybackProgress）。
   */
  private clockAnchorMs: number = 0;
  private clockAnchorAt: number = 0;
  private clockPlaying: boolean = false;

  /** 对表：把本地时钟对齐到给定的播放位置 */
  private syncClock(currentMs: number, playing: boolean): void {
    this.clockAnchorMs = isNaN(currentMs) || currentMs < 0 ? 0 : currentMs;
    this.clockAnchorAt = Date.now();
    this.clockPlaying = playing;
  }

  /** 此刻位置（毫秒）：播放中按真实流逝时间线性推进，暂停时冻结在当前锚点 */
  private nowMs(): number {
    if (!this.clockPlaying) {
      return this.clockAnchorMs;
    }
    const elapsed: number = Date.now() - this.clockAnchorAt;
    return this.clockAnchorMs + (elapsed > 0 ? elapsed : 0);
  }
  /** 单击 / 双击判定窗口（毫秒）：落在此窗口内的第二次点击视为双击暂停 */
  private static readonly DOUBLE_TAP_WINDOW: number = 260;
  /** 下拉收起阈值（像素）：拖动位移超过该值松手即返回上一页 */
  private static readonly PULL_DOWN_CLOSE_THRESHOLD: number = 48;
  /** 频谱节拍兜底周期（毫秒）：displaySync 不可用时用定时器，16ms ≈ 60fps */
  private static readonly SPECTRUM_FRAME_MS: number = 16;
  /**
   * 频谱柱子的隐式动画时长（毫秒）。
   * 对齐数据帧长（契约 §7 的 frameMs = 50）—— 太长会变成低通滤波，
   * 快速起伏的段落显得迟钝；同时它不该超过一个渲染节拍太多，否则与逐帧高度互相打断。
   */
  private static readonly SPECTRUM_BAR_ANIM_MS: number = 50;
  /**
   * 模拟动画的相位基准刻度（毫秒）。
   * 原实现按「每 90ms 自增一次的计数值」算相位；节拍改成 ~16ms 后，
   * 按计数值会让动画快 5 倍多。改用真实时间后，90 作为刻度即可保持原有观感速度。
   */
  private static readonly SIM_ANIM_PHASE_MS: number = 90;
  /** 模拟动画的相位起点（进页面时记账，保证速度恒定且不随暂停重置） */
  private simAnimAnchorAt: number = Date.now();
  /** 下拉拖动时的整页位移（视觉反馈） */
  @State pageDragOffset: number = 0;
  private discTapTimer: number = -1;
  private pageTouchStartY: number = -1;

  private playListener: (isPlaying: boolean) => void = (isPlaying: boolean) => {
    this.isPlaying = isPlaying;
    // 播放态变化时对表：暂停要冻结时钟，恢复要从当前位置继续
    this.syncClock(this.audioManager.getCurrentTime(), isPlaying);
    if (isPlaying) {
      this.startRotation();
      this.startSpectrum();
    } else {
      this.stopRotation();
      this.stopSpectrum();
    }
  };

  private progressListener: (currentTime: number, duration: number) => void = (currentTime: number, duration: number) => {
    this.duration = duration;
    if (!this.dragging) {
      this.progress = currentTime;
    }
    // 进度回调就是本地时钟的对表信号（频谱按 nowMs() 取帧，不直接用 currentTime）
    if (!this.dragging) {
      this.syncClock(currentTime, this.audioManager.isPlaying());
    }
    // 按毫秒定位当前歌词行；仅在无时间轴时跳过，避免纯文本歌词被误标
    if (this.lyricSynced && this.lyricLines.length > 0) {
      this.updateLyricIndex(currentTime);
    }
  };

  private trackListener: (track: TrackModel, index: number) => void = (track: TrackModel) => {
    this.currentTrack = track;
    this.likeStatus = track.likeStatus;
    this.barSeed = this.seedOf(track.id);
    this.progress = 0;
    // 切歌：本地时钟归零，避免频谱还停在上首歌的位置
    this.syncClock(0, this.audioManager.isPlaying());
    // 切歌后重新拉取歌词、频谱与相似歌曲，并复位高亮
    this.loadLyric(track.id);
    this.loadSpectrum(track.id);
    this.loadSimilar(track.id);
  };

  private modeListener: (mode: PlayMode) => void = (mode: PlayMode) => {
    this.playMode = mode;
  };

  aboutToAppear(): void {
    this.audioManager.onPlay(this.playListener);
    this.audioManager.onProgress(this.progressListener);
    this.audioManager.onTrackChange(this.trackListener);
    this.audioManager.onPlayMode(this.modeListener);
    const track: TrackModel | null = this.audioManager.getCurrentTrack();
    if (track !== null) {
      this.currentTrack = track;
      this.likeStatus = track.likeStatus;
      this.barSeed = this.seedOf(track.id);
      this.duration = this.audioManager.getDuration();
      this.progress = this.audioManager.getCurrentTime();
      // 进页面先对一次表，避免频谱从 0 开始跳
      this.syncClock(this.progress, this.audioManager.isPlaying());
      this.loadLyric(track.id);
      this.loadSpectrum(track.id);
      this.loadSimilar(track.id);
    }
    this.playMode = this.audioManager.getPlayMode();
    this.isPlaying = this.audioManager.isPlaying();
    if (this.isPlaying) {
      this.startRotation();
      this.startSpectrum();
    }
  }

  /**
   * 页面重新可见时（从二级页返回等）重新对表。
   *
   * 为什么必须做：`displaySync`/`setInterval` 的节拍在 `aboutToAppear` 里起，
   * 而本页是 `@Entry` 路由页 —— 从评论页返回时 `aboutToAppear` **不会**再触发，
   * 但时钟锚点已经旧了（离开期间音频还在放），不对表的话频谱会落后一大截。
   */
  onPageShow(): void {
    this.syncClock(this.audioManager.getCurrentTime(), this.audioManager.isPlaying());
    if (this.audioManager.isPlaying()) {
      this.startSpectrum();
    }
  }

  /** 页面不可见时停掉帧调度，避免在后台空转烧电；回到前台由 onPageShow 重启 */
  onPageHide(): void {
    this.stopSpectrum();
  }

  aboutToDisappear(): void {
    this.audioManager.offPlay(this.playListener);
    this.audioManager.offProgress(this.progressListener);
    this.audioManager.offTrackChange(this.trackListener);
    this.audioManager.offPlayMode(this.modeListener);
    this.stopRotation();
    this.stopSpectrum();
    this.clearDiscTapTimer();
    // 释放频谱缓存：单首 100–160KB，用户可能只是路过播放页，没必要常驻内存
    SpectrumUtil.clear();
  }

  /**
   * 加载真实频谱（契约 §3.9）。
   * 失败或无频谱时把 spectrum 置空 —— UI 会自动回退到模拟动画，不做任何区分提示。
   */
  private async loadSpectrum(songId: string): Promise<void> {
    const numericId: number = Number(songId);
    if (isNaN(numericId) || numericId <= 0) {
      this.spectrum = null;
      return;
    }
    const data: SpectrumData | null = await SpectrumUtil.fetch(numericId);
    // 期间可能已切歌：只在仍是同一首时应用
    const current: TrackModel | null = this.currentTrack;
    if (current !== null && current.id === songId) {
      this.spectrum = data;
    }
  }

  /** 加载相似歌曲（契约 §3.7）；失败静默，不显示该区块 */
  private async loadSimilar(songId: string): Promise<void> {
    const numericId: number = Number(songId);
    if (isNaN(numericId) || numericId <= 0) {
      this.similarSongs = [];
      return;
    }
    try {
      const result = await ApiService.getSimilarSongs(numericId, 6);
      const current: TrackModel | null = this.currentTrack;
      if (current !== null && current.id !== songId) {
        return;
      }
      this.similarSongs = result.code === 0 && result.data ? result.data : [];
    } catch (error) {
      console.warn('加载相似歌曲失败: ' + JSON.stringify(error));
      this.similarSongs = [];
    }
  }

  /** 播放相似歌曲里的某一首：整段替换为相似歌曲队列 */
  private playSimilar(song: Song, index: number): void {
    const tracks: TrackModel[] = TrackMapper.fromSongs(this.similarSongs);
    this.audioManager.setTrackList(tracks, index);
    this.audioManager.play(index);
  }

  /**
   * 加载并解析歌词。
   * 使用专用接口 /song/getSongLyric（响应比 getSongDetail 更小，
   * 且额外提供 synced / hasLyric），失败时静默降级为「暂无歌词」。
   */
  private async loadLyric(songId: string): Promise<void> {
    this.lyricLoading = true;
    this.lyricLines = [];
    this.currentLyricIndex = -1;
    this.lyricSynced = false;
    try {
      const result = await ApiService.getSongLyric(Number(songId));
      const detail: SongLyric | undefined = result.data;
      if (result.code === 0 && detail !== undefined && detail !== null) {
        const lines: LrcLine[] = LrcParser.parse(detail.lyric);
        this.lyricLines = lines;
        // 以实际解析结果为准判断是否可同步（后端 synced 与文本内容应一致）
        this.lyricSynced = detail.synced === true && LrcParser.isSynced(lines);
        if (this.lyricSynced) {
          this.updateLyricIndex(this.audioManager.getCurrentTime());
        }
      }
    } catch (error) {
      // 歌词属于增强内容，加载失败不影响播放，仅记录日志
      console.error('加载歌词失败: ' + JSON.stringify(error));
    } finally {
      this.lyricLoading = false;
    }
  }

  /**
   * 根据播放位置更新当前行并滚动居中。
   * 只在行号真正变化时触发滚动，避免 timeUpdate 高频调用导致抖动。
   */
  private updateLyricIndex(positionMs: number): void {
    const index: number = LrcParser.findIndex(this.lyricLines, positionMs);
    if (index === this.currentLyricIndex) {
      return;
    }
    this.currentLyricIndex = index;
    if (index >= 0) {
      // smooth: true 让滚动跟随音乐平滑移动
      this.lyricScroller.scrollToIndex(index, true, ScrollAlign.CENTER);
    }
  }

  private toggleLyricView(): void {
    this.showLyric = !this.showLyric;
    // 歌词列表在切换到歌词视图后才真正渲染，此前 scrollToIndex 无效，
    // 因此切入时补一次定位，避免停在顶部。
    if (this.showLyric && this.lyricSynced && this.lyricLines.length > 0) {
      const index: number = LrcParser.findIndex(this.lyricLines, this.audioManager.getCurrentTime());
      this.currentLyricIndex = index;
      if (index >= 0) {
        this.lyricScroller.scrollToIndex(index, true, ScrollAlign.CENTER);
      }
    }
  }

  /**
   * 唱片手势：单击切歌词 / 唱片，双击暂停。
   *
   * 单击与双击必须区分：系统没有原生双击回调，用 260ms 延迟判定 ——
   * 落在窗口内的第二次点击视为双击，取消已排定的单击动作。
   * 260ms 接近系统双击间隔阈值，单击不会显得迟钝，双击也能稳定识别。
   */
  private handleDiscTap(): void {
    if (this.discTapTimer !== -1) {
      clearTimeout(this.discTapTimer);
      this.discTapTimer = -1;
      this.audioManager.togglePlayPause();
      return;
    }
    this.discTapTimer = setTimeout(() => {
      this.discTapTimer = -1;
      this.toggleLyricView();
    }, PlayDetailPage.DOUBLE_TAP_WINDOW);
  }

  private clearDiscTapTimer(): void {
    if (this.discTapTimer !== -1) {
      clearTimeout(this.discTapTimer);
      this.discTapTimer = -1;
    }
  }

  /** 长按封面：保存当前封面到图库 */
  private async saveCover(): Promise<void> {
    const track: TrackModel | null = this.currentTrack;
    if (track === null) {
      return;
    }
    if (!SafeUtil.hasText(track.cover)) {
      this.toast('这首歌没有可保存的封面');
      return;
    }
    this.toast('正在保存封面…');
    const saved: boolean = await ImageSaver.saveUrlToGallery(track.cover, track.title + ' 封面');
    this.toast(saved ? '封面已保存到图库' : '保存失败，请检查相册权限');
  }

  /**
   * 下拉收起播放页（唱片视图下生效）。
   *
   * 只在唱片视图响应：歌词视图内部是可滚动列表，抢手势会破坏歌词滚动。
   * 拖动期间给整页一个小幅位移作为反馈，松手超过阈值即返回。
   */
  private handlePageTouch(event: TouchEvent): void {
    if (this.showLyric) {
      return;
    }
    if (event.type === TouchType.Down) {
      this.pageTouchStartY = event.touches[0].y;
    } else if (event.type === TouchType.Move && this.pageTouchStartY >= 0) {
      const dy: number = event.touches[0].y - this.pageTouchStartY;
      this.pageDragOffset = dy > 0 ? Math.min(dy * 0.4, 90) : 0;
    } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
      const dragged: number = this.pageDragOffset;
      this.pageTouchStartY = -1;
      this.pageDragOffset = 0;
      if (dragged >= PlayDetailPage.PULL_DOWN_CLOSE_THRESHOLD) {
        NavUtil.back();
      }
    }
  }

  private toast(message: string): void {
    try {
      this.getUIContext().getPromptAction().showToast({ message: message, duration: 1600 });
    } catch (error) {
      console.warn('提示弹窗失败: ' + JSON.stringify(error));
    }
  }

  /** 系统分享当前歌曲（㉔）；不可用时提示，不影响播放 */
  private async shareSong(): Promise<void> {
    const track: TrackModel | null = this.currentTrack;
    if (track === null) {
      return;
    }
    const ok: boolean = await ShareUtil.shareSong(track.title, track.artist, track.album);
    if (!ok) {
      this.toast('当前设备不支持系统分享');
    }
  }

  /**
   * 生成歌词分享图并保存到图库。
   * 取当前高亮行；无同步歌词时退化为提示语，保证分享图里不出现空白。
   */
  private async shareLyric(): Promise<void> {
    const track: TrackModel | null = this.currentTrack;
    if (track === null) {
      return;
    }
    let lyricText: string = '';
    if (this.currentLyricIndex >= 0 && this.currentLyricIndex < this.lyricLines.length) {
      lyricText = this.lyricLines[this.currentLyricIndex].text;
    }
    this.toast('正在生成分享图…');
    const saved: boolean = await LyricShareCard.shareToGallery(
      track.cover, track.title, track.artist, lyricText);
    this.toast(saved ? '分享图已保存到图库' : '生成分享图失败，请稍后重试');
  }

  private startRotation(): void {
    if (this.rotateTimer !== -1) {
      return;
    }
    this.rotateTimer = setInterval(() => {
      this.rotateAngle = (this.rotateAngle + 0.35) % 360;
    }, 40);
  }

  private stopRotation(): void {
    if (this.rotateTimer !== -1) {
      clearInterval(this.rotateTimer);
      this.rotateTimer = -1;
    }
  }

/**
   * 启动频谱节拍。
   *
   * 优先用 `displaySync`（跟屏幕刷新率，由系统调度，API 11 起可用；
   * 本机 SDK 6.0.0(20) 已确认存在该 d.ts 与 @kit.ArkGraphics2D 导出）；
   * 不可用时退化为 16ms 的 setInterval（约 60fps）。
   *
   * ⚠ **真实频谱与模拟动画共用这一个节拍**：此前模拟动画走 90ms 定时器、
   * 真实数据靠 4Hz 的 timeUpdate，两者帧率不同，从"无频谱"切到"有频谱"会突然变速。
   */
  private startSpectrum(): void {
    if (this.spectrumTimer !== -1 || this.spectrumSync !== null) {
      return;
    }
    try {
      const sync: displaySync.DisplaySync = displaySync.create();
      sync.setExpectedFrameRateRange({ min: 30, max: 120, expected: 60 });
      sync.on('frame', () => {
        // 只要自增版本号即可：build 里读了它，会驱动 24 根柱子重算高度
        this.spectrumTick++;
      });
      sync.start();
      this.spectrumSync = sync;
      return;
    } catch (error) {
      // 设备/SDK 不支持 displaySync：降级为定时器，并在日志里留下实际走了哪条路
      console.warn('displaySync 不可用，频谱改用 16ms 定时器: ' + JSON.stringify(error));
      this.spectrumSync = null;
    }
    if (this.spectrumTimer === -1) {
      this.spectrumTimer = setInterval(() => {
        this.spectrumTick++;
      }, PlayDetailPage.SPECTRUM_FRAME_MS);
    }
  }

  private stopSpectrum(): void {
    if (this.spectrumSync !== null) {
      try {
        this.spectrumSync.stop();
      } catch (error) {
        console.warn('停止 displaySync 失败: ' + JSON.stringify(error));
      }
      this.spectrumSync = null;
    }
    if (this.spectrumTimer !== -1) {
      clearInterval(this.spectrumTimer);
      this.spectrumTimer = -1;
    }
  }

  private seedOf(id: string): number {
    let hash: number = 0;
    for (let i = 0; i < id.length; i++) {
      hash = (hash * 31 + id.charCodeAt(i)) % 100000;
    }
    return hash > 0 ? hash : 7;
  }

  /**
   * 热度文案（契约 §4.1 的 playCount）。
   * 0 次返回空串 —— 契约 §8 说当前热度数据稀疏，显示 "0 次播放" 反而像故障。
   */
  private heatText(): string {
    const track: TrackModel | null = this.currentTrack;
    if (track === null) {
      return '';
    }
    const count: number | null | undefined = track.playCount;
    if (count === undefined || count === null || count <= 0) {
      return '';
    }
    return FormatUtil.formatPlayCount(count) + ' 次播放';
  }

  /**
   * 模拟频谱高度：中间高两侧低的钟形分布，叠加逐帧波动。
   *
   * ⚠ 相位取自**真实流逝时间**而不是 `spectrumTick` 的计数值 ——
   * 本轮把节拍从 90ms 提到 ~16ms（displaySync）后，按计数值算相位会让模拟动画
   * 快 5 倍多。用时间算，则无论节拍多少 fps，动画速度都恒定。
   */
  private barHeight(index: number, total: number): number {
    const center: number = (total - 1) / 2;
    const bell: number = 1 - 0.55 * Math.abs(index - center) / center;
    const phase: number = (Date.now() - this.simAnimAnchorAt) / PlayDetailPage.SIM_ANIM_PHASE_MS;
    const wave: number = 0.55 + 0.45 * Math.abs(Math.sin(phase * 0.16 + index * 0.85 + this.barSeed * 0.01));
    return Math.max(4, 54 * bell * wave);
  }

  private modeIcon(): Resource {
    switch (this.playMode) {
      case PlayMode.SHUFFLE:
        return $r('sys.symbol.shuffle');
      case PlayMode.LOOP:
        return $r('sys.symbol.repeat');
      case PlayMode.SINGLE:
        return $r('sys.symbol.repeat_1');
      case PlayMode.ORDER:
      default:
        return $r('sys.symbol.line_3_horizontal');
    }
  }

  private async toggleLike(): Promise<void> {
    const track: TrackModel | null = this.currentTrack;
    if (track === null) {
      return;
    }
    if (!this.globalData.getIsLoggedIn()) {
      NavUtil.push('pages/Login/LoginPage');
      return;
    }
    const songId: number = Number(track.id);
    const nextStatus: number = this.likeStatus === 1 ? 0 : 1;
    try {
      const result = nextStatus === 1
        ? await ApiService.collectSong(songId)
        : await ApiService.cancelCollectSong(songId);
      if (result.code === 0) {
        this.likeStatus = nextStatus;
        this.audioManager.setLikeStatus(songId, nextStatus);
      }
    } catch (error) {
      console.error('收藏失败: ' + JSON.stringify(error));
    }
  }


  pageTransition() {
    PageTransitionEnter({ duration: Motion.PAGE, curve: Curve.EaseOut })
      .opacity(0)
      .translate({ y: 20 })
    PageTransitionExit({ duration: Motion.FAST, curve: Curve.EaseIn })
      .opacity(0)
  }

  build() {
    Column() {
      // 隐藏节点：建立对主题版本的依赖，使深浅色切换能驱动整页重建
      Text(this.themeVersion.toString())
        .fontSize(0)
        .width(0)
        .height(0)
      NavBar({ title: this.currentTrack !== null ? this.currentTrack.title : '播放' })

      if (this.currentTrack === null) {
        LoadingView({ message: '暂无播放内容' })
          .layoutWeight(1)
      } else {
        Column() {
          if (this.showLyric) {
            this.buildLyricPanel()
          } else {
            this.buildDisc()
          }
          this.buildSpectrum()
        }
        .layoutWeight(1)
        .width('100%')
        .justifyContent(FlexAlign.Center)
        // 下拉收起只挂在「唱片区」：底部控制区含有 Slider，
        // 若把手势挂在整页上，拖动进度条时会被误判为下拉而返回。
        .onTouch((event: TouchEvent) => this.handlePageTouch(event))

        this.buildControls()
      }
    }
    .width('100%')
    .height('100%')
    .translate({ y: this.pageDragOffset })
    .linearGradient({
      angle: 180,
      colors: [[ThemeUtil.getColor('background'), 0], [ThemeUtil.hexToRgba(ThemeUtil.getColor('primary'), 0.10), 1]]
    })
    .bindSheet($$this.showSimilar, this.similarSheet(), {
      height: 420,
      showClose: false,
      dragBar: true,
      backgroundColor: ThemeUtil.getColor('surface')
    })
  }

  @Builder
  private buildDisc() {
    Column() {
      Stack({ alignContent: Alignment.Center }) {
        Circle()
          .width(238)
          .height(238)
          .fill(ThemeUtil.getColor('surface'))
          .shadow(ThemeUtil.elevation(3))
        Circle()
          .width(206)
          .height(206)
          .fill(ThemeUtil.hexToRgba(ThemeUtil.getColor('textPrimary'), 0.06))
        Image(SafeUtil.image(this.currentTrack !== null ? this.currentTrack.cover : null, $r('app.media.default_cover')))
          .width(160)
          .height(160)
          .borderRadius(ThemeUtil.getBorderRadius('full'))
          .objectFit(ImageFit.Cover)
          .backgroundColor(ThemeUtil.getColor('surfaceVariant'))
      }
      .width(238)
      .height(238)
      .rotate({ angle: this.rotateAngle })
      .animation({ duration: Motion.PULSE, curve: Curve.Linear })

      Text(this.currentTrack !== null ? this.currentTrack.title : '')
        .fontSize(ThemeUtil.getFontSize('xl'))
        .fontWeight(FontWeight.Bold)
        .fontColor(ThemeUtil.getColor('textPrimary'))
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .margin({ top: ThemeUtil.getSpacing('xl') })

      Text(this.currentTrack !== null ? this.currentTrack.artist : '')
        .fontSize(ThemeUtil.getFontSize('sm'))
        .fontColor(ThemeUtil.getColor('textSecondary'))
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .margin({ top: 6 })

      // 播放热度（契约 §4.1 的 playCount）；契约 §8 说数据稀疏，0 次不显示
      if (this.heatText().length > 0) {
        Text(this.heatText())
          .fontSize(ThemeUtil.getFontSize('xs'))
          .fontColor(ThemeUtil.getColor('primary'))
          .margin({ top: 6 })
      }

      if (this.currentTrack !== null && SafeUtil.hasText(this.currentTrack.album)) {
        Text(SafeUtil.text(this.currentTrack.album))
          .fontSize(ThemeUtil.getFontSize('xs'))
          .fontColor(ThemeUtil.getColor('textHint'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .margin({ top: 4 })
      }

      // 切换提示：点击唱片切换到歌词
      Row({ space: 4 }) {
        SymbolGlyph($r('sys.symbol.text_alignleft'))
          .fontSize(13)
          .fontColor([ThemeUtil.getColor('primary')])
        Text('歌词')
          .fontSize(ThemeUtil.getFontSize('xs'))
          .fontColor(ThemeUtil.getColor('primary'))
      }
      .padding({ left: ThemeUtil.getSpacing('md'), right: ThemeUtil.getSpacing('md'), top: 6, bottom: 6 })
      .backgroundColor(ThemeUtil.hexToRgba(ThemeUtil.getColor('primary'), 0.10))
      .borderRadius(ThemeUtil.getBorderRadius('full'))
      .margin({ top: ThemeUtil.getSpacing('md') })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Center)
    .onClick(() => this.handleDiscTap())
    .gesture(LongPressGesture().onAction(() => this.saveCover()))
    .clickEffect({ level: ClickEffectLevel.LIGHT })
    .transition(TransitionEffect.OPACITY.animation({ duration: Motion.FAST, curve: Curve.EaseIn }))
  }

  /**
   * 歌词面板
   * - 有同步歌词：当前行 primary 高亮并居中，其余行 textSecondary
   * - 无时间轴：按纯文本滚动，不加高亮
   * - 无歌词 / 解析为空：提示「这首歌暂无歌词」
   */
  @Builder
  private buildLyricPanel() {
    Column() {
      // 顶部标题行：与唱片区高度对齐，并提供返回唱片的入口
      Row() {
        Text('歌词')
          .fontSize(ThemeUtil.getFontSize('md'))
          .fontWeight(FontWeight.Bold)
          .fontColor(ThemeUtil.getColor('textPrimary'))
        Blank()
        Row({ space: 4 }) {
          Image($r('app.media.share'))
            .width(14)
            .height(14)
            .opacity(0.7)
          Text('分享歌词')
            .fontSize(ThemeUtil.getFontSize('xs'))
            .fontColor(ThemeUtil.getColor('textSecondary'))
        }
        .padding({ left: ThemeUtil.getSpacing('sm'), right: ThemeUtil.getSpacing('sm') })
        .onClick(() => this.shareLyric())
        .clickEffect({ level: ClickEffectLevel.LIGHT })

        Row({ space: 4 }) {
          SymbolGlyph($r('sys.symbol.music_note_list'))
            .fontSize(13)
            .fontColor([ThemeUtil.getColor('textSecondary')])
          Text('唱片')
            .fontSize(ThemeUtil.getFontSize('xs'))
            .fontColor(ThemeUtil.getColor('textSecondary'))
        }
        .margin({ left: ThemeUtil.getSpacing('sm') })
        .onClick(() => this.toggleLyricView())
        .clickEffect({ level: ClickEffectLevel.LIGHT })
      }
      .width('100%')
      .padding({ left: ThemeUtil.getSpacing('lg'), right: ThemeUtil.getSpacing('lg'), bottom: ThemeUtil.getSpacing('sm') })

      if (this.lyricLines.length === 0) {
        Column() {
          Text(this.lyricLoading ? '歌词加载中…' : '这首歌暂无歌词')
            .fontSize(ThemeUtil.getFontSize('sm'))
            .fontColor(ThemeUtil.getColor('textHint'))
        }
        .layoutWeight(1)
        .width('100%')
        .justifyContent(FlexAlign.Center)
      } else {
        List({ scroller: this.lyricScroller }) {
          // 首尾留白：保证第一句与最后一句也能滚动到居中位置
          ListItem() {
            Row().height(this.lyricPaddingHeight())
          }
          ForEach(this.lyricLines, (line: LrcLine, index: number) => {
            ListItem() {
              Text(line.text.length > 0 ? line.text : '♪')
                .fontSize(this.lyricSynced && index === this.currentLyricIndex
                  ? ThemeUtil.getFontSize('md') : ThemeUtil.getFontSize('sm'))
                .fontWeight(this.lyricSynced && index === this.currentLyricIndex
                  ? FontWeight.Medium : FontWeight.Normal)
                .fontColor(this.lyricSynced && index === this.currentLyricIndex
                  ? ThemeUtil.getColor('primary') : ThemeUtil.getColor('textSecondary'))
                .opacity(this.lyricSynced && index === this.currentLyricIndex ? 1 : 0.72)
                .textAlign(TextAlign.Center)
                .width('100%')
                .padding({ top: ThemeUtil.getSpacing('sm'), bottom: ThemeUtil.getSpacing('sm') })
                .animation({ duration: Motion.FAST, curve: Curve.EaseOut })
            }
          }, (line: LrcLine, index: number) => index.toString())
          ListItem() {
            Row().height(this.lyricPaddingHeight())
          }
        }
        .layoutWeight(1)
        .width('100%')
        .scrollBar(BarState.Off)
        .cachedCount(8)
      }
    }
    .width('100%')
    .layoutWeight(1)
    .transition(TransitionEffect.OPACITY.animation({ duration: Motion.FAST, curve: Curve.EaseOut }))
  }

  /** 歌词列表上下留白高度：约为可视区一半，用于首尾居中 */
  private lyricPaddingHeight(): number {
    return 120;
  }

  @Builder
  private buildSpectrum() {
    Row({ space: 3 }) {
      ForEach([0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23],
        (index: number) => {
          Column()
            .width(4)
            .height(this.barHeightOf(index, 24))
            .borderRadius(2)
            .backgroundColor(ThemeUtil.getColor('primary'))
            .opacity(0.35 + 0.55 * (1 - Math.abs(index - 11.5) / 11.5))
            // 动画时长对齐数据帧长（契约 §7 的 frameMs=50），不是原来的 Motion.PULSE(90)：
            // 90ms 的隐式动画与 ~16ms 的逐帧高度变化互相打断，反而更抖；
            // 50ms 相当于只补上帧间的空隙，不做二次低通滤波。
            .animation({ duration: PlayDetailPage.SPECTRUM_BAR_ANIM_MS, curve: Curve.Linear })
        }, (index: number) => index.toString())
    }
    .width('100%')
    .height(60)
    .alignItems(VerticalAlign.Bottom)
    .justifyContent(FlexAlign.Center)
    .margin({ top: ThemeUtil.getSpacing('xl') })
  }

  /**
   * 频谱柱高。
   *
   * 有真实频谱数据时按当前播放位置取帧（契约 §7）；否则回退到模拟动画。
   * UI 上不做区分 —— 契约明确要求「无频谱时回退模拟，不要显示空白」。
   */
  private barHeightOf(index: number, total: number): number {
    const data: SpectrumData | null = this.spectrum;
    if (data === null) {
      return this.barHeight(index, total);
    }
    // ⚠ 用**本地时钟**取帧，不用 this.progress ——
    // 后者挂在 timeUpdate 上（约 4Hz），而频谱是 20Hz、渲染是 60fps，
    // 用 4Hz 的位置取帧会丢掉 4/5 的数据，插值也无从谈起（位置本身就是跳的）。
    const bands: number[] = SpectrumUtil.bandsAtInterpolated(data, this.nowMs());
    if (index >= bands.length) {
      return 4;
    }
    // 0..255 → 4..54（与模拟动画的高度区间保持一致，切换时不会跳变）
    return Math.max(4, 4 + (bands[index] / 255) * 50);
  }

  @Builder
  private buildControls() {
    Column() {
      Row() {
        Text(FormatUtil.formatTime(this.dragging ? this.dragValue : this.progress))
          .fontSize(ThemeUtil.getFontSize('xs'))
          .fontColor(ThemeUtil.getColor('textHint'))
          .width(40)
        Slider({
          value: this.dragging ? this.dragValue : this.progress,
          min: 0,
          max: this.duration > 0 ? this.duration : 1,
          step: 1
        })
          .layoutWeight(1)
          .selectedColor(ThemeUtil.getColor('primary'))
          .blockColor(ThemeUtil.getColor('primary'))
          .trackColor(ThemeUtil.hexToRgba(ThemeUtil.getColor('primary'), 0.20))
          .trackThickness(3)
          .onChange((value: number, mode: SliderChangeMode) => {
            if (mode === SliderChangeMode.Begin || mode === SliderChangeMode.Moving) {
              this.dragging = true;
              this.dragValue = value;
            } else if (mode === SliderChangeMode.End || mode === SliderChangeMode.Click) {
              this.dragging = false;
              this.progress = value;
              this.audioManager.seekTo(value);
              // 拖完立刻对表：频谱/歌词要马上跟到新位置，不用等下一次 timeUpdate
              this.syncClock(value, this.audioManager.isPlaying());
            }
          })
        Text(FormatUtil.formatTime(this.duration))
          .fontSize(ThemeUtil.getFontSize('xs'))
          .fontColor(ThemeUtil.getColor('textHint'))
          .width(40)
          .textAlign(TextAlign.End)
      }
      .width('100%')
      .padding({ left: ThemeUtil.getSpacing('lg'), right: ThemeUtil.getSpacing('lg') })

      Row() {
        SymbolGlyph(this.modeIcon())
          .fontSize(24)
          .fontColor([ThemeUtil.getColor('textSecondary')])
          .padding(8)
          .onClick(() => this.audioManager.setPlayMode(AudioManager.nextMode(this.playMode)))
          .clickEffect({ level: ClickEffectLevel.LIGHT })

        Blank()

        SymbolGlyph($r('sys.symbol.backward_fill'))
          .fontSize(34)
          .fontColor([ThemeUtil.getColor('textPrimary')])
          .padding(8)
          .onClick(() => this.audioManager.previous())
          .clickEffect({ level: ClickEffectLevel.LIGHT })

        SymbolGlyph(this.isPlaying ? $r('sys.symbol.pause_circle_fill') : $r('sys.symbol.play_circle_fill'))
          .fontSize(64)
          .fontColor([ThemeUtil.getColor('primary')])
          .margin({ left: ThemeUtil.getSpacing('lg'), right: ThemeUtil.getSpacing('lg') })
          .onClick(() => this.audioManager.togglePlayPause())
          .clickEffect({ level: ClickEffectLevel.LIGHT })

        SymbolGlyph($r('sys.symbol.fast_forward'))
          .fontSize(34)
          .fontColor([ThemeUtil.getColor('textPrimary')])
          .padding(8)
          .onClick(() => this.audioManager.next())
          .clickEffect({ level: ClickEffectLevel.LIGHT })

        Blank()

        SymbolGlyph(this.likeStatus === 1 ? $r('sys.symbol.heart_fill') : $r('sys.symbol.heart'))
          .fontSize(24)
          .fontColor([this.likeStatus === 1 ? ThemeUtil.getColor('accent') : ThemeUtil.getColor('textSecondary')])
          .padding(8)
          .onClick(() => this.toggleLike())
          .clickEffect({ level: ClickEffectLevel.LIGHT })
      }
      .width('100%')
      .padding({ left: ThemeUtil.getSpacing('md'), right: ThemeUtil.getSpacing('md') })
      .margin({ top: ThemeUtil.getSpacing('md') })

      Row({ space: ThemeUtil.getSpacing('lg') }) {
        Row({ space: 5 }) {
          Image($r('app.media.comment'))
            .width(15)
            .height(15)
          Text('查看评论')
            .fontSize(ThemeUtil.getFontSize('sm'))
            .fontColor(ThemeUtil.getColor('textSecondary'))
        }
        .padding(ThemeUtil.getSpacing('sm'))
        .onClick(() => {
          if (this.currentTrack !== null) {
            NavUtil.push('pages/PlayDetail/SongCommentPage', { songId: Number(this.currentTrack.id) });
          }
        })
        .clickEffect({ level: ClickEffectLevel.LIGHT })

        // 系统分享（㉔）：拉起系统分享面板
        Row({ space: 5 }) {
          Image($r('app.media.share'))
            .width(15)
            .height(15)
          Text('分享')
            .fontSize(ThemeUtil.getFontSize('sm'))
            .fontColor(ThemeUtil.getColor('textSecondary'))
        }
        .padding(ThemeUtil.getSpacing('sm'))
        .onClick(() => this.shareSong())
        .clickEffect({ level: ClickEffectLevel.LIGHT })

        // 相似推荐入口：有数据才显示，避免空入口点了没反应
        if (this.similarSongs.length > 0) {
          Row({ space: 5 }) {
            SymbolGlyph($r('sys.symbol.music_note_list'))
              .fontSize(15)
              .fontColor([ThemeUtil.getColor('textSecondary')])
            Text('相似推荐')
              .fontSize(ThemeUtil.getFontSize('sm'))
              .fontColor(ThemeUtil.getColor('textSecondary'))
          }
          .padding(ThemeUtil.getSpacing('sm'))
          .onClick(() => {
            this.showSimilar = true;
          })
          .clickEffect({ level: ClickEffectLevel.LIGHT })
        }
      }
      .width('100%')
      .justifyContent(FlexAlign.Center)
      .margin({ top: ThemeUtil.getSpacing('sm'), bottom: ThemeUtil.getSpacing('lg') })
    }
    .width('100%')
    .padding({ top: ThemeUtil.getSpacing('md') })
  }

  /**
   * 相似推荐抽屉（契约 §3.7）。
   * 用底部抽屉而不是往页面里塞列表：播放页的主体是唱片与歌词，
   * 新增区块会挤压它们的居中布局。
   */
  @Builder
  private similarSheet() {
    Column() {
      Row() {
        Column() {
          Text('相似推荐')
            .fontSize(ThemeUtil.getFontSize('md'))
            .fontWeight(FontWeight.Bold)
            .fontColor(ThemeUtil.getColor('textPrimary'))
          Text('根据风格推荐 ' + this.similarSongs.length.toString() + ' 首')
            .fontSize(ThemeUtil.getFontSize('xs'))
            .fontColor(ThemeUtil.getColor('textHint'))
            .margin({ top: 2 })
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Image($r('app.media.close'))
          .width(20)
          .height(20)
          .padding(ThemeUtil.getSpacing('sm'))
          .onClick(() => {
            this.showSimilar = false;
          })
          .clickEffect({ level: ClickEffectLevel.LIGHT })
      }
      .width('100%')
      .padding({ left: ThemeUtil.getSpacing('lg'), right: ThemeUtil.getSpacing('sm'), top: ThemeUtil.getSpacing('md') })

      List() {
        ForEach(this.similarSongs, (song: Song, index: number) => {
          ListItem() {
            Row() {
              Image(SafeUtil.image(song.coverUrl, $r('app.media.default_cover')))
                .width(44)
                .height(44)
                .borderRadius(ThemeUtil.getBorderRadius('sm'))
                .objectFit(ImageFit.Cover)
                .backgroundColor(ThemeUtil.getColor('surfaceVariant'))
              Column() {
                Text(song.songName)
                  .fontSize(ThemeUtil.getFontSize('sm'))
                  .fontColor(ThemeUtil.getColor('textPrimary'))
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                Text(song.artistName)
                  .fontSize(ThemeUtil.getFontSize('xs'))
                  .fontColor(ThemeUtil.getColor('textHint'))
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .margin({ top: 2 })
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)
              .margin({ left: ThemeUtil.getSpacing('sm') })
            }
            .width('100%')
            .height(60)
            .padding({ left: ThemeUtil.getSpacing('md'), right: ThemeUtil.getSpacing('md') })
            .onClick(() => {
              this.playSimilar(song, index);
              this.showSimilar = false;
            })
            .clickEffect({ level: ClickEffectLevel.LIGHT })
          }
        }, (song: Song) => song.songId.toString())
      }
      .layoutWeight(1)
      .scrollBar(BarState.Off)
      .divider({ strokeWidth: 1, color: ThemeUtil.getColor('divider') })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(ThemeUtil.getColor('surface'))
  }
}
