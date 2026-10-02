/**
 * 歌曲评论页
 *
 * 契约 §5 破坏性变更后，详情接口只返回顶层评论（带 2 条预览回复）。
 * 两层渲染 + 「查看全部回复」+ 回复输入统一由 CommentSection 负责，
 * 本页只做数据加载与提交。
 */
import { ThemeUtil, Layout, Motion } from '../../utils/ThemeUtil';
import { NavUtil } from '../../utils/NavUtil';
import { ApiService } from '../../api/ApiService';
import { GlobalDataManager } from '../../utils/GlobalDataManager';
import { Comment, NavParams } from '../../types/common';
import { NavBar } from '../../components/common/NavBar';
import { BottomPlayer } from '../../components/BottomPlayer';
import { CommentSection } from '../../components/CommentSection';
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
  /** 只含顶层评论（契约 §5） */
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
    this.isLoading = this.comments.length === 0;
    try {
      const result = await ApiService.getSongDetail(this.songId);
      if (result.code === 0 && result.data) {
        // 契约 §5：这里只会有顶层评论
        this.comments = result.data.comments === null ? [] : result.data.comments;
      }
    } catch (error) {
      console.error('加载评论失败: ' + JSON.stringify(error));
    } finally {
      this.isLoading = false;
    }
  }

  /** 发表顶层评论 */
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
      } else {
        this.showToast(result.message);
      }
    } catch (error) {
      console.error('发表评论失败: ' + JSON.stringify(error));
      this.showToast('发表失败，请稍后重试');
    } finally {
      this.submitting = false;
    }
  }

  /** 回复：交给 CommentSection 调用；parentId 由组件传入（始终是顶层评论 id） */
  private submitReply(content: string, parentId: number): Promise<boolean> {
    return ApiService.addSongComment(this.songId, content, parentId).then((result) => {
      if (result.code === 0) {
        // 重新加载以拿到最新的 replyCount 与预览
        this.load();
        this.showToast('回复成功');
        return true;
      }
      this.showToast(result.message);
      return false;
    }).catch((error: Error) => {
      console.error('回复失败: ' + JSON.stringify(error));
      this.showToast('回复失败，请稍后重试');
      return false;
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
          Scroll() {
            CommentSection({
              comments: this.comments,
              onSubmitReply: (content: string, parentId: number) => this.submitReply(content, parentId),
              onRefresh: () => this.load(),
              onToast: (message: string) => this.showToast(message)
            })
              .width('100%')
          }
          .layoutWeight(1)
          .scrollBar(BarState.Off)
          .align(Alignment.Top)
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
