#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
校验器自测（ShiHuaMusic 鸿蒙端）

用途：证明 tools/verify.py 的检查项**真的能抓出违规**，而不是永远返回 PASS。
做法：把仓库里对应的源文件复制到临时目录，在那里故意破坏一条约束，
      再对临时目录跑一遍校验器，断言「必须失败」，最后清理。

用法：
    python tools/selftest.py

退出码：0 = 校验器行为符合预期；1 = 校验器漏报（需要修 verify.py）。
"""
import pathlib
import re
import shutil
import subprocess
import sys
import tempfile

ROOT = pathlib.Path(__file__).resolve().parent.parent
PY = sys.executable

try:
    sys.stdout.reconfigure(encoding='utf-8', errors='replace')
except Exception:  # noqa: BLE001
    pass

# 复制到临时仓库时需要的最小文件集
COPY_FILES = [
    'oh-package.json5',
    'build-profile.json5',
    'entry/oh-package.json5',
    'entry/src/main/resources/base/profile/main_pages.json',
    'tools/verify.py',
    'tools/audit.py',
    'tools/baseline.json',
]


def build_fake_repo(dest):
    for item in COPY_FILES:
        src = ROOT / item
        if not src.exists():
            return f'缺少源文件 {item}'
        target = dest / item
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(src, target)
    shutil.copytree(ROOT / 'entry/src/main/ets', dest / 'entry/src/main/ets')
    # git 卫生检查需要 git 上下文，临时目录不是仓库，这里放宽：跳过 P1
    return None


def run_verify(dest):
    r = subprocess.run([PY, str(dest / 'tools' / 'verify.py')],
                       cwd=str(dest), capture_output=True, text=True,
                       encoding='utf-8', errors='replace')
    failed = re.findall(r'^\[FAIL\] (\S+)', r.stdout, re.M)
    return r.returncode, failed, r.stdout


def patch(path, old, new, must_hit=1):
    text = path.read_text(encoding='utf-8-sig')
    if text.count(old) != must_hit:
        raise SystemExit(f'anchor 命中 {text.count(old)} 次（期望 {must_hit}）：{old!r}')
    path.write_text(text.replace(old, new, must_hit), encoding='utf-8', newline='\n')


CASES = [
    ('C4 query 白名单缺字段（HANDOFF 7.1 踩坑）',
     'entry/src/main/ets/utils/HttpUtil.ets',
     "    HttpUtil.pushParam(parts, 'keyword', params.keyword);\n",
     ''),
    ('U3 页面出现硬编码色值',
     'entry/src/main/ets/pages/Rank/RankPage.ets',
     "  build() {",
     "  build() {\n    const leak = '#FF0000';"),
    ('U1 直接访问 data.items（HANDOFF 7.3 踩坑）',
     'entry/src/main/ets/pages/Rank/RankPage.ets',
     "  build() {",
     "  build() {\n    const n = this.songs.items.length;"),
    ('U2 秒→毫秒换算扩散到页面',
     'entry/src/main/ets/pages/Rank/RankPage.ets',
     "  build() {",
     "  build() {\n    const ms = 3 * 1000;"),
    ('S4 删除路由页的 pageTransition',
     'entry/src/main/ets/pages/Rank/RankPage.ets',
     'pageTransition()',
     'pageTransitionRemoved()'),
    ('A1 改动接口路径',
     'entry/src/main/ets/api/ApiService.ets',
     "'/song/getRecommendedSongs'",
     "'/song/getRecommendedSongsV2'"),
    # ---- 契约口径（K 组，2026-10-02 契约冻结后新增） ----
    ('K1 播放上报阈值被改成 20 秒（契约 §2 要求 30 秒）',
     'entry/src/main/ets/utils/GlobalDataManager.ets',
     'PLAY_REPORT_THRESHOLD_MS: number = 30000',
     'PLAY_REPORT_THRESHOLD_MS: number = 20000'),
    ('K2 播放上报改挂 trackChange（契约 §2 禁止）',
     'entry/src/main/ets/utils/GlobalDataManager.ets',
     'this.audioManager.onProgress(this.progressListener);',
     'this.audioManager.onTrackChange(this.progressListener);'),
    ('K3 去掉匿名上报通道（契约 §2 要求双通道）',
     'entry/src/main/ets/utils/GlobalDataManager.ets',
     'await ApiService.reportPlay(numericId);',
     'await ApiService.recordPlay(numericId);'),
    ('K4 频谱去掉模拟动画兜底（契约 §7 要求回退）',
     'entry/src/main/ets/pages/PlayDetail/PlayDetailPage.ets',
     'if (data === null) {\n      return this.barHeight(index, total);',
     'if (data === null) {\n      return 0;'),
    ('K5 歌单编辑权限改自己比对 userId（契约 §4.3 要求用 canEdit）',
     'entry/src/main/ets/pages/PlaylistDetail/PlaylistDetailPage.ets',
     'private canEdit(): boolean {',
     'private canEdit(): boolean {\n    const bogus = this.playlist !== null && this.playlist.userId === 1;'),
    ('K6 评论不再处理 parentId（契约 §4.4 两层结构）',
     'entry/src/main/ets/components/CommentSection.ets',
     'comment.parentId === null || comment.parentId === undefined',
     'false'),
    ('K7 去掉「查看全部回复」入口（契约 §5 破坏性变更）',
     'entry/src/main/ets/components/CommentSection.ets',
     "'查看全部 ' + this.replyCountOf(comment).toString() + ' 条回复'",
     "'回复'"),
    ('K8 契约新增 VO 未定义在 types/common.ets（契约 §4.8）',
     'entry/src/main/ets/types/common.ets',
     'export interface Spectrum {',
     'interface ShiftedSpectrum {'),
    # ---- 新增功能的响应式与健壮性（L 组，2026-10-02 审计后固化） ----
    ('L1 @State 同引用回写（界面不会刷新）',
     'entry/src/main/ets/pages/Album/AlbumDetailPage.ets',
     'this.album = next;',
     'const sameRef = this.album;\n        sameRef.songs = [];\n        this.album = sameRef;'),
    ('L2 出现非空断言 `!`（ArkTS 不支持）',
     'entry/src/main/ets/pages/ListenStats/ListenStatsPage.ets',
     'return 6 + point.count / this.maxTrendCount(report.dailyTrend) * 60;',
     'return 6 + point.count / this.maxTrendCount(this.report!.dailyTrend) * 60;'),
    ('L3 评论区展开状态不再由版本号驱动',
     'entry/src/main/ets/components/CommentSection.ets',
     'Text(this.uiTick.toString())',
     'Text(this.replyTargetId.toString())'),
    ('L4 去掉"本轮已报"标记（会每 30 秒重复计数）',
     'entry/src/main/ets/utils/GlobalDataManager.ets',
     '    if (this.roundTrackId.length === 0 || this.reportedThisCycle) {\n      return;\n    }\n    this.reportedThisCycle = true;',
     '    if (this.roundTrackId.length === 0) {\n      return;\n    }'),
    ('L4 上报里改回清零 playedMs（重复计数根因）',
     'entry/src/main/ets/utils/GlobalDataManager.ets',
     '    this.reportedThisCycle = true;\n    this.reportPlayToCloud(this.roundTrackId);',
     '    this.reportedThisCycle = true;\n    this.playedMs = 0;\n    this.reportPlayToCloud(this.roundTrackId);'),
    ('L4b 去掉"回到开头"识别（单曲循环第二圈不计数）',
     'entry/src/main/ets/utils/GlobalDataManager.ets',
     'if (delta <= 0 && this.lastProgressMs > 1000 && currentTime < 1000) {',
     'if (false) {'),
    ('L5 计时不再判断真换歌（收藏会打断计时）',
     'entry/src/main/ets/utils/GlobalDataManager.ets',
     'if (track.id !== this.roundTrackId) {\n      this.beginPlayRound(track.id);\n    }',
     'this.beginPlayRound(track.id);'),
    ('L6 频谱 missing 集合去掉上限（会无界增长）',
     'entry/src/main/ets/utils/SpectrumUtil.ets',
     'if (SpectrumUtil.missing.size >= MISSING_LIMIT) {',
     'if (false) {'),
    ('L7 下载等待去掉任务状态兜底（promise 可能永不返回）',
     'entry/src/main/ets/utils/DownloadManager.ets',
     'if (info.status === request.SESSION_SUCCESSFUL) {',
     'if (false) {'),
    ('L8 分页失败不回退页码（会跳页）',
     'entry/src/main/ets/pages/Album/AlbumListPage.ets',
     "      console.error('加载专辑列表失败: ' + JSON.stringify(error));\n      if (!reset) {\n        this.currentPage = Math.max(1, this.currentPage - 1);\n      }",
     "      console.error('加载专辑列表失败: ' + JSON.stringify(error));"),
    ('L9 引入未使用的导入',
     'entry/src/main/ets/pages/UserProfile/UserProfilePage.ets',
     "import { NavParams, Playlist, UserProfile } from '../../types/common';",
     "import { NavParams, Playlist, UserProfile } from '../../types/common';\nimport { FormatUtil } from '../../utils/FormatUtil';"),
    ('L10 父刷新后不清评论展开缓存（会显示过期回复）',
     'entry/src/main/ets/components/CommentSection.ets',
     'this.list = this.deepCopy(this.comments);\n    this.repliesMap.clear();',
     'this.list = this.deepCopy(this.comments);'),
    ('L6b 频谱 clear() 去掉调用点（清理入口形同虚设）',
     'entry/src/main/ets/pages/PlayDetail/PlayDetailPage.ets',
     '    // 释放频谱缓存：单首 100–160KB，用户可能只是路过播放页，没必要常驻内存\n    SpectrumUtil.clear();',
     ''),
    ('L11 红心改回裸 likeStatus（公共列表恒空心）',
     'entry/src/main/ets/components/SongRow.ets',
     'SymbolGlyph(this.isLiked() ? $r(\'sys.symbol.heart_fill\') : $r(\'sys.symbol.heart\'))',
     "SymbolGlyph(this.song.likeStatus === 1 ? $r('sys.symbol.heart_fill') : $r('sys.symbol.heart'))"),
    ('L12 setLikeStatus 不再维护收藏集合（红心不更新）',
     'entry/src/main/ets/utils/AudioManager.ets',
     '    FavoriteStore.getInstance().setFavorite(songId, status === 1);\n',
     ''),
    ('L13 UserProfilePage 入口被删（页面变不可达）',
     'entry/src/main/ets/components/CommentSection.ets',
     "NavUtil.push('pages/UserProfile/UserProfilePage', { userId: uid });",
     "NavUtil.back();"),
    ('L14 已封装端点变成零调用（getArtistAlbums）',
     'entry/src/main/ets/pages/Album/AlbumListPage.ets',
     'const result: ApiResult<Album[]> = await ApiService.getArtistAlbums(this.artistId);',
     'const result: ApiResult<Album[]> = await ApiService.getAllAlbums({ pageNum: 1, pageSize: 20, keyword: undefined, artistId: undefined });'),
    ('L15 收藏后不自增版本号（跨页红心不刷新）',
     'entry/src/main/ets/utils/FavoriteStore.ets',
     '    if (this.syncing) {\n      this.pendingChanges.set(songId, favorite);\n    }\n    FavoriteStore.bumpTick();',
     '    if (this.syncing) {\n      this.pendingChanges.set(songId, favorite);\n    }'),
    ('L16 FavoriteStore 首页失败就清空集合（红心整会话失效）',
     'entry/src/main/ets/utils/FavoriteStore.ets',
     '      if (!firstPageOk) {\n        // 一页都没成功：保留旧集合，不置 loaded，让下次还能重试\n        console.warn(\'同步我的喜欢失败（首屏未成功），保留本地集合\');\n        return false;\n      }',
     ''),
    ('M1 频谱不再用插值取帧（20Hz 数据按整数帧取 = 阶跃）',
     'entry/src/main/ets/pages/PlayDetail/PlayDetailPage.ets',
     'SpectrumUtil.bandsAtInterpolated(data, this.nowMs())',
     'SpectrumUtil.bandsAt(data, this.nowMs())'),
    ('M2 频谱改回用 4Hz 的 progress 取帧',
     'entry/src/main/ets/pages/PlayDetail/PlayDetailPage.ets',
     'const bands: number[] = SpectrumUtil.bandsAtInterpolated(data, this.nowMs());',
     'const bands: number[] = SpectrumUtil.bandsAtInterpolated(data, this.progress);'),
    ('M3 去掉 displaySync 帧调度（退回低频定时器）',
     'entry/src/main/ets/pages/PlayDetail/PlayDetailPage.ets',
     'const sync: displaySync.DisplaySync = displaySync.create();',
     'const sync: displaySync.DisplaySync | null = null;'),
    ('M4 频谱柱子挂回 Motion.PULSE(90)（与逐帧高度互相打断）',
     'entry/src/main/ets/pages/PlayDetail/PlayDetailPage.ets',
     '.animation({ duration: PlayDetailPage.SPECTRUM_BAR_ANIM_MS, curve: Curve.Linear })',
     '.animation({ duration: Motion.PULSE, curve: Curve.Linear })'),
    ('M5 模拟动画相位改回按计数值（节拍提高后速度错乱）',
     'entry/src/main/ets/pages/PlayDetail/PlayDetailPage.ets',
     'const phase: number = (Date.now() - this.simAnimAnchorAt) / PlayDetailPage.SIM_ANIM_PHASE_MS;',
     'const phase: number = this.spectrumTick;'),
    ('N1 入口把取窗口与初始化合回同一个 try（白屏根因）',
     'entry/src/main/ets/entryability/EntryAbility.ets',
     '      const mainWindow = windowStage.getMainWindowSync();',
     '      const mainWindow = windowStage.getMainWindowSync();\n      await ThemeUtil.init();'),
    ('N2 AppContext 改回用 as 断言掩盖 null',
     'entry/src/main/ets/utils/AppContext.ets',
     '    const ctx: UIContext | null = AppContext.uiContext;',
     '    const ctx: UIContext = AppContext.uiContext as UIContext;'),
    ('N3 首屏不再补注入 UIContext（兜底消失）',
     'entry/src/main/ets/pages/Splash/SplashPage.ets',
     'NavUtil.setPageUIContext(this.getUIContext());',
     'this.logoScale = 0.75;'),
    ('N4 启动页跳转失败不再处理（静默白屏）',
     'entry/src/main/ets/pages/Splash/SplashPage.ets',
     "    this.navError = '进入主界面失败，请重启应用';",
     "    console.warn('进入主界面失败');"),
    ('L17 removeRecentPlay 重置本轮（造成二次上报）',
     'entry/src/main/ets/utils/GlobalDataManager.ets',
     '    // ⚠ 这里**刻意不重置本轮计时**。',
     "    if (id === this.roundTrackId) {\n      this.beginPlayRound('');\n    }\n    // ⚠ 这里**刻意不重置本轮计时**。"),
]

EXPECT_IDS = {
    'C4': 'C4',
    'U3': 'U3',
    'U1': 'U1',
    'U2': 'U2',
    'S4': 'S4',
    'A1': 'A1',
    'K1': 'K1',
    'K2': 'K2',
    'K3': 'K3',
    'K4': 'K4',
    'K5': 'K5',
    'K6': 'K6',
    'K7': 'K7',
    'K8': 'K8',
    'L1': 'L1',
    'L2': 'L2',
    'L3': 'L3',
    'L4': 'L4',
    'L4b': 'L4b',
    'L5': 'L5',
    'L6': 'L6',
    'L7': 'L7',
    'L8': 'L8',
    'L9': 'L9',
    'L10': 'L10',
    'L11': 'L11',
    'L12': 'L12',
    'L13': 'L13',
    'L14': 'L14',
    'L15': 'L15',
    'L16': 'L16',
    'L17': 'L17',
    'M1': 'M1',
    'M2': 'M2',
    'M3': 'M3',
    'M4': 'M4',
    'M5': 'M5',
    'N1': 'N1',
    'N2': 'N2',
    'N3': 'N3',
    'N4': 'N4',
    'L6b': 'L6',
}

# 审计器行级规则的样例：正例必须被抓，负例（注释、正常代码）必须放过
AUDIT_RULE_BAD = [
    "const h = 'Bearer ' + token;",
    "data.items.forEach((x) => x);",
    "const ms = seconds * 1000;",
    "TextField().fontColor('#FF00AA')",
    "HttpUtil.get('/song/getSongDetail/' + id)",
    "import http from '@ohos.net.http';",
]
AUDIT_RULE_GOOD = [
    '// 注释里提到 Bearer 前缀应当放过',
    'const list = rows.map((x) => x);',
    "const token = HttpUtil.getToken();",
]


def load_verify_module():
    import importlib.util
    spec = importlib.util.spec_from_file_location('shihua_verify', str(ROOT / 'tools' / 'verify.py'))
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def load_audit_module():
    import importlib.util
    spec = importlib.util.spec_from_file_location('shihua_audit', str(ROOT / 'tools' / 'audit.py'))
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def check_fingerprint_algorithm():
    """
    指纹算法本身的性质：范围写死、与遍历顺序无关、内容变化必然导致 digest 变化。
    """
    verify = load_verify_module()
    problems = []

    if verify.FINGERPRINT_ROOT_FILES != (
            'oh-package.json5', 'build-profile.json5', 'entry/oh-package.json5',
            'entry/src/main/resources/base/profile/main_pages.json'):
        problems.append('指纹范围被改动：FINGERPRINT_ROOT_FILES 与约定不一致')
    if verify.FINGERPRINT_ETS_DIR != 'entry/src/main/ets':
        problems.append('指纹范围被改动：FINGERPRINT_ETS_DIR 与约定不一致')
    if verify.FINGERPRINT_PREFIX_LEN != 16:
        problems.append('单文件摘要长度不是 16 位')

    first = verify.workspace_fingerprint()
    second = verify.workspace_fingerprint()
    if first['digest'] != second['digest']:
        problems.append('同一份代码两次指纹不一致（算法不确定）')
    if len(first['digest']) != verify.FINGERPRINT_PREFIX_LEN:
        problems.append('总 digest 长度与单文件摘要长度不一致')

    # 范围必须落在这些固定文件上，而不是扫了全仓库
    names = verify.fingerprint_files()
    if len(names) != len(set(names)):
        problems.append('指纹文件清单有重复项')
    if not all(n.endswith('.ets') or n in verify.FINGERPRINT_ROOT_FILES for n in names):
        problems.append('指纹范围里出现了约定之外的文件类型')
    for forbidden in ('tools/verify.py', 'tools/audit.py', 'README.md', 'HANDOFF.md'):
        if forbidden in names:
            problems.append(f'指纹范围过宽，扫到了 {forbidden}')

    # 单文件摘要必须只反映内容：同内容两次一致、改一个字节就变
    probe = ROOT / 'build-profile.json5'
    if probe.exists():
        if verify.file_digest(probe) != verify.file_digest(probe):
            problems.append('同一文件两次摘要不一致')
        if len(verify.file_digest(probe)) != verify.FINGERPRINT_PREFIX_LEN:
            problems.append('单文件摘要长度不对')

    # 模拟「内容变了」：把其中一项的摘要改掉，digest 必须跟着变
    tampered = dict(first['files'])
    any_name = sorted(tampered)[0]
    tampered[any_name] = '0' * verify.FINGERPRINT_PREFIX_LEN
    joined = '\n'.join(f'{n}:{tampered[n]}' for n in sorted(tampered))
    import hashlib
    new_digest = hashlib.sha256(joined.encode('utf-8')).hexdigest()[:verify.FINGERPRINT_PREFIX_LEN]
    if new_digest == first['digest']:
        problems.append('单文件摘要变化后总 digest 没变（指纹失效）')
    return problems


def check_freshness_end_to_end(tmp):
    """
    端到端：在临时副本里跑一次 verify.py 生成记录，
    然后真的改一个源码文件，断言 audit 判定为 stale；再改回去，断言恢复 fresh。
    这是「audit 知道 verify 是不是针对当前代码跑的」这条需求的直接证据。
    """
    import importlib.util
    problems = []
    verify_script = tmp / 'tools' / 'verify.py'
    audit_script = tmp / 'tools' / 'audit.py'
    record_path = tmp / 'tools' / '.last-verify.json'
    target = tmp / 'entry/src/main/ets/utils/SafeUtil.ets'

    r = subprocess.run([PY, str(verify_script)], cwd=str(tmp), capture_output=True,
                       text=True, encoding='utf-8', errors='replace')
    if r.returncode != 0 or not record_path.exists():
        return [f'临时副本里 verify.py 未产出记录（返回码 {r.returncode}）']

    def audit_module():
        spec = importlib.util.spec_from_file_location('shihua_audit_e2e', str(audit_script))
        module = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(module)
        return module

    audit = audit_module()
    info = audit.check_freshness()
    if info['state'] != 'fresh':
        problems.append(f'刚跑完 verify 时应为 fresh，实际 {info["state"]}')

    original = target.read_text(encoding='utf-8-sig')
    try:
        target.write_text(original + '\n// e2e probe\n', encoding='utf-8', newline='\n')
        audit2 = audit_module()
        info2 = audit2.check_freshness()
        if info2['state'] != 'stale':
            problems.append(f'改过源码后应为 stale，实际 {info2["state"]}')
        elif not any('SafeUtil.ets' in item for item in info2['changed']):
            problems.append('stale 时没有指出具体是哪个文件变了')
        elif not audit2.freshness_warn_lines(info2):
            problems.append('stale 时没有生成 WARN 段')
    finally:
        target.write_text(original, encoding='utf-8', newline='\n')

    audit3 = audit_module()
    info3 = audit3.check_freshness()
    if info3['state'] != 'fresh':
        problems.append(f'改回原内容后应恢复 fresh（说明指纹只看内容），实际 {info3["state"]}')
    return problems



def check_freshness_verdicts():
    """
    新鲜度判断的正反例：
      塞假指纹 -> 必须报 stale 且输出里有「已过期」；塞相同指纹 -> 必须是 fresh 且不报警。
    """
    audit = load_audit_module()
    verify = load_verify_module()
    problems = []

    current = verify.workspace_fingerprint()

    same = {
        'timestamp': '2026-01-01 00:00:00',
        'head': 'abcdef0',
        'fingerprint': {'digest': current['digest'], 'files': current['files']},
    }
    fake = {
        'timestamp': '2026-01-01 00:00:00',
        'head': 'abcdef0',
        'fingerprint': {
            'digest': 'deadbeefdeadbeef',
            'files': dict(current['files'],
                          **{sorted(current['files'])[0]: 'deadbeefdeadbeef'}),
        },
    }

    cases = [
        ('相同指纹', same, 'fresh', False),
        ('假指纹', fake, 'stale', True),
        ('缺少记录', None, 'missing', True),
        ('无指纹字段', {'timestamp': 'x', 'head': 'y', 'fingerprint': {}}, 'no-fingerprint', True),
    ]
    for title, record, expect_state, expect_warn in cases:
        info = audit.compare_fingerprints(record, current)
        if info['state'] != expect_state:
            problems.append(f'{title} -> 状态为 {info["state"]}，期望 {expect_state}')
            continue
        warn = audit.freshness_warn_lines(info)
        if expect_warn and not warn:
            problems.append(f'{title} -> 应当报警但没有 WARN 段')
        if expect_warn and not any('过期' in line or '缺少' in line or '没有源码指纹' in line
                                   for line in warn):
            problems.append(f'{title} -> WARN 段没有说清该怎么处理')
        if not expect_warn and warn:
            problems.append(f'{title} -> 不应报警却给了 WARN 段')
    # 假指纹时报文必须明确指出「重跑 verify」，并列出差异文件
    info = audit.compare_fingerprints(fake, current)
    text = '\n'.join(audit.freshness_warn_lines(info))
    if '重跑' not in text or 'verify' not in text:
        problems.append('过期 WARN 里没有提示重跑 tools/verify.py')
    if not info['changed']:
        problems.append('过期时没有列出差异文件（无法定位是哪一步改的）')
    return problems



def check_audit_rules():
    audit = load_audit_module()
    problems = []

    def rule_hits(sample, path='entry/src/main/ets/pages/Rank/RankPage.ets'):
        """按 audit_diff 的实际口径匹配：规则自带的豁免文件要跳过"""
        out = []
        for pat, why, exempt in audit.RISK_RULES:
            if path in exempt:
                continue
            if pat.search(sample):
                out.append(why)
        return out

    for sample in AUDIT_RULE_BAD:
        if audit.is_comment_line(sample):
            continue
        if not rule_hits(sample):
            problems.append(f'风险规则漏报：{sample}')
    for sample in AUDIT_RULE_GOOD:
        if audit.is_comment_line(sample):
            continue
        hits = rule_hits(sample)
        if hits:
            problems.append(f'风险规则误报：{sample} → {hits[0]}')

    # 豁免必须真的生效：ApiService 里写接口路径不算风险，其他文件才算
    api_path_line = "return HttpUtil.get<Song[]>('/song/getHotSongs');"
    if rule_hits(api_path_line, 'entry/src/main/ets/api/ApiService.ets'):
        problems.append('ApiService 里的接口路径未被豁免（会误报）')
    if not rule_hits(api_path_line, 'entry/src/main/ets/pages/Rank/RankPage.ets'):
        problems.append('页面里手写接口路径未被抓出（豁免过宽）')

    # 受保护文件清单必须覆盖 HANDOFF 第 2 节点名的那些（少一个就等于少一道护栏）
    required = (
        'entry/src/main/ets/utils/AudioManager.ets',
        'entry/src/main/ets/utils/MediaSessionManager.ets',
        'entry/src/main/ets/utils/HttpUtil.ets',
        'entry/src/main/ets/utils/TrackMapper.ets',
        'entry/src/main/ets/types/common.ets',
        'entry/src/main/ets/api/ApiService.ets',
        'entry/src/main/ets/entryability/EntryAbility.ets',
        'oh-package.json5',
        'entry/oh-package.json5',
        'build-profile.json5',
    )
    missed = [p for p in required if p not in audit.PROTECTED]
    if missed:
        problems.append('受保护文件清单缺少：' + ', '.join(missed))

    # 噪音路径必须被过滤掉，否则报告会被 .mimosa 快照淹没
    for noise in ('.mimosa/hook-state/x.source', 'tools/audit-logs/20260101-000000.md',
                  'oh_modules/@ohos/hypium/index.js'):
        if not audit.is_noise(noise):
            problems.append(f'噪音路径未过滤：{noise}')
    for keep in ('tools/audit.py', 'entry/src/main/ets/utils/HttpUtil.ets'):
        if audit.is_noise(keep):
            problems.append(f'正常文件被误判为噪音：{keep}')
    return problems


def main():
    tmp = pathlib.Path(tempfile.mkdtemp(prefix='shihua-selftest-'))
    problems = []
    try:
        err = build_fake_repo(tmp)
        if err:
            print('建立临时仓库失败：' + err)
            return 1

        code, failed, out = run_verify(tmp)
        if code != 0:
            print('[FAIL] 干净副本本应全部通过，但失败项：' + ', '.join(failed))
            print(out[-1500:])
            return 1
        print('[PASS] 干净副本：校验器全部通过（基线自洽）')

        for title, rel_path, old, new in CASES:
            case_dir = tmp / rel_path
            original = case_dir.read_text(encoding='utf-8-sig')
            try:
                patch(case_dir, old, new)
            except SystemExit as exc:
                problems.append(f'{title} → 无法施加破坏：{exc}')
                continue
            code, failed, out = run_verify(tmp)
            expect = EXPECT_IDS[title.split()[0]]
            hit = any(f.startswith(expect) for f in failed)
            if code != 0 and hit:
                print(f'[PASS] {title} → 被抓出（{", ".join(failed)}）')
            else:
                problems.append(f'{title} → 漏报（返回码 {code}，失败项 {failed}）')
                print(f'[FAIL] {title} → 漏报')
            case_dir.write_text(original, encoding='utf-8', newline='\n')

        # 审计器行级规则的正/负样例
        rule_problems = check_audit_rules()
        if rule_problems:
            for p in rule_problems:
                print('[FAIL] 审计器 ' + p)
            problems.extend(rule_problems)
        else:
            print(f'[PASS] 审计器风险规则：{len(AUDIT_RULE_BAD)} 个正例全抓、'
                  f'{len(AUDIT_RULE_GOOD)} 个负例全放过')

        # 指纹算法与新鲜度判断
        fp_problems = check_fingerprint_algorithm()
        if fp_problems:
            for p in fp_problems:
                print('[FAIL] 指纹算法 ' + p)
            problems.extend(fp_problems)
        else:
            print('[PASS] 源码指纹算法：范围固定、可重复、内容变化必然改变 digest')

        fresh_problems = check_freshness_verdicts()
        if fresh_problems:
            for p in fresh_problems:
                print('[FAIL] 新鲜度 ' + p)
            problems.extend(fresh_problems)
        else:
            print('[PASS] 新鲜度判断：相同指纹不报警，假指纹/缺记录/无指纹字段均报警并提示重跑 verify')

        e2e_problems = check_freshness_end_to_end(tmp)
        if e2e_problems:
            for p in e2e_problems:
                print('[FAIL] 新鲜度端到端 ' + p)
            problems.extend(e2e_problems)
        else:
            print('[PASS] 新鲜度端到端：改源码后判定过期并点名文件，改回后恢复一致')
    finally:
        shutil.rmtree(tmp, ignore_errors=True)

    print('-' * 72)
    if problems:
        print(f'校验器存在 {len(problems)} 处漏报：')
        for p in problems:
            print('  - ' + p)
        return 1
    print(f'自测通过：{len(CASES)} 个违规用例全部被校验器抓出。')
    return 0


if __name__ == '__main__':
    sys.exit(main())
