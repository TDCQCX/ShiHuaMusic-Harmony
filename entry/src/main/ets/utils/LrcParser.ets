/**
 * LRC 歌词解析
 *
 * 后端 /song/getSongLyric 返回的是原始 LRC 文本（多来源，含酷狗源），
 * 需要在客户端解析成「时间 + 文本」结构供播放页同步滚动。
 *
 * 支持的时间标签：
 *   [mm:ss.xx]   两位小数（后端主流格式）
 *   [mm:ss.xxx]  三位小数
 *   [mm:ss:xx]   冒号分隔（部分来源）
 * 一行内出现多个时间标签时会展开为多行（同一句歌词在不同时间点重复出现）。
 *
 * 会被过滤的元信息标签：
 *   ti / ar / al / by / offset / id / hash / total / sign / qq / kana
 *
 * 单位说明：标签里是「秒」，本解析器统一换算成「毫秒」输出，
 * 与 AudioManager 的 timeUpdate / getCurrentTime 口径一致，只在此处换算一次。
 */
import { LrcLine } from '../types/common';

/** 无时间标签的行用该值标记（不可用于定位） */
const UNSYNCED_TIME: number = -1;

/** 需要过滤的元信息标签名 */
const META_TAGS: string[] = ['ti', 'ar', 'al', 'by', 'offset', 'id', 'hash', 'total', 'sign', 'qq', 'kana'];

export class LrcParser {
  /**
   * 解析 LRC 文本。
   * - 有时间标签：返回按时间升序排列的行
   * - 无任何时间标签：返回纯文本行，time 统一为 -1（调用方据此判断不可高亮）
   * - 空文本 / 全为元信息：返回空数组
   */
  static parse(lyric: string | null | undefined): LrcLine[] {
    if (lyric === null || lyric === undefined) {
      return [];
    }
    const raw: string = lyric;
    if (raw.trim().length === 0) {
      return [];
    }

    const result: LrcLine[] = [];
    const rows: string[] = raw.split('\n');

    rows.forEach((row: string) => {
      if (!row) {
        return;
      }
      const line: string = row.trim();
      if (line.length === 0) {
        return;
      }

      // 元信息行：整行只有 [xx:yy] 之类标签且 xx 是已知元信息名
      if (LrcParser.isMetaLine(line)) {
        return;
      }

      // 提取该行所有时间标签
      const tags: number[] = LrcParser.extractTimes(line);
      const text: string = LrcParser.stripTags(line);

      if (tags.length === 0) {
        // 无时间标签：保留纯文本（可能在末尾追加的说明行）
        if (text.length > 0) {
          const item: LrcLine = { time: UNSYNCED_TIME, text: text };
          result.push(item);
        }
        return;
      }

      // 一行多标签 -> 展开为多行
      tags.forEach((ms: number) => {
        const item: LrcLine = { time: ms, text: text };
        result.push(item);
      });
    });

    // 有时间标签的行按升序排列；无标签的行排在最后并保持原顺序
    const timed: LrcLine[] = [];
    const untimed: LrcLine[] = [];
    result.forEach((item: LrcLine) => {
      if (item.time >= 0) {
        timed.push(item);
      } else {
        untimed.push(item);
      }
    });
    timed.sort((a: LrcLine, b: LrcLine) => a.time - b.time);
    return timed.concat(untimed);
  }

  /**
   * 定位当前播放进度对应的歌词行下标。
   *
   * @param lines 解析后的歌词
   * @param positionMs 当前播放位置（毫秒）
   * @returns 当前行下标；无歌词返回 -1；尚未到第一句返回 -1
   */
  static findIndex(lines: LrcLine[], positionMs: number): number {
    if (!lines || lines.length === 0) {
      return -1;
    }
    let index: number = -1;
    for (let i = 0; i < lines.length; i++) {
      const line: LrcLine = lines[i];
      if (line.time < 0) {
        // 无时间信息的行不参与定位
        continue;
      }
      if (line.time <= positionMs) {
        index = i;
      } else {
        break;
      }
    }
    return index;
  }

  /** 是否含有可同步的时间轴 */
  static isSynced(lines: LrcLine[]): boolean {
    if (!lines || lines.length === 0) {
      return false;
    }
    return lines.some((line: LrcLine) => line.time >= 0);
  }

  /** 判断整行是否为元信息标签 */
  private static isMetaLine(line: string): boolean {
    const singleTag: RegExp = /^\[([a-zA-Z]+):.*\]$/;
    const match: RegExpMatchArray | null = line.match(singleTag);
    if (match === null) {
      return false;
    }
    const name: string = match[1].toLowerCase();
    return META_TAGS.includes(name);
  }

  /**
   * 提取一行中所有时间标签并换算为毫秒。
   * 支持 [mm:ss.xx]、[mm:ss.xxx]、[mm:ss:xx]
   */
  private static extractTimes(line: string): number[] {
    const times: number[] = [];
    const tagPattern: RegExp = /\[(\d{1,3}):(\d{1,2})([.:])(\d{1,3})\]/g;
    let match: RegExpExecArray | null = tagPattern.exec(line);
    while (match !== null) {
      const minutes: number = parseInt(match[1], 10);
      const seconds: number = parseInt(match[2], 10);
      const fraction: string = match[4];
      // 两位小数按百分之一秒、三位按千分之一秒，统一换算到毫秒
      let millis: number = 0;
      if (fraction.length === 1) {
        millis = parseInt(fraction, 10) * 100;
      } else if (fraction.length === 2) {
        millis = parseInt(fraction, 10) * 10;
      } else {
        millis = parseInt(fraction.substring(0, 3), 10);
      }
      times.push(minutes * 60 * 1000 + seconds * 1000 + millis);
      match = tagPattern.exec(line);
    }
    return times;
  }

  /** 去掉所有时间标签，返回剩余歌词文本 */
  private static stripTags(line: string): string {
    const tagPattern: RegExp = /\[\d{1,3}:\d{1,2}([.:])\d{1,3}\]/g;
    return line.replace(tagPattern, '').trim();
  }
}
