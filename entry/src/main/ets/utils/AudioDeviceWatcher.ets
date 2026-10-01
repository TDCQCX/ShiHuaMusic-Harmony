/**
 * 音频输出设备监听（耳机插入 / 拔出）
 *
 * 为什么需要：有线/蓝牙耳机拔出后，音频会立刻从外放出声 —— 这是公共场合
 * 最尴尬的场景。行业标准行为是「拔出即暂停」。
 *
 * 用哪个 API：`audioManager.getRoutingManager().on('deviceChange', DeviceFlag, cb)`
 * （`@ohos.multimedia.audio` 的 AudioRoutingManager，API 9 起提供，API 12 起跨平台）。
 * 注意区分：`audioRenderer.on('audioInterrupt')` 是**音频焦点**变化，
 * 与设备插拔是两回事，不要拿它做耳机检测。
 *
 * 实测依据（本机 SDK 声明文件 openharmony/ets/api/@ohos.multimedia.audio.d.ts）：
 *   - AudioRoutingManager.on(type: 'deviceChange', deviceFlag: DeviceFlag, callback: Callback<DeviceChangeAction>): void
 *   - AudioRoutingManager.off(type: 'deviceChange', callback?: Callback<DeviceChangeAction>): void
 *   - DeviceChangeAction = { type: DeviceChangeType, deviceDescriptors: AudioDeviceDescriptors }
 *   - DeviceChangeType.CONNECT = 0 / DISCONNECT = 1
 *   - DeviceType.WIRED_HEADSET = 3 / WIRED_HEADPHONES = 4 / BLUETOOTH_SCO = 7 /
 *     BLUETOOTH_A2DP = 8 / USB_HEADSET = 22
 * ⚠ 上述签名来自静态核对，**尚未真机验证**（本机无鸿蒙设备）。所有调用都做了
 *   try/catch 降级：接口不可用时只记日志，不影响播放。
 *
 * 行为设计（对齐增量计划 §3.1）：
 *   - 插入私人听音设备：轻提示，**不自动播放**（用户可能在公共场合）
 *   - 拔出：**立即暂停** + 提示
 *   - 设备类型无法判断：只做「拔出即暂停」的保守处理
 */
import { audio } from '@kit.AudioKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { AudioManager } from './AudioManager';
import { AppContext } from './AppContext';

/** 视为「私人听音设备」的输出设备类型：这些设备拔出后外放会出声 */
function isPrivateListeningDevice(deviceType: audio.DeviceType): boolean {
  return deviceType === audio.DeviceType.WIRED_HEADSET ||
    deviceType === audio.DeviceType.WIRED_HEADPHONES ||
    deviceType === audio.DeviceType.USB_HEADSET ||
    deviceType === audio.DeviceType.BLUETOOTH_A2DP ||
    deviceType === audio.DeviceType.BLUETOOTH_SCO;
}

/** 蓝牙设备与有线设备的提示文案分开，便于用户判断是哪条链路断了 */
function isWirelessDevice(deviceType: audio.DeviceType): boolean {
  return deviceType === audio.DeviceType.BLUETOOTH_A2DP ||
    deviceType === audio.DeviceType.BLUETOOTH_SCO;
}

export class AudioDeviceWatcher {
  private static instance: AudioDeviceWatcher | null = null;

  private started: boolean = false;
  private routingManager: audio.AudioRoutingManager | null = null;
  /** 保存同一个回调引用，确保 off 能精确解绑（参考 AudioManager 里 on/off 的成对写法） */
  private deviceChangeCallback: (action: audio.DeviceChangeAction) => void =
    (action: audio.DeviceChangeAction) => {
      this.handleDeviceChange(action);
    };

  private constructor() {
  }

  static getInstance(): AudioDeviceWatcher {
    if (AudioDeviceWatcher.instance === null) {
      AudioDeviceWatcher.instance = new AudioDeviceWatcher();
    }
    return AudioDeviceWatcher.instance;
  }

  /**
   * 开始监听（幂等）。由 GlobalDataManager.initialize() 在首屏加载前调用，
   * 从而与应用生命周期一致。
   */
  start(): void {
    if (this.started) {
      return;
    }
    this.started = true;
    try {
      const manager: audio.AudioManager = audio.getAudioManager();
      this.routingManager = manager.getRoutingManager();
      // 只关心输出设备：输入设备（麦克风）变化与播放体验无关
      this.routingManager.on('deviceChange', audio.DeviceFlag.OUTPUT_DEVICES_FLAG, this.deviceChangeCallback);
    } catch (error) {
      // 设备信息能力不可用时静默降级：不提示、不影响播放
      console.warn('注册音频设备变化监听失败，已降级（不影响播放）: ' + JSON.stringify(error));
      this.routingManager = null;
    }
  }

  /** 与应用生命周期一起解绑，避免注册泄漏 */
  stop(): void {
    if (!this.started) {
      return;
    }
    this.started = false;
    if (this.routingManager === null) {
      return;
    }
    try {
      this.routingManager.off('deviceChange', this.deviceChangeCallback);
    } catch (error) {
      console.warn('注销音频设备变化监听失败: ' + JSON.stringify(error));
    }
    this.routingManager = null;
  }

  private handleDeviceChange(action: audio.DeviceChangeAction): void {
    try {
      const descriptors = action.deviceDescriptors;
      if (descriptors === undefined || descriptors === null || descriptors.length === 0) {
        return;
      }
      const deviceType: audio.DeviceType = descriptors[0].deviceType;
      if (action.type === audio.DeviceChangeType.CONNECT) {
        this.onConnected(deviceType);
      } else if (action.type === audio.DeviceChangeType.DISCONNECT) {
        this.onDisconnected(deviceType);
      }
    } catch (error) {
      console.error('处理音频设备变化失败: ' + JSON.stringify(error));
    }
  }

  /** 插入：只提示，不自动播放 */
  private onConnected(deviceType: audio.DeviceType): void {
    if (!isPrivateListeningDevice(deviceType)) {
      return;
    }
    this.toast(isWirelessDevice(deviceType) ? '已连接蓝牙音频设备' : '已连接耳机');
  }

  /** 拔出：立即暂停（避免外放尴尬），并说明原因 */
  private onDisconnected(deviceType: audio.DeviceType): void {
    if (!isPrivateListeningDevice(deviceType)) {
      return;
    }
    const audioManager: AudioManager = AudioManager.getInstance();
    if (audioManager.isPlaying()) {
      audioManager.pause();
    }
    this.toast(isWirelessDevice(deviceType) ? '已断开蓝牙音频设备，播放已暂停' : '已断开耳机，播放已暂停');
  }

  private toast(message: string): void {
    if (!AppContext.hasUIContext()) {
      return;
    }
    try {
      AppContext.getUIContext().getPromptAction().showToast({ message: message, duration: 1800 });
    } catch (error) {
      console.warn('设备提示弹窗失败: ' + JSON.stringify(error));
    }
  }
}
