/**
 * 我的
 *
 * 结构：用户信息卡 + 内容入口（最近播放 / 我的歌单 / 我的喜欢）
 *      + 偏好设置（主题 / 服务器）+ 意见反馈 + 退出登录
 */
import { ThemeUtil, ThemeType, Layout, Motion } from '../../utils/ThemeUtil';
import { SafeUtil } from '../../utils/SafeUtil';
import { NavUtil } from '../../utils/NavUtil';
import { ApiService } from '../../api/ApiService';
import { GlobalDataManager } from '../../utils/GlobalDataManager';
import { HttpUtil } from '../../utils/HttpUtil';
import { UserInfo, UserStats } from '../../types/common';
import { TabManager } from '../../utils/TabManager';

/** 主题模式选项 */
interface ThemeOption {
  label: string;
  desc: string;
  value: ThemeType;
}

@Component
export struct UserPage {
  /** 订阅全局主题版本：切换主题后本页配色需同步刷新 */
  @StorageLink('themeVersion') themeVersion: number = 0;
  @State isLoggedIn: boolean = false;
  @State userInfo: UserInfo | null = null;
  /** 我的统计（契约 §3.8）；未登录或失败时为 null */
  @State stats: UserStats | null = null;
  @State showThemeDialog: boolean = false;
  @State showServerDialog: boolean = false;
  @State currentTheme: ThemeType = ThemeType.AUTO;
  /** 自绘弹窗进出场：false=收起，true=展开 */
  @State dialogShown: boolean = false;

  // 服务器配置表单
  @State serverUrl: string = '';
  @State imageUrl: string = '';
  @State serverError: string = '';

  private globalData: GlobalDataManager = GlobalDataManager.getInstance();

  private themeOptions: ThemeOption[] = [
    { label: '跟随系统', desc: '随系统深浅色自动切换', value: ThemeType.AUTO },
    { label: '浅色', desc: '始终使用浅色主题', value: ThemeType.LIGHT },
    { label: '深色', desc: '始终使用深色主题', value: ThemeType.DARK }
  ];

  private tabListener: (index: number) => void = (index: number) => {
    if (index === 2) {
      this.refreshUser();
    }
  };

  /** 无网横幅「重试」：只响应本 Tab（索引 2）的请求 */
  private reloadListener: (index: number) => void = (index: number) => {
    if (index === 2) {
      this.refreshUser();
    }
  };

  aboutToAppear(): void {
    TabManager.onTabChange(this.tabListener);
    TabManager.onReloadRequest(this.reloadListener);
    this.currentTheme = ThemeUtil.getCurrentTheme();
    this.refreshUser();
  }

  aboutToDisappear(): void {
    this.clearDialogTimer();
    TabManager.offTabChange(this.tabListener);
    TabManager.offReloadRequest(this.reloadListener);
  }

  private async refreshUser(): Promise<void> {
    this.isLoggedIn = this.globalData.getIsLoggedIn();
    this.userInfo = this.globalData.getUserInfo();
    if (this.isLoggedIn) {
      const valid: boolean = await this.globalData.checkLoginStatus();
      this.isLoggedIn = valid;
      this.userInfo = this.globalData.getUserInfo();
      if (valid) {
        this.loadStats();
      }
    }
  }

  /**
   * 我的统计（契约 §3.8 的 /user/getUserStats）。
   * 用于在用户卡上显示「收藏 / 评论 / 播放」三个数字，点进听歌统计页。
   * 失败静默 —— 统计是增强信息，拿不到就不显示，不影响主流程。
   */
  private async loadStats(): Promise<void> {
    try {
      const result = await ApiService.getUserStats();
      if (result.code === 0 && result.data) {
        this.stats = result.data;
      }
    } catch (error) {
      console.warn('加载我的统计失败: ' + JSON.stringify(error));
    }
  }

  private requireLogin(action: () => void): void {
    if (!this.globalData.getIsLoggedIn()) {
      NavUtil.push('pages/Login/LoginPage');
      return;
    }
    action();
  }

  private avatarSource(): string | Resource {
    const user: UserInfo | null = this.userInfo;
    if (this.isLoggedIn && user !== null) {
      return SafeUtil.image(user.userAvatar, $r('app.media.default_avatar'));
    }
    return $r('app.media.default_avatar');
  }

  private dialogTimer: number = -1;

  /**
   * 自绘弹窗入场：先以收起态挂载，下一帧再触发动画，
   * 否则首帧就已是终态，看不到过渡。
   */
  private scheduleDialogEnter(): void {
    this.clearDialogTimer();
    this.dialogTimer = setTimeout(() => {
      this.dialogTimer = -1;
      this.getUIContext().animateTo({ duration: Motion.NORMAL, curve: Curve.EaseOut }, () => {
        this.dialogShown = true;
      });
    }, 16);
  }

  private openThemeDialog(): void {
    this.dialogShown = false;
    this.showThemeDialog = true;
    this.scheduleDialogEnter();
  }

  /** 关闭自绘弹窗：先退场，再卸载节点 */
  private closeThemeDialog(): void {
    this.getUIContext().animateTo({ duration: Motion.FAST, curve: Curve.EaseIn }, () => {
      this.dialogShown = false;
    });
    this.clearDialogTimer();
    this.dialogTimer = setTimeout(() => {
      this.dialogTimer = -1;
      this.showThemeDialog = false;
    }, Motion.FAST);
  }

  private closeServerDialog(): void {
    this.getUIContext().animateTo({ duration: Motion.FAST, curve: Curve.EaseIn }, () => {
      this.dialogShown = false;
    });
    this.clearDialogTimer();
    this.dialogTimer = setTimeout(() => {
      this.dialogTimer = -1;
      this.showServerDialog = false;
    }, Motion.FAST);
  }

  private clearDialogTimer(): void {
    if (this.dialogTimer !== -1) {
      clearTimeout(this.dialogTimer);
      this.dialogTimer = -1;
    }
  }

  /** 选中主题：先播放退场，再落盘并关闭节点 */
  private selectTheme(theme: ThemeType): void {
    this.getUIContext().animateTo({ duration: Motion.FAST, curve: Curve.EaseIn }, () => {
      this.dialogShown = false;
    });
    this.clearDialogTimer();
    this.dialogTimer = setTimeout(() => {
      this.dialogTimer = -1;
      this.applyTheme(theme);
    }, Motion.FAST);
  }

  private async applyTheme(theme: ThemeType): Promise<void> {
    this.showThemeDialog = false;
    this.currentTheme = theme;
    await ThemeUtil.setTheme(theme);
  }

  private currentThemeLabel(): string {
    const option = this.themeOptions.find((item: ThemeOption) => item.value === this.currentTheme);
    return option ? option.label : '跟随系统';
  }

  private openServerDialog(): void {
    this.serverUrl = HttpUtil.getBaseUrl();
    this.imageUrl = HttpUtil.getImageBaseUrl();
    this.serverError = '';
    this.dialogShown = false;
    this.showServerDialog = true;
    this.scheduleDialogEnter();
  }

  private async saveServer(): Promise<void> {
    const base: string = this.serverUrl.trim();
    const image: string = this.imageUrl.trim();
    if (!base.startsWith('http://') && !base.startsWith('https://')) {
      this.serverError = '接口地址需以 http:// 或 https:// 开头';
      return;
    }
    if (image.length > 0 && !image.startsWith('http://') && !image.startsWith('https://')) {
      this.serverError = '资源地址需以 http:// 或 https:// 开头';
      return;
    }
    await HttpUtil.saveServerConfig(base, image.length > 0 ? image : base);
    this.closeServerDialog();
    try {
      this.getUIContext().getPromptAction().showToast({ message: '服务器地址已更新', duration: 1600 });
    } catch (error) {
      console.warn('提示弹窗失败: ' + JSON.stringify(error));
    }
  }

  private confirmLogout(): void {
    this.getUIContext().showAlertDialog({
      title: '退出登录',
      message: '确定要退出当前账号吗？',
      autoCancel: true,
      alignment: DialogAlignment.Center,
      primaryButton: { value: '取消', action: () => {} },
      secondaryButton: {
        value: '退出',
        fontColor: ThemeUtil.getColor('error'),
        action: () => this.doLogout()
      }
    });
  }

  private async doLogout(): Promise<void> {
    try {
      await ApiService.logout();
    } catch (error) {
      console.warn('退出接口调用失败，继续清理本地状态');
    }
    await this.globalData.clearLoginStatus();
    this.isLoggedIn = false;
    this.userInfo = null;
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      // 隐藏节点：建立对主题版本的依赖，切换主题后本页配色立即刷新
      Text(this.themeVersion.toString())
        .fontSize(0)
        .width(0)
        .height(0)

      Scroll() {
        Column() {
          this.buildUserCard()
          this.buildGroup('我的音乐')
          this.buildGroup('设置与帮助')
          if (this.isLoggedIn) {
            this.buildLogoutButton()
          }
        }
        .width('100%')
        .padding({
          left: ThemeUtil.getSpacing('md'),
          right: ThemeUtil.getSpacing('md'),
          top: ThemeUtil.getSpacing('sm'),
          bottom: Layout.LIST_BOTTOM_INSET
        })
      }
      .scrollBar(BarState.Off)
      .align(Alignment.Top)
      .width('100%')
      .height('100%')

      if (this.showThemeDialog) {
        this.buildThemeDialog()
      }
      if (this.showServerDialog) {
        this.buildServerDialog()
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(ThemeUtil.getColor('background'))
  }

  @Builder
  private buildUserCard() {
    Row() {
      Image(this.avatarSource())
        .width(62)
        .height(62)
        .borderRadius(ThemeUtil.getBorderRadius('full'))
        .objectFit(ImageFit.Cover)
        .backgroundColor(ThemeUtil.getColor('surfaceVariant'))

      Column() {
        if (this.isLoggedIn && this.userInfo !== null) {
          Text(this.userInfo.username)
            .fontSize(ThemeUtil.getFontSize('lg'))
            .fontWeight(FontWeight.Bold)
            .fontColor(ThemeUtil.getColor('textPrimary'))
          Text(SafeUtil.hasText(this.userInfo.introduction)
            ? SafeUtil.text(this.userInfo.introduction) : SafeUtil.text(this.userInfo.email))
            .fontSize(ThemeUtil.getFontSize('xs'))
            .fontColor(ThemeUtil.getColor('textHint'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .margin({ top: 4 })
        } else {
          Text('未登录')
            .fontSize(ThemeUtil.getFontSize('lg'))
            .fontWeight(FontWeight.Bold)
            .fontColor(ThemeUtil.getColor('textPrimary'))
          Text('登录后可同步收藏与播放记录')
            .fontSize(ThemeUtil.getFontSize('xs'))
            .fontColor(ThemeUtil.getColor('textHint'))
            .margin({ top: 4 })
        }
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
      .margin({ left: ThemeUtil.getSpacing('md') })

      if (this.isLoggedIn) {
        Image($r('app.media.arrow_right'))
          .width(18)
          .height(18)
          .opacity(0.5)
      } else {
        Button('登录')
          .height(34)
          .fontSize(ThemeUtil.getFontSize('sm'))
          .fontColor(ThemeUtil.getColor('onPrimary'))
          .backgroundColor(ThemeUtil.getColor('primary'))
          .borderRadius(ThemeUtil.getBorderRadius('full'))
          .padding({ left: ThemeUtil.getSpacing('lg'), right: ThemeUtil.getSpacing('lg') })
      }
    }
    .width('100%')
    .padding(ThemeUtil.getSpacing('lg'))
    .backgroundColor(ThemeUtil.getColor('surface'))
    .borderRadius(ThemeUtil.getBorderRadius('lg'))
    .shadow(ThemeUtil.elevation(1))
    .onClick(() => {
      if (this.isLoggedIn) {
        NavUtil.push('pages/User/UserEditPage');
      } else {
        NavUtil.push('pages/Login/LoginPage');
      }
    })
    .clickEffect({ level: ClickEffectLevel.LIGHT })

    // 我的统计（契约 §3.8 getUserStats）：点一下进听歌统计页
    if (this.isLoggedIn && this.stats !== null) {
      Row() {
        this.statCell(this.stats.favoriteCount, '收藏')
        this.statCell(this.stats.commentCount, '评论')
        this.statCell(this.stats.totalPlayCount, '播放')
      }
      .width('100%')
      .padding({ top: ThemeUtil.getSpacing('md'), bottom: ThemeUtil.getSpacing('sm') })
      .backgroundColor(ThemeUtil.getColor('surface'))
      .borderRadius(ThemeUtil.getBorderRadius('lg'))
      .shadow(ThemeUtil.elevation(1))
      .margin({ top: ThemeUtil.getSpacing('sm') })
      .onClick(() => NavUtil.push('pages/ListenStats/ListenStatsPage'))
      .clickEffect({ level: ClickEffectLevel.LIGHT })
    }
  }

  /** 统计单元格：数值 + 标签 */
  @Builder
  private statCell(value: number, label: string) {
    Column() {
      Text(value.toString())
        .fontSize(ThemeUtil.getFontSize('lg'))
        .fontWeight(FontWeight.Bold)
        .fontColor(ThemeUtil.getColor('primary'))
      Text(label)
        .fontSize(ThemeUtil.getFontSize('xs'))
        .fontColor(ThemeUtil.getColor('textHint'))
        .margin({ top: 4 })
    }
    .layoutWeight(1)
    .justifyContent(FlexAlign.Center)
  }

  @Builder
  private buildGroup(title: string) {
    Column() {
      Text(title)
        .fontSize(ThemeUtil.getFontSize('xs'))
        .fontColor(ThemeUtil.getColor('textHint'))
        .width('100%')
        .padding({ left: 4, bottom: ThemeUtil.getSpacing('sm') })

      Column() {
        if (title === '我的音乐') {
          this.menuEntry($r('app.media.history'), '最近播放', () => this.requireLogin(() => NavUtil.push('pages/RecentPlay/RecentPlayPage')))
          this.divider()
          this.menuEntry($r('app.media.sequence_play'), '听歌统计', () => this.requireLogin(() => NavUtil.push('pages/ListenStats/ListenStatsPage')))
          this.divider()
          this.menuEntry($r('app.media.playlist'), '我的歌单', () => this.requireLogin(() => NavUtil.push('pages/MyPlaylists/MyPlaylistsPage')))
          this.divider()
          this.menuEntry($r('app.media.like'), '我的喜欢', () => this.requireLogin(() => NavUtil.push('pages/MyFavorites/MyFavoritesPage')))
          this.divider()
          this.menuEntry($r('app.media.download'), '我的下载', () => NavUtil.push('pages/Download/DownloadPage'))
          this.divider()
          this.menuEntry($r('app.media.comment'), '我的评论', () => this.requireLogin(() => NavUtil.push('pages/MyComments/MyCommentsPage')))
        } else {
          this.menuEntry($r('app.media.eye_open'), '主题设置', () => this.openThemeDialog(), this.currentThemeLabel())
          this.divider()
          this.menuEntry($r('app.media.download'), '服务器设置', () => this.openServerDialog(), HttpUtil.getBaseUrl().replace('http://', ''))
          this.divider()
          this.menuEntry($r('app.media.comment'), '意见反馈', () => NavUtil.push('pages/User/FeedbackPage'))
          this.divider()
          this.menuEntry($r('app.media.lock'), '修改密码', () => this.requireLogin(() => NavUtil.push('pages/User/ChangePasswordPage')))
          this.divider()
          this.menuEntry($r('app.media.lock'), '找回密码', () => NavUtil.push('pages/User/ResetPasswordPage'))
        }
      }
      .width('100%')
      .backgroundColor(ThemeUtil.getColor('surface'))
      .borderRadius(ThemeUtil.getBorderRadius('lg'))
      .clip(true)
      .shadow(ThemeUtil.elevation(1))
    }
    .width('100%')
    .margin({ top: ThemeUtil.getSpacing('lg') })
  }

  @Builder
  private menuEntry(icon: Resource, label: string, onTap: () => void, trailing: string = '') {
    Row() {
      Image(icon)
        .width(21)
        .height(21)
        .opacity(0.85)
      Text(label)
        .fontSize(ThemeUtil.getFontSize('md'))
        .fontColor(ThemeUtil.getColor('textPrimary'))
        .layoutWeight(1)
        .margin({ left: ThemeUtil.getSpacing('md') })
      if (trailing.length > 0) {
        Text(trailing)
          .fontSize(ThemeUtil.getFontSize('xs'))
          .fontColor(ThemeUtil.getColor('textHint'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .constraintSize({ maxWidth: 150 })
          .margin({ right: 4 })
      }
      Image($r('app.media.arrow_right'))
        .width(16)
        .height(16)
        .opacity(0.45)
    }
    .width('100%')
    .height(56)
    .padding({ left: ThemeUtil.getSpacing('md'), right: ThemeUtil.getSpacing('md') })
    .onClick(() => onTap())
    .clickEffect({ level: ClickEffectLevel.LIGHT })
  }

  @Builder
  private divider() {
    Divider()
      .strokeWidth(1)
      .color(ThemeUtil.getColor('divider'))
      .margin({ left: 52 })
  }

  @Builder
  private buildLogoutButton() {
    Button('退出登录')
      .width('100%')
      .height(48)
      .fontSize(ThemeUtil.getFontSize('md'))
      .fontColor(ThemeUtil.getColor('error'))
      .backgroundColor(ThemeUtil.getColor('surface'))
      .borderRadius(ThemeUtil.getBorderRadius('lg'))
      .margin({ top: ThemeUtil.getSpacing('xl') })
      .onClick(() => this.confirmLogout())
  }

  @Builder
  private buildThemeDialog() {
    Column() {
      Column() {
        Text('主题设置')
          .fontSize(ThemeUtil.getFontSize('lg'))
          .fontWeight(FontWeight.Bold)
          .fontColor(ThemeUtil.getColor('textPrimary'))
          .margin({ top: ThemeUtil.getSpacing('lg'), bottom: ThemeUtil.getSpacing('md') })

        ForEach(this.themeOptions, (option: ThemeOption) => {
          Row() {
            Column() {
              Text(option.label)
                .fontSize(ThemeUtil.getFontSize('md'))
                .fontColor(ThemeUtil.getColor('textPrimary'))
              Text(option.desc)
                .fontSize(ThemeUtil.getFontSize('xs'))
                .fontColor(ThemeUtil.getColor('textHint'))
                .margin({ top: 2 })
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)

            if (this.currentTheme === option.value) {
              Text('✓')
                .fontSize(20)
                .fontWeight(FontWeight.Bold)
                .fontColor(ThemeUtil.getColor('primary'))
            }
          }
          .width('100%')
          .padding(ThemeUtil.getSpacing('md'))
          .backgroundColor(this.currentTheme === option.value
            ? ThemeUtil.hexToRgba(ThemeUtil.getColor('primary'), 0.10)
            : ThemeUtil.getColor('surfaceVariant'))
          .borderRadius(ThemeUtil.getBorderRadius('md'))
          .margin({ bottom: ThemeUtil.getSpacing('sm') })
          .onClick(() => this.selectTheme(option.value))
        }, (option: ThemeOption) => option.value)

        Text('取消')
          .fontSize(ThemeUtil.getFontSize('sm'))
          .fontColor(ThemeUtil.getColor('textHint'))
          .padding(ThemeUtil.getSpacing('sm'))
          .margin({ bottom: ThemeUtil.getSpacing('md') })
          .onClick(() => this.closeThemeDialog())
      }
      .width('86%')
      .padding({ left: ThemeUtil.getSpacing('md'), right: ThemeUtil.getSpacing('md') })
      .backgroundColor(ThemeUtil.getColor('surface'))
      .borderRadius(ThemeUtil.getBorderRadius('xl'))
      .shadow(ThemeUtil.elevation(3))
      .alignItems(HorizontalAlign.Center)
      .scale({ x: this.dialogShown ? 1 : 0.92, y: this.dialogShown ? 1 : 0.92 })
      .translate({ y: this.dialogShown ? 0 : 16 })
      .animation({ duration: Motion.NORMAL, curve: Curve.EaseOut })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(ThemeUtil.getColor('overlay'))
    .opacity(this.dialogShown ? 1 : 0)
    .justifyContent(FlexAlign.Center)
    .animation({ duration: Motion.FAST, curve: Curve.EaseOut })
    .onClick(() => this.closeThemeDialog())
  }

  @Builder
  private buildServerDialog() {
    Column() {
      Column() {
        Text('服务器设置')
          .fontSize(ThemeUtil.getFontSize('lg'))
          .fontWeight(FontWeight.Bold)
          .fontColor(ThemeUtil.getColor('textPrimary'))
          .margin({ top: ThemeUtil.getSpacing('lg'), bottom: 4 })
        Text('指向 music-server 所在的内网地址')
          .fontSize(ThemeUtil.getFontSize('xs'))
          .fontColor(ThemeUtil.getColor('textHint'))
          .margin({ bottom: ThemeUtil.getSpacing('lg') })

        this.inputField('接口地址', '如 http://192.168.31.83:8080', this.serverUrl, (value: string) => {
          this.serverUrl = value;
          this.serverError = '';
        })
        this.inputField('资源地址', '如 http://192.168.31.83:9000', this.imageUrl, (value: string) => {
          this.imageUrl = value;
          this.serverError = '';
        })

        if (this.serverError.length > 0) {
          Text(this.serverError)
            .fontSize(ThemeUtil.getFontSize('xs'))
            .fontColor(ThemeUtil.getColor('error'))
            .width('100%')
            .margin({ bottom: ThemeUtil.getSpacing('sm') })
        }

        Row({ space: ThemeUtil.getSpacing('md') }) {
          Button('取消')
            .layoutWeight(1)
            .height(44)
            .fontSize(ThemeUtil.getFontSize('sm'))
            .fontColor(ThemeUtil.getColor('textSecondary'))
            .backgroundColor(ThemeUtil.getColor('surfaceVariant'))
            .borderRadius(ThemeUtil.getBorderRadius('full'))
            .onClick(() => this.closeServerDialog())
          Button('保存')
            .layoutWeight(1)
            .height(44)
            .fontSize(ThemeUtil.getFontSize('sm'))
            .fontColor(ThemeUtil.getColor('onPrimary'))
            .backgroundColor(ThemeUtil.getColor('primary'))
            .borderRadius(ThemeUtil.getBorderRadius('full'))
            .onClick(() => this.saveServer())
        }
        .width('100%')
        .margin({ top: ThemeUtil.getSpacing('sm'), bottom: ThemeUtil.getSpacing('lg') })
      }
      .width('88%')
      .padding({ left: ThemeUtil.getSpacing('md'), right: ThemeUtil.getSpacing('md') })
      .backgroundColor(ThemeUtil.getColor('surface'))
      .borderRadius(ThemeUtil.getBorderRadius('xl'))
      .shadow(ThemeUtil.elevation(3))
      .alignItems(HorizontalAlign.Center)
      .scale({ x: this.dialogShown ? 1 : 0.92, y: this.dialogShown ? 1 : 0.92 })
      .translate({ y: this.dialogShown ? 0 : 16 })
      .animation({ duration: Motion.NORMAL, curve: Curve.EaseOut })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(ThemeUtil.getColor('overlay'))
    .opacity(this.dialogShown ? 1 : 0)
    .justifyContent(FlexAlign.Center)
    .animation({ duration: Motion.FAST, curve: Curve.EaseOut })
    .onClick(() => this.closeServerDialog())
  }

  @Builder
  private inputField(label: string, placeholder: string, value: string, onChange: (value: string) => void) {
    Column() {
      Text(label)
        .fontSize(ThemeUtil.getFontSize('xs'))
        .fontColor(ThemeUtil.getColor('textSecondary'))
        .width('100%')
        .margin({ bottom: 6 })
      TextInput({ placeholder: placeholder, text: value })
        .width('100%')
        .height(44)
        .fontSize(ThemeUtil.getFontSize('sm'))
        .backgroundColor(ThemeUtil.getColor('surfaceVariant'))
        .borderRadius(ThemeUtil.getBorderRadius('md'))
        .onChange((inputValue: string) => onChange(inputValue))
    }
    .width('100%')
    .margin({ bottom: ThemeUtil.getSpacing('md') })
  }
}
