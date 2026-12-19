#!/usr/bin/env python3
"""Input: 仓库目录（默认当前）；可选 --arch（详细架构耦合体检）、--json（结构化输出）；可选 .factory/repo-ok（放行：规则名 路径片段 理由）、.factory/private-words（不许公开的词）。
Output: 每个毛病一行“必须/建议 [规则] ……”；有“必须”就退出 1。--json 输出 findings、arch 与 growth（公开仓转化体检）。Pos: fac repo 调用。只读，不联网，不执行项目的脚本。"""
import ast, json, os, re, signal, subprocess, sys, urllib.parse
from collections import Counter

try:
    if hasattr(signal, 'SIGPIPE'):
        signal.signal(signal.SIGPIPE, signal.SIG_DFL)   # 管道截断（如 fac repo --arch | head）安静退出，不抛 BrokenPipeError Traceback
except (AttributeError, OSError, ValueError):
    pass

argv = sys.argv[1:]
arch_detail = '--arch' in argv
as_json = '--json' in argv
pos = [a for a in argv if a not in ('--arch', '--json')]
root = os.path.abspath(pos[0] if pos else '.')
def run(*a, cwd=root):
    return subprocess.run(a, cwd=cwd, capture_output=True, text=True, errors='replace')
SRC_EXT = {'.py', '.sh', '.ts', '.tsx', '.js', '.mjs', '.go', '.rs', '.java', '.kt', '.swift', '.rb', '.php'}
JS_EXT = ('.ts', '.tsx', '.js', '.mjs')
ARCH_SKIP = re.compile(r'(^|/)(vendor|dist|build|node_modules|tests?|fixtures?|examples?)(/|$)|\.min\.')
def text(f):
    try:
        p = os.path.join(root, f)
        if os.path.islink(p) or os.path.getsize(p) > 1_000_000: return ''
        b = open(p, 'rb').read()
        return '' if b'\0' in b else b.decode('utf-8', 'replace')
    except OSError: return ''
def _shebang(f):
    try:
        p = os.path.join(root, f)
        if os.path.islink(p): return ''
        with open(p, 'rb') as fh: return fh.readline(200).decode('utf-8', 'replace')
    except OSError: return ''
def is_src(f):
    if ARCH_SKIP.search(f): return False
    ext = os.path.splitext(f)[1].lower()
    if ext in SRC_EXT: return True
    if ext: return False
    return bool(re.match(r'^#!\s*\S.*\b(?:python3?|node|sh|bash|zsh)\b', _shebang(f)))
files = [f for f in run('git', 'ls-files', '-z').stdout.split('\0') if f and os.path.lexists(os.path.join(root, f))]
if not files and not (arch_detail or as_json): sys.exit('不是 git 仓库，或里面没有文件')
if not files:
    for dp, dns, fns in os.walk(root):
        dns[:] = [d for d in dns if d not in ('.git', '_tmp', 'node_modules', '__pycache__', 'images')]
        for fn in fns:
            rel = os.path.relpath(os.path.join(dp, fn), root).replace(os.sep, '/')
            if not ARCH_SKIP.search(rel): files.append(rel)
    files.sort()
have = set(files)
dirs = {f.rsplit('/', i)[0] for f in files for i in range(1, f.count('/') + 1)}
def lines(f): return [l.strip() for l in text(f).splitlines() if l.strip() and not l.startswith('#')]
def local(f): # .factory/ 常被忽略，直接从盘上读
    try: return [l.strip() for l in open(os.path.join(root, f), encoding='utf-8') if l.strip() and not l.startswith('#')]
    except OSError: return []
ok = [l.split(None, 2) for l in local('.factory/repo-ok')]
found = []
def waived(rule, where):
    return any(len(o) == 3 and o[0] == rule and o[1] in where for o in ok)
def say(level, rule, where, msg):
    if waived(rule, where): return
    found.append((level, rule, where, msg))
must, hint = (lambda *a: say('必须', *a)), (lambda *a: say('建议', *a))

def scan_growth(root, files, have, rd, public):
    """公开仓转化体检：只在公开仓跑，全为建议级，可用 .factory/repo-ok 按路径豁免。"""
    out = {'enabled': bool(public), 'checks': [], 'missing_community': []}
    if not public:
        return out
    def add(cid, where, msg):
        if waived('开源转化', where): return
        msg = msg + '（对照 references/visibility-checklist.md）'
        hint('开源转化', where, msg)
        out['checks'].append({'id': cid, 'where': where, 'message': msg})
    rd_lines = text(rd).splitlines() if rd else []
    if rd:
        def fenced_flags(ls):
            flags = []; fence = None
            for line in ls:
                st = line.strip()
                m = re.match(r'^(`{3,}|~{3,})', st)
                if m:
                    tok = m.group(1)
                    if fence is None: fence = tok[0]
                    elif tok[0] == fence: fence = None
                    flags.append(False)
                    continue
                flags.append(fence is not None)
            return flags
        def is_cli_cmd(s, fenced=False):
            # 只认真正的命令行：$ 提示符、装包/运行子命令，或围栏代码块里 bash/sh 接脚本/管道命令；普通英文散文不算
            s = s.strip()
            if s.startswith('$ '): return True
            if not s or s.startswith(('#', '//')): return False
            if re.match(r'^(?:npx\s+\S|npm\s+(?:i|install|exec)\b|pnpm\s+(?:add|i|install|dlx)\b|yarn\s+(?:add|dlx)\b|pip3?\s+install\b|uv\s+(?:tool|pip|run)\b|brew\s+install\b|cargo\s+install\b|go\s+install\b|curl\s+\S|wget\s+\S|git\s+clone\b|docker\s+(?:run|compose|pull)\b|fac\s+(?:demo|init|update|start|board|health)\b)', s, re.I):
                return True
            if fenced and (re.match(r'^(?:bash|sh)\s+(?:(?:-\S+\s+)*\S*\.sh\b|(?:-\S+\s+)*\S*/\S*|<\(|-c\b)', s) or re.search(r'\|\s*(?:bash|sh)(?:\s|$)', s)):
                return True
            return False
        head_lines = rd_lines[:30]
        has_cmd = any(is_cli_cmd(line, fl) for line, fl in zip(head_lines, fenced_flags(head_lines)))
        if not has_cmd:
            add('install_command', rd, 'README 前 30 行缺少可一键复制的安装或试玩命令')
        rd_text = text(rd)
        if not re.search(r'<img\b|<video\b|!\[|\.(?:svg|png|webp|gif|mp4)\b', rd_text, re.I):
            add('visual_demo', rd, 'README 缺少可视化演示图或演示视频')
        refs = [m.group(1) for m in re.finditer(r'!\[[^\]\n]*\]\(\s*<?([^)\s>]+)', rd_text)]
        for m in re.finditer(r'<(?:img|video|source)\b[^>]*?\b(?:src|poster)\s*=\s*["\']([^"\']+)["\']', rd_text, re.I):
            refs.append(m.group(1))
        refs += [m.group(0) for m in re.finditer(r'[^\s"\'()<>`]+\.(?:svg|png|webp|gif|mp4)\b', rd_text, re.I)]
        bad_media = []
        for u in refs:
            u = u.strip().strip('<>')
            if not u or u.startswith(('#', '//')) or re.match(r'^[A-Za-z][A-Za-z0-9+.-]*:', u): continue
            path = u.split('#', 1)[0].split('?', 1)[0]
            if path and not path.isascii(): bad_media.append(path)
        if bad_media:
            add('ascii_media', rd, 'README 本地媒体路径含非 ASCII 字符，建议改为纯 ASCII')
        companions = {f.rsplit('/', 1)[-1].lower() for f in files
                      if f.rsplit('/', 1)[-1].lower() in ('readme.en.md', 'readme.zh-cn.md')}
        if companions:
            head10 = '\n'.join(rd_lines[:10])
            links = [a or b for a, b in re.findall(r'!?\[[^\]\n]*\]\(\s*<?([^)\s>]+)|href\s*=\s*["\']([^"\']+)["\']', head10, re.I)]
            has_switch = any(u.split('#', 1)[0].split('?', 1)[0].rstrip('/').rsplit('/', 1)[-1].lower() in companions for u in links)
            if not has_switch:
                add('bilingual_link', rd, '建议在 README 顶部放显眼的双语切换链接')
    missing = []
    low_have = {f.lower() for f in have}
    has_issue = any(f.lower().startswith('.github/issue_template/') and
                    f.rsplit('/', 1)[-1].lower() not in ('config.yml', 'config.yaml') and
                    not f.rsplit('/', 1)[-1].startswith('.') for f in files)
    if not has_issue: missing.append('.github/ISSUE_TEMPLATE/')
    if '.github/pull_request_template.md' not in low_have: missing.append('.github/PULL_REQUEST_TEMPLATE.md')
    def has_doc(name):
        base = name.lower()
        return base in low_have or any(f.rsplit('/', 1)[-1].lower() == base for f in files)
    if not has_doc('CONTRIBUTING.md'): missing.append('CONTRIBUTING.md')
    if not has_doc('SECURITY.md'): missing.append('SECURITY.md')
    if missing and not waived('开源转化', '.github'):
        out['missing_community'] = missing
        add('community_templates', '.github', '缺少开源社区信任文件：' + '、'.join(missing))
    return out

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
if not as_json: print(f"按{'公开' if public else '内部'}仓库查（改：FAC_PUBLIC=on 或 off）")

# 说明
rd = next((f for f in sorted(top) if re.match(r'README(\.(md|rst|txt))?$', f, re.I)), None)
growth = scan_growth(root, files, have, rd, public)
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

def _strip_block_comments(t):
    out, buf = [], []
    i, n = 0, len(t)
    in_block, quote = False, None
    while i < n:
        ch = t[i]
        if in_block:
            if ch == '*' and i + 1 < n and t[i + 1] == '/':
                in_block = False; i += 2
            else:
                if ch == '\n':
                    out.append(''.join(buf)); buf = []
                i += 1
            continue
        if quote:
            if ch == '\n':
                if quote in ('"', "'"): quote = None
                else: buf.append(ch)
                out.append(''.join(buf)); buf = []; i += 1; continue
            buf.append(ch)
            if ch == '\\' and i + 1 < n:
                buf.append(t[i + 1]); i += 2; continue
            if ch == quote: quote = None
            i += 1
            continue
        if ch == '/' and i + 1 < n and t[i + 1] == '/':
            j = t.find('\n', i + 2)
            i = n if j == -1 else j
            continue
        if ch in ('"', "'", '`'):
            quote = ch; buf.append(ch); i += 1; continue
        if ch == '/' and i + 1 < n and t[i + 1] == '*':
            in_block = True; i += 2; continue
        if ch == '\n':
            out.append(''.join(buf)); buf = []; i += 1; continue
        buf.append(ch); i += 1
    out.append(''.join(buf))
    return out

def code_line_count(f):
    t = text(f)
    ext = os.path.splitext(f)[1].lower()
    if not ext:
        sh = _shebang(f)
        c_style = bool(re.search(r'\bnode\b', sh))
    else:
        c_style = ext in JS_EXT or ext in ('.go', '.rs', '.java', '.kt', '.swift', '.php')
    rows = _strip_block_comments(t) if c_style else t.splitlines()
    n = 0
    for row in rows:
        s = row.strip()
        if not s or s.startswith('#') or s.startswith('//'): continue
        n += 1
    return n

def scan_hotspots(all_files):
    out = []
    for f in all_files:
        if not is_src(f): continue
        n = code_line_count(f)
        if n > 800:
            level = 'high' if n > 1200 else 'warn'
            out.append({'file': f, 'path': f, 'lines': n, 'level': level,
                        'suggestion': '拆成子模块（新文件原则上不超过 600 行）；先拆最常改或职责独立的部分，用一功能一文件/自动发现注册，别再往这个文件加共享入口'})
    out.sort(key=lambda x: (-x['lines'], x['file']))
    return out

def scan_cochange(all_files, have_files):
    try:
        sh = run('git', 'rev-parse', '--is-shallow-repository')
        if sh.returncode == 0 and sh.stdout.strip() == 'true': return []
        r = run('git', 'log', '-n', '100', '--name-only', '--pretty=format:---')
    except OSError:
        return []
    if r.returncode != 0: return []
    commits, cur = [], []
    for line in r.stdout.splitlines():
        line = line.strip()
        if line == '---':
            if cur: commits.append(cur)
            cur = []
        elif line:
            cur.append(line)
    if cur: commits.append(cur)
    if len(commits) < 5: return []
    src = {f for f in all_files if is_src(f)}
    cnt, pair = Counter(), Counter()
    for raw in commits:
        if len(raw) > 30: continue
        fs = sorted({f for f in raw if f in have_files and f in src})
        if not fs: continue
        for f in fs: cnt[f] += 1
        for i in range(len(fs)):
            for j in range(i + 1, len(fs)): pair[(fs[i], fs[j])] += 1
    out = []
    for (a, b), co in pair.items():
        if os.path.dirname(a) == os.path.dirname(b): continue
        m = min(cnt[a], cnt[b])
        if not m: continue
        ratio = co / m
        if co >= 5 and ratio >= 0.6:
            out.append({'a': a, 'b': b, 'files': [a, b], 'co': co, 'count': co, 'min_count': m,
                        'ratio': round(ratio, 3), 'rate': round(ratio, 3),
                        'suggestion': '两文件跨目录高频共改，说明职责耦合：抽稳定接口/契约模块或合并到同一边界，否则两条并行活会反复冲突'})
    out.sort(key=lambda x: (-x['co'], -x['ratio'], x['a'], x['b']))
    return out[:10]

def scan_cycles(all_files):
    have_files = set(all_files)
    src = [f for f in all_files if is_src(f)]
    pys = [f for f in src if f.endswith('.py')]
    jss = [f for f in src if os.path.splitext(f)[1].lower() in JS_EXT]
    nodes = sorted(set(pys) | set(jss))
    adj = {f: set() for f in nodes}
    pyfiles = set(pys)
    def pick(base_parts, name):
        # 按 base_parts 目录解析点分模块名：a/b.py 或 a/b/__init__.py
        if not name: return None
        stem = '/'.join(base_parts + name.split('.'))
        for c in (stem + '.py', stem + '/__init__.py'):
            if c in pyfiles: return c
        return None
    def resolve(f, name):
        # 先按当前文件所在目录找同级/子模块，再退回仓库根路径模块名；长名优先
        own = f.split('/')[:-1]
        bases = [own, []] if own else [[]]
        parts = name.split('.')
        for i in range(len(parts), 0, -1):
            for base in bases:
                t = pick(base, '.'.join(parts[:i]))
                if t and t != f: return t
        return None
    def link(f, t):
        if t and t != f: adj[f].add(t)
    for f in pys:
        t = text(f)
        if not t: continue
        try: tree = ast.parse(t)
        except (SyntaxError, ValueError): continue
        pkg = f.split('/')[:-1]
        for node in ast.walk(tree):
            if isinstance(node, ast.Import):
                for a in node.names:
                    link(f, resolve(f, a.name))
            elif isinstance(node, ast.ImportFrom):
                level = node.level or 0
                mod = node.module or ''
                aliases = [a.name for a in node.names if a.name != '*']
                if level:
                    base = pkg[:]
                    if level > 1:
                        drop = level - 1
                        base = base[:-drop] if drop <= len(base) else []
                    if mod:
                        hit = pick(base, mod)
                        if hit: link(f, hit)
                    for name in aliases:
                        sub = pick(base, (mod + '.' if mod else '') + name)
                        if sub: link(f, sub)
                elif mod:
                    hit = resolve(f, mod)
                    if hit: link(f, hit)
                    for name in aliases:
                        sub = resolve(f, mod + '.' + name)
                        if sub: link(f, sub)
    js_imp = re.compile(r"(?:import\s+(?:[^;'\"()]*?\s+from\s+)?|import\s*\(\s*|require\s*\(\s*|export\s+[^;'\"()]*?\s+from\s+)['\"](\.{1,2}/[^'\"]+)['\"]")
    for f in jss:
        t = text(f)
        if not t: continue
        for m in js_imp.finditer(t):
            spec = m.group(1)
            base = os.path.normpath(os.path.join(os.path.dirname(f), spec)).replace(os.sep, '/')
            if base == '..' or base.startswith('../') or base.startswith('/'): continue
            cands = [base]
            if base.endswith('.js') or base.endswith('.mjs'):
                stem = base.rsplit('.', 1)[0]
                cands.extend([stem + '.ts', stem + '.tsx'])
            for e in JS_EXT: cands.append(base + e)
            for e in JS_EXT: cands.append(base + '/index' + e)
            for c in cands:
                if c in have_files and c in adj and c != f:
                    adj[f].add(c); break
    idx = {n: i for i, n in enumerate(nodes)}
    seen = set()
    for start in nodes:
        si = idx[start]
        path, on = [start], {start}
        def dfs(u):
            for v in sorted(adj[u]):
                if v == start:
                    if len(path) >= 2: seen.add(tuple(path + [start]))
                elif idx.get(v, -1) > si and v not in on:
                    path.append(v); on.add(v); dfs(v); on.remove(v); path.pop()
        dfs(start)
    return [' -> '.join(c) for c in sorted(seen)]

hotspots = [h for h in scan_hotspots(files) if not waived('架构耦合', h['file'])]
cochange = [c for c in scan_cochange(files, have) if not waived('架构耦合', f"{c['a']} ↔ {c['b']}")]
cycles = [cy for cy in scan_cycles(files) if not waived('架构耦合', cy)]
arch = {'hotspots': hotspots, 'cochange': cochange, 'cycles': cycles}
for h in hotspots:
    hint('架构耦合', h['file'], f"超大热点文件 {h['lines']} 行（{h['level']}），建议拆成子模块")
for c in cochange:
    hint('架构耦合', f"{c['a']} ↔ {c['b']}", f"高频共改耦合 {c['co']} 次（条件共改率 {int(round(c['ratio'] * 100))}%），建议抽清接口或解耦")
for cy in cycles:
    hint('架构耦合', cy, f"循环依赖：{cy}，建议拆反向依赖或抽独立契约模块")

found = list(dict.fromkeys(found)); found.sort(key=lambda x: x[0] != '必须')
n = sum(a == '必须' for a, _, _, _ in found)
if as_json:
    out = {'findings': [{'level': a, 'rule': b, 'where': w, 'message': m, 'text': f'{w}：{m}' if w else m} for a, b, w, m in found],
           'arch': arch, 'growth': growth}
    print(json.dumps(out, ensure_ascii=False, indent=2))
else:
    for a, b, w, m in found: print(f'{a} [{b}] {w}：{m}' if w else f'{a} [{b}] {m}')
    if arch_detail:
        print('\n== 架构耦合与并行杀手体检 ==')
        print(f"热点大文件榜（>800 行；>1200 行标 high）共 {len(hotspots)} 个：")
        for h in hotspots:
            print(f"  {h['lines']} 行 [{h['level']}] {h['file']}")
            print(f"    拆分建议：{h['suggestion']}")
        if not hotspots: print('  无')
        print(f"高频共改耦合对（近 100 次提交，共改≥5 且条件共改率≥60%）共 {len(cochange)} 对：")
        for c in cochange:
            print(f"  {c['a']} ↔ {c['b']}：共改 {c['co']} 次，条件共改率 {c['ratio']:.2f}（{c['ratio'] * 100:.0f}%）")
            print(f"    拆分建议：{c['suggestion']}")
        if not cochange: print('  无')
        print(f"跨模块循环依赖（Python/JS/TS）共 {len(cycles)} 组：")
        for c in cycles:
            print(f"  {c}")
            print('    拆分建议：把共享部分抽到更底层的契约/工具模块，或反转其中一条依赖，保持模块依赖为单向 DAG')
        if not cycles: print('  无')
    print(f'体检：必须改 {n} 项，建议 {len(found) - n} 项' + ('' if n else '，过'))
sys.exit(1 if n else 0)
