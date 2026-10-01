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
import { AudioManager } from '../utils/AudioManager';
import { DownloadManager } from '../utils/DownloadManager';
import { TrackMapper } from '../utils/TrackMapper';
import { Song, TrackModel } from '../types/common';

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

  onPlay?: (song: Song, index: number) => void;
  onLike?: (song: Song) => void;

  private enterTimer: number = -1;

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
   * 长按操作菜单：下一首播放 / 下载。
   * 用 ActionSheet 与评论区长按交互保持一致（同一套系统控件、同样轻量）。
   * 「下一首播放」直接在这里落到播放队列（AudioManager.insertNext），
   * 各页面无需重复实现。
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
    this.toast('已开始下载');
    manager.download(this.song.songId, SafeUtil.text(this.song.audioUrl), this.song.songName,
      this.song.artistName, SafeUtil.text(this.song.coverUrl)).then((record) => {
      this.downloaded = record !== null;
      this.toast(record !== null ? '下载完成，下次播放将使用本地文件' : '下载失败，请稍后重试');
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
        Text(SafeUtil.hasText(this.song.album)
          ? this.song.artistName + ' · ' + SafeUtil.text(this.song.album)
          : this.song.artistName)
          .fontSize(ThemeUtil.getFontSize('xs'))
          .fontColor(ThemeUtil.getColor('textHint'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .margin({ top: 3 })
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      if (this.showLike) {
        SymbolGlyph(this.song.likeStatus === 1 ? $r('sys.symbol.heart_fill') : $r('sys.symbol.heart'))
          .fontSize(20)
          .fontColor([this.song.likeStatus === 1 ? ThemeUtil.getColor('accent') : ThemeUtil.getColor('textHint')])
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
