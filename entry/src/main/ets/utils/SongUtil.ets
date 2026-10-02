/**
 * 歌曲列表工具
 *
 * 收藏 / 取消收藏是 5 个页面共用的交互，此前各写一份且做法不一致：
 * 部分页面直接改 song.likeStatus，但 SongRow 的 song 是 @Prop（值拷贝），
 * 父级不重建数组时组件不会刷新，收藏图标不变化。
 *
 * 这里统一为「写回新数组引用」的方式，既修复刷新问题，也消除重复实现。
 */
import { ApiService } from '../api/ApiService';
import { ApiResult, Song } from '../types/common';

export class SongUtil {
  /**
   * 触发收藏 / 取消收藏。
   *
   * 收藏状态集合的维护**不在这里做**：调用方随后都会调
   * `AudioManager.setLikeStatus()`，那里是全应用唯一的汇聚点，
   * 集合同步放在那儿（见其实现注释），避免两处重复维护、口径分叉。
   *
   * @returns 成功时返回新的 likeStatus（0/1），失败返回 -1
   */
  static async toggleLike(song: Song): Promise<number> {
    const nextStatus: number = song.likeStatus === 1 ? 0 : 1;
    const result: ApiResult<object> = nextStatus === 1
      ? await ApiService.collectSong(song.songId)
      : await ApiService.cancelCollectSong(song.songId);
    return result.code === 0 ? nextStatus : -1;
  }

  /**
   * 把收藏状态写回列表并返回新数组。
   * 返回新引用，确保 @Prop 子组件（SongRow）能感知变化并重绘。
   */
  static applyLike(list: Song[], songId: number, status: number): Song[] {
    return list.map((item: Song) => {
      if (item.songId === songId) {
        item.likeStatus = status;
      }
      return item;
    });
  }

  /** 从列表移除指定歌曲（取消收藏后用于「我的喜欢」） */
  static removeById(list: Song[], songId: number): Song[] {
    return list.filter((item: Song) => item.songId !== songId);
  }
}
