/**
 * 设计系统（Design Tokens）
 *
 * 配色：以「海盐青」为主色（Teal 家族），中性灰为底，
 * 珊瑚红作为收藏/警示强调色；全应用不使用紫色渐变。
 *
 * 统一提供：色彩、间距、圆角、字号、阴影、动效时长与曲线等 token，
 * 所有页面与组件均从这里取值，保证视觉一致。
 */
import { StorageUtil } from './StorageUtil';

export enum ThemeType {
  LIGHT = 'light',
  DARK = 'dark',
  AUTO = 'auto'
}

export interface ThemeColors {
  /** 品牌主色 */
  primary: string;
  /** 主色深变体（按压、渐变收尾） */
  primaryVariant: string;
  /** 主色浅底（标签、徽标背景） */
  primarySoft: string;
  /** 主色之上的前景色 */
  onPrimary: string;
  /** 收藏 / 强调色 */
  accent: string;
  /** 页面底色 */
  background: string;
  /** 卡片 / 浮层底色 */
  surface: string;
  /** 卡片内的次级容器底色 */
  surfaceVariant: string;
  /** 主文字 */
  textPrimary: string;
  /** 次级文字 */
  textSecondary: string;
  /** 提示文字 */
  textHint: string;
  /** 分割线 */
  divider: string;
  /** 遮罩 */
  overlay: string;
  /** 成功色 */
  success: string;
  /** 错误色 */
  error: string;
}

export interface SpacingConfig {
  xs: number;
  sm: number;
  md: number;
  lg: number;
  xl: number;
}

export interface BorderRadiusConfig {
  sm: number;
  md: number;
  lg: number;
  xl: number;
  full: number;
}

export interface FontSizeConfig {
  xs: number;
  sm: number;
  md: number;
  lg: number;
  xl: number;
  xxl: number;
}

export interface ThemeConfig {
  name: string;
  colors: ThemeColors;
  spacing: SpacingConfig;
  borderRadius: BorderRadiusConfig;
  fontSize: FontSizeConfig;
}

/** 动效时长（毫秒），统一节奏，避免各处随手写数字 */
export class Motion {
  static readonly FAST: number = 160;
  static readonly NORMAL: number = 260;
  static readonly SLOW: number = 380;
  static readonly SLOWER: number = 520;
  /** 页面进出场 */
  static readonly PAGE: number = 280;
  /** 列表逐项入场间隔 */
  static readonly STAGGER: number = 36;
  /** 高频律动帧（频谱 / 唱片旋转插值） */
  static readonly PULSE: number = 90;
}

/** 布局常量 */
export class Layout {
  static readonly HEADER_HEIGHT: number = 56;
  /** 迷你播放器高度 */
  static readonly PLAYER_HEIGHT: number = 64;
  /** 底部导航高度 */
  static readonly TAB_BAR_HEIGHT: number = 60;
  /** 迷你播放器悬浮时距底部的偏移 */
  static readonly PLAYER_BOTTOM_OFFSET: number = 70;
  /**
   * 主 Tab 页面（发现 / 全部音乐 / 我的）列表底部预留高度：
   * 迷你播放器（约 96）+ 底部导航（60）+ 间距，避免最后一条被遮挡。
   */
  static readonly LIST_BOTTOM_INSET: number = 176;
  /** 二级详情页底部留白（含迷你播放器） */
  static readonly PAGE_BOTTOM_INSET: number = 112;
  /** 页面左右安全边距 */
  static readonly PAGE_PADDING: number = 16;
}

export class ThemeUtil {
  static readonly DEFAULT_PRIMARY: string = '#0EA5A5';

  private static currentTheme: ThemeType = ThemeType.AUTO;
  private static customPrimary: string = ThemeUtil.DEFAULT_PRIMARY;
  private static systemDark: boolean = false;
  private static initialized: boolean = false;
  private static listeners: ((theme: ThemeType) => void)[] = [];

  static readonly LIGHT: ThemeConfig = {
    name: 'light',
    colors: {
      primary: '#0EA5A5',
      primaryVariant: '#0B8383',
      primarySoft: '#E1F6F5',
      onPrimary: '#FFFFFF',
      accent: '#FF6B61',
      background: '#F4F7F8',
      surface: '#FFFFFF',
      surfaceVariant: '#EEF3F4',
      textPrimary: '#10181A',
      textSecondary: '#54666B',
      textHint: '#93A4A8',
      divider: '#E7EEEF',
      overlay: 'rgba(10, 20, 22, 0.45)',
      success: '#12A150',
      error: '#DC3B3B'
    },
    spacing: { xs: 4, sm: 8, md: 16, lg: 24, xl: 32 },
    borderRadius: { sm: 10, md: 14, lg: 20, xl: 28, full: 999 },
    fontSize: { xs: 12, sm: 14, md: 16, lg: 18, xl: 22, xxl: 26 }
  };

  static readonly DARK: ThemeConfig = {
    name: 'dark',
    colors: {
      primary: '#2DD4CF',
      primaryVariant: '#20AFAB',
      primarySoft: '#123637',
      onPrimary: '#04211F',
      accent: '#FF7B72',
      background: '#0C1214',
      surface: '#151D1F',
      surfaceVariant: '#1D2729',
      textPrimary: '#F1F5F6',
      textSecondary: '#A7B6B9',
      textHint: '#6C7B7F',
      divider: '#232E30',
      overlay: 'rgba(0, 0, 0, 0.66)',
      success: '#3DD68C',
      error: '#FF6B6B'
    },
    spacing: { xs: 4, sm: 8, md: 16, lg: 24, xl: 32 },
    borderRadius: { sm: 10, md: 14, lg: 20, xl: 28, full: 999 },
    fontSize: { xs: 12, sm: 14, md: 16, lg: 18, xl: 22, xxl: 26 }
  };

  static async init(): Promise<void> {
    if (ThemeUtil.initialized) {
      return;
    }
    ThemeUtil.initialized = true;
    const savedTheme = await StorageUtil.getString('theme_type', ThemeType.AUTO);
    ThemeUtil.currentTheme = savedTheme as ThemeType;
    const savedPrimary = await StorageUtil.getString('theme_primary', ThemeUtil.DEFAULT_PRIMARY);
    ThemeUtil.customPrimary = savedPrimary;
    ThemeUtil.systemDark = await StorageUtil.getBoolean('system_dark', false);
  }

  /**
   * 同步系统深色模式（由 Ability 配置回调调用）
   * 仅在「跟随系统」模式下需要立即刷新界面。
   */
  static setSystemDark(isDark: boolean): void {
    if (ThemeUtil.systemDark === isDark) {
      return;
    }
    ThemeUtil.systemDark = isDark;
    StorageUtil.putBoolean('system_dark', isDark);
    if (ThemeUtil.currentTheme === ThemeType.AUTO) {
      ThemeUtil.notifyListeners();
      ThemeUtil.bumpVersion();
    }
  }

  static isDarkMode(): boolean {
    return ThemeUtil.systemDark;
  }

  static isDark(): boolean {
    return ThemeUtil.getCurrentThemeConfig().name === 'dark';
  }

  static getCurrentTheme(): ThemeType {
    return ThemeUtil.currentTheme;
  }

  static async setTheme(theme: ThemeType): Promise<void> {
    ThemeUtil.currentTheme = theme;
    await StorageUtil.putString('theme_type', theme);
    ThemeUtil.notifyListeners();
    ThemeUtil.bumpVersion();
  }

  static getCurrentThemeConfig(): ThemeConfig {
    const darkActive: boolean = ThemeUtil.currentTheme === ThemeType.DARK ||
      (ThemeUtil.currentTheme === ThemeType.AUTO && ThemeUtil.isDarkMode());
    return darkActive ? ThemeUtil.DARK : ThemeUtil.LIGHT;
  }

  static async setPrimary(color: string): Promise<void> {
    ThemeUtil.customPrimary = color;
    await StorageUtil.putString('theme_primary', color);
    ThemeUtil.notifyListeners();
    ThemeUtil.bumpVersion();
  }

  static getPrimary(): string {
    return ThemeUtil.customPrimary;
  }

  /**
   * 提升全局主题版本号，驱动所有订阅组件刷新
   */
  private static bumpVersion(): void {
    const current = AppStorage.get<number>('themeVersion');
    AppStorage.setOrCreate('themeVersion', (current ?? 0) + 1);
  }

  /** 主动触发一次全局重建（用于主题切换） */
  static refresh(): void {
    ThemeUtil.bumpVersion();
  }

  static getColor(colorName: string): string {
    const colors = ThemeUtil.getCurrentThemeConfig().colors;
    switch (colorName) {
      case 'primary':
        return ThemeUtil.customPrimary;
      case 'primaryVariant':
        return colors.primaryVariant;
      case 'primarySoft':
        return colors.primarySoft;
      case 'onPrimary':
        return colors.onPrimary;
      case 'accent':
        return colors.accent;
      case 'background':
        return colors.background;
      case 'surface':
        return colors.surface;
      case 'surfaceVariant':
        return colors.surfaceVariant;
      case 'textPrimary':
        return colors.textPrimary;
      case 'textSecondary':
        return colors.textSecondary;
      case 'textHint':
        return colors.textHint;
      case 'divider':
        return colors.divider;
      case 'overlay':
        return colors.overlay;
      case 'success':
        return colors.success;
      case 'error':
        return colors.error;
      default:
        return colors.primary;
    }
  }

  /**
   * 品牌渐变（青色系，非紫色）：用于启动页等大面积视觉
   */
  static getBrandGradient(): Array<[string, number]> {
    if (ThemeUtil.isDark()) {
      return [['#0A3F42', 0.0], ['#0C5B5E', 0.55], ['#08292B', 1.0]];
    }
    return [['#12B5B0', 0.0], ['#0B8383', 0.58], ['#0A4E56', 1.0]];
  }

  /**
   * 卡片柔和渐变（很浅，用于 Hero 卡片背景）
   */
  static getSoftGradient(): Array<[string, number]> {
    if (ThemeUtil.isDark()) {
      return [['#17393B', 0.0], ['#151D1F', 1.0]];
    }
    return [['#E1F6F5', 0.0], ['#FFFFFF', 1.0]];
  }

  /** 统一阴影：level 0-3 */
  static elevation(level: number): ShadowOptions {
    if (ThemeUtil.isDark()) {
      const radiusDark = level <= 0 ? 0 : 4 + level * 4;
      return {
        radius: radiusDark,
        color: 'rgba(0, 0, 0, ' + (0.24 + level * 0.08).toFixed(2) + ')',
        offsetY: level * 2
      };
    }
    const radiusLight = level <= 0 ? 0 : 4 + level * 5;
    return {
      radius: radiusLight,
      color: 'rgba(16, 40, 44, ' + (0.05 + level * 0.02).toFixed(2) + ')',
      offsetY: level * 2 + 1
    };
  }

  /** 主色半透明（水波纹、标签底色等） */
  static primaryAlpha(alpha: number): string {
    return ThemeUtil.hexToRgba(ThemeUtil.customPrimary, alpha);
  }

  static hexToRgba(hex: string, alpha: number): string {
    let value: string = hex.replace('#', '');
    if (value.length === 3) {
      value = value[0] + value[0] + value[1] + value[1] + value[2] + value[2];
    }
    if (value.length !== 6) {
      return 'rgba(14, 165, 165, ' + alpha.toString() + ')';
    }
    const r: number = parseInt(value.substring(0, 2), 16);
    const g: number = parseInt(value.substring(2, 4), 16);
    const b: number = parseInt(value.substring(4, 6), 16);
    return 'rgba(' + r.toString() + ', ' + g.toString() + ', ' + b.toString() + ', ' + alpha.toString() + ')';
  }

  static getSpacing(size: string): number {
    const spacing = ThemeUtil.getCurrentThemeConfig().spacing;
    switch (size) {
      case 'xs':
        return spacing.xs;
      case 'sm':
        return spacing.sm;
      case 'lg':
        return spacing.lg;
      case 'xl':
        return spacing.xl;
      case 'md':
      default:
        return spacing.md;
    }
  }

  static getBorderRadius(size: string): number {
    const borderRadius = ThemeUtil.getCurrentThemeConfig().borderRadius;
    switch (size) {
      case 'sm':
        return borderRadius.sm;
      case 'lg':
        return borderRadius.lg;
      case 'xl':
        return borderRadius.xl;
      case 'full':
        return borderRadius.full;
      case 'md':
      default:
        return borderRadius.md;
    }
  }

  static getFontSize(size: string): number {
    const fontSize = ThemeUtil.getCurrentThemeConfig().fontSize;
    switch (size) {
      case 'xs':
        return fontSize.xs;
      case 'sm':
        return fontSize.sm;
      case 'lg':
        return fontSize.lg;
      case 'xl':
        return fontSize.xl;
      case 'xxl':
        return fontSize.xxl;
      case 'md':
      default:
        return fontSize.md;
    }
  }

  static addThemeChangeListener(listener: (theme: ThemeType) => void): void {
    ThemeUtil.listeners.push(listener);
  }

  static removeThemeChangeListener(listener: (theme: ThemeType) => void): void {
    const index = ThemeUtil.listeners.indexOf(listener);
    if (index > -1) {
      ThemeUtil.listeners.splice(index, 1);
    }
  }

  private static notifyListeners(): void {
    ThemeUtil.listeners.forEach((listener: (theme: ThemeType) => void) => {
      listener(ThemeUtil.currentTheme);
    });
  }
}