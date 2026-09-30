/**
 * 启动页
 *
 * 视觉：青色系品牌渐变（非紫色）+ 白色圆角图标 + 应用名 + 动态频谱。
 * 节奏：图标放大淡入 -> 标题上移淡入 -> 副标题淡入 -> 整体淡出进入主界面。
 */
import { ThemeUtil, Motion } from '../../utils/ThemeUtil';
import { NavUtil } from '../../utils/NavUtil';
import { GlobalDataManager } from '../../utils/GlobalDataManager';

@Entry
@Component
struct SplashPage {
  /**
   * 订阅全局主题版本：系统深浅色变化或用户切换主题时，
   * 页面颜色 token 需要重新计算并重建 UI。
   */
  @StorageLink('themeVersion') themeVersion: number = 0;
  @State logoScale: number = 0.75;
  @State logoOpacity: number = 0;
  @State titleOpacity: number = 0;
  @State titleOffset: number = 18;
  @State subtitleOpacity: number = 0;
  @State pageOpacity: number = 1;
  @State eqTick: number = 0;

  private navTimer: number = -1;
  private eqTimer: number = -1;

  aboutToAppear(): void {
    // 与应用初始化并行，缩短白屏时间
    GlobalDataManager.getInstance().initialize();

    setTimeout(() => {
      this.getUIContext().animateTo({ duration: Motion.SLOWER, curve: Curve.EaseOut }, () => {
        this.logoScale = 1;
        this.logoOpacity = 1;
      });
    }, 60);

    setTimeout(() => {
      this.getUIContext().animateTo({ duration: Motion.SLOW, curve: Curve.EaseOut }, () => {
        this.titleOpacity = 1;
        this.titleOffset = 0;
      });
    }, 320);

    setTimeout(() => {
      this.getUIContext().animateTo({ duration: Motion.SLOW, curve: Curve.EaseOut }, () => {
        this.subtitleOpacity = 1;
      });
    }, 520);

    this.eqTimer = setInterval(() => {
      this.eqTick++;
    }, 110);

    this.navTimer = setTimeout(() => {
      this.getUIContext().animateTo({ duration: Motion.NORMAL, curve: Curve.EaseIn }, () => {
        this.pageOpacity = 0;
      });
      setTimeout(() => {
        NavUtil.replace('pages/MainTabs/MainTabs');
      }, Motion.NORMAL);
    }, 1800);
  }

  aboutToDisappear(): void {
    if (this.navTimer !== -1) {
      clearTimeout(this.navTimer);
      this.navTimer = -1;
    }
    if (this.eqTimer !== -1) {
      clearInterval(this.eqTimer);
      this.eqTimer = -1;
    }
  }

  /** 频谱高度：居中的梯形分布叠加波动 */
  private barHeight(index: number): number {
    const pattern: number[] = [12, 20, 30, 22, 14];
    const wave: number = Math.abs(Math.sin(this.eqTick * 0.42 + index * 1.05));
    return pattern[index] * (0.4 + 0.6 * wave);
  }

  pageTransition() {
    PageTransitionEnter({ duration: Motion.SLOW, curve: Curve.EaseOut })
      .opacity(0)
    PageTransitionExit({ duration: Motion.NORMAL, curve: Curve.EaseIn })
      .opacity(0)
  }

  @Builder
  private eqBar(index: number) {
    Column()
      .width(5)
      .height(this.barHeight(index))
      .borderRadius(2.5)
      .backgroundColor('rgba(255, 255, 255, 0.9)')
  }

  build() {
    Column() {
      // 隐藏节点：主题版本变化驱动重建（启动页也会跟随系统深浅色）
      Text(this.themeVersion.toString())
        .fontSize(0)
        .width(0)
        .height(0)
      Column() {
        Column() {
          Image($r('app.media.cover'))
            .width(94)
            .height(94)
            .objectFit(ImageFit.Cover)
        }
        .width(126)
        .height(126)
        .backgroundColor('#FFFFFF')
        .borderRadius(30)
        .justifyContent(FlexAlign.Center)
        .shadow({ radius: 26, color: 'rgba(0, 0, 0, 0.25)', offsetY: 12 })
        .scale({ x: this.logoScale, y: this.logoScale })
        .opacity(this.logoOpacity)

        Text('诗华音乐')
          .fontSize(30)
          .fontWeight(FontWeight.Bold)
          .fontColor('#FFFFFF')
          .letterSpacing(6)
          .margin({ top: 30 })
          .opacity(this.titleOpacity)
          .translate({ y: this.titleOffset })

        Text('听见美好 · 诗起华章')
          .fontSize(14)
          .fontColor('rgba(255, 255, 255, 0.82)')
          .letterSpacing(3)
          .margin({ top: 12 })
          .opacity(this.subtitleOpacity)

        Row({ space: 6 }) {
          this.eqBar(0)
          this.eqBar(1)
          this.eqBar(2)
          this.eqBar(3)
          this.eqBar(4)
        }
        .alignItems(VerticalAlign.Bottom)
        .height(34)
        .margin({ top: 30 })
        .opacity(this.subtitleOpacity)
      }
      .width('100%')
      .layoutWeight(1)
      .justifyContent(FlexAlign.Center)

      Text('HarmonyOS 原生版')
        .fontSize(11)
        .fontColor('rgba(255, 255, 255, 0.55)')
        .letterSpacing(1)
        .margin({ bottom: 36 })
        .opacity(this.subtitleOpacity)
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Center)
    .linearGradient({ angle: 160, colors: ThemeUtil.getBrandGradient() })
    .opacity(this.pageOpacity)
  }
}
