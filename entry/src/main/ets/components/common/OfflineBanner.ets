/**
 * 无网提示横幅
 *
 * 订阅 AppStorage 的 `networkOffline`（由 NetworkWatcher 维护），
 * 无网时在页面顶部显示一条可重试的提示条，恢复后自动消失。
 *
 * 用法：放在页面根 Stack 的顶部（`Alignment.Top`），不占用内容布局空间。
 */
import { ThemeUtil, Motion } from '../../utils/ThemeUtil';
import { NetworkWatcher } from '../../utils/NetworkWatcher';

@Component
export struct OfflineBanner {
  @StorageLink(NetworkWatcher.STORAGE_KEY) offline: boolean = false;

  /** 重试回调：页面传入自己的加载方法；不传则只提示 */
  onRetry?: () => void;

  build() {
    if (this.offline) {
      Row({ space: ThemeUtil.getSpacing('sm') }) {
        SymbolGlyph($r('sys.symbol.exclamationmark_circle'))
          .fontSize(16)
          .fontColor([ThemeUtil.getColor('onPrimary')])
        Text('当前无网络连接')
          .fontSize(ThemeUtil.getFontSize('xs'))
          .fontColor(ThemeUtil.getColor('onPrimary'))
          .layoutWeight(1)
        if (this.onRetry !== undefined) {
          Text('重试')
            .fontSize(ThemeUtil.getFontSize('xs'))
            .fontWeight(FontWeight.Medium)
            .fontColor(ThemeUtil.getColor('onPrimary'))
            .padding({ left: ThemeUtil.getSpacing('sm'), right: ThemeUtil.getSpacing('sm') })
            .onClick(() => {
              if (this.onRetry !== undefined) {
                this.onRetry();
              }
            })
            .clickEffect({ level: ClickEffectLevel.LIGHT })
        }
      }
      .width('100%')
      .padding({ left: ThemeUtil.getSpacing('md'), right: ThemeUtil.getSpacing('md'), top: ThemeUtil.getSpacing('sm'), bottom: ThemeUtil.getSpacing('sm') })
      .backgroundColor(ThemeUtil.getColor('error'))
      .transition(TransitionEffect.OPACITY.animation({ duration: Motion.FAST, curve: Curve.EaseOut }))
    }
  }
}
