# HANDOFF —— ShiHuaMusic 鸿蒙端交接说明

> 面向对象：接手本仓库的**其他智能体**或开发者。
> 目标：让你在 10 分钟内建立正确心智模型，并**沿着既有思路**继续工作，而不是重做一遍。
> 本文所有路径、行号、命令均来自对**当前工作区**的实测勘察（基准提交见文末）。
> 凡标注「需真机确认」的结论，都只做了静态验证，请勿当作已验证事实。

---

## 0. 先读这一节：怎么用这份文档

**读的顺序**：第 1 节（这是什么）→ 第 2 节（什么绝对不能动）→ 第 3 节（怎么构建）→ 第 7 节（踩坑清单）。
第 4~6 节是查表用的细节，不必通读。

**这份文档的边界（请严格遵守）**：

- 本文是**导览**，不是规范。**代码是唯一权威**。任何冲突以 `entry/src/main/ets/` 为准。
- 本文的「机制说明」是**静态阅读代码得出的结论**，未做运行时验证。
  凡涉及播放行为、网络时序、UI 观感的，都必须真机确认。
- 本文不重复 README 的内容（功能列表、环境要求）。README 与本文有冲突时，
  **构建/约束类以本文为准**（本文更新更晚），**功能描述以 README 为准**。
- `MIGRATION_PLAN.md` 与 `PROJECT_OVERVIEW.md` 是**已明确标注的历史归档**，不要按它们改代码。

**写文档时的自检要求**：如果你更新本文，请保持「每条结论可回溯到文件/行号/命令」，
不要让本文退化成转述记忆的散文。

---

## 1. 这个项目是什么

### 1.1 一句话

拾华音乐鸿蒙端：基于 **HarmonyOS NEXT / API 20 / ArkTS + ArkUI** 的原生在线音乐 App，
对接自建 Spring Boot 后端与 MinIO 对象存储。

### 1.2 三端关系（关键：你得知道谁是谁）

| 角色 | 路径 | 你的权限 |
| --- | --- | --- |
| **本仓库**（唯一可改） | `D:\WXCode\ShiHuaMusic` | 可改 |
| 后端 | `D:\WorkCode\Code\QiMo\music-server` | **只读参考**（Spring Boot 3，包名 `cn.edu.seig.vibemusic`） |
| Vue 参考实现 | `D:\WorkCode\Code\QiMo\music-client` | **只读参考** |
| 微信小程序参考实现 | `D:\WXCode\ShiHuaMusic-WeChat\ShiHuaMusic-WeChat-Miniprogram` | **只读参考** |

移植血缘：`music-client（Vue）→ 微信小程序 → 本仓库（鸿蒙）`。

**为什么参考项目重要**：鸿蒙端是移植产物，很多设计决策（媒体地址改写、token 前缀、
空列表兜底）是**为了与已跑通的两端保持一致**。遇到「这样写很奇怪」的代码，
先去看 reference 实现里的对应逻辑，通常能找到原因。三个路径都已实测存在。

### 1.3 规模（实测）

```
entry/src/main/ets/ 下共 63 个 .ets 文件
  api/            1      接口封装（唯一出口）
  types/          1      全部数据模型 + 归一化取值函数
  utils/         21      基础设施（播放器、网络、主题、存储、设备/网络监听、下载、图片、
                         频谱、系统分享…）
  components/     9      BottomPlayer / SongRow / CommentSection / OfflineBanner / 通用视图
  pages/         29      26 个路由页 + 3 个 TabContent 子页
  entryability/   1      UIAbility 入口
  entrybackupability/ 1  备份扩展
```

页面与路由：`main_pages.json` 注册 **26 条路由**，与 26 个带 `@Entry` 的页面**一一对应，
无孤儿、无漏注册**（改页面后请保持这一点）。

`pages/Index`、`pages/Library`、`pages/User` 三个文件**没有 `@Entry`**，
它们是 `MainTabs` 里 `TabContent` 的子组件——不要给它们加 `@Entry`，也不要给它们加
`pageTransition()`（它们不是路由页，不存在页面切换动画，现有实现是对的）。

### 1.4 运行形态

- 包名 `com.tdcqcx.ShiHuaMusic`，应用名见 `AppScope/app.json5`。
- 权限：`ohos.permission.INTERNET`、`ohos.permission.KEEP_BACKGROUND_RUNNING`。
- `backgroundModes: ["audioPlayback"]` → 支持后台播放。
- 启动链：`EntryAbility.onWindowStageCreate → initApp()` → 依次 `ThemeUtil.init()`
  → `GlobalDataManager.initialize()` → `AudioManager.restore()` → 加载 `pages/Splash/SplashPage`。
  **这个顺序有意义**（先恢复主题再渲染、先恢复会话再进主页），不要随意调换。

---

## 2. 硬约束：这些绝对不能动

违反这些约束的改动，即使「跑起来了」也是错的。

### 2.1 权限与范围

1. **只改 `D:\WXCode\ShiHuaMusic`。** 后端、music-client、微信小程序只读。
2. **不要动 `music-client/` 与 `music-miniprogram/`**（`.gitignore` 已排除，
   但历史上有把参考代码拷进本仓库的情况，注意别把它们带进提交）。

### 2.2 接口契约（最高频的破坏点）

3. **不改任何既有接口路径**（如 `/song/getSongDetail/{id}`）。
4. **不改请求体字段名**，也不要改 `types/common.ets` 里已与后端对齐的命名：
   - `artistName`（不是 `name`）
   - `likeStatus`（不是 `isCollected`）
   - `duration` 是**「秒」的字符串**（不是数字、不是毫秒）
5. **不改返回体结构**。
6. **不要改 `duration` 的单位。** `TrackMapper` 里 `seconds * 1000` 的换算是**对的**，
   `AudioManager` 内部统一用毫秒，转换只在这一处发生。

### 2.3 播放链路（修过多轮竞态，别碰）

7. **不改 `AudioManager` 的播放状态机与切歌逻辑**（`play` / `moveTo` / `next` / `previous` /
   `schedulePlayEnd` / `playToken` 那套）。
   要扩展行为，**只消费它已经广播出来的事件**（`onTrackChange` / `onPlay` / `onProgress` / …）。
8. **不改 `MediaSessionManager`** 与 `AudioManager` 之间的同步逻辑
   （播控中心高亮的先后顺序是刻意安排的，见 `AudioManager` 第 231~233 行注释）。

### 2.4 依赖与工程

9. **不新增第三方 ohpm 依赖。** 当前**运行期零依赖**：根 `oh-package.json5` 与
   `entry/oh-package.json5` 的 `dependencies` 都是空的，只有 `devDependencies`
   里两个测试库（`@ohos/hypium`、`@ohos/hamock`）。这是刻意维持的状态。
10. **不要改 `build-profile.json5` 的 SDK 版本**（`6.0.0(20)` / API 20）。

### 2.5 Git 纪律

11. **动手前先 `git status`**（本仓库历史上出现过「38 个文件未提交但其实是最新可用版本」的情况）。
12. **禁止 `git stash` / `git checkout --` / `git reset`**（除非用户明确要求）。
    这些会抹掉他人未提交的工作。
13. 不要提交 `local.properties`、`oh_modules/`、`build/`（已在 `.gitignore`）。

---

## 3. 构建与验证（本环境实测可用）

### 3.1 结论先行

- **唯一可信的验证方式**：`hvigorw assembleHap` 构建成功（0 error）。
- **唯一已知告警**（属工程既有状态，不是你引入的）：
  `WARN: Will skip sign 'hos_hap'. No signingConfigs profile is configured`。
  `build-profile.json5` 里 `signingConfigs` 是空数组 `[]`，因此产物**未签名**——
  装真机需要 DevEco Studio 配签名，命令行构建只用于验证编译。
- 本仓库**没有可运行的自动化测试**（`entry/src/test` 与 `entry/src/ohosTest` 下是
  工程模板生成的空壳测试）。因此「测试通过」≠ 功能正确。真正的验收靠构建 + 真机。

### 3.2 本机环境（实测存在）

| 项 | 路径 |
| --- | --- |
| HarmonyOS SDK | `D:\HUAWEICode\DevEco Studio\sdk` |
| Node（hvigor 用） | `D:\HUAWEICode\DevEco Studio\tools\node` |
| hvigorw | `D:\HUAWEICode\DevEco Studio\tools\hvigor\bin\hvigorw.bat` |

### 3.3 构建命令

必须在 PowerShell/**cmd** 里先设两个环境变量，否则 hvigor 找不到 SDK：

```bat
set "DEVECO_SDK_HOME=D:\HUAWEICode\DevEco Studio\sdk"
set "NODE_HOME=D:\HUAWEICode\DevEco Studio\tools\node"
set "PATH=%NODE_HOME%;%PATH%"
cd /d D:\WXCode\ShiHuaMusic
call "D:\HUAWEICode\DevEco Studio\tools\hvigor\bin\hvigorw.bat" --mode module -p product=default assembleHap --no-daemon
echo HVIGOR_EXIT=%ERRORLEVEL%
```

### 3.4 重要：构建必须放后台（本机有资源约束）

**这台机器曾因多端同时编译导致内存/SSD 打满而卡死强制关机。**
本仓库历史上有明确的教训：不要在前台裸跑长构建，也不要轮询。

用 `bg.py` 起一次、稍后读一次（一次调用换一次结果，不做轮询）：

```powershell
# 起一个 .bat 包好上面那串命令，然后：
python C:\Users\TDCQCX\.codex\bin\bg.py run "cmd /c <你的.bat路径>" --name <任务名> --cwd D:\WXCode\ShiHuaMusic
python C:\Users\TDCQCX\.codex\bin\bg.py read <任务名> --tail 40      # 稍后再读
```

**判定标准**：日志里出现 `BUILD SUCCESSFUL` 且 `HVIGOR_EXIT=0`。
`CompileArkTS` 一项耗时约 5~10 秒，整轮约 10~17 秒。

**如果内存/SSD 已吃紧**：先等其它进程释放，不要硬起构建。宁可延迟，别把机器打死。

### 3.5 测试基准与审计（每次改动后必跑，已脚本化）

**一条命令跑完四关**（必须后台跑，理由同 3.4）：

```bat
python C:\Users\TDCQCX\.codex\bin\bg.py run "D:\WXCode\ShiHuaMusic\tools\run-checks.bat" ^
  --shell cmd --name shihua-checks --cwd D:\WXCode\ShiHuaMusic
python C:\Users\TDCQCX\.codex\bin\bg.py read shihua-checks --tail 80      # 稍后读一次
```

日志末尾会打印 `SUMMARY  SELFTEST=? VERIFY=? BUILD=? AUDIT=?`。

| 关 | 工具 | 作用 | 判定 |
| --- | --- | --- | --- |
| 1/4 | `tools/selftest.py` | **校验器自测**：在临时副本里故意破坏 14 条约束，证明校验器真会失败（而不是永远 PASS）；同时校验审计器风险规则正例全抓/负例全放过、源码指纹算法可重复、新鲜度判断该报警时报警 | 必须 `0` |
| 2/4 | `tools/verify.py --json` | **静态基准校验 52 项**：路由与 `@Entry` 一一对应、Tab 子页无 `pageTransition`、零运行期依赖、SDK 版本、裸 token、query 白名单、`notifyTrack` 触发点数、`.items` 归一化、秒→毫秒换算唯一性、硬编码色值、`.animation`/`.clickEffect` 冲突、接口路径在契约登记内、页面不写 URL、仓库卫生 + **K1~K8 契约口径**（30 秒阈值、上报挂进度不挂轨道、双通道、频谱兜底、canEdit、评论两层、查看回复入口、新 VO 落位） + **L1~L17 响应式与健壮性**（@State 同引用回写、非空断言、评论区版本号驱动、一次播放只报一次、重播识别、频谱缓存上限与释放、下载等待兜底、分页回退、未用导入、父刷新失效缓存、红心走本地集合、收藏集合统一维护、页面必须有入口、封装端点必须接线、收藏版本号广播、首页失败不清空集合、删除历史不重置本轮） + **M1~M5 频谱流畅度**（帧间插值存在且在用、用本地时钟取帧、displaySync 优先+兜底、动画时长对齐 frameMs、模拟相位按时间算） + **N1~N4 启动链路鲁棒性**（取窗口与初始化分开 try、AppContext 不谎报 null、首屏补注入 UIContext、启动页跳转失败可见）。结果连同**源码指纹**写入 `tools/.last-verify.json` | 必须 `0`；有 FAIL 即表示破坏了既有约束 |
| 3/4 | hvigorw `assembleHap` | 编译构建 | 必须 `BUILD SUCCESSFUL` + `HVIGOR_EXIT=0` |
| 4/4 | `tools/audit.py --out` | **改动审计**：比对源码指纹 → 改动清单 → 标注受保护文件（第 2 节那些）→ 按第 7 节踩坑清单做行级风险扫描 → 文档同步提示 → 报告落盘 `tools/audit-logs/` | `AUDIT=1` 表示命中受保护文件或风险模式，**需逐条人工确认，不一定是错误** |

单项手动用法：

```bat
D:\python\python.exe tools\verify.py                 :: 只跑静态校验
D:\python\python.exe tools\audit.py                  :: 审计工作区改动
D:\python\python.exe tools\audit.py --staged         :: 审计已暂存改动（提交前）
D:\python\python.exe tools\audit.py --commit <rev>   :: 审计某次提交
D:\python\python.exe tools\verify.py --init          :: 重新冻结基线（仅在有意的改动后）
```

**基线文件 `tools/baseline.json`** 冻结了当前的事实快照（.ets 文件数、路由数、
接口路径、`UrlParams` 字段、组件清单）。有意新增页面/接口后，跑一次 `--init` 更新基线，
并在提交说明里写清「基线为何变化」。
（最近一次因新增 `pages/Download/DownloadPage` 而更新：48 → 55 个文件、20 → 21 条路由。）

**源码指纹与新鲜度（分开跑时最容易踩）**：
`verify.py` 除检查结果外还会写一份**工作区源码指纹**到 `tools/.last-verify.json` ——
对固定范围（`entry/src/main/ets/**/*.ets`、`main_pages.json`、两个 `oh-package.json5`、
`build-profile.json5`；**范围写死，不扫全仓库**）逐文件取内容 `sha256` 前 16 位，
按相对路径排序拼接后再取一次 `sha256` 前 16 位作为总 digest。
`audit.py` 每次重算当前指纹并比对，报告开头固定打印：
「本次审计源码指纹 / verify 记录指纹」。

- 两者一致 → 报告标「一致」，无额外段。
- 不一致 → 打印 `## ! WARN · verify 结果与当前代码的一致性`，
  明确要求「重跑 `tools/verify.py`」，并列出是哪几个文件变了。
- **这是 WARN 不是 BLOCK**：audit 本身是静态扫描，不依赖 verify 的结论，
  退出码仍只反映受保护文件与风险模式。但它意味着「已验证」这句话对应的
  不是当前代码 —— 此时按 10.1 的说法，**不算做完**。

顺带一提：`run-checks.bat` 是「verify 紧接 audit」，所以正常走四关时两者天然一致；
只有手动分开跑（改完再 audit）才会触发这个 WARN，而这正是它存在的意义。

**为什么要有 1/4 这一关**：校验器最容易退化成「永远 PASS」的摆设。
`selftest.py` 每次都在临时副本里真破坏一次约束并断言被抓出，
并且独立验证新鲜度判断的正反例（塞假指纹必须报警、塞相同指纹必须不报警，
甚至把 `audit.py` 改成「永远 fresh」时 selftest 会立刻失败），确保第 2、4 关的结论可信。

**这四关都通过也不等于功能正确**：静态校验覆盖不到播放行为、网络时序与 UI 观感，
第 11.2 节列的那些仍然必须真机确认。

---

## 4. 代码地图与约定

### 4.1 分层与职责（改代码前先定位层）

```
api/ApiService.ets        ← 所有网络调用的唯一出口（页面不直接写 URL）
types/common.ets          ← 所有数据模型 + 归一化取值函数
utils/                    ← 基础设施（下面逐个说明）
components/               ← 可复用 UI
pages/                    ← 路由页（@Entry）与 Tab 子页
```

**规则**：页面里**不要手写 URL 字符串**，一律走 `ApiService`。
类型定义**只在 `types/common.ets`**，不要就地声明。

### 4.2 utils 逐个说明

| 文件 | 职责 | 关键 API |
| --- | --- | --- |
| `ThemeUtil.ets` | **设计系统**。颜色/间距/圆角/字号/阴影/动效时长全部在此 | `getColor` `getSpacing` `getBorderRadius` `getFontSize` `elevation` `hexToRgba` `setTheme` `refresh`；类 `Motion`、`Layout` |
| `HttpUtil.ets` | 网络统一封装：baseUrl、裸 token 注入、401、超时、媒体地址改写 | `request/get/post/put/patch/delete` `mediaUrl` `getBaseUrl` `setToken` `hasToken` |
| `AudioManager.ets` | **播放内核**（861 行）。AVPlayer + 状态机 + 事件广播 | 见 4.3 |
| `MediaSessionManager.ets` | 通知栏/播控中心（AVSession） | `createSession` `setQueue` `updateSession` `updateState` `updateLoopMode` |
| `GlobalDataManager.ets` | 全局单例：用户会话 + 最近播放（本地缓存 + 云端同步） | 见 4.4 |
| `StorageUtil.ets` | Preferences 封装，键名前缀 `shihua_music` | `getString/putString` `getObject/putObject<T>` `getNumber` `getBoolean` `remove` |
| `SafeUtil.ets` | **判空**（后端多个字段可 null，ArkTS 对 null 调 `.length` 会直接崩） | `text()` `hasText()` `image(url, fallback)` |
| `NavUtil.ets` | 路由跳转 | `push(url, params)` `replace` `back` `getParams` |
| `AppContext.ets` | UIAbilityContext / UIContext 全局持有 | `init` `setUIContext` `getContext` `getUIContext` |
| `TabManager.ets` | 底部 Tab 索引广播（`AppStorage: mainTabIndex`）+ 重载请求广播 | `setTab` `onTabChange` `offTabChange` `requestReload` `onReloadRequest` |
| `TrackMapper.ets` | `Song` / `PlayHistory` → 播放器 `TrackModel` | `fromSong(s)` `fromSongs` `fromPlayHistory` `fromPlayHistories` |
| `FormatUtil.ets` | 时间/数字格式化 | `formatDuration(秒)` `formatTime(毫秒)` **`parseDateTime` / `formatDateTimeText`** |
| `LrcParser.ets` | LRC 歌词解析 | `parse` `findIndex(lines, positionMs)` `isSynced` |
| `SongUtil.ets` | 列表收藏态工具（写回新数组，修 @Prop 不刷新） | `toggleLike` `applyLike` `removeById` |
| `AudioDeviceWatcher.ets` | **音频输出设备监听**（耳机插拔）。拔出即暂停，插入只提示不自动播放 | `start` `stop`。API 签名与行为见该文件头注释 |
| `DownloadManager.ets` | **已下载歌曲清单**（真离线）。沙箱 `filesDir/songs`，清单存 `downloaded_songs` | `initialize` `download` `remove` `clearAll` `getLocalPath` `isDownloaded` `formatSize` |
| `NetworkWatcher.ets` | **网络状态监听**，状态写 `AppStorage: networkOffline` | `start` `stop` `isOffline`（配合 `OfflineBanner` 组件） |
| `ImageSaver.ets` | 图片存图库（系统确认框，**无需相册写权限**） | `cacheImage` `saveLocalImageToGallery` `saveUrlToGallery` `removeTemp` |
| `LyricShareCard.ets` | **歌词分享图**：OffscreenCanvas 绘制 → JPEG → 图库 | `shareToGallery(cover, title, artist, lyricText)` |
| `SpectrumUtil.ets` | **真实频谱**（契约 §3.9/§7）：Base64 解码 + LRU 缓存 5 首 | `fetch(songId)` `bandsAt(data, positionMs)` `clear()` |
| `ShareUtil.ets` | **系统分享**（ShareKit）：拉起系统分享面板 | `shareText(text, title)` `shareSong(title, artist, album)` |

### 4.3 AudioManager（最需要小心的一块）

**事件广播**（页面/组件用它，别去改内核）：

```
onPlay / offPlay              (isPlaying: boolean)          播放态变化
onProgress / offProgress      (currentTime, duration)       毫秒
onTrackChange / offTrackChange(track, index)                当前曲目变化
onState / offState            (PlayerState)                 状态机
onPlayMode / offPlayMode      (PlayMode)                    循环模式
onTrackList / offTrackList    (tracks, index)               队列变化
onError / offError            (message: string)             播放失败（界面据此提示）
```

**新增的队列能力**（都不改状态机，只操作队列数据）：

| 方法 | 用途 |
| --- | --- |
| `insertNext(track)` | 「下一首播放」：插到当前之后，**不打断正在播放的歌**；已在队列中会先摘除再插入 |
| `moveTrack(from, to)` | 播放队列拖动排序；正在播放的曲目下标会跟随移动 |

**播放失败自动跳过**：`scheduleAutoSkip()` 累计连续失败，
达到 `MAX_CONSECUTIVE_FAILURES = 2` 自动 `next()`。
`notifyTrack` 成功播放处会清零计数；同一次失败按 `playToken` 折叠，不会重复计数。
（阈值 2 的理由：单次失败可能只是网络抖动；队列只有 1 首时不跳过，只提示。）

**离线优先**：`resolveTrackUrl()` 会先查 `DownloadManager.getLocalPath(id)`，
命中则把 `track.offlinePath` 设为 `file://` + 沙箱路径；
`playbackUrl(track)` 决定实际用本地文件还是网络地址。
这是 `TrackModel.offlinePath` 这个**可选字段**的唯一写入点。

**`notifyTrack` 只有 3 个触发点**（改与轨道相关的逻辑必须知道这个）：

| 所在方法 | 含义 |
| --- | --- |
| `play()` | **播放真正开始后**（`await avPlayer.play()` + 等状态成功之后） |
| `clearAllLikeStatus()` | 退出登录清收藏态，**不是播放** |
| `setLikeStatus()` | 收藏态刷新，**不是播放** |

> ⚠ 这里**刻意不写行号**：本文件改过几轮后行号已漂移多次（曾记 230/115/184，实际是 253/128/203）。
> 引用时请用「方法名 + 文件名」，行号必然过期。

→ 结论：**`onTrackChange` 不等于「播了一首歌」**。后两者是元数据刷新。
需要「真实播放」语义时必须额外去重（见第 4.4 节的播放上报与 7.5）。

**切歌入口 → 都汇聚到 `play()` → `notifyTrack`**（因此覆盖全部切歌路径）：

```
底部播放器 下一首/上一首   → next()/previous() → moveTo() ┐
自然播完自动切歌           → schedulePlayEnd() → next()   ├→ play() → notifyTrack(230)
播放队列抽屉点选           → play(index)                  ┘
列表点击播放               → play(index)
```

`restore()` 恢复播放器状态（音量/音质/循环模式/队列/下标），在 `EntryAbility` 启动链里调用。

### 4.4 GlobalDataManager（会话 + 播放历史 + 播放上报）

- 单例，**构造函数里注册两个监听**：`AudioManager.onTrackChange`（本地历史）
  与 `AudioManager.onProgress`（播放上报计时），各用 `*Registered` 标志保证只注册一次。
- `initialize()` 由 `EntryAbility` 在加载首屏**之前**调用 → 因此监听先于任何播放建立。
  它同时初始化三件与生命周期一致的基础设施：
  `DownloadManager.initialize()`（已下载清单）、
  `AudioDeviceWatcher.start()`（耳机插拔）、`NetworkWatcher.start()`（无网标记）。
  对应的 `stop()` 在 `EntryAbility.onDestroy()` 里成对调用。
- 播放历史是「**本地缓存 + 云端同步**」：本地缓存键 `recent_history`（上限 100 条），
  登录后拉云端覆盖本地，未登录/失败静默回退本地。
- `addRecentPlay(track)` 只写本地；`onTrackChanged` 也**只做本地历史**
  （置顶 + 落盘 + 开启新一轮计时）。

**播放上报（契约 §2，2026-10-02 冻结，四端一致）**：

```
一次「播放」= 实际播放时长 ≥ 30 秒，或播放完成（取先到者）
```

| 通道 | 授权 | 接口 |
| --- | --- | --- |
| 已登录 | 需登录 | `POST /history/recordPlay?songId=`（写个人历史 + 累加全站热度） |
| 匿名 | 匿名 | `POST /song/reportPlay?songId=`（只累加全站热度） |

实现要点（改这块前务必读完）：

- **挂在 `onProgress` 的累计时长上，不挂在 `onTrackChange` 上**。
  `notifyTrack` 有 3 个触发点（含收藏态刷新与退出登录清态），挂上去会把收藏动作误记成播放。
- `PLAY_REPORT_THRESHOLD_MS = 30000`（阈值常量，`verify.py` 的 K1 会查）。
- 单次 `timeUpdate` 位移 > 2000ms 视为 seek，**不累加**（拖进度条不算播放）。
- 连续重播同一首，每次达标都计数（旧的「同曲只算一次」语义**已废弃**）。
- 匿名通道被节流时后端**仍返回 `code:0`**，客户端不需要也不应该判断是否计数成功。
- 失败只记日志，绝不抛出 —— 上报是旁路，不能影响播放。

### 4.5 数据模型要点（`types/common.ets`）

- 后端 `Result` 包装 → `ApiResult<T>`；分页 → `PageData<T>`（`{total, items}`）。
- **`data.items` 可能是 `null`**（后端无数据时返回 `PageResult<>(0L, null)`）。
  已有归一化函数，**必须用它们**，不要直接 `.forEach`：
  `songItems` / `artistItems` / `playlistItems` / `historyItems` /
  `userCommentItems` / `commentItems` / `albumItems` / `pageTotal`。
- `Comment.createTime` / `PlayHistory.playTime` = **`yyyy-MM-dd HH:mm:ss`**；
  `releaseTime` = `yyyy-MM-dd`。展示请用 `FormatUtil.formatDateTimeText()`。
- `Comment.liked` / `UserComment.liked`：**仅表示「当前登录用户是否已点赞」**，
  未登录恒为 `false`；`likeCount` 是全局计数。
- 单位约定：`Song.duration` = 秒的字符串；`TrackModel.duration` = 毫秒；
  `LrcLine.time` = 毫秒。

**契约冻结后新增的字段/类型（2026-10-02）**：

| 类型 | 新增内容 | 说明 |
| --- | --- | --- |
| `Song` | `playCount` / `commentCount` / `albumId` | 三个都**可空**；`playCount` 是全站累计 |
| `Comment` | `parentId` / `replyCount` / `replies` | 两层结构；回复项 `replyCount` 恒 0、`replies` 恒 null |
| `Playlist` | `songCount` / `playCount` / `userId` / `isPublic` | `userId` 为 null = 官方歌单 |
| `PlaylistDetail` | 上述 + `canEdit` | **canEdit 是个人态**，匿名恒 false；编辑权限一律用它判断 |
| `Artist` | `albumCount` | 无专辑时为 0（不是 null） |
| `UserInfo` | `favoriteCount` / `commentCount` / `totalPlayCount` | — |
| `UserComment` | `parentId` / `parentContent` | `parentContent` 是**父评论内容**，不是用户名 |
| 新建 | `Album` / `AlbumDetail` / `HotKeyword` / `Spectrum` / `SearchAll` / `NameCount` / `DailyTrendPoint` / `ListenReport` / `UserStats` / `UserProfile` / `PlaylistStatus` | 契约 §4.8 |

**契约 §8「数据现实」——这几条直接决定 UI 长什么样，不要当成 bug**：

| 现实 | 客户端怎么处理 |
| --- | --- |
| 全站热度极低（`max(play_count)` 只有几十，全是测试流量） | 榜单标注「数据累积中」；`SongRow` 里 **0 次不显示热度** |
| `totalDuration` 恒为 0（无人上报时长） | 听歌报告**隐藏时长卡片**，不要显示 "0 秒" |
| 用户歌单本轮才上线，首次进入必是空态 | 「我的歌单」给引导文案 + 创建按钮 |
| 报告空态是「全零 + 空数组」且 `code:0` | 用空态文案，不要当成报错 |
| 专辑名 180/250 带未闭合括号（`Red Pill Blues (Deluxe`） | **原样展示**，不清洗不补括号 |
| 专辑 `introduction` 全为 null | 隐藏该区块，绝不显示 "null" |
| 公共列表里 `likeStatus` 恒为 0（后端有意不掺用户维度） | 红心状态要用用户自己的收藏列表比对 |
| 写操作不返回新对象 id（建歌单 / 发评论） | 需要 id 就重查列表，不要指望返回值 |

---

## 5. 既有约定（改代码时请延续，不要另起一套）

### 5.1 三件套：取色、判空、单例

```ts
// 1) 颜色/字号/间距/圆角/阴影/时长 —— 一律走 ThemeUtil，禁止硬编码色值
.fontColor(ThemeUtil.getColor('textPrimary'))
.fontSize(ThemeUtil.getFontSize('md'))
.padding(ThemeUtil.getSpacing('md'))
.borderRadius(ThemeUtil.getBorderRadius('lg'))
.shadow(ThemeUtil.elevation(2))
.animation({ duration: Motion.NORMAL, curve: Curve.EaseOut })

// 2) 判空 —— 后端的可空字段一律先过 SafeUtil
Text(SafeUtil.text(song.album))
if (SafeUtil.hasText(song.album)) { ... }
Image(SafeUtil.image(song.coverUrl, $r('app.media.default_cover')))   // 内部已走 mediaUrl

// 3) 单例
private audioManager: AudioManager = AudioManager.getInstance();
private globalData: GlobalDataManager = GlobalDataManager.getInstance();
```

**ThemeUtil token 清单**（实测）：

- 颜色键：`primary` `primaryVariant` `primarySoft` `onPrimary` `accent` `background`
  `surface` `surfaceVariant` `textPrimary` `textSecondary` `textHint` `divider` `overlay`
  `success` `error`
- `spacing`：`xs sm md lg xl` ｜ `borderRadius`：`sm md lg xl full`
- `fontSize`：`xs sm md lg xl xxl`
- `Motion`：`FAST 160` `NORMAL 260` `SLOW 380` `SLOWER 520` `PAGE 280` `STAGGER 36` `PULSE 90`
- `Layout`：`HEADER_HEIGHT 56` `PLAYER_HEIGHT 64` `TAB_BAR_HEIGHT 60`
  `PLAYER_BOTTOM_OFFSET 70` `LIST_BOTTOM_INSET 176` `PAGE_BOTTOM_INSET 112` `PAGE_PADDING 16`

**允许硬编码色值的唯一场景**：叠在图片/固定渐变上的遮罩层、启动页品牌色文字
（见 `SplashPage`）。除此之外一律走 token。

**关于对勾字符**：项目里有写成 `'✓'`、也有写成 `$r('sys.symbol.checkmark')` 的地方；
两者都能编译。新增时优先用 `ThemeUtil` 可配色的方式，不要引入新的裸字符。

### 5.2 主题订阅：为什么每个页面都有那个「隐藏 Text」

你会反复看到这段，它是**刻意**的，不是残留：

```ts
@StorageLink('themeVersion') themeVersion: number = 0;
...
Text(this.themeVersion.toString())      // 隐藏节点
  .fontSize(0).width(0).height(0)
```

`ThemeUtil.setTheme()` 会 `AppStorage` 自增 `themeVersion`（`ThemeUtil.ets` 第 243~244 行）。
页面订阅它，是为了在**深浅色切换时驱动整页重建**（否则已渲染的颜色不会变）。
**新增页面请照抄这个模式**（25 个文件里有它）。

### 5.3 401 统一处理（不要各页自己处理）

`HttpUtil` 收到未授权响应 → `handleUnauthorized()` → 清 token +
自增 `AppStorage: unauthorizedTick`。
`MainTabs` 用 `@StorageLink('unauthorizedTick') @Watch(...)` 监听 → 清理会话 + 跳登录页。
**页面不要各写一套 401 逻辑**，也不要改这条链路。

### 5.4 后端地址与媒体地址（两个高频坑）

- **默认地址单一事实来源**：`HttpUtil.baseUrl` / `HttpUtil.imageBaseUrl`
  （当前 `http://192.168.31.82:8080` 与 `:9000`）。
  用户在「我的 → 服务器设置」里覆盖后写入 Preferences（`server_base_url` /
  `server_image_base_url`），**优先级高于默认值**。
  改默认值后**必须重新构建安装**才生效，只改源码跑旧包看不到变化。
- **媒体地址必须走 `HttpUtil.mediaUrl(url, asImage)`**（或经 `SafeUtil.image`）。
  原因：后端数据库里存的是**固定绝对地址**（如 `http://192.168.31.83:9000/...`），
  换机器/换网段就失效。`mediaUrl` 的三条规则：
  1. 已指向 `imageBaseUrl` → 原样保留（仅最小转义）；
  2. 指向其它主机 → **只替换协议与主机**，保留 path 与 query；
  3. 相对路径 → 拼接 `imageBaseUrl`。
  图片还会追加 `?response-content-type=image/jpeg`，绕过 MinIO 对无扩展名封面
  返回 `application/octet-stream` 导致 `Image` 组件拒绝渲染。
  **绝对不要用 `encodeURI` 整体编码**（会把已编码的 `%` 变成 `%25` 而 404）。

### 5.5 动效与按压反馈（近期统一过，请沿用）

- **动效时长一律走 `Motion` token**，不要写裸数字。
  （例外：toast 时长 `duration: 1500/1600/1800` 与 `Motion` 无关，那是提示停留时间。）
- **页面切换**：路由页统一用

  ```ts
  pageTransition() {
    PageTransitionEnter({ duration: Motion.PAGE, curve: Curve.EaseOut }).opacity(0).translate({ y: 20 })
    PageTransitionExit({ duration: Motion.FAST, curve: Curve.EaseIn }).opacity(0)
  }
  ```

- **点击反馈**：可点区域用 `.clickEffect({ level: ClickEffectLevel.LIGHT })`（全局 58 处）。
  `Button` / `Slider` / 输入框**不要加**（系统自带按压态，叠加会打架）。
- **`@Builder` 参数按值传递**：`this.buildX(a, b)`，`@Builder` 内捕获 `this` 是正确的。
- **列表逐项入场**：`SongRow` 用 `entered` 状态 + `Motion.STAGGER` 错峰，
  由**显式 `animateTo`** 驱动（行节点上**不能**再挂 `.animation`，否则会与
  `.clickEffect` 抢同一隐式动画上下文——这是修过的 bug，见 7.8）。

---

## 6. 全局持久化状态（改存储前必看）

**Preferences 库名**：`shihua_music`（`StorageUtil.PREFERENCES_NAME`）。

| 键 | 写入方 | 用途 |
| --- | --- | --- |
| `theme_type` | ThemeUtil | 主题模式（light/dark/auto） |
| `theme_primary` | ThemeUtil | 自定义主色 |
| `system_dark` | ThemeUtil | 系统深色标记 |
| `server_base_url` | HttpUtil | 用户覆盖的接口地址 |
| `server_image_base_url` | HttpUtil | 用户覆盖的媒体地址 |
| `token` | GlobalDataManager | 登录令牌（**裸 token**，无 `Bearer `） |
| `user_info` | GlobalDataManager | 缓存的用户信息 |
| `recent_history` | GlobalDataManager | 最近播放本地缓存（`TrackModel[]`，≤100） |
| `search_history` | SearchPage | 搜索关键词历史（局部常量 `HISTORY_KEY`） |
| `audio_volume` | AudioManager | 音量 |
| `audio_quality` | AudioManager | 音质（默认 `exhigh`） |
| `audio_play_mode` | AudioManager | 循环模式 |
| `audio_track_list` | AudioManager | 播放队列（`TrackModel[]`） |
| `audio_current_index` | AudioManager | 当前下标 |
| `downloaded_songs` | DownloadManager | 已下载歌曲清单（`DownloadedSong[]`），沙箱文件在 `filesDir/songs` |

**AppStorage 键**：`themeVersion`（主题版本，见 5.2）、
`mainTabIndex`（TabManager）、`unauthorizedTick`（401，见 5.3）、
`networkOffline`（NetworkWatcher，无网标记，`OfflineBanner` 与页面据此提示）。

> 注意：`search_history` 的键名常量定义在 `SearchPage.ets` **文件顶部**
> （`const HISTORY_KEY = 'search_history'`），不在 utils 里。

---

## 7. 踩坑清单（**最重要的一节**）

这一节的价值高于前面所有内容：这里每一条都是**真踩过的**，
并且按「最隐蔽 / 最容易重犯」排序。第 7.1~7.5 条是**静默失效**类，最危险。

### 甲类 · 静默失效（不报错，但结果是错的 —— 最危险）

这些问题的共同点：**不报错、不崩溃**，只是数据悄悄不对。

#### 7.1 `HttpUtil.buildFullUrl` 只转发参数白名单 —— query 会被静默丢弃

`buildFullUrl` 逐个 `pushParam` 白名单字段。**不在名单里的 `UrlParams` 字段会被直接扔掉**，
请求能发出去、后端用默认值返回，看起来「正常」，实际上参数没生效。

已踩过的实例：`getUserComments(pageNum, pageSize, type)` 的分页参数一开始就丢过。
（已修：`HttpUtil.ets` 第 343~346 行补了 `pageNum/pageSize/type/keyword`。）

→ **新增任何 GET query 参数，必须同时改 `UrlParams` 接口和 `buildFullUrl` 的白名单。**

#### 7.2 token 必须是「裸 token」，不能带 `Bearer ` 前缀

后端 `UserServiceImpl.logout` / `updateUserPassword` **直接拿请求头原值去
`redis.delete()`**，不做前缀处理；而 `LoginInterceptor` 会自动剥掉 `Bearer ` 再校验。
两条路径语义不一致 → 如果客户端发 `Bearer xxx`，登录能过，但**退出登录删不掉服务端会话**
（token 最长还能用 6 小时）。

→ `HttpUtil.setToken` 会剥离前缀兜底；`buildHeaders` / `buildRcpHeaders` 发裸值。
`UserEditPage` 上传头像也统一走这套。**不要在任何地方手写 `'Bearer ' + token`。**
401 处理逻辑本身是对的，别动。

#### 7.3 `data.items` 可能是 `null` —— 直接 `.forEach` 会崩

后端无数据时返回 `Result.success("未找到相关数据", new PageResult<>(0L, null))`，
即 `data` 非 null 但 `data.items` 是 `null`。
ArkTS 上 `null.forEach` / `null.length` **直接抛 TypeError**（搜索/筛选无结果就崩）。

→ 一律用归一化函数：`songItems` `artistItems` `playlistItems` `historyItems`
`userCommentItems` `pageTotal`（`types/common.ets` 第 358~392 行）。
保持分页 `total / hasMore` 判断逻辑不变。

#### 7.4 详情接口对不存在的 id 返回 HTTP 200 + `{code:1}`，不是 401

早期后端会 NPE 被兜成 401，导致「查不存在的歌单」被误判为登录过期而跳登录页。
现在返回 200 + `code:1` + `message:"...NOT_FOUND"`。

→ **判断业务成功用 `code === 0`，不要用「是否 401」来判断存在性。**
`code !== 0` 时用 `result.message` 兜底提示。

#### 7.5 `notifyTrack` 有 3 个触发点，`onTrackChange` != 「播了一首歌」

见 4.3 的表。`clearAllLikeStatus()`（退出登录）与 `setLikeStatus()`（收藏态刷新）
**都会发 `onTrackChange`，但那不是播放**。

→ 任何挂在 `onTrackChange` 上的副作用（例如历史上报）都必须自己去重，
否则「收藏一首歌」或「退出登录」都会被误记成一次播放。
现有实现**不在 trackChange 上做上报**：上报挂在 `onProgress` 的累计时长上
（`GlobalDataManager.onPlaybackProgress`），本地历史才挂 trackChange。

### 乙类 · 语义陷阱

#### 7.6.1 播放上报口径：一次播放只计一次，重播每次达标都计

**当前实现（契约 §2，2026-10-02）**：`GlobalDataManager` 用
`reportedThisCycle` 标记保证**一次播放只上报一次**，标记只在
`beginPlayRound()`（真换歌 / 进度回落到开头）里复位 ——
因此**手动重播、单曲循环第二圈都会重新计数**。

> ⚠ 这里踩过两次相反的坑，改这块前务必读完：
> 1. **先**用「`lastReportedSongId` 字段比对」去重 → 反复重播同一首**不计数**（旧语义）；
> 2. **再**改成「上报后清零 `playedMs`、不打标记」→ **同一轮里每累计 30 秒又报一次**，
>    一首 318 秒的歌被计约 10 次，把 `play_count` 放大 10 倍（后端审计抓出）。
>
> 正确做法是**两者都要**：既要有"本轮已报"标记（防同一轮重复），
> 又要在真正开新一轮时复位（保重播计数）。
> `tools/verify.py` 的 **L4 / L4b** 就是照这个写的，别再改回去。

#### 7.6.2 `CommentVO.liked` 是「当前用户是否已赞」，不是计数

`likeCount` 才是全局计数（后端不做下限保护，本地用 `Math.max(0, n)` 兜底显示）。
`liked` 未登录恒为 `false`。
`likeComment` / `cancelLikeComment` 后端**已幂等**，客户端不必自行防重——
按 `liked` 决定调哪个接口即可。

#### 7.6.3 `createTime` 格式已变更为 `yyyy-MM-dd HH:mm:ss`

此前只有日期。直接 `Text(comment.createTime)` 仍能显示，但：
- 想做「今天只显示时分」这类美化，用 `FormatUtil.formatDateTimeText()`
  （手写解析，不依赖 `Date` 对非 ISO 串的兼容行为——那在各引擎上不一致）。
- 需要时间戳用 `FormatUtil.parseDateTime()`。

#### 7.6.4 `Song.duration` 是「秒」的字符串，不是数字也不是毫秒

`SongVO` 与 `PlayHistoryVO` 都是这个口径。换算到毫秒**只发生在 `TrackMapper`**
（`seconds * 1000`）。这个换算是**对的**，不要「顺手修」掉。

### 丙类 · 环境与工具（最容易浪费时间的）

#### 7.7.1 `apply_patch` 在本环境不可用（调用即报 incompatible payload）

不要试，不要重试。**用 shell 改文件**：
- 小改动：PowerShell `(Get-Content -Raw) -replace 'old','new' | Set-Content`
- 多行/精确改动：写个小 Python 编辑器（下面这个模式实测好用）

**推荐做法：内容锚定补丁器。** 每条编辑声明「旧串 → 新串」，要求**命中且仅命中一次**，
否则整条拒绝。这样既防误改，又能立刻发现「你以为的上下文其实不在了」：

```python
# 骨架：edits 为 [(旧串, 新串), ...]
for old, new in edits:
    if text.count(old) != 1:
        raise SystemExit("anchor matched %d times" % text.count(old))
    text = text.replace(old, new)
path.write_text(text, encoding="utf-8", newline="\n")   # newline 固定 LF
```

#### 7.7.2 PowerShell 没有 heredoc

`<<'PY'` 会被当成重定向语法直接报错。
生成多行文件用 `Set-Content -Value @'...'@`（`@'` 必须独占一行），
或（更稳）写成 `.py` 再跑。

#### 7.7.3 `python` 和 `pip` 指向不同解释器

`python` → `D:\python`（3.12）；裸 `pip` → `D:\conda\miniconda3`（3.8）。
装库必须 `python -m pip install ...`，否则装到 3.8 里，脚本永远看不到。

#### 7.7.4 写文件时注意编码与换行

- 仓库源文件是 **UTF-8 无 BOM、LF**。用 PowerShell 写出的文件**可能带 BOM**，
  Python 读 `encoding="utf-8"` 会因此在首行报
  `SyntaxError: invalid non-printable character U+FEFF`。
  读用 `utf-8-sig`，写用 Python `write_text(..., encoding="utf-8", newline="\n")`。
- `git add` 时会提示 `LF will be replaced by CRLF`。**这是提示不是错误**，
  与改动无关，不要为它去改 `.gitattributes`。

#### 7.7.5 commit message 不要用 PowerShell 内联多行字符串

会带 BOM，导致 `%s` 首行变成乱码。写进一个 UTF-8 文件再 `git commit -F <文件>`
（用 Python 写该文件最稳）。

#### 7.7.6 用 `bg.py` 而不是轮询

见 3.4。理由：省请求配额 + 避免机器被打满。
共享配额约 80 请求/分钟（多会话共用），429 不会被自动重试，所以**不要密集轮询**。

#### 7.7.7 每轮任务先落盘计划与目标

（本环境约定，已被反复证明有价值）
- 计划：`python C:\Users\TDCQCX\.codex\bin\todo.py write "<步骤1>" "<步骤2>" ... --current 1`
  （`start` / `done` / `read --pending` 维护；按会话隔离）
- 目标：用 `create_goal`，让长任务在被限流打断后能自动续跑。
被中断后恢复：先 `todo.py read --pending`，再 `get_goal`，**不要从头重做**。

### 丁类 · UI 与动效

#### 7.8.1 `.animation` 与 `.clickEffect` 挂在同一个节点上会互相干扰

隐式 `.animation` 会给该节点建立动画上下文，与 `.clickEffect` 的弹簧按压抢同一上下文。
`SongRow` 踩过这个坑：行节点同时挂了 `.animation` 和 `.clickEffect`，
后改为**显式 `animateTo` 驱动入场**，行节点只留 `.clickEffect`。

→ 需要「入场动画 + 按压反馈」时：用 `animateTo` 显式驱动属性，
**不要**在可点节点上留 `.animation`。

#### 7.8.2 `MainTabs` 的三个 Tab 子页没有 `pageTransition` 是正确的

`IndexPage` / `LibraryPage` / `UserPage` 不是路由页（无 `@Entry`），
给它们加 `pageTransition()` 没有意义。

#### 7.8.3 全屏遮罩层不要加 `clickEffect`

它会整体缩放，观感错误。
（判定：链上同时有 `.width('100%')` 与 `.height('100%')` 的遮罩。）

#### 7.8.4 可点区域内嵌可点区域时，只给外层加 `clickEffect`

，避免一次点击两处缩放。

#### 7.8.5 用 `SafeUtil.image()` 而不是自己拼 `mediaUrl`

它已处理：
null → 占位图、非空 → `mediaUrl(..., true)`（主机改写 + Content-Type 兜底）。

### 戊类 · 本轮新增能力的环境坑（新增，务必先读再改）

#### 7.9.1 `sys.symbol.*` 的图标名不是随便猜的 —— 写错直接编译失败

`SymbolGlyph($r('sys.symbol.xxx'))` 里的名字必须在系统符号表里存在，
否则报 `Unknown resource name 'xxx'`（**编译期报错，不是运行时**）。

已实测可用（本仓库用过的）：

```
backward_fill  checkmark_circle  chevron_left  exclamationmark_circle  fast_forward
heart  heart_fill  line_3_horizontal  music_note_list  pause_circle_fill
play_circle_fill  repeat  repeat_1  shuffle  text_alignleft
```

**`square_and_arrow_up` 不存在**（曾按网上示例写过，编译直接失败）。
需要分享类图标时用项目自带的 `$r('app.media.share')`（`Image` 组件），
或先在符号表里查证再写。

#### 7.9.2 权限告警可能来自**增量构建缓存**里的旧权限列表

给 `module.json5` 新增权限后，若仍报
`To use this API, you need to apply for the permissions: ohos.permission.XXX`，
先确认不是缓存问题：删掉 `.hvigor/cache` 与 `entry/build` 后重新构建。
（本轮实测：`GET_NETWORK_INFO` 已写入 `module.json5` 与产物 `ark_module.json`，
但增量构建仍报旧列表；干净重建后告警消失。）

#### 7.9.3 新权限要判断是 `system_grant` 还是 `user_grant`

`ohos.permission.GET_NETWORK_INFO` 是 **`system_grant` + `availableLevel: normal`**，
只需在 `module.json5` 声明即可，不弹授权框。
判定方法：在 SDK 的
`sdk/default/openharmony/previewer/common/resources/module.json` 里查该权限的
`grantMode` / `availableLevel`（本仓库构建环境实测路径）。

#### 7.9.4 保存图片到图库：用 `showAssetsCreationDialog`，不要申请相册写权限

`photoAccessHelper.showAssetsCreationDialog(srcFileUris, configs)` 会弹系统确认框，
**不需要 `ohos.permission.WRITE_IMAGEVIDEO`**，用户确认后系统落盘。
流程：下载/绘制出图片 → 写沙箱临时文件 → 交对话框 → 删临时文件（见 `ImageSaver.ets`）。

#### 7.9.5 `ImagePacker.packing()` 已废弃，用 `packToData()`

编译会报 `'packing' has been deprecated`。
签名：`packToData(source: PixelMap, options: PackingOption): Promise<ArrayBuffer>`。

#### 7.9.6 离屏画布上 `ctx.roundRect()` 会触发「函数可能抛出异常」告警

本仓库用 `ArcTo/Arc` 手工拼圆角矩形替代（`LyricShareCard.roundedRect()`），
既不产生告警，也不依赖不同 API 版本对 `radii` 参数的支持差异。

#### 7.9.7 大改动前后做一次**干净构建**，不要只信增量构建

增量构建会复用旧配置（如权限列表）并跳过未受影响的任务，
容易把「其实是旧的」当成本次结果。
本轮的做法：`rm -rf .hvigor/cache entry/build` 后跑 `tools/build.bat`，
确认 0 error 0 ArkTS 告警。

---

## 8. API 速查（全部经代码核对）

`ApiService` 是唯一网络出口。下表由脚本从 `api/ApiService.ets` 抽取，
路径与后端 Controller **逐一比对过**（改接口前请同样核对后端源码）。

| 方法 | HTTP | 路径 |
| --- | --- | --- |
| `login` / `logout` | POST | `/user/login`、`/user/logout` |
| `sendVerificationCode` | GET | `/user/sendVerificationCode` |
| `register` | POST | `/user/register` |
| `resetPassword` | PATCH | `/user/resetUserPassword` |
| `getUserInfo` | GET | `/user/getUserInfo` |
| `updateUserInfo` | PUT | `/user/updateUserInfo` |
| `updateUserPassword` | PATCH | `/user/updateUserPassword` |
| `deleteAccount` | DELETE | `/user/deleteAccount` |
| `getBanner` | GET | `/banner/getBannerList` |
| `getRecommendedPlaylists` | GET | `/playlist/getRecommendedPlaylists` |
| `getRecommendedSongs` | GET | `/song/getRecommendedSongs` |
| `getAllSongs` | POST | `/song/getAllSongs` |
| `getSongDetail` | GET | `/song/getSongDetail/{id}` |
| `getSongLyric` | GET | `/song/getSongLyric/{id}` |
| `getAllArtists` | POST | `/artist/getAllArtists` |
| `getRandomArtists` | GET | `/artist/getRandomArtists` |
| `getArtistDetail` | GET | `/artist/getArtistDetail/{id}` |
| `getAllPlaylists` | POST | `/playlist/getAllPlaylists` |
| `getPlaylistDetail` | GET | `/playlist/getPlaylistDetail/{id}` |
| `getFavoriteSongs` | POST | `/favorite/getFavoriteSongs` |
| `collectSong` / `cancelCollectSong` | POST / DELETE | `/favorite/collectSong`、`/favorite/cancelCollectSong` |
| `getFavoritePlaylists` | POST | `/favorite/getFavoritePlaylists` |
| `collectPlaylist` / `cancelCollectPlaylist` | POST / DELETE | `/favorite/collectPlaylist`、`/favorite/cancelCollectPlaylist` |
| `addSongComment` / `addPlaylistComment` | POST | `/comment/addSongComment`、`/comment/addPlaylistComment` |
| `likeComment` / `cancelLikeComment` | PATCH | `/comment/likeComment/{id}`、`/comment/cancelLikeComment/{id}` |
| `deleteComment` | DELETE | `/comment/deleteComment/{id}` |
| `getUserComments` | GET | `/comment/getUserComments` |
| `recordPlay` | POST | `/history/recordPlay` |
| `getPlayHistory` | POST | `/history/getPlayHistory` |
| `getPlayHistoryCount` | GET | `/history/getPlayHistoryCount` |
| `deleteHistory` | DELETE | `/history/deleteHistory/{id}` |
| `clearHistory` | DELETE | `/history/clearHistory` |
| `getAllStyles` | GET | `/style/getAllStyles` |
| `getStylesBySong` | GET | `/genre/getStylesBySong/{id}` |
| `addFeedback` | POST | `/feedback/addFeedback` |

**待接通（已封装但当前无人调用）** —— 需要时再用，别以为它坏了：

- `getRandomArtists()`：后端 `/artist/getRandomArtists` **不在匿名放行名单**，
  未登录调用会 401，接入前必须先判登录态。
- `getPlayHistoryCount()`、`getStylesBySong()`、`getSongsByIds()`、
  `getPlaylistStatus()`、`sortPlaylistSongs()`：
  已封装但页面未使用（`getSongsByIds` 可用于恢复队列；`sortPlaylistSongs` 可用于歌单内拖动排序）。

**本轮已接入的契约端点（2026-10-02，契约 §3）**：

`ApiService` 从 40 个路径增至 **68 个**，全部落在契约登记内
（`tools/verify.py` 的 `CONTRACT_API_PATHS` 是唯一权威清单，A1 会校验）。

| 端点 | 用途 | 落地位置 |
| --- | --- | --- |
| `/song/getHotSongs`、`/song/getNewSongs`、`/song/getPlayRank` | 真榜单（热/新/日/周/总） | `RankPage` |
| `/song/reportPlay`（匿名）、`/history/recordPlay` | 播放上报双通道（30 秒口径） | `GlobalDataManager` |
| `/history/getRecentFrequent`、`/user/getListenRank` | 最近常听 / 听歌排行 | `ListenStatsPage` |
| `/user/getListenReport` | 听歌报告（周/月/年） | `ListenStatsPage` |
| `/user/getUserStats` | 我的统计（收藏/评论/播放三个数字） | `UserPage` 用户卡 → 点进 `ListenStatsPage` |
| `/user/getUserProfile/{id}` | 用户主页（不含 email/phone） | `UserProfilePage`（入口：评论用户名/头像、歌单创建者） |
| `/album/getAllAlbums`、`/album/getAlbumDetail/{id}` | 专辑列表 / 详情 | `AlbumListPage` / `AlbumDetailPage` |
| `/album/getArtistAlbums/{artistId}` | 某歌手的专辑 | `AlbumListPage`（从歌手详情按 `artistId` 进入） |
| `/genre/getSongsByStyle` | 风格浏览 | `StylePage` |
| `/song/getRandomSongs` | 随便听听（首页入口） | `IndexPage` |
| `/song/getSimilarSongs/{id}` | 相似推荐 | `PlayDetailPage` 抽屉 |
| `/song/getSpectrum/{id}` | 真实频谱（失败回退模拟） | `SpectrumUtil` + `PlayDetailPage` |
| `/search/getHotKeywords`、`/search/globalSearch` | 热门搜索词 / 四类搜索 | `SearchPage` |
| `/comment/getCommentReplies/{id}` | 查看全部回复 | `CommentSection` |
| `/favorite/getFavoriteSongs` | 建立本地收藏集合（公共列表红心比对） | `FavoriteStore` |
| `/playlist/getMyPlaylists` 等 8 个 | 用户歌单增删改查 + 加歌/移歌/排序 | `MyPlaylistsPage` / `PlaylistDetailPage` / `SongRow` |
| `/playlist/sortPlaylistSongs` | 歌单内拖动排序（**传完整顺序**） | `PlaylistDetailPage.moveSong()` |

**未接入的契约端点**（已登记但暂时用不到，不是坏了）：
`/song/getSongsByIds`（批量取歌，恢复队列时可用）、
`/playlist/getPlaylistStatus`（详情已带 `canEdit`，无需单独调）、
`PATCH /playlist/updateMyPlaylistCover`（歌单封面上传，需要 multipart UI）。

**⚠ 公共列表的红心不能信服务端**（契约 §8 第 11 条）：
`getHotSongs` / `getNewSongs` / `getPlayRank` / `getSongsByStyle` / `globalSearch` /
`getSimilarSongs` / `getRandomSongs` 返回的 `likeStatus` **恒为 0**。
红心状态一律走 `FavoriteStore`（登录后拉一次 `/favorite/getFavoriteSongs` 建集合，
收藏/取消时由 `AudioManager.setLikeStatus()` 维护 —— 那是全应用收藏的唯一汇聚点）。

**HTTP 方法注意**：鸿蒙 `@ohos.net.http` 的 `RequestMethod` **不含 PATCH**，
因此 `HttpUtil` 把 PATCH 走 `@kit.RemoteCommunicationKit`（rcp）发送。
改网络层时别把 PATCH 挪回 http 模块。
另外 `DELETE` 也分两种：带 query 的走 `delete()`，带 **请求体**的
（如 `/playlist/removeSongFromPlaylist`，后端用 `@RequestBody`）走 `deleteWithBody()`。

---

## 9. 导航与路由

- 路由表：`entry/src/main/resources/base/profile/main_pages.json`（**26 条**）。
- **新增页面必须同时做两件事**：① 文件加 `@Entry`；② 把路径写进 `main_pages.json`。
  漏第 ② 步的表现是跳转静默失败（不崩、不报错）。
- 现在路由表与文件**完全一致**（无孤儿、无漏注册）——请保持。
- 跳转统一用 `NavUtil.push(url, params)`；取参数 `NavUtil.getParams()`。
- 跨 Tab 跳转用 `TabManager.setTab(index)`（Tab 索引：0 发现 / 1 全部音乐 / 2 我的）。

---

## 10. 完成定义与提交规范

### 10.1 什么算「做完」

1. **四关全过**：`tools/run-checks.bat`（后台跑）→ 末尾
   `SUMMARY  SELFTEST=0  VERIFY=0  BUILD=0  AUDIT=?`。
   `SELFTEST` / `VERIFY` / `BUILD` 必须为 `0`；`AUDIT=1` 时逐条人工确认命中项。
   见 3.5。
2. **约束未破**：第 2 节逐条自查。
3. **接口未变**：没有动任何既有路径、字段名、返回结构。
4. **能说清风险**：交付时明确「改了哪些文件 / 怎么验收的 / 有什么未解决风险」。
5. **UI/行为类改动必须真机确认**，并在交付说明里区分「静态已验证」与「需要真机验证」。

### 10.2 提交规范

- 前缀：`feat` / `fix` / `docs` / `refactor` + **中文描述**（与仓库历史一致，如
  `fix: 播放历史上报改挂轨道变化事件，覆盖全部切歌路径`）。
- **多行 message 用文件**：写 UTF-8 文件 → `git commit -F <文件>`（避免 BOM，见 7.7.5）。
- 标题之外，正文建议分段：**问题 / 改法 / 约束 / 验证**。这是本仓库近期的既有风格。
  其中「验证」一行直接抄 `run-checks.bat` 的 `SUMMARY` 四个退出码，可回溯。
- 提交前 `git status`，确认没有把 `local.properties`、`oh_modules/` 等带进去；
  再跑一次 `tools/audit.py --staged`，看有没有受保护文件被顺手改掉。

### 10.3 建议的验证清单（按改动类型挑）

| 改动类型 | 至少要做 |
| --- | --- |
| 任意改动 | `hvigorw assembleHap` 通过 |
| 接口/字段 | 对照 `music-server` 的 Controller 与 VO 核对字段名；确认 7.1 白名单已同步 |
| 播放相关 | 四条切歌路径各走一遍（列表/下一首/自动切歌/队列点选）；确认没重复上报 |
| 列表/详情 | 构造「空结果」场景（搜索无结果、空歌单），确认不崩（7.3） |
| UI/动效 | 真机看一遍；深浅色各看一遍；确认无 `.animation` + `.clickEffect` 冲突 |
| 存储/会话 | 登录→退出→重进；换账号；确认 401 链路与历史归属正确 |

---

## 11. 文档自身的边界与维护

### 11.1 基准

本文基线：

- 提交：`f435265`（批次 2 落地后；本文件的后续订正见 11.5）
- **契约来源**：`D:\WorkCode\Code\QiMo\增量开发计划\CONTRACT-FROZEN.md`
  （2026-10-02 冻结，88 → 137 个端点）。**遇到契约与本端实现不一致时，
  先反馈给后端会话，不要各自打补丁。**
- 文档最近一次修订：批次 2 落地后同步（第 1.3 / 4.2 / 4.4 / 4.5 / 8 节，
  新增第 11.4 节「契约口径的落地与偏离」）

**已落地的能力（两批合计，对齐计划文档的 25 个子项）**：

| 批次 | 子项 | 落点 |
| --- | --- | --- |
| 1 | ①搜索历史删除单条 | `SearchPage` |
| 1 | ②随机播放发现 | `IndexPage`（`getRandomSongs`） |
| 1 | ③播放失败自动跳过 | `AudioManager.scheduleAutoSkip()` |
| 1 | ④播放队列拖动排序 | `AudioManager.moveTrack()` + `BottomPlayer` |
| 1 | ⑤下一首播放 | `AudioManager.insertNext()` + `SongRow` 长按菜单 |
| 1 | ⑥无网提示与降级 | `NetworkWatcher` + `OfflineBanner` |
| 1 | ⑦唱片手势（双击/长按/下拉） | `PlayDetailPage` |
| 1 | ⑧歌词分享图 | `LyricShareCard` + `ImageSaver` |
| 1 | ⑨下载（真离线） | `DownloadManager` + `DownloadPage` |
| 1 | ⑩耳机插入提示 / 拔出即暂停 | `AudioDeviceWatcher` |
| 2 | ⑪歌曲热度展示 | `SongRow`（0 次不显示） |
| 2 | ⑫排行榜（热/新/日/周/总） | `RankPage` 重写（原为伪榜） |
| 2 | ⑬最近常听 + 听歌排行 | `ListenStatsPage` |
| 2 | ⑭专辑维度 | `AlbumListPage` / `AlbumDetailPage` |
| 2 | ⑮风格浏览 | `StylePage` |
| 2 | ⑯相似歌曲 | `PlayDetailPage` 相似推荐抽屉 |
| 2 | ⑰⑱搜索扩展 + 热门搜索词 | `SearchPage`（四类 tab + 后端推荐词） |
| 2 | ⑲⑳用户歌单 + 收藏到歌单 | `MyPlaylistsPage` / `PlaylistDetailPage` / `SongRow` |
| 2 | ㉑评论父子结构（**破坏性变更**） | `CommentSection`（新组件，歌曲与歌单共用） |
| 2 | ㉒听歌报告 + 个人主页 | `ListenStatsPage` / `UserProfilePage` |
| 2 | ㉓真实频谱替换模拟 | `SpectrumUtil` + `PlayDetailPage`（保留模拟兜底） |
| 2 | ㉔分享到第三方 | `ShareUtil`（ShareKit）+ `PlayDetailPage` |
| 2 | ㉕播放上报 30 秒口径 | `GlobalDataManager`（挂 `onProgress`） |

**若你看的代码与本文描述不一致，以代码为准，并顺手更新本文。**
仓库仍在演进（历史提交可见从「初始化项目」到「播放历史/我的评论」的多轮迭代），
任何「机制说明」都可能有滞后。

### 11.2 哪些结论只做了静态验证

**必须真机确认的（本文未验证运行时行为）**：

- 播放/暂停/切歌/自动切歌/播控中心的实际行为与动画观感。
- 最近播放的端到端链路：登录后能拉到云端数据、切歌会写入历史、换设备后仍在。
- 媒体地址在换网段后仍能加载（`mediaUrl` 的改写逻辑只做了静态核对）。
- 后台播放（`audioPlayback`）与通知栏控制。
- 深浅色主题在真机各页面下的对比度与可读性。
- 服务器连通性：默认地址 `192.168.31.82` 未做连通性测试，
  若后端实际不在该地址，请在「我的 → 服务器设置」临时覆盖。

**已静态验证的**：

- 构建通过（0 error，**0 ArkTS 告警**；干净重建与增量构建均验证过）。
- 路由表与 `@Entry` 页面一一对应（**26/26**，本轮新增 Download / Album×2 / Style /
  ListenStats / UserProfile 共 6 个路由页）。
- 接口路径与请求方法与后端 Controller 一致（68 个路径全在契约登记内）。
- `notifyTrack` 的 3 个触发点位置。
- 归约后的代码统计（文件数、动效计数、持久化键清单等）。
- **`tools/verify.py` 的 52 项检查对当前工作区全部通过**，
  且 `tools/selftest.py` 用 43 个「故意破坏」用例证明这些检查在被破坏时确实会失败（见 3.5）。

**本轮新增的、仍需真机确认的**（静态核对 API 签名不足以证明行为正确）：

- 耳机插入/拔出是否真的触发 `deviceChange`，提示与「拔出即暂停」是否生效；
  **耳机线控按键（上一首/下一首/暂停）是否经 AVSession 生效**（本轮只做了代码路径确认）。
- 下载 → 断网 → 播放是否真的走本地文件；删除下载后是否恢复网络播放。
- 队列拖动排序的实际手感与 `onMove` 的 index 语义（静态已按 SDK 签名实现）。
- 双击暂停与单击切歌词的判定窗口（260ms）在真机上是否符合预期。
- 歌词分享图的字体度量与渲染效果（离屏画布与设备字体有关）。
- 无网横幅在真机上的出现/消失时机。
- **播放上报是否真的在 30 秒处打点**（需看后端 `play_count` 是否随之 +1；
  契约 §2 说匿名通道 10 秒内同曲只计一次，别把节流误判为失败）。
  **重点验证重播**：单曲循环播完、手动重播同一首，第二遍是否**也**计数（契约 §2 要求计数）。
- **真实频谱是否随音乐变化**（与模拟动画对比：不同段落亮度应不同）。
- **评论两层结构与「查看全部 N 条回复」**：发回复、展开（>20 条时翻页拉全量）、
  点赞后心形是否立刻变化、删顶层（级联删回复）。
- **系统分享**（ShareKit）在真机上能否拉起面板（静态只核对了签名；
  已去掉不可靠的 `anchor` 参数）。
- **用户歌单**：创建 → 加歌 → 移歌 → 删除；`canEdit` 在官方歌单/别人歌单上应为 false。
- 新增页面（专辑/风格/榜单/统计/主页/下载）在**深色模式**下的可读性。

### 11.3 维护指引

- 本文档与其他文档的关系：
  - `README.md` —— 面向使用者的功能说明与构建入门（保持准确）。
  - `HANDOFF.md`（本文件）—— 面向接手者的心智模型、约束与踩坑。
  - `tools/` —— **可执行的约束**：`verify.py`（静态基准校验 + 源码指纹）、
    `audit.py`（改动审计 + 新鲜度比对）、`selftest.py`（校验器自测）、
    `run-checks.bat`（四关一键）、`baseline.json`（事实快照）、
    `.last-verify.json`（verify 结论 + 指纹，已 gitignore）。
  - `MIGRATION_PLAN.md` / `PROJECT_OVERVIEW.md` —— **历史归档，已标注过期**，
    只在追溯移植过程时参考，禁止据此改代码。
- **新增/修改一个约束时，同步改 `tools/verify.py`**：约束只写在文档里会被忽略，
  写成检查项才会在每次改动时被真正拦住。改完跑 `tools/selftest.py` 确认新检查有效
  （`CASES` 里加一条「故意破坏 → 断言被抓出」的用例）。
- **契约口径的检查项单独成组（K1~K8）**，对应的路径清单是
  `tools/verify.py` 的 `CONTRACT_API_PATHS` 常量 —— 它**只在契约变更时才改**，
  不随 `--init` 重新冻结，否则「契约」就退化成「当前代码的快照」而失去约束力。
- **L1~L9 是「响应式与健壮性」组**（2026-10-02 审计新功能后固化）。
  这组检查的共同点：**编译能过、构建 0 告警，但运行时会静默失效** ——
  只靠构建与人工 review 拦不住，所以必须写成检查项。
  详见 11.5。
- 每次「修复了一类会重犯的坑」时，请把结论加进第 7 节（放在合适的序号里），
  并在 11.1 更新基准提交。
- 不要删除第 2 节的约束条目来「简化文档」——它们是给下一个 AI 的护栏。

### 11.4 契约口径的落地与偏离（2026-10-02 批次 2）

**完全按契约实现的**：播放上报 30 秒阈值与双通道（§2）、评论两层结构与预览
（§4.4/§5）、`canEdit` 判断权限（§4.3）、频谱取帧算法与兜底（§7）、
`items` 可 null 的归一化（§1）、`duration` 秒字符串口径（§1）、
写操作不返回 id 的处理（§8 第 12 条）。

**做了有意取舍的**（都写进了代码注释）：

| 事项 | 契约/计划怎么说 | 本端怎么做 | 理由 |
| --- | --- | --- | --- |
| 搜索的单一 type 分页 | §3.5 说 type 为单值时返回 `PageResult`，items 元素类型随 type 变化 | **只接 `type=all`**（每组 10 条），未接单一 type 分页 | ArkTS 不支持泛型方法，为 4 种 type 各写一个方法收益低；`type=all` 已能满足"边输边搜" |
| `getSongsByIds` | §3.7 提供批量取歌 | 已封装但未接入 | 当前队列恢复走本地持久化，暂无使用场景 |
| ~~歌单内拖动排序~~ | §3.3 提供 `sortPlaylistSongs` | **已接线**：`PlaylistDetailPage.moveSong()` 拖动排序，提交完整顺序 | 后端审计指出零调用后补齐 |
| 分享内容 | 计划 ㉔ 说"分享到第三方" | 分享**文本**（歌名+歌手+专辑），不带链接 | 后端没有 Web 端歌曲页，编一个地址会误导用户 |
| 歌单封面上传 | §3.3 提供 `PATCH /playlist/updateMyPlaylistCover` | **未接入** | 需要 multipart 上传 UI；新建歌单可先用默认封面 |
| 听歌报告时长卡片 | §8 说 `totalDuration` 恒为 0 | **不显示该卡片** | 按契约建议处理，避免长期显示 0 |

**明确未做的功能（用户已排除，不要顺手加）**：音质/码率切换、逐字歌词、
一起听/合唱、音乐识别、AI 歌词或推荐、MV/视频、播客、车机、多语言、
数据导出、关注/粉丝、@提及、举报评论、桌面小组件、系统媒体库集成。

### 11.5 新增功能的审计结论与已修复的坑（2026-10-02）

批次 2 落地后对新功能做了一轮专项审计，发现的问题**都是「编译能过、构建 0 告警、
但运行时会静默失效」**这一类 —— 这也是为什么把它们固化成了 L1~L9 检查项。

| # | 问题 | 后果 | 检查项 |
| --- | --- | --- | --- |
| 1 | 评论区 `comments` 是 `@Prop`（值拷贝），点赞/展开只改数据对象；而 `ForEach` 的 key 是 commentId，**key 不变不会重建子组件** | 点赞后心形与数字不变、点「查看全部回复」没反应、回复输入框不出现 —— 整块交互看起来"点了没用" | L3 |
| 2 | `onTrackChanged` 无条件重置播放计时，而 `notifyTrack` 有 3 个触发点（含**收藏态刷新**） | 在第 25 秒点一下红心就把计时清零，反复点收藏能让这首歌**永远不计数** | L5 |
| 3 | 上报用 `reportedThisRound` 做「本轮已报」的永久标记 | 单曲循环自动重播走 `restartCurrent()`（不发 notifyTrack），标记不复位 → **重播同一首永不再计数**，违背契约 §2 | L4b |
| 4 | `submitReply` 先 `closeReply()` 再读 `replyTargetId` | 读到的恒为 0，回复后自动展开失效、展开标记与缓存不一致 | — |
| 5 | 「查看全部 N 条回复」只拉第 1 页（20 条） | 回复超 20 条时看不到全部，与文案不符 | — |
| 6 | `AlbumDetailPage` 用 `album.songs = ...; this.album = album` 回写 | 同引用赋值，@State 判定无变化 → 收藏图标不刷新 | L1 |
| 7 | `ListenStatsPage` 在 ForEach 闭包里写 `this.report!.dailyTrend` | ArkTS **不支持非空断言**；且 null 收窄跨不进闭包 | L2 |
| 8 | 下载完成后才挂 `complete` 监听 | 小文件可能在挂监听前就完成 → promise 永不 settle，`downloadingIds` 永久残留，该曲再也无法下载 | L7 |
| 9 | 下载任务结束后不 `delete()` | 系统下载任务表与监听缓慢累积 | — |
| 10 | `ShareUtil` 传 `anchor: 'center'` | SDK 里该字符串是**组件 ID**（不是方位关键字）→ 可能判参数错误，把可用设备误报成"不支持分享" | — |
| 11 | `SpectrumUtil.missing` 无上限且 `clear()` 无调用点 | 长时间浏览不同歌曲时无界增长；某首首次失败后永久不再拉取 | L6 |
| 12 | 新增分页页失败后不自减页码 | 下一页请求跳过失败页，那页数据永久丢失 | L8 |
| 13 | `initialize()` 先置 `initialized=true` 再 await | 中途抛错则基础设施永久缺失且不再重试 | — |
| 14 | 未使用的导入（5 处） | 编译期能过，属明显疏漏 | L9 |

### 11.6 后端第三轮审计的修复（2026-10-02 晚）

后端会话对这 34 项全绿的状态又做了一轮独立审计，抓到 **1 个 BLOCK 回归 + 1 个 BLOCK 缺口**。
最值得记住的是第一条 —— 它说明**门禁全绿不等于正确**。

| # | 严重度 | 问题 | 处理 |
| --- | --- | --- | --- |
| 1 | **BLOCK** | **播放上报每 30 秒重复计数**：第 11.5 节第 3 条"修过头了" —— 改成「上报后清零 `playedMs` 且不打标记」，导致同一轮里每累计 30 秒又满足阈值再报一次。318 秒的歌被计约 10 次，`play_count` 被放大 10 倍，污染热度榜/日周榜/听歌报告 | 见下 |
| — | **BLOCK（同源）** | **`tools/verify.py` 的 L4 规则方向写反**：它要求"必须清零 + 禁止任何已报标记"，正好把这个 bug 锁成必须满足 | L4 重写为「必须有 `reportedThisCycle` 标记 + 只在 `beginPlayRound` 复位 + `reportOnce` 里不清零」；新增 L4b 查"重播识别"；selftest 加 3 条 CASE |
| 2 | BLOCK | `UserProfilePage` **无任何入口**，UI 不可达，`getUserProfile` 白封装 | 加两个入口：评论区点用户名/头像（后端已补 `CommentVO.userId`）、歌单详情点创建者（官方歌单 `userId` 为 null 时不可点） |
| 3 | WARN | 公共列表红心恒空心（契约 §8 第 11 条要求本地比对） | 新增 `utils/FavoriteStore.ets`（零依赖叶子模块，避免 AudioManager 反向依赖 GlobalDataManager 成环）；登录后拉 `/favorite/getFavoriteSongs` 建集合；`AudioManager.setLikeStatus()`（全应用收藏唯一汇聚点）负责维护；`SongRow.isLiked()` 以集合为准 |
| 5 | WARN | 播放页不显示 `playCount`；`sortPlaylistSongs` 零调用 | `TrackModel` 增加 `playCount` 并在 `TrackMapper` 映射；播放页歌名下显示热度；`PlaylistDetailPage.moveSong()` 做歌单内拖动排序（**提交完整顺序**，契约 §3.3） |
| 6 | WARN | 下载无进度显示 | `SongRow.startDownload` 传入 `onProgress` 回调写 `@State downloadPercent`，行内显示百分比 |
| 7 | NOTE | 死代码 | 删除 `PlaylistDetailPage` 的 `commentItem` + `toggleCommentLike`（评论已全部交给 `CommentSection`）；`SpectrumUtil.clear()` 从"零调用"改为在 `PlayDetailPage.aboutToDisappear()` 调用（**不在切歌时调** —— 切歌马上要新歌频谱，清了等于白缓存） |
| 8 | NOTE | `PageData.items` 声明为 `T[]` 但后端可能返回 null | 类型改为 `T[] | null`（编译期即强制走归一化函数） |
| 4 | WARN | `HANDOFF.md` 6 处与代码不符 | 已逐条订正；**行号引用一律改成「方法名 + 文件名」**（本文件已多次因行号漂移而失真） |

**独立复核又抓出的 3 个问题（本轮已修）**：

| # | 严重度 | 问题 | 处理 |
| --- | --- | --- | --- |
| 15 | 中 | `FavoriteStore.sync()` 第 1 页返回**业务错误码**时，用空集合覆盖本地数据并置 `loaded=true` → 红心整会话全空心且不再补拉（与"失败保留旧集合"的注释相反） | 区分「首页失败」与「中途失败」：首页失败直接返回 false 且不置 `loaded`；中途失败保留已拉到的部分。新增 **L16** |
| 16 | 中 | `sync()` 整体覆盖集合，拉取期间用户点的收藏会被丢掉；且 `initialize` 与 `checkLoginStatus` 可并发触发 | 加 `syncing` 并发锁 + `pendingChanges` 记录同步期间的改动，结束后叠加回去 |
| 17 | 中 | 跨页面红心不即时刷新：底部播放器/播放页收藏时，列表页已渲染的 `SongRow` 的 `song` 对象没变，ArkUI 不重建 | 新增 `FavoriteStore.TICK_KEY`（AppStorage 版本号）广播，`SongRow` 用 `@StorageLink` 订阅并在 build 里显式读取 —— 与仓库既有 `themeVersion` 同一套做法。新增 **L15** |
| 18 | 中 | `removeRecentPlay()` 里 `beginPlayRound('')` 会把正在播放的这一轮重置 → 下一帧被当成"换了首歌"重新开轮，**同一段连续播放获得二次上报机会** | 删掉那处重置（"下次播放重新计入"本来就不需要它）。新增 **L17** |
| 19 | 中 | 检查项自身的脆弱性：K5 的旧正则要求"闭括号恰好两空格缩进"，换写法会**静默漏检**；L14 的白名单里混进了已接线的 `getSongLyric` 与不存在的方法（等于永久豁免），且"注释里出现 `ApiService.xxx`"会被算成已接线 | K5 改为**括号配平扫描**（不依赖缩进形状）；L14 白名单只保留 5 个并逐条注明理由、判定前先剔除注释行 |
| 20 | 低 | `HANDOFF.md` 的「36 项 / 23 个用例」是本轮新写错的数字（实际 40 / 31） | 已订正为 43 / 34（含本轮新增的 L15~L17） |

### 11.7 频谱流畅度优化（2026-10-03）

**问题**：真实频谱"跟着 progress 跳"。三个环节各自有一处断点，缺任一都会退化成阶跃：

| # | 断点 | 后果 |
| --- | --- | --- |
| 1 | 取帧位置直接用了 `this.progress`，而它挂在 `AudioManager.onProgress`（AVPlayer 的 `timeUpdate`，实测约 **4Hz**） | 频谱数据是 **20Hz**、渲染要 60fps，用 4Hz 的位置取帧等于**丢掉 4/5 的数据**，插值也无从谈起（位置本身就是跳的） |
| 2 | 没有帧间插值，`Math.floor` 取整帧 | 20Hz 数据在 60fps 下"连续 3 帧读到同一份数据、第 4 帧跳变" |
| 3 | 模拟动画走 90ms 定时器（约 11fps）、真实数据靠 4Hz 回调 | 两者帧率不同；**真实数据比模拟动画还卡**，从"无频谱"切到"有频谱"会突然变速 |

**改法（四个机制，`PlayDetailPage` + `SpectrumUtil`）**：

1. **本地时钟**：`syncClock()` / `nowMs()`。把 `onProgress` 当"对表信号"，
   每帧用 `Date.now()` 推算此刻位置。**只用于显示** ——
   播放上报仍用真实 `currentTime`（契约 §2 的 30 秒口径不受影响）。
   对表点共 6 处：`progressListener` / `playListener`（播放暂停切换）/ 拖完进度条 /
   `aboutToAppear` / `onPageShow` / `trackListener`（切歌归零）。
2. **帧调度**：`displaySync`（`@kit.ArkGraphics2D`，跟屏幕刷新率，API 11 起、
   本机 6.0.0(20) 已确认 d.ts 与 kit 导出都在）→ 不可用时 catch 并降级为
   `setInterval(16)`；**真实与模拟共用这一个节拍**。
3. **帧间插值**：`SpectrumUtil.bandsAtInterpolated()`（按位置小数部分在 i0/i1 之间线性插值）。
   `bandsAt()` 保留不删（整数帧版本仍有用）。
4. **动画时长**：柱子从 `Motion.PULSE`(90ms) 改为 `SPECTRUM_BAR_ANIM_MS`(50ms，对齐 `frameMs`)。
   90ms 的隐式动画与 ~16ms 的逐帧高度互相打断，反而更抖；50ms 只补帧间空隙、不做二次低通。

**顺带修的一处隐患**：模拟动画的相位原本取 `spectrumTick` 的**计数值**。
节拍从 90ms 提到 ~16ms 后，按计数值算相位会让模拟动画**快 5 倍多**。
改为按真实时间（`Date.now() - simAnimAnchorAt` / 90）算相位，动画速度与节拍无关。

**静态验证方式**（真机效果仍需确认）：
用与实现同构的仿真对比两种取帧法 ——
60fps 渲染 1 秒时，整数帧取法数据只变化 **19 次**（大量重复帧 = 阶跃），
插值取法则变化 **59 次**（每帧都在变）。这就是"跳帧"的来源与修法。

**已固化为检查项 M1~M5**（改这块前先读它们，别再退回 4Hz 取帧 /
整数帧取帧 / 90ms 动画 / 计数值相位这四种写法）。

### 11.8 启动白屏事故（2026-10-05，真机复现）

**现象**：真机启动 → 开屏动画正常播完 → **白屏**。日志：

```
I  Configuration updated, darkMode: false
I  Ability onCreate
E  App init failed: {"code":1300002}
I  Ability onForeground
I  Succeeded in loading content.          ← 首屏加载成功
E  导航替换失败: pages/MainTabs/MainTabs {}
```

**根因链（逐环可回溯到代码）**：

| 环节 | 发生了什么 |
| --- | --- |
| 1 | `EntryAbility.initApp()` 里 `windowStage.getMainWindowSync()` 抛 `{code:1300002}`（窗口状态异常，启动早期窗口尚未就绪时会出现） |
| 2 | 这行**和 `AppContext.setUIContext` + `ThemeUtil.init` + `GlobalDataManager.initialize` + `AudioManager.restore` 写在同一个 try 里** → 异常一抛，后面全部跳过 |
| 3 | `catch` 只记一行 `App init failed` 就继续 `loadContent`，于是首屏照样加载成功（日志 `Succeeded`），**看起来什么都没坏** |
| 4 | `AppContext.getUIContext()` 用 `as UIContext` 把 null **谎报**成对象；`NavUtil.getRouter()` 因此拿到 null |
| 5 | 启动页 1800ms 后调 `NavUtil.replace('pages/MainTabs/MainTabs')` → `null.getRouter()` 抛错 → 被 `NavUtil` 的 catch 吞掉，只打一行 `导航替换失败` |
| 6 | 此时启动页的淡出动画已经跑完（`pageOpacity = 0`），页面停在**全透明**状态 → **白屏** |

**关键教训**：`catch` 把"初始化失败"降级成一行日志，让一个**致命故障看起来像正常启动**；
再加上 `as` 断言掩盖 null、导航失败静默，三处"不报错"叠加成了白屏。

**改法（四层，缺任一层仍可能白屏）**：

1. **入口分两段 try**：取窗口单独 try（失败只 `hilog.warn`），应用初始化另起一段 try
   —— 窗口异常再也不会带走 `setUIContext` 与初始化。第三段 `loadContent` 无条件执行。
2. **`AppContext.getUIContext()` 不再谎报**：未就绪时抛
   `'UIContext 尚未就绪（启动早期不可用，首屏加载后会自动补上）'`，
   让调用方拿到能定位的错误，而不是 `Cannot read property 'getRouter' of null`。
3. **首屏补注入**：`SplashPage` / `MainTabs` 在 `aboutToAppear` 里调
   `NavUtil.setPageUIContext(this.getUIContext())`（幂等）。
   这是 EntryAbility 注入失败时**唯一的兜底** —— 首屏一定能拿到自己的 UIContext。
4. **失败可见**：`NavUtil.replace()` 返回 `boolean`；启动页 `gotoMain()` 在失败时
   恢复不透明度并显示「进入主界面失败，请重启应用」。**绝不再留白屏**。

> 曾考虑用全局 `@ohos.router` 兜底（它不依赖 UIContext），但它已标记 deprecated，
> 编译会新增 4 处告警；本仓库维持「0 ArkTS 告警」，因此改用上面第 2~4 层的做法。

**已固化为检查项 N1~N4**：
N1 取窗口的 try 块里不得出现初始化调用、且至少有两段 try；
N2 `AppContext` 无 `as UIContext` 且有明确错误文案；
N3 `Splash` 与 `MainTabs` 都有补注入；
N4 启动页跳转失败有处理且 `replace()` 返回布尔。

**验证**：修复后四关 `SELFTEST=0 VERIFY=0 BUILD=0 AUDIT=0`。
真机复现验证：启动 → 开屏 → 进入主界面（不再白屏）；若入口注入仍失败，
首屏补注入会兜住，且万一导航失败会显示提示而不是空白。

**已知但有意不改的 3 处**（不是遗漏）：

- **「拖回第一秒」会被算作新一轮**：判据要求 `lastProgressMs > 1000` 才成立，
  正常播放的 timeUpdate 抖动不会满足；用户显式往回拖到开头按"重新播放"处理是合理的。
  但它确实是一条可被人为放大的计数路径 —— 若将来要严格防作弊，应改为
  「只在 `AudioManager` 的播放完成回调后」才允许开新一轮。
- **`PlayDetailPage` / `ArtistDetailPage` 的歌单/歌手详情列表**：收藏后靠 `favoriteTick` 重绘，
  但如果这些页面自己缓存了 `song.likeStatus` 且渲染时优先用它，仍可能短暂不一致 ——
  目前它们都走 `SongRow.isLiked()`（集合优先），实测无问题。
- **`SongRow.downloadPercent` 在 `total` 为 0 时恒显示 0%**：SDK 未给总大小时无法算百分比，
  保持显示 0% 比显示空白更不容易让人以为卡住。

**L4 这次事故的教训（写进检查项注释，别再踩）**：
「修 bug 必须同时修规则」 —— 规则写反会把 bug 锁成必须满足，
门禁全绿反而掩盖问题。修正后的 L4 判定四条同时成立：
① 声明了 `reportedThisCycle`；② `beginPlayRound` 里复位；③ `reportOnce` 里先查后置位；
④ `reportOnce` 里**不再**清零 `playedMs`。L4b 再单独保证「进度回落到开头」能开新一轮，
这样手动重播与单曲循环第二圈都仍然计数（契约 §2 的两个要求同时满足）。

**结论**：这些坑的共性是「ArkUI 响应式规则 + ArkTS 语言限制 + 异步时序」三类。
**改这些新增页面/组件前，请先读第 11.5 节与对应检查项的实现**，
不要凭直觉写 `this.x = x` 式的回写，也不要在 ForEach 闭包里依赖跨闭包的 null 收窄。

**审计中确认「不修」的 4 项**（不是遗漏，是有明确理由）：

| 事项 | 审计建议 | 为什么不改 |
| --- | --- | --- |
| ~~`SpectrumUtil.clear()` 无调用点~~ | 加调用 | **已修**：`PlayDetailPage.aboutToDisappear()` 里调用。但**不在切歌时调** —— 切歌会立刻需要新歌的频谱，清了等于白缓存；L6 现在同时校验「有上限」与「有调用点」 |
| ~~评论「删除」入口不判断归属~~ | 只有本人评论才显示 | **已修**：后端在本轮补上了 `CommentVO.userId`（已 curl 实测返回），`CommentSection.isMine()` 用它准确判断归属，非本人评论不再显示删除入口 |
| `enableRoaming: true` 允许漫游下载 | 关掉避免流量费 | **有意保留**：契约 §8 第 12 条说明用户可能只有漫游网络；且下载是用户**显式点击**的，提示已足够 |
| `background: false` 前台下载，切后台会被系统停 | 改后台任务 | **有意保留**：改后台需要额外权限与通知渠道，且与「下载中」的即时反馈冲突。当前策略：切后台下载失败会明确提示，用户可重试 |

**另外两处已知限制（不改代码，但下次遇到要认出来）**：

- **下载断点续传**：本项目对同一首歌固定用同一个 `filePath`，重试前会先 `unlinkSync`，
  因此无法续传，失败后从头再来。要让系统续传需要"任务已存在时不重建、直接 `restore()`"，
  属独立功能，不在本轮范围。
- **`NetworkWatcher` 订阅短暂抖动**：`netUnavailable` 与 `netLost` 都直接置离线，
  横幅可能闪一下。`AudioDeviceWatcher` 的「拔出即暂停」也不判断断开的设备
  是否真的是当前输出设备（契约 §3.1 允许"无法判断时保守处理"）。

---

## 12. 快速上手（如果你是接手的智能体）

按这个顺序做，能避免绝大多数弯路：

1. **先 `git status`**，确认工作区状态；不要 `stash` / `checkout --` / `reset`。
2. **读第 1、2、3、7 节**（其余按需查表）。
3. **落盘计划 + 建目标**（见 7.7.7），然后才开始改代码。
4. **定位层次**：网络改 `api/ApiService.ets`；类型改 `types/common.ets`；
   基础设施改 `utils/`；界面改 `pages/` 或 `components/`。
5. **改完立刻跑 `tools/run-checks.bat`**（后台 `bg.py`，见 3.4 / 3.5）：
   它会依次做「校验器自测 → 静态基准校验 → 构建 → 改动审计」，一条命令覆盖
   「每次修改都要跑一遍测试」与「跑完审计本次改动」两件事。
6. **提交**：`feat/fix/docs/refactor` + 中文描述，正文写清「问题/改法/约束/验证」，
   「验证」直接抄 `SUMMARY` 的四个退出码。
7. **交付说明区分静态验证与需真机验证**——这是本仓库的既有习惯，请延续。
