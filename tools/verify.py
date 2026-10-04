#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
测试基准校验（ShiHuaMusic 鸿蒙端）

用途：每次改动后跑一遍，确认没有破坏工程的既有约束与约定。
这些检查项全部来自 HANDOFF.md 的硬约束与踩坑清单，以及当前工作区的实测事实。

用法：
    python tools/verify.py            # 全量检查
    python tools/verify.py --init     # 重新冻结基线（仅在有意变更基线时使用）
    python tools/verify.py --json     # 兼容保留（结果始终写入 tools/.last-verify.json）

结果会连同**工作区源码指纹**一起写入 tools/.last-verify.json，
供 tools/audit.py 判断「verify 的结论是否对应当前这份代码」（见 HANDOFF 3.5）。

退出码：0 = 全部通过；1 = 有失败项。

注意：本工具只做静态校验，**不能替代构建与真机验证**。
构建请用 tools/build.bat（后台跑，见 HANDOFF.md 3.4）。
"""
import argparse
import datetime
import hashlib
import json
import pathlib
import re
import subprocess
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
ETS = ROOT / 'entry' / 'src' / 'main' / 'ets'
BASELINE_PATH = ROOT / 'tools' / 'baseline.json'
RESULT_PATH = ROOT / 'tools' / '.last-verify.json'

# ---------------------------------------------------------------- 契约冻结清单

# 契约 `增量开发计划/CONTRACT-FROZEN.md`（2026-10-02 冻结）登记的全部端点，
# 与 ApiService.ets 的实际调用一一对应。**这份清单只在契约变更时才改**，
# 不随 `--init` 重新冻结 —— 否则"契约"就退化成"当前代码的快照"，失去约束力。
CONTRACT_API_PATHS = (
    # 用户
    '/user/login', '/user/logout', '/user/sendVerificationCode', '/user/register',
    '/user/resetUserPassword', '/user/getUserInfo', '/user/updateUserInfo',
    '/user/updateUserPassword', '/user/deleteAccount',
    # 内容
    '/banner/getBannerList', '/playlist/getRecommendedPlaylists',
    '/song/getRecommendedSongs', '/song/getAllSongs', '/song/getSongDetail/',
    '/song/getSongLyric/', '/artist/getAllArtists', '/artist/getRandomArtists',
    '/artist/getArtistDetail/', '/playlist/getAllPlaylists', '/playlist/getPlaylistDetail/',
    # 收藏
    '/favorite/getFavoriteSongs', '/favorite/collectSong', '/favorite/cancelCollectSong',
    '/favorite/getFavoritePlaylists', '/favorite/collectPlaylist', '/favorite/cancelCollectPlaylist',
    # 评论
    '/comment/addSongComment', '/comment/addPlaylistComment', '/comment/likeComment/',
    '/comment/cancelLikeComment/', '/comment/deleteComment/', '/comment/getUserComments',
    '/comment/getCommentReplies/',
    # 播放历史
    '/history/recordPlay', '/history/getPlayHistory', '/history/getPlayHistoryCount',
    '/history/deleteHistory/', '/history/clearHistory', '/history/getRecentFrequent',
    # 风格
    '/style/getAllStyles', '/genre/getStylesBySong/', '/genre/getSongsByStyle',
    # 反馈
    '/feedback/addFeedback',
    # 本轮新增：热度与榜单（契约 §3.1）
    '/song/getHotSongs', '/song/getNewSongs', '/song/getPlayRank',
    '/song/reportPlay', '/user/getListenRank',
    # 本轮新增：专辑（契约 §3.2）
    '/album/getAllAlbums', '/album/getAlbumDetail/', '/album/getArtistAlbums/',
    # 本轮新增：用户歌单（契约 §3.3）
    '/playlist/createMyPlaylist', '/playlist/updateMyPlaylist', '/playlist/deleteMyPlaylist/',
    '/playlist/addSongToPlaylist', '/playlist/removeSongFromPlaylist',
    '/playlist/sortPlaylistSongs', '/playlist/getMyPlaylists', '/playlist/getPlaylistStatus/',
    # 本轮新增：搜索（契约 §3.5）
    '/search/getHotKeywords', '/search/globalSearch',
    # 本轮新增：随机 / 相似 / 批量（契约 §3.7）
    '/song/getRandomSongs', '/song/getSimilarSongs/', '/song/getSongsByIds',
    # 本轮新增：听歌统计 / 报告 / 主页（契约 §3.8）
    '/user/getUserStats', '/user/getListenReport', '/user/getUserProfile/',
    # 本轮新增：频谱（契约 §3.9）
    '/song/getSpectrum/',
)

# ---------------------------------------------------------------- 源码指纹

# 指纹范围写死，不做全仓库扫描：扫描范围一变，指纹就失去可比性。
FINGERPRINT_ROOT_FILES = (
    'oh-package.json5',
    'build-profile.json5',
    'entry/oh-package.json5',
    'entry/src/main/resources/base/profile/main_pages.json',
)
FINGERPRINT_ETS_DIR = 'entry/src/main/ets'
FINGERPRINT_PREFIX_LEN = 16


def fingerprint_files():
    """指纹覆盖的文件（相对仓库根，已排序）"""
    names = list(FINGERPRINT_ROOT_FILES)
    names += [rel(f) for f in sorted((ROOT / FINGERPRINT_ETS_DIR).rglob('*.ets'))]
    return sorted(names)


def file_digest(path):
    """单文件内容 sha256 前 16 位（原始字节，不做编码转换）"""
    return hashlib.sha256(path.read_bytes()).hexdigest()[:FINGERPRINT_PREFIX_LEN]


def workspace_fingerprint():
    """
    工作区源码指纹：
      逐文件取内容 sha256 前 16 位 -> 按「相对路径」排序后拼成 'path:hash' 行
      -> 整体再取一次 sha256 前 16 位作为 digest。
    排序保证与文件遍历顺序无关，同样的代码永远得到同样的 digest。
    """
    per_file = {}
    for name in fingerprint_files():
        path = ROOT / name
        per_file[name] = file_digest(path) if path.exists() else '<missing>'
    joined = '\n'.join(f'{name}:{per_file[name]}' for name in sorted(per_file))
    digest = hashlib.sha256(joined.encode('utf-8')).hexdigest()[:FINGERPRINT_PREFIX_LEN]
    return {
        'algorithm': 'sha256-16',
        'scope': FINGERPRINT_ROOT_FILES + (FINGERPRINT_ETS_DIR + '/**/*.ets',),
        'file_count': len(per_file),
        'files': {name: per_file[name] for name in sorted(per_file)},
        'digest': digest,
    }


# ---------------------------------------------------------------- 基础工具

results = []  # (id, ok, detail)


def check(cid, ok, detail=''):
    results.append((cid, bool(ok), detail))
    return bool(ok)


def read(path):
    """仓库源文件统一 UTF-8（可能带 BOM），按 utf-8-sig 读取"""
    return path.read_text(encoding='utf-8-sig')


def ets_files():
    return sorted(ETS.rglob('*.ets'))


def rel(path):
    return path.relative_to(ROOT).as_posix()


# ---------------------------------------------------------------- 基线读写


def url_params_and_whitelist(common_src, http_src):
    """UrlParams 接口字段 与 buildFullUrl 白名单（两者必须一一对应）"""
    block = re.search(r'export interface UrlParams \{(.*?)\n\}', common_src, re.S)
    fields = re.findall(r'^\s{2}([a-zA-Z]+)\?:', block.group(1), re.M) if block else []
    whitelist = re.findall(r"pushParam\(parts, '([a-zA-Z]+)'", http_src)
    return sorted(fields), sorted(whitelist)


def collect_baseline():
    """采集当前工作区的「事实快照」，作为后续对比基线"""
    files = ets_files()
    src = {rel(f): read(f) for f in files}

    entry_pages = sorted(
        f.relative_to(ETS).with_suffix('').as_posix()
        for f in files if re.search(r'^@Entry', src[rel(f)], re.M)
    )
    routes = json.loads(read(ROOT / 'entry/src/main/resources/base/profile/main_pages.json'))['src']

    api_src = src['entry/src/main/ets/api/ApiService.ets']
    api_paths = sorted(set(re.findall(r"'(/[a-zA-Z][^']*)'", api_src)))

    url_params, whitelist = url_params_and_whitelist(
        src['entry/src/main/ets/types/common.ets'],
        src['entry/src/main/ets/utils/HttpUtil.ets'])

    components = sorted(f.relative_to(ROOT).as_posix()
                        for f in (ETS / 'components').rglob('*.ets'))

    return {
        'ets_file_count': len(files),
        'known_files': sorted(src.keys()),
        'entry_pages': entry_pages,
        'routes': sorted(routes),
        'tab_child_pages': ['pages/Index/IndexPage', 'pages/Library/LibraryPage', 'pages/User/UserPage'],
        'api_paths': api_paths,
        'url_params_fields': url_params,
        'query_whitelist': whitelist,
        'component_files': components,
        'sdk_version': '6.0.0(20)',
    }


def load_baseline():
    if not BASELINE_PATH.exists():
        print('基线文件不存在，请先执行：python tools/verify.py --init')
        sys.exit(2)
    return json.loads(BASELINE_PATH.read_text(encoding='utf-8'))


# ---------------------------------------------------------------- 检查项


def run_checks(base):
    src = {rel(f): read(f) for f in ets_files()}
    files = list(src.keys())

    # ---- S 结构 ----
    # 文件数会随开发增长，所以不比对"数量相等"，而是要求
    # **基线里登记的文件一个都没少**（防止误删/漏提交）。
    removed_files = [p for p in base['known_files'] if p not in src]
    check('S1 基线登记的文件都在（无静默删除）',
          not removed_files,
          f"{len(files)} 个 .ets（基线登记 {len(base['known_files'])}）"
          + (f'  丢失={removed_files}' if removed_files else ''))

    entry_pages = sorted(
        pathlib.Path(f).relative_to('entry/src/main/ets').with_suffix('').as_posix()
        for f in files if re.search(r'^@Entry', src[f], re.M)
    )
    routes = sorted(json.loads(read(ROOT / 'entry/src/main/resources/base/profile/main_pages.json'))['src'])
    check('S2 路由表与 @Entry 一一对应',
          entry_pages == routes,
          f'{len(routes)} 条路由 / {len(entry_pages)} 个入口页' +
          ('' if entry_pages == routes else f' 仅路由={sorted(set(routes) - set(entry_pages))} 仅页面={sorted(set(entry_pages) - set(routes))}'))

    tab_issues = []
    for page in base['tab_child_pages']:
        t = src.get(f'entry/src/main/ets/{page}.ets', '')
        if not t:
            tab_issues.append(f'{page} 缺失')
            continue
        if re.search(r'^@Entry', t, re.M):
            tab_issues.append(f'{page} 不应有 @Entry')
        if 'pageTransition()' in t:
            tab_issues.append(f'{page} 不应有 pageTransition')
    check('S3 Tab 子页无 @Entry / 无 pageTransition', not tab_issues, '; '.join(tab_issues) or '3 个 Tab 子页均正确')

    # S4/S5 以**当前路由表**为准（新增页面必须自动纳入检查）
    missing_pt = [p for p in routes if 'pageTransition()' not in src.get(f'entry/src/main/ets/{p}.ets', '')]
    check('S4 全部路由页有 pageTransition', not missing_pt, '; '.join(missing_pt) or f'{len(routes)} 个路由页齐全')

    need_theme = [f'entry/src/main/ets/{p}.ets' for p in routes + base['tab_child_pages']]
    need_theme.append('entry/src/main/ets/components/BottomPlayer.ets')
    missing_theme = [f for f in need_theme if 'themeVersion' not in src.get(f, '')]
    check('S5 页面与底部播放器订阅 themeVersion', not missing_theme, '; '.join(missing_theme) or f'{len(need_theme)} 个文件均有订阅')

    # ---- C 约束 ----
    pkg = json.loads(read(ROOT / 'oh-package.json5'))
    check('C1 运行期零第三方依赖',
          pkg.get('dependencies') == {},
          f"dependencies={pkg.get('dependencies')}")

    profile = read(ROOT / 'build-profile.json5')
    ok_sdk = base['sdk_version'] in profile and 'API' not in profile
    check('C2 SDK 锁定 6.0.0(20)', ok_sdk, base['sdk_version'])

    bearer_bad = []
    for f in files:
        for i, line in enumerate(src[f].splitlines(), 1):
            if re.search(r"['\"]Bearer\s['\"]?\s*\+", line) or re.search(r"Bearer\s*\+", line):
                bearer_bad.append(f'{f}:{i}')
    check('C3 无手写 Bearer 前缀拼接', not bearer_bad, '; '.join(bearer_bad) or '仅 HttpUtil.setToken 剥离前缀')

    up, wl = url_params_and_whitelist(
        src['entry/src/main/ets/types/common.ets'],
        src['entry/src/main/ets/utils/HttpUtil.ets'])
    check('C4 UrlParams 字段 == buildFullUrl 白名单',
          up == wl,
          f'接口={len(up)} 白名单={len(wl)}' + ('' if up == wl else f' 差异：缺={sorted(set(up) - set(wl))} 多={sorted(set(wl) - set(up))}'))

    nt = re.findall(r'^\s+(this\.notifyTrack\(.*)$', src['entry/src/main/ets/utils/AudioManager.ets'], re.M)
    check('C5 notifyTrack 仍为 3 个触发点',
          len(nt) == 3,
          f'{len(nt)} 处' + ('' if len(nt) == 3 else '  ← 改动了播放内核事件语义，必须复核 HANDOFF 7.5'))

    # ---- U 约定 ----
    items_bad = []
    for f in files:
        if f.endswith('types/common.ets'):
            continue
        for i, line in enumerate(src[f].splitlines(), 1):
            if re.search(r'\.items\b', line) and 'items)' not in line and 'items ===' not in line:
                items_bad.append(f'{f}:{i}')
    check('U1 无 .items 直接访问（须走归一化函数）', not items_bad, '; '.join(items_bad) or '全部经 songItems/artistItems/... 取值')

    mul_bad = []
    for f in files:
        if f.endswith('utils/TrackMapper.ets'):
            continue
        for i, line in enumerate(src[f].splitlines(), 1):
            if re.search(r'\*\s*1000\b', line) and 'LrcParser' not in f:
                mul_bad.append(f'{f}:{i}')
    check('U2 秒→毫秒换算只在 TrackMapper', not mul_bad, '; '.join(mul_bad) or '唯一换算点未扩散')

    allowed_colors = {
        'entry/src/main/ets/pages/Splash/SplashPage.ets',
        'entry/src/main/ets/components/SongRow.ets',            # 封面播放遮罩
        'entry/src/main/ets/pages/Index/IndexPage.ets',          # Banner 指示器
        'entry/src/main/ets/pages/Playlist/PlaylistListPage.ets',  # 封面角标
    }
    color_pat = re.compile(r"'((?:#[0-9A-Fa-f]{3,8})|(?:rgba?\([^)]*\)))'")
    color_bad = []
    for f in files:
        if not (f.startswith('entry/src/main/ets/pages/') or f.startswith('entry/src/main/ets/components/')):
            continue
        if f in allowed_colors:
            continue
        for i, line in enumerate(src[f].splitlines(), 1):
            if color_pat.search(line):
                color_bad.append(f'{f}:{i}')
    check('U3 无新增硬编码色值（ThemeUtil token 之外）', not color_bad, '; '.join(color_bad) or f'{len(allowed_colors)} 个允许文件之外无字面色值')

    conflict = []
    for f in files:
        lines = src[f].splitlines()
        for i, line in enumerate(lines):
            if '.clickEffect(' not in line:
                continue
            for j in range(i - 1, max(-1, i - 12), -1):
                prev = lines[j]
                if prev.lstrip().startswith('.'):
                    if '.animation(' in prev:
                        conflict.append(f'{f}:{i + 1}')
                        break
                else:
                    break
    check('U4 同一节点无 .animation + .clickEffect 并存', not conflict, '; '.join(conflict) or '未发现动画上下文冲突')

    # ---- A 接口 ----
    api_src = src['entry/src/main/ets/api/ApiService.ets']
    api_now = sorted(set(re.findall(r"'(/[a-zA-Z][^']*)'", api_src)))
    # 契约冻结后路径会增长，因此不再要求"与基线完全一致"，
    # 改为要求"全部落在契约登记的路径集合内" + 报告本轮的增删。
    contract_paths = set(CONTRACT_API_PATHS)
    unknown = sorted(set(api_now) - contract_paths)
    not_used = sorted(contract_paths - set(api_now))
    check('A1 接口路径都在契约登记内',
          not unknown,
          f'{len(api_now)} 个路径，契约登记 {len(contract_paths)} 个'
          + (f'  未登记={unknown}' if unknown else '（无未登记路径）')
          + (f'  已登记未使用={len(not_used)} 个' if not_used else ''))

    url_literal = []
    for f in files:
        if not (f.startswith('entry/src/main/ets/pages/') or f.startswith('entry/src/main/ets/components/')):
            continue
        for i, line in enumerate(src[f].splitlines(), 1):
            if re.search(r"'/(song|user|playlist|artist|favorite|comment|history|style|genre|banner|feedback|album|search)/", line):
                # 头像上传走 request.uploadFile，非 HttpUtil，属既有例外
                if 'updateUserAvatar' in line:
                    continue
                url_literal.append(f'{f}:{i}')
    check('A2 页面不手写接口 URL', not url_literal, '; '.join(url_literal) or '唯一例外：UserEditPage 头像上传')

    # ---- K 契约口径（2026-10-02 指数契约冻结后新增） ----
    gdm = src.get('entry/src/main/ets/utils/GlobalDataManager.ets', '')
    threshold = re.search(r'PLAY_REPORT_THRESHOLD_MS\s*:\s*number\s*=\s*(\d+)', gdm)
    check('K1 播放上报阈值 = 30 秒（契约 §2）',
          threshold is not None and threshold.group(1) == '30000',
          f"PLAY_REPORT_THRESHOLD_MS = {threshold.group(1) if threshold else '(缺失)'}")

    # 上报必须挂在进度累计上，不能挂在 trackChange 上（契约 §2 与 HANDOFF 7.5 都明确）
    report_on_progress = 'onProgress(this.progressListener)' in gdm
    report_on_track = re.search(r'onTrackChanged\(track: TrackModel\)[^}]{0,400}reportPlayToCloud', gdm, re.S) is not None
    check('K2 播放上报挂在进度累计、不在 trackChange 上（契约 §2）',
          report_on_progress and not report_on_track,
          f'onProgress 注册={report_on_progress} / trackChange 内直接上报={report_on_track}')

    # 契约 §2：登录走 /history/recordPlay，匿名走 /song/reportPlay
    both_channels = 'ApiService.recordPlay' in gdm and 'ApiService.reportPlay' in gdm
    check('K3 双上报通道（登录 recordPlay / 匿名 reportPlay）',
          both_channels,
          '两条通道都在' if both_channels else '缺少匿名或登录通道')

    # 契约 §7：真实频谱不可用时必须回退模拟动画，不能显示空白
    pdp = src.get('entry/src/main/ets/pages/PlayDetail/PlayDetailPage.ets', '')
    has_fallback = re.search(r'if \(data === null\)\s*\{\s*return this\.barHeight\(', pdp) is not None
    check('K4 频谱保留模拟动画兜底（契约 §7）', has_fallback,
          '有 fallback 分支（无频谱时调 barHeight 模拟）' if has_fallback else '缺少回退模拟实现')

    # 契约 §4.3：歌单可编辑性一律用接口的 canEdit，不得自己比对 userId。
    # 判据收紧到**权限判断方法体内部**：页面上用 userId 做别的事
    # （例如"查看创建者主页"的跳转入口）是合法的，不该被这条拦住。
    canedit_bad = []
    for f in files:
        if not (f.startswith('entry/src/main/ets/pages/') or f.startswith('entry/src/main/ets/components/')):
            continue
        text = src[f]
        if 'canEdit' not in text:
            continue
        # 抓 canEdit 判定方法体。
        # ⚠ 不用「闭括号必须恰好两空格缩进」那种形状依赖的正则 ——
        # 换写法（改缩进、加修饰符、挪到别处）会让正则匹配为空而**静默漏检**。
        # 这里改用括号配平扫描：从 `canEdit(...) : boolean {` 起按花括号计数找结束位置。
        for m in re.finditer(r'canEdit\s*\(\s*\)\s*:\s*boolean\s*\{', text):
            start = m.end() - 1
            depth = 0
            end = None
            for i in range(start, min(len(text), start + 3000)):
                if text[i] == '{':
                    depth += 1
                elif text[i] == '}':
                    depth -= 1
                    if depth == 0:
                        end = i
                        break
            if end is None:
                continue
            body = text[start + 1:end]
            body_code = '\n'.join(ln for ln in body.splitlines()
                                  if not ln.strip().startswith('//'))
            if 'userId' in body_code:
                line_no = text[:m.start()].count('\n') + 1
                canedit_bad.append(f'{f}:{line_no}')
    check('K5 歌单编辑权限用 canEdit，不自己比对 userId（契约 §4.3）',
          not canedit_bad, '; '.join(canedit_bad) or '权限判定仅用 canEdit（userId 仅用于跳转等其它用途）')

    # 契约 §4.4：评论两层结构 → 顶层判定必须看 parentId（回复的回复挂顶层祖先）
    cs = src.get('entry/src/main/ets/components/CommentSection.ets', '')
    top_id_rule = re.search(r'parentId === null \|\| comment\.parentId === undefined', cs) is not None
    uses_reply_count = 'replyCount' in cs and 'replies' in cs
    check('K6 评论按 parentId 定位顶层 + 用 replyCount/replies（契约 §4.4）',
          top_id_rule and uses_reply_count,
          f'parentId 顶层判定={top_id_rule} / replyCount+replies={uses_reply_count}')

    # 契约 §5：详情接口只返回顶层评论，必须有"查看全部 N 条回复"入口
    view_all = re.search(r"'查看全部 ' \+ this\.replyCountOf\(comment\)\.toString\(\) \+ ' 条回复'", cs) is not None
    fetch_replies = 'ApiService.getCommentReplies' in cs
    check('K7 有「查看全部 N 条回复」入口（契约 §5 破坏性变更）',
          view_all and fetch_replies,
          f'入口文案={view_all} / 拉取接口={fetch_replies}')

    # 契约 §4.8：新增 VO 类型必须落在 types/common.ets，不在页面就地声明
    required_types = ('Album', 'AlbumDetail', 'HotKeyword', 'Spectrum', 'ListenReport',
                      'UserStats', 'UserProfile', 'SearchAll')
    common_src = src.get('entry/src/main/ets/types/common.ets', '')
    missing_types = [t for t in required_types
                     if re.search(r'export interface ' + t + r'\b', common_src) is None]
    check('K8 契约新增 VO 定义在 types/common.ets（契约 §4.8）',
          not missing_types,
          '; '.join(missing_types) or f'{len(required_types)} 个新类型都在')

    # ---- L 新增功能的「响应式与健壮性」约定（2026-10-02 审计后固化） ----
    #
    # 这些坑的共同点：**编译能过、构建 0 告警，但运行时界面不更新/悄无声息地失效**。
    # 只靠构建与人工 review 拦不住，所以写成检查项。

    # L1 @State 赋值必须换引用：`x = obj; obj.field = v; this.x = obj;` 这种写法
    # 前后引用相同，ArkUI 判定无变化 → 界面不刷新。
    state_self_assign = []
    for f in files:
        for i, line in enumerate(src[f].splitlines(), 1):
            # 形如 `this.album = album;` 且上一行刚改过 album 的字段（同引用回写）
            m = re.search(r'this\.(\w+)\s*=\s*(\w+);\s*$', line)
            if m is None:
                continue
            var = m.group(2)
            window = '\n'.join(src[f].splitlines()[max(0, i - 6):i - 1])
            if re.search(re.escape(var) + r'\.\w+\s*=', window) and re.search(r'@State\s+' + m.group(1) + r'\b', src[f]):
                state_self_assign.append(f'{f}:{i}')
    check('L1 @State 未被"同引用回写"（会导致界面不刷新）',
          not state_self_assign,
          '; '.join(state_self_assign) or '未发现 this.x = x 式的同引用赋值')

    # L2 ArkTS 不支持非空断言 `!`（arkts-no-non-null-assertion）
    non_null = []
    for f in files:
        in_block = False
        for i, line in enumerate(src[f].splitlines(), 1):
            stripped = line.strip()
            # 跟踪块注释，避免把文档里举例的 `this.x!.y` 当成代码
            if in_block:
                if '*/' in stripped:
                    in_block = False
                continue
            if stripped.startswith('/*'):
                if '*/' not in stripped:
                    in_block = True
                continue
            code = line.split('//')[0]
            if re.search(r'\bthis\.\w+!\s*\.', code) or re.search(r'\w+!\s*\.\w+\(', code):
                non_null.append(f'{f}:{i}')
    check('L2 无非空断言 `!`（ArkTS 不支持）',
          not non_null,
          '; '.join(non_null) or '未使用非空断言')

    # L3 评论组件的展开/加载状态必须靠版本号驱动重绘。
    # ForEach 的 key 是 commentId，只改 expandedIds/repliesMap 而不动 key 不会重建子组件，
    # 必须有一个显式读取的 @State 计数器。
    tick_driven = ('uiTick' in cs and re.search(r'Text\(this\.uiTick\.toString\(\)\)', cs) is not None)
    check('L3 评论区展开状态由版本号驱动重绘（ForEach key 不变问题）',
          tick_driven,
          'uiTick 计数器已在 build 中显式读取' if tick_driven else '缺少版本号驱动，展开/点赞可能不刷新')

    # L4 一次播放只上报一次：必须有"本轮已报"标记，且该标记只在 beginPlayRound 复位。
    #
    # ⚠ 这条规则曾经方向写反（要求"上报后清零 playedMs + 禁止任何已报标记"），
    # 结果把"每 30 秒重复计数"这个 bug 锁成了必须满足 —— 门禁全绿反而掩盖了它
    # （后端审计 2026-10-02 抓出：318 秒的歌会被计约 10 次）。
    # 教训：**修 bug 必须同时修规则**，否则下次改回去门禁也不会喊。
    #
    # 判定依据（三条都要满足）：
    #   a) 声明了 reportedThisCycle 标记
    #   b) beginPlayRound 里把它复位（重播/切歌才开新一轮）
    #   c) reportOnce 里先查标记再置位（保证幂等）
    has_cycle_flag = re.search(r'private\s+reportedThisCycle\s*:\s*boolean', gdm) is not None
    reset_in_begin = re.search(
        r'private beginPlayRound\([^)]*\)[\s\S]{0,300}?this\.reportedThisCycle\s*=\s*false', gdm) is not None
    guard_in_report = re.search(
        r'private reportOnce\(\)[\s\S]{0,400}?this\.reportedThisCycle\s*=\s*true', gdm) is not None
    # 上报路径里不得再清零 playedMs（那正是重复计数的根因）
    no_reset_in_report = re.search(
        r'private reportOnce\(\)[\s\S]{0,400}?this\.playedMs\s*=\s*0', gdm) is None
    check('L4 一次播放只上报一次（标记只在 beginPlayRound 复位）',
          has_cycle_flag and reset_in_begin and guard_in_report and no_reset_in_report,
          f'有标记={has_cycle_flag} / begin 复位={reset_in_begin}'
          f' / report 置位={guard_in_report} / report 内未清零={no_reset_in_report}')

    # L4b 重播必须能开新一轮：单曲循环走 seekTo(0)+restartCurrent()，不发 onTrackChange，
    # 因此需要在进度里识别"位置回落到开头"并 beginPlayRound，否则第二圈不计数。
    replay_detected = re.search(
        r'delta <= 0 && this\.lastProgressMs > 1000 && currentTime < 1000[\s\S]{0,200}?beginPlayRound',
        gdm) is not None
    check('L4b 识别"回到开头"以开启新一轮（单曲循环每圈都计数）',
          replay_detected,
          '已识别进度回落并 beginPlayRound' if replay_detected else '缺少重播识别，单曲循环第二圈不计数')

    # L5 只有真换歌才重置计时：notifyTrack 有 3 个触发点，无条件重置会让收藏操作清零计时
    guarded_reset = re.search(r'onTrackChanged\(track: TrackModel\)[^}]{0,200}if \(track\.id !== this\.roundTrackId\)', gdm, re.S) is not None
    check('L5 计时只在真换歌时重置（收藏不打断计时）',
          guarded_reset,
          'onTrackChanged 内有 roundTrackId 比对' if guarded_reset else '缺少比对，收藏操作会清零计时')

    # L6 频谱「无数据」集合必须有上限（否则长时间浏览会无界增长），
    # 且清理入口必须真的被调用（否则上限再合理也只在单次会话内生效）。
    sp = src.get('entry/src/main/ets/utils/SpectrumUtil.ets', '')
    bounded = 'MISSING_LIMIT' in sp and re.search(r'missing\.size >= MISSING_LIMIT', sp) is not None
    has_caller = re.search(r'SpectrumUtil\.clear\(\)', pdp) is not None
    check('L6 频谱 missing 有上限且清理入口被调用',
          bounded and has_caller,
          f'MISSING_LIMIT 生效={bounded} / clear() 有调用点={has_caller}')

    # L7 下载等待必须有「任务已结束」的兜底查询，否则监听挂晚了 promise 永不 settle
    dm = src.get('entry/src/main/ets/utils/DownloadManager.ets', '')
    has_state_probe = (re.search(r'if \(info\.status === request\.SESSION_SUCCESSFUL\)', dm) is not None
                       and re.search(r'if \(info\.status === request\.SESSION_FAILED\)', dm) is not None
                       and re.search(r'task\.getTaskInfo\(\)\.then', dm) is not None)
    check('L7 下载等待有任务状态兜底（防 promise 永不返回）',
          has_state_probe,
          'getTaskInfo().then + SESSION_SUCCESSFUL/FAILED 兜底' if has_state_probe else '缺少状态兜底')

    # L8 分页失败要回退页码，否则下一页请求会跳过失败页（数据永久丢失）。
    # 要求 **catch 分支里** 有回退（业务 code!==0 的分支另有回退），
    # 否则网络异常时页码仍会前进。
    page_pages = [f for f in files if f.endswith(('AlbumListPage.ets', 'StylePage.ets'))]
    no_rollback = []
    for f in page_pages:
        text = src[f]
        has_catch_rollback = re.search(
            r'catch \(error\)[\s\S]{0,500}?this\.currentPage\s*=\s*Math\.max\(1,\s*this\.currentPage - 1\)',
            text) is not None
        if not has_catch_rollback:
            no_rollback.append(f)
    check('L8 新增分页页在请求异常时回退页码',
          not no_rollback,
          '; '.join(no_rollback) or '分页页的 catch 分支均回退了页码')

    # L9 不得有未使用的导入（编译期能过，但属明显疏漏）
    # 判定方式：把 import 行整行去掉后再数该符号出现次数 ——
    # 不能直接在全文数，因为 `import { FormatUtil } from '../../utils/FormatUtil'`
    # 会在符号名与路径里各出现一次，看起来像"用了两遍"。
    unused_imports = []
    for f in files:
        text = src[f]
        lines = text.splitlines()
        body_lines = [ln for ln in lines if not ln.strip().startswith('import ')]
        body = '\n'.join(body_lines)
        for m in re.finditer(r'^import \{ ([^}]+) \} from', text, re.M):
            for raw in m.group(1).split(','):
                sym = raw.strip()
                if not sym or sym == 'type':
                    continue
                name = sym.split(' as ')[-1].strip()
                if re.search(r'\b' + re.escape(name) + r'\b', body) is None:
                    unused_imports.append(f'{f}:{name}')
    check('L9 无未使用的导入', not unused_imports,
          '; '.join(unused_imports) or f'{len(files)} 个文件的导入均被使用')

    # L10 父页面刷新评论后必须清掉展开缓存，否则用户看到的是过期回复
    #（父页面重载拿到的是最新 replyCount 与预览，缓存里的旧全量回复会盖住它）
    invalidates_cache = re.search(
        r'onCommentsChanged\(\)[\s\S]{0,400}?this\.repliesMap\.clear\(\)', cs) is not None
    check('L10 评论父刷新时失效展开缓存（避免显示过期回复）',
          invalidates_cache,
          'onCommentsChanged 内已清 repliesMap' if invalidates_cache else '刷新后仍用旧回复缓存')

    # L11 公共列表的红心必须走本地收藏集合（契约 §8 第 11 条）。
    # 这些接口返回的 likeStatus 恒为 0，直接用它会让红心永远是空心。
    song_row = src.get('entry/src/main/ets/components/SongRow.ets', '')
    uses_store = re.search(r'FavoriteStore\.getInstance\(\)\.isFavorite\(', song_row) is not None
    no_raw_like = re.search(r'this\.song\.likeStatus === 1 \? \$r\(\'sys\.symbol\.heart_fill\'\)', song_row) is None
    check('L11 红心走 FavoriteStore 而非裸 likeStatus（契约 §8 第 11 条）',
          uses_store and no_raw_like,
          f'用 FavoriteStore={uses_store} / 无裸 likeStatus 渲染={no_raw_like}')

    # L12 所有收藏入口必须经过 setLikeStatus（它是维护收藏集合的唯一汇聚点）
    favorite_store = src.get('entry/src/main/ets/utils/FavoriteStore.ets', '')
    store_maintained = 'setFavorite' in favorite_store
    audio_src = src.get('entry/src/main/ets/utils/AudioManager.ets', '')
    audio_maintains = re.search(
        r'setLikeStatus\(songId: number, status: number\)[\s\S]{0,300}?FavoriteStore\.getInstance\(\)\.setFavorite',
        audio_src) is not None
    check('L12 收藏集合在 setLikeStatus 统一维护（唯一汇聚点）',
          store_maintained and audio_maintains,
          f'FavoriteStore 有 setFavorite={store_maintained} / setLikeStatus 内维护={audio_maintains}')

    # L13 UserProfilePage 必须有可达入口（曾经零调用 → 页面白做）。
    # 两个入口分别校验：评论区点用户名/头像、歌单详情点创建者。
    # 只查"总共有入口"是不够的 —— 少一个入口时总数仍 >0，会漏报。
    entry_comment = re.search(
        r"NavUtil\.push\('pages/UserProfile/UserProfilePage'", cs) is not None
    pld = src.get('entry/src/main/ets/pages/PlaylistDetail/PlaylistDetailPage.ets', '')
    entry_playlist = re.search(
        r"NavUtil\.push\('pages/UserProfile/UserProfilePage'", pld) is not None
    check('L13 UserProfilePage 两个入口都在（评论 + 歌单创建者）',
          entry_comment and entry_playlist,
          f'评论入口={entry_comment} / 歌单入口={entry_playlist}')

    # L14 已封装的契约端点不得"零调用"（封装了就要接线，否则白做）
    api_src_full = src.get('entry/src/main/ets/api/ApiService.ets', '')
    api_methods = re.findall(r'^\s+static (\w+)\(', api_src_full, re.M)
    non_api_src = '\n'.join(v for k, v in src.items()
                            if not k.endswith('api/ApiService.ets'))
    # 剔除注释后再判"有没有被调用"，否则「注释里写了 ApiService.xxx」会被误当成已接线
    callable_src = '\n'.join(
        '\n'.join(ln for ln in v.splitlines() if not ln.strip().startswith('//'))
        for k, v in src.items() if not k.endswith('api/ApiService.ets'))
    unwired = [m for m in api_methods
               if re.search(r'ApiService\.' + re.escape(m) + r'\s*\(', callable_src) is None]
    # 允许的例外：**逐条给出理由**，改这个集合必须说明为什么
    # （早先误把已接线的 getSongLyric 与不存在的方法写进来，等于永久豁免，被审计指出）
    allowed_unwired = {
        'getSongsByIds',      # 批量取歌：队列恢复目前走本地持久化，暂无场景
        'getPlaylistStatus',  # 歌单详情已带 canEdit，无需单独调
        'getRandomArtists',   # 不在匿名放行名单，未登录会 401，需先判登录态
        'getPlayHistoryCount',  # 历史页用分页 total，不需要单独计数接口
        'getStylesBySong',    # 风格字典暂只有浏览页在用 getAllStyles
    }
    unexpected = sorted(set(unwired) - allowed_unwired)
    check('L14 契约端点无"意外零调用"（封装即接线）',
          not unexpected,
          '; '.join(unexpected) or f'{len(allowed_unwired)} 个已登记的例外之外无零调用')

    # L15 收藏状态变化必须自增版本号（否则跨页面的红心不会即时刷新）
    fs = src.get('entry/src/main/ets/utils/FavoriteStore.ets', '')
    has_tick_key = re.search(r"TICK_KEY: string = 'favoriteTick'", fs) is not None
    bump_in_set = re.search(
        r'setFavorite\(songId: number, favorite: boolean\)[\s\S]{0,400}?FavoriteStore\.bumpTick\(\)',
        fs) is not None
    row_links = re.search(r'@StorageLink\(FavoriteStore\.TICK_KEY\)', song_row) is not None
    check('L15 收藏变化广播版本号且 SongRow 订阅（跨页红心即时刷新）',
          has_tick_key and bump_in_set and row_links,
          f'有 TICK_KEY={has_tick_key} / setFavorite 内自增={bump_in_set} / SongRow 订阅={row_links}')

    # L16 FavoriteStore 首页拉取失败不得清空集合（否则红心整会话失效且不再重试）
    guard_first_page = re.search(r'if \(!firstPageOk\)', fs) is not None
    not_loaded_on_fail = re.search(r'this\.loaded = completed', fs) is not None
    check('L16 FavoriteStore 首页失败保留旧集合（不置 loaded）',
          guard_first_page and not_loaded_on_fail,
          f'首页失败保护={guard_first_page} / loaded 只在完成时置位={not_loaded_on_fail}')

    # L17 删除历史记录不得重置本轮计时（会让同一段播放获得二次上报机会）。
    # 先剔掉注释行 —— 那条"刻意不重置"的说明里就写着 beginPlayRound，会被误判。
    gdm_code = '\n'.join(ln for ln in gdm.splitlines()
                         if not ln.strip().startswith('//'))
    reset_on_remove = re.search(
        r'async removeRecentPlay\(id: string\)[\s\S]{0,400}?beginPlayRound\(',
        gdm_code) is not None
    check('L17 removeRecentPlay 不重置本轮计时（防二次上报）',
          not reset_on_remove,
          '未重置本轮' if not reset_on_remove else '仍在 removeRecentPlay 里 beginPlayRound，会造成二次计数')

    # ---- M 频谱流畅度（2026-10-03 优化后固化） ----
    #
    # 这三条守住"频谱跟得上音频"的三个必要机制，缺任一条都会退化成阶跃跳变：
    #   ① 本地时钟：timeUpdate 约 4Hz，不能用它当渲染位置
    #   ② 帧间插值：数据 20Hz、渲染 60fps，不插值就是"三帧不动一帧跳"
    #   ③ 节拍与动画时长：真实/模拟共用节拍，动画时长对齐 frameMs
    sp2 = src.get('entry/src/main/ets/utils/SpectrumUtil.ets', '')

    # M1 插值取帧存在且被播放页使用
    has_interp = re.search(r'static bandsAtInterpolated\(', sp2) is not None
    uses_interp = re.search(r'SpectrumUtil\.bandsAtInterpolated\(', pdp) is not None
    check('M1 频谱帧间插值存在且被使用（20Hz 数据 / 60fps 渲染）',
          has_interp and uses_interp,
          f'有 bandsAtInterpolated={has_interp} / 播放页在用={uses_interp}')

    # M2 播放页有本地时钟，且 barHeightOf 用 nowMs() 而不是 this.progress
    has_clock = (re.search(r'private\s+nowMs\(\)\s*:\s*number', pdp) is not None
                 and re.search(r'private\s+syncClock\(', pdp) is not None)
    bar_uses_clock = re.search(
        r'private barHeightOf\([^)]*\)[\s\S]{0,600}?this\.nowMs\(\)', pdp) is not None
    bar_uses_progress = re.search(
        r'private barHeightOf\([^)]*\)[\s\S]{0,600}?bandsAt(?:Interpolated)?\(data, this\.progress',
        pdp) is not None
    check('M2 频谱用本地时钟取帧（不直接用 4Hz 的 progress）',
          has_clock and bar_uses_clock and not bar_uses_progress,
          f'有 nowMs/syncClock={has_clock} / barHeightOf 用 nowMs={bar_uses_clock}'
          f' / 仍用 progress={bar_uses_progress}')

    # M3 帧调度优先 displaySync，且真实/模拟共用一个节拍
    uses_displaysync = re.search(r"displaySync\.create\(\)", pdp) is not None
    has_fallback = re.search(r'SPECTRUM_FRAME_MS', pdp) is not None
    check('M3 帧调度 displaySync 优先 + 定时器兜底',
          uses_displaysync and has_fallback,
          f'displaySync={uses_displaysync} / 兜底常量={has_fallback}')

    # M4 频谱柱子的动画时长对齐 frameMs（50），不是旧的 Motion.PULSE(90)
    bar_anim_ok = re.search(
        r'SPECTRUM_BAR_ANIM_MS\s*:\s*number\s*=\s*50', pdp) is not None
    pulse_on_bar = re.search(
        r'\.height\(this\.barHeightOf\([^)]*\)\)[\s\S]{0,400}?\.animation\(\{\s*duration:\s*Motion\.PULSE',
        pdp) is not None
    check('M4 频谱柱子动画时长对齐 frameMs=50（不用 Motion.PULSE=90）',
          bar_anim_ok and not pulse_on_bar,
          f'常量=50: {bar_anim_ok} / 仍挂 Motion.PULSE: {pulse_on_bar}')

    # M5 模拟动画相位按真实时间算（否则节拍提高后动画会快 5 倍多）
    sim_time_phase = re.search(
        r'private barHeight\([^)]*\)[\s\S]{0,400}?Date\.now\(\)', pdp) is not None
    check('M5 模拟动画相位按时间而非计数值（节拍变化不影响速度）',
          sim_time_phase,
          'barHeight 用 Date.now() 算相位' if sim_time_phase else '仍按 spectrumTick 计数值算相位')

    nav_src = src.get('entry/src/main/ets/utils/NavUtil.ets', '')

    # ---- N 启动链路鲁棒性（2026-10-05 白屏事故后固化） ----
    #
    # 事故链条：getMainWindowSync() 在窗口未就绪时抛 1300002 →
    # 与初始化同 try → 跳过 setUIContext → 启动页跳转时 UIContext 为 null
    # （旧代码 `as UIContext` 把 null 谎报成对象）→ 抛错被 catch 吞 →
    # 停在已淡出的启动页 = 白屏。
    # 四条检查分别守住链条上的四个环节。
    entry_src = src.get('entry/src/main/ets/entryability/EntryAbility.ets', '')

    # N1 窗口获取不得与「应用初始化」共用同一个 try。
    # 判据：包含 getMainWindowSync 的那个 try 块里**不能出现** initialize / ThemeUtil.init ——
    # 事故就是这样发生的：窗口异常把后面的初始化一起带走了。
    window_block_clean = True
    for m in re.finditer(r'try\s*\{', entry_src):
        start = m.end() - 1
        depth = 0
        end = None
        for i in range(start, min(len(entry_src), start + 4000)):
            ch = entry_src[i]
            if ch == '{':
                depth += 1
            elif ch == '}':
                depth -= 1
                if depth == 0:
                    end = i
                    break
        if end is None:
            continue
        block = entry_src[start:end]
        if 'getMainWindowSync()' not in block:
            continue
        # 这是"取窗口"那段 try：里面不能有初始化调用
        if re.search(r'ThemeUtil\.init\(\)|initialize\(\)|AudioManager\.getInstance\(\)\.restore\(\)', block):
            window_block_clean = False
        break
    init_separate = len(re.findall(r'\n\s+try \{', entry_src)) >= 2
    check('N1 入口把「取窗口」与「应用初始化」分成独立 try',
          window_block_clean and init_separate,
          f'取窗口的 try 内无初始化={window_block_clean} / 至少两段 try={init_separate}')

    # N2 AppContext 不得用 `as UIContext` 掩盖 null（要抛出点名错误）
    app_ctx = src.get('entry/src/main/ets/utils/AppContext.ets', '')
    # 先剔掉注释行：文件头注释里正是在解释"不要用 as UIContext"，别把它当成代码
    app_ctx_code = '\n'.join(ln for ln in app_ctx.splitlines()
                             if not ln.strip().startswith('//')
                             and not ln.strip().startswith('*')
                             and not ln.strip().startswith('/*'))
    no_null_cast = re.search(r'as UIContext', app_ctx_code) is None
    throws_named = re.search(r'UIContext 尚未就绪', app_ctx_code) is not None
    check('N2 AppContext 不谎报 null（未就绪时抛明确错误）',
          no_null_cast and throws_named,
          f'无 as 断言={no_null_cast} / 有明确错误文案={throws_named}')

    # N3 首屏页面必须补注入 UIContext（EntryAbility 失败时的唯一兜底）
    splash = src.get('entry/src/main/ets/pages/Splash/SplashPage.ets', '')
    main_tabs = src.get('entry/src/main/ets/pages/MainTabs/MainTabs.ets', '')
    splash_inject = re.search(r'NavUtil\.setPageUIContext\(this\.getUIContext\(\)\)', splash) is not None
    tabs_inject = re.search(r'NavUtil\.setPageUIContext\(this\.getUIContext\(\)\)', main_tabs) is not None
    check('N3 首屏页面补注入 UIContext（Splash + MainTabs）',
          splash_inject and tabs_inject,
          f'Splash 注入={splash_inject} / MainTabs 注入={tabs_inject}')

    # N4 启动页跳转失败必须可见（恢复不透明 + 提示），不能留白屏
    skips_silently = re.search(
        r'private gotoMain\(\)[\s\S]{0,600}?NavUtil\.replace\(', splash) is None
    handles_failure = re.search(
        r'private gotoMain\(\)[\s\S]{0,700}?navError', splash) is not None
    replace_returns_bool = re.search(r'static replace\(url: string\): boolean', nav_src) is not None
    check('N4 启动页跳转失败可见（不留白屏）',
          handles_failure and replace_returns_bool and not skips_silently,
          f'失败处理={handles_failure} / replace 返回布尔={replace_returns_bool}'
          f' / 仍是裸调用={skips_silently}')

        # ---- P 仓库卫生 ----
    try:
        tracked = subprocess.run(['git', 'ls-files'], cwd=ROOT, capture_output=True, text=True,
                                 encoding='utf-8', errors='replace').stdout
    except Exception as exc:  # noqa: BLE001
        tracked = ''
        check('P1 仓库卫生', False, f'git 调用失败：{exc}')
    else:
        dirty = [x for x in tracked.splitlines()
                 if re.search(r'local\.properties|oh_modules|/build/|\.mimosa', x)]
        check('P1 无构建产物/本地配置入库', not dirty, '; '.join(dirty) or '未跟踪 local.properties / oh_modules / build / .mimosa')


# ---------------------------------------------------------------- 主流程


def main():
    ap = argparse.ArgumentParser(description='ShiHuaMusic 测试基准校验')
    ap.add_argument('--init', action='store_true', help='重新冻结基线')
    ap.add_argument('--json', action='store_true',
                    help='兼容保留：结果始终写入 tools/.last-verify.json')
    args = ap.parse_args()

    if args.init:
        data = collect_baseline()
        BASELINE_PATH.write_text(json.dumps(data, ensure_ascii=False, indent=2) + '\n',
                                 encoding='utf-8', newline='\n')
        print(f'基线已写入 {rel(BASELINE_PATH)}')
        print(f"  .ets 文件 {data['ets_file_count']} 个 / 路由 {len(data['routes'])} 条 / 接口路径 {len(data['api_paths'])} 个")
        return 0

    base = load_baseline()
    run_checks(base)

    passed = sum(1 for _, ok, _ in results if ok)
    total = len(results)
    print('=' * 72)
    print('ShiHuaMusic 测试基准校验')
    print('=' * 72)
    for cid, ok, detail in results:
        print(f"[{'PASS' if ok else 'FAIL'}] {cid}")
        if detail:
            print(f'        {detail}')
    print('-' * 72)
    print(f'结果：{passed}/{total} 通过')

    # 结果始终落盘（含源码指纹），audit.py 靠它判断结论是否对应当前代码
    fingerprint = workspace_fingerprint()
    payload = {
        'passed': passed,
        'total': total,
        'checks': [{'id': c, 'ok': o, 'detail': d} for c, o, d in results],
        'fingerprint': fingerprint,
        'timestamp': datetime.datetime.now().strftime('%Y-%m-%d %H:%M:%S'),
        'head': head_rev(),
    }
    RESULT_PATH.write_text(json.dumps(payload, ensure_ascii=False, indent=2) + '\n',
                           encoding='utf-8', newline='\n')
    print(f'源码指纹：{fingerprint["digest"]}（{fingerprint["file_count"]} 个文件）')

    if passed != total:
        print()
        print('存在失败项。请对照 HANDOFF.md 第 2 节（硬约束）与第 7 节（踩坑清单）复核改动。')
        return 1
    print()
    print('静态校验全部通过。下一步：tools/build.bat 后台构建 + python tools/audit.py 审计本次改动。')
    return 0


def head_rev():
    """当前提交号（取不到就留空，不影响指纹判定）"""
    try:
        r = subprocess.run(['git', 'rev-parse', '--short', 'HEAD'], cwd=ROOT,
                           capture_output=True, text=True, encoding='utf-8', errors='replace')
        return r.stdout.strip() if r.returncode == 0 else ''
    except Exception:  # noqa: BLE001
        return ''


if __name__ == '__main__':
    sys.exit(main())
