/**
 * 最近播放（本地历史记录）
 */
import { ThemeUtil, Layout, Motion } from '../../utils/ThemeUtil';
import { SafeUtil } from '../../utils/SafeUtil';
import { AudioManager } from '../../utils/AudioManager';
import { GlobalDataManager } from '../../utils/GlobalDataManager';
import { TrackModel } from '../../types/common';
import { NavBar } from '../../components/common/NavBar';
import { BottomPlayer } from '../../components/BottomPlayer';
import { EmptyView } from '../../components/common/EmptyView';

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
    this.tracks = this.globalData.getRecentPlayHistory().slice();
  }

  aboutToDisappear(): void {
    this.audioManager.offTrackChange(this.trackListener);
  }

  private play(index: number): void {
    this.audioManager.setTrackList(this.tracks.slice(), index);
    this.audioManager.play(index);
  }

  private async remove(track: TrackModel): Promise<void> {
    await this.globalData.removeRecentPlay(track.id);
    this.tracks = this.globalData.getRecentPlayHistory().slice();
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
          this.globalData.clearRecentPlay();
          this.tracks = [];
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
      NavBar({
        title: '最近播放'
      })

      if (this.tracks.length === 0) {
        EmptyView({ message: '还没有播放记录', subMessage: '开始听歌就会记录在这里' })
          .layoutWeight(1)
      } else {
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

                Image($r('app.media.close'))
                  .width(16)
                  .height(16)
                  .opacity(0.45)
                  .padding(6)
                  .onClick(() => this.remove(track))
              }
              .width('100%')
              .height(68)
              .padding({ left: ThemeUtil.getSpacing('md'), right: ThemeUtil.getSpacing('sm') })
              .onClick(() => this.play(index))
              .clickEffect({ level: ClickEffectLevel.LIGHT })
            }
          }, (track: TrackModel) => track.id)
        }
        .layoutWeight(1)
        .scrollBar(BarState.Off)
        .padding({ bottom: Layout.PAGE_BOTTOM_INSET })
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
