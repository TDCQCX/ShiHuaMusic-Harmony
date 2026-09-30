/**
 * 我的歌单：创建的歌单（全部歌单）/ 收藏的歌单
 *
 * 说明：后端未提供「按创建者筛选」接口，因此第一个标签展示全部歌单。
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

@Entry
@Component
struct MyPlaylistsPage {
  /**
   * 订阅全局主题版本：系统深浅色变化或用户切换主题时，
   * 页面颜色 token 需要重新计算并重建 UI。
   */
  @StorageLink('themeVersion') themeVersion: number = 0;
  @State allPlaylists: Playlist[] = [];
  @State favoritePlaylists: Playlist[] = [];
  @State activeTab: number = 0;
  @State isLoading: boolean = true;

  private globalData: GlobalDataManager = GlobalDataManager.getInstance();

  aboutToAppear(): void {
    this.loadAll();
  }

  private async loadAll(): Promise<void> {
    try {
      const query: PlaylistQuery = { pageNum: 1, pageSize: 50, title: undefined, style: undefined };
      const result = await ApiService.getAllPlaylists(query);
      if (result.code === 0 && result.data) {
        this.allPlaylists = playlistItems(result.data);
      }
    } catch (error) {
      console.error('加载歌单失败: ' + JSON.stringify(error));
    } finally {
      this.isLoading = false;
    }
  }

  private async loadFavorites(): Promise<void> {
    try {
      const query: PlaylistQuery = { pageNum: 1, pageSize: 50, title: undefined, style: undefined };
      const result = await ApiService.getFavoritePlaylists(query);
      if (result.code === 0 && result.data) {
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
    return this.activeTab === 0 ? this.allPlaylists : this.favoritePlaylists;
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
      NavBar({ title: '我的歌单' })

      Row() {
        ForEach(['歌单', '收藏'], (label: string, index: number) => {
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
      } else if (this.currentList().length === 0) {
        EmptyView({
          message: this.activeTab === 0 ? '暂无歌单' : '暂无收藏歌单',
          subMessage: '去歌单广场看看'
        })
          .layoutWeight(1)
      } else {
        List() {
          ForEach(this.currentList(), (playlist: Playlist) => {
            ListItem() {
              Row() {
                Image(SafeUtil.image(playlist.coverUrl, $r('app.media.default_cover')))
                  .width(60)
                  .height(60)
                  .borderRadius(ThemeUtil.getBorderRadius('md'))
                  .objectFit(ImageFit.Cover)
                  .backgroundColor(ThemeUtil.getColor('surfaceVariant'))
                Text(playlist.title)
                  .fontSize(ThemeUtil.getFontSize('md'))
                  .fontColor(ThemeUtil.getColor('textPrimary'))
                  .maxLines(2)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .layoutWeight(1)
                  .margin({ left: ThemeUtil.getSpacing('md') })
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

      BottomPlayer()
        .width('92%')
        .margin({ bottom: ThemeUtil.getSpacing('sm') })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(ThemeUtil.getColor('background'))
  }
}
