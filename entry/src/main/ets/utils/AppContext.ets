/**
 * 应用上下文持有者
 *
 * 同时持有 UIAbilityContext 与 UIContext：
 * - UIAbilityContext 用于 Preferences、文件等
 * - UIContext 用于路由、提示等 UI 能力
 */
import { common } from '@kit.AbilityKit';
import { UIContext } from '@kit.ArkUI';

export class AppContext {
  private static context: common.UIAbilityContext | null = null;
  private static uiContext: UIContext | null = null;

  static init(context: common.UIAbilityContext): void {
    AppContext.context = context;
  }

  static setUIContext(uiContext: UIContext): void {
    AppContext.uiContext = uiContext;
  }

  static getContext(): common.UIAbilityContext | null {
    return AppContext.context;
  }

  /** 由调用方保证窗口已就绪（EntryAbility 在加载页面前已设置） */
  static getUIContext(): UIContext {
    return AppContext.uiContext as UIContext;
  }

  static hasUIContext(): boolean {
    return AppContext.uiContext !== null;
  }
}
