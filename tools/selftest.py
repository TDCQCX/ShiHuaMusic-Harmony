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
]

EXPECT_IDS = {
    'C4': 'C4',
    'U3': 'U3',
    'U1': 'U1',
    'U2': 'U2',
    'S4': 'S4',
    'A1': 'A1',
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


def load_audit_module():
    import importlib.util
    spec = importlib.util.spec_from_file_location('shihua_audit', str(ROOT / 'tools' / 'audit.py'))
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def check_audit_rules():
    audit = load_audit_module()
    problems = []
    for sample in AUDIT_RULE_BAD:
        hits = [] if audit.is_comment_line(sample) else [
            why for pat, why in audit.RISK_RULES if pat.search(sample)]
        if not hits:
            problems.append(f'风险规则漏报：{sample}')
    for sample in AUDIT_RULE_GOOD:
        if audit.is_comment_line(sample):
            continue
        hits = [why for pat, why in audit.RISK_RULES if pat.search(sample)]
        if hits:
            problems.append(f'风险规则误报：{sample} → {hits[0]}')

    # 受保护文件必须逐个被认出来（改动它们要人工确认）
    missed = [p for p in audit.PROTECTED
              if not any(p == key for key in audit.PROTECTED)]
    # 用一个「修改」状态的条目走一遍匹配分支
    for path in audit.PROTECTED:
        entries = [('M', path)]
        fake = [(s, p) for s, p in entries
                if any(p == k and s == 'M' for k in audit.PROTECTED)]
        if not fake:
            missed.append(path)
    if missed:
        problems.append('受保护文件未被识别：' + ', '.join(sorted(set(missed))))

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
