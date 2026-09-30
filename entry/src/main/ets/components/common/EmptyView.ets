/**
 * 空状态视图：图标 + 说明 + 可选操作
 */
import { ThemeUtil, Motion } from '../../utils/ThemeUtil';

@Component
export struct EmptyView {
  @Prop message: string = '暂无数据';
  @Prop subMessage: string = '';
  @Prop actionText: string = '';
  onAction?: () => void;

  build() {
    Column() {
      Stack() {
        Circle()
          .width(84)
          .height(84)
          .fill(ThemeUtil.getColor('surfaceVariant'))
        SymbolGlyph($r('sys.symbol.music_note_list'))
          .fontSize(34)
          .fontColor([ThemeUtil.getColor('textHint')])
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

      if (this.actionText.length > 0) {
        Button(this.actionText)
          .height(40)
          .fontSize(ThemeUtil.getFontSize('sm'))
          .fontColor(ThemeUtil.getColor('onPrimary'))
          .backgroundColor(ThemeUtil.getColor('primary'))
          .borderRadius(ThemeUtil.getBorderRadius('full'))
          .padding({ left: ThemeUtil.getSpacing('xl'), right: ThemeUtil.getSpacing('xl') })
          .margin({ top: ThemeUtil.getSpacing('lg') })
          .onClick(() => {
            if (this.onAction) {
              this.onAction();
            }
          })
      }
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Center)
    .transition(TransitionEffect.OPACITY
      .combine(TransitionEffect.translate({ y: 12 }))
      .animation({ duration: Motion.SLOW, curve: Curve.EaseOut }))
  }
}
