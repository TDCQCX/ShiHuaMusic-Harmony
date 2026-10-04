/**
 * 导航工具
 *
 * 统一封装路由，避免各处裸调用。使用 `UIContext.getRouter()`
 * （替代已废弃的全局 `@ohos.router` —— 用它会触发 4 处 deprecation 告警，
 * 本仓库维持「0 ArkTS 告警」的标准，所以不引它）。
 *
 * ⚠ **UIContext 必须在任何导航发生前就绪**（2026-10-05 白屏事故的修复要点）：
 * 事故链条是：`windowStage.getMainWindowSync()` 在窗口未就绪时抛 `{code:1300002}`
 * → 与初始化写在同一个 try 里 → 连带跳过了 `AppContext.setUIContext`
 * → 启动页跳主界面时 UIContext 仍是 null（旧代码用 `as UIContext` 把 null 谎报成对象）
 * → 抛 "Cannot read property 'getRouter' of null" → 被 catch 吞掉
 * → 页面停在已淡出的启动页 = **白屏**。
 *
 * 现在靠「三处注入 + 失败可见」保证不再白屏：
 *  1. EntryAbility：窗口获取**单独 try**，失败不阻断后续初始化；
 *  2. Splash / MainTabs：`aboutToAppear` 用页面级 `this.getUIContext()` 补注入（幂等）；
 *  3. 本工具：未就绪时**返回 false 并明确记日志**，调用方（如启动页）据此给出可见提示，
 *     而不是静默停在一个透明页面上。
 */
import { Router, UIContext } from '@kit.ArkUI';
import { AppContext } from './AppContext';
import { NavParams } from '../types/common';

export class NavUtil {
  /**
   * 页面级 UIContext 补注入（幂等）。
   * 首屏页面（Splash / MainTabs）在 `aboutToAppear` 里调用一次 ——
   * 即使 EntryAbility 因窗口未就绪没能注入，首屏也能正常跳转。
   */
  static setPageUIContext(uiContext: UIContext): void {
    AppContext.setUIContext(uiContext);
  }

  /** UIContext 是否已就绪（供调用方在跳转前自检） */
  static isReady(): boolean {
    return AppContext.hasUIContext();
  }

  /** 取 Router；未就绪返回 null（调用方据此走"可见的失败"而非静默失败） */
  private static getRouter(): Router | null {
    if (!AppContext.hasUIContext()) {
      console.error('UIContext 尚未就绪，导航已取消（首屏页面应已补注入，若仍出现请检查入口注入链）');
      return null;
    }
    return AppContext.getUIContext().getRouter();
  }

  /** @returns true = 已发起跳转；false = 上下文未就绪或引擎报错（调用方应给出提示） */
  static push(url: string, params?: NavParams): boolean {
    try {
      const contextRouter: Router | null = NavUtil.getRouter();
      if (contextRouter === null) {
        return false;
      }
      contextRouter.pushUrl({ url: url, params: params });
      return true;
    } catch (error) {
      console.error('导航失败: ' + url + ' ' + JSON.stringify(error));
      return false;
    }
  }

  /** @returns true = 已发起替换；false = 上下文未就绪或引擎报错（启动页据此提示，避免白屏） */
  static replace(url: string): boolean {
    try {
      const contextRouter: Router | null = NavUtil.getRouter();
      if (contextRouter === null) {
        return false;
      }
      contextRouter.replaceUrl({ url: url });
      return true;
    } catch (error) {
      console.error('导航替换失败: ' + url + ' ' + JSON.stringify(error));
      return false;
    }
  }

  static back(): boolean {
    try {
      const contextRouter: Router | null = NavUtil.getRouter();
      if (contextRouter === null) {
        return false;
      }
      contextRouter.back();
      return true;
    } catch (error) {
      console.error('返回失败: ' + JSON.stringify(error));
      return false;
    }
  }

  /**
   * 读取页面参数。
   * 注意：未携带参数进入页面时系统可能返回 undefined，
   * 调用方必须判空后再取字段。
   */
  static getParams(): Object | undefined {
    try {
      const contextRouter: Router | null = NavUtil.getRouter();
      return contextRouter === null ? undefined : contextRouter.getParams();
    } catch (error) {
      console.error('读取页面参数失败: ' + JSON.stringify(error));
      return undefined;
    }
  }
}
