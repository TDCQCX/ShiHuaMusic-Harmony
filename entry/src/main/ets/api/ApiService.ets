/**
 * API 服务层
 *
 * 路径与请求体严格对齐 music-server 的 Controller：
 * - /user/*      UserController
 * - /banner/*    BannerController
 * - /song/*      SongController（含本轮新增的 SongStatController）
 * - /artist/*    ArtistController
 * - /playlist/*  PlaylistController
 * - /favorite/*  UserFavoriteController
 * - /comment/*   CommentController（含 CommentReplyController）
 * - /history/*   PlayHistoryController
 * - /style/*     StyleController
 * - /genre/*     GenreController
 * - /album/*     AlbumController（本轮新增）
 * - /search/*    SearchController（本轮新增）
 * - /feedback/addFeedback
 *
 * 注意：resetUserPassword、likeComment、cancelLikeComment 等接口在后端是
 * @PatchMapping，由 HttpUtil 通过 rcp 发送真正的 PATCH 请求。
 *
 * 契约来源：`增量开发计划/CONTRACT-FROZEN.md`（2026-10-02 冻结）。
 * 返回形状有两类，**不要混**：
 *   - 裸数组 `SongVO[]` / `AlbumVO[]` / `HotKeywordVO[]`：getHotSongs / getNewSongs /
 *     getPlayRank / getRandomSongs / getSimilarSongs / getSongsByIds / getSongsByStyle 之外
 *     的"列表但非分页"接口，另有 getArtistAlbums / getArtistSongs / getRecentFrequent /
 *     getListenRank / getCommentReplies（后者是分页）
 *   - 分页 `PageResult{total, items}`：getAllAlbums / getSongsByStyle /
 *     getCommentReplies / getMyPlaylists / globalSearch（单 type）
 *   - 对象：`SearchAllVO`（globalSearch 的 type=all）
 */
import { HttpUtil } from '../utils/HttpUtil';
import {
  AddPlaylistCommentRequest,
  AddSongCommentRequest,
  Album,
  AlbumDetail,
  AlbumQuery,
  ApiResult,
  Artist,
  ArtistDetail,
  ArtistQuery,
  Banner,
  Comment,
  CreatePlaylistRequest,
  GlobalSearchQuery,
  HotKeyword,
  ListenReport,
  LoginRequest,
  PageData,
  PlayHistory,
  PlayHistoryQuery,
  Playlist,
  PlaylistDetail,
  PlaylistQuery,
  PlaylistSongsRequest,
  PlaylistStatus,
  RegisterRequest,
  ResetPasswordRequest,
  SearchAll,
  Song,
  SongDetail,
  SongLyric,
  SongQuery,
  SongsByIdsRequest,
  SortPlaylistSongsRequest,
  Spectrum,
  Style,
  StyleSongsQuery,
  UpdatePlaylistRequest,
  UpdateUserInfoRequest,
  UserComment,
  UserPasswordRequest,
  UserProfile,
  UserStats,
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

  /**
   * 新增歌曲评论 / 回复。
   * `parentId` 缺省 = 发顶层评论；指向不存在/类型不匹配的评论时后端**静默降级为顶层**。
   * 成功时 data 为 null（拿不到新评论 id）。
   */
  static addSongComment(songId: number, content: string, parentId?: number): Promise<ApiResult<object>> {
    const body: AddSongCommentRequest = {
      songId: songId,
      content: content,
      parentId: parentId
    };
    return HttpUtil.post<object>('/comment/addSongComment', body);
  }

  /**
   * 新增歌单评论 / 回复。
   * `parentId` 缺省 = 发顶层评论；容错行为同 addSongComment。
   */
  static addPlaylistComment(playlistId: number, content: string, parentId?: number): Promise<ApiResult<object>> {
    const body: AddPlaylistCommentRequest = {
      playlistId: playlistId,
      content: content,
      parentId: parentId
    };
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

  // ========== 热度与榜单（契约 §3.1，全部匿名） ==========

  /** 热门歌曲：按全站累计播放次数倒序；**裸数组**。⚠ 契约 §8：当前热度数据稀疏属正常 */
  static getHotSongs(limit?: number): Promise<ApiResult<Song[]>> {
    return HttpUtil.get<Song[]>('/song/getHotSongs', HttpUtil.limitParams(limit));
  }

  /** 新歌：按发行时间倒序；**裸数组** */
  static getNewSongs(limit?: number): Promise<ApiResult<Song[]>> {
    return HttpUtil.get<Song[]>('/song/getNewSongs', HttpUtil.limitParams(limit));
  }

  /**
   * 榜单：type = daily（今日）/ weekly（近 7 天）/ all（历史累计，等价 getHotSongs）。
   * 传其它值后端按 all 处理（不报错）。返回**裸数组**，playCount 是窗口内累计。
   */
  static getPlayRank(type: string, limit?: number): Promise<ApiResult<Song[]>> {
    const params: UrlParams = {
      type: type,
      limit: limit === undefined ? undefined : limit.toString()
    };
    return HttpUtil.get<Song[]>('/song/getPlayRank', params);
  }

  /** 最近常听（需登录）：我的 playCount 倒序；**裸数组**，空态 data 为 null */
  static getRecentFrequent(limit?: number): Promise<ApiResult<PlayHistory[]>> {
    return HttpUtil.get<PlayHistory[]>('/history/getRecentFrequent', HttpUtil.limitParams(limit));
  }

  /** 听歌排行（需登录）：type = all（全部）/ month（近 30 天）；**裸数组** */
  static getListenRank(type: string, limit?: number): Promise<ApiResult<PlayHistory[]>> {
    const params: UrlParams = {
      type: type,
      limit: limit === undefined ? undefined : limit.toString()
    };
    return HttpUtil.get<PlayHistory[]>('/user/getListenRank', params);
  }

  /** 匿名播放上报：只累加全站热度。被节流时**仍返回 code:0**，不要据此判断是否计数 */
  static reportPlay(songId: number): Promise<ApiResult<object>> {
    return HttpUtil.post<object>('/song/reportPlay', undefined, { songId: songId.toString() });
  }

  // ========== 专辑（契约 §3.2，匿名） ==========

  /** 专辑列表（分页对象）；keyword 模糊匹配专辑名，artistId 精确匹配歌手 */
  static getAllAlbums(query: AlbumQuery): Promise<ApiResult<PageData<Album>>> {
    const params: UrlParams = {
      pageNum: query.pageNum.toString(),
      pageSize: query.pageSize.toString(),
      keyword: query.keyword,
      artistId: query.artistId === undefined ? undefined : query.artistId.toString()
    };
    return HttpUtil.get<PageData<Album>>('/album/getAllAlbums', params);
  }

  static getAlbumDetail(id: number): Promise<ApiResult<AlbumDetail>> {
    return HttpUtil.get<AlbumDetail>('/album/getAlbumDetail/' + id.toString());
  }

  /** 某歌手的全部专辑；**裸数组**，不分页 */
  static getArtistAlbums(artistId: number): Promise<ApiResult<Album[]>> {
    return HttpUtil.get<Album[]>('/album/getArtistAlbums/' + artistId.toString());
  }

  // ========== 用户自建歌单（契约 §3.3，全部需登录） ==========

  /**
   * 创建歌单。
   * ⚠ 成功时 **data 为 null**（拿不到新歌单 id）—— 需要 id 请再调 getMyPlaylists 取最新一条。
   */
  static createMyPlaylist(data: CreatePlaylistRequest): Promise<ApiResult<object>> {
    return HttpUtil.post<object>('/playlist/createMyPlaylist', data);
  }

  /** 更新歌单：只传要改的字段；改别人的/官方的返回 code:1「您没有权限访问此资源」 */
  static updateMyPlaylist(data: UpdatePlaylistRequest): Promise<ApiResult<object>> {
    return HttpUtil.put<object>('/playlist/updateMyPlaylist', data);
  }

  /** 删除歌单；歌曲解绑由数据库外键 CASCADE 处理 */
  static deleteMyPlaylist(playlistId: number): Promise<ApiResult<object>> {
    return HttpUtil.delete<object>('/playlist/deleteMyPlaylist/' + playlistId.toString());
  }

  /** 歌单加歌；重复加同一首静默忽略（message 会是「已添加 0 首」，可据此提示"全在里面了"） */
  static addSongToPlaylist(data: PlaylistSongsRequest): Promise<ApiResult<object>> {
    return HttpUtil.post<object>('/playlist/addSongToPlaylist', data);
  }

  /** 歌单移歌（后端用 @RequestBody，参数在 body 里） */
  static removeSongFromPlaylist(data: PlaylistSongsRequest): Promise<ApiResult<object>> {
    return HttpUtil.deleteWithBody<object>('/playlist/removeSongFromPlaylist', data);
  }

  /** 歌单排序：**必须传完整列表**，只对传入的 id 赋 0,1,2…，未传入的保持原 sort_order */
  static sortPlaylistSongs(data: SortPlaylistSongsRequest): Promise<ApiResult<object>> {
    return HttpUtil.post<object>('/playlist/sortPlaylistSongs', data);
  }

  /** 我创建的歌单（分页对象）；与「我收藏的」是两回事 */
  static getMyPlaylists(pageNum: number, pageSize: number): Promise<ApiResult<PageData<Playlist>>> {
    const params: UrlParams = {
      pageNum: pageNum.toString(),
      pageSize: pageSize.toString()
    };
    return HttpUtil.get<PageData<Playlist>>('/playlist/getMyPlaylists', params);
  }

  /** 歌单可编辑性（轻量接口，给"编辑入口显不显示"用）；一律用返回的 canEdit，不要自己比对 userId */
  static getPlaylistStatus(playlistId: number): Promise<ApiResult<PlaylistStatus>> {
    return HttpUtil.get<PlaylistStatus>('/playlist/getPlaylistStatus/' + playlistId.toString());
  }

  // ========== 评论回复（契约 §3.4，匿名可读） ==========

  /** 某条评论的全部回复（分页）；按 createTime ASC。回复项自身 replyCount 恒 0、replies 恒 null */
  static getCommentReplies(commentId: number, pageNum: number, pageSize: number): Promise<ApiResult<PageData<Comment>>> {
    const params: UrlParams = {
      pageNum: pageNum.toString(),
      pageSize: pageSize.toString()
    };
    return HttpUtil.get<PageData<Comment>>('/comment/getCommentReplies/' + commentId.toString(), params);
  }

  // ========== 搜索（契约 §3.5，匿名） ==========

  /** 热门搜索词（**运营维护的推荐词，不是统计热搜**）；**裸数组**。UI 文案请写"热门搜索" */
  static getHotKeywords(limit?: number): Promise<ApiResult<HotKeyword[]>> {
    return HttpUtil.get<HotKeyword[]>('/search/getHotKeywords', HttpUtil.limitParams(limit));
  }

  /**
   * 全局搜索（type=all）：一次拿到 songs / artists / albums / playlists 四组，
   * 每组默认 5 条（groupSize 上限 20）。契约 §3.5。
   *
   * 单一 type 的返回是 `PageResult`，但 items 的元素类型随 type 变化
   * （song→SongVO / artist→ArtistVO / album→AlbumVO / playlist→PlaylistVO）。
   * ArkTS 不支持泛型方法，为每种 type 各写一个方法又太啰嗦，
   * 因此这里**只提供 type=all 一个入口** —— 需要分页时按类型分别扩展。
   */
  static globalSearchAll(keyword: string, groupSize?: number): Promise<ApiResult<SearchAll>> {
    const params: UrlParams = {
      keyword: keyword,
      type: 'all',
      groupSize: groupSize === undefined ? undefined : groupSize.toString()
    };
    return HttpUtil.get<SearchAll>('/search/globalSearch', params);
  }

  // ========== 风格浏览（契约 §3.6，匿名） ==========

  /** 某风格下的歌曲（分页对象）；走 tb_genre 关联，不是 style 字符串 LIKE */
  static getSongsByStyle(query: StyleSongsQuery): Promise<ApiResult<PageData<Song>>> {
    const params: UrlParams = {
      styleId: query.styleId.toString(),
      pageNum: query.pageNum.toString(),
      pageSize: query.pageSize.toString()
    };
    return HttpUtil.get<PageData<Song>>('/genre/getSongsByStyle', params);
  }

  // ========== 随机 / 相似 / 批量（契约 §3.7，匿名） ==========

  /** 随机歌曲（"随便听听"入口）；**裸数组** */
  static getRandomSongs(limit?: number): Promise<ApiResult<Song[]>> {
    return HttpUtil.get<Song[]>('/song/getRandomSongs', HttpUtil.limitParams(limit));
  }

  /** 相似歌曲：同风格的其它曲（排除自身），playCount 倒序；**裸数组** */
  static getSimilarSongs(songId: number, limit?: number): Promise<ApiResult<Song[]>> {
    return HttpUtil.get<Song[]>('/song/getSimilarSongs/' + songId.toString(), HttpUtil.limitParams(limit));
  }

  /**
   * 批量按 id 取歌（POST，避免 URL 超长）。
   * 语义：**按入参顺序返回 + 自动去重 + 跳过不存在的 id 不报错**（恢复队列时依赖）。
   */
  static getSongsByIds(songIds: number[]): Promise<ApiResult<Song[]>> {
    const body: SongsByIdsRequest = { songIds: songIds };
    return HttpUtil.post<Song[]>('/song/getSongsByIds', body);
  }

  // ========== 听歌统计 / 报告 / 主页（契约 §3.8） ==========

  /** 我的统计（需登录） */
  static getUserStats(): Promise<ApiResult<UserStats>> {
    return HttpUtil.get<UserStats>('/user/getUserStats');
  }

  /** 听歌报告（需登录）；period = week | month | year。空态是"全零 + 空数组"，code 仍为 0 */
  static getListenReport(period: string): Promise<ApiResult<ListenReport>> {
    const params: UrlParams = { period: period };
    return HttpUtil.get<ListenReport>('/user/getListenReport', params);
  }

  /** 他人主页（匿名）；**绝不返回 email / phone** */
  static getUserProfile(userId: number): Promise<ApiResult<UserProfile>> {
    return HttpUtil.get<UserProfile>('/user/getUserProfile/' + userId.toString());
  }

  // ========== 频谱（契约 §3.9，匿名） ==========

  /**
   * 真实频谱：Base64 的 uint8 数组，行优先 frames × bands。
   * 无频谱时返回 code:1 + "SPECTRUM_NOT_FOUND"（客户端应回退模拟动画，不要显示空白）。
   */
  static getSpectrum(songId: number): Promise<ApiResult<Spectrum>> {
    return HttpUtil.get<Spectrum>('/song/getSpectrum/' + songId.toString());
  }

  // ========== 反馈 ==========

  /** 后端使用 @RequestParam("content") */
  static addFeedback(content: string): Promise<ApiResult<object>> {
    return HttpUtil.post<object>('/feedback/addFeedback', undefined, { content: content });
  }
}