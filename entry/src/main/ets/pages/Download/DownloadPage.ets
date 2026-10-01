/**
 * 我的下载（真离线）
 *
 * 下载的音频落在应用沙箱，播放时优先使用本地文件（见 AudioManager.resolveTrackUrl）。
 * 沙箱在应用卸载时会被系统清空，因此这里管理的是「本机离线可用」的副本，
 * 不承担云端同步职责。
 */
import { ThemeUtil, Layout, Motion } from '../../utils/ThemeUtil';
import { SafeUtil } from '../../utils/SafeUtil';
import { AudioManager } from '../../utils/AudioManager';
import { DownloadManager, DownloadedSong } from '../../utils/DownloadManager';
import { TrackModel } from '../../types/common';
import { NavBar } from '../../components/common/NavBar';
import { BottomPlayer } from '../../components/BottomPlayer';
import { EmptyView } from '../../components/common/EmptyView';

@Entry
@Component
struct DownloadPage {
  /** 订阅全局主题版本：系统深浅色变化或用户切换主题时，页面颜色 token 需要重新计算并重建 UI */
  @StorageLink('themeVersion') themeVersion: number = 0;
  @State songs: DownloadedSong[] = [];
  @State totalSize: number = 0;
  @State currentTrackId: string = '';

  private downloadManager: DownloadManager = DownloadManager.getInstance();
  private audioManager: AudioManager = AudioManager.getInstance();

  private trackListener: (track: TrackModel, index: number) => void = (track: TrackModel) => {
    this.currentTrackId = track.id;
  };

  aboutToAppear(): void {
    this.audioManager.onTrackChange(this.trackListener);
    const current: TrackModel | null = this.audioManager.getCurrentTrack();
    if (current !== null) {
      this.currentTrackId = current.id;
    }
    this.refresh();
  }

  aboutToDisappear(): void {
    this.audioManager.offTrackChange(this.trackListener);
  }

  private refresh(): void {
    this.songs = this.downloadManager.getDownloadedSongs().slice();
    this.totalSize = this.downloadManager.getTotalSize();
  }

  /**
   * 播放已下载的歌曲。
   * TrackModel 的 url 仍填原始记录（此处没有网络地址），
   * 由 AudioManager 在播放前按 id 查已下载清单补上本地路径。
   */
  private play(index: number): void {
    const tracks: TrackModel[] = this.songs.map((item: DownloadedSong) => {
      const track: TrackModel = {
        id: item.songId.toString(),
        title: item.songName,
        artist: item.artistName,
        album: '',
        cover: SafeUtil.text(item.coverUrl),
        url: '',
        duration: 0,
        likeStatus: 0
      };
      return track;
    });
    this.audioManager.setTrackList(tracks, index);
    this.audioManager.play(index);
  }

  private confirmRemove(item: DownloadedSong): void {
    this.getUIContext().showAlertDialog({
      title: '删除下载',
      message: '删除后该歌曲将不再支持离线播放，确定删除吗？',
      autoCancel: true,
      alignment: DialogAlignment.Center,
      primaryButton: { value: '取消', action: () => {} },
      secondaryButton: {
        value: '删除',
        fontColor: ThemeUtil.getColor('error'),
        action: () => {
          this.downloadManager.remove(item.songId).then(() => this.refresh());
        }
      }
    });
  }

  private confirmClearAll(): void {
    this.getUIContext().showAlertDialog({
      title: '清空全部下载',
      message: '将删除本机所有已下载歌曲，释放 ' + DownloadManager.formatSize(this.totalSize) + ' 空间。',
      autoCancel: true,
      alignment: DialogAlignment.Center,
      primaryButton: { value: '取消', action: () => {} },
      secondaryButton: {
        value: '清空',
        fontColor: ThemeUtil.getColor('error'),
        action: () => {
          this.downloadManager.clearAll().then(() => this.refresh());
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
        NavBar({ title: '我的下载' })

        if (this.songs.length === 0) {
          EmptyView({
            message: '还没有下载的歌曲',
            subMessage: '在歌曲上长按选择「下载」即可离线收听'
          })
            .layoutWeight(1)
        } else {
          Row() {
            Text('共 ' + this.songs.length.toString() + ' 首')
              .fontSize(ThemeUtil.getFontSize('xs'))
              .fontColor(ThemeUtil.getColor('textHint'))
            Blank()
            Text('占用 ' + DownloadManager.formatSize(this.totalSize))
              .fontSize(ThemeUtil.getFontSize('xs'))
              .fontColor(ThemeUtil.getColor('textHint'))
          }
          .width('100%')
          .padding({ left: ThemeUtil.getSpacing('md'), right: ThemeUtil.getSpacing('md'), bottom: ThemeUtil.getSpacing('sm') })

          List() {
            ForEach(this.songs, (item: DownloadedSong, index: number) => {
              ListItem() {
                Row() {
                  Image(SafeUtil.image(item.coverUrl, $r('app.media.default_cover')))
                    .width(48)
                    .height(48)
                    .borderRadius(ThemeUtil.getBorderRadius('md'))
                    .objectFit(ImageFit.Cover)
                    .backgroundColor(ThemeUtil.getColor('surfaceVariant'))
                  Column() {
                    Text(item.songName)
                      .fontSize(ThemeUtil.getFontSize('md'))
                      .fontColor(this.currentTrackId === item.songId.toString()
                        ? ThemeUtil.getColor('primary') : ThemeUtil.getColor('textPrimary'))
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                    Text(item.artistName + ' · ' + DownloadManager.formatSize(item.size))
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

                  Image($r('app.media.close'))
                    .width(16)
                    .height(16)
                    .opacity(0.45)
                    .padding(6)
                    .onClick(() => this.confirmRemove(item))
                }
                .width('100%')
                .height(68)
                .padding({ left: ThemeUtil.getSpacing('md'), right: ThemeUtil.getSpacing('sm') })
                .onClick(() => this.play(index))
                .clickEffect({ level: ClickEffectLevel.LIGHT })
              }
            }, (item: DownloadedSong) => item.songId.toString())
          }
          .layoutWeight(1)
          .scrollBar(BarState.Off)
          .edgeEffect(EdgeEffect.Spring)
          .padding({ bottom: Layout.PAGE_BOTTOM_INSET })

          Row() {
            Blank()
            Text('清空全部')
              .fontSize(ThemeUtil.getFontSize('xs'))
              .fontColor(ThemeUtil.getColor('error'))
              .padding(ThemeUtil.getSpacing('sm'))
              .onClick(() => this.confirmClearAll())
              .clickEffect({ level: ClickEffectLevel.LIGHT })
            Blank()
          }
          .width('100%')

          Text('下载文件保存在应用私有目录，卸载应用后会被系统清理')
            .fontSize(ThemeUtil.getFontSize('xs'))
            .fontColor(ThemeUtil.getColor('textHint'))
            .width('100%')
            .textAlign(TextAlign.Center)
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
