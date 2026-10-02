/**
 * 歌曲行组件
 *
 * 统一列表项视觉：封面 / 歌名 / 歌手·专辑 / 收藏 / 时长 / 播放。
 * 支持：序号模式、封面模式、收藏态、当前播放高亮、逐项入场动画、
 * 长按操作菜单（下一首播放 / 下载）、已下载标记。
 */
import { ThemeUtil, Motion } from '../utils/ThemeUtil';
import { FormatUtil } from '../utils/FormatUtil';
import { SafeUtil } from '../utils/SafeUtil';
import { NavUtil } from '../utils/NavUtil';
import { ApiService } from '../api/ApiService';
import { AudioManager } from '../utils/AudioManager';
import { DownloadManager } from '../utils/DownloadManager';
import { FavoriteStore } from '../utils/FavoriteStore';
import { GlobalDataManager } from '../utils/GlobalDataManager';
import { TrackMapper } from '../utils/TrackMapper';
import { Playlist, Song, TrackModel, playlistItems } from '../types/common';

@Component
export struct SongRow {
  @Prop song: Song;
  @Prop index: number = 0;
  @Prop showCover: boolean = true;
  @Prop showLike: boolean = true;
  /** 是否为当前播放中的曲目 */
  @Prop active: boolean = false;
  /** 入场动画：先隐藏再淡入上移 */
  @State entered: boolean = false;
  /** 该曲是否已下载（离线可用） */
  @State downloaded: boolean = false;
  /**
   * 下载进度百分比：< 0 表示未在下载，>= 0 显示「下载中 N%」。
   * 用负数而不是单靠 0 —— 0% 本身是合法的进度值。
   */
  @State downloadPercent: number = -1;
  /**
   * 订阅收藏状态版本号：收藏动作可能发生在别的页面/组件（底部播放器、播放页、
   * 播控中心），此时本行的 `song` 对象没变、ArkUI 不会重建本组件，
   * 红心就不会即时刷新。订阅这个版本号即可让红心跟着变。
   */
  @StorageLink(FavoriteStore.TICK_KEY) favoriteTick: number = 0;

  onPlay?: (song: Song, index: number) => void;
  onLike?: (song: Song) => void;

  /** 播放入口 */
  private enterTimer: number = -1;

  /**
   * 收藏状态：**本地集合优先**。
   *
   * 契约 §8 第 11 条：公共列表接口（getHotSongs / getNewSongs / getPlayRank /
   * getSongsByStyle / globalSearch / getSimilarSongs / getRandomSongs）的
   * `likeStatus` **恒为 0**（后端有意不掺用户维度）。直接用它会让红心永远是空心，
   * 所以以 FavoriteStore 的收藏 id 集合为准，服务端回填的 likeStatus === 1 也认。
   */
  private isLiked(): boolean {
    return FavoriteStore.getInstance().isFavorite(this.song.songId, this.song.likeStatus);
  }

  /**
   * 热度文案（契约 §4.1 的 playCount）。
   * 返回空串表示不展示 —— 契约 §8 说当前热度数据稀疏，
   * 满屏 "0 次播放" 反而像故障；有值才显示。
   */
  private heatText(): string {
    const count: number | null | undefined = this.song.playCount;
    if (count === undefined || count === null || count <= 0) {
      return '';
    }
    return FormatUtil.formatPlayCount(count) + ' 次播放';
  }

  aboutToAppear(): void {
    // 显式 animateTo：既完成错峰入场，又不在行节点上留下隐式动画上下文，
    // 从而与 .clickEffect 的弹簧按压效果互不干扰。
    this.enterTimer = setTimeout(() => {
      this.enterTimer = -1;
      this.getUIContext().animateTo({ duration: Motion.NORMAL, curve: Curve.EaseOut }, () => {
        this.entered = true;
      });
    }, Math.min(this.index, 10) * Motion.STAGGER);
    this.downloaded = DownloadManager.getInstance().isDownloaded(this.song.songId);
  }

  aboutToDisappear(): void {
    // 列表快速滚动时组件会被复用/销毁，必须清掉未触发的入场定时器
    if (this.enterTimer !== -1) {
      clearTimeout(this.enterTimer);
      this.enterTimer = -1;
    }
  }

  /**
   * 长按操作菜单：下一首播放 / 收藏到歌单 / 下载。
   * 用 ActionSheet 与评论区长按交互保持一致（同一套系统控件、同样轻量）。
   */
  private showRowActions(): void {
    const manager: DownloadManager = DownloadManager.getInstance();
    const alreadyDownloaded: boolean = manager.isDownloaded(this.song.songId);
    const sheets: SheetInfo[] = [
      {
        title: '下一首播放',
        action: () => {
          this.playNext();
        }
      },
      {
        title: '收藏到歌单',
        action: () => {
          this.collectToPlaylist();
        }
      }
    ];
    if (!alreadyDownloaded) {
      sheets.push({
        title: '下载',
        action: () => {
          this.startDownload();
        }
      });
    }
    this.getUIContext().showActionSheet({
      title: this.song.songName,
      message: this.song.artistName,
      autoCancel: true,
      sheets: sheets
    });
  }

  /**
   * 收藏到指定歌单（契约 §3.3）。
   * 拉取「我创建的」歌单列表让用户选；未登录先跳登录。
   */
  private collectToPlaylist(): void {
    if (!GlobalDataManager.getInstance().getIsLoggedIn()) {
      NavUtil.push('pages/Login/LoginPage');
      return;
    }
    ApiService.getMyPlaylists(1, 50).then((result) => {
      if (result.code !== 0) {
        this.toast(SafeUtil.hasText(result.message) ? SafeUtil.text(result.message) : '加载歌单失败');
        return;
      }
      const list: Playlist[] = playlistItems(result.data);
      if (list.length === 0) {
        this.toast('还没有创建歌单，请先到「我的歌单」创建');
        return;
      }
      const sheets: SheetInfo[] = list.map((item: Playlist) => {
        const sheet: SheetInfo = {
          title: item.title + '（' + (item.songCount === undefined ? 0 : item.songCount).toString() + ' 首）',
          action: () => {
            this.addToPlaylist(item.playlistId);
          }
        };
        return sheet;
      });
      this.getUIContext().showActionSheet({
        title: '收藏到歌单',
        message: this.song.songName,
        autoCancel: true,
        sheets: sheets
      });
    }).catch((error: Error) => {
      console.warn('加载我创建的歌单失败: ' + JSON.stringify(error));
      this.toast('加载歌单失败，请稍后重试');
    });
  }

  /** 真正加歌：契约 §3.3 说重复加同一首会静默忽略，message 会是「已添加 0 首」 */
  private addToPlaylist(playlistId: number): void {
    ApiService.addSongToPlaylist({ playlistId: playlistId, songIds: [this.song.songId] }).then((result) => {
      if (result.code === 0) {
        // 用后端返回的「已添加 N 首」作为提示依据（N=0 说明全在里面了）
        this.toast(SafeUtil.hasText(result.message) ? SafeUtil.text(result.message) : '已加入歌单');
      } else {
        this.toast(SafeUtil.hasText(result.message) ? SafeUtil.text(result.message) : '加入失败');
      }
    }).catch((error: Error) => {
      console.warn('加入歌单失败: ' + JSON.stringify(error));
      this.toast('加入失败，请稍后重试');
    });
  }

  /** 插到当前播放曲目之后（不打断播放，只改队列顺序） */
  private playNext(): void {
    const track: TrackModel = TrackMapper.fromSong(this.song);
    AudioManager.getInstance().insertNext(track);
    this.toast('已添加到下一首播放');
  }

  /** 下载当前歌曲到沙箱，完成后提示（播放中的曲目不切换音源，见 DownloadManager 说明） */
  private startDownload(): void {
    const manager: DownloadManager = DownloadManager.getInstance();
    if (!SafeUtil.hasText(this.song.audioUrl)) {
      this.toast('该歌曲暂无可下载的音频地址');
      return;
    }
    if (manager.isDownloaded(this.song.songId)) {
      this.downloaded = true;
      this.toast('这首歌已经下载过了');
      return;
    }
    if (manager.isDownloading(this.song.songId)) {
      this.toast('正在下载中，请稍候');
      return;
    }
    // 行内显示进度：0 表示还没开始，>0 显示百分比
    this.downloadPercent = 0;
    manager.download(this.song.songId, SafeUtil.text(this.song.audioUrl), this.song.songName,
      this.song.artistName, SafeUtil.text(this.song.coverUrl),
      (received: number, total: number) => {
        if (total > 0) {
          this.downloadPercent = Math.min(100, Math.floor(received * 100 / total));
        }
      }).then((record) => {
      this.downloadPercent = -1;
      this.downloaded = record !== null;
      if (record !== null) {
        this.toast('下载完成，下次播放将使用本地文件');
      } else {
        this.toast('下载失败，请稍后重试');
      }
    });
  }

  private toast(message: string): void {
    try {
      this.getUIContext().getPromptAction().showToast({ message: message, duration: 1600 });
    } catch (error) {
      console.warn('提示弹窗失败: ' + JSON.stringify(error));
    }
  }

  build() {
    Row() {
      // 隐藏节点：显式读取收藏版本号，使别处发生的收藏动作能驱动本行红心重绘
      Text(this.favoriteTick.toString())
        .fontSize(0)
        .width(0)
        .height(0)
      if (this.showCover) {
        Stack() {
          Image(SafeUtil.image(this.song.coverUrl, $r('app.media.default_cover')))
            .width(48)
            .height(48)
            .borderRadius(ThemeUtil.getBorderRadius('md'))
            .objectFit(ImageFit.Cover)
            .backgroundColor(ThemeUtil.getColor('surfaceVariant'))
          if (this.active) {
            Column() {
              Image($r('app.media.play'))
                .width(18)
                .height(18)
            }
            .width(48)
            .height(48)
            .borderRadius(ThemeUtil.getBorderRadius('md'))
            .backgroundColor(ThemeUtil.hexToRgba('#000000', 0.35))
            .justifyContent(FlexAlign.Center)
          }
        }
        .margin({ right: ThemeUtil.getSpacing('md') })
      } else {
        Text((this.index + 1).toString())
          .fontSize(ThemeUtil.getFontSize('sm'))
          .fontWeight(this.index < 3 ? FontWeight.Bold : FontWeight.Normal)
          .fontColor(this.index < 3 ? ThemeUtil.getColor('primary') : ThemeUtil.getColor('textHint'))
          .width(32)
          .textAlign(TextAlign.Center)
          .margin({ right: ThemeUtil.getSpacing('sm') })
      }

      Column() {
        Text(this.song.songName)
          .fontSize(ThemeUtil.getFontSize('md'))
          .fontWeight(FontWeight.Medium)
          .fontColor(this.active ? ThemeUtil.getColor('primary') : ThemeUtil.getColor('textPrimary'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Row({ space: 6 }) {
          // 契约 §8：热度在公共列表里是「全站累计」，与 likeStatus（个人态恒 0）不同。
          // 0 次不显示 —— 契约 §8 说当前热度数据稀疏，满屏 "0 次播放" 观感很差。
          if (this.heatText().length > 0) {
            Text(this.heatText())
              .fontSize(ThemeUtil.getFontSize('xs'))
              .fontColor(ThemeUtil.getColor('primary'))
              .maxLines(1)
          }
          Text(SafeUtil.hasText(this.song.album)
            ? this.song.artistName + ' · ' + SafeUtil.text(this.song.album)
            : this.song.artistName)
            .fontSize(ThemeUtil.getFontSize('xs'))
            .fontColor(ThemeUtil.getColor('textHint'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
        }
        .width('100%')
        .margin({ top: 3 })
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      if (this.showLike) {
        SymbolGlyph(this.isLiked() ? $r('sys.symbol.heart_fill') : $r('sys.symbol.heart'))
          .fontSize(20)
          .fontColor([this.isLiked() ? ThemeUtil.getColor('accent') : ThemeUtil.getColor('textHint')])
          .padding(6)
          .onClick(() => {
            if (this.onLike) {
              this.onLike(this.song);
            }
          })
      }

      if (this.downloaded) {
        SymbolGlyph($r('sys.symbol.checkmark_circle'))
          .fontSize(14)
          .fontColor([ThemeUtil.getColor('success')])
          .margin({ right: 4 })
      } else if (this.downloadPercent >= 0) {
        // 下载中：行内显示百分比，让用户知道在动
        Text(this.downloadPercent.toString() + '%')
          .fontSize(ThemeUtil.getFontSize('xs'))
          .fontColor(ThemeUtil.getColor('primary'))
          .margin({ right: 4 })
      }

      Text(FormatUtil.formatDuration(Number(SafeUtil.text(this.song.duration))))
        .fontSize(ThemeUtil.getFontSize('xs'))
        .fontColor(ThemeUtil.getColor('textHint'))
        .margin({ left: this.showLike ? 2 : ThemeUtil.getSpacing('sm') })

      Image($r('app.media.play'))
        .width(18)
        .height(18)
        .opacity(this.active ? 1 : 0.45)
        .padding(6)
        .onClick(() => {
          if (this.onPlay) {
            this.onPlay(this.song, this.index);
          }
        })
    }
    .width('100%')
    .height(66)
    .padding({ left: ThemeUtil.getSpacing('md'), right: ThemeUtil.getSpacing('sm') })
    .opacity(this.entered ? 1 : 0)
    .translate({ y: this.entered ? 0 : 14 })
    .onClick(() => {
      if (this.onPlay) {
        this.onPlay(this.song, this.index);
      }
    })
    .gesture(LongPressGesture().onAction(() => this.showRowActions()))
    .clickEffect({ level: ClickEffectLevel.LIGHT })
  }
}
