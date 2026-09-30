/**
 * 歌单广场：精选歌单 / 我的收藏
 */
import { ThemeUtil, Motion, Layout } from '../../utils/ThemeUtil';
import { SafeUtil } from '../../utils/SafeUtil';
import { NavUtil } from '../../utils/NavUtil';
import { ApiService } from '../../api/ApiService';
import { GlobalDataManager } from '../../utils/GlobalDataManager';
import { Playlist, PlaylistQuery, playlistItems, pageTotal } from '../../types/common';
import { NavBar } from '../../components/common/NavBar';
import { BottomPlayer } from '../../components/BottomPlayer';
import { LoadingView } from '../../components/common/LoadingView';
import { EmptyView } from '../../components/common/EmptyView';

@Entry
@Component
struct PlaylistListPage {
  /**
   * 订阅全局主题版本：系统深浅色变化或用户切换主题时，
   * 页面颜色 token 需要重新计算并重建 UI。
   */
  @StorageLink('themeVersion') themeVersion: number = 0;
  @State playlists: Playlist[] = [];
  @State keyword: string = '';
  @State activeTab: number = 0;
  @State isLoading: boolean = true;
  @State loadingMore: boolean = false;
  @State total: number = 0;

  private currentPage: number = 1;
  private readonly PAGE_SIZE: number = 12;
  private globalData: GlobalDataManager = GlobalDataManager.getInstance();

  aboutToAppear(): void {
    this.load(true);
  }

  private async load(reset: boolean): Promise<void> {
    if (reset) {
      this.isLoading = true;
      this.currentPage = 1;
    } else {
      this.loadingMore = true;
    }
    try {
      const query: PlaylistQuery = {
        pageNum: this.currentPage,
        pageSize: this.PAGE_SIZE,
        title: this.keyword.length > 0 ? this.keyword : undefined,
        style: undefined
      };
      const result = this.activeTab === 1
        ? await ApiService.getFavoritePlaylists(query)
        : await ApiService.getAllPlaylists(query);
      if (result.code === 0 && result.data) {
        this.total = pageTotal(result.data);
        const list: Playlist[] = playlistItems(result.data);
        this.playlists = reset ? list : this.playlists.concat(list);
      } else if (reset) {
        this.playlists = [];
        this.total = 0;
      }
    } catch (error) {
      console.error('加载歌单失败: ' + JSON.stringify(error));
    } finally {
      this.isLoading = false;
      this.loadingMore = false;
    }
  }

  private switchTab(index: number): void {
    if (this.activeTab === index) {
      return;
    }
    if (index === 1 && !this.globalData.getIsLoggedIn()) {
      NavUtil.push('pages/Login/LoginPage');
      return;
    }
    this.activeTab = index;
    this.load(true);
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
      NavBar({ title: '歌单' })

      Row() {
        Image($r('app.media.search'))
          .width(16)
          .height(16)
          .opacity(0.5)
          .margin({ left: 12 })
        TextInput({ placeholder: '搜索歌单', text: this.keyword })
          .layoutWeight(1)
          .height(42)
          .backgroundColor(Color.Transparent)
          .fontSize(ThemeUtil.getFontSize('sm'))
          .padding({ left: 8, right: 8 })
          .onChange((value: string) => this.keyword = value)
          .onSubmit(() => this.load(true))
        if (this.keyword.length > 0) {
          Image($r('app.media.clear'))
            .width(16)
            .height(16)
            .margin({ right: 12 })
            .onClick(() => {
              this.keyword = '';
              this.load(true);
            })
            .clickEffect({ level: ClickEffectLevel.LIGHT })
        }
      }
      .width('100%')
      .height(42)
      .backgroundColor(ThemeUtil.getColor('surface'))
      .borderRadius(ThemeUtil.getBorderRadius('full'))
      .margin({ left: ThemeUtil.getSpacing('md'), right: ThemeUtil.getSpacing('md') })
      .margin({ bottom: ThemeUtil.getSpacing('sm') })

      Row() {
        ForEach(['精选歌单', '我的收藏'], (label: string, index: number) => {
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

      if (this.isLoading) {
        LoadingView({ message: '加载中' })
          .layoutWeight(1)
      } else if (this.playlists.length === 0) {
        EmptyView({
          message: this.activeTab === 1 ? '还没有收藏歌单' : '暂时没有歌单',
          subMessage: this.activeTab === 1 ? '去歌单详情页点收藏吧' : '换个关键词试试'
        })
          .layoutWeight(1)
      } else {
        Grid() {
          ForEach(this.playlists, (playlist: Playlist) => {
            GridItem() {
              Column() {
                Stack({ alignContent: Alignment.BottomEnd }) {
                  Image(SafeUtil.image(playlist.coverUrl, $r('app.media.default_cover')))
                    .width('100%')
                    .aspectRatio(1)
                    .borderRadius(ThemeUtil.getBorderRadius('lg'))
                    .objectFit(ImageFit.Cover)
                    .backgroundColor(ThemeUtil.getColor('surfaceVariant'))
                  Column() {
                    Image($r('app.media.play'))
                      .width(14)
                      .height(14)
                  }
                  .width(32)
                  .height(32)
                  .borderRadius(ThemeUtil.getBorderRadius('full'))
                  .backgroundColor(ThemeUtil.hexToRgba('#FFFFFF', 0.92))
                  .justifyContent(FlexAlign.Center)
                  .margin({ right: ThemeUtil.getSpacing('sm'), bottom: ThemeUtil.getSpacing('sm') })
                }
                .width('100%')
                .aspectRatio(1)
                .shadow(ThemeUtil.elevation(1))

                Text(playlist.title)
                  .fontSize(ThemeUtil.getFontSize('sm'))
                  .fontColor(ThemeUtil.getColor('textPrimary'))
                  .maxLines(2)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .width('100%')
                  .margin({ top: ThemeUtil.getSpacing('sm') })
              }
              .width('100%')
              .onClick(() => NavUtil.push('pages/PlaylistDetail/PlaylistDetailPage', { playlistId: playlist.playlistId }))
              .clickEffect({ level: ClickEffectLevel.LIGHT })
            }
          }, (playlist: Playlist) => playlist.playlistId.toString())
        }
        .layoutWeight(1)
        .columnsTemplate('1fr 1fr')
        .columnsGap(ThemeUtil.getSpacing('md'))
        .rowsGap(ThemeUtil.getSpacing('lg'))
        .padding({ left: ThemeUtil.getSpacing('md'), right: ThemeUtil.getSpacing('md'), bottom: Layout.PAGE_BOTTOM_INSET })
        .scrollBar(BarState.Off)
        .onReachEnd(() => {
          if (!this.isLoading && !this.loadingMore && this.playlists.length < this.total) {
            this.currentPage++;
            this.load(false);
          }
        })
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
