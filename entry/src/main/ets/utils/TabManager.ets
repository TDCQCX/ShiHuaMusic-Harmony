/**
 * 主 Tab 切换管理（避免跨组件直接耦合）
 *
 * 除切换通知外，还提供一个「请求重载」广播：无网横幅上的「重试」按钮
 * 需要让当前 Tab 重新拉数据，但横幅与页面之间没有直接引用关系，
 * 因此统一走这里的监听列表。
 */
export type TabChangeListener = (index: number) => void;
export type TabReloadListener = (index: number) => void;

export class TabManager {
  private static listeners: TabChangeListener[] = [];
  private static reloadListeners: TabReloadListener[] = [];

  static setTab(index: number): void {
    AppStorage.setOrCreate('mainTabIndex', index);
    TabManager.listeners.forEach((listener: TabChangeListener) => {
      listener(index);
    });
  }

  static onTabChange(listener: TabChangeListener): void {
    TabManager.listeners.push(listener);
  }

  static offTabChange(listener: TabChangeListener): void {
    const index = TabManager.listeners.indexOf(listener);
    if (index > -1) {
      TabManager.listeners.splice(index, 1);
    }
  }

  /** 广播「当前 Tab 请重新加载」；页面按传入的索引自行判断是否响应 */
  static requestReload(index: number): void {
    TabManager.reloadListeners.forEach((listener: TabReloadListener) => {
      listener(index);
    });
  }

  static onReloadRequest(listener: TabReloadListener): void {
    TabManager.reloadListeners.push(listener);
  }

  static offReloadRequest(listener: TabReloadListener): void {
    const index = TabManager.reloadListeners.indexOf(listener);
    if (index > -1) {
      TabManager.reloadListeners.splice(index, 1);
    }
  }
}
