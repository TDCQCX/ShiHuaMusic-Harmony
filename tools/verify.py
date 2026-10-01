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
    check('S1 文件规模',
          len(files) == base['ets_file_count'],
          f"{len(files)} 个 .ets（基线 {base['ets_file_count']}）")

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

    missing_pt = [p for p in base['entry_pages']
                  if 'pageTransition()' not in src.get(f'entry/src/main/ets/{p}.ets', '')]
    check('S4 全部路由页有 pageTransition', not missing_pt, '; '.join(missing_pt) or f'{len(base["entry_pages"])} 个路由页齐全')

    need_theme = [f'entry/src/main/ets/{p}.ets' for p in base['entry_pages'] + base['tab_child_pages']]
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
    check('A1 接口路径集合未变',
          api_now == base['api_paths'],
          f'{len(api_now)} 个路径' +
          ('' if api_now == base['api_paths'] else
           f'  新增={sorted(set(api_now) - set(base["api_paths"]))} 删除={sorted(set(base["api_paths"]) - set(api_now))}'))

    url_literal = []
    for f in files:
        if not (f.startswith('entry/src/main/ets/pages/') or f.startswith('entry/src/main/ets/components/')):
            continue
        for i, line in enumerate(src[f].splitlines(), 1):
            if re.search(r"'/(song|user|playlist|artist|favorite|comment|history|style|genre|banner|feedback)/", line):
                # 头像上传走 request.uploadFile，非 HttpUtil，属既有例外
                if 'updateUserAvatar' in line:
                    continue
                url_literal.append(f'{f}:{i}')
    check('A2 页面不手写接口 URL', not url_literal, '; '.join(url_literal) or '唯一例外：UserEditPage 头像上传')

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
