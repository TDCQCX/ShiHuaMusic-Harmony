/**
 * 我的评论
 *
 * 数据来自 /comment/getUserComments（需登录，带分页）：
 * - 后端 UserCommentVO 已带出被评论对象的名字与封面，无需再按 id 请求详情；
 * - 按 type 分支渲染并跳转：0-歌曲（进歌曲评论页）、1-歌单（进歌单详情）。
 */
import { ThemeUtil, Layout, Motion } from '../../utils/ThemeUtil';
import { SafeUtil } from '../../utils/SafeUtil';
import { NavUtil } from '../../utils/NavUtil';
import { ApiService } from '../../api/ApiService';
import { FormatUtil } from '../../utils/FormatUtil';
import { GlobalDataManager } from '../../utils/GlobalDataManager';
import { UserComment, userCommentItems } from '../../types/common';
import { NavBar } from '../../components/common/NavBar';
import { BottomPlayer } from '../../components/BottomPlayer';
import { LoadingView } from '../../components/common/LoadingView';
import { EmptyView } from '../../components/common/EmptyView';

const PAGE_SIZE: number = 20;

@Entry
@Component
struct MyCommentsPage {
  /**
   * 订阅全局主题版本：系统深浅色变化或用户切换主题时，
   * 页面颜色 token 需要重新计算并重建 UI。
   */
  @StorageLink('themeVersion') themeVersion: number = 0;
  @State comments: UserComment[] = [];
  @State activeTab: number = 0;
  @State isLoading: boolean = true;
  @State loadingMore: boolean = false;
  @State refreshing: boolean = false;
  @State total: number = 0;

  private currentPage: number = 1;
  private globalData: GlobalDataManager = GlobalDataManager.getInstance();
  private readonly tabs: string[] = ['全部', '歌曲', '歌单'];

  aboutToAppear(): void {
    if (!this.globalData.getIsLoggedIn()) {
      NavUtil.push('pages/Login/LoginPage');
      return;
    }
    this.load(true);
  }

  /** 当前页签对应的后端 type：不传为全部 */
  private currentType(): number | undefined {
    if (this.activeTab === 1) {
      return 0;
    }
    if (this.activeTab === 2) {
      return 1;
    }
    return undefined;
  }

  private async load(reset: boolean): Promise<void> {
    if (reset) {
      this.isLoading = true;
      this.currentPage = 1;
    } else {
      this.loadingMore = true;
    }
    try {
      const result = await ApiService.getUserComments(this.currentPage, PAGE_SIZE, this.currentType());
      if (result.code === 0) {
        const list: UserComment[] = userCommentItems(result.data);
        this.total = result.data !== undefined && result.data !== null ? result.data.total : 0;
        this.comments = reset ? list : this.comments.concat(list);
      }
    } catch (error) {
      console.error('加载我的评论失败: ' + JSON.stringify(error));
    } finally {
      this.isLoading = false;
      this.loadingMore = false;
      this.refreshing = false;
    }
  }

  private switchTab(index: number): void {
    if (this.activeTab === index) {
      return;
    }
    this.activeTab = index;
    this.comments = [];
    this.load(true);
  }

  private onRefresh(): void {
    this.refreshing = true;
    this.load(true);
  }

  /** 评论对象标题：歌曲显示「歌名 · 歌手」，歌单显示歌单名 */
  private targetTitle(comment: UserComment): string {
    if (comment.type === 1) {
      return SafeUtil.hasText(comment.playlistTitle) ? SafeUtil.text(comment.playlistTitle) : '歌单';
    }
    const name: string = SafeUtil.text(comment.songName);
    const artist: string = SafeUtil.text(comment.artistName);
    if (SafeUtil.hasText(artist)) {
      return SafeUtil.hasText(name) ? name + ' · ' + artist : artist;
    }
    return SafeUtil.hasText(name) ? name : '歌曲';
  }

  private targetCover(comment: UserComment, fallback: Resource): string | Resource {
    return comment.type === 1
      ? SafeUtil.image(comment.playlistCoverUrl, fallback)
      : SafeUtil.image(comment.songCoverUrl, fallback);
  }

  /** 点击评论条目：跳到被评论的歌曲或歌单 */
  private openTarget(comment: UserComment): void {
    if (comment.type === 1) {
      if (comment.playlistId !== null && comment.playlistId !== undefined) {
        NavUtil.push('pages/PlaylistDetail/PlaylistDetailPage', { playlistId: comment.playlistId });
      }
      return;
    }
    if (comment.songId !== null && comment.songId !== undefined) {
      NavUtil.push('pages/PlayDetail/SongCommentPage', { songId: comment.songId });
    }
  }

  /** 点赞 / 取消点赞：后端已幂等，按 liked 决定方向即可 */
  private async toggleLike(comment: UserComment): Promise<void> {
    if (!this.globalData.getIsLoggedIn()) {
      NavUtil.push('pages/Login/LoginPage');
      return;
    }
    const wasLiked: boolean = comment.liked;
    try {
      const result = wasLiked
        ? await ApiService.cancelLikeComment(comment.commentId)
        : await ApiService.likeComment(comment.commentId);
      if (result.code === 0) {
        this.comments = this.comments.map((item: UserComment) => {
          if (item.commentId === comment.commentId) {
            item.liked = !wasLiked;
            item.likeCount = wasLiked ? Math.max(0, item.likeCount - 1) : item.likeCount + 1;
          }
          return item;
        });
        if (wasLiked) {
          this.showToast('已取消点赞');
        }
      }
    } catch (error) {
      console.error('点赞失败: ' + JSON.stringify(error));
    }
  }

  private showToast(message: string): void {
    try {
      this.getUIContext().getPromptAction().showToast({ message: message, duration: 1500 });
    } catch (error) {
      console.warn('提示弹窗失败: ' + JSON.stringify(error));
    }
  }

  private confirmDelete(comment: UserComment): void {
    this.getUIContext().showAlertDialog({
      title: '删除评论',
      message: '确定要删除这条评论吗？',
      autoCancel: true,
      alignment: DialogAlignment.Center,
      primaryButton: { value: '取消', action: () => {} },
      secondaryButton: {
        value: '删除',
        fontColor: ThemeUtil.getColor('error'),
        action: () => {
          this.doDelete(comment);
        }
      }
    });
  }

  /** 后端限定仅本人可删，这里删除后直接移除本地条目 */
  private async doDelete(comment: UserComment): Promise<void> {
    try {
      const result = await ApiService.deleteComment(comment.commentId);
      if (result.code === 0) {
        this.comments = this.comments.filter((item: UserComment) => item.commentId !== comment.commentId);
        this.total = Math.max(0, this.total - 1);
        this.showToast('已删除');
      }
    } catch (error) {
      console.error('删除评论失败: ' + JSON.stringify(error));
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
  private buildTabs() {
    Row() {
      ForEach(this.tabs, (label: string, index: number) => {
        Column() {
          Text(label)
            .fontSize(ThemeUtil.getFontSize('sm'))
            .fontWeight(this.activeTab === index ? FontWeight.Bold : FontWeight.Normal)
            .fontColor(this.activeTab === index
              ? ThemeUtil.getColor('primary') : ThemeUtil.getColor('textSecondary'))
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
        .onClick(() => this.switchTab(index))
        .clickEffect({ level: ClickEffectLevel.LIGHT })
      }, (label: string, index: number) => index.toString())
    }
    .width('100%')
    .margin({ bottom: ThemeUtil.getSpacing('sm') })
  }

  @Builder
  private commentCard(comment: UserComment) {
    Column() {
      // 被评论对象：封面 + 名称，点击跳转到歌曲 / 歌单
      Row() {
        Image(this.targetCover(comment, $r('app.media.default_cover')))
          .width(44)
          .height(44)
          .borderRadius(ThemeUtil.getBorderRadius('md'))
          .objectFit(ImageFit.Cover)
          .backgroundColor(ThemeUtil.getColor('surfaceVariant'))

        Column() {
          Text(this.targetTitle(comment))
            .fontSize(ThemeUtil.getFontSize('sm'))
            .fontWeight(FontWeight.Medium)
            .fontColor(ThemeUtil.getColor('textPrimary'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          Text(comment.type === 1 ? '歌单' : '歌曲')
            .fontSize(ThemeUtil.getFontSize('xs'))
            .fontColor(ThemeUtil.getColor('textHint'))
            .margin({ top: 3 })
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)
        .margin({ left: ThemeUtil.getSpacing('sm') })

        Image($r('app.media.arrow_right'))
          .width(16)
          .height(16)
          .opacity(0.45)
      }
      .width('100%')
      .onClick(() => this.openTarget(comment))
      .clickEffect({ level: ClickEffectLevel.LIGHT })

      // 评论正文
      Text(comment.content)
        .fontSize(ThemeUtil.getFontSize('sm'))
        .fontColor(ThemeUtil.getColor('textPrimary'))
        .width('100%')
        .margin({ top: ThemeUtil.getSpacing('sm') })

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
        .padding({ left: 6, right: 6, top: 4, bottom: 4 })
        .onClick(() => this.toggleLike(comment))
        .clickEffect({ level: ClickEffectLevel.LIGHT })
        .gesture(LongPressGesture().onAction(() => this.confirmDelete(comment)))
      }
      .width('100%')
      .margin({ top: 6 })
    }
    .width('100%')
    .padding(ThemeUtil.getSpacing('md'))
    .backgroundColor(ThemeUtil.getColor('surface'))
    .borderRadius(ThemeUtil.getBorderRadius('lg'))
    .shadow(ThemeUtil.elevation(1))
    .margin({ bottom: ThemeUtil.getSpacing('md') })
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      // 隐藏节点：建立对主题版本的依赖，使深浅色切换能驱动整页重建
      Text(this.themeVersion.toString())
        .fontSize(0)
        .width(0)
        .height(0)
      Column() {
        NavBar({ title: '我的评论' })
        this.buildTabs()

        if (this.isLoading) {
          LoadingView({ message: '加载中' })
            .layoutWeight(1)
        } else if (this.comments.length === 0) {
          Refresh({ refreshing: this.refreshing }) {
            Scroll() {
              EmptyView({
                message: '还没有发表过评论',
                subMessage: '在歌曲或歌单下聊聊你的感受'
              })
                .width('100%')
                .height(360)
            }
            .scrollBar(BarState.Off)
            .align(Alignment.Top)
          }
          .layoutWeight(1)
          .onRefreshing(() => this.onRefresh())
        } else {
          Refresh({ refreshing: this.refreshing }) {
            List() {
              ForEach(this.comments, (comment: UserComment) => {
                ListItem() {
                  this.commentCard(comment)
                }
              }, (comment: UserComment) => comment.commentId.toString())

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
            .padding({ left: ThemeUtil.getSpacing('md'), right: ThemeUtil.getSpacing('md'), bottom: Layout.PAGE_BOTTOM_INSET })
            .onReachEnd(() => {
              if (!this.isLoading && !this.loadingMore && this.comments.length < this.total) {
                this.currentPage++;
                this.load(false);
              }
            })
          }
          .layoutWeight(1)
          .onRefreshing(() => this.onRefresh())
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
