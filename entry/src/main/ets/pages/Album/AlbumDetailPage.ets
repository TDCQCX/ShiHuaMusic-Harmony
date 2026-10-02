/**
 * 专辑详情（契约 §3.2）
 *
 * ⚠ 契约 §8 数据现实：
 * - 专辑名可能带**未闭合括号**（`Red Pill Blues (Deluxe`）→ 原样展示，不要清洗；
 * - `introduction` **全部为 null**（迁移时原表没有该字段）→ 隐藏该区块，绝不显示 "null"。
 */
import { ThemeUtil, Layout, Motion } from '../../utils/ThemeUtil';
import { SafeUtil } from '../../utils/SafeUtil';
import { NavUtil } from '../../utils/NavUtil';
import { ApiService } from '../../api/ApiService';
import { AudioManager } from '../../utils/AudioManager';
import { GlobalDataManager } from '../../utils/GlobalDataManager';
import { TrackMapper } from '../../utils/TrackMapper';
import { SongUtil } from '../../utils/SongUtil';
import { AlbumDetail, NavParams, Song, TrackModel } from '../../types/common';
import { SongRow } from '../../components/SongRow';
import { NavBar } from '../../components/common/NavBar';
import { BottomPlayer } from '../../components/BottomPlayer';
import { LoadingView } from '../../components/common/LoadingView';
import { EmptyView } from '../../components/common/EmptyView';
import { ErrorView } from '../../components/common/ErrorView';

@Entry
@Component
struct AlbumDetailPage {
  /**
   * 订阅全局主题版本：系统深浅色变化或用户切换主题时，
   * 页面颜色 token 需要重新计算并重建 UI。
   */
  @StorageLink('themeVersion') themeVersion: number = 0;
  @State album: AlbumDetail | null = null;
  @State isLoading: boolean = true;
  @State errorMessage: string = '';
  @State currentTrackId: string = '';

  private albumId: number = 0;
  private audioManager: AudioManager = AudioManager.getInstance();
  private globalData: GlobalDataManager = GlobalDataManager.getInstance();

  private trackListener: (track: TrackModel, index: number) => void = (track: TrackModel) => {
    this.currentTrackId = track.id;
  };

  aboutToAppear(): void {
    const params = NavUtil.getParams() as NavParams;
    if (params !== null && params !== undefined && params.albumId !== undefined) {
      this.albumId = params.albumId;
    }
    this.audioManager.onTrackChange(this.trackListener);
    const current: TrackModel | null = this.audioManager.getCurrentTrack();
    if (current !== null) {
      this.currentTrackId = current.id;
    }
    this.load();
  }

  aboutToDisappear(): void {
    this.audioManager.offTrackChange(this.trackListener);
  }

  private async load(): Promise<void> {
    this.isLoading = this.album === null;
    this.errorMessage = '';
    try {
      const result = await ApiService.getAlbumDetail(this.albumId);
      if (result.code === 0 && result.data) {
        this.album = result.data;
      } else {
        // 契约 §1：不存在时是 HTTP 200 + code:1 + "xxxNOT_FOUND"，用 message 提示
        this.errorMessage = SafeUtil.hasText(result.message) ? SafeUtil.text(result.message) : '专辑不存在';
      }
    } catch (error) {
      this.errorMessage = (error as Error).message;
      console.error('加载专辑详情失败: ' + JSON.stringify(error));
    } finally {
      this.isLoading = false;
    }
  }

  private songs(): Song[] {
    const album: AlbumDetail | null = this.album;
    if (album === null || album.songs === null || album.songs === undefined) {
      return [];
    }
    return album.songs;
  }

  private play(song: Song, index: number): void {
    const tracks: TrackModel[] = TrackMapper.fromSongs(this.songs());
    this.audioManager.setTrackList(tracks, index);
    this.audioManager.play(index);
    if (index >= 0 && index < tracks.length) {
      this.globalData.addRecentPlay(tracks[index]);
    }
  }

  /** 播放全部：从第一首开始 */
  private playAll(): void {
    if (this.songs().length === 0) {
      return;
    }
    this.play(this.songs()[0], 0);
  }

  private async toggleLike(song: Song): Promise<void> {
    if (!this.globalData.getIsLoggedIn()) {
      NavUtil.push('pages/Login/LoginPage');
      return;
    }
    const album: AlbumDetail | null = this.album;
    if (album === null) {
      return;
    }
    try {
      const status: number = await SongUtil.toggleLike(song);
      if (status >= 0) {
        // ⚠ 必须换引用：@State 只在引用变化时触发重渲染。
        // 若写成 `album.songs = ...; this.album = album`，前后是同一个对象，
        // ArkUI 判定无变化，收藏图标不会刷新。
        const next: AlbumDetail = {
          albumId: album.albumId,
          title: album.title,
          artistId: album.artistId,
          artistName: album.artistName,
          coverUrl: album.coverUrl,
          releaseTime: album.releaseTime,
          introduction: album.introduction,
          songCount: album.songCount,
          songs: SongUtil.applyLike(album.songs, song.songId, status)
        };
        this.album = next;
        this.audioManager.setLikeStatus(song.songId, status);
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

  @Builder
  private buildHeader() {
    Column() {
      Row({ space: ThemeUtil.getSpacing('lg') }) {
        Image(SafeUtil.image(this.album !== null ? this.album.coverUrl : null, $r('app.media.default_cover')))
          .width(120)
          .height(120)
          .borderRadius(ThemeUtil.getBorderRadius('lg'))
          .objectFit(ImageFit.Cover)
          .backgroundColor(ThemeUtil.getColor('surfaceVariant'))
          .shadow(ThemeUtil.elevation(2))

        Column() {
          // 专辑名原样展示（可能带未闭合括号，契约 §8 明确要求不清洗）
          Text(this.album !== null ? this.album.title : '')
            .fontSize(ThemeUtil.getFontSize('lg'))
            .fontWeight(FontWeight.Bold)
            .fontColor(ThemeUtil.getColor('textPrimary'))
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          if (this.album !== null && SafeUtil.hasText(this.album.artistName)) {
            Text(SafeUtil.text(this.album.artistName))
              .fontSize(ThemeUtil.getFontSize('sm'))
              .fontColor(ThemeUtil.getColor('primary'))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .margin({ top: 6 })
              .onClick(() => {
                if (this.album !== null && this.album.artistId !== null) {
                  NavUtil.push('pages/Artist/ArtistDetailPage', { artistId: this.album.artistId });
                }
              })
          }
          if (this.album !== null && SafeUtil.hasText(this.album.releaseTime)) {
            Text('发行于 ' + SafeUtil.text(this.album.releaseTime))
              .fontSize(ThemeUtil.getFontSize('xs'))
              .fontColor(ThemeUtil.getColor('textHint'))
              .margin({ top: 4 })
          }
          Text((this.album !== null ? this.album.songCount : 0).toString() + ' 首歌曲')
            .fontSize(ThemeUtil.getFontSize('xs'))
            .fontColor(ThemeUtil.getColor('textHint'))
            .margin({ top: 4 })
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)
      }
      .width('100%')
      .padding({ left: ThemeUtil.getSpacing('lg'), right: ThemeUtil.getSpacing('lg') })

      // 简介：迁移数据全为 null（契约 §8），有内容才渲染，避免出现 "null"
      if (this.album !== null && SafeUtil.hasText(this.album.introduction)) {
        Text(SafeUtil.text(this.album.introduction))
          .fontSize(ThemeUtil.getFontSize('sm'))
          .fontColor(ThemeUtil.getColor('textSecondary'))
          .width('100%')
          .padding({ left: ThemeUtil.getSpacing('lg'), right: ThemeUtil.getSpacing('lg'), top: ThemeUtil.getSpacing('md') })
          .maxLines(4)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }

      Row({ space: ThemeUtil.getSpacing('sm') }) {
        Button('播放全部')
          .height(40)
          .fontSize(ThemeUtil.getFontSize('sm'))
          .fontColor(ThemeUtil.getColor('onPrimary'))
          .backgroundColor(ThemeUtil.getColor('primary'))
          .borderRadius(ThemeUtil.getBorderRadius('full'))
          .padding({ left: ThemeUtil.getSpacing('xl'), right: ThemeUtil.getSpacing('xl') })
          .enabled(this.songs().length > 0)
          .onClick(() => this.playAll())
      }
      .width('100%')
      .padding({ left: ThemeUtil.getSpacing('lg'), right: ThemeUtil.getSpacing('lg'), top: ThemeUtil.getSpacing('lg'), bottom: ThemeUtil.getSpacing('sm') })
    }
    .width('100%')
    .padding({ top: ThemeUtil.getSpacing('md') })
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      // 隐藏节点：建立对主题版本的依赖，使深浅色切换能驱动整页重建
      Text(this.themeVersion.toString())
        .fontSize(0)
        .width(0)
        .height(0)
      Column() {
        NavBar({ title: this.album !== null ? this.album.title : '专辑' })

        if (this.isLoading) {
          LoadingView({ message: '加载中' })
            .layoutWeight(1)
        } else if (this.errorMessage.length > 0) {
          ErrorView({
            message: '加载失败',
            subMessage: this.errorMessage,
            onRetry: () => this.load()
          })
            .layoutWeight(1)
        } else if (this.album === null) {
          EmptyView({ message: '专辑不存在' })
            .layoutWeight(1)
        } else {
          List() {
            ListItem() {
              this.buildHeader()
            }
            if (this.songs().length === 0) {
              ListItem() {
                EmptyView({ message: '这张专辑还没有歌曲' })
                  .height(200)
              }
            } else {
              ForEach(this.songs(), (song: Song, index: number) => {
                ListItem() {
                  SongRow({
                    song: song,
                    index: index,
                    active: this.currentTrackId === song.songId.toString(),
                    onPlay: (item: Song, itemIndex: number) => this.play(item, itemIndex),
                    onLike: (item: Song) => this.toggleLike(item)
                  })
                }
              }, (song: Song) => song.songId.toString())
            }
          }
          .layoutWeight(1)
          .scrollBar(BarState.Off)
          .edgeEffect(EdgeEffect.Spring)
          .padding({ bottom: Layout.PAGE_BOTTOM_INSET })
        }
      }
      .width('100%')
      .height('100%')
      .backgroundColor(ThemeUtil.getColor('background'))

      BottomPlayer()
        .width('92%')
        .margin({ bottom: ThemeUtil.getSpacing('sm') })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(ThemeUtil.getColor('background'))
  }
}
