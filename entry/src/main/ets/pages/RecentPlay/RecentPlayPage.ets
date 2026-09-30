/**
 * 最近播放
 *
 * 数据来源分两层：
 * - 已登录：走云端 /history/getPlayHistory 分页（换设备后仍在），并支持下拉刷新与触底加载；
 * - 未登录或云端失败：回退 GlobalDataManager 的本地缓存，离线也能看。
 */
import { ThemeUtil, Layout, Motion } from '../../utils/ThemeUtil';
import { SafeUtil } from '../../utils/SafeUtil';
import { AudioManager } from '../../utils/AudioManager';
import { GlobalDataManager } from '../../utils/GlobalDataManager';
import { ApiService } from '../../api/ApiService';
import { TrackMapper } from '../../utils/TrackMapper';
import { PlayHistory, PlayHistoryQuery, TrackModel, historyItems } from '../../types/common';
import { NavBar } from '../../components/common/NavBar';
import { BottomPlayer } from '../../components/BottomPlayer';
import { EmptyView } from '../../components/common/EmptyView';
import { LoadingView } from '../../components/common/LoadingView';

const PAGE_SIZE: number = 20;

@Entry
@Component
struct RecentPlayPage {
  /**
   * 订阅全局主题版本：系统深浅色变化或用户切换主题时，
   * 页面颜色 token 需要重新计算并重建 UI。
   */
  @StorageLink('themeVersion') themeVersion: number = 0;
  @State tracks: TrackModel[] = [];
  @State currentTrackId: string = '';
  @State isLoading: boolean = true;
  @State refreshing: boolean = false;
  @State loadingMore: boolean = false;
  @State total: number = 0;

  private currentPage: number = 1;
  /** 云端数据可用时走服务端分页，否则用本地缓存 */
  private useCloud: boolean = false;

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
    this.load(true);
  }

  aboutToDisappear(): void {
    this.audioManager.offTrackChange(this.trackListener);
  }

  /**
   * 拉取播放历史。
   * reset=true 表示回到第一页（首次进入 / 下拉刷新）。
   */
  private async load(reset: boolean): Promise<void> {
    if (reset) {
      this.isLoading = this.tracks.length === 0;
      this.currentPage = 1;
    }
    const useServer: boolean = this.globalData.getIsLoggedIn();
    if (!useServer) {
      this.loadFromLocal();
      return;
    }
    if (reset) {
      // 云端同步使用与分页一致的映射口径，失败时内部已静默回退
      const synced: boolean = await this.globalData.syncHistoryFromCloud();
      if (!synced) {
        this.loadFromLocal();
        return;
      }
      this.useCloud = true;
      this.currentPage = 1;
      this.tracks = this.globalData.getRecentPlayHistory().slice();
      await this.loadCloudPage(1);
      return;
    }
    await this.loadCloudPage(this.currentPage + 1);
  }

  private async loadCloudPage(pageNum: number): Promise<void> {
    this.loadingMore = pageNum > 1;
    try {
      const query: PlayHistoryQuery = { pageNum: pageNum, pageSize: PAGE_SIZE, keyword: undefined };
      const result = await ApiService.getPlayHistory(query);
      if (result.code === 0) {
        const items: PlayHistory[] = historyItems(result.data);
        this.total = result.data !== undefined && result.data !== null ? result.data.total : 0;
        if (pageNum === 1) {
          this.tracks = TrackMapper.fromPlayHistories(items);
        } else {
          const merged: TrackModel[] = this.tracks.slice();
          TrackMapper.fromPlayHistories(items).forEach((track: TrackModel) => merged.push(track));
          this.tracks = merged;
        }
        this.currentPage = pageNum;
      }
    } catch (error) {
      console.error('加载云端播放历史失败: ' + JSON.stringify(error));
      if (pageNum === 1 && this.tracks.length === 0) {
        this.loadFromLocal();
      }
    } finally {
      this.isLoading = false;
      this.loadingMore = false;
      this.refreshing = false;
    }
  }

  /** 未登录 / 云端失败：使用本地缓存兜底 */
  private loadFromLocal(): void {
    this.useCloud = false;
    this.tracks = this.globalData.getRecentPlayHistory().slice();
    this.total = this.tracks.length;
    this.isLoading = false;
    this.loadingMore = false;
    this.refreshing = false;
  }

  private onRefresh(): void {
    this.refreshing = true;
    this.load(true);
  }

  private onReachEnd(): void {
    if (!this.useCloud || this.isLoading || this.loadingMore) {
      return;
    }
    if (this.tracks.length >= this.total) {
      return;
    }
    this.load(false);
  }

  private play(index: number): void {
    this.audioManager.setTrackList(this.tracks.slice(), index);
    this.audioManager.play(index);
  }

  private async remove(track: TrackModel): Promise<void> {
    await this.globalData.removeRecentPlay(track.id);
    if (this.useCloud) {
      // 云端删除后按当前页重新对齐，避免分页错位
      await this.loadCloudPage(1);
    } else {
      this.tracks = this.globalData.getRecentPlayHistory().slice();
      this.total = this.tracks.length;
    }
  }

  private confirmClear(): void {
    this.getUIContext().showAlertDialog({
      title: '清空播放记录',
      message: '确定要清空全部播放记录吗？',
      autoCancel: true,
      alignment: DialogAlignment.Center,
      primaryButton: { value: '取消', action: () => {} },
      secondaryButton: {
        value: '清空',
        fontColor: ThemeUtil.getColor('error'),
        action: () => {
          this.tracks = [];
          this.total = 0;
          this.currentPage = 1;
          this.globalData.clearRecentPlay().then(() => {
            // 云端清空是异步的，失败也保持本地已清空的结果
            if (this.useCloud) {
              this.load(true);
            }
          });
        }
      }
    });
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
        NavBar({ title: '最近播放' })

        if (this.isLoading) {
          LoadingView({ message: '正在加载' })
            .layoutWeight(1)
        } else if (this.tracks.length === 0) {
          Refresh({ refreshing: this.refreshing }) {
            Scroll() {
              EmptyView({ message: '还没有播放记录', subMessage: '开始听歌就会记录在这里' })
                .width('100%')
                .height(360)
            }
            .scrollBar(BarState.Off)
            .align(Alignment.Top)
          }
          .layoutWeight(1)
          .onRefreshing(() => this.onRefresh())
        } else {
          Refresh({ refreshing: this.refreshing }) {
            List() {
              ForEach(this.tracks, (track: TrackModel, index: number) => {
                ListItem() {
                  Row() {
                    Image(SafeUtil.image(track.cover, $r('app.media.default_cover')))
                      .width(48)
                      .height(48)
                      .borderRadius(ThemeUtil.getBorderRadius('md'))
                      .objectFit(ImageFit.Cover)
                      .backgroundColor(ThemeUtil.getColor('surfaceVariant'))
                    Column() {
                      Text(track.title)
                        .fontSize(ThemeUtil.getFontSize('md'))
                        .fontColor(this.currentTrackId === track.id
                          ? ThemeUtil.getColor('primary') : ThemeUtil.getColor('textPrimary'))
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                      Text(track.artist)
                        .fontSize(ThemeUtil.getFontSize('xs'))
                        .fontColor(ThemeUtil.getColor('textHint'))
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                        .margin({ top: 3 })
                    }
                    .layoutWeight(1)
                    .alignItems(HorizontalAlign.Start)
                    .margin({ left: ThemeUtil.getSpacing('md') })

                    Image($r('app.media.play'))
                      .width(18)
                      .height(18)
                      .opacity(0.5)
                      .padding(6)
                      .onClick(() => this.play(index))
                      .clickEffect({ level: ClickEffectLevel.LIGHT })

                    Image($r('app.media.close'))
                      .width(16)
                      .height(16)
                      .opacity(0.45)
                      .padding(6)
                      .onClick(() => this.remove(track))
                      .clickEffect({ level: ClickEffectLevel.LIGHT })
                  }
                  .width('100%')
                  .height(68)
                  .padding({ left: ThemeUtil.getSpacing('md'), right: ThemeUtil.getSpacing('sm') })
                  .onClick(() => this.play(index))
                  .clickEffect({ level: ClickEffectLevel.LIGHT })
                }
              }, (track: TrackModel, index: number) => track.id + '_' + index.toString())

              if (this.loadingMore) {
                ListItem() {
                  Row() {
                    LoadingView({ message: '' })
                      .height(56)
                  }
                  .width('100%')
                  .justifyContent(FlexAlign.Center)
                }
              }
            }
            .layoutWeight(1)
            .scrollBar(BarState.Off)
            .edgeEffect(EdgeEffect.Spring)
            .onReachEnd(() => this.onReachEnd())
            .padding({ bottom: Layout.PAGE_BOTTOM_INSET })
          }
          .layoutWeight(1)
          .onRefreshing(() => this.onRefresh())
        }

        Row() {
          Blank()
          Text('清空记录')
            .fontSize(ThemeUtil.getFontSize('xs'))
            .fontColor(ThemeUtil.getColor('error'))
            .padding(ThemeUtil.getSpacing('sm'))
            .visibility(this.tracks.length > 0 ? Visibility.Visible : Visibility.None)
            .onClick(() => this.confirmClear())
            .clickEffect({ level: ClickEffectLevel.LIGHT })
          Blank()
        }
        .width('100%')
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
