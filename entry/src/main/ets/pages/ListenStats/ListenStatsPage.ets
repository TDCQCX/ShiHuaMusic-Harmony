/**
 * 听歌统计（契约 §3.8）：最近常听 / 听歌排行 / 听歌报告
 *
 * 三个数据源：
 * - `GET /history/getRecentFrequent?limit=`  → 最近常听（我的 playCount 倒序，**裸数组**）
 * - `GET /user/getListenRank?type=all|month` → 听歌排行（**裸数组**）
 * - `GET /user/getListenReport?period=week|month|year` → 听歌报告
 *
 * ⚠ 契约 §8 数据现实（直接影响 UI）：
 * - `totalDuration` 当前**恒为 0**（没有客户端上报时长）→ 隐藏该卡片，不要显示 "0 秒"
 * - 报告空态是「全零 + 空数组」且 `code:0`（不是错误）→ 用空态文案而不是报错样式
 * - `totalSongs` 是「听过的不同歌曲数」，**不是** `topSongs.length`（后者上限 10）
 */
import { ThemeUtil, Layout, Motion } from '../../utils/ThemeUtil';
import { SafeUtil } from '../../utils/SafeUtil';
import { NavUtil } from '../../utils/NavUtil';
import { ApiService } from '../../api/ApiService';
import { AudioManager } from '../../utils/AudioManager';
import { GlobalDataManager } from '../../utils/GlobalDataManager';
import { TrackMapper } from '../../utils/TrackMapper';
import {
  DailyTrendPoint, ListenReport, NameCount, PlayHistory, TrackModel
} from '../../types/common';
import { NavBar } from '../../components/common/NavBar';
import { BottomPlayer } from '../../components/BottomPlayer';
import { LoadingView } from '../../components/common/LoadingView';
import { EmptyView } from '../../components/common/EmptyView';

/** 报告周期选项 */
interface PeriodTab {
  key: string;
  label: string;
}

const PERIOD_TABS: PeriodTab[] = [
  { key: 'week', label: '本周' },
  { key: 'month', label: '本月' },
  { key: 'year', label: '本年' }
];

/** 排行类型：全部 / 近 30 天 */
const RANK_TABS: PeriodTab[] = [
  { key: 'all', label: '全部' },
  { key: 'month', label: '近 30 天' }
];

@Entry
@Component
struct ListenStatsPage {
  /**
   * 订阅全局主题版本：系统深浅色变化或用户切换主题时，
   * 页面颜色 token 需要重新计算并重建 UI。
   */
  @StorageLink('themeVersion') themeVersion: number = 0;
  /** 0 最近常听 / 1 听歌排行 / 2 听歌报告 */
  @State activeTab: number = 0;
  @State frequent: PlayHistory[] = [];
  @State rankList: PlayHistory[] = [];
  @State report: ListenReport | null = null;
  @State isLoading: boolean = true;
  @State currentTrackId: string = '';
  @State rankType: string = 'all';
  @State period: string = 'week';

  private audioManager: AudioManager = AudioManager.getInstance();
  private globalData: GlobalDataManager = GlobalDataManager.getInstance();

  private trackListener: (track: TrackModel, index: number) => void = (track: TrackModel) => {
    this.currentTrackId = track.id;
  };

  aboutToAppear(): void {
    this.audioManager.onTrackChange(this.trackListener);
    const current: TrackModel | null = this.audioManager.getCurrentTrack();
    if (current !== null) {
      this.currentTrackId = current.id;
    }
    if (!this.globalData.getIsLoggedIn()) {
      this.isLoading = false;
      return;
    }
    this.loadCurrent();
  }

  aboutToDisappear(): void {
    this.audioManager.offTrackChange(this.trackListener);
  }

  private loadCurrent(): void {
    if (this.activeTab === 0) {
      this.loadFrequent();
    } else if (this.activeTab === 1) {
      this.loadRank();
    } else {
      this.loadReport();
    }
  }

  /** 最近常听：空态是 code:0 + data:null */
  private async loadFrequent(): Promise<void> {
    this.isLoading = true;
    try {
      const result = await ApiService.getRecentFrequent(20);
      this.frequent = result.code === 0 && result.data ? result.data : [];
    } catch (error) {
      console.error('加载最近常听失败: ' + JSON.stringify(error));
      this.frequent = [];
    } finally {
      this.isLoading = false;
    }
  }

  private async loadRank(): Promise<void> {
    this.isLoading = true;
    try {
      const result = await ApiService.getListenRank(this.rankType, 30);
      this.rankList = result.code === 0 && result.data ? result.data : [];
    } catch (error) {
      console.error('加载听歌排行失败: ' + JSON.stringify(error));
      this.rankList = [];
    } finally {
      this.isLoading = false;
    }
  }

  private async loadReport(): Promise<void> {
    this.isLoading = true;
    try {
      const result = await ApiService.getListenReport(this.period);
      this.report = result.code === 0 && result.data ? result.data : null;
    } catch (error) {
      console.error('加载听歌报告失败: ' + JSON.stringify(error));
      this.report = null;
    } finally {
      this.isLoading = false;
    }
  }

  private switchTab(index: number): void {
    if (this.activeTab === index) {
      return;
    }
    this.activeTab = index;
    this.loadCurrent();
  }

  private switchRankType(type: string): void {
    if (this.rankType === type) {
      return;
    }
    this.rankType = type;
    this.loadRank();
  }

  private switchPeriod(period: string): void {
    if (this.period === period) {
      return;
    }
    this.period = period;
    this.loadReport();
  }

  private play(list: PlayHistory[], item: PlayHistory, index: number): void {
    const tracks: TrackModel[] = TrackMapper.fromPlayHistories(list);
    this.audioManager.setTrackList(tracks, index);
    this.audioManager.play(index);
  }

  /** 播放次数最多的那一项，用于把柱状条归一化到最大宽度 */
  private maxCount(items: NameCount[]): number {
    let max: number = 0;
    items.forEach((item: NameCount) => {
      if (item.count > max) {
        max = item.count;
      }
    });
    return max === 0 ? 1 : max;
  }

  private maxTrendCount(items: DailyTrendPoint[]): number {
    let max: number = 0;
    items.forEach((item: DailyTrendPoint) => {
      if (item.count > max) {
        max = item.count;
      }
    });
    return max === 0 ? 1 : max;
  }

  /**
   * 趋势柱高。
   * 独立成方法是为了避免在 ForEach 闭包里写 `this.report!.dailyTrend`
   * —— ArkTS 不支持非空断言，且 null 收窄跨不进闭包。
   */
  private trendBarHeight(point: DailyTrendPoint): number {
    const report: ListenReport | null = this.report;
    if (report === null) {
      return 6;
    }
    return 6 + point.count / this.maxTrendCount(report.dailyTrend) * 60;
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
      ForEach(['最近常听', '听歌排行', '听歌报告'], (label: string, index: number) => {
        Column() {
          Text(label)
            .fontSize(ThemeUtil.getFontSize('sm'))
            .fontWeight(this.activeTab === index ? FontWeight.Bold : FontWeight.Normal)
            .fontColor(this.activeTab === index ? ThemeUtil.getColor('primary') : ThemeUtil.getColor('textSecondary'))
          Row()
            .width(this.activeTab === index ? 24 : 0)
            .height(2.5)
            .borderRadius(2)
            .backgroundColor(ThemeUtil.getColor('primary'))
            .margin({ top: 6 })
            .animation({ duration: Motion.FAST, curve: Curve.EaseOut })
        }
        .layoutWeight(1)
        .height(46)
        .justifyContent(FlexAlign.Center)
        .onClick(() => this.switchTab(index))
        .clickEffect({ level: ClickEffectLevel.LIGHT })
      }, (label: string) => label)
    }
    .width('100%')
  }

  /** 通用列表行：序号 + 封面 + 歌名/歌手 + 我的播放次数 */
  @Builder
  private historyRow(item: PlayHistory, index: number) {
    Row() {
      Text((index + 1).toString())
        .fontSize(ThemeUtil.getFontSize('sm'))
        .fontWeight(index < 3 ? FontWeight.Bold : FontWeight.Normal)
        .fontColor(index < 3 ? ThemeUtil.getColor('primary') : ThemeUtil.getColor('textHint'))
        .width(28)
        .textAlign(TextAlign.Center)
      Image(SafeUtil.image(item.coverUrl, $r('app.media.default_cover')))
        .width(46)
        .height(46)
        .borderRadius(ThemeUtil.getBorderRadius('sm'))
        .objectFit(ImageFit.Cover)
        .backgroundColor(ThemeUtil.getColor('surfaceVariant'))
        .margin({ left: 4 })
      Column() {
        Text(item.songName)
          .fontSize(ThemeUtil.getFontSize('sm'))
          .fontColor(this.currentTrackId === item.songId.toString()
            ? ThemeUtil.getColor('primary') : ThemeUtil.getColor('textPrimary'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(item.artistName)
          .fontSize(ThemeUtil.getFontSize('xs'))
          .fontColor(ThemeUtil.getColor('textHint'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .margin({ top: 3 })
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
      .margin({ left: ThemeUtil.getSpacing('sm') })

      // playCount 是「我的播放次数」（契约 §3.1），不是全站热度
      Text(item.playCount.toString() + ' 次')
        .fontSize(ThemeUtil.getFontSize('xs'))
        .fontColor(ThemeUtil.getColor('textHint'))
        .margin({ right: ThemeUtil.getSpacing('md') })
    }
    .width('100%')
    .height(64)
    .padding({ left: ThemeUtil.getSpacing('md') })
  }

  @Builder
  private rankTypeChips() {
    Row() {
      ForEach(RANK_TABS, (tab: PeriodTab) => {
        Text(tab.label)
          .fontSize(ThemeUtil.getFontSize('xs'))
          .fontColor(this.rankType === tab.key
            ? ThemeUtil.getColor('onPrimary') : ThemeUtil.getColor('textSecondary'))
          .backgroundColor(this.rankType === tab.key
            ? ThemeUtil.getColor('primary') : ThemeUtil.getColor('surface'))
          .padding({ left: ThemeUtil.getSpacing('md'), right: ThemeUtil.getSpacing('md'), top: 6, bottom: 6 })
          .borderRadius(ThemeUtil.getBorderRadius('full'))
          .margin({ right: ThemeUtil.getSpacing('sm') })
          .onClick(() => this.switchRankType(tab.key))
          .clickEffect({ level: ClickEffectLevel.LIGHT })
      }, (tab: PeriodTab) => tab.key)
    }
    .width('100%')
    .padding({ left: ThemeUtil.getSpacing('md'), bottom: ThemeUtil.getSpacing('sm') })
  }

  @Builder
  private periodChips() {
    Row() {
      ForEach(PERIOD_TABS, (tab: PeriodTab) => {
        Text(tab.label)
          .fontSize(ThemeUtil.getFontSize('xs'))
          .fontColor(this.period === tab.key
            ? ThemeUtil.getColor('onPrimary') : ThemeUtil.getColor('textSecondary'))
          .backgroundColor(this.period === tab.key
            ? ThemeUtil.getColor('primary') : ThemeUtil.getColor('surface'))
          .padding({ left: ThemeUtil.getSpacing('md'), right: ThemeUtil.getSpacing('md'), top: 6, bottom: 6 })
          .borderRadius(ThemeUtil.getBorderRadius('full'))
          .margin({ right: ThemeUtil.getSpacing('sm') })
          .onClick(() => this.switchPeriod(tab.key))
          .clickEffect({ level: ClickEffectLevel.LIGHT })
      }, (tab: PeriodTab) => tab.key)
    }
    .width('100%')
    .padding({ left: ThemeUtil.getSpacing('md'), bottom: ThemeUtil.getSpacing('sm') })
  }

  /** 报告里的横向条形统计（歌手 / 风格共用） */
  @Builder
  private barList(title: string, items: NameCount[]) {
    Column() {
      Text(title)
        .fontSize(ThemeUtil.getFontSize('sm'))
        .fontWeight(FontWeight.Medium)
        .fontColor(ThemeUtil.getColor('textPrimary'))
        .width('100%')
        .margin({ bottom: ThemeUtil.getSpacing('sm') })

      ForEach(items, (item: NameCount) => {
        Row() {
          Text(item.name)
            .fontSize(ThemeUtil.getFontSize('xs'))
            .fontColor(ThemeUtil.getColor('textSecondary'))
            .width(76)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          Row() {
            Row()
              .width((item.count / this.maxCount(items) * 100).toString() + '%')
              .height(8)
              .borderRadius(4)
              .backgroundColor(ThemeUtil.getColor('primary'))
          }
          .layoutWeight(1)
          .height(8)
          .backgroundColor(ThemeUtil.getColor('surfaceVariant'))
          .borderRadius(4)
          Text(item.count.toString())
            .fontSize(ThemeUtil.getFontSize('xs'))
            .fontColor(ThemeUtil.getColor('textHint'))
            .width(32)
            .textAlign(TextAlign.End)
        }
        .width('100%')
        .margin({ bottom: ThemeUtil.getSpacing('sm') })
      }, (item: NameCount) => title + item.name)
    }
    .width('100%')
    .margin({ bottom: ThemeUtil.getSpacing('lg') })
  }

  @Builder
  private buildReport() {
    Scroll() {
      Column() {
        this.periodChips()

        if (this.report === null) {
          EmptyView({ message: '暂无报告数据', subMessage: '听几首歌再回来看看' })
            .height(320)
        } else {
          // 概览：契约 §8 说 totalDuration 恒为 0，所以这里**不展示时长卡片**
          Row() {
            Column() {
              Text(this.report.totalPlays.toString())
                .fontSize(ThemeUtil.getFontSize('xl'))
                .fontWeight(FontWeight.Bold)
                .fontColor(ThemeUtil.getColor('primary'))
              Text('播放次数')
                .fontSize(ThemeUtil.getFontSize('xs'))
                .fontColor(ThemeUtil.getColor('textHint'))
                .margin({ top: 4 })
            }
            .layoutWeight(1)

            Column() {
              // totalSongs 是"不同歌曲数"，不是 topSongs.length（后者上限 10）
              Text(this.report.totalSongs.toString())
                .fontSize(ThemeUtil.getFontSize('xl'))
                .fontWeight(FontWeight.Bold)
                .fontColor(ThemeUtil.getColor('primary'))
              Text('听过歌曲')
                .fontSize(ThemeUtil.getFontSize('xs'))
                .fontColor(ThemeUtil.getColor('textHint'))
                .margin({ top: 4 })
            }
            .layoutWeight(1)
          }
          .width('100%')
          .padding(ThemeUtil.getSpacing('lg'))
          .backgroundColor(ThemeUtil.getColor('surface'))
          .borderRadius(ThemeUtil.getBorderRadius('lg'))
          .margin({ left: ThemeUtil.getSpacing('md'), right: ThemeUtil.getSpacing('md') })

          Text(SafeUtil.text(this.report.startDate) + ' ~ ' + SafeUtil.text(this.report.endDate))
            .fontSize(ThemeUtil.getFontSize('xs'))
            .fontColor(ThemeUtil.getColor('textHint'))
            .width('100%')
            .textAlign(TextAlign.Center)
            .margin({ top: ThemeUtil.getSpacing('sm'), bottom: ThemeUtil.getSpacing('lg') })

          if (this.report.dailyTrend.length > 0) {
            Column() {
              Text('每日趋势')
                .fontSize(ThemeUtil.getFontSize('sm'))
                .fontWeight(FontWeight.Medium)
                .fontColor(ThemeUtil.getColor('textPrimary'))
                .width('100%')
                .margin({ bottom: ThemeUtil.getSpacing('sm') })
              Row({ space: 3 }) {
                // ArkTS 不支持非空断言（!），且 this.report 的收窄跨不进闭包，
                // 因此在这里先取出局部变量，闭包内只用它
                ForEach(this.report.dailyTrend, (point: DailyTrendPoint) => {
                  Column()
                    .width(6)
                    .height(this.trendBarHeight(point))
                    .borderRadius(3)
                    .backgroundColor(ThemeUtil.getColor('primary'))
                }, (point: DailyTrendPoint) => point.date)
              }
              .width('100%')
              .height(70)
              .alignItems(VerticalAlign.Bottom)
              .justifyContent(FlexAlign.Center)
            }
            .width('100%')
            .padding({ left: ThemeUtil.getSpacing('md'), right: ThemeUtil.getSpacing('md') })
            .margin({ bottom: ThemeUtil.getSpacing('lg') })
          }

          if (this.report.topArtists.length > 0) {
            this.barList('最常听的歌手', this.report.topArtists)
          }
          if (this.report.topStyles.length > 0) {
            this.barList('最常听的风格', this.report.topStyles)
          }

          if (this.report.topSongs.length > 0) {
            Text('最常听的歌曲')
              .fontSize(ThemeUtil.getFontSize('sm'))
              .fontWeight(FontWeight.Medium)
              .fontColor(ThemeUtil.getColor('textPrimary'))
              .width('100%')
              .padding({ left: ThemeUtil.getSpacing('md'), bottom: ThemeUtil.getSpacing('sm') })
            ForEach(this.report.topSongs, (item: PlayHistory, index: number) => {
              this.historyRow(item, index)
            }, (item: PlayHistory) => item.songId.toString())
          }
        }
      }
      .width('100%')
      .padding({ bottom: Layout.PAGE_BOTTOM_INSET })
    }
    .layoutWeight(1)
    .scrollBar(BarState.Off)
    .align(Alignment.Top)
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      // 隐藏节点：建立对主题版本的依赖，使深浅色切换能驱动整页重建
      Text(this.themeVersion.toString())
        .fontSize(0)
        .width(0)
        .height(0)
      Column() {
        NavBar({ title: '听歌统计' })

        if (!this.globalData.getIsLoggedIn()) {
          EmptyView({
            message: '登录后查看听歌统计',
            subMessage: '统计与报告需要账号才能累计',
            actionText: '去登录',
            onAction: () => NavUtil.push('pages/Login/LoginPage')
          })
            .layoutWeight(1)
        } else {
          this.tabs()

          if (this.isLoading) {
            LoadingView({ message: '加载中' })
              .layoutWeight(1)
          } else if (this.activeTab === 0) {
            if (this.frequent.length === 0) {
              EmptyView({ message: '还没有常听记录', subMessage: '多听几首歌就会出现在这里' })
                .layoutWeight(1)
            } else {
              List() {
                ForEach(this.frequent, (item: PlayHistory, index: number) => {
                  ListItem() {
                    this.historyRow(item, index)
                  }
                  .onClick(() => this.play(this.frequent, item, index))
                }, (item: PlayHistory) => item.songId.toString())
              }
              .layoutWeight(1)
              .scrollBar(BarState.Off)
              .padding({ bottom: Layout.PAGE_BOTTOM_INSET })
            }
          } else if (this.activeTab === 1) {
            this.rankTypeChips()
            if (this.rankList.length === 0) {
              EmptyView({ message: '还没有排行数据', subMessage: '多听几首歌就会出现在这里' })
                .layoutWeight(1)
            } else {
              List() {
                ForEach(this.rankList, (item: PlayHistory, index: number) => {
                  ListItem() {
                    this.historyRow(item, index)
                  }
                  .onClick(() => this.play(this.rankList, item, index))
                }, (item: PlayHistory) => item.songId.toString())
              }
              .layoutWeight(1)
              .scrollBar(BarState.Off)
              .padding({ bottom: Layout.PAGE_BOTTOM_INSET })
            }
          } else {
            this.buildReport()
          }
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
