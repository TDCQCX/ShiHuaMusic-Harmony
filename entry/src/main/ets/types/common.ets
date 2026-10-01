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

/** 分页结构（对应 PageResult） */
export interface PageData<T> {
  total: number;
  items: T[];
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
}

/** 评论（对应 CommentVO） */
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
  comments: Comment[];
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
}

/** 歌单详情（对应 PlaylistDetailVO，收藏状态字段为 likeStatus） */
export interface PlaylistDetail {
  playlistId: number;
  title: string;
  coverUrl: string | null;
  introduction: string | null;
  songs: Song[];
  likeStatus: number;
  comments: Comment[];
}

/** 歌手（对应 ArtistVO） */
export interface Artist {
  artistId: number;
  artistName: string;
  avatar: string | null;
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

/** 新增歌曲评论请求体（后端 CommentSongDTO） */
export interface AddSongCommentRequest {
  songId: number;
  content: string;
}

/** 新增歌单评论请求体（后端 CommentPlaylistDTO） */
export interface AddPlaylistCommentRequest {
  playlistId: number;
  content: string;
}

export interface AddCommentRequest {
  songId?: number;
  playlistId?: number;
  content: string;
}

export interface FeedbackRequest {
  content: string;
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

/** URL 查询参数（显式声明，满足 ArkTS 对象字面量规范） */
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