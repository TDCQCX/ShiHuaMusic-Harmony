/**
 * 已下载歌曲管理（真离线）
 *
 * 本端有完整文件系统与下载能力，可以做真正的离线：音频文件落到应用沙箱
 * （`context.filesDir/songs/`），播放时优先使用本地文件。
 *
 * 清单持久化在 Preferences 的 `downloaded_songs` 键（StorageUtil），
 * 存 DownloadedSong[]；播放内核只需在解析地址时先查这里。
 *
 * ⚠ 沙箱在应用卸载时会被系统清空（与 Android / iOS 同理），
 *   因此清单只用于「本机离线可用」，不承担云端同步职责。
 */
import { fileIo as fs } from '@kit.CoreFileKit';
import { request } from '@kit.BasicServicesKit';
import { AppContext } from './AppContext';
import { StorageUtil } from './StorageUtil';
import { SafeUtil } from './SafeUtil';
import { HttpUtil } from './HttpUtil';

/** 一条已下载记录 */
export interface DownloadedSong {
  songId: number;
  songName: string;
  artistName: string;
  /** 沙箱内的绝对路径（应用私有目录，卸载即清空） */
  filePath: string;
  /** 字节数，用于占用空间统计 */
  size: number;
  /** 封面地址（仍为网络地址，仅用于展示） */
  coverUrl: string;
  /** 下载完成时间 yyyy-MM-dd HH:mm:ss */
  downloadedAt: string;
}

/** 下载进度回调：(已收字节, 总字节) */
export type DownloadProgressListener = (received: number, total: number) => void;

const STORAGE_KEY: string = 'downloaded_songs';
const SONGS_DIR_NAME: string = 'songs';

function nowText(): string {
  const d: Date = new Date();
  const pad = (n: number): string => n < 10 ? '0' + n.toString() : n.toString();
  return d.getFullYear().toString() + '-' + pad(d.getMonth() + 1) + '-' + pad(d.getDate()) + ' ' +
    pad(d.getHours()) + ':' + pad(d.getMinutes()) + ':' + pad(d.getSeconds());
}

export class DownloadManager {
  private static instance: DownloadManager | null = null;

  /** 内存中的清单（与 Preferences 同步） */
  private songs: DownloadedSong[] = [];
  private loaded: boolean = false;
  /** 正在下载的歌曲 id，用于防重复与 UI 状态 */
  private downloadingIds: Set<number> = new Set<number>();

  private constructor() {
  }

  static getInstance(): DownloadManager {
    if (DownloadManager.instance === null) {
      DownloadManager.instance = new DownloadManager();
    }
    return DownloadManager.instance;
  }

  /** 应用启动时载入清单（幂等） */
  async initialize(): Promise<void> {
    if (this.loaded) {
      return;
    }
    this.loaded = true;
    const saved = await StorageUtil.getObject<DownloadedSong[]>(STORAGE_KEY, null);
    if (saved !== null) {
      // 过滤掉被系统清理或用户手动删除后不存在的文件，避免列表出现死条目
      const alive: DownloadedSong[] = [];
      saved.forEach((item: DownloadedSong) => {
        if (this.fileExists(item.filePath)) {
          alive.push(item);
        }
      });
      this.songs = alive;
      if (alive.length !== saved.length) {
        await this.persist();
      }
    }
  }

  getDownloadedSongs(): DownloadedSong[] {
    return this.songs;
  }

  getCount(): number {
    return this.songs.length;
  }

  /** 占用空间字节数 */
  getTotalSize(): number {
    let total: number = 0;
    this.songs.forEach((item: DownloadedSong) => total += item.size);
    return total;
  }

  isDownloaded(songId: number): boolean {
    return this.find(songId) !== null;
  }

  isDownloading(songId: number): boolean {
    return this.downloadingIds.has(songId);
  }

  /**
   * 本地文件路径：命中则播放内核优先使用它（真离线）。
   * 返回 null 表示未下载或文件已失效。
   */
  getLocalPath(songId: number): string | null {
    const item = this.find(songId);
    if (item === null || !this.fileExists(item.filePath)) {
      return null;
    }
    return item.filePath;
  }

  private find(songId: number): DownloadedSong | null {
    const hit = this.songs.find((item: DownloadedSong) => item.songId === songId);
    return hit === undefined ? null : hit;
  }

  private songsDir(): string {
    const context = AppContext.getContext();
    if (context === null) {
      throw new Error('AppContext 未初始化');
    }
    const dir: string = context.filesDir + '/' + SONGS_DIR_NAME;
    try {
      if (!fs.accessSync(dir)) {
        fs.mkdirSync(dir, true);
      }
    } catch (error) {
      // 目录已存在或创建竞争：交给后续写入操作暴露真实错误
      console.warn('准备下载目录时出现异常（可能已存在）: ' + JSON.stringify(error));
    }
    return dir;
  }

  private fileExists(path: string): boolean {
    try {
      return path.length > 0 && fs.accessSync(path);
    } catch (error) {
      return false;
    }
  }

  /**
   * 下载一首歌到沙箱。
   *
   * @param songId 歌曲 id
   * @param audioUrl 后端返回的播放地址（会先过 mediaUrl 做主机改写）
   * @param meta 展示用元信息
   * @param onProgress 进度回调
   * @returns 成功返回记录，失败返回 null（调用方负责提示）
   */
  async download(songId: number, audioUrl: string, songName: string, artistName: string,
                 coverUrl: string, onProgress?: DownloadProgressListener): Promise<DownloadedSong | null> {
    if (this.isDownloaded(songId)) {
      return this.find(songId);
    }
    if (this.downloadingIds.has(songId)) {
      return null;
    }
    const context = AppContext.getContext();
    if (context === null) {
      return null;
    }
    const url: string = HttpUtil.mediaUrl(audioUrl, false);
    if (!SafeUtil.hasText(url)) {
      return null;
    }

    this.downloadingIds.add(songId);
    const filePath: string = this.songsDir() + '/song_' + songId.toString() + '.mp3';
    let task: request.DownloadTask | null = null;
    try {
      // 已存在同名残留文件时先删掉，否则 downloadFile 会失败
      if (this.fileExists(filePath)) {
        fs.unlinkSync(filePath);
      }
      const config: request.DownloadConfig = {
        url: url,
        filePath: filePath,
        enableMetered: true,
        enableRoaming: true,
        background: false
      };
      task = await request.downloadFile(context, config);

      // ⚠ 监听必须**先挂上再等结果**，并带一个「任务其实已经结束」的兜底查询。
      // 原因：downloadFile 返回时任务已在跑，小文件（局域网/缓存命中）可能在
      // 我们挂监听之前就 complete/fail 了 —— 那样 'complete' 永远不触发，
      // 这个 Promise 永不 settle，finally 不执行，downloadingIds 里会永久残留，
      // 该曲此后既无法下载也无法重新触发。
      const finished: boolean = await DownloadManager.waitForFinish(task, onProgress);
      if (!finished) {
        throw new Error('下载未完成');
      }
      // 从 DownloadTask 取最终字节数（progress 回调可能来不及给终值）
      let size: number = 0;
      try {
        const info = await task.getTaskInfo();
        size = info.downloadedBytes !== undefined ? info.downloadedBytes as number : 0;
      } catch (error) {
        size = 0;
      }
      if (size <= 0) {
        size = this.fileSize(filePath);
      }

      const record: DownloadedSong = {
        songId: songId,
        songName: songName,
        artistName: artistName,
        filePath: filePath,
        size: size,
        coverUrl: SafeUtil.text(coverUrl),
        downloadedAt: nowText()
      };
      this.songs.unshift(record);
      await this.persist();
      // 成功后也清掉任务记录（文件已落到沙箱，任务表不需要留痕）
      DownloadManager.disposeTask(task);
      return record;
    } catch (error) {
      console.error('下载歌曲失败: ' + JSON.stringify(error));
      // 失败时清掉半截文件，避免留下无法播放的残片
      try {
        if (this.fileExists(filePath)) {
          fs.unlinkSync(filePath);
        }
      } catch (cleanupError) {
        console.warn('清理未完成的下载文件失败: ' + JSON.stringify(cleanupError));
      }
      // 顺手把系统下载任务从任务表里删掉，避免任务记录与监听缓慢累积
      DownloadManager.disposeTask(task);
      return null;
    } finally {
      this.downloadingIds.delete(songId);
    }
  }

  /**
   * 清理系统下载任务记录。
   * `delete()` 是 remove() 的替代（后者 API 9 起废弃），异步执行且失败无碍。
   */
  private static disposeTask(task: request.DownloadTask | null): void {
    if (task === null) {
      return;
    }
    try {
      task.delete().then(() => {
        // 删除成功，无需处理
      }).catch((error: Error) => {
        console.warn('删除下载任务记录失败: ' + JSON.stringify(error));
      });
    } catch (error) {
      console.warn('删除下载任务记录失败: ' + JSON.stringify(error));
    }
  }

  /**
   * 等待下载结束，返回是否成功完成。
   *
   * 关键点：先查任务当前状态（避免「监听挂晚了、事件已经过去」导致永不 settle），
   * 再挂监听等后续事件。事件与状态查询双保险。
   */
  private static waitForFinish(task: request.DownloadTask,
                               onProgress?: DownloadProgressListener): Promise<boolean> {
    return new Promise<boolean>((resolve: (ok: boolean) => void) => {
      let settled: boolean = false;
      const settle = (ok: boolean): void => {
        if (settled) {
          return;
        }
        settled = true;
        resolve(ok);
      };

      if (onProgress !== undefined) {
        task.on('progress', (received: number, total: number) => {
          onProgress(received, total);
        });
      }
      task.on('complete', () => settle(true));
      task.on('fail', () => settle(false));

      // 兜底：事件订阅前任务可能已结束，主动查一次状态。
      // 用 SDK 常量而不是魔数 —— 实测 @ohos.request 的取值是
      // SESSION_SUCCESSFUL=0 / RUNNING=1 / PENDING=2 / PAUSED=3 / FAILED=4，
      // 写 1 会被当成"成功"（其实那是 RUNNING）。
      task.getTaskInfo().then((info: request.DownloadInfo) => {
        if (info.status === request.SESSION_SUCCESSFUL) {
          settle(true);
        } else if (info.status === request.SESSION_FAILED) {
          settle(false);
        }
      }).catch((error: Error) => {
        console.warn('查询下载任务状态失败: ' + JSON.stringify(error));
      });
    });
  }

  /** 删除单条下载（同时删文件） */
  async remove(songId: number): Promise<void> {
    const item = this.find(songId);
    if (item === null) {
      return;
    }
    this.songs = this.songs.filter((entry: DownloadedSong) => entry.songId !== songId);
    await this.persist();
    try {
      if (this.fileExists(item.filePath)) {
        fs.unlinkSync(item.filePath);
      }
    } catch (error) {
      console.warn('删除下载文件失败（清单已更新）: ' + JSON.stringify(error));
    }
  }

  /** 清空全部下载 */
  async clearAll(): Promise<void> {
    const paths: string[] = this.songs.map((item: DownloadedSong) => item.filePath);
    this.songs = [];
    await this.persist();
    paths.forEach((path: string) => {
      try {
        if (this.fileExists(path)) {
          fs.unlinkSync(path);
        }
      } catch (error) {
        console.warn('删除下载文件失败（清单已清空）: ' + JSON.stringify(error));
      }
    });
  }

  private fileSize(path: string): number {
    try {
      return fs.statSync(path).size;
    } catch (error) {
      return 0;
    }
  }

  private async persist(): Promise<void> {
    await StorageUtil.putObject<DownloadedSong[]>(STORAGE_KEY, this.songs);
  }

  /** 字节数格式化：用于「占用空间」展示 */
  static formatSize(bytes: number): string {
    if (bytes < 1024) {
      return bytes.toString() + ' B';
    }
    if (bytes < 1024 * 1024) {
      return (bytes / 1024).toFixed(1) + ' KB';
    }
    if (bytes < 1024 * 1024 * 1024) {
      return (bytes / (1024 * 1024)).toFixed(1) + ' MB';
    }
    return (bytes / (1024 * 1024 * 1024)).toFixed(2) + ' GB';
  }
}
