import { ThemeUtil } from '../utils/ThemeUtil';
import { AbilityConstant, Configuration, ConfigurationConstant, UIAbility, Want } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { window } from '@kit.ArkUI';
import { GlobalDataManager } from '../utils/GlobalDataManager';
import { AppContext } from '../utils/AppContext';
import { AudioManager } from '../utils/AudioManager';
import { AudioDeviceWatcher } from '../utils/AudioDeviceWatcher';
import { NetworkWatcher } from '../utils/NetworkWatcher';

const DOMAIN: number = 0x0000;
const TAG: string = 'ShiHuaMusic';

export default class EntryAbility extends UIAbility {
  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    AppContext.init(this.context);
    try {
      this.context.getApplicationContext().setColorMode(ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET);
    } catch (err) {
      hilog.error(DOMAIN, TAG, 'Failed to set colorMode: %{public}s', JSON.stringify(err));
    }
    hilog.info(DOMAIN, TAG, 'Ability onCreate');
  }

  onConfigurationUpdate(newConfig: Configuration): void {
    const isDark: boolean = newConfig.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
    ThemeUtil.setSystemDark(isDark);
    hilog.info(DOMAIN, TAG, 'Configuration updated, darkMode: %{public}s', isDark.toString());
  }

  onDestroy(): void {
    // 解绑音频设备与网络监听（与 start() 成对，避免注册泄漏）
    AudioDeviceWatcher.getInstance().stop();
    NetworkWatcher.getInstance().stop();
    // 释放 AVPlayer 与媒体会话，避免进程退出后仍占用音频焦点
    AudioManager.getInstance().release().then(() => {
      hilog.info(DOMAIN, TAG, 'Audio resources released');
    }).catch((err: Object) => {
      hilog.error(DOMAIN, TAG, 'Release audio failed: %{public}s', JSON.stringify(err));
    });
    hilog.info(DOMAIN, TAG, 'Ability onDestroy');
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    this.initApp(windowStage);
  }

  /**
   * 加载首屏。
   *
   * ⚠ **窗口获取与应用初始化必须分开**（2026-10-05 白屏事故的教训）：
   * `windowStage.getMainWindowSync()` 在窗口尚未就绪时会抛 `{code:1300002}`。
   * 此前两者写在同一个 try 里，异常一抛就连带**跳过了
   * AppContext.setUIContext / ThemeUtil.init / GlobalDataManager.initialize /
   * AudioManager.restore** —— 首屏虽然加载成功，但 UIContext 始终是 null，
   * 启动页跳转时 `NavUtil` 拿不到 router，页面淡出后白屏。
   *
   * 现在：
   * - 窗口获取单独 try，失败只记日志、不影响后续初始化；
   * - 应用初始化单独 try，任何一步失败都不阻断首屏加载；
   * - 拿不到 UIContext 也没关系，首屏页面会用 `this.getUIContext()` 自行补注入。
   */
  private async initApp(windowStage: window.WindowStage): Promise<void> {
    // ① 首选：从 windowStage 取窗口与 UIContext（失败不阻断）
    try {
      const mainWindow = windowStage.getMainWindowSync();
      AppContext.setUIContext(mainWindow.getUIContext());
    } catch (error) {
      // 常见于启动早期窗口未就绪（1300002）；首屏页面会自行补注入，这里只记日志
      hilog.warn(DOMAIN, TAG, 'getMainWindowSync failed, UIContext will be set by first page: %{public}s',
        JSON.stringify(error));
    }

    // ② 主题与会话恢复：失败只记日志，绝不阻断加载首屏
    try {
      ThemeUtil.setSystemDark(this.context.config.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK);
      await ThemeUtil.init();
      await GlobalDataManager.getInstance().initialize();
      await AudioManager.getInstance().restore();
    } catch (error) {
      hilog.error(DOMAIN, TAG, 'App init failed (UI will still load): %{public}s', JSON.stringify(error));
    }

    // ③ 无论上面结果如何都要加载首屏
    windowStage.loadContent('pages/Splash/SplashPage', (err) => {
      if (err.code) {
        hilog.error(DOMAIN, TAG, 'Failed to load content: %{public}s', JSON.stringify(err));
        return;
      }
      hilog.info(DOMAIN, TAG, 'Succeeded in loading content.');
    });
  }

  onWindowStageDestroy(): void {
    hilog.info(DOMAIN, TAG, 'Ability onWindowStageDestroy');
  }

  onForeground(): void {
    hilog.info(DOMAIN, TAG, 'Ability onForeground');
  }

  onBackground(): void {
    hilog.info(DOMAIN, TAG, 'Ability onBackground');
  }
}
