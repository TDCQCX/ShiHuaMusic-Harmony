/**
 * 空值安全工具
 *
 * 后端部分字段允许为 null（实测：UserVO.userAvatar、SongVO.duration 等），
 * 而 ArkTS 对 null 调用 .length / .trim 会直接抛错。
 * 统一经由此工具取值，避免运行时空指针崩溃。
 */
import { HttpUtil } from './HttpUtil';
export class SafeUtil {
  /** 取字符串，null / undefined 归一为空串 */
  static text(value: string | null | undefined): string {
    if (value === null || value === undefined) {
      return '';
    }
    return value;
  }

  /** 是否为非空字符串 */
  static hasText(value: string | null | undefined): boolean {
    if (value === null || value === undefined) {
      return false;
    }
    return value.length > 0;
  }

  /**
   * 图片地址：有值则经 HttpUtil.mediaUrl 归一化（换网段自动改写主机，
   * 并追加 Content-Type 覆写参数），否则用本地占位图。
   * 直接用于 Image(...)，全应用统一入口。
   */
  static image(value: string | null | undefined, fallback: Resource): string | Resource {
    if (!SafeUtil.hasText(value)) {
      return fallback;
    }
    return HttpUtil.mediaUrl(value, true);
  }
}
