/**
 * 我的喜欢（本地收藏集合）
 *
 * 为什么需要独立一个模块：契约 §8 第 11 条明确「公共列表里 `likeStatus` 恒为 0」
 * （后端有意不掺用户维度）—— `getHotSongs` / `getNewSongs` / `getPlayRank` /
 * `getSongsByStyle` / `globalSearch` / `getSimilarSongs` / `getRandomSongs`
 * 这些接口返回的红心状态**都不可信**，红心必须用用户自己的收藏列表在客户端比对。
 *
 * 为什么不放在 GlobalDataManager 里：**依赖方向**。
 * GlobalDataManager 已经 import 了 AudioManager；若把集合放它那儿，
 * AudioManager（播控中心的收藏命令）要维护集合就得反向 import，形成循环依赖。
 * 所以抽成这个零依赖的叶子模块，谁都能安全调用。
 */
import { ApiService } from '../api/ApiService';
import { Song, pageTotal, songItems } from '../types/common';

/** 分页拉取「我的喜欢」时每页条数 */
const PAGE_SIZE: number = 100;
/** 翻页保护上限（2000 首），避免后端异常时死循环 */
const MAX_PAGES: number = 20;

export class FavoriteStore {
  private static instance: FavoriteStore | null = null;

  /** 我收藏的歌曲 id 集合 */
  private ids: Set<number> = new Set<number>();
  /**
   * 收藏状态版本号（AppStorage 键）。
   *
   * 为什么需要：`SongRow` 的红心是在 build 时从本单例读的，而收藏动作可能发生在
   * 别的页面/组件（底部播放器、播放页、播控中心）。此时当前列表的 `song` 对象没变，
   * ArkUI 不会重建 `SongRow`，红心就不会即时刷新。
   * 所以每次收藏状态变化都自增这个版本号，`SongRow` 用 `@StorageLink` 订阅它 ——
   * 与仓库里 `themeVersion` 是同一套做法。
   */
  static readonly TICK_KEY: string = 'favoriteTick';
  /** 是否已成功拉取过（避免反复请求） */
  private loaded: boolean = false;
  /** 正在同步（防止 initialize 与 checkLoginStatus 同时触发造成并发覆盖） */
  private syncing: boolean = false;
  /**
   * 同步期间用户手动改过的 id（收藏/取消）。
   * 拉取是异步的，期间用户点的收藏不能被 `this.ids = collected` 整体覆盖掉，
   * 所以把这些改动记下来，同步结束后再叠加回去。
   */
  private pendingChanges: Map<number, boolean> = new Map<number, boolean>();

  private constructor() {
  }

  static getInstance(): FavoriteStore {
    if (FavoriteStore.instance === null) {
      FavoriteStore.instance = new FavoriteStore();
    }
    return FavoriteStore.instance;
  }

  /**
   * 该曲是否已被我收藏。
   * 本地集合优先；服务端回填的 `likeStatus === 1` 也认（登录态详情类接口会回填）。
   */
  isFavorite(songId: number, serverLikeStatus?: number | null): boolean {
    if (this.ids.has(songId)) {
      return true;
    }
    return serverLikeStatus === 1;
  }

  /**
   * 维护单个收藏状态。
   * **所有收藏/取消的入口都必须调它**，否则用户刚收藏的歌在公共列表里仍是空心，
   * 要重新登录才更新（这是审计发现的问题）。
   *
   * 若正处于 `sync()` 拉取期间，同时记入 pendingChanges，避免被整表覆盖。
   */
  setFavorite(songId: number, favorite: boolean): void {
    if (favorite) {
      this.ids.add(songId);
    } else {
      this.ids.delete(songId);
    }
    if (this.syncing) {
      this.pendingChanges.set(songId, favorite);
    }
    FavoriteStore.bumpTick();
  }

  /**
   * 自增收藏状态版本号，驱动所有订阅它的 SongRow 重绘。
   * 与 ThemeUtil.bumpVersion / HttpUtil 的 unauthorizedTick 是同一套广播方式。
   */
  static bumpTick(): void {
    const current = AppStorage.get<number>(FavoriteStore.TICK_KEY);
    AppStorage.setOrCreate(FavoriteStore.TICK_KEY, (current ?? 0) + 1);
  }

  /** 退出登录时清空 */
  clear(): void {
    this.ids.clear();
    this.loaded = false;
    this.pendingChanges.clear();
    FavoriteStore.bumpTick();
  }

  isLoaded(): boolean {
    return this.loaded;
  }

  /**
   * 拉取「我的喜欢」建立本地集合（分页拉全）。
   *
   * 失败语义（重要）：
   * - **抛异常**（网络问题）→ 保留旧集合、不置 loaded，返回 false（下次可重试）；
   * - **第 1 页就返回业务错误码** → 同样保留旧集合、不置 loaded。
   *   ⚠ 早先的实现会把"第 1 页失败"也当成"拉完了"，用空集合覆盖掉本地数据并置 loaded=true，
   *   结果是本次会话红心全空心且再也不补拉 —— 这是审计抓出的缺陷。
   * - 拉到中途失败 → 保留已拉到的部分（好过整份丢失）。
   *
   * 并发保护：已在同步中时直接返回 false，不做第二次拉取（避免互相覆盖）。
   */
  async sync(): Promise<boolean> {
    if (this.syncing) {
      return false;
    }
    this.syncing = true;
    this.pendingChanges.clear();
    let collected: Set<number> = new Set<number>();
    let firstPageOk: boolean = false;
    let completed: boolean = false;
    try {
      let page: number = 1;
      while (page <= MAX_PAGES) {
        const result = await ApiService.getFavoriteSongs({
          pageNum: page, pageSize: PAGE_SIZE,
          songName: undefined, artistName: undefined, album: undefined
        });
        if (result.code !== 0) {
          // 业务错误：首页失败则整次作废；中途失败保留已拉到的部分
          break;
        }
        firstPageOk = true;
        const items: Song[] = songItems(result.data);
        items.forEach((song: Song) => collected.add(song.songId));
        const total: number = pageTotal(result.data);
        if (items.length < PAGE_SIZE || collected.size >= total) {
          completed = true;
          break;
        }
        page++;
      }

      if (!firstPageOk) {
        // 一页都没成功：保留旧集合，不置 loaded，让下次还能重试
        console.warn('同步我的喜欢失败（首屏未成功），保留本地集合');
        return false;
      }
      if (!completed) {
        // 中途失败：保留已拉到的部分（不置 loaded，下次补全）
        console.warn('同步我的喜欢中断，保留已拉到的 ' + collected.size.toString() + ' 首');
      }

      // 叠加同步期间用户的手动改动，避免被整表覆盖
      this.pendingChanges.forEach((favorite: boolean, songId: number) => {
        if (favorite) {
          collected.add(songId);
        } else {
          collected.delete(songId);
        }
      });
      this.ids = collected;
      this.loaded = completed;
      // 集合整体换过，通知所有订阅者刷新红心
      FavoriteStore.bumpTick();
      return true;
    } catch (error) {
      // 网络异常：保留旧集合，不置 loaded
      console.warn('同步我的喜欢失败，保留本地集合: ' + JSON.stringify(error));
      return false;
    } finally {
      this.syncing = false;
      this.pendingChanges.clear();
    }
  }
}

