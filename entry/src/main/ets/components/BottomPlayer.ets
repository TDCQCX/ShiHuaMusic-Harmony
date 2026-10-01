/**
 * 全局迷你播放器
 *
 * 常驻底部，悬于导航栏之上（主界面）或页面底部（二级页面）。
 * - 展开态：进度条 + 歌曲信息 + 播放控制 + 播放列表
 * - 收起态：圆形唱片 + 进度环，上滑收起 / 下滑恢复
 * - 手势只在播放器自身区域响应，避免干扰页面滚动
 */
import { ThemeUtil, Motion, Layout } from '../utils/ThemeUtil';
import { SafeUtil } from '../utils/SafeUtil';
import { NavUtil } from '../utils/NavUtil';
import { ApiService } from '../api/ApiService';
import { AudioManager } from '../utils/AudioManager';
import { GlobalDataManager } from '../utils/GlobalDataManager';
import { FormatUtil } from '../utils/FormatUtil';
import { PlayMode, TrackModel } from '../types/common';

@Component
export struct BottomPlayer {
  @StorageLink('themeVersion') themeVersion: number = 0;
  @State currentTrack: TrackModel | null = null;
  @State isPlaying: boolean = false;
  @State progress: number = 0;
  @State duration: number = 0;
  @State likeStatus: number = 0;
  @State collapsed: boolean = false;
  @State showPlaylist: boolean = false;
  @State rotateAngle: number = 0;
  @State trackList: TrackModel[] = [];
  @State currentIndex: number = -1;
  @State playMode: PlayMode = PlayMode.ORDER;
  /** 播放队列正在滚动/拖动排序（用于提示文案切换） */
  @State reordering: boolean = false;

  private audioManager: AudioManager = AudioManager.getInstance();
  private globalData: GlobalDataManager = GlobalDataManager.getInstance();
  private rotateTimer: number = -1;
  private touchStartY: number = -1;

  private playListener: (isPlaying: boolean) => void = (isPlaying: boolean) => {
    this.isPlaying = isPlaying;
    if (isPlaying) {
      this.startRotate();
    } else {
      this.stopRotate();
    }
  };

  private progressListener: (currentTime: number, duration: number) => void = (currentTime: number, duration: number) => {
    this.progress = currentTime;
    this.duration = duration;
  };

  private trackListener: (track: TrackModel, index: number) => void = (track: TrackModel, index: number) => {
    this.currentTrack = track;
    this.likeStatus = track.likeStatus;
    this.currentIndex = index;
  };

  private trackListListener: (tracks: TrackModel[], index: number) => void = (tracks: TrackModel[], index: number) => {
    this.trackList = tracks.slice();
    this.currentIndex = index;
  };

  private playModeListener: (mode: PlayMode) => void = (mode: PlayMode) => {
    this.playMode = mode;
  };

  aboutToAppear(): void {
    this.audioManager.onPlay(this.playListener);
    this.audioManager.onProgress(this.progressListener);
    this.audioManager.onTrackChange(this.trackListener);
    this.audioManager.onTrackList(this.trackListListener);
    this.audioManager.onPlayMode(this.playModeListener);
    this.syncFromPlayer();
  }

  aboutToDisappear(): void {
    this.audioManager.offPlay(this.playListener);
    this.audioManager.offProgress(this.progressListener);
    this.audioManager.offTrackChange(this.trackListener);
    this.audioManager.offTrackList(this.trackListListener);
    this.audioManager.offPlayMode(this.playModeListener);
    this.stopRotate();
  }

  private syncFromPlayer(): void {
    const track: TrackModel | null = this.audioManager.getCurrentTrack();
    if (track !== null) {
      this.currentTrack = track;
      this.likeStatus = track.likeStatus;
    }
    this.trackList = this.audioManager.getTrackList().slice();
    this.currentIndex = this.audioManager.getCurrentIndex();
    this.progress = this.audioManager.getCurrentTime();
    this.duration = this.audioManager.getDuration();
    this.isPlaying = this.audioManager.isPlaying();
    this.playMode = this.audioManager.getPlayMode();
    if (this.isPlaying) {
      this.startRotate();
    }
  }

  private startRotate(): void {
    if (this.rotateTimer !== -1) {
      return;
    }
    this.rotateTimer = setInterval(() => {
      this.rotateAngle = (this.rotateAngle + 0.6) % 360;
    }, 40);
  }

  private stopRotate(): void {
    if (this.rotateTimer !== -1) {
      clearInterval(this.rotateTimer);
      this.rotateTimer = -1;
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
      console.error('收藏操作失败: ' + JSON.stringify(error));
    }
  }

  private onSliderChange(value: number, mode: SliderChangeMode): void {
    if (mode === SliderChangeMode.Moving || mode === SliderChangeMode.Begin) {
      this.progress = value;
    } else if (mode === SliderChangeMode.End || mode === SliderChangeMode.Click) {
      this.audioManager.seekTo(value);
    }
  }

  private handleTouch(event: TouchEvent): void {
    if (event.type === TouchType.Down) {
      this.touchStartY = event.touches[0].y;
    } else if (event.type === TouchType.Move && this.touchStartY >= 0) {
      const dy: number = event.touches[0].y - this.touchStartY;
      if (this.collapsed && dy > 40) {
        this.collapsed = false;
        this.touchStartY = -1;
      } else if (!this.collapsed && dy < -40) {
        this.collapsed = true;
        this.touchStartY = -1;
      }
    } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
      this.touchStartY = -1;
    }
  }

  /** 当前循环模式对应的系统图标 */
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

  private progressRatio(): number {
    return this.duration > 0 ? Math.min(1, this.progress / this.duration) : 0;
  }

  @Builder
  private collapsedPlayer() {
    Stack({ alignContent: Alignment.Center }) {
      Progress({ value: this.progressRatio() * 100, total: 100, type: ProgressType.Ring })
        .width(64)
        .height(64)
        .color(ThemeUtil.getColor('primary'))
        .backgroundColor(ThemeUtil.hexToRgba(ThemeUtil.getColor('primary'), 0.18))
        .style({ strokeWidth: 3 })
      Image(SafeUtil.image(this.currentTrack !== null ? this.currentTrack.cover : null, $r('app.media.default_cover')))
        .width(50)
        .height(50)
        .borderRadius(ThemeUtil.getBorderRadius('full'))
        .objectFit(ImageFit.Cover)
        .rotate({ angle: this.rotateAngle })
        .animation({ duration: Motion.PULSE, curve: Curve.Linear })
    }
    .width(64)
    .height(64)
    .onClick(() => {
      this.collapsed = false;
    })
    .clickEffect({ level: ClickEffectLevel.LIGHT })
    .transition(TransitionEffect.OPACITY.animation({ duration: Motion.FAST, curve: Curve.EaseOut }))
  }

  @Builder
  private progressBar() {
    Row() {
      Text(FormatUtil.formatTime(this.progress))
        .fontSize(ThemeUtil.getFontSize('xs'))
        .fontColor(ThemeUtil.getColor('textHint'))
        .width(38)
      Slider({ value: this.progress, min: 0, max: this.duration > 0 ? this.duration : 1, step: 1 })
        .layoutWeight(1)
        .selectedColor(ThemeUtil.getColor('primary'))
        .blockColor(ThemeUtil.getColor('primary'))
        .trackColor(ThemeUtil.hexToRgba(ThemeUtil.getColor('primary'), 0.20))
        .trackThickness(3)
        .onChange((value: number, mode: SliderChangeMode) => this.onSliderChange(value, mode))
      Text(FormatUtil.formatTime(this.duration))
        .fontSize(ThemeUtil.getFontSize('xs'))
        .fontColor(ThemeUtil.getColor('textHint'))
        .width(38)
        .textAlign(TextAlign.End)
    }
    .width('100%')
    .padding({ left: ThemeUtil.getSpacing('sm'), right: ThemeUtil.getSpacing('sm'), top: 4 })
  }

  @Builder
  private expandedPlayer() {
    Column() {
      if (this.currentTrack !== null) {
        this.progressBar()
      }

      Row() {
        Row({ space: ThemeUtil.getSpacing('sm') }) {
          Image(SafeUtil.image(this.currentTrack !== null ? this.currentTrack.cover : null, $r('app.media.default_cover')))
            .width(42)
            .height(42)
            .borderRadius(ThemeUtil.getBorderRadius('md'))
            .objectFit(ImageFit.Cover)
            .backgroundColor(ThemeUtil.getColor('surfaceVariant'))

          Column() {
            Text(this.currentTrack !== null ? this.currentTrack.title : '暂无播放')
              .fontSize(ThemeUtil.getFontSize('sm'))
              .fontWeight(FontWeight.Medium)
              .fontColor(ThemeUtil.getColor('textPrimary'))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            Text(this.currentTrack !== null ? this.currentTrack.artist : '选择一首歌开始')
              .fontSize(ThemeUtil.getFontSize('xs'))
              .fontColor(ThemeUtil.getColor('textHint'))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .margin({ top: 2 })
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)
        }
        .layoutWeight(1)
        .onClick(() => {
          if (this.currentTrack !== null) {
            NavUtil.push('pages/PlayDetail/PlayDetailPage');
          }
        })
        .clickEffect({ level: ClickEffectLevel.LIGHT })

        if (this.currentTrack !== null) {
          Row({ space: 2 }) {
            SymbolGlyph($r('sys.symbol.backward_fill'))
              .fontSize(22)
              .fontColor([ThemeUtil.getColor('textPrimary')])
              .padding(6)
              .onClick(() => this.audioManager.previous())

            SymbolGlyph(this.isPlaying ? $r('sys.symbol.pause_circle_fill') : $r('sys.symbol.play_circle_fill'))
              .fontSize(36)
              .fontColor([ThemeUtil.getColor('primary')])
              .onClick(() => this.audioManager.togglePlayPause())

            SymbolGlyph($r('sys.symbol.fast_forward'))
              .fontSize(22)
              .fontColor([ThemeUtil.getColor('textPrimary')])
              .padding(6)
              .onClick(() => this.audioManager.next())

            SymbolGlyph(this.likeStatus === 1 ? $r('sys.symbol.heart_fill') : $r('sys.symbol.heart'))
              .fontSize(20)
              .fontColor([this.likeStatus === 1
                ? ThemeUtil.getColor('accent') : ThemeUtil.getColor('textSecondary')])
              .padding(6)
              .onClick(() => this.toggleLike())

            SymbolGlyph(this.modeIcon())
              .fontSize(20)
              .fontColor([ThemeUtil.getColor('primary')])
              .padding(6)
              .onClick(() => {
                this.audioManager.setPlayMode(AudioManager.nextMode(this.playMode));
              })

            SymbolGlyph($r('sys.symbol.music_note_list'))
              .fontSize(20)
              .fontColor([ThemeUtil.getColor('textSecondary')])
              .padding(6)
              .onClick(() => {
                this.showPlaylist = true;
              })
          }
        }
      }
      .width('100%')
      .height(Layout.PLAYER_HEIGHT)
      .padding({ left: ThemeUtil.getSpacing('md'), right: ThemeUtil.getSpacing('sm') })
    }
    .width('100%')
  }

  @Builder
  private playlistSheet() {
    Column() {
      Row() {
        Column() {
          Text('播放列表')
            .fontSize(ThemeUtil.getFontSize('md'))
            .fontWeight(FontWeight.Bold)
            .fontColor(ThemeUtil.getColor('textPrimary'))
          Text(this.trackList.length.toString() + ' 首')
            .fontSize(ThemeUtil.getFontSize('xs'))
            .fontColor(ThemeUtil.getColor('textHint'))
            .margin({ top: 2 })
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Text('清空')
          .fontSize(ThemeUtil.getFontSize('sm'))
          .fontColor(ThemeUtil.getColor('error'))
          .padding(ThemeUtil.getSpacing('sm'))
          .onClick(() => {
            this.audioManager.clearTrackList();
            this.showPlaylist = false;
          })
          .clickEffect({ level: ClickEffectLevel.LIGHT })

        Image($r('app.media.close'))
          .width(20)
          .height(20)
          .padding(ThemeUtil.getSpacing('sm'))
          .onClick(() => {
            this.showPlaylist = false;
          })
          .clickEffect({ level: ClickEffectLevel.LIGHT })
      }
      .width('100%')
      .padding({ left: ThemeUtil.getSpacing('lg'), right: ThemeUtil.getSpacing('sm'), top: ThemeUtil.getSpacing('md') })

      if (this.trackList.length === 0) {
        Column() {
          Text('播放列表为空')
            .fontSize(ThemeUtil.getFontSize('sm'))
            .fontColor(ThemeUtil.getColor('textHint'))
        }
        .layoutWeight(1)
        .width('100%')
        .justifyContent(FlexAlign.Center)
      } else {
        if (this.trackList.length > 1) {
          Text(this.reordering ? '拖动排序中，松手后可继续滑动' : '长按列表项可拖动调整顺序')
            .fontSize(ThemeUtil.getFontSize('xs'))
            .fontColor(ThemeUtil.getColor('textHint'))
            .width('100%')
            .padding({ left: ThemeUtil.getSpacing('lg'), bottom: ThemeUtil.getSpacing('sm') })
        }
        List() {
          ForEach(this.trackList, (track: TrackModel, index: number) => {
            ListItem() {
              Row() {
                Text((index + 1).toString())
                  .fontSize(ThemeUtil.getFontSize('xs'))
                  .fontColor(index === this.currentIndex
                    ? ThemeUtil.getColor('primary') : ThemeUtil.getColor('textHint'))
                  .width(28)
                  .textAlign(TextAlign.Center)

                Image(SafeUtil.image(track.cover, $r('app.media.default_cover')))
                  .width(40)
                  .height(40)
                  .borderRadius(ThemeUtil.getBorderRadius('sm'))
                  .objectFit(ImageFit.Cover)
                  .backgroundColor(ThemeUtil.getColor('surfaceVariant'))
                  .margin({ left: 4 })

                Column() {
                  Text(track.title)
                    .fontSize(ThemeUtil.getFontSize('sm'))
                    .fontColor(index === this.currentIndex
                      ? ThemeUtil.getColor('primary') : ThemeUtil.getColor('textPrimary'))
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                  Text(track.artist)
                    .fontSize(ThemeUtil.getFontSize('xs'))
                    .fontColor(ThemeUtil.getColor('textHint'))
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .margin({ top: 2 })
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)
                .margin({ left: ThemeUtil.getSpacing('sm') })

                SymbolGlyph($r('sys.symbol.line_3_horizontal'))
                  .fontSize(16)
                  .fontColor([ThemeUtil.getColor('textHint')])
                  .opacity(0.6)
                  .padding(6)

                Image($r('app.media.close'))
                  .width(16)
                  .height(16)
                  .opacity(0.55)
                  .padding(6)
                  .onClick(() => {
                    this.audioManager.deleteTrack(track.id);
                  })
              }
              .width('100%')
              .height(60)
              .padding({ left: ThemeUtil.getSpacing('md'), right: ThemeUtil.getSpacing('md') })
              .onClick(() => this.audioManager.play(index))
              .clickEffect({ level: ClickEffectLevel.LIGHT })
            }
          }, (track: TrackModel) => track.id)
          // 长按可拖动排序：onMove 只负责把 from/to 交给内核，
          // 队列与下标由 AudioManager.moveTrack 统一维护（播放中的曲目会跟随移动）
          .onMove((from: number, to: number) => {
            this.audioManager.moveTrack(from, to);
          })
        }
        .layoutWeight(1)
        .scrollBar(BarState.Off)
        .divider({ strokeWidth: 1, color: ThemeUtil.getColor('divider') })
        .onScrollStart(() => {
          this.reordering = true;
        })
        .onScrollStop(() => {
          this.reordering = false;
        })
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(ThemeUtil.getColor('surface'))
  }

  build() {
    Stack({ alignContent: Alignment.BottomEnd }) {
      if (this.collapsed && this.currentTrack !== null) {
        this.collapsedPlayer()
      } else {
        Column() {
          this.expandedPlayer()
        }
        .width('100%')
        .backgroundColor(ThemeUtil.getColor('surface'))
        .borderRadius(ThemeUtil.getBorderRadius('lg'))
        .shadow(ThemeUtil.elevation(2))
        .transition(TransitionEffect.OPACITY.animation({ duration: Motion.FAST, curve: Curve.EaseOut }))
      }
    }
    .width(this.collapsed && this.currentTrack !== null ? 64 : '100%')
    .height(this.collapsed && this.currentTrack !== null ? 64 : 'auto')
    .animation({ duration: Motion.NORMAL, curve: Curve.EaseInOut })
    .onTouch((event: TouchEvent) => this.handleTouch(event))
    .bindSheet($$this.showPlaylist, this.playlistSheet(), {
      height: 440,
      showClose: false,
      dragBar: true,
      backgroundColor: ThemeUtil.getColor('surface')
    })
  }
}
