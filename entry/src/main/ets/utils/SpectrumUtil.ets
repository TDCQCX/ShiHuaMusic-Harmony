/**
 * 真实频谱（契约 §3.9 / §7）
 *
 * 后端 `GET /song/getSpectrum/{id}` 返回：
 *   { songId, version, bands:24, frameMs:50, durationMs, frames, data }
 * `data` 是 **Base64 编码的 uint8 数组**，布局**行优先 frames × bands**
 * （第 t 帧的 24 个频段连续排列）。
 *
 * 取帧算法（契约 §7 给出，照抄即可）：
 *   frame = min(floor(positionMs / frameMs), frames - 1)
 *   bands = bytes[frame*24 .. frame*24+24)，取值 0..255
 *
 * 为什么要缓存：单首 Base64 约 100–160 KB，每次播放都请求既慢又费流量；
 * 后端未设 HTTP 缓存头，缓存由客户端自己管。这里做 **LRU 上限 5 首**。
 *
 * 无频谱时后端返回 `code:1 + "SPECTRUM_NOT_FOUND"`，调用方应回退到模拟动画
 * （PlayDetailPage 已有 24 柱模拟实现），**不要显示空白**。
 */
import { util } from '@kit.ArkTS';
import { ApiService } from '../api/ApiService';
import { Spectrum } from '../types/common';

/** 内存中的一帧频谱数据 */
export interface SpectrumData {
  /** 频段数（契约固定 24） */
  bands: number;
  /** 每帧毫秒（契约固定 50） */
  frameMs: number;
  /** 总帧数 */
  frames: number;
  /** 解码后的原始字节，长度 = frames × bands */
  bytes: Uint8Array;
}

/** LRU 上限：每首约 100–160KB，5 首约 0.8MB，够用且不会无限增长 */
const CACHE_LIMIT: number = 5;
/**
 * 「已确认无频谱」的 id 上限。
 * 不清这个集合的话，长时间随机播放会把每个无频谱的 songId 永久留下（无界增长）；
 * 而且一旦某首首次解码失败，后端后来补了频谱也不会再拉。
 * 超过上限就整体清空 —— 代价只是个别歌多请求一次，换来内存可控。
 */
const MISSING_LIMIT: number = 200;

export class SpectrumUtil {
  /** 缓存：songId -> 数据；Map 的插入顺序即 LRU 顺序（最近使用的在末尾） */
  private static cache: Map<number, SpectrumData> = new Map<number, SpectrumData>();
  /** 已确认「这首歌没有频谱」的 id，避免反复请求必然失败的接口 */
  private static missing: Set<number> = new Set<number>();

  /**
   * 取某首歌的频谱（带缓存）。
   * @returns 命中/成功返回数据；无频谱或请求失败返回 null（调用方回退模拟动画）
   */
  static async fetch(songId: number): Promise<SpectrumData | null> {
    const cached: SpectrumData | undefined = SpectrumUtil.cache.get(songId);
    if (cached !== undefined) {
      // 命中即刷新 LRU 顺序
      SpectrumUtil.cache.delete(songId);
      SpectrumUtil.cache.set(songId, cached);
      return cached;
    }
    if (SpectrumUtil.missing.has(songId)) {
      return null;
    }
    try {
      const result = await ApiService.getSpectrum(songId);
      if (result.code !== 0 || result.data === undefined || result.data === null) {
        // code:1 + SPECTRUM_NOT_FOUND：记下来，不再重复请求
        SpectrumUtil.markMissing(songId);
        return null;
      }
      const parsed: SpectrumData | null = SpectrumUtil.decode(result.data);
      if (parsed === null) {
        SpectrumUtil.markMissing(songId);
        return null;
      }
      SpectrumUtil.put(songId, parsed);
      return parsed;
    } catch (error) {
      // 网络异常不写入 missing（下次还能重试）
      console.warn('加载频谱失败，回退模拟动画: ' + JSON.stringify(error));
      return null;
    }
  }

  /**
   * 取某一帧的 24 个频段强度（0..255），**整数帧、不插值**。
   *
   * 保留它是为了兼容"只需要最近一帧"的场景（例如调试或非逐帧渲染的调用方）。
   * 播放页的逐帧渲染请用 `bandsAtInterpolated` —— 频谱数据 20Hz（frameMs=50）
   * 而渲染 60fps，直接取整帧会出现"连续 3 帧不动、第 4 帧跳变"的阶跃感。
   */
  static bandsAt(data: SpectrumData, positionMs: number): number[] {
    if (data.frames <= 0 || data.bands <= 0 || data.bytes.length === 0) {
      return [];
    }
    const rawFrame: number = Math.floor(positionMs / data.frameMs);
    const frame: number = Math.max(0, Math.min(rawFrame, data.frames - 1));
    const start: number = frame * data.bands;
    const out: number[] = [];
    for (let i = 0; i < data.bands; i++) {
      const index: number = start + i;
      out.push(index < data.bytes.length ? data.bytes[index] : 0);
    }
    return out;
  }

  /**
   * 帧间线性插值取 24 个频段（返回 0..255 的浮点值）。
   *
   * 为什么需要：后端频谱是 **20Hz**（`frameMs = 50`），而屏幕是 60fps ——
   * 按整数帧取会让连续 3 个渲染帧读到同一份数据，"三帧不动、一帧跳变"。
   * 按位置的小数部分在 i0 / i1 两帧之间线性插值，时间轴仍然与音频对齐，
   * 但视觉上是连续变化的。
   *
   * 边界：越界钳制到最后一帧（与 `bandsAt` 一致，契约 §7 的取帧算法）。
   */
  static bandsAtInterpolated(data: SpectrumData, positionMs: number): number[] {
    if (data.frames <= 0 || data.bands <= 0 || data.bytes.length === 0) {
      return [];
    }
    const pos: number = Math.max(0, positionMs) / data.frameMs;
    const i0: number = Math.max(0, Math.min(Math.floor(pos), data.frames - 1));
    const i1: number = Math.min(i0 + 1, data.frames - 1);
    const k: number = i1 === i0 ? 0 : Math.min(Math.max(pos - i0, 0), 1);

    const s0: number = i0 * data.bands;
    const s1: number = i1 * data.bands;
    const out: number[] = [];
    for (let i = 0; i < data.bands; i++) {
      const a: number = s0 + i < data.bytes.length ? data.bytes[s0 + i] : 0;
      const b: number = s1 + i < data.bytes.length ? data.bytes[s1 + i] : 0;
      out.push(a + (b - a) * k);
    }
    return out;
  }

  /**
   * 清理缓存。
   *
   * 调用点：`PlayDetailPage.aboutToDisappear()` —— 离开播放页时释放
   * （频谱数据单首 100–160KB，用户可能只是路过播放页，没必要常驻）。
   * 注意**不在切歌时调**：切歌会立刻需要新歌的频谱，清了等于白缓存。
   */
  static clear(): void {
    SpectrumUtil.cache.clear();
    SpectrumUtil.missing.clear();
  }

  /** 记录「这首歌没有频谱」，并保证集合有上限 */
  private static markMissing(songId: number): void {
    if (SpectrumUtil.missing.size >= MISSING_LIMIT) {
      // 整体清空而不是逐条淘汰：这些 id 的代价只是"多请求一次"，不值得做 LRU
      SpectrumUtil.missing.clear();
    }
    SpectrumUtil.missing.add(songId);
  }

  private static put(songId: number, data: SpectrumData): void {
    SpectrumUtil.cache.set(songId, data);
    // 超限时淘汰最久未使用的（Map 迭代顺序 = 插入顺序）
    while (SpectrumUtil.cache.size > CACHE_LIMIT) {
      const oldest: number | undefined = SpectrumUtil.cache.keys().next().value;
      if (oldest === undefined) {
        break;
      }
      SpectrumUtil.cache.delete(oldest);
    }
  }

  /** Base64 → Uint8Array → SpectrumData */
  private static decode(raw: Spectrum): SpectrumData | null {
    const text: string = raw.data;
    if (text === undefined || text === null || text.length === 0) {
      return null;
    }
    const bands: number = raw.bands > 0 ? raw.bands : 24;
    const frameMs: number = raw.frameMs > 0 ? raw.frameMs : 50;
    const frames: number = raw.frames > 0 ? raw.frames : 0;
    try {
      const helper: util.Base64Helper = new util.Base64Helper();
      const decoded: Uint8Array = helper.decodeSync(text);
      if (frames <= 0 || decoded.length === 0) {
        return null;
      }
      const data: SpectrumData = {
        bands: bands,
        frameMs: frameMs,
        frames: frames,
        bytes: decoded
      };
      return data;
    } catch (error) {
      console.error('频谱 Base64 解码失败: ' + JSON.stringify(error));
      return null;
    }
  }
}
