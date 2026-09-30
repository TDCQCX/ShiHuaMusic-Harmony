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
  private static baseUrl: string = 'http://192.168.31.83:8080';
  private static imageBaseUrl: string = 'http://192.168.31.83:9000';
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
    if (statusCode < 200 || statusCode >= 300) {
      throw new Error('请求失败（HTTP ' + statusCode.toString() + '）');
    }
    let result: ApiResult<T>;
    try {
      result = JSON.parse(body) as ApiResult<T>;
    } catch (error) {
      throw new Error('服务端返回数据格式异常');
    }
    if (result.code === 401) {
      HttpUtil.handleUnauthorized();
      throw new Error('登录已过期，请重新登录');
    }
    return result;
  }

  /**
   * 处理资源 URL（图片 / 音频）
   * 后端返回完整地址（如 MinIO）时原样使用；
   * 仅当接口返回相对路径时才拼接图片服务器地址。
   */
  static processImageUrl(url: string): string {
    if (!url) {
      return '';
    }
    if (url.startsWith('http://') || url.startsWith('https://')) {
      return url;
    }
    const cleanPath = url.startsWith('/') ? url : '/' + url;
    return HttpUtil.imageBaseUrl + cleanPath;
  }

  private static pushParam(parts: string[], key: string, value?: string): void {
    if (value !== undefined && value !== null) {
      parts.push(encodeURIComponent(key) + '=' + encodeURIComponent(value));
    }
  }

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
        return message;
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