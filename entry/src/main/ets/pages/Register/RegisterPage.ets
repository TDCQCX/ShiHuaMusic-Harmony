/**
 * 注册：用户名 / 邮箱 / 验证码 / 密码
 */
import { ThemeUtil, Motion } from '../../utils/ThemeUtil';
import { NavUtil } from '../../utils/NavUtil';
import { ApiService } from '../../api/ApiService';
import { RegisterRequest } from '../../types/common';
import { NavBar } from '../../components/common/NavBar';

@Entry
@Component
struct RegisterPage {
  /**
   * 订阅全局主题版本：系统深浅色变化或用户切换主题时，
   * 页面颜色 token 需要重新计算并重建 UI。
   */
  @StorageLink('themeVersion') themeVersion: number = 0;
  @State username: string = '';
  @State email: string = '';
  @State code: string = '';
  @State password: string = '';
  @State confirmPassword: string = '';
  @State countdown: number = 0;
  @State isLoading: boolean = false;
  @State errorMessage: string = '';
  @State codeMessage: string = '';

  private timerId: number = -1;

  aboutToDisappear(): void {
    if (this.timerId !== -1) {
      clearInterval(this.timerId);
      this.timerId = -1;
    }
  }

  private validate(): boolean {
    if (!/^[a-zA-Z0-9_-]{4,16}$/.test(this.username)) {
      this.errorMessage = '用户名需为 4-16 位字母、数字、下划线或连字符';
      return false;
    }
    if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(this.email)) {
      this.errorMessage = '请输入正确的邮箱格式';
      return false;
    }
    if (!/^[0-9a-zA-Z]{6}$/.test(this.code)) {
      this.errorMessage = '验证码为 6 位字母或数字';
      return false;
    }
    if (!/^(?![0-9]+$)(?![a-zA-Z]+$)[0-9A-Za-z\W]{8,18}$/.test(this.password)) {
      this.errorMessage = '密码需为 8-18 位，且包含数字、字母、符号中的任意两种';
      return false;
    }
    if (this.password !== this.confirmPassword) {
      this.errorMessage = '两次输入的密码不一致';
      return false;
    }
    this.errorMessage = '';
    return true;
  }

  private async sendCode(): Promise<void> {
    if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(this.email)) {
      this.codeMessage = '请先填写正确的邮箱';
      return;
    }
    try {
      const result = await ApiService.sendVerificationCode(this.email);
      if (result.code === 0) {
        this.codeMessage = '';
        this.startCountdown();
        this.getUIContext().getPromptAction().showToast({ message: '验证码已发送', duration: 1600 });
      } else {
        this.codeMessage = result.message;
      }
    } catch (error) {
      this.codeMessage = (error as Error).message;
    }
  }

  private startCountdown(): void {
    this.countdown = 60;
    if (this.timerId !== -1) {
      clearInterval(this.timerId);
    }
    this.timerId = setInterval(() => {
      this.countdown--;
      if (this.countdown <= 0) {
        clearInterval(this.timerId);
        this.timerId = -1;
      }
    }, 1000);
  }

  private async register(): Promise<void> {
    if (!this.validate()) {
      return;
    }
    this.isLoading = true;
    try {
      const request: RegisterRequest = {
        username: this.username,
        email: this.email,
        password: this.password,
        verificationCode: this.code
      };
      const result = await ApiService.register(request);
      if (result.code === 0) {
        this.getUIContext().getPromptAction().showToast({ message: '注册成功，请登录', duration: 1600 });
        NavUtil.replace('pages/Login/LoginPage');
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
      NavBar({ title: '注册' })

      Scroll() {
        Column() {
          Text('创建账号')
            .fontSize(ThemeUtil.getFontSize('xxl'))
            .fontWeight(FontWeight.Bold)
            .fontColor(ThemeUtil.getColor('textPrimary'))
            .width('100%')
            .textAlign(TextAlign.Start)
            .margin({ top: ThemeUtil.getSpacing('lg'), bottom: 6 })
          Text('开始收藏属于你的音乐')
            .fontSize(ThemeUtil.getFontSize('sm'))
            .fontColor(ThemeUtil.getColor('textHint'))
            .width('100%')
            .textAlign(TextAlign.Start)
            .margin({ bottom: ThemeUtil.getSpacing('xl') })

          this.input('用户名', '4-16 位字母、数字、_ 或 -', this.username, InputType.Normal, (value: string) => {
            this.username = value;
            this.errorMessage = '';
          })
          this.input('邮箱', '用于接收验证码', this.email, InputType.Email, (value: string) => {
            this.email = value;
            this.errorMessage = '';
          })

          Column() {
            Row({ space: ThemeUtil.getSpacing('sm') }) {
              TextInput({ placeholder: '6 位验证码', text: this.code })
                .layoutWeight(1)
                .height(50)
                .fontSize(ThemeUtil.getFontSize('sm'))
                .backgroundColor(ThemeUtil.getColor('surface'))
                .borderRadius(ThemeUtil.getBorderRadius('md'))
                .onChange((value: string) => {
                  this.code = value;
                  this.errorMessage = '';
                })

              Button(this.countdown > 0 ? this.countdown.toString() + 's' : '获取验证码')
                .width(118)
                .height(50)
                .fontSize(ThemeUtil.getFontSize('sm'))
                .fontColor(this.countdown > 0 ? ThemeUtil.getColor('textHint') : ThemeUtil.getColor('onPrimary'))
                .backgroundColor(this.countdown > 0 ? ThemeUtil.getColor('surfaceVariant') : ThemeUtil.getColor('primary'))
                .borderRadius(ThemeUtil.getBorderRadius('md'))
                .enabled(this.countdown === 0)
                .onClick(() => this.sendCode())
            }
            .width('100%')

            if (this.codeMessage.length > 0) {
              Text(this.codeMessage)
                .fontSize(ThemeUtil.getFontSize('xs'))
                .fontColor(ThemeUtil.getColor('error'))
                .width('100%')
                .margin({ top: 6 })
            }
          }
          .width('100%')
          .margin({ bottom: ThemeUtil.getSpacing('md') })

          this.input('密码', '8-18 位，至少两种字符组合', this.password, InputType.Password, (value: string) => {
            this.password = value;
            this.errorMessage = '';
          })
          this.input('确认密码', '再次输入密码', this.confirmPassword, InputType.Password, (value: string) => {
            this.confirmPassword = value;
            this.errorMessage = '';
          })

          if (this.errorMessage.length > 0) {
            Text(this.errorMessage)
              .fontSize(ThemeUtil.getFontSize('xs'))
              .fontColor(ThemeUtil.getColor('error'))
              .width('100%')
              .margin({ bottom: ThemeUtil.getSpacing('md') })
          }

          Button(this.isLoading ? '注册中' : '注册')
            .width('100%')
            .height(50)
            .fontSize(ThemeUtil.getFontSize('md'))
            .fontColor(ThemeUtil.getColor('onPrimary'))
            .backgroundColor(ThemeUtil.getColor('primary'))
            .borderRadius(ThemeUtil.getBorderRadius('full'))
            .enabled(!this.isLoading)
            .onClick(() => this.register())

          Row() {
            Text('已有账号？')
              .fontSize(ThemeUtil.getFontSize('sm'))
              .fontColor(ThemeUtil.getColor('textHint'))
            Text('去登录')
              .fontSize(ThemeUtil.getFontSize('sm'))
              .fontColor(ThemeUtil.getColor('primary'))
              .onClick(() => NavUtil.replace('pages/Login/LoginPage'))
              .clickEffect({ level: ClickEffectLevel.LIGHT })
          }
          .width('100%')
          .justifyContent(FlexAlign.Center)
          .margin({ top: ThemeUtil.getSpacing('lg'), bottom: ThemeUtil.getSpacing('xl') })
        }
        .width('100%')
        .padding({ left: ThemeUtil.getSpacing('lg'), right: ThemeUtil.getSpacing('lg') })
      }
      .layoutWeight(1)
      .scrollBar(BarState.Off)
      .align(Alignment.Top)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(ThemeUtil.getColor('background'))
  }

  @Builder
  private input(label: string, placeholder: string, value: string, type: InputType, onChange: (value: string) => void) {
    Column() {
      Text(label)
        .fontSize(ThemeUtil.getFontSize('xs'))
        .fontColor(ThemeUtil.getColor('textSecondary'))
        .width('100%')
        .margin({ bottom: 6 })
      TextInput({ placeholder: placeholder, text: value })
        .type(type)
        .width('100%')
        .height(50)
        .fontSize(ThemeUtil.getFontSize('sm'))
        .backgroundColor(ThemeUtil.getColor('surface'))
        .borderRadius(ThemeUtil.getBorderRadius('md'))
        .onChange((inputValue: string) => onChange(inputValue))
    }
    .width('100%')
    .margin({ bottom: ThemeUtil.getSpacing('md') })
  }
}
