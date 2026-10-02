/**
 * 全部音乐
 *
 * 结构：搜索栏 + 榜单入口（热门 / 新歌）+ 筛选（歌手类型 / 地区）+ 歌曲列表
 *
 * 修复要点：
 * 1. 歌手筛选时后端字段为 artistName（原实现传 name，导致筛选始终无结果）。
 * 2. 列表底部预留播放器与导航高度，最后一条不再被遮挡。
 * 3. 分页以接口返回的 total 为准，不再用「本页条数」猜测是否还有下一页。
 */
import { ThemeUtil, Motion, Layout } from '../../utils/ThemeUtil';
import { SafeUtil } from '../../utils/SafeUtil';
import { NavUtil } from '../../utils/NavUtil';
import { ApiService } from '../../api/ApiService';
import { AudioManager } from '../../utils/AudioManager';
import { GlobalDataManager } from '../../utils/GlobalDataManager';
import { TrackMapper } from '../../utils/TrackMapper';
import { SongUtil } from '../../utils/SongUtil';
import { ApiResult, Artist, ArtistQuery, PageData, Song, SongQuery, TrackModel, songItems, artistItems, pageTotal } from '../../types/common';
import { SongRow } from '../../components/SongRow';
import { LoadingView } from '../../components/common/LoadingView';
import { EmptyView } from '../../components/common/EmptyView';
import { ErrorView } from '../../components/common/ErrorView';
import { TabManager } from '../../utils/TabManager';

interface FilterOption {
  label: string;
  value: string;
}

@Component
export struct LibraryPage {
  @StorageLink('themeVersion') themeVersion: number = 0;
  @State songs: Song[] = [];
  @State keyword: string = '';
  @State isLoading: boolean = true;
  @State loadingMore: boolean = false;
  @State errorMessage: string = '';
  @State total: number = 0;
  @State genderFilter: string = '-1';
  @State areaFilter: string = '-1';
  @State hotCover: string = '';
  @State newCover: string = '';
  @State currentTrackId: string = '';
  /** 滚动时收起筛选区，为列表让出空间 */
  @State filterCollapsed: boolean = false;

  private currentPage: number = 1;
  private readonly PAGE_SIZE: number = 20;
  private audioManager: AudioManager = AudioManager.getInstance();
  private globalData: GlobalDataManager = GlobalDataManager.getInstance();

  private genderOptions: FilterOption[] = [
    { label: '全部', value: '-1' },
    { label: '男歌手', value: '0' },
    { label: '女歌手', value: '1' },
    { label: '组合/乐队', value: '2' }
  ];

  private areaOptions: FilterOption[] = [
    { label: '全部', value: '-1' },
    { label: '中国', value: '中国' },
    { label: '美国', value: '美国' },
    { label: '韩国', value: '韩国' },
    { label: '日本', value: '日本' },
    { label: '其他', value: '其他' }
  ];

  private trackListener: (track: TrackModel, index: number) => void = (track: TrackModel) => {
    this.currentTrackId = track.id;
  };

  /** 无网横幅「重试」：只响应本 Tab（索引 1）的请求 */
  private reloadListener: (index: number) => void = (index: number) => {
    if (index === 1) {
      this.loadSongs(true);
    }
  };

  aboutToAppear(): void {
    this.audioManager.onTrackChange(this.trackListener);
    TabManager.onReloadRequest(this.reloadListener);
    const current: TrackModel | null = this.audioManager.getCurrentTrack();
    if (current !== null) {
      this.currentTrackId = current.id;
    }
    this.loadSongs(true);
    this.loadRankCovers();
  }

  aboutToDisappear(): void {
    this.audioManager.offTrackChange(this.trackListener);
    TabManager.offReloadRequest(this.reloadListener);
  }

  private hasFilter(): boolean {
    return this.genderFilter !== '-1' || this.areaFilter !== '-1';
  }

  /**
   * 普通模式：按歌名与歌手名分别查询后合并去重
   */
  private buildSongQuery(pageNum: number, bySongName: boolean): SongQuery {
    return {
      pageNum: pageNum,
      pageSize: this.PAGE_SIZE,
      songName: bySongName && this.keyword.length > 0 ? this.keyword : undefined,
      artistName: !bySongName && this.keyword.length > 0 ? this.keyword : undefined,
      album: undefined
    };
  }

  private async loadSongs(reset: boolean): Promise<void> {
    if (reset) {
      this.isLoading = true;
      this.currentPage = 1;
      this.errorMessage = '';
    } else {
      this.loadingMore = true;
    }
    if (this.hasFilter()) {
      await this.loadFilteredSongs(reset);
      return;
    }
    try {
      const results = await Promise.all([
        ApiService.getAllSongs(this.buildSongQuery(this.currentPage, true)),
        ApiService.getAllSongs(this.buildSongQuery(this.currentPage, false))
      ]);
      const merged: Song[] = [];
      if (results[0].code === 0 && results[0].data) {
        this.total = pageTotal(results[0].data);
        songItems(results[0].data).forEach((song: Song) => merged.push(song));
      }
      if (results[1].code === 0 && results[1].data) {
        songItems(results[1].data).forEach((song: Song) => {
          if (!merged.some((item: Song) => item.songId === song.songId)) {
            merged.push(song);
          }
        });
      }
      this.songs = reset ? merged : this.songs.concat(merged);
    } catch (error) {
      this.errorMessage = (error as Error).message;
      console.error('加载歌曲失败: ' + JSON.stringify(error));
    } finally {
      this.isLoading = false;
      this.loadingMore = false;
    }
  }

  /**
   * 筛选模式：先查符合条件的歌手，再按歌手名聚合歌曲
   */
  private async loadFilteredSongs(reset: boolean): Promise<void> {
    try {
      const artistQuery: ArtistQuery = {
        pageNum: 1,
        pageSize: 10,
        artistName: undefined,
        gender: this.genderFilter === '-1' ? undefined : Number(this.genderFilter),
        area: this.areaFilter === '-1' ? undefined : this.areaFilter
      };
      const artistResult = await ApiService.getAllArtists(artistQuery);
      if (artistResult.code !== 0 || !artistResult.data) {
        this.songs = [];
        this.total = 0;
        return;
      }
      const artists: Artist[] = artistItems(artistResult.data);
      const requests: Promise<ApiResult<PageData<Song>>>[] = [];
      artists.forEach((artist: Artist) => {
        requests.push(ApiService.getAllSongs({
          pageNum: 1,
          pageSize: 20,
          songName: undefined,
          artistName: artist.artistName,
          album: undefined
        }));
      });
      const results = await Promise.all(requests);
      const merged: Song[] = [];
      results.forEach((result: ApiResult<PageData<Song>>) => {
        if (result.code === 0 && result.data) {
          songItems(result.data).forEach((song: Song) => {
            if (!merged.some((item: Song) => item.songId === song.songId)) {
              merged.push(song);
            }
          });
        }
      });
      this.songs = merged;
      this.total = merged.length;
    } catch (error) {
      this.errorMessage = (error as Error).message;
      console.error('筛选歌曲失败: ' + JSON.stringify(error));
    } finally {
      this.isLoading = false;
      this.loadingMore = false;
    }
  }

  private onSearch(): void {
    this.loadSongs(true);
  }

  private onFilterChange(): void {
    this.loadSongs(true);
  }

  private onReachEnd(): void {
    if (this.hasFilter() || this.isLoading || this.loadingMore) {
      return;
    }
    if (this.songs.length < this.total) {
      this.currentPage++;
      this.loadSongs(false);
    }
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
    const nextStatus: number = song.likeStatus === 1 ? 0 : 1;
    try {
      const result = nextStatus === 1
        ? await ApiService.collectSong(song.songId)
        : await ApiService.cancelCollectSong(song.songId);
      if (result.code === 0) {
        this.songs = SongUtil.applyLike(this.songs, song.songId, nextStatus);
        this.audioManager.setLikeStatus(song.songId, nextStatus);
      }
    } catch (error) {
      console.error('收藏操作失败: ' + JSON.stringify(error));
    }
  }

  /**
   * 榜单卡片封面：取各榜单第一首歌的封面
   */
  private async loadRankCovers(): Promise<void> {
    try {
      const recommended = await ApiService.getRecommendedSongs();
      if (recommended.code === 0 && recommended.data && recommended.data.length > 0) {
        this.hotCover = SafeUtil.text(recommended.data[0].coverUrl);
      }
      const newest = await ApiService.getAllSongs({
        pageNum: 1, pageSize: 1, songName: undefined, artistName: undefined, album: undefined
      });
      const newestItems: Song[] = songItems(newest.data);
      if (newestItems.length > 0) {
        this.newCover = SafeUtil.text(newestItems[0].coverUrl);
      }
    } catch (error) {
      console.error('加载榜单封面失败: ' + JSON.stringify(error));
    }
  }

  private avatarSource(): string | Resource {
    const avatar: string = this.globalData.getAvatar();
    return SafeUtil.image(avatar, $r('app.media.default_avatar'));
  }

  private genderLabel(): string {
    const option = this.genderOptions.find((item: FilterOption) => item.value === this.genderFilter);
    return option ? option.label : '全部';
  }

  private areaLabel(): string {
    const option = this.areaOptions.find((item: FilterOption) => item.value === this.areaFilter);
    return option ? option.label : '全部';
  }

  build() {
    Column() {
      this.buildHeader()

      if (this.filterCollapsed) {
        this.buildCollapsedFilter()
      } else {
        this.buildFilterPanel()
      }

      if (this.isLoading) {
        LoadingView({ message: '正在加载' })
          .layoutWeight(1)
      } else if (this.errorMessage.length > 0 && this.songs.length === 0) {
        ErrorView({
          message: '加载失败',
          subMessage: this.errorMessage,
          onRetry: () => this.loadSongs(true)
        })
          .layoutWeight(1)
      } else if (this.songs.length === 0) {
        EmptyView({
          message: '没有找到歌曲',
          subMessage: '换个关键词或筛选条件试试',
          actionText: '重置筛选',
          onAction: () => {
            this.keyword = '';
            this.genderFilter = '-1';
            this.areaFilter = '-1';
            this.loadSongs(true);
          }
        })
          .layoutWeight(1)
      } else {
        List() {
          ForEach(this.songs, (song: Song, index: number) => {
            ListItem() {
              SongRow({
                song: song,
                index: index,
                active: this.currentTrackId === song.songId.toString(),
                onPlay: (item: Song, itemIndex: number) => this.playSong(item, itemIndex),
                onLike: (item: Song) => this.toggleLike(item)
              })
            }
          }, (song: Song) => song.songId.toString())

          if (this.loadingMore) {
            ListItem() {
              Row() {
                LoadingProgress()
                  .width(20)
                  .height(20)
                  .color(ThemeUtil.getColor('primary'))
                Text('加载更多')
                  .fontSize(ThemeUtil.getFontSize('xs'))
                  .fontColor(ThemeUtil.getColor('textHint'))
                  .margin({ left: ThemeUtil.getSpacing('sm') })
              }
              .width('100%')
              .height(48)
              .justifyContent(FlexAlign.Center)
            }
          }
        }
        .layoutWeight(1)
        .width('100%')
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)
        .divider({ strokeWidth: 1, color: ThemeUtil.getColor('divider'), startMargin: 76, endMargin: ThemeUtil.getSpacing('md') })
        .padding({ bottom: Layout.LIST_BOTTOM_INSET })
        .onReachEnd(() => this.onReachEnd())
        .onScrollIndex((first: number) => {
          this.filterCollapsed = first > 2;
        })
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
    Row() {
      Row() {
        Image($r('app.media.search'))
          .width(17)
          .height(17)
          .opacity(0.55)
          .margin({ left: 14 })
        TextInput({ placeholder: '搜索歌曲、歌手', text: this.keyword })
          .layoutWeight(1)
          .height(40)
          .backgroundColor(Color.Transparent)
          .fontSize(ThemeUtil.getFontSize('sm'))
          .padding({ left: 8, right: 8 })
          .onChange((value: string) => {
            this.keyword = value;
          })
          .onSubmit(() => this.onSearch())
        if (this.keyword.length > 0) {
          Image($r('app.media.clear'))
            .width(16)
            .height(16)
            .margin({ right: 12 })
            .onClick(() => {
              this.keyword = '';
              this.onSearch();
            })
            .clickEffect({ level: ClickEffectLevel.LIGHT })
        }
      }
      .layoutWeight(1)
      .height(42)
      .backgroundColor(ThemeUtil.getColor('surface'))
      .borderRadius(ThemeUtil.getBorderRadius('full'))
      .margin({ right: ThemeUtil.getSpacing('sm') })

      Image(this.avatarSource())
        .width(40)
        .height(40)
        .borderRadius(ThemeUtil.getBorderRadius('full'))
        .objectFit(ImageFit.Cover)
        .backgroundColor(ThemeUtil.getColor('surface'))
        .onClick(() => TabManager.setTab(2))
        .clickEffect({ level: ClickEffectLevel.LIGHT })
    }
    .width('100%')
    .padding({ left: ThemeUtil.getSpacing('md'), right: ThemeUtil.getSpacing('md'), top: ThemeUtil.getSpacing('sm'), bottom: ThemeUtil.getSpacing('sm') })
  }

  @Builder
  private buildRankEntry() {
    Row({ space: ThemeUtil.getSpacing('md') }) {
      this.rankCard('热门榜单', '按热度推荐', this.hotCover, 'hot')
      this.rankCard('新歌榜单', '最新收录', this.newCover, 'new')
    }
    .width('100%')
    .padding({ left: ThemeUtil.getSpacing('md'), right: ThemeUtil.getSpacing('md') })

    // 更多维度入口：日/周/总榜在 RankPage 里切换，这里给出专辑与风格的浏览入口
    Row({ space: ThemeUtil.getSpacing('md') }) {
      this.navCard('全部专辑', '按歌手与发行时间', () => NavUtil.push('pages/Album/AlbumListPage'))
      this.navCard('风格浏览', '按音乐风格找歌', () => NavUtil.push('pages/Style/StylePage'))
    }
    .width('100%')
    .padding({ left: ThemeUtil.getSpacing('md'), right: ThemeUtil.getSpacing('md'), top: ThemeUtil.getSpacing('sm') })
  }

  @Builder
  private navCard(title: string, subtitle: string, onTap: () => void) {
    Column() {
      Text(title)
        .fontSize(ThemeUtil.getFontSize('md'))
        .fontWeight(FontWeight.Bold)
        .fontColor(ThemeUtil.getColor('textPrimary'))
      Text(subtitle)
        .fontSize(ThemeUtil.getFontSize('xs'))
        .fontColor(ThemeUtil.getColor('textHint'))
        .margin({ top: 4 })
      Row({ space: 3 }) {
        Text('去看看')
          .fontSize(ThemeUtil.getFontSize('xs'))
          .fontColor(ThemeUtil.getColor('primary'))
        Image($r('app.media.arrow_right'))
          .width(11)
          .height(11)
          .opacity(0.8)
      }
      .margin({ top: ThemeUtil.getSpacing('sm') })
    }
    .layoutWeight(1)
    .height(96)
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Start)
    .padding(ThemeUtil.getSpacing('md'))
    .backgroundColor(ThemeUtil.getColor('surface'))
    .borderRadius(ThemeUtil.getBorderRadius('lg'))
    .onClick(() => onTap())
    .clickEffect({ level: ClickEffectLevel.LIGHT })
  }

  @Builder
  private rankCard(title: string, subtitle: string, cover: string, rankType: string) {
    Row() {
      Image(SafeUtil.image(cover, $r('app.media.default_cover')))
        .width(72)
        .height(72)
        .borderRadius(ThemeUtil.getBorderRadius('md'))
        .objectFit(ImageFit.Cover)
        .backgroundColor(ThemeUtil.getColor('surfaceVariant'))

      Column() {
        Text(title)
          .fontSize(ThemeUtil.getFontSize('md'))
          .fontWeight(FontWeight.Bold)
          .fontColor(ThemeUtil.getColor('textPrimary'))
        Text(subtitle)
          .fontSize(ThemeUtil.getFontSize('xs'))
          .fontColor(ThemeUtil.getColor('textHint'))
          .margin({ top: 4 })
        Row({ space: 3 }) {
          Text('去收听')
            .fontSize(ThemeUtil.getFontSize('xs'))
            .fontColor(ThemeUtil.getColor('primary'))
          Image($r('app.media.arrow_right'))
            .width(11)
            .height(11)
            .opacity(0.8)
        }
        .margin({ top: ThemeUtil.getSpacing('sm') })
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
      .margin({ left: ThemeUtil.getSpacing('sm') })
    }
    .layoutWeight(1)
    .height(104)
    .padding(ThemeUtil.getSpacing('sm'))
    .backgroundColor(ThemeUtil.getColor('surface'))
    .borderRadius(ThemeUtil.getBorderRadius('lg'))
    .shadow(ThemeUtil.elevation(1))
    .onClick(() => NavUtil.push('pages/Rank/RankPage', { rankType: rankType }))
    .clickEffect({ level: ClickEffectLevel.LIGHT })
  }

  @Builder
  private buildCollapsedFilter() {
    Row() {
      Text('歌手：' + this.genderLabel())
        .fontSize(ThemeUtil.getFontSize('sm'))
        .fontColor(ThemeUtil.getColor('primary'))
      Text('地区：' + this.areaLabel())
        .fontSize(ThemeUtil.getFontSize('sm'))
        .fontColor(ThemeUtil.getColor('primary'))
        .margin({ left: ThemeUtil.getSpacing('md') })
      Blank()
      Text('共 ' + this.total.toString() + ' 首')
        .fontSize(ThemeUtil.getFontSize('xs'))
        .fontColor(ThemeUtil.getColor('textHint'))
      Image($r('app.media.arrow_down'))
        .width(16)
        .height(16)
        .margin({ left: ThemeUtil.getSpacing('sm') })
        .opacity(0.6)
    }
    .width('100%')
    .height(48)
    .padding({ left: ThemeUtil.getSpacing('md'), right: ThemeUtil.getSpacing('md') })
    .backgroundColor(ThemeUtil.getColor('surface'))
    .onClick(() => this.filterCollapsed = false)
    .clickEffect({ level: ClickEffectLevel.LIGHT })
    .transition(TransitionEffect.OPACITY.animation({ duration: Motion.FAST, curve: Curve.EaseOut }))
  }

  @Builder
  private buildFilterPanel() {
    Column() {
      this.buildRankEntry()

      Column() {
        this.buildFilterRow('歌手类型', this.genderOptions, true)
        this.buildFilterRow('地区', this.areaOptions, false)
      }
      .width('100%')
      .padding({ top: ThemeUtil.getSpacing('md'), bottom: ThemeUtil.getSpacing('sm') })
    }
    .width('100%')
    .backgroundColor(ThemeUtil.getColor('background'))
    .transition(TransitionEffect.OPACITY.animation({ duration: Motion.FAST, curve: Curve.EaseOut }))
  }

  @Builder
  private buildFilterRow(title: string, options: FilterOption[], isGender: boolean) {
    Row() {
      Text(title)
        .fontSize(ThemeUtil.getFontSize('xs'))
        .fontColor(ThemeUtil.getColor('textHint'))
        .width(56)

      Scroll() {
        Row({ space: ThemeUtil.getSpacing('sm') }) {
          ForEach(options, (option: FilterOption) => {
            Text(option.label)
              .fontSize(ThemeUtil.getFontSize('xs'))
              .fontColor(this.isSelected(option.value, isGender)
                ? ThemeUtil.getColor('onPrimary') : ThemeUtil.getColor('textSecondary'))
              .backgroundColor(this.isSelected(option.value, isGender)
                ? ThemeUtil.getColor('primary') : ThemeUtil.getColor('surface'))
              .padding({ left: ThemeUtil.getSpacing('md'), right: ThemeUtil.getSpacing('md'), top: 6, bottom: 6 })
              .borderRadius(ThemeUtil.getBorderRadius('full'))
              .animation({ duration: Motion.FAST, curve: Curve.EaseOut })
              .onClick(() => {
                if (isGender) {
                  this.genderFilter = option.value;
                } else {
                  this.areaFilter = option.value;
                }
                this.onFilterChange();
              })
          }, (option: FilterOption) => option.value)
        }
        .padding({ right: ThemeUtil.getSpacing('md') })
      }
      .layoutWeight(1)
      .scrollable(ScrollDirection.Horizontal)
      .scrollBar(BarState.Off)
    }
    .width('100%')
    .padding({ left: ThemeUtil.getSpacing('md') })
    .margin({ bottom: ThemeUtil.getSpacing('sm') })
  }

  private isSelected(value: string, isGender: boolean): boolean {
    return isGender ? this.genderFilter === value : this.areaFilter === value;
  }
}
