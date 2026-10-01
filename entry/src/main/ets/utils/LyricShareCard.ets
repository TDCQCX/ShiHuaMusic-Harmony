/**
 * 歌词分享图
 *
 * 用 OffscreenCanvas 在离屏画布上绘制一张卡片（封面 + 歌名 + 歌手 + 高亮歌词 +
 * 品牌标识），导出为 PixelMap → 编码 JPEG → 落地沙箱 → 交给系统保存到图库。
 *
 * 为什么用离屏画布：分享图是纯导出用途，不需要出现在页面上；
 * OffscreenCanvas 不占 UI 节点，也不受页面可见性影响。
 *
 * 实测依据（本机 SDK 声明文件 openharmony/ets/component/canvas.d.ts）：
 *   - OffscreenCanvas(width, height) / getContext('2d')
 *   - CanvasRenderer.getPixelMap(sx, sy, sw, sh): PixelMap
 *   - createLinearGradient / fillText / roundRect / drawImage(PixelMap, ...)
 *   - @ohos.multimedia.image: createImagePacker().packing(PixelMap, {format, quality})
 * ⚠ 绘制效果需真机确认（字体度量与渐变渲染在不同设备上可能有差异）。
 */
import { image } from '@kit.ImageKit';
import { http } from '@kit.NetworkKit';
import { fileIo as fs } from '@kit.CoreFileKit';
import { AppContext } from './AppContext';
import { ThemeUtil } from './ThemeUtil';
import { SafeUtil } from './SafeUtil';
import { ImageSaver } from './ImageSaver';

/** 分享图尺寸：竖版正方形，适配社交平台预览 */
const CARD_SIZE: number = 1080;
const PADDING: number = 72;

export class LyricShareCard {
  /**
   * 生成歌词分享图并保存到图库。
   *
   * @param coverUrl 封面网络地址（可为空，此时画纯色底）
   * @param title 歌名
   * @param artist 歌手
   * @param lyricText 要高亮展示的歌词行
   * @returns true = 已保存
   */
  static async shareToGallery(coverUrl: string, title: string, artist: string,
                              lyricText: string): Promise<boolean> {
    try {
      const pixelMap: image.PixelMap | null = await LyricShareCard.render(coverUrl, title, artist, lyricText);
      if (pixelMap === null) {
        return false;
      }
      const localPath: string = await LyricShareCard.packToFile(pixelMap);
      if (!SafeUtil.hasText(localPath)) {
        return false;
      }
      try {
        return await ImageSaver.saveLocalImageToGallery(localPath, title + ' 歌词分享');
      } finally {
        ImageSaver.removeTemp(localPath);
      }
    } catch (error) {
      console.error('生成歌词分享图失败: ' + JSON.stringify(error));
      return false;
    }
  }

  /** 绘制卡片并导出 PixelMap */
  private static async render(coverUrl: string, title: string, artist: string,
                              lyricText: string): Promise<image.PixelMap | null> {
    const canvas: OffscreenCanvas = new OffscreenCanvas(CARD_SIZE, CARD_SIZE);
    const ctx: OffscreenCanvasRenderingContext2D = canvas.getContext('2d');

    // 背景：品牌青的浅色渐变，保证文字对比度
    const background: CanvasGradient = ctx.createLinearGradient(0, 0, 0, CARD_SIZE);
    background.addColorStop(0, ThemeUtil.getBrandGradient()[0][0]);
    background.addColorStop(1, ThemeUtil.getBrandGradient()[2][0]);
    ctx.fillStyle = background;
    ctx.fillRect(0, 0, CARD_SIZE, CARD_SIZE);

    // 半透明白卡片：承载文字，避免直接压在渐变上
    ctx.fillStyle = 'rgba(255, 255, 255, 0.12)';
    ctx.beginPath();
    LyricShareCard.roundedRect(ctx, PADDING / 2, PADDING / 2, CARD_SIZE - PADDING, CARD_SIZE - PADDING, 48);
    ctx.fill();

    // 封面：固定 360×360，居中偏上
    const coverSize: number = 360;
    const coverX: number = (CARD_SIZE - coverSize) / 2;
    const coverY: number = PADDING + 40;
    const cover: image.PixelMap | null = await LyricShareCard.loadImage(coverUrl);
    if (cover !== null) {
      ctx.save();
      ctx.beginPath();
      LyricShareCard.roundedRect(ctx, coverX, coverY, coverSize, coverSize, 32);
      ctx.clip();
      ctx.drawImage(cover, coverX, coverY, coverSize, coverSize);
      ctx.restore();
    } else {
      ctx.fillStyle = 'rgba(255, 255, 255, 0.20)';
      ctx.beginPath();
      LyricShareCard.roundedRect(ctx, coverX, coverY, coverSize, coverSize, 32);
      ctx.fill();
    }

    // 歌名
    ctx.fillStyle = '#FFFFFF';
    ctx.textAlign = 'center';
    ctx.textBaseline = 'top';
    ctx.font = 'bold 56px sans-serif';
    ctx.fillText(LyricShareCard.ellipsis(title, 14), CARD_SIZE / 2, coverY + coverSize + 56);

    // 歌手
    ctx.fillStyle = 'rgba(255, 255, 255, 0.78)';
    ctx.font = '34px sans-serif';
    ctx.fillText(LyricShareCard.ellipsis(artist, 22), CARD_SIZE / 2, coverY + coverSize + 132);

    // 当前歌词：加引号强调
    ctx.fillStyle = '#FFFFFF';
    ctx.font = 'bold 40px sans-serif';
    const lines: string[] = LyricShareCard.wrap(LyricShareCard.ellipsis(lyricText, 40), 20);
    let lyricY: number = coverY + coverSize + 216;
    lines.forEach((line: string) => {
      ctx.fillText(line, CARD_SIZE / 2, lyricY);
      lyricY += 58;
    });

    // 页脚品牌标识
    ctx.fillStyle = 'rgba(255, 255, 255, 0.62)';
    ctx.font = '30px sans-serif';
    ctx.fillText('诗华音乐 · 听见美好', CARD_SIZE / 2, CARD_SIZE - PADDING - 30);

    return ctx.getPixelMap(0, 0, CARD_SIZE, CARD_SIZE);
  }

  /** 下载封面并解码为 PixelMap；失败返回 null（改为纯色底） */
  private static async loadImage(url: string): Promise<image.PixelMap | null> {
    if (!SafeUtil.hasText(url)) {
      return null;
    }
    let httpRequest: http.HttpRequest | null = null;
    try {
      httpRequest = http.createHttp();
      const response = await httpRequest.request(url, {
        method: http.RequestMethod.GET,
        expectDataType: http.HttpDataType.ARRAY_BUFFER,
        connectTimeout: 10000,
        readTimeout: 15000
      });
      if (response.responseCode !== 200 || response.result === undefined) {
        return null;
      }
      const source: image.ImageSource = image.createImageSource(response.result as ArrayBuffer);
      return await source.createPixelMap();
    } catch (error) {
      console.warn('加载封面用于分享图失败，改用纯色底: ' + JSON.stringify(error));
      return null;
    } finally {
      if (httpRequest !== null) {
        httpRequest.destroy();
      }
    }
  }

  /** PixelMap → JPEG 字节 → 沙箱文件，返回本地路径 */
  private static async packToFile(pixelMap: image.PixelMap): Promise<string> {
    const packer: image.ImagePacker = image.createImagePacker();
    try {
      // 用 packToData 而非已废弃的 packing()
      const data: ArrayBuffer = await packer.packToData(pixelMap, { format: 'image/jpeg', quality: 92 });
      const context = AppContext.getContext();
      if (context === null) {
        return '';
      }
      const dir: string = context.cacheDir + '/share_cache';
      try {
        if (!fs.accessSync(dir)) {
          fs.mkdirSync(dir, true);
        }
      } catch (dirError) {
        console.warn('创建分享图目录失败（可能已存在）: ' + JSON.stringify(dirError));
      }
      const path: string = dir + '/lyric_' + Date.now().toString() + '.jpg';
      const file = fs.openSync(path, fs.OpenMode.READ_WRITE | fs.OpenMode.CREATE);
      fs.writeSync(file.fd, data);
      fs.closeSync(file);
      return path;
    } catch (error) {
      console.error('编码分享图失败: ' + JSON.stringify(error));
      return '';
    } finally {
      packer.release();
    }
  }

  /** 超长文本截断（画布没有自动省略，需手工处理） */
  private static ellipsis(text: string, maxChars: number): string {
    const value: string = SafeUtil.text(text);
    if (value.length <= maxChars) {
      return value;
    }
    return value.substring(0, maxChars - 1) + '…';
  }

  /**
   * 圆角矩形路径。
   *
   * 不用 ctx.roundRect()：该 API 在编译期会报「函数可能抛出异常」告警，
   * 而它内部仅是 arcTo 组合。这里手工用圆弧拼出等价路径，
   * 既避免告警，也不依赖不同 API 版本对 radii 参数的支持差异。
   */
  private static roundedRect(ctx: OffscreenCanvasRenderingContext2D, x: number, y: number,
                             w: number, h: number, r: number): void {
    const radius: number = Math.min(r, w / 2, h / 2);
    ctx.moveTo(x + radius, y);
    ctx.lineTo(x + w - radius, y);
    ctx.arc(x + w - radius, y + radius, radius, -Math.PI / 2, 0);
    ctx.lineTo(x + w, y + h - radius);
    ctx.arc(x + w - radius, y + h - radius, radius, 0, Math.PI / 2);
    ctx.lineTo(x + radius, y + h);
    ctx.arc(x + radius, y + h - radius, radius, Math.PI / 2, Math.PI);
    ctx.lineTo(x, y + radius);
    ctx.arc(x + radius, y + radius, radius, Math.PI, Math.PI * 1.5);
    ctx.closePath();
  }

  /** 按每行字数折行（画布无自动换行） */
  private static wrap(text: string, perLine: number): string[] {
    const value: string = SafeUtil.text(text);
    if (value.length === 0) {
      return ['♪'];
    }
    const lines: string[] = [];
    for (let i = 0; i < value.length && lines.length < 2; i += perLine) {
      lines.push(value.substring(i, Math.min(i + perLine, value.length)));
    }
    return lines;
  }
}
