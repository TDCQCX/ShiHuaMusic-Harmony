/**
 * 我的喜欢：收藏歌曲列表
 */
import { ThemeUtil, Layout, Motion } from '../../utils/ThemeUtil';
import { NavUtil } from '../../utils/NavUtil';
import { ApiService } from '../../api/ApiService';
import { AudioManager } from '../../utils/AudioManager';
import { GlobalDataManager } from '../../utils/GlobalDataManager';
import { TrackMapper } from '../../utils/TrackMapper';
import { SongUtil } from '../../utils/SongUtil';
import { Song, SongQuery, TrackModel, songItems, pageTotal } from '../../types/common';
import { SongRow } from '../../components/SongRow';
import { NavBar } from '../../components/common/NavBar';
import { BottomPlayer } from '../../components/BottomPlayer';
import { LoadingView } from '../../components/common/LoadingView';
import { EmptyView } from '../../components/common/EmptyView';

@Entry
@Component
struct MyFavoritesPage {
  /**
   * 订阅全局主题版本：系统深浅色变化或用户切换主题时，
   * 页面颜色 token 需要重新计算并重建 UI。
   */
  @StorageLink('themeVersion') themeVersion: number = 0;
  @State songs: Song[] = [];
  @State isLoading: boolean = true;
  @State loadingMore: boolean = false;
  @State total: number = 0;
  @State currentTrackId: string = '';

  private currentPage: number = 1;
  private readonly PAGE_SIZE: number = 20;
  private audioManager: AudioManager = AudioManager.getInstance();
  private globalData: GlobalDataManager = GlobalDataManager.getInstance();

  private trackListener: (track: TrackModel, index: number) => void = (track: TrackModel) => {
    this.currentTrackId = track.id;
  };

  aboutToAppear(): void {
    if (!this.globalData.getIsLoggedIn()) {
      NavUtil.push('pages/Login/LoginPage');
      return;
    }
    this.audioManager.onTrackChange(this.trackListener);
    const current: TrackModel | null = this.audioManager.getCurrentTrack();
    if (current !== null) {
      this.currentTrackId = current.id;
    }
    this.load(true);
  }

  aboutToDisappear(): void {
    this.audioManager.offTrackChange(this.trackListener);
  }

  private async load(reset: boolean): Promise<void> {
    if (reset) {
      this.isLoading = true;
      this.currentPage = 1;
    } else {
      this.loadingMore = true;
    }
    try {
      const query: SongQuery = {
        pageNum: this.currentPage,
        pageSize: this.PAGE_SIZE,
        songName: undefined,
        artistName: undefined,
        album: undefined
      };
      const result = await ApiService.getFavoriteSongs(query);
      if (result.code === 0 && result.data) {
        this.total = pageTotal(result.data);
        const list: Song[] = songItems(result.data);
        this.songs = reset ? list : this.songs.concat(list);
      }
    } catch (error) {
      console.error('加载收藏歌曲失败: ' + JSON.stringify(error));
    } finally {
      this.isLoading = false;
      this.loadingMore = false;
    }
  }

  private play(song: Song, index: number): void {
    const tracks: TrackModel[] = TrackMapper.fromSongs(this.songs);
    this.audioManager.setTrackList(tracks, index);
    this.audioManager.play(index);
    if (index >= 0 && index < tracks.length) {
      this.globalData.addRecentPlay(tracks[index]);
    }
  }

  private async unlike(song: Song): Promise<void> {
    try {
      const result = await ApiService.cancelCollectSong(song.songId);
      if (result.code === 0) {
        this.songs = SongUtil.removeById(this.songs, song.songId);
        this.total = Math.max(0, this.total - 1);
        this.audioManager.setLikeStatus(song.songId, 0);
      }
    } catch (error) {
      console.error('取消收藏失败: ' + JSON.stringify(error));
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
      NavBar({ title: '我的喜欢' })

      if (this.isLoading) {
        LoadingView({ message: '加载中' })
          .layoutWeight(1)
      } else if (this.songs.length === 0) {
        EmptyView({
          message: '还没有喜欢的歌曲',
          subMessage: '去发现页听听看',
          actionText: '去发现',
          onAction: () => NavUtil.back()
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
                onPlay: (item: Song, itemIndex: number) => this.play(item, itemIndex),
                onLike: (item: Song) => this.unlike(item)
              })
            }
          }, (song: Song) => song.songId.toString())
        }
        .layoutWeight(1)
        .scrollBar(BarState.Off)
        .divider({ strokeWidth: 1, color: ThemeUtil.getColor('divider'), startMargin: 76, endMargin: ThemeUtil.getSpacing('md') })
        .padding({ bottom: Layout.PAGE_BOTTOM_INSET })
        .onReachEnd(() => {
          if (!this.isLoading && !this.loadingMore && this.songs.length < this.total) {
            this.currentPage++;
            this.load(false);
          }
        })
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
