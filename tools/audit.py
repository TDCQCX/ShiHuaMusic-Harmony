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
AUDIT_LOG_DIR = ROOT / 'tools' / 'audit-logs'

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

# 行级风险规则：(正则, 说明, 命中关键词过滤)
RISK_RULES = [
    (re.compile(r"Bearer\s*['\"]?\s*\+|['\"]Bearer\s"),
     '疑似手写 Bearer 前缀 → 必须发裸 token，否则退出登录删不掉服务端会话（7.2）'),
    (re.compile(r'\.items\b(?!\s*[)=]| \|\|| &&|;)'),
     '疑似直接访问 data.items → items 可能为 null，必须走归一化函数（7.3）'),
    (re.compile(r'\*\s*1000\b'),
     '出现秒→毫秒换算 → 只允许在 TrackMapper 里（2.2 约束 6）'),
    (re.compile(r"'((?:#[0-9A-Fa-f]{3,8})|(?:rgba?\([^)]*\)))'"),
     '出现硬编码色值 → 应走 ThemeUtil token（5.1）'),
    (re.compile(r"'/(song|user|playlist|artist|favorite|comment|history|style|genre|banner|feedback)/"),
     '页面/组件里出现接口路径字面量 → 一律走 ApiService（4.1）'),
    (re.compile(r'@ohos\.net\.http|@kit\.RemoteCommunicationKit'),
     '网络模块引用 → 只允许出现在 HttpUtil（PATCH 走 rcp 的原因见第 8 节）'),
    (re.compile(r'`'),
     '出现模板字符串 → ArkTS 严格模式下需确认可编译（本仓库不用反引号）'),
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
            if 'SplashPage' in cur_file or 'updateUserAvatar' in content:
                continue
            for pat, why in RISK_RULES:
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
    lines = []
    lines.append('# 改动审计报告')
    lines.append('')
    lines.append(f'- 时间：{datetime.datetime.now().strftime("%Y-%m-%d %H:%M:%S")}')
    lines.append(f'- 范围：{scope}')
    lines.append(f'- 基线：`{git("rev-parse", "--short", "HEAD").strip()}`')
    lines.append('')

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
    lines.append('## 结论')
    lines.append('')
    if blocking:
        lines.append(f'**存在 {len(protected_hits)} 个受保护文件改动、{len(risk_hits)} 条风险命中 —— 逐条确认后方可提交。**')
    else:
        lines.append('**未发现违反既有约束的改动。**')

    report = '\n'.join(lines)
    print(report)
    if args.out:
        _write_log(report)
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
