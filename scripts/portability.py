#!/usr/bin/env python3
# Input: [仓库根目录] [--only 相对路径…] [--list] [--selftest 脚本]。Output: 没过的一条一行（文件:行、哪条规则、为什么不行、正确写法），退出 1。
# Pos: 自检“文字”一段跑它（scripts/selfcheck.sh）。登记表是 RULES：一种已知不跨平台的写法一条——只在 Linux 的 GNU 工具、
#      bash 4/5 下对，macOS 自带的 bash 3.2 和 BSD 工具下不对。扫全仓库的脚本（shell、python、js）和 .md 里的 bash 代码块。
#      挨了新坑：先在 RULES 登记（为什么不行、正确写法），再改代码。一时改不了的写进同目录 portability.allow，名单只许减：
#      名单外的新命中红，名单里已经不命中的行也红（提醒删）。名单按文件、规则、指纹认，行号只是提示：挪了、写错了都不算红，也不用改。
#      另有一条不是跨平台的（ok-cmdsub-status）：查自检脚本里“名字里带命令替换、后面直接跟退出码”的写法，那种判断结果会丢、永远绿（2026-12-16 量数那一节出过）。
#      引号里、echo 和 printf 后面说的命令（date -d、sed -i 这类 GNU 选项）不算在跑，查那几条以前先抹掉（blank）；真跑的照报。
import hashlib, os, re, shutil, sys, tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
ALLOW = "portability.allow"
SKIP = {".git", "_tmp", "_ref", "node_modules", "__pycache__", "images"}
FENCE = {"bash", "sh", "shell", "zsh"}
MF, RA, TC = "map" + "file", "read" + "array", "ta" + "c"   # 词拆开拼：这份脚本自己也跳过不扫，拆开是双保险；负向核对要插的那一行也从这里取
C = r"[^\x00-\x7f]"   # 一个非 ASCII 字符：bash 3.2 和 BSD 工具都按字节认
B = r"(^|[\s;|&(!{])"   # 命令位置：行首，或者空格、管道这些后面
OPT = r"(-[-A-Za-z0-9]+(\s+(\"[^\"]*\"|'[^']*'|[^\s'\"]+))?\s+)*"   # 前面别的选项和它的参数，比如 date -u -d、xargs -0 -r、xargs -n 1 -r；参数可以带引号（纯字符串抹掉以后引号还在）
P = r"(^|[\s;|&(!{'\"`])"   # 命令位置，比 B 多认引号后面：PLAIN 那几条抹过纯字符串，引号后面还在的就是真命令（sh -c "sed -i …"）
PROBE = re.compile(r"(command -v\s+)([\w.+-]+)")   # command -v xxx 是在探有没有这个命令，正是跨平台的写法，查的时候抹掉
PYARG = re.compile(r"(^|[^A-Za-z_./=-])timeout\s+(is|in|not|and|or|if|else|for)\b")   # .py 里当变量名用的 timeout（timeout is None、timeout in (1, 2)）：参数写法（timeout=3、timeout,、timeout)）后面没有空格，规则本来就认不上
PYCMD = re.compile(r"""(["'])timeout(?:\1(?=\s*([,)\]+]|$))|\s)""")   # .py 里另外两种写法，命令规则认不上、这条照报：带引号的 timeout 单独成一个元素，或者往下拼（"timeout", "5"、argv = ["timeout"]）；
#   字符串以“timeout 空格”开头的一律报（"timeout " + 秒数、"timeout %s ssh" % 秒、"timeout {} ssh".format(秒)、f"timeout {秒} ssh"）：不逐种认拼法，开头像命令就报。
#   键名不算：{"timeout": 3} 后面跟的是冒号。有意误报：非命令的数据列表里单独一个 "timeout"（kinds = ["timeout", "other"]）也报，带理由进名单或换个写法
# .py 只豁免变量名、参数名那一种（PYARG）：嵌在字符串里、要到远程 shell 里跑的 timeout 命令（"timeout 5 ssh …"）照报，macOS 一样找不到。
# 远程上没有 compat:$PATH 可加；先 command -v timeout 再用也不免报（守卫管不管用看不出），一时改不了就进名单带理由。
# 这是按行认常见写法的启发式，不是 shell 解析器：拦的是顺手写出来的，不防故意绕过。print 里的文字、行尾注释里写“timeout 5 ssh …”也会报——
# 这种带理由进名单，或者换个说法。明知不拦的：GNU 长选项的缩写（date --dat）、把命令字符串用管道交给 sh、python 里拼出来的脚本、ssh <host> "..."（远程命令字符串不在本机行级扫描范围，不拦）。
# sed-inline-iac 的精确边界：认常见前置（env、command、sudo 及其 -n/-E/-H/-k/-K/-b/-v/-u/-g/-C/-p 选项、find -exec、xargs）以及命令替换 $(...)/反引号、sh -c、eval；
# 冷门包装（nice、nohup、exec、parallel）、sed -f - <<TAG 的 here-doc 正文脚本，
# 以及 .py/.mjs 里用字符串拼接出来的 sed，不在行级扫描范围内（不拦）。另有两样也不拦（写了不拦，别当成漏了）：wc -l 的比较拆开写——先存进变量、下一行再比，wc-cmp 只认写在同一行的；
# timeout 写在 compat 兜底那一行的前面——scan 按整个脚本认，代码里出现过 compat:$PATH 就一条 timeout 都不报；写在注释里的（整行的、行尾的）不算。
RULES = [   # 编号、正则、为什么不行、正确写法
    ("bash4-array", re.compile(r"(^|[^a-z_])(%s|%s)([^a-z_]|$)" % (MF, RA)), "macOS 自带的 bash 3.2 没有这个内建命令",
     '逐行读：while IFS= read -r 行变量; do …; done < 文件（读变量用 <<<"$变量"）'),
    ("bash4-assoc", re.compile(r"\b(declare|local|typeset)\s+-[A-Za-z]*A\b"), "关联数组是 bash 4 才有的", "两个并列的普通数组按序号对，或交给 python3"),
    ("bash43-nameref", re.compile(r"\b(declare|local|typeset)\s+-[A-Za-z]*n\b"), "变量引用（nameref）是 bash 4.3 才有的", "把变量名当参数传，取值用 ${!名}"),
    ("bash4-case", re.compile(r"\$\{[A-Za-z_][A-Za-z0-9_]*(\[[^\]]*\])?(\^|,){1,2}\}"), "${变量^^}、${变量,,} 转大小写是 bash 4 才有的", "tr '[:lower:]' '[:upper:]'"),
    ("bash4-syn", re.compile(r"\|&|&>>|;;&|(^|[^;]);&(\s|$)"), "|&、&>>、case 里的 ;;& 和 ;& 是 bash 4 才有的写法", "2>&1 |、>> 文件 2>&1、case 里另开一支"),
    ("var-cjk", re.compile(r"\$[A-Za-z_][A-Za-z0-9_]*" + C), "macOS 自带的 bash 3.2 把紧跟在变量后面的中文当成变量名的一部分", "${变量}中文"),
    ("bracket-cjk", re.compile(r"\b(grep|sed|awk)\b.*(?<!!)\[[^\]\s\"$]*" + C + r"[^\]\s\"$]*\]"), "macOS 的 BSD 工具在方括号里按字节认，全角字符配不上", "全角写在方括号外面，或改用 python3"),
    ("awk-cjk-eq", re.compile(r"(?<!LC_ALL=C )(?<![\w./-])awk(?=(\s+-\w+[^\s']*('[^']*')?|\s+\w+=\S+)*\s+'[^']*[!=]=\s*\"[^\"']*" + C + ")"), "macOS 自带的 awk 按语言的排序规则比字符串，不同的中文会算相等，空串和中文也算相等", "LC_ALL=C awk …；拿变量比、变量里可能是中文的也一样"),
    ("tac", re.compile(r"(^|[^a-z_-])" + TC + r"([^a-z_]|$)"), "macOS 没有 tac", "sed '1!G;h;$!d'，或 awk '{a[NR]=$0} END{for(i=NR;i;i--)print a[i]}'"),
    ("sed-i", re.compile(P + r"sed\s+" + OPT + r"(-[A-Za-z]*i(\s|$|['\"])|--in-place(\s|=|$))"), "GNU 的 sed -i 不带后缀能用，BSD 的 sed -i 把下一个参数当后缀吃掉（-i'' 也是：BSD 把两个引号当成后缀）", "perl -pi -e '…' 文件，或写到临时文件再 mv"),
    ("sed-alt", re.compile(r"(?<![\w./-])sed\s+((-n|-e)\s+)*(['\"])(?!s\|)((?!\3).)*\\\|"), "BSD 的 sed 基本正则里没有 \\|（二选一），整条配不上、不报错", "sed -E 's/(甲|乙)/…/'，或写成 [甲乙] 这种字符组（只限 ASCII）"),
    ("sed-inline-iac", re.compile(r"(?!x)x"), "macOS 的 BSD sed 要求 i、a、c 的正文另起一行（POSIX 的 i\\ 后换行）；GNU 专属单行写法（i\\ 紧接正文、i\\ 后空白再接正文、i 后水平空白再接正文、地址后粘连 i/a/c 直接接正文）都会报错（含 -n/-E/-i.bak/-ne 等选项、单/双/反选地址；认 env、command、sudo 及其常见短选项、find -exec、xargs 等常见前置及 $(...)、反引号、sh -c、eval 里的真命令；s/y 替换、r/R/w/W 文件名读到行尾、标签 :a、跳转 ba/ta 和跨行写法不算；不拦冷门包装 nice/nohup/exec/parallel、ssh <host> \"...\" 远程命令、sed -f - <<TAG here-doc 正文与 .py/.mjs 字符串拼接）", "改用 `sed 's/...'`、perl、python3，或把要插入的文本放到下一行"),
    ("touch-d", re.compile(P + r"touch\s+" + OPT + r"(-[A-Za-z]*d\b|--date\b)"), "BSD 的 touch 没有 -d", "touch -t 年月日时分.秒，或 python3 的 os.utime"),
    ("date-d", re.compile(P + r"date\s+" + OPT + r"(-[A-Za-z]*d\b|-{1,2}date\b)"), "按字符串取时间（-d）只有 GNU 的 date 有", "python3 的 datetime；按纪秒格式化就两头试：date -d @纪秒 … || date -r 纪秒 …"),
    ("stat-c", re.compile(P + r"stat\s+" + OPT + r"(-[A-Za-z]*c\b|--format\b)"), "按格式取文件信息（-c）只有 GNU 的 stat 有，BSD 是 -f", "python3 的 os.stat；或先试 stat -c %Y /，不通再走 stat -f %m"),
    ("readlink-f", re.compile(P + r"readlink\s+" + OPT + r"(-[A-Za-z]*[efm]\b|--canonicalize)"), "macOS 12.3 以前带的 BSD readlink 没有 -f", '目录用 cd "$(dirname "$路径")" && pwd -P；文件本身是软链接就循环 readlink 逐级解开'),
    ("grep-P", re.compile(P + r"grep\s+" + OPT + r"(-[A-Za-z]*P\b|--perl-regexp\b)"), "macOS 的 BSD grep 没有 -P（Perl 正则）", "grep -E，或 python3 的 re"),
    ("xargs-r", re.compile(P + r"xargs\s+" + OPT + r"(-[A-Za-z0-9]*[rd]\b|--no-run-if-empty|--delimiter|-a\b|--arg-file)"), "BSD 的 xargs 没有 -r、-d，macOS 上直接报 illegal option", "去掉 -r（BSD 的 xargs 空输入本来就不跑；GNU 下会跑一次，命令要受得了没有参数，或先判空）"),
    ("timeout", re.compile(r"(^|[^A-Za-z_./=-])timeout\s+[\"'`$]{0,3}[A-Za-z0-9_({-]"), "macOS 没有 timeout 命令", '由 fac 起的脚本照写 timeout（fac 已把 scripts/compat 放进 PATH）；别的脚本先 command -v timeout || export PATH="$HERE/compat:$PATH"'),
    ("gnu-cmd", re.compile(B + r"(sha1sum|sha256sum|sha512sum|md5sum|nproc|realpath)(\s|;|$|\))"), "macOS 没有 sha1sum、md5sum、nproc、realpath", "shasum、sysctl -n hw.ncpu 两头试；核数用 getconf _NPROCESSORS_ONLN"),
    ("heredoc-cmdsub", re.compile(r"\$\(\s*cat\s+<<"), "macOS 自带的 bash 3.2 在 $( ) 里的 here-doc 碰到 case 分支的 ) 会当成命令替换结束，后半段当命令跑（return 报错、语法错）", "IFS= read -r -d '' 变量 <<标签 || :"),
    ("case-cmdsub", re.compile(r"(?:\$|<)\((?:[^()]|\([^()]*\))*\bcase\s[^()]*\sin\s+(?!\()[^\s()][^()]*\)"), "macOS 自带的 bash 3.2 在 $( ) 里碰到 case 分支的 ) 会当成命令替换结束，后半段认错", "分支前面也写左括号：case 某 in (甲) …;; (*) …;; esac"),
    ("heredoc-cmdsub-rparen", re.compile(r"(?!x)x"), "macOS 自带的 bash 3.2 在 $( ) 里的 here-doc 正文碰到未配对的 ASCII ) 会提前闭合命令替换，后续行报语法错或 unbound variable", "改用临时文件，或别在 $( ... <<TAG ) 的正文里写未配对的 )（case 分支写 (甲)、选项写成文字）"),
    ("heredoc-cmdsub-quote", re.compile(r"(?!x)x"), "macOS 自带的 bash 3.2 在 $( ) 里的 here-doc 正文碰到 \\' 写法（sed \\'s/x/y/\\'、单引号串里 \\'）、未配对的单引号或 ${{ 会认错命令替换的边界，整份脚本在 Linux bash 5 照过、在 macOS 直接 unexpected EOF（PR #211）", "把 here-doc 改成独立语句、重定向到临时文件再读回，脱离 $(...)；正文里的单引号按 shell 规矩配对写"),
    ("wc-cmp", re.compile(r"\$\((?:[^()]|\([^()]*\))*\bwc\s+-[A-Za-z]*l(?:[^()|]|\([^()|]*\))*\)\s*\"?\s*(=|!=|-eq|-ne|-gt|-lt|-ge|-le)\s*\"?\s*(\$\(|[0-9])"), "macOS 的 wc 输出带前导空格，按字符串比会不相等", "先 tr -d ' ' 再比，或 read -r 数 _ < <(… | wc -l) 后用 [ \"$数\" -eq N ]"),
    ("ok-cmdsub-status", re.compile(r"""\$\((?:[^()]|\([^()]*\))*\)[^"]*"\s*\$\?"""), "名字里带命令替换的后面直接跟 $?，取到的是名字里最后那条命令（cat、head）的退出码，不是前一句的：判断结果丢了，这条永远绿", "退出码先存再用，存的就是前一句的：前一句; r=$?; ok \"名字 $(…)\" $r"),
]
RULE = {r[0]: r for r in RULES}
ENT = re.compile(r"^(\S+?):(\d+):([a-z0-9-]+):([0-9a-f]{8})\s+(\S.*)$")   # 文件:行:规则:指纹 理由


def _quote_state(s):
    """这串字符扫到末尾时还开着的引号：None、' 或 "（双引号里的单引号不算，\\ 转义按 shell 的规矩看；引号外 # 到行尾的注释不算）。"""
    q, i, n = None, 0, len(s)
    while i < n:
        c = s[i]
        if q == "'":
            if c == "'": q = None
            i += 1; continue
        if c == "\\": i += 2; continue
        if q == '"':
            if c == '"': q = None
        elif c == "#" and (i == 0 or s[i - 1] in " \t;|&(\n"):
            j = s.find("\n", i)
            if j < 0: break
            i = j; continue
        elif c in "'\"":
            q = c
        i += 1
    return q


def _in_squote(s):
    """这串字符扫到末尾时还在单引号里（双引号里的单引号不算，\\ 转义按 shell 的规矩看）。"""
    return _quote_state(s) == "'"


def lines_of(p, keep_nl=False):
    """要查的行号和内容：脚本逐行（整行是注释的不要）；.md 只要 ```bash 一类的代码块（三个以上反引号或 ~~~ 开的都算）。
    反斜杠续行先拼成一行再查，行号记第一行：不然 sed 换行接 -i 这种普通写法整条漏掉。
    keep_nl 时只在当前行以 \\ 结尾时才拼下一行：单引号内保留尾部 \\ 并补换行，双引号内偶数个 \\ 补换行、奇数个按 sh 续行去最后一个 \\，
    引号外仅行尾奇数个 \\ 时按 sh 续行；不以 \\ 结尾的行当场 yield 并清空 buf，绝不把引号状态带到普通下一行（行尾注释、here-doc 正文里的孤立撇号不算）。"""
    try: text = p.read_text(encoding="utf-8")
    except (OSError, UnicodeDecodeError): return
    fence, lang, buf, start = None, None, None, 0   # fence：开代码块的那串符号，None 是不在块里
    for i, l in enumerate(text.split("\n"), 1):
        if p.suffix == ".md":
            m = re.match(r"^(`{3,}|~{3,})(\S*)", l)
            if m and fence is None: fence, lang, buf = m.group(1), m.group(2), None; continue
            if m and m.group(1)[0] == fence[0] and len(m.group(1)) >= len(fence) and not m.group(2): fence, lang, buf = None, None, None; continue
            if fence is None or lang not in FENCE: continue
        if buf is None:
            if l.lstrip().startswith("#"): continue
            buf, start = l, i
        elif buf.endswith("\n"):
            buf += l
        else:
            buf += " " + l.lstrip()
        if keep_nl:
            if buf.endswith("\\"):
                bs, t = 0, len(buf) - 1
                while t >= 0 and buf[t] == "\\": bs += 1; t -= 1
                q = _quote_state(buf)
                if q == "'" or (q == '"' and bs % 2 == 0):
                    buf += "\n"; continue   # 单引号 / 双引号偶数个 \：字面换行，整段保留继续拼
                if bs % 2:
                    buf = buf[:-1]; continue   # 双引号奇数个 \ 或引号外：sh 续行，去最后一个 \
            yield start, buf; buf = None; continue
        if re.search(r"(^|[^\\])(\\\\)*\\$", buf):   # 行尾单个反斜杠：接着拼下一行
            buf = buf[:-1]; continue
        yield start, buf; buf = None
    if buf is not None: yield start, buf


PLAIN = {"sed-i", "touch-d", "date-d", "stat-c", "readlink-f", "grep-P", "xargs-r"}   # “GNU 选项”这一类：查以前先把纯字符串抹掉（blank）。别的不抹：
# mapfile、${变量^^}、"$变量中文"、grep '[全角]' 这些写进双引号里照样出事，按写法认的规则不抹——文里要提到就换个说法，或像 MF 那样拆开拼


def blank(l):
    """把纯字符串抹成空格（长度不变），只给 PLAIN 那几条规则用：引号里的、echo 和 printf 后面的参数，是在说命令，不是在跑命令。
    挑的是最常见的写法，认了的漏报：python 里拼脚本的字符串、不加引号的 here-document、die 和 ok 这类自定义函数后面不加引号的参数。
    照查的：$(…) 和反引号里的；sh -c、eval 后面那个引号里的，那是真命令。"""
    o, st, arg, prev, word, i, n = list(l), [], False, "", "", 0, len(l)   # st 每进一层记一项 [引号, 抹不抹, 出来以后是不是还在 echo 的参数里]
    while i < n:
        c = l[i]; top = st[-1] if st else None
        if top and top[0] == "'":   # 单引号：到下一个单引号为止，中间不看别的
            j = l.find("'", i); j = n if j < 0 else j
            if top[1]: o[i:j] = " " * (j - i)
            i, st = j + 1, st[:-1]; continue
        if c == "\\": i += 2; continue
        if c == "$" and l.startswith("$(", i): st.append(["(", False, arg]); arg, word, prev, i = False, "", "", i + 2; continue
        if top and c == top[0]: arg = st.pop()[2]; i += 1; continue   # 这一层关上了
        if c == '"' or c == "`" or (c == "'" and not (top and top[0] == '"')):   # 双引号里的单引号是字面（it's）
            st.append([c, (word or prev) not in ("-c", "eval"), arg]); word = ""; i += 1; continue
        hide = top[1] if top else arg; cmd = not top or top[0] == "("   # cmd：在命令里，不在引号里
        if hide and cmd and c in ";|&)": arg, hide = False, False   # 分号、管道、右括号结束 echo 的参数
        if hide:
            if c not in " \t": o[i] = " "
        elif cmd and c in " \t;|&(){}<>":   # 词到头了；分号、管道、右括号结束 echo 的参数
            if word: arg, prev, word = word in ("echo", "printf"), word, ""
            if c in ";|&)": arg = False
        elif cmd: word += c
        i += 1
    return "".join(o)


def in_scope(p, root):
    """仓库里所有的脚本：.sh、.py、.js，没后缀但第一行是 #! …sh 的，和 .md（只查代码块）。"""
    if set(p.relative_to(root).parts) & SKIP or p.name in (ALLOW, Path(__file__).name): return False
    if p.suffix in (".sh", ".py", ".js", ".mjs", ".md"): return True
    if p.suffix: return False
    try: head = p.open("rb").readline(200).decode("latin-1")
    except OSError: return False
    return head.startswith("#!") and bool(re.search(r"\b(ba|da|z|k|a)?sh\b", head))


def fingerprint(code): return hashlib.sha1(code.strip().encode("utf-8")).hexdigest()[:8]


def comment_at(l):
    """行尾注释从哪一格开始（# 的位置）：引号里的 # 不算，要跟在行首、空格、; | & ( 后面才算；没有注释返回 None。"""
    q, i = None, 0
    while i < len(l):
        c = l[i]
        if c == "\\": i += 2; continue
        if q:
            if c == q: q = None
        elif c in "\"'": q = c
        elif c == "#" and (i == 0 or l[i - 1] in " \t;|&("): return i
        i += 1
    return None


HEREDOC = re.compile(r"(?<!<)<<(?!<)(-?)\s*['\"]?([A-Za-z_][A-Za-z0-9_]*)")   # here-doc 的开头：<<TAG、<<-TAG、<<'TAG'（标签本身在引号里也一样认）；<<< 是 here-string，不算
SHIM = re.compile(r'(^|;\s*)command -v timeout\s*>\s*/dev/null\s+2>&1\s*\|\|\s*(export\s+)?PATH="[^"]*/compat:\$PATH"')   # 认的只有这一种固定写法（export 写在前面、或者后面另起一句 export PATH 都行）

def shimmed(text, path=None):
    """这份 shell 脚本有没有在代码里用固定写法把 scripts/compat 放进 PATH（timeout 有兜底）：
    command -v timeout >/dev/null 2>&1 || [export ]PATH="…/compat:$PATH"，写在代码行开头（前面只许有别的语句加分号）。
    只认 shell 脚本（.sh，或没后缀、首行是 sh/bash）；python、js、markdown 这些一律不认——它们的注释、字符串规矩各不相同，按字串认总有漏网的。
    注释里写的不算：整行 # 起头的是注释，行尾 # 起的也是。"""
    if path is not None:
        first = text.split("\n", 1)[0]
        if not (path.suffix == ".sh" or (path.suffix == "" and first.startswith("#!") and re.search(r"\b(ba)?sh\b", first))): return False
    tag, dash = None, False   # here-doc 正文（<<TAG 到 TAG 那一行）是要交给别处的文字，不是这份脚本在跑，里面写的不算
    for l in text.split("\n"):
        if tag is not None:
            if (l.lstrip("\t") if dash else l) == tag: tag = None   # 结束行照 bash 的规矩：<<TAG 要整行正好是 TAG，<<-TAG 只许前面有制表符（空格不行）
            continue
        if l.lstrip().startswith("#"): continue
        at = comment_at(l); code = l if at is None else l[:at]
        hd = HEREDOC.search(code)   # 不先抹字符串：<<'TAG' 的标签本身带引号，抹了就认不出
        if hd: dash, tag = hd.group(1) == "-", hd.group(2)
        # 守卫得在引号外：引号里的（echo "…; command -v timeout …"）是一句话，不是在跑。抹掉纯字符串后 command -v timeout 还在原位才算
        m = SHIM.search(code.strip())
        if m and "command -v timeout" in blank(code.strip())[m.start():m.end()]: return True
    return False

CASES = [   # 登记表的用例（负向核对用）：这样写的一行要报这一条规则，而且只报这一条；规则写 None 的是说了没跑的，一条都不报
    ("bash4-syn", "  a) echo 一 ;;&"), ("bash4-syn", "  ;&"), ("bash4-syn", "  a) echo 一;;&"), ("bash4-syn", "  b) echo 二;&"), ("bash43-nameref", "typeset -n 名=别的"), ("bash43-nameref", "declare -n 名=别的"),
    ("touch-d", "touch --date 明天 文件"), ("touch-d", "touch -d 明天 文件"),
    ("sed-i", "sed --in-place 's/甲/乙/' 文件"), ("sed-i", "sed -i'' -e 's/甲/乙/' 文件"), ("sed-i", "sed -e 's/甲/乙/' --in-place 文件"), ("sed-i", "sed --in-place=.bak 's/甲/乙/' 文件"),
    ("sed-alt", "sed -n 's/^\\(P[0-9]\\|M[0-9]\\).*/x/p' 文件"), ("sed-alt", "x=$(sed 's/a\\|b//' 文件)"), (None, "sed -E 's/(a|b)//' 文件"), (None, "sed 's|a\\|b|c|' 文件"), (None, "echo 甲 | sed 's/a/b/' | grep 'x\\|y'"),
    ("sed-inline-iac", "sed '/pat/i\\inserted'"), ("sed-inline-iac", 'sed "1a\\added"'), ("sed-inline-iac", "sed -e '2c\\changed'"), ("sed-inline-iac", "sed '1,3i\\line'"),
    ("sed-inline-iac", "sed -e '1i\\foo' -e '2a\\bar' f"),
    ("sed-inline-iac", "sed -n '/x/i\\y' f"), ("sed-inline-iac", "sed -E '1a\\text' f"), ("sed-inline-iac", "sed -i.bak '1i\\text' f"), ("sed-inline-iac", "sed -ne '2c\\text' f"),
    ("sed-inline-iac", "sed '/a/,/b/i\\text' f"), ("sed-inline-iac", "sed --expression='/a/,/b/i\\text' f"), ("sed-inline-iac", "sed '/x/!a\\text' f"),
    ("sed-inline-iac", 'sh -c "sed \'/x/i\\y\' f"'), ("sed-inline-iac", 'eval "sed \'/x/i\\y\' f"'), ("sed-inline-iac", "x=$(sed '/x/i\\y' f)"),
    ("sed-inline-iac", "sed '1i text' f"), ("sed-inline-iac", "sed '1a some text' f"), ("sed-inline-iac", "sed '1i\\ text' f"),
    ("sed-inline-iac", "sed '/pat/c replacement' f"), ("sed-inline-iac", "sudo sed '1i text' f"), ("sed-inline-iac", "sudo -n sed '1i foo' f"),
    ("sed-inline-iac", "sudo -u root sed '1i foo' f"), ("sed-inline-iac", "find . -exec sed '1i text' {} \\;"),
    ("sed-inline-iac", "sed '1atext' f"), ("sed-inline-iac", "sed '1itext' f"), ("sed-inline-iac", "sed '1ctext' f"),
    ("sed-inline-iac", "sed '/pat/atext' f"), ("sed-inline-iac", "sed '1,3ctext' f"), ("sed-inline-iac", "sed '$itext' f"),
    ("sed-inline-iac", "git ls-files \"*.sh\" | xargs sed -e \"1i\\#!/usr/bin/env bash\""), ("sed-inline-iac", 'grep -l foo f | xargs sed "1a text"'),
    ("sed-inline-iac", "xargs -0 -n 1 sed -e '1i\\x' f"), ("sed-inline-iac", "xargs -I{} sed '1a text' {}"),
    ("sed-inline-iac", "git ls-files '*.sh' | xargs sed -i.bak '1i\\#!/usr/bin/env bash'"),
    (None, "sed 's/pat/new\\npat/'"), (None, "sed 's|a/i\\b|c|'"), (None, 'echo "sed \'/x/i\\y\'"'), (None, "sed 's/x/ date -d 明天 /' f"), (None, "sed -e 's/x/ sed -i s/a/b/ /' f"),
    (None, "sed '1p' f"), (None, "sed '1d' f"), (None, "sed '1q' f"), (None, "sed '1n' f"), (None, "sed '1h' f"), (None, "sed '1g' f"),
    (None, "sed ':a' f"), (None, "sed 'ba' f"), (None, "sed 'ta' f"), (None, "sed '1s/a/b/' f"), (None, "sed '1y/a/b/' f"),
    (None, "sed '3r file;i stuff' f"), (None, "sed '3w file;i stuff' f"), (None, "sed '3R file;i stuff' f"), (None, "sed '3W file;i stuff' f"),
    (None, "xargs sed 's/a/b/' f"), (None, "xargs -0 -n 1 sed 's/a/b/' f"),
    (None, "grep -n -e 'xargs -r' f"), (None, "grep -e 'sed -i ' f"),
    (None, "sed '/x/i" + "\\" + "\ntext' 文件"),
    (None, 'sed "/a/i' + "\\\\" + '\ntext" f'),
    (None, "sed -e '/x/i\\' -e 'text' f"),
    (None, "sed -E -e '/x/a\\' -e 'text' f"),
    (None, "sed --expression='/x/c\\' --expression='text' f"),
    (None, "sed -e '/x/i\\' -e 'line1\\' -e 'line2' f"),
    (None, 'echo "改成 date -d @纪秒 || date -r 纪秒"'), (None, "echo 'BSD 的 xargs -r 会报错'"), (None, 'printf "%s\\n" "用 stat -c %Y 取，sed -i s/甲/乙/ 改"'),
    (None, "echo 用 sed -i 改，或 touch -d 明天"), (None, 'die "旧 macOS 没有 readlink -f 和 grep -P"'), (None, "echo \"it's\"; cat 文件"),
    ("heredoc-cmdsub", "x=$(cat <<EOS"), ("heredoc-cmdsub", "  swap=$( cat <<'EOSS'"), (None, "IFS= read -r -d '' x <<EOS || :"),
    ("awk-cjk-eq", "awk -F'\\t' '$1==\"结束\"{print}' 文件"), ("awk-cjk-eq", "n=$(awk -F'\\t' -v k=\"$k\" '$3==k && $6!=\"环境失败\"{c++}END{print c}' 文件)"), (None, "LC_ALL=C awk -F'\\t' '$1==\"结束\"' 文件"), (None, "awk '$1==\"end\"{print}' 文件"),
    ("sed-i", "sh -c 'sed -i s/甲/乙/ 文件'"), ("sed-i", 'eval "sed -i s/甲/乙/ 文件"'), ("date-d", 'echo "现在：$(date -d @0)"'), ("xargs-r", "echo 删 | xargs -r rm"),
    ("ok-cmdsub-status", 'ok "量数：都抓到 $(cat "$T/um/sum.390" | head -c 600)" $?'), ("ok-cmdsub-status", 'die "没抓到：$(grep -c 没有 文件)" $?'),
    (None, 'r=$?; ok "量数：都抓到 $(cat "$T/um/sum.390" | head -c 600)" $r'), (None, 'has "$(cat "$T/um/fake.out")" "误报 0"; ok "量数：假页面 $n" $?'),
    ("case-cmdsub", 'cat <(case "$a" in 甲) echo x;; esac)'),
    (None, "rm -f old # don't keep stale files"), ("sed-inline-iac", "sed '1i foo' f"),
    (None, "cat <<'EOF'"), (None, "Usage: don't run as root"), (None, "EOF"), ("sed-inline-iac", "sed '1i foo' f"),
]
PYCASES = [   # .py 的用例，同 CASES：python 里当参数名、变量名、字典的键名用的 timeout 不报；嵌在字符串里、要在 shell 里跑的 timeout 命令照报：
    # 带引号的 timeout 单独成一个元素的（"timeout", "5"）、字符串只装了个 timeout 再往下拼的（"timeout " + 秒数）、不加引号写在多行字符串里的一行（最后一个）
    (None, "if timeout is None:"), (None, "rc = run(cmd, timeout=3)"), (None, "f(timeout, x)"), (None, "if timeout in (1, 2):"),
    (None, "def f(timeout):"), (None, "print(self.timeout)"), (None, 'x = {"timeout": 3}'),
    ("timeout", 'subprocess.run("timeout 5 ssh " + 目标, shell=True)'), ("timeout", 'script = "ssh 目标; timeout 5 uname"'),
    ("timeout", 'subprocess.run(["timeout", "5", "ssh", "主机"])'), ("timeout", "subprocess.run(['timeout', '5', 'uname'])"), ("timeout", 'subprocess.run(["ssh", 主机, "timeout", "5", "uname"])'),
    ("timeout", 'cmd = "timeout " + str(秒) + " ssh 主机"'), ("timeout", "timeout 5 ssh 目标"),
    ("timeout", 'cmd = "timeout %s ssh 主机" % 秒'), ("timeout", 'cmd = "timeout %(s)s ssh" % d'), ("timeout", 'cmd = "timeout {} ssh".format(秒)'), ("timeout", "cmd = f'timeout {秒} ssh 主机'"),
]


OPENSUB, QUOTED = re.compile(r"[<$]\("), re.compile(r"'[^']*'|\"(?:\\.|[^\"\\])*\"")
BARECASE = re.compile(r"\bcase\s.*?\sin\s+(?!\()[^\s()][^()]*\)")
CASEOPEN = re.compile(r"\bcase\s+.*\bin\s*(?:;|$)")   # case 写完整、分支另起一行：下一行第一个分支没写左括号也算
BRANCH = re.compile(r"^\s*(?!\()[^()]*\)")   # 下一行不以 ( 开头、又带一个 )：第一个分支没写左括号（模式里的空格、引号不算数，引号在上面已抹成 q）


def unclosed(s):
    """这一行里第一个到行尾还没关上的 $( 或 <(：(它后面那段, 还差几个右括号)；都关上了是 ("", 0)。"""
    for m in OPENSUB.finditer(s):
        depth = 0
        for ch in s[m.end() - 1:]:
            depth += (ch == "(") - (ch == ")")
            if depth == 0: break
        if depth > 0: return s[m.end():], depth
    return "", 0


def opensub_case(lines):
    """$( 或 <( 在这一行开了没关（后面跟着半截命令的也算，如 x=$(case "$a" in）、下面几行里的 case 分支没写左括号：case-cmdsub 按一行认，跨行的看不见。bash 3.2 整份脚本报语法错（2026-12-15 出过：fac 在 macOS 上一启动就退）。
    行尾注释和 here-doc 正文是文字，里面的括号不算；case 的 in 写在行尾时，看下一行第一个分支。"""
    depth, tag, dash, caseopen = 0, None, False, False
    for i, l in lines:
        if tag is not None:
            if (l.lstrip("\t") if dash else l) == tag: tag = None
            continue
        at = comment_at(l); code = l if at is None else l[:at]
        s = QUOTED.sub(lambda m: "q" * len(m.group(0)), code)
        for hd in HEREDOC.finditer(code):
            if s[hd.start():hd.start() + 2] == "<<": dash, tag = hd.group(1) == "-", hd.group(2); break
        if depth > 0:
            if caseopen and s.strip():
                if re.match(r"\s*(?:\(|esac\b)", s): caseopen = False
                elif BRANCH.match(s): yield i, l; depth, caseopen = 0, False; continue
                else: caseopen = False
            if BARECASE.search(s): yield i, l; depth, caseopen = 0, False; continue
            if CASEOPEN.search(s): caseopen = True
            depth += s.count("(") - s.count(")")
            if depth <= 0: caseopen = False
        if depth <= 0:
            rest, depth = unclosed(s)
            caseopen = bool(depth and CASEOPEN.search(rest))


def _scan_line_parens(line, depth):
    """正文行引号外扫括号：返回 (有没有未配对的 ), 扫完后的括号深度)。单行内配对的不算，跨行继续数。"""
    quote, hit, i, n = None, False, 0, len(line)
    while i < n:
        c = line[i]
        if quote:
            if quote == '"' and c == "\\" and i + 1 < n:
                i += 2
                continue
            if c == quote:
                quote = None
            i += 1
            continue
        if c in "'\"`":
            quote = c
            i += 1
            continue
        if c == "(":
            depth += 1
        elif c == ")":
            if depth <= 0:
                hit = True
            else:
                depth -= 1
        i += 1
    return hit, depth


def _paren_depth_step(code, st):
    """跨行跟踪未闭合的命令替换/进程替换状态（含 $(( 算术展开）。st = (深度, 引号, 帧栈, 注释起点, here-doc)：
    深度<=0 时找新的 $( / <(，已经开着就逐个认 ( 和 )。code 是原始行（行尾注释自己认，比扁平引号的 comment_at 准：
    $( 里头的引号状态重开，扁平跟踪跨命令替换边界会错位把行截错）：单引号里的括号是字面不算；
    双引号里的字面括号也不算，但双引号里的 $( 照样开一层（o="$(python3 - <<'PY' …)" 这种写法，PR #211 就是这种），
    这层里头引号状态重开、关上恢复外层。引号和帧栈跨行带着走：$( 可以开了好几行才关（o="$(rsh "…多行…" 2>/dev/null)"）。
    深度回到 0 时调用方把状态清掉重来——命令替换外面的引号不影响括号计数。最后一项是这一行第一个引号外 here-doc
    开头（-、标签、遇到它时的命令替换深度）；普通 here-doc 也要认出来，好把正文当文字跳过。"""
    depth, q, frames = st[0], st[1], st[2]
    frames = list(frames)
    i, n = 0, len(code)
    cut = n   # 行尾注释的起点（引号外的 #，跟在行首、空格、; | & ( 后面才算）：扫到这里为止
    hd = None
    while i < n:
        c = code[i]
        if q == "'":
            if c == "'": q = None
            i += 1; continue
        if c == "\\":
            i += 2; continue
        if q is None and c == "'":
            q = "'"; i += 1; continue
        if c == '"':
            q = None if q == '"' else '"'; i += 1; continue
        if q is None and c == "#" and (i == 0 or code[i - 1] in " \t;|&("):
            cut = i; break
        if c in "$<" and i + 1 < n and code[i + 1] == "(":
            depth += 1; frames.append((depth, q)); q = None; i += 2; continue
        if q is not None:
            i += 1; continue
        if c == "<" and i + 1 < n and code[i + 1] == "<" and (i == 0 or code[i - 1] != "<") and (i + 2 >= n or code[i + 2] != "<"):
            m = HEREDOC.match(code, i)
            if m and hd is None:
                hd = (m.group(1), m.group(2), depth)
                i = m.end(); continue
        if c == "(":
            if depth > 0: depth += 1
        elif c == ")" and depth > 0:
            depth -= 1
            while frames and frames[-1][0] > depth:
                q = frames.pop()[1]
        i += 1
    return (depth, q, frames, cut, hd)


def heredoc_cmdsub_scan(lines):
    """跨行跟踪上下文：$( 可以开在上一行、下一行才写 <<TAG，也照常进入 here-doc 扫描。产出 (行号, 行, 规则)：
    正文行引号外出现未配对的 ASCII ) 报 heredoc-cmdsub-rparen（行号记正文那一行）；
    正文行里出现 \\' 或 ${{ 报 heredoc-cmdsub-quote，整段正文里的单引号总数是奇数（未配对）也报（行号记结束标签那一行）。
    不在命令替换里的 here-doc 正文是交给别处的文字，整段跳过——否则 shell 的 Python 夹具里写的反例样本会被当成本脚本代码误报。"""
    tag, dash, relevant = None, False, False
    st = (0, None, [], 0, None)   # here-doc 正文外，$( / $(( 的跨行状态（深度、引号、帧栈、注释起点、here-doc 开头）
    saved = None                  # 进入 here-doc 前的状态，正文结束后续上
    body_depth = 0                # here-doc 正文自己的括号计数（正文里配对的不算）
    qbody = []                    # 命令替换内 here-doc 的正文累计，结束标签那一行数单引号总数
    for i, l in lines:
        if tag is not None:
            if (l.lstrip("\t") if dash else l) == tag:
                if relevant and "\n".join(qbody).count("'") % 2:
                    yield i, l, "heredoc-cmdsub-quote"
                tag, st, saved, body_depth, qbody, relevant = None, saved or (0, None, [], 0, None), None, 0, [], False
                continue
            if relevant:
                hit, body_depth = _scan_line_parens(l, body_depth)
                if hit:
                    yield i, l, "heredoc-cmdsub-rparen"
                if "\\'" in l or "${{" in l:
                    yield i, l, "heredoc-cmdsub-quote"
                qbody.append(l)
            continue
        st = _paren_depth_step(l, st)
        hd = st[4]
        if hd:
            saved = st
            dash, tag, relevant = hd[0] == "-", hd[1], hd[2] > 0
            st, body_depth, qbody = (0, None, [], 0, None), 0, []
            continue
        if st[0] <= 0:
            st = (0, None, [], 0, None)
            continue


def heredoc_cmdsub_rparen(lines):
    """只取未配对右括号那部分（保持原接口；完整扫描见 heredoc_cmdsub_scan）。"""
    for i, l, rid in heredoc_cmdsub_scan(lines):
        if rid == "heredoc-cmdsub-rparen":
            yield i, l


def _sed_addr(sc, i, second=False):
    """sed 脚本里跳过一个地址（行号、$、/regex/、\\c...c，第二地址还认 +N/~N），返回新下标。"""
    n = len(sc)
    if i >= n: return i
    c = sc[i]
    if c == "$": return i + 1
    if "0" <= c <= "9":
        while i < n and "0" <= sc[i] <= "9": i += 1
        if i < n and sc[i] == "~" and i + 1 < n and "0" <= sc[i + 1] <= "9":
            i += 1
            while i < n and "0" <= sc[i] <= "9": i += 1
        return i
    if second and c in "+~" and i + 1 < n and "0" <= sc[i + 1] <= "9":
        i += 1
        while i < n and "0" <= sc[i] <= "9": i += 1
        return i
    if c == "/":
        i += 1
        while i < n:
            if sc[i] == "\\" and i + 1 < n: i += 2; continue
            if sc[i] == "/": return i + 1
            i += 1
        return i
    if c == "\\" and i + 1 < n and sc[i + 1] not in " \t\n":
        d = sc[i + 1]; i += 2
        while i < n:
            if sc[i] == "\\" and i + 1 < n: i += 2; continue
            if sc[i] == d: return i + 1
            i += 1
        return i
    return i


def _sed_script_inline_iac(sc):
    """一个 sed 脚本参数里有没有 GNU 专属单行 i/a/c 写法：跳过 s/y 替换命令；地址后 i/a/c 后跟
    反斜杠紧接非空白、反斜杠+水平空白+非空正文、或水平空白+非空正文都报；反斜杠后是真实换行
    （BSD 跨行写法）不算，并跳过正文行，免得正文里以 i/a/c 开头的字被当成命令。"""
    i, n = 0, len(sc)
    while i < n:
        c = sc[i]
        if c in " \t;\n": i += 1; continue
        if c == "#":
            while i < n and sc[i] != "\n": i += 1
            continue
        j, has_addr = i, False
        if j < n and (sc[j] in "$/" or "0" <= sc[j] <= "9" or sc[j] == "\\"):
            j = _sed_addr(sc, j, False)
            if j > i:
                has_addr = True
                k = j
                while k < n and sc[k] in " \t": k += 1
                if k < n and sc[k] == ",":
                    k += 1
                    while k < n and sc[k] in " \t": k += 1
                    k = _sed_addr(sc, k, True)
                    while k < n and sc[k] in " \t": k += 1
                if k < n and sc[k] == "!":
                    k += 1
                    while k < n and sc[k] in " \t": k += 1
                i = k
                if i >= n: break
                c = sc[i]
        if c in "iac":
            nxt = sc[i + 1] if i + 1 < n else ""
            if nxt == "\\" and i + 2 < n:
                w = sc[i + 2]
                if w in "\r\n":   # BSD 跨行写法：跳过正文行（正文行尾有反斜杠就接着算正文）
                    k = i + 3
                    if w == "\r" and k < n and sc[k] == "\n": k += 1
                    while k < n:
                        j = sc.find("\n", k)
                        if j < 0: k = n; break
                        bs, t = 0, j - 1
                        while t >= k and sc[t] == "\\": bs += 1; t -= 1
                        k = j + 1
                        if bs % 2 == 0: break
                    i = k
                    continue
                if w not in " \t":
                    return True
                k = i + 3
                while k < n and sc[k] in " \t": k += 1
                if k < n and sc[k] not in ";\n\r": return True
            elif nxt in " \t":
                k = i + 1
                while k < n and sc[k] in " \t": k += 1
                if k < n and sc[k] not in ";\n\r": return True
            elif has_addr and nxt not in ("", ";", "\n", "\r"):
                return True   # 地址后粘连写法：1atext / 1i!x / 1c替换；只在明确地址后认，s/y、:a、ba/ta 和 p/d/q 等单字母命令不算
            i += 1
            while i < n and sc[i] not in ";\n": i += 1   # i/a/c 后面的正文不是下一条命令
        elif c in "sy":
            j = i + 1
            while j < n and sc[j] in " \t": j += 1
            if j >= n or sc[j] in "\r\n": i = j + 1; continue
            d = sc[j]; j += 1
            for _ in range(2):
                while j < n:
                    if sc[j] == "\\" and j + 1 < n: j += 2; continue
                    if sc[j] == d: j += 1; break
                    j += 1
            while j < n and sc[j] not in ";\n": j += 1
            i = j
        elif c in "rRwW":
            i += 1
            while i < n and sc[i] != "\n": i += 1   # r/R/w/W 的文件名读到行尾，分号不是下一条命令（sed '3r file;i stuff'）
        elif c in ":bTte#":
            i += 1
            while i < n and sc[i] not in ";\n": i += 1
        else:
            i += 1
    return False


def _sed_scripts(args):
    """从 sed 的参数里挑出脚本参数：跳过 -n/-E/-r/-u/-z、合写短选项、-i.bak/-i ''、-e、--expression= 等。
    按 POSIX/BSD/GNU sed 语义把多个 -e / --expression= 按出现顺序用换行拼成单份脚本。"""
    out, explicit, i = [], False, 0
    while i < len(args):
        a = args[i]
        if not a: i += 1; continue
        if a == "--":
            if not explicit and i + 1 < len(args): out.append(args[i + 1])
            break
        if a.startswith("--"):
            name, eq, val = a.partition("=")
            if name == "--expression":
                if eq: out.append(val)
                elif i + 1 < len(args): i += 1; out.append(args[i])
                explicit = True
            elif name == "--file":
                if not eq and i + 1 < len(args): i += 1
                explicit = True
            elif name in ("--line-length",) and not eq and i + 1 < len(args): i += 1
            i += 1; continue
        if a.startswith("-") and a != "-":
            rest, j = a[1:], 0
            while j < len(rest):
                ch = rest[j]
                if ch == "e":
                    explicit = True
                    if j + 1 < len(rest): out.append(rest[j + 1:])
                    elif i + 1 < len(args): i += 1; out.append(args[i])
                    break
                if ch == "f":
                    explicit = True
                    if j + 1 == len(rest) and i + 1 < len(args): i += 1
                    break
                if ch == "i": break
                j += 1
            i += 1; continue
        if not explicit:
            out.append(a); explicit = True
        i += 1
    return ["\n".join(out)] if out else []


def _cmdsub_end(s, i):
    """从 $( 的下标起找配对的 )，返回 ) 后一格；引号里的括号不算。"""
    depth, j, n, q = 1, i + 2, len(s), None
    while j < n:
        c = s[j]
        if q:
            if q == '"' and c == "\\" and j + 1 < n: j += 2; continue
            if c == q: q = None
            j += 1; continue
        if c == "\\" and j + 1 < n: j += 2; continue
        if c in "'\"": q = c; j += 1; continue
        if c == "(": depth += 1
        elif c == ")":
            depth -= 1
            if depth == 0: return j + 1
        j += 1
    return n


def _sed_code_has(s):
    """在原始行（去掉注释后）里找真在跑的 sed：普通引号串不算，sh -c/eval 和 $(...) 里的递归照查。"""
    i, n, tokens, cur, has, found = 0, len(s), [], [], False, False
    def flush():
        nonlocal cur, has
        if has: tokens.append("".join(cur))
        cur, has = [], False
    def skip_xargs(toks, k):
        """跳过 xargs 和它的选项（含带参数的短/长选项），返回命令词的下标。"""
        while k < len(toks):
            t = toks[k]
            if t == "--": return k + 1
            if not t.startswith("-") or t == "-": return k
            if t.startswith("--"):
                name, eq, _ = t.partition("=")
                k += 1
                if not eq and name in ("--arg-file", "--delimiter", "--eof", "--max-lines", "--max-args", "--max-procs", "--max-chars", "--replace", "--process-slot-var"):
                    if k < len(toks): k += 1
                continue
            rest, j = t[1:], 0
            k += 1
            while j < len(rest):
                ch = rest[j]
                if ch in "adEILnPs":
                    if j + 1 == len(rest) and k < len(toks): k += 1
                    break
                if ch in "eil": break   # 可选参数：只认粘连在选项上的值
                j += 1
        return k
    def skip_sudo(toks, k):
        """跳过 sudo 和它的常见选项（-n/-E/-H/-k/-K/-b/-v 及带参数的 -u/-g/-C/-p 等），返回命令词的下标。"""
        while k < len(toks):
            t = toks[k]
            if t == "--": return k + 1
            if not t.startswith("-") or t == "-": return k
            if t.startswith("--"):
                name, eq, _ = t.partition("=")
                k += 1
                if not eq and name in ("--user", "--group", "--close-from", "--prompt", "--chdir", "--role", "--type", "--other-user", "--host"):
                    if k < len(toks): k += 1
                continue
            rest, j = t[1:], 0
            k += 1
            while j < len(rest):
                ch = rest[j]
                if ch in "ugCp":
                    if j + 1 == len(rest) and k < len(toks): k += 1
                    break
                j += 1
        return k
    def run(toks):
        k = 0
        while k < len(toks):
            t = toks[k]
            if t == "sudo":
                k = skip_sudo(toks, k + 1); continue
            if t in ("if", "then", "elif", "else", "do", "while", "until", "!", "time", "command", "builtin", "env") or re.match(r"^[A-Za-z_][A-Za-z0-9_]*=", t):
                k += 1; continue
            if t.rsplit("/", 1)[-1] == "xargs":
                k = skip_xargs(toks, k + 1); continue
            if t[:1] in "<>" or re.match(r"^\d+[<>]", t): k += 1; continue
            break
        if k >= len(toks): return False
        name = toks[k].rsplit("/", 1)[-1]
        if name == "find":
            return any(run(toks[j + 1:]) for j, t in enumerate(toks) if t in ("-exec", "-execdir"))
        if name == "sed":
            return any(_sed_script_inline_iac(x) for x in _sed_scripts(toks[k + 1:]))
        if name in ("sh", "bash", "zsh", "dash", "ksh", "ash"):
            for j in range(k + 1, len(toks)):
                t = toks[j]
                if t == "-c" or (t.startswith("-") and not t.startswith("--") and "c" in t[1:]):
                    return j + 1 < len(toks) and _sed_code_has(toks[j + 1])
            return False
        if name == "eval":
            return _sed_code_has(" ".join(toks[k + 1:]))
        return False
    def sub(a, b):
        nonlocal found
        if _sed_code_has(s[a:b]): found = True
    while i < n and not found:
        c = s[i]
        if c == "\\" and i + 1 < n:
            cur.append(s[i + 1]); has = True; i += 2; continue
        if c == "'":
            j = s.find("'", i + 1); j = n if j < 0 else j
            cur.append(s[i + 1:j]); has = True; i = j + 1; continue
        if c == '"':
            i += 1
            while i < n and s[i] != '"' and not found:
                if s[i] == "\\" and i + 1 < n:
                    nx = s[i + 1]
                    cur.append(nx if nx in '$`"\\\n' else "\\" + nx)
                    i += 2; continue
                if s[i] == "$" and i + 1 < n and s[i + 1] == "(":
                    j = _cmdsub_end(s, i); sub(i + 2, j - 1 if s[j - 1:j] == ")" else j)
                    cur.append(s[i:j]); has = True; i = j; continue
                if s[i] == "`":
                    j = s.find("`", i + 1); j = n if j < 0 else j; sub(i + 1, j)
                    cur.append(s[i:j + 1]); has = True; i = j + 1; continue
                cur.append(s[i]); has = True; i += 1
            if not found and i < n and s[i] == '"': i += 1
            continue
        if c == "`":
            j = s.find("`", i + 1); j = n if j < 0 else j; sub(i + 1, j)
            cur.append(s[i:j + 1]); has = True; i = j + 1; continue
        if c == "$" and i + 1 < n and s[i + 1] == "(":
            j = _cmdsub_end(s, i); sub(i + 2, j - 1 if s[j - 1:j] == ")" else j)
            cur.append(s[i:j]); has = True; i = j; continue
        if c in " \t\r\n":
            flush(); i += 1; continue
        if c in ";|&(){}":
            if c == "&" and (i > 0 and s[i - 1] == ">" or i + 1 < n and s[i + 1] == ">"):
                cur.append(c); has = True; i += 1; continue
            flush()
            if run(tokens): found = True; break
            tokens = []; i += 1; continue
        if c in "<>":
            flush(); i += 1; continue
        cur.append(c); has = True; i += 1
    if not found:
        flush()
        if run(tokens): found = True
    return found


def sed_inline_iac(l):
    """独立扫一行：整行注释不要，行尾注释剥掉，echo/printf 的纯字符串参数不算，真命令（含 sh -c、eval、$(...)）照查。"""
    at = comment_at(l)
    return _sed_code_has(l if at is None else l[:at])


def _walk_files(root):
    found = []
    for dp, dirs, fns in os.walk(root):
        dirs[:] = [d for d in dirs if d not in SKIP]
        for fn in fns:
            found.append(Path(dp) / fn)
    return sorted(found)


def scan(root, only=None):
    """所有命中：(相对路径, 行号, 规则编号, 那一行的内容)。"""
    out, seen = [], set()
    for p in _walk_files(root):
        if not p.is_file() or p.resolve() in seen or not in_scope(p, root): continue
        seen.add(p.resolve()); rel = p.relative_to(root).as_posix()
        if only and rel not in only: continue
        try: shim = shimmed(p.read_text(encoding="utf-8"), p)   # 自己先把 scripts/compat 放进 PATH 的脚本，timeout 有兜底；写在注释里的不算
        except (OSError, UnicodeDecodeError): shim = False
        py = p.suffix == ".py"
        for i, l in lines_of(p):
            s = PROBE.sub(lambda m: m.group(1) + " " * len(m.group(2)), l); b = blank(s)   # command -v xxx 是在探有没有这个命令，抹掉；再抹纯字符串
            t = PYARG.sub(lambda m: m.group(1) + " " * (len(m.group(0)) - len(m.group(1))), s) if py else s   # python 里当变量名用的抹掉
            out += [(rel, i, rid, l) for rid, rx, _, _ in RULES if (rx.search(b if rid in PLAIN else t if rid == "timeout" else s) or (py and rid == "timeout" and PYCMD.search(t)))
                    and not (rid == "timeout" and shim)]   # .py 里写成列表元素、只装了个 timeout 的字符串，命令规则认不上，PYCMD 补上
        if not py and p.suffix != ".js": out += [(rel, i, "case-cmdsub", l) for i, l in opensub_case(lines_of(p))]
        if p.suffix in (".md", ".sh", ""):
            out += [(rel, i, rid, l) for i, l, rid in heredoc_cmdsub_scan(lines_of(p))]
        if p.suffix != ".js":
            try: raw = p.read_text(encoding="utf-8")
            except (OSError, UnicodeDecodeError): raw = ""
            if "sed" in raw:   # 快速预过滤：全文没有 sed 就不用再跑第二遍 lines_of(keep_nl=True)
                out += [(rel, i, "sed-inline-iac", l) for i, l in lines_of(p, True) if sed_inline_iac(l)]
    return out


def check(root, only=None, quiet=False, allow=None):
    """返回没过的说明（空就是过），没过时逐条打出来。allow 换一份名单用（负向核对用），不传就是 scripts/portability.allow。
    名单按 文件+规则+指纹 认，行号只是提示：挪了、写错了都不算红，也不用回来改（别的分支在前面加几行，变基以后行号就旧了）。"""
    bad, hits = [], scan(root, only)
    keep = set()   # 允许名单放行的命中下标
    txt = (Path(allow) if allow else HERE / ALLOW).read_text(encoding="utf-8"); ent = txt.split("\n")
    groups = {}   # 同一文件、同一规则、同一指纹的名单条目：(名单的第几行, 提示的行号)
    for n, raw in enumerate(ent, 1):
        if not raw.strip() or raw.startswith("#"): continue
        m = ENT.match(raw)
        if not m: bad.append("%s:%d 写法不对（文件:行:规则:指纹 理由）：%s" % (ALLOW, n, raw)); continue
        path, line, rid, fp = m.group(1), int(m.group(2)), m.group(3), m.group(4)
        if only and path not in only: continue
        groups.setdefault((path, rid, fp), []).append((n, line))
    for (path, rid, fp), es in groups.items():
        live = [k for k, h in enumerate(hits) if h[0] == path and h[2] == rid and fingerprint(h[3]) == fp]
        # 一条只放行一处：条目和命中按行号远近配对，近的先配，配上的放行。行号只是提示，写错了照样一一对上，几条不会挤到同一处。
        # 命中比条目多，配不上的照红（照抄名单内的那一行绕不过去）；条目比命中多，剩下的提醒删
        took = set()
        for _, n, k in sorted((abs(line - hits[k][1]), n, k) for n, line in es for k in live):
            if n not in took and k not in keep: took.add(n); keep.add(k)
        bad += ["名单里的这一行已经不命中了，删掉：%s" % ent[n - 1] for n, _ in es if n not in took]
    for k, (rel, i, rid, l) in enumerate(hits):
        if k in keep: continue
        why, fix = RULE[rid][2:]
        bad.append("%s:%d [%s] %s；改成：%s\n    改不了的，带理由写进 %s：%s:%d:%s:%s 理由" % (rel, i, rid, why, fix, ALLOW, rel, i, rid, fingerprint(l)))
    cap = re.search(r"^# 上限：(\d+)", txt, re.M)
    n_ent = sum(1 for r in ent if r.strip() and not r.startswith("#"))
    if not only:
        if not cap: bad.append("%s 缺“# 上限：N”这一行（只许减靠它硬拦）" % ALLOW)
        elif n_ent > int(cap.group(1)): bad.append("%s 有 %d 条，超过上限 %s：名单只许减，新坑先改代码" % (ALLOW, n_ent, cap.group(1)))
        elif n_ent < int(cap.group(1)) and not quiet: print("%s 只剩 %d 条，把“# 上限：%s”改成 %d" % (ALLOW, n_ent, cap.group(1), n_ent))
    if bad and not quiet: print("\n".join(bad))
    return bad


def selftest(src):
    """负向核对：往一份脚本的副本里插一条 mapfile，应当红，报错里要写是哪条规则、怎么改；不插应当绿。
    过得了再核两样：名单的行号写错了照样过（行号只是提示）；名单一条只放行一处（名单内的那一行照抄一份，副本要红，多出的那处红）。"""
    d = Path(tempfile.mkdtemp(prefix="portability-")); (d / "scripts").mkdir(); cp = d / "scripts" / Path(src).name
    try:
        shutil.copy(src, cp); only = {"scripts/" + cp.name}
        base = check(d, only, quiet=True)
        if base: print("不插就红，负向核对做不了：%s" % base[0]); return 1
        text = cp.read_text(encoding="utf-8"); hit = MF + " -t 行 < 文件\n"; cp.write_text(text + hit, encoding="utf-8")
        bad = check(d, only, quiet=True); want = "%s:%d [%s]" % ("scripts/" + cp.name, text.count("\n") + 1, RULES[0][0])
        if not (len(bad) == 1 and bad[0].startswith(want) and RULES[0][3] in bad[0]):
            print("插了 %s 没红，或者报错里没写正确写法：%s" % (MF, bad)); return 1
        al = d / "a.allow"; head = (HERE / ALLOW).read_text(encoding="utf-8").rstrip("\n"); at = text.count("\n") + 1
        one = "scripts/%s:%%d:%s:%s 负向核对用" % (cp.name, RULES[0][0], fingerprint(hit))   # 真名单加上这一行，%d 处填行号
        for at_hint in (at, at + 7):   # 行号写对了要过；写错了也要过——行号只是提示
            al.write_text(head + "\n" + (one % at_hint) + "\n", encoding="utf-8")
            bad = check(d, only, quiet=True, allow=al)
            if bad: print("名单里写了这一条（行号%s），还红：%s" % ("写对了" if at_hint == at else "写错了，行号只是提示，不该红", bad[0])); return 1
        cp.write_text(text + hit + hit, encoding="utf-8")
        al.write_text(head + "\n" + (one % at) + "\n", encoding="utf-8"); bad = check(d, only, quiet=True, allow=al); want = "%s:%d [%s]" % ("scripts/" + cp.name, at + 1, RULES[0][0])
        if not (len(bad) == 1 and bad[0].startswith(want)):
            print("名单里的一行放行了好几处（照抄名单内的那一行就绕过去了），一条只许放行一处：%s" % bad); return 1
        al.write_text(head + "\n" + (one % (at + 7)) + "\n" + (one % (at + 9)) + "\n", encoding="utf-8")   # 两处、两条，行号都写错：一一对上，不该挤到同一处
        bad = check(d, only, quiet=True, allow=al)
        if bad: print("两处、两条名单，只是行号写错了就红：%s" % bad[0]); return 1
        return mdtest(d) or jointest(d) or ruletest(d) or shimtest(d) or heredortest(d)
    finally: shutil.rmtree(d, ignore_errors=True)


def mdtest(d):
    """负向核对（.md）：代码块关上以后下一段还进得去——第二段 bash 代码块里的要红；不是 shell 的代码块里的不红。"""
    hit = MF + " -t 行 < 文件"; ls = ["# t", "```bash", "echo 第一段", "```", "说明", "```text", hit, "```", "```bash", "echo 第二段", hit, "```"]
    (d / "t.md").write_text("\n".join(ls) + "\n", encoding="utf-8")
    bad = check(d, {"t.md"}, quiet=True); at = ls.index(hit, ls.index(hit) + 1) + 1   # 第二处（第二段 bash 里）的行号
    if len(bad) == 1 and bad[0].startswith("t.md:%d [%s]" % (at, RULES[0][0])): return 0
    print(".md 第二段 bash 代码块里的 %s 没红，或者把不是 shell 的代码块里的报了：%s" % (MF, bad)); return 1


def jointest(d):
    """负向核对：反斜杠续行拼起来查（sed 换行接 -i 要红，行号记第一行）；四个反引号开的 bash 代码块照查。"""
    (d / "j.sh").write_text("#!/usr/bin/env bash\necho 前\nsed \\\n  -i s/甲/乙/ 文件\n", encoding="utf-8")
    (d / "j.md").write_text("# t\n````bash\n" + MF + " -t 行 < 文件\n````\n", encoding="utf-8")
    (d / "o.sh").write_text('#!/usr/bin/env bash\ndone < <(\n  (cd x && ls) | while read -r f; do\n    case "$f" in *甲*) echo "$f";; esac; done)\n', encoding="utf-8")   # 跨行的 <( ) 里，分支没写左括号
    (d / "p.sh").write_text('#!/usr/bin/env bash\ndone < <(\n  case "$f" in (*甲*) echo "$f";; esac)\ncase "$f" in 乙) :;; esac\ncat <(case "$f" in (甲) echo x;; esac)\n', encoding="utf-8")   # 写了左括号的、括号外面的不算
    (d / "n.sh").write_text('#!/usr/bin/env bash\nx=$(\n  case "$a" in\n    甲) echo x;;\n  esac\n)\n', encoding="utf-8")   # case 的 in 在行尾，分支在下一行
    (d / "c.sh").write_text('#!/usr/bin/env bash\nx=$(\n  case "$a" in   # 注释里有一个 )\n    甲) echo x;;\n  esac\n)\n', encoding="utf-8")   # 行尾注释里的括号不计
    (d / "h.sh").write_text('#!/usr/bin/env bash\nx=$(\n  cat <<EOF\n  ) ) )\nEOF\n  case "$a" in\n    甲) echo x;;\n  esac\n)\n', encoding="utf-8")   # here-doc 正文里的括号不计（多出来的 ) 要是把 $( 提前算关上了，下面的 case 就漏）
    (d / "r.sh").write_text('#!/usr/bin/env bash\ncat <(case "$a" in 甲) echo x;; esac)\n', encoding="utf-8")   # 单行的进程替换也认
    (d / "k.sh").write_text('#!/usr/bin/env bash\nx=$(\n  foo   # 行尾注释里落了半个 (\n)\ncase "$a" in 乙) :;; esac\n', encoding="utf-8")   # 注释里的 ( 不算：$( 早就关上了，括号外面的 case 不报
    (d / "s.sh").write_text('#!/usr/bin/env bash\nx=$(\n  case "$f" in\n    "a b") echo x;;\n  esac\n)\n', encoding="utf-8")   # 另起一行的分支，模式里带空格
    (d / "x.sh").write_text('#!/usr/bin/env bash\nx=$(case "$a" in\n  甲) echo x;;\nesac)\n', encoding="utf-8")   # $( 后面直接跟 case，分支另起一行
    (d / "y.sh").write_text('#!/usr/bin/env bash\ncat <(foo | case "$a" in\n  甲) echo x;;\nesac)\ny=$(foo)\ncase "$a" in\n  乙) :;;\nesac\nz=$(case "$a" in\n  (甲) echo x;;\nesac)\n', encoding="utf-8")   # 进程替换同理；同一行关上了的、写了左括号的不报
    got = sorted((rel, i, rid) for rel, i, rid, _ in scan(d, {"x.sh", "y.sh", "j.sh", "j.md", "o.sh", "p.sh", "n.sh", "c.sh", "h.sh", "r.sh", "k.sh", "s.sh"}))
    want = [("c.sh", 4, "case-cmdsub"), ("h.sh", 4, "heredoc-cmdsub-rparen"), ("h.sh", 7, "case-cmdsub"), ("j.md", 3, RULES[0][0]), ("j.sh", 3, "sed-i"), ("n.sh", 4, "case-cmdsub"), ("o.sh", 4, "case-cmdsub"), ("r.sh", 2, "case-cmdsub"), ("s.sh", 4, "case-cmdsub"), ("x.sh", 3, "case-cmdsub"), ("y.sh", 3, "case-cmdsub")]
    if got == want: return 0
    print("续行拼接、四个反引号的代码块、跨行命令替换或进程替换没查对：%s" % got); return 1


def ruletest(d):
    """登记表的用例：CASES 每样写一行，报的是那一条规则、只报那一条；PYCASES 同样，写进 .py。"""
    bad = []
    for name, lang, cases in (("r.sh", "bash", CASES), ("r.py", "python3", PYCASES)):
        ls, starts = ["#!/usr/bin/env " + lang], []
        for _, l in cases:
            starts.append(len(ls) + 1)   # 每个用例第一行的行号（跨行用例也跟着算）
            ls.extend(l.split("\n"))
        (d / name).write_text("\n".join(ls) + "\n", encoding="utf-8")
        got = {}
        for _, i, rid, _ in scan(d, {name}): got[i] = got.get(i, []) + [rid]   # lines_of 把续行记在第一行；按起始行对回用例
        bad += ["要报 %s，报的是 %s：%s" % (rid or "什么都不报", got.get(starts[k], []), l) for k, (rid, l) in enumerate(cases) if got.get(starts[k], []) != ([rid] if rid else [])]
    if not bad: return 0
    print("登记表里有写法没报、报错了规则，或者引号里、echo 后面说了句命令、python 里当参数名、键名用的 timeout 也报了：\n" + "\n".join(bad)); return 1


def shimtest(d):
    """负向核对：补 PATH 兜底只认 shell 脚本代码行里那一种固定写法（command -v timeout >/dev/null 2>&1 || export PATH="…/compat:$PATH"）。
    写在注释里的（整行的、行尾的）、python 里的（哪怕是代码）、js 注释、markdown 正文里的都不算，timeout 照红；只说了句 export PATH=…compat 不带 command -v 守卫的也不算。"""
    hit, shim = "timeout 5 ssh 目标", 'export PATH="$HERE/compat:$PATH"'
    guard = "command -v timeout >/dev/null 2>&1 || " + shim
    for name, ls in (("s.sh", ["#!/usr/bin/env bash", "# " + guard, hit]), ("c.sh", ["#!/usr/bin/env bash", hit + "   # 兜底：" + guard]),
                     ("p.py", ["#!/usr/bin/env python3", "# " + guard, 'run(["timeout", "5", "ssh"])']),
                     ("q.py", ["#!/usr/bin/env python3", "x = 1# " + guard, 'cmd = "timeout 5 ssh"']),
                     ("j.js", ["// " + guard, "run('timeout 5 ssh 目标')"]),
                     ("m.md", ["说明：" + guard, "", "```bash", hit, "```"]),
                     ("b.sh", ["#!/usr/bin/env bash", shim, hit]),
                     ("v.py", ["#!/usr/bin/env python3", "run([", '    "timeout"', '    , "5", "uname"])']),
                     ("t.sh", ["#!/usr/bin/env bash", guard + "   # macOS 没有 timeout", hit]),
                     ("u.sh", ["#!/usr/bin/env bash", "export X=0; " + guard, hit]),
                     ("h.sh", ["#!/usr/bin/env bash", "cat > gen.sh <<'EOS'", guard, "EOS", hit]),
                     ("i.sh", ["#!/usr/bin/env bash", "cat > gen.sh <<'EOS'", "  EOS", guard, "EOS", hit]),
                     ("k.sh", ["#!/usr/bin/env bash", "cat > gen.sh <<-EOS", "\tEOS", guard, hit]),
                     ("e.sh", ["#!/usr/bin/env bash", "echo '说明; " + guard + "'", hit])):
        (d / name).write_text("\n".join(ls) + "\n", encoding="utf-8")
    names = {"s.sh", "c.sh", "p.py", "q.py", "j.js", "m.md", "b.sh", "v.py", "t.sh", "u.sh", "h.sh", "e.sh", "i.sh", "k.sh"}
    got = sorted((rel, i, rid) for rel, i, rid, _ in scan(d, names))
    want = [("b.sh", 3, "timeout"), ("c.sh", 2, "timeout"), ("e.sh", 3, "timeout"), ("h.sh", 5, "timeout"), ("i.sh", 6, "timeout"), ("j.js", 2, "timeout"), ("m.md", 4, "timeout"), ("p.py", 3, "timeout"), ("q.py", 3, "timeout"), ("s.sh", 3, "timeout"), ("v.py", 3, "timeout")]
    if got == want: return 0
    print("补 PATH 兜底认宽了（注释、python、js、markdown 里写的，或者不带 command -v 守卫的，也当成了兜底），或者 shell 代码行里的固定写法反倒不认了：\n要 %s\n得 %s" % (want, got)); return 1


def heredortest(d):
    """负向核对（heredoc-cmdsub-rparen）：$(bash <<'E' ... case 分支 ) ... E) 必红；括号配对/引号里的 ) 放行；
    $( 开在上一行、下一行才写 <<TAG 的跨行写法也要进 here-doc 扫描；$(( 跨行算术不误报；.md 只看 bash 代码块。"""
    (d / "hd_bad.sh").write_text("#!/usr/bin/env bash\nx=$(bash <<'E'\ncase x in a) echo 1;; esac\nE\n)\n", encoding="utf-8")
    (d / "hd_opt.sh").write_text("#!/usr/bin/env bash\nx=$(python3 - <<'PY'\nvalue = 1\n)\nPY\n)\n", encoding="utf-8")
    (d / "hd_good.sh").write_text("#!/usr/bin/env bash\nx=$(python3 - <<'PY'\nprint(1)\nd = {\"a\": (1, 2)}\ns = \") had \"\"\"\nPY\n)\n", encoding="utf-8")
    (d / "hd.md").write_text("# t\n```bash\nx=$(python3 - <<'PY'\necho a)\nPY\n)\n```\n```text\nx=$(python3 - <<'PY'\necho a)\nPY\n)\n```\n", encoding="utf-8")
    (d / "hd_cross_bad.sh").write_text("#!/usr/bin/env bash\nx=$(\n  python3 - <<'PY'\n  value = 1\n)\nPY\n)\n", encoding="utf-8")
    (d / "hd_cross_opt.sh").write_text("#!/usr/bin/env bash\nx=$(\n  python3 - <<'PY'\n  case x in a) echo 1;; esac\nPY\n)\n", encoding="utf-8")
    (d / "hd_cross_good.sh").write_text("#!/usr/bin/env bash\nx=$(\n  python3 - <<'PY'\n  print((1, 2))\n  s = \") had \"\"\"\n  a = (1\n  + 2)\nPY\n)\n", encoding="utf-8")
    (d / "hd_cross_arith.sh").write_text("#!/usr/bin/env bash\ny=$((\n  1 +\n  2\n))\nz=$(( $(echo 3) + 4 ))\n", encoding="utf-8")
    (d / "hd_q_esc.sh").write_text("#!/usr/bin/env bash\no=\"$(python3 - <<'PY'\nsed \\'s/^/  /\\' < in.txt\nPY\n)\"\n", encoding="utf-8")   # PR #211 复现：正文里 \\' 写法
    (d / "hd_q_odd.sh").write_text("#!/usr/bin/env bash\no=\"$(python3 - <<'E'\necho it's broken\nE\n)\"\n", encoding="utf-8")   # 正文单引号没配对
    (d / "hd_q_brace.sh").write_text("#!/usr/bin/env bash\no=\"$(python3 - <<'E'\necho ${{ matrix.x }}\nE\n)\"\n", encoding="utf-8")   # 正文里 ${{
    (d / "hd_q_good.sh").write_text("#!/usr/bin/env bash\no=\"$(python3 - <<'PY'\nprint('paired')\nsed 's/^/  /'\nPY\n)\"\n", encoding="utf-8")   # 配对的单引号放行
    (d / "hd_q_out.sh").write_text("#!/usr/bin/env bash\npython3 - <<'PY' > tmp.txt\nsed \\'s/^/  /\\' < in.txt\nPY\no=\"$(cat tmp.txt)\"\n", encoding="utf-8")   # 改法：here-doc 移出 $( ) 重定向到文件再读回，放行
    names = {"hd_bad.sh", "hd_opt.sh", "hd_good.sh", "hd.md", "hd_cross_bad.sh", "hd_cross_opt.sh", "hd_cross_good.sh", "hd_cross_arith.sh",
             "hd_q_esc.sh", "hd_q_odd.sh", "hd_q_brace.sh", "hd_q_good.sh", "hd_q_out.sh"}
    got = sorted((rel, i, rid) for rel, i, rid, _ in scan(d, names))
    want = [("hd.md", 4, "heredoc-cmdsub-rparen"), ("hd_bad.sh", 3, "heredoc-cmdsub-rparen"),
            ("hd_cross_bad.sh", 5, "heredoc-cmdsub-rparen"), ("hd_cross_opt.sh", 4, "heredoc-cmdsub-rparen"),
            ("hd_opt.sh", 4, "heredoc-cmdsub-rparen"), ("hd_q_brace.sh", 3, "heredoc-cmdsub-quote"),
            ("hd_q_esc.sh", 3, "heredoc-cmdsub-quote"), ("hd_q_odd.sh", 4, "heredoc-cmdsub-quote")]
    if got == want: return 0
    print("heredoc-cmdsub-rparen / heredoc-cmdsub-quote 正反核对没查对：要 %s，得 %s" % (want, got)); return 1


def main(argv):
    root, only, src = HERE.parent, set(), None
    while argv:
        a = argv.pop(0)
        if a == "--list":
            for rid, _, why, fix in RULES: print("%-13s %s；改成：%s" % (rid, why, fix))
            return 0
        if a == "--only" and argv: only.add(argv.pop(0))
        elif a == "--selftest" and argv: src = argv.pop(0)
        elif a.startswith("-"): print("不认识的参数，或者后面少了东西：%s" % a); return 2
        else: root = Path(a).resolve()
    if src: return selftest(src)
    if not root.is_dir(): print("不是目录：%s" % root); return 2
    return 1 if check(root, only or None) else 0


if __name__ == "__main__": sys.exit(main(sys.argv[1:]))
