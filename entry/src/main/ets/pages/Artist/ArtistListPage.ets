/**
 * 歌手列表：搜索 + 性别/地区筛选 + 网格 + 分页加载
 */
import { ThemeUtil, Motion, Layout } from '../../utils/ThemeUtil';
import { SafeUtil } from '../../utils/SafeUtil';
import { NavUtil } from '../../utils/NavUtil';
import { ApiService } from '../../api/ApiService';
import { Artist, ArtistQuery, artistItems, pageTotal } from '../../types/common';
import { NavBar } from '../../components/common/NavBar';
import { BottomPlayer } from '../../components/BottomPlayer';
import { LoadingView } from '../../components/common/LoadingView';
import { EmptyView } from '../../components/common/EmptyView';

interface FilterOption {
  label: string;
  value: string;
}

@Entry
@Component
struct ArtistListPage {
  /**
   * 订阅全局主题版本：系统深浅色变化或用户切换主题时，
   * 页面颜色 token 需要重新计算并重建 UI。
   */
  @StorageLink('themeVersion') themeVersion: number = 0;
  @State artists: Artist[] = [];
  @State keyword: string = '';
  @State gender: string = '-1';
  @State area: string = '-1';
  @State isLoading: boolean = true;
  @State loadingMore: boolean = false;
  @State total: number = 0;

  private currentPage: number = 1;
  private readonly PAGE_SIZE: number = 20;

  private genderOptions: FilterOption[] = [
    { label: '全部', value: '-1' },
    { label: '男歌手', value: '0' },
    { label: '女歌手', value: '1' },
    { label: '组合/乐队', value: '2' }
  ];

  private areaOptions: FilterOption[] = [
    { label: '全部', value: '-1' },
    { label: '中国', value: '中国' },
    { label: '美国', value: '美国' },
    { label: '韩国', value: '韩国' },
    { label: '日本', value: '日本' }
  ];

  aboutToAppear(): void {
    this.load(true);
  }

  private buildQuery(pageNum: number): ArtistQuery {
    return {
      pageNum: pageNum,
      pageSize: this.PAGE_SIZE,
      // 后端字段为 artistName
      artistName: this.keyword.length > 0 ? this.keyword : undefined,
      gender: this.gender === '-1' ? undefined : Number(this.gender),
      area: this.area === '-1' ? undefined : this.area
    };
  }

  private async load(reset: boolean): Promise<void> {
    if (reset) {
      this.isLoading = true;
      this.currentPage = 1;
    } else {
      this.loadingMore = true;
    }
    try {
      const result = await ApiService.getAllArtists(this.buildQuery(this.currentPage));
      if (result.code === 0 && result.data) {
        this.total = pageTotal(result.data);
        const list: Artist[] = artistItems(result.data);
        this.artists = reset ? list : this.artists.concat(list);
      }
    } catch (error) {
      console.error('加载歌手失败: ' + JSON.stringify(error));
    } finally {
      this.isLoading = false;
      this.loadingMore = false;
    }
  }

  private onFilterChange(): void {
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
      NavBar({ title: '歌手' })

      Row() {
        Image($r('app.media.search'))
          .width(16)
          .height(16)
          .opacity(0.5)
          .margin({ left: 12 })
        TextInput({ placeholder: '搜索歌手', text: this.keyword })
          .layoutWeight(1)
          .height(42)
          .backgroundColor(Color.Transparent)
          .fontSize(ThemeUtil.getFontSize('sm'))
          .padding({ left: 8, right: 8 })
          .onChange((value: string) => this.keyword = value)
          .onSubmit(() => this.onFilterChange())
        if (this.keyword.length > 0) {
          Image($r('app.media.clear'))
            .width(16)
            .height(16)
            .margin({ right: 12 })
            .onClick(() => {
              this.keyword = '';
              this.onFilterChange();
            })
            .clickEffect({ level: ClickEffectLevel.LIGHT })
        }
      }
      .width('100%')
      .height(42)
      .backgroundColor(ThemeUtil.getColor('surface'))
      .borderRadius(ThemeUtil.getBorderRadius('full'))
      .margin({ left: ThemeUtil.getSpacing('md'), right: ThemeUtil.getSpacing('md') })
      .margin({ bottom: ThemeUtil.getSpacing('md') })

      this.buildFilterRow(this.genderOptions, true)
      this.buildFilterRow(this.areaOptions, false)

      if (this.isLoading) {
        LoadingView({ message: '加载中' })
          .layoutWeight(1)
      } else if (this.artists.length === 0) {
        EmptyView({ message: '没有找到歌手', subMessage: '换个筛选条件试试' })
          .layoutWeight(1)
      } else {
        Grid() {
          ForEach(this.artists, (artist: Artist) => {
            GridItem() {
              Column() {
                Image(SafeUtil.image(artist.avatar, $r('app.media.default_avatar')))
                  .width(80)
                  .height(80)
                  .borderRadius(ThemeUtil.getBorderRadius('full'))
                  .objectFit(ImageFit.Cover)
                  .backgroundColor(ThemeUtil.getColor('surfaceVariant'))
                  .shadow(ThemeUtil.elevation(1))
                Text(artist.artistName)
                  .fontSize(ThemeUtil.getFontSize('xs'))
                  .fontColor(ThemeUtil.getColor('textPrimary'))
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .margin({ top: ThemeUtil.getSpacing('sm') })
              }
              .width('100%')
              .onClick(() => NavUtil.push('pages/Artist/ArtistDetailPage', { artistId: artist.artistId }))
              .clickEffect({ level: ClickEffectLevel.LIGHT })
            }
          }, (artist: Artist) => artist.artistId.toString())
        }
        .layoutWeight(1)
        .columnsTemplate('1fr 1fr 1fr')
        .columnsGap(ThemeUtil.getSpacing('md'))
        .rowsGap(ThemeUtil.getSpacing('lg'))
        .padding({ left: ThemeUtil.getSpacing('md'), right: ThemeUtil.getSpacing('md'), bottom: Layout.PAGE_BOTTOM_INSET })
        .scrollBar(BarState.Off)
        .onReachEnd(() => {
          if (!this.isLoading && !this.loadingMore && this.artists.length < this.total) {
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

  @Builder
  private buildFilterRow(options: FilterOption[], isGender: boolean) {
    Scroll() {
      Row({ space: ThemeUtil.getSpacing('sm') }) {
        ForEach(options, (option: FilterOption) => {
          Text(option.label)
            .fontSize(ThemeUtil.getFontSize('xs'))
            .fontColor(this.isSelected(option.value, isGender)
              ? ThemeUtil.getColor('onPrimary') : ThemeUtil.getColor('textSecondary'))
            .backgroundColor(this.isSelected(option.value, isGender)
              ? ThemeUtil.getColor('primary') : ThemeUtil.getColor('surface'))
            .padding({ left: ThemeUtil.getSpacing('md'), right: ThemeUtil.getSpacing('md'), top: 7, bottom: 7 })
            .borderRadius(ThemeUtil.getBorderRadius('full'))
            .animation({ duration: Motion.FAST, curve: Curve.EaseOut })
            .onClick(() => {
              if (isGender) {
                this.gender = option.value;
              } else {
                this.area = option.value;
              }
              this.onFilterChange();
            })
        }, (option: FilterOption) => option.value)
      }
      .padding({ left: ThemeUtil.getSpacing('md'), right: ThemeUtil.getSpacing('md') })
    }
    .width('100%')
    .scrollable(ScrollDirection.Horizontal)
    .scrollBar(BarState.Off)
    .margin({ bottom: ThemeUtil.getSpacing('sm') })
  }

  private isSelected(value: string, isGender: boolean): boolean {
    return isGender ? this.gender === value : this.area === value;
  }
}
