/**
 * 评论区（两层结构，契约 §3.4 / §5）
 *
 * 契约 §5 的破坏性变更：详情接口的 `comments` 现在**只返回顶层评论**，
 * 每条带 `replyCount` 与最多 2 条 `replies` 预览。此前回复与顶层混在一个扁平列表里，
 * 客户端无法区分也无法折叠 —— 改造后如果什么都不做，回复会「静默消失」。
 *
 * 本组件负责：
 * - 渲染顶层评论 + 其 2 条预览回复（缩进）
 * - `replyCount > 预览数` 时显示「查看全部 N 条回复」，点击拉全量（分页）
 * - 对顶层与回复都能点赞 / 长按操作
 * - 回复输入：`parentId` 传给后端；**回复的回复由后端归到顶层祖先**，前端只渲染两层
 *
 * 歌曲与歌单两处的差异（提交接口、删除后刷新）通过回调注入，
 * 避免把同一套两层渲染逻辑写两遍。
 */
import { ThemeUtil, Motion } from '../utils/ThemeUtil';
import { SafeUtil } from '../utils/SafeUtil';
import { ApiService } from '../api/ApiService';
import { GlobalDataManager } from '../utils/GlobalDataManager';
import { NavUtil } from '../utils/NavUtil';
import { FormatUtil } from '../utils/FormatUtil';
import { Comment, commentItems } from '../types/common';

/** 预览回复条数上限（契约 §4.4：后端最多给 2 条） */
const PREVIEW_REPLY_LIMIT: number = 2;
/** 「查看全部回复」每次拉取条数 */
const REPLY_PAGE_SIZE: number = 20;

@Component
export struct CommentSection {
  /** 顶层评论（由父页面加载后传入） */
  @Prop comments: Comment[] = [];
  /** 提交回复：父页面按歌曲/歌单分别实现；返回 true 表示成功 */
  onSubmitReply: (content: string, parentId: number) => Promise<boolean> = async () => false;
  /** 点赞/删除后父页面刷新列表 */
  onRefresh: () => void = () => {};
  /** 父页面用于提示（如"已删除"），可空 */
  onToast?: (message: string) => void;

  /** 已展开全量回复的顶层评论 id */
  @State expandedIds: number[] = [];
  /** 全量回复缓存：顶层 id -> 回复列表 */
  @State repliesMap: Map<number, Comment[]> = new Map<number, Comment[]>();
  /** 正在加载全部回复的顶层 id */
  @State loadingIds: number[] = [];
  /** 正在回复的目标：0 = 无，正数 = 该顶层评论 id */
  @State replyTargetId: number = 0;
  @State replyTargetName: string = '';
  @State replyInput: string = '';
  @State submitting: boolean = false;

  private globalData: GlobalDataManager = GlobalDataManager.getInstance();

  /** 当前展示的回复：优先用已展开的全量，否则用预览 */
  private visibleReplies(comment: Comment): Comment[] {
    const cached: Comment[] | undefined = this.repliesMap.get(comment.commentId);
    if (cached !== undefined) {
      return cached;
    }
    return comment.replies === null || comment.replies === undefined ? [] : comment.replies;
  }

  private replyCountOf(comment: Comment): number {
    return comment.replyCount === undefined || comment.replyCount === null ? 0 : comment.replyCount;
  }

  private isExpanded(commentId: number): boolean {
    return this.expandedIds.includes(commentId);
  }

  private isLoadingReplies(commentId: number): boolean {
    return this.loadingIds.includes(commentId);
  }

  /** 展开全量回复（分页拉取，契约 §3.4：按 createTime ASC） */
  private async expandReplies(comment: Comment): Promise<void> {
    if (this.isExpanded(comment.commentId) || this.isLoadingReplies(comment.commentId)) {
      return;
    }
    this.loadingIds = this.loadingIds.concat([comment.commentId]);
    try {
      const result = await ApiService.getCommentReplies(comment.commentId, 1, REPLY_PAGE_SIZE);
      if (result.code === 0) {
        const list: Comment[] = commentItems(result.data);
        const next: Map<number, Comment[]> = new Map<number, Comment[]>();
        this.repliesMap.forEach((value: Comment[], key: number) => next.set(key, value));
        next.set(comment.commentId, list);
        this.repliesMap = next;
        this.expandedIds = this.expandedIds.concat([comment.commentId]);
      } else {
        this.toast('回复加载失败');
      }
    } catch (error) {
      console.error('加载回复失败: ' + JSON.stringify(error));
      this.toast('回复加载失败');
    } finally {
      this.loadingIds = this.loadingIds.filter((id: number) => id !== comment.commentId);
    }
  }

  private collapseReplies(commentId: number): void {
    this.expandedIds = this.expandedIds.filter((id: number) => id !== commentId);
  }

  private openReply(comment: Comment): void {
    if (!this.requireLogin()) {
      return;
    }
    // 回复的对象始终是**顶层评论**（回复的回复也挂顶层，与后端一致）
    const topId: number = comment.parentId === null || comment.parentId === undefined
      ? comment.commentId : comment.parentId;
    this.replyTargetId = topId;
    this.replyTargetName = comment.username;
    this.replyInput = '';
  }

  private closeReply(): void {
    this.replyTargetId = 0;
    this.replyTargetName = '';
    this.replyInput = '';
  }

  private async submitReply(): Promise<void> {
    const content: string = this.replyInput.trim();
    if (content.length === 0 || this.replyTargetId <= 0) {
      return;
    }
    this.submitting = true;
    try {
      const ok: boolean = await this.onSubmitReply(content, this.replyTargetId);
      if (ok) {
        this.closeReply();
        // 回复后展开该顶层，让用户看到自己刚发的回复（清缓存触发重新拉取）
        const topId: number = this.replyTargetId;
        this.expandedIds = this.expandedIds.filter((id: number) => id !== topId);
        this.repliesMap = new Map<number, Comment[]>();
      }
    } finally {
      this.submitting = false;
    }
  }

  /**
   * 点赞 / 取消点赞（对顶层与回复都适用）。
   * 后端两个接口均幂等，按 liked 决定方向即可。
   */
  private async toggleLike(comment: Comment): Promise<void> {
    if (!this.requireLogin()) {
      return;
    }
    const wasLiked: boolean = comment.liked;
    try {
      const result = wasLiked
        ? await ApiService.cancelLikeComment(comment.commentId)
        : await ApiService.likeComment(comment.commentId);
      if (result.code === 0) {
        this.applyLikeState(comment.commentId, !wasLiked);
      }
    } catch (error) {
      console.error('点赞操作失败: ' + JSON.stringify(error));
    }
  }

  /** 本地更新点赞态，避免整页重载导致列表跳动；取消点赞做下限保护 */
  private applyLikeState(commentId: number, liked: boolean): void {
    this.comments = this.comments.map((item: Comment) => {
      if (item.commentId === commentId) {
        item.liked = liked;
        item.likeCount = Math.max(0, item.likeCount + (liked ? 1 : -1));
      }
      const replies: Comment[] | null | undefined = item.replies;
      if (replies !== null && replies !== undefined) {
        replies.forEach((reply: Comment) => {
          if (reply.commentId === commentId) {
            reply.liked = liked;
            reply.likeCount = Math.max(0, reply.likeCount + (liked ? 1 : -1));
          }
        });
      }
      const cached: Comment[] | undefined = this.repliesMap.get(item.commentId);
      if (cached !== undefined) {
        cached.forEach((reply: Comment) => {
          if (reply.commentId === commentId) {
            reply.liked = liked;
            reply.likeCount = Math.max(0, reply.likeCount + (liked ? 1 : -1));
          }
        });
      }
      return item;
    });
  }

  private confirmDelete(comment: Comment): void {
    this.getUIContext().showAlertDialog({
      title: '删除评论',
      message: comment.replyCount !== undefined && comment.replyCount > 0
        ? '删除后该评论下的 ' + comment.replyCount.toString() + ' 条回复也会一起删除。'
        : '确定要删除这条评论吗？',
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

  private async doDelete(comment: Comment): Promise<void> {
    try {
      const result = await ApiService.deleteComment(comment.commentId);
      if (result.code === 0) {
        // 删顶层会级联删回复；删回复后缓存失效，统一让父页面重载
        this.repliesMap = new Map<number, Comment[]>();
        this.expandedIds = [];
        this.onRefresh();
        this.toast('已删除');
      }
    } catch (error) {
      console.error('删除评论失败: ' + JSON.stringify(error));
      this.toast('删除失败');
    }
  }

  /** 长按：回复 / 点赞 / 删除（对顶层与回复都可用） */
  private showActions(comment: Comment): void {
    if (!this.requireLogin()) {
      return;
    }
    const sheets: SheetInfo[] = [
      {
        title: '回复',
        action: () => this.openReply(comment)
      },
      {
        title: comment.liked ? '取消点赞' : '点赞',
        action: () => this.toggleLike(comment)
      },
      {
        title: '删除评论',
        action: () => this.confirmDelete(comment)
      }
    ];
    this.getUIContext().showActionSheet({
      title: '评论操作',
      message: comment.content.length > 20 ? comment.content.substring(0, 20) + '…' : comment.content,
      autoCancel: true,
      sheets: sheets
    });
  }

  private requireLogin(): boolean {
    if (this.globalData.getIsLoggedIn()) {
      return true;
    }
    NavUtil.push('pages/Login/LoginPage');
    return false;
  }

  private toast(message: string): void {
    if (this.onToast !== undefined) {
      this.onToast(message);
      return;
    }
    try {
      this.getUIContext().getPromptAction().showToast({ message: message, duration: 1500 });
    } catch (error) {
      console.warn('提示弹窗失败: ' + JSON.stringify(error));
    }
  }

  /** 单条评论（顶层与回复共用；回复多一层缩进与更小字号） */
  @Builder
  private commentRow(comment: Comment, isReply: boolean) {
    Row() {
      Image(SafeUtil.image(comment.userAvatar, $r('app.media.default_avatar')))
        .width(isReply ? 30 : 42)
        .height(isReply ? 30 : 42)
        .borderRadius(ThemeUtil.getBorderRadius('full'))
        .objectFit(ImageFit.Cover)
        .backgroundColor(ThemeUtil.getColor('surfaceVariant'))
      Column() {
        Text(comment.username)
          .fontSize(ThemeUtil.getFontSize('sm'))
          .fontWeight(FontWeight.Medium)
          .fontColor(ThemeUtil.getColor('primary'))
        Text(comment.content)
          .fontSize(isReply ? ThemeUtil.getFontSize('xs') : ThemeUtil.getFontSize('sm'))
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
          .gesture(LongPressGesture().onAction(() => this.showActions(comment)))
        }
        .width('100%')
        .margin({ top: 6 })
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
      .margin({ left: ThemeUtil.getSpacing('sm') })
    }
    .width('100%')
    .padding(isReply ? { top: ThemeUtil.getSpacing('sm'), bottom: ThemeUtil.getSpacing('sm') } : ThemeUtil.getSpacing('md'))
    .onClick(() => {
      if (isReply) {
        this.openReply(comment);
      }
    })
  }

  /** 顶层评论块：评论 + 预览/全量回复 + 展开入口 + 回复输入 */
  @Builder
  private commentBlock(comment: Comment) {
    Column() {
      this.commentRow(comment, false)

      if (this.replyCountOf(comment) > 0 || this.visibleReplies(comment).length > 0) {
        Column() {
          ForEach(this.visibleReplies(comment), (reply: Comment) => {
            this.commentRow(reply, true)
          }, (reply: Comment) => 'r_' + reply.commentId.toString())

          if (this.replyCountOf(comment) > PREVIEW_REPLY_LIMIT) {
            Row({ space: 4 }) {
              Text(this.isExpanded(comment.commentId)
                ? '收起回复'
                : '查看全部 ' + this.replyCountOf(comment).toString() + ' 条回复')
                .fontSize(ThemeUtil.getFontSize('xs'))
                .fontColor(ThemeUtil.getColor('primary'))
              if (this.isLoadingReplies(comment.commentId)) {
                Text('加载中…')
                  .fontSize(ThemeUtil.getFontSize('xs'))
                  .fontColor(ThemeUtil.getColor('textHint'))
              }
            }
            .padding({ top: 4, bottom: 4 })
            .onClick(() => {
              if (this.isExpanded(comment.commentId)) {
                this.collapseReplies(comment.commentId);
              } else {
                this.expandReplies(comment);
              }
            })
            .clickEffect({ level: ClickEffectLevel.LIGHT })
          }
        }
        .width('100%')
        .padding({ left: 54 })
        .alignItems(HorizontalAlign.Start)
      }

      if (this.replyTargetId === comment.commentId) {
        Column() {
          Text('回复 @' + this.replyTargetName)
            .fontSize(ThemeUtil.getFontSize('xs'))
            .fontColor(ThemeUtil.getColor('textHint'))
            .width('100%')
          TextArea({ placeholder: '回复 ' + this.replyTargetName, text: this.replyInput })
            .width('100%')
            .height(64)
            .margin({ top: 6 })
            .backgroundColor(ThemeUtil.getColor('surfaceVariant'))
            .borderRadius(ThemeUtil.getBorderRadius('sm'))
            .onChange((value: string) => this.replyInput = value)
          Row({ space: ThemeUtil.getSpacing('sm') }) {
            Blank()
            Text('取消')
              .fontSize(ThemeUtil.getFontSize('xs'))
              .fontColor(ThemeUtil.getColor('textHint'))
              .padding(ThemeUtil.getSpacing('sm'))
              .onClick(() => this.closeReply())
              .clickEffect({ level: ClickEffectLevel.LIGHT })
            Button(this.submitting ? '发送中' : '发送')
              .height(32)
              .fontSize(ThemeUtil.getFontSize('xs'))
              .fontColor(ThemeUtil.getColor('onPrimary'))
              .backgroundColor(ThemeUtil.getColor('primary'))
              .borderRadius(ThemeUtil.getBorderRadius('full'))
              .padding({ left: ThemeUtil.getSpacing('lg'), right: ThemeUtil.getSpacing('lg') })
              .enabled(!this.submitting && this.replyInput.trim().length > 0)
              .onClick(() => this.submitReply())
          }
          .width('100%')
          .margin({ top: 6 })
        }
        .width('100%')
        .padding({ left: 54, top: ThemeUtil.getSpacing('sm') })
        .transition(TransitionEffect.OPACITY.animation({ duration: Motion.FAST, curve: Curve.EaseOut }))
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  build() {
    Column() {
      ForEach(this.comments, (comment: Comment) => {
        this.commentBlock(comment)
      }, (comment: Comment) => comment.commentId.toString())
    }
    .width('100%')
  }
}
