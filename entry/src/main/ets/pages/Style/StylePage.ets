/**
 * 风格浏览（契约 §3.6）
 *
 * `GET /style/getAllStyles` 拿 17 个风格字典，选中后走
 * `GET /genre/getSongsByStyle?styleId&pageNum&pageSize` 拉该风格的歌曲（分页对象）。
 *
 * ⚠ 契约 §8 数据现实：4 个风格只有 1 首歌（国风流行 / 朋克 / 非洲节拍 / 日本流行），
 * 点进去只有一首属正常现象。
 */
import { ThemeUtil, Layout, Motion } from '../../utils/ThemeUtil';
import { SafeUtil } from '../../utils/SafeUtil';
import { NavUtil } from '../../utils/NavUtil';
import { ApiService } from '../../api/ApiService';
import { AudioManager } from '../../utils/AudioManager';
import { GlobalDataManager } from '../../utils/GlobalDataManager';
import { TrackMapper } from '../../utils/TrackMapper';
import { SongUtil } from '../../utils/SongUtil';
import { NavParams, Song, Style, StyleSongsQuery, TrackModel, songItems, pageTotal } from '../../types/common';
import { SongRow } from '../../components/SongRow';
import { NavBar } from '../../components/common/NavBar';
import { BottomPlayer } from '../../components/BottomPlayer';
import { LoadingView } from '../../components/common/LoadingView';
import { EmptyView } from '../../components/common/EmptyView';

const PAGE_SIZE: number = 20;

@Entry
@Component
struct StylePage {
  /**
   * 订阅全局主题版本：系统深浅色变化或用户切换主题时，
   * 页面颜色 token 需要重新计算并重建 UI。
   */
  @StorageLink('themeVersion') themeVersion: number = 0;
  @State styles: Style[] = [];
  @State songs: Song[] = [];
  @State selectedStyleId: number = 0;
  @State selectedStyleName: string = '';
  @State isLoadingStyles: boolean = true;
  @State isLoadingSongs: boolean = false;
  @State loadingMore: boolean = false;
  @State total: number = 0;
  @State currentTrackId: string = '';

  private currentPage: number = 1;
  private audioManager: AudioManager = AudioManager.getInstance();
  private globalData: GlobalDataManager = GlobalDataManager.getInstance();

  private trackListener: (track: TrackModel, index: number) => void = (track: TrackModel) => {
    this.currentTrackId = track.id;
  };

  aboutToAppear(): void {
    this.audioManager.onTrackChange(this.trackListener);
    const current: TrackModel | null = this.audioManager.getCurrentTrack();
    if (current !== null) {
      this.currentTrackId = current.id;
    }
    // 从歌曲详情等入口带 styleId 进来时直接选中该风格
    const params = NavUtil.getParams() as NavParams;
    if (params !== null && params !== undefined && params.styleId !== undefined) {
      this.selectedStyleId = params.styleId;
      this.selectedStyleName = SafeUtil.text(params.styleName);
    }
    this.loadStyles();
  }

  aboutToDisappear(): void {
    this.audioManager.offTrackChange(this.trackListener);
  }

  private async loadStyles(): Promise<void> {
    this.isLoadingStyles = true;
    try {
      const result = await ApiService.getAllStyles();
      if (result.code === 0 && result.data) {
        this.styles = result.data;
        // 没有指定风格时默认选第一个，避免空白页
        if (this.selectedStyleId === 0 && this.styles.length > 0) {
          this.selectedStyleId = this.styles[0].styleId;
          this.selectedStyleName = this.styles[0].name;
        }
        if (this.selectedStyleId > 0) {
          this.loadSongs(true);
        }
      }
    } catch (error) {
      console.error('加载风格字典失败: ' + JSON.stringify(error));
    } finally {
      this.isLoadingStyles = false;
    }
  }

  private async loadSongs(reset: boolean): Promise<void> {
    if (this.selectedStyleId <= 0) {
      return;
    }
    if (reset) {
      this.isLoadingSongs = true;
      this.currentPage = 1;
      // 重载期间禁止触底加载，避免旧风格的下一页请求混进新风格列表
      this.loadingMore = true;
    } else {
      this.loadingMore = true;
    }
    try {
      const query: StyleSongsQuery = {
        styleId: this.selectedStyleId,
        pageNum: this.currentPage,
        pageSize: PAGE_SIZE
      };
      const result = await ApiService.getSongsByStyle(query);
      if (result.code === 0) {
        const items: Song[] = songItems(result.data);
        this.total = pageTotal(result.data);
        if (this.currentPage === 1) {
          this.songs = items;
        } else {
          const merged: Song[] = this.songs.slice();
          items.forEach((item: Song) => merged.push(item));
          this.songs = merged;
        }
      } else if (!reset) {
        // 失败时回退页码，避免下一页请求跳过这一页
        this.currentPage = Math.max(1, this.currentPage - 1);
      }
    } catch (error) {
      console.error('加载风格歌曲失败: ' + JSON.stringify(error));
      if (!reset) {
        this.currentPage = Math.max(1, this.currentPage - 1);
      }
    } finally {
      this.isLoadingSongs = false;
      this.loadingMore = false;
    }
  }

  private selectStyle(style: Style): void {
    if (style.styleId === this.selectedStyleId) {
      return;
    }
    this.selectedStyleId = style.styleId;
    this.selectedStyleName = style.name;
    this.songs = [];
    this.total = 0;
    this.loadSongs(true);
  }

  private onReachEnd(): void {
    if (this.isLoadingSongs || this.loadingMore || this.songs.length >= this.total) {
      return;
    }
    this.currentPage++;
    this.loadSongs(false);
  }

  private play(song: Song, index: number): void {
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
        this.songs = SongUtil.applyLike(this.songs, song.songId, status);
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

  /** 风格 chips：横向滚动，选中态用品牌色填充 */
  @Builder
  private styleChips() {
    Scroll() {
      Row() {
        ForEach(this.styles, (style: Style) => {
          Text(style.name)
            .fontSize(ThemeUtil.getFontSize('sm'))
            .fontWeight(this.selectedStyleId === style.styleId ? FontWeight.Medium : FontWeight.Normal)
            .fontColor(this.selectedStyleId === style.styleId
              ? ThemeUtil.getColor('onPrimary') : ThemeUtil.getColor('textSecondary'))
            .backgroundColor(this.selectedStyleId === style.styleId
              ? ThemeUtil.getColor('primary') : ThemeUtil.getColor('surface'))
            .padding({ left: ThemeUtil.getSpacing('md'), right: ThemeUtil.getSpacing('md'), top: 7, bottom: 7 })
            .borderRadius(ThemeUtil.getBorderRadius('full'))
            .margin({ right: ThemeUtil.getSpacing('sm') })
            .onClick(() => this.selectStyle(style))
            .clickEffect({ level: ClickEffectLevel.LIGHT })
        }, (style: Style) => style.styleId.toString())
      }
      .padding({ left: ThemeUtil.getSpacing('md'), right: ThemeUtil.getSpacing('md') })
    }
    .scrollable(ScrollDirection.Horizontal)
    .scrollBar(BarState.Off)
    .width('100%')
    .padding({ bottom: ThemeUtil.getSpacing('sm') })
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      // 隐藏节点：建立对主题版本的依赖，使深浅色切换能驱动整页重建
      Text(this.themeVersion.toString())
        .fontSize(0)
        .width(0)
        .height(0)
      Column() {
        NavBar({ title: this.selectedStyleName.length > 0 ? this.selectedStyleName : '风格' })

        if (this.isLoadingStyles) {
          LoadingView({ message: '加载中' })
            .layoutWeight(1)
        } else if (this.styles.length === 0) {
          EmptyView({ message: '暂无风格数据' })
            .layoutWeight(1)
        } else {
          this.styleChips()

          if (this.isLoadingSongs) {
            LoadingView({ message: '加载中' })
              .layoutWeight(1)
          } else if (this.songs.length === 0) {
            EmptyView({ message: '该风格下暂无歌曲', subMessage: '换个风格看看' })
              .layoutWeight(1)
          } else {
            List() {
              ForEach(this.songs, (song: Song, index: number) => {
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

              if (this.loadingMore) {
                ListItem() {
                  Row() {
                    LoadingView({ message: '' })
                      .height(56)
                  }
                  .width('100%')
                  .justifyContent(FlexAlign.Center)
                }
              }
            }
            .layoutWeight(1)
            .scrollBar(BarState.Off)
            .edgeEffect(EdgeEffect.Spring)
            .onReachEnd(() => this.onReachEnd())
            .padding({ bottom: Layout.PAGE_BOTTOM_INSET })
          }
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
