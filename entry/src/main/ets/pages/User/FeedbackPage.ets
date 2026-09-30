/**
 * 意见反馈：10-200 字
 */
import { ThemeUtil, Motion } from '../../utils/ThemeUtil';
import { NavUtil } from '../../utils/NavUtil';
import { ApiService } from '../../api/ApiService';
import { NavBar } from '../../components/common/NavBar';

@Entry
@Component
struct FeedbackPage {
  /**
   * 订阅全局主题版本：系统深浅色变化或用户切换主题时，
   * 页面颜色 token 需要重新计算并重建 UI。
   */
  @StorageLink('themeVersion') themeVersion: number = 0;
  @State content: string = '';
  @State isLoading: boolean = false;
  @State errorMessage: string = '';

  private async submit(): Promise<void> {
    const text: string = this.content.trim();
    if (text.length < 10) {
      this.errorMessage = '反馈内容不能少于 10 个字';
      return;
    }
    if (text.length > 200) {
      this.errorMessage = '反馈内容不能超过 200 个字';
      return;
    }
    this.isLoading = true;
    this.errorMessage = '';
    try {
      const result = await ApiService.addFeedback(text);
      if (result.code === 0) {
        this.getUIContext().getPromptAction().showToast({ message: '感谢你的反馈', duration: 1600 });
        NavUtil.back();
      } else {
        this.errorMessage = result.message;
      }
    } catch (error) {
      this.errorMessage = (error as Error).message;
    } finally {
      this.isLoading = false;
    }
  }


  pageTransition() {
    PageTransitionEnter({ duration: Motion.PAGE, curve: Curve.EaseOut })
      .opacity(0)
      .translate({ y: 20 })
    PageTransitionExit({ duration: Motion.FAST, curve: Curve.EaseIn })
      .opacity(0)
  }

  build() {
    Column() {
      // 隐藏节点：建立对主题版本的依赖，使深浅色切换能驱动整页重建
      Text(this.themeVersion.toString())
        .fontSize(0)
        .width(0)
        .height(0)
      NavBar({ title: '意见反馈' })

      Column() {
        TextArea({ placeholder: '欢迎告诉我们你的建议或遇到的问题（10-200 字）', text: this.content })
          .width('100%')
          .height(170)
          .fontSize(ThemeUtil.getFontSize('sm'))
          .backgroundColor(ThemeUtil.getColor('surface'))
          .borderRadius(ThemeUtil.getBorderRadius('md'))
          .onChange((value: string) => {
            this.content = value;
            this.errorMessage = '';
          })

        Row() {
          Text(this.content.length.toString() + '/200')
            .fontSize(ThemeUtil.getFontSize('xs'))
            .fontColor(this.content.length > 200 ? ThemeUtil.getColor('error') : ThemeUtil.getColor('textHint'))
          Blank()
        }
        .width('100%')
        .margin({ top: ThemeUtil.getSpacing('sm') })

        if (this.errorMessage.length > 0) {
          Text(this.errorMessage)
            .fontSize(ThemeUtil.getFontSize('xs'))
            .fontColor(ThemeUtil.getColor('error'))
            .width('100%')
            .margin({ top: ThemeUtil.getSpacing('sm') })
        }

        Button(this.isLoading ? '提交中' : '提交反馈')
          .width('100%')
          .height(50)
          .fontSize(ThemeUtil.getFontSize('md'))
          .fontColor(ThemeUtil.getColor('onPrimary'))
          .backgroundColor(ThemeUtil.getColor('primary'))
          .borderRadius(ThemeUtil.getBorderRadius('full'))
          .enabled(!this.isLoading && this.content.trim().length >= 10)
          .onClick(() => this.submit())
          .margin({ top: ThemeUtil.getSpacing('lg') })
      }
      .width('100%')
      .padding(ThemeUtil.getSpacing('md'))
    }
    .width('100%')
    .height('100%')
    .backgroundColor(ThemeUtil.getColor('background'))
  }
}
