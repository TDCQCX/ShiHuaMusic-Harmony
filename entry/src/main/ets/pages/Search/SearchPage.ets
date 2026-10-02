/**
 * 全局搜索：歌曲 / 歌手 / 专辑 / 歌单（契约 §3.5）
 *
 * 特点：
 * - 输入防抖（400ms）自动搜索
 * - 走 `GET /search/globalSearch?type=all` 一次拿四组（每组默认 5 条），
 *   匹配语义是 **OR**（歌名 或 歌手名 或 专辑名命中任一即可）
 * - 热门搜索词来自 `GET /search/getHotKeywords`（**运营维护的推荐词，不是统计热搜**）
 * - 搜索历史本地持久化（服务端有意不提供该接口）
 */
import { ThemeUtil, Motion, Layout } from '../../utils/ThemeUtil';
import { SafeUtil } from '../../utils/SafeUtil';
import { NavUtil } from '../../utils/NavUtil';
import { ApiService } from '../../api/ApiService';
import { AudioManager } from '../../utils/AudioManager';
import { GlobalDataManager } from '../../utils/GlobalDataManager';
import { StorageUtil } from '../../utils/StorageUtil';
import { TrackMapper } from '../../utils/TrackMapper';
import { SongUtil } from '../../utils/SongUtil';
import { Album, Artist, HotKeyword, Playlist, SearchAll, Song, TrackModel } from '../../types/common';
import { SongRow } from '../../components/SongRow';
import { BottomPlayer } from '../../components/BottomPlayer';
import { LoadingView } from '../../components/common/LoadingView';
import { EmptyView } from '../../components/common/EmptyView';

const HISTORY_KEY: string = 'search_history';
/** type=all 时每组的条数（契约 §3.5，上限 20） */
const GROUP_SIZE: number = 10;

@Entry
@Component
struct SearchPage {
  /**
   * 订阅全局主题版本：系统深浅色变化或用户切换主题时，
   * 页面颜色 token 需要重新计算并重建 UI。
   */
  @StorageLink('themeVersion') themeVersion: number = 0;
  @State keyword: string = '';
  @State history: string[] = [];
  @State activeTab: number = 0;
  @State songs: Song[] = [];
  @State artists: Artist[] = [];
  @State albums: Album[] = [];
  @State playlists: Playlist[] = [];
  @State recommendSongs: Song[] = [];
  @State isLoading: boolean = false;
  @State searched: boolean = false;
  @State currentTrackId: string = '';

  private audioManager: AudioManager = AudioManager.getInstance();
  private globalData: GlobalDataManager = GlobalDataManager.getInstance();
  private debounceTimer: number = -1;

  /** 热门搜索词（运营维护的推荐词，来自后端，不要写死） */
  @State hotKeywords: HotKeyword[] = [];

  private trackListener: (track: TrackModel, index: number) => void = (track: TrackModel) => {
    this.currentTrackId = track.id;
  };

  aboutToAppear(): void {
    this.audioManager.onTrackChange(this.trackListener);
    const current: TrackModel | null = this.audioManager.getCurrentTrack();
    if (current !== null) {
      this.currentTrackId = current.id;
    }
    this.loadHistory();
    this.loadHotKeywords();
  }

  /** 加载热门搜索词；失败就保持为空（不阻塞搜索） */
  private async loadHotKeywords(): Promise<void> {
    try {
      const result = await ApiService.getHotKeywords(10);
      if (result.code === 0 && result.data) {
        this.hotKeywords = result.data;
      }
    } catch (error) {
      console.warn('加载热门搜索词失败: ' + JSON.stringify(error));
    }
  }

  aboutToDisappear(): void {
    this.audioManager.offTrackChange(this.trackListener);
    if (this.debounceTimer !== -1) {
      clearTimeout(this.debounceTimer);
      this.debounceTimer = -1;
    }
  }

  private async loadHistory(): Promise<void> {
    const saved: string[] | null = await StorageUtil.getObject<string[]>(HISTORY_KEY, null);
    this.history = saved !== null ? saved : [];
  }

  private async saveHistory(word: string): Promise<void> {
    const next: string[] = this.history.filter((item: string) => item !== word);
    next.unshift(word);
    this.history = next.length > 20 ? next.slice(0, 20) : next;
    await StorageUtil.putObject<string[]>(HISTORY_KEY, this.history);
  }

  private clearHistory(): void {
    this.history = [];
    StorageUtil.remove(HISTORY_KEY);
  }

  /** 删除单条搜索历史（长按某个词条） */
  private removeHistory(word: string): void {
    this.history = this.history.filter((item: string) => item !== word);
    if (this.history.length === 0) {
      StorageUtil.remove(HISTORY_KEY);
    } else {
      StorageUtil.putObject<string[]>(HISTORY_KEY, this.history);
    }
  }

  private onInput(value: string): void {
    this.keyword = value;
    if (this.debounceTimer !== -1) {
      clearTimeout(this.debounceTimer);
    }
    this.debounceTimer = setTimeout(() => {
      if (this.keyword.trim().length > 0) {
        this.search();
      } else {
        this.searched = false;
      }
    }, 400);
  }

  private async search(): Promise<void> {
    const word: string = this.keyword.trim();
    if (word.length === 0) {
      return;
    }
    this.isLoading = true;
    this.searched = true;
    this.saveHistory(word);
    try {
      // 契约 §3.5：type=all 一次拿四组，匹配语义是 OR（歌名/歌手名/专辑名）
      const result = await ApiService.globalSearchAll(word, GROUP_SIZE);
      if (result.code === 0 && result.data) {
        const all: SearchAll = result.data;
        this.songs = all.songs === null ? [] : all.songs;
        this.artists = all.artists === null ? [] : all.artists;
        this.albums = all.albums === null ? [] : all.albums;
        this.playlists = all.playlists === null ? [] : all.playlists;
      } else {
        this.clearResults();
      }

      if (this.hasNoResult()) {
        const fallback = await ApiService.getRecommendedSongs();
        this.recommendSongs = fallback.code === 0 && fallback.data ? fallback.data : [];
      }
    } catch (error) {
      console.error('搜索失败: ' + JSON.stringify(error));
      this.clearResults();
    } finally {
      this.isLoading = false;
    }
  }

  private clearResults(): void {
    this.songs = [];
    this.artists = [];
    this.albums = [];
    this.playlists = [];
  }

  private searchKeyword(word: string): void {
    this.keyword = word;
    this.search();
  }

  private hasNoResult(): boolean {
    return this.songs.length === 0 && this.artists.length === 0
      && this.albums.length === 0 && this.playlists.length === 0;
  }

  private play(list: Song[], song: Song, index: number): void {
    const tracks: TrackModel[] = TrackMapper.fromSongs(list);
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

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      // 隐藏节点：建立对主题版本的依赖，使深浅色切换能驱动整页重建
      Text(this.themeVersion.toString())
        .fontSize(0)
        .width(0)
        .height(0)
      Column() {
        this.buildSearchBar()

        if (!this.searched) {
          this.buildDiscovery()
        } else if (this.isLoading) {
          LoadingView({ message: '搜索中' })
            .layoutWeight(1)
        } else {
          this.buildResults()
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

  @Builder
  private buildSearchBar() {
    Row() {
      Row() {
        Image($r('app.media.search'))
          .width(16)
          .height(16)
          .opacity(0.5)
          .margin({ left: 12 })
        TextInput({ placeholder: '搜索歌曲、歌手、歌单', text: this.keyword })
          .layoutWeight(1)
          .height(40)
          .backgroundColor(Color.Transparent)
          .fontSize(ThemeUtil.getFontSize('sm'))
          .padding({ left: 8, right: 8 })
          .onChange((value: string) => this.onInput(value))
          .onSubmit(() => this.search())
        if (this.keyword.length > 0) {
          Image($r('app.media.clear'))
            .width(16)
            .height(16)
            .margin({ right: 12 })
            .onClick(() => {
              this.keyword = '';
              this.searched = false;
            })
            .clickEffect({ level: ClickEffectLevel.LIGHT })
        }
      }
      .layoutWeight(1)
      .height(42)
      .backgroundColor(ThemeUtil.getColor('surface'))
      .borderRadius(ThemeUtil.getBorderRadius('full'))

      SymbolGlyph($r('sys.symbol.chevron_left'))
        .fontSize(24)
        .fontColor([ThemeUtil.getColor('textPrimary')])
        .padding({ left: ThemeUtil.getSpacing('md') })
        .onClick(() => NavUtil.back())
        .clickEffect({ level: ClickEffectLevel.LIGHT })
    }
    .width('100%')
    .padding({ left: ThemeUtil.getSpacing('md'), right: ThemeUtil.getSpacing('md'), top: ThemeUtil.getSpacing('sm'), bottom: ThemeUtil.getSpacing('sm') })
  }

  @Builder
  private buildDiscovery() {
    Scroll() {
      Column() {
        if (this.history.length > 0) {
          Row() {
            Text('搜索历史')
              .fontSize(ThemeUtil.getFontSize('md'))
              .fontWeight(FontWeight.Bold)
              .fontColor(ThemeUtil.getColor('textPrimary'))
            Blank()
            Text('清空')
              .fontSize(ThemeUtil.getFontSize('sm'))
              .fontColor(ThemeUtil.getColor('textHint'))
              .onClick(() => this.clearHistory())
              .clickEffect({ level: ClickEffectLevel.LIGHT })
          }
          .width('100%')
          .padding({ bottom: ThemeUtil.getSpacing('sm') })

          Flex({ wrap: FlexWrap.Wrap }) {
            ForEach(this.history, (word: string) => {
              Text(word)
                .fontSize(ThemeUtil.getFontSize('sm'))
                .fontColor(ThemeUtil.getColor('textSecondary'))
                .backgroundColor(ThemeUtil.getColor('surface'))
                .padding({ left: ThemeUtil.getSpacing('md'), right: ThemeUtil.getSpacing('md'), top: 7, bottom: 7 })
                .borderRadius(ThemeUtil.getBorderRadius('full'))
                .margin({ right: ThemeUtil.getSpacing('sm'), bottom: ThemeUtil.getSpacing('sm') })
                .onClick(() => this.searchKeyword(word))
                .gesture(LongPressGesture().onAction(() => this.removeHistory(word)))
                .clickEffect({ level: ClickEffectLevel.LIGHT })
            }, (word: string) => word)
          }
          .width('100%')
          .margin({ bottom: ThemeUtil.getSpacing('md') })

          Text('长按历史词条可删除单条')
            .fontSize(ThemeUtil.getFontSize('xs'))
            .fontColor(ThemeUtil.getColor('textHint'))
            .width('100%')
            .margin({ bottom: ThemeUtil.getSpacing('lg') })
        }

        Text('热门搜索')
          .fontSize(ThemeUtil.getFontSize('md'))
          .fontWeight(FontWeight.Bold)
          .fontColor(ThemeUtil.getColor('textPrimary'))
          .width('100%')
          .textAlign(TextAlign.Start)
          .margin({ bottom: ThemeUtil.getSpacing('sm') })
          // 契约 §3.5：这是运营维护的**推荐词**，文案写"热门搜索"而不是"热搜"
        if (this.hotKeywords.length > 0) {
          Flex({ wrap: FlexWrap.Wrap }) {
            ForEach(this.hotKeywords, (item: HotKeyword, index: number) => {
              Row({ space: 6 }) {
                Text((index + 1).toString())
                  .fontSize(ThemeUtil.getFontSize('xs'))
                  .fontWeight(FontWeight.Bold)
                  .fontColor(index < 3 ? ThemeUtil.getColor('accent') : ThemeUtil.getColor('textHint'))
                Text(item.keyword)
                  .fontSize(ThemeUtil.getFontSize('sm'))
                  .fontColor(ThemeUtil.getColor('textPrimary'))
              }
              .padding({ left: ThemeUtil.getSpacing('md'), right: ThemeUtil.getSpacing('md'), top: 8, bottom: 8 })
              .backgroundColor(ThemeUtil.getColor('surface'))
              .borderRadius(ThemeUtil.getBorderRadius('full'))
              .margin({ right: ThemeUtil.getSpacing('sm'), bottom: ThemeUtil.getSpacing('sm') })
              .onClick(() => this.searchKeyword(item.keyword))
              .clickEffect({ level: ClickEffectLevel.LIGHT })
            }, (item: HotKeyword) => item.keyword)
          }
          .width('100%')
        }
      }
      .width('100%')
      .padding({ left: ThemeUtil.getSpacing('md'), right: ThemeUtil.getSpacing('md'), bottom: Layout.PAGE_BOTTOM_INSET })
    }
    .layoutWeight(1)
    .scrollBar(BarState.Off)
    .align(Alignment.Top)
  }

  @Builder
  private buildTabs() {
    Row() {
      ForEach(['歌曲', '歌手', '专辑', '歌单'], (label: string, index: number) => {
        Column() {
          Text(label)
            .fontSize(ThemeUtil.getFontSize('sm'))
            .fontWeight(this.activeTab === index ? FontWeight.Bold : FontWeight.Normal)
            .fontColor(this.activeTab === index ? ThemeUtil.getColor('primary') : ThemeUtil.getColor('textSecondary'))
          Row()
            .width(this.activeTab === index ? 24 : 0)
            .height(2.5)
            .borderRadius(2)
            .backgroundColor(ThemeUtil.getColor('primary'))
            .margin({ top: 6 })
            .animation({ duration: Motion.FAST, curve: Curve.EaseOut })
        }
        .layoutWeight(1)
        .height(46)
        .justifyContent(FlexAlign.Center)
        .onClick(() => this.activeTab = index)
        .clickEffect({ level: ClickEffectLevel.LIGHT })
      }, (label: string) => label)
    }
    .width('100%')
    .backgroundColor(ThemeUtil.getColor('background'))
  }

  @Builder
  private buildResults() {
    Column() {
      this.buildTabs()

      if (this.hasNoResult()) {
        Column() {
          Text('没有找到「' + this.keyword + '」相关内容')
            .fontSize(ThemeUtil.getFontSize('sm'))
            .fontColor(ThemeUtil.getColor('textSecondary'))
            .margin({ top: ThemeUtil.getSpacing('lg'), bottom: ThemeUtil.getSpacing('sm') })
          Text('为你推荐以下歌曲')
            .fontSize(ThemeUtil.getFontSize('xs'))
            .fontColor(ThemeUtil.getColor('textHint'))
            .margin({ bottom: ThemeUtil.getSpacing('md') })

          List() {
            ForEach(this.recommendSongs, (song: Song, index: number) => {
              ListItem() {
                SongRow({
                  song: song,
                  index: index,
                  active: this.currentTrackId === song.songId.toString(),
                  onPlay: (item: Song, itemIndex: number) => this.play(this.recommendSongs, item, itemIndex)
                })
              }
            }, (song: Song) => song.songId.toString())
          }
          .layoutWeight(1)
          .scrollBar(BarState.Off)
          .padding({ bottom: Layout.PAGE_BOTTOM_INSET })
        }
        .layoutWeight(1)
        .width('100%')
      } else if (this.activeTab === 0) {
        this.buildSongList()
      } else if (this.activeTab === 1) {
        this.buildArtistList()
      } else if (this.activeTab === 2) {
        this.buildAlbumList()
      } else {
        this.buildPlaylistList()
      }
    }
    .layoutWeight(1)
    .width('100%')
  }

  @Builder
  private buildSongList() {
    if (this.songs.length === 0) {
      EmptyView({ message: '没有匹配的歌曲' })
        .layoutWeight(1)
    } else {
      List() {
        ForEach(this.songs, (song: Song, index: number) => {
          ListItem() {
            SongRow({
              song: song,
              index: index,
              active: this.currentTrackId === song.songId.toString(),
              onPlay: (item: Song, itemIndex: number) => this.play(this.songs, item, itemIndex),
              onLike: (item: Song) => this.toggleLike(item)
            })
          }
        }, (song: Song) => song.songId.toString())
      }
      .layoutWeight(1)
      .scrollBar(BarState.Off)
      .divider({ strokeWidth: 1, color: ThemeUtil.getColor('divider'), startMargin: 76, endMargin: ThemeUtil.getSpacing('md') })
      .padding({ bottom: Layout.PAGE_BOTTOM_INSET })
    }
  }

  @Builder
  private buildAlbumList() {
    if (this.albums.length === 0) {
      EmptyView({ message: '没有匹配的专辑' })
        .layoutWeight(1)
    } else {
      List() {
        ForEach(this.albums, (album: Album) => {
          ListItem() {
            Row() {
              Image(SafeUtil.image(album.coverUrl, $r('app.media.default_cover')))
                .width(56)
                .height(56)
                .borderRadius(ThemeUtil.getBorderRadius('md'))
                .objectFit(ImageFit.Cover)
                .backgroundColor(ThemeUtil.getColor('surfaceVariant'))
              Column() {
                // 专辑名原样展示（可能带未闭合括号，契约 §8 要求不清洗）
                Text(album.title)
                  .fontSize(ThemeUtil.getFontSize('md'))
                  .fontColor(ThemeUtil.getColor('textPrimary'))
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                Text(SafeUtil.text(album.artistName) + ' · ' + album.songCount.toString() + ' 首')
                  .fontSize(ThemeUtil.getFontSize('xs'))
                  .fontColor(ThemeUtil.getColor('textHint'))
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .margin({ top: 4 })
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)
              .margin({ left: ThemeUtil.getSpacing('md') })
            }
            .width('100%')
            .height(76)
            .padding({ left: ThemeUtil.getSpacing('md'), right: ThemeUtil.getSpacing('md') })
            .onClick(() => NavUtil.push('pages/Album/AlbumDetailPage', { albumId: album.albumId }))
            .clickEffect({ level: ClickEffectLevel.LIGHT })
          }
        }, (album: Album) => album.albumId.toString())
      }
      .layoutWeight(1)
      .scrollBar(BarState.Off)
      .padding({ bottom: Layout.PAGE_BOTTOM_INSET })
    }
  }

  @Builder
  private buildArtistList() {
    if (this.artists.length === 0) {
      EmptyView({ message: '没有匹配的歌手' })
        .layoutWeight(1)
    } else {
      List() {
        ForEach(this.artists, (artist: Artist) => {
          ListItem() {
            Row() {
              Image(SafeUtil.image(artist.avatar, $r('app.media.default_avatar')))
                .width(52)
                .height(52)
                .borderRadius(ThemeUtil.getBorderRadius('full'))
                .objectFit(ImageFit.Cover)
                .backgroundColor(ThemeUtil.getColor('surfaceVariant'))
              Text(artist.artistName)
                .fontSize(ThemeUtil.getFontSize('md'))
                .fontColor(ThemeUtil.getColor('textPrimary'))
                .layoutWeight(1)
                .margin({ left: ThemeUtil.getSpacing('md') })
              Image($r('app.media.arrow_right'))
                .width(16)
                .height(16)
                .opacity(0.45)
            }
            .width('100%')
            .height(72)
            .padding({ left: ThemeUtil.getSpacing('md'), right: ThemeUtil.getSpacing('md') })
            .onClick(() => NavUtil.push('pages/Artist/ArtistDetailPage', { artistId: artist.artistId }))
            .clickEffect({ level: ClickEffectLevel.LIGHT })
          }
        }, (artist: Artist) => artist.artistId.toString())
      }
      .layoutWeight(1)
      .scrollBar(BarState.Off)
      .divider({ strokeWidth: 1, color: ThemeUtil.getColor('divider'), startMargin: 80, endMargin: ThemeUtil.getSpacing('md') })
      .padding({ bottom: Layout.PAGE_BOTTOM_INSET })
    }
  }

  @Builder
  private buildPlaylistList() {
    if (this.playlists.length === 0) {
      EmptyView({ message: '没有匹配的歌单' })
        .layoutWeight(1)
    } else {
      List() {
        ForEach(this.playlists, (playlist: Playlist) => {
          ListItem() {
            Row() {
              Image(SafeUtil.image(playlist.coverUrl, $r('app.media.default_cover')))
                .width(56)
                .height(56)
                .borderRadius(ThemeUtil.getBorderRadius('md'))
                .objectFit(ImageFit.Cover)
                .backgroundColor(ThemeUtil.getColor('surfaceVariant'))
              Text(playlist.title)
                .fontSize(ThemeUtil.getFontSize('md'))
                .fontColor(ThemeUtil.getColor('textPrimary'))
                .maxLines(2)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .layoutWeight(1)
                .margin({ left: ThemeUtil.getSpacing('md') })
              Image($r('app.media.arrow_right'))
                .width(16)
                .height(16)
                .opacity(0.45)
            }
            .width('100%')
            .height(76)
            .padding({ left: ThemeUtil.getSpacing('md'), right: ThemeUtil.getSpacing('md') })
            .onClick(() => NavUtil.push('pages/PlaylistDetail/PlaylistDetailPage', { playlistId: playlist.playlistId }))
            .clickEffect({ level: ClickEffectLevel.LIGHT })
          }
        }, (playlist: Playlist) => playlist.playlistId.toString())
      }
      .layoutWeight(1)
      .scrollBar(BarState.Off)
      .divider({ strokeWidth: 1, color: ThemeUtil.getColor('divider'), startMargin: 84, endMargin: ThemeUtil.getSpacing('md') })
      .padding({ bottom: Layout.PAGE_BOTTOM_INSET })
    }
  }
}
