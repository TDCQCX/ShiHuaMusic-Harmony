/**
 * 用户主页（契约 §3.8）
 *
 * `GET /user/getUserProfile/{userId}` —— **绝不返回 email / phone**（后端已用基准脚本锁定）。
 * 展示公开资料 + 公开歌单（只含 `isPublic=1`）。
 *
 * 自己看自己时不走这个页面（用「我的」Tab），
 * 但入口仍保留：从评论点的用户名、从歌单的创建者都能进来。
 */
import { ThemeUtil, Layout, Motion } from '../../utils/ThemeUtil';
import { SafeUtil } from '../../utils/SafeUtil';
import { NavUtil } from '../../utils/NavUtil';
import { ApiService } from '../../api/ApiService';
import { FormatUtil } from '../../utils/FormatUtil';
import { NavParams, Playlist, UserProfile } from '../../types/common';
import { NavBar } from '../../components/common/NavBar';
import { BottomPlayer } from '../../components/BottomPlayer';
import { LoadingView } from '../../components/common/LoadingView';
import { EmptyView } from '../../components/common/EmptyView';
import { ErrorView } from '../../components/common/ErrorView';

@Entry
@Component
struct UserProfilePage {
  /**
   * 订阅全局主题版本：系统深浅色变化或用户切换主题时，
   * 页面颜色 token 需要重新计算并重建 UI。
   */
  @StorageLink('themeVersion') themeVersion: number = 0;
  @State profile: UserProfile | null = null;
  @State isLoading: boolean = true;
  @State errorMessage: string = '';

  private userId: number = 0;

  aboutToAppear(): void {
    const params = NavUtil.getParams() as NavParams;
    if (params !== null && params !== undefined && params.userId !== undefined) {
      this.userId = params.userId;
    }
    this.load();
  }

  private async load(): Promise<void> {
    this.isLoading = true;
    this.errorMessage = '';
    try {
      const result = await ApiService.getUserProfile(this.userId);
      if (result.code === 0 && result.data) {
        this.profile = result.data;
      } else {
        // 契约 §1：对象不存在 → HTTP 200 + code:1 + "用户NOT_FOUND"
        this.errorMessage = SafeUtil.hasText(result.message) ? SafeUtil.text(result.message) : '用户不存在';
      }
    } catch (error) {
      this.errorMessage = (error as Error).message;
      console.error('加载用户主页失败: ' + JSON.stringify(error));
    } finally {
      this.isLoading = false;
    }
  }

  private publicPlaylists(): Playlist[] {
    const profile: UserProfile | null = this.profile;
    if (profile === null || profile.publicPlaylists === null || profile.publicPlaylists === undefined) {
      return [];
    }
    return profile.publicPlaylists;
  }

  pageTransition() {
    PageTransitionEnter({ duration: Motion.PAGE, curve: Curve.EaseOut })
      .opacity(0)
      .translate({ y: 20 })
    PageTransitionExit({ duration: Motion.FAST, curve: Curve.EaseIn })
      .opacity(0)
  }

  @Builder
  private statCell(value: number, label: string) {
    Column() {
      Text(value.toString())
        .fontSize(ThemeUtil.getFontSize('lg'))
        .fontWeight(FontWeight.Bold)
        .fontColor(ThemeUtil.getColor('textPrimary'))
      Text(label)
        .fontSize(ThemeUtil.getFontSize('xs'))
        .fontColor(ThemeUtil.getColor('textHint'))
        .margin({ top: 4 })
    }
    .layoutWeight(1)
  }

  @Builder
  private buildProfileHeader() {
    Column() {
      Row() {
        Image(SafeUtil.image(this.profile !== null ? this.profile.userAvatar : null,
          $r('app.media.default_avatar')))
          .width(72)
          .height(72)
          .borderRadius(ThemeUtil.getBorderRadius('full'))
          .objectFit(ImageFit.Cover)
          .backgroundColor(ThemeUtil.getColor('surfaceVariant'))
        Column() {
          Text(this.profile !== null ? this.profile.username : '')
            .fontSize(ThemeUtil.getFontSize('lg'))
            .fontWeight(FontWeight.Bold)
            .fontColor(ThemeUtil.getColor('textPrimary'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          // introduction 可空：有内容才渲染，不显示 "null"
          if (this.profile !== null && SafeUtil.hasText(this.profile.introduction)) {
            Text(SafeUtil.text(this.profile.introduction))
              .fontSize(ThemeUtil.getFontSize('sm'))
              .fontColor(ThemeUtil.getColor('textSecondary'))
              .maxLines(2)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .margin({ top: 6 })
          }
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)
        .margin({ left: ThemeUtil.getSpacing('md') })
      }
      .width('100%')

      Row() {
        this.statCell(this.profile !== null ? this.profile.favoriteCount : 0, '收藏歌曲')
        this.statCell(this.profile !== null ? this.profile.commentCount : 0, '发表评论')
        this.statCell(this.profile !== null ? this.profile.totalPlayCount : 0, '播放次数')
      }
      .width('100%')
      .padding({ top: ThemeUtil.getSpacing('lg') })
    }
    .width('100%')
    .padding(ThemeUtil.getSpacing('lg'))
    .backgroundColor(ThemeUtil.getColor('surface'))
    .borderRadius(ThemeUtil.getBorderRadius('lg'))
    .margin({ left: ThemeUtil.getSpacing('md'), right: ThemeUtil.getSpacing('md') })
  }

  @Builder
  private playlistRow(playlist: Playlist) {
    Row() {
      Image(SafeUtil.image(playlist.coverUrl, $r('app.media.default_cover')))
        .width(56)
        .height(56)
        .borderRadius(ThemeUtil.getBorderRadius('md'))
        .objectFit(ImageFit.Cover)
        .backgroundColor(ThemeUtil.getColor('surfaceVariant'))
      Column() {
        Text(playlist.title)
          .fontSize(ThemeUtil.getFontSize('md'))
          .fontColor(ThemeUtil.getColor('textPrimary'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text((playlist.songCount === undefined ? 0 : playlist.songCount).toString() + ' 首')
          .fontSize(ThemeUtil.getFontSize('xs'))
          .fontColor(ThemeUtil.getColor('textHint'))
          .margin({ top: 4 })
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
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

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      // 隐藏节点：建立对主题版本的依赖，使深浅色切换能驱动整页重建
      Text(this.themeVersion.toString())
        .fontSize(0)
        .width(0)
        .height(0)
      Column() {
        NavBar({ title: '用户主页' })

        if (this.isLoading) {
          LoadingView({ message: '加载中' })
            .layoutWeight(1)
        } else if (this.errorMessage.length > 0) {
          ErrorView({
            message: '加载失败',
            subMessage: this.errorMessage,
            onRetry: () => this.load()
          })
            .layoutWeight(1)
        } else if (this.profile === null) {
          EmptyView({ message: '用户不存在' })
            .layoutWeight(1)
        } else {
          Scroll() {
            Column() {
              this.buildProfileHeader()

              Text('公开歌单')
                .fontSize(ThemeUtil.getFontSize('sm'))
                .fontWeight(FontWeight.Medium)
                .fontColor(ThemeUtil.getColor('textPrimary'))
                .width('100%')
                .padding({ left: ThemeUtil.getSpacing('md'), top: ThemeUtil.getSpacing('lg'), bottom: ThemeUtil.getSpacing('sm') })

              if (this.publicPlaylists().length === 0) {
                Text('该用户还没有公开歌单')
                  .fontSize(ThemeUtil.getFontSize('sm'))
                  .fontColor(ThemeUtil.getColor('textHint'))
                  .width('100%')
                  .textAlign(TextAlign.Center)
                  .padding({ top: ThemeUtil.getSpacing('lg'), bottom: ThemeUtil.getSpacing('lg') })
              } else {
                ForEach(this.publicPlaylists(), (playlist: Playlist) => {
                  this.playlistRow(playlist)
                }, (playlist: Playlist) => playlist.playlistId.toString())
              }
            }
            .width('100%')
            .padding({ bottom: Layout.PAGE_BOTTOM_INSET })
          }
          .layoutWeight(1)
          .scrollBar(BarState.Off)
          .align(Alignment.Top)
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