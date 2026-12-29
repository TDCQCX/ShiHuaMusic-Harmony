/**
 * 专辑列表（契约 §3.2）
 *
 * `GET /album/getAllAlbums?pageNum&pageSize&keyword&artistId` 返回分页对象。
 * ⚠ 契约 §8 数据现实：专辑名有 180/250 带**未闭合括号**（如 `Red Pill Blues (Deluxe`），
 * 这是原始数据的问题，**按原样展示**，不要自动补括号或截断 —— 改了会让用户找不到同一张专辑。
 */
import { ThemeUtil, Layout, Motion } from '../../utils/ThemeUtil';
import { SafeUtil } from '../../utils/SafeUtil';
import { NavUtil } from '../../utils/NavUtil';
import { ApiService } from '../../api/ApiService';
import { Album, AlbumQuery, ApiResult, NavParams, PageData, albumItems, pageTotal } from '../../types/common';
import { NavBar } from '../../components/common/NavBar';
import { BottomPlayer } from '../../components/BottomPlayer';
import { LoadingView } from '../../components/common/LoadingView';
import { EmptyView } from '../../components/common/EmptyView';

const PAGE_SIZE: number = 20;

@Entry
@Component
struct AlbumListPage {
  /**
   * 订阅全局主题版本：系统深浅色变化或用户切换主题时，
   * 页面颜色 token 需要重新计算并重建 UI。
   */
  @StorageLink('themeVersion') themeVersion: number = 0;
  @State albums: Album[] = [];
  @State keyword: string = '';
  @State isLoading: boolean = true;
  @State loadingMore: boolean = false;
  @State total: number = 0;

  /** 从歌手详情进来时带上 artistId，只显示该歌手的专辑 */
  private artistId: number = 0;
  private artistName: string = '';
  private currentPage: number = 1;

  aboutToAppear(): void {
    const params = NavUtil.getParams() as NavParams;
    if (params !== null && params !== undefined) {
      if (params.artistId !== undefined) {
        this.artistId = params.artistId;
      }
      if (params.artistName !== undefined) {
        this.artistName = SafeUtil.text(params.artistName);
      }
    }
    this.load(true);
  }

  /**
   * 拉某歌手的专辑（契约 §3.2：**裸数组，不分页**）。
   * 返回形状与 getAllAlbums 不同，这里统一包成 PageData 供调用方复用同一段逻辑。
   */
  private async fetchArtistAlbums(): Promise<ApiResult<PageData<Album>>> {
    const result: ApiResult<Album[]> = await ApiService.getArtistAlbums(this.artistId);
    const wrapped: ApiResult<PageData<Album>> = {
      code: result.code,
      message: result.message,
      data: result.data === undefined || result.data === null
        ? undefined
        : { total: result.data.length, items: result.data }
    };
    return wrapped;
  }

  private async load(reset: boolean): Promise<void> {
    if (reset) {
      this.isLoading = this.albums.length === 0;
      this.currentPage = 1;
      // 重载期间禁止触底加载：否则列表还能滚动，onReachEnd 会先自增页码发出
      // 第 2 页请求，早于第 1 页返回，导致搜索结果与下一页数据混排
      this.loadingMore = true;
    } else {
      this.loadingMore = true;
    }
    try {
      const query: AlbumQuery = {
        pageNum: this.currentPage,
        pageSize: PAGE_SIZE,
        keyword: this.keyword.length > 0 ? this.keyword : undefined,
        artistId: this.artistId > 0 ? this.artistId : undefined
      };
      // 指定了歌手时走「该歌手的专辑」接口（契约 §3.2，裸数组不分页），
      // 否则走分页的 getAllAlbums
      const result = this.artistId > 0
        ? await this.fetchArtistAlbums()
        : await ApiService.getAllAlbums(query);
      if (result.code === 0) {
        const items: Album[] = albumItems(result.data);
        this.total = pageTotal(result.data);
        if (this.currentPage === 1) {
          this.albums = items;
        } else {
          const merged: Album[] = this.albums.slice();
          items.forEach((item: Album) => merged.push(item));
          this.albums = merged;
        }
      } else {
        // 失败时回退页码，避免下一页请求跳过这一页（数据永久丢失）
        if (!reset) {
          this.currentPage = Math.max(1, this.currentPage - 1);
        }
      }
    } catch (error) {
      console.error('加载专辑列表失败: ' + JSON.stringify(error));
      if (!reset) {
        this.currentPage = Math.max(1, this.currentPage - 1);
      }
    } finally {
      this.isLoading = false;
      this.loadingMore = false;
    }
  }

  private onReachEnd(): void {
    if (this.isLoading || this.loadingMore || this.albums.length >= this.total) {
      return;
    }
    this.currentPage++;
    this.load(false);
  }

  pageTransition() {
    PageTransitionEnter({ duration: Motion.PAGE, curve: Curve.EaseOut })
      .opacity(0)
      .translate({ y: 20 })
    PageTransitionExit({ duration: Motion.FAST, curve: Curve.EaseIn })
      .opacity(0)
  }

  @Builder
  private searchBar() {
    Row({ space: ThemeUtil.getSpacing('sm') }) {
      SymbolGlyph($r('sys.symbol.magnifyingglass'))
        .fontSize(16)
        .fontColor([ThemeUtil.getColor('textHint')])
      TextInput({ placeholder: '搜索专辑名', text: this.keyword })
        .layoutWeight(1)
        .height(38)
        .backgroundColor(Color.Transparent)
        .fontSize(ThemeUtil.getFontSize('sm'))
        .placeholderColor(ThemeUtil.getColor('textHint'))
        .onChange((value: string) => {
          this.keyword = value;
        })
        .onSubmit(() => this.load(true))
    }
    .width('100%')
    .padding({ left: ThemeUtil.getSpacing('md'), right: ThemeUtil.getSpacing('md') })
    .backgroundColor(ThemeUtil.getColor('surface'))
    .borderRadius(ThemeUtil.getBorderRadius('full'))
    .margin({ left: ThemeUtil.getSpacing('md'), right: ThemeUtil.getSpacing('md'), bottom: ThemeUtil.getSpacing('sm') })
  }

  @Builder
  private albumCard(entry: RepeatItem<Album>) {
    Column() {
      Image(SafeUtil.image(entry.item.coverUrl, $r('app.media.default_cover')))
        .width(104)
        .height(104)
        .borderRadius(ThemeUtil.getBorderRadius('md'))
        .objectFit(ImageFit.Cover)
        .backgroundColor(ThemeUtil.getColor('surfaceVariant'))
      // 专辑名原样展示（可能带未闭合括号，契约 §8 明确要求不要清洗）
      Text(entry.item.title)
        .fontSize(ThemeUtil.getFontSize('sm'))
        .fontColor(ThemeUtil.getColor('textPrimary'))
        .maxLines(2)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .width(104)
        .margin({ top: ThemeUtil.getSpacing('sm') })
      Text(SafeUtil.text(entry.item.artistName) + ' · ' + entry.item.songCount.toString() + ' 首')
        .fontSize(ThemeUtil.getFontSize('xs'))
        .fontColor(ThemeUtil.getColor('textHint'))
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .width(104)
        .margin({ top: 3 })
    }
    .width(104)
    .alignItems(HorizontalAlign.Start)
    .onClick(() => NavUtil.push('pages/Album/AlbumDetailPage', { albumId: entry.item.albumId }))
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
        NavBar({ title: this.artistId > 0 && this.artistName.length > 0
          ? this.artistName + '的专辑' : '专辑' })
        this.searchBar()

        if (this.isLoading) {
          LoadingView({ message: '加载中' })
            .layoutWeight(1)
        } else if (this.albums.length === 0) {
          EmptyView({
            message: '没有找到专辑',
            subMessage: this.keyword.length > 0 ? '换个关键词试试' : '稍后再来看看'
          })
            .layoutWeight(1)
        } else {
          // 三列卡片：专辑封面是方图，网格比列表更省空间
          Grid() {
            Repeat<Album>(this.albums)
              .each((entry: RepeatItem<Album>) => {
                GridItem() {
                  this.albumCard(entry)
                }
              })
              .key((album: Album) => album.albumId.toString())
              .virtualScroll()

            if (this.loadingMore) {
              GridItem() {
                Row() {
                  LoadingView({ message: '' })
                    .height(56)
                }
                .width('100%')
                .justifyContent(FlexAlign.Center)
              }
            }
          }
          .columnsTemplate('1fr 1fr 1fr')
          .columnsGap(ThemeUtil.getSpacing('sm'))
          .rowsGap(ThemeUtil.getSpacing('md'))
          .layoutWeight(1)
          .scrollBar(BarState.Off)
          .edgeEffect(EdgeEffect.Spring)
          .onReachEnd(() => this.onReachEnd())
          .padding({ left: ThemeUtil.getSpacing('md'), right: ThemeUtil.getSpacing('md'), bottom: Layout.PAGE_BOTTOM_INSET })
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