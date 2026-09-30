/**
 * 登录
 */
import { ThemeUtil, Motion } from '../../utils/ThemeUtil';
import { NavUtil } from '../../utils/NavUtil';
import { HttpUtil } from '../../utils/HttpUtil';
import { ApiService } from '../../api/ApiService';
import { GlobalDataManager } from '../../utils/GlobalDataManager';
import { LoginRequest, UserInfo } from '../../types/common';
import { TabManager } from '../../utils/TabManager';

@Entry
@Component
struct LoginPage {
  /**
   * 订阅全局主题版本：系统深浅色变化或用户切换主题时，
   * 页面颜色 token 需要重新计算并重建 UI。
   */
  @StorageLink('themeVersion') themeVersion: number = 0;
  @State email: string = '';
  @State password: string = '';
  @State isLoading: boolean = false;
  @State errorMessage: string = '';

  private globalData: GlobalDataManager = GlobalDataManager.getInstance();

  aboutToAppear(): void {
    if (this.globalData.getIsLoggedIn()) {
      NavUtil.back();
    }
  }

  private validate(): boolean {
    if (this.email.length === 0) {
      this.errorMessage = '请输入邮箱';
      return false;
    }
    if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(this.email)) {
      this.errorMessage = '请输入正确的邮箱格式';
      return false;
    }
    if (this.password.length === 0) {
      this.errorMessage = '请输入密码';
      return false;
    }
    this.errorMessage = '';
    return true;
  }

  private async login(): Promise<void> {
    if (!this.validate()) {
      return;
    }
    this.isLoading = true;
    this.errorMessage = '';
    try {
      const request: LoginRequest = { email: this.email, password: this.password };
      const result = await ApiService.login(request);
      if (result.code !== 0 || !result.data) {
        this.errorMessage = result.message.length > 0 ? result.message : '登录失败，请检查邮箱和密码';
        return;
      }
      const token: string = result.data;
      HttpUtil.setToken(token);
      const userResult = await ApiService.getUserInfo();
      if (userResult.code === 0 && userResult.data) {
        const userInfo: UserInfo = userResult.data;
        await this.globalData.setLoginStatus(userInfo, token);
        try {
          this.getUIContext().getPromptAction().showToast({
            message: '欢迎回来，' + userInfo.username,
            duration: 1800
          });
        } catch (error) {
          console.warn('提示弹窗失败: ' + JSON.stringify(error));
        }
        TabManager.setTab(2);
        NavUtil.back();
      } else {
        this.errorMessage = userResult.message.length > 0 ? userResult.message : '获取用户信息失败';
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
      NavBarSlot()

      Scroll() {
        Column() {
          Stack({ alignContent: Alignment.Center }) {
            Circle()
              .width(88)
              .height(88)
              .fill(ThemeUtil.hexToRgba(ThemeUtil.getColor('primary'), 0.12))
            Image($r('app.media.logo'))
              .width(52)
              .height(52)
              .objectFit(ImageFit.Contain)
          }
          .width('100%')
          .margin({ top: 40, bottom: ThemeUtil.getSpacing('lg') })

          Text('欢迎回来')
            .fontSize(ThemeUtil.getFontSize('xxl'))
            .fontWeight(FontWeight.Bold)
            .fontColor(ThemeUtil.getColor('textPrimary'))
          Text('登录后同步你的收藏与播放记录')
            .fontSize(ThemeUtil.getFontSize('sm'))
            .fontColor(ThemeUtil.getColor('textHint'))
            .margin({ top: ThemeUtil.getSpacing('sm'), bottom: ThemeUtil.getSpacing('xl') })

          if (this.errorMessage.length > 0) {
            Row({ space: 6 }) {
              Text('!')
                .fontSize(ThemeUtil.getFontSize('xs'))
                .fontWeight(FontWeight.Bold)
                .fontColor(ThemeUtil.getColor('error'))
              Text(this.errorMessage)
                .fontSize(ThemeUtil.getFontSize('xs'))
                .fontColor(ThemeUtil.getColor('error'))
                .layoutWeight(1)
            }
            .width('100%')
            .padding(ThemeUtil.getSpacing('sm'))
            .backgroundColor(ThemeUtil.hexToRgba(ThemeUtil.getColor('error'), 0.08))
            .borderRadius(ThemeUtil.getBorderRadius('sm'))
            .margin({ bottom: ThemeUtil.getSpacing('md') })
          }

          TextInput({ placeholder: '邮箱', text: this.email })
            .type(InputType.Email)
            .width('100%')
            .height(50)
            .fontSize(ThemeUtil.getFontSize('sm'))
            .backgroundColor(ThemeUtil.getColor('surface'))
            .borderRadius(ThemeUtil.getBorderRadius('md'))
            .onChange((value: string) => {
              this.email = value;
              this.errorMessage = '';
            })
            .margin({ bottom: ThemeUtil.getSpacing('md') })

          TextInput({ placeholder: '密码', text: this.password })
            .type(InputType.Password)
            .width('100%')
            .height(50)
            .fontSize(ThemeUtil.getFontSize('sm'))
            .backgroundColor(ThemeUtil.getColor('surface'))
            .borderRadius(ThemeUtil.getBorderRadius('md'))
            .onChange((value: string) => {
              this.password = value;
              this.errorMessage = '';
            })
            .onSubmit(() => this.login())

          Button(this.isLoading ? '登录中' : '登录')
            .width('100%')
            .height(50)
            .fontSize(ThemeUtil.getFontSize('md'))
            .fontColor(ThemeUtil.getColor('onPrimary'))
            .backgroundColor(ThemeUtil.getColor('primary'))
            .borderRadius(ThemeUtil.getBorderRadius('full'))
            .margin({ top: ThemeUtil.getSpacing('lg') })
            .enabled(!this.isLoading)
            .onClick(() => this.login())

          Row() {
            Text('忘记密码？')
              .fontSize(ThemeUtil.getFontSize('sm'))
              .fontColor(ThemeUtil.getColor('textSecondary'))
              .onClick(() => NavUtil.push('pages/User/ResetPasswordPage'))
              .clickEffect({ level: ClickEffectLevel.LIGHT })
            Blank()
            Text('注册新账号')
              .fontSize(ThemeUtil.getFontSize('sm'))
              .fontColor(ThemeUtil.getColor('primary'))
              .onClick(() => NavUtil.push('pages/Register/RegisterPage'))
              .clickEffect({ level: ClickEffectLevel.LIGHT })
          }
          .width('100%')
          .margin({ top: ThemeUtil.getSpacing('lg'), bottom: ThemeUtil.getSpacing('xl') })
        }
        .width('100%')
        .padding({ left: ThemeUtil.getSpacing('lg'), right: ThemeUtil.getSpacing('lg') })
        .alignItems(HorizontalAlign.Center)
      }
      .layoutWeight(1)
      .scrollBar(BarState.Off)
      .align(Alignment.Top)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(ThemeUtil.getColor('background'))
  }
}

/** 顶部返回栏（登录页不需要标题，仅保留返回） */
@Component
struct NavBarSlot {
  build() {
    Row() {
      SymbolGlyph($r('sys.symbol.chevron_left'))
        .fontSize(26)
        .fontColor([ThemeUtil.getColor('textPrimary')])
        .padding(6)
        .onClick(() => NavUtil.back())
        .clickEffect({ level: ClickEffectLevel.LIGHT })
      Blank()
    }
    .width('100%')
    .height(56)
    .padding({ left: ThemeUtil.getSpacing('md'), right: ThemeUtil.getSpacing('md') })
  }
}
