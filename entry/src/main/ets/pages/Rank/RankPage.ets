/**
 * 榜单页（契约 §3.1）
 *
 * 五个榜：热门（全站累计）/ 新歌（发行时间）/ 日榜 / 周榜 / 总榜（历史累计）。
 * 全部走真实接口（此前是"伪榜"：热门取推荐歌曲、新歌取 getAllSongs 第一页）。
 *
 * ⚠ 契约 §8 数据现实：当前全站热度数据稀疏（`max(play_count)` 只有几十），
 * 榜位少是**正常现象**，页面上标注"数据累积中"，不要让人以为接口坏了。
 */
import { ThemeUtil, Layout, Motion } from '../../utils/ThemeUtil';
import { SafeUtil } from '../../utils/SafeUtil';
import { NavUtil } from '../../utils/NavUtil';
import { ApiService } from '../../api/ApiService';
import { AudioManager } from '../../utils/AudioManager';
import { GlobalDataManager } from '../../utils/GlobalDataManager';
import { TrackMapper } from '../../utils/TrackMapper';
import { FormatUtil } from '../../utils/FormatUtil';
import { ApiResult, NavParams, Song, TrackModel } from '../../types/common';
import { SongRow } from '../../components/SongRow';
import { NavBar } from '../../components/common/NavBar';
import { BottomPlayer } from '../../components/BottomPlayer';
import { LoadingView } from '../../components/common/LoadingView';
import { EmptyView } from '../../components/common/EmptyView';

/** 榜单类型定义 */
interface RankTab {
  key: string;
  label: string;
}

const RANK_TABS: RankTab[] = [
  { key: 'hot', label: '热门' },
  { key: 'new', label: '新歌' },
  { key: 'daily', label: '日榜' },
  { key: 'weekly', label: '周榜' },
  { key: 'all', label: '总榜' }
];

/** 每次拉取的条数（后端上限 100） */
const RANK_LIMIT: number = 50;

@Entry
@Component
struct RankPage {
  /**
   * 订阅全局主题版本：系统深浅色变化或用户切换主题时，
   * 页面颜色 token 需要重新计算并重建 UI。
   */
  @StorageLink('themeVersion') themeVersion: number = 0;
  @State rankType: string = 'hot';
  @State songs: Song[] = [];
  @State isLoading: boolean = true;
  @State errorMessage: string = '';
  @State currentTrackId: string = '';

  private audioManager: AudioManager = AudioManager.getInstance();
  private globalData: GlobalDataManager = GlobalDataManager.getInstance();

  private trackListener: (track: TrackModel, index: number) => void = (track: TrackModel) => {
    this.currentTrackId = track.id;
  };

  aboutToAppear(): void {
    const params = NavUtil.getParams() as NavParams;
    if (params !== null && params !== undefined && SafeUtil.hasText(params.rankType)) {
      this.rankType = SafeUtil.text(params.rankType);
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

  private currentLabel(): string {
    const hit = RANK_TABS.find((item: RankTab) => item.key === this.rankType);
    return hit === undefined ? '热门' : hit.label;
  }

  private async load(): Promise<void> {
    this.isLoading = true;
    this.errorMessage = '';
    try {
      const result = await this.fetchByType();
      if (result.code === 0 && result.data) {
        // 这些接口返回**裸数组**，不是 {total, items}
        this.songs = result.data;
      } else if (result.code !== 0) {
        this.songs = [];
        this.errorMessage = SafeUtil.text(result.message);
      } else {
        this.songs = [];
      }
    } catch (error) {
      this.songs = [];
      this.errorMessage = (error as Error).message;
      console.error('加载榜单失败: ' + JSON.stringify(error));
    } finally {
      this.isLoading = false;
    }
  }

  /** 按当前 tab 选接口；daily/weekly/all 走 getPlayRank 的 type 参数 */
  private async fetchByType(): Promise<ApiResult<Song[]>> {
    if (this.rankType === 'new') {
      return await ApiService.getNewSongs(RANK_LIMIT);
    }
    if (this.rankType === 'daily' || this.rankType === 'weekly' || this.rankType === 'all') {
      return await ApiService.getPlayRank(this.rankType, RANK_LIMIT);
    }
    return await ApiService.getHotSongs(RANK_LIMIT);
  }

  private switchTab(key: string): void {
    if (key === this.rankType) {
      return;
    }
    this.rankType = key;
    this.songs = [];
    this.load();
  }

  private play(song: Song, index: number): void {
    const tracks: TrackModel[] = TrackMapper.fromSongs(this.songs);
    this.audioManager.setTrackList(tracks, index);
    this.audioManager.play(index);
    if (index >= 0 && index < tracks.length) {
      this.globalData.addRecentPlay(tracks[index]);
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
  private rankTabs() {
    Row() {
      ForEach(RANK_TABS, (tab: RankTab) => {
        Text(tab.label)
          .fontSize(ThemeUtil.getFontSize('sm'))
          .fontWeight(this.rankType === tab.key ? FontWeight.Medium : FontWeight.Normal)
          .fontColor(this.rankType === tab.key
            ? ThemeUtil.getColor('onPrimary') : ThemeUtil.getColor('textSecondary'))
          .backgroundColor(this.rankType === tab.key
            ? ThemeUtil.getColor('primary') : Color.Transparent)
          .padding({ left: ThemeUtil.getSpacing('md'), right: ThemeUtil.getSpacing('md'), top: 7, bottom: 7 })
          .borderRadius(ThemeUtil.getBorderRadius('full'))
          .margin({ right: ThemeUtil.getSpacing('sm') })
          .onClick(() => this.switchTab(tab.key))
          .clickEffect({ level: ClickEffectLevel.LIGHT })
      }, (tab: RankTab) => tab.key)
    }
    .width('100%')
    .padding({ left: ThemeUtil.getSpacing('md'), right: ThemeUtil.getSpacing('md'), bottom: ThemeUtil.getSpacing('sm') })
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      // 隐藏节点：建立对主题版本的依赖，使深浅色切换能驱动整页重建
      Text(this.themeVersion.toString())
        .fontSize(0)
        .width(0)
        .height(0)
      Column() {
        NavBar({ title: this.currentLabel() + '榜' })
        this.rankTabs()

        if (this.isLoading) {
          LoadingView({ message: '加载中' })
            .layoutWeight(1)
        } else if (this.songs.length === 0) {
          EmptyView({
            message: this.errorMessage.length > 0 ? '加载失败' : '榜单暂无数据',
            subMessage: this.errorMessage.length > 0 ? this.errorMessage : '播放歌曲后热度会累积到这里',
            actionText: this.errorMessage.length > 0 ? '重试' : '',
            onAction: () => this.load()
          })
            .layoutWeight(1)
        } else {
          // 契约 §8：热度数据稀疏属正常，明确标注避免误解为接口异常
          Text('数据累积中，榜位随播放量增长')
            .fontSize(ThemeUtil.getFontSize('xs'))
            .fontColor(ThemeUtil.getColor('textHint'))
            .width('100%')
            .padding({ left: ThemeUtil.getSpacing('md'), bottom: ThemeUtil.getSpacing('sm') })

          List() {
            ForEach(this.songs, (song: Song, index: number) => {
              ListItem() {
                Row() {
                  // 序号模式：前三名用品牌色强调
                  Text((index + 1).toString())
                    .fontSize(ThemeUtil.getFontSize('sm'))
                    .fontWeight(index < 3 ? FontWeight.Bold : FontWeight.Normal)
                    .fontColor(index < 3 ? ThemeUtil.getColor('primary') : ThemeUtil.getColor('textHint'))
                    .width(30)
                    .textAlign(TextAlign.Center)
                  SongRow({
                    song: song,
                    index: index,
                    showCover: false,
                    showLike: false,
                    active: this.currentTrackId === song.songId.toString(),
                    onPlay: (item: Song, itemIndex: number) => this.play(item, itemIndex)
                  })
                    .layoutWeight(1)
                }
                .width('100%')
              }
            }, (song: Song) => song.songId.toString())
          }
          .layoutWeight(1)
          .scrollBar(BarState.Off)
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
