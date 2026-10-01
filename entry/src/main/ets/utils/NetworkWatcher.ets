/**
 * 网络状态监听（无网提示与降级）
 *
 * 用 `@ohos.net.connection` 的默认网络订阅判断是否有可用网络：
 *   - `connection.createNetConnection()` 不带参数即监听默认网络
 *   - `on('netAvailable')` / `on('netLost')` / `on('netUnavailable')` 分别对应
 *     网络可用 / 失去 / 不可用
 *   - `connection.hasDefaultNetSync()` 用于启动时取初值
 *
 * 实测依据（本机 SDK 声明文件 openharmony/ets/api/@ohos.net.connection.d.ts）：
 *   - createNetConnection(netSpecifier?: NetSpecifier, timeout?: number): NetConnection
 *   - on(type: 'netAvailable', callback: Callback<NetHandle>): void
 *   - on(type: 'netLost' | 'netUnavailable', ...): void
 *   - hasDefaultNetSync(): boolean
 * ⚠ 签名来自静态核对，尚未真机验证；不可用时降级为「不提示」，不影响功能。
 *
 * 状态通过 AppStorage 的 `networkOffline` 广播，页面用 @StorageLink 订阅，
 * 与既有的 themeVersion / unauthorizedTick 是同一套做法。
 */
import { connection } from '@kit.NetworkKit';
import { BusinessError } from '@kit.BasicServicesKit';

export class NetworkWatcher {
  private static instance: NetworkWatcher | null = null;

  /** AppStorage 键：true = 当前无可用网络 */
  static readonly STORAGE_KEY: string = 'networkOffline';

  private started: boolean = false;
  private netConnection: connection.NetConnection | null = null;

  /** 保存回调引用，确保 off 能精确解绑 */
  private onAvailable: (handle: connection.NetHandle) => void = () => {
    this.update(false);
  };
  private onLost: (handle: connection.NetHandle) => void = () => {
    this.update(true);
  };
  private onUnavailable: () => void = () => {
    this.update(true);
  };

  private constructor() {
  }

  static getInstance(): NetworkWatcher {
    if (NetworkWatcher.instance === null) {
      NetworkWatcher.instance = new NetworkWatcher();
    }
    return NetworkWatcher.instance;
  }

  /** 开始监听（幂等）。由 GlobalDataManager.initialize() 调用。 */
  start(): void {
    if (this.started) {
      return;
    }
    this.started = true;
    // 先取一次初值，避免启动瞬间误报「有网」
    try {
      this.update(!connection.hasDefaultNetSync());
    } catch (error) {
      console.warn('读取默认网络状态失败: ' + JSON.stringify(error));
    }
    try {
      this.netConnection = connection.createNetConnection();
      this.netConnection.on('netAvailable', this.onAvailable);
      this.netConnection.on('netLost', this.onLost);
      this.netConnection.on('netUnavailable', this.onUnavailable);
      this.netConnection.register((error: BusinessError) => {
        if (error) {
          console.warn('注册网络状态监听失败，已降级为不提示: ' + JSON.stringify(error));
        }
      });
    } catch (error) {
      console.warn('创建网络监听失败，已降级为不提示: ' + JSON.stringify(error));
      this.netConnection = null;
    }
  }

  /** 与应用生命周期一起解绑 */
  stop(): void {
    if (!this.started) {
      return;
    }
    this.started = false;
    if (this.netConnection === null) {
      return;
    }
    try {
      // 本 API 版本的 NetConnection 没有 off()，只能整体 unregister，
      // 因此回调引用在对象销毁时会一起释放，不需要（也无法）逐个解绑。
      this.netConnection.unregister((error: BusinessError) => {
        if (error) {
          console.warn('注销网络监听失败: ' + JSON.stringify(error));
        }
      });
    } catch (error) {
      console.warn('注销网络监听失败: ' + JSON.stringify(error));
    }
    this.netConnection = null;
  }

  /** 当前是否离线（供非 UI 代码直接查询） */
  static isOffline(): boolean {
    return AppStorage.get<boolean>(NetworkWatcher.STORAGE_KEY) === true;
  }

  private update(offline: boolean): void {
    const current: boolean | undefined = AppStorage.get<boolean>(NetworkWatcher.STORAGE_KEY);
    if (current === offline) {
      return;
    }
    AppStorage.setOrCreate(NetworkWatcher.STORAGE_KEY, offline);
  }
}
