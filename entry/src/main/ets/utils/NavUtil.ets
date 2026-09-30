/**
 * 导航工具
 *
 * 统一封装路由，避免各处裸调用。
 * 使用 UIContext.getRouter()（替代已废弃的全局 router 调用）。
 */
import { Router } from '@kit.ArkUI';
import { AppContext } from './AppContext';
import { NavParams } from '../types/common';

export class NavUtil {
  private static getRouter(): Router {
    return AppContext.getUIContext().getRouter();
  }

  static push(url: string, params?: NavParams): void {
    try {
      NavUtil.getRouter().pushUrl({ url: url, params: params });
    } catch (error) {
      console.error('导航失败: ' + url + ' ' + JSON.stringify(error));
    }
  }

  static replace(url: string): void {
    try {
      NavUtil.getRouter().replaceUrl({ url: url });
    } catch (error) {
      console.error('导航替换失败: ' + url + ' ' + JSON.stringify(error));
    }
  }

  static back(): void {
    try {
      NavUtil.getRouter().back();
    } catch (error) {
      console.error('返回失败: ' + JSON.stringify(error));
    }
  }

  /**
   * 读取页面参数。
   * 注意：未携带参数进入页面时系统可能返回 undefined，
   * 调用方必须判空后再取字段。
   */
  static getParams(): Object | undefined {
    try {
      return NavUtil.getRouter().getParams();
    } catch (error) {
      console.error('读取页面参数失败: ' + JSON.stringify(error));
      return undefined;
    }
  }
}
