/**
 * 数据模型定义
 *
 * 严格对齐 music-server 的 VO / DTO：
 * - SongVO / SongDetailVO / PlaylistVO / PlaylistDetailVO / ArtistVO / ArtistDetailVO
 * - SongDTO / ArtistDTO / PlaylistDTO
 *
 * 注意：字段名必须与后端完全一致，否则会出现「能请求成功但界面空白」的问题。
 */

/** 通用响应结构（对应 Result） */
export interface ApiResult<T> {
  code: number;
  message: string;
  data?: T;
}

/**
 * 分页结构（对应 PageResult）
 *
 * ⚠ `items` **可能为 null**：后端无数据时返回 `Result.success("未找到相关数据",
 * new PageResult<>(0L, null))`，即 `data` 非 null 但 `data.items` 是 null。
 * 类型上如实声明，访问一律走归一化函数（songItems / artistItems / ...），
 * 直接 `.forEach` / `.length` 在 ArkTS 上会抛 TypeError。
 */
export interface PageData<T> {
  total: number;
  items: T[] | null;
}

/** 歌曲（对应 SongVO） */
export interface Song {
  songId: number;
  songName: string;
  artistName: string;
  album: string | null;
  duration: string | null;
  coverUrl: string | null;
  audioUrl: string | null;
  likeStatus: number;
  releaseTime: string | null;
  /** 全站累计播放次数（含匿名播放）；契约 §4.1 新增 */
  playCount?: number | null;
  /** 评论总数（含回复）；契约 §4.1 新增 */
  commentCount?: number | null;
  /** 所属专辑 id，跳专辑详情用；契约 §4.1 新增 */
  albumId?: number | null;
}

/**
 * 评论（对应 CommentVO）
 *
 * 契约 §5 破坏性变更：详情接口的 comments 现在**只返回顶层评论**，
 * 每条带 replyCount 与最多 2 条 replies 预览。
 * 结构固定两层：回复项自身的 replyCount 恒为 0、replies 恒为 null。
 */
export interface Comment {
  commentId: number;
  username: string;
  userAvatar: string | null;
  content: string;
  /** 后端已改为 yyyy-MM-dd HH:mm:ss（此前仅 yyyy-MM-dd） */
  createTime: string;
  likeCount: number;
  /** 当前登录用户是否已点赞；未登录恒为 false */
  liked: boolean;
  /** null = 顶层评论；契约 §4.4 新增 */
  parentId?: number | null;
  /** 该评论的回复总数（不受 2 条预览限制）；契约 §4.4 新增 */
  replyCount?: number;
  /** 最多 2 条预览回复（createTime ASC）；非顶层项为 null；契约 §4.4 新增 */
  replies?: Comment[] | null;
  /**
   * **评论者**的 userId（后端 2026-10-02 晚补齐，已实测返回）。
   * 可能为 null（用户被删过）。用于点用户名/头像跳「用户主页」。
   *
   * ⚠ 与 `PlaylistDetail.userId`（**歌单创建者** id，null = 官方歌单）不是一回事。
   */
  userId?: number | null;
}

/** 歌曲详情（对应 SongDetailVO） */
export interface SongDetail {
  songId: number;
  songName: string;
  artistName: string;
  album: string | null;
  lyric: string | null;
  duration: string | null;
  coverUrl: string | null;
  audioUrl: string | null;
  releaseTime: string | null;
  likeStatus: number | null;
  /** 只含顶层评论（契约 §5 破坏性变更） */
  comments: Comment[];
  playCount?: number | null;
  commentCount?: number | null;
  albumId?: number | null;
}

/**
 * 歌曲歌词（对应 SongLyricVO，接口 /song/getSongLyric/{id}）
 * lyric 为原始 LRC 文本，时间标签的解析交给 LrcParser
 */
export interface SongLyric {
  songId: number;
  songName: string;
  artistName: string;
  album: string;
  /** 固定为 lrc */
  format: string;
  /** 是否带时间轴（true 才能做逐行同步滚动） */
  synced: boolean;
  /** 有效行数（不含元信息行） */
  lineCount: number;
  /** 原始 LRC 文本；未收录时为 null */
  lyric: string | null;
  /** 是否已收录歌词 */
  hasLyric: boolean;
}

/**
 * 解析后的歌词行
 * time 单位毫秒（与 AudioManager 口径一致）；time < 0 表示该行无时间标签
 */
export interface LrcLine {
  time: number;
  text: string;
}

/** 歌单（对应 PlaylistVO） */
export interface Playlist {
  playlistId: number;
  title: string;
  coverUrl: string | null;
  /** 实时统计的歌曲数；契约 §4.3 新增 */
  songCount?: number;
  /** 歌单内歌曲 play_count 之和（不是"歌单被播放次数"）；契约 §4.3 新增 */
  playCount?: number | null;
  /** null = 官方歌单；契约 §4.3 新增 */
  userId?: number | null;
  /** 1 公开 / 0 私密；契约 §4.3 新增 */
  isPublic?: number;
}

/** 歌单详情（对应 PlaylistDetailVO，收藏状态字段为 likeStatus） */
export interface PlaylistDetail {
  playlistId: number;
  title: string;
  coverUrl: string | null;
  introduction: string | null;
  songs: Song[];
  likeStatus: number;
  /** 只含顶层评论（契约 §5 破坏性变更） */
  comments: Comment[];
  songCount?: number;
  playCount?: number | null;
  userId?: number | null;
  isPublic?: number;
  /**
   * 是否可编辑（**个人态**，匿名恒为 false）。
   * 契约 §4.3 明确要求：一律用接口给的值，不要自己比对 userId。
   */
  canEdit?: boolean;
}

/** 歌手（对应 ArtistVO） */
export interface Artist {
  artistId: number;
  artistName: string;
  avatar: string | null;
  /** 专辑数，无专辑时为 0（不是 null）；契约 §4.6 新增 */
  albumCount?: number;
}

/** 歌手详情（对应 ArtistDetailVO） */
export interface ArtistDetail {
  artistId: number;
  artistName: string;
  avatar: string | null;
  birth: string | null;
  area: string | null;
  introduction: string | null;
  songs: Song[];
  albumCount?: number;
}

/** 轮播图（对应 BannerVO） */
export interface Banner {
  bannerId: number;
  bannerUrl: string | null;
}

/** 用户信息（对应 UserVO） */
export interface UserInfo {
  userId: number;
  username: string;
  email: string;
  phone: string | null;
  /** 后端字段名为 userAvatar，可为 null */
  userAvatar: string | null;
  introduction: string | null;
  /** 契约 §4.7 新增 */
  favoriteCount?: number;
  commentCount?: number;
  totalPlayCount?: number;
}

/**
 * 播放历史条目（对应 PlayHistoryVO，接口 /history/getPlayHistory）
 * coverUrl / audioUrl 已是完整地址（含主机），客户端仍需走 mediaUrl 归一化
 */
export interface PlayHistory {
  songId: number;
  songName: string;
  artistName: string;
  album: string | null;
  /** 秒的字符串，与 SongVO 口径一致 */
  duration: string | null;
  coverUrl: string | null;
  audioUrl: string | null;
  releaseTime: string | null;
  likeStatus: number;
  /** yyyy-MM-dd HH:mm:ss */
  playTime: string;
  /** 累计播放次数 */
  playCount: number;
}

/** 风格字典（对应 Style 实体，/style/getAllStyles 与 /genre/getStylesBySong/{id}） */
export interface Style {
  styleId: number;
  name: string;
}

/**
 * 我的评论条目（对应 UserCommentVO，接口 /comment/getUserComments）
 * 注意：不含 username / userAvatar，但已带出被评论对象的名字与封面，无需二次请求详情
 */
export interface UserComment {
  commentId: number;
  content: string;
  /** yyyy-MM-dd HH:mm:ss */
  createTime: string;
  likeCount: number;
  liked: boolean;
  /** 0-歌曲 1-歌单 */
  type: number;
  songId: number | null;
  songName: string | null;
  artistName: string | null;
  songCoverUrl: string | null;
  playlistId: number | null;
  playlistTitle: string | null;
  playlistCoverUrl: string | null;
  /** 契约 §4.5 新增：null = 顶层 */
  parentId?: number | null;
  /** 契约 §4.5 新增：回复时给出**父评论内容**（不是被回复者的用户名） */
  parentContent?: string | null;
}

// ========== 本轮新增模型（契约 §4.8） ==========

/** 专辑（对应 AlbumVO，/album/*） */
export interface Album {
  albumId: number;
  title: string;
  artistId: number | null;
  artistName: string | null;
  coverUrl: string | null;
  releaseTime: string | null;
  /** 迁移数据全部为 null，UI 需隐藏或占位，不要显示 "null" */
  introduction: string | null;
  /** 实时统计 */
  songCount: number;
}

/** 专辑详情（对应 AlbumDetailVO） */
export interface AlbumDetail {
  albumId: number;
  title: string;
  artistId: number | null;
  artistName: string | null;
  coverUrl: string | null;
  releaseTime: string | null;
  introduction: string | null;
  songCount: number;
  songs: Song[];
}

/** 热门搜索词（对应 HotKeywordVO，/search/getHotKeywords） */
export interface HotKeyword {
  keyword: string;
  weight: number;
}

/** 频谱（对应 SpectrumVO，/song/getSpectrum/{id}） */
export interface Spectrum {
  songId: number;
  version: number;
  /** 24 */
  bands: number;
  /** 50ms */
  frameMs: number;
  durationMs: number;
  frames: number;
  /** Base64 编码的 uint8 数组，行优先 frames × bands */
  data: string;
}

/** 搜索结果聚合（对应 SearchAllVO，type=all） */
export interface SearchAll {
  keyword: string;
  songs: Song[];
  artists: Artist[];
  albums: Album[];
  playlists: Playlist[];
}

/** 播放次数对（topArtists / topStyles 共用） */
export interface NameCount {
  name: string;
  count: number;
}

/** 今日趋势点（date = yyyy-MM-dd，只含"有播放"的日期） */
export interface DailyTrendPoint {
  date: string;
  count: number;
}

/** 听歌报告（对应 ListenReportVO，/user/getListenReport） */
export interface ListenReport {
  period: string;
  totalPlays: number;
  /** ⚠ 契约 §8 现实：当前恒为 0，UI 建议隐藏该卡片 */
  totalDuration: number;
  /** 该周期内听过的**不同**歌曲数（不是 topSongs.length，后者上限 10） */
  totalSongs: number;
  topSongs: PlayHistory[];
  topArtists: NameCount[];
  topStyles: NameCount[];
  dailyTrend: DailyTrendPoint[];
  startDate: string;
  endDate: string;
}

/** 我的统计（对应 UserStatsVO，/user/getUserStats） */
export interface UserStats {
  favoriteCount: number;
  favoritePlaylistCount: number;
  /** 含回复 */
  commentCount: number;
  myPlaylistCount: number;
  totalPlayCount: number;
  /** ⚠ 当前恒为 0 */
  totalDuration: number;
}

/** 他人主页（对应 UserProfileVO，/user/getUserProfile/{userId}）——绝不返回 email / phone */
export interface UserProfile {
  userId: number;
  username: string;
  userAvatar: string | null;
  introduction: string | null;
  favoriteCount: number;
  commentCount: number;
  totalPlayCount: number;
  /** 只含 isPublic=1 */
  publicPlaylists: Playlist[];
}

/** 歌单可编辑性（对应 /playlist/getPlaylistStatus/{id}） */
export interface PlaylistStatus {
  canEdit: boolean;
}

/** 播放器内部曲目模型 */
export interface TrackModel {
  id: string;
  title: string;
  artist: string;
  album: string;
  cover: string;
  url: string;
  duration: number;
  likeStatus: number;
  /**
   * 全站累计播放次数（对应 SongVO.playCount）。
   * 仅供播放页展示热度用；公共列表接口的 likeStatus 恒 0，但 playCount 是可信的。
   * 队列持久化时会一起存下来，不参与播放逻辑。
   */
  playCount?: number | null;
  /**
   * 已下载曲目的本地沙箱地址（`file://` 前缀）。
   * 由 AudioManager.resolveTrackUrl 在播放前按已下载清单填充；
   * 存在时优先于 url 使用，实现真离线播放。不参与后端字段映射。
   */
  offlinePath?: string;
}

// ========== 请求体 ==========

export interface LoginRequest {
  email: string;
  password: string;
}

export interface RegisterRequest {
  username: string;
  email: string;
  password: string;
  verificationCode: string;
}

export interface ResetPasswordRequest {
  email: string;
  verificationCode: string;
  newPassword: string;
  repeatPassword: string;
}

/**
 * 修改密码请求体（对应后端 UserPasswordDTO）
 * 均要求 8-18 位、数字/字母/符号中任意两类组合
 */
export interface UserPasswordRequest {
  oldPassword: string;
  newPassword: string;
  repeatPassword: string;
}

export interface UpdateUserInfoRequest {
  username: string;
  email: string;
  phone: string;
  introduction: string;
}

/** 新增歌曲评论请求体（后端 CommentSongDTO）；契约 §3.4 新增可选 parentId */
export interface AddSongCommentRequest {
  songId: number;
  content: string;
  /** 缺省 = 发顶层评论；指向不存在/类型不匹配的评论时后端静默降级为顶层 */
  parentId?: number;
}

/** 新增歌单评论请求体（后端 CommentPlaylistDTO）；契约 §3.4 新增可选 parentId */
export interface AddPlaylistCommentRequest {
  playlistId: number;
  content: string;
  parentId?: number;
}

export interface AddCommentRequest {
  songId?: number;
  playlistId?: number;
  content: string;
}

export interface FeedbackRequest {
  content: string;
}

// ========== 用户歌单请求体（契约 §3.3） ==========

/** 创建歌单；isPublic 缺省为 1（公开） */
export interface CreatePlaylistRequest {
  title: string;
  coverUrl?: string;
  introduction?: string;
  isPublic?: number;
}

/** 更新歌单：只传要改的字段 */
export interface UpdatePlaylistRequest {
  playlistId: number;
  title?: string;
  introduction?: string;
  isPublic?: number;
}

/** 歌单加歌 / 移歌（重复加同一首后端静默忽略） */
export interface PlaylistSongsRequest {
  playlistId: number;
  songIds: number[];
}

/** 歌单排序：按数组顺序写 sort_order，**必须传完整列表**否则顺序会乱 */
export interface SortPlaylistSongsRequest {
  playlistId: number;
  songIds: number[];
}

/** 批量按 id 取歌（POST，入参顺序即返回顺序，自动去重、跳过不存在的 id） */
export interface SongsByIdsRequest {
  songIds: number[];
}

// ========== 查询条件（字段名与后端 DTO 一致） ==========

export interface PageQuery {
  pageNum: number;
  pageSize: number;
}

export interface SongQuery extends PageQuery {
  songName?: string;
  artistName?: string;
  album?: string;
}

/** 后端字段为 artistName（不是 name） */
export interface ArtistQuery extends PageQuery {
  artistName?: string;
  gender?: number;
  area?: string;
}

export interface PlaylistQuery extends PageQuery {
  title?: string;
  style?: string;
}

/** 播放历史查询（对应后端 PlayHistoryDTO；keyword 匹配歌名 / 歌手 / 专辑） */
export interface PlayHistoryQuery extends PageQuery {
  keyword?: string;
}

/** 专辑查询（/album/getAllAlbums） */
export interface AlbumQuery extends PageQuery {
  keyword?: string;
  artistId?: number;
}

/** 风格歌曲查询（/genre/getSongsByStyle） */
export interface StyleSongsQuery extends PageQuery {
  styleId: number;
}

/** 全局搜索查询（/search/globalSearch） */
export interface GlobalSearchQuery {
  keyword: string;
  /** all | song | artist | album | playlist */
  type?: string;
  pageNum?: number;
  pageSize?: number;
  /** 仅 type=all 生效，每组条数，默认 5，上限 20 */
  groupSize?: number;
}

/**
 * URL 查询参数（显式声明，满足 ArkTS 对象字面量规范）
 *
 * ⚠ 新增任何字段都必须同步 `HttpUtil.buildFullUrl` 的 pushParam 白名单，
 * 否则参数会被**静默丢弃**（后端用默认值返回，看起来"正常"）。
 * tools/verify.py 的 C4 会校验两者一一对应。
 */
export interface UrlParams {
  email?: string;
  songId?: string;
  playlistId?: string;
  content?: string;
  quality?: string;
  level?: string;
  pageNum?: string;
  pageSize?: string;
  type?: string;
  keyword?: string;
  /** 契约新增：榜单/随机/相似/热搜的条数上限 */
  limit?: string;
  /** 契约新增：风格浏览 */
  styleId?: string;
  /** 契约新增：专辑列表按歌手过滤 */
  artistId?: string;
  /** 契约新增：听歌报告周期 week|month|year */
  period?: string;
  /** 契约新增：全局搜索 type=all 时每组条数 */
  groupSize?: string;
}

// ========== 网络请求配置 ==========


export interface RequestConfig {
  url: string;
  method: string;
  params?: UrlParams;
  data?: object;
  headers?: Record<string, string>;
  timeout?: number;
}

/** 页面导航参数 */
export interface NavParams {
  playlistId?: number;
  artistId?: number;
  songId?: number;
  albumId?: number;
  /** 跳转过来的对象名（如"某歌手的专辑"页面标题用），不是接口字段 */
  artistName?: string;
  styleId?: number;
  styleName?: string;
  userId?: number;
  /** RankPage 的榜单类型 hot|new|daily|weekly|all */
  rankType?: string;
}

// ========== 播放器枚举 ==========

export enum PlayMode {
  ORDER = 0,
  SHUFFLE = 1,
  LOOP = 2,
  SINGLE = 3
}

export enum PlayerState {
  IDLE = 0,
  PLAYING = 1,
  PAUSED = 2,
  STOPPED = 3,
  COMPLETED = 4,
  ERROR = 5
}

/**
 * 归一化分页列表（ArkTS 不支持泛型函数，故按业务类型提供显式重载）。
 *
 * 后端在无数据时返回 Result.success("未找到相关数据", new PageResult<>(0L, null))，
 * 即 data 非 null 但 items 为 null；直接 .forEach / .length 会抛 TypeError。
 * 统一经由此组函数取值，null / undefined 一律归一为空数组。
 */
export function songItems(data: PageData<Song> | null | undefined): Song[] {
  if (data === null || data === undefined || data.items === null || data.items === undefined) {
    return [];
  }
  return data.items;
}

export function artistItems(data: PageData<Artist> | null | undefined): Artist[] {
  if (data === null || data === undefined || data.items === null || data.items === undefined) {
    return [];
  }
  return data.items;
}

export function playlistItems(data: PageData<Playlist> | null | undefined): Playlist[] {
  if (data === null || data === undefined || data.items === null || data.items === undefined) {
    return [];
  }
  return data.items;
}

export function historyItems(data: PageData<PlayHistory> | null | undefined): PlayHistory[] {
  if (data === null || data === undefined || data.items === null || data.items === undefined) {
    return [];
  }
  return data.items;
}

export function userCommentItems(data: PageData<UserComment> | null | undefined): UserComment[] {
  if (data === null || data === undefined || data.items === null || data.items === undefined) {
    return [];
  }
  return data.items;
}

/** 评论列表（/comment/getCommentReplies 等返回 PageResult<CommentVO>） */
export function commentItems(data: PageData<Comment> | null | undefined): Comment[] {
  if (data === null || data === undefined || data.items === null || data.items === undefined) {
    return [];
  }
  return data.items;
}

/** 专辑列表（/album/getAllAlbums 返回 PageResult<AlbumVO>） */
export function albumItems(data: PageData<Album> | null | undefined): Album[] {
  if (data === null || data === undefined || data.items === null || data.items === undefined) {
    return [];
  }
  return data.items;
}

/** 分页总数：后端可能返回 null */
export function pageTotal(data: PageData<Object> | null | undefined): number {
  if (data === null || data === undefined || data.total === null || data.total === undefined) {
    return 0;
  }
  return data.total;
}

/** 业务成功码 */
export function isSuccess(code: number): boolean {
  return code === 0;
}