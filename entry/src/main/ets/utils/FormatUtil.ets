/**
 * 格式化工具（ArkTS 规范）
 */
export class FormatUtil {
  /**
   * 秒 -> mm:ss
   */
  static formatDuration(seconds: number): string {
    if (seconds < 0 || isNaN(seconds)) {
      return '00:00';
    }
    const mins = Math.floor(seconds / 60);
    const secs = Math.floor(seconds % 60);
    return mins.toString().padStart(2, '0') + ':' + secs.toString().padStart(2, '0');
  }

  /**
   * 毫秒 -> mm:ss
   */
  static formatTime(ms: number): string {
    if (ms < 0 || isNaN(ms)) {
      return '00:00';
    }
    return FormatUtil.formatDuration(Math.floor(ms / 1000));
  }

  /**
   * 播放量格式化：1.2万 / 1.3亿
   */
  static formatPlayCount(count: number): string {
    if (count >= 100000000) {
      return (count / 100000000).toFixed(1) + '亿';
    }
    if (count >= 10000) {
      return (count / 10000).toFixed(1) + '万';
    }
    return count.toString();
  }

  /**
   * 时间戳 -> yyyy-MM-dd
   */
  static formatDate(timestamp: number): string {
    const date = new Date(timestamp);
    const year = date.getFullYear();
    const month = (date.getMonth() + 1).toString().padStart(2, '0');
    const day = date.getDate().toString().padStart(2, '0');
    return year.toString() + '-' + month + '-' + day;
  }

  /**
   * 时间戳 -> yyyy-MM-dd HH:mm
   */
  static formatDateTime(timestamp: number): string {
    if (timestamp <= 0 || isNaN(timestamp)) {
      return '';
    }
    const date = new Date(timestamp);
    const hour = date.getHours().toString().padStart(2, '0');
    const minute = date.getMinutes().toString().padStart(2, '0');
    return FormatUtil.formatDate(timestamp) + ' ' + hour + ':' + minute;
  }

  /**
   * 解析后端时间串为时间戳。
   * 后端有两种格式：评论的 `yyyy-MM-dd HH:mm:ss` 与仅日期的 `yyyy-MM-dd`。
   * 统一手写解析，不依赖 Date 对非 ISO 串的兼容行为。
   */
  static parseDateTime(value: string): number {
    if (!value) {
      return 0;
    }
    const parts: string[] = value.trim().split(' ');
    const datePart: string[] = parts[0].split('-');
    if (datePart.length !== 3) {
      return 0;
    }
    const year: number = Number.parseInt(datePart[0], 10);
    const month: number = Number.parseInt(datePart[1], 10);
    const day: number = Number.parseInt(datePart[2], 10);
    let hour: number = 0;
    let minute: number = 0;
    let second: number = 0;
    if (parts.length > 1) {
      const timePart: string[] = parts[1].split(':');
      hour = Number.parseInt(timePart[0], 10) || 0;
      minute = timePart.length > 1 ? Number.parseInt(timePart[1], 10) || 0 : 0;
      second = timePart.length > 2 ? Number.parseInt(timePart[2], 10) || 0 : 0;
    }
    if (isNaN(year) || isNaN(month) || isNaN(day)) {
      return 0;
    }
    return new Date(year, month - 1, day, hour, minute, second).getTime();
  }

  /**
   * 后端时间串 -> 展示文案：今天只显示时分，其余显示到分钟。
   * 后端时间无时区偏移（LocalDateTime），按本机时区解析即可。
   */
  static formatDateTimeText(value: string): string {
    const timestamp: number = FormatUtil.parseDateTime(value);
    if (timestamp <= 0) {
      return value;
    }
    const date = new Date(timestamp);
    const now = new Date();
    const sameDay: boolean = date.getFullYear() === now.getFullYear()
      && date.getMonth() === now.getMonth()
      && date.getDate() === now.getDate();
    const minute: string = date.getMinutes().toString().padStart(2, '0');
    const hour: string = date.getHours().toString().padStart(2, '0');
    if (sameDay) {
      return hour + ':' + minute;
    }
    if (date.getFullYear() === now.getFullYear()) {
      return (date.getMonth() + 1).toString().padStart(2, '0') + '-'
        + date.getDate().toString().padStart(2, '0') + ' ' + hour + ':' + minute;
    }
    return FormatUtil.formatDate(timestamp) + ' ' + hour + ':' + minute;
  }
}
