#!/usr/bin/env python3
"""Input: 仓库目录（默认当前）；可选 .factory/repo-ok（放行：规则名 路径片段 理由）、.factory/private-words（不许公开的词）。
Output: 每个毛病一行“必须/建议 [规则] ……”；有“必须”就退出 1。Pos: fac repo 调用。只读，不联网，不执行项目的脚本。"""
import json, os, re, subprocess, sys, urllib.parse

root = os.path.abspath(sys.argv[1] if len(sys.argv) > 1 else '.')
def run(*a, cwd=root):
    return subprocess.run(a, cwd=cwd, capture_output=True, text=True, errors='replace')
files = [f for f in run('git', 'ls-files', '-z').stdout.split('\0') if f and os.path.lexists(os.path.join(root, f))]
if not files: sys.exit('不是 git 仓库，或里面没有文件')
have = set(files)
dirs = {f.rsplit('/', i)[0] for f in files for i in range(1, f.count('/') + 1)}
def text(f):
    try:
        p = os.path.join(root, f)
        if os.path.islink(p) or os.path.getsize(p) > 1_000_000: return ''
        b = open(p, 'rb').read()
        return '' if b'\0' in b else b.decode('utf-8', 'replace')
    except OSError: return ''
def lines(f): return [l.strip() for l in text(f).splitlines() if l.strip() and not l.startswith('#')]
def local(f): # .factory/ 常被忽略，直接从盘上读
    try: return [l.strip() for l in open(os.path.join(root, f), encoding='utf-8') if l.strip() and not l.startswith('#')]
    except OSError: return []
ok = [l.split(None, 2) for l in local('.factory/repo-ok')]
found = []
def say(level, rule, where, msg):
    for o in ok:
        if len(o) == 3 and o[0] == rule and o[1] in where: return
    found.append((level, rule, f'{where}：{msg}' if where else msg))
must, hint = (lambda *a: say('必须', *a)), (lambda *a: say('建议', *a))

pk = {}
for f in files:
    if f.rsplit('/', 1)[-1] == 'package.json' and not re.search(r'(^|/)(node_modules|tests?|fixtures?|examples?|templates?)/', f):
        try: pk[f] = json.loads(text(f))
        except ValueError: must('坏文件', f, '不是合法的 JSON')
pub = {f: p for f, p in pk.items() if isinstance(p, dict) and p.get('name') and not p.get('private')}
top = {f.split('/')[0] for f in files}
lic = next((f for f in top if re.match(r'(LICEN[CS]E|COPYING)', f, re.I)), None)
flag = os.environ.get('FAC_PUBLIC', '')
public = flag == 'on' or (flag != 'off' and bool(pub or lic))
print(f"按{'公开' if public else '内部'}仓库查（改：FAC_PUBLIC=on 或 off）")

# 说明
rd = next((f for f in sorted(top) if re.match(r'README(\.(md|rst|txt))?$', f, re.I)), None)
if not rd: must('说明', '', '没有 README')
else:
    t = text(rd)
    if len(t.strip()) < 200: must('说明', rd, '不到 200 字，外人看不懂')
    head = '\n'.join(t.splitlines()[:60])
    if not re.search(r'```|^ {4}\S', head, re.M): hint('说明', rd, '前 60 行没有一条能照抄的命令')
    for i, l in enumerate(t.splitlines(), 1):
        if re.search(r'\b(TODO|FIXME|TBD|lorem ipsum)\b|待补充|还没做', l, re.I): hint('说明', f'{rd}:{i}', '有没写完的话')

# 链接：本仓库里的文件要在；图片地址不能夹没编码的字
dead = {}
for f in files:
    if not f.endswith('.md') or re.search(r'(^|/)(node_modules|vendor|fixtures?)/', f): continue
    t = re.sub(r'```[\s\S]*?```|<!--[\s\S]*?-->', lambda m: '\n' * m[0].count('\n'), text(f)); t = re.sub(r'`[^`\n]*`', '', t)
    for m in re.finditer(r'!?\[[^\]\n]*\]\(\s*<?([^)\s>]+)|(?:src|href)="([^"]+)"', t):
        u = m[1] or m[2]; at = f"{f}:{t.count(chr(10), 0, m.start()) + 1}"
        if u.startswith(('http://', 'https://')):
            if not u.isascii() and (m[0].startswith('!') or m[0].startswith('src')): must('链接', at, '图片地址里有没编码的字，有的网站取不到')
            continue
        if u.startswith(('#', 'mailto:', 'data:', '/')) or re.match(r'[a-z]+:', u) or '<' in u or '{' in u: continue
        p = os.path.normpath(os.path.join(os.path.dirname(f), urllib.parse.unquote(u.split('#')[0].split('?')[0])))
        if p.startswith('..') or (p != '.' and p not in have and p not in dirs): dead.setdefault(f, []).append(f"{at.rsplit(':', 1)[1]} 行 {u}")

for f, d in dead.items(): (must if re.match(r'README', f.rsplit('/', 1)[-1], re.I) else hint)('链接', f, f'{len(d)} 处指向不存在的文件，例如第 {d[0]}')

# 不该进仓库的
junk = re.compile(r'(^|/)(node_modules|__pycache__|_tmp|\.idea)/|(^|/)(\.DS_Store|Thumbs\.db|id_rsa|id_ed25519|\.npmrc|\.env(\.(local|production))?)$|\.(pyc|swp|log|pem|p12)$')
key = re.compile(r'npm_[A-Za-z0-9]{36}|gh[pousr]_[A-Za-z0-9]{36}|sk-ant-[A-Za-z0-9_-]{30}|AKIA[0-9A-Z]{16}|xox[bp]-[0-9A-Za-z-]{20}|-----BEGIN [A-Z ]*PRIVATE KEY-----\s*\n[A-Za-z0-9+/=]{40}')
words = local('.factory/private-words')
j = [f for f in files if junk.search(f)]
for f in j[:10]: must('垃圾', f, '不该进仓库')
if '.gitignore' not in top: hint('垃圾', '', '没有 .gitignore')
for f in files:
    p = os.path.join(root, f)
    if os.path.isfile(p) and os.path.getsize(p) > 5_000_000: hint('太大', f, f'{os.path.getsize(p) // 1_000_000} MB')
    t = text(f)
    m = key.search(t)
    if m: (hint if re.search(r'(^|/)(tests?|fixtures?)/', f) else must)('密钥', f"{f}:{t.count(chr(10), 0, m.start()) + 1}", '像真密钥；真的就立刻作废')
    for w in words:
        if public and not f.startswith('.factory/') and w in t: must('内部词', f, f'出现了“{w}”')
    if re.search(r'\.(ts|tsx|js|mjs|py|go|rs|java|rb|php|swift|kt)$', f) and not re.search(r'(^|/)(vendor|dist|tests?)/|\.min\.', f) and t.count('\n') > 800: hint('太长', f, f"{t.count(chr(10))} 行，看看该不该拆")

# 该有的
if public:
    if not lic: must('许可证', '', '公开的仓库没有 LICENSE，别人不敢用')
    miss = [n for n in ('CHANGELOG', 'CONTRIBUTING', 'SECURITY') if not any(n in f.upper() for f in files)]
    if miss: hint('该有的', '', '没有 ' + '、'.join(miss))
if not any(re.search(r'(^|/)(tests?|spec|__tests__)/|[._-](test|spec)\.|_test\.|(^|/)test_', f) or 'selfcheck' in f for f in files): hint('该有的', '', '没看到自动测试')
if not any(f.startswith(('.github/workflows/', '.circleci/')) or f in ('.gitlab-ci.yml', 'Jenkinsfile') for f in files) and not os.environ.get('FAC_CHECK'): hint('该有的', '', '没看到 CI')

# 目录
if len(top) > 22: hint('目录', '', f'根目录有 {len(top)} 样东西，太挤')
par = {}
for f in pk:
    d = os.path.dirname(f)
    if d: par.setdefault(os.path.dirname(d), set()).add(d)
for a, ds in par.items():
    if a and len(ds) >= 2:
        for d in sorted({'/'.join(x.split('/')[:a.count('/') + 2]) for x in files if x.startswith(a + '/') and x.count('/') > a.count('/') + 1} - ds): hint('目录', d, f'同级的都是包，它没有 package.json')
        out = sorted(d for b, o in par.items() if b != a for d in o if '/' not in d)
        if out: hint('目录', '、'.join(out), f'也是包，却不在 {a}/ 里')
if 'SKILL.md' in top:
    m = re.match(r'---\n([\s\S]*?)\n---', text('SKILL.md'))
    if not m or not re.search(r'^name:', m[1], re.M) or not re.search(r'^description:', m[1], re.M): must('目录', 'SKILL.md', '开头要有 name 和 description')
    allowed = {'scripts', 'references', 'assets'}
    if 'agents/openai.yaml' in have:
        allowed.add('agents')
    x = sorted(d for d in dirs if '/' not in d and d not in allowed and not d.startswith('.'))
    if x: hint('目录', '、'.join(x), 'skill 常用目录为 scripts、references、assets 和含 openai.yaml 的 agents')

# 版本号
cl = next((f for f in top if re.match(r'CHANGELOG', f, re.I)), None)
if cl:
    vs = re.findall(r'^#{1,3} \[?v?(\d+\.\d+\.\d+[\w.-]*)', text(cl), re.M); v = (pk.get('package.json') or {}).get('version')
    if vs and v and vs[0] != v: must('版本号', '', f'package.json 是 {v}，{cl} 最新是 {vs[0]}')

# 要发的 npm 包：声明的入口得真在包里
def targets(x):
    if isinstance(x, str): yield x
    elif isinstance(x, list):
        for y in x: yield from targets(y)
    elif isinstance(x, dict):
        for y in x.values(): yield from targets(y)
names = {p.get('name') for p in pk.values()}
priv = names - {p.get('name') for p in pub.values()}
for f, p in pub.items():
    d = os.path.dirname(f); nm = p['name']
    for k in ('description', 'license'):
        if not p.get(k): must('npm', nm, f'package.json 没写 {k}')
    if p.get('license') == 'UNLICENSED': must('npm', nm, '许可证写的是 UNLICENSED，公开了别人也没有使用权')
    if not p.get('repository'): hint('npm', nm, 'package.json 没写 repository，外人找不到源码')
    for x in p.get('dependencies') or {}:
        if x in priv: must('npm', nm, f'依赖了不公开的 {x}，外人装不上')
    try: r = json.loads(run('npm', 'pack', '--dry-run', '--json', '--ignore-scripts', cwd=os.path.join(root, d)).stdout)
    except (ValueError, OSError): hint('npm', nm, '没法试打包，入口没查成'); continue
    r = list(r.values())[0] if isinstance(r, dict) else r[0]
    inn = {x['path'] for x in r['files']}
    if not any(re.match(r'README', x, re.I) for x in inn): must('npm', nm, '包里没有 README')
    ents = [(k, t) for k in ('main', 'module', 'types', 'typings', 'bin', 'exports') if p.get(k) for t in targets(p[k])]
    bad = []
    for k, t in ents:
        q = os.path.normpath(t)
        hit = any(re.fullmatch(re.escape(q).replace(r'\*', '.+'), x) for x in inn) if '*' in q else any(q + e in inn for e in ('', '.js', '.json', '/index.js'))
        if not hit: bad.append(f'{k} → {t}')
    if bad: must('npm', nm, '声明的入口不在包里（没构建就先构建）：' + '，'.join(sorted(set(bad))))
    extra = [x for x in inn if re.search(r'(^|/)(tests?|__tests__)/|\.map$|\.test\.|(^|/)\.env', x)]
    if extra: hint('npm', nm, f'包里带着测试或调试文件，例如 {extra[0]}')
if len(pub) > 1: hint('npm', '', f'要公开 {len(pub)} 个包（{"、".join(sorted(p["name"] for p in pub.values()))}），每个都得有外人单独要用的理由')

found = list(dict.fromkeys(found)); found.sort(key=lambda x: x[0] != '必须')
for a, b, c in found: print(f'{a} [{b}] {c}')
n = sum(a == '必须' for a, _, _ in found)
print(f'体检：必须改 {n} 项，建议 {len(found) - n} 项' + ('' if n else '，过'))
sys.exit(1 if n else 0)
