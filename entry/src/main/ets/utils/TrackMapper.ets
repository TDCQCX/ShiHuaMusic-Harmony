/**
 * 曲目映射工具
 *
 * 把后端 Song 模型统一映射为播放器内部 TrackModel，
 * 避免每个页面各写一份 toTrackModel 导致的字段遗漏与口径不一致。
 */
import { SafeUtil } from './SafeUtil';
import { HttpUtil } from './HttpUtil';
import { PlayHistory, Song, TrackModel } from '../types/common';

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
      likeStatus: song.likeStatus ?? 0,
      // 热度带进播放器，供播放页展示（契约 §4.1）
      playCount: song.playCount ?? 0
    };
    return track;
  }

  static fromSongs(songs: Song[]): TrackModel[] {
    const tracks: TrackModel[] = [];
    songs.forEach((song: Song) => tracks.push(TrackMapper.fromSong(song)));
    return tracks;
  }

  /**
   * PlayHistory -> TrackModel
   * 与 SongVO 同口径：duration 为「秒」的字符串，coverUrl / audioUrl 已是完整地址。
   */
  static fromPlayHistory(item: PlayHistory): TrackModel {
    const seconds: number = Number(SafeUtil.text(item.duration));
    const track: TrackModel = {
      id: item.songId.toString(),
      title: item.songName,
      artist: item.artistName,
      album: SafeUtil.text(item.album),
      cover: HttpUtil.mediaUrl(item.coverUrl, true),
      url: HttpUtil.mediaUrl(item.audioUrl, false),
      duration: isNaN(seconds) ? 0 : Math.round(seconds * 1000),
      likeStatus: item.likeStatus ?? 0,
      playCount: item.playCount ?? 0
    };
    return track;
  }

  static fromPlayHistories(items: PlayHistory[]): TrackModel[] {
    const tracks: TrackModel[] = [];
    items.forEach((item: PlayHistory) => tracks.push(TrackMapper.fromPlayHistory(item)));
    return tracks;
  }
}