/**
 * 网络请求工具
 *
 * 统一：baseUrl、Token 注入、401 处理、超时控制、错误文案归一化。
 *
 * 说明：鸿蒙 @ohos.net.http 的 RequestMethod 枚举不含 PATCH，
 * 而后端存在多个 @PatchMapping 接口（重置密码、评论点赞、修改头像等），
 * 因此 PATCH 请求改由 @kit.RemoteCommunicationKit（rcp）发起，
 * 其余方法仍使用 http 模块。
 */
import http from '@ohos.net.http';
import { rcp } from '@kit.RemoteCommunicationKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { StorageUtil } from './StorageUtil';
import { ApiResult, RequestConfig, UrlParams } from '../types/common';

export class HttpUtil {
  /** 默认服务端地址（可在「我的-服务器设置」中修改） */
  private static baseUrl: string = 'http://192.168.31.82:8080';
  private static imageBaseUrl: string = 'http://192.168.31.82:9000';
  private static token: string = '';
  private static readonly DEFAULT_TIMEOUT: number = 15000;
  /** 401 事件计数，供界面层监听并跳转登录 */
  private static readonly UNAUTHORIZED_KEY: string = 'unauthorizedTick';

  /**
   * 启动时读取已保存的服务器配置
   */
  static async loadServerConfig(): Promise<void> {
    const savedBaseUrl = await StorageUtil.getString('server_base_url', '');
    if (savedBaseUrl) {
      HttpUtil.baseUrl = savedBaseUrl;
    }
    const savedImageBaseUrl = await StorageUtil.getString('server_image_base_url', '');
    if (savedImageBaseUrl) {
      HttpUtil.imageBaseUrl = savedImageBaseUrl;
    }
  }

  /**
   * 保存服务器配置并立即生效
   */
  static async saveServerConfig(baseUrl: string, imageBaseUrl: string): Promise<void> {
    HttpUtil.baseUrl = HttpUtil.normalizeBaseUrl(baseUrl);
    HttpUtil.imageBaseUrl = HttpUtil.normalizeBaseUrl(imageBaseUrl);
    await StorageUtil.putString('server_base_url', HttpUtil.baseUrl);
    await StorageUtil.putString('server_image_base_url', HttpUtil.imageBaseUrl);
  }

  /** 去掉结尾多余的 '/'，避免拼出 '//' */
  private static normalizeBaseUrl(url: string): string {
    let value: string = url.trim();
    while (value.endsWith('/')) {
      value = value.substring(0, value.length - 1);
    }
    return value;
  }

  static setBaseUrl(url: string): void {
    HttpUtil.baseUrl = HttpUtil.normalizeBaseUrl(url);
  }

  static getBaseUrl(): string {
    return HttpUtil.baseUrl;
  }

  static setImageBaseUrl(url: string): void {
    HttpUtil.imageBaseUrl = HttpUtil.normalizeBaseUrl(url);
  }

  static getImageBaseUrl(): string {
    return HttpUtil.imageBaseUrl;
  }

  static setToken(token: string): void {
    // 统一存储裸 token：历史版本可能写入过带 'Bearer ' 前缀的值
    HttpUtil.token = token.startsWith('Bearer ') ? token.substring(7) : token;
  }

  static getToken(): string {
    return HttpUtil.token;
  }

  static clearToken(): void {
    HttpUtil.token = '';
  }

  /** 是否已持有登录凭证 */
  static hasToken(): boolean {
    return HttpUtil.token.length > 0;
  }

  /**
   * 统一请求入口
   */
  static async request<T>(config: RequestConfig): Promise<ApiResult<T>> {
    const method: string = config.method.toUpperCase();
    if (method === 'PATCH') {
      return HttpUtil.patchRequest<T>(config);
    }
    return HttpUtil.httpRequest<T>(config);
  }

  static async get<T>(url: string, params?: UrlParams): Promise<ApiResult<T>> {
    return HttpUtil.request<T>({ url: url, method: 'GET', params: params });
  }

  static async post<T>(url: string, data?: object, params?: UrlParams): Promise<ApiResult<T>> {
    return HttpUtil.request<T>({ url: url, method: 'POST', data: data, params: params });
  }

  static async put<T>(url: string, data?: object): Promise<ApiResult<T>> {
    return HttpUtil.request<T>({ url: url, method: 'PUT', data: data });
  }

  static async patch<T>(url: string, data?: object): Promise<ApiResult<T>> {
    return HttpUtil.request<T>({ url: url, method: 'PATCH', data: data });
  }

  static async delete<T>(url: string, params?: UrlParams): Promise<ApiResult<T>> {
    return HttpUtil.request<T>({ url: url, method: 'DELETE', params: params });
  }

  /**
   * 带请求体的 DELETE。
   *
   * 契约 §3.3 的 `removeSongFromPlaylist` 后端用的是 `@RequestBody`，
   * 参数在 body 里而不是 query —— 走 params 会静默丢参数（C4 白名单只处理 query）。
   */
  static async deleteWithBody<T>(url: string, data: object): Promise<ApiResult<T>> {
    return HttpUtil.request<T>({ url: url, method: 'DELETE', data: data });
  }

  /**
   * 构造「只有 limit」的 query 参数。
   *
   * 契约里一批接口（getHotSongs / getNewSongs / getPlayRank / getRandomSongs /
   * getSimilarSongs / getHotKeywords / getRecentFrequent / getListenRank）
   * 都只吃一个 limit，这里统一出口，避免各处重复写对象字面量。
   */
  static limitParams(limit?: number): UrlParams | undefined {
    if (limit === undefined) {
      return undefined;
    }
    const params: UrlParams = { limit: limit.toString() };
    return params;
  }

  /**
   * http 模块实现（GET / POST / PUT / DELETE）
   */
  private static async httpRequest<T>(config: RequestConfig): Promise<ApiResult<T>> {
    const httpRequest = http.createHttp();
    try {
      const options: http.HttpRequestOptions = {
        method: HttpUtil.mapMethod(config.method),
        header: HttpUtil.buildHeaders(config.headers),
        extraData: config.data,
        expectDataType: http.HttpDataType.STRING,
        connectTimeout: config.timeout ?? HttpUtil.DEFAULT_TIMEOUT,
        readTimeout: config.timeout ?? HttpUtil.DEFAULT_TIMEOUT
      };
      const response = await httpRequest.request(HttpUtil.buildFullUrl(config.url, config.params), options);
      return HttpUtil.handleResponse<T>(response.responseCode, response.result as string);
    } catch (error) {
      throw new Error(HttpUtil.getErrorMessage(error as BusinessError));
    } finally {
      httpRequest.destroy();
    }
  }

  /**
   * rcp 模块实现（仅 PATCH）：http 模块的 RequestMethod 不含 PATCH，
   * 若用 POST + 覆写头模拟，后端 Spring @PatchMapping 不会匹配。
   */
  private static async patchRequest<T>(config: RequestConfig): Promise<ApiResult<T>> {
    let session: rcp.Session;
    try {
      session = rcp.createSession();
    } catch (error) {
      throw new Error('无法建立网络连接，请稍后重试');
    }
    try {
      const headers: rcp.RequestHeaders = HttpUtil.buildRcpHeaders(config.headers);
      const request = new rcp.Request(
        HttpUtil.buildFullUrl(config.url, config.params),
        'PATCH',
        headers,
        config.data !== undefined ? JSON.stringify(config.data) : undefined
      );
      const response = await session.fetch(request);
      const body: string = response.toString() ?? '';
      return HttpUtil.handleResponse<T>(response.statusCode, body);
    } catch (error) {
      throw new Error(HttpUtil.getErrorMessage(error as BusinessError));
    } finally {
      session.close();
    }
  }

  /**
   * 统一解析响应：处理 401、业务错误码与非法 JSON
   */
  private static handleResponse<T>(statusCode: number, body: string): ApiResult<T> {
    if (statusCode === 401) {
      HttpUtil.handleUnauthorized();
      throw new Error('登录已过期，请重新登录');
    }
    let result: ApiResult<T> | null = null;
    if (body && body.length > 0) {
      try {
        result = JSON.parse(body) as ApiResult<T>;
      } catch (error) {
        result = null;
      }
    }
    if (statusCode < 200 || statusCode >= 300) {
      // 部分接口的校验失败会返回 HTTP 400 + 标准 Result（例：修改密码的 @Pattern 校验），
      // 这里优先透出后端 message，避免用户只看到「请求失败（HTTP 400）」。
      if (result !== null && result.message && result.message.length > 0) {
        throw new Error(result.message);
      }
      throw new Error('请求失败（HTTP ' + statusCode.toString() + '）');
    }
    if (result === null) {
      throw new Error('服务端返回数据格式异常');
    }
    if (result.code === 401) {
      HttpUtil.handleUnauthorized();
      throw new Error('登录已过期，请重新登录');
    }
    return result;
  }

  /**
   * 媒体地址处理（对齐小程序 utils/url.js 的策略）
   *
   * 后端数据库里存的是固定绝对地址（例如 http://192.168.31.83:9000/...），
   * 换机器或换网段后那些地址会失效，因此这里「按需改写」：
   *   1) 已指向配置的 imageBaseUrl -> 保留主机与路径，仅做最小转义
   *   2) 指向其它主机（历史数据里的 127.0.0.1 / 旧局域网 IP）-> 只换协议与主机，
   *      保留 path 与 query
   *   3) 相对路径 -> 拼接 imageBaseUrl
   *
   * @param url 后端返回的地址
   * @param asImage 是否作为图片使用（追加 Content-Type 覆写，绕过 MinIO
   *                对无扩展名封面返回 application/octet-stream 导致图片不渲染的问题）
   */
  static mediaUrl(url: string | null | undefined, asImage: boolean = false): string {
    if (url === null || url === undefined) {
      return '';
    }
    const value: string = url.trim();
    if (!value) {
      return '';
    }
    let result: string;
    if (HttpUtil.isUnderFileBase(value)) {
      result = HttpUtil.escapeUrl(value);
    } else {
      const schemeIndex: number = value.indexOf('://');
      if (schemeIndex !== -1) {
        const pathStart: number = value.indexOf('/', schemeIndex + 3);
        result = pathStart === -1
          ? HttpUtil.fileBase() + '/'
          : HttpUtil.escapeUrl(HttpUtil.fileBase() + HttpUtil.normalizePath(value.substring(pathStart)));
      } else {
        result = HttpUtil.escapeUrl(HttpUtil.fileBase() + HttpUtil.normalizePath(value));
      }
    }
    return asImage ? HttpUtil.withImageContentType(result) : result;
  }

  /**
   * 兼容入口：保留原方法名，内部委托给 mediaUrl（按图片处理）
   */
  static processImageUrl(url: string): string {
    return HttpUtil.mediaUrl(url, true);
  }

  /** 去掉配置地址末尾的斜杠 */
  private static fileBase(): string {
    let base: string = HttpUtil.imageBaseUrl;
    while (base.endsWith('/')) {
      base = base.substring(0, base.length - 1);
    }
    return base;
  }

  /** 合并路径中的重复斜杠，并确保以 / 开头 */
  private static normalizePath(path: string): string {
    if (!path) {
      return '/';
    }
    const value: string = path.startsWith('/') ? path : '/' + path;
    return value.replace(/\/{2,}/g, '/');
  }

  /** 是否疑似图片：非音视频扩展名即视为图片 */
  private static looksLikeImage(url: string): boolean {
    if (!url) {
      return false;
    }
    const lower: string = url.toLowerCase();
    const media: RegExp = /\.(mp3|m4a|aac|wav|flac|ogg|mp4|mov|avi|webm)(\?|$)/;
    return !media.test(lower);
  }

  /** 给图片地址追加 MinIO Content-Type 覆写参数（已带则跳过） */
  private static withImageContentType(url: string): string {
    if (!HttpUtil.looksLikeImage(url)) {
      return url;
    }
    if (url.indexOf('response-content-type=') !== -1) {
      return url;
    }
    return url + (url.indexOf('?') === -1 ? '?' : '&') + 'response-content-type=image/jpeg';
  }

  /**
   * 最小转义：只处理会破坏 URL 结构的字符。
   * 注意不要整体 encodeURI —— 那样会把已编码的 % 变成 %25 导致 404。
   */
  private static escapeUrl(url: string): string {
    if (!url) {
      return url;
    }
    return url
      .replace(/ /g, '%20')
      .replace(/"/g, '%22')
      .replace(/</g, '%3C')
      .replace(/>/g, '%3E')
      .replace(/`/g, '%60')
      .replace(/\|/g, '%7C')
      .replace(/\^/g, '%5E')
      .replace(/\{/g, '%7B')
      .replace(/\}/g, '%7D')
      .replace(/\[/g, '%5B')
      .replace(/\]/g, '%5D');
  }

  /** 地址是否已指向配置的媒体服务 */
  private static isUnderFileBase(url: string): boolean {
    const base: string = HttpUtil.fileBase();
    return url === base || url.indexOf(base + '/') === 0;
  }

  private static pushParam(parts: string[], key: string, value?: string): void {
    if (value !== undefined && value !== null) {
      parts.push(encodeURIComponent(key) + '=' + encodeURIComponent(value));
    }
  }

  /**
   * 拼接完整 URL。
   *
   * ⚠ **只转发下面白名单里的 query 参数**：不在名单里的 UrlParams 字段会被直接丢弃，
   * 请求能发出去、后端用默认值返回，看起来"正常"但参数其实没生效
   * （历史踩坑：getUserComments 的分页参数丢过一次）。
   * 新增任何 query 参数，**必须同时改 types/common.ets 的 UrlParams 接口和这里**。
   * tools/verify.py 的 C4 会校验两处一一对应。
   */
  private static buildFullUrl(url: string, params?: UrlParams): string {
    const base: string = url.startsWith('http://') || url.startsWith('https://')
      ? url
      : HttpUtil.baseUrl + url;
    if (!params) {
      return base;
    }
    const parts: string[] = [];
    HttpUtil.pushParam(parts, 'email', params.email);
    HttpUtil.pushParam(parts, 'songId', params.songId);
    HttpUtil.pushParam(parts, 'playlistId', params.playlistId);
    HttpUtil.pushParam(parts, 'content', params.content);
    HttpUtil.pushParam(parts, 'quality', params.quality);
    HttpUtil.pushParam(parts, 'level', params.level);
    HttpUtil.pushParam(parts, 'pageNum', params.pageNum);
    HttpUtil.pushParam(parts, 'pageSize', params.pageSize);
    HttpUtil.pushParam(parts, 'type', params.type);
    HttpUtil.pushParam(parts, 'keyword', params.keyword);
    HttpUtil.pushParam(parts, 'limit', params.limit);
    HttpUtil.pushParam(parts, 'styleId', params.styleId);
    HttpUtil.pushParam(parts, 'artistId', params.artistId);
    HttpUtil.pushParam(parts, 'period', params.period);
    HttpUtil.pushParam(parts, 'groupSize', params.groupSize);
    if (parts.length === 0) {
      return base;
    }
    const separator: string = base.includes('?') ? '&' : '?';
    return base + separator + parts.join('&');
  }

  private static buildHeaders(customHeaders?: Record<string, string>): Record<string, string> {
    const headers: Record<string, string> = {
      'Content-Type': 'application/json'
    };
    if (customHeaders) {
      Object.keys(customHeaders).forEach((key: string) => {
        headers[key] = customHeaders[key];
      });
    }
    if (HttpUtil.token) {
      // 后端 UserServiceImpl.logout / updateUserPassword 直接对请求头原值做 Redis delete，
      // 而 LoginInterceptor 会自动剥掉 'Bearer ' 前缀再校验。
      // 因此这里必须发送【裸 token】，否则退出登录删不掉服务端会话。
      headers['Authorization'] = HttpUtil.token;
    }
    return headers;
  }

  private static buildRcpHeaders(customHeaders?: Record<string, string>): rcp.RequestHeaders {
    const headers: rcp.RequestHeaders = {
      'content-type': 'application/json'
    };
    if (customHeaders) {
      Object.keys(customHeaders).forEach((key: string) => {
        headers[key.toLowerCase()] = customHeaders[key];
      });
    }
    if (HttpUtil.token) {
      // 同 buildHeaders：PATCH 走 rcp，同样必须发送裸 token
      headers['authorization'] = HttpUtil.token;
    }
    return headers;
  }

  private static mapMethod(method: string): http.RequestMethod {
    switch (method.toUpperCase()) {
      case 'POST':
        return http.RequestMethod.POST;
      case 'PUT':
        return http.RequestMethod.PUT;
      case 'DELETE':
        return http.RequestMethod.DELETE;
      case 'GET':
      default:
        return http.RequestMethod.GET;
    }
  }

  private static handleUnauthorized(): void {
    HttpUtil.clearToken();
    const current = AppStorage.get<number>(HttpUtil.UNAUTHORIZED_KEY);
    AppStorage.setOrCreate(HttpUtil.UNAUTHORIZED_KEY, (current ?? 0) + 1);
  }

  /**
   * 错误文案归一化：面向用户，不暴露底层堆栈
   */
  /**
   * 去掉服务端参数校验消息里的 Java 字段名前缀。
   *
   * 后端 BindingResult 产生的文案形如
   *   "oldPassword: 密码格式不正确; newPassword: 密码格式不正确"
   * 其中字段名对用户没有意义，这里仅保留中文说明，避免界面出现英文字段名。
   * 若清洗后为空则原样返回，确保不会因规则不匹配而丢消息。
   */
  private static normalizeServerMessage(message: string): string {
    const fieldPrefix: RegExp = /(^|;\s*)[A-Za-z][A-Za-z0-9_]*:\s*/g;
    const stripped: string = message.replace(fieldPrefix, '$1').trim();
    if (stripped.length === 0) {
      return message;
    }
    // 同一句提示可能因多个字段重复（如 newPassword / repeatPassword 规则相同），去重后再展示
    const parts: string[] = stripped.split(';');
    const unique: string[] = [];
    parts.forEach((part: string) => {
      const item: string = part.trim();
      if (item.length > 0 && !unique.includes(item)) {
        unique.push(item);
      }
    });
    const cleaned: string = unique.join('; ');
    return cleaned.length > 0 ? cleaned : message;
  }

  private static getErrorMessage(error: BusinessError | Error): string {
    if (error instanceof Error) {
      const message: string = error.message ?? '';
      if (message.includes('401') || message.includes('登录已过期')) {
        return '登录已过期，请重新登录';
      }
      if (message.includes('format') || message.includes('JSON')) {
        return '服务端返回数据格式异常';
      }
      if (message.length > 0 && message.length < 60 && !message.includes('BusinessError')) {
        return HttpUtil.normalizeServerMessage(message);
      }
    }
    const code: number = (error as BusinessError).code ?? -1;
    if (code === 2300028 || code === 1007900028) {
      return '请求超时，请稍后重试';
    }
    if (code === 2300006 || code === 1007900006) {
      return '无法解析服务器地址，请检查服务器配置';
    }
    if (code === 2300007 || code === 1007900007) {
      return '无法连接服务器，请检查网络与服务端状态';
    }
    return '网络请求失败，请稍后重试';
  }
}