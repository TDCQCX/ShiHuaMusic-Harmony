#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
改动审计（ShiHuaMusic 鸿蒙端）

用途：测试跑完之后，对"刚刚这次改动"做一遍定向审计 —— 不是泛泛的代码审查，
而是把改动逐条对照 HANDOFF.md 的硬约束（第 2 节）与踩坑清单（第 7 节），
把"可能踩到的既有坑"直接点出来，并留下可回溯的审计记录。

用法：
    python tools/audit.py                  # 审计工作区当前改动（默认）
    python tools/audit.py --staged         # 只看已暂存改动
    python tools/audit.py --commit HEAD    # 审计某次提交
    python tools/audit.py --range HEAD~1   # 审计某段范围
    python tools/audit.py --out            # 额外把报告写入 tools/audit-logs/

报告开头会打印「本次审计指纹 / verify 记录指纹」。两者不一致（或缺少
tools/.last-verify.json）时给出 WARN：说明「已验证」这句话对应的不是当前代码，
需要重跑 tools/verify.py。WARN 不影响退出码 —— audit 是静态扫描，
不依赖 verify 的结论，退出码只反映受保护文件与风险模式的命中。

退出码：0 = 无阻断项；1 = 存在需要处理的高风险项。
"""
import argparse
import datetime
import json
import pathlib
import re
import subprocess
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
ROOT_S = str(ROOT)
TOOLS_DIR = ROOT / 'tools'
AUDIT_LOG_DIR = TOOLS_DIR / 'audit-logs'
VERIFY_RESULT_PATH = TOOLS_DIR / '.last-verify.json'


# ---------------------------------------------------------------- verify 新鲜度


def load_verify_module():
    """
    加载同目录的 verify.py 以复用它的 workspace_fingerprint()。
    指纹算法只能有一份实现，否则 audit 与 verify 的判定会悄悄分叉。
    """
    import importlib.util
    spec = importlib.util.spec_from_file_location('shihua_verify', str(TOOLS_DIR / 'verify.py'))
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def load_verify_record():
    """读取 verify 的结果文件，返回 (记录, 状态)"""
    if not VERIFY_RESULT_PATH.exists():
        return None, 'missing'
    try:
        return json.loads(VERIFY_RESULT_PATH.read_text(encoding='utf-8')), 'ok'
    except Exception:  # noqa: BLE001
        return None, 'unreadable'


def compare_fingerprints(record, current):
    """
    纯函数：把「verify 记录」与「当前指纹」比对，得出新鲜度结论。
    单独抽出来是为了让 tools/selftest.py 能塞假记录做正反例，而不必改真实文件。
    """
    info = {
        'state': 'missing',
        'current': current['digest'],
        'current_files': current['files'],
        'verified': '',
        'verified_at': '',
        'verified_head': '',
        'changed': [],
    }
    if record is None:
        return info

    info['verified_at'] = record.get('timestamp', '')
    info['verified_head'] = record.get('head', '')
    fingerprint = record.get('fingerprint') or {}
    verified_digest = fingerprint.get('digest') or ''
    info['verified'] = verified_digest

    if not verified_digest:
        info['state'] = 'no-fingerprint'
        return info

    if verified_digest == current['digest']:
        info['state'] = 'fresh'
        return info

    info['state'] = 'stale'
    old_files = fingerprint.get('files') or {}
    new_files = current['files']
    for name in sorted(set(old_files) | set(new_files)):
        old = old_files.get(name)
        new = new_files.get(name)
        if old != new:
            if old is None:
                info['changed'].append(f'新增 `{name}`')
            elif new is None:
                info['changed'].append(f'删除 `{name}`')
            else:
                info['changed'].append(f'修改 `{name}`')
    return info


def check_freshness():
    """
    判断「verify 的结论是否对应当前这份代码」。

    audit 本身是静态扫描，不依赖 verify 的结论，所以不一致只算 WARN：
    但必须让人知道，报告里的 verify 结果对应的不是当前代码。

    返回 dict：
      state        fresh / stale / missing / unreadable / no-fingerprint
      current      当前工作区指纹 digest
      verified     verify 记录里的 digest（可能为空）
      verified_at  verify 记录的时间戳
      changed      指纹不一致时，逐文件 diff 出的变化清单
    """
    current = load_verify_module().workspace_fingerprint()
    record, status = load_verify_record()
    if status == 'unreadable':
        # 文件在但读不出来：给一个与「缺失」不同的状态，便于区分排查方向
        info = compare_fingerprints(None, current)
        info['state'] = 'unreadable'
        return info
    return compare_fingerprints(record, current)


def freshness_warn_lines(info):
    """
    新鲜度不通过时要打印的 WARN 段（通过时返回空列表）。
    单独抽成函数，便于 tools/selftest.py 断言「该报警时真报警」。
    """
    state = info['state']
    if state == 'fresh':
        return []

    lines = ['## ! WARN · verify 结果与当前代码的一致性', '']
    if state == 'stale':
        lines.append('- **verify 结果已过期，请重跑 `tools/verify.py`**'
                     '（或直接跑 `tools/run-checks.bat` 四关）。')
        lines.append('- 指纹不一致意味着：下面列出的改动**没有**被当前这份 verify 结论覆盖。')
        if info['changed']:
            lines.append('- 指纹差异来自：')
            for item in info['changed'][:20]:
                lines.append(f'  - {item}')
            if len(info['changed']) > 20:
                lines.append(f'  - …共 {len(info["changed"])} 处')
    elif state == 'missing':
        lines.append('- **缺少 `tools/.last-verify.json`：本次审计没有可比的 verify 结论。**')
        lines.append('- 先跑 `tools/verify.py`（或 `tools/run-checks.bat`）再谈验收。')
    elif state == 'no-fingerprint':
        lines.append('- **verify 记录没有源码指纹**（旧版本 `verify.py` 写出）。')
        lines.append('- 重跑一次 `tools/verify.py` 即可补上。')
    else:
        lines.append('- **`tools/.last-verify.json` 无法解析**，请重跑 `tools/verify.py` 重建。')
    lines.append('')
    lines.append('> 这一项是 WARN 而非阻断：audit 本身是静态扫描，不依赖 verify 的结论；'
                 '但它说明「已验证」这句话对应的可能不是当前代码。')
    lines.append('')
    return lines


FRESHNESS_WORDING = {
    'fresh': '一致',
    'stale': '不一致 —— verify 结果已过期',
    'missing': '缺少 verify 记录',
    'unreadable': 'verify 记录无法解析',
    'no-fingerprint': 'verify 记录没有指纹（旧版本产物）',
}


def freshness_lines(info):
    """审计报告开头要打印的两行指纹说明"""
    word = FRESHNESS_WORDING.get(info['state'], info['state'])
    detail = f'（{word}'
    if info['verified_at']:
        detail += f'，{info["verified_at"]}'
    detail += '）'
    return [
        f"- 本次审计源码指纹：`{info['current']}`",
        f"- verify 记录指纹：`{info['verified'] or '(无)'}`{detail}",
    ]


try:
    sys.stdout.reconfigure(encoding='utf-8', errors='replace')
except Exception:  # noqa: BLE001
    pass

# ---------------------------------------------------------------- git 封装


def git(*args, check=True):
    r = subprocess.run(['git', *args], cwd=ROOT, capture_output=True, text=True,
                       encoding='utf-8', errors='replace')
    if check and r.returncode != 0:
        raise RuntimeError(f"git {' '.join(args)} 失败：{r.stderr.strip()}")
    return r.stdout


def changed_entries(mode, rev):
    """返回 [(status, path)]，status 为 git 的 A/M/D/R 等"""
    args = ['-c', 'core.quotepath=false', 'diff', '--name-status']
    if mode == 'staged':
        args.append('--staged')
    elif mode == 'commit':
        args += [f'{rev}^', rev]
    elif mode == 'range':
        args.append(rev)
    out = git(*args)
    entries = []
    for line in out.splitlines():
        parts = line.split('\t')
        if len(parts) >= 2:
            entries.append((parts[0][:1], parts[-1]))
    if mode == 'worktree':
        # 未跟踪文件（排除已在 .gitignore 的）
        untracked = git('-c', 'core.quotepath=false', 'ls-files', '--others', '--exclude-standard')
        for p in untracked.splitlines():
            entries.append(('A', p))
    return [e for e in entries if not is_noise(e[1])]


def diff_text(mode, rev, paths=None):
    args = ['-c', 'core.quotepath=false', 'diff', '--unified=0']
    if mode == 'staged':
        args.append('--staged')
    elif mode == 'commit':
        args += [f'{rev}^', rev]
    elif mode == 'range':
        args.append(rev)
    args += ['--', *(paths or [])]
    return git(*args, check=False)


# ---------------------------------------------------------------- 规则表

# 受保护文件：改动必须逐条确认（HANDOFF 第 2 节）
PROTECTED = {
    'entry/src/main/ets/utils/AudioManager.ets':
        '播放内核：状态机 / play / moveTo / next / previous / schedulePlayEnd / playToken 不可改（2.3 约束 7）',
    'entry/src/main/ets/utils/MediaSessionManager.ets':
        '播控中心同步顺序是刻意安排的，不可改（2.3 约束 8）',
    'entry/src/main/ets/types/common.ets':
        '接口字段名与后端对齐（artistName / likeStatus / duration 秒口径），改名即破坏契约（2.2 约束 4）',
    'entry/src/main/ets/api/ApiService.ets':
        '接口路径与请求方法不可变（2.2 约束 3、5）',
    'entry/src/main/ets/utils/TrackMapper.ets':
        'seconds * 1000 的换算是唯一正确的换算点，不要"顺手修"（2.2 约束 6）',
    'entry/src/main/ets/utils/HttpUtil.ets':
        'query 白名单 / 裸 token / mediaUrl 三条规则都在这里，改动风险最高（7.1、7.2、5.4）',
    'entry/src/main/ets/entryability/EntryAbility.ets':
        '启动链顺序有意义：ThemeUtil.init -> GlobalDataManager.initialize -> AudioManager.restore（1.4）',
    'oh-package.json5':
        '运行期零依赖是刻意维持的状态，不新增第三方 ohpm 依赖（2.4 约束 9）',
    'entry/oh-package.json5':
        '运行期零依赖是刻意维持的状态，不新增第三方 ohpm 依赖（2.4 约束 9）',
    'build-profile.json5':
        'SDK 版本锁定 6.0.0(20) / API 20，不可改（2.4 约束 10）',
}

# 行级风险规则：(正则, 说明, 豁免文件)
# 豁免文件用于「这条规则在某个文件里本来就该出现」的情况，
# 例如 ApiService 是唯一允许写接口路径字面量的地方。
RISK_RULES = [
    (re.compile(r"Bearer\s*['\"]?\s*\+|['\"]Bearer\s"),
     '疑似手写 Bearer 前缀 → 必须发裸 token，否则退出登录删不掉服务端会话（7.2）',
     ()),
    (re.compile(r'\.items\b(?!\s*[)=]| \|\|| &&|;)'),
     '疑似直接访问 data.items → items 可能为 null，必须走归一化函数（7.3）',
     ('entry/src/main/ets/types/common.ets',)),
    (re.compile(r'\*\s*1000\b'),
     '出现秒→毫秒换算 → 只允许在 TrackMapper 里（2.2 约束 6）',
     ('entry/src/main/ets/utils/TrackMapper.ets', 'entry/src/main/ets/utils/LrcParser.ets')),
    (re.compile(r"'((?:#[0-9A-Fa-f]{3,8})|(?:rgba?\([^)]*\)))'"),
     '出现硬编码色值 → 应走 ThemeUtil token（5.1）',
     ('entry/src/main/ets/pages/Splash/SplashPage.ets',
      'entry/src/main/ets/components/SongRow.ets',
      'entry/src/main/ets/pages/Index/IndexPage.ets',
      'entry/src/main/ets/pages/Playlist/PlaylistListPage.ets')),
    (re.compile(r"'/(song|user|playlist|artist|favorite|comment|history|style|genre|banner|feedback|album|search)/"),
     '页面/组件里出现接口路径字面量 → 一律走 ApiService（4.1）',
     # ApiService 就是那个唯一出口，它里面当然全是路径字面量
     ('entry/src/main/ets/api/ApiService.ets',)),
    (re.compile(r'@ohos\.net\.http|@kit\.RemoteCommunicationKit'),
     '网络模块引用 → 只允许出现在 HttpUtil（PATCH 走 rcp 的原因见第 8 节）',
     ('entry/src/main/ets/utils/HttpUtil.ets',)),
    (re.compile(r'`'),
     '出现模板字符串 → ArkTS 严格模式下需确认可编译（本仓库不用反引号）',
     ()),
]

# 只在这些路径上做行级规则匹配
CODE_PREFIXES = ('entry/src/main/ets/',)

# 噪音路径：工具产生的中间状态，不参与审计（.mimosa 是安全插件的 hook 状态）
NOISE_PREFIXES = (
    '.mimosa/',
    'tools/audit-logs/',
    'tools/.last-verify.json',
    'tools/__pycache__/',
    'oh_modules/',
    'build/',
)
NOISE_SUFFIXES = ('.source',)


def is_noise(path):
    if any(path.startswith(p) for p in NOISE_PREFIXES):
        return True
    if path.endswith(NOISE_SUFFIXES):
        return True
    return False


def code_path(p):
    return p.startswith(CODE_PREFIXES)


def is_comment_line(content):
    """纯注释行不参与风险扫描（注释里提到 'Bearer ' 属正常说明）"""
    s = content.strip()
    return s.startswith('//') or s.startswith('*') or s.startswith('/*')


def audit_diff(mode, rev, entries):
    """返回 (受保护文件命中列表, 风险行列表, 文件统计)"""
    protected_hits = []
    risk_hits = []
    stats = []

    for status, path in entries:
        stats.append((status, path))
        for key, why in PROTECTED.items():
            if path == key and status == 'M':
                protected_hits.append((path, why))

    text = diff_text(mode, rev)
    cur_file = ''
    for line in text.splitlines():
        if line.startswith('+++ b/'):
            cur_file = line[6:]
            continue
        if line.startswith('+') and not line.startswith('+++'):
            content = line[1:]
            if not code_path(cur_file) or is_comment_line(content):
                continue
            # 允许的例外（与 verify.py 的豁免保持一致）
            if 'updateUserAvatar' in content:
                continue
            for pat, why, exempt in RISK_RULES:
                # 规则自带的豁免文件：该规则在这些文件里本来就该命中
                if cur_file in exempt:
                    continue
                if pat.search(content):
                    risk_hits.append((cur_file, content.strip()[:110], why))
                    break
    return protected_hits, risk_hits, stats


def doc_sync_check(entries):
    """改动是否需要同步文档（README / HANDOFF）"""
    paths = [p for _, p in entries]
    notes = []
    if any(p.startswith('entry/src/main/ets/api/') or p.endswith('types/common.ets') for p in paths):
        notes.append('接口/字段有改动 → 对照 music-server 的 Controller 与 VO 核对，并同步 HANDOFF 第 8 节 API 速查')
    if any('.ets' in p for p in paths):
        notes.append('源码有改动 → 若新增了路由页，确认 main_pages.json 已同步（HANDOFF 第 9 节）')
    if any(p.startswith('entry/src/main/ets/utils/') for p in paths):
        notes.append('utils 有改动 → 若变更了既有约定，需更新 HANDOFF 第 4/5 节')
    return notes


# ---------------------------------------------------------------- 主流程


def main():
    ap = argparse.ArgumentParser(description='ShiHuaMusic 改动审计')
    ap.add_argument('--staged', action='store_true', help='只看已暂存改动')
    ap.add_argument('--commit', metavar='REV', help='审计某次提交')
    ap.add_argument('--range', metavar='A..B', help='审计某段范围')
    ap.add_argument('--out', action='store_true', help='把报告写入 tools/audit-logs/')
    args = ap.parse_args()

    if args.commit:
        mode, rev = 'commit', args.commit
        scope = f'提交 {args.commit}'
    elif args.range:
        mode, rev = 'range', args.range
        scope = f'范围 {args.range}'
    elif args.staged:
        mode, rev = 'staged', 'HEAD'
        scope = '已暂存改动'
    else:
        mode, rev = 'worktree', 'HEAD'
        scope = '工作区改动'

    entries = changed_entries(mode, rev)
    freshness = check_freshness()
    lines = []
    lines.append('# 改动审计报告')
    lines.append('')
    lines.append(f'- 时间：{datetime.datetime.now().strftime("%Y-%m-%d %H:%M:%S")}')
    lines.append(f'- 范围：{scope}')
    lines.append(f'- 基线：`{git("rev-parse", "--short", "HEAD").strip()}`')
    lines.extend(freshness_lines(freshness))
    lines.append('')

    if freshness['state'] != 'fresh':
        lines.extend(freshness_warn_lines(freshness))

    if not entries:
        lines.append('本次范围内没有改动文件。')
        report = '\n'.join(lines)
        print(report)
        if args.out:
            _write_log(report)
        return 0

    protected_hits, risk_hits, stats = audit_diff(mode, rev, entries)
    diffstat = git('-c', 'core.quotepath=false', 'diff', '--stat',
                   *([] if mode == 'worktree' else
                     (['--staged'] if mode == 'staged' else
                      ([f'{rev}^', rev] if mode == 'commit' else [rev]))), check=False).strip()

    lines.append('## 1. 改动清单')
    lines.append('')
    lines.append('```')
    lines.append(diffstat if diffstat else '（仅新增未跟踪文件，无 diff 统计）')
    lines.append('```')
    lines.append('')
    lines.append('| 状态 | 文件 |')
    lines.append('| --- | --- |')
    label = {'A': '新增', 'M': '修改', 'D': '删除', 'R': '重命名'}
    for status, path in stats:
        lines.append(f'| {label.get(status, status)} | `{path}` |')
    lines.append('')

    lines.append('## 2. 受保护文件核对（HANDOFF 第 2 节）')
    lines.append('')
    if protected_hits:
        for path, why in protected_hits:
            lines.append(f'- [ ] **`{path}`**')
            lines.append(f'      {why}')
        lines.append('')
        lines.append('  → 逐个确认：改动是否只"消费"既有能力，而没有改状态机/契约/顺序？')
    else:
        lines.append('未触及受保护文件。')
    lines.append('')

    lines.append('## 3. 行级风险扫描（HANDOFF 第 7 节踩坑清单）')
    lines.append('')
    if risk_hits:
        seen = set()
        for path, content, why in risk_hits:
            key = (path, why)
            if key in seen:
                continue
            seen.add(key)
            lines.append(f'- `{path}`')
            lines.append(f'  - 新增行：`{content}`')
            lines.append(f'  - 风险：{why}')
    else:
        lines.append('未命中已知风险模式。')
    lines.append('')

    lines.append('## 4. 文档同步提示')
    lines.append('')
    for note in doc_sync_check(entries):
        lines.append(f'- {note}')
    if not doc_sync_check(entries):
        lines.append('- 无需同步文档。')
    lines.append('')

    lines.append('## 5. 仍需人工/真机确认（静态审计覆盖不到）')
    lines.append('')
    lines.append('- 播放/切歌/播控中心的实际行为与观感（HANDOFF 11.2）')
    lines.append('- 深浅色主题在真机各页面的对比度')
    lines.append('- 换网段后的媒体地址加载、后台播放长时任务')
    lines.append('- 列表空结果场景（搜索无结果、空歌单）不崩')
    lines.append('- 构建结论以 `tools/build.bat` 的 `BUILD SUCCESSFUL` + `HVIGOR_EXIT=0` 为准')
    lines.append('')

    blocking = bool(protected_hits) or bool(risk_hits)
    stale = freshness['state'] != 'fresh'
    lines.append('## 结论')
    lines.append('')
    if blocking:
        lines.append(f'**存在 {len(protected_hits)} 个受保护文件改动、{len(risk_hits)} 条风险命中 —— 逐条确认后方可提交。**')
    else:
        lines.append('**未发现违反既有约束的改动。**')
    if stale:
        lines.append('')
        lines.append('**另需处理上面的 WARN：verify 结论与当前代码指纹不一致，'
                     '重跑 `tools/verify.py`（或 `tools/run-checks.bat`）后再验收。**')
    lines.append('')
    lines.append(f'- 本次审计指纹：`{freshness["current"]}`')
    lines.append(f'- verify 指纹：`{freshness["verified"] or "(无)"}` —— {FRESHNESS_WORDING.get(freshness["state"], freshness["state"])}')

    report = '\n'.join(lines)
    print(report)
    if args.out:
        _write_log(report)
    # 退出码语义保持不变：只有受保护文件/风险命中才为 1，新鲜度是 WARN 不阻断
    return 1 if blocking else 0


def _write_log(report):
    AUDIT_LOG_DIR.mkdir(parents=True, exist_ok=True)
    name = datetime.datetime.now().strftime('%Y%m%d-%H%M%S') + '.md'
    target = AUDIT_LOG_DIR / name
    target.write_text(report + '\n', encoding='utf-8', newline='\n')
    print()
    print(f'审计记录已写入 {target.relative_to(ROOT).as_posix()}')


if __name__ == '__main__':
    sys.exit(main())
