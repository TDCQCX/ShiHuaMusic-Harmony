# ShiHuaMusic-Harmony（拾华音乐 · 鸿蒙版）

[![HarmonyOS](https://img.shields.io/badge/HarmonyOS%20NEXT-6.0.0(20)-blue.svg)](https://developer.huawei.com/consumer/cn/)
[![Language](https://img.shields.io/badge/Language-ArkTS-purple.svg)](https://developer.huawei.com/consumer/cn/doc/harmonyos-guides/arkts-overview)
[![UI](https://img.shields.io/badge/UI-ArkUI-purple.svg)](https://developer.huawei.com/consumer/cn/doc/harmonyos-guides/arkui-overview)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE)

拾华音乐是一款基于 **HarmonyOS NEXT（API 20）** 原生开发的在线音乐播放应用。项目沿袭 `music-client（Vue）→ music-miniprogram（微信小程序）→ ShiHuaMusic-Harmony` 的移植路径，对接自建后端服务与 MinIO 对象存储，覆盖发现、搜索、歌单、播放、用户与系统播控的完整音乐体验。

> **接手开发 / 交接**：请先读 [`HANDOFF.md`](HANDOFF.md) —— 其中包含硬约束（哪些不能动）、代码地图与关键 API、构建与验证链路、以及一份「踩坑清单」（含静默失效类陷阱）。

> **改完代码怎么验**：跑 `tools\run-checks.bat`（后台，见 HANDOFF 3.5），它会依次完成
> 「校验器自测 → 静态基准校验（17 项约束）→ 构建 → 本次改动审计」，
> 末尾打印 `SUMMARY  SELFTEST=? VERIFY=? BUILD=? AUDIT=?`。四关都过才算做完。

## 功能特性

### 发现与内容
- 品牌启动页：海盐青渐变 + 应用图标卡 + 动态频谱，淡出进入主界面
- 发现页：Banner、推荐歌单（两行三列，左右滑动查看更多）、猜你喜欢、**随便听听**（随机播放）
- 全部音乐：热门榜单 / 新歌榜单、歌手类型与地区筛选、顶部搜索、**专辑**与**风格**浏览入口
- **排行榜**：热门 / 新歌 / 日榜 / 周榜 / 总榜（真实热度数据）
- **专辑**：专辑列表（可搜索）与专辑详情（曲目、跳歌手）
- **风格浏览**：17 个风格，选中即看该风格歌曲
- 歌单列表 / 歌单详情（评论、收藏、**用户歌单可编辑/删歌**）、歌手列表 / 歌手详情
- 全局搜索：**歌曲 / 歌手 / 专辑 / 歌单**四类结果，热门搜索词（后端推荐词），无结果时推荐其他歌曲

### 播放体验
- 全局悬浮迷你播放器：上滑平滑收起为圆形封面 + 播放进度环，下滑恢复，同一卡片容器连续动画
- 播放页：旋转黑胶唱片、**真实频谱**（后端下发，无数据时自动回退模拟动画）、进度拖动、收藏、循环模式（顺序 / 随机 / 列表 / 单曲）、上一首 / 下一首、查看评论、**系统分享**、**相似推荐**
- 播放列表管理：切换歌曲、**长按拖动排序**、移除单曲、一键清空
- 多播放模式、播放进度与音量设置持久化
- **播放上报**：实际播放满 30 秒（或播完）计入热度；登录写入个人历史，未登录只加热度

### 系统播控（鸿蒙特色）
- 通知栏 / 播控中心常驻媒体控制：播放、暂停、上一首、下一首、**拖动进度条**、循环模式切换、收藏
- 播控状态与 App 内播放器实时双向同步
- 后台播放（`audioPlayback` 长时任务，配合 `KEEP_BACKGROUND_RUNNING` 权限）

### 用户系统
- 注册、登录、找回密码（邮箱验证码）
- 个人中心：头像选择上传（相册 + 居中裁剪）、用户名 / 邮箱 / 手机 / 个人简介编辑
- 播放历史（本地缓存 + 云端同步，换设备后仍在；底部播放器切歌、自动播放下一首、播放队列点选均会记录）
- **听歌统计**：最近常听 / 听歌排行（全部、近 30 天）/ 听歌报告（本周、本月、本年，含歌手与风格分布）
- **我的歌单**：我创建的（可创建 / 编辑 / 删除 / 移除单曲）/ 我收藏的
- **评论回复**：歌曲与歌单评论支持两层结构，可展开查看全部回复
- 我的喜欢、最近播放、歌单收藏、我的评论
- 意见反馈、主题设置（白色 / 黑色全局切换，深色模式组件配色独立适配）

### 离线与设备
- **下载歌曲（真离线）**：音频落应用沙箱，播放时优先使用本地文件；「我的 → 我的下载」可看占用空间、单条删除、全部清空
- **耳机插入提示 / 拔出即暂停**：用系统音频设备变化事件实现，避免拔出后外放出声
- **无网提示**：顶部横幅提示并支持重试，网络恢复后自动消失
- **播放容错**：单曲连续播放失败 2 次自动跳到下一首，不会卡在同一首上

### 交互细节
- 播放队列长按拖动排序、单条移除、一键清空
- 歌曲行**长按**弹出操作菜单：下一首播放 / 下载
- 播放页唱片：**单击**切换歌词与唱片、**双击**暂停/继续、**长按**保存封面到图库、**下拉**收起页面
- 歌词页可生成**歌词分享图**（封面 + 歌名 + 当前歌词）并保存到图库
- 搜索历史支持长按删除单条

## 技术栈

| 分类 | 技术 |
| --- | --- |
| 语言 / UI | ArkTS（严格模式）、ArkUI 声明式 UI |
| 运行环境 | HarmonyOS NEXT，API 20（6.0.0(20)），Stage 模型 |
| 音频播放 | AVPlayer（@kit.MediaKit） |
| 系统播控 | AVSession（@kit.AVSessionKit）：通知栏、锁屏、播控中心、蓝牙控制 |
| 网络请求 | @ohos.net.http（HttpUtil 统一封装：Token 注入、401 处理、超时控制） |
| 本地存储 | @ohos.data.preferences（主题、播放状态、Token 持久化、播放历史本地缓存、已下载清单） |
| 系统深色模式 | @ohos.display |
| 音频设备 | @kit.AudioKit（AudioRoutingManager 设备变化：耳机插拔检测） |
| 网络状态 | @kit.NetworkKit（connection：无网检测） |
| 下载 | @kit.BasicServicesKit（request.downloadFile：歌曲下载到沙箱） |
| 系统分享 | @kit.ShareKit（systemShare：拉起系统分享面板） |
| 音频数据 | Base64（@kit.ArkTS 的 util.Base64Helper）+ 内存 LRU 缓存 |
| 相册 / 图片 | @kit.MediaLibraryKit、@kit.ImageKit（头像选择与裁剪、封面与分享图保存） |
| 图形绘制 | ArkUI OffscreenCanvas（歌词分享图） |
| 文件系统 | @kit.CoreFileKit（fileIo） |
| 文件上传 | @kit.BasicServicesKit（request.uploadFile） |
| 应用框架 | @kit.AbilityKit（UIAbility）、@kit.ArkUI（router / window / prompt）、@kit.PerformanceAnalysisKit（hilog） |
| 构建工具 | hvigor（hvigorw） |

**权限**（`entry/src/main/module.json5`）：`ohos.permission.INTERNET`、
`ohos.permission.KEEP_BACKGROUND_RUNNING`、
`ohos.permission.GET_NETWORK_INFO`（无网检测用；`system_grant` + `normal`，不弹授权框）。

## 项目结构

```
ShiHuaMusic/
├── AppScope/                       # 应用级配置与资源（图标、应用名）
├── entry/src/main/ets/
│   ├── entryability/               # UIAbility 入口（加载启动页）
│   ├── pages/
│   │   ├── Splash/                 # 启动页
│   │   ├── MainTabs/               # 主框架：发现 / 全部音乐 / 我的
│   │   ├── Index/                  # 发现页
│   │   ├── Library/                # 全部音乐页
│   │   ├── User/                   # 我的、个人中心、找回密码、意见反馈
│   │   ├── Login/ · Register/      # 登录 / 注册
│   │   ├── Search/                 # 全局搜索（歌曲/歌手/专辑/歌单）
│   │   ├── MyFavorites/ · RecentPlay/ · MyPlaylists/
│   │   ├── ListenStats/            # 听歌统计（最近常听/排行/报告）
│   │   ├── UserProfile/            # 用户主页（公开资料与公开歌单）
│   │   ├── Download/               # 我的下载（离线）
│   │   ├── Playlist/ · PlaylistDetail/
│   │   ├── Artist/ · ArtistDetail/
│   │   ├── Album/                  # 专辑列表与详情
│   │   ├── Style/                  # 风格浏览
│   │   ├── PlayDetail/             # 播放页、歌曲评论
│   │   └── Rank/                   # 榜单（热/新/日/周/总）
│   ├── components/                 # BottomPlayer 全局播放器、SongRow、CommentSection、OfflineBanner、
│   │                               # Loading/Empty/Error 视图
│   ├── utils/                      # AudioManager、MediaSessionManager、HttpUtil、ThemeUtil、StorageUtil、
│   │                               # AudioDeviceWatcher、DownloadManager、NetworkWatcher、ImageSaver、
│   │                               # LyricShareCard、SpectrumUtil、ShareUtil 等
│   ├── api/                        # ApiService 接口封装
│   └── types/                      # 全局类型定义
├── build-profile.json5             # SDK 版本与构建配置
├── oh-package.json5
└── hvigorfile.ts
```

仓库根的 `tools/` 是**验证工具链**（不属于应用运行时代码，不参与打包）：
`run-checks.bat`（四关一键）、`verify.py`（静态基准校验）、`audit.py`（改动审计）、
`selftest.py`（校验器自测）、`baseline.json`（事实快照基线）、`build.bat`。

## 环境要求

- DevEco Studio 6.0+
- HarmonyOS SDK 6.0.0(20)（API 20，HarmonyOS NEXT）
- Node.js 18+（hvigor 构建所需，DevEco Studio 可自动配置）
- Windows 10/11 或 macOS（开发机与真机需同一局域网）

## 快速开始

1. 使用 DevEco Studio 打开项目根目录，等待自动同步工程（运行期无第三方依赖，无需手动 `npm install`）。
2. 连接 HarmonyOS NEXT 真机或启动模拟器。
3. 点击 Run 构建并部署；后台播放能力需在真机上授权「应用在后台继续运行」。

命令行构建：

```bash
hvigorw assembleHap --mode module -p product=default --no-daemon
```

## 改动后的验证（测试基准 + 审计）

`tools/` 下有一套脚本化的验证流程，**每次改动后都要跑**：

| 脚本 | 作用 |
| --- | --- |
| `tools/run-checks.bat` | 一键四关：校验器自测 → 静态基准校验 → 构建 → 改动审计 |
| `tools/verify.py` | 静态检查 17 项既有约束（路由一致性、接口路径集合、裸 token、query 白名单、`notifyTrack` 触发点数、`.items` 归一化、换色与动效冲突等），并把结果连同**源码指纹**写入 `tools/.last-verify.json` |
| `tools/audit.py` | 对「本次改动」做定向审计，输出受保护文件命中与踩坑风险行；**比对源码指纹**，发现 verify 结论不是针对当前代码时给出 WARN；报告落盘 `tools/audit-logs/` |
| `tools/selftest.py` | 校验器自测：确认上述检查与新鲜度判断在应当报警时确实会报警 |
| `tools/baseline.json` | 事实快照基线（文件数、路由、接口路径等） |

```bat
python C:\Users\TDCQCX\.codex\bin\bg.py run "D:\WXCode\ShiHuaMusic\tools\run-checks.bat" ^
  --shell cmd --name shihua-checks --cwd D:\WXCode\ShiHuaMusic
python C:\Users\TDCQCX\.codex\bin\bg.py read shihua-checks --tail 80
```

判定：末尾 `SUMMARY  SELFTEST=0  VERIFY=0  BUILD=0  AUDIT=?`；
前三项必须为 `0`，`AUDIT=1` 表示命中受保护文件或已知风险模式，需逐条人工确认。

**源码指纹与新鲜度**：`verify.py` 对固定范围（`entry/src/main/ets/**/*.ets`、
`main_pages.json`、两个 `oh-package.json5`、`build-profile.json5`）逐文件取
`sha256` 前 16 位，整个集合再算一个总 digest 写进 `tools/.last-verify.json`。
`audit.py` 每次都会重算并比对，报告开头打印「本次审计指纹 / verify 记录指纹」。
**分开跑时**（先 `verify.py`、中间又改了几个文件、再 `audit.py`），audit 会明确提示
「verify 结果已过期，请重跑 `tools/verify.py`」并列出差异文件 —— 这是 WARN 而非阻断
（audit 本身是静态扫描，不依赖 verify 结论），但此时**不能**说这份代码「已验证」。

细节见 [`HANDOFF.md`](HANDOFF.md) 第 3.5 节。

## 后端配置

**服务器地址的单一事实来源**是下面这两个常量（其余位置不要写地址）：

| 用途 | 位置 | 默认值 |
| --- | --- | --- |
| 接口服务 | `entry/src/main/ets/utils/HttpUtil.ets` 的 `baseUrl` | `http://192.168.31.82:8080` |
| 媒体服务 | `entry/src/main/ets/utils/HttpUtil.ets` 的 `imageBaseUrl` | `http://192.168.31.82:9000` |

运行时优先级：`用户中心 → 服务器设置` 中保存的地址 > 上述默认值。
界面上保存的地址会持久化到 Preferences，下次启动自动生效。

**媒体地址改写策略**：后端数据库里存的是固定绝对地址（例如 `http://192.168.31.83:9000/...`），
换机器或换网段后会失效。客户端在 `HttpUtil.mediaUrl()` 中按需改写：

1. 已指向 `imageBaseUrl` → 保留主机与路径，仅做最小转义；
2. 指向其它主机（历史数据里的 `127.0.0.1` / 旧局域网 IP）→ 只替换协议与主机，保留 path 与 query；
3. 相对路径 → 拼接 `imageBaseUrl`。

图片地址会追加 `?response-content-type=image/jpeg`，用于绕过 MinIO 对无扩展名封面
返回 `application/octet-stream` 导致 Image 组件拒绝渲染的问题。

修改默认地址后**必须重新构建并重新安装**（`hvigorw assembleHap`）才会生效；
只改源码而运行旧包不会看到变化。若不想重新构建，可直接在 App 内的「服务器设置」中改。

## 版本记录

- v1.1.0（增量批次 2，对接契约冻结的 137 端点后端）
  - **播放上报口径改为「实际播放满 30 秒或播完」**（登录走 `/history/recordPlay`，匿名走 `/song/reportPlay`）
  - 真实频谱替换模拟动画（无数据时自动回退模拟，不显示空白）
  - 评论父子结构：顶层 + 最多 2 条预览回复，可展开查看全部
  - 排行榜改用真接口：热门 / 新歌 / 日榜 / 周榜 / 总榜
  - 新增专辑维度（列表 + 详情）、风格浏览、相似推荐
  - 搜索扩展为四类（歌曲 / 歌手 / 专辑 / 歌单）+ 后端热门搜索词
  - 用户歌单：创建 / 编辑 / 删除 / 移除单曲，歌曲行长按「收藏到歌单」
  - 听歌统计页（最近常听 / 排行 / 报告）与用户主页
  - 歌曲热度展示、随便听听（随机播放）、系统分享
- v1.0.1（增量批次 1）
  - 耳机插入提示 / 拔出即暂停
  - 歌曲下载（真离线，播放时优先用本地文件）
  - 播放失败连续 2 次自动跳过；播放队列长按拖动排序；下一首播放
  - 无网提示横幅与重试
  - 播放页唱片手势：双击暂停 / 长按存封面 / 下拉收起；歌词分享图
  - 搜索历史长按删除单条

- v1.0.0
  - 新增品牌启动页（动态频谱 + 淡出转场）
  - 全局迷你播放器卡片式收放动画
  - 通知栏 / 播控中心：播放控制、进度拖动、循环模式与收藏双向同步
  - 发现页、全部音乐（榜单 + 筛选）、搜索、歌单、歌手等完整内容链路
  - 用户系统（注册 / 登录 / 头像 / 资料 / 收藏 / 历史）
  - 白色 / 黑色全局主题切换
  - 应用图标更新为 cover.png

## 许可证

本项目基于 [MIT License](LICENSE) 开源。

<div align="center">

Made with ♥ by TDCQCX

</div>
