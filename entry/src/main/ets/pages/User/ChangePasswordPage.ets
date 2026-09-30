/**
 * 修改密码
 *
 * 对接后端 PATCH /user/updateUserPassword（UserPasswordDTO）。
 * 校验规则与后端 @Pattern 保持一致：8-18 位、数字/字母/符号任意两类组合；
 * 且新密码不得与原密码相同（后端 NEW_PASSWORD_ERROR）。
 */
import { ThemeUtil, Motion } from '../../utils/ThemeUtil';
import { NavUtil } from '../../utils/NavUtil';
import { ApiService } from '../../api/ApiService';
import { GlobalDataManager } from '../../utils/GlobalDataManager';
import { UserPasswordRequest } from '../../types/common';
import { NavBar } from '../../components/common/NavBar';

@Entry
@Component
struct ChangePasswordPage {
  @StorageLink('themeVersion') themeVersion: number = 0;
  @State oldPassword: string = '';
  @State newPassword: string = '';
  @State repeatPassword: string = '';
  @State isLoading: boolean = false;
  @State errorMessage: string = '';

  private globalData: GlobalDataManager = GlobalDataManager.getInstance();

  aboutToAppear(): void {
    if (!this.globalData.getIsLoggedIn()) {
      NavUtil.push('pages/Login/LoginPage');
    }
  }

  /** 与后端 ^(?![0-9]+$)(?![a-zA-Z]+$)[0-9A-Za-z\W]{8,18}$ 等价 */
  private isValidPassword(value: string): boolean {
    return /^(?![0-9]+$)(?![a-zA-Z]+$)[0-9A-Za-z\W]{8,18}$/.test(value);
  }

  private validate(): boolean {
    if (this.oldPassword.length === 0) {
      this.errorMessage = '请输入原密码';
      return false;
    }
    // 后端 UserPasswordDTO 对 oldPassword 同样施加 @Pattern，
    // 这里提前校验，避免用户填完才在服务端被拒。
    if (!this.isValidPassword(this.oldPassword)) {
      this.errorMessage = '原密码格式不符（8-18 位、至少两种字符组合），请使用「找回密码」重置';
      return false;
    }
    if (!this.isValidPassword(this.newPassword)) {
      this.errorMessage = '新密码需为 8-18 位，且包含数字、字母、符号中的任意两种';
      return false;
    }
    if (this.oldPassword === this.newPassword) {
      this.errorMessage = '新密码不能与原密码相同';
      return false;
    }
    if (this.repeatPassword !== this.newPassword) {
      this.errorMessage = '两次输入的新密码不一致';
      return false;
    }
    this.errorMessage = '';
    return true;
  }

  private async submit(): Promise<void> {
    if (!this.validate()) {
      return;
    }
    this.isLoading = true;
    try {
      const request: UserPasswordRequest = {
        oldPassword: this.oldPassword,
        newPassword: this.newPassword,
        repeatPassword: this.repeatPassword
      };
      const result = await ApiService.updateUserPassword(request);
      if (result.code === 0) {
        this.showToast('密码修改成功，请重新登录');
        // 密码已变更，旧会话在后端已失效，这里统一清理本地登录态
        await this.globalData.clearLoginStatus();
        NavUtil.replace('pages/Login/LoginPage');
      } else {
        this.errorMessage = result.message.length > 0 ? result.message : '修改失败，请稍后重试';
      }
    } catch (error) {
      this.errorMessage = (error as Error).message;
    } finally {
      this.isLoading = false;
    }
  }

  private showToast(message: string): void {
    try {
      this.getUIContext().getPromptAction().showToast({ message: message, duration: 1800 });
    } catch (error) {
      console.warn('提示弹窗失败: ' + JSON.stringify(error));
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
      NavBar({ title: '修改密码' })

      Scroll() {
        Column() {
          Text('安全验证')
            .fontSize(ThemeUtil.getFontSize('xxl'))
            .fontWeight(FontWeight.Bold)
            .fontColor(ThemeUtil.getColor('textPrimary'))
            .width('100%')
            .margin({ top: ThemeUtil.getSpacing('lg'), bottom: 6 })
          Text('修改成功后需要重新登录')
            .fontSize(ThemeUtil.getFontSize('sm'))
            .fontColor(ThemeUtil.getColor('textHint'))
            .width('100%')
            .margin({ bottom: ThemeUtil.getSpacing('xs') })
          Text('密码要求 8-18 位，且包含数字、字母、符号中的任意两种')
            .fontSize(ThemeUtil.getFontSize('xs'))
            .fontColor(ThemeUtil.getColor('textHint'))
            .width('100%')
            .margin({ bottom: ThemeUtil.getSpacing('xs') })
          Text('若原密码不满足上述规则，请改用「找回密码」')
            .fontSize(ThemeUtil.getFontSize('xs'))
            .fontColor(ThemeUtil.getColor('primary'))
            .width('100%')
            .margin({ bottom: ThemeUtil.getSpacing('xl') })
            .onClick(() => NavUtil.push('pages/User/ResetPasswordPage'))
            .clickEffect({ level: ClickEffectLevel.LIGHT })

          this.input('原密码', '请输入当前登录密码', this.oldPassword, InputType.Password, (value: string) => {
            this.oldPassword = value;
            this.errorMessage = '';
          })
          this.input('新密码', '8-18 位，至少两种字符组合', this.newPassword, InputType.Password, (value: string) => {
            this.newPassword = value;
            this.errorMessage = '';
          })
          this.input('确认新密码', '再次输入新密码', this.repeatPassword, InputType.Password, (value: string) => {
            this.repeatPassword = value;
            this.errorMessage = '';
          })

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

          Button(this.isLoading ? '提交中' : '确认修改')
            .width('100%')
            .height(50)
            .fontSize(ThemeUtil.getFontSize('md'))
            .fontColor(ThemeUtil.getColor('onPrimary'))
            .backgroundColor(ThemeUtil.getColor('primary'))
            .borderRadius(ThemeUtil.getBorderRadius('full'))
            .enabled(!this.isLoading)
            .onClick(() => this.submit())
            .margin({ bottom: ThemeUtil.getSpacing('xl') })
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
