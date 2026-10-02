/**
 * 歌手详情：资料卡 + 全部歌曲
 */
import { ThemeUtil, Layout, Motion } from '../../utils/ThemeUtil';
import { SafeUtil } from '../../utils/SafeUtil';
import { NavUtil } from '../../utils/NavUtil';
import { ApiService } from '../../api/ApiService';
import { AudioManager } from '../../utils/AudioManager';
import { GlobalDataManager } from '../../utils/GlobalDataManager';
import { TrackMapper } from '../../utils/TrackMapper';
import { ArtistDetail, NavParams, Song, TrackModel } from '../../types/common';
import { SongRow } from '../../components/SongRow';
import { NavBar } from '../../components/common/NavBar';
import { BottomPlayer } from '../../components/BottomPlayer';
import { LoadingView } from '../../components/common/LoadingView';
import { EmptyView } from '../../components/common/EmptyView';
import { ErrorView } from '../../components/common/ErrorView';

@Entry
@Component
struct ArtistDetailPage {
  /**
   * 订阅全局主题版本：系统深浅色变化或用户切换主题时，
   * 页面颜色 token 需要重新计算并重建 UI。
   */
  @StorageLink('themeVersion') themeVersion: number = 0;
  @State artist: ArtistDetail | null = null;
  @State isLoading: boolean = true;
  @State errorMessage: string = '';
  @State currentTrackId: string = '';

  private artistId: number = 0;
  private audioManager: AudioManager = AudioManager.getInstance();
  private globalData: GlobalDataManager = GlobalDataManager.getInstance();

  private trackListener: (track: TrackModel, index: number) => void = (track: TrackModel) => {
    this.currentTrackId = track.id;
  };

  aboutToAppear(): void {
    const params = NavUtil.getParams() as NavParams;
    if (params !== null && params !== undefined && params.artistId !== undefined) {
      this.artistId = params.artistId;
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
    this.isLoading = true;
    this.errorMessage = '';
    try {
      const result = await ApiService.getArtistDetail(this.artistId);
      if (result.code === 0 && result.data) {
        this.artist = result.data;
      } else {
        this.errorMessage = result.message;
      }
    } catch (error) {
      this.errorMessage = (error as Error).message;
    } finally {
      this.isLoading = false;
    }
  }

  private play(song: Song, index: number): void {
    const artist = this.artist;
    if (artist === null) {
      return;
    }
    const tracks: TrackModel[] = TrackMapper.fromSongs(artist.songs);
    this.audioManager.setTrackList(tracks, index);
    this.audioManager.play(index);
    if (index >= 0 && index < tracks.length) {
      this.globalData.addRecentPlay(tracks[index]);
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
      NavBar({ title: '歌手详情' })

      if (this.isLoading) {
        LoadingView({ message: '加载中' })
          .layoutWeight(1)
      } else if (this.artist === null) {
        ErrorView({ message: '无法加载歌手信息', subMessage: this.errorMessage, onRetry: () => this.load() })
          .layoutWeight(1)
      } else {
        List() {
          ListItem() {
            this.buildProfile()
          }
          ListItem() {
            Row() {
              Text('全部歌曲')
                .fontSize(ThemeUtil.getFontSize('lg'))
                .fontWeight(FontWeight.Bold)
                .fontColor(ThemeUtil.getColor('textPrimary'))
              Blank()
              // 契约 §4.6：albumCount 无专辑时为 0（不是 null）；有这个入口才能进专辑维度
              if (this.artist !== null && this.artist.albumCount !== undefined && this.artist.albumCount > 0) {
                Row({ space: 3 }) {
                  Text(this.artist.albumCount.toString() + ' 张专辑')
                    .fontSize(ThemeUtil.getFontSize('xs'))
                    .fontColor(ThemeUtil.getColor('primary'))
                  Image($r('app.media.arrow_right'))
                    .width(11)
                    .height(11)
                    .opacity(0.8)
                }
                .padding({ left: ThemeUtil.getSpacing('sm'), right: ThemeUtil.getSpacing('sm'), top: 4, bottom: 4 })
                .backgroundColor(ThemeUtil.hexToRgba(ThemeUtil.getColor('primary'), 0.10))
                .borderRadius(ThemeUtil.getBorderRadius('full'))
                .margin({ right: ThemeUtil.getSpacing('sm') })
                .onClick(() => {
                  if (this.artist !== null) {
                    NavUtil.push('pages/Album/AlbumListPage', {
                      artistId: this.artist.artistId,
                      artistName: this.artist.artistName
                    });
                  }
                })
                .clickEffect({ level: ClickEffectLevel.LIGHT })
              }
              Text(this.artist !== null ? this.artist.songs.length.toString() + ' 首' : '')
                .fontSize(ThemeUtil.getFontSize('xs'))
                .fontColor(ThemeUtil.getColor('textHint'))
            }
            .width('100%')
            .padding({ left: ThemeUtil.getSpacing('md'), right: ThemeUtil.getSpacing('md'), top: ThemeUtil.getSpacing('lg'), bottom: ThemeUtil.getSpacing('sm') })
          }

          if (this.artist !== null && this.artist.songs.length > 0) {
            ForEach(this.artist.songs, (song: Song, index: number) => {
              ListItem() {
                SongRow({
                  song: song,
                  index: index,
                  active: this.currentTrackId === song.songId.toString(),
                  onPlay: (item: Song, itemIndex: number) => this.play(item, itemIndex)
                })
              }
            }, (song: Song) => song.songId.toString())
          } else {
            ListItem() {
              EmptyView({ message: '暂无歌曲' })
                .height(220)
            }
          }
        }
        .layoutWeight(1)
        .scrollBar(BarState.Off)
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

  @Builder
  private buildProfile() {
    Column() {
      Row() {
        Image(SafeUtil.image(this.artist !== null ? this.artist.avatar : null, $r('app.media.default_avatar')))
          .width(88)
          .height(88)
          .borderRadius(ThemeUtil.getBorderRadius('full'))
          .objectFit(ImageFit.Cover)
          .backgroundColor(ThemeUtil.getColor('surfaceVariant'))
          .shadow(ThemeUtil.elevation(2))

        Column() {
          Text(this.artist !== null ? this.artist.artistName : '')
            .fontSize(ThemeUtil.getFontSize('xl'))
            .fontWeight(FontWeight.Bold)
            .fontColor(ThemeUtil.getColor('textPrimary'))
          if (this.artist !== null && SafeUtil.hasText(this.artist.area)) {
            Text('地区：' + SafeUtil.text(this.artist.area))
              .fontSize(ThemeUtil.getFontSize('sm'))
              .fontColor(ThemeUtil.getColor('textSecondary'))
              .margin({ top: 6 })
          }
          if (this.artist !== null && SafeUtil.hasText(this.artist.birth)) {
            Text('生日：' + SafeUtil.text(this.artist.birth))
              .fontSize(ThemeUtil.getFontSize('sm'))
              .fontColor(ThemeUtil.getColor('textSecondary'))
              .margin({ top: 4 })
          }
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)
        .margin({ left: ThemeUtil.getSpacing('md') })
      }
      .width('100%')

      if (this.artist !== null && SafeUtil.hasText(this.artist.introduction)) {
        Text(SafeUtil.text(this.artist.introduction))
          .fontSize(ThemeUtil.getFontSize('sm'))
          .fontColor(ThemeUtil.getColor('textSecondary'))
          .lineHeight(21)
          .maxLines(6)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
          .margin({ top: ThemeUtil.getSpacing('md') })
      }
    }
    .width('100%')
    .padding(ThemeUtil.getSpacing('md'))
  }
}
