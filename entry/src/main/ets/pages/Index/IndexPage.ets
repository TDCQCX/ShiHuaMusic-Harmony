/**
 * 发现页
 *
 * 结构：顶部搜索栏 + Banner 轮播 + 推荐歌单（横滑）+ 猜你喜欢（歌曲列表）
 */
import { ThemeUtil, Layout } from '../../utils/ThemeUtil';
import { SafeUtil } from '../../utils/SafeUtil';
import { NavUtil } from '../../utils/NavUtil';
import { ApiService } from '../../api/ApiService';
import { AudioManager } from '../../utils/AudioManager';
import { GlobalDataManager } from '../../utils/GlobalDataManager';
import { TrackMapper } from '../../utils/TrackMapper';
import { SongUtil } from '../../utils/SongUtil';
import { Banner, Playlist, Song, TrackModel } from '../../types/common';
import { SongRow } from '../../components/SongRow';
import { SectionHeader } from '../../components/common/SectionHeader';
import { LoadingView } from '../../components/common/LoadingView';
import { EmptyView } from '../../components/common/EmptyView';
import { TabManager } from '../../utils/TabManager';

@Component
export struct IndexPage {
  @StorageLink('themeVersion') themeVersion: number = 0;
  @State banners: Banner[] = [];
  @State playlists: Playlist[] = [];
  @State songs: Song[] = [];
  @State isLoading: boolean = true;
  @State errorMessage: string = '';
  @State refreshing: boolean = false;
  @State currentTrackId: string = '';

  private audioManager: AudioManager = AudioManager.getInstance();
  private globalData: GlobalDataManager = GlobalDataManager.getInstance();
  private trackListener: (track: TrackModel, index: number) => void = (track: TrackModel) => {
    this.currentTrackId = track.id;
  };

  /** 无网横幅「重试」：只响应本 Tab（索引 0）的请求 */
  private reloadListener: (index: number) => void = (index: number) => {
    if (index === 0) {
      this.loadData();
    }
  };

  aboutToAppear(): void {
    this.audioManager.onTrackChange(this.trackListener);
    TabManager.onReloadRequest(this.reloadListener);
    const current: TrackModel | null = this.audioManager.getCurrentTrack();
    if (current !== null) {
      this.currentTrackId = current.id;
    }
    this.loadData();
  }

  aboutToDisappear(): void {
    this.audioManager.offTrackChange(this.trackListener);
    TabManager.offReloadRequest(this.reloadListener);
  }

  private async loadData(): Promise<void> {
    this.isLoading = this.banners.length === 0 && this.playlists.length === 0;
    this.errorMessage = '';
    try {
      // 三个接口相互独立，并行发起以减少首屏等待
      const results = await Promise.all([
        ApiService.getBanner(),
        ApiService.getRecommendedPlaylists(),
        ApiService.getRecommendedSongs()
      ]);
      if (results[0].code === 0 && results[0].data) {
        this.banners = results[0].data;
      }
      if (results[1].code === 0 && results[1].data) {
        this.playlists = results[1].data;
      }
      if (results[2].code === 0 && results[2].data) {
        this.songs = results[2].data;
      }
    } catch (error) {
      this.errorMessage = (error as Error).message;
      console.error('加载首页数据失败: ' + JSON.stringify(error));
    } finally {
      this.isLoading = false;
      this.refreshing = false;
    }
  }

  private onRefresh(): void {
    this.refreshing = true;
    this.loadData();
  }

  private playSong(song: Song, index: number): void {
    const tracks: TrackModel[] = TrackMapper.fromSongs(this.songs);
    this.audioManager.setTrackList(tracks, index);
    this.audioManager.play(index);
    if (index >= 0 && index < tracks.length) {
      this.globalData.addRecentPlay(tracks[index]);
    }
  }

  private async toggleLike(song: Song): Promise<void> {
    if (!this.globalData.getIsLoggedIn()) {
      NavUtil.push('pages/Login/LoginPage');
      return;
    }
    try {
      const status: number = await SongUtil.toggleLike(song);
      if (status >= 0) {
        // 写回新数组引用，确保 @Prop 的 SongRow 能刷新收藏图标
        this.songs = SongUtil.applyLike(this.songs, song.songId, status);
        this.audioManager.setLikeStatus(song.songId, status);
      }
    } catch (error) {
      console.error('收藏操作失败: ' + JSON.stringify(error));
    }
  }

  /**
   * 换一批：重新拉取推荐歌曲。
   * 注意：这里不能顺手切换播放模式，否则会静默改掉用户的循环设置。
   */
  private async refreshRecommend(): Promise<void> {
    try {
      const result = await ApiService.getRecommendedSongs();
      if (result.code === 0 && result.data && result.data.length > 0) {
        this.songs = result.data;
      }
    } catch (error) {
      console.error('刷新推荐歌曲失败: ' + JSON.stringify(error));
    }
  }

  /**
   * 随便听听（契约 §3.7）：拉一批随机歌曲，**整段替换队列并立即播放**。
   * 与「猜你喜欢」的区别：那个是推荐列表，这个是明确的"随机播一首"入口。
   */
  private async playRandom(): Promise<void> {
    try {
      const result = await ApiService.getRandomSongs(20);
      if (result.code !== 0 || !result.data || result.data.length === 0) {
        this.showToast('暂时没有可播放的歌曲');
        return;
      }
      const tracks: TrackModel[] = TrackMapper.fromSongs(result.data);
      this.audioManager.setTrackList(tracks, 0);
      this.audioManager.play(0);
      this.globalData.addRecentPlay(tracks[0]);
    } catch (error) {
      console.error('随机播放失败: ' + JSON.stringify(error));
      this.showToast('随机播放失败，请稍后重试');
    }
  }

  private showToast(message: string): void {
    try {
      this.getUIContext().getPromptAction().showToast({ message: message, duration: 1600 });
    } catch (error) {
      console.warn('提示弹窗失败: ' + JSON.stringify(error));
    }
  }

  build() {
    Column() {
      this.buildHeader()

      if (this.isLoading) {
        LoadingView({ message: '正在加载' })
          .layoutWeight(1)
      } else if (this.banners.length === 0 && this.playlists.length === 0 && this.songs.length === 0) {
        EmptyView({
          message: '暂时没有内容',
          subMessage: this.errorMessage.length > 0 ? this.errorMessage : '下拉可重新加载',
          actionText: '重新加载',
          onAction: () => this.loadData()
        })
          .layoutWeight(1)
      } else {
        Refresh({ refreshing: this.refreshing }) {
          Scroll() {
            Column() {
              if (this.banners.length > 0) {
                this.buildBanner()
              }
              if (this.playlists.length > 0) {
                this.buildPlaylists()
              }
              if (this.songs.length > 0) {
                this.buildGuessYouLike()
              }
            }
            .width('100%')
            .padding({ bottom: Layout.LIST_BOTTOM_INSET })
          }
          .scrollBar(BarState.Off)
          .edgeEffect(EdgeEffect.Spring)
          .align(Alignment.Top)
        }
        .layoutWeight(1)
        .onRefreshing(() => this.onRefresh())
      }

      Text(this.themeVersion.toString())
        .fontSize(0)
        .width(0)
        .height(0)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(ThemeUtil.getColor('background'))
  }

  @Builder
  private buildHeader() {
    Column() {
      Row() {
        Column() {
          Text('发现音乐')
            .fontSize(ThemeUtil.getFontSize('xxl'))
            .fontWeight(FontWeight.Bold)
            .fontColor(ThemeUtil.getColor('textPrimary'))
          Text('为你挑选今天的好音乐')
            .fontSize(ThemeUtil.getFontSize('xs'))
            .fontColor(ThemeUtil.getColor('textHint'))
            .margin({ top: 2 })
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Row({ space: ThemeUtil.getSpacing('sm') }) {
          this.buildIconButton($r('app.media.random'), () => this.playRandom())
          this.buildIconButton($r('app.media.search'), () => NavUtil.push('pages/Search/SearchPage'))
          this.buildIconButton($r('app.media.user'), () => TabManager.setTab(2))
        }
      }
      .width('100%')
      .padding({ left: ThemeUtil.getSpacing('md'), right: ThemeUtil.getSpacing('md'), top: ThemeUtil.getSpacing('md'), bottom: ThemeUtil.getSpacing('sm') })
    }
    .width('100%')
    .backgroundColor(ThemeUtil.getColor('background'))
  }

  @Builder
  private buildIconButton(icon: Resource, onTap: () => void) {
    Stack({ alignContent: Alignment.Center }) {
      Image(icon)
        .width(22)
        .height(22)
    }
    .width(40)
    .height(40)
    .borderRadius(ThemeUtil.getBorderRadius('full'))
    .backgroundColor(ThemeUtil.getColor('surface'))
    .shadow(ThemeUtil.elevation(1))
    .onClick(() => onTap())
    .clickEffect({ level: ClickEffectLevel.LIGHT })
  }

  @Builder
  private buildBanner() {
    Swiper() {
      ForEach(this.banners, (banner: Banner) => {
        Image(SafeUtil.image(banner.bannerUrl, $r('app.media.default_cover')))
          .width('100%')
          .height('100%')
          .objectFit(ImageFit.Cover)
          .borderRadius(ThemeUtil.getBorderRadius('lg'))
      }, (banner: Banner) => banner.bannerId.toString())
    }
    .width('100%')
    .height(160)
    .autoPlay(true)
    .loop(true)
    .interval(4000)
    .indicator(
      new DotIndicator()
        .color(ThemeUtil.hexToRgba('#FFFFFF', 0.45))
        .selectedColor(ThemeUtil.getColor('primary'))
        .itemWidth(6)
        .itemHeight(6)
        .selectedItemWidth(16)
        .selectedItemHeight(6)
    )
    .padding({ left: ThemeUtil.getSpacing('md'), right: ThemeUtil.getSpacing('md') })
    .margin({ top: ThemeUtil.getSpacing('sm'), bottom: ThemeUtil.getSpacing('lg') })
  }

  @Builder
  private buildPlaylists() {
    Column() {
      SectionHeader({
        title: '推荐歌单',
        actionText: '更多',
        onAction: () => NavUtil.push('pages/Playlist/PlaylistListPage')
      })

      List({ space: ThemeUtil.getSpacing('md') }) {
        ForEach(this.playlists, (playlist: Playlist) => {
          ListItem() {
            this.playlistCard(playlist)
          }
        }, (playlist: Playlist) => playlist.playlistId.toString())
      }
      .listDirection(Axis.Horizontal)
      .scrollBar(BarState.Off)
      .width('100%')
      .height(178)
      .padding({ left: ThemeUtil.getSpacing('md'), right: ThemeUtil.getSpacing('md') })
      .edgeEffect(EdgeEffect.Spring)
    }
    .width('100%')
    .margin({ bottom: ThemeUtil.getSpacing('lg') })
  }

  @Builder
  private playlistCard(playlist: Playlist) {
    Column() {
      Image(SafeUtil.image(playlist.coverUrl, $r('app.media.default_cover')))
        .width(132)
        .height(132)
        .borderRadius(ThemeUtil.getBorderRadius('md'))
        .objectFit(ImageFit.Cover)
        .backgroundColor(ThemeUtil.getColor('surfaceVariant'))
        .shadow(ThemeUtil.elevation(1))

      Text(playlist.title)
        .fontSize(ThemeUtil.getFontSize('xs'))
        .fontColor(ThemeUtil.getColor('textPrimary'))
        .maxLines(2)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .width(132)
        .margin({ top: ThemeUtil.getSpacing('sm') })
    }
    .width(132)
    .alignItems(HorizontalAlign.Start)
    .onClick(() => NavUtil.push('pages/PlaylistDetail/PlaylistDetailPage', { playlistId: playlist.playlistId }))
    .clickEffect({ level: ClickEffectLevel.LIGHT })
  }

  @Builder
  private buildGuessYouLike() {
    Column() {
      SectionHeader({
        title: '猜你喜欢',
        subtitle: '根据热度随机推荐',
        actionText: '换一批',
        onAction: () => this.refreshRecommend()
      })

      Column() {
        ForEach(this.songs, (song: Song, index: number) => {
          SongRow({
            song: song,
            index: index,
            active: this.currentTrackId === song.songId.toString(),
            onPlay: (item: Song, itemIndex: number) => this.playSong(item, itemIndex),
            onLike: (item: Song) => this.toggleLike(item)
          })
        }, (song: Song) => song.songId.toString())
      }
      .width('100%')
      .backgroundColor(ThemeUtil.getColor('surface'))
      .borderRadius(ThemeUtil.getBorderRadius('lg'))
      .margin({ left: ThemeUtil.getSpacing('md'), right: ThemeUtil.getSpacing('md') })
      .clip(true)
      .shadow(ThemeUtil.elevation(1))
    }
    .width('100%')
  }
}
