/**
 * 应用上下文持有者
 *
 * 同时持有 UIAbilityContext 与 UIContext：
 * - UIAbilityContext 用于 Preferences、文件等
 * - UIContext 用于路由、提示等 UI 能力
 *
 * ⚠ **UIContext 是可后补的**（2026-10-05 白屏事故的教训）：
 * EntryAbility 里 `windowStage.getMainWindowSync()` 在窗口尚未就绪时会抛
 * `{code:1300002}`（This window state is abnormal 前的窗口状态异常）。
 * 此前它与全部应用初始化写在同一个 try 里，异常一抛就**跳过了 setUIContext 与初始化**，
 * 首屏加载完成后 `uiContext` 仍是 null → `NavUtil.getRouter()` 失败 →
 * 启动页淡出后停在透明页 = **白屏**。
 *
 * 因此：
 * 1. EntryAbility 里「注入 UIContext」与「应用初始化」必须**分成互不阻断的两段**；
 * 2. 首屏页面（Splash / MainTabs）在 `aboutToAppear` 里用页面级
 *    `this.getUIContext()` 补注入一次（幂等），作为兜底；
 * 3. 这里不再用 `as UIContext` 掩盖 null —— 那样调用方拿到的是
 *    "Cannot read property 'getRouter' of null" 这种毫无线索的错误。
 */
import { common } from '@kit.AbilityKit';
import { UIContext } from '@kit.ArkUI';

export class AppContext {
  private static context: common.UIAbilityContext | null = null;
  private static uiContext: UIContext | null = null;

  static init(context: common.UIAbilityContext): void {
    AppContext.context = context;
  }

  /**
   * 注入 UIContext。**幂等**：重复注入无副作用。
   * 启动早期窗口未就绪时可能拿不到，首屏页面会再补一次。
   */
  static setUIContext(uiContext: UIContext): void {
    AppContext.uiContext = uiContext;
  }

  static getContext(): common.UIAbilityContext | null {
    return AppContext.context;
  }

  /**
   * 取 UIContext，**未就绪时抛明确错误**（而不是返回 null 后被当对象用）。
   * 需要"可能拿不到"语义的调用方，请先查 `hasUIContext()`。
   */
  static getUIContext(): UIContext {
    const ctx: UIContext | null = AppContext.uiContext;
    if (ctx === null) {
      throw new Error('UIContext 尚未就绪（启动早期不可用，首屏加载后会自动补上）');
    }
    return ctx;
  }

  static hasUIContext(): boolean {
    return AppContext.uiContext !== null;
  }
}
