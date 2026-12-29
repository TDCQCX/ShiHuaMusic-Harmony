/**
 * 图片保存工具
 *
 * 两个用途：保存当前封面、保存歌词分享图。
 *
 * 用 `photoAccessHelper.showAssetsCreationDialog` —— 它由系统弹出保存确认框，
 * **不需要申请相册写入权限**（`ohos.permission.WRITE_IMAGEVIDEO`），
 * 用户确认后系统把文件落到图库。相比申请权限更轻、也不会被拒绝。
 *
 * 实测依据（本机 SDK 声明文件 openharmony/ets/api/@ohos.file.photoAccessHelper.d.ts）：
 *   - showAssetsCreationDialog(srcFileUris: Array<string>, photoCreationConfigs: Array<PhotoCreationConfig>): Promise<Array<string>>
 *   - PhotoCreationConfig = { title?, fileNameExtension, photoType, subtype? }
 *   - PhotoType.IMAGE
 * ⚠ 签名与行为来自静态核对，尚未真机验证（本机无鸿蒙设备）。
 *
 * 流程：下载图片字节 → 写入沙箱临时文件 → 交给系统对话框保存 → 删除临时文件。
 */
import { photoAccessHelper } from '@kit.MediaLibraryKit';
import { http } from '@kit.NetworkKit';
import { fileIo as fs } from '@kit.CoreFileKit';
import { AppContext } from './AppContext';
import { SafeUtil } from './SafeUtil';

export class ImageSaver {
  private static readonly TEMP_DIR_NAME: string = 'share_cache';

  /** 下载图片到沙箱并返回本地文件路径；失败返回空串 */
  static async cacheImage(imageUrl: string, filePrefix: string): Promise<string> {
    const context = AppContext.getContext();
    if (context === null || !SafeUtil.hasText(imageUrl)) {
      return '';
    }
    const dir: string = context.cacheDir + '/' + ImageSaver.TEMP_DIR_NAME;
    try {
      if (!(await fs.access(dir))) {
        await fs.mkdir(dir, true);
      }
    } catch (error) {
      console.warn('创建图片缓存目录失败（可能已存在）: ' + JSON.stringify(error));
    }
    const filePath: string = dir + '/' + filePrefix + '_' + Date.now().toString() + '.jpg';
    try {
      const httpRequest = http.createHttp();
      try {
        const response = await httpRequest.request(imageUrl, {
          method: http.RequestMethod.GET,
          expectDataType: http.HttpDataType.ARRAY_BUFFER,
          connectTimeout: 15000,
          readTimeout: 20000
        });
        if (response.responseCode !== 200 || response.result === undefined) {
          console.warn('下载图片失败，HTTP ' + response.responseCode.toString());
          return '';
        }
        const file: fs.File = await fs.open(filePath, fs.OpenMode.READ_WRITE | fs.OpenMode.CREATE);
        try {
          await fs.write(file.fd, response.result as ArrayBuffer);
        } finally {
          await fs.close(file);
        }
        return filePath;
      } finally {
        httpRequest.destroy();
      }
    } catch (error) {
      console.error('缓存图片失败: ' + JSON.stringify(error));
      return '';
    }
  }

  /**
   * 把沙箱里的图片保存到图库（系统确认框）。
   *
   * @returns true = 用户确认并保存成功；false = 取消或失败
   */
  static async saveLocalImageToGallery(filePath: string, title: string): Promise<boolean> {
    const context = AppContext.getContext();
    if (context === null || !SafeUtil.hasText(filePath)) {
      return false;
    }
    try {
      const helper: photoAccessHelper.PhotoAccessHelper = photoAccessHelper.getPhotoAccessHelper(context);
      const config: photoAccessHelper.PhotoCreationConfig = {
        title: title,
        fileNameExtension: 'jpg',
        photoType: photoAccessHelper.PhotoType.IMAGE,
        subtype: photoAccessHelper.PhotoSubtype.DEFAULT
      };
      const uris: string[] = await helper.showAssetsCreationDialog(['file://' + filePath], [config]);
      return uris !== undefined && uris !== null && uris.length > 0;
    } catch (error) {
      console.error('保存图片到图库失败: ' + JSON.stringify(error));
      return false;
    }
  }

  /** 清理临时文件（保存流程结束后调用） */
  static removeTemp(filePath: string): void {
    if (!SafeUtil.hasText(filePath)) {
      return;
    }
    try {
      if (fs.accessSync(filePath)) {
        fs.unlinkSync(filePath);
      }
    } catch (error) {
      console.warn('清理图片临时文件失败: ' + JSON.stringify(error));
    }
  }

  /** 一步完成「网络图片 → 图库」 */
  static async saveUrlToGallery(imageUrl: string, title: string): Promise<boolean> {
    const local: string = await ImageSaver.cacheImage(imageUrl, 'image');
    if (!SafeUtil.hasText(local)) {
      return false;
    }
    try {
      return await ImageSaver.saveLocalImageToGallery(local, title);
    } finally {
      ImageSaver.removeTemp(local);
    }
  }
}
