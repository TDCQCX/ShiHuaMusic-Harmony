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
   * 先完成本地配置/会话恢复，再加载首页，避免首次进入数据为空
   */
  private async initApp(windowStage: window.WindowStage): Promise<void> {
    try {
      const mainWindow = windowStage.getMainWindowSync();
      AppContext.setUIContext(mainWindow.getUIContext());
      // 主题偏好需要在首屏渲染前就绪，否则会先闪烁一次默认配色
      ThemeUtil.setSystemDark(this.context.config.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK);
      await ThemeUtil.init();
      await GlobalDataManager.getInstance().initialize();
      await AudioManager.getInstance().restore();
    } catch (error) {
      hilog.error(DOMAIN, TAG, 'App init failed: %{public}s', JSON.stringify(error));
    }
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
