/**
 * 加载中视图：三点脉冲动画，替代单调的 LoadingProgress
 */
import { ThemeUtil, Motion } from '../../utils/ThemeUtil';

@Component
export struct LoadingView {
  @Prop message: string = '加载中';
  @State phase: number = 0;

  private timerId: number = -1;

  aboutToAppear(): void {
    this.timerId = setInterval(() => {
      this.phase = (this.phase + 1) % 3;
    }, Motion.NORMAL);
  }

  aboutToDisappear(): void {
    if (this.timerId !== -1) {
      clearInterval(this.timerId);
      this.timerId = -1;
    }
  }

  private dotScale(index: number): number {
    return this.phase === index ? 1.0 : 0.55;
  }

  private dotOpacity(index: number): number {
    return this.phase === index ? 1.0 : 0.35;
  }

  @Builder
  private dot(index: number) {
    Circle()
      .width(9)
      .height(9)
      .fill(ThemeUtil.getColor('primary'))
      .opacity(this.dotOpacity(index))
      .scale({ x: this.dotScale(index), y: this.dotScale(index) })
      .animation({ duration: Motion.FAST, curve: Curve.EaseInOut })
      .margin({ left: 5, right: 5 })
  }

  build() {
    Column() {
      Row() {
        this.dot(0)
        this.dot(1)
        this.dot(2)
      }
      .height(20)

      if (this.message.length > 0) {
        Text(this.message)
          .fontSize(ThemeUtil.getFontSize('sm'))
          .fontColor(ThemeUtil.getColor('textHint'))
          .margin({ top: ThemeUtil.getSpacing('md') })
      }
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Center)
  }
}