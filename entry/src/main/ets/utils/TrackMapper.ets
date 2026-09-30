/**
 * 曲目映射工具
 *
 * 把后端 Song 模型统一映射为播放器内部 TrackModel，
 * 避免每个页面各写一份 toTrackModel 导致的字段遗漏与口径不一致。
 */
import { SafeUtil } from './SafeUtil';
import { HttpUtil } from './HttpUtil';
import { Song, TrackModel } from '../types/common';

export class TrackMapper {
  /**
   * Song -> TrackModel
   * duration：后端为「秒」的字符串，播放器统一使用「毫秒」
   */
  static fromSong(song: Song): TrackModel {
    const seconds: number = Number(SafeUtil.text(song.duration));
    const track: TrackModel = {
      id: song.songId.toString(),
      title: song.songName,
      artist: song.artistName,
      album: SafeUtil.text(song.album),
      // 封面按图片处理（追加 Content-Type 覆写）；音频不做该处理
      cover: HttpUtil.mediaUrl(song.coverUrl, true),
      url: HttpUtil.mediaUrl(song.audioUrl, false),
      duration: isNaN(seconds) ? 0 : Math.round(seconds * 1000),
      likeStatus: song.likeStatus ?? 0
    };
    return track;
  }

  static fromSongs(songs: Song[]): TrackModel[] {
    const tracks: TrackModel[] = [];
    songs.forEach((song: Song) => tracks.push(TrackMapper.fromSong(song)));
    return tracks;
  }
}