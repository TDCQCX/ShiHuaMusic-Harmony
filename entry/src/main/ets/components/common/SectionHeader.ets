/**
 * 区块标题：统一「标题 + 副标题 + 右侧操作」的结构与间距
 */
import { ThemeUtil } from '../../utils/ThemeUtil';

@Component
export struct SectionHeader {
  @Prop title: string = '';
  @Prop subtitle: string = '';
  @Prop actionText: string = '';
  onAction?: () => void;

  build() {
    Row() {
      Column() {
        Text(this.title)
          .fontSize(ThemeUtil.getFontSize('lg'))
          .fontWeight(FontWeight.Bold)
          .fontColor(ThemeUtil.getColor('textPrimary'))
        if (this.subtitle.length > 0) {
          Text(this.subtitle)
            .fontSize(ThemeUtil.getFontSize('xs'))
            .fontColor(ThemeUtil.getColor('textHint'))
            .margin({ top: 2 })
        }
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      if (this.actionText.length > 0) {
        Row({ space: 2 }) {
          Text(this.actionText)
            .fontSize(ThemeUtil.getFontSize('sm'))
            .fontColor(ThemeUtil.getColor('textSecondary'))
          Image($r('app.media.arrow_right'))
            .width(14)
            .height(14)
            .opacity(0.7)
        }
        .padding({ left: ThemeUtil.getSpacing('sm'), top: 6, bottom: 6 })
        .onClick(() => {
          if (this.onAction) {
            this.onAction();
          }
        })
        .clickEffect({ level: ClickEffectLevel.LIGHT })
      }
    }
    .width('100%')
    .padding({ left: ThemeUtil.getSpacing('md'), right: ThemeUtil.getSpacing('md'), bottom: ThemeUtil.getSpacing('sm') })
  }
}