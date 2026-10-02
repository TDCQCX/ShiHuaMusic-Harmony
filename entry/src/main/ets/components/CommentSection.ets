/**
 * 评论区（两层结构，契约 §3.4 / §5）
 *
 * 契约 §5 的破坏性变更：详情接口的 `comments` 现在**只返回顶层评论**，
 * 每条带 `replyCount` 与最多 2 条 `replies` 预览。此前回复与顶层混在一个扁平列表里，
 * 客户端无法区分也无法折叠 —— 改造后如果什么都不做，回复会「静默消失」。
 *
 * 本组件负责：
 * - 渲染顶层评论 + 其 2 条预览回复（缩进）
 * - `replyCount > 预览数` 时显示「查看全部 N 条回复」，点击拉全量（全量分页拉完）
 * - 对顶层与回复都能点赞 / 长按操作
 * - 回复输入：`parentId` 传给后端；**回复的回复由后端归到顶层祖先**，前端只渲染两层
 *
 * ⚠ **响应式要点（改这个组件前必读）**：
 * `comments` 是 `@Prop`（值拷贝），父组件数据变化不会传进来，本组件内的修改也传不出去。
 * 而 ArkUI 的 `ForEach` 在 **key 不变时不会重建子组件** —— 点赞改 `liked`、
 * 展开回复改 `expandedIds` 都不改变 key（commentId），因此**不能**靠改数据对象来刷新界面。
 *
 * 本组件的做法：把「随交互变化的部分」在本组件内**先深拷贝成 @State**，
 * 并且让**渲染直接依赖这些 @State 的引用**：
 *   - `list` 是顶层评论的组件内副本，任何修改都整体换引用；
 *   - 展开/加载状态改成 `@State expandedCount: number` 计数器 —— 计数器一变，
 *     build() 重跑，`commentBlock` 重新执行，`isExpanded(id)` 的读取结果随之更新。
 * 这样不依赖「子组件属性变化」，绕开了 ForEach 的 key 限制。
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
import { Comment, UserInfo, commentItems, pageTotal } from '../types/common';

/** 预览回复条数上限（契约 §4.4：后端最多给 2 条） */
const PREVIEW_REPLY_LIMIT: number = 2;
/** 「查看全部回复」每页条数 */
const REPLY_PAGE_SIZE: number = 20;
/**
 * 全量回复的保护上限：避免单条评论回复极多时无限翻页。
 * 达到上限后停止拉取，并把「查看全部」入口收起（不让用户以为还有更多）。
 */
const REPLY_MAX_PAGES: number = 5;

@Component
export struct CommentSection {
  /**
   * 顶层评论（父页面加载后传入）。
   * 加 @Watch：父页面重载后把新数组推进来时，同步刷新组件内副本 list。
   */
  @Prop @Watch('onCommentsChanged') comments: Comment[] = [];
  /** 提交回复：父页面按歌曲/歌单分别实现；返回 true 表示成功 */
  onSubmitReply: (content: string, parentId: number) => Promise<boolean> = async () => false;
  /** 点赞/删除后父页面刷新列表 */
  onRefresh: () => void = () => {};
  /** 父页面用于提示（如"已删除"），可空 */
  onToast?: (message: string) => void;

  /** 顶层评论的组件内副本（交互改的是它，见文件头「响应式要点」） */
  @State list: Comment[] = [];

  /** 已展开全量回复的顶层评论 id */
  @State expandedIds: number[] = [];
  /** 全量回复缓存：顶层 id -> 回复列表（仅本组件读取） */
  private repliesMap: Map<number, Comment[]> = new Map<number, Comment[]>();
  /** 正在加载全部回复的顶层 id */
  @State loadingIds: number[] = [];
  /**
   * 展开/加载状态版本号：每次变化自增。
   * build() 里显式读取它，从而在建新状态时驱动整棵子树重跑
   * （绕开 ForEach 的 key 不变就不重建的限制）。
   */
  @State uiTick: number = 0;
  /** 正在回复的目标：0 = 无，正数 = 该顶层评论 id */
  @State replyTargetId: number = 0;
  @State replyTargetName: string = '';
  @State replyInput: string = '';
  @State submitting: boolean = false;

  private globalData: GlobalDataManager = GlobalDataManager.getInstance();

  /**
   * 父组件传入的数据变化（首次 / 刷新后）→ 同步到组件内副本。
   *
   * ⚠ 同时要清掉展开缓存：父页面重载拿到的是**最新**的评论与 replyCount，
   * 若继续用旧的 repliesMap，用户看到的是过期回复（例如别人刚发的看不到）。
   */
  onCommentsChanged(): void {
    this.list = this.deepCopy(this.comments);
    this.repliesMap.clear();
    this.expandedIds = [];
    this.replyTargetId = 0;
    this.replyTargetName = '';
    this.bumpTick();
  }

  aboutToAppear(): void {
    this.list = this.deepCopy(this.comments);
  }

  /** 深拷贝：组件内要就地改 liked/likeCount，必须与父组件数据脱钩 */
  private deepCopy(items: Comment[]): Comment[] {
    const out: Comment[] = [];
    items.forEach((item: Comment) => {
      const copy: Comment = {
        commentId: item.commentId,
        username: item.username,
        userAvatar: item.userAvatar,
        content: item.content,
        createTime: item.createTime,
        likeCount: item.likeCount,
        liked: item.liked,
        parentId: item.parentId,
        replyCount: item.replyCount,
        replies: null,
        // ⚠ 必须显式带上：这是"点用户名进主页"的唯一来源，漏掉入口就失效了
        userId: item.userId
      };
      const replies: Comment[] | null | undefined = item.replies;
      if (replies !== null && replies !== undefined) {
        copy.replies = this.deepCopy(replies);
      }
      out.push(copy);
    });
    return out;
  }

  /** 递增 UI 版本号：驱动 build() 重跑，让展开/加载状态即时生效 */
  private bumpTick(): void {
    this.uiTick = this.uiTick + 1;
  }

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

  /**
   * 展开全量回复（契约 §3.4：按 createTime ASC）。
   * 分页一直拉到拉完或达到保护上限，保证「查看全部 N 条」名副其实。
   */
  private async expandReplies(comment: Comment): Promise<void> {
    if (this.isExpanded(comment.commentId) || this.isLoadingReplies(comment.commentId)) {
      return;
    }
    // 先置「加载中」，让按钮立刻给出反馈（bumpTick 驱动重绘）
    this.loadingIds = this.loadingIds.concat([comment.commentId]);
    this.bumpTick();

    const all: Comment[] = [];
    let page: number = 1;
    let total: number = 0;
    try {
      while (page <= REPLY_MAX_PAGES) {
        const result = await ApiService.getCommentReplies(comment.commentId, page, REPLY_PAGE_SIZE);
        if (result.code !== 0) {
          if (page === 1) {
            this.toast('回复加载失败');
            return;
          }
          break;
        }
        total = pageTotal(result.data);
        const batch: Comment[] = commentItems(result.data);
        batch.forEach((item: Comment) => all.push(item));
        // 拉完（本页不足一页）或已够总数 → 停止
        if (batch.length < REPLY_PAGE_SIZE || all.length >= total) {
          break;
        }
        page++;
      }
      this.repliesMap.set(comment.commentId, all);
      this.expandedIds = this.expandedIds.concat([comment.commentId]);
    } catch (error) {
      console.error('加载回复失败: ' + JSON.stringify(error));
      if (all.length === 0) {
        this.toast('回复加载失败');
        return;
      }
      // 部分成功：保留已拉到的部分，避免网络抖动导致一条都看不到
      this.repliesMap.set(comment.commentId, all);
      this.expandedIds = this.expandedIds.concat([comment.commentId]);
    } finally {
      this.loadingIds = this.loadingIds.filter((id: number) => id !== comment.commentId);
      this.bumpTick();
    }
  }

  private collapseReplies(commentId: number): void {
    this.expandedIds = this.expandedIds.filter((id: number) => id !== commentId);
    this.repliesMap.delete(commentId);
    this.bumpTick();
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
    this.bumpTick();
  }

  private closeReply(): void {
    this.replyTargetId = 0;
    this.replyTargetName = '';
    this.replyInput = '';
    this.bumpTick();
  }

  private async submitReply(): Promise<void> {
    const content: string = this.replyInput.trim();
    // 先在清空状态前把目标记下来（closeReply 会把 replyTargetId 置 0）
    const targetId: number = this.replyTargetId;
    if (content.length === 0 || targetId <= 0) {
      return;
    }
    this.submitting = true;
    this.bumpTick();
    try {
      const ok: boolean = await this.onSubmitReply(content, targetId);
      if (ok) {
        this.closeReply();
        // 回复后收起该顶层的全量缓存并丢弃展开标记，让用户重新展开时拿到最新回复
        this.expandedIds = this.expandedIds.filter((id: number) => id !== targetId);
        this.repliesMap.delete(targetId);
        this.bumpTick();
      }
    } finally {
      this.submitting = false;
      this.bumpTick();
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

  /**
   * 本地更新点赞态，避免整页重载导致列表跳动。
   *
   * 必须**整体换引用 + bumpTick**：ForEach 的 key 是 commentId，
   * 只改元素属性不会重建子组件，界面不会变（这是本组件最容易踩的坑）。
   * 取消点赞后端不做下限保护，本地用 Math.max(0, ...) 兜底显示。
   */
  private applyLikeState(commentId: number, liked: boolean): void {
    const apply = (item: Comment): Comment => {
      if (item.commentId === commentId) {
        item.liked = liked;
        item.likeCount = Math.max(0, item.likeCount + (liked ? 1 : -1));
      }
      return item;
    };
    const next: Comment[] = [];
    this.list.forEach((item: Comment) => {
      const copied: Comment = {
        commentId: item.commentId,
        username: item.username,
        userAvatar: item.userAvatar,
        content: item.content,
        createTime: item.createTime,
        likeCount: item.likeCount,
        liked: item.liked,
        parentId: item.parentId,
        replyCount: item.replyCount,
        replies: null,
        userId: item.userId
      };
      apply(copied);
      const replies: Comment[] | null | undefined = item.replies;
      if (replies !== null && replies !== undefined) {
        const replyCopies: Comment[] = [];
        replies.forEach((reply: Comment) => replyCopies.push(apply({
          commentId: reply.commentId,
          username: reply.username,
          userAvatar: reply.userAvatar,
          content: reply.content,
          createTime: reply.createTime,
          likeCount: reply.likeCount,
          liked: reply.liked,
          parentId: reply.parentId,
          replyCount: reply.replyCount,
          replies: null,
          userId: reply.userId
        })));
        copied.replies = replyCopies;
      }
      next.push(copied);
    });
    this.list = next;

    // 已展开的全量回复也要同步
    const cached: Comment[] | undefined = this.repliesMap.get(commentId);
    if (cached === undefined) {
      // 点赞的可能在别的顶层的展开列表里，逐一遍历
      this.repliesMap.forEach((value: Comment[], key: number) => {
        let hit: boolean = false;
        value.forEach((reply: Comment) => {
          if (reply.commentId === commentId) {
            reply.liked = liked;
            reply.likeCount = Math.max(0, reply.likeCount + (liked ? 1 : -1));
            hit = true;
          }
        });
        if (hit) {
          // 换引用，保证 visibleReplies 的读取结果变化
          this.repliesMap.set(key, value.slice());
        }
      });
    }
    this.bumpTick();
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
        this.repliesMap.clear();
        this.expandedIds = [];
        this.onRefresh();
        this.toast('已删除');
        this.bumpTick();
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
      }
    ];
    // 只有本人的评论才给「删除」入口 —— 后端 CommentVO 现在带 userId（已实测），
    // 可以准确判断归属，不必让用户点了删除再吃一个权限错误
    if (this.isMine(comment)) {
      sheets.push({
        title: '删除评论',
        action: () => this.confirmDelete(comment)
      });
    }
    this.getUIContext().showActionSheet({
      title: '评论操作',
      message: comment.content.length > 20 ? comment.content.substring(0, 20) + '…' : comment.content,
      autoCancel: true,
      sheets: sheets
    });
  }

  /** 该评论是否由我发表（用于决定显不显示删除入口） */
  private isMine(comment: Comment): boolean {
    const uid: number | null | undefined = comment.userId;
    const me: UserInfo | null = this.globalData.getUserInfo();
    if (uid === undefined || uid === null || me === null) {
      return false;
    }
    return uid === me.userId;
  }

  private requireLogin(): boolean {
    if (this.globalData.getIsLoggedIn()) {
      return true;
    }
    NavUtil.push('pages/Login/LoginPage');
    return false;
  }

  /**
   * 点用户名 / 头像进入用户主页。
   * `Comment.userId` 可能为 null（用户被删过）—— 此时不跳转，静默忽略。
   */
  private openUserProfile(comment: Comment): void {
    const uid: number | null | undefined = comment.userId;
    if (uid === undefined || uid === null || uid <= 0) {
      return;
    }
    NavUtil.push('pages/UserProfile/UserProfilePage', { userId: uid });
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
        // 点头像进用户主页（userId 可能为 null —— 用户被删过）
        .onClick(() => this.openUserProfile(comment))
      Column() {
        Text(comment.username)
          .fontSize(ThemeUtil.getFontSize('sm'))
          .fontWeight(FontWeight.Medium)
          .fontColor(ThemeUtil.getColor('primary'))
          .onClick(() => this.openUserProfile(comment))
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
      // 显式读取版本号：展开/加载/回复状态变化时会自增，
      // 从而驱动整棵子树重跑（ForEach 的 key 不变时不会自动重建，见文件头说明）
      Text(this.uiTick.toString())
        .fontSize(0)
        .width(0)
        .height(0)
      ForEach(this.list, (comment: Comment) => {
        this.commentBlock(comment)
      }, (comment: Comment) => comment.commentId.toString())
    }
    .width('100%')
  }
}
