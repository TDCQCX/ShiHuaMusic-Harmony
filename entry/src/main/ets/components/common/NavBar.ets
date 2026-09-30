/**
 * 顶部导航栏：返回按钮 + 标题 + 右侧自定义区
 */
import { ThemeUtil, Motion, Layout } from '../../utils/ThemeUtil';
import { NavUtil } from '../../utils/NavUtil';

@Component
export struct NavBar {
  @Prop title: string = '';
  @Prop showBack: boolean = true;
  @Prop titleAlign: number = 1; // 0 左对齐，1 居中
  @BuilderParam rightContent: () => void = this.emptyRight;

  @Builder
  private emptyRight() {
  }

  build() {
    Row() {
      if (this.showBack) {
        SymbolGlyph($r('sys.symbol.chevron_left'))
          .fontSize(26)
          .fontColor([ThemeUtil.getColor('textPrimary')])
          .padding(6)
          .margin({ left: -6 })
          .onClick(() => NavUtil.back())
          .clickEffect({ level: ClickEffectLevel.LIGHT })
      }

      if (this.titleAlign === 0) {
        Text(this.title)
          .fontSize(ThemeUtil.getFontSize('lg'))
          .fontWeight(FontWeight.Bold)
          .fontColor(ThemeUtil.getColor('textPrimary'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .margin({ left: this.showBack ? ThemeUtil.getSpacing('sm') : 0 })
          .layoutWeight(1)
          .textAlign(TextAlign.Start)
      } else {
        Blank()
        Text(this.title)
          .fontSize(ThemeUtil.getFontSize('lg'))
          .fontWeight(FontWeight.Bold)
          .fontColor(ThemeUtil.getColor('textPrimary'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .textAlign(TextAlign.Center)
        Blank()
      }

      this.rightContent()
    }
    .width('100%')
    .height(Layout.HEADER_HEIGHT)
    .padding({ left: ThemeUtil.getSpacing('md'), right: ThemeUtil.getSpacing('md') })
    .backgroundColor(ThemeUtil.getColor('background'))
    .animation({ duration: Motion.FAST, curve: Curve.EaseOut })
  }
}