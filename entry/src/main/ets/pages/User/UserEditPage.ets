/**
 * 编辑个人资料：头像上传（居中裁剪为正方形）+ 基本信息 + 注销账号
 */
import { ThemeUtil, Motion } from '../../utils/ThemeUtil';
import { SafeUtil } from '../../utils/SafeUtil';
import { NavUtil } from '../../utils/NavUtil';
import { ApiService } from '../../api/ApiService';
import { GlobalDataManager } from '../../utils/GlobalDataManager';
import { AppContext } from '../../utils/AppContext';
import { HttpUtil } from '../../utils/HttpUtil';
import { UpdateUserInfoRequest, UserInfo } from '../../types/common';
import { NavBar } from '../../components/common/NavBar';
import { photoAccessHelper } from '@kit.MediaLibraryKit';
import { image } from '@kit.ImageKit';
import { fileIo as fs } from '@kit.CoreFileKit';
import { request } from '@kit.BasicServicesKit';

@Entry
@Component
struct UserEditPage {
  /**
   * 订阅全局主题版本：系统深浅色变化或用户切换主题时，
   * 页面颜色 token 需要重新计算并重建 UI。
   */
  @StorageLink('themeVersion') themeVersion: number = 0;
  @State username: string = '';
  @State email: string = '';
  @State phone: string = '';
  @State introduction: string = '';
  @State avatar: string = '';
  @State isLoading: boolean = false;
  @State errorMessage: string = '';

  private globalData: GlobalDataManager = GlobalDataManager.getInstance();

  aboutToAppear(): void {
    const userInfo: UserInfo | null = this.globalData.getUserInfo();
    if (!this.globalData.getIsLoggedIn() || userInfo === null) {
      NavUtil.back();
      return;
    }
    this.username = userInfo.username;
    this.email = userInfo.email;
    this.phone = SafeUtil.text(userInfo.phone);
    this.introduction = SafeUtil.text(userInfo.introduction);
    this.avatar = SafeUtil.text(userInfo.userAvatar);
  }

  private validate(): boolean {
    if (!/^[a-zA-Z0-9_-]{4,16}$/.test(this.username)) {
      this.errorMessage = '用户名需为 4-16 位字母、数字、下划线或连字符';
      return false;
    }
    if (this.phone.length > 0 && !/^1[3-9]\d{9}$/.test(this.phone)) {
      this.errorMessage = '请输入正确的手机号';
      return false;
    }
    if (this.introduction.length > 100) {
      this.errorMessage = '个人简介不能超过 100 个字符';
      return false;
    }
    this.errorMessage = '';
    return true;
  }

  private async save(): Promise<void> {
    if (!this.validate()) {
      return;
    }
    this.isLoading = true;
    try {
      const payload: UpdateUserInfoRequest = {
        username: this.username,
        email: this.email,
        phone: this.phone,
        introduction: this.introduction
      };
      const result = await ApiService.updateUserInfo(payload);
      if (result.code === 0) {
        const fresh = await ApiService.getUserInfo();
        if (fresh.code === 0 && fresh.data) {
          await this.globalData.updateUserInfo(fresh.data);
        }
        this.getUIContext().getPromptAction().showToast({ message: '资料已更新', duration: 1500 });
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

  private async pickAvatar(): Promise<void> {
    try {
      const picker = new photoAccessHelper.PhotoViewPicker();
      const options = new photoAccessHelper.PhotoSelectOptions();
      options.MIMEType = photoAccessHelper.PhotoViewMIMETypes.IMAGE_TYPE;
      options.maxSelectNumber = 1;
      const selected = await picker.select(options);
      if (selected.photoUris.length === 0) {
        return;
      }
      const cropped: string = await this.cropToSquare(selected.photoUris[0]);
      if (cropped.length > 0) {
        await this.uploadAvatar(cropped);
      }
    } catch (error) {
      console.error('选择头像失败: ' + JSON.stringify(error));
    }
  }

  private async cropAvatarData(uri: string): Promise<ArrayBuffer> {
    const source: image.ImageSource = image.createImageSource(uri);
    try {
      const pixelMap: image.PixelMap = await source.createPixelMap();
      try {
        const info: image.ImageInfo = await pixelMap.getImageInfo();
        const side: number = Math.min(info.size.width, info.size.height);
        const region: image.Region = {
          x: Math.floor((info.size.width - side) / 2),
          y: Math.floor((info.size.height - side) / 2),
          size: { width: side, height: side }
        };
        await pixelMap.crop(region);
        const packer: image.ImagePacker = image.createImagePacker();
        try {
          const options: image.PackingOption = { format: 'image/jpeg', quality: 90 };
          return await packer.packToData(pixelMap, options);
        } finally {
          await packer.release();
        }
      } finally {
        await pixelMap.release();
      }
    } finally {
      await source.release();
    }
  }

  /** 居中裁剪为正方形并输出 JPEG */
  private async cropToSquare(uri: string): Promise<string> {
    try {
      const data: ArrayBuffer = await this.cropAvatarData(uri);
      const context = AppContext.getContext();
      if (context === null) {
        return '';
      }
      const filePath: string = context.cacheDir + '/avatar_' + Date.now().toString() + '.jpg';
      const file: fs.File = await fs.open(filePath, fs.OpenMode.READ_WRITE | fs.OpenMode.CREATE);
      try {
        await fs.write(file.fd, data);
      } finally {
        await fs.close(file);
      }
      return 'file://' + filePath;
    } catch (error) {
      console.error('裁剪头像失败: ' + JSON.stringify(error));
      return '';
    }
  }

  private async uploadAvatar(fileUri: string): Promise<void> {
    this.isLoading = true;
    try {
      const context = AppContext.getContext();
      if (context === null) {
        return;
      }
      const token: string = this.globalData.getToken();
      const headers: Record<string, string> = {
        // 与服务端一致：上传头像同样发送裸 token
        'Authorization': token
      };
      const config: request.UploadConfig = {
        url: HttpUtil.getBaseUrl() + '/user/updateUserAvatar',
        header: headers,
        method: 'POST',
        files: [{ filename: 'avatar.jpg', name: 'avatar', uri: fileUri, type: 'image/jpeg' }],
        data: []
      };
      const task = await request.uploadFile(context, config);
      task.on('complete', () => {
        this.refreshUser();
      });
      task.on('fail', () => {
        this.isLoading = false;
        this.errorMessage = '头像上传失败，请稍后重试';
      });
    } catch (error) {
      console.error('上传头像失败: ' + JSON.stringify(error));
      this.errorMessage = '头像上传失败，请稍后重试';
      this.isLoading = false;
    }
  }

  private async refreshUser(): Promise<void> {
    try {
      const result = await ApiService.getUserInfo();
      if (result.code === 0 && result.data) {
        await this.globalData.updateUserInfo(result.data);
        this.avatar = SafeUtil.text(result.data.userAvatar);
      }
    } catch (error) {
      console.error('刷新用户信息失败: ' + JSON.stringify(error));
    } finally {
      this.isLoading = false;
    }
  }

  private confirmDelete(): void {
    this.getUIContext().showAlertDialog({
      title: '注销账号',
      message: '注销后账号数据将被清除且无法恢复，确定继续吗？',
      autoCancel: true,
      alignment: DialogAlignment.Center,
      primaryButton: { value: '取消', action: () => {} },
      secondaryButton: {
        value: '确认注销',
        fontColor: ThemeUtil.getColor('error'),
        action: () => this.deleteAccount()
      }
    });
  }

  private async deleteAccount(): Promise<void> {
    try {
      const result = await ApiService.deleteAccount();
      if (result.code === 0) {
        await this.globalData.clearLoginStatus();
        NavUtil.replace('pages/MainTabs/MainTabs');
      } else {
        this.errorMessage = result.message;
      }
    } catch (error) {
      this.errorMessage = (error as Error).message;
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
      NavBar({ title: '编辑资料' })

      Scroll() {
        Column() {
          Column() {
            Stack() {
              Image(SafeUtil.image(this.avatar, $r('app.media.default_avatar')))
                .width(88)
                .height(88)
                .borderRadius(ThemeUtil.getBorderRadius('full'))
                .objectFit(ImageFit.Cover)
                .backgroundColor(ThemeUtil.getColor('surfaceVariant'))
              Column() {
                Image($r('app.media.add'))
                  .width(16)
                  .height(16)
              }
              .width(28)
              .height(28)
              .borderRadius(ThemeUtil.getBorderRadius('full'))
              .backgroundColor(ThemeUtil.getColor('primary'))
              .justifyContent(FlexAlign.Center)
              .align(Alignment.BottomEnd)
              .offset({ x: -2, y: -2 })
            }
            .width(92)
            .height(92)

            Text('点击更换头像')
              .fontSize(ThemeUtil.getFontSize('xs'))
              .fontColor(ThemeUtil.getColor('primary'))
              .margin({ top: ThemeUtil.getSpacing('sm') })
          }
          .width('100%')
          .padding({ top: ThemeUtil.getSpacing('lg'), bottom: ThemeUtil.getSpacing('lg') })
          .onClick(() => this.pickAvatar())
          .clickEffect({ level: ClickEffectLevel.LIGHT })

          Column() {
            this.input('用户名', '4-16 位字母、数字、_ 或 -', this.username, InputType.Normal, (value: string) => {
              this.username = value;
              this.errorMessage = '';
            })
            this.input('邮箱', '邮箱地址', this.email, InputType.Email, (value: string) => {
              this.email = value;
              this.errorMessage = '';
            })
            this.input('手机号', '选填', this.phone, InputType.PhoneNumber, (value: string) => {
              this.phone = value;
              this.errorMessage = '';
            })

            Text('个人简介')
              .fontSize(ThemeUtil.getFontSize('xs'))
              .fontColor(ThemeUtil.getColor('textSecondary'))
              .width('100%')
              .margin({ bottom: 6 })
            TextArea({ placeholder: '介绍一下你自己（100 字以内）', text: this.introduction })
              .width('100%')
              .height(100)
              .fontSize(ThemeUtil.getFontSize('sm'))
              .backgroundColor(ThemeUtil.getColor('surface'))
              .borderRadius(ThemeUtil.getBorderRadius('md'))
              .onChange((value: string) => {
                this.introduction = value;
                this.errorMessage = '';
              })
            Text(this.introduction.length.toString() + '/100')
              .fontSize(ThemeUtil.getFontSize('xs'))
              .fontColor(this.introduction.length > 100 ? ThemeUtil.getColor('error') : ThemeUtil.getColor('textHint'))
              .width('100%')
              .textAlign(TextAlign.End)
              .margin({ top: 4 })

            if (this.errorMessage.length > 0) {
              Text(this.errorMessage)
                .fontSize(ThemeUtil.getFontSize('xs'))
                .fontColor(ThemeUtil.getColor('error'))
                .width('100%')
                .margin({ top: ThemeUtil.getSpacing('sm') })
            }
          }
          .width('100%')
          .padding(ThemeUtil.getSpacing('md'))
          .backgroundColor(ThemeUtil.getColor('surfaceVariant'))
          .borderRadius(ThemeUtil.getBorderRadius('lg'))

          Button(this.isLoading ? '保存中' : '保存')
            .width('100%')
            .height(50)
            .fontSize(ThemeUtil.getFontSize('md'))
            .fontColor(ThemeUtil.getColor('onPrimary'))
            .backgroundColor(ThemeUtil.getColor('primary'))
            .borderRadius(ThemeUtil.getBorderRadius('full'))
            .enabled(!this.isLoading)
            .onClick(() => this.save())
            .margin({ top: ThemeUtil.getSpacing('lg') })

          Button('注销账号')
            .width('100%')
            .height(48)
            .fontSize(ThemeUtil.getFontSize('sm'))
            .fontColor(ThemeUtil.getColor('error'))
            .backgroundColor(Color.Transparent)
            .borderWidth(1)
            .borderColor(ThemeUtil.hexToRgba(ThemeUtil.getColor('error'), 0.4))
            .borderRadius(ThemeUtil.getBorderRadius('full'))
            .onClick(() => this.confirmDelete())
            .margin({ top: ThemeUtil.getSpacing('md'), bottom: ThemeUtil.getSpacing('xl') })
        }
        .width('100%')
        .padding({ left: ThemeUtil.getSpacing('md'), right: ThemeUtil.getSpacing('md') })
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
