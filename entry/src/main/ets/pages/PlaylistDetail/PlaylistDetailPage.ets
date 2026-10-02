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
import { NavParams, PlaylistDetail, Song, TrackModel } from '../../types/common';
import { SongRow } from '../../components/SongRow';
import { NavBar } from '../../components/common/NavBar';
import { BottomPlayer } from '../../components/BottomPlayer';
import { CommentSection } from '../../components/CommentSection';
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
  /** 编辑歌单弹窗（仅 canEdit 时可达） */
  @State showEditor: boolean = false;
  @State editorTitle: string = '';
  @State editorIntro: string = '';
  @State editorPublic: boolean = true;
  @State editorError: string = '';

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

  /** 歌单创建者 id；0 表示官方歌单（契约 §4.3：userId 为 null） */
  private creatorId(): number {
    const detail: PlaylistDetail | null = this.playlist;
    if (detail === null || detail.userId === undefined || detail.userId === null) {
      return 0;
    }
    return detail.userId;
  }

  /** 创建者展示文案：官方歌单显示品牌名，用户歌单显示可点的「创建者」 */
  private creatorLabel(): string {
    return this.creatorId() > 0 ? '查看创建者主页' : 'ShiHua Music';
  }

  /**
   * 是否可编辑：**一律用接口返回的 canEdit**（契约 §4.3）。
   * 匿名时恒为 false；官方歌单也恒为 false。
   */
  private canEdit(): boolean {
    return this.playlist !== null && this.playlist.canEdit === true;
  }

  /** 管理歌单：编辑信息 / 删除（契约 §3.3；官方与别人的歌单 → code:1「您没有权限访问此资源」） */
  private showManageActions(): void {
    this.getUIContext().showActionSheet({
      title: '歌单管理',
      message: this.playlist !== null ? this.playlist.title : '',
      autoCancel: true,
      sheets: [
        {
          title: '编辑信息',
          action: () => this.openEditor()
        },
        {
          title: '删除歌单',
          action: () => this.confirmDeletePlaylist()
        }
      ]
    });
  }

  private openEditor(): void {
    const detail: PlaylistDetail | null = this.playlist;
    if (detail === null) {
      return;
    }
    this.editorTitle = detail.title;
    this.editorIntro = SafeUtil.text(detail.introduction);
    this.editorPublic = detail.isPublic === undefined || detail.isPublic === 1;
    this.editorError = '';
    this.showEditor = true;
  }

  private async submitEditor(): Promise<void> {
    const title: string = this.editorTitle.trim();
    if (title.length === 0) {
      this.editorError = '歌单标题不能为空';
      return;
    }
    this.submitting = true;
    this.editorError = '';
    try {
      const result = await ApiService.updateMyPlaylist({
        playlistId: this.playlistId,
        title: title,
        introduction: this.editorIntro.trim(),
        isPublic: this.editorPublic ? 1 : 0
      });
      if (result.code === 0) {
        this.showEditor = false;
        await this.load();
        this.toast('已更新');
      } else {
        this.editorError = SafeUtil.hasText(result.message) ? SafeUtil.text(result.message) : '更新失败';
      }
    } catch (error) {
      console.error('更新歌单失败: ' + JSON.stringify(error));
      this.editorError = '更新失败，请稍后重试';
    } finally {
      this.submitting = false;
    }
  }

  private confirmDeletePlaylist(): void {
    this.getUIContext().showAlertDialog({
      title: '删除歌单',
      message: '确定删除这个歌单吗？歌单内的歌曲不会被删除。',
      autoCancel: true,
      alignment: DialogAlignment.Center,
      primaryButton: { value: '取消', action: () => {} },
      secondaryButton: {
        value: '删除',
        fontColor: ThemeUtil.getColor('error'),
        action: () => this.doDeletePlaylist()
      }
    });
  }

  private async doDeletePlaylist(): Promise<void> {
    try {
      const result = await ApiService.deleteMyPlaylist(this.playlistId);
      if (result.code === 0) {
        this.toast('已删除');
        // 歌单已不存在，直接返回上一页
        NavUtil.back();
      } else {
        this.toast(SafeUtil.hasText(result.message) ? SafeUtil.text(result.message) : '删除失败');
      }
    } catch (error) {
      console.error('删除歌单失败: ' + JSON.stringify(error));
      this.toast('删除失败，请稍后重试');
    }
  }

  /** 从歌单移除某首歌（仅 canEdit 时可用，契约 §3.3） */
  private removeSong(song: Song): void {
    ApiService.removeSongFromPlaylist({ playlistId: this.playlistId, songIds: [song.songId] }).then((result) => {
      if (result.code === 0) {
        this.load();
        this.toast(SafeUtil.hasText(result.message) ? SafeUtil.text(result.message) : '已移除');
      } else {
        this.toast(SafeUtil.hasText(result.message) ? SafeUtil.text(result.message) : '移除失败');
      }
    }).catch((error: Error) => {
      console.warn('移除歌曲失败: ' + JSON.stringify(error));
      this.toast('移除失败，请稍后重试');
    });
  }

  /**
   * 歌单内拖动排序（契约 §3.3）。
   *
   * 契约要求：`sortPlaylistSongs` **只对传入的 id 赋 0,1,2…**，未传入的保持原 sort_order。
   * 因此提交时**必须传完整列表**，否则顺序会乱。
   * 这里先在本地把数组换好位置（界面立刻响应），再把完整顺序提交上去。
   */
  private moveSong(from: number, to: number): void {
    const detail: PlaylistDetail | null = this.playlist;
    if (detail === null) {
      return;
    }
    const list: Song[] = detail.songs.slice();
    if (from < 0 || from >= list.length || to < 0 || to >= list.length || from === to) {
      return;
    }
    const moved: Song = list[from];
    list.splice(from, 1);
    list.splice(to, 0, moved);
    // 换引用让列表立刻重排
    const next: PlaylistDetail = {
      playlistId: detail.playlistId,
      title: detail.title,
      coverUrl: detail.coverUrl,
      introduction: detail.introduction,
      songs: list,
      likeStatus: detail.likeStatus,
      comments: detail.comments,
      songCount: detail.songCount,
      playCount: detail.playCount,
      userId: detail.userId,
      isPublic: detail.isPublic,
      canEdit: detail.canEdit
    };
    this.playlist = next;

    // 提交完整顺序（契约 §3.3）
    const ids: number[] = list.map((item: Song) => item.songId);
    ApiService.sortPlaylistSongs({ playlistId: this.playlistId, songIds: ids }).then((result) => {
      if (result.code !== 0) {
        this.toast(SafeUtil.hasText(result.message) ? SafeUtil.text(result.message) : '排序保存失败');
        // 失败就把服务端顺序拉回来，避免界面与后端不一致
        this.load();
      }
    }).catch((error: Error) => {
      console.warn('排序保存失败: ' + JSON.stringify(error));
      this.toast('排序保存失败，请稍后重试');
      this.load();
    });
  }

  private toast(message: string): void {
    try {
      this.getUIContext().getPromptAction().showToast({ message: message, duration: 1500 });
    } catch (error) {
      console.warn('提示弹窗失败: ' + JSON.stringify(error));
    }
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

  /** 回复歌单评论；parentId 由 CommentSection 传入（始终是顶层评论 id） */
  private submitReply(content: string, parentId: number): Promise<boolean> {
    return ApiService.addPlaylistComment(this.playlistId, content, parentId).then((result) => {
      if (result.code === 0) {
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
              if (this.canEdit() && this.playlist.songs.length > 1) {
                ListItem() {
                  Text('长按歌曲可拖动调整顺序')
                    .fontSize(ThemeUtil.getFontSize('xs'))
                    .fontColor(ThemeUtil.getColor('textHint'))
                    .width('100%')
                    .padding({ left: ThemeUtil.getSpacing('md'), bottom: ThemeUtil.getSpacing('sm') })
                }
              }
              ForEach(this.playlist.songs, (song: Song, index: number) => {
                ListItem() {
                  Row() {
                    SongRow({
                      song: song,
                      index: index,
                      active: this.currentTrackId === song.songId.toString(),
                      onPlay: (item: Song, itemIndex: number) => this.playSong(item, itemIndex)
                    })
                      .layoutWeight(1)
                    // 仅自己创建的歌单可移除单曲
                    if (this.canEdit()) {
                      Image($r('app.media.close'))
                        .width(16)
                        .height(16)
                        .opacity(0.45)
                        .padding(6)
                        .margin({ right: ThemeUtil.getSpacing('sm') })
                        .onClick(() => this.removeSong(song))
                        .clickEffect({ level: ClickEffectLevel.LIGHT })
                    }
                  }
                  .width('100%')
                }
              }, (song: Song) => song.songId.toString())
                // 长按拖动排序（契约 §3.3）：只在可编辑的歌单上启用
                .onMove((from: number, to: number) => {
                  if (this.canEdit()) {
                    this.moveSong(from, to);
                  }
                })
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
              // 契约 §5：comments 只含顶层评论，两层渲染 + 展开回复交给 CommentSection
              ListItem() {
                CommentSection({
                  comments: this.playlist.comments,
                  onSubmitReply: (content: string, parentId: number) => this.submitReply(content, parentId),
                  onRefresh: () => this.load(),
                  onToast: (message: string) => this.showToast(message)
                })
                  .width('100%')
              }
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

      // 编辑歌单弹窗（仅 canEdit 时可达，契约 §3.3）
      if (this.showEditor) {
        Column() {
          Blank()
            .layoutWeight(1)
            .onClick(() => this.showEditor = false)
          this.editorDialog()
        }
        .width('100%')
        .height('100%')
        .backgroundColor(ThemeUtil.getColor('overlay'))
      }

      BottomPlayer()
        .width('92%')
        .margin({ bottom: ThemeUtil.getSpacing('sm') })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(ThemeUtil.getColor('background'))
  }

  @Builder
  private editorDialog() {
    Column() {
      Text('编辑歌单')
        .fontSize(ThemeUtil.getFontSize('lg'))
        .fontWeight(FontWeight.Bold)
        .fontColor(ThemeUtil.getColor('textPrimary'))
        .width('100%')

      TextInput({ placeholder: '歌单标题（必填）', text: this.editorTitle })
        .width('100%')
        .height(44)
        .margin({ top: ThemeUtil.getSpacing('md') })
        .backgroundColor(ThemeUtil.getColor('surfaceVariant'))
        .borderRadius(ThemeUtil.getBorderRadius('sm'))
        .fontSize(ThemeUtil.getFontSize('sm'))
        .onChange((value: string) => this.editorTitle = value)

      TextArea({ placeholder: '简介（可选）', text: this.editorIntro })
        .width('100%')
        .height(72)
        .margin({ top: ThemeUtil.getSpacing('sm') })
        .backgroundColor(ThemeUtil.getColor('surfaceVariant'))
        .borderRadius(ThemeUtil.getBorderRadius('sm'))
        .fontSize(ThemeUtil.getFontSize('sm'))
        .onChange((value: string) => this.editorIntro = value)

      Row() {
        Text('公开歌单')
          .fontSize(ThemeUtil.getFontSize('sm'))
          .fontColor(ThemeUtil.getColor('textPrimary'))
        Blank()
        Toggle({ type: ToggleType.Switch, isOn: this.editorPublic })
          .selectedColor(ThemeUtil.getColor('primary'))
          .onChange((isOn: boolean) => this.editorPublic = isOn)
      }
      .width('100%')
      .margin({ top: ThemeUtil.getSpacing('sm') })

      if (this.editorError.length > 0) {
        Text(this.editorError)
          .fontSize(ThemeUtil.getFontSize('xs'))
          .fontColor(ThemeUtil.getColor('error'))
          .width('100%')
          .margin({ top: ThemeUtil.getSpacing('sm') })
      }

      Row({ space: ThemeUtil.getSpacing('md') }) {
        Button('取消')
          .layoutWeight(1)
          .height(42)
          .fontSize(ThemeUtil.getFontSize('sm'))
          .fontColor(ThemeUtil.getColor('textSecondary'))
          .backgroundColor(ThemeUtil.getColor('surfaceVariant'))
          .borderRadius(ThemeUtil.getBorderRadius('full'))
          .onClick(() => this.showEditor = false)
        Button(this.submitting ? '保存中' : '保存')
          .layoutWeight(1)
          .height(42)
          .fontSize(ThemeUtil.getFontSize('sm'))
          .fontColor(ThemeUtil.getColor('onPrimary'))
          .backgroundColor(ThemeUtil.getColor('primary'))
          .borderRadius(ThemeUtil.getBorderRadius('full'))
          .enabled(!this.submitting && this.editorTitle.trim().length > 0)
          .onClick(() => this.submitEditor())
      }
      .width('100%')
      .margin({ top: ThemeUtil.getSpacing('lg') })
    }
    .width('100%')
    .padding(ThemeUtil.getSpacing('lg'))
    .backgroundColor(ThemeUtil.getColor('surface'))
    .borderRadius({ topLeft: ThemeUtil.getBorderRadius('xl'), topRight: ThemeUtil.getBorderRadius('xl') })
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

          // 创建者可点进用户主页；官方歌单 userId 为 null（契约 §4.3）→ 只显示不可点
          Row({ space: 4 }) {
            Text(this.creatorLabel())
              .fontSize(ThemeUtil.getFontSize('xs'))
              .fontColor(this.creatorId() > 0
                ? ThemeUtil.getColor('primary') : ThemeUtil.getColor('textHint'))
            if (this.creatorId() > 0) {
              Image($r('app.media.arrow_right'))
                .width(11)
                .height(11)
                .opacity(0.8)
            }
          }
          .margin({ top: ThemeUtil.getSpacing('sm') })
          .onClick(() => {
            const uid: number = this.creatorId();
            if (uid > 0) {
              NavUtil.push('pages/UserProfile/UserProfilePage', { userId: uid });
            }
          })
          .clickEffect({ level: ClickEffectLevel.LIGHT })

          Row({ space: 6 }) {
            Text(this.playlist !== null ? this.playlist.songs.length.toString() + ' 首歌曲' : '')
              .fontSize(ThemeUtil.getFontSize('xs'))
              .fontColor(ThemeUtil.getColor('textHint'))
            // 契约 §4.3：playCount 是"歌单内歌曲 play_count 之和"，不是"歌单被播放次数"
            if (this.playlist !== null && this.playlist.playCount !== undefined
              && this.playlist.playCount !== null && this.playlist.playCount > 0) {
              Text('· ' + FormatUtil.formatPlayCount(this.playlist.playCount) + ' 次播放')
                .fontSize(ThemeUtil.getFontSize('xs'))
                .fontColor(ThemeUtil.getColor('textHint'))
            }
            // 契约 §4.3：私密歌单标记（isPublic=0）
            if (this.playlist !== null && this.playlist.isPublic !== undefined && this.playlist.isPublic === 0) {
              Text('私密')
                .fontSize(ThemeUtil.getFontSize('xs'))
                .fontColor(ThemeUtil.getColor('textHint'))
                .padding({ left: 6, right: 6, top: 1, bottom: 1 })
                .backgroundColor(ThemeUtil.getColor('surfaceVariant'))
                .borderRadius(ThemeUtil.getBorderRadius('sm'))
            }
          }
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

            // 契约 §4.3：编辑入口**只看接口返回的 canEdit**，
            // 不要自己比对 userId —— 匿名时 canEdit 恒 false，官方歌单与别人的歌单在客户端看起来一样
            if (this.canEdit()) {
              Row({ space: 5 }) {
                Image($r('app.media.more'))
                  .width(14)
                  .height(14)
                Text('管理')
                  .fontSize(ThemeUtil.getFontSize('xs'))
                  .fontColor(ThemeUtil.getColor('textPrimary'))
              }
              .height(34)
              .padding({ left: ThemeUtil.getSpacing('md'), right: ThemeUtil.getSpacing('md') })
              .backgroundColor(ThemeUtil.getColor('surfaceVariant'))
              .borderRadius(ThemeUtil.getBorderRadius('full'))
              .onClick(() => this.showManageActions())
              .clickEffect({ level: ClickEffectLevel.LIGHT })
            }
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

}
