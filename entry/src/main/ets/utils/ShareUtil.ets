/**
 * 系统分享（契约 §3 之外的能力，任务 ㉔）
 *
 * 用 HarmonyOS 的 `@kit.ShareKit`（systemShare）拉起系统分享面板，
 * 把「歌名 + 歌手」作为文本分享出去。不依赖任何后端接口。
 *
 * 实测依据（本机 SDK 声明文件 hms/ets/api/@hms.collaboration.systemShare.d.ts）：
 *   - SharedData().addRecord({ utd, content, title, ... })
 *   - new systemShare.ShareController(data).show(context, { selectionMode, anchor })
 *   - SelectionMode.SINGLE / BATCH
 *   - utd 用 'general.plain-text' 表示纯文本
 * ⚠ 签名来自静态核对，**尚未真机验证**（本机无鸿蒙设备）。
 *   该能力属于增强项：不可用时 try/catch 降级为提示，绝不影响播放。
 */
import { systemShare } from '@kit.ShareKit';
import { common } from '@kit.AbilityKit';
import { AppContext } from './AppContext';
import { SafeUtil } from './SafeUtil';

/** 纯文本的 UTD 标识 */
const UTD_PLAIN_TEXT: string = 'general.plain-text';

export class ShareUtil {
  /**
   * 分享一段文本（如「歌名 - 歌手」）。
   *
   * @param text 分享正文
   * @param title 分享卡片标题（多数分享目标会用它作为主题）
   * @returns true = 系统面板已拉起；false = 不可用或失败
   */
  static async shareText(text: string, title: string): Promise<boolean> {
    const context = AppContext.getContext();
    if (context === null || !SafeUtil.hasText(text)) {
      return false;
    }
    try {
      const data: systemShare.SharedData = new systemShare.SharedData({
        utd: UTD_PLAIN_TEXT,
        content: text,
        title: SafeUtil.text(title)
      });
      const controller: systemShare.ShareController = new systemShare.ShareController(data);
      // 不传 anchor：SDK 里 ShareControllerAnchor | string 的 string 语义是
      // **组件 ID**（不是 'center' 这类方位关键字），传方位词并不会生效、
      // 还可能被判参数错误。省略后由系统按默认位置弹出面板。
      const options: systemShare.ShareControllerOptions = {
        selectionMode: systemShare.SelectionMode.SINGLE
      };
      await controller.show(context as common.UIAbilityContext, options);
      return true;
    } catch (error) {
      console.warn('系统分享不可用: ' + JSON.stringify(error));
      return false;
    }
  }

  /**
   * 分享歌曲信息：拼一句人类可读的文案。
   * 不带链接 —— 后端没有 Web 端可分享的歌曲页地址，编一个会误导用户。
   */
  static async shareSong(title: string, artist: string, album: string): Promise<boolean> {
    let text: string = '我在诗华音乐听到《' + SafeUtil.text(title) + '》';
    if (SafeUtil.hasText(artist)) {
      text += ' - ' + artist;
    }
    if (SafeUtil.hasText(album)) {
      text += '（专辑：' + album + '）';
    }
    return await ShareUtil.shareText(text, SafeUtil.text(title));
  }
}
