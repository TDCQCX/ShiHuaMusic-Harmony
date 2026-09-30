/**
 * API 服务层
 *
 * 路径与请求体严格对齐 music-server 的 Controller：
 * - /user/*      UserController
 * - /banner/*    BannerController
 * - /song/*      SongController
 * - /artist/*    ArtistController
 * - /playlist/*  PlaylistController
 * - /favorite/*  UserFavoriteController
 * - /comment/*   CommentController
 * - /history/*   PlayHistoryController
 * - /style/*     StyleController
 * - /genre/*     GenreController
 * - /feedback/addFeedback
 *
 * 注意：resetUserPassword、likeComment、cancelLikeComment 等接口在后端是
 * @PatchMapping，由 HttpUtil 通过 rcp 发送真正的 PATCH 请求。
 */
import { HttpUtil } from '../utils/HttpUtil';
import {
  AddPlaylistCommentRequest,
  AddSongCommentRequest,
  ApiResult,
  Artist,
  ArtistDetail,
  ArtistQuery,
  Banner,
  LoginRequest,
  PageData,
  PlayHistory,
  PlayHistoryQuery,
  Playlist,
  PlaylistDetail,
  PlaylistQuery,
  RegisterRequest,
  ResetPasswordRequest,
  Song,
  SongDetail,
  SongLyric,
  SongQuery,
  Style,
  UpdateUserInfoRequest,
  UserComment,
  UserPasswordRequest,
  UrlParams,
  UserInfo
} from '../types/common';

export class ApiService {
  // ========== 用户 ==========

  /** 登录，成功时 data 为 token 字符串 */
  static login(data: LoginRequest): Promise<ApiResult<string>> {
    return HttpUtil.post<string>('/user/login', data);
  }

  static logout(): Promise<ApiResult<object>> {
    return HttpUtil.post<object>('/user/logout');
  }

  static sendVerificationCode(email: string): Promise<ApiResult<object>> {
    return HttpUtil.get<object>('/user/sendVerificationCode', { email: email });
  }

  static register(data: RegisterRequest): Promise<ApiResult<object>> {
    return HttpUtil.post<object>('/user/register', data);
  }

  /** PATCH /user/resetUserPassword */
  static resetPassword(data: ResetPasswordRequest): Promise<ApiResult<object>> {
    return HttpUtil.patch<object>('/user/resetUserPassword', data);
  }

  static getUserInfo(): Promise<ApiResult<UserInfo>> {
    return HttpUtil.get<UserInfo>('/user/getUserInfo');
  }

  static updateUserInfo(data: UpdateUserInfoRequest): Promise<ApiResult<object>> {
    return HttpUtil.put<object>('/user/updateUserInfo', data);
  }

  /**
   * 修改密码（后端 @PatchMapping，走 rcp 发送真实 PATCH）
   * 注意：后端该接口直接使用请求头原值作为 token，必须发送裸 token。
   */
  static updateUserPassword(data: UserPasswordRequest): Promise<ApiResult<object>> {
    return HttpUtil.patch<object>('/user/updateUserPassword', data);
  }

  static deleteAccount(): Promise<ApiResult<object>> {
    return HttpUtil.delete<object>('/user/deleteAccount');
  }

  // ========== 内容 ==========

  static getBanner(): Promise<ApiResult<Banner[]>> {
    return HttpUtil.get<Banner[]>('/banner/getBannerList');
  }

  /** 推荐歌单（未登录返回随机 10 个） */
  static getRecommendedPlaylists(): Promise<ApiResult<Playlist[]>> {
    return HttpUtil.get<Playlist[]>('/playlist/getRecommendedPlaylists');
  }

  /** 推荐歌曲（固定 20 首） */
  static getRecommendedSongs(): Promise<ApiResult<Song[]>> {
    return HttpUtil.get<Song[]>('/song/getRecommendedSongs');
  }

  static getAllSongs(query: SongQuery): Promise<ApiResult<PageData<Song>>> {
    return HttpUtil.post<PageData<Song>>('/song/getAllSongs', query);
  }

  static getSongDetail(id: number): Promise<ApiResult<SongDetail>> {
    return HttpUtil.get<SongDetail>('/song/getSongDetail/' + id.toString());
  }

  /**
   * 获取歌曲歌词（匿名可访问，响应比 getSongDetail 更小）
   * 额外提供 synced / lineCount / hasLyric 字段
   */
  static getSongLyric(songId: number): Promise<ApiResult<SongLyric>> {
    return HttpUtil.get<SongLyric>('/song/getSongLyric/' + songId.toString());
  }

  /** 后端 DTO 字段为 artistName（不是 name） */
  static getAllArtists(query: ArtistQuery): Promise<ApiResult<PageData<Artist>>> {
    return HttpUtil.post<PageData<Artist>>('/artist/getAllArtists', query);
  }

  static getRandomArtists(): Promise<ApiResult<Artist[]>> {
    return HttpUtil.get<Artist[]>('/artist/getRandomArtists');
  }

  static getArtistDetail(id: number): Promise<ApiResult<ArtistDetail>> {
    return HttpUtil.get<ArtistDetail>('/artist/getArtistDetail/' + id.toString());
  }

  static getAllPlaylists(query: PlaylistQuery): Promise<ApiResult<PageData<Playlist>>> {
    return HttpUtil.post<PageData<Playlist>>('/playlist/getAllPlaylists', query);
  }

  static getPlaylistDetail(id: number): Promise<ApiResult<PlaylistDetail>> {
    return HttpUtil.get<PlaylistDetail>('/playlist/getPlaylistDetail/' + id.toString());
  }

  // ========== 收藏 ==========

  static getFavoriteSongs(query: SongQuery): Promise<ApiResult<PageData<Song>>> {
    return HttpUtil.post<PageData<Song>>('/favorite/getFavoriteSongs', query);
  }

  static collectSong(songId: number): Promise<ApiResult<object>> {
    return HttpUtil.post<object>('/favorite/collectSong', undefined, { songId: songId.toString() });
  }

  static cancelCollectSong(songId: number): Promise<ApiResult<object>> {
    return HttpUtil.delete<object>('/favorite/cancelCollectSong', { songId: songId.toString() });
  }

  /** 收藏的歌单（需要登录态） */
  static getFavoritePlaylists(query: PlaylistQuery): Promise<ApiResult<PageData<Playlist>>> {
    return HttpUtil.post<PageData<Playlist>>('/favorite/getFavoritePlaylists', query);
  }

  static collectPlaylist(playlistId: number): Promise<ApiResult<object>> {
    return HttpUtil.post<object>('/favorite/collectPlaylist', undefined, { playlistId: playlistId.toString() });
  }

  static cancelCollectPlaylist(playlistId: number): Promise<ApiResult<object>> {
    return HttpUtil.delete<object>('/favorite/cancelCollectPlaylist', { playlistId: playlistId.toString() });
  }

  // ========== 评论 ==========

  /** 请求体为 { songId, content } */
  static addSongComment(songId: number, content: string): Promise<ApiResult<object>> {
    const body: AddSongCommentRequest = { songId: songId, content: content };
    return HttpUtil.post<object>('/comment/addSongComment', body);
  }

  /** 请求体为 { playlistId, content } */
  static addPlaylistComment(playlistId: number, content: string): Promise<ApiResult<object>> {
    const body: AddPlaylistCommentRequest = { playlistId: playlistId, content: content };
    return HttpUtil.post<object>('/comment/addPlaylistComment', body);
  }

  /** PATCH /comment/likeComment/{id} */
  static likeComment(commentId: number): Promise<ApiResult<object>> {
    return HttpUtil.patch<object>('/comment/likeComment/' + commentId.toString());
  }

  /** PATCH /comment/cancelLikeComment/{id} */
  static cancelLikeComment(commentId: number): Promise<ApiResult<object>> {
    return HttpUtil.patch<object>('/comment/cancelLikeComment/' + commentId.toString());
  }

  static deleteComment(commentId: number): Promise<ApiResult<object>> {
    return HttpUtil.delete<object>('/comment/deleteComment/' + commentId.toString());
  }

  // ========== 播放历史（需登录，/history/ 在 ROLE_USER 白名单内） ==========

  /** 记录一次播放（幂等：同一首歌只更新时间并累加次数） */
  static recordPlay(songId: number): Promise<ApiResult<object>> {
    return HttpUtil.post<object>('/history/recordPlay', undefined, { songId: songId.toString() });
  }

  /** 分页查询播放历史；keyword 匹配歌名 / 歌手 / 专辑 */
  static getPlayHistory(query: PlayHistoryQuery): Promise<ApiResult<PageData<PlayHistory>>> {
    return HttpUtil.post<PageData<PlayHistory>>('/history/getPlayHistory', query);
  }

  static getPlayHistoryCount(): Promise<ApiResult<number>> {
    return HttpUtil.get<number>('/history/getPlayHistoryCount');
  }

  static deleteHistory(songId: number): Promise<ApiResult<object>> {
    return HttpUtil.delete<object>('/history/deleteHistory/' + songId.toString());
  }

  static clearHistory(): Promise<ApiResult<object>> {
    return HttpUtil.delete<object>('/history/clearHistory');
  }

  // ========== 风格字典（匿名可读） ==========

  /** 全部歌曲风格，按名称排序；无数据时后端 data 为 null */
  static getAllStyles(): Promise<ApiResult<Style[]>> {
    return HttpUtil.get<Style[]>('/style/getAllStyles');
  }

  /** 某首歌实际归属的风格；无关联时后端 data 为 null */
  static getStylesBySong(songId: number): Promise<ApiResult<Style[]>> {
    return HttpUtil.get<Style[]>('/genre/getStylesBySong/' + songId.toString());
  }

  // ========== 我的评论（需登录） ==========

  /**
   * 当前用户发表过的评论；type 0-歌曲 1-歌单，不传为全部。
   * 返回的 UserCommentVO 已带出被评论的歌名 / 歌单名与封面，无需二次请求详情。
   */
  static getUserComments(pageNum: number, pageSize: number, type?: number): Promise<ApiResult<PageData<UserComment>>> {
    const params: UrlParams = {
      pageNum: pageNum.toString(),
      pageSize: pageSize.toString(),
      type: type === undefined ? undefined : type.toString()
    };
    return HttpUtil.get<PageData<UserComment>>('/comment/getUserComments', params);
  }

  // ========== 反馈 ==========

  /** 后端使用 @RequestParam("content") */
  static addFeedback(content: string): Promise<ApiResult<object>> {
    return HttpUtil.post<object>('/feedback/addFeedback', undefined, { content: content });
  }
}