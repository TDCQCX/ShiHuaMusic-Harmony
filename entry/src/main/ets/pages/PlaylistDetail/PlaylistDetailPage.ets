/**
 * 歌单详情：头图信息 + 播放全部/收藏 + 歌曲与评论切换
 *
 * 注意：后端 PlaylistDetailVO 的收藏状态字段是 likeStatus（不是 isCollected）。
 */
import { ThemeUtil, Motion, Layout } from '../../utils/ThemeUtil';
import { SafeUtil } from '../../utils/SafeUtil';
import { NavUtil } from '../../utils/NavUtil';
import { ApiService } from '../../api/ApiService';
import { AudioManager } from '../../utils/AudioManager';
import { GlobalDataManager } from '../../utils/GlobalDataManager';
import { TrackMapper } from '../../utils/TrackMapper';
import { FormatUtil } from '../../utils/FormatUtil';
import { Comment, NavParams, PlaylistDetail, Song, TrackModel } from '../../types/common';
import { SongRow } from '../../components/SongRow';
import { NavBar } from '../../components/common/NavBar';
import { BottomPlayer } from '../../components/BottomPlayer';
import { LoadingView } from '../../components/common/LoadingView';
import { EmptyView } from '../../components/common/EmptyView';
import { ErrorView } from '../../components/common/ErrorView';

@Entry
@Component
struct PlaylistDetailPage {
  /**
   * 订阅全局主题版本：系统深浅色变化或用户切换主题时，
   * 页面颜色 token 需要重新计算并重建 UI。
   */
  @StorageLink('themeVersion') themeVersion: number = 0;
  @State playlist: PlaylistDetail | null = null;
  @State isLoading: boolean = true;
  @State errorMessage: string = '';
  @State activeTab: number = 0;
  @State commentInput: string = '';
  @State submitting: boolean = false;
  @State currentTrackId: string = '';

  private playlistId: number = 0;
  private audioManager: AudioManager = AudioManager.getInstance();
  private globalData: GlobalDataManager = GlobalDataManager.getInstance();

  private trackListener: (track: TrackModel, index: number) => void = (track: TrackModel) => {
    this.currentTrackId = track.id;
  };

  aboutToAppear(): void {
    const params = NavUtil.getParams() as NavParams;
    if (params !== null && params !== undefined && params.playlistId !== undefined) {
      this.playlistId = params.playlistId;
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
      const result = await ApiService.getPlaylistDetail(this.playlistId);
      if (result.code === 0 && result.data) {
        this.playlist = result.data;
      } else {
        this.errorMessage = result.message;
      }
    } catch (error) {
      this.errorMessage = (error as Error).message;
    } finally {
      this.isLoading = false;
    }
  }

  private isCollected(): boolean {
    return this.playlist !== null && this.playlist.likeStatus === 1;
  }

  private playAll(): void {
    const detail = this.playlist;
    if (detail === null || detail.songs.length === 0) {
      return;
    }
    const tracks: TrackModel[] = TrackMapper.fromSongs(detail.songs);
    this.audioManager.setTrackList(tracks, 0);
    this.audioManager.play(0);
    this.globalData.addRecentPlay(tracks[0]);
  }

  private playSong(song: Song, index: number): void {
    const detail = this.playlist;
    if (detail === null) {
      return;
    }
    const tracks: TrackModel[] = TrackMapper.fromSongs(detail.songs);
    this.audioManager.setTrackList(tracks, index);
    this.audioManager.play(index);
    if (index >= 0 && index < tracks.length) {
      this.globalData.addRecentPlay(tracks[index]);
    }
  }

  private async toggleCollect(): Promise<void> {
    if (!this.globalData.getIsLoggedIn()) {
      NavUtil.push('pages/Login/LoginPage');
      return;
    }
    const detail = this.playlist;
    if (detail === null) {
      return;
    }
    const nextStatus: number = detail.likeStatus === 1 ? 0 : 1;
    try {
      const result = nextStatus === 1
        ? await ApiService.collectPlaylist(this.playlistId)
        : await ApiService.cancelCollectPlaylist(this.playlistId);
      if (result.code === 0) {
        detail.likeStatus = nextStatus;
        this.refresh();
      }
    } catch (error) {
      console.error('收藏歌单失败: ' + JSON.stringify(error));
    }
  }

  private refresh(): void {
    const snapshot: PlaylistDetail | null = this.playlist;
    this.playlist = null;
    this.playlist = snapshot;
  }

  private async submitComment(): Promise<void> {
    if (!this.globalData.getIsLoggedIn()) {
      NavUtil.push('pages/Login/LoginPage');
      return;
    }
    const content: string = this.commentInput.trim();
    if (content.length === 0) {
      return;
    }
    this.submitting = true;
    try {
      const result = await ApiService.addPlaylistComment(this.playlistId, content);
      if (result.code === 0) {
        this.commentInput = '';
        await this.load();
        this.activeTab = 1;
      }
    } catch (error) {
      console.error('发表评论失败: ' + JSON.stringify(error));
    } finally {
      this.submitting = false;
    }
  }

  /**
   * 点赞 / 取消点赞。
   * 后端两个接口均已幂等，CommentVO 回填了 liked，无需客户端防重；
   * 本地按 liked 取反更新，避免整页重载导致列表跳动。
   */
  private async toggleCommentLike(comment: Comment): Promise<void> {
    if (!this.globalData.getIsLoggedIn()) {
      NavUtil.push('pages/Login/LoginPage');
      return;
    }
    const playlist: PlaylistDetail | null = this.playlist;
    if (playlist === null) {
      return;
    }
    const wasLiked: boolean = comment.liked;
    try {
      const result = wasLiked
        ? await ApiService.cancelLikeComment(comment.commentId)
        : await ApiService.likeComment(comment.commentId);
      if (result.code === 0) {
        playlist.comments = playlist.comments.map((item: Comment) => {
          if (item.commentId === comment.commentId) {
            item.liked = !wasLiked;
            item.likeCount = Math.max(0, item.likeCount + (wasLiked ? -1 : 1));
          }
          return item;
        });
        this.playlist = playlist;
      }
    } catch (error) {
      console.error('点赞操作失败: ' + JSON.stringify(error));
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
      NavBar({ title: '歌单详情' })

      if (this.isLoading) {
        LoadingView({ message: '加载中' })
          .layoutWeight(1)
      } else if (this.playlist === null) {
        ErrorView({ message: '无法加载歌单', subMessage: this.errorMessage, onRetry: () => this.load() })
          .layoutWeight(1)
      } else {
        List() {
          ListItem() {
            this.buildHeader()
          }
          ListItem() {
            this.buildTabs()
          }

          if (this.activeTab === 0) {
            if (this.playlist.songs.length === 0) {
              ListItem() {
                EmptyView({ message: '歌单里还没有歌曲' })
                  .height(220)
              }
            } else {
              ForEach(this.playlist.songs, (song: Song, index: number) => {
                ListItem() {
                  SongRow({
                    song: song,
                    index: index,
                    active: this.currentTrackId === song.songId.toString(),
                    onPlay: (item: Song, itemIndex: number) => this.playSong(item, itemIndex)
                  })
                }
              }, (song: Song) => song.songId.toString())
            }
          } else {
            ListItem() {
              this.buildCommentComposer()
            }
            if (this.playlist.comments.length === 0) {
              ListItem() {
                EmptyView({ message: '还没有评论', subMessage: '来说点什么吧' })
                  .height(200)
              }
            } else {
              ForEach(this.playlist.comments, (comment: Comment) => {
                ListItem() {
                  this.commentItem(comment)
                }
              }, (comment: Comment) => comment.commentId.toString())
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
  private buildHeader() {
    Column() {
      Row() {
        Image(SafeUtil.image(this.playlist !== null ? this.playlist.coverUrl : null, $r('app.media.default_cover')))
          .width(118)
          .height(118)
          .borderRadius(ThemeUtil.getBorderRadius('lg'))
          .objectFit(ImageFit.Cover)
          .backgroundColor(ThemeUtil.getColor('surfaceVariant'))
          .shadow(ThemeUtil.elevation(2))

        Column() {
          Text(this.playlist !== null ? this.playlist.title : '')
            .fontSize(ThemeUtil.getFontSize('lg'))
            .fontWeight(FontWeight.Bold)
            .fontColor(ThemeUtil.getColor('textPrimary'))
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })

          Text('ShiHua Music')
            .fontSize(ThemeUtil.getFontSize('xs'))
            .fontColor(ThemeUtil.getColor('textHint'))
            .margin({ top: ThemeUtil.getSpacing('sm') })

          Text(this.playlist !== null ? this.playlist.songs.length.toString() + ' 首歌曲' : '')
            .fontSize(ThemeUtil.getFontSize('xs'))
            .fontColor(ThemeUtil.getColor('textHint'))
            .margin({ top: 4 })

          Row({ space: ThemeUtil.getSpacing('sm') }) {
            Row({ space: 5 }) {
              Image($r('app.media.play'))
                .width(13)
                .height(13)
              Text('播放全部')
                .fontSize(ThemeUtil.getFontSize('xs'))
            }
            .height(34)
            .padding({ left: ThemeUtil.getSpacing('md'), right: ThemeUtil.getSpacing('md') })
            .backgroundColor(ThemeUtil.getColor('primary'))
            .borderRadius(ThemeUtil.getBorderRadius('full'))
            .onClick(() => this.playAll())
            .clickEffect({ level: ClickEffectLevel.LIGHT })

            Row({ space: 5 }) {
              Image(this.isCollected() ? $r('app.media.like_active') : $r('app.media.like'))
                .width(14)
                .height(14)
              Text(this.isCollected() ? '已收藏' : '收藏')
                .fontSize(ThemeUtil.getFontSize('xs'))
                .fontColor(this.isCollected() ? ThemeUtil.getColor('primary') : ThemeUtil.getColor('textPrimary'))
            }
            .height(34)
            .padding({ left: ThemeUtil.getSpacing('md'), right: ThemeUtil.getSpacing('md') })
            .backgroundColor(ThemeUtil.getColor('surfaceVariant'))
            .borderRadius(ThemeUtil.getBorderRadius('full'))
            .onClick(() => this.toggleCollect())
            .clickEffect({ level: ClickEffectLevel.LIGHT })
          }
          .margin({ top: ThemeUtil.getSpacing('md') })
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)
        .margin({ left: ThemeUtil.getSpacing('md') })
      }
      .width('100%')

      if (this.playlist !== null && SafeUtil.hasText(this.playlist.introduction)) {
        Text(SafeUtil.text(this.playlist.introduction))
          .fontSize(ThemeUtil.getFontSize('sm'))
          .fontColor(ThemeUtil.getColor('textSecondary'))
          .lineHeight(21)
          .maxLines(3)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
          .margin({ top: ThemeUtil.getSpacing('md') })
      }
    }
    .width('100%')
    .padding(ThemeUtil.getSpacing('md'))
  }

  @Builder
  private buildTabs() {
    Row() {
      ForEach(['歌曲', '评论'], (label: string, index: number) => {
        Column() {
          Text(label + (index === 0 && this.playlist !== null
            ? ' (' + this.playlist.songs.length.toString() + ')'
            : (index === 1 && this.playlist !== null ? ' (' + this.playlist.comments.length.toString() + ')' : '')))
            .fontSize(ThemeUtil.getFontSize('md'))
            .fontWeight(this.activeTab === index ? FontWeight.Bold : FontWeight.Normal)
            .fontColor(this.activeTab === index ? ThemeUtil.getColor('primary') : ThemeUtil.getColor('textSecondary'))
          Row()
            .width(this.activeTab === index ? 28 : 0)
            .height(2.5)
            .borderRadius(2)
            .backgroundColor(ThemeUtil.getColor('primary'))
            .margin({ top: 6 })
            .animation({ duration: Motion.FAST, curve: Curve.EaseOut })
        }
        .layoutWeight(1)
        .height(48)
        .justifyContent(FlexAlign.Center)
        .onClick(() => this.activeTab = index)
        .clickEffect({ level: ClickEffectLevel.LIGHT })
      }, (label: string) => label)
    }
    .width('100%')
    .margin({ bottom: ThemeUtil.getSpacing('sm') })
  }

  @Builder
  private buildCommentComposer() {
    Column() {
      TextArea({ placeholder: '说点什么吧', text: this.commentInput })
        .width('100%')
        .height(78)
        .backgroundColor(ThemeUtil.getColor('surface'))
        .borderRadius(ThemeUtil.getBorderRadius('md'))
        .onChange((value: string) => this.commentInput = value)

      Row() {
        Blank()
        Button(this.submitting ? '发布中' : '发布')
          .height(36)
          .fontSize(ThemeUtil.getFontSize('sm'))
          .fontColor(ThemeUtil.getColor('onPrimary'))
          .backgroundColor(ThemeUtil.getColor('primary'))
          .borderRadius(ThemeUtil.getBorderRadius('full'))
          .padding({ left: ThemeUtil.getSpacing('lg'), right: ThemeUtil.getSpacing('lg') })
          .enabled(!this.submitting && this.commentInput.trim().length > 0)
          .onClick(() => this.submitComment())
      }
      .width('100%')
      .margin({ top: ThemeUtil.getSpacing('sm') })
    }
    .width('100%')
    .padding({ left: ThemeUtil.getSpacing('md'), right: ThemeUtil.getSpacing('md'), bottom: ThemeUtil.getSpacing('sm') })
  }

  @Builder
  private commentItem(comment: Comment) {
    Row() {
      Image(SafeUtil.image(comment.userAvatar, $r('app.media.default_avatar')))
        .width(40)
        .height(40)
        .borderRadius(ThemeUtil.getBorderRadius('full'))
        .objectFit(ImageFit.Cover)
        .backgroundColor(ThemeUtil.getColor('surfaceVariant'))

      Column() {
        Text(comment.username)
          .fontSize(ThemeUtil.getFontSize('sm'))
          .fontWeight(FontWeight.Medium)
          .fontColor(ThemeUtil.getColor('textSecondary'))
        Text(comment.content)
          .fontSize(ThemeUtil.getFontSize('sm'))
          .fontColor(ThemeUtil.getColor('textPrimary'))
          .margin({ top: 5 })
        Row() {
          Text(FormatUtil.formatDateTimeText(comment.createTime))
            .fontSize(ThemeUtil.getFontSize('xs'))
            .fontColor(ThemeUtil.getColor('textHint'))
          Blank()
          Row({ space: 4 }) {
            SymbolGlyph(comment.liked ? $r('sys.symbol.heart_fill') : $r('sys.symbol.heart'))
              .fontSize(14)
              .fontColor([comment.liked
                ? ThemeUtil.getColor('accent') : ThemeUtil.getColor('textHint')])
            Text(comment.likeCount.toString())
              .fontSize(ThemeUtil.getFontSize('xs'))
              .fontColor(comment.liked
                ? ThemeUtil.getColor('accent') : ThemeUtil.getColor('textHint'))
          }
          .onClick(() => this.toggleCommentLike(comment))
          .clickEffect({ level: ClickEffectLevel.LIGHT })
        }
        .width('100%')
        .margin({ top: 6 })
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
      .margin({ left: ThemeUtil.getSpacing('sm') })
    }
    .width('100%')
    .padding(ThemeUtil.getSpacing('md'))
  }
}
