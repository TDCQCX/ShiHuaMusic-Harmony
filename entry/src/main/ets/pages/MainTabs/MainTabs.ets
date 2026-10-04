/**
 * 主框架：发现 / 全部音乐 / 我的
 *
 * 布局采用「内容层 + 底部悬浮层」结构：
 * - 内容层自行处理滚动与底部留白（播放器高度 + 导航高度）
 * - 底部悬浮层包含迷你播放器与自定义导航栏，独立于内容滚动
 *
 * 这样播放器不会遮盖列表最后一项（原实现使用 Stack 叠加，
 * 列表底部缺少安全边距，最后一条被播放器挡住）。
 */
import { ThemeUtil, Motion, Layout } from '../../utils/ThemeUtil';
import { IndexPage } from '../Index/IndexPage';
import { LibraryPage } from '../Library/LibraryPage';
import { UserPage } from '../User/UserPage';
import { BottomPlayer } from '../../components/BottomPlayer';
import { OfflineBanner } from '../../components/common/OfflineBanner';
import { TabManager } from '../../utils/TabManager';
import { GlobalDataManager } from '../../utils/GlobalDataManager';
import { NavUtil } from '../../utils/NavUtil';

interface TabItem {
  label: string;
  icon: Resource;
  activeIcon: Resource;
}

@Entry
@Component
struct MainTabs {
  @State currentTab: number = 0;
  @StorageLink('themeVersion') themeVersion: number = 0;
  /** 401 事件计数：网络层收到未授权响应时递增，界面据此清理会话 */
  @StorageLink('unauthorizedTick') @Watch('onUnauthorizedChanged') unauthorizedTick: number = 0;

  private tabsController: TabsController = new TabsController();
  private tabItems: TabItem[] = [
    { label: '发现', icon: $r('app.media.find'), activeIcon: $r('app.media.find_active') },
    { label: '全部音乐', icon: $r('app.media.music'), activeIcon: $r('app.media.music_active') },
    { label: '我的', icon: $r('app.media.mine'), activeIcon: $r('app.media.mine_active') }
  ];

  private tabListener: (index: number) => void = (index: number) => {
    if (index === this.currentTab) {
      return;
    }
    this.currentTab = index;
    this.tabsController.changeIndex(index);
  };

  aboutToAppear(): void {
    // 补注入 UIContext（幂等）：这是应用里最"常驻"的页面，
    // 万一 EntryAbility 的窗口获取失败、而首屏又直接落在这里，仍能保证路由可用
    NavUtil.setPageUIContext(this.getUIContext());
    TabManager.onTabChange(this.tabListener);
  }

  /**
   * @Watch 回调：无论当前处于哪个页面，只要网络层上报未授权，
   * 主框架（常驻页面栈）都会收到通知并统一处理。
   */
  private onUnauthorizedChanged(): void {
    if (this.unauthorizedTick > 0) {
      this.handleUnauthorized();
    }
  }

  /**
   * 登录过期统一处理：清空本地会话并跳转登录页。
   * 由网络层的 unauthorizedTick 变化触发，避免每个请求各自处理。
   */
  private async handleUnauthorized(): Promise<void> {
    const globalData = GlobalDataManager.getInstance();
    if (!globalData.getIsLoggedIn()) {
      return;
    }
    await globalData.clearLoginStatus();
    try {
      this.getUIContext().getPromptAction().showToast({ message: '登录已过期，请重新登录', duration: 1800 });
    } catch (error) {
      console.warn('提示弹窗失败: ' + JSON.stringify(error));
    }
    NavUtil.push('pages/Login/LoginPage');
  }

  aboutToDisappear(): void {
    TabManager.offTabChange(this.tabListener);
  }

  private switchTab(index: number): void {
    if (index === this.currentTab) {
      return;
    }
    this.currentTab = index;
    this.tabsController.changeIndex(index);
  }

  pageTransition() {
    PageTransitionEnter({ duration: Motion.PAGE, curve: Curve.EaseOut })
      .opacity(0)
    PageTransitionExit({ duration: Motion.FAST, curve: Curve.EaseIn })
      .opacity(0)
  }

  /**
   * 自定义底部导航：胶囊选中态 + 平滑过渡
   */
  @Builder
  private tabBar() {
    Row() {
      ForEach(this.tabItems, (item: TabItem, index: number) => {
        Column() {
          Stack({ alignContent: Alignment.Center }) {
            if (this.currentTab === index) {
              Row()
                .width(64)
                .height(30)
                .borderRadius(ThemeUtil.getBorderRadius('full'))
                .backgroundColor(ThemeUtil.hexToRgba(ThemeUtil.getColor('primary'), 0.12))
                .animation({ duration: Motion.NORMAL, curve: Curve.EaseInOut })
                .transition(TransitionEffect.scale({ x: 0.72, y: 0.72 })
                  .combine(TransitionEffect.OPACITY)
                  .animation({ duration: Motion.NORMAL, curve: Curve.EaseOut }))
            }
            Image(this.currentTab === index ? item.activeIcon : item.icon)
              .width(23)
              .height(23)
              .opacity(this.currentTab === index ? 1 : 0.55)
              .animation({ duration: Motion.FAST, curve: Curve.EaseOut })
          }
          .width(64)
          .height(30)

          Text(item.label)
            .fontSize(ThemeUtil.getFontSize('xs'))
            .fontWeight(this.currentTab === index ? FontWeight.Medium : FontWeight.Normal)
            .fontColor(this.currentTab === index
              ? ThemeUtil.getColor('primary') : ThemeUtil.getColor('textHint'))
            .margin({ top: 1 })
            .animation({ duration: Motion.FAST, curve: Curve.EaseOut })
        }
        .layoutWeight(1)
        .height('100%')
        .justifyContent(FlexAlign.Center)
        .onClick(() => this.switchTab(index))
        .clickEffect({ level: ClickEffectLevel.LIGHT })
      }, (item: TabItem, index: number) => index.toString())
    }
    .width('100%')
    .height(Layout.TAB_BAR_HEIGHT)
    .backgroundColor(ThemeUtil.getColor('surface'))
    .borderRadius({ topLeft: ThemeUtil.getBorderRadius('lg'), topRight: ThemeUtil.getBorderRadius('lg') })
    .shadow(ThemeUtil.elevation(2))
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      Tabs({ barPosition: BarPosition.End, index: this.currentTab, controller: this.tabsController }) {
        TabContent() {
          IndexPage()
        }
        .tabBar('')

        TabContent() {
          LibraryPage()
        }
        .tabBar('')

        TabContent() {
          UserPage()
        }
        .tabBar('')
      }
      .layoutWeight(1)
      .barHeight(0)
      .scrollable(false)
      .width('100%')
      .height('100%')
      .onChange((index: number) => {
        this.currentTab = index;
        TabManager.setTab(index);
      })

      Column() {
        BottomPlayer()
          .width('100%')
          .margin({ bottom: ThemeUtil.getSpacing('sm') })
          .padding({ left: ThemeUtil.getSpacing('sm'), right: ThemeUtil.getSpacing('sm') })

        this.tabBar()
      }
      .width('100%')

      // 无网提示横幅：悬在顶部，恢复网络后自动消失
      OfflineBanner({ onRetry: () => this.retryCurrentTab() })
        .width('100%')

      // 隐藏节点：订阅主题版本变化，驱动整页重建
      Text(this.themeVersion.toString())
        .fontSize(0)
        .width(0)
        .height(0)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(ThemeUtil.getColor('background'))
  }

  /**
   * 横幅「重试」：网络恢复后让当前 Tab 重新拉数据。
   * 三个 Tab 页面各自订阅了网络状态，这里通过 Tab 索引广播一次重载请求。
   */
  private retryCurrentTab(): void {
    TabManager.requestReload(this.currentTab);
  }
}