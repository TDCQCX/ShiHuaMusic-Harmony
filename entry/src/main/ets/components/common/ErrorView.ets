/**
 * 错误视图：图标 + 原因 + 重试
 */
import { ThemeUtil, Motion } from '../../utils/ThemeUtil';

@Component
export struct ErrorView {
  @Prop message: string = '加载失败';
  @Prop subMessage: string = '';
  onRetry?: () => void;

  build() {
    Column() {
      Stack() {
        Circle()
          .width(84)
          .height(84)
          .fill(ThemeUtil.hexToRgba(ThemeUtil.getColor('error'), 0.12))
        Text('!')
          .fontSize(38)
          .fontWeight(FontWeight.Bold)
          .fontColor(ThemeUtil.getColor('error'))
      }
      .margin({ bottom: ThemeUtil.getSpacing('lg') })

      Text(this.message)
        .fontSize(ThemeUtil.getFontSize('md'))
        .fontWeight(FontWeight.Medium)
        .fontColor(ThemeUtil.getColor('textSecondary'))

      if (this.subMessage.length > 0) {
        Text(this.subMessage)
          .fontSize(ThemeUtil.getFontSize('sm'))
          .fontColor(ThemeUtil.getColor('textHint'))
          .margin({ top: ThemeUtil.getSpacing('sm') })
          .textAlign(TextAlign.Center)
          .maxLines(3)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .padding({ left: ThemeUtil.getSpacing('xl'), right: ThemeUtil.getSpacing('xl') })
      }

      Button('重试')
        .height(40)
        .fontSize(ThemeUtil.getFontSize('sm'))
        .fontColor(ThemeUtil.getColor('onPrimary'))
        .backgroundColor(ThemeUtil.getColor('primary'))
        .borderRadius(ThemeUtil.getBorderRadius('full'))
        .padding({ left: ThemeUtil.getSpacing('xl'), right: ThemeUtil.getSpacing('xl') })
        .margin({ top: ThemeUtil.getSpacing('lg') })
        .onClick(() => {
          if (this.onRetry) {
            this.onRetry();
          }
        })
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Center)
    .transition(TransitionEffect.OPACITY
      .combine(TransitionEffect.translate({ y: 12 }))
      .animation({ duration: Motion.SLOW, curve: Curve.EaseOut }))
  }
}