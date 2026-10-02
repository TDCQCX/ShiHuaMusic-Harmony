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
  /** 是否已成功拉取过（避免反复请求） */
  private loaded: boolean = false;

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
   */
  setFavorite(songId: number, favorite: boolean): void {
    if (favorite) {
      this.ids.add(songId);
    } else {
      this.ids.delete(songId);
    }
  }

  /** 退出登录时清空 */
  clear(): void {
    this.ids.clear();
    this.loaded = false;
  }

  getCount(): number {
    return this.ids.size;
  }

  isLoaded(): boolean {
    return this.loaded;
  }

  /**
   * 拉取「我的喜欢」建立本地集合（分页拉全）。
   * 未登录直接跳过；失败保留旧集合，不抛错（不影响任何播放链路）。
   */
  async sync(): Promise<boolean> {
    try {
      const collected: Set<number> = new Set<number>();
      let page: number = 1;
      while (page <= MAX_PAGES) {
        const result = await ApiService.getFavoriteSongs({
          pageNum: page, pageSize: PAGE_SIZE,
          songName: undefined, artistName: undefined, album: undefined
        });
        if (result.code !== 0) {
          break;
        }
        const items: Song[] = songItems(result.data);
        items.forEach((song: Song) => collected.add(song.songId));
        const total: number = pageTotal(result.data);
        if (items.length < PAGE_SIZE || collected.size >= total) {
          break;
        }
        page++;
      }
      this.ids = collected;
      this.loaded = true;
      return true;
    } catch (error) {
      console.warn('同步我的喜欢失败，保留本地集合: ' + JSON.stringify(error));
      return false;
    }
  }
}
