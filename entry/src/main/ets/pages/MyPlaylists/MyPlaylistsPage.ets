/**
 * 我的歌单：**我创建的** / 我收藏的（契约 §3.3）
 *
 * 改造点：此前第一个 tab 是「全部歌单」（用 getAllPlaylists 凑数，因为后端没有
 * 按创建者筛选的接口）。本轮后端提供了 `GET /playlist/getMyPlaylists`，
 * 因此改为语义正确的「我创建的」。
 *
 * ⚠ 契约 §8 数据现实：用户歌单本轮才上线，首次进入**必是空态**，
 * 需要有引导文案 + 「创建歌单」按钮（而不是一句干巴巴的"暂无数据"）。
 */
import { ThemeUtil, Motion, Layout } from '../../utils/ThemeUtil';
import { SafeUtil } from '../../utils/SafeUtil';
import { NavUtil } from '../../utils/NavUtil';
import { ApiService } from '../../api/ApiService';
import { GlobalDataManager } from '../../utils/GlobalDataManager';
import { Playlist, PlaylistQuery, playlistItems } from '../../types/common';
import { NavBar } from '../../components/common/NavBar';
import { BottomPlayer } from '../../components/BottomPlayer';
import { LoadingView } from '../../components/common/LoadingView';
import { EmptyView } from '../../components/common/EmptyView';

const PAGE_SIZE: number = 50;

@Entry
@Component
struct MyPlaylistsPage {
  /**
   * 订阅全局主题版本：系统深浅色变化或用户切换主题时，
   * 页面颜色 token 需要重新计算并重建 UI。
   */
  @StorageLink('themeVersion') themeVersion: number = 0;
  /** 我创建的歌单 */
  @State myPlaylists: Playlist[] = [];
  @State favoritePlaylists: Playlist[] = [];
  @State activeTab: number = 0;
  @State isLoading: boolean = true;
  /** 创建/编辑弹窗 */
  @State showEditor: boolean = false;
  @State editorTitle: string = '';
  @State editorIntro: string = '';
  @State editorPublic: boolean = true;
  @State editorError: string = '';
  @State submitting: boolean = false;
  /** 正在编辑的歌单 id；0 = 新建 */
  private editingId: number = 0;

  private globalData: GlobalDataManager = GlobalDataManager.getInstance();

  aboutToAppear(): void {
    this.loadMine();
  }

  private async loadMine(): Promise<void> {
    this.isLoading = true;
    try {
      const result = await ApiService.getMyPlaylists(1, PAGE_SIZE);
      if (result.code === 0) {
        this.myPlaylists = playlistItems(result.data);
      }
    } catch (error) {
      console.error('加载我的歌单失败: ' + JSON.stringify(error));
    } finally {
      this.isLoading = false;
    }
  }

  private async loadFavorites(): Promise<void> {
    try {
      const query: PlaylistQuery = { pageNum: 1, pageSize: PAGE_SIZE, title: undefined, style: undefined };
      const result = await ApiService.getFavoritePlaylists(query);
      if (result.code === 0) {
        this.favoritePlaylists = playlistItems(result.data);
      }
    } catch (error) {
      console.error('加载收藏歌单失败: ' + JSON.stringify(error));
    }
  }

  private switchTab(index: number): void {
    if (this.activeTab === index) {
      return;
    }
    this.activeTab = index;
    if (index === 1 && this.favoritePlaylists.length === 0) {
      this.loadFavorites();
    }
  }

  private currentList(): Playlist[] {
    return this.activeTab === 0 ? this.myPlaylists : this.favoritePlaylists;
  }

  private requireLogin(): boolean {
    if (this.globalData.getIsLoggedIn()) {
      return true;
    }
    NavUtil.push('pages/Login/LoginPage');
    return false;
  }

  /** 打开新建弹窗 */
  private openCreate(): void {
    if (!this.requireLogin()) {
      return;
    }
    this.editingId = 0;
    this.editorTitle = '';
    this.editorIntro = '';
    this.editorPublic = true;
    this.editorError = '';
    this.showEditor = true;
  }

  /** 打开编辑弹窗 */
  private openEdit(playlist: Playlist): void {
    this.editingId = playlist.playlistId;
    this.editorTitle = playlist.title;
    this.editorIntro = '';
    // isPublic 缺省按公开处理（后端新歌单默认 1）
    this.editorPublic = playlist.isPublic === undefined || playlist.isPublic === 1;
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
      if (this.editingId > 0) {
        const result = await ApiService.updateMyPlaylist({
          playlistId: this.editingId,
          title: title,
          introduction: this.editorIntro.trim(),
          isPublic: this.editorPublic ? 1 : 0
        });
        if (result.code !== 0) {
          this.editorError = SafeUtil.text(result.message);
          return;
        }
      } else {
        const result = await ApiService.createMyPlaylist({
          title: title,
          introduction: this.editorIntro.trim(),
          isPublic: this.editorPublic ? 1 : 0
        });
        if (result.code !== 0) {
          this.editorError = SafeUtil.text(result.message);
          return;
        }
      }
      this.showEditor = false;
      // 契约 §8 提示：创建接口不返回新 id，需要重查列表（这里直接重载）
      await this.loadMine();
      this.activeTab = 0;
      this.toast(this.editingId > 0 ? '已更新' : '已创建');
    } catch (error) {
      console.error('保存歌单失败: ' + JSON.stringify(error));
      this.editorError = '保存失败，请稍后重试';
    } finally {
      this.submitting = false;
    }
  }

  private confirmDelete(playlist: Playlist): void {
    this.getUIContext().showAlertDialog({
      title: '删除歌单',
      message: '确定删除「' + playlist.title + '」吗？歌单内的歌曲不会被删除。',
      autoCancel: true,
      alignment: DialogAlignment.Center,
      primaryButton: { value: '取消', action: () => {} },
      secondaryButton: {
        value: '删除',
        fontColor: ThemeUtil.getColor('error'),
        action: () => this.doDelete(playlist)
      }
    });
  }

  private async doDelete(playlist: Playlist): Promise<void> {
    try {
      const result = await ApiService.deleteMyPlaylist(playlist.playlistId);
      if (result.code === 0) {
        await this.loadMine();
        this.toast('已删除');
      } else {
        this.toast(SafeUtil.text(result.message));
      }
    } catch (error) {
      console.error('删除歌单失败: ' + JSON.stringify(error));
      this.toast('删除失败，请稍后重试');
    }
  }

  /** 长按「我创建的」条目：编辑 / 删除（官方歌单与别人的歌单不在这个列表里） */
  private showActions(playlist: Playlist): void {
    this.getUIContext().showActionSheet({
      title: playlist.title,
      message: (playlist.songCount === undefined ? 0 : playlist.songCount).toString() + ' 首歌曲',
      autoCancel: true,
      sheets: [
        {
          title: '编辑信息',
          action: () => this.openEdit(playlist)
        },
        {
          title: '删除歌单',
          action: () => this.confirmDelete(playlist)
        }
      ]
    });
  }

  private toast(message: string): void {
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

  @Builder
  private tabs() {
    Row() {
      ForEach(['我创建的', '我收藏的'], (label: string, index: number) => {
        Column() {
          Text(label)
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
        .onClick(() => this.switchTab(index))
        .clickEffect({ level: ClickEffectLevel.LIGHT })
      }, (label: string) => label)
    }
    .width('100%')
    .margin({ bottom: ThemeUtil.getSpacing('sm') })
  }

  @Builder
  private playlistRow(playlist: Playlist, editable: boolean) {
    Row() {
      Image(SafeUtil.image(playlist.coverUrl, $r('app.media.default_cover')))
        .width(60)
        .height(60)
        .borderRadius(ThemeUtil.getBorderRadius('md'))
        .objectFit(ImageFit.Cover)
        .backgroundColor(ThemeUtil.getColor('surfaceVariant'))
      Column() {
        Text(playlist.title)
          .fontSize(ThemeUtil.getFontSize('md'))
          .fontColor(ThemeUtil.getColor('textPrimary'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Row({ space: 6 }) {
          Text((playlist.songCount === undefined ? 0 : playlist.songCount).toString() + ' 首')
            .fontSize(ThemeUtil.getFontSize('xs'))
            .fontColor(ThemeUtil.getColor('textHint'))
          if (playlist.isPublic !== undefined && playlist.isPublic === 0) {
            Text('私密')
              .fontSize(ThemeUtil.getFontSize('xs'))
              .fontColor(ThemeUtil.getColor('textHint'))
              .padding({ left: 6, right: 6, top: 1, bottom: 1 })
              .backgroundColor(ThemeUtil.getColor('surfaceVariant'))
              .borderRadius(ThemeUtil.getBorderRadius('sm'))
          }
        }
        .margin({ top: 4 })
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
      .margin({ left: ThemeUtil.getSpacing('md') })

      if (editable) {
        Image($r('app.media.more'))
          .width(18)
          .height(18)
          .opacity(0.5)
          .padding(6)
          .onClick(() => this.showActions(playlist))
          .clickEffect({ level: ClickEffectLevel.LIGHT })
      }
      Image($r('app.media.arrow_right'))
        .width(16)
        .height(16)
        .opacity(0.45)
    }
    .width('100%')
    .height(80)
    .padding({ left: ThemeUtil.getSpacing('md'), right: ThemeUtil.getSpacing('md') })
    .onClick(() => NavUtil.push('pages/PlaylistDetail/PlaylistDetailPage', { playlistId: playlist.playlistId }))
    .clickEffect({ level: ClickEffectLevel.LIGHT })
  }

  /** 新建 / 编辑歌单弹窗（自绘，与 UserPage 的弹窗风格一致） */
  @Builder
  private editorDialog() {
    Column() {
      Text(this.editingId > 0 ? '编辑歌单' : '创建歌单')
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

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      // 隐藏节点：建立对主题版本的依赖，使深浅色切换能驱动整页重建
      Text(this.themeVersion.toString())
        .fontSize(0)
        .width(0)
        .height(0)
      Column() {
        NavBar({ title: '我的歌单' })
        this.tabs()

        if (this.isLoading) {
          LoadingView({ message: '加载中' })
            .layoutWeight(1)
        } else if (this.currentList().length === 0) {
          EmptyView({
            message: this.activeTab === 0 ? '还没有创建歌单' : '还没有收藏歌单',
            subMessage: this.activeTab === 0 ? '创建一个歌单，把喜欢的歌收进来' : '去歌单广场看看',
            actionText: this.activeTab === 0 ? '创建歌单' : '',
            onAction: () => this.openCreate()
          })
            .layoutWeight(1)
        } else {
          List() {
            ForEach(this.currentList(), (playlist: Playlist) => {
              ListItem() {
                this.playlistRow(playlist, this.activeTab === 0)
              }
            }, (playlist: Playlist) => playlist.playlistId.toString())
          }
          .layoutWeight(1)
          .scrollBar(BarState.Off)
          .divider({ strokeWidth: 1, color: ThemeUtil.getColor('divider'), startMargin: 88, endMargin: ThemeUtil.getSpacing('md') })
          .padding({ bottom: Layout.PAGE_BOTTOM_INSET })
        }
      }
      .width('100%')
      .height('100%')
      .backgroundColor(ThemeUtil.getColor('background'))

      // 新建按钮：只在「我创建的」tab 显示
      if (this.activeTab === 0 && this.currentList().length > 0) {
        Button('+ 创建歌单')
          .height(42)
          .fontSize(ThemeUtil.getFontSize('sm'))
          .fontColor(ThemeUtil.getColor('onPrimary'))
          .backgroundColor(ThemeUtil.getColor('primary'))
          .borderRadius(ThemeUtil.getBorderRadius('full'))
          .padding({ left: ThemeUtil.getSpacing('xl'), right: ThemeUtil.getSpacing('xl') })
          .margin({ bottom: 96 })
          .onClick(() => this.openCreate())
          .clickEffect({ level: ClickEffectLevel.LIGHT })
      }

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
}
