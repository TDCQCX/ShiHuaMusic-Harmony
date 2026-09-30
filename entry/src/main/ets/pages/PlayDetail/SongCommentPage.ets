/**
 * 歌曲评论
 */
import { ThemeUtil, Layout, Motion } from '../../utils/ThemeUtil';
import { SafeUtil } from '../../utils/SafeUtil';
import { NavUtil } from '../../utils/NavUtil';
import { ApiService } from '../../api/ApiService';
import { GlobalDataManager } from '../../utils/GlobalDataManager';
import { FormatUtil } from '../../utils/FormatUtil';
import { Comment, NavParams } from '../../types/common';
import { NavBar } from '../../components/common/NavBar';
import { BottomPlayer } from '../../components/BottomPlayer';
import { LoadingView } from '../../components/common/LoadingView';
import { EmptyView } from '../../components/common/EmptyView';

@Entry
@Component
struct SongCommentPage {
  /**
   * 订阅全局主题版本：系统深浅色变化或用户切换主题时，
   * 页面颜色 token 需要重新计算并重建 UI。
   */
  @StorageLink('themeVersion') themeVersion: number = 0;
  @State comments: Comment[] = [];
  @State input: string = '';
  @State isLoading: boolean = true;
  @State submitting: boolean = false;

  private songId: number = 0;
  private globalData: GlobalDataManager = GlobalDataManager.getInstance();

  aboutToAppear(): void {
    const params = NavUtil.getParams() as NavParams;
    if (params !== null && params !== undefined && params.songId !== undefined) {
      this.songId = params.songId;
    }
    this.load();
  }

  private async load(): Promise<void> {
    this.isLoading = true;
    try {
      const result = await ApiService.getSongDetail(this.songId);
      if (result.code === 0 && result.data) {
        this.comments = result.data.comments;
      }
    } catch (error) {
      console.error('加载评论失败: ' + JSON.stringify(error));
    } finally {
      this.isLoading = false;
    }
  }

  private async submit(): Promise<void> {
    if (!this.globalData.getIsLoggedIn()) {
      NavUtil.push('pages/Login/LoginPage');
      return;
    }
    const content: string = this.input.trim();
    if (content.length === 0) {
      return;
    }
    this.submitting = true;
    try {
      const result = await ApiService.addSongComment(this.songId, content);
      if (result.code === 0) {
        this.input = '';
        await this.load();
      }
    } catch (error) {
      console.error('发表评论失败: ' + JSON.stringify(error));
    } finally {
      this.submitting = false;
    }
  }

  /**
   * 点赞 / 取消点赞。
   * 后端 likeComment 与 cancelLikeComment 均已幂等，且 CommentVO 回填了 liked，
   * 因此按 liked 决定方向即可，无需客户端自行防重复。
   */
  private async toggleLike(comment: Comment): Promise<void> {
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
        this.applyLikeState(comment.commentId, !wasLiked);
        if (wasLiked) {
          this.showToast('已取消点赞');
        }
      }
    } catch (error) {
      console.error('点赞操作失败: ' + JSON.stringify(error));
    }
  }

  /**
   * 本地更新点赞状态与计数，避免整页重载造成列表跳动。
   * 后端取消点赞未做下限保护，本地用 Math.max(0, ...) 兜底显示。
   */
  private applyLikeState(commentId: number, liked: boolean): void {
    this.comments = this.comments.map((item: Comment) => {
      if (item.commentId === commentId) {
        item.liked = liked;
        item.likeCount = Math.max(0, item.likeCount + (liked ? 1 : -1));
      }
      return item;
    });
  }

  /** 删除评论（后端限制仅本人可删） */
  private deleteComment(comment: Comment): void {
    this.getUIContext().showAlertDialog({
      title: '删除评论',
      message: '确定要删除这条评论吗？',
      autoCancel: true,
      alignment: DialogAlignment.Center,
      primaryButton: { value: '取消', action: () => {} },
      secondaryButton: {
        value: '删除',
        fontColor: ThemeUtil.getColor('error'),
        action: () => this.doDelete(comment)
      }
    });
  }

  private async doDelete(comment: Comment): Promise<void> {
    try {
      const result = await ApiService.deleteComment(comment.commentId);
      if (result.code === 0) {
        await this.load();
      }
    } catch (error) {
      console.error('删除评论失败: ' + JSON.stringify(error));
    }
  }

  /** 长按评论：弹出操作面板（取消点赞 / 删除评论），对齐小程序交互 */
  private showCommentActions(comment: Comment): void {
    if (!this.globalData.getIsLoggedIn()) {
      NavUtil.push('pages/Login/LoginPage');
      return;
    }
    this.getUIContext().showActionSheet({
      title: '评论操作',
      // message 为必填字段（该 SDK 的 ActionSheetOptions 定义），此处用评论内容摘要
      message: comment.content.length > 20 ? comment.content.substring(0, 20) + '…' : comment.content,
      autoCancel: true,
      sheets: [
        {
          title: comment.liked ? '取消点赞' : '点赞',
          action: () => this.toggleLike(comment)
        },
        {
          title: '删除评论',
          action: () => this.deleteComment(comment)
        }
      ]
    });
  }

  private showToast(message: string): void {
    try {
      this.getUIContext().getPromptAction().showToast({ message: message, duration: 1500 });
    } catch (error) {
      console.warn('提示弹窗失败: ' + JSON.stringify(error));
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
      NavBar({ title: '歌曲评论' })

      Column() {
        TextArea({ placeholder: '说点什么吧', text: this.input })
          .width('100%')
          .height(78)
          .backgroundColor(ThemeUtil.getColor('surface'))
          .borderRadius(ThemeUtil.getBorderRadius('md'))
          .onChange((value: string) => this.input = value)

        Row() {
          Blank()
          Button(this.submitting ? '发布中' : '发布')
            .height(36)
            .fontSize(ThemeUtil.getFontSize('sm'))
            .fontColor(ThemeUtil.getColor('onPrimary'))
            .backgroundColor(ThemeUtil.getColor('primary'))
            .borderRadius(ThemeUtil.getBorderRadius('full'))
            .padding({ left: ThemeUtil.getSpacing('lg'), right: ThemeUtil.getSpacing('lg') })
            .enabled(!this.submitting && this.input.trim().length > 0)
            .onClick(() => this.submit())
        }
        .width('100%')
        .margin({ top: ThemeUtil.getSpacing('sm') })
      }
      .width('100%')
      .padding({ left: ThemeUtil.getSpacing('md'), right: ThemeUtil.getSpacing('md') })

      if (this.isLoading) {
        LoadingView({ message: '加载中' })
          .layoutWeight(1)
      } else if (this.comments.length === 0) {
        EmptyView({ message: '还没有评论', subMessage: '来抢沙发吧' })
          .layoutWeight(1)
      } else {
        List() {
          ForEach(this.comments, (comment: Comment) => {
            ListItem() {
              Row() {
                Image(SafeUtil.image(comment.userAvatar, $r('app.media.default_avatar')))
                  .width(42)
                  .height(42)
                  .borderRadius(ThemeUtil.getBorderRadius('full'))
                  .objectFit(ImageFit.Cover)
                  .backgroundColor(ThemeUtil.getColor('surfaceVariant'))
                Column() {
                  Text(comment.username)
                    .fontSize(ThemeUtil.getFontSize('sm'))
                    .fontWeight(FontWeight.Medium)
                    .fontColor(ThemeUtil.getColor('primary'))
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
                        .fontSize(13)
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
                    .gesture(LongPressGesture().onAction(() => this.showCommentActions(comment)))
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
          }, (comment: Comment) => comment.commentId.toString())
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
}
