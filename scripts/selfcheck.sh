#!/usr/bin/env bash
# 工厂 skill 自检：先查文字（够不够通用、引用断没断、入口长不长），再在一次性仓库里跑闸门。不联网、不跑真工人。
# 改了 skill 里任何文件都跑一遍：fac selfcheck
set -u
# 外面带进来的 FAC_ 变量先全清掉（派工环境里有 FAC_NO_VERIFIER 这类绕闸的，留着自检会误红）：下面用到的都是自己设的
unset ${!FAC_@}
H="$(cd "$(dirname "$0")/.." && pwd -P)"; bad=0; n=0; SC_FAILS=0
# macOS 没有 timeout：fac selfcheck 起的已经放了 compat，直接 bash scripts/selfcheck.sh 跑的这里补（下面的替身、假远程都照写 timeout）
command -v timeout >/dev/null 2>&1 || export PATH="$H/scripts/compat:$PATH"
SC_LINES="$(mktemp)"; trap 'rm -f "$SC_LINES"' EXIT   # ok 每调一次记一笔，结尾核对这个行数和 n（见文件末尾）
# nvm 装好的 node 不一定在 PATH（非交互 shell 不读 ~/.bashrc）；安装测试要跑真 install.mjs，补一串通用 nvm 路径
if ! command -v node >/dev/null 2>&1; then for nd in "$HOME"/.nvm/versions/node/*/bin; do [ -x "$nd/node" ] && PATH="$nd:$PATH" && break; done; export PATH; fi
ok() { n=$((n+1)); if [ "$2" = 0 ]; then echo "  过 $1"; else echo "  没过 $1"; bad=1; SC_FAILS=$((SC_FAILS+1)); fi; echo x >> "$SC_LINES"; }   # 结果只看 SC_FAILS：用例里拿 bad 当临时变量（bad=""）清不掉前面的红   # 标签里带命令替换的，先把退出码存进变量再 ok，不然命令替换会把它冲成自己的退出码，这条永远绿
has() { grep -q -- "$2" <<<"$1"; }
token_gone() { python3 - "$1" <<'PYTOKCHK'
import os,subprocess,sys
tok=("FAC_RUN_TOKEN="+sys.argv[1]).encode() if len(sys.argv)>1 and sys.argv[1] else b""
if not tok: sys.exit(1)
found=[]
if os.path.isdir("/proc"):
    for n in os.listdir("/proc"):
        if not n.isdigit(): continue
        try:
            st=open("/proc/%s/stat"%n,"rb").read(); rest=st[st.rfind(b")")+2:].split()
            env=open("/proc/%s/environ"%n,"rb").read()
        except OSError: continue
        if rest and rest[0]!=b"Z" and tok in env.split(b"\0"): found.append(n)
else:
    try: out=subprocess.check_output(["ps","eww","-eo","pid=,command="],stderr=subprocess.DEVNULL).decode("utf-8","replace")
    except (OSError,subprocess.CalledProcessError): out=""
    for line in out.splitlines():
        p=line.strip().split(None,1)
        if p and p[0].isdigit() and tok.decode() in line: found.append(p[0])
if found: print("token 进程还在："+" ".join(found),file=sys.stderr)
sys.exit(1 if found else 0)
PYTOKCHK
}
touch_rel() { local off="$1"; shift; python3 -c 'import os,sys,time; t=time.time()+float(sys.argv[1]); [os.utime(p,(t,t)) for p in sys.argv[2:]]' "$off" "$@"; }

echo "== 文字"
# 跨平台写法：只在 Linux 的 GNU 工具、bash 4/5 下对、macOS 自带的 bash 3.2 和 BSD 工具下不对的写法，一条条登记在 scripts/portability.py，自检扫全仓库。
# 挨了新坑先登记再修；一时改不了的写进 scripts/portability.allow，名单只许减：名单外的新命中红，名单里已经不命中的行也红
port="$(python3 "$H/scripts/portability.py" "$H" 2>&1)"; rc=$?
[ $rc = 0 ]; ok "脚本不用 macOS 自带的 bash 3.2 和 BSD 工具下不对的写法（登记表 scripts/portability.py，名单 scripts/portability.allow）$port" $?
python3 "$H/scripts/portability.py" --selftest "$H/scripts/fac" 2>&1; ok "跨平台登记表负向核对：往 scripts/fac 的副本里插一条 bash 3.2 没有的写法就红，报错里写了正确写法；名单按文件、规则、指纹认，行号只是提示（写错了照样过）；名单一条只放行一处（照抄名单内的那一行，副本照红）；.md 第二段 bash 代码块里的也红（第一段关上以后曾经整段不扫）；登记表补的几样（case 落到下一支的两种写法、typeset 的变量引用、touch 的 --date、sed 的 --in-place 和 -i 带空后缀）各写一行都报；引号里、echo 后面说的 sed -i、date -d 这些不报，真跑的（sh -c 后面、命令替换里的）照报；.py 里当参数名、变量名、键名用的 timeout（判空、赋默认值那种写法）不报，嵌在字符串里要到 shell 里跑的 timeout 命令照报，带引号的 timeout 单独成一个元素的、字符串只装了个 timeout 再往下拼的也报；补 PATH 兜底只认 shell 脚本代码行里那一种固定写法，注释里、python 和 markdown 里写的都不算，timeout 照红" $?
bash -n "$H/fac" && bash -n "$H/scripts/fac" && bash -n "$H/scripts/update.sh" && bash -n "$H/scripts/verify-check.sh" && ( for e in "$H"/scripts/engines/*; do [ -x "$e" ] || continue; bash -n "$e" || exit 1; done ); ok "fac 语法" $?
hp=0; for i in $(seq 1 20); do (set -o pipefail; bash "$H/fac" help | grep -q 'fac run') || hp=$((hp+1)); done
[ "$hp" = 0 ]; ok "fac help 在 pipefail 管道提前关上时不带 SIGPIPE 退（连跑 20 次）" $?
bash -n "$H/.agents/skills/verify-factory/ctl"; ok "验收 skill 的 ctl 过 bash -n" $?
[ -d "$H/.agents/skills/verify-factory" ] && bash "$H/scripts/verify-check.sh" "$H/.agents/skills/verify-factory" >/dev/null 2>&1; ok "本仓库这份 verify-factory 过 verify-check 结构体检" $?
[ "$(wc -c < "$H/SKILL.md")" -le 9000 ]; ok "SKILL.md 不超过 9000 字节" $?
trial="$(cd "$H" && cat references/trial.md assets/templates/trial.md assets/templates/brief-trial.md | wc -c)"   # 发版前体验单独算：发版前才读
issue="$(wc -c < "$H/references/issue.md")"   # 提 issue 的指引也单独算：出了毛病才读
# 递归算：references、templates 下的子目录都算进来（以前只数顶层，designs/ 这种子目录里放多长都没人管）；开工前几步那两份子目录有自己的额度，不重复算
total="$(find "$H/references" "$H/assets/templates" -name '*.md' | grep -vE '/(references|assets/templates)/plan/|/references/trial\.md$|/references/issue\.md$|/assets/templates/trial\.md$|/assets/templates/brief-trial\.md$' | xargs cat "$H/SKILL.md" | wc -c | tr -d ' ')"
[ "$total" -le 48000 ]; ok "文字总量 $total 字节，不超过 48000（超了先删，别调高）" $?
plan="$(cat "$H"/references/plan/*.md "$H"/assets/templates/plan/*.md | wc -c)"   # 开工前几步单独算：用到才读，不占开发那份的额度
[ "$plan" -le 16000 ]; ok "开工前几步的文字 $plan 字节，不超过 16000（超了先删，别调高）" $?
[ "$trial" -le 3200 ]; ok "发版前体验的文字 $trial 字节，不超过 3200（超了先删，别调高）" $?
[ "$issue" -le 1600 ]; ok "提 issue 的指引 $issue 字节，不超过 1600" $?
# 排版本先跟老板对齐：做法里对齐排在定结论前面；评审表有“老板原话”一栏；示例和本仓库的评审表每行都填了（原话或“无需问：理由”），本仓库没有待补、待评审的占位
bossrows() { LC_ALL=C awk -F'|' -v h="## 需求评审" '$0==h{p=1;next} /^## /{p=0} p&&/^\|/&&!/^\|[-| ]+$/{ if(!hd){hd=1;next} d++; s=$7; gsub(/^ +| +$/,"",s); if(s==""||s~/^</) printf "row%s ", d } END{ if(!hd) printf "no-table "; else if(!d) printf "no-rows "}' "$1"; }   # 表头之后一条数据行都没有也算没填：空表不许绿
ba="$(grep -n '先跟老板对齐' "$H/references/replan.md" | head -1 | cut -d: -f1)"; bb="$(grep -n '逐条定结论' "$H/references/replan.md" | head -1 | cut -d: -f1)"
[ -n "$ba" ] && [ -n "$bb" ] && [ "$ba" -lt "$bb" ] && grep -q '先跟老板对齐' "$H/SKILL.md" && grep -q '^| 来源 | 需求（一句） | 结论 | 理由 | 进哪版 | 老板原话 |$' "$H/assets/templates/plan/versions.md" && ! grep -qE '待补|待评审|还没有行|还没填|先留空' "$H/.factory/versions.md"; a=$?
b="$(bossrows "$H/assets/examples/versions.md")$(bossrows "$H/.factory/versions.md")"
[ "$a" = 0 ] && [ -z "$b" ]; ok "排版本先跟老板对齐：对齐排在定结论前面，评审表有“老板原话”一栏，示例和本仓库的每行都填了、不是空表或占位 $b" $?
e="$(bossrows /dev/stdin <<<'## 需求评审
| 来源 | 需求（一句） | 结论 | 理由 | 进哪版 | 老板原话 |
|---|---|---|---|---|---|
')"; has "$e" no-rows; ok "只有表头和分隔行的评审表算没填，不放行 $e" $?
# 通用性：skill 里不许出现本机工厂项目的名字。名单从登记的项目目录现取，skill 里不写死
# 泵的队列任务书“需要：”只由 placing.need_lines 一处认：写两行有效需要行不算头部写错（负向核对：HEADER_KEYS 加回“需要”，红）
pq="$(python3 - "$H" <<'PY' 2>&1
import os, sys, tempfile
sys.path.insert(0, os.path.join(sys.argv[1], "scripts")); import pump
d = tempfile.mkdtemp(); p = os.path.join(d, "brief.md")
open(p, "w").write("角色：作者\n引擎：zcode\n资源：cpu=1 mem=1\n需要：node\n需要：java\n# 任务\n")
print("errors=%d" % len(pump.parse_brief(p)["errors"]))
PY
)"; has "$pq" errors=0; ok "泵·队列任务书写两行“需要：”照派，不当重复头部拒绝 $pq" $?
# 泵试放放不下时，认不出的需要行接在原因后面（负向核对：拿掉 placement_check 里接 need_warn 那两行，红）
pw="$(python3 - "$H" <<'PY' 2>&1
import os, sys
sys.path.insert(0, os.path.join(sys.argv[1], "scripts")); import pump, placing
placing.place = lambda *a, **k: {"selected": None, "requirements": {"need_warn": ["第 4 行“需要:java”认不出"]}, "evaluations": [{"name": "fh", "reasons": ["空出核不够"]}]}
ok, why, _ = pump.placement_check("/nonexistent", "j", "zcode", {"role": "作者", "brief": "/dev/null"})
print(ok, why)
PY
)"; has "$pw" '认不出' && has "$pw" '空出核不够'; ok "泵·放不下时叫醒原因里写出认不出的需要行 $pw" $?
# 泵收结果只认这一轮令牌的 out 目录：fac run 每派一次换一个令牌，别的轮留下的 rc=0、YES 不算（负向核对：read_outcome 不按 round 过滤，读到上一轮的 0，红）
pr="$(python3 - "$H" <<'PY' 2>&1
import os, sys, tempfile, time
sys.path.insert(0, os.path.join(sys.argv[1], "scripts")); import pump
d = tempfile.mkdtemp(); base = os.path.join(d, "_tmp", "factory", "j")
for name, tok, rc in (("out-enga", "r1-aaaa", "0"), ("out-engb", "r2-bbbb", "3")):
    o = os.path.join(base, name); os.makedirs(o)
    for f, c in (("round", tok + "\n"), ("rc", rc + "\n"), ("stdout.txt", "结论：YES\n")):
        open(os.path.join(o, f), "w").write(c)
now = time.time()
os.utime(os.path.join(base, "out-enga"), (now, now))   # 上一轮的目录改得更晚：按时间挑会挑到它
r = pump.read_outcome(d, "j", 0, "r2-bbbb")
print("got", r.get("rc"), r.get("verdict") or "-", os.path.basename(r.get("out") or "-"))
PY
)"; has "$pr" 'got 3 - out-engb'; ok "泵·收结果只认这一轮令牌的 out 目录：上一轮的 rc=0、YES 留在别的 out 目录（哪怕改得更晚）也不算 $pr" $?
# 泵读结论走 fac 的 round_result（fac result），不自己解析报告：报告第一行写着别的轮的“轮次：”、末尾“结论：YES”，这一轮记判不了；轮次对得上才是 YES
# （负向核对：read_outcome 退回自己解析 stdout.txt，前半读到 YES，红）
pr2="$(python3 - "$H" <<'PY' 2>&1
import os, sys, tempfile, subprocess
sys.path.insert(0, os.path.join(sys.argv[1], "scripts")); import pump
d = tempfile.mkdtemp(); subprocess.run(["git", "init", "-q", d], check=True)   # fac result 按 git 仓库认项目根
base = os.path.join(d, "_tmp", "factory", "j"); o = os.path.join(base, "out-enga"); os.makedirs(o)
for f, c in (("round", "r1-true\n"), ("rc", "0\n")):
    open(os.path.join(o, f), "w").write(c)
open(os.path.join(base, "round"), "w").write("r1-true\n")
vs = []
for rep in ("轮次：r0-别的轮\n看了全部\n结论：YES\n", "轮次：r1-true\n结论：YES\n", "结论：判不了\n"):
    open(os.path.join(o, "stdout.txt"), "w").write(rep)
    vs.append(pump.read_outcome(d, "j", 0, "r1-true").get("verdict") or "-")
print("got", " ".join(vs))
PY
)"; has "$pr2" 'got 判不了 YES 判不了'; ok "泵·结论走 round_result：报告里写着别的轮的轮次，这一轮记判不了，不记 YES $pr2" $?
# 本仓库自己也带 .factory/：skill 自己的检出不算工厂项目，不然 CI 的目录名 agent-factory 被拿去搜，README 里就有，误红
names="$(python3 - "$H" "$HOME/work" <<'PYN'
import os,sys
own=os.path.realpath(os.path.join(sys.argv[1],".factory"))   # 本仓库自己的检出不算工厂项目
for dp,ds,fs in os.walk(sys.argv[2]):
    if dp.count(os.sep)-sys.argv[2].rstrip("/").count(os.sep)>=3: ds[:]=[]   # 只看三层，同 find -maxdepth 3
    for d in ds:
        if d == ".factory": p = os.path.realpath(os.path.join(dp, d)); p != own and print(os.path.basename(os.path.dirname(p)))
PYN
cat "$HOME/.config/factory/project-terms" 2>/dev/null)"
hit=""; while read -r t; do [ -n "$t" ] && hit+="$(grep -rnIiF --exclude-dir=.git --exclude-dir=_tmp --exclude=README.md -- "$t" "$H" | cut -c1-120)"; done <<<"$names"
[ -z "$hit" ]; ok "没有项目专属的名字 $hit" $?
# 验收要不要界面是二选一（任务书 需要：界面验收/无界面，或项目 .factory/config 写 FAC_UI=yes|no）；本仓库自己是纯命令行，写 FAC_UI=no 声明，验收任务书不用每份都写（负向核对：拿掉那一行，红）
selfui="$(python3 -c 'import sys; sys.path.insert(0,sys.argv[1]+"/scripts"); import placing; print(placing.ui_need(sys.argv[1],sys.argv[1]+"/_tmp/no-such-brief.md","验收")[0])' "$H" 2>&1)"; [ "$selfui" = False ]; ok "本仓库 .factory/config 写了 FAC_UI=no：纯命令行，任务书没写时自己的验收不要界面" $?
miss=""; for p in $(grep -rohE '(references|scripts|assets)/[a-z/-]+\.(md|sh)' "$H" --include=*.md --exclude-dir=_tmp | sort -u); do [ -e "$H/$p" ] || miss+="$p "; done
[ -z "$miss" ]; ok "引用的文件都在 $miss" $?
miss=""; for c in $(grep -rohE 'fac [a-z]+' "$H" --include=*.md --exclude-dir=_tmp | awk '{print $2}' | sort -u); do grep -qE "^([a-z]+\|)*$c(\|[a-z]+)*\)" "$H/scripts/fac" || [ "$c" = selfcheck ] || [ "$c" = help ] || miss+="$c "; done   # help 不走 case 分支（上面直接打印 SKILL.md 的命令一节）
[ -z "$miss" ]; ok "文里写的 fac 命令都存在 $miss" $?
# 自检开头先把外面带进来的 FAC_ 变量全清掉：派工环境里有 FAC_NO_VERIFIER 这类绕闸的，留着会误红（负向核对：拿掉那行 unset，这条红）
sed -n '1,8p' "$H/scripts/selfcheck.sh" | grep -q '^unset \${!FAC_@}'; ok "自检开头把 FAC_ 开头的变量全清掉，外面带来的绕闸变量不让自检误红" $?

# 借用别家平台机器的接法不进公开仓库，只放本机插件：仓库里（不含 _tmp、.git）出现这些词就红。词拆开拼，守卫自己不能带着它们
dw=devin; leak="$(grep -rnIiE --exclude-dir=_tmp --exclude-dir=.git -- "${dw}-box|${dw}-agent|cloud""-slots|${dw} ssh|${dw} --cloud|云端""位" "$H" | cut -c1-120)"
[ -z "$leak" ]; ok "仓库里没有借用别家平台机器的专属接法（类型名、旧登记文件、命令、说法都不出现）$leak" $?
! grep -hoE '(src="|\]\()https?://[^")]*' "$H/README.md" "$H/README.en.md" | LC_ALL=C grep -q '[^ -~]' && head -30 "$H/README.md" | grep -q '^npx ' && head -30 "$H/README.en.md" | grep -q '^npx '; ok "README 图片地址没夹中文，安装命令在最前面" $?

# 标准 skill 结构：正文 SKILL.md，脚本进 scripts/，流程进 references/，模板和图片进 assets/
miss=""; for p in "$H"/*; do case "${p##*/}" in SKILL.md|README*.md|AGENTS.md|CHANGELOG.md|NOTICE.md|LICENSE|package.json|fac|scripts|references|assets|agents|_tmp|.factory) ;; *) [ -L "$p" ] || miss+="${p##*/} ";; esac; done
[ -z "$miss" ]; ok "根目录没有乱放的东西 $miss" $?

grep -q '"darwin"' "$H/package.json" && grep -q darwin "$H/scripts/install.mjs"; ok "安装配置和说明里支持的系统一致" $?
python3 - "$H/scripts/selfcheck.sh" <<'PY'
import sys
needle = 'p' + 'kill'
lines = [(i, x.rstrip()) for i, x in enumerate(open(sys.argv[1], encoding='utf-8'), 1) if needle in x]
for i, x in lines:
    print('{}:{}'.format(i, x))
sys.exit(1 if lines else 0)
PY
ok "自检只按记下的进程号收尾" $?
grep -q 'poll or 60' "$H/scripts/pump.py" && grep -q 'min(poll, 60)' "$H/scripts/pump.py"; ok "泵兜底节拍是六十秒" $?
! grep -qE 'place_fails|^[[:space:]]*have[[:space:]]*=|st\["dispatched"\]' "$H/scripts/pump.py"; ok "泵里没有死代码字段" $?

echo "== 闸门"
T="$(mktemp -d)"; trap 'rm -rf "$T"; rm -f "$SC_LINES"' EXIT
export HOME="$T/home" XDG_RUNTIME_DIR="$T/run" GIT_CONFIG_GLOBAL="$T/gitconfig"; unset GIT_AUTHOR_NAME GIT_AUTHOR_EMAIL GIT_COMMITTER_NAME GIT_COMMITTER_EMAIL; unset FAC_FORGE FAC_CHECK FAC_ACCEPT FAC_MAX_REVIEWS FAC_EXTRA_REVIEW FAC_NO_ACCEPT FAC_SKIP_SWEEP_GATE FAC_FIX_MAIN FAC_HOST FAC_BASE FAC_ENGINES
export FAC_NO_QUEUE=1   # 替身不占资源，机器忙时也别排队
export FAC_PROBE_TIMEOUT=30 FAC_PROBE_COOLDOWN=90   # 探测超时留到慢机器也站得住；冷却不真等，过期的用例直接拨缓存时间戳
export FAC_SELF_LOCAL="cpu=4 memtot=8 memfree=8 loadfree=4"   # 本机容量全程钉死；只有 1b 那条真探测脚本用例读真机
unset CLAUDECODE FAC_INVOKED XDG_CONFIG_HOME FAC_HOME FAC_LEAD FAC_LOCAL_RUN FAC_WORKER_ROLE FAC_COMMANDS CLAUDE_CONFIG_DIR; EN="$HOME/.config/factory/engines"
mkdir -p "$EN" "$XDG_RUNTIME_DIR" "$T/bin"
git config --global user.name t; git config --global user.email t@example.invalid; git config --global init.defaultBranch main
# 替身：资源组直接执行；工人按 $FAKE_RC 退出并写报告；gh 的主线结论由 $FAKE_MAIN 给
cat > "$T/bin/systemd-run" <<'E'
#!/usr/bin/env bash
while [ "$1" != -- ]; do shift; done; shift; exec "$@"
E
printf '#!/bin/sh\nexit 0\n' > "$T/bin/systemctl"
# 调度会探本机网络、体检会试打包；自检全程不联网，先放一进去就失败的 curl、ssh 和只认本地 dry-run 的 npm。场所盘点段落用 PB/curl、PB/ssh 覆盖前两个
printf '#!/bin/sh\nprintf 000; exit 7\n' > "$T/bin/curl"
# 打开的 issue 由 $FAKE_ISSUES 给（一行一个编号）；$FAKE_GH_DOWN 时 gh 报错，像没登录、连不上
printf '#!/bin/sh\necho "自检不许真 ssh" >&2; exit 99\n' > "$T/bin/ssh"
cat > "$T/bin/npm" <<'E'
#!/usr/bin/env python3
# 自检替身 npm：不联网。只实现 repo-check 用到的 pack --dry-run --json；别的子命令不许跑，免得误当真 npm。
import fnmatch,json,os,sys
if sys.argv[1:] == ["--version"]:
    print("10.0.0-selfcheck"); sys.exit(0)
args=sys.argv[1:]
if len(args) < 3 or args[0] != "pack" or "--dry-run" not in args or "--json" not in args:
    print("自检替身 npm 只认 pack --dry-run --json", file=sys.stderr); sys.exit(99)
try:
    pkg=json.load(open("package.json",encoding="utf-8"))
except (OSError,ValueError):
    sys.exit(1)
def flat(x):
    if isinstance(x,str): yield x
    elif isinstance(x,list):
        for y in x: yield from flat(y)
pats=list(flat(pkg.get("files") or []))
def always(p):
    base=os.path.basename(p).upper()
    return p == "package.json" or base.startswith(("README","LICENCE","LICENSE","COPYING"))
def wanted(p):
    if always(p) or not pats: return True
    return any(fnmatch.fnmatch(p,pat) or p == pat.rstrip("/") or p.startswith(pat.rstrip("/") + "/") for pat in pats)
out=[]
for dp,ds,fs in os.walk("."):
    ds[:]=[d for d in ds if d not in (".git","node_modules","__pycache__","_tmp")]
    for f in fs:
        p=os.path.normpath(os.path.join(dp,f)).replace(os.sep,"/")
        p=p[2:] if p.startswith("./") else p
        if p in (".npmrc",".gitignore") or f == ".DS_Store": continue
        if wanted(p): out.append(p)
print(json.dumps([{"name":pkg.get("name",""),"version":pkg.get("version",""),"files":[{"path":p} for p in sorted(set(out))]}]))
E
cat > "$T/bin/gh" <<'E'
#!/usr/bin/env bash
R='{"allow_merge_commit":true,"allow_rebase_merge":true,"allow_squash_merge":true}'   # 仓库设置的形状照 gh api 的真输出
case "$*" in "run list -b main"*) echo "$FAKE_MAIN abc1234";; "api repos/{owner}/{repo}") echo "${FAKE_REPO:-$R}";; "issue list"*) [ -n "${FAKE_GH_DOWN:-}" ] && exit 1; echo "${FAKE_ISSUES:-}";; *) echo 0;; esac
E
cat > "$EN/engb" <<'E'
#!/usr/bin/env bash
sleep "${FAKE_SLEEP:-0}"; printf '报告 %s\n%s\n' $RANDOM "${FAKE_SAY:-}" > "$3/stdout.txt"; cp "$2" "$3/got.md"
# 验收活照真验收人：verdict 第一行是结论，后面带这一轮的令牌（抄任务书头部的“轮次：”）、体检退出码、没走到的地图行；证据默认写工作树的 _tmp/evidence
[ -n "${FAKE_VERDICT:-}" ] && { tok="$(sed -n 's/^轮次：//p' "$2" | head -1)"; [ -n "${FAKE_NOTOK:-}" ] && [ "${FAKE_NOTOK:-}" != none ] && tok=r0-别的轮
  d="${FAKE_EVD:-$1/_tmp/evidence}${FAKE_SUB:+/$FAKE_SUB}"; mkdir -p "$d"
  { printf '%s\n' "$FAKE_VERDICT"; [ "${FAKE_NOTOK:-}" = none ] || printf '轮次：%s\n' "$tok"; [ "${FAKE_CHECK:-0}" != none ] && printf '体检：%s\n' "${FAKE_CHECK:-0}"; [ -n "${FAKE_SKIP:-}" ] && printf '跳过的地图行：\n- %s\n' "$FAKE_SKIP"; true; } > "$d/verdict"
  [ -n "${FAKE_NOEV:-}" ] || echo 截图 > "$d/1.txt"; [ -n "${FAKE_REAL:-}" ] && echo "$FAKE_REAL" > "$d/must-real.txt"; }
# 同一轮多出一份结论不一样的 verdict：放在证据子目录里，带同一轮的令牌
[ -n "${FAKE_SUBV:-}" ] && { s="${FAKE_EVD:-$1/_tmp/evidence}/sub"; mkdir -p "$s"; printf '%s\n轮次：%s\n体检：0\n' "$FAKE_SUBV" "$(sed -n 's/^轮次：//p' "$2" | head -1)" > "$s/verdict"; }
 echo "坏在这里" > "$3/stderr.txt"; echo "${FAKE_RC:-0}" > "$3/rc"; exit "${FAKE_RC:-0}"
E
export FAC_LOADAVG='0.1 0.1 0.1'   # 跑自检的机器自己忙（CI 上常有），会把验收记成环境失败；缺省钉成不忙，要测忙的那几条自己写 9999
cp "$EN/engb" "$EN/enga"; chmod +x "$T"/bin/* "$EN"/*; export FAC_ENGINES="enga engb"; export PATH="$T/bin:$PATH"
shims0="$(command -v npm);$(command -v curl);$(command -v ssh)"
git init -q --bare "$T/o.git"; git clone -q "$T/o.git" "$T/r" 2>/dev/null; cd "$T/r" || exit 2
echo a > a; echo _tmp/ > .gitignore; mkdir -p .agents/skills/verify-x/features; printf -- '---\nname: verify-x\ndescription: 验收 x\n---\n## 启动\nx\n## 体检\nx\n## 操作\nx\n## 证据\nx\n## 收尾\nx\n## 替身盖不住的\nx\n' > .agents/skills/verify-x/SKILL.md; printf '# 功能地图\n- [下单](order.md)\n' > .agents/skills/verify-x/features/README.md; printf '## 子功能\nx\n## 怎么到这里\nx\n## 怎么操作\nx\n## 容易看错的地方\nx\n' > .agents/skills/verify-x/features/order.md; git add -A; git commit -qm init; git push -q origin HEAD:main; git fetch -q
F="$H/fac"; bash "$F" init >/dev/null; mkdir -p .factory _tmp/factory/j1; printf '# 任务\n资源：cpu=0.1 mem=0.1。\n' > _tmp/factory/j1/brief.md; date +%s > _tmp/factory/last-sweep
commit_factory() { [ -d .factory ] || return 0; git add -A -- .factory && { git diff --cached --quiet || { git commit -qm 项目配置 >/dev/null && git fetch -q origin && git rebase -q origin/main && git push -q origin HEAD:main; }; } && git fetch -q origin; }
mk() { bash "$F" wt "$1" >/dev/null 2>&1; echo "$2" > "_tmp/wt-$1/$1"; git -C "_tmp/wt-$1" add -A; git -C "_tmp/wt-$1" commit -qm "$1"; }
mk x one; X="$T/r/_tmp/wt-x"; echo 正文 > "$T/body"

bash "$F" run engb j1 "$X" 60 审查 >/dev/null 2>&1; ok "第一轮审查放行" $?
awk -F'\t' 'END{exit !(NF==7 && $7 ~ /^r[0-9]+-/)}' _tmp/factory/reviews.tsv && [ "$(awk -F'\t' 'END{print $7}' _tmp/factory/reviews.tsv)" = "$(cat _tmp/factory/j1/out-engb/round)" ]; ok "审查完成一轮，reviews.tsv 第 7 段记下这一轮的令牌（老记录是 6 段）" $?
FAKE_RC=3 bash "$F" run engb j1 "$X" 60 审查 > "$T/o" 2>&1; has "$(cat "$T/o")" 坏在这里; ok "工人失败时打出原因" $?
[ -d _tmp/factory/j1/out-engb/old ]; ok "重派前旧结果挪走" $?
bash "$F" run engb j1 "$X" 60 审查 >/dev/null 2>&1; ok "失败的那轮不占名额" $?
bash "$F" run engb j1 "$X" 60 审查 > "$T/o" 2>&1; [ $? -ne 0 ] && has "$(cat "$T/o")" 复审闸; ok "第三轮审查拦住" $?
FAC_EXTRA_REVIEW=试 bash "$F" run engb j1 "$X" 60 审查 >/dev/null 2>&1 && grep -q 复审超轮 _tmp/factory/bypass.tsv; ok "写了理由能放行并留记录" $?
nb=$(wc -l < _tmp/factory/bypass.tsv | tr -d " "); FAC_NEW_SCOPE=加了导出 bash "$F" run engb j1 "$X" 60 审查 > "$T/o" 2>&1; [ $? -ne 0 ] && has "$(cat "$T/o")" 没改过东西; a=$?
echo two >> "$X/x"; git -C "$X" commit -qam 导出; FAC_NEW_SCOPE=加了导出 bash "$F" run engb j1 "$X" 60 审查 >/dev/null 2>&1; b=$?; grep -q '这轮范围变了' _tmp/factory/j1/brief.md; c=$?
FAC_NEW_SCOPE=加了导出 bash "$F" run engb j1 "$X" 60 审查 > "$T/o" 2>&1; [ $? -ne 0 ] && has "$(cat "$T/o")" 已经说过; d=$?
bash "$F" run engb j1 "$X" 60 审查 >/dev/null 2>&1; e=$?; bash "$F" run engb j1 "$X" 60 审查 > "$T/o" 2>&1; [ $? -ne 0 ] && has "$(cat "$T/o")" 复审闸; g=$?
[ "${a}${b}${c}${d}${e}${g}" = 000000 ] && [ "$(wc -l < _tmp/factory/bypass.tsv | tr -d " ")" = "$nb" ] && bash "$F" health 2>/dev/null | grep -q 范围变了; ok "范围变了从第一轮重算，不算绕闸；没改东西、同一个说法再用都拦（${a}${b}${c}${d}${e}${g}）" $?
grep -q '上次审到的提交：[0-9a-f]\{40\}' _tmp/factory/j1/brief.md; a=$?; echo three >> "$X/x"; git -C "$X" commit -qam 又加; FAC_NEW_SCOPE=又加了打印 bash "$F" run engb j1 "$X" 60 审查 >/dev/null 2>&1; b=$?
[ "$a$b" = 00 ] && grep -q 范围又变了 _tmp/factory/bypass.tsv; ok "任务书写上次审到哪个提交；同一分支再说范围变了，记一笔绕闸" $?
# 范围变了一节只留最新一份，别的字（时限那行）不动（负向核对：去掉追加前的去重，这里攒成 2 节，红）
grep -c '^## 这轮范围变了' _tmp/factory/j1/brief.md > "$T/scopes"; grep -q '新加了：又加了打印。' _tmp/factory/j1/brief.md && ! grep -q '新加了：加了导出。' _tmp/factory/j1/brief.md && grep -q '^时限：' _tmp/factory/j1/brief.md && [ "$(cat "$T/scopes")" = 1 ]; r=$?; ok "任务书里“这轮范围变了”只留最新一份，不再每派一次攒一节（$(cat "$T/scopes") 节）" $r
mk rv one; RV="$T/r/_tmp/wt-rv"; om="$(git rev-parse origin/main)"; for t in 1 2 3; do printf 'factory-rv\t2001-01-0%sT00:00:00Z\tj1\tNO\tx\t%s\n' $t "$om" >> _tmp/factory/reviews.tsv; done
bash "$F" run engb j1 "$RV" 60 审查 >/dev/null 2>&1; a=$?; printf 'factory-rv\t2001-01-09T00:00:00Z\tj1\t\t\t%s\n' "$(git -C "$RV" rev-parse HEAD)" >> _tmp/factory/reviews.tsv
bash "$F" run engb j1 "$RV" 60 审查 >/dev/null 2>&1; b=$?; sleep 1; git -C "$RV" commit -q --amend --reset-author --no-edit; bash "$F" run engb j1 "$RV" 60 审查 >/dev/null 2>&1; c=$?
[ "$a" = 0 ] && [ "$b" -ne 0 ] && [ "$c" -ne 0 ]; ok "同名分支合进主线的那几轮不算；没合的照算（报告里没写结论的也算），改署名也不清零（${a}${b}${c}）" $?
# 上一代：x1 审过判 NO，改成 x2 判 YES，x2 压成一个提交进了主线（简化：x2 不是主线的祖先、内容全在主线上）；x1 的内容不在主线
x1="$(git -C "$RV" commit-tree -p "$om" -m x1 "$(git -C "$RV" rev-parse 'HEAD^{tree}')")"; x2="$(git commit-tree -p "$om" -m x2 "$om^{tree}")"; ! git merge-base --is-ancestor "$x2" "$om" || bad+="x2 不该是主线的祖先 "
printf 'factory-rv\t2001-01-10T00:00:00Z\tj1\tNO\tx\t%s\nfactory-rv\t2001-01-11T00:00:00Z\tj1\tYES\tx\t%s\n' "$x1" "$x2" >> _tmp/factory/reviews.tsv
bash "$F" run engb j1 "$RV" 60 审查 >/dev/null 2>&1; a=$?; printf 'factory-rv\t%s\tj1\tNO\tx\t%s\n' "$(date -u +%FT%TZ)" "$x1" >> _tmp/factory/reviews.tsv; sleep 1; printf '%s\tv\tfactory-rv\t0\t0\t0\n' "$(date -u +%FT%TZ)" >> _tmp/factory/landed.tsv; sleep 1
bash "$F" run engb j1 "$RV" 60 审查 >/dev/null 2>&1; b=$?; [ "${a}${b}" = 00 ]; ok "上一代压成一个提交合进去（头一轮的提交不在主线）、或用 fac land 合过，以前那几轮都不算（${a}${b}）" $?
bash "$F" run engb j1 "$X" 60 作者 > "$T/o" 2>&1; [ $? -ne 0 ] && has "$(cat "$T/o")" 目标还没说清; ok "新项目没说清目标不派作者" $?
awk '/^>/{next} /^<.*>$/{print "写好了"; next} 1' "$H/assets/templates/goal.md" > .factory/goal.md; echo '猜的：要网页版' >> .factory/goal.md; commit_factory
bash "$F" run engb j1 "$X" 60 作者 > "$T/o" 2>&1; has "$(cat "$T/o")" '没定：猜的：要网页版'; ok "目标里还有猜的不派作者" $?
sed '$d' .factory/goal.md > "$T/g" && mv "$T/g" .factory/goal.md; commit_factory; bash "$F" goal >/dev/null; ok "目标写清楚了放行" $?
mkdir -p _tmp/factory/d1 _tmp/factory/j3; cp _tmp/factory/j1/brief.md _tmp/factory/d1/; { echo 方案审：d1; cat _tmp/factory/j1/brief.md; } > _tmp/factory/j3/brief.md
FAKE_SAY='结论：NO' bash "$F" run engb d1 "$X" 60 设计 >/dev/null 2>&1; bash "$F" run engb j3 "$X" 60 作者 > "$T/o" 2>&1; has "$(cat "$T/o")" '结论是：NO'; ok "方案没过审不派作者" $?
FAKE_SAY='结论：YES' bash "$F" run engb d1 "$X" 60 设计 >/dev/null 2>&1; bash "$F" run engb j3 "$X" 60 作者 >/dev/null 2>&1; ok "方案过了审就派" $?
# 每派一次发一个新的轮次令牌，收结果只认同一令牌的（负向核对：round_result 退回按目录时间挑最新的 out，这两条红；旧目录里先新建一个文件，目录时间才会变）
FAKE_RC=3 bash "$F" run enga d1 "$X" 60 设计 >/dev/null 2>&1; echo 迟到的旧进程写的 > _tmp/factory/d1/out-engb/late.txt; bash "$F" run engb j3 "$X" 60 作者 > "$T/o" 2>&1; [ $? -ne 0 ] && has "$(cat "$T/o")" '方案审 d1 的结论是：还没有'; ok "上一轮的报告、rc 留在别的 out 目录（哪怕改得更晚），不算这一轮的：这一轮没跑完就是还没有结论" $?
FAKE_SAY=$'轮次：r0-别的轮\n结论：YES' bash "$F" run engb d1 "$X" 60 设计 >/dev/null 2>&1; bash "$F" run engb j3 "$X" 60 作者 > "$T/o" 2>&1; [ $? -ne 0 ] && has "$(cat "$T/o")" '方案审 d1 的结论是：判不了'; ok "报告里写着别的轮的令牌：不算这一轮的，记判不了" $?
FAKE_SAY='结论：YES' bash "$F" run engb d1 "$X" 60 设计 >/dev/null 2>&1
sed 's/^方案审：.*/方案审：无/' _tmp/factory/j3/brief.md > "$T/b" && cp "$T/b" _tmp/factory/j3/brief.md; mv .factory/goal.md "$T/goal"; commit_factory; bash "$F" run engb j3 "$X" 60 作者 >/dev/null 2>&1; ok "老项目没写目标、没有难回头的决定，照常派" $?
rm _tmp/factory/tally.jsonl; FAC_NO_GOAL=做样子 bash "$F" run engb j1 "$X" 60 作者 >/dev/null 2>&1; a=$?; bash "$F" run engb j1 "$X" 60 作者 >/dev/null 2>&1; [ $? -ne 0 ] && [ $a = 0 ]; ok "放行过一次，不等于以后都放行" $?; mv "$T/goal" .factory/goal.md; commit_factory
FAKE_SAY='结论：YES，但没查完' bash "$F" run engb d1 "$X" 60 设计 >/dev/null 2>&1; echo 方案审：d1 > _tmp/factory/j3/brief.md; bash "$F" run engb j3 "$X" 60 作者 >/dev/null 2>&1; [ $? -ne 0 ]; ycr=$?; # 需求评审：排过版本的项目，作者任务书点了 issue 编号的，编号得在 .factory/versions.md 的需求评审表里、结论不是“不采纳”；打开的 issue 没评审的 fac health 报出来
export FAC_FACTORY_MISMATCH=自检这一段改 .factory/versions.md 不提交，只看需求评审闸
IV=.factory/versions.md; mkdir -p _tmp/factory/iv; ivb() { printf '# 任务\n资源：cpu=0.1 mem=0.1。\n%s\n' "$1" > _tmp/factory/iv/brief.md; }
ivr() { bash "$F" run engb iv "$X" 60 作者 > "$T/o" 2>&1; }
export FAKE_ISSUES=$'1\n2\n3\n5'   # 任务书里光写 #数字 的，gh 可用时得是本仓库打开的 issue 才算：这一段让 1、2、3、5 开着
ivb '修 #2'; ivr; a=$?; FAKE_ISSUES=$'1\n2' bash "$F" health 2>/dev/null | grep -q 还没评审; b=$?
cat > "$IV" <<'E'
# 版本规划
| 版本 | 发完谁能做成什么 | 含哪几件 | 怎样算完 | 状态 |
|---|---|---|---|---|
| v1 | 住户能报修 | 1 | S1 走通 | 在做 |

## 需求评审
没有新需求也留着这张表。

| 来源 | 需求（一句） | 结论 | 理由 | 进哪版 |
|---|---|---|---|---|
| issue #1 | 要导出 | 采纳 | 目标里有 | v1 |
| issue #3 | 要评分 | 不采纳 | 目标里不评分 | 不进 |

## 不放进任何版本的
无

## 告诉用户
没回
E
ivb '导出，不提编号'; ivr; c=$?; ivb '修 #1'; ivr; d=$?; tb="$(grep -c '"job":"iv"' _tmp/factory/tally.jsonl)"
ivb '修 #2'; ivr; e=$?; r="$(cat "$T/o")"; has "$r" '#2 还没评审' && has "$r" 排版本; f=$?
ivb '修 #3'; ivr; g=$?; has "$(cat "$T/o")" '#3 不采纳'; h=$?
ivb '做 #1、#2'; ivr; i=$?; [ "$tb" = "$(grep -c '"job":"iv"' _tmp/factory/tally.jsonl)" ]; j=$?
[ $a = 0 ] && [ $b -ne 0 ] && [ $c = 0 ] && [ $d = 0 ] && [ $e -ne 0 ] && [ $f = 0 ] && [ $g -ne 0 ] && [ $h = 0 ] && [ $i -ne 0 ] && [ $j = 0 ]; ok "需求评审闸：没排版本的项目、任务书不提编号的不受影响；提了采纳的放行，没评审的、不采纳的不派，也不记派工（${a}${b}${c}${d}${e}${f}${g}${h}${i}${j}）" $?
# 编号怎么认：issue #N、issue N 一定算；别的 #数字，gh 可用时 N 是本仓库打开的 issue 才算（这里开着 1、2、3、5），gh 查不到就都不算；拦下时说明规则
ivb '第 #8 步'; ivr; k=$?; ivb '修 issue #8'; ivr; l=$?; r="$(cat "$T/o")"; has "$r" '#8 还没评审' && has "$r" '编号怎么认'; m=$?; ivb '修 issue 9'; ivr; p=$?; has "$(cat "$T/o")" '#9 还没评审'; q=$?
FAKE_GH_DOWN=1 ivb '修 #2'; FAKE_GH_DOWN=1 ivr; s=$?
[ $k = 0 ] && [ $l -ne 0 ] && [ $m = 0 ] && [ $p -ne 0 ] && [ $q = 0 ] && [ $s = 0 ]; ok "任务书里的编号：issue #N、issue N 一定算；别的 #数字（如“第 #8 步”），gh 可用时 N 是本仓库打开的 issue 才算；拦下时说明规则（${k}${l}${m}${p}${q}${s}）" $?
FAC_NO_INTAKE=用户当面要的 ivb '修 #2'; FAC_NO_INTAKE=用户当面要的 ivr; a=$?; grep -q $'\t需求没评审\tiv\t用户当面要的$' _tmp/factory/bypass.tsv; b=$?
FAC_URGENT=用户付不了款 ivb '修 #2'; FAC_URGENT=用户付不了款 ivr; c=$?; grep -q $'\t需求没评审\tiv\t急：用户付不了款$' _tmp/factory/bypass.tsv; d=$?
LC_ALL=C awk '{print} /^\| issue #3 \|/{print "| issue #3 | 要评分 | 改了再用 | 先做打分 | v2 |"}' "$IV" > "$T/ivrow" && cp "$T/ivrow" "$IV"; ivb '修 #3'; ivr; e=$?
bash "$F" gates > "$T/o2" 2>&1; grep -qE $'^需求\t1\t0\t1\t' "$T/o2"; g=$?
[ $a = 0 ] && [ $b = 0 ] && [ $c = 0 ] && [ $d = 0 ] && [ $e = 0 ] && [ $g = 0 ]; ok "需求评审闸：写了理由、急修能过并进 bypass.tsv，fac gates 算得出；同一编号重评另起一行的，最后一行算（${a}${b}${c}${d}${e}${g}）" $?
bash "$F" health > "$T/h0" 2>&1; r0=$?; FAKE_ISSUES=$'1\n2' bash "$F" health > "$T/o" 2>&1; a=$?; has "$(cat "$T/o")" '有 1 条需求还没评审：#2，先回到排版本'; b=$?
FAKE_GH_DOWN=1 FAKE_ISSUES=$'1\n2' bash "$F" health > "$T/o" 2>&1; c=$?; ! has "$(cat "$T/o")" 还没评审; d=$?
mv "$T/bin/gh" "$T/bin/gh.off"; FAKE_ISSUES=$'1\n2' bash "$F" health > "$T/o" 2>&1; e=$?; mv "$T/bin/gh.off" "$T/bin/gh"; ! has "$(cat "$T/o")" 还没评审; f=$?
FAKE_ISSUES=1 bash "$F" health > "$T/o" 2>&1; ! has "$(cat "$T/o")" 还没评审; g=$?
[ $a = "$r0" ] && [ $c = "$r0" ] && [ $e = "$r0" ] && [ $b = 0 ] && [ $d = 0 ] && [ $f = 0 ] && [ $g = 0 ]; ok "fac health：排了版本的项目，打开的 issue 没进需求评审表的报出来；gh 报错、没装就跳过，退出码不变；都评审过的不报（${a}${c}${e}${r0}${b}${d}${f}${g}）" $?
LC_ALL=C awk '{print} /^\| issue #3 \| 要评分 \| 改了再用/{print "| issue #5 | 要打印 | 待评审 | 占位，还没定 | — |"}' "$IV" > "$T/ivrow" && cp "$T/ivrow" "$IV"; tb="$(grep -c '"job":"iv"' _tmp/factory/tally.jsonl)"; ivb '修 #5'; ivr; a=$?; has "$(cat "$T/o")" '#5 结论是“待评审”'; b=$?
FAKE_ISSUES=$'5' bash "$F" health > "$T/o" 2>&1; has "$(cat "$T/o")" '有 1 条需求还没评审：#5'; c=$?; [ "$tb" = "$(grep -c '"job":"iv"' _tmp/factory/tally.jsonl)" ]; d=$?
[ $a -ne 0 ] && [ $b = 0 ] && [ $c = 0 ] && [ $d = 0 ]; ok "评审表里结论是占位的（待评审）不算评审过：不派、不记派工，fac health 照样报（${a}${b}${c}${d}）" $?
# fac health：登记了远程场所时，点名没接 --probe 的工人启动脚本（负向核对：去掉 health 里那段，这条红）
EQ="$HOME/.config/factory/engines"; mkdir -p "$EQ"; printf '#!/usr/bin/env bash\nexit 0\n' > "$EQ/engq"; printf '#!/usr/bin/env bash\n[ "$1" = --probe ] && exit 0\nexit 0\n' > "$EQ/engp"; chmod +x "$EQ/engq" "$EQ/engp"
hq=0; [ -s "$HOME/.config/factory/hosts" ] || { echo "qhost 127.0.0.1" > "$HOME/.config/factory/hosts"; hq=1; }
FAC_ENGINES=engq,engp bash "$F" health > "$T/o" 2>&1; has "$(cat "$T/o")" '工人 engq 的启动脚本没接 --probe'; a=$?; has "$(cat "$T/o")" '工人 engp'; b=$?
[ $hq = 1 ] && rm -f "$HOME/.config/factory/hosts"; FAC_ENGINES=engq bash "$F" health > "$T/o" 2>&1; has "$(cat "$T/o")" '没接 --probe'; c=$?; [ $hq = 1 ] || c=1
rm -f "$EQ/engq" "$EQ/engp"; [ $a = 0 ] && [ $b != 0 ] && [ $c != 0 ]; ok "fac health 点名没接 --probe 的工人：有远程场所才说，接了的不说（${a}${b}${c}）" $?
# 在工作树里跑 fac health：主检出没有 .factory/versions.md（.factory 是这条分支才加的）、工作树里有，读工作树那份，没评审的照报；主检出有的以它为准（负向核对：去掉 pfile 的回退，前半不报，红）
bash "$F" wt ivw >/dev/null 2>&1; mkdir -p _tmp/wt-ivw/.factory; mv "$IV" _tmp/wt-ivw/.factory/versions.md
FAKE_ISSUES=$'5' bash "$F" health > "$T/h0" 2>&1; r0=$?; (cd _tmp/wt-ivw && FAKE_ISSUES=$'5' bash "$F" health > "$T/o" 2>&1); a=$?; has "$(cat "$T/o")" '有 1 条需求还没评审：#5'; b=$?
sed 's/| 待评审 |/| 采纳 |/' _tmp/wt-ivw/.factory/versions.md > "$IV"; FAKE_ISSUES= bash "$F" health > /dev/null 2>&1; r1=$?   # 主检出的 .factory 这时有没提交的文件，项目配置闸会让 health 非零：基准在同一状态下另取
(cd _tmp/wt-ivw && FAKE_ISSUES=$'5' bash "$F" health > "$T/o" 2>&1); c=$?; has "$(cat "$T/o")" '还没评审：#5'; d=$?
git worktree remove --force _tmp/wt-ivw; git branch -qD factory/ivw
[ $a = "$r0" ] && [ $b = 0 ] && [ $c = "$r1" ] && [ $d -ne 0 ]; ok "fac health 在工作树里跑：主检出没有 .factory/versions.md（这条分支才加的）就读工作树那份，没评审的照报；主检出有的以它为准（${a}${r0}${b}${c}${d}）" $?
# FAC_SCOPE 指向共享范围表：doing/cur_ver（fac trial 选哪版）和需求评审都读那一份；显式指到不存在的文件要报读不到，不能当没排版本跳过
# （负向核对：scope_file 不认 FAC_SCOPE，或哪个入口还在直接 pfile versions.md，前两条红；scope_require 去掉，后三条红）
mkdir -p shared _tmp/factory/sciv
cat > shared/scope.md <<'E'
# 版本规划

| 版本 | 发完谁能做成什么 | 含哪几件 | 怎样算完 | 状态 |
|---|---|---|---|---|
| vC | 住户能导出记录 | 7 | S1 走通 | 在做 |

## 需求评审
没有新需求也留着这张表。

| 来源 | 需求（一句） | 结论 | 理由 | 进哪版 |
|---|---|---|---|---|
| issue #7 | 要导出 | 采纳 | 目标里有 | vC |
E
printf 'FAC_SCOPE=shared/scope.md\n' > .factory/config
bash "$F" trial > "$T/o" 2>&1; a=$?; has "$(cat "$T/o")" 'trial/vC.md'; b=$?
printf '# 任务\n资源：cpu=0.1 mem=0.1。\n修 #7\n' > _tmp/factory/sciv/brief.md
bash "$F" run engb sciv "$X" 60 作者 > "$T/o2" 2>&1; c=$?
printf 'FAC_SCOPE=shared/no.md\n' > .factory/config
bash "$F" trial > "$T/o" 2>&1; d=$?; has "$(cat "$T/o")" '范围表' && has "$(cat "$T/o")" '读不到（FAC_SCOPE=shared/no.md）'; e=$?
bash "$F" run engb sciv "$X" 60 作者 > "$T/o" 2>&1; f=$?; has "$(cat "$T/o")" '读不到（FAC_SCOPE=shared/no.md）'; g=$?
bash "$F" health > "$T/o" 2>&1; has "$(cat "$T/o")" '读不到（FAC_SCOPE=shared/no.md）'; h=$?
rm -f .factory/config; rm -rf shared _tmp/factory/sciv
[ $a -ne 0 ] && [ $b = 0 ] && [ $c = 0 ] && [ $d -ne 0 ] && [ $e = 0 ] && [ $f -ne 0 ] && [ $g = 0 ] && [ $h = 0 ]; ok "FAC_SCOPE 指向共享范围表：选版本和需求评审都读它；指到不存在的文件，trial、派工、health 都报读不到（${a}${b}${c}${d}${e}${f}${g}${h}）" $?
unset FAKE_ISSUES FAC_FACTORY_MISMATCH
rm -f "$IV"; rm -rf _tmp/factory/iv
[ "$ycr" = 0 ]; ok "有条件的 YES 不算 YES" $?
FAKE_SLEEP=6 bash "$F" run engb j1 "$X" 60 作者 >/dev/null 2>&1 & sleep 3
bash "$F" run engb j1 "$X" 60 作者 > "$T/o" 2>&1; has "$(cat "$T/o")" 同名活正在跑; ok "同名活不重复派" $?; wait

# 开工前几步：只报告，不拦。这时 .factory/goal.md 已经写全
echo "== 开工前几步"
PL=.factory/plan; bash "$F" stage > "$T/o"; has "$(cat "$T/o")" '下一步：/factory-define'; ok "什么都没做时，从定义业务开始" $?
bash "$F" stage skip define > "$T/o" 2>&1; a=$?; bash "$F" stage skip 没这步 理由 >/dev/null 2>&1; b=$?; bash "$F" stage 没这步 >/dev/null 2>&1; c=$?; [ $a -ne 0 ] && [ $b -ne 0 ] && [ $c -ne 0 ] && [ ! -e $PL/skip.tsv ]; ok "跳过要写理由，步骤名敲错会报错" $?
bash "$F" stage skip define 老板定了 不用分析 >/dev/null; CLAUDE_CONFIG_DIR="$T/cmd0" bash "$F" commands --帮助 >/dev/null 2>&1 && bad=1; bash "$F" stage > "$T/o"; has "$(cat "$T/o")" '跳过：老板定了 不用分析' && has "$(cat "$T/o")" '下一步：/factory-map'; ok "跳过一步，接着下一步；可选的不催" $?
awk '/^</{print "写好了"; next} /^> 例：/{next} /^\| </{print "| 写好了 |"; next} 1' "$H/assets/templates/plan/versions.md" > .factory/versions.md
ins() { LC_ALL=C awk -v h="$1" -v l="$2" '{print} $0==h{print l}' $PL/$3.md > "$T/s" && cp "$T/s" $PL/$3.md; }
bads=""; for s in define worth map design; do t="$H/assets/templates/plan/$s.md"; cp "$t" $PL/$s.md; bash "$F" stage $s >/dev/null 2>&1 && bads+="${s}没填也过 "
  awk '/^</{print "写好了"; next} /^> 例：/{next} /^\| </{print "| 写好了 |"; next} 1' "$t" > $PL/$s.md
  [ $s = map ] && { bash "$F" stage map >/dev/null 2>&1 && bads+="泳道图没放图也过 "; awk '{print} /^## 泳道图$/{print "![现在](now.png)"}' $PL/map.md > "$T/s" && cp "$T/s" $PL/map.md; bash "$F" stage map >/dev/null 2>&1 && bads+="图片文件不在也过 "; : > $PL/now.png; bash "$F" stage map >/dev/null 2>&1 && bads+="空图片也过 "; echo x > $PL/now.png; ins '## 泳道图' '![以后](later.png)' map; bash "$F" stage map >/dev/null 2>&1 && bads+="两张图缺一张也过 "; echo x > $PL/later.png; bash "$F" stage map >/dev/null 2>&1 && bads+="场景没编号也过 "; ins '## 场景' '| S1 | x | x | x |' map; }
  [ $s = design ] && { ins '## 系统和模块' '```mermaid\nflowchart LR\n  A --> B\n```' design; bash "$F" stage design >/dev/null 2>&1 && bads+="没页面流程图也过 "; ins '## 页面和流程' '```mermaid\nflowchart LR\n  A --> B\n```' design; }
  bash "$F" stage $s >/dev/null 2>&1 || bads+="${s}填了不过 "
  echo '待定：这条' >> $PL/$s.md; bash "$F" stage $s >/dev/null 2>&1 && bads+="${s}待定也过 "; sed '$d' $PL/$s.md > "$T/s" && cp "$T/s" $PL/$s.md; done
mv .factory/goal.md "$T/goal"; bash "$F" stage design >/dev/null 2>&1 && bads+="没写目标也过 "; mv "$T/goal" .factory/goal.md
mv .factory/versions.md "$T/ver"; bash "$F" stage design >/dev/null 2>&1 && bads+="没排版本也过 "; mv "$T/ver" .factory/versions.md
{ cat $PL/define.md; echo '> 例：没删的例子'; } > "$T/s"; cp $PL/define.md "$T/d"; cp "$T/s" $PL/define.md; bash "$F" stage define >/dev/null 2>&1 && bads+="例子没删也过 "; cp "$T/d" $PL/define.md
[ -z "$bads" ]; ok "四份模板：没填、待定的不过，填完的过 $bads" $?
bash "$F" stage > "$T/o"; has "$(cat "$T/o")" '下一步：/factory 开工'; ok "前面都好了，提示开工" $?; rm -rf $PL
( E="$H/assets/examples"; mkdir -p "$T/ex/.factory/plan" && cd "$T/ex" && git init -q && cp "$E"/define.md "$E"/worth.md "$E"/map.md "$E"/design.md "$E"/*.webp .factory/plan/ && cp "$E"/goal.md "$E"/versions.md .factory/ && for s in define worth map design; do bash "$F" stage $s || exit 1; done && bash "$F" goal ) > "$T/o" 2>&1; r=$?; ok "示例照着 fac stage 都过（模板改了示例要跟上） $(grep -v '写全了\|写清楚了' "$T/o" | head -3 | tr '\n' ' ')" $r
lost="$(python3 "$H/scripts/orphans.py" "$H")"; r=$?; ok "没有孤儿文件：每个文件都能从 SKILL.md、fac、快捷命令顺着引用找到 $(echo $lost)" $r
O="$T/orph"; mkdir -p "$O/references" "$O/scripts" "$O/assets/commands"; echo '照 references/a.md 做，别看 references/b.md.bak' > "$O/SKILL.md"; : > "$O/scripts/fac"; echo 1 > "$O/references/a.md"; echo 1 > "$O/references/b.md"; echo 1 > "$O/references/c.md"
[ "$(python3 "$H/scripts/orphans.py" "$O" | tr '\n' ' ')" = "references/b.md references/c.md " ]; ok "孤儿查得出：没人提的、只被更长路径蹭到的都算" $?
r=""; for s in define worth map design; do grep -qF "assets/examples/$s.md" "$H/references/plan/$s.md" || r+="$s "; done; for s in goal versions; do grep -qF "assets/examples/$s.md" "$H/references/start.md" || r+="$s "; done
[ -z "$r" ]; ok "每一步的做法里都写了它的示例在哪 $r" $?
TV=.factory/trial; mkdir -p $TV; awk '/^\| 写好了 \|$/{print (n++ ? "| v2 | 没开始 |" : "| v1 | 在做 |"); next} 1' .factory/versions.md > "$T/tv" && cp "$T/tv" .factory/versions.md; bash "$F" trial >/dev/null 2>&1; a=$?
cp "$H/assets/templates/trial.md" $TV/v1.md; bash "$F" trial >/dev/null 2>&1; b=$?; awk '/^</{print "写好了"; next} /^> 例：/{next} /^\| </{print "| 写好了 |"; next} 1' "$H/assets/templates/trial.md" > $TV/v1.md; bash "$F" trial > "$T/o" 2>&1; c=$?
sed 's/^| 写好了 |$/| T01 | 连点出两单，还没复验过 | 逻辑 | 中 | 住户#1 | 已修 |/' $TV/v1.md > "$T/tv" && cp "$T/tv" $TV/v1.md; bash "$F" trial >/dev/null 2>&1 && c=0
sed 's/已修 |$/复验过 |/' $TV/v1.md > "$T/tv" && cp "$T/tv" $TV/v1.md; bash "$F" trial >/dev/null 2>&1 && c=0; echo '找出 1 条，没回' >> $TV/v1.md; bash "$F" trial >/dev/null 2>&1 && c=0; echo '12-12 说过，没回' >> $TV/v1.md; bash "$F" trial >/dev/null 2>&1; d=$?; bash "$F" trial ../x >/dev/null 2>&1; e=$?
[ $a -ne 0 ] && [ $b -ne 0 ] && [ $c -ne 0 ] && has "$(cat "$T/o")" 没复验 && [ $d = 0 ] && [ $e -ne 0 ]; ok "发版前体验：没清单、没填完、没复验、没写哪天告诉用户的都不过" $?; rm -rf $TV .factory/versions.md
mkdir -p "$T/cmd/commands"; echo 我的 > "$T/cmd/commands/factory-map.md"; (cd / && CLAUDE_CONFIG_DIR="$T/cmd" bash "$F" commands) > "$T/o"; C="$T/cmd/commands"
[ "$(ls "$C" | wc -l | tr -d ' ')" = 6 ] && [ "$(cat "$C/factory-map.md")" = 我的 ] && grep -qF "$H/references/plan/define.md" "$C/factory-define.md" && CLAUDE_CONFIG_DIR="$T/cmd" bash "$F" commands --rm >/dev/null && [ "$(ls "$C")" = factory-map.md ]; ok "快捷命令装得上、拿得掉，不动你自己的" $?
# Codex 主管也可以通过软链接使用。不能读 Claude 历史、写 Claude 命令或把空记录当成核对过。
mkdir -p "$HOME/.agents/skills"; ln -s "$H" "$HOME/.agents/skills/factory"; CX="$HOME/.agents/skills/factory/fac"
(
  export CLAUDE_CONFIG_DIR="$T/untouched" FAC_UPDATE_CHECK=off
  bash "$CX" init && bash "$CX" health > "$T/health" && ! grep -q '快捷命令还没装' "$T/health" &&
    bash "$CX" stage | grep -Fq '$factory 定义业务' && [ ! -e "$CLAUDE_CONFIG_DIR" ]
) > "$T/o" 2>&1; ok "Codex 软链接入口、初始化、健康检查和步骤提示" $?
! bash "$CX" said > "$T/o" 2>&1 && [ ! -e _tmp/factory/last-said ] && ! bash "$CX" skills >> "$T/o" 2>&1 &&
  bash "$CX" said --reviewed && [ -s _tmp/factory/last-said ]; ok "Codex 主管自己核对用户纠正" $?
mkdir -p "$HOME/.claude/skills"; ln -s ../../.agents/skills/factory "$HOME/.claude/skills/factory"
bash "$HOME/.claude/skills/factory/fac" stage | grep -Fq '/factory-define' && CLAUDECODE=1 bash "$CX" stage | grep -Fq '/factory-define' && ln -s "$HOME" "$T/homelink" && HOME="$T/homelink" bash "$CX" stage | grep -Fq '$factory' && rm "$T/homelink"; ok "npx skills 的装法（正本在 ~/.agents、软链接给 Claude）下，Claude 不被认成 Codex" $?
rm -f "$HOME/.claude/skills/factory"
rm -f _tmp/factory/last-said "$HOME/.agents/skills/factory"
printf '# 某处不对\n## 现象\nx\n## 判断\nx\n## 建议改法\nx\n## 怎么算修好\nx\n## 来源\n12-12\n' > "$T/iss"; bash "$F" issue "$T/iss" > "$T/o" 2>&1 && grep -q -- '--send' "$T/o" && grep -q '工厂 ' "$T/o"; a=$?
sed '/## 来源/,$d' "$T/iss" > "$T/iss2"; bash "$F" issue "$T/iss2" >/dev/null 2>&1; b=$?; { cat "$T/iss"; echo '日志在 /home/me/proj/x.log'; } > "$T/iss3"; bash "$F" issue "$T/iss3" >/dev/null 2>&1; c=$?
lk=""; for x in 'token: github_pat_11ABCDEFG0123456789abcdef' 'AKIA''ABCDEFGHIJKLMNOP' '-----BEGIN OPENSSH PRIVATE KEY-----' '连到 192.168.1.20 上' 'password=hunter22' 'ASIA''ABCDEFGHIJKLMNOP' '在 fd12:3456::1 上' '连 fe80::1.' '是 fd00::.' '是 fd00:::' '是 fd00:abcd:::' '连 fd00::1:'; do { cat "$T/iss"; echo "$x"; } > "$T/iss4"; bash "$F" issue "$T/iss4" >/dev/null 2>&1 && lk+="$x "; done
mkdir -p "$HOME/.config/factory"; printf '\n\n' > "$HOME/.config/factory/project-terms"; bash "$F" issue "$T/iss" >/dev/null 2>&1 || lk+="空词表误报 "; rm -f "$HOME/.config/factory/project-terms"
[ $a = 0 ] && [ $b -ne 0 ] && [ $c -ne 0 ] && [ -z "$lk" ]; ok "提 issue：少一节、没脱敏（路径、密钥、私钥、内网地址）的不让发，默认只预览不发 $lk" $?
( unset FAC_ENGINES; export FAC_HOME="$T/newuser"; mkdir -p "$FAC_HOME"; cp -r "$EN" "$FAC_HOME/"; bash "$F" health 2>&1 | grep -q '第一次用' && bash "$F" agents use enga nosuch >/dev/null 2>&1; [ $? -ne 0 ] && bash "$F" agents use enga engb >/dev/null && grep -qx 'FAC_ENGINES=enga engb' "$FAC_HOME/config" && ! bash "$F" health 2>&1 | grep -q '第一次用' ); ok "新用户第一次用先列资源，用户定了用哪些才记下" $?
FAC_ENGINES='enga enga unknown' bash "$F" agents > "$T/o" && grep -q '没有启动脚本' "$T/o" && grep -q '不足两家' "$T/o"; ok "重复和缺失的工人不凑数" $?
echo "== 闸门（续）"

[ "$(bash "$F" next 验收 --not engb | cut -d" " -f1)" = enga ]; ok "next 会避开作者那家" $?
bash "$F" 没这个 > "$T/o" 2>&1; a=$?; bash "$F" wt > "$T/o2" 2>&1; b=$?; bash "$F" hold 没有 条件 >/dev/null 2>&1; c=$?; bash "$F" run engb j1 "$X" 60 作着 >/dev/null 2>&1; d=$?; [ $a -ne 0 ] && [ $b -ne 0 ] && [ $c -ne 0 ] && [ $d -ne 0 ] && has "$(cat "$T/o2")" '用法：fac wt'; ok "敲错命令、参数、路径、角色都报错" $?
bash "$F" run 没这家 j1 "$X" 60 > "$T/o" 2>&1; has "$(cat "$T/o")" 没有这家工人; ok "没接的工人说清怎么接" $?
mkdir -p "$T/keep"; bads=""; for j in ../../keep ../x .x; do bash "$F" run engb "$j" "$X" 60 > "$T/o" 2>&1 && bads+="$j "; has "$(cat "$T/o")" 活名不对 || bads+="$j "; done; for c in "accept ../x enga $X" "go engb ../x $X" "fits local ../x" "plan ../x engb" "ready ../x" "receipt $X ../x"; do bash "$F" $c > "$T/o" 2>&1 && bads+="[$c] "; has "$(cat "$T/o")" 活名不对 || bads+="[$c] "; done
bash "$F" plan 中文-活_1 engb 审查 > "$T/o" 2>&1; has "$(cat "$T/o")" 活名不对 && bads+=正常名被拦; [ -z "$bads" ] && [ -d "$T/keep" ]; ok "活名带 / 或 .. 会报错，不会删到别处 $bads" $?
# 探远程机的 ssh 不能吃掉 hosts 后面的行（替身没带 -n 就读光标准输入，和真 ssh 一样）
CF="$HOME/.config/factory"; mkdir -p "$CF/ext" "$T/sbin"; cat > "$T/sbin/ssh" <<'E'
#!/usr/bin/env bash
nf=0; last=""; for a in "$@"; do [ "$a" = "-n" ] && nf=1; last="$a"; done
tgt="${@:(-2):1}"; echo "$tgt nf=$nf" >> "$SSH_MINI_LOG"
[ "$nf" = 0 ] && cat >/dev/null 2>&1 || true
printf 'FACPROBE1 os=linux arch=x86_64 cpu=4 memtot=8 memfree=8 loadfree=4 steal=0 yieldfree=ok diskfree=40 net=ok node=ok java=ok python3=ok docker=no chrome=no cli.engb=yes cli.devin=no cli.zcode=no cli.agy=no cli.codex=no cli.pi=no\n'
E
chmod +x "$T/sbin/ssh"; printf 'fh engb
fh2 engb
' > "$CF/hosts"; : > "$CF/ext/remote.sh"; export SSH_MINI_LOG="$T/sshmini-log"; : > "$SSH_MINI_LOG"
PATH="$T/sbin:$PATH" bash "$F" plan j1 engb 审查 > "$T/o" 2>&1; has "$(cat "$T/o")" '远程 fh2：' && ! grep '^远程 fh2' "$T/o" | grep -q '连不上' && [ "$(wc -l < "$SSH_MINI_LOG" | tr -d " ")" -ge 2 ] && ! grep -q 'nf=0' "$SSH_MINI_LOG"; ok "登记了几台远程就探几台" $?; rm -f "$CF/hosts" "$CF/ext/remote.sh"

# 主检出读的 .factory 必须就是主线那份：三种不一致，health 报、land 拦，写理由才过；只有清单里的运行态（queue、pump）不算
SVR="$PWD"
sync_setup() {
  rm -rf "$T/fs.git" "$T/fs" "$T/fs-up"
  git init -q --bare "$T/fs.git"; git clone -q "$T/fs.git" "$T/fs" 2>/dev/null; cd "$T/fs" || exit 2
  if [ "${1:-}" = ignoreall ]; then printf '_tmp/\n.factory/\n' > .gitignore; else printf '_tmp/\n.factory/local.tmp\n' > .gitignore; fi; mkdir -p .factory
  printf 'FAC_CHECK=true\n' > .factory/config
  cat > .factory/land <<'E'
#!/usr/bin/env bash
git -C "$1" push -q origin "HEAD:main"
E
  chmod +x .factory/land
  [ "${1:-}" = noskill ] || { mkdir -p .agents/skills/verify-x; echo x > .agents/skills/verify-x/SKILL.md; }
  awk '/^>/{next} /^<.*>$/{print "写好了"; next} 1' "$H/assets/templates/goal.md" > .factory/goal.md
  git add -A; git commit -qm init; git push -q origin HEAD:main; git fetch -q origin
  bash "$F" wt x >/dev/null 2>&1; echo x > _tmp/wt-x/x; git -C _tmp/wt-x add x; git -C _tmp/wt-x commit -qm x
  bash "$F" receipt wt-x --user 看过了 >/dev/null 2>&1; date +%s > _tmp/factory/last-sweep
  mkdir -p _tmp/factory/sj; printf '资源：cpu=0.1 mem=0.1。\n# 任务\n' > _tmp/factory/sj/brief.md; echo 正文 > "$T/sync-body"
}
sync_expect() {
  bash "$F" health > "$T/o" 2>&1; h=$?; has "$(cat "$T/o")" "$1"; a=$?
  bash "$F" land _tmp/wt-x 标题 "$T/sync-body" > "$T/o2" 2>&1; l=$?; has "$(cat "$T/o2")" '主检出的 .factory'; b=$?
  FAC_FACTORY_MISMATCH=试 bash "$F" land _tmp/wt-x 标题 "$T/sync-body" > "$T/o3" 2>&1; r=$?; grep -q 项目配置不一致 _tmp/factory/bypass.tsv; g=$?; bash "$F" gates 2>/dev/null | grep -q '^项目配置	'; p=$?
  [ $h -ne 0 ] && [ $a = 0 ] && [ $l -ne 0 ] && [ $b = 0 ] && [ $r = 0 ] && [ $g = 0 ] && [ $p = 0 ]
}
sync_setup; mkdir -p .factory/queue/rt .factory/pump; echo x > .factory/queue/rt/brief.md; echo x > .factory/pump/state.json
bash "$F" health > "$T/o" 2>&1; a=$?; ! grep -q '主检出的 .factory' "$T/o"; b=$?; FAC_LOCAL_RUN=on bash "$F" run engb sj _tmp/wt-x 60 作者 >/dev/null 2>&1; c=$?; bash "$F" land _tmp/wt-x 标题 "$T/sync-body" >/dev/null 2>&1; d=$?
[ $a = 0 ] && [ $b = 0 ] && [ $c = 0 ] && [ $d = 0 ]; ok ".factory 和主线一致时不报不拦；queue、pump 运行态不算没入库（${a}${b}${c}${d}）" $?
sync_setup; echo x > .factory/local.tmp; sync_expect '没进主线提交'; ok "被 .gitignore 排除的非运行态 .factory 文件照样算没入库（退回豁免忽略文件这条红）" $?
sync_setup ignoreall; sync_expect '先去掉忽略规则'; ok ".factory 被 .gitignore 整个忽略、从没入库：health 报先去掉忽略规则，land 拒" $?
sync_setup; git checkout -q -b side
bash "$F" run engb sj _tmp/wt-x 60 作者 > "$T/ro" 2>&1; rr=$?; has "$(cat "$T/ro")" '主检出的 .factory'; ra=$?; FAC_FACTORY_MISMATCH=试 FAC_LOCAL_RUN=on bash "$F" run engb sj _tmp/wt-x 60 作者 >/dev/null 2>&1; rg=$?
[ $rr -ne 0 ] && [ $ra = 0 ] && [ $rg = 0 ]; ra=$?; sync_expect '切回 main'; rb=$?; [ $ra = 0 ] && [ $rb = 0 ]; ok "主检出在别的分支：health 报怎么切回，派作者和 land 拦，写理由能过" $?
sync_setup; git checkout -q -b side; printf 'FAC_FACTORY_MISMATCH=永久\n' >> .factory/config
FAC_LOCAL_RUN=on bash "$F" run engb sj _tmp/wt-x 60 作者 > "$T/ro" 2>&1; rr=$?; has "$(cat "$T/ro")" '主检出的 .factory'; ra=$?
FAC_FACTORY_MISMATCH=一次 FAC_LOCAL_RUN=on bash "$F" run engb sj _tmp/wt-x 60 作者 >/dev/null 2>&1; rg=$?
[ $rr -ne 0 ] && [ $ra = 0 ] && [ $rg = 0 ]; ok ".factory/config 里的 FAC_FACTORY_MISMATCH 不放行；只有这一次命令行环境变量放行" $?
sync_setup; echo x > .factory/new.md; sync_expect '没进主线提交'; ok ".factory 有没入库的文件：health 报提交 .factory，land 拦，写理由能过" $?
sync_setup; git clone -q "$T/fs.git" "$T/fs-up"; cd "$T/fs-up" || exit 2; echo up > .factory/upstream.md; git add -A; git commit -qm upstream; git push -q origin HEAD:main; cd "$T/fs" || exit 2
sync_expect '拉最新'; ok ".factory 和远端不一致：health 报拉最新，land 拦，写理由能过" $?
git fetch -q origin; git remote set-url origin "$T/no-such-remote"; bash "$F" health > "$T/o" 2>&1; a=$?; ! grep -q '主检出的 .factory' "$T/o"; b=$?; [ $a = 0 ] && [ $b = 0 ]; ok "远端拿不到时跳过和远端一致这一项，不拿旧缓存报错" $?
sync_setup noskill; git clone -q "$T/fs.git" "$T/fs-up"; cd "$T/fs-up" || exit 2; mkdir -p .agents/skills/verify-x; echo x > .agents/skills/verify-x/SKILL.md; git add -A; git commit -qm verifier; git push -q origin HEAD:main; cd "$T/fs" || exit 2
bash "$F" health > "$T/o" 2>&1; a=$?; grep -q '主检出落后' "$T/o"; b=$?; ! grep -q '还没有验收 skill' "$T/o"; c=$?; [ $a -ne 0 ] && [ $b = 0 ] && [ $c = 0 ]; ok "主线上已有验收 skill、主检出落后时，health 不说没有，说主检出落后" $?
sync_setup noskill; git rm -rq .factory; git commit -qm nofactory; git push -q origin HEAD:main; git fetch -q origin
rm -rf "$T/fs-up"; git clone -q "$T/fs.git" "$T/fs-up"; cd "$T/fs-up" || exit 2; mkdir -p .agents/skills/verify-x; echo x > .agents/skills/verify-x/SKILL.md; git add -A; git commit -qm verifier; git push -q origin HEAD:main; cd "$T/fs" || exit 2
bash "$F" health > "$T/o" 2>&1; a=$?; grep -q '主检出落后' "$T/o"; b=$?; ! grep -q '还没有验收 skill' "$T/o"; c=$?; [ $a -ne 0 ] && [ $b = 0 ] && [ $c = 0 ]; ok "没有 .factory 的项目判断验收 skill 前也先 fetch，主检出落后不说没有" $?
git checkout -q -b side; bash "$F" health > "$T/o" 2>&1; ! grep -q '主检出的 .factory' "$T/o"; ok "没有 .factory 的项目停在别的分支也不受这道闸影响" $?
sync_setup; FAC_BASE=nosuch bash "$F" health > "$T/o" 2>&1; a=$?; grep -q '可能拼错，本地和远端都没有 nosuch' "$T/o"; b=$?; [ $a -ne 0 ] && [ $b = 0 ]; ok "FAC_BASE 写成不存在的分支：health 提示可能拼错" $?
FAC_BASE=nosuch bash "$F" run engb sj _tmp/wt-x 60 作者 > "$T/o" 2>&1; a=$?; grep -q '可能拼错，本地和远端都没有 nosuch' "$T/o"; b=$?; grep -q '切回 nosuch' "$T/o"; c=$?; [ $a -ne 0 ] && [ $b = 0 ] && [ $c != 0 ]; ok "FAC_BASE 拼错时派作者的拒绝也说可能拼错，不叫人切回不存在的分支" $?
cd "$SVR" || exit 2

land() { bash "$F" land "$X" 标题 "$T/body" > "$T/o" 2>&1; }
land; has "$(cat "$T/o")" 没有验收回执; ok "没验收不合" $?
mkdir -p _tmp/factory/a1; printf '# 验收\n资源：cpu=0.1 mem=0.1。\n需要：无界面\n' > _tmp/factory/a1/brief.md
acc() { FAKE_VERDICT="$1" bash "$F" accept a1 "$2" "$X" 60 > "$T/o" 2>&1; }
rcp() { bash "$F" receipt "$X" "$@" > "$T/o" 2>&1; }
# 验收任务书没写界面要不要、项目也没声明：fac accept 不建验收工作树、不派、不记回执，说清写哪一行
mkdir -p _tmp/factory/ax; printf '# 验收\n资源：cpu=0.1 mem=0.1。\n' > _tmp/factory/ax/brief.md
FAC_AUTHOR=enga bash "$F" accept ax enga "$X" 60 > "$T/o" 2>&1; a=$?
[ "$a" = 2 ] && has "$(cat "$T/o")" '验收任务书必须写“需要：界面验收”或“需要：无界面”其中之一' && [ ! -e _tmp/wt-acc-ax ] && [ ! -e _tmp/factory/ax/accept.tsv ] && ! grep -q ax _tmp/factory/accepts.tsv 2>/dev/null; b=$?
[ "$a" = 2 ] && [ "$b" = 0 ] || { echo "--二选一缺失 rc=$a--"; cat "$T/o"; }; rm -rf _tmp/factory/ax _tmp/wt-acc-ax; git branch -D acc/ax >/dev/null 2>&1
[ "$a" = 2 ] && [ "$b" = 0 ]; ok "验收任务书没写界面要不要、项目 .factory/config 也没声明：fac accept 不派，提示写“需要：界面验收”或“需要：无界面”" $?
rcp a1; [ $? -ne 0 ]; ok "没派过验收，开不了回执" $?
rcp VERIFIED "$T/body"; [ $? -ne 0 ]; ok "主幕僚不能自己记一张" $?
acc VERIFIED engb; has "$(cat "$T/o")" 就是作者; ok "作者那家不能验" $?
acc INCONCLUSIVE enga; rcp a1; has "$(cat "$T/o")" INCONCLUSIVE; ok "INCONCLUSIVE 不算过" $?
FAKE_SAY='第 3 条没过。verdict：NOT_VERIFIED' bash "$F" accept a1 enga "$X" 60 > "$T/o" 2>&1; a="$(cut -f6 _tmp/factory/a1/accept.tsv)"; has "$(cat "$T/o")" 'verdict: No such file'; b=$?
[ "$a" = NOT_VERIFIED ] && [ $b != 0 ]; rcv=$?; [ $rcv = 0 ] || { echo "--verdict 回退 out--"; tail -5 "$T/o"; cat _tmp/factory/a1/accept.tsv; cat _tmp/factory/a1/out-enga/stdout.txt; }
ok "证据没带回来（工人在远处），结论从报告正文的 verdict 取，不报找不到文件" $rcv
# 上一轮审查的阻断和中，原样附进验收任务书（复审闸转交验收时，验收人要知道重跑哪些复现）：这条分支最近一轮审查的报告里，行首 [阻断]、[中] 的附上（带列表记号的也算），[低] 的不附。
# 上面两轮审的都是 j1，报告里没有阻断和中：这一节照写，说没有（负向核对：拿掉 accept 往 run 传 FAC_REVIEW_ITEMS 那一处，任务书里没有这一节，红）
cp _tmp/factory/reviews.tsv "$T/rev.bak"
has "$(cat _tmp/factory/a1/out-enga/got.md)" '上一轮审查报告（j1）里没有'; a=$?; [ "$(grep -c '^## 上一轮审查的阻断项，逐条重跑复现' _tmp/factory/a1/out-enga/got.md)" = 1 ]; b=$?
ok "上一轮审查报告里没有阻断和中：验收任务书里这一节照写，说没有，一节只出一遍（${a}${b}）" $(( a | b ))
mkdir -p _tmp/factory/rvb/out-enga; printf 'r9-bbbb\n' > _tmp/factory/rvb/round; printf 'r9-bbbb\n' > _tmp/factory/rvb/out-enga/round
printf '轮次：r9-bbbb\n看了全部\n[阻断] a.py:3 空输入 → 崩。跑 python a.py 空。加判空\n- [中] b.py:4 文案看错。截图对照\n[低] c.py:5 命名\n结论：NO\n' > _tmp/factory/rvb/out-enga/stdout.txt
printf 'factory-x\t%s\trvb\tNO\tx\t%s\n' "$(date -u +%FT%TZ)" "$(git -C "$X" rev-parse HEAD)" >> _tmp/factory/reviews.tsv
# 第 3 次不过：同一分支在 accepts.tsv 里已有 2 轮没过，再派先写 _tmp/factory/<活名>/premise.md 的共同前提；没写拦下、点出三条规矩（负向核对：拿掉 accept 里的 premise_gate 那一行，头一条照样派出去，红）
nb0="$(grep -c '"job":"a1"' _tmp/factory/tally.jsonl)"; na0="$(wc -l < _tmp/factory/accepts.tsv | tr -d ' ')"
acc VERIFIED enga; a=$?; has "$(cat "$T/o")" '共同前提闸：factory-x 已经 2 轮验收没过，这是第 3 次' && has "$(cat "$T/o")" '环境失败不算一轮' && has "$(cat "$T/o")" '常规测试不做耗时判断' && has "$(cat "$T/o")" '同处错两次换层' && has "$(cat "$T/o")" 'premise.md'; b=$?
[ "$a" = 2 ] && [ "$b" = 0 ] && [ "$(grep -c '"job":"a1"' _tmp/factory/tally.jsonl)" = "$nb0" ] && [ "$(wc -l < _tmp/factory/accepts.tsv | tr -d ' ')" = "$na0" ] && grep -q $'\t共同前提\tfactory-x$' _tmp/factory/blocked.tsv; ok "第 3 次验收没写共同前提：拦下不派、不记派工和轮次，点出三条规矩，说清写哪个文件（${a}${b}）" $?
printf '# 这几轮的共同前提\n前两轮都假定替身一定写 verdict。\n' > _tmp/factory/a1/premise.md
acc VERIFIED enga; a=$?; has "$(cat "$T/o")" '共同前提闸'; b=$?
bt='[阻断] a.py:3 空输入 → 崩。跑 python a.py 空。加判空'; zm='- [中] b.py:4 文案看错。截图对照'
grep -qF "$bt" _tmp/factory/a1/out-enga/got.md && grep -qF -- "$zm" _tmp/factory/a1/out-enga/got.md && ! grep -qF 'c.py:5' _tmp/factory/a1/out-enga/got.md; c=$?
ok "写了共同前提放行，三条规矩照点；上一轮审查的阻断和中（带列表记号的也算）原样附进验收任务书，[低] 的不附（${a}${b}${c}）" $(( a | b | c ))
# 上一轮审查完成后同名审查又被派（这一轮没跑完或还在跑）：上一轮的报告和令牌已经挪进 old/，当前 round 是新一轮的。reviews.tsv 记着完成那一轮的令牌，照它到 old/ 里找，
# 阻断和中照样附进验收任务书（负向核对：prev_review 退回只看当前 round、只查顶层 out-*，头一条红）；老记录没令牌的挑 old/ 里最新的一份；真找不到才说找不到
mv _tmp/factory/rvb/out-enga/stdout.txt _tmp/factory/rvb/out-enga/round "$T/"; mkdir -p _tmp/factory/rvb/out-enga/old/0101-000000; mv "$T/stdout.txt" "$T/round" _tmp/factory/rvb/out-enga/old/0101-000000/
printf 'r10-cccc\n' > _tmp/factory/rvb/out-enga/round; printf 'r10-cccc\n' > _tmp/factory/rvb/round
awk -F'\t' -v OFS='\t' '$1=="factory-x"&&$3=="rvb"{$7="r9-bbbb"} 1' _tmp/factory/reviews.tsv > "$T/rev2"; cp "$T/rev2" _tmp/factory/reviews.tsv
acc VERIFIED enga; a=$?; grep -qF "$bt" _tmp/factory/a1/out-enga/got.md && grep -qF -- "$zm" _tmp/factory/a1/out-enga/got.md && ! has "$(cat _tmp/factory/a1/out-enga/got.md)" '没找到上一轮审查报告'; b=$?
awk -F'\t' -v OFS='\t' '$1=="factory-x"&&$3=="rvb"{$7=""; NF=6} 1' _tmp/factory/reviews.tsv > "$T/rev2"; cp "$T/rev2" _tmp/factory/reviews.tsv
acc VERIFIED enga; c=$?; grep -qF "$bt" _tmp/factory/a1/out-enga/got.md && grep -qF -- "$zm" _tmp/factory/a1/out-enga/got.md; d=$?
[ "$a" = 0 ] && [ "$b" = 0 ] && [ "$c" = 0 ] && [ "$d" = 0 ]; ok "上一轮审查报告：同名审查被重派、报告挪进 old/ 以后照 reviews.tsv 记的令牌照样找得到，阻断和中不漏；老记录没令牌的挑最新的一份（${a}${b}${c}${d}）" $?
rm -f _tmp/factory/a1/premise.md; FAKE_VERDICT=VERIFIED FAC_NO_PREMISE=夹具里连着验 bash "$F" accept a1 enga "$X" 60 > "$T/o" 2>&1; a=$?; grep -q $'\t没写共同前提\tfactory-x\t夹具里连着验$' _tmp/factory/bypass.tsv; b=$?
ok "写了理由直接派：放行，理由进 bypass.tsv（${a}${b}）" $(( a | b ))
# 只数没过的：VERIFIED 的不算；行尾标了“环境失败”的也不算一轮（修环境重跑），没标的全算（负向核对：数轮次时不看结论、不看行尾的标记，头两条也被拦，红）
cp _tmp/factory/accepts.tsv "$T/acc.bak"; printf 't\tv\tfactory-x\te\tVERIFIED\nt\tv\tfactory-x\te\tVERIFIED\n' > _tmp/factory/accepts.tsv
acc VERIFIED enga; a=$?; ! has "$(cat "$T/o")" '共同前提闸'; printf 't\tv\tfactory-x\te\tNOT_VERIFIED\nt\tv\tfactory-x\te\tNOT_VERIFIED\t环境失败\n' > _tmp/factory/accepts.tsv
acc VERIFIED enga; b=$?; ! has "$(cat "$T/o")" '共同前提闸'; printf 't\tv\tfactory-x\te\tNOT_VERIFIED\n' >> _tmp/factory/accepts.tsv; acc VERIFIED enga; c=$?; has "$(cat "$T/o")" '共同前提闸'; d=$?
[ "$a" = 0 ] && [ "$b" = 0 ] && [ "$c" = 2 ] && [ "$d" = 0 ]; ok "数验收轮次只数没过的：VERIFIED 的不算，标了环境失败的不算，两轮没过才拦（${a}${b}${c}）" $?
cp "$T/acc.bak" _tmp/factory/accepts.tsv; printf '# 这几轮的共同前提\n自检后面的用例接着用这条分支验。\n' > _tmp/factory/a1/premise.md
# 共同前提绑轮次：放行时把“当时没过几轮”和 premise.md 的指纹记进 premise.tsv（按分支记）。之后又没过一轮，文件一个字没改就拦（第 4 次），改过才放行；第 5 次同理；
# 换个活名把旧文件原样拷过去也算原样；写了理由照旧放行、记 bypass.tsv（负向核对：premise_gate 退回只核“非空存在”，第 4 次、换活名两条红）
acc VERIFIED enga; a=$?; has "$(cat "$T/o")" '共同前提闸'; e=$?                                       # 第 3 次放行：记下当时 2 轮、这份文件的指纹
printf 't\tv\tfactory-x\te\tNOT_VERIFIED\n' >> _tmp/factory/accepts.tsv                                 # 第 3 次也没过
nb1="$(grep -c '"job":"a1"' _tmp/factory/tally.jsonl)"; acc VERIFIED enga; b=$?; has "$(cat "$T/o")" '又没过了 1 轮' && has "$(cat "$T/o")" '一个字没改' && ! has "$(cat "$T/o")" '还没写'; f=$?
[ "$b" = 2 ] && [ "$nb1" = "$(grep -c '"job":"a1"' _tmp/factory/tally.jsonl)" ] && grep -q $'\t共同前提\tfactory-x$' _tmp/factory/blocked.tsv; g=$?
mkdir -p _tmp/factory/a2; cp _tmp/factory/a1/brief.md _tmp/factory/a2/brief.md; cp _tmp/factory/a1/premise.md _tmp/factory/a2/premise.md   # 换个活名，旧文件原样拷过去
nb2="$(grep -c '"job":"a2"' _tmp/factory/tally.jsonl)"; FAKE_VERDICT=VERIFIED bash "$F" accept a2 enga "$X" 60 > "$T/o" 2>&1; c=$?; has "$(cat "$T/o")" '又没过了 1 轮' && [ "$nb2" = "$(grep -c '"job":"a2"' _tmp/factory/tally.jsonl)" ] && [ ! -e _tmp/factory/a2/accept.tsv ]; h=$?
rm -rf _tmp/factory/a2
printf '\n这次改了：第 3 次没过是因为任务书没写清要带令牌。\n' >> _tmp/factory/a1/premise.md                   # 照新没过的那一轮更新过
acc VERIFIED enga; d=$?; has "$(cat "$T/o")" '共同前提闸'; i=$?                                         # 第 4 次放行：记下 3 轮、新指纹
printf 't\tv\tfactory-x\te\tINCONCLUSIVE\n' >> _tmp/factory/accepts.tsv                                 # 第 4 次也没过
acc VERIFIED enga; j=$?; has "$(cat "$T/o")" '又没过了 1 轮'; k=$?                                       # 第 5 次：原样再派又拦
nb3="$(grep -c '"job":"a1"' _tmp/factory/tally.jsonl)"; FAKE_VERDICT=VERIFIED FAC_NO_PREMISE=第5次夹具 bash "$F" accept a1 enga "$X" 60 > "$T/o" 2>&1; l=$?
grep -q $'\t没写共同前提\tfactory-x\t第5次夹具$' _tmp/factory/bypass.tsv && [ "$l" = 0 ] && [ "$(grep -c '"job":"a1"' _tmp/factory/tally.jsonl)" = $((nb3+1)) ]; m=$?
[ "$a" = 0 ] && [ "$b" = 2 ] && [ "$c" = 2 ] && [ "$d" = 0 ] && [ "$j" = 2 ] && [ "${e}${f}${g}${h}${i}${k}${m}" = 0000000 ]; ok "共同前提绑轮次：第 3 次放行时记下没过几轮和文件指纹，第 3 次也没过后原样再派（第 4 次）拦下，更新过才放行，第 5 次同理；换活名拷旧文件一样拦；写了理由放行并记 bypass.tsv（${a}${b}${c}${d}${j}）" $?
cp "$T/acc.bak" _tmp/factory/accepts.tsv
# 这道闸验完了：后面的用例验的是 verdict 怎么核，同一条分支还会没过好几轮，每次派之前换一份共同前提（闸要求每多一轮没过就更新）
prem() { pc=$(( ${pc:-0} + 1 )); printf '# 这几轮的共同前提\n自检夹具：第 %s 次派验收，每派一次换一份。\n' "$pc" > _tmp/factory/a1/premise.md; }
acc() { prem; FAKE_VERDICT="$1" bash "$F" accept a1 "$2" "$X" 60 > "$T/o" 2>&1; }
# 找不到上一轮审查报告（这条分支没审过）：任务书里说一句，不拦（负向核对：找不到就拦，红）
grep -v $'^factory-x\t' _tmp/factory/reviews.tsv > "$T/rev"; cp "$T/rev" _tmp/factory/reviews.tsv   # 不接 &&：表里只有这条分支的行时 grep 一行没选中、退出 1，照换空表
acc VERIFIED enga; a=$?; has "$(cat _tmp/factory/a1/out-enga/got.md)" '没找到上一轮审查报告'; b=$?
cp "$T/rev.bak" _tmp/factory/reviews.tsv; rm -rf _tmp/factory/rvb; ok "找不到上一轮审查报告：验收任务书里说一句，照派不拦（${a}${b}）" $(( a | b ))
# 受控样板：.factory/config 写 FAC_SAMPLES=<项目根相对或绝对路径>，验收任务书头部列出来（只读）；路径不存在停下说清、不派（负向核对：拿掉 run 里那一行，头部没有这一行，红）
mkdir -p _tmp/samples; printf 'FAC_SAMPLES=_tmp/samples\n' > .factory/config; acc VERIFIED enga; a=$?
root="$(dirname "$(dirname "$(dirname "$(sed -n 's/^证据目录：//p' _tmp/factory/a1/out-enga/got.md | head -1)")")")"   # 证据目录往上三层是项目的 _tmp/
grep -qF "受控样板：$root/samples（只读，不改、不拷出仓库）" _tmp/factory/a1/out-enga/got.md && [ "$(grep -n '^受控样板：' _tmp/factory/a1/out-enga/got.md | cut -d: -f1)" -lt "$(grep -n -x -F '# 验收' _tmp/factory/a1/out-enga/got.md | cut -d: -f1)" ]; b=$?
printf 'FAC_SAMPLES=%s\n' "$root/samples" > .factory/config; acc VERIFIED enga; grep -qF "受控样板：$root/samples（只读，不改、不拷出仓库）" _tmp/factory/a1/out-enga/got.md; c=$?
printf 'FAC_SAMPLES=_tmp/no-such-samples\n' > .factory/config; nb0="$(grep -c '"job":"a1"' _tmp/factory/tally.jsonl)"; bash "$F" accept a1 enga "$X" 60 > "$T/o" 2>&1; d=$?; has "$(cat "$T/o")" '受控样板的路径不存在' && [ "$d" = 2 ] && [ "$(grep -c '"job":"a1"' _tmp/factory/tally.jsonl)" = "$nb0" ]; e=$?; d=0
rm -f .factory/config; acc VERIFIED enga; ! grep -q '^受控样板：' _tmp/factory/a1/out-enga/got.md; f=$?
ok "受控样板：项目根相对、绝对路径都写进验收任务书头部；路径不存在停下说清、不派；没设不写（${a}${b}${c}${d}${e}${f}）" $(( a | b | c | d | e | f ))
# 验收起止的负载记进证据目录 load.txt：时间、loadavg、核数、正在跑的 fac 活，起止各一条；结束时负载超过核数提醒、行尾记环境失败；工人没派出去也记（负向核对：拿掉 load_note 那两行，load.txt 不在，红）
mkdir -p _tmp/factory/slp; printf '# 任务\n资源：cpu=0.1 mem=0.1。\n' > _tmp/factory/slp/brief.md; FAKE_SLEEP=8 bash "$F" run engb slp "$X" 60 调研 >/dev/null 2>&1 &
for i in 1 2 3 4 5 6 7 8 9 10; do [ -f _tmp/factory/running/slp-engb ] && break; sleep 1; done
acc VERIFIED enga; wait; ev="$(ls -td _tmp/factory/a1/evidence-* | head -1)"
read -r badl _ < <(LC_ALL=C awk -F'\t' 'NF!=6||$2!="本机"||$4!~/^[0-9.]+ [0-9.]+ [0-9.]+$/||$5!~/^[0-9]+$/||$1=="开始"&&index($6,"slp（调研）")==0' "$ev/load.txt" | wc -l)   # load.txt 每行六段：起止、机器（本机验收是“本机”）、时间、loadavg、核数、在跑的活
[ "$(cut -f1 "$ev/load.txt" | tr '\n' ' ')" = "开始 结束 " ] && [ "$badl" -eq 0 ]; a=$?
! has "$(cat "$T/o")" '验收时机器忙'; b=$?
FAC_LOADAVG='9999 1 1' acc VERIFIED enga; has "$(cat "$T/o")" '验收时机器忙，结果可能受影响：结束时负载 9999' && has "$(cat "$T/o")" "核数 $(getconf _NPROCESSORS_ONLN)（本机）" && LC_ALL=C awk -F'\t' 'END{exit !($5=="VERIFIED" && $6=="环境失败")}' _tmp/factory/accepts.tsv; c=$?
# 环境失败只认 fac run 自己写下的原因，不按退出码一概而论：本地工人自己退 75 不算（工人契约只说失败退非零），照算一轮（负向核对：accept 退回 case "$rc" in 75|76|73，这条红）
FAKE_RC=75 acc VERIFIED enga; awk -F'\t' 'END{exit !($5=="VERIFIED" && $6=="")}' _tmp/factory/accepts.tsv && ! has "$(cat "$T/o")" '记了一笔环境失败'; d=$?
# fac 自己写下的原因之一：排队到点没派出去（placing 退 75、末行“没派出去：排队超过”）→ out 目录里有 envfail，记环境失败、不算一轮；没派出去就没有执行机，load.txt 的机器写“没派出去”、负载写“读不到”
# （负向核对：fac run 不写 envfail，这条红）
cp _tmp/factory/a1/brief.md "$T/a1brief"; printf '# 验收\n资源：cpu=99 mem=1。\n需要：无界面\n' > _tmp/factory/a1/brief.md; prem
env -u FAC_NO_QUEUE FAC_QUEUE_MAX=0 FAC_QUEUE_POLL=0.2 bash "$F" accept a1 enga "$X" 60 > "$T/o" 2>&1; e=$?; cp "$T/a1brief" _tmp/factory/a1/brief.md
[ "$e" = 1 ] && [ "$(cat _tmp/factory/a1/out-enga/rc)" = 75 ] && grep -q '^没派出去：排队超过 0 分钟，各处都放不下$' "$T/o" && [ -s _tmp/factory/a1/out-enga/envfail ] && has "$(cat "$T/o")" '记了一笔环境失败（排队超时没派出去：排队超过 0 分钟' && LC_ALL=C awk -F'\t' 'END{exit !($5=="INCONCLUSIVE" && $6=="环境失败")}' _tmp/factory/accepts.tsv; f=$?   # fac accept 自己的退出码：不是 VERIFIED 就是 1；工人的 75 在 rc 里
ev="$(ls -td _tmp/factory/a1/evidence-* | head -1)"; [ "$(cut -f1,2 "$ev/load.txt" | tr '\n\t' '  ')" = "开始 没派出去 结束 没派出去 " ] && [ "$(LC_ALL=C awk -F'\t' '$1=="结束"{print $4}' "$ev/load.txt")" = 读不到 ]; g=$?
[ $(( a | b | c | d | f | g )) = 0 ]; ok "验收起止各记一次负载进 load.txt（起止、机器、时间、loadavg、核数、在跑的 fac 活）；结束时执行机负载超过核数提醒、记环境失败。环境失败只认 fac 自己写下的原因：排队到点没派出去记、本地工人自己退 75 不记；没派出去的 load.txt 写“没派出去”“读不到”（${a}${b}${c}${d}${f}${g}）" $?
# 远程验收的 load.txt：远程那台自己记的两行原样抄进来，没带回来的行写“读不到”，不拿主控机的顶替（真远程那一段另验；负向核对：load_lines 缺行时不补“读不到”，这条红）
ll="$(d="$(mktemp -d)"; mkdir -p "$d/ro" "$d/ev"; printf '开始\tfh\t2026-01-01T00:00:00Z\t9.5 1 1\t4\t在跑的 fac 活：远程机上看不到\n' > "$d/ro/load.txt"
bash -c "$(sed -n '/^load_lines() {/,/^}/p' "$H/scripts/fac")
load_lines \"\$1/ev\" \"\$1/ro\" fh host \"\$2\" \"\$3\"; cat \"\$1/ev/load.txt\"; rm -rf \"\$1\"" _ "$d" $'t0\t1 1 1\t8\t无' $'t1\t1 1 1\t8\t无')"
[ "$(printf '%s\n' "$ll" | cut -f1,2,4 | tr '\n\t' '  ')" = "开始 fh 9.5 1 1 结束 fh 读不到 " ]; ok "远程验收的 load.txt：远程自己记的行原样抄进来，没带回来的行写“读不到”，不拿主控机的顶替 $ll" $?
rm -rf _tmp/factory/slp
FAKE_RC=3 acc VERIFIED enga; rcp a1; has "$(cat "$T/o")" 没跑完; ok "验收人跑挂了不算过" $?
FAKE_NOEV=1 acc VERIFIED enga; rcp a1; has "$(cat "$T/o")" 没留下证据; ok "没证据不算过" $?
FAKE_REAL=真机试登录 acc VERIFIED enga; [ -s _tmp/factory/holds/factory-x ]; ok "替身验不出的自动挂成条件" $?
# fac accept 机器核 verdict（references/acceptance.md「fac accept 怎么核」）。任务书头部写这一轮的令牌和证据目录的绝对路径
evd="$(sed -n 's/^证据目录：//p' _tmp/factory/a1/out-enga/got.md | head -1)"; grep -q '^轮次：r[0-9]*-' _tmp/factory/a1/out-enga/got.md && case "$evd" in "$PWD"/_tmp/factory/a1/evidence-*|"$(pwd -P)"/_tmp/factory/a1/evidence-*) ;; *) false;; esac && [ -d "$evd" ]; ok "验收任务书头部写了这一轮的令牌和证据目录的绝对路径 $evd" $?
# 没带这一轮令牌的 verdict 不算：带别的轮的令牌、没带令牌，都记 INCONCLUSIVE 并说为什么（负向核对：拿掉 accept 里查令牌那一段，前两条仍判 VERIFIED，红）
FAKE_NOTOK=1 acc VERIFIED enga; p="$(cut -f6 _tmp/factory/a1/accept.tsv)"; has "$(cat "$T/o")" '没带这一轮的令牌'; q=$?; FAKE_NOTOK=none acc VERIFIED enga; r="$(cut -f6 _tmp/factory/a1/accept.tsv)"; [ "$p" = INCONCLUSIVE ] && [ "$q" = 0 ] && [ "$r" = INCONCLUSIVE ]; ok "verdict 带别的轮的令牌、没带令牌：不算这一轮的，记 INCONCLUSIVE（${p}、${r}）" $?
# VERIFIED 还要体检退出码是 0：不是 0、没写都降成 INCONCLUSIVE；NOT_VERIFIED 写了非 0 照收（负向核对：拿掉查体检那一段，前两条仍判 VERIFIED，红）
FAKE_CHECK=2 acc VERIFIED enga; p="$(cut -f6 _tmp/factory/a1/accept.tsv)"; has "$(cat "$T/o")" '体检退出码是 2，不是 0'; q=$?; FAKE_CHECK=none acc VERIFIED enga; r="$(cut -f6 _tmp/factory/a1/accept.tsv)"; has "$(cat "$T/o")" '没写体检的退出码'; s2=$?
FAKE_CHECK=1 acc NOT_VERIFIED enga; t="$(cut -f6 _tmp/factory/a1/accept.tsv)"; [ "$p" = INCONCLUSIVE ] && [ "$q" = 0 ] && [ "$r" = INCONCLUSIVE ] && [ "$s2" = 0 ] && [ "$t" = NOT_VERIFIED ]; ok "VERIFIED 但体检退出码不是 0、没写：降成 INCONCLUSIVE；NOT_VERIFIED 不降（${p}、${r}、${t}）" $?
# 写了没走到的地图行：照收 VERIFIED，每行挂成合并前条件（负向核对：拿掉 vskip 那一行，holds 里没有这一行，红）
FAKE_SKIP='下单｜小程序入口' acc VERIFIED enga; p="$(cut -f6 _tmp/factory/a1/accept.tsv)"; grep -qx '没走到的功能地图行：下单｜小程序入口' _tmp/factory/holds/factory-x; q=$?; [ "$p" = VERIFIED ] && [ "$q" = 0 ]; ok "verdict 写了没走到的地图行：照收 VERIFIED，每行挂成合并前条件" $?
# verdict 找两处：写进被验收的工作树 _tmp/evidence 也收得到，搬进证据目录并说一声（负向核对：pick_verdict 不看被验收的工作树，红）
FAKE_EVD="$X/_tmp/evidence" acc VERIFIED enga; p="$(cut -f6 _tmp/factory/a1/accept.tsv)"; has "$(cat "$T/o")" '已搬进证据目录'; q=$?; [ "$(cut -f7 _tmp/factory/a1/accept.tsv)" -ge 1 ] && [ "$p" = VERIFIED ] && [ "$q" = 0 ]; ok "verdict 写在被验收的工作树 _tmp/evidence：搬进证据目录、说一声，照收" $?
# 上一轮留在被验收的工作树里的 verdict（旧令牌），这一轮验收人没写 verdict：不能拿它顶（负向核对：同查令牌那一段）
acc "" enga; p="$(cut -f6 _tmp/factory/a1/accept.tsv)"; has "$(cat "$T/o")" '没带这一轮的令牌'; q=$?; [ "$p" = INCONCLUSIVE ] && [ "$q" = 0 ]; ok "上一轮留下的 verdict 不算这一轮的：这一轮没写就记 INCONCLUSIVE" $?
# must-real.txt 不论结论是什么都挂成合并前条件，放在证据子目录里的也挂（负向核对：只收顶层的 must-real.txt，红）
FAKE_SUB=sub FAKE_REAL=真机再走一遍 acc NOT_VERIFIED enga; p="$(cut -f6 _tmp/factory/a1/accept.tsv)"; grep -qx '真机再走一遍' _tmp/factory/holds/factory-x; q=$?; [ "$p" = NOT_VERIFIED ] && [ "$q" = 0 ]; ok "must-real.txt 不论结论是什么都挂成合并前条件，证据子目录里的也挂" $?
FAKE_SKIP='下单｜小程序入口' acc VERIFIED enga; [ "$(cut -f6 _tmp/factory/a1/accept.tsv)" = VERIFIED ]; ok "照规矩写的 VERIFIED 收得到" $?
grep -q 验收守则 _tmp/factory/a1/out-enga/got.md; ok "验收人拿到守则" $?
[ "$(git -C _tmp/wt-acc-a1 rev-parse HEAD)" = "$(git -C "$X" rev-parse HEAD)" ]; ok "验的是作者那份提交" $?
rcp a1; ok "真验过的能开回执" $?
# 同一轮出现两种结论不放行，取最差的（NOT_VERIFIED > INCONCLUSIVE > VERIFIED），说明“结论冲突”：同一份 verdict 里先写 VERIFIED 后写 NOT_VERIFIED；
# 顶层 VERIFIED、证据子目录里带同一轮令牌的 NOT_VERIFIED（或 INCONCLUSIVE）；报告正文里先后写了两种。只认带这一轮令牌的 verdict，别的轮留下的不进来
# （负向核对：拿掉 accept 里查冲突那一段，头两条仍判 VERIFIED，红）
# 同一份里两个词的走 accv，不走 acc：acc 会把 FAKE_VERDICT 换成自己的第一个参数
accv() { prem; FAKE_VERDICT="$1" bash "$F" accept a1 enga "$X" 60 > "$T/o" 2>&1; }
accv $'VERIFIED\nNOT_VERIFIED'; p="$(cut -f6 _tmp/factory/a1/accept.tsv)"; has "$(cat "$T/o")" '结论冲突'; q=$?
FAKE_SUBV=NOT_VERIFIED acc VERIFIED enga; r="$(cut -f6 _tmp/factory/a1/accept.tsv)"; has "$(cat "$T/o")" '结论冲突'; s2=$?
FAKE_SUBV=INCONCLUSIVE acc VERIFIED enga; t="$(cut -f6 _tmp/factory/a1/accept.tsv)"
rm -rf "$X/_tmp/evidence"   # 被验收的工作树里上一轮留下的 verdict 先清掉：留着它，就不去报告正文里取结论
FAKE_SAY=$'先 verdict：NOT_VERIFIED，重跑后 verdict：VERIFIED' acc "" enga; u="$(cut -f6 _tmp/factory/a1/accept.tsv)"; has "$(cat "$T/o")" '结论冲突'; s3=$?
[ "$p" = NOT_VERIFIED ] && [ "$q" = 0 ] && [ "$r" = NOT_VERIFIED ] && [ "$s2" = 0 ] && [ "$t" = INCONCLUSIVE ] && [ "$u" = NOT_VERIFIED ] && [ "$s3" = 0 ]; ok "同一轮出现两种结论（同一份里、顶层和证据子目录、报告正文）：不放行，取最差的，说明结论冲突（${p}、${r}、${t}、${u}）" $?
# verdict 只认行首的结论词：说明句里提到别的结论词不算冲突（负向核对：vwords 改回“整词出现就算”，红）
vw="$(bash -c "$(sed -n '/^vwords() {/p' "$H/scripts/fac")"'; d=$(mktemp -d); printf "VERIFIED\n说明：上一轮是 NOT_VERIFIED，这轮修好了\n" > "$d/a"; vwords "$d/a"; rm -rf "$d"')"; [ "$vw" = VERIFIED ]; ok "verdict 说明句里提到别的结论词不算冲突，只认行首的（${vw}）" $?
accv $'VERIFIED\n再说一遍：VERIFIED'; w="$(cut -f6 _tmp/factory/a1/accept.tsv)"; ! has "$(cat "$T/o")" '结论冲突' && [ "$w" = VERIFIED ]; ok "同一轮写的都是同一个结论词（写了两遍）不算冲突，照收" $?
bash "$F" hold "$X" --done 试过了 >/dev/null
bash "$F" hold "$X" 实机走一遍 >/dev/null; land; has "$(cat "$T/o")" 有条件没兑现; ok "答应过的条件没兑现不合" $?
bash "$F" hold "$X" --done 走过了 >/dev/null
# fac health 把挂着的几条条件接成一行，用全角分号隔开：tr 按字节切，三字节的全角分号只剩头一个字节，是乱码（负向核对：换回 tr '\n' '；'，这行对不上，红）
bash "$F" hold "$X" 实机下单 >/dev/null; bash "$F" hold "$X" 再看一眼退款 >/dev/null
[ "$(bash "$F" health 2>/dev/null | grep '^挂着的条件：factory-x：')" = "挂着的条件：factory-x：实机下单；再看一眼退款" ]; ok "fac health 挂着的几条条件接成一行，全角分号不乱码" $?
bash "$F" hold "$X" --done 自检挂的，清掉 >/dev/null
echo 0 > _tmp/factory/last-sweep; land; has "$(cat "$T/o")" 园丁门禁; ok "没巡园不合" $?; date +%s > _tmp/factory/last-sweep
FAC_FORGE=github FAKE_MAIN=failure land; has "$(cat "$T/o")" "主线 CI 是红的"; ok "主线红不合" $?
land; has "$(cat "$T/o")" .factory/land; ok "没接代码平台时说清怎么接" $?
printf '#!/usr/bin/env bash\ngit -C "$1" push -q origin "HEAD:main"\n' > .factory/land; chmod +x .factory/land; commit_factory
echo 'FAC_CHECK=false' > .factory/config; commit_factory; land; has "$(cat "$T/o")" 全新检出里没过; ok "全新检出没过不合" $?
echo 'FAC_CHECK=test -f x' > .factory/config; commit_factory; echo $(( $(date +%s) + 5 )) > _tmp/factory/last-sweep
# 主线往前走一步再变基：改动内容没变，回执仍有效
echo b > b; git add b; git commit -qm b; git push -q origin HEAD:main; git fetch -q
git -C "$X" -c user.name=Ubuntu commit -q --amend --no-edit --reset-author; land; has "$(cat "$T/o")" 署名不对; rcsg=$?; [ $rcsg = 0 ] || { echo "--署名 land out--"; cat "$T/o"; git -C "$X" log --format='%an <%ae>' origin/main..HEAD 2>&1 | head -3; }
ok "机器默认署名不合" $rcsg
git -C "$X" commit -q --amend --no-edit --reset-author; git branch feat/under factory/x; land; has "$(cat "$T/o")" 叠在没合的分支上; ok "叠分支不合" $?; git branch -qD feat/under
(if command -v flock >/dev/null 2>&1; then flock 9; sleep 4; else python3 -c 'import fcntl,time; fcntl.flock(9, fcntl.LOCK_EX); time.sleep(4)'; fi) 9>_tmp/factory/land.lock & sleep 1; land; has "$(cat "$T/o")" 一次只合一件; ok "两件不同时合" $?; wait
printf '#!/usr/bin/env bash\nexit 0\n' > "$T/noop"; cp .factory/land "$T/land"; cp "$T/noop" .factory/land; chmod +x .factory/land; commit_factory; land; has "$(cat "$T/o")" 主线; [ $? = 0 ] && [ -d "$X" ]; ok "嘴上说合了、主线上没有，不收尾" $?; cp "$T/land" .factory/land; commit_factory
git -C "$X" commit -q --allow-empty -m 多一个提交; land; r=$?; git fetch -q; [ $r = 0 ] && git cat-file -e origin/main:x && [ "$(grep -F '合进 main：' "$T/o")" = "合进 main：$(git log -1 --format=%h origin/main) 标题" ]; ok "变基后回执仍有效，合并成功；合完说清合进了什么（主线新提交号和 land 给的标题）" $?
[ "$(git rev-list --count HEAD..origin/main)" = 1 ]; ok "多个提交压成一个" $?
V_="$(sed -n 's/^> \([0-9][^ ]*\) .*/\1/p' "$H/SKILL.md" | head -1)"; [ "$(awk -F'\t' -v v="$V_" 'NF==6 && $2==v && $3=="factory-x"' _tmp/factory/landed.tsv | wc -l | tr -d ' ')" = 1 ] && grep -q "\"ver\":\"$V_\"" _tmp/factory/cost.jsonl; ok "派工和合并都记了版本" $?
bash "$F" stats > "$T/o"; grep -q "^$V_" "$T/o" && has "$(cat "$T/o")" 还不稳; ok "stats 按版本出数，样本少会提醒" $?
[ ! -d "$X" ] && ! git rev-parse -q --verify refs/heads/factory/x >/dev/null; ok "合完删工作树和分支" $?
mk y two; X="$T/r/_tmp/wt-y"; FAC_AUTHOR=主会话 acc VERIFIED enga; rcp a1; ok "说明作者是谁后能验" $?
sed 's/^/    /' "$X/y" > "$X/y.tmp" && mv "$X/y.tmp" "$X/y"; git -C "$X" commit -qam indent; rcp a1; has "$(cat "$T/o")" 改动变过; ok "只改缩进也要重验" $?
rcp --user 我用过了可以; ok "用户本人验过也算" $?
FAKE_SAY='结论：NO' bash "$F" run engb j1 "$X" 60 审查 >/dev/null 2>&1; land; has "$(cat "$T/o")" '审查判的是 NO'; ok "审查判 NO，没改就不合" $?
echo x >> "$X/y"; git -C "$X" commit -qam x; land; ! has "$(cat "$T/o")" '审查判的是 NO'; ok "审查判 NO，改过就不拦" $?; git -C "$X" reset -q --hard HEAD~1
grep -q 审查守则 _tmp/factory/j1/out-engb/got.md; ok "审查人拿到守则" $?
# 审查任务书里行首的“轮次：”只有一行，就是 fac 写的真令牌，说明文字紧跟在它后面：守则报告示例里那一行排在真令牌前面，工人容易照抄示例
# （负向核对：把示例那一行加回 review.md，就不止一行，红）
g="_tmp/factory/j1/out-engb/got.md"; [ "$(grep -c '^轮次：' "$g")" = 1 ] && [ "$(sed -n 's/^轮次：//p' "$g")" = "$(cat _tmp/factory/j1/round)" ] && grep -A1 '^轮次：' "$g" | sed -n '2p' | grep -q '报告第一行照抄上面的'; ok "审查任务书里行首的“轮次：”只有 fac 写的那一行真令牌，说明文字在它后面" $?
FAKE_SAY='结论：YES' bash "$F" run engb j1 "$X" 60 审查 >/dev/null 2>&1; cp _tmp/factory/last-sweep "$T/ls"; echo 0 > _tmp/factory/last-sweep; FAC_URGENT=用户付不了款 land; a=$?; b="$(cat "$T/o")"; cp "$T/ls" _tmp/factory/last-sweep; ! has "$b" '审查判的是' && has "$b" 急修 && ! has "$b" 园丁门禁 && grep -q 急：用户付不了款 _tmp/factory/bypass.tsv; ok "急修免巡园，留记录" $?
bash "$F" gates > "$T/o"; grep -qE $'^验收\t[1-9]' "$T/o" && grep -qE $'^巡园\t(1\t0\t1|1\t1\t1|2\t1\t1)' "$T/o"; ok "每道闸的拦截和绕过都算得出" $?
mk y three; X="$T/r/_tmp/wt-y"; rcp --user 又用过了可以; echo more >> "$X/y"; git -C "$X" commit -qam more; land; has "$(cat "$T/o")" 没有验收回执; ok "改了内容回执作废" $?
mkdir -p "$T/v/features"; V="$H/scripts/verify-check.sh"; printf -- '---\nname: v\ndescription: d\n---\n## 启动\nx\n## 体检\nx\n## 操作\nx\n## 证据\nx\n## 替身盖不住的\nx\n' > "$T/v/SKILL.md"; printf '[a](a.md)\n' > "$T/v/features/README.md"; printf '## 子功能\nx\n## 怎么到这里\nx\n## 怎么操作\nx\n## 容易看错的地方\nx\n' > "$T/v/features/a.md"
bash "$V" "$T/v" >/dev/null; [ $? -ne 0 ]; ok "验收 skill 缺节查得出" $?
echo '## 收尾' >> "$T/v/SKILL.md"; bash "$V" "$T/v" >/dev/null && bad=1; echo 只关自己起的 >> "$T/v/SKILL.md"; bash "$V" "$T/v" >/dev/null; a=$?; printf '## 子功能\n## 怎么到这里\n## 怎么操作\n## 容易看错的地方\n' > "$T/v/features/b.md"; echo '[b](b.md)' >> "$T/v/features/README.md"; bash "$V" "$T/v" >/dev/null; b=$?; rm "$T/v/features/b.md"; sed '$d' "$T/v/features/README.md" > "$T/s" && cp "$T/s" "$T/v/features/README.md"
printf '## 子功能\nx\n## 怎么到这里\nx\n## 怎么操作\n### 操作步骤\n### 网页入口\n点下单\n## 容易看错的地方\nx\n' > "$T/v/features/a.md"; bash "$V" "$T/v" >/dev/null; c=$?
[ $a = 0 ] && [ $b -ne 0 ] && [ $c = 0 ]; ok "验收 skill 齐了放行；只有标题没内容的空壳不放；按入口分小标题写的算写了" $?

# 范围清单棘轮：land 只看本分支相对主线新加的 .md 行；命中就拦，写理由才合并进 bypass.tsv
# （负向核对：land_item 不调 scope_gate，第一次就合上，前半红；扫整份文件而不是新增行，后面的棘轮用例红；FAC_SCOPE_OK 不记账，后半红）
mcnt() { git fetch -q; git rev-list --count origin/main; }
sl() { local xw="$T/r/_tmp/wt-$1"; echo $(( $(date +%s) + 5 )) > _tmp/factory/last-sweep; bash "$F" land "$xw" 标题 "$T/body" > "$T/o" 2>&1; }
mk sc1 sc1; W="$T/r/_tmp/wt-sc1"; printf '# 说明\n\n本版不做：后台\n' > "$W/note.md"; git -C "$W" add note.md; git -C "$W" commit -qm 范围说法
bash "$F" receipt wt-sc1 --user 看过了 >/dev/null; q=$?
n0=$(mcnt); sl sc1; a=$?; r="$(cat "$T/o")"; has "$r" 'note.md:3' && has "$r" '本版不做：后台' && has "$r" '范围只写在' && has "$r" '这里放链接'; b=$?; n1=$(mcnt)
FAC_SCOPE_OK=用户确认保留 sl sc1; c=$?; n2=$(mcnt); grep -q $'\t范围清单\tfactory-sc1\t用户确认保留$' _tmp/factory/bypass.tsv; d=$?
[ $q = 0 ] && [ $a -ne 0 ] && [ $b = 0 ] && [ "$n1" = "$n0" ] && [ $c = 0 ] && [ "$n2" = $((n0+1)) ] && [ $d = 0 ] && [ ! -d "$W" ]; ok "land 拦新增的范围清单说法，列出文件行号和原文；FAC_SCOPE_OK 放行并记账（${a}${b}${c}${d}，主线 ${n0}/${n1}/${n2}）" $?
# 只认写成清单的：列表项、行首词带冒号、表格格、标题，和这类标题下面的列表项；句子中间顺口带到的、“下一版本号”不算（负向核对：词表改回裸子串匹配，这条红）
SS="$T/ss"; git init -q "$SS"; cat > "$SS/a.md" <<'SSE'
修完随下一版发出去。
版本号：下一版本号由 release 算。
- 排进下一版再说
- 下一版做登录
本版不做：导出
| 后置 | 报表 |
## 本版不做
- 导出报表
普通一段话。
SSE
git -C "$SS" add a.md; r="$(python3 "$H/scripts/scope-scan.py" --root "$SS" --scope-file "$SS/none.md" --tree | cut -f1 | cut -d: -f2 | tr '\n' ' ')"
[ "$r" = "4 5 6 7 8 " ]; ok "范围清单只认写成清单的行，正常叙述不拦（命中 ${r}）" $?
# 放行规则：范围表本身（这里是 FAC_SCOPE 指到的共享表）、CHANGELOG.md、.factory 台账、行里或所在小节标题带“历史”的
# （负向核对：豁免名单漏一类，这一类所在的这一件就合不上，红）
printf '# 共享范围\n' > scope-table.md
mk sc2 sc2; W="$T/r/_tmp/wt-sc2"
cat > "$W/CHANGELOG.md" <<'E'
# 变更

## 下一版

- 记一下
E
cat > "$W/scope-table.md" <<'E'
# 共享范围

本版不做：写在这里是允许的
E
cat > "$W/history.md" <<'E'
# 记录

## 历史

后置：以前就是这样写
E
cat > "$W/inline.md" <<'E'
# 说明

这一行是历史：next release 只作记录
E
mkdir -p "$W/.factory"; cat > "$W/.factory/weeds.md" <<'E'
# 台账

deferred：旧台账
E
git -C "$W" add CHANGELOG.md scope-table.md history.md inline.md .factory/weeds.md; git -C "$W" commit -qm 放行规则
bash "$F" receipt wt-sc2 --user 看过了 >/dev/null; q=$?
n0=$(mcnt); FAC_SCOPE=scope-table.md sl sc2; a=$?; r="$(cat "$T/o")"; n1=$(mcnt); rm -f scope-table.md; git rebase -q origin/main; rb=$?
[ $q = 0 ] && [ $a = 0 ] && [ "$n1" = $((n0+1)) ] && [ $rb = 0 ] && ! has "$r" '范围清单'; ok "land 放行范围表、CHANGELOG、.factory 台账、行内和历史小节里的范围说法" $?
# 棘轮：主线上本来有的范围说法不拦；这次只加一行普通说明，照合
mk sc3 sc3; W="$T/r/_tmp/wt-sc3"; printf '补充说明\n' >> "$W/note.md"; git -C "$W" add note.md; git -C "$W" commit -qm 补充说明
bash "$F" receipt wt-sc3 --user 看过了 >/dev/null; q=$?
n0=$(mcnt); sl sc3; a=$?; n1=$(mcnt)
[ $q = 0 ] && [ $a = 0 ] && [ "$n1" = $((n0+1)) ]; ok "land 棘轮：老文档里本来就有的范围说法不拦，只查这次新增行" $?
# fac health 用同一套放行规则扫全仓库跟踪的 .md，列条数和前 5 处，只报告不改退出码
# （负向核对：health 不调 scope_health，条数行没有，红；只扫 diff 不扫全仓库，两处都列不出来，红；把结果接进 bad，退出码变非 0，红）
bash "$F" health > "$T/hscope" 2>&1; a=$?; hs="$(cat "$T/hscope")"; has "$hs" '范围清单说法：全仓库 2 处' && has "$hs" 'note.md:3' && has "$hs" 'scope-table.md:3'; b=$?
[ $a = 0 ] && [ $b = 0 ]; ok "fac health 列出全仓库范围清单说法的条数和位置，只报告不改退出码" $?

# 攒一批合（fac land --batch）：每件照单件过闸，整批一次 CI，主线一件一个提交、顺序同参数；红了二分剔一件重跑一次
echo "== 攒一批合"
bok() { [ "$2" = 0 ] || { tail -12 "$T/o" 2>/dev/null | sed 's/^/      |/' | head -12; }; ok "$@"; }
# fac init 查仓库设置：不许合并提交，压成一个提交和变基合并都要开着（gh 替身照 gh api 的真输出）
FAC_COMMANDS=off FAC_FORGE=github bash "$F" init > "$T/o" 2>&1; has "$(cat "$T/o")" '【要改】合并提交：开了，要关' && has "$(cat "$T/o")" '变基合并：开了，fac land --batch 用' && ! has "$(cat "$T/o")" '【要改】变基合并'; bok "fac init：合并提交开着标【要改】，变基合并开着不挑（批合要用）" $?
FAKE_REPO='{"allow_merge_commit":false,"allow_rebase_merge":false,"allow_squash_merge":true}' FAC_COMMANDS=off FAC_FORGE=github bash "$F" init > "$T/o" 2>&1; has "$(cat "$T/o")" '【要改】变基合并：没开，要开' && ! has "$(cat "$T/o")" '【要改】压成一个提交'; bok "fac init：变基合并没开、压成一个提交没开的标【要改】，合并提交关了的不挑" $?
# GitHub 的替身：照本地裸仓库行事。CI 红不红看提交的树里有没有 broken；PR 只许变基合并，合了就把裸仓库的主线推到提交上；每次调用记进 GH_LOG。
# 等 CI（run list --branch）记一行进 GH_SEQ，配了 FAC_CI_WORKFLOW 时的手动触发（workflow run）也记，和 pre-push 钩子记的推送放在一起，
# 看是先推完、触发完再等、还是推一条等一条
mkdir -p "$T/gbin"; cat > "$T/gbin/gh" <<'E'
#!/usr/bin/env bash
R='{"allow_merge_commit":true,"allow_rebase_merge":true,"allow_squash_merge":true}'; br=""; sha=""; ti=""; args="$*"; echo "$args" >> "$GH_LOG"
while [ $# -gt 0 ]; do case "$1" in --head|-b|--branch|--ref) br="$2";; --match-head-commit) sha="$2";; --title) ti="$2";; --body-file) cp "$2" "$GH_BODY";; merge) pr="$3";; --rebase) how=rebase;; --squash) how=squash;; esac; shift; done
case "$args" in
  "api repos/{owner}/{repo}") echo "${FAKE_REPO:-$R}";;
  "run list -b main"*) echo "$FAKE_MAIN abc1234";;
  "workflow run "*" --ref $br"*) echo "fire $br" >> "$GH_SEQ";;
  "run list --branch $br"*) echo "wait $br" >> "$GH_SEQ"; s="$(git rev-parse -q --verify "$br" 2>/dev/null || git rev-parse -q --verify "origin/$br" 2>/dev/null)"
    git cat-file -e "$s:broken" 2>/dev/null && echo "1 completed failure" || echo "1 completed success";;
  "pr list --head $br"*) [ -n "${GH_PR_EXISTS:-}" ] && echo "$GH_PR_EXISTS";;
  "pr create"*) echo "$ti" > "$GH_TITLE"; echo "https://github.com/x/y/pull/7";;
  "pr merge"*) [ "$how" = rebase ] || { echo "GitHub 上只该用变基合并一批"; exit 1; }; git -C "$GH_GIT" update-ref refs/heads/main "$sha"; echo merged;;
  "pr view"*) echo MERGED;;
  *) echo 0;;
esac
E
printf '#!/usr/bin/env bash\nexit 0\n' > "$T/gbin/sleep"; chmod +x "$T/gbin/"*   # 等 CI 不真等
mkdir -p .git/hooks; cat > .git/hooks/pre-push <<E   # 推送一行记进 GH_SEQ
#!/usr/bin/env bash
while read -r l ls r rs; do case "\$ls" in 0000000000000000000000000000000000000000) ;; *) echo "push \$r" >> "$T/seq";; esac; done
E
chmod +x .git/hooks/pre-push
# 项目的 land 脚本把收到的标题、正文存下来：剔过件以后合并说明要重写，查它收到的是不是重写过的
cat > .factory/land <<E
#!/usr/bin/env bash
printf '%s\n' "\$3" > "$T/landtitle"; cp "\$4" "$T/landbody"; git -C "\$1" push -q origin "HEAD:main"
E
chmod +x .factory/land; commit_factory
date +%s > _tmp/factory/last-sweep
mkb() { mk "$1" "$1"; mkdir -p "_tmp/factory/$1"; printf '标题-%s\n\n做了 %s，验过\n' "$1" "$1" > "_tmp/factory/$1/land.md"; bash "$F" receipt "wt-$1" --user 看过了 >/dev/null; }   # 一件能合的活
bad() { echo bad > "_tmp/wt-$1/broken"; git -C "_tmp/wt-$1" add broken; git -C "_tmp/wt-$1" commit -qm 加坏文件; bash "$F" receipt "wt-$1" --user 看过了 >/dev/null; }   # 让 CI 红的那件
bl() { echo $(( $(date +%s) + 5 )) > _tmp/factory/last-sweep; FAC_CHECK="echo x >> '$T/cin'; test ! -e broken" bash "$F" land --batch "$@" > "$T/o" 2>&1; }   # 没接代码平台：全量检查在全新检出里跑，跑几次记在 cin 里
GHB() { echo $(( $(date +%s) + 5 )) > _tmp/factory/last-sweep; ( export PATH="$T/gbin:$PATH" FAC_FORGE=github GH_LOG="$T/ghlog" GH_SEQ="$T/seq" GH_TITLE="$T/prtitle" GH_BODY="$T/prbody" GH_GIT="$T/o.git" FAKE_MAIN="${FAKE_MAIN:-success}"; : > "$GH_LOG"; : > "$GH_SEQ"; "$@" > "$T/o" 2>&1 ); }   # GitHub 上的一批
cnt() { git fetch -q; git rev-list --count origin/main; }
seqk() { grep -- '-k[0-9]*$' "$T/seq" | sed -e 's#batch/[0-9-]*-#-#' -e 's#^push refs/heads/#push #' | tr '\n' ' '; }   # 查元凶那几趟：先推（push）后等（wait），按先后排成一行
subs() { git log --format=%s "-$1" origin/main | sed '1!G;h;$!d'; }
mkb b1; mkb b2; mkb b3; : > "$T/cin"; n0=$(cnt)
bl wt-b1 wt-b2 wt-b3; a=$?; [ $a = 0 ] && [ "$(cnt)" = $((n0+3)) ] && [ "$(subs 3)" = "$(printf '标题-b1\n标题-b2\n标题-b3')" ] && [ "$(wc -l < "$T/cin" | tr -d " ")" = 1 ] && [ ! -d _tmp/wt-b1 ] && [ ! -d _tmp/wt-b3 ] && [ "$(git rev-list --count origin/main~3..origin/main)" = 3 ]; bok "3 件全过：全量检查只跑 1 次，主线多 3 个提交、一件一个、顺序同参数，合完删工作树" $?
mkb g1; mkb g2; mkb g3; n0=$(cnt); GHB bash "$F" land --batch wt-g1 wt-g2 wt-g3; a=$?
[ $a = 0 ] && [ "$(cnt)" = $((n0+3)) ] && [ "$(subs 3)" = "$(printf '标题-g1\n标题-g2\n标题-g3')" ] && [ "$(grep -c '^pr create ' "$T/ghlog")" = 1 ] && [ "$(cat "$T/prtitle")" = '合 3 件：标题-g1、标题-g2' ] && [ "$(grep -c '^## ' "$T/prbody")" = 3 ] && grep -q '^pr merge 7 --rebase --match-head-commit' "$T/ghlog" && [ "$(grep -o -- '--branch [^ ]*' "$T/ghlog" | sort -u | wc -l | tr -d " ")" = 1 ] && has "$(cat "$T/o")" 'CI 跑了 1 次' && [ ! -d _tmp/wt-g1 ] && ! git ls-remote --exit-code origin 'refs/heads/batch/*' >/dev/null 2>&1; bok "GitHub 上 3 件全过：一个合并请求（标题正文是这 3 件）、CI 一次，变基合并后主线一件一个、顺序同参数，批次的分支删了" $?
mkb p1; mkb p2; n0=$(cnt); GH_PR_EXISTS='https://github.com/x/y/pull/7' GHB bash "$F" land --batch wt-p1 wt-p2; a=$?
[ $a = 0 ] && [ "$(cnt)" = $((n0+2)) ] && ! grep -q '^pr create' "$T/ghlog" && grep -q "^pr edit 7 --title 合 2 件：标题-p1、标题-p2 --body-file" "$T/ghlog" && [ "$(grep -c '^## ' "$T/prbody")" = 2 ] && grep -q '^pr merge 7 --rebase' "$T/ghlog"; bok "批次的分支上已经有合并请求：不重开，标题正文换成这一批写的" $?
mkb b4; mk b5 b5; mkdir -p _tmp/factory/b5; printf '标题-b5\n\n做了 b5\n' > _tmp/factory/b5/land.md; mkb b6; n0=$(cnt); bl wt-b4 wt-b5 wt-b6; a=$?
[ $a = 0 ] && has "$(cat "$T/o")" '剔出 b5：没有验收回执' && [ "$(cnt)" = $((n0+2)) ] && [ "$(subs 2)" = "$(printf '标题-b4\n标题-b6')" ] && [ -d _tmp/wt-b5 ] && [ "$(LC_ALL=C awk -F'\t' '$2=="验收"&&$3=="factory-b5"' _tmp/factory/blocked.tsv | wc -l | tr -d " ")" = 1 ]; bok "1 件没有验收回执：剔出并说明，另 2 件照合" $?
for x in b7 b8; do mk $x $x; echo $x > "_tmp/wt-$x/a"; git -C "_tmp/wt-$x" commit -qam 改a; mkdir -p "_tmp/factory/$x"; printf '标题-%s\n\n做了 %s\n' $x $x > "_tmp/factory/$x/land.md"; bash "$F" receipt "wt-$x" --user 看过了 >/dev/null; done
n0=$(cnt); bl wt-b7 wt-b8; a=$?; [ $a = 0 ] && has "$(cat "$T/o")" '剔出 b8：和前面的冲突（a）' && [ "$(cnt)" = $((n0+1)) ] && [ "$(git log --format=%s -1 origin/main)" = '标题-b7' ] && [ -d _tmp/wt-b8 ]; bok "1 件和前面的冲突：剔出并说明冲突的文件，前面的照合（两个提交压成一个）" $?
mkb c1; mkb c2; bad c2; mkb c3; : > "$T/cin"; n0=$(cnt); bl wt-c1 wt-c2 wt-c3; a=$?
[ $a = 0 ] && has "$(cat "$T/o")" '剔出 c2：整批 CI 红是它引起的' && [ "$(cnt)" = $((n0+2)) ] && [ "$(subs 2)" = "$(printf '标题-c1\n标题-c3')" ] && [ "$(wc -l < "$T/cin" | tr -d " ")" = 4 ] && has "$(cat "$T/o")" 'CI 跑了 4 次' && [ "$(cat "$T/landtitle")" = '合 2 件：标题-c1、标题-c3' ] && [ "$(grep -c '^## ' "$T/landbody")" = 2 ] && ! has "$(cat "$T/landbody")" c2; bok "整批 CI 红、元凶 1 件：二分（3 件查 2 个前缀）剔掉它，剩下的重跑一次过就合；全量检查 4 次，报的次数和真跑的一致；land 脚本收到的标题正文是剔过以后重写的（2 件，没有它）" $?
mkb g4; mkb g5; bad g5; mkb g6; mkb g7; n0=$(cnt); GHB bash "$F" land --batch wt-g4 wt-g5 wt-g6 wt-g7; a=$?
[ $a = 0 ] && has "$(cat "$T/o")" '剔出 g5：整批 CI 红是它引起的' && [ "$(cnt)" = $((n0+3)) ] && [ "$(subs 3)" = "$(printf '标题-g4\n标题-g6\n标题-g7')" ] && [ "$(grep -c -- '--branch [^ ]*-k[0-9]' "$T/ghlog")" = 3 ] && [ "$(cat "$T/prtitle")" = '合 3 件：标题-g4、标题-g6' ] && [ "$(grep -c '^## ' "$T/prbody")" = 3 ] && ! has "$(cat "$T/prbody")" g5 && has "$(cat "$T/o")" 'CI 跑了 5 次' && [ "$(grep -c 'run list --branch' "$T/ghlog")" = 5 ] && [ "$(seqk)" = 'push -k1 push -k2 push -k3 wait -k1 wait -k2 wait -k3 ' ] && grep -q '^pr merge 7 --rebase' "$T/ghlog" && ! git ls-remote --exit-code origin 'refs/heads/batch/*' >/dev/null 2>&1; bok "GitHub 上整批 CI 红：4 件的 3 个前缀先全推上去再一起等（按推送、等待的先后顺序查，不是推一条等一条），一轮找出元凶，剔掉重跑一次过就合；合并请求的标题正文是剔过以后的 3 件；CI 5 次（整批 1、前缀 3、重跑 1），报的和真跑的一致；前缀分支删了" $?
# 批里两件改得近：后一件叠在前一件上合并不冲突，但进主线的改动和验收时的不一样（指纹变了），原回执不作数
git worktree add -q --detach "$T/fwt" origin/main; printf 'l1\nl2\nl3\nl4\nl5\nl6\nl7\nl8\n' > "$T/fwt/f"; git -C "$T/fwt" add f; git -C "$T/fwt" commit -qm 加f; git -C "$T/fwt" push -q origin HEAD:main; git worktree remove --force "$T/fwt"; git fetch -q
for x in n1 n2; do mk $x $x; mkdir -p "_tmp/factory/$x"; printf '标题-%s\n\n做了 %s，验过\n' $x $x > "_tmp/factory/$x/land.md"; done; perl -pi -e 's/^l2$/l2x/' _tmp/wt-n1/f; git -C _tmp/wt-n1 commit -qam 改l2; perl -pi -e 's/^l4$/l4x/' _tmp/wt-n2/f; git -C _tmp/wt-n2 commit -qam 改l4
for x in n1 n2; do bash "$F" receipt "wt-$x" --user 看过了 >/dev/null; done; n0=$(cnt); bl wt-n1 wt-n2; a=$?
[ $a = 0 ] && has "$(cat "$T/o")" '剔出 n2：验收以后改动变了' && has "$(cat "$T/o")" 'rebase origin/main' && ! has "$(cat "$T/o")" '没有验收回执' && [ "$(cnt)" = $((n0+1)) ] && [ "$(git show origin/main:f | tr '\n' ' ')" = 'l1 l2x l3 l4 l5 l6 l7 l8 ' ] && [ -d _tmp/wt-n2 ] && [ "$(cat "$T/landtitle")" = '合 1 件：标题-n1' ] && [ "$(LC_ALL=C awk -F'\t' '$2=="验收"&&$3=="factory-n2"' _tmp/factory/blocked.tsv | wc -l | tr -d " ")" = 1 ]; bok "批里两件改得近：后一件叠在前一件上合并不冲突，但进主线的改动和验收时的不一样（指纹变了），原回执不作数，剔出并说清要先变基再重验；前一件照合" $?
mk o1 o1; mkdir -p _tmp/factory/o1; printf '标题-o1\n\n做了 o1，验过\n' > _tmp/factory/o1/land.md; bash "$F" receipt wt-o1 --user 看过了 >/dev/null; FAKE_SAY='结论：NO' bash "$F" run engb j1 "$T/r/_tmp/wt-o1" 60 审查 >/dev/null 2>&1; mkb o2; n0=$(cnt); bl wt-o1 wt-o2; a=$?
[ $a = 0 ] && has "$(cat "$T/o")" '剔出 o1：审查判的是 NO，之后没改过' && [ "$(cnt)" = $((n0+1)) ] && [ "$(git log --format=%s -1 origin/main)" = '标题-o2' ] && [ "$(LC_ALL=C awk -F'\t' '$2=="审查"&&$3=="factory-o1"' _tmp/factory/blocked.tsv | wc -l | tr -d " ")" = 1 ]; bok "批里的件照单件查审查：判了 NO 之后没改过的剔出，其余照合" $?
# 摘进批次的提交保住原作者：执行人是机器默认的署名，主线上的提交还是各件自己的作者
for x in w1 w2; do mk $x $x; git -C "_tmp/wt-$x" -c user.name="Worker-$x" -c user.email="$x@example.invalid" commit -q --amend --no-edit --reset-author; mkdir -p "_tmp/factory/$x"; printf '标题-%s\n\n做了 %s，验过\n' $x $x > "_tmp/factory/$x/land.md"; bash "$F" receipt "wt-$x" --user 看过了 >/dev/null; done
d1="$(git -C _tmp/wt-w1 log -1 --format=%at)"; n0=$(cnt); GIT_AUTHOR_NAME=Ubuntu GIT_AUTHOR_EMAIL=ubuntu@localhost GIT_COMMITTER_NAME=Ubuntu GIT_COMMITTER_EMAIL=ubuntu@localhost bl wt-w1 wt-w2; a=$?
[ $a = 0 ] && [ "$(cnt)" = $((n0+2)) ] && [ "$(git log --format='%an <%ae>' -2 origin/main | sed '1!G;h;$!d')" = "$(printf 'Worker-w1 <w1@example.invalid>\nWorker-w2 <w2@example.invalid>')" ] && [ "$(git log --format='%at' -1 origin/main~1)" = "$d1" ] && [ "$(git log --format='%cn <%ce>' -2 origin/main | sort -u)" = 'Ubuntu <ubuntu@localhost>' ] && ! has "$(cat "$T/o")" 署名不对; bok "摘进批次的提交保住原作者（名字、邮箱、时间）：执行人是机器默认的署名，主线上的提交还是各件自己的作者，提交者才是执行人；署名闸查摘出来的提交，不剔" $?
for x in g8 g9 g10 g11 g12 g13; do mkb $x; done; bad g12; n0=$(cnt); FAC_BATCH_BISECT=2 GHB bash "$F" land --batch wt-g8 wt-g9 wt-g10 wt-g11 wt-g12 wt-g13; a=$?
[ $a = 0 ] && has "$(cat "$T/o")" '剔出 g12：整批 CI 红是它引起的' && has "$(cat "$T/o")" 'CI 跑了 5 次' && [ "$(seqk)" = 'push -k2 push -k4 wait -k2 wait -k4 push -k5 wait -k5 ' ] && ! grep -q '^workflow run' "$T/ghlog" && [ "$(cnt)" = $((n0+5)) ] && [ "$(cat "$T/prtitle")" = '合 5 件：标题-g8、标题-g9' ]; bok "GitHub 上 6 件红在第 5 件、一轮最多推 2 条（FAC_BATCH_BISECT）：两轮找出元凶，每轮都是先推完这一轮的再等；没配 FAC_CI_WORKFLOW 就不手动触发；CI 5 次，说明重写成 5 件" $?
# 配了 FAC_CI_WORKFLOW（工作流只认手动触发）：推上去就触发，一轮先都推完、触发完再一条条等，不是推一条、触发一条、等一条；触发了几次、等了几次都和报的 CI 次数一致
# （负向核对：触发挪回等的前面（bdone 里调），就成了 k2 推→触发→等→k4 推→触发→等，顺序对不上，这条红）
for x in m1 m2 m3 m4 m5 m6; do mkb $x; done; bad m5; n0=$(cnt); FAC_CI_WORKFLOW=ci.yml FAC_BATCH_BISECT=2 GHB bash "$F" land --batch wt-m1 wt-m2 wt-m3 wt-m4 wt-m5 wt-m6; a=$?
sq="$(seqk)"; [ "$sq" = 'push -k2 fire -k2 push -k4 fire -k4 wait -k2 wait -k4 push -k5 fire -k5 wait -k5 ' ] || echo "实际顺序：${sq}（整批一趟：$(head -3 "$T/seq" | sed -e 's#refs/heads/batch/[0-9-]*#B#' -e 's#^fire batch/[0-9-]*#fire B#' -e 's#^wait batch/[0-9-]*#wait B#' | tr '\n' ' ')）" >&2
[ $a = 0 ] && has "$(cat "$T/o")" '剔出 m5：整批 CI 红是它引起的' && [ "$(cnt)" = $((n0+5)) ] && [ "$(cat "$T/prtitle")" = '合 5 件：标题-m1、标题-m2' ] && has "$(cat "$T/o")" 'CI 跑了 5 次' && [ "$(grep -c '^workflow run ci.yml --ref ' "$T/ghlog")" = 5 ] && [ "$(grep -c 'run list --branch' "$T/ghlog")" = 5 ] && [ "$sq" = 'push -k2 fire -k2 push -k4 fire -k4 wait -k2 wait -k4 push -k5 fire -k5 wait -k5 ' ] && [ "$(head -3 "$T/seq" | sed -e 's#refs/heads/batch/[0-9-]*#B#' -e 's#^fire batch/[0-9-]*#fire B#' -e 's#^wait batch/[0-9-]*#wait B#' | tr '\n' ' ')" = 'push B fire B wait B ' ] && ! git ls-remote --exit-code origin 'refs/heads/batch/*' >/dev/null 2>&1; bok "配了 FAC_CI_WORKFLOW：推完就触发，整批一趟是推→触发→等；二分每一轮先把这一轮的前缀都推完、触发完，再一条条等（6 件红在第 5 件、一轮 2 条，两轮）；触发 5 次、等 5 次，和报的 CI 次数一致；前缀分支删了" $?
# 四件：能合的、第一轮就剔的（没写 land.md）、摘的时候剔的（没回执）、让 CI 红的。前两件被剔出后下标都错位了，说重跑的还得是红的那件
mkb v1; mk v2 v2; mk v3 v3; mkdir -p _tmp/factory/v3; printf '标题-v3\n\n做了 v3\n' > _tmp/factory/v3/land.md; mkb v4; bad v4; : > "$T/cin"; n0=$(cnt); bl wt-v1 wt-v2 wt-v3 wt-v4; a=$?
[ $a = 0 ] && has "$(cat "$T/o")" '剔出 v2：没有说明文件' && has "$(cat "$T/o")" '剔出 v3：没有验收回执' && has "$(cat "$T/o")" '剔出 v4：整批 CI 红是它引起的' && has "$(cat "$T/o")" '剔了 v4 重跑，CI 过了' && ! has "$(cat "$T/o")" '剔了 v3' && ! has "$(cat "$T/o")" '剔了 v2' && has "$(cat "$T/o")" 'CI 跑了 3 次' && [ "$(wc -l < "$T/cin" | tr -d " ")" = 3 ] && [ "$(cnt)" = $((n0+1)) ] && [ "$(cat "$T/landtitle")" = '合 1 件：标题-v1' ] && [ "$(grep -c '^## ' "$T/landbody")" = 1 ]; bok "前面 2 件被剔出（第一轮 1 件、摘的时候 1 件）、最后 1 件让 CI 红：说重跑的是红的那件（下标不错位），全量检查 3 次，说明重写成 1 件" $?
mkb d1; mkb d2; bad d2; mkb d3; bad d3; : > "$T/cin"; n0=$(cnt); bl wt-d1 wt-d2 wt-d3; a=$?
[ $a -ne 0 ] && has "$(cat "$T/o")" '重跑还是红' && [ "$(cnt)" = $n0 ] && [ -d _tmp/wt-d1 ] && [ -d _tmp/wt-d2 ] && [ -d _tmp/wt-d3 ] && [ "$(wc -l < "$T/cin" | tr -d " ")" = 4 ] && [ -z "$(git for-each-ref --format='%(refname)' refs/heads/batch/)" ]; bok "整批 CI 红，剔了一件重跑还红：一件不合，停下报告，工作树和分支都留着" $?
mkb e1; mkb e2; n0=$(cnt); FAKE_MAIN=failure GHB bash "$F" land --batch wt-e1 wt-e2; a=$?
[ $a -ne 0 ] && has "$(cat "$T/o")" '主线 CI 是红的' && [ "$(cnt)" = $n0 ] && [ -d _tmp/wt-e1 ] && ! grep -q '^pr ' "$T/ghlog"; bok "主线 CI 红：整批不合，同单件" $?
# 只给 1 件等同单件：原分支只有 1 个提交时，主线上的说明也换成 land 给的（负向核对：单件里只有多件才压的那条判断改回来，主线还是原提交题 f1，这条红）
mkb f1; n0=$(cnt); : > "$T/cin"; bl wt-f1; a=$?; mkb f2; echo x > _tmp/wt-f2/f2; git -C _tmp/wt-f2 commit -qam 多一个提交; n1=$(cnt)
[ $a = 0 ] && [ "$(cnt)" = $((n0+1)) ] && [ "$(git log -1 --format=%s origin/main)" = '标题-f1' ] && [ "$(git log -1 --format=%b origin/main)" = '做了 f1，验过' ] && [ "$(wc -l < "$T/cin" | tr -d ' ')" = 1 ] && [ "$(awk -F'\t' '$3=="factory-f1"' _tmp/factory/landed.tsv | wc -l | tr -d ' ')" = 1 ] && ! bl wt-f2 && has "$(cat "$T/o")" '没有验收回执' && [ "$(cnt)" = $((n0+1)) ]; bok "只给 1 件：等同单件 fac land（过闸才合，记了合了）；原分支只有 1 个提交，主线也用 land 给的标题正文，不留原提交题" $?
mkb h1; bash "$F" hold wt-h1 实机走一遍 >/dev/null; mkb h2; git -C _tmp/wt-h2 -c user.name=Ubuntu commit -q --amend --no-edit --reset-author; mkb h3; n0=$(cnt); bl wt-h1 wt-h2 wt-h3; a=$?
[ $a = 0 ] && has "$(cat "$T/o")" '剔出 h1：有条件没兑现' && has "$(cat "$T/o")" '剔出 h2：提交署名不对' && [ "$(cnt)" = $((n0+1)) ] && [ "$(git log --format=%s -1 origin/main)" = '标题-h3' ]; bok "批里每件都照单件过闸：挂着条件的、机器默认署名的各自剔出，其余照合" $?
mkb z8; mk z9 z9; n0=$(cnt); bl wt-z9 wt-z8; a=$?; c1=$(cnt); cp "$T/o" "$T/o9"; bash "$F" land --batch > "$T/o2" 2>&1; b=$?; bash "$F" land --batch _tmp/wt-nothing wt-z9 > "$T/o3" 2>&1; c=$?; mkb z7; n1=$(cnt); bl wt-z7 wt-z7; d=$?
[ $a = 0 ] && has "$(cat "$T/o9")" '剔出 z9：没有说明文件' && [ "$c1" = $((n0+1)) ] && [ $b -ne 0 ] && has "$(cat "$T/o2")" '用法：fac land <工作树>' && has "$(cat "$T/o2")" '--batch' && has "$(cat "$T/o2")" 'fac land <工作树> <标题> <正文文件>' && [ $c -ne 0 ] && has "$(cat "$T/o3")" '没有这个工作树' && [ $d = 0 ] && [ "$(cnt)" = $((n0+2)) ]; bok "没写 land.md 的剔出；不带工作树就把两种用法打出来；没有的工作树报错；同一件给两遍算一遍" $?
mkb q1; mkb q2; n0=$(cnt); FAKE_REPO='{"allow_merge_commit":false,"allow_rebase_merge":false,"allow_squash_merge":true}' GHB bash "$F" land --batch wt-q1 wt-q2; a=$?
[ $a -ne 0 ] && has "$(cat "$T/o")" '没开变基合并' && [ "$(cnt)" = $n0 ] && [ -d _tmp/wt-q1 ] && ! grep -q 'run list --branch' "$T/ghlog"; bok "GitHub 没开变基合并：推上去跑 CI 之前就说清，一批不动" $?
for x in s1 s2 s3 s4 s5 s6 s7; do mkb $x; done; n0=$(cnt); bl wt-s1 wt-s2 wt-s3 wt-s4 wt-s5 wt-s6 wt-s7; a=$?
[ $a -ne 0 ] && has "$(cat "$T/o")" '之后合了 6 个' && [ "$(cnt)" = $n0 ] && [ -d _tmp/wt-s1 ]; bok "巡园闸按一批几件算：合了这批会超过 6 个，整批先去巡园" $?
# 批次段落留下的工作树、分支、挂着的条件收掉，后面的段落从干净的状态接着查
for x in b5 b8 d1 d2 d3 e1 e2 f2 g4 g5 g6 g7 g8 g9 g10 g11 g12 g13 h1 h2 m5 n1 n2 o1 o2 p1 p2 q1 q2 v1 v2 v3 v4 w1 w2 z9 s1 s2 s3 s4 s5 s6 s7; do git worktree remove --force "_tmp/wt-$x" 2>/dev/null; git branch -qD "factory/$x" 2>/dev/null; done; rm -f _tmp/factory/holds/factory-h1; date +%s > _tmp/factory/last-sweep; true

# 等 CI：一趟结论是失败、可不成功的作业都一步没跑就被取消的（排队超时）是“没跑完”，不算红：自动重跑接着等，每次说一行；重跑几次还这样，报“没跑完”、不报“没过”，退出码和红分开。
# 真红（有作业跑了步骤才失败）照旧不合、打失败处；主线最近一趟没跑完的跳过去看上一趟；工作流对 pull_request 有触发时 land 只等合并请求那一趟，不另触发
echo "== 等 CI：没跑完不算红"
cok() { [ "$2" = 0 ] || { tail -12 "$T/o" 2>/dev/null | sed 's/^/      |/' | head -12; }; ok "$@"; }
# 替身 gh：每条分支的 CI 怎么走在 $CI_Q/<分支，/ 换成 -> 里，一次查询走一行：in_progress 还在跑、fail0 一步没跑就被取消（整趟结论 failure）、red 跑了步骤才失败、ok 全绿；
# 走完停在最后一行。运行号就是分支名，gh run view 按它当前走到哪一行答；主线最近几趟由 $CI_MAINLIST 给（运行号 结论 提交号）。每次调用记进 $CI_LOG
mkdir -p "$T/cbin" "$T/ciq"; : > "$T/ciprs"; printf '#!/usr/bin/env bash\nexit 0\n' > "$T/cbin/sleep"   # 等 CI 不真等
cat > "$T/cbin/gh" <<'GHEND'
#!/usr/bin/env bash
R='{"allow_merge_commit":true,"allow_rebase_merge":true,"allow_squash_merge":true}'; args="$*"; echo "$args" >> "$CI_LOG"; br=""; sha=""; ti=""; id=""; pr=""
while [ $# -gt 0 ]; do case "$1" in -b|--branch|--head|--ref) br="$2";; --match-head-commit) sha="$2";; --title) ti="$2";; --body-file) cp "$2" "$CI_BODY";; view|rerun) id="$2";; merge) pr="$3";; esac; shift; done
st() { [ -f "$CI_Q/$1.state" ] && cat "$CI_Q/$1.state" || echo "${CI_DEFAULT:-ok}"; }   # 这趟运行现在走到剧本的哪一行
con() { case "$1" in fail0|red) echo failure;; *) echo success;; esac; }
case "$args" in
  "api repos/{owner}/{repo}") echo "$R";;
  "run list -b main"*) echo "$CI_MAINLIST";;
  "run list -b "*) echo 0;;   # 这个提交全绿过没有：没有
  "run list --branch $br"*) id="${br//\//-}"; n=1; [ -f "$CI_Q/$id.pos" ] && n=$(( $(cat "$CI_Q/$id.pos") + 1 ))
    if [ -s "$CI_Q/$id" ]; then l="$(sed -n "${n}p" "$CI_Q/$id")"; [ -n "$l" ] || { n=$((n-1)); l="$(sed -n "${n}p" "$CI_Q/$id")"; }; echo "$n" > "$CI_Q/$id.pos"; else l="${CI_DEFAULT:-ok}"; fi
    echo "$l" > "$CI_Q/$id.state"; case "$l" in in_progress) echo "$id in_progress ";; cancelled) ;; *) echo "$id completed $(con "$l")";; esac;;
  "run view $id --json jobs,conclusion"*) case "$(st "$id")" in fail0) echo "notrun check (macos-latest)";; *) con "$(st "$id")";; esac;;
  "run view $id --log-failed") [ "$(st "$id")" = red ] && echo '##[error]断言坏了：assert 1 == 2';;
  "run rerun "*) [ -z "${CI_RERUN_FAIL:-}" ] || { echo "rerun 发不出去" >&2; exit 1; };;
  "workflow run"*) ;;
  "pr list --head $br"*) { [ -n "${GH_PR_EXISTS:-}" ] || grep -qxF "$br" "$CI_PRS"; } && echo "${GH_PR_EXISTS:-https://github.com/x/y/pull/7}";;
  "pr create"*" --head $br "*) echo "$br" >> "$CI_PRS"; echo "$ti" > "$CI_TITLE"; echo "https://github.com/x/y/pull/7";;
  "pr merge"*) git -C "$CI_GIT" update-ref refs/heads/main "$sha"; echo merged;;
  "pr view"*) echo MERGED;;
esac; exit 0
GHEND
chmod +x "$T/cbin/"*
CIR() { echo $(( $(date +%s) + 5 )) > _tmp/factory/last-sweep; ( export PATH="$T/cbin:$PATH" FAC_FORGE=github CI_Q="$T/ciq" CI_LOG="$T/cilog" CI_PRS="$T/ciprs" CI_GIT="$T/o.git" CI_BODY="$T/cibody" CI_TITLE="$T/cititle" CI_MAINLIST="${CI_MAINLIST:-901 success abc1234}"; : > "$CI_LOG"; : > "$CI_PRS"; "$@" > "$T/o" 2>&1 ); }   # GitHub 上跑一趟，输出在 $T/o，gh 的调用在 $T/cilog
cq() { printf '%s' "$2" > "$T/ciq/factory-$1"; rm -f "$T/ciq/factory-$1.pos" "$T/ciq/factory-$1.state"; }   # 给分支 factory/<名> 换剧本，从头走
first() { grep '^pr create\|^run list --branch\|^workflow run' "$T/cilog" | head -1 | cut -d' ' -f1-2; }   # 推上去以后头一件做的是什么：开合并请求、等，还是另触发
# 1. 一趟 0 步取消：自动重跑一次，过了照常合（主线最近一趟也没跑完、上一趟绿：land 前查主线不算红）
mkb r1; n0=$(cnt); cq r1 $'fail0\nok\n'; printf 'fail0\n' > "$T/ciq/902.state"; printf 'ok\n' > "$T/ciq/901.state"
CI_MAINLIST=$'902 failure def5678\n901 success abc1234' CIR bash "$F" land wt-r1 标题-r1 "$T/body"; a=$?
[ $a = 0 ] && [ "$(cnt)" = $((n0+1)) ] && has "$(cat "$T/o")" 'check (macos-latest) 一步没跑就被取消（排队超时），算没跑，已重跑第 1 次' && ! has "$(cat "$T/o")" '第 2 次' && [ "$(grep -c '^run rerun factory-r1 --failed$' "$T/cilog")" = 1 ] && has "$(cat "$T/o")" 'PR #7 MERGED' && ! has "$(cat "$T/o")" '主线 CI 是红的' && [ ! -d _tmp/wt-r1 ]
cok "一趟 0 步就被取消：算没跑，自动重跑一次，过了照常合；主线最近一趟没跑完、上一趟绿，land 前查主线不算红" $?
# 2. 连续 3 次 0 步取消：重跑 2 次（缺省）还这样，报“没跑完（排队被取消 3 次）”、不报“没过”，不合，工作树留着
mkb r2; n0=$(cnt); cq r2 $'fail0\nfail0\nfail0\n'; CIR bash "$F" land wt-r2 标题-r2 "$T/body"; a=$?
[ $a -ne 0 ] && has "$(cat "$T/o")" '没跑完（排队被取消 3 次），不是没过' && has "$(cat "$T/o")" '已重跑第 2 次' && ! has "$(cat "$T/o")" '第 3 次' && ! has "$(cat "$T/o")" 'CI 没过' && [ "$(grep -c '^run rerun ' "$T/cilog")" = 2 ] && ! grep -q '^pr ' "$T/cilog" && [ "$(cnt)" = "$n0" ] && [ -d _tmp/wt-r2 ]
cok "连续 3 次 0 步就被取消：重跑 2 次还这样，报“没跑完（排队被取消 3 次），不是没过”，不报没过，不合、不开合并请求" $?
# fac ci 的退出码：没跑完 4，和红（1，打出失败处）、没等到（3）分开；FAC_CI_RERUN=0 一次也不重跑，照实报
cq r2 $'fail0\nfail0\nfail0\n'; CIR bash "$F" ci wt-r2; a=$?; has "$(cat "$T/o")" '没跑完（排队被取消 3 次）'; b=$?
cq r2 $'red\n'; CIR bash "$F" ci wt-r2; c=$?; has "$(cat "$T/o")" '断言坏了'; d=$?
cq r2 $'in_progress\n'; FAC_CI_MIN=1 CIR bash "$F" ci wt-r2; e=$?; has "$(cat "$T/o")" 'in_progress'; f=$?
cq r2 $'fail0\n'; FAC_CI_RERUN=0 CIR bash "$F" ci wt-r2; g=$?; has "$(cat "$T/o")" '排队被取消 1 次' && ! has "$(cat "$T/o")" '已重跑'; h=$?
[ $a = 4 ] && [ $b = 0 ] && [ $c = 1 ] && [ $d = 0 ] && [ $e = 3 ] && [ $f = 0 ] && [ $g = 4 ] && [ $h = 0 ]; cok "fac ci 的退出码：没跑完 4，红 1（打出失败处），没等到 3；FAC_CI_RERUN=0 一次也不重跑（${a}${b}${c}${d}${e}${f}${g}${h}）" $?
# 3. 真红：有作业跑了步骤才失败，不算没跑完，不重跑、照旧不合，打失败处
mkb r3; n0=$(cnt); cq r3 $'red\n'; CIR bash "$F" land wt-r3 标题-r3 "$T/body"; a=$?
[ $a -ne 0 ] && has "$(cat "$T/o")" 'CI 没过，不合并' && has "$(cat "$T/o")" '断言坏了' && ! has "$(cat "$T/o")" '没跑完' && ! grep -q '^run rerun' "$T/cilog" && ! grep -q '^pr ' "$T/cilog" && [ "$(cnt)" = "$n0" ] && [ -d _tmp/wt-r3 ]
cok "真红（作业跑了步骤才失败）：不重跑、照旧不合，打出失败处" $?
# 4. 主线：最近一趟没跑完的跳过去看上一趟，上一趟绿就算绿；最近一趟真红照报；有结论的一趟都没有就报查不到
printf 'fail0\n' > "$T/ciq/902.state"; printf 'ok\n' > "$T/ciq/901.state"; CI_MAINLIST=$'902 failure def5678\n901 success abc1234' CIR bash "$F" health
has "$(cat "$T/o")" '主线 CI：绿（success abc1234）' && ! has "$(cat "$T/o")" '【要处理】主线 CI' && ! grep -q '^run view 901 ' "$T/cilog"; b=$?
printf 'red\n' > "$T/ciq/902.state"; CI_MAINLIST=$'902 failure def5678\n901 success abc1234' CIR bash "$F" health; has "$(cat "$T/o")" '【要处理】主线 CI：failure def5678'; d=$?
printf 'fail0\n' > "$T/ciq/903.state"; printf 'fail0\n' > "$T/ciq/902.state"; CI_MAINLIST=$'903 failure aaa1111\n902 failure bbb2222' CIR bash "$F" health; has "$(cat "$T/o")" '主线 CI：查不到' && ! has "$(cat "$T/o")" '【要处理】主线 CI'; f=$?
[ $b = 0 ] && [ $d = 0 ] && [ $f = 0 ]; cok "主线最近一趟没跑完、上一趟绿：主线算绿；最近一趟真红照报要处理；有结论的一趟都没有就报查不到（${b}${d}${f}）" $?
# 5. 工作流对 pull_request 有触发：land 先推、开合并请求，只等它那一趟，不另触发（单件、批次都是）；没有 pull_request 触发的、单独跑的 fac ci（不开合并请求）照旧触发
git worktree add -q --detach "$T/fwt" origin/main; mkdir -p "$T/fwt/.github/workflows"
printf 'name: ci\non:\n  push:\n    branches: [main]\n  pull_request:\n  workflow_dispatch:\njobs: {}\n' > "$T/fwt/.github/workflows/ci.yml"
printf 'name: ci2\non:\n  push:\n    branches: [main]\n  workflow_dispatch:\njobs: {}\n' > "$T/fwt/.github/workflows/ci2.yml"
git -C "$T/fwt" add -A; git -C "$T/fwt" commit -qm 加工作流; git -C "$T/fwt" push -q origin HEAD:main; git worktree remove --force "$T/fwt"; git fetch -q
mkb r4; n0=$(cnt); cq r4 $'ok\n'; FAC_CI_WORKFLOW=ci.yml CIR bash "$F" land wt-r4 标题-r4 "$T/body"; a=$?; f1="$(first)"
[ $a = 0 ] && [ "$(cnt)" = $((n0+1)) ] && [ "$f1" = 'pr create' ] && ! grep -q '^workflow run' "$T/cilog" && [ "$(grep -c '^run list --branch ' "$T/cilog")" = 1 ] && [ "$(head -1 "$T/cibody")" = 正文 ] && [ "$(cat "$T/ciprs")" = factory/r4 ] && has "$(cat "$T/o")" 'PR #7 MERGED'
cok "工作流有 pull_request 触发：land 先推、开合并请求，只等它那一趟（按提交号找），不调 gh workflow run" $?
mkb r6; mkb r7; n0=$(cnt); FAC_CI_WORKFLOW=ci.yml CIR bash "$F" land --batch wt-r6 wt-r7; a=$?; f1="$(first)"
[ $a = 0 ] && [ "$(cnt)" = $((n0+2)) ] && [ "$f1" = 'pr create' ] && ! grep -q '^workflow run' "$T/cilog" && [ "$(grep -c '^pr create ' "$T/cilog")" = 1 ] && [ "$(grep -c '^run list --branch ' "$T/cilog")" = 1 ] && has "$(cat "$T/o")" 'CI 跑了 1 次' && grep -q '^pr edit 7 --title 合 2 件：标题-r6、标题-r7' "$T/cilog" && [ "$(subs 2)" = "$(printf '标题-r6\n标题-r7')" ]
cok "批次同单件：整批那一趟先开合并请求再等，不另触发；合并请求还是 1 个、CI 1 次，标题正文换成这一批的" $?
mkb r5; n0=$(cnt); cq r5 $'ok\n'; FAC_CI_WORKFLOW=ci2.yml CIR bash "$F" land wt-r5 标题-r5 "$T/body"; a=$?; f1="$(first)"
[ $a = 0 ] && [ "$(cnt)" = $((n0+1)) ] && [ "$f1" = 'workflow run' ] && grep -qxF 'workflow run ci2.yml --ref factory/r5' "$T/cilog"
cok "工作流没有 pull_request 触发：land 照旧手动触发（cifire），等那一趟" $?
mk c1 ci1; FAC_CI_WORKFLOW=ci.yml CIR bash "$F" ci wt-c1; a=$?; grep -qxF 'workflow run ci.yml --ref factory/c1' "$T/cilog" && ! grep -q '^pr ' "$T/cilog"; b=$?
[ $a = 0 ] && [ $b = 0 ]; cok "单独跑 fac ci 不开合并请求：工作流有 pull_request 触发也照旧手动触发，不然没东西可等" $?
# 6. 批次整批没跑完：不是哪一件引起的，不查元凶、不剔件，一件不合、工作树留着，说的是没跑完不是没过
mkb r8; mkb r9; n0=$(cnt); CI_DEFAULT=fail0 CIR bash "$F" land --batch wt-r8 wt-r9; a=$?
[ $a -ne 0 ] && has "$(cat "$T/o")" '整批 CI 没跑完（排队被取消），不是没过' && ! has "$(cat "$T/o")" 'CI 红' && ! has "$(cat "$T/o")" '剔出' && ! grep -q -- '--branch batch/.*-k[0-9]' "$T/cilog" && [ "$(grep -c '^run rerun ' "$T/cilog")" = 2 ] && ! grep -q '^pr ' "$T/cilog" && [ "$(cnt)" = "$n0" ] && [ -d _tmp/wt-r8 ] && [ -d _tmp/wt-r9 ]
cok "批次整趟没跑完：重跑 2 次还这样，停下报“没跑完”，不查元凶、不剔件，一件不合" $?
for x in r2 r3 r8 r9 c1; do git worktree remove --force "_tmp/wt-$x" 2>/dev/null; git branch -qD "factory/$x" 2>/dev/null; done; date +%s > _tmp/factory/last-sweep; true


mkdir -p _tmp/factory/garden-sweep-1; echo t > .factory/weeds.md; commit_factory; sleep 1.1; echo w > _tmp/factory/garden-sweep-1/weeds-new.md; touch_rel 2 _tmp/factory/garden-sweep-1/weeds-new.md
bash "$F" tidy > "$T/o"; has "$(cat "$T/o")" '可删 wt-acc-a1' || has "$(cat "$T/o")" '留 wt-acc-a1'; has "$(cat "$T/o")" '留 wt-y'; ok "tidy 不动没合的" $?
git worktree add -q -b done "$T/r/_tmp/wt-done" HEAD; git -C _tmp/wt-done commit -q --allow-empty -m 空; bash "$F" tidy >/dev/null; [ -d _tmp/wt-done ]; a=$?; bash "$F" tidy --yes >/dev/null; [ $a = 0 ] && [ ! -d _tmp/wt-done ] && [ -d _tmp/wt-y ]; ok "tidy 默认只列，--yes 只删合完的" $?
bash "$F" swept >/dev/null 2>&1; [ $? -ne 0 ]; ok "台账没更新不给记巡园" $?
cp .factory/weeds.md "$T/weeds"; touch_rel 9 .factory/weeds.md; bash "$F" swept > "$T/o" 2>&1; has "$(cat "$T/o")" 'fac said'; ok "没看用户说过的话不给记巡园" $?
unset CLAUDE_CONFIG_DIR; L="$HOME/.claude/projects/$(pwd -P | sed 's/[^A-Za-z0-9]/-/g')"; mkdir -p "$L"; now="$(date -u +%FT%TZ)"
python3 - "$(pwd -P)" "$now" > "$L/a.jsonl" <<'E'
import json,sys
r,t=sys.argv[1:]
def p(**k): print(json.dumps(dict(timestamp=t,cwd=r,**k),ensure_ascii=False,separators=(",",":")))
p(type="user",uuid="1",origin={"kind":"human"},message={"content":"说过了别用表格"})
p(type="user",uuid="2",message={"content":"系统塞进来的 human"})
p(type="user",uuid="3",origin={"kind":"human"},message={"content":"旧话"},**{}) if 0 else print(json.dumps(dict(type="user",uuid="3",timestamp="2020-01-01T00:00:00Z",cwd=r,origin={"kind":"human"},message={"content":"很久以前的话"}),ensure_ascii=False))
p(type="assistant",message={"content":[{"type":"tool_use","input":{"file_path":"/x/skills/sk-used/SKILL.md"}}]})
p(type="assistant",message={"content":[{"type":"tool_use","input":{"command":"说说 sk-idle 是什么"}}]})
E
bash "$F" said > "$T/o"; has "$(cat "$T/o")" 别用表格 && ! has "$(cat "$T/o")" 系统塞 && ! has "$(cat "$T/o")" 很久以前; ok "said 只列用户最近亲口说的" $?
bash "$F" swept >/dev/null 2>&1; ok "看过之后能记巡园" $?; cp "$T/weeds" .factory/weeds.md; touch_rel -9 .factory/weeds.md; echo 0 > _tmp/factory/last-sweep
for s in used idle named; do mkdir -p "$HOME/.claude/skills/sk-$s"; printf -- '---\nname: sk-%s\ndescription: 干活用\n---\n' $s > "$HOME/.claude/skills/sk-$s/SKILL.md"; done
python3 -c 'import sys; p=sys.argv[1]; ls=open(p).readlines(); ls.insert(3,"disable-model-invocation: true\n"); open(p,"w").writelines(ls)' "$HOME/.claude/skills/sk-named/SKILL.md"; touch_rel -5184000 "$HOME"/.claude/skills/sk-*/SKILL.md
bash "$F" skills > "$T/o"; grep -q $'^用过\t.*sk-used' "$T/o" && grep -q $'^可删\t.*sk-idle' "$T/o" && grep -q $'^不占\t0\t.*sk-named' "$T/o"; ok "skills 分得清用过、没用过、不占地方" $?
bash "$F" health > "$T/o"; [ $? = 1 ] && has "$(cat "$T/o")" 巡园结果没读; ok "health 报没读的巡园" $?
FAKE_SLEEP=6 bash "$F" run engb j1 "$X" 60 作者 >/dev/null 2>&1 & sleep 3
FAC_WATCH_POLL=1 bash "$F" watch 0 1 > "$T/o" 2>&1; [ $? = 1 ] && has "$(cat "$T/o")" 没动静; ok "watch 抓到没动静的活" $?; wait
FAC_WATCH_POLL=1 bash "$F" watch 1 1 >/dev/null 2>&1; ok "没活时 watch 正常退出" $?
# 干完才写报告的工人：步数在涨就不算没动静
mkdir -p "$HOME/.config/factory/ext"; printf '#!/bin/sh\npython3 -c "import time; print(time.time_ns(), int(time.time()))"\n' > "$HOME/.config/factory/ext/pulse-engb"; chmod +x "$HOME/.config/factory/ext/pulse-engb"
FAKE_SLEEP=6 bash "$F" run engb j1 "$X" 60 作者 >/dev/null 2>&1 & sleep 3
bash "$F" health | grep -q 'j1.*走了'; a=$?; FAC_WATCH_POLL=1 bash "$F" watch 0 1 > "$T/o" 2>&1 && ! has "$(cat "$T/o")" 没动静; ok "步数在涨，watch 不误报" $(( $? + a )); wait; rm "$HOME/.config/factory/ext/pulse-engb"
# 卡住的工人：只有时间在变、步数不涨，要报出来
printf '#!/bin/sh\ndate +"5 %%s"\n' > "$HOME/.config/factory/ext/pulse-engb"; chmod +x "$HOME/.config/factory/ext/pulse-engb"
FAKE_SLEEP=6 bash "$F" run engb j1 "$X" 60 作者 >/dev/null 2>&1 & sleep 3
FAC_WATCH_POLL=1 bash "$F" watch 0 1 > "$T/o" 2>&1; [ $? = 1 ] && has "$(cat "$T/o")" 没动静; ok "只是重试、步数不涨，watch 报得出" $?; wait
# 只读的活被掐断：记下的要留得住
printf '#!/usr/bin/env bash\nn="$1/_tmp/notes/cutoff-engn/note.sh"; bash "$n" 第一条 >/dev/null; echo 0 > "$(dirname "$n")/limit"; bash "$n" 第二条 > "$3/said"; python3 -c "import os,sys,time; t=time.time()-330; os.utime(sys.argv[1],(t,t))" "${n%%/note.sh}/notes.md"; sleep 2; exit 124\n' > "$EN/engn"; chmod +x "$EN/engn"; printf '#!/bin/sh\necho 5 $(($(date +%%s)-330))\n' > "$HOME/.config/factory/ext/pulse-engn"; chmod +x "$HOME/.config/factory/ext/pulse-engn"
mkdir -p _tmp/factory/cutoff; cp _tmp/factory/j1/brief.md _tmp/factory/cutoff/; FAC_STEP_POLL=1 FAC_ENGINES=engn bash "$F" run engn cutoff "$X" 60 调研 > "$T/o" 2>&1; a=$?; b="$(cat "$T/o")"
[ $a = 124 ] && has "$b" 第一条 && has "$b" 第二条 && has "$b" "掐断前 5 分钟" && has "$b" 别续原会话 && [ -s _tmp/factory/cutoff/out-engn/steps ]; ok "超时也交得出已查到的，说清最后什么时候动手" $?
grep -q 到点了 _tmp/factory/cutoff/out-engn/said && grep -q 边查边记 _tmp/factory/cutoff/brief.run.md; ok "到七成就提醒工人收尾" $?; rm "$HOME"/.config/factory/ext/pulse-*
# 停本机 fac run：同一套收尾——脱组孙进程按本轮令牌清掉、WIP 和 handover 回本机、占用释放
# （负向核对：TERM 只退出不收尾，或不按令牌清孙进程，这条红）
# 用 here-doc 写：printf 的格式串里写 \" 时，macOS 的 bash 3.2 会把它转成 "，python 拿到 [sleep,90] 当场报错退出，这条就看运气
cat > "$EN/engs" <<'ENGS'
#!/usr/bin/env bash
cd "$1" || exit 2
echo wip-local > wip.txt
python3 -c "import os,time; os.setsid(); time.sleep(90)" >/dev/null 2>&1 &
python3 -c 'import subprocess,sys
try: subprocess.run(["sleep","90"],timeout=float(sys.argv[1]))
except subprocess.TimeoutExpired: sys.exit(124)' "$4"
ENGS
chmod +x "$EN/engs"
git worktree add -q _tmp/wt-stop -b stopw 2>/dev/null || git worktree add -q _tmp/wt-stop
mkdir -p _tmp/factory/lstop; printf '# 任务\n资源：cpu=0.1 mem=0.1。\n' > _tmp/factory/lstop/brief.md
FAC_LOCAL_RUN=on FAC_ENGINES=engs bash "$F" run engs lstop _tmp/wt-stop 60 审查 > "$T/o" 2>&1 & lp=$!
i=0; while [ ! -s _tmp/factory/running/lstop-engs ] && [ $i -lt 50 ]; do sleep 0.1; i=$((i+1)); done
tok="$(cut -f7 _tmp/factory/running/lstop-engs 2>/dev/null)"
i=0; while [ ! -f _tmp/wt-stop/wip.txt ] && [ $i -lt 50 ]; do sleep 0.1; i=$((i+1)); done
kill "$lp"; wait "$lp"; a=$?
wip="$(cat _tmp/factory/lstop/out-engs/fac-wip.sha 2>/dev/null)"
[ "$a" = 143 ] && [ -n "$wip" ] && git -C _tmp/wt-stop merge-base --is-ancestor "$wip" HEAD 2>/dev/null && grep -q 'wip.txt' _tmp/factory/lstop/out-engs/fac-wip-status.txt && [ -s _tmp/factory/lstop/out-engs/handover.md ] && token_gone "$tok" && ! find "$HOME/.config/factory/leases" -maxdepth 1 -type f ! -name .lock 2>/dev/null | grep -q .; rcstop=$?
[ "$rcstop" = 0 ] || { echo "--local stop fac=$a tok=$tok wip=$wip--"; cat "$T/o"; ls -la _tmp/factory/lstop/out-engs 2>&1; }
ok "本机场所被停：同一套收尾（WIP、handover、脱组孙进程清掉、占用释放）" $rcstop
# 过程打分：抽别家做的活；差评没写怎样避免就不收
mkdir -p _tmp/factory/gj/out-enga; echo r > _tmp/factory/gj/out-enga/stdout.txt; printf '{"t":"%s","job":"gj","engine":"enga","role":"作者","rc":0,"ver":"9.9.9"}\n' "$(date -u +%FT%TZ)" >> _tmp/factory/cost.jsonl
python3 "$H/scripts/audit.py" sample "$PWD/_tmp/factory" 50 engb > "$T/s1"; python3 "$H/scripts/audit.py" sample "$PWD/_tmp/factory" 50 enga > "$T/s2"; grep -q '^gj' "$T/s1" && ! grep -q '^gj' "$T/s2"; ok "打分要换一家" $?
S=_tmp/factory/garden-sweep-2; mkdir -p "$S"; echo w > "$S/weeds-new.md"; touch_rel 3 "$S/weeds-new.md"; cp "$T/s1" "$S/sample.tsv"; touch_rel 9 .factory/weeds.md; date +%s > _tmp/factory/last-said
printf 'gj\tenga\t效率\t不过\t重复读五次\t\n' > "$S/grades.tsv"; bash "$F" swept > "$T/o" 2>&1; [ $? -ne 0 ] && has "$(cat "$T/o")" 怎样能避免; ok "差评没写怎样避免，不给记巡园" $?
printf 'gj\tenga\t效率\t不过\t重复读五次\t任务书里给出文件位置\n' > "$S/grades.tsv"; bash "$F" swept > "$T/o" 2>&1 && bash "$F" stats | grep -q '^9.9.9.*0%(0/1)' && ! python3 "$H/scripts/audit.py" sample "$PWD/_tmp/factory" 50 engb | grep -q '^gj'; ok "打分进总账，不重复打" $?
bash "$F" weeds | grep -q '过程差评·效率：任务书里给出文件位置'; ok "差评自动进台账" $?
# 随带的每家工人都守约定：在工作树里跑、读到任务书、报告和错误分开写、退出码原样带回、超时 124
mkdir -p "$T/ebin" "$T/ewt"; echo 任务书正文 > "$T/eb.md"; printf '#!/usr/bin/env bash\n[ "$1" = --help ] && { echo "$FAKE_HELP"; exit; }\nsleep "${FAKE_SLEEP:-0}"; { basename "$PWD"; echo "$@"; cat; }; echo 出错 >&2; exit 7\n' > "$T/ebin/cli"; chmod +x "$T/ebin/cli"; bads=""; export FAKE_HELP=
for e in "$H"/scripts/engines/*; do [ -x "$e" ] || continue; b="${e##*/}"; if [ "$b" = agy ]; then
    cp "$H/scripts/fake-agy.py" "$T/ebin/agy"; chmod +x "$T/ebin/agy"
    old_path="$PATH"; export PATH="$T/ebin:$H/scripts/compat:$PATH"
    FAC_AGY_MODEL=fixture "$e" "$T/ewt" "$T/eb.md" "$T/eo-agy" 10 && grep -Fxq 'ewt 任务书正文' "$T/eo-agy/stdout.txt" || bads+="agy "
    echo PERMISSION_TEST > "$T/agy.md"; "$e" "$T/ewt" "$T/agy.md" "$T/eo-agy" 10 && [ -s "$T/eo-agy/stdout.txt" ] || bads+="agy-PERMISSION "
    for scenario in NOALLOW EMPTY CANCEL FAIL DELAY; do
      want=1; limit=10
      if [ "$scenario" = DELAY ]; then want=124; limit=1; fi
      echo "${scenario}_TEST" > "$T/agy.md"; "$e" "$T/ewt" "$T/agy.md" "$T/eo-agy" "$limit"; r=$?
      [ "$r" = "$want" ] && [ ! -s "$T/eo-agy/stdout.txt" ] || bads+="agy-$scenario(rc=$r) "
    done
    export PATH="$old_path"; continue
  fi
  cp "$T/ebin/cli" "$T/ebin/$b"; PATH="$T/ebin:$H/scripts/compat:$PATH" "$e" "$T/ewt" "$T/eb.md" "$T/eo-$b" 20; r=$?; o="$(cat "$T/eo-$b/stdout.txt")"
  [ $r = 7 ] && has "$o" ewt && { has "$o" 任务书正文 || has "$o" eb.md; } && has "$(cat "$T/eo-$b/stderr.txt")" 出错 || bads+="$b "
  FAKE_SLEEP=5 PATH="$T/ebin:$H/scripts/compat:$PATH" "$e" "$T/ewt" "$T/eb.md" "$T/eo-$b" 1; [ $? = 124 ] || bads+="${b}超时 "; done
[ -z "$bads" ]; ok "随带的工人都守约定 $bads" $?
# 两份工作树，两份报告。只用替身和一次性仓库，配置过备份和远程也不外派。
(
  export PATH="$T/ebin:$PATH" FAC_CODEX_MODEL=test-model FAC_LOCAL_RUN=on FAC_HOST=unused
  git init -q --bare "$T/backup.git" && git remote add backup "$T/backup.git" || exit 1
  for i in 1 2; do
    git worktree add -qb "probe$i" "$T/slot $i" || exit 1
    mkdir -p "_tmp/factory/probe$i"; echo "task$i" > "_tmp/factory/probe$i/brief.md"
    FAKE_SLEEP=1 bash "$F" run codex "probe$i" "$T/slot $i" 20 调研 >/dev/null 2>&1 &
  done
  wait
  for i in 1 2; do
    o="_tmp/factory/probe$i/out-codex"; [ "$(cat "$o/rc")" = 7 ] && grep -Fxq "slot $i" "$o/stdout.txt" &&
      grep -Fxq "task$i" "$o/stdout.txt" && grep -Fxq 'exec --ephemeral --dangerously-bypass-approvals-and-sandbox --model test-model -' "$o/stdout.txt" || exit 1
  done
  [ -z "$(git -C "$T/backup.git" for-each-ref)" ]
); ok "Codex 并行派工不串任务、模型参数和退出码正确、本机模式不推备份" $?
git remote remove backup
# 用确有差异的分支验证，防止空改动先被拦。
echo change > "$T/slot 1/change"; git -C "$T/slot 1" add change; git -C "$T/slot 1" commit -qm change
! FAC_AUTHOR=codex PATH="$T/ebin:$PATH" bash "$F" accept a1 codex "$T/slot 1" > "$T/o" 2>&1 && grep -q '就是作者' "$T/o"; ok "Codex 不能给自己验收" $?
PATH="$T/ebin:$H/scripts/compat:$PATH" "$H/scripts/engines/zcode" "$T/ewt" "$T/eb.md" "$T/eo-zcode" 20; grep -q yolo "$T/eo-zcode/stdout.txt" && ! grep -q toolsearch "$T/eo-zcode/stdout.txt"; a=$?; FAKE_HELP='--toolsearch-mode' PATH="$T/ebin:$H/scripts/compat:$PATH" "$H/scripts/engines/zcode" "$T/ewt" "$T/eb.md" "$T/eo-zcode" 20; grep -q 'toolsearch-mode auto' "$T/eo-zcode/stdout.txt" && [ $a = 0 ]; ok "旧版 ZCode 不带它不认识的参数" $?
"$H/scripts/compat/timeout" 1 bash -c "(sleep 3; echo 还活着 > '$T/leak') & wait"; r=$?; sleep 3; [ $r = 124 ] && [ ! -e "$T/leak" ]; ok "没有 timeout 的机器，超时也停得干净" $?
mk nv nv; : > _tmp/wt-nv/.agents/skills/verify-x/features/README.md; git -C _tmp/wt-nv commit -qam 功能地图是空的; mk nv2 nv2; git -C _tmp/wt-nv2 rm -rqf .agents && git -C _tmp/wt-nv2 commit -qm 没验收skill; mkdir -p _tmp/factory/nv2acc; printf '验收\n需要：无界面\n' > _tmp/factory/nv2acc/brief.md; FAC_AUTHOR=enga bash "$F" accept nv2acc engb wt-nv2 > "$T/o2" 2>&1 && bad=1; mkdir -p _tmp/factory/nvacc; printf '验收\n需要：无界面\n' > _tmp/factory/nvacc/brief.md
FAC_AUTHOR=enga bash "$F" accept nvacc engb wt-nv > "$T/o" 2>&1; a=$?; has "$(cat "$T/o")" '验收 skill 和功能地图还不齐' && has "$(cat "$T/o2")" '验收 skill 和功能地图还不齐'; b=$?; FAC_NO_VERIFIER=空仓库 FAC_AUTHOR=enga bash "$F" accept nvacc engb wt-nv > "$T/o" 2>&1; ! has "$(cat "$T/o")" '还不齐' && [ $a -ne 0 ] && [ $b = 0 ] && grep -q 没有验收skill _tmp/factory/bypass.tsv; ok "验收 skill 没有或不齐（空功能地图）不派验收，绕过要写理由" $?
for w in nv nv2 acc-nvacc acc-nv2acc; do git worktree remove --force _tmp/wt-$w 2>/dev/null; done; git branch -qD nv nv2 2>/dev/null; true
echo "== 体检和放行"
git init -q "$T/p"; pushd "$T/p" >/dev/null; printf '_tmp/\n' > .gitignore; echo MIT > LICENSE; { echo '[图](没有.png)'; head -c 900 /dev/zero | tr '\0' a; } > README.md
echo '{"name":"p","version":"1.0.0","description":"d","license":"MIT","repository":"x","main":"没有.js"}' > package.json; echo 'x=1' > i.js; git add -A; git commit -qm a
bash "$F" repo > "$T/o"; r=$?; [ $r -ne 0 ] && has "$(cat "$T/o")" '没有.png' && has "$(cat "$T/o")" 'main → 没有.js'; ok "体检查得出死链接和坏入口" $?
echo "k=npm_$(head -c 36 /dev/zero | tr '\0' b)" >> i.js; git commit -qam b; bash "$F" repo > "$T/o"; has "$(cat "$T/o")" '\[密钥\] i.js'; ok "体检查得出密钥" $?
echo 'x=1' > i.js; sed 1d README.md > "$T/r1" && mv "$T/r1" README.md; sed 's/没有.js/i.js/' package.json > "$T/p1" && mv "$T/p1" package.json; git commit -qam c; bash "$F" repo >/dev/null; ok "改好了体检就过" $?
bash "$F" ready > "$T/o" 2>&1; [ $? -ne 0 ] && has "$(cat "$T/o")" 还差外人审; ok "没有外人审不放行" $?
mkdir -p _tmp/factory/rel; printf '提交号：%s\n资源：cpu=0.1 mem=0.1。\n' "$(git rev-parse HEAD)" > _tmp/factory/rel/brief.md
FAKE_SAY='结论：NO' bash "$F" run engb rel "$PWD" 60 审查 >/dev/null 2>&1; bash "$F" ready rel > "$T/o" 2>&1; [ $? -ne 0 ] && has "$(cat "$T/o")" "结论是：NO"; ok "外人判 NO 就不放行" $?
FAKE_SAY='**结论：YES**' bash "$F" run engb rel "$PWD" 60 审查 >/dev/null 2>&1; bash "$F" ready rel > "$T/o" 2>&1; ok "外人判 YES 就放行" $?
has "$(cat "$T/o")" '没做过发版前体验'; ok "没排版本也没做过体验的，放行时提醒一句" $?
echo .factory/ >> .git/info/exclude; mkdir -p .factory; printf '| 版本 | 状态 |\n|---|---|\n| v1 | 在做 |\n' > .factory/versions.md; bash "$F" ready rel > "$T/o" 2>&1; a=$?; FAC_NO_TRIAL=急 bash "$F" ready rel >/dev/null 2>&1; [ $? = 0 ] && [ $a -ne 0 ] && has "$(cat "$T/o")" '发版前体验 v1 还没过'; ok "有版本规划的，发版前体验没过不放行" $?
printf '| 版本 | 状态 |\n|---|---|\n| v1 | 已发 |\n| v2 | 没开始，在做准备 |\n' > .factory/versions.md; bash "$F" ready rel > "$T/o" 2>&1; a=$?; printf '| v3 | 在做 |\n| v4 | 在做 |\n' >> .factory/versions.md; bash "$F" ready rel > "$T/o2" 2>&1; b=$?
[ $a -ne 0 ] && [ $b -ne 0 ] && has "$(cat "$T/o")" '恰好一版' && has "$(cat "$T/o2")" 'v3 v4'; ok "版本规划里没有或有两版“在做”，都不放行" $?; rm -f .factory/versions.md
mkdir -p .factory/trial; printf '## 这版修\n| 编号 | 状态 |\n|---|---|\n| T1 | 待修 |\n' > .factory/trial/v9.md; bash "$F" ready rel > "$T/o" 2>&1; [ $? -ne 0 ] && has "$(cat "$T/o")" '发版前体验 v9'; ok "没有版本规划、做过体验的，体验没过也不放行" $?; rm -rf .factory
echo b >> i.js; git commit -qam d; bash "$F" ready rel > "$T/o" 2>&1; [ $? -ne 0 ] && has "$(cat "$T/o")" 不是现在这个提交; ok "审完又改过要重审" $?; popd >/dev/null
echo "== 安装和更新"
V="$(sed -n 's/^> \([0-9][^ ]*\) .*/\1/p' "$H/SKILL.md" | head -1)"
[ -n "$V" ] && grep -qF "\"version\": \"$V\"" "$H/package.json" && grep -q "^## $V\( \|\$\)" "$H/CHANGELOG.md"; ok "三处版本号一致（${V}）" $?
U="$T/up"; mkdir -p "$U"; (cd "$H" && tar -c --exclude=.git --exclude=_tmp --exclude=assets .) | tar -x -C "$U"; cd "$U"; git init -q; unset FAC_CHANNEL FAC_AUTO_UPDATE FAC_UPDATE_CHECK FAC_DEV
# 从软链接叫 update.sh 和 scripts/release，认的是真文件所在的目录（去掉 readlink -f 那一版认错了：读错 SKILL.md、在错的目录读版本）。软链接旁边放一份假版本号，认错就露馅
SL="$T/slink"; mkdir -p "$SL/real/scripts" "$SL/via/bin"; cp "$H/SKILL.md" "$SL/real/"; cp "$H/scripts/update.sh" "$H/scripts/release" "$SL/real/scripts/"; (cd "$SL/real" && git init -q)
printf '> 假的 ·\n' > "$SL/via/SKILL.md"; ln -s "$SL/real/scripts/update.sh" "$SL/via/bin/factory-update"; ln -s ../real/scripts/release "$SL/via/release"; ln -s ../release "$SL/via/bin/factory-release"; ln -s real "$SL/linkreal"
a="$(bash "$SL/via/bin/factory-update" version | sed 's/（.*//')"; b="$(bash "$SL/linkreal/scripts/update.sh" version | sed 's/（.*//')"; bash "$SL/via/bin/factory-release" > "$T/o" 2>&1; c=$?
[ "$a" = "$V" ] && [ "$b" = "$V" ] && [ $c -ne 0 ] && has "$(cat "$T/o")" 要在 beta 分支上发; ok "从软链接（绝对的、相对的、套两层的、目录是软链接的）叫 update.sh 和 scripts/release，读的是真目录里的版本" $?
rel() { sed "s/^> [0-9][^ ]* ·/> $1 ·/" SKILL.md > SKILL.md.tmp && mv SKILL.md.tmp SKILL.md; printf '# x\n\n## %s\n新的%s\n' "$1" "$1" > CHANGELOG.md; git add -A; git commit -qm "$1"; git tag "v$1"; }
rel 0.9.0; rel 0.10.0-beta.2; export CLAUDE_CONFIG_DIR="$T/cc" FACTORY_REPO="file://$U"; D="$CLAUDE_CONFIG_DIR/skills/factory"; ni() { node "$H/scripts/install.mjs" "$@"; }
CDX="$HOME/.agents/skills/factory"
mkdir -p "$T/other/.agents/skills/factory/scripts"
echo 'touch "$HOME/ran"' > "$T/other/.agents/skills/factory/scripts/update.sh"
! HOME="$T/other" ni --codex > "$T/o" 2>&1 && [ ! -e "$T/other/ran" ]; ok "不运行同名目录里的陌生更新脚本" $?
ni --codex > "$T/o" 2>&1 && grep -Fq '$factory' "$T/o" && [ -x "$CDX/fac" ] && grep -Fq '$factory' "$CDX/agents/openai.yaml" && [ ! -e "$CLAUDE_CONFIG_DIR" ]; ok "只装 Codex，不写 Claude 目录" $?
ni > "$T/o" 2>&1 && [ "$(bash "$D/fac" version | sed 's/（.*//')" = 0.9.0 ]; ok "npx 装的是正式版，不是测试版" $?
bash "$D/fac" update > "$T/o" 2>&1 && has "$(cat "$T/o")" 已经是最新; ok "没有新正式版就不动" $?
rel 0.10.0; rm -f "$HOME/.config/factory/latest-"*; bash "$D/scripts/update.sh" notice | grep -q '新版 0.10.0' && bash "$D/scripts/update.sh" notice | grep -q '新版 0.10.0'; ok "自动发现新版" $?
ls "$HOME/.config/factory/running/"* >/dev/null 2>&1; a=$?; echo > "$HOME/.config/factory/running/999999999"; bash -c 'exec -a "fac run x" sleep 30' & fp=$!; sleep 1; : > "$HOME/.config/factory/running/$fp"; bash "$D/fac" update > "$T/o" 2>&1; [ $? -ne 0 ] && [ $a -ne 0 ] && has "$(cat "$T/o")" 还有工人在跑 && [ "$(bash "$D/fac" version | sed 's/（.*//')" = 0.9.0 ]; ok "有活在跑不换版本，干完了不留登记" $?; kill $fp; wait 2>/dev/null
CLAUDE_CONFIG_DIR="$T/no-cc" ni --codex > "$T/o" 2>&1 && [ "$(bash "$CDX/fac" version | sed 's/（.*//')" = 0.10.0 ] && [ ! -e "$T/no-cc" ]; ok "Codex 重装能更新，不装 Claude 快捷命令" $?
mv "$CDX" "$T/linked"; ln -s "$T/linked" "$CDX"
! ni --codex > "$T/o" 2>&1 && grep -q 软链接 "$T/o" && [ -L "$CDX" ]; ok "安装器不切换软链接指向的检出" $?
echo x >> "$D/SKILL.md"; bash "$D/fac" update > "$T/o" 2>&1; [ $? -ne 0 ] && [ "$(bash "$D/fac" version | sed 's/（.*//')" = 0.9.0 ]; ok "用户改过的文件不覆盖" $?; git -C "$D" checkout -q -- SKILL.md
sleep 30 & op=$!; : > "$HOME/.config/factory/running/$op"   # 登记过的进程号被别的程序占了，不算有活在跑
ni > "$T/o" 2>&1 && has "$(cat "$T/o")" 新的0.10.0 && [ "$(bash "$D/fac" version | sed 's/（.*//')" = 0.10.0 ]; ok "再跑一次 npx 就是更新" $?
echo 'if (' >> scripts/fac; rel 0.11.0-beta.1; bash "$D/fac" update beta > "$T/o" 2>&1; [ $? -ne 0 ] && has "$(cat "$T/o")" 已退回 && [ "$(bash "$D/fac" version)" = "0.10.0（测试版通道）" ]; ok "换到测试版；新版是坏的就退回" $?
mkdir -p "$T/cc2/skills/factory"; echo 别动 > "$T/cc2/skills/factory/a"; CLAUDE_CONFIG_DIR="$T/cc2" ni >/dev/null 2>&1; [ $? -ne 0 ] && [ "$(ls "$T/cc2/skills/factory")" = a ]; ok "不覆盖别人的目录" $?
mkdir -p "$T/cc3/skills"; chmod 555 "$T/cc3/skills"; CLAUDE_CONFIG_DIR="$T/cc3" ni > "$T/o" 2>&1; r=$?; chmod 755 "$T/cc3/skills"; [ $r -ne 0 ] && has "$(cat "$T/o")" 写权限 && ! has "$(cat "$T/o")" fatal; ok "装不进去时一句话说清" $?
kill $op 2>/dev/null; unset CLAUDE_CONFIG_DIR FACTORY_REPO
# 修 bug 直接发正式版，但不许把 beta 上没转正的功能带出去
mkdir -p "$T/rb" "$T/rbin"; (cd "$H" && tar -c --exclude=.git --exclude=_tmp .) | tar -x -C "$T/rb"; cd "$T/rb"; printf '#!/bin/sh\n[ "$1" = run ] && echo success\nexit 0\n' > "$T/rbin/gh"; chmod +x "$T/rbin/gh"
sed 's/^> [0-9][^ ]* ·/> 1.2.3 ·/' SKILL.md > "$T/s" && mv "$T/s" SKILL.md; sed 's/"version": "[^"]*"/"version": "1.2.3"/' package.json > "$T/s" && mv "$T/s" package.json; printf '# x\n\n## 1.2.3\n修\n' > CHANGELOG.md; git init -q; git add -A; git commit -qm a; git init -q --bare "$T/rb.git"; git remote add origin "$T/rb.git"; git push -q origin HEAD:main HEAD:beta
rls() { READY_OK=x README_OK=x PATH="$T/rbin:$PATH" bash scripts/release > "$T/o" 2>&1; }
git checkout -q -b beta; git commit -q --allow-empty -m 新功能; git push -q origin beta; rls; [ $? -ne 0 ] && has "$(cat "$T/o")" 没转正; ok "没转正的功能不会跟着修 bug 发出去" $?
git checkout -q -b hotfix origin/main; git commit -q --allow-empty -m 修; git push -q origin hotfix; rls && [ "$(git ls-remote origin refs/heads/main | cut -f1)" = "$(git rev-parse HEAD)" ]; ok "修 bug 不等测试期，直接发正式版" $?
printf '#!/bin/sh\ncase "$1 $2" in "run "*) echo success;; "repo view") echo me;; "pr list") [ -n "$GH_PRFAIL" ] && exit 1; echo stranger; echo me;; esac\nexit 0\n' > "$T/rbin/gh"
sed 's/^> [0-9][^ ]* ·/> 1.2.4 ·/' SKILL.md > "$T/s" && mv "$T/s" SKILL.md; sed 's/"version": "[^"]*"/"version": "1.2.4"/' package.json > "$T/s" && mv "$T/s" package.json; printf '# x\n\n## 1.2.4\n修\n' > CHANGELOG.md; git commit -qam b; git push -q origin hotfix
rls; [ $? -ne 0 ] && has "$(cat "$T/o")" 贡献者墙; a=$?; GH_PRFAIL=1 rls; [ $? -ne 0 ] && has "$(cat "$T/o")" 查不到; b=$?
for f in README.md README.en.md; do echo '<a href="https://github.com/stranger">' >> $f; done; git commit -qam c; git push -q origin hotfix; rls; c=$?
[ $a = 0 ] && [ $b = 0 ] && [ $c = 0 ]; ok "合了别人的 PR、没上贡献者墙不让发；gh 查不了也不让发；上了墙就能发" $?
# npx skills add 这类工具会解开软链接、不带 .git
mkdir -p "$T/cp"; (cd "$H" && tar -ch --exclude=.git --exclude=_tmp --exclude=assets .) | tar -x -C "$T/cp"; bash "$T/cp/fac" version | grep -q "^$V" && bash "$T/cp/fac" update | grep -q 'npx skills update'; ok "被别的工具复制安装也能用" $?
echo "== 场所盘点（假 ssh、假 colab，不连真机器）"
PB="$T/probebin"; mkdir -p "$PB"; rm -rf "$HOME/.config/factory/probe" "$HOME/.config/factory/places" "$HOME/.config/factory/hosts" "$HOME/.config/factory/migrate" "$HOME/.config/factory/policy"
cat > "$PB/fake-remote" <<'E'
#!/usr/bin/env bash
# 在受控的假远程里执行真探测脚本：PATH 只放核心命令和按环境变量造出来的工具，能藏 /proc 就藏。
set -u
cmd="${1:-}"
b64=$(printf '%s\n' "$cmd" | sed -n 's/^(echo \([^ ]*\).*/\1/p')
[ -n "$b64" ] || exit 11
R=$(mktemp -d); trap 'rm -rf "$R"' EXIT
printf '%s' "$b64" | base64 -d > "$R/script" 2>/dev/null || exit 12
mkdir -p "$R/bin" "$R/proc" "$R/home/.local/bin"
memtot="${PMEMTOT:-16}"; memfree="${PMEMFREE:-8}"
printf 'MemTotal:       %s kB\nMemAvailable:   %s kB\n' "$((memtot*1048576))" "$((memfree*1048576))" > "$R/meminfo"
case "${POS:-linux}" in macos|Darwin) : ;; *)
  cp "$R/meminfo" "$R/proc/meminfo"
  echo 'cpu  100 0 100 800 0 0 0 0 0 0' > "$R/proc/stat"
  echo "${PLOAD1:-0.50} 0.40 0.30 1/100 123" > "$R/proc/loadavg";;
esac
sed 's|/proc/stat|'"$R/proc/stat"'|g' "$R/script" > "$R/script.fixed" && mv "$R/script.fixed" "$R/script"
awkp="$(command -v awk)"; cat > "$R/bin/awk" <<EOF
#!/bin/sh
case "\${2:-}" in
/proc/meminfo) case "${POS:-linux}" in macos|Darwin) exec "$awkp" "\$@";; *) exec "$awkp" "\$1" "$R/meminfo";; esac;;
/proc/loadavg) case "${POS:-linux}" in macos|Darwin) exec "$awkp" "\$@";; *) exec "$awkp" "\$1" "$R/proc/loadavg";; esac;;
esac
exec "$awkp" "\$@"
EOF
for x in sed grep wc tr ls sleep cat; do p="$(command -v "$x")" && ln -s "$p" "$R/bin/$x"; done
cat > "$R/bin/uname" <<'F'
#!/bin/sh
case "${1:-}" in
-s) case "${POS:-linux}" in macos|Darwin) echo Darwin;; *) echo Linux;; esac;;
-m) echo x86_64;;
*) echo Linux;;
esac
F
cat > "$R/bin/nproc" <<'F'
#!/bin/sh
echo "${PCPU:-4}"
F
cat > "$R/bin/sysctl" <<'F'
#!/bin/sh
case "${2:-}" in
hw.ncpu) echo "${PCPU:-4}";;
hw.memsize) echo $(( ${PMEMTOT:-16} * 1073741824 ));;
vm.pagesize) echo 4096;;
vm.loadavg) echo "{ ${PLOAD1:-0.50} 0.40 0.30 }";;
esac
F
cat > "$R/bin/vm_stat" <<'F'
#!/bin/sh
pages=$(( ${PMEMFREE:-8} * 262144 ))
echo 'Mach Virtual Memory Statistics: (page size of 4096 bytes)'
echo "Pages free:                               ${pages}."
echo 'Pages inactive:                             0.'
F
cat > "$R/bin/df" <<'F'
#!/bin/sh
echo 'Filesystem     1K-blocks    Used Available Use% Mounted on'
echo "/dev/x           100000000 1000000 $(( ${PDISK:-40} * 1048576 ))  1% /"
F
cat > "$R/bin/curl" <<'F'
#!/bin/sh
if [ -n "${CURL_BARRIER:-}" ]; then
  echo "rstart $$" >> "$CURL_LOG"
  while [ ! -e "$CURL_BARRIER" ]; do sleep 0.05; done
  echo "rend $$" >> "$CURL_LOG"
else
  s="${CURL_SLEEP:-0}"
  [ "$s" = 0 ] || sleep "$s"
fi
case "${PNET:-ok}" in ok) printf 200; exit 0;; *) printf 000; exit 7;; esac
F
mk() { case "$2" in ok|yes) printf '#!/bin/sh\nexit 0\n' > "$R/bin/$1"; chmod +x "$R/bin/$1";; esac; }
mkhome() { case "$2" in ok|yes) printf '#!/bin/sh\nexit 0\n' > "$R/home/.local/bin/$1"; chmod +x "$R/home/.local/bin/$1";; esac; }
mk node "${PNODE:-ok}"; mk java "${PJAVA:-ok}"; mk python3 "${PPYTHON3:-ok}"
case "${PDOCKER:-no}" in
ok) printf '#!/bin/sh\nexit 0\n' > "$R/bin/docker"; chmod +x "$R/bin/docker";;
version-only) printf '#!/bin/sh\ncase "$1" in --version|-version|version) exit 0;; info) exit 1;; esac\nexit 0\n' > "$R/bin/docker"; chmod +x "$R/bin/docker";;
esac
mk npm no; mk pnpm no; mk mvn no; mk uv no; mk bwrap no; mk sandbox-exec no
mk claude "${PCLAUDE:-no}"; mkhome devin "${PCLI_DEVIN:-no}"; mkhome zcode "${PCLI_ZCODE:-no}"; mkhome agy "${PCLI_AGY:-no}"; mkhome codex "${PCLI_CODEX:-no}"; mkhome pi "${PCLI_PI:-no}"
case "${PCHROME:-no}" in ok) mk chrome ok;; google|google-chrome) mk google-chrome ok;; chromium) mk chromium ok;; esac
cat > "$R/bin/pgrep" <<'F'
#!/bin/sh
case "${PYIELD:-no}" in yes|1) exit 0;; *) exit 1;; esac
F
chmod +x "$R/bin"/* 2>/dev/null || :
# 驱动自检的假远程（替身 ssh 给了 FAKE_PROBE_HOME）：探测在它那个家里跑，和 push、prepare 落的是同一个家——那边 ~/.config/factory/config 写的 FAC_TOOLS_DIR 才探得到，
# 机器探测带回的 tools= 才和 prepare 记进沙箱缓存的对得上（以前探测另起一个临时家，两边永远对不上，沙箱缓存一次也不命中，冷却那处的原因里也带不出“沙箱里缺”）。
# 假工人命令照旧从临时家的 ~/.local/bin 找（PCLI_* 管它们），排在假远程自己的 ~/.local/bin 后面。没给假远程的家时 PATH 和以前一模一样：
# ~/.local/bin 只由 fac_path cli 补（“探测脚本补 ~/.local/bin”那条负向核对靠它）
if [ -n "${FAKE_PROBE_HOME:-}" ]; then ph="$FAKE_PROBE_HOME"; ppath="$ph/.local/bin:$R/bin:$R/home/.local/bin"; else ph="$R/home"; ppath="$R/bin"; fi
if command -v unshare >/dev/null 2>&1 && unshare -rm true 2>/dev/null; then
  unshare -rm sh -c 'mount --bind "$1/proc" /proc 2>/dev/null || :; HOME="$3" PATH="$4" /bin/sh "$2"' sh "$R" "$R/script" "$ph" "$ppath"
else
  HOME="$ph" PATH="$ppath" /bin/sh "$R/script"
fi
E
cat > "$PB/ssh" <<'E'
#!/usr/bin/env bash
# 替身 ssh，照真机行为：带 -n 时标准输入是 /dev/null（不读 stdin）；执行的是命令行最后那个参数。
# 命令必须是 base64 管道（探测脚本走命令行传）；是 sh/空/别的说明喂错了（比如还想从 stdin 喂脚本），当连不上。
if [ "${1:-}" = "-G" ]; then cp=none; for a in "$@"; do case "$a" in ControlPath=*) cp="${a#ControlPath=}";; esac; done; printf 'controlpath %s\ncontrolmaster no\n' "$cp"; exit 0; fi   # 真 ssh -G 打生效的配置，这里只认选项里带的 ControlPath；不记日志
nf=0; last=""
for a in "$@"; do [ "$a" = "-n" ] && nf=1; last="$a"; done
tgt="${@:(-2):1}"
echo "$tgt nf=$nf" >> "$SSH_LOG"
# 每台假机器自己的探测参数：<替身目录>/hostenv/<主机名> 一行一个 KEY=VALUE，盖过外面给的（要一处有 Chrome、一处没有时用）
he="$(dirname "$0")/hostenv/$tgt"; [ ! -f "$he" ] || { set -a; . "$he"; set +a; }
[ -z "${SSH_ARGS_LOG:-}" ] || printf '%s\n' "$*" >> "$SSH_ARGS_LOG"   # 带了参数日志就记全参数（插件 connect 的 ssh 选项有没有用上，看这里）
# 复用主连接失效（标志文件在，真机出过）：-O check 照样报活，别的命令全卡在死连接上，直到 -O exit 把旧主连接拆掉
if [ -n "${DRIVER_REMOTE_HOME:-}" ] && [ -f "$DRIVER_REMOTE_HOME/muxdead" ]; then
  case " $* " in *" -O exit "*) rm -f "$DRIVER_REMOTE_HOME/muxdead"; exit 0;; *" -O check "*) exit 0;; esac
  sleep 1000
fi
# 驱动自检只要一个持久假远程：base64 命令解开跑，git-upload-pack/receive-pack 这类原样跑；都落在 DRIVER_REMOTE_HOME。
# 探测脚本（解出来带 FACPROBE1）仍交给 fake-remote：PCPU/PMEM*/PLOAD1 这些假环境生效，不读跑自检那台机器的真负载。
# git 协议要走 stdin/stdout，不能像探测替身那样先偷吃 stdin。
FR="$(cd "$(dirname "$0")" && pwd)/fake-remote"
if [ -n "${DRIVER_REMOTE_HOME:-}" ]; then
  eval "rh=\${DRIVER_REMOTE_HOME_$tgt:-\$DRIVER_REMOTE_HOME}"   # 一台一个家：登记了 DRIVER_REMOTE_HOME_<主机名> 就用它（两台假远程行为不一样的用例）
  mkdir -p "$rh"; export HOME="$rh"; cd "$HOME" || exit 1
  [ ! -f "$HOME/loadavg" ] || export FAC_LOADAVG="$(cat "$HOME/loadavg")"   # 这台假远程机的负载钉住：<假远程家目录>/loadavg 在就按它读（runner 记验收起止负载用；主控机设的不传过来）
  [ -f "$rh/down" ] && exit 255
  case "$last" in
  *base64*)
    b64=$(printf '%s\n' "$last" | sed -n 's/^(echo \([^ ]*\).*/\1/p')
    if printf '%s' "$b64" | base64 -d 2>/dev/null | grep -q 'FACPROBE1'; then FAKE_PROBE_HOME="$rh" exec "$FR" "$last"; fi   # 探测也在这个家里跑：和 prepare 看到的是同一份 config
    printf '%s' "$b64" | base64 -d | bash;;
  *) bash -c "$last";;
  esac
  exit $?
fi
[ "$nf" = 0 ] && cat >/dev/null 2>&1 || true
case "$last" in *base64*) : ;; *) exit 1;; esac
case "${FAKE_MODE:-motd}" in
motd-only) echo "Welcome to $tgt"; echo "banner2"; exit 0;;
fail) exit 255;;
esac
[ -z "${SSH_DELAY:-0}" ] || [ "${SSH_DELAY:-0}" = 0 ] || sleep "$SSH_DELAY"
echo "Welcome banner 几行"; echo "another motd"
# SSH_CRUD：照包了一层 pty 的通道，输出带 NUL、\r\n，标记行里还夹一个孤立的 \r；看 places.py 洗不洗
if [ -n "${SSH_CRUD:-}" ]; then printf '\000banner\r\n'; "$FR" "$last" | sed 's/FACPROBE1 os=/FACPROBE1Xos=/' | tr 'X' '\r'; exit $?; fi
exec "$FR" "$last"
E
cat > "$PB/rsync" <<'E'
#!/usr/bin/env python3
# 替身 rsync：只认识 主机:路径，把远程侧映到 DRIVER_REMOTE_HOME；本地路径不动。
import os,sys,shutil,time
hang=os.environ.get('RSYNC_HANG','')   # 带 RSYNC_HANG 的那一串出现在参数里就挂着不返回（真机出过：拉回的 rsync 挂了 2 小时）
if hang and any(hang in x for x in sys.argv[1:]): time.sleep(1000)
cut=os.environ.get('RSYNC_CUT','')     # <参数里的一串>=<次数文件>：文件里的数大于 0 就减一、装成连接断了（退出 12）；没带 -z 的永远断（真机：大文件不压缩每次断在同一处）
if cut and any(cut.split('=')[0] in x for x in sys.argv[1:]):
    f=cut.split('=',1)[1]; n=int(open(f).read())
    if n>0 or '-az' not in sys.argv:
        open(f,'w').write(str(n-1)); sys.stderr.write('rsync: connection unexpectedly closed (1599005 bytes received so far)\n'); sys.exit(12)
args=[x for x in sys.argv[1:] if not x.startswith('-')]
if len(args)<2: sys.exit(1)
srcs,dest=args[:-1],args[-1]
root=os.environ.get('DRIVER_REMOTE_HOME','')
slow=float(os.environ.get('RSYNC_SLOW','0') or 0)   # 每拷一个文件歇一下：两件同时推同一处时，才看得出中途有没有半份
if os.environ.get('RSYNC_RSH_LOG'): open(os.environ['RSYNC_RSH_LOG'],'a').write(os.environ.get('RSYNC_RSH','(没设)')+'\n')
for a_ in sys.argv[1:]:
    if ':' in a_ and not a_.startswith('/'):
        if a_.split(':',1)[0] == os.environ.get('RSYNC_FAIL_HOST',''): sys.exit(1)
def mp(p):
    if ':' in p and not p.startswith('/'):
        h,r=p.split(':',1)
        return os.path.join(os.environ.get('DRIVER_REMOTE_HOME_'+h) or root,r)
    return p
dest=mp(dest)
multi=len(srcs)>1 or dest.endswith('/') or os.path.isdir(dest)
if multi: os.makedirs(dest,exist_ok=True)
else: os.makedirs(os.path.dirname(dest) or '.',exist_ok=True)
for s in srcs:
    s=mp(s); base=os.path.basename(s.rstrip('/'))
    if s.endswith('/'):
        os.makedirs(dest,exist_ok=True)
        for x in os.listdir(s):
            if x == 'note.sh': continue
            a=os.path.join(s,x); b=os.path.join(dest,x)
            if slow: time.sleep(slow)
            if os.path.isdir(a): shutil.copytree(a,b,dirs_exist_ok=True)
            else: shutil.copy2(a,b)
    elif os.path.isdir(s): shutil.copytree(s,os.path.join(dest,base) if multi else dest,dirs_exist_ok=True)
    else: shutil.copy2(s,os.path.join(dest,base) if multi else dest)
E
cat > "$PB/colab" <<'E'
#!/usr/bin/env bash
if [ "${1:-}" = usage ]; then
  echo "[colab] A new version of Colab CLI is available: 0.8.1 (current: 0.8.0)"
  echo "[colab] Run 'colab update' to update."
  echo "[colab] To silence this check, set it in settings.json"
  echo ""
  echo "Current balance: 147.95 compute units"
  echo "Usage rate: 0.00/hr"
  echo "Active assignments: 0"
fi; exit 0
E
cat > "$PB/curl" <<'E'
#!/bin/sh
echo curl >> "$CURL_LOG"
if [ -n "${CURL_BARRIER:-}" ]; then
  echo "lstart $$" >> "$CURL_LOG"
  while [ ! -e "$CURL_BARRIER" ]; do sleep 0.05; done
  echo "lend $$" >> "$CURL_LOG"
else
  s="${CURL_SLEEP:-0}"
  [ "$s" = 0 ] || sleep "$s"
fi
case "${PNET:-ok}" in ok) printf 200; exit 0;; *) printf 000; exit 7;; esac
E
cat > "$PB/claude" <<'E'
#!/usr/bin/env bash
exit 0
E
chmod +x "$PB/colab" "$PB/curl" "$PB/claude" "$PB/ssh" "$PB/fake-remote" "$PB/rsync"
export SSH_LOG="$T/sshlog" SSH_ARGS_LOG="$T/sshargs" CURL_LOG="$T/curllog"; : > "$SSH_LOG"; : > "$SSH_ARGS_LOG"; : > "$CURL_LOG"
PL() { PATH="$PB:$PATH" python3 "$H/scripts/places.py" "$@"; }
mkprobe() { printf '%s\n' "$1" > "$HOME/.config/factory/places"; rm -rf "$HOME/.config/factory/probe"; : > "$SSH_LOG"; }

# 1. 欢迎语混进输出仍解析对（负向核对：解析不认 FACPROBE1 标记行这条改回去就红）
mkprobe 'ph1 host fakeh1'
PL --now > "$T/o" 2>&1; grep -q '^ph1' "$T/o" && grep -q 'cpu\|4/16G' "$T/o" && grep -A1 '^ph1' "$T/o" | grep -q '构建'; ok "欢迎语混进探测输出仍解析对" $?

# 1b. 全自检唯一读真机负载/资源的一条：真探测脚本本身要在本机跑一遍，解析得出、负载读得出；
#      其余替身场所和本机调度都用上面钉的假值（负向核对：脚本不打 FACPROBE1 或 loadfree，这条红）
PATH="$PB:$PATH" python3 -c "import sys,subprocess; sys.path.insert(0,'$H/scripts'); import places; o=subprocess.run(['sh','-c',places.remote_cmd(places.PROBE_SH)],capture_output=True,text=True,timeout=30).stdout; f=places.parse_probe(o); lf=(f or {}).get('loadfree',''); sys.exit(0 if lf.replace('.','',1).isdigit() else 1)"; ok "真探测脚本本机跑一遍解析得出、读得出负载" $?

# 1c. 本机网络探测也走 curl，自检用假 curl 不联网（负向核对：走 urllib 真联网时 CURL_LOG 是空的，这条红）
: > "$CURL_LOG"; PL --fresh --now >/dev/null 2>&1; grep -q curl "$CURL_LOG"; ok "本机网络探测走 curl，自检不联网" $?

# 2. 只有欢迎语：判连不上
rm -rf "$HOME/.config/factory/probe"; FAKE_MODE=motd-only PL --now > "$T/o" 2>&1; grep '^ph1' "$T/o" | grep -q 连不上; ok "只有欢迎语判连不上" $?

# 3. ssh 包装写死 -n：登记 3 台都探到，且每次调用都带 -n（替身没带 -n 就什么都不吐；负向核对：rsh 里拿掉 -n，三台全连不上，这条红）
printf 'pn1 host f1\npn2 host f2\npn3 host f3\n' > "$HOME/.config/factory/places"; rm -rf "$HOME/.config/factory/probe"; : > "$SSH_LOG"
FAKE_MODE=motd PL --now > "$T/o" 2>&1
a=0; for h in pn1 pn2 pn3; do grep "^$h" "$T/o" | grep -q 构建 || a=1; done
[ "$a" = 0 ] && [ "$(wc -l < "$SSH_LOG" | tr -d " ")" -ge 3 ] && ! grep -q 'nf=0' "$SSH_LOG"; ok "3 台登记全探到、每次 ssh 都带 -n" $?

# 4. 连不上进冷却：冷却期内不再探，表里按实际冷却时长写；90 秒不真等，直接把缓存时间拨回 91 秒试过期
#    （负向核对：冷却判断改回去，第二次又发起 ssh；环境变量不认，拨回 91 秒也还不重探，这条都红）
rm -rf "$HOME/.config/factory/probe"; : > "$SSH_LOG"
FAKE_MODE=fail PL --now >/dev/null 2>&1; n1=$(wc -l < "$SSH_LOG" | tr -d ' ')
FAKE_MODE=motd PL --now > "$T/o" 2>&1; n2=$(wc -l < "$SSH_LOG" | tr -d ' ')
python3 -c 'import json,sys; p=sys.argv[1]; d=json.load(open(p)); d["ts"]-=91; json.dump(d,open(p,"w"))' "$HOME/.config/factory/probe/pn1"
FAKE_MODE=motd PL --now >/dev/null 2>&1; n3=$(wc -l < "$SSH_LOG" | tr -d ' ')
grep '^pn1' "$T/o" | grep -q '冷却中（90 秒内不再探）' && [ "$n1" -ge 1 ] && [ "$n2" = "$n1" ] && [ "$n3" -gt "$n2" ]; ok "连不上进冷却，冷却期内不再探，提示写实际冷却时长；过期靠拨缓存时间戳验" $?

# 4b. 动态项 2 分钟、静态项 24 小时分开缓存；表里写探测时间（负向核对：整份冻 24 小时不会重探，动静态一起刷会把 4 核变成 99 核，都不对）
mkprobe 'pcache host fh'
PCPU=4 PMEMFREE=8 PNET=ok PNODE=no PL --now > /dev/null 2>&1
python3 -c 'import json,sys; p=sys.argv[1]; d=json.load(open(p)); k="dynamic_ts" if "dynamic_ts" in d else "ts"; d[k]-=150; json.dump(d,open(p,"w"))' "$HOME/.config/factory/probe/pcache"
: > "$SSH_LOG"
PCPU=99 PMEMFREE=1 PNET=no PNODE=no PL --now > "$T/o" 2>&1
grep '^pcache' "$T/o" | grep -q '4/16G' && grep '^pcache' "$T/o" | grep -q '空闲内存不够' && grep '^pcache' "$T/o" | grep -q '出不了网' && [ "$(wc -l < "$SSH_LOG" | tr -d " ")" -ge 1 ] && grep '^pcache' "$T/o" | grep -qE '[0-9]{2}:[0-9]{2}/[0-9]{2}:[0-9]{2}'; ok "动态项 2 分钟、静态项 24 小时分开缓存；表里写探测时间" $?

# 5. 缺工具且装不了时写出差什么（net=no 让“可装”股也不过）
mkprobe 'pt1 host fh'; rm -rf "$HOME/.config/factory/probe"
PNODE=no PNET=no PL --now > "$T/o" 2>&1; grep '^pt1' "$T/o" | grep -q '构建:node'; grep '^pt1' "$T/o" | grep -q 'node'; ok "缺工具时不能接一列写出差什么" $?

# 5b. 被墙机器不能误判连不上：三个网址并行起来才放行（看 rstart 事件，不看表）；探测超时 30 秒留足
#     （负向核对：网址串行探时第一个 curl 卡在放行点，rstart 凑不够 3 条，这条红；rsh 不认 FAC_PROBE_TIMEOUT，前半也红）
PATH="$PB:$PATH" python3 - "$H" <<'PYT'
import sys
sys.path.insert(0,sys.argv[1]+"/scripts")
import places
seen=[]
def fake_run(cmd, timeout, env=None):
    seen.append(timeout)
    return 0,"",""
places.run_out=fake_run
places.rsh("fake","true")
sys.exit(0 if len(seen) == 1 and seen[0] == 30 else 1)
PYT
ptm=$?
mkprobe 'pslow host fh'
rm -f "$T/curl-release"; : > "$CURL_LOG"
( export CURL_BARRIER="$T/curl-release" SSH_DELAY=1 PNET=no PNODE=no PJAVA=no; PL --now > "$T/o" 2>&1 ) & bp=$!
for i in $(seq 1 200); do
  [ "$(grep -c '^rstart ' "$CURL_LOG" 2>/dev/null)" -ge 3 ] && break
  kill -0 "$bp" 2>/dev/null || break
  sleep 0.2
done
rstart=$(grep -c '^rstart ' "$CURL_LOG" 2>/dev/null)
: > "$T/curl-release"
wait "$bp" 2>/dev/null || :
grep '^pslow' "$T/o" | grep -q '出不了网' && [ "$rstart" -ge 3 ] && [ "$ptm" = 0 ] && ! grep '^pslow' "$T/o" | grep -q '连不上'; ok "被墙时超时留足：三个网址并行探，显示出不了网，不误判连不上" $?

# 5b2. FAC_PROBE_TIMEOUT / FAC_PROBE_COOLDOWN：非法值当没设并在 stderr 提一次；冷却不大于超时时按超时两倍算
PATH="$PB:$PATH" python3 - "$H" <<'PYV'
import contextlib,io,os,sys
sys.path.insert(0,sys.argv[1]+"/scripts")
import places
bad=[]
def check(name,val,want):
    os.environ[name]=val
    places.ENV_WARNED.clear()
    err=io.StringIO()
    with contextlib.redirect_stderr(err):
        got=places.probe_timeout() if name=="FAC_PROBE_TIMEOUT" else places.probe_cooldown()
        again=places.probe_timeout() if name=="FAC_PROBE_TIMEOUT" else places.probe_cooldown()
    text=err.getvalue()
    if got != want or again != want or text.count(name) != 1:
        bad.append("{}={} got={}/{} err={!r}".format(name,val,got,again,text))
os.environ["FAC_PROBE_COOLDOWN"]="90"
for val in ("inf","-1","abc"):
    check("FAC_PROBE_TIMEOUT",val,12)
os.environ["FAC_PROBE_TIMEOUT"]="30"
for val in ("inf","-1","abc"):
    check("FAC_PROBE_COOLDOWN",val,300)
os.environ["FAC_PROBE_COOLDOWN"]="3"
places.ENV_WARNED.clear(); err=io.StringIO()
with contextlib.redirect_stderr(err):
    got=places.probe_cooldown()
if got != 60 or "超时的两倍" not in err.getvalue():
    bad.append("cooldown<=timeout got={} err={!r}".format(got,err.getvalue()))
os.environ["FAC_PROBE_TIMEOUT"]="30"; os.environ["FAC_PROBE_COOLDOWN"]="90"
if places.probe_timeout() != 30 or places.probe_cooldown() != 90:
    bad.append("valid override got={}/{}".format(places.probe_timeout(),places.probe_cooldown()))
if bad:
    print("\n".join(bad))
sys.exit(1 if bad else 0)
PYV
ok "探测超时/冷却环境变量：非法值用默认并提示一次，冷却不大于超时时按两倍算" $?

# 5c. 本机三个网址并行探：替身在第三个同时进场时放行；改回串行时同时在场的最多 1 个（不看表，负向核对：改回串行这条红）
PATH="$PB:$PATH" python3 - "$H" <<'PYN'
import shutil,subprocess,sys,threading
sys.path.insert(0,sys.argv[1]+"/scripts")
import places
lock=threading.Lock(); release=threading.Event(); state={"active":0,"max":0}
def fake_run(cmd,*args,**kwargs):
    with lock:
        state["active"]+=1; state["max"]=max(state["max"],state["active"])
        if state["active"] == 3: release.set()
    release.wait(10)
    with lock: state["active"]-=1
    return type("R",(),{"stdout":"200"})()
def watchdog():
    if not release.wait(10): release.set()   # 串行时放开，免得坏代码把自检吊死；是否并行看 max
threading.Thread(target=watchdog,daemon=True).start()
old_which,old_run=shutil.which,subprocess.run
shutil.which=lambda name: "/tmp/curl" if name == "curl" else None
subprocess.run=fake_run
try:
    out=places.net_probe()
finally:
    shutil.which,subprocess.run=old_which,old_run
sys.exit(0 if out == "ok" and state["max"] == 3 else 1)
PYN
ok "本机三个网址并行探，不串行等" $?

# 6. 远程有 claude 报要核对
mkprobe 'pt1 host fh'; PCLAUDE=yes PL --now > "$T/o" 2>&1; grep '^pt1' "$T/o" | grep -q 要核对; ok "远程有 claude 报要核对" $?

# 5d. 工人 CLI 装在 ~/.local/bin 也探得到；探测脚本删掉补 PATH 那行就探不到（负向核对）
cmd=$(python3 - "$H" <<'PY'
import base64,sys
sys.path.insert(0,sys.argv[1]+"/scripts")
import places
line="fac_path cli\n"   # 补 PATH 的只有这一处调用（内嵌的 fac-path.sh）：拿掉它，~/.local/bin 里的工人 CLI 就探不到
script=places.PROBE_SH.replace(line,"")
b64=base64.b64encode(script.encode()).decode()
print(f"(echo {b64} | base64 -d 2>/dev/null || echo {b64} | base64 -D) | sh")
PY
)
PCLI_DEVIN=yes "$PB/fake-remote" "$cmd" > "$T/probeout" 2>/dev/null || :
python3 -c 'import sys; sys.path.insert(0,"'"$H"'/scripts"); import places; f=places.parse_probe(open(sys.argv[1]).read()); sys.exit(0 if f and f.get("cli.devin")=="no" else 1)' "$T/probeout"; a=$?
[ "$a" = 0 ]; ok "探测脚本补 ~/.local/bin，删掉这行就探不到工人 CLI" $?

# 6b. macOS 远程用 sysctl/vm_stat 取内存：假 uname/sysctl + 藏起 /proc（负向核对：还读 /proc/meminfo 时 memfree=0，这条红）
mkprobe 'pmac host fh'
POS=Darwin PCPU=8 PMEMTOT=16 PMEMFREE=6 PL --now > "$T/o" 2>&1
grep '^pmac' "$T/o" | grep -q '8/16G' && grep '^pmac' "$T/o" | grep -q '构建:node' && ! grep '^pmac' "$T/o" | grep -q '空闲内存不够'; ok "macOS 远程内存走 sysctl/vm_stat，不读 /proc" $?

# 6c. Mac 当主控机也取得到内存（负向核对：local_facts 只读 /proc 时总数/空闲对不上，这条红）
MB="$T/macbin"; mkdir -p "$MB"
cat > "$MB/sysctl" <<'E'
#!/bin/sh
case "${2:-}" in
hw.ncpu) echo 8;;
hw.memsize) echo 17179869184;;
vm.pagesize) echo 4096;;
esac
E
cat > "$MB/vm_stat" <<'E'
#!/bin/sh
echo 'Mach Virtual Memory Statistics: (page size of 4096 bytes)'
echo 'Pages free:                             1572864.'
echo 'Pages inactive:                             0.'
E
chmod +x "$MB/sysctl" "$MB/vm_stat"
env -u FAC_SELF_LOCAL PATH="$MB:$PB:$PATH" python3 -c 'import sys; sys.path.insert(0,"'"$H"'/scripts"); import places; sys.platform="darwin"; f=places.local_facts(); sys.exit(0 if (f.get("cpu"),f.get("memtot"),f.get("memfree")) == ("8","16","6") else 1)'; ok "Mac 当主控机也用 sysctl/vm_stat 取内存" $?

# 6d. Chrome 认 chrome/google-chrome/chromium/chromium-browser 这几个命令名（负向核对：只认 chrome 时 google-chrome 这台红）
mkprobe 'pchrome host fh'
PCHROME=google PL --now > "$T/o" 2>&1
grep '^pchrome' "$T/o" | grep -q '界面验收' && ! grep '^pchrome' "$T/o" | grep -q '界面验收：'; ok "只装 google-chrome/chromium 也算有能跑的 Chrome" $?

# 6e. 重活看空闲核和让路信号：loadfree 够且让路进程没跑才亮（负向核对：不探测这两项永远不亮，红）
printf 'pload shared fh yield=fac-owner\n' > "$HOME/.config/factory/places"; rm -rf "$HOME/.config/factory/probe"
PLOAD1=0.5 PYIELD=no PL --now > "$T/o" 2>&1; grep '^pload' "$T/o" | grep -q '重活'; a=$?
PLOAD1=3.9 PYIELD=no PL --fresh --now > "$T/o2" 2>&1; grep '^pload' "$T/o2" | grep -q '重活' && b=1 || b=0
PLOAD1=0.5 PYIELD=yes PL --fresh --now > "$T/o3" 2>&1; grep '^pload' "$T/o3" | grep -q '重活' && c=1 || c=0
[ "$a" = 0 ] && [ "$b" = 0 ] && [ "$c" = 0 ]; ok "重活探测空闲核和让路信号" $?

# 7. 旧 hosts 被认出（负向核对：不再读旧文件，这一行就没了，红）
rm -f "$HOME/.config/factory/places"; printf 'oldh1\n' > "$HOME/.config/factory/hosts"; rm -rf "$HOME/.config/factory/probe"
PL --now > "$T/o" 2>&1; grep -q '^oldh1' "$T/o" && grep '^oldh1' "$T/o" | grep -q host; ok "旧 hosts 被认出" $?
rm -f "$HOME/.config/factory/hosts"   # 收走：调度那一节（12）的用例自己写 places、按名字断言哪处能放，旧 hosts 留着就多出一处“远程 oldh1”

# 8. --grant 写入后不再列为未授权；批处理额度列得出
#    授权只问探到装了的工人：这条问的是 devin，就在替身目录放一个假的 devin 命令，结论不看跑自检那台机器的 PATH 上碰巧有谁
#    （负向核对：拿掉这个替身，PATH 上有别的工人、没有 devin 的机器上这条红）
printf '#!/bin/sh\nexit 0\n' > "$PB/devin"; chmod +x "$PB/devin"
mkprobe 'pg1 host fg'
PL > "$T/o" 2>&1; grep -q 'code-to-colab' "$T/o" && grep -q 'devin \*' "$T/o" && grep -q '余额 147.95 单元，每小时 0.00，0 个在跑' "$T/o"; a=$?
PL --grant code-to-colab=no >/dev/null 2>&1 && PL --grant 'devin * 先问' >/dev/null 2>&1
PL > "$T/o" 2>&1; ! grep -q '^  code-to-colab' "$T/o" && ! grep -q '^  devin \*' "$T/o" && grep -q '^code-to-colab=no' "$HOME/.config/factory/policy" && grep -q '^devin \* 先问' "$HOME/.config/factory/migrate"; b=$?
[ "$a" = 0 ] && [ "$b" = 0 ]; ok "--grant 写进 migrate/policy 后不再列为未授权；批处理额度列得出" $?
rm -f "$PB/devin"

# 8b. --grant 校验值，替换时保留行尾注释（负向核对：codex host auto 能写入、注释被吞都红）
printf 'devin * 先问  # 问过小李\n' > "$HOME/.config/factory/migrate"; printf 'code-to-colab=no  # 先不放\n' > "$HOME/.config/factory/policy"
PL --grant 'devin * 自动' >/dev/null 2>&1 && PL --grant code-to-colab=yes >/dev/null 2>&1
grep -qx 'devin \* 自动  # 问过小李' "$HOME/.config/factory/migrate" && grep -qx 'code-to-colab=yes  # 先不放' "$HOME/.config/factory/policy"; a=$?
PL --grant 'codex host auto' >/dev/null 2>&1; b=$?
PL --grant bogus=yes >"$T/granterr" 2>&1; c=$?
! grep -q 'codex host auto' "$HOME/.config/factory/migrate" && ! grep -q '^bogus=' "$HOME/.config/factory/policy" && [ "$a" = 0 ] && [ "$b" -ne 0 ] && [ "$c" -ne 0 ] && grep -q 'yes/no' "$T/granterr" && grep -q '自动/先问/不许' "$T/granterr"; ok "--grant 校验工人决定和 policy 键值，报错说清认哪些值" $?

# 9a. 仓库不认识的类型没有插件：登记得下，当这处不可用，resources 写明缺什么（负向核对：不认识的类型悄悄丢掉，这一行就没了，红）
XF="$HOME/.config/factory/ext/places"; rm -rf "$XF"
printf 'fb1 fakebox sess-1\n' > "$HOME/.config/factory/places"; rm -rf "$HOME/.config/factory/probe"
PL --now > "$T/o" 2>&1; grep '^fb1' "$T/o" | grep -q '没有 fakebox 插件'; ok "不认识的场所类型没有插件：当这处不可用，写“没有 <类型> 插件”" $?

# 9a1b. 假插件 fakebox 带 connect：探测走 connect 吐的 ssh 选项和主机名；通道吐的 NUL、孤立的 \r 也解析对；缓存键带类型和连接方式，先写临时文件再换名
#      （负向核对：探测不经 connect，或 ssh 输出按文本读、把孤立的 \r 当换行，前半红；缓存键不带类型或连接方式，后半红）
mkdir -p "$XF/fakebox"
printf 'order.build=2\norder.worker=3\norder.light=3\npolicy=fake-as-machine\nrepo=fake-as-machine\ngroup=fakeg\naccount_cap=no\n' > "$XF/fakebox/meta"
cat > "$XF/fakebox/connect" <<'E'
#!/usr/bin/env bash
# 假 connect，照真的样子：通道自己先吐一行噪声，再打一行 ssh 选项、一行主机名，行尾带 \r
echo "$1" >> "$CONNECT_LOG"; printf 'tunnel noise\r\n'; printf -- "-o ControlPath=${CONNECT_SOCK}/fake-$1 -o ControlMaster=no\r\nfakehost\r\n"
E
chmod +x "$XF/fakebox/connect"
export CONNECT_SOCK="$T" CONNECT_LOG="$T/connectlog" SSH_ARGS_LOG="$T/sshargs"
mkprobe 'fbk fakebox sess-aaa'; : > "$CONNECT_LOG"
PDOCKER=ok SSH_CRUD=1 PL --now > "$T/o" 2>&1
grep '^fbk' "$T/o" | grep -q '构建:docker' && grep -q -- "-o ControlPath=$T/fake-sess-aaa -o ControlMaster=no fakehost" "$SSH_ARGS_LOG" && grep -qx 'sess-aaa' "$CONNECT_LOG"; a=$?
printf 'fbk fakebox sess-bbb\n' > "$HOME/.config/factory/places"; PDOCKER=ok SSH_CRUD=1 PL --fresh --now >/dev/null 2>&1
ls "$HOME/.config/factory/probe/fbk__fakebox__sess-aaa" >/dev/null 2>&1 && ls "$HOME/.config/factory/probe/fbk__fakebox__sess-bbb" >/dev/null 2>&1; b=$?
python3 - "$H" <<'PY'
import os,sys
sys.path.insert(0,sys.argv[1]+"/scripts")
src=open(os.path.join(sys.path[0],"places.py"),encoding="utf-8").read()
sys.exit(0 if "os.replace(tmp, path)" in src and ".tmp-" in src else 1)
PY
c=$?
[ "$a" = 0 ] && [ "$b" = 0 ] && [ "$c" = 0 ]; ok "场所插件带 connect：探测走它备的通道和 ssh 选项，NUL、\\r 洗掉；插件类型的缓存键带类型和连接方式，缓存先写临时文件再换名" $?

# 9a1c. 插件带 status：fac health 那条路原样列出它打的几行；插件 meta 声明的 policy 键列进还没记录的授权，--grant 写得进去，值不对不写
#      （负向核对：仓库不认插件声明的键，列不出来、也写不进去，后半红）
printf '#!/usr/bin/env bash\necho "位 $1 空闲"\n' > "$XF/fakebox/status"; chmod +x "$XF/fakebox/status"
PL --status > "$T/st" 2>&1; [ "$(cat "$T/st")" = '位 sess-bbb 空闲' ]; a=$?
PL > "$T/o" 2>&1; grep -q '^  fake-as-machine=no' "$T/o" && PL --grant fake-as-machine=yes >/dev/null 2>&1 && grep -qx 'fake-as-machine=yes' "$HOME/.config/factory/policy"; b=$?
PL --grant fake-as-machine=maybe >/dev/null 2>&1; c=$?
[ "$a" = 0 ] && [ "$b" = 0 ] && [ "$c" -ne 0 ]; ok "场所插件的 status 原样列出；它声明的 policy 键能问、能 --grant，值不对不写" $?

# 9a2. 插件探不到也进冷却：第二次不再调 connect（负向核对：探不到不写缓存，每次都重连，红）
mkprobe 'fbx fakebox bad-sess'; printf '#!/usr/bin/env bash\necho "连不上" >&2; exit 9\n' > "$XF/fakebox/connect"
PL --now > "$T/o" 2>&1; grep '^fbx' "$T/o" | grep -q '连不上'; a=$?
printf '#!/usr/bin/env bash\necho "$1" >> "$CONNECT_LOG"; printf -- "-o ControlPath=${CONNECT_SOCK}/fake-$1 -o ControlMaster=no\\nfakehost\\n"\n' > "$XF/fakebox/connect"
: > "$CONNECT_LOG"; PL --now > "$T/o2" 2>&1; PL --now > "$T/o3" 2>&1; grep '^fbx' "$T/o3" | grep -q 冷却 && [ "$(wc -l < "$CONNECT_LOG" | tr -d ' ')" = 0 ]; b=$?
[ "$a" = 0 ] && [ "$b" = 0 ]; ok "场所插件探不到也进冷却：第二次不再调 connect" $?
rm -rf "$HOME/.config/factory/probe"

# 9b. 本机有 claude 不报要核对，非本机才报（替身 claude 在 PATH 上，本机 cli 探测拿得到）
mkprobe 'pc1 host fh'
PCLAUDE=yes PL --now > "$T/o" 2>&1
grep '^本机' "$T/o" | grep -q 要核对 && a=1 || a=0; grep '^pc1' "$T/o" | grep -q 要核对 && b=0 || b=1
[ "$a" = 0 ] && [ "$b" = 0 ]; ok "本机有 claude 不报，非本机才报要核对" $?

# 9c. 表格按显示宽度对齐：列不粘、同列起点相同、长名截断（负向核对：少补两格或去掉截断就红）
printf 'verylongname-fh-fh host fh\n' > "$HOME/.config/factory/places"; rm -rf "$HOME/.config/factory/probe"
PCLAUDE=yes PL --now > "$T/o" 2>&1
! grep -qE '[a-zA-Z]要核对' "$T/o" && grep -q '…' "$T/o" && python3 -c '
import sys
lines = open(sys.argv[1], encoding="utf-8").read().splitlines()
rows = [l for l in lines if l.startswith(("\u672c\u673a", "verylongname", "\u540d\u5b57"))]
pos = []
def dw(text):
    import unicodedata
    return sum(2 if unicodedata.east_asian_width(c) in ("W", "F") else 1 for c in text)
for line in rows:
    hits = [line.find(" " + t + "  ") + 1 for t in ("local", "host")]
    hits = [x for x in hits if x > 0]
    pos.extend(dw(line[:x]) for x in hits[:1])
sys.exit(0 if len(rows) >= 2 and len(set(pos)) == 1 else 1)' "$T/o"; ok "表格列不粘、同列起点相同、长名截断加省略号" $?

# 9d. 授权只问装了的工人；工人表写出在哪几处（负向核对：不筛就列出 codex/pi，红）
printf 'pw1 host fh\n' > "$HOME/.config/factory/places"; rm -rf "$HOME/.config/factory/probe"; rm -f "$HOME/.config/factory/migrate" "$HOME/.config/factory/policy"
PCLI_DEVIN=yes PL > "$T/o" 2>&1
grep -q '^  devin \*' "$T/o" && ! grep -q '^  codex \*' "$T/o" && ! grep -q '^  pi \*' "$T/o"; a=$?
PL --now > "$T/o2" 2>&1; grep '^devin' "$T/o2" | grep -q 'pw1'; b=$?
[ "$a" = 0 ] && [ "$b" = 0 ]; ok "授权只问装了的工人；工人表写出在哪几处" $?

# 9f. 装了且授权就有工人标签；授权按名字 > 类型 > *，且“不许”优先（负向核对： cli=yes/ok 不统一或 * 盖过具体的不许都红）
printf 'pa1 host fh\n' > "$HOME/.config/factory/places"; rm -rf "$HOME/.config/factory/probe"
hit() { grep '^pa1' "$T/o" | grep -q '工人:devin'; }
printf 'devin * 先问\ndevin host 自动\n' > "$HOME/.config/factory/migrate"
PCLI_DEVIN=yes PL --now > "$T/o" 2>&1; hit; a=$?
printf 'devin * 自动\ndevin host 不许\n' > "$HOME/.config/factory/migrate"
PL --now > "$T/o" 2>&1; hit && b=1 || b=0
printf 'devin * 先问\ndevin host 先问\ndevin pa1 自动\n' > "$HOME/.config/factory/migrate"
PL --now > "$T/o" 2>&1; hit; c=$?
printf 'devin * 不许\ndevin pa1 自动\n' > "$HOME/.config/factory/migrate"
PL --now > "$T/o" 2>&1; hit && d=1 || d=0
[ "$a" = 0 ] && [ "$b" = 0 ] && [ "$c" = 0 ] && [ "$d" = 0 ]; ok "装了且授权就有工人标签；名字 > 类型 > *，不许优先" $?

# 9e. 缺工具人话：不写键值写法（负向核对：回到键=值写法就红）
printf 'pw1 host fh\n' > "$HOME/.config/factory/places"; rm -rf "$HOME/.config/factory/probe"
PNODE=no PNET=no PL --now > "$T/o" 2>&1
grep '^pw1' "$T/o" | grep -q 'Node 不能跑' && grep '^pw1' "$T/o" | grep -q '能放仓库' && ! grep '^pw1' "$T/o" | grep -qE '(node|net|os|type|cli\.[a-z]+)='; ok "缺工具写人话，不写键=值；仓库标签叫能放仓库" $?

# 9h. batch、ci 不是机器，不报“Node 不能跑/没探到”（负向核对：照机器推工具标签就红）
printf 'pb batch colab\npci ci x\n' > "$HOME/.config/factory/places"; rm -rf "$HOME/.config/factory/probe"
PL --now > "$T/o" 2>&1
grep '^pb' "$T/o" | grep -q '只收一次性命令' && ! grep '^pb' "$T/o" | grep -qE 'Node 不能跑|没探到' && ! grep '^pci' "$T/o" | grep -qE 'Node 不能跑|没探到' && ! grep -E '^pb|^pci' "$T/o" | grep -qE '[0-9]{2}:[0-9]{2}/[0-9]{2}:[0-9]{2}'; ok "batch、ci 行不报机器工具的差因，也不装成探测过" $?

echo "== 调度（占用账、唯一循环、排队票；假场所不连真机器）"
CF="$HOME/.config/factory"; mkdir -p "$CF/ext"

# 10. 占用登记只有 lease_name() 一个出处：登记能按同一函数查到，释放后目录空；内存预留只在 free_after_leases() 扣 120 秒
rm -rf "$CF/leases"
python3 - "$H" <<'PY'
import os,sys,time
sys.path.insert(0,sys.argv[1]+"/scripts")
import placing
pid=os.getpid(); start=placing.process_start(pid); now=time.time()
row={"kind":"worker","cpu":1,"mem":3,"pid":pid,"proc_start":start,"ts":now,"remote_pid":"","job":"lj","engine":"zcode","role":"审查","project":"lp","place":"本机","place_type":"local","conn":"","group":""}
with placing.lease_lock():
    path=placing.write_lease(row)
assert os.path.basename(path)==placing.lease_name("本机","lp","lj","zcode")
assert placing.find_lease("本机","lp","lj","zcode")
free1=placing.free_after_leases({"cpu":"4","memtot":"8","memfree":"8","loadfree":"4"},[row],now+1)
free2=placing.free_after_leases({"cpu":"4","memtot":"8","memfree":"8","loadfree":"4"},[row],now+121)
assert free1==(3.0,5.0),free1
assert free2==(3.0,8.0),free2   # CPU 仍按预留算；内存起来后以实测为准，不重复扣
assert placing.release_lease(path,pid)
left=[x for x in os.listdir(placing.leases_dir()) if x not in (".lock","queue")]
assert not left,left
# 过期回收：进程号对但启动时间不对，也当不在；对上了就保留
row["ts"]=time.time()
with placing.lease_lock(): path=placing.write_lease(row)
placing.reap_leases([],{})
assert os.path.exists(path)
row["proc_start"]="不对"
with placing.lease_lock():
    os.unlink(path); path=placing.write_lease(row)
placing.reap_leases([],{})
assert not os.path.exists(path)
PY
ok "lease_name 唯一出处；内存预留 120 秒不重复扣；过期按进程号加启动时间回收" $?
# 10b. 工人活跑稳以后 CPU 预留打折：登记 2 核的两件跑了 5 分钟，4 核机器还放得下第三件；刚起步的、构建活、没写登记时间的照登记全扣；机器实测更忙按实测
#      （负向核对：SETTLED_CPU_SHARE 改成 1，第一条断言红；实测不取大者，最后一条红）
PYTHONPATH="$H/scripts" python3 - <<'PY'
import placing
now=10000.0; f={"cpu":"4","memfree":"8","loadfree":"4"}
def cpu(rows,facts=f): return placing.free_after_leases(facts,rows,now)[0]
old={"cpu":2,"mem":1,"ts":now-301,"kind":"worker","job":"a"}; new=dict(old,ts=now-10)
assert cpu([old,old])==2.2, cpu([old,old])
assert cpu([new,new])==0.0
assert cpu([dict(old,kind="build")])==2.0
assert cpu([{"cpu":2,"mem":1}])==2.0
assert cpu([old,old],dict(f,loadfree="0.5"))==0.5
PY
ok "工人活跑稳后 CPU 预留打折，刚起步的和构建活照登记全扣，机器实测更忙按实测" $?

# 11. 造一个调度专用项目：角色用审查，不碰目标/方案闸；zcode 是替身工人
SP="$T/schedproj"; git init -q --bare "$T/sp.git"; git clone -q "$T/sp.git" "$SP" 2>/dev/null; cd "$SP" || exit 2
echo a > a; echo _tmp/ > .gitignore; git add -A; git commit -qm init; git push -q origin HEAD:main; git fetch -q
cp "$EN/engb" "$EN/zcode"; chmod +x "$EN/zcode"
mkdir -p .factory _tmp/factory/sq1; printf '# 任务\n资源：cpu=0.5 mem=1。\n' > _tmp/factory/sq1/brief.md
printf 'fh host fh\n' > "$CF/places"; printf 'zcode * 自动\n' > "$CF/migrate"; : > "$CF/ext/remote.sh"; rm -rf "$CF/probe" "$CF/leases"

# 12. 猜的构建工具只做排序偏好不硬拦：项目有 package.json、远程没 node，审查活照样派得出去（真机第三轮全排队的根因）；
#     明写 需要： 才硬过滤（负向核对：偏好升回硬过滤，前半红；需要行不硬，后半红）
echo '{"name":"x"}' > package.json
rm -rf "$CF/probe" "$CF/leases"
PNODE=no PCLI_ZCODE=yes PATH="$PB:$PATH" FAC_HOST=fh bash "$F" plan sq1 zcode 审查 > "$T/o" 2>&1
grep -q '^决定：host:fh' "$T/o" && ! grep '^远程 fh' "$T/o" | grep -q '差 构建:node'; a=$?
printf '# 任务\n资源：cpu=0.5 mem=1。\n需要：node\n' > _tmp/factory/sq1/brief.md
PNODE=no PCLI_ZCODE=yes PATH="$PB:$PATH" FAC_HOST=fh bash "$F" plan sq1 zcode 审查 > "$T/o2" 2>&1
grep '^远程 fh' "$T/o2" | grep -q '差 构建:node' && grep -q '^决定：排队' "$T/o2"; b=$?
printf '# 任务\n资源：cpu=0.5 mem=1。\n' > _tmp/factory/sq1/brief.md
[ "$a" = 0 ] && [ "$b" = 0 ]; ok "猜的工具只当偏好不硬拦，明写 需要： 才硬过滤" $?
rm package.json

# 12b. 验收要不要界面是二选一：任务书必须写“需要：界面验收”或“需要：无界面”其中之一，项目 .factory/config 写了 FAC_UI=yes|no 的可以不写（任务书写了以任务书为准）。
#      这台的替身工人带着 --probe 这个词：远程要构建工具的活只放给探得了沙箱的工人（12f），头一回派过去、由驱动的 prepare 探；这里量的是界面和工具怎么一起判
printf '\n# --probe（替身只带这个词，真探在驱动的 prepare 里）\n' >> "$EN/zcode"
rm -f "$CF/ext/remote.sh"   # 这几条量的是选场所：远程由仓库的 remote.sh 驱动（prepare 里探沙箱，头一回派过去才探），要构建工具的活才放得下去。本机的旧接法（只回退出码、
#      没有单独的 prepare）当它不探，要构建工具的远程活不放（12f 量的就是它），所以这里不挂；只有下面真派到 fh 的那一条临时挂一个，派完就摘
#      两样都没有：fac plan 提示写哪一行、决定不派，fac run 退出 2、工人不起（fac accept 的拦在主项目那一节验）。不设默认（方案审：默认全要界面过保守，
#      纯命令行项目会被无故卡住），也不按依赖、index.html、功能地图猜。判断在 placing.ui_need 一个函数里。替身两处：fh 没有 Chrome、fc 有；本机不许去，
#      结论不看跑自检的机器装没装 Chrome。“需要：”行：多行都算（只认第一行时“需要：java”被静默丢掉，没 Java 的地方仍显示可放）；行首的全角空格、
#      不换行空格、制表符去掉再认；看着像需要行、写法不认的（半角冒号、带列表符号）派工时提示“这行没认出来”。
#      （负向核对：need_line 退回只认第一行或不去行首空白，u、m 红；ui_need 退回默认要或默认不要，u、b 红；place 照常选场所，b、c 红；不提示认不出的行，n 红）
mkdir -p "$PB/hostenv"; printf 'PCHROME=ok\n' > "$PB/hostenv/fc"
printf 'fh host fh\nfc host fc\n' > "$CF/places"; printf 'deny 本机\n' > .factory/places
rm -rf "$CF/probe" "$CF/leases"; mkdir -p _tmp/factory/ua; printf '# 验收\n资源：cpu=0.5 mem=1。\n需要：界面验收\n' > _tmp/factory/ua/brief.md
UPL() { PATH="$PB:$PATH" PCLI_ZCODE=yes bash "$F" plan ua zcode 验收 > "$T/o" 2>&1; }
python3 - "$H" "$SP" <<'PYUNIT'
import sys,os,tempfile
sys.path.insert(0,sys.argv[1]+"/scripts")
import placing
root=sys.argv[2]; fd,name=tempfile.mkstemp(); os.close(fd)
NONE="任务书没写 界面验收 还是 无界面，项目 .factory/config 也没写 FAC_UI"
def ui(text,role="验收",proj=root):
    open(name,"w").write(text); return placing.ui_need(proj,name,role)
assert ui("需要：java\n")==(None,NONE)                # 只写了工具、项目没声明：没定，不设默认
assert ui("正文转述 需要：界面验收\n")==(None,NONE)    # 只认行首：正文转述的不算
assert ui("需要：java\n","作者")==(False,"")           # 别的角色一律不看
assert ui("需要：界面验收\n")==(True,"任务书写了 界面验收")
assert ui("需要：无界面 node\n")==(False,"任务书写了 无界面") and placing.brief_needs(name)[2]==["node"]   # 无界面不是构建工具
front=tempfile.mkdtemp()   # 有网页前端迹象的项目（依赖里有 vite、index.html、功能地图页面行）写“需要：java”：也不替任务书定，不看这些迹象
open(os.path.join(front,"package.json"),"w").write('{"name":"x","dependencies":{"express":"1"},"devDependencies":{"vite":"5"}}')
open(os.path.join(front,"index.html"),"w").write("<html></html>")
os.makedirs(os.path.join(front,".agents/skills/verify-x/features"))
open(os.path.join(front,".agents/skills/verify-x/features/order.md"),"w").write("## 子功能\n| 形态 × 入口 | 状态 |\n|---|---|\n| 网页 × 下单 | 本文件覆盖 |\n")
assert ui("需要：java\n",proj=front)==(None,NONE) and placing.brief_needs(name)[2]==["java"]
cfg=os.path.join(root,".factory","config"); assert not os.path.exists(cfg)
open(cfg,"w").write("# 纯命令行\nFAC_UI=no\n")
assert ui("资源：cpu=1 mem=1。\n")==(False,"项目 .factory/config 写了 FAC_UI=no")   # 项目声明不要：任务书可以不写
assert ui("需要：界面验收\n")==(True,"任务书写了 界面验收")                        # 任务书写了以任务书为准，排在 FAC_UI=no 前面
open(cfg,"w").write("FAC_UI=YES\n")
assert ui("需要：node\n")==(True,"项目 .factory/config 写了 FAC_UI=yes")
assert ui("\u3000需要：无界面\n")==(False,"任务书写了 无界面")                         # 行首全角空格：去掉再认；任务书优先于 FAC_UI=yes
os.remove(cfg); os.unlink(name)
PYUNIT
u=$?
python3 - "$H" "$SP" <<'PYUNIT'
import sys,os,tempfile
sys.path.insert(0,sys.argv[1]+"/scripts")
import placing
fd,name=tempfile.mkstemp(); os.close(fd)
open(name,"w").write("需要：无界面\n\u3000需要：java\n\t 需要：node\n\u00a0需要：docker\n")
assert placing.need_line(name)==["无界面","java","node","docker"]   # 多行都算，一行一个都不丢；行首的全角空格、制表符、不换行空格去掉再认
assert placing.ui_need(sys.argv[2],name,"验收")==(False,"任务书写了 无界面")
open(name,"w").write("需要：java\n需要:node\n- 需要：python\n需要先看结果。\n")
assert placing.need_line(name)==["java"]   # 认不出的不当工具
assert [x.split("：",1)[0] for x in placing.need_lines(name)[1]]==["任务书第 2 行这行没认出来（没生效）","任务书第 3 行这行没认出来（没生效）"]   # 半角冒号、带列表符号：指到行；正文“需要先看…”不算
os.unlink(name)
PYUNIT
m=$?
# a. 任务书写了 界面验收：只落 fc，出局原因写“缺 界面验收”
UPL; grep -q '、界面验收（任务书写了 界面验收）' "$T/o" && grep -q '^远程 fh：缺 界面验收（没有能跑的 Chrome，也不是带桌面的 macOS）' "$T/o" && grep -q '^远程 fc：空出' "$T/o" && grep -q '^决定：host:fc' "$T/o"; a=$?
# 多行合并：“需要：无界面”后面跟一行行首全角空格的“需要：java”，两处都没 Java 照样硬拦（只认第一行时这行被丢掉，两处显示可放）
python3 -c 'import sys; sys.stdout.write("需要：无界面\n\u3000需要：java\n")' > _tmp/factory/ua/brief.md
rm -rf "$CF/probe"; PJAVA=no PCLI_ZCODE=yes PATH="$PB:$PATH" bash "$F" plan ua zcode 验收 > "$T/o2" 2>&1; mp=$?
grep -q '^远程 fh：差 构建:java' "$T/o2" && grep -q '^远程 fc：差 构建:java' "$T/o2" && grep -q '^决定：排队' "$T/o2" && [ "$mp" = 1 ] && ! grep -q '界面验收' "$T/o2"; mq=$?
[ "${u}${m}${a}${mq}" = 0000 ]; r=$?; [ $r = 0 ] || { echo "--12b 规则 ${u}${m}${a}${mq}--"; cat "$T/o" "$T/o2"; }
ok "验收界面二选一：任务书写 界面验收 只落有 Chrome 那处、写 无界面 不要，任务书优先于项目 FAC_UI=yes/no，两样都没有不设默认；需要：行多行合并、行首空白去掉再认，后面几行里的工具照样硬过滤" $r
# b、c. 两样都没有：fac plan 提示写哪一行、决定不派；fac run 退出 2，不起工人、不登记
printf '# 验收\n资源：cpu=0.5 mem=1。\n需要：java\n' > _tmp/factory/ua/brief.md
UPL; b1=$?
grep -q '任务书没写 界面验收 还是 无界面，项目 .factory/config 也没写 FAC_UI。验收任务书必须写“需要：界面验收”或“需要：无界面”其中之一' "$T/o" && grep -q '^决定：不派' "$T/o" && ! grep -qE '决定：排队|空出' "$T/o" && [ "$b1" = 1 ]; b2=$?
mkdir -p _tmp/factory/uc; cp _tmp/factory/ua/brief.md _tmp/factory/uc/brief.md
env -u FAC_NO_QUEUE PATH="$PB:$PATH" PCLI_ZCODE=yes bash "$F" run zcode uc "$SP" 60 验收 > "$T/o2" 2>&1; c1=$?
[ "$c1" = 2 ] && grep -q '^没派出去：验收任务书必须写' "$T/o2" && [ "$(cat _tmp/factory/uc/out-zcode/rc 2>/dev/null)" = 2 ] && [ ! -e _tmp/factory/uc/out-zcode/stdout.txt ] && ! find "$CF/leases" -maxdepth 1 -type f ! -name .lock | grep -q .; c2=$?
[ "${b1}${b2}${c1}${c2}" = 1020 ]; r=$?; [ $r = 0 ] || { echo "--12b 二选一缺失 ${b1}${b2}${c1}${c2}--"; cat "$T/o" "$T/o2"; }
ok "验收任务书没写界面要不要、项目 .factory/config 也没声明：fac plan 提示写“需要：界面验收”或“需要：无界面”并决定不派；fac run 退出 2，工人不起、不登记" $r
# 认不出的需要行（半角冒号）不静默：fac plan 指到行，fac run 派工时也说“这行没认出来”
printf '# 任务\n资源：cpu=0.5 mem=1。\n需要:java\n' > _tmp/factory/ua/brief.md
rm -rf "$CF/probe"; PATH="$PB:$PATH" PCLI_ZCODE=yes bash "$F" plan ua zcode 审查 > "$T/o" 2>&1
grep -q '^任务书第 3 行这行没认出来（没生效）：需要:java。需要：写在行首' "$T/o"; n1=$?
mkdir -p _tmp/factory/un; cp _tmp/factory/ua/brief.md _tmp/factory/un/brief.md
printf 'rc=0\n' > "$CF/ext/remote.sh"   # 真派到 fh：挂个只回退出码的旧驱动，不真推 kit
PATH="$PB:$PATH" PCLI_ZCODE=yes FAC_HOST=fh bash "$F" run zcode un "$SP" 60 调研 > "$T/o2" 2>&1
grep -q '提醒：任务书第 3 行这行没认出来（没生效）：需要:java' "$T/o2"; n2=$?; rm -f "$CF/ext/remote.sh"
[ "${n1}${n2}" = 00 ]; r=$?; [ $r = 0 ] || { echo "--12b 没认出来 ${n1}${n2}--"; cat "$T/o" "$T/o2"; }
ok "需要行写成认不出的样子（半角冒号、带列表符号）：fac plan 和派工时都提示“这行没认出来”并指到行，不静默丢掉" $r
# 项目 .factory/config 写 FAC_UI=no：任务书不写也不要界面，两处都可
printf '# 验收\n资源：cpu=0.5 mem=1。\n' > _tmp/factory/ua/brief.md; printf '# 纯命令行\nFAC_UI=no\n' > .factory/config
UPL; d1=$?
! grep -q '界面验收' "$T/o" && grep -q '^远程 fh：空出' "$T/o" && grep -q '^远程 fc：空出' "$T/o" && [ "$d1" = 0 ]; d=$?
rm -f .factory/config; [ "${d1}${d}" = 00 ]; r=$?; [ $r = 0 ] || { echo "--12b FAC_UI=no ${d1}${d}--"; cat "$T/o"; }
ok "项目 .factory/config 写 FAC_UI=no（纯命令行项目写一次）：验收任务书不写需要行也不要界面，没有 Chrome 的场所也能放" $r
# 项目写 FAC_UI=yes：任务书不写也要界面，只落有 Chrome 那处
printf 'FAC_UI=yes\n' > .factory/config
rm -rf "$CF/probe"; UPL; e1=$?
grep -q '、界面验收（项目 .factory/config 写了 FAC_UI=yes）' "$T/o" && grep -q '^远程 fh：缺 界面验收' "$T/o" && grep -q '^决定：host:fc' "$T/o" && [ "$e1" = 0 ]; e=$?
rm -f .factory/config; [ "${e1}${e}" = 00 ]; r=$?; [ $r = 0 ] || { echo "--12b FAC_UI=yes ${e1}${e}--"; cat "$T/o"; }
ok "项目 .factory/config 写 FAC_UI=yes：验收任务书不写需要行也要界面，只落有 Chrome 那处" $r
# “需要：界面验收 node”：工具照这一行硬过滤，界面看同一个词，两样互不影响（负向核对：brief_needs 把界面的词也当工具，i 红）
printf '# 验收\n资源：cpu=0.5 mem=1。\n需要：界面验收 node\n' > _tmp/factory/ua/brief.md
python3 - "$H" "$SP" <<'PYUNIT'
import sys
sys.path.insert(0,sys.argv[1]+"/scripts")
import placing
assert placing.ui_need(sys.argv[2],"_tmp/factory/ua/brief.md","验收")==(True,"任务书写了 界面验收")
assert placing.brief_needs("_tmp/factory/ua/brief.md")[2]==["node"]   # 界面验收不是构建工具，node 照这一行硬过滤
PYUNIT
i=$?
UPL; grep -q '、界面验收（任务书写了 界面验收）' "$T/o" && grep -q '^远程 fh：缺 界面验收' "$T/o" && grep -q '^决定：host:fc' "$T/o"; j=$?
rm -rf "$CF/probe"; PNODE=no PCLI_ZCODE=yes PATH="$PB:$PATH" bash "$F" plan ua zcode 验收 > "$T/o2" 2>&1
grep -q '^远程 fh：差 构建:node' "$T/o2" && grep -q '^远程 fc：差 构建:node' "$T/o2" && grep -q '^决定：排队' "$T/o2"; k=$?
[ "${i}${j}${k}" = 000 ]; r=$?; [ $r = 0 ] || { echo "--12b 界面加工具 ${i}${j}${k}--"; cat "$T/o" "$T/o2"; }
ok "需要行同时写 界面验收 和构建工具：只落有 Chrome 的那处；工具照这一行硬过滤，两处都缺 node 照样排队" $r
# 要界面、哪处都做不了：fac plan 排队并提示只有几处能做界面验收、怎么关；fac run 排队到点也带着这句（负向核对：human_plan 不加提示，红）
mkdir -p _tmp/factory/ub; cp _tmp/factory/ua/brief.md _tmp/factory/ub/brief.md
printf 'PCHROME=ok\nPCLI_ZCODE=no\n' > "$PB/hostenv/fc"; rm -rf "$CF/probe"
UPL; grep -q '^决定：排队' "$T/o" && grep -q '^远程 fc：差 工人:zcode' "$T/o" && grep -q '只有 1 处能做界面验收' "$T/o"; f=$?
rm -f "$PB/hostenv/fc"; rm -rf "$CF/probe"
UPL; grep -q '^决定：排队' "$T/o" && grep -q '只有 0 处能做界面验收' "$T/o" && grep -q '需要：无界面' "$T/o" && grep -q 'FAC_UI=no' "$T/o"; g=$?
env -u FAC_NO_QUEUE PATH="$PB:$PATH" PCLI_ZCODE=yes FAC_QUEUE_MAX=0 FAC_HOST=fc bash "$F" run zcode ub "$SP" 60 验收 > "$T/o2" 2>&1; h=$?
[ "$h" = 75 ] && [ "$(cat _tmp/factory/ub/out-zcode/rc 2>/dev/null)" = 75 ] && grep -q '没派出去：排队超过' "$T/o2" && grep -q '缺 界面验收' "$T/o2" && grep -q '只有 0 处能做界面验收' "$T/o2"; [ $? = 0 ] && [ ! -e _tmp/factory/ub/out-zcode/stdout.txt ]; h2=$?
[ "$f$g$h2" = 000 ]; r=$?; [ $r = 0 ] || { echo "--12b 排队 $f$g rc=$h--"; cat "$T/o" "$T/o2"; }
# 项目排除了的场所装着 Chrome 也不算“能做界面验收”（负向核对：ui_hint 不跳过项目排除的场所，红）
ux="$(python3 - "$H" <<'PY' 2>&1
import sys; sys.path.insert(0, sys.argv[1] + "/scripts"); import placing
print(placing.ui_hint({"evaluations": [{"name": "本机", "labels": ["界面验收"], "reasons": ["项目排除了这个场所"]}, {"name": "fc", "labels": [], "reasons": ["缺 界面验收"]}]}))
PY
)"; has "$ux" '只有 0 处能做界面验收'; ok "界面验收计数不算项目排除了的场所（本机装着 Chrome 也不算） $ux" $?
ok "要界面验收、能做的场所放不下或一处都没有：排队，提示“只有 N 处能做界面验收”和怎么写（任务书写“需要：无界面”，或项目 .factory/config 写 FAC_UI=no）；fac run 排队到点退出 75 也带着这句" $r
# 开头写的 .factory/places（deny 本机）必须收走：后面泵那一节全在本机派活，漏下去就一处也放不下、整节红（负向核对：拿掉这一行，泵一节从“新入队”起红）
rm -f .factory/places "$PB/hostenv/fc"; rmdir "$PB/hostenv" 2>/dev/null
printf 'fh host fh\n' > "$CF/places"; printf 'rc=0\n' > "$CF/ext/remote.sh"; rm -rf "$CF/probe" "$CF/leases" _tmp/factory/ua _tmp/factory/ub _tmp/factory/uc _tmp/factory/un   # 旧驱动挂回来：12c、12d 照旧（远程当它不探，活只看本机）

# 替身沙箱的 PATH 只放点名的几个命令。macOS 没有原生 timeout，PATH 里那个是 scripts/compat/timeout（python3 脚本）：
# 只链它的话沙箱里没有 python3，一跑就 127。这时写个小包装，用绝对路径叫 python3，沙箱里照样看不到 python3
sysln() { local d="$1" c p; shift; mkdir -p "$d"; for c in "$@"; do p="$(command -v "$c")"
  if [ "$c" = timeout ] && { [ -z "$p" ] || [ "$p" = "$H/scripts/compat/timeout" ]; }; then rm -f "$d/timeout"; printf '#!/bin/sh\nexec "%s" "%s" "$@"\n' "$(command -v python3)" "$H/scripts/compat/timeout" > "$d/timeout"; chmod +x "$d/timeout"
  else ln -sf "$p" "$d/$c"; fi; done; }
# 12c. 机器上有 Java、工人的沙箱里看不到（家目录被遮住）：探测进这家工人自己的环境里跑（启动脚本的 --probe）。fac plan 报“沙箱里 Java 不能跑”、不放活；
#      工具放进 FAC_TOOLS_DIR 就放，说明行写明“工具按 zcode 沙箱里探的算”；探测没跑起来当工具都没有；启动脚本没实现 --probe 的照机器探测走，和老行为一样。
#      替身沙箱不靠跑自检的机器装了什么：工人只看得到开放的工具目录（FAC_TOOLS_DIR 下的 */bin）和旁边 sys/ 里的几个核心命令，
#      机器上的 java、node 一律看不到——不用真 bwrap、不碰真凭据。
#      （负向核对：placing 不拿沙箱结果盖工具，a 红；没实现 --probe 的启动脚本也去叫，c 红；探测没跑起来仍照机器算，d 红；
#        fac resources 又去探工人沙箱、表里又注“沙箱里缺”，e 红；随带的 zcode 的 --probe 不带 FAC_TOOLS_DIR、不原样回退出码、或去调模型，f 红）
ZT="$T/boxt"; ZB="$T/zb"; mkdir -p "$HOME/sdk/jdk/bin" "$ZT/sys" "$ZB/tools/jdk/bin" "$ZB/bin"
printf '#!/bin/sh\nexit 0\n' > "$HOME/sdk/jdk/bin/java"; chmod +x "$HOME/sdk/jdk/bin/java"
sysln "$ZT/sys" bash sh sed timeout
cat > "$ZT/zcode" <<'E'
#!/usr/bin/env bash
# 替身沙箱：工人只看得到开放的工具目录（FAC_TOOLS_DIR 下的 */bin）和 FAKE_BOX_SYS 里的几个核心命令；--probe 在同一个沙箱里跑
set -u
np="${FAKE_BOX_SYS:?替身沙箱要 FAKE_BOX_SYS 指给它的核心命令目录}"
for d in "${FAC_TOOLS_DIR:-$HOME/fac/tools}"/*/bin; do [ -d "$d" ] && np="$np:$d"; done
[ "${1:-}" = --probe ] || { echo "替身沙箱只接 --probe" >&2; exit 2; }
PATH="$np"; export PATH
timeout "${FAC_PROBE_TIMEOUT:-20}" bash -c "${2:-:}"
E
chmod +x "$ZT/zcode"; cp "$ZT/zcode" "$EN/zcode"
mkdir -p _tmp/factory/bx1; printf '# 任务\n资源：cpu=0.5 mem=1。\n需要：java\n' > _tmp/factory/bx1/brief.md
BX() { rm -rf "$CF/probe" "$CF/leases"; env PATH="$HOME/sdk/jdk/bin:$PB:$PATH" FAKE_BOX_SYS="$ZT/sys" FAC_SELF_LOCAL="cpu=4 memtot=8 memfree=8 loadfree=4" FAC_LOCAL_RUN=on "$@" bash "$F" plan bx1 zcode 审查 > "$T/o" 2>&1; }
BX; a1=$?
grep -q '^本机：差 构建:java（机器上探到能跑，zcode 的沙箱里 Java 不能跑）' "$T/o" && grep -q '^决定：排队' "$T/o" && [ "$a1" = 1 ]; a=$?
BX FAC_TOOLS_DIR="$HOME/sdk"; b1=$?
grep -q '^本机：空出 cpu 4.0、内存 8.0G（工具按 zcode 沙箱里探的算）' "$T/o" && grep -q '^决定：local' "$T/o" && [ "$b1" = 0 ]; b=$?
[ "${a1}${b1}${a}${b}" = 1000 ]; r=$?; [ $r = 0 ] || { echo "--12c 沙箱 ${a1}${b1}${a}${b}--"; cat "$T/o"; }
ok "机器上有 Java、工人的沙箱里看不到：fac plan 报“沙箱里 Java 不能跑”不放活；工具放进 FAC_TOOLS_DIR 就放，并写明工具按沙箱里探的算" $r
# c. 没实现 --probe 的启动脚本（老脚本）：不拿 --probe 去叫它，工具照机器探测算（负向核对：engine_probes 恒真，c 红）
cp "$EN/engb" "$EN/zcode"; BX; c1=$?
grep -q '^本机：空出 cpu 4.0、内存 8.0G$' "$T/o" && grep -q '^决定：local' "$T/o" && ! grep -q '沙箱' "$T/o" && [ "$c1" = 0 ]; c=$?
[ "${c1}${c}" = 00 ]; r=$?; [ $r = 0 ] || { echo "--12c 老脚本 ${c1}${c}--"; cat "$T/o"; }
ok "启动脚本没实现 --probe：fac 不叫它，派工照原来的机器探测走" $r
# d. 探测没跑起来（沙箱起不来）：不认识当不行，原因里写明
printf '#!/usr/bin/env bash\n[ "$1" = --probe ] && exit 3\nexit 2\n' > "$EN/zcode"; chmod +x "$EN/zcode"; BX; d1=$?
grep -q '^本机：差 构建:java（zcode 的 --probe 没跑起来（退出 3）：沙箱里看得到什么不知道，按没有算）' "$T/o" && grep -q '^决定：排队' "$T/o" && [ "$d1" = 1 ]; d=$?
[ "${d1}${d}" = 10 ]; r=$?; [ $r = 0 ] || { echo "--12c 探测失败 ${d1}${d}--"; cat "$T/o"; }
ok "工人的 --probe 没跑起来：工具当都没有，不放活，原因写明退出码" $r
# e. fac resources 不探工人沙箱、表里不留“沙箱里缺”的注记：沙箱结果单独缓存，只在派工判 构建:… 时用（负向核对：probe_all 再探工人沙箱、render_now 再注一行，e 红）
cp "$ZT/zcode" "$EN/zcode"; rm -rf "$CF/probe"
PATH="$HOME/sdk/jdk/bin:$PB:$PATH" FAKE_BOX_SYS="$ZT/sys" FAC_SELF_LOCAL="cpu=4 memtot=8 memfree=8 loadfree=4" python3 "$H/scripts/places.py" --now > "$T/o2" 2>&1
grep '^本机' "$T/o2" | grep -q '构建:java' && ! grep '^本机' "$T/o2" | grep -q '沙箱' && [ ! -e "$CF/probe/box" ]; e=$?
ok "fac resources 不探工人沙箱，表里不留“沙箱里缺”的旧注记" $e
# f. 随带的 zcode 的 --probe：FAC_TOOLS_DIR 下的 */bin 进 PATH；输出、退出码原样带回；不调模型（PATH 上放一个会留记号的假 zcode）
printf '#!/bin/sh\necho fake-fac-tool\n' > "$ZB/tools/jdk/bin/facfake"; printf '#!/bin/sh\necho called >> "%s/called"\n' "$ZB" > "$ZB/bin/zcode"; chmod +x "$ZB/tools/jdk/bin/facfake" "$ZB/bin/zcode"
PATH="$ZB/bin:/usr/bin:/bin" FAC_TOOLS_DIR="$ZB/tools" "$H/scripts/engines/zcode" --probe 'facfake; echo 看得到' > "$T/o3" 2>&1; f1=$?
grep -qx 'fake-fac-tool' "$T/o3" && grep -qx '看得到' "$T/o3" && [ "$f1" = 0 ]; f2=$?
PATH="$ZB/bin:/usr/bin:/bin" "$H/scripts/engines/zcode" --probe 'facfake' >/dev/null 2>&1; [ $? = 127 ]; f3=$?   # 没设 FAC_TOOLS_DIR：工具目录不放进来
PATH="$ZB/bin:/usr/bin:/bin" "$H/scripts/engines/zcode" --probe 'echo err >&2; exit 7' > "$T/o4" 2> "$T/e4"; [ $? = 7 ] && grep -qx err "$T/e4"; f4=$?
FAC_PROBE_TIMEOUT=1 "$H/scripts/engines/zcode" --probe 'sleep 3'; [ $? = 124 ]; f5=$?
[ ! -e "$ZB/called" ]; f6=$?
[ "${f1}${f2}${f3}${f4}${f5}${f6}" = 000000 ]; r=$?; [ $r = 0 ] || { echo "--12c zcode ${f1}${f2}${f3}${f4}${f5}${f6}--"; cat "$T/o3" "$T/o4" "$T/e4" 2>/dev/null; }
ok "随带的 zcode 的 --probe：FAC_TOOLS_DIR 进 PATH，输出和退出码原样带回，超时 124，不调模型" $r
# g. 远程 prepare 在 kit 里起 --probe：没有 fac 补的 PATH（远程可能是 macOS：没有 timeout 命令，readlink 也没有 -f）。走 kit 里带的 compat
#    （fac-path.sh 旁边的 compat/timeout，push 凑 kit 时拷的），经软链接叫也找得到 fac-path.sh（负向核对：--probe 照写 timeout、拿 readlink -f 找目录，g 红）
KG="$ZB/kitg"; mkdir -p "$KG/compat" "$ZB/gbin" "$ZB/gbin2" "$ZB/glink"
cp "$H/scripts/engines/fac-path.sh" "$KG/"; cp "$H/scripts/compat/timeout" "$KG/compat/"; cp "$H/scripts/engines/zcode" "$KG/engine"
for b in gbin gbin2; do for c in bash sed dirname sleep python3 cat mkdir env; do ln -s "$(command -v $c)" "$ZB/$b/$c"; done; done; ln -s "$(command -v readlink)" "$ZB/gbin/readlink"
printf '#!/bin/sh\nfor a in "$@"; do case "$a" in -f) echo "readlink: illegal option -- f" >&2; exit 1;; esac; done\nexec %s "$@"\n' "$(command -v readlink)" > "$ZB/gbin2/readlink-nof"; chmod +x "$ZB/gbin2/readlink-nof"; ln -s "$ZB/gbin2/readlink-nof" "$ZB/gbin2/readlink"
ln -s "$KG/engine" "$ZB/glink/zc"
PATH="$ZB/gbin" bash "$ZB/glink/zc" --probe 'echo 看得到; exit 5' > "$T/o5" 2> "$T/e5"; [ $? = 5 ] && grep -qx '看得到' "$T/o5" && [ ! -s "$T/e5" ]; g1=$?   # PATH 里没有 timeout：走 kit 里的 compat
PATH="$ZB/gbin2" bash "$ZB/glink/zc" --probe 'echo 看得到' > "$T/o6" 2>&1; [ $? = 0 ] && grep -qx '看得到' "$T/o6"; g3=$?   # readlink 没有 -f（旧 macOS 的样子）
PATH="$ZB/gbin" FAC_PROBE_TIMEOUT=1 bash "$ZB/glink/zc" --probe 'sleep 3'; [ $? = 124 ]; g4=$?   # 封顶还是 124（compat 的 timeout 超时也退 124）
PATH="$ZB/gbin" FAC_PATH_SH="$H/scripts/engines/fac-path.sh" bash "$H/scripts/engines/zcode" --probe 'echo 看得到; exit 6' > "$T/o7" 2>&1; [ $? = 6 ] && grep -qx '看得到' "$T/o7"; g5=$?   # 本机：PATH 里也没有 timeout（macOS），fac 给的 fac-path.sh 是仓库那份——compat 在它上一级（scripts/compat），不在 engines/ 旁边
[ "${g1}${g3}${g4}${g5}" = 0000 ]; r=$?; [ $r = 0 ] || { echo "--12c kit 里的 --probe ${g1}${g3}${g4}${g5}--"; cat "$T/o5" "$T/e5" "$T/o6" "$T/o7" 2>/dev/null; }
ok "远程在 kit 里起 --probe（没有 fac 补的 PATH，readlink 没有 -f）：走 kit 里带的 compat，输出和退出码原样带回，超时 124；本机没有 timeout 命令时找仓库里的 scripts/compat" $r
cp "$EN/engb" "$EN/zcode"; rm -rf "$CF/probe" "$CF/leases" _tmp/factory/bx1 "$HOME/sdk" "$ZT" "$ZB"

# 12d. 沙箱结果单独缓存：自己的有效期（10 分钟）、跨活共用，键含这处、这家工人、FAC_TOOLS_DIR 的有效值、启动脚本的指纹。
#      排队每轮 fresh 重估只重探机器，不重探沙箱；工具目录换了、启动脚本改了才重探（负向核对：fresh 也重探沙箱，g 红；缓存键不带工具目录，h 红；不带指纹，i 红）
mkdir -p "$HOME/sdk/jdk/bin" "$HOME/sdk2"; printf '#!/bin/sh\nexit 0\n' > "$HOME/sdk/jdk/bin/java"; chmod +x "$HOME/sdk/jdk/bin/java"
ZD="$T/boxd"; mkdir -p "$ZD/sys" "$ZD/eng"; sysln "$ZD/sys" bash sh sed timeout mkdir
# 替身沙箱（本机和远程 kit 里同一份）：工人只看得到开放的工具目录和几个核心命令（本机 FAKE_BOX_SYS，远程 ~/fac/sys），PATH 照 fac-path.sh 补；--probe 在同一个沙箱里跑，每叫一次记一笔
mkzd() { cat > "$ZD/eng/zcode" <<E
#!/usr/bin/env bash
# $1
set -u
[ "\${1:-}" != --probe ] || echo probe >> "\${BOX_LOG:-/dev/null}"
fp="\${FAC_PATH_SH:-\$(cd "\$(dirname "\$0")" && pwd -P)/fac-path.sh}"
PATH="\${FAKE_BOX_SYS:-\$HOME/fac/sys}"; export PATH   # 家目录整个遮住：PATH 里只剩几个核心命令，再照 fac-path.sh 把工具目录加进来
. "\$fp"
fac_path
[ "\${1:-}" = --probe ] || { mkdir -p "\$3"; echo 替身工人报告 > "\$3/stdout.txt"; exit 0; }
if [ -e "\$HOME/.probe-hang" ]; then timeout 2 bash -c "sleep 9"; else timeout 2 bash -c "\${2:-:}"; fi   # 挂了标记的家：探测命令卡住，靠启动脚本自己的封顶超时退出 124
E
chmod +x "$ZD/eng/zcode"; cp "$ZD/eng/zcode" "$EN/zcode"; }
mkzd "替身沙箱"
# mkhome <假远程的家> <沙箱里看得到的核心命令>：这台假远程有工人命令；工人只看得到 ~/fac/sys 里列的几个命令
mkhome() { d="$1"; shift; mkdir -p "$d/.local/bin" "$d/fac/sys" "$d/.config/factory"; printf '#!/bin/sh\necho x\n' > "$d/.local/bin/zcode"; chmod +x "$d/.local/bin/zcode"; sysln "$d/fac/sys" "$@"; }
mkdir -p _tmp/factory/bx1; printf '# 任务\n资源：cpu=0.5 mem=1。\n需要：java\n' > _tmp/factory/bx1/brief.md
BXD() { rm -rf "$CF/leases"; env PATH="$HOME/sdk/jdk/bin:$PB:$PATH" FAKE_BOX_SYS="$ZD/sys" BOX_LOG="$T/boxlog" FAC_SELF_LOCAL="cpu=4 memtot=8 memfree=8 loadfree=4" FAC_LOCAL_RUN=on "$@" bash "$F" plan bx1 zcode 审查 > "$T/o" 2>&1; }
cnt() { wc -l < "$T/boxlog" | tr -d ' '; }
: > "$T/boxlog"; rm -rf "$CF/probe"; BXD FAC_TOOLS_DIR="$HOME/sdk"; [ "$(cnt)" = 1 ] && grep -q '^决定：local' "$T/o"; f=$?
BXD FAC_TOOLS_DIR="$HOME/sdk"; [ "$(cnt)" = 1 ]; g=$?   # 换了工具目录、改了启动脚本才重探；排队的每轮重估走的也是这个 box_result，它没有 fresh
BXD FAC_TOOLS_DIR="$HOME/sdk2"; [ "$(cnt)" = 2 ] && grep -q '^本机：差 构建:java（机器上探到能跑，zcode 的沙箱里 Java 不能跑）' "$T/o"; h=$?   # sdk2 里没有 java：缓存键变了重探，不放，说沙箱里缺
mkzd "替身沙箱，改过一行"; BXD FAC_TOOLS_DIR="$HOME/sdk2"; [ "$(cnt)" = 3 ]; i=$?   # 启动脚本改了：指纹变了，重探
python3 - "$H" <<'PYBOXD'
import inspect,sys
sys.path.insert(0,sys.argv[1]+"/scripts"); import places, placing
sys.exit(0 if "fresh" not in inspect.signature(places.box_result).parameters and "box" not in inspect.signature(places.probe_all).parameters and "box" not in inspect.signature(places.probe_place).parameters else 1)
PYBOXD
j=$?   # 沙箱探测不从机器探测走：机器探测的 fresh、缓存文件都碰不到它（负向核对：box_result 认 fresh，或 probe_place 又带 box，红）
# 全局 config 里的 FAC_TOOLS_DIR 也进有效值：没给环境变量时读它（只由 fac-path.sh 的 fac_tools_dir 算，places.tools_dir 问的是同一个函数），沙箱缓存的键跟着变
#      （负向核对：places.tools_dir 退回自己算、只认环境变量，n 红；box_result 的键不带它，m 红）
mv "$CF/config" "$T/config.keep" 2>/dev/null || :; rm -rf "$CF/probe"; : > "$T/boxlog"; printf 'FAC_TOOLS_DIR=%s\n' "$HOME/sdk" > "$CF/config"
BXD; [ "$(cnt)" = 1 ] && grep -q '^决定：local' "$T/o"; k=$?   # 没给环境变量：读全局 config，沙箱里看得到 java，放
BXD; [ "$(cnt)" = 1 ]; l=$?   # 值没变：缓存命中，不重探
printf 'FAC_TOOLS_DIR=%s\n' "$HOME/sdk2" > "$CF/config"; : > "$T/boxlog"; BXD; [ "$(cnt)" = 1 ] && grep -q '^本机：差 构建:java（机器上探到能跑，zcode 的沙箱里 Java 不能跑）' "$T/o"; m=$?   # 改了全局 config：同一处的缓存不再命中，重探，sdk2 里没有 java
env -u FAC_TOOLS_DIR python3 -c 'import sys; sys.path.insert(0, sys.argv[1]+"/scripts"); import places; sys.exit(0 if places.tools_dir() == sys.argv[2] else 1)' "$H" "$HOME/sdk2"; nq=$?   # fac 没经手（它会把 config 里的值导出成环境变量）也读得到：问的是 fac_tools_dir
printf 'FAC_TOOLS_DIR=%s\n' "$HOME/sdk" > "$CF/config"; : > "$T/boxlog"; BXD FAC_TOOLS_DIR="$HOME/sdk2"; [ "$(cnt)" = 0 ] && grep -q '^本机：差 构建:java（机器上探到能跑，zcode 的沙箱里 Java 不能跑）' "$T/o"; o=$?   # 环境变量盖过全局 config：有效值还是 sdk2，上面那份缓存接着用，不重探
rm -f "$CF/config"; [ -e "$T/config.keep" ] && mv "$T/config.keep" "$CF/config"
mkzd "替身沙箱"
[ "${f}${g}${h}${i}${j}${k}${l}${m}${nq}${o}" = 0000000000 ]; r=$?; [ $r = 0 ] || { echo "--12d 缓存 放=$f 再估=$g 换目录=$h 改脚本=$i 不走机器探测=$j 读config=$k 同值命中=$l 改config=$m 直接问=$nq 环境变量优先=$o--"; cat "$T/o"; }
ok "沙箱结果单独缓存：再估一回不重探沙箱（排队的 fresh 重估同一条路）；换了 FAC_TOOLS_DIR（环境变量的、全局 config 里的）、改了启动脚本才重探" $r

# 12e. 远程 prepare 闸（启动模型以前）：先按机器事实选场所、推 kit；驱动的 prepare 在这家工人自己的沙箱里把工具真跑一遍，这件活明写要的工具缺了就失败——
#      冷却这处、换一处重选，结果进缓存给下一轮选场所用（负向核对：prepare 不探（grep --probe 那行改成直接 exit 0），fh1 不冷却、第一回就白跑，b 红；fac run 不转交结果（boxput 那行拿掉），plan 还说 fh1 能放，c 红）
DRH="${DRH:-$T/driver-remote-home}"; git worktree add -q _tmp/wt-dr -b drw 2>/dev/null || git worktree add -q _tmp/wt-dr
mkdir -p "$DRH/.local/bin" "$DRH/fac/sys"; printf '#!/bin/sh\necho x\n' > "$DRH/.local/bin/zcode"; chmod +x "$DRH/.local/bin/zcode"
sysln "$DRH/fac/sys" bash sh sed timeout mkdir
# 远程工具目录按远程自己的值：fh2 的 ~/.config/factory/config 写了 FAC_TOOLS_DIR，它的沙箱里看得到 java；fh1 没写，看不到
DR2="$T/driver-remote-home2"; mkhome "$DR2" bash sh sed timeout mkdir; mkdir -p "$DR2/fac/sdk/jdk/bin"; printf '#!/bin/sh\nexit 0\n' > "$DR2/fac/sdk/jdk/bin/java"; chmod +x "$DR2/fac/sdk/jdk/bin/java"; printf 'FAC_TOOLS_DIR=~/fac/sdk\n' > "$DR2/.config/factory/config"
printf 'fh1 host fh1\nfh2 host fh2\n' > "$CF/places"; printf 'zcode * 自动\n' > "$CF/migrate"; : > "$CF/policy"; rm -f "$CF/ext/remote.sh"; rm -rf "$CF/probe" "$CF/leases"
mkdir -p _tmp/factory/rb1; printf '# 任务\n资源：cpu=0.5 mem=1。\n需要：java\n' > _tmp/factory/rb1/brief.md
DRIVER_REMOTE_HOME="$DRH" DRIVER_REMOTE_HOME_fh2="$DR2" PJAVA=ok PCLI_ZCODE=yes PATH="$PB:$PATH" FAC_DRIVER_POLL=0.1 env -u FAC_NO_QUEUE FAC_QUEUE_MAX=5 bash "$F" run zcode rb1 _tmp/wt-dr 60 审查 > "$T/o" 2>&1; a=$?
O71=_tmp/factory/rb1/out-zcode
[ "$a" = 0 ] && grep -qx '场所：fh2（host）' "$O71/placement.txt" && grep -q 'prepare 失败' "$O71/placement.txt" && [ -f "$CF/leases/cooldowns/fh1__schedproj" ] && grep -q 替身工人报告 "$O71/stdout.txt" && grep -q '"java": "ok"' "$CF/probe/box/fh2__zcode" && grep -q "\"tools\": \"$DR2/fac/sdk\"" "$CF/probe/box/fh2__zcode"; b=$?
PJAVA=ok PCLI_ZCODE=yes PATH="$PB:$PATH" bash "$F" plan rb1 zcode 审查 > "$T/o2" 2>&1
grep -q '^远程 fh1：prepare 失败；这个项目在这处冷却 [0-9]* 秒；差 构建:java（机器上探到能跑，zcode 的沙箱里 Java 不能跑）' "$T/o2" && grep -q '^远程 fh2：空出 cpu .*（工具按 zcode 沙箱里探的算）' "$T/o2" && grep -q '^决定：host:fh2' "$T/o2"; c=$?
[ "${b}${c}" = 00 ]; r=$?; [ $r = 0 ] || { echo "--12e 闸 ${a} 流程=$b plan=$c--"; head -30 "$T/o" | cut -c1-300; cat "$O71/placement.txt" 2>/dev/null | cut -c1-300; head -8 "$T/o2" | cut -c1-300; head -c 600 "$O71/driver-prepare.log" 2>/dev/null; }
ok "远程 prepare 闸：沙箱里缺这件活要的工具就失败，冷却这处、换一处重选；结果进缓存，fac plan 下一轮直接说沙箱里缺；远程工具目录按远程自己的值" $r
# 远程那边的有效值由机器探测带回来（探测行的 tools=），prepare 记进沙箱缓存的和它对得上；那边改了 config，机器重探带回新值，同一处的沙箱缓存不再命中
#      （负向核对：探测脚本不打 tools，d1 红；box_result 不拿机器探测的值比，d2、d3 红）
grep -q "\"tools\": \"$DR2/fac/sdk\"" "$CF/probe/fh2" && grep -q "\"tools\": \"$DR2/fac/sdk\"" "$CF/probe/box/fh2__zcode"; d1=$?
PATH="$PB:$PATH" PCLI_ZCODE=yes DRIVER_REMOTE_HOME="$DRH" DRIVER_REMOTE_HOME_fh2="$DR2" python3 - "$H" <<'PYBXT'; d2=$?
import sys; sys.path.insert(0, sys.argv[1]+"/scripts"); import places
p = {"name": "fh2", "type": "host", "conn": "fh2", "opts": []}
sys.exit(0 if places.box_result(p, "zcode") else 1)   # 值对得上：命中
PYBXT
printf 'FAC_TOOLS_DIR=~/fac/nosuch\n' > "$DR2/.config/factory/config"   # 那边改了 config
PATH="$PB:$PATH" PCLI_ZCODE=yes DRIVER_REMOTE_HOME="$DRH" DRIVER_REMOTE_HOME_fh2="$DR2" python3 - "$DR2" "$H" <<'PYBXT'; d3=$?
import sys; sys.path.insert(0, sys.argv[2]+"/scripts"); import places
p = {"name": "fh2", "type": "host", "conn": "fh2", "opts": []}
r = places.probe_place(p, fresh=True)   # 机器重探：带回来那边的有效值
sys.exit(0 if (r.get("facts") or {}).get("tools") == sys.argv[1]+"/fac/nosuch" else 1)
PYBXT
PATH="$PB:$PATH" PCLI_ZCODE=yes DRIVER_REMOTE_HOME="$DRH" DRIVER_REMOTE_HOME_fh2="$DR2" python3 - "$H" <<'PYBXT'; d4=$?
import sys; sys.path.insert(0, sys.argv[1]+"/scripts"); import places
p = {"name": "fh2", "type": "host", "conn": "fh2", "opts": []}
sys.exit(0 if places.box_result(p, "zcode") is None else 1)   # 对不上了：同一处的沙箱缓存不再命中
PYBXT
[ "${d1}${d2}${d3}${d4}" = 0000 ]; r=$?; [ $r = 0 ] || { echo "--12e 工具目录 探测带回=$d1 命中=$d2 重探=$d3 不再命中=$d4--"; }
ok "远程的 FAC_TOOLS_DIR 有效值由机器探测带回来：prepare 记的和它对得上；那边改了 config，机器重探后同一处的沙箱缓存不再命中" $r
rm -rf "$CF/leases" "$CF/probe"

# 12f. 要构建工具的远程活，“不知道”就按不能接，三种原因各一句：探失败（出错、超时）、工人没实现 --probe、驱动不探工人沙箱（负向核对：不知道也放，各自红）
mkhome "$T/drh-err" bash sh sed mkdir; touch "$T/drh-err/.probe-hang2"   # 没有 timeout：--probe 起不来，退出 127
mkhome "$T/drh-hang" bash sh sed timeout mkdir sleep; touch "$T/drh-hang/.probe-hang"   # --probe 卡住：2 秒封顶，退出 124
printf 'fb host fb\n' > "$CF/places"; rm -f "$CF/ext/remote.sh"; rm -rf "$CF/probe" "$CF/leases"
mkdir -p _tmp/factory/rb2; printf '# 任务\n资源：cpu=0.5 mem=1。\n需要：java\n' > _tmp/factory/rb2/brief.md
DRIVER_REMOTE_HOME="$T/drh-err" PJAVA=ok PCLI_ZCODE=yes PATH="$PB:$PATH" FAC_QUEUE_MAX=1 FAC_QUEUE_POLL=0.2 env -u FAC_NO_QUEUE bash "$F" run zcode rb2 _tmp/wt-dr 60 审查 > "$T/o" 2>&1; a=$?
grep -q '^远程 fb：prepare 失败；这个项目在这处冷却 [0-9]* 秒；差 构建:java（zcode 的 --probe 没跑起来（退出 127）：沙箱里看得到什么不知道，按没有算）' _tmp/factory/rb2/out-zcode/placement.err && [ "$a" = 75 ]; b=$?
rm -rf "$CF/leases" "$CF/probe"; printf 'fc host fc\n' > "$CF/places"
DRIVER_REMOTE_HOME="$T/drh-hang" PJAVA=ok PCLI_ZCODE=yes PATH="$PB:$PATH" FAC_QUEUE_MAX=1 FAC_QUEUE_POLL=0.2 env -u FAC_NO_QUEUE bash "$F" run zcode rb2 _tmp/wt-dr 60 审查 > "$T/o" 2>&1; c=$?
grep -q '^远程 fc：prepare 失败；这个项目在这处冷却 [0-9]* 秒；差 构建:java（zcode 的 --probe 超时：沙箱里看得到什么不知道，按没有算）' _tmp/factory/rb2/out-zcode/placement.err && [ "$c" = 75 ]; d=$?
[ "${b}${d}" = 00 ]; r=$?; [ $r = 0 ] || { echo "--12f 探失败 出错=$b 超时=${d}（${a} ${c}）--"; tail -5 _tmp/factory/rb2/out-zcode/placement.err 2>/dev/null | cut -c1-260; head -12 "$T/o" | cut -c1-260; }
ok "远程探失败（出错、超时）：当工具都没有，不放，原因写明是没跑起来还是超时" $r
rm -rf "$CF/leases" "$CF/probe"; printf 'fh1 host fh1\n' > "$CF/places"; rm -f "$CF/ext/remote.sh"; cp "$EN/engb" "$EN/zcode"
PJAVA=ok PCLI_ZCODE=yes PATH="$HOME/sdk/jdk/bin:$PB:$PATH" FAKE_BOX_SYS="$ZD/sys" FAC_SELF_LOCAL="cpu=4 memtot=8 memfree=8 loadfree=4" bash "$F" plan rb2 zcode 审查 > "$T/o" 2>&1
grep -q '^远程 fh1：差 构建:java（zcode 的启动脚本没实现 --probe：远程的沙箱里看得到什么不知道，按不能接）' "$T/o" && grep -q '^本机：空出 cpu 4.0、内存 8.0G$' "$T/o" && grep -q '^决定：local' "$T/o"; b=$?   # 本机照旧按机器探测算
mkzd "替身沙箱"; printf 'rc=0\n' > "$CF/ext/remote.sh"
rm -rf "$CF/probe"; PJAVA=ok PCLI_ZCODE=yes PATH="$HOME/sdk/jdk/bin:$PB:$PATH" FAKE_BOX_SYS="$ZD/sys" FAC_SELF_LOCAL="cpu=4 memtot=8 memfree=8 loadfree=4" bash "$F" plan rb2 zcode 审查 > "$T/o" 2>&1
grep -q '^远程 fh1：差 构建:java（这处的驱动在 prepare 里不探 zcode 的沙箱：看得到什么不知道，按不能接）' "$T/o" && grep -q '^本机：差 构建:java（机器上探到能跑，zcode 的沙箱里 Java 不能跑）' "$T/o" && grep -q '^决定：排队' "$T/o"; c=$?
[ "${b}${c}" = 00 ]; r=$?; [ $r = 0 ] || { echo "--12f 没实现=$b 驱动不探=$c--"; head -8 "$T/o" | cut -c1-260; }
ok "要构建工具的远程活，不知道就按不能接：工人没实现 --probe、驱动不探工人沙箱各写一句；本机照旧按机器探测算" $r
rm -f "$CF/ext/remote.sh"; rm -rf "$CF/leases" "$CF/probe"

# 12g. kit 推送是原子的：两件同时往同一处推不同的 kit，远程那份要么全是甲、要么全是乙，推的中途也看不到半份；推完不留临时目录、旧目录；
#      换名加锁：两件挤在“旧 kit 已移走、新 kit 未落位”的窗口时，mv 的目标已是目录，rc=0 却把源嵌进去（k/t），留下 zcode.new.*、后到的那份没生效
#      （负向核对：换 kit 不加锁、目标在也直接 mv，替换身 mv 把窗口撑开，kit 里多出 zcode/、fac/kit 下留着 zcode.new.*，红）
#      锁拿不到就等，等到 FAC_KIT_LOCK_WAIT 秒报错退非零；旧的挪不开、新的换不上名都报错，kit 还是原来那一份（负向核对：超时、挪不开不报错，红）
#      陈旧锁（拿锁和放锁之间远程 bash 被杀留下的：owner 里的 pid 已经不在，或者锁拿了 600 秒以上）：等锁的拆掉重拿、留一行日志，push 不等到头（负向核对：不认陈旧锁，红）
KA="$T/kitA"; KB="$T/kitB"; mkdir -p "$KA" "$KB"; printf '#!/bin/sh\nA\n' > "$KA/zcode"; printf '#!/bin/sh\nA\n' > "$KA/helper.sh"; printf '#!/bin/sh\nB\n' > "$KB/zcode"; printf '#!/bin/sh\nB\n' > "$KB/helper.sh"; chmod +x "$KA"/* "$KB"/*
DR6="$T/drh-kit"; mkhome "$DR6" bash sh sed timeout mkdir; mkdir -p "$SP/_tmp/factory/dr1"; printf '# 任务\n资源：cpu=0.5 mem=1。\n' > "$SP/_tmp/factory/dr1/brief.md"
KD="$DR6/fac/kit/zcode"; pids=""; kbad=""; krc=""
MV="$T/mvslow"; mkdir -p "$MV"; printf '#!/usr/bin/env bash\n# 替身 mv：换 kit 那几步之间歇 KIT_MV_SLOW 秒，把“旧 kit 已移走、新 kit 未落位”的窗口撑开；KIT_MV_FAIL_ON=n：这一侧第 n 次调用不动、退出 1\nn=$(cat "$KIT_MV_DIR/n.$PPID" 2>/dev/null || echo 0); n=$((n+1)); echo "$n" > "$KIT_MV_DIR/n.$PPID"\n[ -z "${KIT_MV_FAIL_ON:-}" ] || [ "$n" != "$KIT_MV_FAIL_ON" ] || exit 1\n[ -z "${KIT_MV_SLOW:-}" ] || sleep "$KIT_MV_SLOW"\nexec "%s" "$@"\n' "$(command -v mv)" > "$MV/mv"; chmod +x "$MV/mv"
kitok() { [ -f "$KD/engine" ] && [ -f "$KD/helper.sh" ] && [ -f "$KD/runner" ] && [ -f "$KD/fac-path.sh" ] && [ -f "$KD/compat/timeout" ] && cmp -s "$KD/compat/timeout" "$H/scripts/compat/timeout" && cmp -s "$KD/engine" "$KD/helper.sh"; }   # 整份一起换上：engine 在，runner、fac-path.sh、compat/timeout（远程 macOS 没有 timeout）就在，而且和 engine 是同一份的
for k in "$KA" "$KB"; do DRIVER_REMOTE_HOME="$DR6" RSYNC_SLOW=0.15 PATH="$MV:$PB:$PATH" KIT_MV_DIR="$T" KIT_MV_SLOW=1 FAC_PLACE_CONN=fk FAC_JOB=kg FAC_ENGINE=zcode FAC_ROLE=审查 FAC_WORKTREE="$SP/_tmp/wt-dr" FAC_BRIEF="$SP/_tmp/factory/dr1/brief.md" FAC_OUT="$SP/_tmp/factory/kg/out-zcode" FAC_TMO=60 FAC_BASE=main FAC_PROJECT_ROOT="$SP" FAC_PROJECT="kitp${k##*/kit}" FAC_ENGINE_SCRIPT="$k/zcode" bash "$H/scripts/drivers/remote.sh" push > "$T/kit-${k##*/kit}.log" 2>&1 & pids+="$! "; done   # 各推各的裸仓库：两件同时推同一个裸仓库会撞引用锁，那是 git 的事，这里量的是 kit
while kill -0 $pids 2>/dev/null; do   # 整份一起换上：engine 在，runner、fac-path.sh、helper.sh 就在，而且和 engine 是同一份的
  if [ -e "$KD/engine" ] || [ -e "$KD/helper.sh" ]; then kitok || { sleep 0.05   # 刚看完 engine 在，这份 kit 正被整体换走（目录改名那一瞬）：稍等再核一遍，不在了（旧的挪走了、新的还没落位）或对得上都算过，还在又对不上才算半份
    { { [ ! -e "$KD/engine" ] && [ ! -e "$KD/helper.sh" ]; } || kitok; } || kbad="中途对不上或缺件"; }; fi
done
for p in $pids; do wait "$p" 2>/dev/null; krc+="$? "; done   # 两件都推成：后到的等锁，等到了整体换上去，不是“换不上去就用先到的”
for k in A B; do [ -s "$T/kit-$k.log" ] && kbad="${kbad} $(basename "$T/kit-$k.log" .log)有输出"; done
kitfiles() { find "$KD" -mindepth 1 ! -type f ! -path "$KD/compat"; }   # kit 里除了 compat/ 不该有目录：多出 zcode.new.*（mv 把另一份嵌进去了）就是坏了
cmp -s "$KD/engine" "$KD/helper.sh" && [ -x "$KD/engine" ] && [ -f "$KD/runner" ] && [ -z "$kbad" ] && [ -z "$(kitfiles)" ] && [ "$krc" = "0 0 " ] && [ "$(ls "$DR6/fac/kit" | tr '\n' ' ')" = 'zcode ' ]; r=$?
[ $r = 0 ] || { echo "--12g kit 并发：${kbad}；rc=${krc}；fac/kit 下有 $(ls "$DR6/fac/kit" | tr '\n' ' ')；kit 里多出 $(kitfiles | tr '\n' ' ')--"; head -3 "$T/kit-A.log" "$T/kit-B.log"; }
ok "kit 推送是原子的：两件同时推同一处（换 kit 的窗口撑开），两件都推成，远程那份不混、不缺、不嵌套，推完不留临时目录、旧目录、锁目录" $r
# 锁和失败路径：锁被活着的一方拿着（owner 里的 pid 还在），等到 FAC_KIT_LOCK_WAIT 秒报错退非零、临时目录删掉；旧的挪不开、新的换不上名都报错退出，kit 还是原来那一份
KITX() { env "$@" DRIVER_REMOTE_HOME="$DR6" PATH="$MV:$PB:$PATH" KIT_MV_DIR="$T" FAC_PLACE_CONN=fk FAC_ENGINE=zcode FAC_ROLE=审查 FAC_WORKTREE="$SP/_tmp/wt-dr" FAC_BRIEF="$SP/_tmp/factory/dr1/brief.md" FAC_TMO=60 FAC_BASE=main FAC_PROJECT_ROOT="$SP" FAC_ENGINE_SCRIPT="${KITXE:-$KA/zcode}" bash "$H/scripts/drivers/remote.sh" push > "$T/kit-x.log" 2>&1; }
kown() { cmp -s "$KD/engine" "$KA/zcode" && echo A || echo B; }; kown0="$(kown)"
mkdir "$DR6/fac/kit/zcode.lock"; echo "$$ $(date +%s)" > "$DR6/fac/kit/zcode.lock/owner"; KITX FAC_JOB=kx1 FAC_OUT="$SP/_tmp/factory/kx1/out-zcode" FAC_PROJECT=kitx1 FAC_KIT_LOCK_WAIT=1; q1=$?
[ "$q1" != 0 ] && grep -q '等另一件换 kit 的锁超过 1 秒' "$T/kit-x.log" && [ "$(ls "$DR6/fac/kit" | tr '\n' ' ')" = 'zcode zcode.lock ' ]; q=$?   # 超时报错；等的时候推上去的临时目录删了，活着的持锁方没被动
rm -rf "$DR6/fac/kit/zcode.lock"
KITX FAC_JOB=kx2 FAC_OUT="$SP/_tmp/factory/kx2/out-zcode" FAC_PROJECT=kitx2 KIT_MV_FAIL_ON=1; s1=$?   # 旧的 kit 挪不开
[ "$s1" != 0 ] && grep -q '旧的 kit 挪不开' "$T/kit-x.log" && [ "$(kown)" = "$kown0" ]; s=$?
KITX FAC_JOB=kx3 FAC_OUT="$SP/_tmp/factory/kx3/out-zcode" FAC_PROJECT=kitx3 KIT_MV_FAIL_ON=2; u1=$?   # 新的换不上名：旧的挪回原处
[ "$u1" != 0 ] && grep -q '新 kit 换不上名' "$T/kit-x.log" && [ "$(kown)" = "$kown0" ] && [ -z "$(kitfiles)" ] && [ "$(ls "$DR6/fac/kit" | tr '\n' ' ')" = 'zcode ' ]; u=$?   # 哪一步失败都不留 zcode.new.*、zcode.old.*、锁目录
[ "${q}${s}${u}" = 000 ]; r=$?; [ $r = 0 ] || { echo "--12g 锁 超时=${q}（rc=${q1}） 挪不开=${s}（rc=${s1}） 换不上=${u}（rc=${u1}）；fac/kit 下有 $(ls "$DR6/fac/kit" | tr '\n' ' ')；kit 里多出 $(kitfiles | tr '\n' ' ')--"; head -3 "$T/kit-x.log"; }
ok "换 kit 的锁：拿不到就等，等到头报错退非零、不留临时目录；旧的挪不开、新的换不上名都报错退出，kit 还是原来那一份、锁释放" $r
# 陈旧锁：拿锁和放锁之间远程 bash 被杀，锁目录留下（owner 里的 pid 已经不在）。以前之后每次 push 都等到头报错；现在等锁的当它陈旧，拆掉重拿，
# 留一行日志，不等满 FAC_KIT_LOCK_WAIT（这里没设，缺省 60），kit 照常换上。owner 里的 pid 还在、只是锁拿了 600 秒以上的，一样当陈旧的
mkdir "$DR6/fac/kit/zcode.lock"; echo "2147483646 0" > "$DR6/fac/kit/zcode.lock/owner"; ts=$(date +%s)
KITXE="$KB/zcode"; KITX FAC_JOB=kx4 FAC_OUT="$SP/_tmp/factory/kx4/out-zcode" FAC_PROJECT=kitx4; v1=$?; tv=$(( $(date +%s) - ts ))
[ "$v1" = 0 ] && [ "$tv" -lt 30 ] && grep -q '陈旧的（持锁的 pid 在这台机器上已经不在' "$T/kit-x.log" && cmp -s "$KD/engine" "$KB/zcode" && [ "$(ls "$DR6/fac/kit" | tr '\n' ' ')" = 'zcode ' ]; v=$?   # 没等到头；换成乙了；锁、挪开的旧锁都没留
mkdir "$DR6/fac/kit/zcode.lock"; echo "$$ $(( $(date +%s) - 601 ))" > "$DR6/fac/kit/zcode.lock/owner"; KITXE="$KA/zcode"
KITX FAC_JOB=kx5 FAC_OUT="$SP/_tmp/factory/kx5/out-zcode" FAC_PROJECT=kitx5 FAC_KIT_LOCK_WAIT=5; w1=$?
[ "$w1" = 0 ] && grep -q '陈旧的（拿了 6[0-9][0-9] 秒还没放' "$T/kit-x.log" && cmp -s "$KD/engine" "$KA/zcode" && [ "$(ls "$DR6/fac/kit" | tr '\n' ' ')" = 'zcode ' ]; w=$?   # 持锁的 pid 还在（是自检自己）、锁拿了 601 秒：一样拆。不认的话 5 秒就报错
[ "${v1}${v}${w1}${w}" = 0000 ]; r=$?; [ $r = 0 ] || { echo "--12g 陈旧锁 ${v1}${v}（${tv} 秒） ${w1}${w}--"; head -3 "$T/kit-x.log"; }
ok "换 kit 的陈旧锁：持锁的 pid 已经不在、或锁拿了 600 秒以上，等锁的拆掉重拿、留一行日志，push 不等到头，kit 照常换上" $r
cp "$EN/engb" "$EN/zcode"; printf 'fh host fh\n' > "$CF/places"   # 这几节改过的登记恢复原样，后面的节接着用
rm -rf "$HOME/sdk" "$HOME/sdk2" "$ZD" "$T/drh-err" "$T/drh-hang" "$DR2" "$DR6" "$KA" "$KB" _tmp/factory/bx1 _tmp/factory/rb1 _tmp/factory/rb2

# 12h. 标签里的名到事实里的键只对一处（places.fact_key）：任务书写“需要：python”，机器探测和沙箱探测的事实里都是 python3。
#      远程机器上有、工人的沙箱里也有 python3 就放；沙箱里没有才拦，原因里写“沙箱里 python3 不能跑”（负向核对：prepare 还拿标签的名去 facts 里取，
#      必报“缺 python”、冷却重选，a 红；box_why 还拿标签的名找事实，原因里丢了“沙箱里”那句，b、c 红）
ZD="$T/boxp"; mkdir -p "$ZD/sys" "$ZD/eng"; sysln "$ZD/sys" bash sh sed timeout mkdir
mkzd "替身沙箱"; DRP="$T/drh-py"; mkhome "$DRP" bash sh sed timeout mkdir python3   # 这台假远程的沙箱里看得到 python3
[ -e _tmp/wt-dr ] || git worktree add -q _tmp/wt-dr -b drw 2>/dev/null || git worktree add -q _tmp/wt-dr
printf 'dp host dp\n' > "$CF/places"; printf 'zcode * 自动\n' > "$CF/migrate"; : > "$CF/policy"; rm -f "$CF/ext/remote.sh"; rm -rf "$CF/probe" "$CF/leases"
mkdir -p _tmp/factory/rp1 _tmp/factory/rp2; printf '# 任务\n资源：cpu=0.5 mem=1。\n需要：python\n' > _tmp/factory/rp1/brief.md; cp _tmp/factory/rp1/brief.md _tmp/factory/rp2/brief.md
DRIVER_REMOTE_HOME="$DRP" PPYTHON3=ok PCLI_ZCODE=yes PATH="$PB:$PATH" FAC_DRIVER_POLL=0.1 env -u FAC_NO_QUEUE FAC_QUEUE_MAX=5 bash "$F" run zcode rp1 _tmp/wt-dr 60 审查 > "$T/o" 2>&1; a1=$?
O9=_tmp/factory/rp1/out-zcode
grep -qx '场所：dp（host）' "$O9/placement.txt" && ! grep -q '失败' "$O9/placement.txt" && grep -q 替身工人报告 "$O9/stdout.txt" && grep -q '"python3": "ok"' "$CF/probe/box/dp__zcode" && [ ! -e "$CF/leases/cooldowns/dp__schedproj" ]; a2=$?
[ "${a1}${a2}" = 00 ]; r=$?; [ $r = 0 ] || { echo "--12h 需要 python ${a1} 放=${a2}--"; head -12 "$T/o" | cut -c1-260; cat "$O9/placement.txt" 2>/dev/null | cut -c1-260; head -c 400 "$O9/driver-prepare.log" 2>/dev/null; }
ok "需要：python 照事实里的 python3 核对：远程机器上有、工人的沙箱里也有就放，不冷却、不重选" $r
rm -f "$DRP/fac/sys/python3"   # 沙箱里看不到 python3 了：prepare 失败、冷却；fac plan 的原因里说沙箱里 python3 不能跑
DRIVER_REMOTE_HOME="$DRP" PPYTHON3=ok PCLI_ZCODE=yes PATH="$PB:$PATH" FAC_QUEUE_MAX=1 FAC_QUEUE_POLL=0.2 env -u FAC_NO_QUEUE bash "$F" run zcode rp2 _tmp/wt-dr 60 审查 > "$T/o" 2>&1; b1=$?
O9=_tmp/factory/rp2/out-zcode
grep -q '远程 zcode 的沙箱里缺 python：机器上有、工人看不到' "$O9/driver-prepare.log" && [ -f "$CF/leases/cooldowns/dp__schedproj" ] && [ "$b1" = 75 ] && [ ! -e "$O9/stdout.txt" ]; b2=$?
PPYTHON3=ok PCLI_ZCODE=yes PATH="$PB:$PATH" bash "$F" plan rp2 zcode 审查 > "$T/o2" 2>&1
grep -q '^远程 dp：prepare 失败；这个项目在这处冷却 [0-9]* 秒；差 构建:python（机器上探到能跑，zcode 的沙箱里 python3 不能跑）' "$T/o2" && grep -q '^决定：排队' "$T/o2"; b3=$?
rm -rf "$CF/probe"   # 本机重探一遍：上面两回派工时没给本机的替身沙箱指核心命令，记下的那份不作数
PCLI_ZCODE=yes PATH="$PB:$PATH" FAKE_BOX_SYS="$ZD/sys" FAC_SELF_LOCAL="cpu=4 memtot=8 memfree=8 loadfree=4" FAC_LOCAL_RUN=on bash "$F" plan rp2 zcode 审查 > "$T/o3" 2>&1
grep -q '^本机：差 构建:python（机器上探到能跑，zcode 的沙箱里 python3 不能跑）' "$T/o3" && grep -q '^决定：排队' "$T/o3"; c=$?
[ "$b1" = 75 ] && [ "${b2}${b3}${c}" = "000" ]; r=$?; [ $r = 0 ] || { echo "--12h 沙箱里没有 rc=${b1} 闸=${b2} plan=${b3} 本机=${c}--"; head -c 400 "$O9/driver-prepare.log" 2>/dev/null; head -8 "$T/o2" "$T/o3" | cut -c1-260; }
ok "需要：python、沙箱里没有 python3：prepare 失败、冷却这处；fac plan 本机和远程的原因都写“机器上探到能跑，zcode 的沙箱里 python3 不能跑”" $r
cp "$EN/engb" "$EN/zcode"; printf 'fh host fh\n' > "$CF/places"; rm -rf "$CF/probe" "$CF/leases" "$ZD" "$DRP" _tmp/factory/rp1 _tmp/factory/rp2   # 改过的登记恢复原样，后面的节接着用

# 12i. 驱动会不会探工人沙箱是声明，不扫源码：插件 driver 的源码里带着 FACBOXJSON 这个词不算数，只认它 meta 的 probe=yes。
#      没声明：要构建工具的活不放（“这处的驱动在 prepare 里不探”）；声明了却没打出一行有效的（没打、不成 JSON）：prepare 退出 0 也当失败，冷却、重选，模型不启动；
#      打了有效的：放，结果进缓存（负向核对：box_gate 退回扫源码，a 红；fac run 不核 boxput 的退出码，b 红）
ZD="$T/boxi"; mkdir -p "$ZD/sys" "$ZD/eng"; sysln "$ZD/sys" bash sh sed timeout mkdir; mkzd "替身沙箱"   # 工人带着 --probe；本机替身沙箱里没有 python3，逼活去插件场所
mkdir -p "$XF/pbox"; PBOX_LOG="$T/pblog"; : > "$PBOX_LOG"
cat > "$XF/pbox/driver" <<'E'
#!/usr/bin/env bash
# 假的插件驱动，照七个动作的契约。prepare 听 PBOX_PREPARE：没给或 silent，退出 0 什么都不打；bad 打一行不成 JSON 的；line 打一行有效的
# （源码里带着 FACBOXJSON 这个词：会不会探只认 meta 的 probe=yes，不扫源码）
echo "$1" >> "${PBOX_LOG:?}"
case "${1:-}" in
  probe) echo "FACPROBE1 type=pbox os=linux arch=x86_64 cpu=4 memtot=16 memfree=16 loadfree=4 steal=0 yieldfree=ok net=ok python3=ok cli.zcode=yes" ;;
  prepare) case "${PBOX_PREPARE:-silent}" in bad) echo 'FACBOXJSON {坏的';; line) echo 'FACBOXJSON {"state": "ok", "rc": 0, "facts": {"python3": "ok"}, "tools": ""}';; esac ;;
  start) printf '替身插件工人报告\n' > "${FAC_OUT:?}/stdout.txt"; echo started ;;
  poll) echo "done rc=0" ;;
esac; exit 0
E
chmod +x "$XF/pbox/driver"
printf 'order.build=6\norder.worker=0\norder.light=0\npolicy=fake-p\nrepo=fake-p\n' > "$XF/pbox/meta"   # 先不写 probe=yes
printf 'pb pbox pb-x\n' > "$CF/places"; printf 'zcode * 自动\n' > "$CF/migrate"; printf 'fake-p=yes\n' > "$CF/policy"; rm -f "$CF/ext/remote.sh"; rm -rf "$CF/probe" "$CF/leases"
mkdir -p _tmp/factory/pb1 _tmp/factory/pb2; printf '# 任务\n资源：cpu=0.5 mem=1。\n需要：python\n' > _tmp/factory/pb1/brief.md; cp _tmp/factory/pb1/brief.md _tmp/factory/pb2/brief.md
PCLI_ZCODE=yes PATH="$PB:$PATH" FAKE_BOX_SYS="$ZD/sys" PBOX_LOG="$PBOX_LOG" bash "$F" plan pb1 zcode 审查 > "$T/o" 2>&1
grep -q '^pbox pb：差 构建:python（这处的驱动在 prepare 里不探 zcode 的沙箱：看得到什么不知道，按不能接）' "$T/o" && grep -q '^决定：排队' "$T/o"; a=$?
printf 'probe=yes\n' >> "$XF/pbox/meta"
PBR() { rm -rf "$CF/leases"; PCLI_ZCODE=yes PATH="$PB:$PATH" FAKE_BOX_SYS="$ZD/sys" FAC_QUEUE_MAX=1 FAC_QUEUE_POLL=0.2 FAC_DRIVER_POLL=0.1 PBOX_LOG="$PBOX_LOG" env -u FAC_NO_QUEUE PBOX_PREPARE="$1" bash "$F" run zcode pb2 _tmp/wt-dr 60 审查 > "$T/o" 2>&1; }
O9=_tmp/factory/pb2/out-zcode
PBR silent; b1=$?
grep -q 'prepare 退出 0，标准输出却没有一行有效的 FACBOXJSON' "$O9/driver-prepare.log" && ! grep -qx start "$PBOX_LOG" && [ -f "$CF/leases/cooldowns/pb__schedproj" ] && [ "$b1" = 75 ] && [ ! -e "$O9/stdout.txt" ]; b2=$?
PBR bad; b3=$?
grep -q 'prepare 退出 0，标准输出却没有一行有效的 FACBOXJSON' "$O9/driver-prepare.log" && ! grep -qx start "$PBOX_LOG" && [ "$b3" = 75 ]; b4=$?
rm -rf "$CF/probe"; PBR line; c1=$?
grep -qx start "$PBOX_LOG" && grep -q 替身插件工人报告 "$O9/stdout.txt" && [ "$c1" = 0 ] && [ ! -e "$CF/leases/cooldowns/pb__schedproj" ] && grep -q '"python3": "ok"' "$CF/probe/box/pb__pbox__pb-x__zcode"; c2=$?
[ "${a}${b2}${b4}${c2}" = 0000 ] && [ "${b1}${b3}${c1}" = 75750 ]; r=$?; [ $r = 0 ] || { echo "--12i 没声明=${a} 没打=${b1}/${b2} 不成JSON=${b3}/${b4} 有效=${c1}/${c2}--"; head -6 "$T/o" | cut -c1-260; head -c 400 "$O9/driver-prepare.log" 2>/dev/null; cat "$PBOX_LOG" | tr '\n' ' '; echo; }
ok "驱动会不会探工人沙箱只认插件 meta 的 probe=yes：没声明不放要构建工具的活；声明了却没打出一行有效的 FACBOXJSON，prepare 退出 0 也当失败（冷却、重选、模型不启动）；打了有效的才放、结果进缓存" $r
cp "$EN/engb" "$EN/zcode"; printf 'fh host fh\n' > "$CF/places"; : > "$CF/policy"; rm -rf "$CF/probe" "$CF/leases" "$XF/pbox" "$ZD" _tmp/factory/pb1 _tmp/factory/pb2   # 改过的登记恢复原样，后面的节接着用

# 12j. prepare 找工人命令用的是 kit 里那份 fac-path.sh（fac_path cli），和机器探测、远程 runner 同一份 PATH：工人 CLI 只装在远程工具目录（FAC_TOOLS_DIR/*/bin）下、
#      ~/.local/bin 里没有时，机器探测说有，prepare 也找得到，活照派（负向核对：prepare 第一步退回只补 ~/.local/bin，报“远程缺工人命令”、红）
DRQ="$T/drh-cli"; mkdir -p "$DRQ/fac/tools/cli/bin" "$DRQ/.config/factory" "$DRQ/fac/sys"; printf '#!/bin/sh\necho x\n' > "$DRQ/fac/tools/cli/bin/zcode"; chmod +x "$DRQ/fac/tools/cli/bin/zcode"
printf 'FAC_TOOLS_DIR=~/fac/tools\n' > "$DRQ/.config/factory/config"; sysln "$DRQ/fac/sys" bash sh sed timeout mkdir   # 家里没有 .local/bin/zcode
printf 'dq host dq\n' > "$CF/places"; printf 'zcode * 自动\n' > "$CF/migrate"; : > "$CF/policy"; rm -f "$CF/ext/remote.sh"; rm -rf "$CF/probe" "$CF/leases"
mkdir -p _tmp/factory/rq1; printf '# 任务\n资源：cpu=0.5 mem=1。\n' > _tmp/factory/rq1/brief.md
DRIVER_REMOTE_HOME="$DRQ" PCLI_ZCODE=yes PATH="$PB:$PATH" FAC_DRIVER_POLL=0.1 FAC_HOST=dq bash "$F" run zcode rq1 _tmp/wt-dr 60 审查 > "$T/o" 2>&1; a=$?
grep -qx '场所：dq（host）' _tmp/factory/rq1/out-zcode/placement.txt && ! grep -q '远程缺工人命令' "$T/o" && grep -q '^报告' _tmp/factory/rq1/out-zcode/stdout.txt && [ "$a" = 0 ]; b=$?
[ "${a}${b}" = 00 ]; r=$?; [ $r = 0 ] || { echo "--12j rc=${a} 核=${b}--"; grep -a -v '^排队' "$T/o" | head -6 | cut -c1-260; }
ok "prepare 用 kit 里的 fac-path.sh（fac_path cli）找工人命令：CLI 只装在远程工具目录下也找得到，不再报“远程缺工人命令”" $r
printf 'fh host fh\n' > "$CF/places"; rm -rf "$CF/probe" "$CF/leases" "$DRQ" _tmp/factory/rq1   # 改过的登记恢复原样，后面的节接着用

# 13. 旧远程驱动只给退出码：out/rc 在、cost.jsonl 恰好一行、host 是这个场所；租约释放（负向核对：主体不补写就红）
printf 'rc="${DRIVER_RC:-0}"\n' > "$CF/ext/remote.sh"; rm -rf "$CF/probe" "$CF/leases" _tmp/factory/cost.jsonl
DRIVER_RC=7 PCLI_ZCODE=yes PATH="$PB:$PATH" FAC_HOST=fh bash "$F" run zcode sq1 "$SP" 60 审查 > "$T/o" 2>&1; a=$?
outd="_tmp/factory/sq1/out-zcode"; [ "$a" = 7 ] && [ "$(cat "$outd/rc" 2>/dev/null)" = 7 ] && [ "$(wc -l < _tmp/factory/cost.jsonl 2>/dev/null | tr -d " ")" = 1 ] && grep -q '"host":"fh"' _tmp/factory/cost.jsonl && ! find "$CF/leases" -maxdepth 1 -type f ! -name .lock | grep -q .; ok "只返回退出码的旧驱动也由主体落 rc/cost，host 对，租约释放" $?

# 14. 同时起 5 个 fac run，假场所只够 1 件：任一时刻恰好 1 件落在它上面（负向核对：登记不放在同一把锁里会超过 1，红）
printf 'sleep 8; rc=0\n' > "$CF/ext/remote.sh"; rm -rf "$CF/probe" "$CF/leases"; : > "$T/driver-start"
pids=""; for i in 1 2 3 4 5; do mkdir -p "_tmp/factory/cq$i"; printf '# 任务\n资源：cpu=1 mem=1。\n' > "_tmp/factory/cq$i/brief.md"; env -u FAC_NO_QUEUE PATH="$PB:$PATH" PCPU=1 PLOAD1=0 PMEMTOT=2 PMEMFREE=2 PCLI_ZCODE=yes DRIVER_SLEEP=8 FAC_HOST=fh bash "$F" run zcode "cq$i" "$SP" 60 审查 > "$T/cq$i" 2>&1 & pids+="$! "; done
got=0; for i in 1 2 3 4 5 6 7 8 9 10; do cnt=$(find "$CF/leases" -maxdepth 1 -type f ! -name .lock 2>/dev/null | wc -l | tr -d ' '); [ "$cnt" = 1 ] && { got=1; break; }; sleep 1; done
cnt=$(find "$CF/leases" -maxdepth 1 -type f ! -name .lock 2>/dev/null | wc -l | tr -d ' ')
kill $pids 2>/dev/null || :; wait $pids 2>/dev/null || :
[ "$got" = 1 ] && [ "$cnt" = 1 ]; ok "5 个并发 fac run 抢一处只够 1 件的场所：锁里登记，恰好 1 件落上去" $?

# 14b. 排队超时照原码退出 75：out/rc 也写 75，不能写成成功（负向核对：退回 if ! …; then prc=$? 这条红）
printf 'sleep 8; rc=0\n' > "$CF/ext/remote.sh"; rm -rf "$CF/probe" "$CF/leases"
mkdir -p _tmp/factory/tq1 _tmp/factory/tq2; printf '# 任务\n资源：cpu=1 mem=1。\n' > _tmp/factory/tq1/brief.md; cp _tmp/factory/tq1/brief.md _tmp/factory/tq2/brief.md
env -u FAC_NO_QUEUE PATH="$PB:$PATH" PCPU=1 PLOAD1=0 PMEMTOT=2 PMEMFREE=2 PCLI_ZCODE=yes FAC_HOST=fh bash "$F" run zcode tq1 "$SP" 60 审查 > "$T/tq1" 2>&1 & holdrun=$!
for i in $(seq 1 20); do ls "$CF/leases" 2>/dev/null | grep -q 'tq1-zcode' && break; sleep 0.2; done
env -u FAC_NO_QUEUE PATH="$PB:$PATH" PCPU=1 PLOAD1=0 PMEMTOT=2 PMEMFREE=2 PCLI_ZCODE=yes FAC_QUEUE_MAX=1 FAC_QUEUE_POLL=0.2 FAC_HOST=fh bash "$F" run zcode tq2 "$SP" 60 审查 > "$T/tq2" 2>&1; a=$?
kill $holdrun 2>/dev/null || :; wait $holdrun 2>/dev/null || :
[ "$a" = 75 ] && [ "$(cat _tmp/factory/tq2/out-zcode/rc 2>/dev/null)" = 75 ] && [ ! -e _tmp/factory/tq2/out-zcode/stdout.txt ] && grep -q '排队超过' "$T/tq2"; ok "排队超时退出 75（不是 0），out/rc 也是 75" $?
printf 'rc=0\n' > "$CF/ext/remote.sh"; rm -rf _tmp/factory/tq1 _tmp/factory/tq2

# 15. PATH 里没有 flock 也一样：python3 fcntl 兜底，5 个并发登记仍只有 1 条（负向核对：只认 flock 命令，这条红）
python3 - "$H" "$CF" "$SP" "$SP/_tmp/factory/sq1/brief.md" "$PB" <<'PY'
import json,os,subprocess,sys,time
sys.path.insert(0,sys.argv[1]+"/scripts")
import placing
cf=sys.argv[2]
for root,ds,fs in os.walk(os.path.join(cf,"leases"),topdown=False):
    for f in fs:
        if f!=".lock": os.unlink(os.path.join(root,f))
now=time.time(); facts={"type":"host","cpu":"1","memtot":"2","memfree":"2","loadfree":"1","steal":"0","yieldfree":"ok","net":"ok","os":"linux","cli.zcode":"yes"}
os.makedirs(os.path.join(cf,"probe"),exist_ok=True)
json.dump({"state":"ok","ts":now,"type":"host","facts":facts,"static":facts,"dynamic":facts,"static_ts":now,"dynamic_ts":now},open(os.path.join(cf,"probe","fh"),"w"))
code="""import sys; sys.path.insert(0,sys.argv[1]+"/scripts"); import placing; r=placing.place(sys.argv[2],"cj","zcode","审查",sys.argv[3],register=True,only="fh"); sys.exit(0 if r.get("selected") else 1)"""
env=dict(os.environ); env["PATH"]=sys.argv[5]   # 只剩替身 curl/ssh：既试没有 flock，也不给真联网留口子
ps=[subprocess.Popen([sys.executable,"-c",code,sys.argv[1],sys.argv[3],sys.argv[4]],env=env,stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL) for _ in range(5)]
for x in ps: x.wait()
left=[x for x in os.listdir(os.path.join(cf,"leases")) if x not in (".lock","queue")]
sys.exit(0 if len(left)==1 else 1)
PY
ok "PATH 里没有 flock，python3 fcntl 兜底也只剩 1 件登记" $?

# 16. 假插件两种用法登记成同一处 fb：fakesess 自带 driver（派会话那类用法，share=one），fakebox 带 connect（整处当机器，不写 share），meta 里同一个 group
mkdir -p "$XF/fakesess"
smeta() { printf 'order.build=6\norder.worker=0\norder.light=4\npolicy=code-to-fake-cloud\nrepo=code-to-fake-cloud\ngroup=fakeg\nshare=one\naccount_cap=no\n' > "$XF/fakesess/meta"; }
fmeta() { printf 'order.build=%s\norder.worker=%s\norder.light=%s\npolicy=fake-as-machine\nrepo=fake-as-machine\ngroup=fakeg\naccount_cap=no\n' "$1" "$2" "$3" > "$XF/fakebox/meta"; }
smeta; fmeta 2 3 3
cat > "$XF/fakesess/driver" <<'E'
#!/usr/bin/env bash
# 假 driver，照七个动作的契约：probe 吐一行探测事实（这家装了 devin）；其余动作记下名字，第二次 poll 报做完，pull 写一份报告
echo "$1 conn=${FAC_PLACE_CONN:-} connect=${FAC_PLACE_CONNECT:-未带}" >> "${FAKE_DRV_LOG:-/dev/null}"
case "${1:-}" in
  probe) echo "FACPROBE1 type=fakesess os=linux arch=x86_64 cpu=4 memtot=16 memfree=16 loadfree=4 steal=0 yieldfree=ok net=ok cli.devin=yes" ;;
  poll) n=$(cat "${FAC_OUT:?}/fake-n" 2>/dev/null || echo 0); n=$((n+1)); echo "$n" > "$FAC_OUT/fake-n"; [ "$n" -ge 2 ] && echo "done rc=0" || echo running ;;
  pull) printf 'fakesess 报告\n' > "${FAC_OUT:?}/stdout.txt" ;;
esac; exit 0
E
chmod +x "$XF/fakesess/driver"
# 本机占满，逼活去远程或插件场所；用完放掉
busy_local() { python3 - "$H" "$$" <<'PYB'
import sys,time
sys.path.insert(0,sys.argv[1]+"/scripts")
import placing
pid=int(sys.argv[2])
row={"kind":"worker","cpu":99,"mem":1,"pid":pid,"proc_start":placing.process_start(pid),"ts":time.time(),"remote_pid":"","job":"busy","engine":"zcode","role":"作者","project":"schedproj","place":"本机","place_type":"local","conn":"","group":""}
with placing.lease_lock(): placing.write_lease(row)
PYB
}
free_local() { python3 - "$H" <<'PYF'
import sys
sys.path.insert(0,sys.argv[1]+"/scripts")
import placing
r=placing.find_lease("本机","schedproj","busy","zcode")
if r: placing.release_lease(r["file"],r.get("pid"))
PYF
}
printf 'rh host fh\nfb fakebox sess-1\nfb fakesess sess-1\nnp nothere x\n' > "$CF/places"; rm -f "$CF/hosts"; printf 'zcode * 自动\ndevin * 自动\n' > "$CF/migrate"; printf 'code-to-fake-cloud=yes\nfake-as-machine=yes\n' > "$CF/policy"; rm -rf "$CF/probe" "$CF/leases"; free_local; busy_local
mkdir -p _tmp/factory/pj _tmp/factory/pl; printf '# 任务\n资源：cpu=2 mem=3。\n' > _tmp/factory/pj/brief.md; printf '# 任务\n资源：cpu=0.5 mem=1。\n' > _tmp/factory/pl/brief.md
PP() { PCLI_ZCODE=yes PCLI_DEVIN=yes PDOCKER=ok PATH="$PB:$PATH" bash "$F" plan "$1" "$2" "$3" > "$4" 2>&1; }
decide() { sed -n 's/^决定：//p' "$1"; }

# 16a. 插件 meta 的名次生效：order.worker=3 时作者活先去 host，改成 0 就先去 fakebox；轻活看 order.light；自带 driver 的场所只接它 probe 里报了装的那家工人
#      （负向核对：名次不读 meta、写死在仓库里，改了名次决定不变，红）
PP pj zcode 作者 "$T/o1"; fmeta 2 0 0; PP pj zcode 作者 "$T/o2"; PP pl zcode 审查 "$T/o3"
fmeta 2 3 9; PP pl zcode 审查 "$T/o4"; PP pj zcode 作者 "$T/o5"; PP pj devin 作者 "$T/o6"
[ "$(decide "$T/o1")" = host:rh ] && [ "$(decide "$T/o2")" = fakebox:fb ] && [ "$(decide "$T/o3")" = fakebox:fb ] && [ "$(decide "$T/o4")" = host:rh ] && [ "$(decide "$T/o6")" = fakesess:fb ] && grep '^fakesess fb' "$T/o5" | grep -q '差 工人:zcode' && ! grep '^fakesess fb' "$T/o6" | grep -q '差 工人'
r=$?; [ $r = 0 ] || { for f in o1 o2 o3 o4 o5 o6; do echo "  [$f] $(sed -n 's/^决定：/决定=/p' "$T/$f") $(grep -E '^(fakebox|fakesess) ' "$T/$f" | cut -c1-110 | tr '\n' '|')"; done; }; ok "插件 meta 的名次生效：作者活、轻活各按 order.worker、order.light 排；自带 driver 的场所只接它 probe 里报了装的那家工人" $r

# 16b. 插件 meta 的 policy、repo 键没写 yes：硬过滤，plan 里说出要哪个键；没插件的类型在 plan 里列出来、当不可用
#      （负向核对：不认插件声明的键，没授权也派得进去，红）
printf 'zcode * 自动\n' > "$CF/migrate"; : > "$CF/policy"; rm -rf "$CF/probe" "$CF/leases"; free_local; busy_local
PP pj zcode 作者 "$T/o7"; PP pj devin 作者 "$T/o8"
printf 'zcode * 自动\ndevin * 自动\n' > "$CF/migrate"; printf 'code-to-fake-cloud=yes\nfake-as-machine=yes\n' > "$CF/policy"; rm -rf "$CF/probe"; PP pj devin 作者 "$T/o9"
[ "$(decide "$T/o7")" = host:rh ] && grep '^fakebox fb' "$T/o7" | grep -q '没授权用 fakebox（要 fake-as-machine=yes）' && grep '^fakebox fb' "$T/o7" | grep -q '仓库上不去（要 fake-as-machine=yes）' && grep -q '^决定：排队' "$T/o8" && grep '^fakesess fb' "$T/o8" | grep -q '没授权 devin 自动迁移到这个场所' && grep '^fakesess fb' "$T/o8" | grep -q '要 code-to-fake-cloud=yes' && grep -q '^nothere np：没有 nothere 插件' "$T/o7" && [ "$(decide "$T/o9")" = fakesess:fb ]
r=$?; [ $r = 0 ] || { for f in o7 o8 o9; do echo "  [$f] $(sed -n 's/^决定：/决定=/p' "$T/$f") $(grep -E '^(fakebox|fakesess|nothere) ' "$T/$f" | cut -c1-110 | tr '\n' '|')"; done; }; ok "插件的 policy、repo 键没写 yes 就硬过滤，plan 里说出要哪个键；没插件的类型列出来当不可用；授权写全了才派得进去" $r
free_local

# 16c. 同一处的几种用法共用一份占用（用户 2026-12-14）：share=one 的用法一处同时只放一件，别的用法照常按剩余容量用；
#      share=exclusive 的用法和别的用法互斥；没写 share 的只看资源。account_cap=no 的场所不算进账号并发。
#      （负向核对：改回“会话占着整处不许当机器”，q1 红；不认 share=one，q2 红；不认 account_cap，q9 红）
smeta; fmeta 2 3 3; printf 'fb fakebox sess-1\nfb fakesess sess-1\n' > "$CF/places"; rm -rf "$CF/probe" "$CF/leases"
PCLI_ZCODE=yes PATH="$PB:$PATH" python3 - "$H" "$SP" "$$" <<'PYG'
import os,sys,time
sys.path.insert(0,sys.argv[1]+"/scripts")
import placing, places
root=sys.argv[2]; pid=int(sys.argv[3])
os.makedirs(os.path.join(root,"_tmp/factory/gp"),exist_ok=True)
def brief(name,cpu,mem):
    p=os.path.join(root,"_tmp/factory/gp/brief-%s.md"%name); open(p,"w").write("# 任务\n资源：cpu=%s mem=%s。\n"%(cpu,mem)); return p
def lease(typ,eng):
    row={"kind":"worker","cpu":1,"mem":1,"pid":pid,"proc_start":placing.process_start(pid),"ts":time.time(),"remote_pid":"","job":"hold-"+typ,"engine":eng,"role":"作者","project":"schedproj","place":"fb","place_type":typ,"conn":"sess-1","group":placing.group_key({"name":"fb"},placing.plugin_meta(typ))}
    with placing.lease_lock(): return placing.write_lease(row)
def why(job,eng,kind,b):
    r=placing.place(root,job,eng,"作者",b,register=False,kind=kind,engine_present=True,only="fb")
    return {e["type"]:"；".join(e["reasons"]) for e in r["evaluations"]}
def grp(r,t): return "一处" in r.get(t,"") or "同时用" in r.get(t,"")
bad=""
def need(ok_,msg):
    global bad
    if not ok_: bad+=msg+"；"
w=brief("w","2","3"); b2=brief("b2","2","3")
p=lease("fakesess","devin")
r=why("q1","zcode","worker",w); need(not grp(r,"fakebox"),"会话开着时别的工人该能当机器用：%s"%r.get("fakebox"))
r=why("q2","devin","worker",w); need("一处" in r.get("fakesess",""),"同一处不该开第二个会话：%s"%r.get("fakesess"))
r=why("q3","zcode","build",b2); need(not grp(r,"fakebox"),"会话开着时构建活该照资源放")
placing.release_lease(p,pid)
p=lease("fakebox","zcode")
r=why("q4","devin","worker",w); need(not grp(r,"fakesess"),"有工人在跑时也该能开会话：%s"%r.get("fakesess"))
r=why("q5","zcode","worker",w); need(not grp(r,"fakebox"),"同一种机器用法再来一个工人活该放")
m=os.path.join(places.CFG,"ext/places/fakesess/meta"); keep=open(m).read(); open(m,"w").write(keep.replace("share=one","share=exclusive"))
r=why("q6","devin","worker",w); need("同时用" in r.get("fakesess",""),"exclusive 的用法碰上别的占用该挡")
placing.release_lease(p,pid)
p=lease("fakesess","devin")
r=why("q7","zcode","worker",w); need("同时用" in r.get("fakebox",""),"exclusive 的用法占着时别的用法该挡")
placing.release_lease(p,pid); open(m,"w").write(keep)
# 账号并发只数 account_cap 不是 no 的场所
rows=[{"engine":"devin","kind":"worker","place_type":"fakesess"},{"engine":"devin","kind":"worker","place_type":"fakebox"},{"engine":"devin","kind":"worker","place_type":"host"},{"engine":"devin","kind":"build","place_type":"host"}]
need(placing.cap_count("devin",rows)==1,"account_cap=no 的场所不该算进账号并发（q9）")
print(bad) if bad else None; sys.exit(1 if bad else 0)
PYG
r=$?; ok "同一处几种用法：share=one 一处一件、别的用法照常用剩余容量；exclusive 才互斥；account_cap=no 的不算账号并发" $r

# 16d. 账号并发默认（用户 2026-12-14）：devin 自己机器上 6 个；zcode 不设；FAC_CAP_<工人> 可改（负向核对：旧的 devin 4/zcode 4，这条红）
python3 - "$H" <<'PYC'
import os,sys
sys.path.insert(0,sys.argv[1]+"/scripts")
import placing
os.environ.pop("FAC_CAP_DEVIN",None); a=placing.base_context("/nonexistent","devin",True)["caps"]
os.environ["FAC_CAP_DEVIN"]="2"; b=placing.base_context("/nonexistent","devin",True)["caps"]
os.environ.pop("FAC_CAP_DEVIN",None)
sys.exit(0 if a.get("devin")==6 and "zcode" not in a and b.get("devin")==2 else 1)
PYC
ok "账号并发：devin 默认 6、zcode 不设；配了 FAC_CAP_DEVIN 照配的来" $?
rm -rf "$CF/probe" "$CF/leases"

# 18a. 仓库里的真 remote.sh 跑完整七个动作（只替 ssh/rsync）：相对 _tmp 工作树不重复前缀，note.sh 真到远程，输出/记账由主体收口
printf 'fh host fh\n' > "$CF/places"; printf 'zcode * 自动\n' > "$CF/migrate"; rm -f "$CF/ext/remote.sh"; rm -rf "$CF/probe" "$CF/leases"
DRH="$T/driver-remote-home"; mkdir -p "$DRH/.local/bin"; printf '#!/bin/sh\necho remote-worker-report\n' > "$DRH/.local/bin/zcode"; chmod +x "$DRH/.local/bin/zcode"
git worktree add -q _tmp/wt-dr -b drw 2>/dev/null || git worktree add -q _tmp/wt-dr
mkdir -p _tmp/factory/dr1; printf '# 任务\n资源：cpu=0.5 mem=1。\n' > _tmp/factory/dr1/brief.md
c0=$(wc -l < _tmp/factory/cost.jsonl 2>/dev/null || echo 0); c0=${c0//[[:space:]]/}
DRIVER_REMOTE_HOME="$DRH" PCPU=7 PMEMTOT=13 PMEMFREE=9 PLOAD1=1 PCLI_ZCODE=yes PATH="$PB:$PATH" FAC_DRIVER_POLL=0.1 FAC_HOST=fh bash "$F" run zcode dr1 _tmp/wt-dr 60 审查 > "$T/o" 2>&1; a=$?
c1=$(wc -l < _tmp/factory/cost.jsonl 2>/dev/null || echo 0); c1=${c1//[[:space:]]/}
python3 -c 'import json,sys; f=json.load(open(sys.argv[1]))["facts"]; sys.exit(0 if (f.get("cpu"),f.get("memtot"),f.get("memfree"),f.get("loadfree")) == ("7","13","9","6.0") else 1)' "$CF/probe/fh"; pf=$?
[ "$a" = 0 ] && [ "$pf" = 0 ] && grep -q 报告 _tmp/factory/dr1/out-zcode/stdout.txt && [ "$(cat _tmp/factory/dr1/out-zcode/rc 2>/dev/null)" = 0 ] && [ $((c1-c0)) = 1 ] && tail -1 _tmp/factory/cost.jsonl | grep -q '"host":"fh"' && [ -f "$DRH/fac/out/dr1/notes/note.sh" ] && [ ! -d "$DRH/fac/work/dr1" ]; rc18a=$?; [ $rc18a = 0 ] || { echo "--18a fac out--"; cat "$T/o"; cat "$CF/probe/fh" 2>/dev/null; ls "$DRH/fac/out/dr1" "$DRH/fac/kit/zcode" 2>&1 | head -20; cat "$DRH/fac/out/dr1/driver.log" 2>/dev/null | tail -5; }
ok "真 remote.sh 跑通七步：_tmp 相对工作树不重复，note.sh 带到远程，主体写 rc/cost，跑完 destroy 清克隆；探测吃注入的假资源" $rc18a

# 18b. 远程验收的起止负载在远程那台读：runner 起止各记一行（机器写场所名），随输出带回，fac accept 写进证据目录的 load.txt；忙不忙、记不记环境失败只看远程那台。
#      远程忙（钉 9999）提醒、记环境失败；主控机忙（FAC_LOADAVG 钉 9999）、远程不忙（钉 0.1）不记，load.txt 里没有主控机的数
#      （负向核对：fac accept 拿主控机取的负载判忙，第三条红；runner 不记、或不随输出带回，第一、二条红）
git worktree add -q _tmp/wt-accr -b factory/accr 2>/dev/null || git worktree add -q _tmp/wt-accr
mkdir -p _tmp/wt-accr/.agents/skills; cp -r "$T/r/.agents/skills/verify-x" _tmp/wt-accr/.agents/skills/; echo acc > _tmp/wt-accr/acc.txt
git -C _tmp/wt-accr add -A; git -C _tmp/wt-accr commit -qm acc
mkdir -p _tmp/factory/racc; printf '# 验收\n资源：cpu=0.5 mem=1。\n需要：无界面\n' > _tmp/factory/racc/brief.md
RACC() { printf '%s\n' "$2" > "$DRH/loadavg"; rm -rf "$CF/leases"; FAKE_VERDICT=VERIFIED DRIVER_REMOTE_HOME="$DRH" PCLI_ZCODE=yes PCPU=7 PMEMTOT=13 PMEMFREE=9 PLOAD1=1 PATH="$PB:$PATH" FAC_DRIVER_POLL=0.1 FAC_HOST=fh FAC_AUTHOR=devin FAC_LOADAVG="$1" bash "$F" accept racc zcode _tmp/wt-accr 60 > "$T/o" 2>&1; }
RACC '0.1 0.1 0.1' '0.1 0.1 0.1'; a=$?; ev="$(ls -td _tmp/factory/racc/evidence-* | head -1)"
[ "$a" = 0 ] && has "$(cat "$T/o")" '== 验收 racc：VERIFIED' && [ "$(cut -f1,2 "$ev/load.txt" | tr '\n\t' '  ')" = "开始 fh 结束 fh " ] && { read -r badn _ < <(awk -F'\t' 'NF!=6||$4!="0.1 0.1 0.1"||$5!~/^[0-9]+$/' "$ev/load.txt" | wc -l); [ "$badn" -eq 0 ]; }; r1=$?
[ $(( a | r1 )) = 0 ] || { echo "--18b 一 fac=$a--"; cat "$T/o"; cat "$ev/load.txt" 2>&1; }
RACC '0.1 0.1 0.1' '9999 1 1'; b=$?; ev="$(ls -td _tmp/factory/racc/evidence-* | head -1)"
has "$(cat "$T/o")" '验收时机器忙，结果可能受影响：结束时负载 9999' && has "$(cat "$T/o")" '（fh）' && has "$(cat "$T/o")" '记了一笔环境失败' && LC_ALL=C awk -F'\t' '$3=="factory-accr"{l=$6}END{exit !(l=="环境失败")}' _tmp/factory/accepts.tsv; r2=$?
RACC '9999 1 1' '0.1 0.1 0.1'; c=$?; ev="$(ls -td _tmp/factory/racc/evidence-* | head -1)"
! has "$(cat "$T/o")" '验收时机器忙' && ! has "$(cat "$T/o")" '记了一笔环境失败' && awk -F'\t' '$3=="factory-accr"{l=$6}END{exit !(l=="")}' _tmp/factory/accepts.tsv && ! grep -q 9999 "$ev/load.txt"; r3=$?
[ $(( a | r1 | b | r2 | c | r3 )) = 0 ] || { echo "--18b 二 fac=${b} 三 fac=${c}--"; tail -5 "$T/o"; cat "$ev/load.txt" 2>&1; }
rm -f "$DRH/loadavg"; git worktree remove --force _tmp/wt-acc-racc 2>/dev/null; git worktree remove --force _tmp/wt-accr 2>/dev/null; git branch -qD acc/racc factory/accr 2>/dev/null; rm -rf _tmp/factory/racc
[ $(( a | r1 | b | r2 | c | r3 )) = 0 ]; ok "远程验收的起止负载在远程那台读（runner 起止各记一行，机器写场所名，随输出带回）；忙不忙、记不记环境失败只看远程那台：远程忙记，主控机忙远程不忙不记、不拿主控机的顶替" $?

# 19a. 远程活到点被掐断：先清本轮令牌标记的父子进程，再做 WIP、拉回核对，核对过才删远程目录
#     （负向核对：不清令牌、不做 WIP，或核对没过也删目录，这条红）
cp "$EN/zcode" "$T/zcode-normal"
git worktree add -q _tmp/wt-cut -b cutw 2>/dev/null || git worktree add -q _tmp/wt-cut
cat > "$EN/zcode" <<'EZCUT'
#!/usr/bin/env bash
cd "$1" || exit 2
echo wip-remote > wip.txt
python3 -c "import os,time; os.setsid(); time.sleep(90)" >/dev/null 2>&1 &
python3 -c "import subprocess,sys;
try: subprocess.run([\"sleep\",\"90\"],timeout=float(sys.argv[1]))
except subprocess.TimeoutExpired: sys.exit(124)" "$4"
EZCUT
chmod +x "$EN/zcode"
mkdir -p _tmp/factory/dcut; printf '# 任务\n资源：cpu=0.5 mem=1。\n' > _tmp/factory/dcut/brief.md
DRIVER_REMOTE_HOME="$DRH" PCLI_ZCODE=yes PATH="$PB:$PATH" FAC_DRIVER_POLL=0.1 FAC_HOST=fh bash "$F" run zcode dcut _tmp/wt-cut 2 审查 > "$T/o" 2>&1; a=$?
tok="$(sed -n 's/^FAC_RUN_TOKEN=//p' "$DRH/fac/out/dcut/run.env" 2>/dev/null)"; wip="$(cat _tmp/factory/dcut/out-zcode/fac-wip.sha 2>/dev/null)"
[ "$a" = 124 ] && [ -n "$wip" ] && git -C _tmp/wt-cut merge-base --is-ancestor "$wip" HEAD 2>/dev/null && grep -q 'wip.txt' _tmp/factory/dcut/out-zcode/fac-wip-status.txt && grep -q 'fac 在被掐断时替工人保存' _tmp/factory/dcut/out-zcode/fac-wip-log.txt && [ -s _tmp/factory/dcut/out-zcode/handover.md ] && grep -q '交接清单' "$T/o" && token_gone "$tok" && [ ! -d "$DRH/fac/work/dcut" ]; rc19a=$?
[ "$rc19a" = 0 ] || { echo "--19a fac=$a tok=$tok wip=$wip--"; cat "$T/o"; ls -la _tmp/factory/dcut/out-zcode "$DRH/fac/out/dcut" 2>&1; }
ok "远程被掐断：WIP 和 handover 拉回，脱组孙进程清掉，核对过后才删远程目录" $rc19a

# 19b/19c. 主连接断在收尾中途：拉回核对失败要退出非 0、保远程目录并给一条恢复命令；没拉回前重派同名活在 push 前先拉回，拉不回就停下；占着保留的占用时不排队
#     （负向核对：pull 不核对、失败照删目录，这两条红；push 的两条见 19c，重派不空等见 19h）
cat > "$EN/zcode" <<'EZCOM'
#!/usr/bin/env bash
cd "$1" || exit 2
echo worker-change > committed.txt
git add committed.txt
git commit -qm worker-commit
echo remote-worker-report > "$3/stdout.txt"
EZCOM
chmod +x "$EN/zcode"; rm -f "$DRH/down"
mkdir -p _tmp/factory/dcut2; printf '# 任务\n资源：cpu=0.5 mem=1。\n' > _tmp/factory/dcut2/brief.md
( i=0; while [ ! -f "$DRH/fac/out/dcut2/stop.pids" ] && [ $i -lt 1000 ]; do sleep 0.01; i=$((i+1)); done; [ -f "$DRH/fac/out/dcut2/stop.pids" ] && touch "$DRH/down" ) & wp=$!
DRIVER_REMOTE_HOME="$DRH" PCLI_ZCODE=yes PATH="$PB:$PATH" FAC_DRIVER_POLL=0.1 FAC_HOST=fh bash "$F" run zcode dcut2 _tmp/wt-cut 60 审查 > "$T/o" 2>&1; a=$?
kill "$wp" 2>/dev/null || :
firstbad="$(cat "$T/o")"
rhead="$(git --git-dir="$DRH/fac/schedproj.git" rev-parse cutw 2>/dev/null)"
[ "$a" != 0 ] && has "$firstbad" '拉回失败' && has "$firstbad" '远程路径：fh:~/fac/work/dcut2' && has "$firstbad" '重连后一条命令拉回' && has "$firstbad" 'remote.sh pull' && has "$firstbad" 'FAC_RECOVER=1' && [ -d "$DRH/fac/work/dcut2" ] && find "$CF/leases" -maxdepth 1 -type f ! -name .lock 2>/dev/null | grep -q .; rc19b=$?
lf="$(python3 - "$H" <<'PYLF'
import sys
sys.path.insert(0,sys.argv[1]+"/scripts")
import placing
r=placing.find_lease("fh","schedproj","dcut2","zcode")
print(r["file"] if r else "")
PYLF
)"
python3 - "$H" "$lf" <<'PYHELDTEST'
import os,sys
sys.path.insert(0,sys.argv[1]+"/scripts")
import placing
path=sys.argv[2]
rows=placing.read_leases()
row=next((x for x in rows if x.get("file")==path),None)
assert row and row.get("held"), "拉回失败的占用没标保留"
placing.reap_leases([{"name":"fh","type":"host","conn":"fh"}], {})
assert os.path.exists(path), "标保留的占用被过期回收"
assert any(x.get("file")==path for x in placing.active_leases(placing.read_leases())), "标保留的占用不算在用"
PYHELDTEST
rc19hold=$?
# 19h. 同名活的占用标着保留时重派：属于这件活自己、又不会过期，排队等到超时也轮不到——当场退出 73、给出能照抄的恢复命令，不空等
#      （负向核对：fac run 不认这份保留占用，排队到 FAC_QUEUE_MAX（或 FAC_NO_QUEUE 退回本机），退出码不是 73、没有恢复命令，这条红）
t0=$(date +%s)
DRIVER_REMOTE_HOME="$DRH" PCLI_ZCODE=yes PATH="$PB:$PATH" FAC_DRIVER_POLL=0.1 FAC_HOST=fh FAC_QUEUE_MAX=2 FAC_QUEUE_POLL=0.2 "$H/scripts/compat/timeout" 60 bash "$F" run zcode dcut2 _tmp/wt-cut 60 审查 > "$T/reheld" 2>&1; h=$?
hel=$(( $(date +%s) - t0 )); hrep="$(cat "$T/reheld")"
[ "$h" = 73 ] && [ "$hel" -lt 20 ] && has "$hrep" '这件活上次没收干净，不排队、不重派' && has "$hrep" '先恢复再重派' && has "$hrep" 'FAC_RECOVER=1' && has "$hrep" 'remote.sh pull' && has "$hrep" "FAC_LEASE_FILE=$lf " && [ -e "$lf" ] && [ -d "$DRH/fac/work/dcut2" ]; rc19h=$?
[ "$rc19h" = 0 ] || { echo "--19h fac=$h 用时=${hel}s--"; cat "$T/reheld"; }
ok "同名活的占用标保留时重派：当场退出 73、给出恢复命令，不排队空等（${hel} 秒）" $rc19h
# 19c. 没拉回的远程提交还在时重派同名活：push 前先把它拉回本机再派；拉不回（本机分支和它分叉）就停下，远程提交不被盖掉
#      （负向核对：push 不先拉回，前半退出非 0，红；不查远程头照 -f 推，后半的裸仓库头被换掉，红）
rm -f "$DRH/down"
penv="FAC_PLACE_CONN=fh FAC_JOB=dcut2 FAC_ENGINE=zcode FAC_ROLE=审查 FAC_WORKTREE=$SP/_tmp/wt-cut FAC_BRIEF=$SP/_tmp/factory/dcut2/brief.run.md FAC_TMO=60 FAC_BASE=main FAC_PROJECT_ROOT=$SP FAC_PROJECT=schedproj DRIVER_REMOTE_HOME=$DRH"
oldhead="$(git -C _tmp/wt-cut rev-parse HEAD)"; git -C _tmp/wt-cut commit -q --allow-empty -m 本机分叉
env $penv FAC_OUT="$SP/_tmp/factory/dcut2/out-zcode" PATH="$PB:$PATH" bash "$H/scripts/drivers/remote.sh" push > "$T/repush" 2>&1; b=$?
rep="$(cat "$T/repush")"
[ "$b" != 0 ] && has "$rep" '重派保护' && has "$rep" "$rhead" && has "$rep" '不能快进' && has "$rep" '不能强推盖掉' && [ "$(git --git-dir="$DRH/fac/schedproj.git" rev-parse cutw 2>/dev/null)" = "$rhead" ] && ! git -C _tmp/wt-cut merge-base --is-ancestor "$rhead" HEAD 2>/dev/null; rc19c=$?
git -C _tmp/wt-cut update-ref HEAD "$oldhead"
env $penv FAC_OUT="$SP/_tmp/factory/dcut2/out-zcode" PATH="$PB:$PATH" bash "$H/scripts/drivers/remote.sh" push > "$T/repush2" 2>&1; c2=$?
[ "$c2" = 0 ] && has "$(cat "$T/repush2")" '已先拉回' && git -C _tmp/wt-cut merge-base --is-ancestor "$rhead" HEAD 2>/dev/null && [ "$(git --git-dir="$DRH/fac/schedproj.git" rev-parse cutw 2>/dev/null)" = "$rhead" ]; rc19c2=$?
[ "$rc19c2" = 0 ] || { echo "--19c2 push=$c2--"; cat "$T/repush2"; }
# 19c3. runner 干完推不上裸仓库（push.rc）时重派同名活：远程工作目录的头比裸仓库的新——push 先在远程推上分支，再拉回本机，接着派
#      （负向核对：拿掉“先在远程推上分支”那一步，远程头和裸仓库对不上，报重派保护退出 1，这条红）
rw0="$(git -C "$DRH/fac/work/dcut2" rev-parse HEAD)"; echo runner-unpushed > "$DRH/fac/work/dcut2/runner-unpushed.txt"
git -C "$DRH/fac/work/dcut2" add runner-unpushed.txt; git -C "$DRH/fac/work/dcut2" commit -qm runner-unpushed; rw1="$(git -C "$DRH/fac/work/dcut2" rev-parse HEAD)"
git --git-dir="$DRH/fac/schedproj.git" update-ref refs/heads/cutw "$rw0"   # 照 runner 没推上：裸仓库的头停在上一轮
env $penv FAC_OUT="$SP/_tmp/factory/dcut2/out-zcode" PATH="$PB:$PATH" bash "$H/scripts/drivers/remote.sh" push > "$T/repush3" 2>&1; c3=$?
[ "$c3" = 0 ] && has "$(cat "$T/repush3")" '已先拉回' && [ "$rw1" != "$rw0" ] && [ "$(git --git-dir="$DRH/fac/schedproj.git" rev-parse cutw 2>/dev/null)" = "$rw1" ] && git -C _tmp/wt-cut merge-base --is-ancestor "$rw1" HEAD 2>/dev/null; rc19c3=$?
[ "$rc19c3" = 0 ] || { echo "--19c3 push=$c3--"; cat "$T/repush3"; }
ok "runner 的提交没推上裸仓库时重派同名活：push 先在远程推上分支，再拉回本机分支，接着派" $rc19c3
FAC_PLACE_CONN=fh FAC_JOB=dcut2 FAC_ENGINE=zcode FAC_ROLE=审查 FAC_WORKTREE="$SP/_tmp/wt-cut" FAC_BRIEF="$SP/_tmp/factory/dcut2/brief.run.md" FAC_OUT="$SP/_tmp/factory/dcut2/out-zcode" FAC_TMO=60 FAC_BASE=main FAC_PROJECT_ROOT="$SP" FAC_PROJECT=schedproj FAC_NOTE_DIR="$SP/_tmp/wt-cut/_tmp/notes/dcut2-zcode" FAC_RECOVER=1 FAC_LEASE_FILE="$lf" DRIVER_REMOTE_HOME="$DRH" PATH="$PB:$PATH" bash "$H/scripts/drivers/remote.sh" pull > "$T/repull" 2>&1; c=$?
[ "$c" = 0 ] && git -C _tmp/wt-cut merge-base --is-ancestor "$rhead" HEAD 2>/dev/null && [ ! -d "$DRH/fac/work/dcut2" ] && [ ! -e "$lf" ]; rc19d=$?
[ "$rc19b" = 0 ] || { echo "--19b first fac=$a--"; cat "$T/o"; ls -la "$DRH/fac/work" "$CF/leases" 2>&1; }
[ "$rc19c" = 0 ] || { echo "--19c repush=$b--"; cat "$T/repush"; }
[ "$rc19d" = 0 ] || { echo "--19d repull=$c--"; cat "$T/repull"; }
ok "断主连接后拉回核对失败：退出非 0、保远程目录和占用，重连后一条命令拉回" $rc19b
ok "没拉回的远程提交还在、拉不回（本机分叉）：push 前停下报出提交号，远程提交不被盖掉" $rc19c
ok "没拉回的远程提交拉得回：push 前先拉回并进本机分支，再接着派" $rc19c2
ok "拉回失败留下的占用标保留：不被过期回收，仍算在用" $rc19hold
ok "重连后用给出的 remote.sh pull 命令能把远程提交拉回" $rc19d
cp "$T/zcode-normal" "$EN/zcode"; chmod +x "$EN/zcode"

# 19i. 拉回失败留下的保留占用，远端恢复后重派同名活：run 开头先自动再拉回一次（整段有总上限、带 WIP），核对过后删远程目录、释放占用，接着把活派完
#      （负向核对：fac run 见保留占用直接退 73、不自动拉回，这条红）
heldlease() { python3 - "$H" "${1:-}" <<'PYHL'
import sys,time
sys.path.insert(0,sys.argv[1]+"/scripts")
import placing
mode=sys.argv[2]
if mode=="make":   # 照 19b 留下的样子造一条保留占用（属主早不在了，只有 held 撑着）
    with placing.lease_lock(): placing.write_lease({"kind":"worker","cpu":0.5,"mem":1,"pid":999999999,"proc_start":"","ts":time.time(),"remote_pid":"","job":"drec","engine":"zcode","role":"审查","project":"schedproj","place":"fh","place_type":"host","conn":"fh","group":"","held":"拉回或清理失败，待恢复"})
    sys.exit(0)
rows=placing.own_held(placing.active_leases(placing.read_leases()),"schedproj","drec","zcode")
if mode=="release":
    for r in rows: placing.release_lease(r["file"])
    sys.exit(0)
sys.exit(0 if rows else 1)   # 不带参数：这件活还有没有保留着的占用
PYHL
}
remake_drec() { rm -rf "$DRH/fac/work/drec"; git clone -q "$DRH/fac/schedproj.git" "$DRH/fac/work/drec" -b cutw   # 远程工作目录里造一个本机没有的提交，推上裸仓库
  ( cd "$DRH/fac/work/drec" && echo "$1" > remote-only.txt && git add remote-only.txt && git -c user.name=t -c user.email=t@t commit -qm "$1" && git push -q origin HEAD:refs/heads/cutw ); git -C "$DRH/fac/work/drec" rev-parse HEAD; }
mkdir -p "$DRH/fac/out/drec/o" _tmp/factory/drec; printf '# 任务\n资源：cpu=0.5 mem=1。\n' > _tmp/factory/drec/brief.md
rsha="$(remake_drec remote-only)"; heldlease make >/dev/null
DRIVER_REMOTE_HOME="$DRH" PCLI_ZCODE=yes PATH="$PB:$PATH" FAC_DRIVER_POLL=0.1 FAC_HOST=fh FAC_QUEUE_MAX=2 FAC_QUEUE_POLL=0.2 "$H/scripts/compat/timeout" 90 bash "$F" run zcode drec _tmp/wt-cut 60 审查 > "$T/reauto" 2>&1; a=$?
[ "$a" = 0 ] && has "$(cat "$T/reauto")" '先自动再拉回一次' && has "$(cat "$T/reauto")" '自动再拉回成功' && has "$(cat _tmp/factory/drec/out-zcode/driver-recover.log 2>/dev/null)" '恢复完成' && git -C _tmp/wt-cut merge-base --is-ancestor "$rsha" HEAD 2>/dev/null && ! heldlease && [ ! -d "$DRH/fac/work/drec" ] && [ "$(grep -c '^场所：' _tmp/factory/drec/out-zcode/placement.txt)" = 1 ]; rc19i=$?
[ "$rc19i" = 0 ] || { echo "--19i fac=$a--"; cat "$T/reauto"; cat _tmp/factory/drec/out-zcode/driver-recover.log 2>&1; ls "$CF/leases" 2>&1; }
ok "拉回失败留下的保留占用，远端恢复后重派同名活：先自动再拉回，核对过后删远程目录、释放占用，接着派完" $rc19i
# 19j. 没钉场所时重派保护拦下 push（远程分支头不在本机分支里、拉不回）：远程的东西还在这处，释放占用、换处重派等于把它丢在那儿——
#      占用标保留、不冷却、不换处，照驱动的退出码非零退出（负向核对：退回“push 失败就释放、冷却、重选”，占用没了、场所换了，这条红）
lhead="$(git -C _tmp/wt-cut rev-parse HEAD)"; git -C _tmp/wt-cut commit -q --allow-empty -m 本机分叉-19j   # 本机和远程各走一步，远程头拉不回
rsha2="$(remake_drec remote-only-2)"
printf 'fh host fh\nf2 host f2\n' > "$CF/places"; rm -rf "$CF/probe" "$CF/leases/cooldowns"; busy_local
DRIVER_REMOTE_HOME="$DRH" PCLI_ZCODE=yes PATH="$PB:$PATH" FAC_DRIVER_POLL=0.1 FAC_QUEUE_MAX=3 FAC_QUEUE_POLL=0.2 "$H/scripts/compat/timeout" 60 bash "$F" run zcode drec _tmp/wt-cut 60 审查 > "$T/reprot" 2>&1; b=$?
free_local
[ "$b" != 0 ] && [ "$b" != 75 ] && has "$(cat "$T/reprot")" '重派保护' && has "$(cat "$T/reprot")" '不释放占用、不冷却、不换处' && ! has "$(cat "$T/reprot")" '重选' && [ "$(grep -c '^场所：' _tmp/factory/drec/out-zcode/placement.txt)" = 1 ] && heldlease && ! find "$CF/leases/cooldowns" -type f 2>/dev/null | grep -q . && [ "$(git --git-dir="$DRH/fac/schedproj.git" rev-parse cutw 2>/dev/null)" = "$rsha2" ]; rc19j=$?
[ "$rc19j" = 0 ] || { echo "--19j fac=$b--"; cat "$T/reprot"; cat _tmp/factory/drec/out-zcode/placement.txt 2>&1; ls "$CF/leases" "$CF/leases/cooldowns" 2>&1; }
ok "没钉场所时重派保护拦下 push：占用标保留、不冷却、不换处，照实非零退出，远程提交不被盖掉" $rc19j
heldlease release; git -C _tmp/wt-cut update-ref HEAD "$lhead"; rm -rf "$DRH/fac/work/drec" "$DRH/fac/out/drec"; printf 'fh host fh\n' > "$CF/places"; rm -rf "$CF/probe" "$CF/leases/cooldowns"

# 19e. 停本机 fac run：它正连着的远程活也走同一套收尾（负向核对：只退出不 destroy/pull，这条红）
cat > "$EN/zcode" <<'EZSTOPR'
#!/usr/bin/env bash
cd "$1" || exit 2
echo wip-stop > wip.txt
python3 -c "import os,time; os.setsid(); time.sleep(90)" >/dev/null 2>&1 &
sleep 90
EZSTOPR
chmod +x "$EN/zcode"
mkdir -p _tmp/factory/dstop; printf '# 任务
资源：cpu=0.5 mem=1。
' > _tmp/factory/dstop/brief.md
DRIVER_REMOTE_HOME="$DRH" PCLI_ZCODE=yes PATH="$PB:$PATH" FAC_DRIVER_POLL=0.1 FAC_HOST=fh bash "$F" run zcode dstop _tmp/wt-cut 60 审查 > "$T/o" 2>&1 & stopfac=$!
running="$PWD/_tmp/factory/running/dstop-zcode"; tokstop=""; i=0
while [ $i -lt 400 ]; do
  [ -f "$running" ] && [ -f "$DRH/fac/work/dstop/wip.txt" ] && { tokstop="$(cut -f7 "$running")"; break; }
  kill -0 "$stopfac" 2>/dev/null || break
  sleep 0.1; i=$((i+1))
done
[ -n "$tokstop" ] && kill "$stopfac" 2>/dev/null
wait "$stopfac"; a=$?
wipstop="$(cat _tmp/factory/dstop/out-zcode/fac-wip.sha 2>/dev/null)"
[ "$a" = 143 ] && [ -n "$wipstop" ] && git -C _tmp/wt-cut merge-base --is-ancestor "$wipstop" HEAD 2>/dev/null && grep -q 'wip.txt' _tmp/factory/dstop/out-zcode/fac-wip-status.txt && [ -s _tmp/factory/dstop/out-zcode/handover.md ] && token_gone "$tokstop" && [ ! -d "$DRH/fac/work/dstop" ] && ! find "$CF/leases" -maxdepth 1 -type f ! -name .lock 2>/dev/null | grep -q .; rc19e=$?
[ "$rc19e" = 0 ] || { echo "--19e stop=$a tok=$tokstop wip=$wipstop--"; cat "$T/o"; ls -la _tmp/factory/dstop/out-zcode "$DRH/fac/work" 2>&1; }
ok "停本机 fac run：连着的远程进程没了，WIP 和 handover 回本机，占用释放" $rc19e
cp "$T/zcode-normal" "$EN/zcode"; chmod +x "$EN/zcode"

# 19f. 拉回的 rsync 挂住不返回（真机：挂了 2 小时没有超时）：到点算拉回失败，fac 在时限内非零退出，远程目录还在、占用标保留
#      （负向核对：rsync 不套上限，fac 卡到外层 90 秒兜底被掐，退出码 124、用时也超，这条红）
printf 'fh host fh\n' > "$CF/places"; printf 'zcode * 自动\n' > "$CF/migrate"; rm -rf "$CF/probe" "$CF/leases"
mkdir -p _tmp/factory/dpull; printf '# 任务\n资源：cpu=0.5 mem=1。\n' > _tmp/factory/dpull/brief.md
t0=$(date +%s)
DRIVER_REMOTE_HOME="$DRH" PCLI_ZCODE=yes PATH="$PB:$PATH" FAC_DRIVER_POLL=0.1 FAC_HOST=fh FAC_XFER_TIMEOUT=2 RSYNC_HANG=/dpull/o/ "$H/scripts/compat/timeout" 90 bash "$F" run zcode dpull _tmp/wt-cut 60 审查 > "$T/o" 2>&1; a=$?
el=$(( $(date +%s) - t0 )); rep="$(cat "$T/o")"
[ "$a" != 0 ] && [ "$a" != 124 ] && [ "$el" -lt 60 ] && has "$rep" '拉回或清理失败' && has "$rep" '超时' && has "$rep" '没释放' && has "$rep" '重连后一条命令拉回' && [ -d "$DRH/fac/work/dpull" ] && find "$CF/leases" -maxdepth 1 -type f ! -name .lock 2>/dev/null | grep -q .; rc19f=$?
[ "$rc19f" = 0 ] || { echo "--19f fac=$a 用时=${el}s--"; cat "$T/o"; ls -la "$DRH/fac/work" "$CF/leases" 2>&1; }
ok "拉回的 rsync 挂住不返回：${el} 秒内按拉回失败非零退出，远程目录还在、占用没释放" $rc19f
rm -rf "$CF/leases"

# 19f2. 拉回中途连接断：断两次第三次拉成，这件活照常做完；一直断就按拉回失败，原始报错带出来
#      （负向核对：pullrs 改回一次 rsync -a，前半红；报错照旧扔掉，后半红）
rcut() { echo "$2" > "$T/cut"; mkdir -p "_tmp/factory/$1"; printf '# 任务\n资源：cpu=0.5 mem=1。\n' > "_tmp/factory/$1/brief.md"
  DRIVER_REMOTE_HOME="$DRH" PCLI_ZCODE=yes PATH="$PB:$PATH" FAC_DRIVER_POLL=0.1 FAC_HOST=fh RSYNC_CUT="/$1/o/=$T/cut" "$H/scripts/compat/timeout" 90 bash "$F" run zcode "$1" _tmp/wt-cut 60 调研 > "$T/o" 2>&1; }   # 用调研：审查会占这条分支的审查轮数，后面的用例就被复审闸拦了
rcut dcutz 2; a=$?; n1="$(cat "$T/cut")"; rm -rf "$CF/leases"
rcut dcutx 99; b=$?; rep="$(cat "$T/o")"
[ "$a" = 0 ] && [ "$n1" = 0 ] && [ "$b" = 73 ] && [ "$(cat "$T/cut")" -le 96 ] && has "$rep" 'connection unexpectedly closed' && [ -d "$DRH/fac/work/dcutx" ]; rc19f2=$?
[ "$rc19f2" = 0 ] || { echo "--19f2 a=$a n1=$n1 b=$b--"; tail -20 "$T/o"; }
ok "拉回中途连接断：重试拉成；一直断按拉回失败，带原始报错，远程目录还在" $rc19f2
rm -rf "$CF/leases"

# 19g. 复用主连接失效：-O check 照样报活，每条 ssh 都卡在死连接上（真机出过）：动作开头用带超时的真命令验活，不活就 -O exit 重建，照常做完
#      （负向核对：验活拿掉或改成 -O check，push 的第一条 ssh 就卡死，外层 60 秒兜底把它掐掉，退出 124，这条红）
: > "$SSH_ARGS_LOG"; touch "$DRH/muxdead"; t0=$(date +%s)
FAC_PLACE_CONNECT="$XF/fakebox/connect" FAC_PLACE_CONN=sess-1 FAC_HOST=fh FAC_JOB=dmx FAC_ENGINE=zcode FAC_ROLE=审查 FAC_WORKTREE="$SP/_tmp/wt-cut" FAC_BRIEF="$SP/_tmp/factory/dcut2/brief.run.md" FAC_OUT="$SP/_tmp/factory/dmx" FAC_TMO=60 FAC_BASE=main FAC_PROJECT_ROOT="$SP" FAC_PROJECT=schedproj FAC_ALIVE_TIMEOUT=1 DRIVER_REMOTE_HOME="$DRH" PATH="$PB:$PATH" "$H/scripts/compat/timeout" 60 bash "$H/scripts/drivers/remote.sh" push > "$T/o" 2>&1; a=$?
el=$(( $(date +%s) - t0 )); rm -f "$DRH/muxdead"
[ "$a" = 0 ] && [ "$el" -lt 40 ] && grep -q -- '-O exit fakehost' "$SSH_ARGS_LOG"; rc19g=$?
[ "$rc19g" = 0 ] || { echo "--19g push=$a 用时=${el}s--"; cat "$T/o"; grep -c . "$SSH_ARGS_LOG"; grep -- '-O exit' "$SSH_ARGS_LOG" | head -2; }
ok "复用主连接失效：带超时的真命令验出不来就 -O exit 重建，push 照常做完（${el} 秒）" $rc19g

# 19k. 事故重演：拉回的 rsync 超时后退 73、远程目录和保留占用都在（19f 已核）。照打出来的恢复命令原样执行：提交和没进提交的改动都要回本机，核对过了目录才删、占用才释放
#      （负向核对：恢复命令不带 FAC_SAVE_WIP，或照抄执行的 pull 不核远程工作目录——没进提交的 left.txt 随目录一起没了，却打“恢复完成”，这条红）
cat > "$EN/zcode" <<'EZK'
#!/usr/bin/env bash
cd "$1" || exit 2
for i in 1 2 3; do echo "c$i" > "c$i.txt"; git add "c$i.txt"; git commit -qm "c$i"; done
echo uncommitted > left.txt
echo done > "$3/stdout.txt"
EZK
chmod +x "$EN/zcode"; printf 'fh host fh\n' > "$CF/places"; printf 'zcode * 自动\n' > "$CF/migrate"; rm -rf "$CF/probe" "$CF/leases"
mkdir -p _tmp/factory/drk; printf '# 任务\n资源：cpu=0.5 mem=1。\n' > _tmp/factory/drk/brief.md
DRIVER_REMOTE_HOME="$DRH" PCLI_ZCODE=yes PATH="$PB:$PATH" FAC_DRIVER_POLL=0.1 FAC_HOST=fh FAC_XFER_TIMEOUT=2 RSYNC_HANG=/drk/o/ "$H/scripts/compat/timeout" 90 bash "$F" run zcode drk _tmp/wt-cut 60 审查 > "$T/o" 2>&1; a=$?
lfk="$(python3 - "$H" <<'PYLFK'
import sys
sys.path.insert(0,sys.argv[1]+"/scripts")
import placing
r=placing.find_lease("fh","schedproj","drk","zcode")
print(r["file"] if r else "")
PYLFK
)"
c3="$(git -C "$DRH/fac/work/drk" rev-parse HEAD 2>/dev/null)"
rcmd="$(grep '^  FAC_.*remote\.sh pull$' "$T/o" | tail -1)"
[ "$a" != 0 ] && [ "$a" != 124 ] && [ -d "$DRH/fac/work/drk" ] && [ -n "$lfk" ] && [ -n "$c3" ] && [ -n "$rcmd" ] && has "$rcmd" 'FAC_RECOVER=1' && has "$rcmd" 'FAC_SAVE_WIP=1' && has "$rcmd" "FAC_LEASE_FILE=$lfk"; rc19k1=$?
DRIVER_REMOTE_HOME="$DRH" PATH="$PB:$PATH" bash -c "$rcmd" > "$T/rk" 2>&1; r=$?
wipk="$(cat _tmp/factory/drk/out-zcode/fac-wip.sha 2>/dev/null)"
[ "$r" = 0 ] && has "$(cat "$T/rk")" '恢复完成' && [ -n "$wipk" ] && git -C _tmp/wt-cut merge-base --is-ancestor "$c3" HEAD 2>/dev/null && git -C _tmp/wt-cut merge-base --is-ancestor "$wipk" HEAD 2>/dev/null && [ "$(git -C _tmp/wt-cut show "HEAD:left.txt" 2>/dev/null)" = uncommitted ] && [ ! -d "$DRH/fac/work/drk" ] && [ ! -e "$lfk" ]; rc19k2=$?
[ "$rc19k2" = 0 ] || { echo "--19k fac=$a recover=$r c3=$c3 wip=$wipk--"; cat "$T/o" | tail -8; cat "$T/rk"; ls "$CF/leases" 2>&1; }
ok "拉回超时留下的保留占用：打的恢复命令带 FAC_RECOVER=1、FAC_SAVE_WIP=1 和登记文件；远程目录还在" $rc19k1
ok "照恢复命令原样执行：3 个提交和没进提交的改动都回本机，核对过了才删远程目录、释放占用" $rc19k2

# 19l. runner 干完推不上裸仓库、留下 push.rc=128（不制造卡顿）：以前 pull 只看裸仓库的分支头，fac run 照样退 0、删远程工作目录、释放占用，提交直接丢。
#      现在“能不能丢”只问 settle：push.rc 不是 0 就判不能丢——非零退出、远程目录还在、占用标保留、打恢复命令；照恢复命令执行（带 WIP 的那一轮重推）提交才回本机
#      （负向核对：settle 不看 push.rc，fac run 退 0、远程目录没了、占用释放了，前半红；恢复命令不重推，后半红）
cat > "$EN/zcode" <<'EZL'
#!/usr/bin/env bash
cd "$1" || exit 2
for i in 1 2 3; do echo "u$i" > "u$i.txt"; git add "u$i.txt"; git commit -qm "u$i"; done
echo 128 > "$(dirname "$3")/push.rc"
echo done > "$3/stdout.txt"
EZL
chmod +x "$EN/zcode"; rm -rf "$CF/probe" "$CF/leases"
mkdir -p _tmp/factory/drl; printf '# 任务\n资源：cpu=0.5 mem=1。\n' > _tmp/factory/drl/brief.md
DRIVER_REMOTE_HOME="$DRH" PCLI_ZCODE=yes PATH="$PB:$PATH" FAC_DRIVER_POLL=0.1 FAC_HOST=fh "$H/scripts/compat/timeout" 90 bash "$F" run zcode drl _tmp/wt-cut 60 审查 > "$T/o" 2>&1; a=$?
lfl="$(python3 - "$H" <<'PYLFL'
import sys
sys.path.insert(0,sys.argv[1]+"/scripts")
import placing
rows=[x for x in placing.read_leases() if x.get("job")=="drl" and x.get("held")]
print(rows[0]["file"] if rows else "")
PYLFL
)"
u3="$(git -C "$DRH/fac/work/drl" rev-parse HEAD 2>/dev/null)"
rcmd="$(grep '^  FAC_.*remote\.sh pull$' "$T/o" | tail -1)"
[ "$a" != 0 ] && [ "$a" != 124 ] && [ -d "$DRH/fac/work/drl" ] && [ -n "$lfl" ] && [ -n "$u3" ] && [ -n "$rcmd" ] && has "$rcmd" 'FAC_SAVE_WIP=1' && has "$(cat "$T/o")" 'push.rc=128' && has "$(cat "$T/o")" '重连后一条命令拉回' && ! git -C _tmp/wt-cut merge-base --is-ancestor "$u3" HEAD 2>/dev/null; rc19l1=$?
DRIVER_REMOTE_HOME="$DRH" PATH="$PB:$PATH" bash -c "$rcmd" > "$T/rl" 2>&1; r=$?
[ "$r" = 0 ] && has "$(cat "$T/rl")" '恢复完成' && git -C _tmp/wt-cut merge-base --is-ancestor "$u3" HEAD 2>/dev/null && [ ! -d "$DRH/fac/work/drl" ] && [ ! -e "$lfl" ]; rc19l2=$?
[ "$rc19l1" = 0 ] && [ "$rc19l2" = 0 ] || { echo "--19l fac=$a recover=$r u3=$u3--"; cat "$T/o" | tail -8; cat "$T/rl"; ls "$CF/leases" 2>&1; }
ok "runner 留下 push.rc=128：fac run 非零退出，远程目录还在、占用标保留、打恢复命令，提交没丢" $rc19l1
ok "照恢复命令执行：这一轮重推，3 个提交回本机，核对过了才删远程目录、释放占用" $rc19l2
# 19o. 正常收尾（这一轮没有 FAC_SAVE_WIP）时远程工作目录里还留着没进提交的改动：settle 的第②样照样管——先收成 WIP 拉回本机，核过了才删远程目录
#      （负向核对：settle 只在带 FAC_SAVE_WIP 时才看没进提交的东西，forgotten.txt 随目录一起没了、fac run 还退 0，这条红）
cat > "$EN/zcode" <<'EZO'
#!/usr/bin/env bash
cd "$1" || exit 2
echo normal > committed.txt; git add committed.txt; git commit -qm normal-commit
echo left-behind > forgotten.txt
echo done > "$3/stdout.txt"
EZO
chmod +x "$EN/zcode"; rm -rf "$CF/probe" "$CF/leases"
mkdir -p _tmp/factory/dro; printf '# 任务\n资源：cpu=0.5 mem=1。\n' > _tmp/factory/dro/brief.md
DRIVER_REMOTE_HOME="$DRH" PCLI_ZCODE=yes PATH="$PB:$PATH" FAC_DRIVER_POLL=0.1 FAC_HOST=fh "$H/scripts/compat/timeout" 90 bash "$F" run zcode dro _tmp/wt-cut 60 审查 > "$T/o" 2>&1; a=$?
[ "$a" = 0 ] && [ "$(git -C _tmp/wt-cut show HEAD:forgotten.txt 2>/dev/null)" = left-behind ] && has "$(git -C _tmp/wt-cut log -1 --format=%s)" '替工人保存' && [ ! -d "$DRH/fac/work/dro" ] && ! find "$CF/leases" -maxdepth 1 -type f ! -name .lock 2>/dev/null | grep -q .; rc19o=$?
[ "$rc19o" = 0 ] || { echo "--19o fac=$a--"; tail -6 "$T/o"; }
ok "正常收尾时远程还有没进提交的改动：也先收成 WIP 拉回本机，核过了才删远程目录、释放占用" $rc19o
cp "$T/zcode-normal" "$EN/zcode"; chmod +x "$EN/zcode"; rm -rf "$CF/leases"

# 19m. 超时变量不听话的写法：0（timeout 当成不限时）、-1 和 abc（timeout 退 125，以前还误报成“重派保护”）一律报错退出，写明哪个变量、合法范围；
#      坏值不传给 timeout（一次 ssh 都没发），fac run 也不带着它去派（负向核对：拿掉 remote.sh 的 tmo_var，FAC_XFER_TIMEOUT=0 照旧派出去、-1 和 abc 报重派保护，前三条红；
#      拿掉 fac run 开头的校验，最后一条红）
rm -f "$DRH/down"; nssh0="$(wc -l < "$SSH_LOG")"
out="$(env $penv FAC_XFER_TIMEOUT=0 FAC_OUT="$SP/_tmp/factory/dmx" PATH="$PB:$PATH" bash "$H/scripts/drivers/remote.sh" push 2>&1)"; r=$?
[ "$r" = 2 ] && has "$out" 'FAC_XFER_TIMEOUT=0' && has "$out" '1 到 86400' && ! has "$out" '重派保护'; a=$?
out="$(env $penv FAC_XFER_TIMEOUT=-1 FAC_OUT="$SP/_tmp/factory/dmx" PATH="$PB:$PATH" bash "$H/scripts/drivers/remote.sh" push 2>&1)"; r=$?
[ "$r" = 2 ] && has "$out" 'FAC_XFER_TIMEOUT=-1' && has "$out" '1 到 86400' && ! has "$out" '重派保护'; b=$?
out="$(env $penv FAC_XFER_TIMEOUT=abc FAC_OUT="$SP/_tmp/factory/dmx" PATH="$PB:$PATH" bash "$H/scripts/drivers/remote.sh" push 2>&1)"; r=$?
[ "$r" = 2 ] && has "$out" 'FAC_XFER_TIMEOUT=abc' && has "$out" '1 到 86400' && ! has "$out" '重派保护'; c=$?
d=0; for v in FAC_SSH_TIMEOUT FAC_ALIVE_TIMEOUT FAC_CONNECT_TIMEOUT; do out="$(env $penv "$v=0" FAC_OUT="$SP/_tmp/factory/dmx" PATH="$PB:$PATH" bash "$H/scripts/drivers/remote.sh" capabilities 2>&1)"; [ "$?" = 2 ] && has "$out" "$v=0" && has "$out" '1 到 86400' || d=1; done
[ "$(wc -l < "$SSH_LOG")" = "$nssh0" ] || d=1
e=0; for bv in 0 -1 abc; do out="$(DRIVER_REMOTE_HOME="$DRH" PCLI_ZCODE=yes PATH="$PB:$PATH" FAC_HOST=fh FAC_PULL_TIMEOUT=$bv bash "$F" run zcode drk _tmp/wt-cut 60 审查 2>&1)"; [ "$?" = 2 ] && has "$out" "FAC_PULL_TIMEOUT=$bv" && has "$out" '1 到 86400' || e=1; done
[ "$(wc -l < "$SSH_LOG")" = "$nssh0" ] || e=1
[ "$a" = 0 ] || { echo "--19m 0: rc=$r $out--"; }
[ "$a" = 0 ] && [ "$b" = 0 ] && [ "$c" = 0 ] && [ "$d" = 0 ] && [ "$e" = 0 ] || { echo "--19m abc: rc=$r d=$d e=$e $out--"; }
ok "超时变量写 0：报错退出，写明哪个变量、合法范围（四个驱动变量都查），不当不限时、不传给 timeout" $(( a + d ))
ok "超时变量写 -1：报错退出，不传给 timeout（退 125），不误报重派保护" $b
ok "超时变量写 abc：报错退出，不传给 timeout，不误报重派保护；fac run 的 FAC_PULL_TIMEOUT 三种坏值同样当场报错、不去派" $(( c + e ))

# 19n. fac health 列出保留着的占用：哪件活、哪处、多久了、恢复命令（和 fac run 打的是同一个出处）；释放后不再列，退出码不变
#      （负向核对：health 不列保留占用，前两条红）
bash "$F" health > "$T/h0" 2>&1; h0=$?
python3 - "$H" <<'PYHL2'
import sys,time
sys.path.insert(0,sys.argv[1]+"/scripts")
import placing
base={"kind":"worker","cpu":0.5,"mem":1,"pid":999999999,"proc_start":"","ts":time.time()-2400,"remote_pid":"","engine":"zcode","role":"审查","project":"schedproj","place":"fh","place_type":"host","conn":"fh","group":"","held":"拉回或清理失败，待恢复","held_ts":int(time.time())-1800}
with placing.lease_lock():
    placing.write_lease(dict(base,job="dhl",wt="/nowhere/wt-dhl",tmo="60"))
    placing.write_lease(dict(base,job="dhl2"))
PYHL2
bash "$F" health > "$T/h1" 2>&1; h1=$?; hh="$(cat "$T/h1")"
[ "$h1" = "$h0" ] && has "$hh" '保留的占用：dhl（zcode，审查）在 fh，保留了 30 分钟：拉回或清理失败，待恢复' && has "$hh" 'FAC_WORKTREE=/nowhere/wt-dhl FAC_BRIEF=' && has "$hh" 'FAC_TMO=60 FAC_BASE=' && has "$hh" 'FAC_RECOVER=1 FAC_SAVE_WIP=1 FAC_LEASE_FILE=' && has "$hh" 'remote.sh pull' && has "$hh" 'release --path'; a=$?
[ "$h1" = "$h0" ] && has "$hh" '保留的占用：dhl2（zcode，审查）在 fh，保留了 30 分钟' && has "$hh" '没有现成的拉回命令' && [ "$(printf '%s\n' "$hh" | grep -c '^保留的占用：')" = 2 ]; b=$?
python3 - "$H" <<'PYHL3'
import sys
sys.path.insert(0,sys.argv[1]+"/scripts")
import placing
for x in placing.read_leases():
    if x.get("job") in ("dhl","dhl2"): placing.release_lease(x["file"])
PYHL3
bash "$F" health > "$T/h2" 2>&1; h2=$?; ! has "$(cat "$T/h2")" '保留的占用' && [ "$h2" = "$h0" ]; c=$?
[ "$a" = 0 ] && [ "$b" = 0 ] || { echo "--19n health rc=${h0}/${h1}--"; grep -A3 '保留的占用' "$T/h1"; }
ok "fac health 列出保留占用：哪件活、哪处、多久了、恢复命令（带 WIP、带登记文件），退出码不变" $a
ok "登记里没记工作树的保留占用：说清没有现成命令，给出释放办法；释放后不再列" $(( b + c ))

# 18b. “需要”只认行首：正文转述不硬过滤；行首才硬（负向核对：改回全文 re.search，前半红）
python3 - "$H" <<'PYUNIT'
import sys,tempfile,os
sys.path.insert(0,sys.argv[1]+"/scripts")
import placing
fd,name=tempfile.mkstemp(); os.close(fd)
open(name,"w").write("前文提到需要：node 只是转述。\n资源：cpu=1 mem=1。\n")
assert placing.brief_needs(name)[2]==[]
open(name,"w").write("资源：cpu=1 mem=1。\n需要：node docker\n")
assert placing.brief_needs(name)[2]==["node","docker"]
os.unlink(name)
PYUNIT
ok "需要行只认行首，正文转述不误当工具要求" $?

# 16d. 只带 connect 的插件场所由仓库的 remote.sh 驱动：connect 打的 ssh 选项，remote.sh 的 ssh、rsync（RSYNC_RSH）、git（GIT_SSH_COMMAND）都用上了
#      （假 ssh、假 rsync 记参数；负向核对：remote.sh 不理 connect，哪一处都看不到那串选项，红）
printf 'rh host fh\nfb fakebox sess-1\n' > "$CF/places"; printf 'zcode * 自动\n' > "$CF/migrate"; printf 'fake-as-machine=yes\n' > "$CF/policy"; rm -f "$CF/ext/remote.sh"; rm -rf "$CF/probe" "$CF/leases"
git worktree add -q _tmp/wt-pl -b plw 2>/dev/null || git worktree add -q _tmp/wt-pl
mkdir -p _tmp/factory/pd; printf '# 任务\n资源：cpu=0.5 mem=1。\n' > _tmp/factory/pd/brief.md
: > "$SSH_ARGS_LOG"; : > "$T/rsyncrsh"; export RSYNC_RSH_LOG="$T/rsyncrsh"
c0=$(wc -l < _tmp/factory/cost.jsonl 2>/dev/null || echo 0); c0=${c0//[[:space:]]/}
DRIVER_REMOTE_HOME="$DRH" PCLI_ZCODE=yes PATH="$PB:$PATH" FAC_DRIVER_POLL=0.1 FAC_HOST=fb bash "$F" run zcode pd _tmp/wt-pl 60 审查 > "$T/o" 2>&1; a=$?
c1=$(wc -l < _tmp/factory/cost.jsonl 2>/dev/null || echo 0); c1=${c1//[[:space:]]/}
OPT="-o ControlPath=$T/fake-sess-1 -o ControlMaster=no"
[ "$a" = 0 ] && grep -q 报告 _tmp/factory/pd/out-zcode/stdout.txt && [ "$(cat _tmp/factory/pd/out-zcode/rc 2>/dev/null)" = 0 ]; s1=$?
[ $((c1-c0)) = 1 ] && tail -1 _tmp/factory/cost.jsonl | grep -q '"host":"fakebox:fb"' && ! find "$CF/leases" -maxdepth 1 -type f ! -name .lock | grep -q .; s2=$?
[ -s "$SSH_ARGS_LOG" ] && ! grep -vF -- "$OPT" "$SSH_ARGS_LOG" | grep -q . && ! grep -v ' fakehost ' "$SSH_ARGS_LOG" | grep -q . && grep -F -- "$OPT" "$SSH_ARGS_LOG" | grep -q 'git-receive-pack' && grep -F -- "$OPT" "$SSH_ARGS_LOG" | grep -q 'git-upload-pack' && grep -F -- "$OPT" "$SSH_ARGS_LOG" | grep -q 'base64'; s3=$?   # 每次调 ssh 都带这串选项、都连它给的主机名；git 推和取、驱动的 rsh 都在其中（git 自己还会加 -o SendEnv）
[ -s "$T/rsyncrsh" ] && ! grep -vF -- "$OPT" "$T/rsyncrsh" | grep -q . && ! grep -- ' -n ' "$T/rsyncrsh"; s4=$?
b=$([ "${s1}${s2}${s3}${s4}" = 0000 ]; echo $?)
[ "$a" = 0 ] && [ "$b" = 0 ]; rc16d=$?; [ $rc16d = 0 ] || { echo "--16d fac=$a 跑完=$s1 记账=$s2 ssh=$s3 rsync=$s4"; head -12 "$T/o"; tail -1 _tmp/factory/cost.jsonl | cut -c1-160; ls "$CF/leases"; echo "ssh 参数共 $(wc -l < "$SSH_ARGS_LOG" | tr -d ' ') 行，不带 connect 选项的："; grep -vnF -- "$OPT" "$SSH_ARGS_LOG" | cut -c1-200; echo "rsync："; head -3 "$T/rsyncrsh"; }
ok "只带 connect 的插件场所走仓库的 remote.sh：ssh、rsync、git 都用 connect 打的 ssh 选项；主体写 rc/cost（host 记 <类型>:<名>）并释放租约" $rc16d

# 16e. 插件自带 driver：fac run 直接调它的七个动作，不走 remote.sh（一次 ssh、rsync 都不发）；主体照样写 rc/cost
#      （负向核对：有 driver 还走 remote.sh，ssh 参数日志会多出几行，红）
printf 'rh host fh\nfb fakesess sess-1\n' > "$CF/places"; printf 'zcode * 自动\ndevin * 自动\n' > "$CF/migrate"; printf 'code-to-fake-cloud=yes\nfake-as-machine=yes\n' > "$CF/policy"; rm -rf "$CF/probe" "$CF/leases"
mkdir -p _tmp/factory/pe; printf '# 任务\n资源：cpu=0.5 mem=1。\n' > _tmp/factory/pe/brief.md
: > "$SSH_ARGS_LOG"; : > "$T/rsyncrsh"; : > "$T/drvlog"; export FAKE_DRV_LOG="$T/drvlog"
c0=$(wc -l < _tmp/factory/cost.jsonl 2>/dev/null || echo 0); c0=${c0//[[:space:]]/}
PATH="$PB:$PATH" FAC_DRIVER_POLL=0.1 FAC_HOST=fb bash "$F" run devin pe _tmp/wt-pl 60 审查 > "$T/o" 2>&1; a=$?
c1=$(wc -l < _tmp/factory/cost.jsonl 2>/dev/null || echo 0); c1=${c1//[[:space:]]/}
[ "$a" = 0 ] && grep -q fakesess _tmp/factory/pe/out-devin/stdout.txt && [ "$(cat _tmp/factory/pe/out-devin/rc 2>/dev/null)" = 0 ] && [ $((c1-c0)) = 1 ] && tail -1 _tmp/factory/cost.jsonl | grep -q '"host":"fakesess:fb"' && ! find "$CF/leases" -maxdepth 1 -type f ! -name .lock | grep -q . && [ "$(grep -v '^probe ' "$T/drvlog" | sed 's/ conn=.*//' | tr '\n' ' ')" = 'push prepare start poll poll capabilities pull destroy ' ] && ! grep -q . "$SSH_ARGS_LOG" && ! grep -q . "$T/rsyncrsh"; b=$?
[ "$a" = 0 ] && [ "$b" = 0 ]; rc16e=$?; [ $rc16e = 0 ] || { echo "--16e fac=$a"; head -20 "$T/o"; cat "$T/drvlog"; }
ok "插件自带 driver：fac run 直接调它的七个动作，不走 remote.sh；主体写 rc/cost（host 记 <类型>:<名>）并释放租约" $rc16e
rm -rf "$CF/ext/places/fakesess"; printf 'rh host fh\n' > "$CF/places"

# 16f. 心跳卡住判据：三项进展都不变到阈值就写 stall.log 和台账；任一项变了不报
#     （负向核对：不解析 hb 第一条红；不看进展只要有 hb 就报，第二条红）
mkdir -p "$XF/fakestall"
printf 'order.worker=0\norder.light=0\npolicy=stall-ok\nrepo=stall-ok\naccount_cap=no\n' > "$XF/fakestall/meta"
cat > "$XF/fakestall/driver" <<'ESTALL'
#!/usr/bin/env bash
case "${1:-}" in
probe) echo "FACPROBE1 type=fakestall os=linux arch=x86_64 cpu=4 memtot=16 memfree=16 loadfree=4 steal=0 yieldfree=ok net=ok cli.devin=yes";;
capabilities) echo destroy-split;;
poll) n=$(cat "${FAC_OUT:?}/fake-n" 2>/dev/null || echo 0); n=$((n+1)); echo "$n" > "$FAC_OUT/fake-n"
  case "$n" in
  1) echo "hb 100 1 10 abc"; echo running;;
  2) echo "hb 160 ${HBCHG:-1} 10 abc"; echo running;;
  *) echo "done rc=0";;
  esac;;
pull) echo fakestall-report > "${FAC_OUT:?}/stdout.txt";;
destroy) exit 0;;
esac
exit 0
ESTALL
chmod +x "$XF/fakestall/driver"
printf 'fs fakestall sess\n' > "$CF/places"; printf 'devin * 自动\n' > "$CF/migrate"; printf 'stall-ok=yes\n' > "$CF/policy"; rm -rf "$CF/probe" "$CF/leases"
for j in st1 st2; do mkdir -p "_tmp/factory/$j"; printf '# 任务\n资源：cpu=0.1 mem=0.1。\n' > "_tmp/factory/$j/brief.md"; done
PATH="$PB:$PATH" FAC_DRIVER_POLL=0.1 FAC_STALL_MIN=0 FAC_HOST=fs bash "$F" run devin st1 _tmp/wt-pl 60 审查 > "$T/o" 2>&1; a=$?
[ "$a" = 0 ] && grep -q '卡住：st1@fs' "$T/o" && grep -q '卡住：st1@fs' _tmp/factory/st1/out-devin/stall.log && grep '"job":"st1"' _tmp/factory/tally.jsonl | grep -q stall_min; rcst1=$?
HBCHG=2 PATH="$PB:$PATH" FAC_DRIVER_POLL=0.1 FAC_STALL_MIN=0 FAC_HOST=fs bash "$F" run devin st2 _tmp/wt-pl 60 审查 > "$T/o" 2>&1; a=$?
[ "$a" = 0 ] && ! grep -q '卡住：st2' "$T/o" && [ ! -e _tmp/factory/st2/out-devin/stall.log ] && [ -z "$(grep '"job":"st2"' _tmp/factory/tally.jsonl 2>/dev/null | grep stall_min)" ]; rcst2=$?
[ "$rcst1" = 0 ] || { echo '--stall positive--'; cat "$T/o"; ls _tmp/factory/st1/out-devin; }
ok "心跳在追加但改动数、输出大小、HEAD 都不变到阈值：报卡住并记 stall.log、台账" $rcst1
ok "心跳三项里有进展：不报卡住" $rcst2

# 16g. poll 报 done rc=75 且带“没派出去”：没钉场所就冷却并换处重派一次；钉了 FAC_HOST 就不重选
#     （负向核对：不冷却重派第一条红；钉了 FAC_HOST 也重选第二条红；排队超时那条已有冷却断言）
mkdir -p "$XF/fake75"
printf 'order.worker=0\norder.light=0\npolicy=nd-ok\nrepo=nd-ok\naccount_cap=no\n' > "$XF/fake75/meta"
cat > "$XF/fake75/driver" <<'END75'
#!/usr/bin/env bash
case "${1:-}" in
probe) echo "FACPROBE1 type=fake75 os=linux arch=x86_64 cpu=4 memtot=16 memfree=16 loadfree=4 steal=0 yieldfree=ok net=ok cli.devin=yes";;
capabilities) echo destroy-split;;
poll) n=$(cat "${NDSTATE:?}" 2>/dev/null || echo 0); n=$((n+1)); echo "$n" > "$NDSTATE"
  if [ "$n" = 1 ]; then echo '没派出去：会话一字未回'; echo 'done rc=75'; else echo 'done rc=0'; fi;;
pull) echo fake75-report > "${FAC_OUT:?}/stdout.txt";;
destroy) exit 0;;
esac
exit 0
END75
chmod +x "$XF/fake75/driver"
printf 'fa fake75 one\nfb fake75 two\n' > "$CF/places"; printf 'devin * 自动\n' > "$CF/migrate"; printf 'nd-ok=yes\n' > "$CF/policy"; rm -rf "$CF/probe" "$CF/leases"
mkdir -p _tmp/factory/nd1 _tmp/factory/nd2; printf '# 任务\n资源：cpu=0.1 mem=0.1。\n' > _tmp/factory/nd1/brief.md; cp _tmp/factory/nd1/brief.md _tmp/factory/nd2/
# 本机先占满：这件是轻活，本机空着时名次最前，会落到本机去跑真工人的启动脚本（机器上没装 devin 就退出 127，装了就真跑起来了）
busy_local
echo 0 > "$T/ndstate"
NDSTATE="$T/ndstate" PATH="$PB:$PATH" FAC_DRIVER_POLL=0.1 bash "$F" run devin nd1 _tmp/wt-pl 60 审查 > "$T/o" 2>&1; a=$?
[ "$a" = 0 ] && grep -q 'poll 没派出去（rc=75）' "$T/o" && grep -q '换处重派一次' "$T/o" && grep -qx '场所：fb（fake75）' _tmp/factory/nd1/out-devin/placement.txt && [ -f "$CF/leases/cooldowns/fa__schedproj" ] && grep -q fake75-report _tmp/factory/nd1/out-devin/stdout.txt; rcnd1=$?
rm -rf "$CF/leases/cooldowns"; echo 0 > "$T/ndstate"
NDSTATE="$T/ndstate" PATH="$PB:$PATH" FAC_DRIVER_POLL=0.1 FAC_HOST=fa bash "$F" run devin nd2 _tmp/wt-pl 60 审查 > "$T/o2" 2>&1; a=$?
free_local
[ "$a" = 75 ] && grep -q 'FAC_HOST 限定了 fa' "$T/o2" && grep -q '不冷却、不重选' "$T/o2" && [ ! -e "$CF/leases/cooldowns/fa__schedproj" ] && [ "$(cat "$T/ndstate")" = 1 ]; rcnd2=$?
[ "$rcnd2" = 0 ] || { echo '--nd pin--'; cat "$T/o2"; cat _tmp/factory/nd2/out-devin/placement.txt 2>&1; }
[ "$rcnd1" = 0 ] || { echo '--nd unpin--'; cat "$T/o"; cat _tmp/factory/nd1/out-devin/placement.txt 2>&1; ls "$CF/leases/cooldowns" 2>&1; }
ok "poll 报没派出去且没钉场所：冷却这处、换处重派一次并成功" $rcnd1
ok "poll 报没派出去但钉了 FAC_HOST：不冷却不重选，退出 75 报清楚" $rcnd2
rm -rf "$XF/fakestall" "$XF/fake75"; printf 'rh host fh\n' > "$CF/places"

# 18. 真机第三轮场景：远程有 zcode 没 node、项目有 package.json；本机被登记占满，审查活照样上没 node 的远程，plan 写出容量/在用/预留各项。
#     （负向核对：猜的工具升回硬过滤，前半红；明细不写，grep 容量/登记预留 红）
echo '{"name":"x"}' > package.json
printf 'rhost host fh\n' > "$CF/places"; rm -f "$CF/hosts"
printf 'zcode * 自动\n' > "$CF/migrate"; : > "$CF/policy"
printf 'rc=0\n' > "$CF/ext/remote.sh"; rm -rf "$CF/probe" "$CF/leases"
python3 - "$H" "$$" <<'PY'
import sys,time
sys.path.insert(0,sys.argv[1]+"/scripts")
import placing
pid=int(sys.argv[2])
row={"kind":"worker","cpu":99,"mem":1,"pid":pid,"proc_start":placing.process_start(pid),"ts":time.time(),"remote_pid":"","job":"busy","engine":"zcode","role":"作者","project":"schedproj","place":"本机","place_type":"local","conn":"","group":""}
with placing.lease_lock(): placing.write_lease(row)
PY
mkdir -p _tmp/factory/sq2; printf '# 任务\n资源：cpu=0.5 mem=1。\n' > _tmp/factory/sq2/brief.md
PNODE=no PCLI_ZCODE=yes PATH="$PB:$PATH" bash "$F" plan sq2 zcode 审查 > "$T/o" 2>&1
grep -q '^决定：host:rhost' "$T/o" && ! grep '^远程 rhost' "$T/o" | grep -q '差 构建' && ! grep '^远程 rhost' "$T/o" | grep -q '差 工人'; a=$?
grep '^本机' "$T/o" | grep -q '容量' && grep '^本机' "$T/o" | grep -q '登记预留' && grep '^本机' "$T/o" | grep -q '此刻在用'; b=$?
python3 - "$H" <<'PY'
import sys
sys.path.insert(0,sys.argv[1]+"/scripts")
import placing
r=placing.find_lease("本机","schedproj","busy","zcode")
if r: placing.release_lease(r["file"],r.get("pid"))
PY
rm package.json
[ "$a" = 0 ] && [ "$b" = 0 ]; ok "远程有 zcode 没 node、项目有 package.json、本机被登记占满：审查活照样上没 node 的远程；plan 写清容量/在用/预留" $?

# 返工第 3 轮：审查 NO 的两条中 + 三条小的。mklease <场所> <类型> <连接> <活名> <工人> <种类> <cpu> <mem> <属主进程号|dead> [远端 pid 文件]
mklease() { python3 - "$H" "$SP" "$@" <<'PY'
import subprocess,sys,time
sys.path.insert(0,sys.argv[1]+"/scripts")
import placing
place,typ,conn,job,eng,kind,cpu,mem,who=sys.argv[3:12]; rp=sys.argv[12] if len(sys.argv)>12 else ""
if who=="dead":
    p=subprocess.Popen(["sleep","30"]); pid=p.pid; start=placing.process_start(pid); p.kill(); p.wait()
else: pid=int(who); start=placing.process_start(pid)
row={"kind":kind,"cpu":float(cpu),"mem":float(mem),"pid":pid,"proc_start":start,"ts":time.time(),"remote_pid":rp,"job":job,"engine":eng,"role":"审查","project":"schedproj","place":place,"place_type":typ,"conn":conn,"group":conn or place}
with placing.lease_lock(): placing.write_lease(row)
PY
}
leases() { find "$CF/leases" -maxdepth 1 -type f ! -name .lock 2>/dev/null | sort | tr '\n' ' '; }

# 20. 排队超时照原码退出 75，最后一行写明没派出去（负向核对：退回 if ! …; then prc=$?，退出码成 0，红）
printf 'fq host fq\n' > "$CF/places"; printf 'rc=0\n' > "$CF/ext/remote.sh"; rm -rf "$CF/probe" "$CF/leases"
mklease 本机 local '' busy zcode worker 99 1 $$
mkdir -p _tmp/factory/to1; printf '# 任务\n资源：cpu=2 mem=3。\n' > _tmp/factory/to1/brief.md
env -u FAC_NO_QUEUE PATH="$PB:$PATH" PCPU=1 PMEMTOT=2 PMEMFREE=2 PLOAD1=0 PCLI_ZCODE=yes FAC_QUEUE_MAX=1 FAC_QUEUE_POLL=0.2 FAC_HOST=fq bash "$F" run zcode to1 "$SP" 60 审查 > "$T/o" 2>&1; a=$?
[ "$a" = 75 ] && [ "$(tail -1 "$T/o")" = '没派出去：排队超过 0 分钟，各处都放不下' ] && [ "$(cat _tmp/factory/to1/out-zcode/rc)" = 75 ] && [ ! -e _tmp/factory/to1/out-zcode/stdout.txt ] && [ ! -e "$CF/leases/cooldowns/fq__schedproj" ]; ok "排队超时退出 75（不是 0），最后一行写明没派出去，没启动工人，也不走 poll 的冷却重派 $a" $?

# 20a. 选定场所后打一行说明，placement.txt 也记一行：放哪、哪条规则、哪项授权、别处为什么出局、怎么改（issue #14：活放在哪说清楚）
#      本机被占满，审查活去远程 fq。负向核对：fac 不打这行，红；说明行里少了规则、授权、改法，红
#      lit 是定字符串匹配：期望串里的 *（“zcode * 自动”、名,类型,*）是字面的星号，当正则就匹配不上
lit() { grep -qF -- "$2" <<<"$1"; }
printf 'fq host fq\n' > "$CF/places"; printf 'rc=0\n' > "$CF/ext/remote.sh"; rm -rf "$CF/probe" "$CF/leases"
mklease 本机 local '' busy zcode worker 99 1 $$
mkdir -p _tmp/factory/wh1; printf '# 任务\n资源：cpu=0.5 mem=1。\n' > _tmp/factory/wh1/brief.md
env -u FAC_NO_QUEUE PATH="$PB:$PATH" PCPU=4 PMEMTOT=8 PMEMFREE=8 PLOAD1=0 PCLI_ZCODE=yes FAC_HOST=fq FAC_LOCAL_RUN=off bash "$F" run zcode wh1 "$SP" 60 审查 > "$T/o1" 2>&1; a=$?
L1="$(grep '^放置：' "$T/o1")"; P1="$(tr '\n' '|' < _tmp/factory/wh1/out-zcode/placement.txt 2>/dev/null)"
[ "$a" = 0 ] && [ "$(printf '%s\n' "$L1" | wc -l | tr -d ' ')" = 1 ] && lit "$L1" '放置：远程 fq。你用 FAC_HOST 限定了 fq，只看这一处。规则：审查、验收、调研这类轻活' && lit "$L1" '。授权：migrate 里“zcode * 自动”。' && lit "$L1" '出局：没有别的场所。改法：FAC_LOCAL_RUN=on 只在本机；FAC_HOST=名 限定一处；FAC_PLACE_DENY=名,类型,* 禁去' && lit "$L1" '细看 fac plan wh1 zcode 审查' && lit "$P1" "$L1"; b=$?
rm -rf "$CF/probe" "$CF/leases"; mklease 本机 local '' busy zcode worker 99 1 $$
env -u FAC_NO_QUEUE PATH="$PB:$PATH" PCPU=4 PMEMTOT=8 PMEMFREE=8 PLOAD1=0 PCLI_ZCODE=yes bash "$F" run zcode wh1 "$SP" 60 审查 > "$T/o2" 2>&1; c=$?
L2="$(grep '^放置：' "$T/o2")"; [ "$c" = 0 ] && lit "$L2" '放置：远程 fq。规则：' && lit "$L2" '空出核不够' && ! lit "$L2" 'FAC_HOST 限定'; d=$?
rm -rf "$CF/leases"; rm -f .factory/config
env -u FAC_NO_QUEUE PATH="$PB:$PATH" PCPU=4 PMEMTOT=8 PMEMFREE=8 PLOAD1=0 PCLI_ZCODE=yes FAC_LOCAL_RUN=on bash "$F" run zcode wh1 "$SP" 60 审查 > "$T/o3" 2>&1; e=$?
L3="$(grep '^放置：' "$T/o3")"; [ "$e" = 0 ] && lit "$L3" '放置：本机。设了 FAC_LOCAL_RUN=on，只看本机。' && lit "$L3" '授权：本机不用授权。' && lit "$L3" '出局：没有别的场所'; f=$?
env -u FAC_NO_QUEUE PATH="$PB:$PATH" PCPU=4 PMEMTOT=8 PMEMFREE=8 PLOAD1=0 PCLI_ZCODE=yes FAC_PLACE_DENY=fq bash "$F" run zcode wh1 "$SP" 60 审查 > "$T/o4" 2>&1; g=$?
L4="$(grep '^放置：' "$T/o4")"; [ "$g" = 0 ] && lit "$L4" '放置：本机。' && lit "$L4" '出局：远程 fq（项目排除了这个场所）'; h=$?
r=1; [ "${a}${b}${c}${d}${e}${f}${g}${h}" = 00000000 ] && r=0   # 八项合成一个退出码，先存下来再打诊断：诊断那组命令的退出码会冲掉它
[ "$r" = 0 ] || { echo "--20a 限定=${a}${b} 自动=${c}${d} 只本机=${e}${f} 禁去=${g}${h}"; for x in "$L1" "$L2" "$L3" "$L4" "$P1"; do printf '    %s\n' "${x:0:420}"; done; }
ok "fac run 选定后打一行：放哪、哪条规则、哪项授权、别处为什么出局、怎么改；收窄说清是 FAC_HOST 还是 FAC_LOCAL_RUN；FAC_PLACE_DENY 禁去写进出局原因；placement.txt 也记" $r

# 20b. 排队时打一行：第几位、在等什么。两件活抢一处只够一件的场所，后来的报第 2 位；
#      fac 的输出里实时有（fac 把 stderr 存到 3 号给 placing.py），placement.err 里也留档
#      （负向核对：wait 不打这行，红；不数前面的票，q3 报第 1 位，红；fac 不给实时通道，输出里找不到，红）
printf 'fq host fq\n' > "$CF/places"; printf 'rc=0\n' > "$CF/ext/remote.sh"; rm -rf "$CF/probe" "$CF/leases"; rm -f .factory/config
mklease 本机 local '' busy zcode worker 99 1 $$
for j in wh2 wh3; do mkdir -p "_tmp/factory/$j"; printf '# 任务\n资源：cpu=2 mem=3。\n' > "_tmp/factory/$j/brief.md"; done
env -u FAC_NO_QUEUE PATH="$PB:$PATH" PCPU=1 PMEMTOT=2 PMEMFREE=2 PLOAD1=0 PCLI_ZCODE=yes FAC_QUEUE_MAX=4 FAC_QUEUE_POLL=0.2 FAC_HOST=fq bash "$F" run zcode wh2 "$SP" 60 审查 > "$T/wh2" 2>&1 & wh2pid=$!
for i in $(seq 1 40); do grep -q '排队：第 1 位（共 1 件在等）' "$T/wh2" 2>/dev/null && break; sleep 0.2; done
env -u FAC_NO_QUEUE PATH="$PB:$PATH" PCPU=1 PMEMTOT=2 PMEMFREE=2 PLOAD1=0 PCLI_ZCODE=yes FAC_QUEUE_MAX=1 FAC_QUEUE_POLL=0.2 FAC_HOST=fq bash "$F" run zcode wh3 "$SP" 60 审查 > "$T/wh3" 2>&1; a=$?
wait $wh2pid 2>/dev/null || :
grep -qF -- '排队：第 1 位（共 1 件在等）。在等空位：远程 fq（整台不够空）' "$T/wh2" && grep -qF -- '排队：第 2 位（共 2 件在等）。在等空位：远程 fq（整台不够空）' "$T/wh3" && [ "$a" = 75 ] && grep -qF -- '排队：第 2 位（共 2 件在等）' _tmp/factory/wh3/out-zcode/placement.err && [ "$(tail -1 "$T/wh3")" = '没派出去：排队超过 0 分钟，各处都放不下' ]; b=$?
[ "$b" = 0 ] || { echo "--20b wh3 rc=${a}"; cat "$T/wh3" | cut -c1-200; }
ok "排队时打一行：在等什么、排第几位；fac 的输出里实时有，placement.err 留档" $b
rm -rf "$CF/leases" _tmp/factory/wh1 _tmp/factory/wh2 _tmp/factory/wh3

# 21. 没限定 FAC_HOST，远程启动失败（替身驱动标 fac_stage=start，rc=3）：冷却这处、重选到下一处
#     （负向核对：判断改回看 FAC_HOST——远程分支已把它换成连接名——就只调 1 次、没有冷却、退出 3，红）
printf 'ra host ra\nrb host rb\n' > "$CF/places"; rm -rf "$CF/probe" "$CF/leases"
mklease 本机 local '' busy zcode worker 99 1 $$   # 本机占满，逼它先去远程
for j in rs1 rs2; do mkdir -p "_tmp/factory/$j"; printf '# 任务\n资源：cpu=0.5 mem=1。\n' > "_tmp/factory/$j/brief.md"; done
printf 'echo "${FAC_RETRY:-0}:$FAC_HOST" >> "$DRV_LOG"\n[ "${FAC_RETRY:-0}" = 0 ] && { fac_stage=start; rc=3; } || rc=0\n' > "$CF/ext/remote.sh"; : > "$T/drvlog"
env -u FAC_NO_QUEUE PATH="$PB:$PATH" PCLI_ZCODE=yes FAC_QUEUE_MAX=5 DRV_LOG="$T/drvlog" bash "$F" run zcode rs1 "$SP" 60 审查 > "$T/o" 2>&1; a=$?
[ "$a" = 0 ] && [ "$(tr '\n' ' ' < "$T/drvlog")" = '0:ra 1:rb ' ] && [ "$(ls "$CF/leases/cooldowns" 2>/dev/null | tr '\n' ' ')" = 'ra__schedproj ' ] && grep -q 'start 失败' _tmp/factory/rs1/out-zcode/placement.txt && [ "$(cat _tmp/factory/rs1/out-zcode/rc)" = 0 ]; r=$?; ok "没限定 FAC_HOST 时远程启动失败：冷却这处并重选到下一处（${a}：$(tr '\n' ' ' < "$T/drvlog")）" $r

# 22. 用户用 FAC_HOST 限定了这一处，远程启动失败：不冷却、不重选，照实报失败（负向核对：不管限定都重选，驱动会被调 3 次，红）
rm -rf "$CF/leases" "$CF/probe"; : > "$T/drvlog"
env -u FAC_NO_QUEUE PATH="$PB:$PATH" PCLI_ZCODE=yes FAC_QUEUE_MAX=5 DRV_LOG="$T/drvlog" FAC_HOST=ra bash "$F" run zcode rs2 "$SP" 60 审查 > "$T/o" 2>&1; a=$?
[ "$a" = 3 ] && [ "$(tr '\n' ' ' < "$T/drvlog")" = '0:ra ' ] && [ ! -d "$CF/leases/cooldowns" ] && has "$(cat "$T/o")" 'FAC_HOST 限定了 ra'; ok "限定了 FAC_HOST 时远程启动失败：不冷却、不重选，照实报失败" $?

# 23. fac run 被 SIGKILL 后留下的死登记没有 pid 文件（远程一条）：重派同名活，释放它并照样派出
#     （负向核对：没有 pid 文件改回“问不到、保守保留”，同名活登记失败、排满 FAC_QUEUE_MAX 退出 75，红）
printf 'ra host ra\n' > "$CF/places"; printf 'zcode * 自动\n' > "$CF/migrate"; : > "$CF/policy"
printf 'rc=0\n' > "$CF/ext/remote.sh"; rm -rf "$CF/probe" "$CF/leases"
mklease ra host ra sk1 zcode worker 2 3 dead
mkdir -p _tmp/factory/sk1; printf '# 任务\n资源：cpu=0.5 mem=1。\n' > _tmp/factory/sk1/brief.md
env -u FAC_NO_QUEUE PATH="$PB:$PATH" PCLI_ZCODE=yes FAC_QUEUE_MAX=3 FAC_HOST=ra bash "$F" run zcode sk1 "$SP" 60 审查 > "$T/o" 2>&1; a=$?
[ "$a" = 0 ] && grep -qx '场所：ra（host）' _tmp/factory/sk1/out-zcode/placement.txt && [ -z "$(leases)" ]; ok "被 SIGKILL 留下的无 pid 文件死登记（远程）：重派同名活能释放并派出（${a}）" $?

# 24. 这处登记不上（同键的登记文件还在，属主活着，互斥不许盖）：按排序接着试下一处，不空等
#     （负向核对：登记失败只标出来不换下一处，排满 FAC_QUEUE_MAX 退出 75，红）
printf 'ra host ra\nrb host rb\n' > "$CF/places"; printf 'rc=0\n' > "$CF/ext/remote.sh"; rm -rf "$CF/probe" "$CF/leases"
mklease 本机 local '' busy zcode worker 99 1 $$
mklease ra host ra reg zcode worker 0.1 0.1 $$
mkdir -p _tmp/factory/reg; printf '# 任务\n资源：cpu=0.5 mem=1。\n' > _tmp/factory/reg/brief.md
env -u FAC_NO_QUEUE PATH="$PB:$PATH" PCLI_ZCODE=yes FAC_QUEUE_MAX=3 bash "$F" run zcode reg "$SP" 60 审查 > "$T/o" 2>&1; a=$?
[ "$a" = 0 ] && grep -qx '场所：rb（host）' _tmp/factory/reg/out-zcode/placement.txt && [ -f "$CF/leases/ra__schedproj__reg-zcode" ] && [ "$(leases | wc -w | tr -d " ")" = 2 ]; ok "登记失败（同键登记文件还在）接着试下一个场所，不空等；活着的那条登记没被盖（${a}）" $?

# 25. 插件场所（带 connect）的登记带 pid 文件、属主已不在：问远端走 connect 备的通道，远端结束了就释放，不误标失联；远端还在才标失联保留。
#     （负向核对：插件场所一律问不了、保守保留，前半红；不看远端在不在都释放，后半红）
printf 'dv fakebox dev-1\n' > "$CF/places"; rm -rf "$CF/probe" "$CF/leases"; bads=""
echo 999999999 > "$T/gonepid"; echo $$ > "$T/livepid"
mklease dv fakebox dev-1 gone devin worker 2 3 dead "$T/gonepid"
mklease dv fakebox dev-1 live devin worker 2 3 dead "$T/livepid"
: > "$SSH_ARGS_LOG"
PATH="$PB:$PATH" DRIVER_REMOTE_HOME="$T" python3 - "$H" <<'PY' || bads="问了远端 "
import sys
sys.path.insert(0,sys.argv[1]+"/scripts")
import placing, places
placing.reap_leases(places.read_places(),{})
gone=placing.find_lease("dv","schedproj","gone","devin"); kept=placing.find_lease("dv","schedproj","live","devin")
sys.exit(0 if not gone and kept and kept.get("lost") else 1)
PY
grep -q -- "-o ControlPath=$T/fake-dev-1 -o ControlMaster=no" "$SSH_ARGS_LOG" || bads+="没走 connect "
[ -z "$bads" ]; ok "插件场所的死登记：经 connect 问远端，远端已结束就释放、不误标失联；远端还在才标失联保留${bads:+（${bads}）}" $?

# 26. 先来的大活在这处放不下时不挡后来放得下的小活；早票自己放得下的照旧先来后到（负向核对：去掉“早票自己放得下才让”，前半红）
python3 - "$H" <<'PYQ'
import sys
sys.path.insert(0,sys.argv[1]+"/scripts")
import placing
ev={"name":"fh","free_cpu":2.0,"free_mem":4.0}; req={"cpu":0.5,"mem":1.0}
big={"job":"big","pid":1,"created":1,"places":["fh"],"cpu":4,"mem":8}; small={"job":"small","pid":2,"created":2,"places":["fh"],"cpu":1.6,"mem":2}
a=placing.fair_reason(ev,req,[big],9)==""                    # 大活自己在这儿放不下：小活照上
b=placing.fair_reason(ev,req,[small],9)=="排在 small 后面"    # 早票放得下、扣掉它不够：照旧让
c=placing.fair_reason(dict(ev,free_cpu=8.0,free_mem=16.0),req,[big],9)==""   # 扣掉大活还够：上
d=placing.fair_reason(ev,req,[dict(big,pid=9)],9)==""         # 自己的票不算
e=placing.fair_reason(ev,req,[big,small],9)=="排在 small 后面"  # 一张放不下、一张放得下：只让放得下的那张
sys.exit(0 if a and b and c and d and e else 1)
PYQ
ok "先来的大活放不下时不挡后来能放下的小活；早票放得下的照旧先来后到" $?
# 20. kit 只用自己的副本：引擎目录整个推进去，写死的主控机绝对路径改写成远程 kit 路径，副本可执行
mkdir -p "$T/masterkit"
printf '#!/bin/sh\nbash %s/helper.sh "$@"\n' "$T/masterkit" > "$T/masterkit/zeng"; chmod +x "$T/masterkit/zeng"
printf '#!/bin/sh\necho helper-ran\n' > "$T/masterkit/helper.sh"; chmod +x "$T/masterkit/helper.sh"
rm -rf "$DRH/fac/kit"
DRIVER_REMOTE_HOME="$DRH" PATH="$PB:$PATH" FAC_PLACE_CONN=fh FAC_JOB=k1 FAC_ENGINE=zcode FAC_ROLE=审查 FAC_WORKTREE="$SP/_tmp/wt-dr" FAC_BRIEF="$SP/_tmp/factory/dr1/brief.md" FAC_OUT="$SP/_tmp/factory/k1/out-zcode" FAC_TMO=60 FAC_BASE=main FAC_PROJECT_ROOT="$SP" FAC_ENGINE_SCRIPT="$T/masterkit/zeng" bash "$H/scripts/drivers/remote.sh" push > "$T/o" 2>&1; a=$?
[ $a = 0 ] && [ -f "$DRH/fac/kit/zcode/helper.sh" ] && [ -x "$DRH/fac/kit/zcode/engine" ] && ! grep -q "$T/masterkit" "$DRH/fac/kit/zcode/engine" && grep -q 'fac/kit/zcode' "$DRH/fac/kit/zcode/engine"; ok "kit 只用自己的副本：引擎目录全推进去，主控机绝对路径改写成 kit 相对，不引主控机路径" $?

# 20b. 显式清单：替身启动脚本照真形状（$HOME 写法调另一个目录的脚本，该脚本还引用 $HOME/.gitconfig 和假登录态目录）。
#      有 .kit 列了那个目录 → 只那个目录进 kit、引用改写；.gitconfig 和登录态的引用原样不动、没被拷（凭据不出主控机）
mkdir -p "$HOME/.claude/skills/zcode-dispatch"
printf '#!/usr/bin/env bash
grep x "$HOME/.gitconfig"
exec "$HOME/.local/share/zcode-auth/login.bin" "$@"
' > "$HOME/.claude/skills/zcode-dispatch/zcode-run.sh"; chmod +x "$HOME/.claude/skills/zcode-dispatch/zcode-run.sh"
printf '# 头部\n' > "$HOME/.claude/skills/zcode-dispatch/brief-header.md"
printf 'fake-gitconfig\n' > "$HOME/.gitconfig"; mkdir -p "$HOME/.local/share/zcode-auth"; printf 'SECRET\n' > "$HOME/.local/share/zcode-auth/login.bin"
mkdir -p "$T/masterkit2"
printf '#!/usr/bin/env bash\nexport ZCODE_SLICED=1; exec bash "$HOME/.claude/skills/zcode-dispatch/zcode-run.sh" "$1" "$2" "$3" "$4"\n' > "$T/masterkit2/zcode"; chmod +x "$T/masterkit2/zcode"
printf '$HOME/.claude/skills/zcode-dispatch\n# 注释行\n\n' > "$T/masterkit2/zcode.kit"
rm -rf "$DRH/fac/kit"
DRIVER_REMOTE_HOME="$DRH" PATH="$PB:$PATH" FAC_PLACE_CONN=fh FAC_JOB=k2 FAC_ENGINE=zcode FAC_ROLE=审查 FAC_WORKTREE="$SP/_tmp/wt-dr" FAC_BRIEF="$SP/_tmp/factory/dr1/brief.md" FAC_OUT="$SP/_tmp/factory/k2/out-zcode" FAC_TMO=60 FAC_BASE=main FAC_PROJECT_ROOT="$SP" FAC_ENGINE_SCRIPT="$T/masterkit2/zcode" bash "$H/scripts/drivers/remote.sh" push > "$T/o" 2>&1; a=$?
[ $a = 0 ] && [ -f "$DRH/fac/kit/zcode/refs0/zcode-run.sh" ] && [ -f "$DRH/fac/kit/zcode/refs0/brief-header.md" ] && ! grep -q '.claude/skills' "$DRH/fac/kit/zcode/engine" && grep -q 'fac/kit/zcode/refs0/zcode-run.sh' "$DRH/fac/kit/zcode/engine" && grep -q '\$HOME/.gitconfig' "$DRH/fac/kit/zcode/refs0/zcode-run.sh" && grep -q '\$HOME/.local/share/zcode-auth' "$DRH/fac/kit/zcode/refs0/zcode-run.sh" && ! find "$DRH/fac/kit" -name '.gitconfig' 2>/dev/null | grep -q . && ! find "$DRH/fac/kit" -name 'login.bin' 2>/dev/null | grep -q .; ok "清单列的目录进 kit 引用改写；清单外（.gitconfig、登录态）引用原样、没被拷" $?

# 20c. 没有 .kit → 什么都不额外拷：引擎目录照进，refs 一个都没有
rm -f "$T/masterkit2/zcode.kit"
rm -rf "$DRH/fac/kit"
DRIVER_REMOTE_HOME="$DRH" PATH="$PB:$PATH" FAC_PLACE_CONN=fh FAC_JOB=k3 FAC_ENGINE=zcode FAC_ROLE=审查 FAC_WORKTREE="$SP/_tmp/wt-dr" FAC_BRIEF="$SP/_tmp/factory/dr1/brief.md" FAC_OUT="$SP/_tmp/factory/k3/out-zcode" FAC_TMO=60 FAC_BASE=main FAC_PROJECT_ROOT="$SP" FAC_ENGINE_SCRIPT="$T/masterkit2/zcode" bash "$H/scripts/drivers/remote.sh" push > "$T/o" 2>&1; a=$?
nd=$(find "$DRH/fac/kit/zcode" -maxdepth 1 -type d -name 'refs*' 2>/dev/null | wc -l | tr -d ' ')
[ $a = 0 ] && [ "$nd" = 0 ] && [ -f "$DRH/fac/kit/zcode/engine" ]; ok "没有 .kit 什么都不额外拷：refs 一个没有，引擎目录照进" $?
rm -rf "$HOME/.claude" "$HOME/.local/share/zcode-auth"; rm -f "$HOME/.gitconfig"

# 20d. 清单项指向大目录 → 报错停下没拷；指向整个 $HOME 同样报错
mkdir -p "$HOME/bigref"; dd if=/dev/zero of="$HOME/bigref/blob" bs=1M count=60 2>/dev/null
printf '#!/usr/bin/env bash\nbash "$HOME/bigref/run.sh"\n' > "$T/masterkit2/zcode"; chmod +x "$T/masterkit2/zcode"
printf '$HOME/bigref\n' > "$T/masterkit2/zcode.kit"
rm -rf "$DRH/fac/kit"
DRIVER_REMOTE_HOME="$DRH" PATH="$PB:$PATH" FAC_PLACE_CONN=fh FAC_JOB=k4 FAC_ENGINE=zcode FAC_ROLE=审查 FAC_WORKTREE="$SP/_tmp/wt-dr" FAC_BRIEF="$SP/_tmp/factory/dr1/brief.md" FAC_OUT="$SP/_tmp/factory/k4/out-zcode" FAC_TMO=60 FAC_BASE=main FAC_PROJECT_ROOT="$SP" FAC_ENGINE_SCRIPT="$T/masterkit2/zcode" bash "$H/scripts/drivers/remote.sh" push > "$T/o" 2>&1; a=$?
[ $a != 0 ] && grep -q '50M' "$T/o" && ! find "$DRH/fac/kit" -name blob 2>/dev/null | grep -q .; ok "清单项超 50M 报错停下说哪项，没拷进去" $?
# 整个 HOME 的五种写法都报错停下；光杆的 $HOME、${HOME}、~ 以前提示“不存在”，要提示写 $HOME/<子目录>（负向核对：去掉光杆那一拦，光杆的三种红）
c=0; for w in '$HOME/' '~/' '$HOME' '${HOME}' '~'; do printf '%s\n' "$w" > "$T/masterkit2/zcode.kit"; rm -rf "$DRH/fac/kit"
  DRIVER_REMOTE_HOME="$DRH" PATH="$PB:$PATH" FAC_PLACE_CONN=fh FAC_JOB=k4b FAC_ENGINE=zcode FAC_ROLE=审查 FAC_WORKTREE="$SP/_tmp/wt-dr" FAC_BRIEF="$SP/_tmp/factory/dr1/brief.md" FAC_OUT="$SP/_tmp/factory/k4b/out-zcode" FAC_TMO=60 FAC_BASE=main FAC_PROJECT_ROOT="$SP" FAC_ENGINE_SCRIPT="$T/masterkit2/zcode" bash "$H/scripts/drivers/remote.sh" push > "$T/o" 2>&1; a=$?
  { [ $a != 0 ] && grep -q '整个 HOME' "$T/o" && ! find "$DRH/fac/kit" -name blob 2>/dev/null | grep -q . && { case "$w" in '$HOME/'|'~/') ;; *) grep -qF '要写 ${HOME}/<子目录>' "$T/o";; esac; }; } || { c=1; echo "--20d [$w] rc=$a: $(head -3 "$T/o" | tr '\n' '|')"; }
done
[ "$c" = 0 ]; ok "清单项是整个 HOME（带斜杠的、光杆 \$HOME 与光杆 ~）报错停下，光杆的提示写 \$HOME/<子目录>" $?
rm -rf "$HOME/bigref"

# 20e. 副本里的符号链接不改写：改写跟链接会把主控机原文件写坏
printf 'x 文本\n' > "$T/victim.sh"
mkdir -p "$T/masterkit4"; printf '#!/bin/sh\necho z\n' > "$T/masterkit4/zcode"; chmod +x "$T/masterkit4/zcode"
printf '%s 引用\n' "$T/masterkit4" > "$T/victim-link-target"; ln -s "$T/victim-link-target" "$T/masterkit4/link.sh"
rm -rf "$DRH/fac/kit"
DRIVER_REMOTE_HOME="$DRH" PATH="$PB:$PATH" FAC_PLACE_CONN=fh FAC_JOB=k5 FAC_ENGINE=zcode FAC_ROLE=审查 FAC_WORKTREE="$SP/_tmp/wt-dr" FAC_BRIEF="$SP/_tmp/factory/dr1/brief.md" FAC_OUT="$SP/_tmp/factory/k5/out-zcode" FAC_TMO=60 FAC_BASE=main FAC_PROJECT_ROOT="$SP" FAC_ENGINE_SCRIPT="$T/masterkit4/zcode" bash "$H/scripts/drivers/remote.sh" push >/dev/null 2>&1
grep -q "$T/masterkit4" "$T/victim-link-target"; ok "副本里的符号链接不改写：主控机原文件没被写坏" $?

# 21. 同名活再派同一处：旧 rc 不挡新一轮（start 幂等只看 pid）；顺带核 run.env 不写空模型串、evidence 取回、destroy 清克隆
printf '#!/usr/bin/env bash\nmkdir -p "$1/_tmp/evidence"; echo ev > "$1/_tmp/evidence/1.txt"; echo remote-worker-report > "$3/stdout.txt"\n' > "$EN/zcode"; chmod +x "$EN/zcode"
rm -rf "$DRH/fac/out/dr2" "$DRH/fac/work/dr2" "$SP/_tmp/wt-dr/_tmp/evidence"
mkdir -p "$DRH/fac/out/dr2"; echo 0 > "$DRH/fac/out/dr2/rc"   # 上一轮留的旧 rc：不该挡新一轮
printf 'fh host fh\n' > "$CF/places"; rm -f "$CF/ext/remote.sh"; rm -rf "$CF/probe" "$CF/leases"
mkdir -p _tmp/factory/dr2; printf '# 任务\n资源：cpu=0.5 mem=1。\n' > _tmp/factory/dr2/brief.md
DRIVER_REMOTE_HOME="$DRH" PCLI_ZCODE=yes PATH="$PB:$PATH" FAC_DRIVER_POLL=0.1 FAC_HOST=fh bash "$F" run zcode dr2 _tmp/wt-dr 60 审查 > "$T/o" 2>&1; a=$?
[ "$a" = 0 ] && grep -q remote-worker-report _tmp/factory/dr2/out-zcode/stdout.txt && [ -f "$SP/_tmp/wt-dr/_tmp/evidence/1.txt" ] && [ ! -d "$DRH/fac/work/dr2" ] && [ -f "$DRH/fac/out/dr2/run.env" ] && ! grep -q "FAC_DEVIN_MODEL=''" "$DRH/fac/out/dr2/run.env"; rc21=$?; [ $rc21 = 0 ] || { echo "--21 a=$a ev=$([ -f "$SP/_tmp/wt-dr/_tmp/evidence/1.txt" ] && echo y || echo n) work=$([ -d "$DRH/fac/work/dr2" ] && echo y || echo n)--"; cat "$DRH/fac/out/dr2/run.env" 2>/dev/null; echo "--21 fac out--"; cat "$T/o"; ls "$DRH/fac/out/dr2" "$DRH/fac/out/dr2/o" 2>&1 | head; cat "$DRH/fac/out/dr2/driver.log" 2>/dev/null | tail -5; ls "$DRH/fac/work" 2>&1; tail -1 _tmp/factory/cost.jsonl; }
ok "同名再派清旧状态重跑；evidence 取回本机；destroy 清远程克隆；run.env 不写空模型串" $rc21

# 22. push/prepare/start 失败重选不带自动导出的 FAC_HOST：两台远程、头一台 push 失败、第二台接活
printf 'fh1 host fh1\nfh2 host fh2\n' > "$CF/places"; rm -f "$CF/ext/remote.sh"; rm -rf "$CF/probe" "$CF/leases"
python3 - "$H" "$$" <<'PYH'
import sys,time
sys.path.insert(0,sys.argv[1]+"/scripts")
import placing
pid=int(sys.argv[2])
row={"kind":"worker","cpu":99,"mem":1,"pid":pid,"proc_start":placing.process_start(pid),"ts":time.time(),"remote_pid":"","job":"busy","engine":"zcode","role":"作者","project":"schedproj","place":"本机","place_type":"local","conn":"","group":""}
with placing.lease_lock(): placing.write_lease(row)
PYH
mkdir -p _tmp/factory/dr3; printf '# 任务\n资源：cpu=0.5 mem=1。\n' > _tmp/factory/dr3/brief.md
c0=$(wc -l < _tmp/factory/cost.jsonl 2>/dev/null || echo 0); c0=${c0//[[:space:]]/}
DRIVER_REMOTE_HOME="$DRH" PCLI_ZCODE=yes RSYNC_FAIL_HOST=fh1 PATH="$PB:$PATH" FAC_DRIVER_POLL=0.1 bash "$F" run zcode dr3 _tmp/wt-dr 60 审查 > "$T/o" 2>&1; a=$?
tail -3 _tmp/factory/cost.jsonl | grep '"job":"dr3"' | tail -1 | grep -q '"host":"fh2"'; b=$?
[ "$a" = 0 ] && [ "$b" = 0 ]; rc22=$?; [ $rc22 = 0 ] || { echo "--22 fac out--"; cat "$T/o" | head -30; grep '"job":"dr3"' _tmp/factory/cost.jsonl; cat "$CF/cooldown" 2>/dev/null; }
ok "头一台 push 失败冷却重选：第二台接活跑完（重试不带自动导出的 FAC_HOST）" $rc22
printf 'fh host fh\n' > "$CF/places"; rm -rf "$CF/probe" "$CF/leases"
python3 - "$H" <<'PYR'
import sys
sys.path.insert(0,sys.argv[1]+"/scripts")
import placing
r=placing.find_lease("本机","schedproj","busy","zcode")
if r: placing.release_lease(r["file"], r.get("pid"))
PYR

# 26. 远程同名再派时上一轮工人还在跑：start 报错不悄悄接（记号比 pid 新=新一轮）；同一轮重试（pid 比记号新）照报 running
mkdir -p "$DRH/fac/out/dr9"
sleep 30 & hold9=$!; echo "$hold9" > "$DRH/fac/out/dr9/worker.pid"
python3 -c 'import os,sys,time; [(open(p,"a").close(), os.utime(p,(time.time()-int(s),)*2)) for p,s in zip(sys.argv[1::2],sys.argv[2::2])]' "$DRH/fac/out/dr9/pushed" 300 "$DRH/fac/out/dr9/worker.pid" 600   # macOS 的 touch 不认 -d '5 minutes ago'
DRIVER_REMOTE_HOME="$DRH" PATH="$PB:$PATH" FAC_PLACE_CONN=fh FAC_JOB=dr9 FAC_ENGINE=zcode FAC_ROLE=审查 FAC_WORKTREE="$SP/_tmp/wt-dr" FAC_BRIEF="$SP/_tmp/factory/dr1/brief.md" FAC_OUT="$SP/_tmp/factory/dr9/out-zcode" FAC_TMO=60 FAC_BASE=main FAC_PROJECT_ROOT="$SP" bash "$H/scripts/drivers/remote.sh" start > "$T/o" 2>&1; a=$?
touch "$DRH/fac/out/dr9/worker.pid"   # pid 比 pushed 新=同一轮重试
DRIVER_REMOTE_HOME="$DRH" PATH="$PB:$PATH" FAC_PLACE_CONN=fh FAC_JOB=dr9 FAC_ENGINE=zcode FAC_ROLE=审查 FAC_WORKTREE="$SP/_tmp/wt-dr" FAC_BRIEF="$SP/_tmp/factory/dr1/brief.md" FAC_OUT="$SP/_tmp/factory/dr9/out-zcode" FAC_TMO=60 FAC_BASE=main FAC_PROJECT_ROOT="$SP" bash "$H/scripts/drivers/remote.sh" start > "$T/o2" 2>&1; b=$?
kill $hold9 2>/dev/null || :
[ "$a" != 0 ] && grep -q '还在跑' "$T/o" && [ "$b" = 0 ] && grep -q running "$T/o2"; ok "远程接旧活报错说出怎么办；同一轮重试 start 照报 running" $?

# 29. 远程克隆带上提交署名：主控机作者工作树的 user.name、user.email（生效值）写进远程克隆的本地 config，引号、空格、中文原样过去，
#     远程工人第一次提交就用它，远程全局配置没碰（负向核对：start 里不写 config、写进全局、或值不经 q 转义，这条红）
#     假邮箱不带引号：git 提交时自己会吃掉署名里的引号，那是 git 的事，跟驱动无关；引号放在名字里比
# 30. 主控机没配署名：远程克隆不写、远程提交照旧失败，fac run 的输出里提示一行（负向核对：删掉驱动或 fac 里那行提示，这条红）
#     两头共用一份空的“全局配置”：主控机的署名只来自作者工作树的本地 config，远程机照真机没配署名；没署名那遍加 user.useConfigOnly，免得 git 用主机名自己拼一个
: > "$T/d6-gitconfig"
printf '#!/usr/bin/env bash
mkdir -p "$3"
git -C "$1" config --local --get user.name > "$3/local-name.txt" 2>/dev/null
git -C "$1" config --local --get user.email > "$3/local-email.txt" 2>/dev/null
git -C "$1" commit -q --allow-empty -m 替身提交; echo "$?" > "$3/commit.rc"
git -C "$1" log -1 --format="%%an%%n%%ae" > "$3/author.txt" 2>/dev/null
echo remote-worker-report > "$3/stdout.txt"
' > "$EN/zcode"; chmod +x "$EN/zcode"
printf 'fh host fh\n' > "$CF/places"; printf 'zcode * 自动\n' > "$CF/migrate"; rm -f "$CF/ext/remote.sh"; rm -rf "$CF/probe" "$CF/leases"
git -C _tmp/wt-dr config user.name "替身 \"作者\" 张三 O'Neil"; git -C _tmp/wt-dr config user.email '替身 邮箱@example.invalid'
want_name="$(git -C _tmp/wt-dr config user.name)"; want_email="$(git -C _tmp/wt-dr config user.email)"
mkdir -p _tmp/factory/d61; printf '# 任务\n资源：cpu=0.5 mem=1。\n' > _tmp/factory/d61/brief.md
GIT_CONFIG_GLOBAL="$T/d6-gitconfig" DRIVER_REMOTE_HOME="$DRH" PCLI_ZCODE=yes PATH="$PB:$PATH" FAC_DRIVER_POLL=0.1 FAC_HOST=fh bash "$F" run zcode d61 _tmp/wt-dr 60 审查 > "$T/o" 2>&1; a=$?
O61=_tmp/factory/d61/out-zcode
[ "$a" = 0 ] && [ "$(cat "$O61/commit.rc" 2>/dev/null)" = 0 ] && [ "$(cat "$O61/local-name.txt" 2>/dev/null)" = "$want_name" ] && [ "$(cat "$O61/local-email.txt" 2>/dev/null)" = "$want_email" ] && [ "$(cat "$O61/author.txt" 2>/dev/null)" = "$want_name
$want_email" ] && ! has "$(cat "$T/o")" 没配提交署名 && [ ! -s "$T/d6-gitconfig" ] && [ ! -e "$DRH/.gitconfig" ]; rc29=$?; [ $rc29 = 0 ] || { echo "--29 fac out--"; head -30 "$T/o"; for f in commit.rc local-name.txt local-email.txt author.txt; do echo "[$f] $(cat "$O61/$f" 2>&1 | tr '\n' '|')"; done; }
ok "远程克隆带上主控机的提交署名：引号、空格、中文原样，远程工人第一次提交就用它；远程全局配置没碰" $rc29
git -C _tmp/wt-dr config --unset user.name; git -C _tmp/wt-dr config --unset user.email
mkdir -p _tmp/factory/d62; printf '# 任务\n资源：cpu=0.5 mem=1。\n' > _tmp/factory/d62/brief.md
GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=user.useConfigOnly GIT_CONFIG_VALUE_0=true GIT_CONFIG_GLOBAL="$T/d6-gitconfig" DRIVER_REMOTE_HOME="$DRH" PCLI_ZCODE=yes PATH="$PB:$PATH" FAC_DRIVER_POLL=0.1 FAC_HOST=fh bash "$F" run zcode d62 _tmp/wt-dr 60 审查 > "$T/o" 2>&1; a=$?
O62=_tmp/factory/d62/out-zcode
[ "$a" = 0 ] && grep -q '^提示：.*没配提交署名.*user.name、user.email' "$T/o" && [ ! -s "$O62/local-name.txt" ] && [ ! -s "$O62/local-email.txt" ] && [ "$(cat "$O62/commit.rc" 2>/dev/null)" != 0 ] && [ ! -s "$T/d6-gitconfig" ] && [ ! -e "$DRH/.gitconfig" ]; rc30=$?; [ $rc30 = 0 ] || { echo "--30 fac out--"; head -30 "$T/o"; for f in commit.rc local-name.txt local-email.txt; do echo "[$f] $(cat "$O62/$f" 2>&1 | tr '\n' '|')"; done; }
ok "主控机没配署名：远程克隆不写、远程提交照旧失败，fac run 输出提示一行" $rc30


# 28. rc=0 也把“不能快进留在 refs/fac”打出来：fac 退出打印段读 driver-pull.log（负向核对：删掉就红）
grep -q '不能快进' "$H/scripts/fac"; ok "rc=0 也把不能快进留在 refs/fac 打出来" $?

echo "== 泵（持续派活：矩阵每格一条；全在本机假工人，不连真机器）"
cd "$SP" || exit 2
rm -rf "$CF/leases" "$CF/probe" .factory/queue .factory/pump; rm -f "$CF/places" .factory/places   # 只剩本机一个场所：项目自己写的“不许去”也不许留着（前面几节漏下 deny 本机，这一节就一处也放不下）
# 验收要不要界面是二选一：这一节全在本机假工人上跑，队列里的验收任务书不写需要行，假项目在 .factory/config 写 FAC_UI=no 当纯命令行，结论不看这台机器装没装 Chrome
printf 'FAC_UI=no\n' > .factory/config
# 本机容量从自检开头就钉死，不跟跑自检那台机器的忙闲走：FAC_SELF_LOCAL 是 places.py 本机探测的自检专用口子，泵的试放和它起的 fac run（现探那条路）都认。
# 钉的是 4 核全空（loadfree=4）、内存 8G 可用：要 0.5 核的活得有空位才派；要 99 核的活超过钉的 4 核，永远留队。
# 放得下几件只看钉的数、任务书要的数和用例自己登记的占用。35b/35c 只看假场所 fh，容量由 PCPU/PLOAD1/PMEM* 钉。
# 换钉的数前先清探测缓存“$CF/probe”（静态项缓存一天，不清会拿旧钉的核数）；19z 单条命令临时改成忙机器，不改这里的全局钉值。
export FAC_SELF_LOCAL="cpu=4 memtot=8 memfree=8 loadfree=4"
awk '/^>/{next} /^<.*>$/{print "写好了"; next} 1' "$H/assets/templates/goal.md" > .factory/goal.md; commit_factory   # 目标闸放行作者
cat > "$EN/zcode" <<'E'
#!/usr/bin/env bash
out="$3"; job=$(basename "$(dirname "$out")")
rc=0; say=""
case "$job" in
  *prace-审查) if [ ! -d "$out/old" ]; then
    proot="${out%%/_tmp/factory/*}"
    for i in $(seq 1 600); do [ -d "$proot/_tmp/factory/prace/out-zcode/old" ] && break; sleep 0.2; done
  fi ;;
  *prearly-审查) if [ ! -d "$out/old" ]; then
    proot="${out%%/_tmp/factory/*}"
    for i in $(seq 1 600); do [ -f "$proot/.factory/queue/prearly/brief.md" ] || [ -d "$proot/_tmp/factory/prearly/out-zcode/old" ] && break; sleep 0.2; done   # 返工入队了，或者已经开工（泵一派就出队，入队那一下可能看不到；out 里的 old/ 是持久的）
  fi ;;
  *pgap-审查) if [ ! -d "$out/old" ]; then
    pgroot="${out%%/_tmp/factory/*}"
    for i in $(seq 1 600); do [ -f "$pgroot/.factory/queue/pgap/brief.md" ] && break; sleep 0.2; done
  fi ;;
  *prace) if [ -d "$out/old" ]; then
    proot="${out%%/_tmp/factory/*}"
    for i in $(seq 1 600); do ls "$proot"/_tmp/factory/prace-审查/out-*/rc >/dev/null 2>&1 && break; sleep 0.2; done
  fi ;;
  *prearly) if [ -d "$out/old" ]; then
    proot="${out%%/_tmp/factory/*}"
    for i in $(seq 1 600); do ls "$proot"/_tmp/factory/prearly-审查/out-*/rc >/dev/null 2>&1 && break; sleep 0.2; done
  fi ;;
  *slow*) sleep 10 ;;
  *medium*) sleep 1 ;;
  *) sleep 0.2 ;;
esac
case "$job" in
  *bad*) rc=3 ;;
  *prace-验收) if [ -d "$out/old" ]; then say="结论：YES"; else say="结论：NO"; fi ;;
  *prearly-验收) if [ -d "$out/old" ]; then say="结论：YES"; else say="结论：NO"; fi ;;
  *pgap-验收) if [ -d "$out/old" ]; then say="结论：YES"; else say="结论：NO"; fi ;;
  *prearly-审查) if [ -d "$out/old" ]; then say="结论：YES"; else say="结论：NO"; fi ;;
  *pgap-审查) if [ -d "$out/old" ]; then say="结论：YES"; else say="结论：NO"; fi ;;
  *pround*) say=$'轮次：r0-别的轮\n结论：YES' ;;   # 报告第一行抄了别的轮的轮次，末尾却是 YES
  *no1*) say="结论：NO" ;;
  *-审查|*-验收) say="结论：YES" ;;
esac
printf '报告\n%s\n' "$say" > "$out/stdout.txt"
echo "$rc" > "$out/rc"; exit "$rc"
E
cp "$EN/zcode" "$EN/devin"; chmod +x "$EN/zcode" "$EN/devin"
export FAC_ENGINES="zcode devin"
qjob() { mkdir -p ".factory/queue/$1"; printf '角色：%s\n引擎：%s\n资源：cpu=%s mem=1\n%s\n# 任务\n' "$2" "$3" "$4" "$5" > ".factory/queue/$1/brief.md"; }
start_pump() { FAC_PUMP_POLL=0.3 bash "$F" pump > "$T/pump.out" 2>&1 & PUMPPID=$!; }
stop_pump() { kill "$PUMPPID" 2>/dev/null || :; wait "$PUMPPID" 2>/dev/null || :; }
killgrp() { [ -n "$1" ] && [ "$1" != "$$" ] && kill -- -"$1" 2>/dev/null || :; }   # 泵派的活各自一个进程组；绝不打到自检自己（占用账里伪造的占用写过自检的进程号）
waitfor() { local i; for i in $(seq 1 "${2:-240}"); do eval "$1" && return 0; sleep 0.5; done; return 1; }   # 第二个参数：最多等几个半秒
pump_settled() { python3 -c 'import json; print(json.load(open(".factory/pump/state.json")).get("settled",0))' 2>/dev/null || echo 0; }
wait_pump_settled() { local base="${1:-$(pump_settled)}"; waitfor '[ "$(pump_settled)" -gt '"$base"' ]'; }
setup_cap_host() {
  printf 'fh host fh\n' > "$CF/places"; printf 'zcode * 自动\ndevin * 自动\n' > "$CF/migrate"
  cat > "$CF/ext/remote.sh" <<'E'
case "$job" in
  *cap2-long*) sleep "${CAP_LONG_S:-150}" ;;
  *slow*) sleep 3 ;;
  *) sleep 0.5 ;;
esac
printf '报告\n' > "$out/stdout.txt"
rc=0
E
  rm -rf "$CF/probe" "$CF/leases"
}
start_cap_pump() { PATH="$PB:$PATH" PCPU="${1:-4}" PLOAD1=0 PMEMTOT=8 PMEMFREE=8 PCLI_ZCODE=yes PCLI_DEVIN=yes FAC_HOST=fh FAC_PUMP_POLL=0.3 bash "$F" pump > "$T/pump.out" 2>&1 & PUMPPID=$!; }
clear_cap_host() { rm -f "$CF/places" "$CF/migrate" "$CF/ext/remote.sh"; rm -rf "$CF/probe" "$CF/leases"; }
deadpit() { python3 -c 'import subprocess; p=subprocess.Popen(["true"]); p.wait(); print(p.pid)'; }

# 19z. 本机容量只看钉的数（负向核对：口子失效时，空闲机器上这条也会派出活而红）。改钉成忙机器——4 核只剩 0.4 核空——
#     要 0.5 核的活一件不派，到时限叫醒“队列派不动”，原因里写的是钉的数（扣后 0.4：容量 4.0）；
#     fac run 现探那条路（place fresh=True）也按钉的数判放不下。跑完清探测缓存，下一件起换回钉的 4 核全空
rm -rf "$CF/probe" "$CF/leases"
qjob pbusy 作者 zcode 0.5 ""
FAC_SELF_LOCAL="cpu=4 memtot=8 memfree=8 loadfree=0.4" FAC_PUMP_STUCK_S=1 FAC_PUMP_POLL=0.3 bash "$F" pump > "$T/pump.out" 2>&1 & PUMPPID=$!
waitfor '! kill -0 "$PUMPPID" 2>/dev/null'; a=$?
grep -q '^叫醒：队列派不动' "$T/pump.out" && grep -q '扣后 0.4：容量 4.0' "$T/pump.out" && ! grep -q '^派：pbusy' "$T/pump.out" && [ -f .factory/queue/pbusy/brief.md ]; b=$?
FAC_SELF_LOCAL="cpu=4 memtot=8 memfree=8 loadfree=0.4" PYTHONPATH="$H/scripts" python3 -c 'import placing,sys; r=placing.place(sys.argv[1],"pbusy","zcode","作者",sys.argv[2],register=False,engine_present=True,fresh=True); ev=[x for x in r["evaluations"] if x["type"]=="local"]; sys.exit(0 if not r.get("selected") and ev and not ev[0]["ok"] else 1)' "$PWD" .factory/queue/pbusy/brief.md; c=$?
rm -rf .factory/queue .factory/pump "$CF/probe" "$CF/leases"
[ $a = 0 ] && [ $b = 0 ] && [ $c = 0 ]; ok "泵·本机容量只看钉的数：钉成忙机器（4 核只剩 0.4 核）0.5 核的活不派、到时限叫醒派不动，fac run 现探那条路也认" $?

# 20. 新入队（本机钉 4 核全空）：要 0.5 核的 pa 有空位，派了出队；要 99 核的 pc、pz 超过钉的 4 核，留队；pb 等着放不下的 pz，留队
qjob pa 作者 zcode 0.5 ""; qjob pb 作者 zcode 0.5 "依赖：pz"; qjob pc 作者 zcode 99 ""; qjob pz 作者 zcode 99 ""
start_pump
waitfor 'grep -q "派：pa" "$T/pump.out" 2>/dev/null'; a=$?
wait_pump_settled 0; w=$?
stop_pump
[ $a = 0 ] && [ $w = 0 ] && [ ! -f .factory/queue/pa/brief.md ] && [ -f .factory/queue/pb/brief.md ] && [ -f .factory/queue/pc/brief.md ] && [ -f .factory/queue/pz/brief.md ]; ok "泵矩阵·新入队：有空位派、没空位留队、依赖没满足留队" $?
rm -rf .factory/queue .factory/pump "$CF/leases"

# 21. 一件结束 YES（作者交了）：accept.md/review.md 同时入队同一件事，派出去都不是作者那家，双 YES 进 ready.tsv
#     （三件各要 0.5 核 1G，本机钉 4 核空 4、内存 8G，够同时派）
mkdir -p .factory/queue/pd; printf '角色：作者\n引擎：zcode\n资源：cpu=0.5 mem=1\n# 任务\n' > .factory/queue/pd/brief.md
printf '角色：验收\n引擎：zcode\n资源：cpu=0.5 mem=1\n# 验\n' > .factory/queue/pd/accept.md
printf '角色：审查\n引擎：zcode\n资源：cpu=0.5 mem=1\n# 审\n' > .factory/queue/pd/review.md
start_pump
waitfor 'grep -q "	pd" .factory/queue/ready.tsv 2>/dev/null'; a=$?
waitfor 'grep -q "派：pd-审查（devin" "$T/pump.out" 2>/dev/null && grep -q "派：pd-验收（devin" "$T/pump.out" 2>/dev/null'; b=$?
stop_pump
[ $a = 0 ] && [ $b = 0 ]; ok "泵矩阵·结束 YES 有空位：验收审查同时入队同时派（不是作者那家），双 YES 进待合并" $?
# 双 YES 后同名同文再入队不重跑，叫醒等合并；内容改过的照派新一轮
printf '角色：作者\n引擎：zcode\n资源：cpu=0.5 mem=1\n# 任务\n' > .factory/queue/pd/brief.md
start_pump
waitfor '! kill -0 "$PUMPPID" 2>/dev/null'; c=$?
tail -1 "$T/pump.out" | grep -q '^叫醒：已双 YES，等合并'; d=$?
printf '角色：作者\n引擎：zcode\n资源：cpu=0.5 mem=1\n# 任务\n改过的内容\n' > .factory/queue/pd/brief.md
start_pump
waitfor 'grep -q "^派：pd（zcode" "$T/pump.out" 2>/dev/null'; e=$?
fpid=$(python3 -c 'import json; print(json.load(open(".factory/pump/state.json")).get("inflight",{}).get("pd",{}).get("pid",""))' 2>/dev/null)
stop_pump; killgrp "$fpid"
[ $c = 0 ] && [ $d = 0 ] && [ $e = 0 ]; ok "泵·双 YES 后同名同文不重启，内容变了照派新一轮" $?
rm -rf .factory/queue .factory/pump "$CF/leases" _tmp/factory/pd _tmp/factory/pd-验收 _tmp/factory/pd-审查 _tmp/wt-pd

# 22. 结束 YES 没空位：验收审查照入队但派不出去（要 99 核，超过本机钉的 4 核），留在队列里等
mkdir -p .factory/queue/pd2; printf '角色：作者\n引擎：zcode\n资源：cpu=0.5 mem=1\n# 任务\n' > .factory/queue/pd2/brief.md
printf '角色：验收\n资源：cpu=99 mem=1\n# 验\n' > .factory/queue/pd2/accept.md
printf '角色：审查\n资源：cpu=99 mem=1\n# 审\n' > .factory/queue/pd2/review.md
start_pump
waitfor '[ -f .factory/queue/pd2-验收/brief.md ] && [ -f .factory/queue/pd2-审查/brief.md ]'; a=$?
base=$(pump_settled); wait_pump_settled "$base"; w=$?
stop_pump
[ $a = 0 ] && [ $w = 0 ] && ! ls "$CF/leases" 2>/dev/null | grep -q 'pd2-'; ok "泵矩阵·结束 YES 没空位：验收审查入队但留下排队" $?
rm -rf .factory/queue .factory/pump "$CF/leases"

# 23. 一件结束 NO：泵退出叫醒，最后一行写原因和要主管做什么（有空位）
qjob pn-no1 审查 zcode 0.5 ""
start_pump
waitfor '! kill -0 "$PUMPPID" 2>/dev/null'; a=$?
tail -1 "$T/pump.out" | grep -q '^叫醒：.*NO'; b=$?
[ $a = 0 ] && [ $b = 0 ]; ok "泵矩阵·结束 NO 有空位：退出叫醒，最后一行 叫醒：原因：要做什么" $?
rm -rf .factory/queue .factory/pump "$CF/leases"

# 24. 结束 NO 没空位（队里还有放不下的活）：照样叫醒
qjob pn2-no1 审查 zcode 0.5 ""; qjob pfill 作者 zcode 99 ""
start_pump
waitfor '! kill -0 "$PUMPPID" 2>/dev/null'; a=$?
tail -1 "$T/pump.out" | grep -q '^叫醒：.*NO'; b=$?
[ $a = 0 ] && [ $b = 0 ]; ok "泵矩阵·结束 NO 没空位：照样退出叫醒" $?
rm -rf .factory/queue .factory/pump "$CF/leases"

# 25. 环境失败第 1 次换场所重派一次（不算一轮）；第 2 次还败退出叫醒
qjob pe-bad 作者 zcode 0.5 ""
start_pump
waitfor 'grep -q 换场所重派 "$T/pump.out"'; a=$?
waitfor '! kill -0 "$PUMPPID" 2>/dev/null'; b=$?
tail -1 "$T/pump.out" | grep -q '^叫醒：环境失败'; c=$?
[ $a = 0 ] && [ $b = 0 ] && [ $c = 0 ] && [ -f .factory/queue/pe-bad/brief.md ]; ok "泵矩阵·环境失败：第 1 次重派不算一轮，第 2 次退出叫醒且任务书回队" $?
rm -rf .factory/queue .factory/pump "$CF/leases"

# 26. 环境失败重派后没空位（活要 99 核）：任务书回到队列里等，不丢、不重起、不叫醒
dp=$(python3 -c 'import subprocess; p=subprocess.Popen(["true"]); p.wait(); print(p.pid)')
mkdir -p _tmp/factory/pf2/out-zcode .factory/pump
printf '角色：作者\n引擎：zcode\n资源：cpu=99 mem=1\n# 任务\n' > _tmp/factory/pf2/brief.md
printf '3' > _tmp/factory/pf2/out-zcode/rc; printf '报告\n' > _tmp/factory/pf2/out-zcode/stdout.txt
python3 -c 'import json,time,sys; json.dump({"inflight":{"pf2":{"pid":int(sys.argv[1]),"engine":"zcode","role":"作者","started":time.time()}},"env_retries":{},"verdicts":{},"rounds":{}},open(".factory/pump/state.json","w"))' "$dp"
start_pump
waitfor '[ -f .factory/queue/pf2/brief.md ]'; a=$?
base=$(pump_settled); wait_pump_settled "$base"; w=$?
stop_pump
[ $a = 0 ] && [ $w = 0 ] && ! ls "$CF/leases" 2>/dev/null | grep -q pf2 && ! grep -q '^叫醒' "$T/pump.out"; ok "泵矩阵·环境失败没空位：重派回队留队，不丢不叫醒" $?
rm -rf .factory/queue .factory/pump "$CF/leases" _tmp/factory/pf2

# 27. 泵被杀后重起：占用账里还在跑的不重复起（队列里哪怕又有它的任务书）
qjob ps-slow 作者 zcode 0.5 ""
start_pump
waitfor 'ls "$CF/leases" 2>/dev/null | grep -q "ps-slow-zcode"'; a=$?
cp "$T/pump.out" "$T/pump1.out"; stop_pump
qjob ps-slow 作者 zcode 0.5 ""   # 任务书又回到队列（比如主管重放、或崩在出队前）
start_pump
base=$(pump_settled); wait_pump_settled "$base"; w=$?
n2=$(grep -c '派：ps-slow' "$T/pump.out" 2>/dev/null); n2=${n2:-0}
stop_pump; fpid=$(python3 -c 'import json; print(json.load(open(".factory/pump/state.json")).get("inflight",{}).get("ps-slow",{}).get("pid",""))' 2>/dev/null); killgrp "$fpid"
[ $a = 0 ] && [ $w = 0 ] && [ "$n2" = 0 ]; ok "泵矩阵·被杀重起：还在跑的不重复起（三个状态列同一规矩）" $?
rm -rf .factory/queue .factory/pump "$CF/leases"

# 28. 待合并攒到 3 件：退出叫醒"该合一批"
mkdir -p .factory/queue; printf '1\tj1\n2\tj2\n3\tj3\n' > .factory/queue/ready.tsv
start_pump
waitfor '! kill -0 "$PUMPPID" 2>/dev/null'; a=$?
tail -1 "$T/pump.out" | grep -q '^叫醒：该合一批'; b=$?
[ $a = 0 ] && [ $b = 0 ]; ok "泵·待合并攒到 3 件叫醒该合一批" $?
rm -rf .factory/queue .factory/pump

# 29. 队列空而资源空：退出叫该写下一批任务书
start_pump
waitfor '! kill -0 "$PUMPPID" 2>/dev/null'; a=$?
tail -1 "$T/pump.out" | grep -q '^叫醒：队列空了'; b=$?
[ $a = 0 ] && [ $b = 0 ]; ok "泵·队列空资源空叫醒写下一批" $?
rm -rf .factory/queue .factory/pump

# 30. 额度尽：结束的活带 quota-exhausted 标记，退出叫醒
dp=$(python3 -c 'import subprocess; p=subprocess.Popen(["true"]); p.wait(); print(p.pid)')
mkdir -p _tmp/factory/pq/out-zcode .factory/pump
printf '角色：作者\n引擎：zcode\n资源：cpu=0.5 mem=1\n# 任务\n' > _tmp/factory/pq/brief.md
printf '0' > _tmp/factory/pq/out-zcode/rc; : > _tmp/factory/pq/out-zcode/quota-exhausted.txt
python3 -c 'import json,time,sys; json.dump({"inflight":{"pq":{"pid":int(sys.argv[1]),"engine":"zcode","role":"作者","started":time.time()}},"env_retries":{},"verdicts":{},"rounds":{}},open(".factory/pump/state.json","w"))' "$dp"
start_pump
waitfor '! kill -0 "$PUMPPID" 2>/dev/null'; a=$?
tail -1 "$T/pump.out" | grep -q '^叫醒：额度尽'; b=$?
[ $a = 0 ] && [ $b = 0 ] && [ -f .factory/queue/pq/brief.md ]; ok "泵·额度尽退出叫醒且任务书回队" $?
rm -rf .factory/queue .factory/pump _tmp/factory/pq

# 31. 头部写错：指明哪一行；角色或引擎写错叫任务书写错，不叫修好机器
mkdir -p .factory/queue/ph1; printf '角色: 审查\n引擎：zcode\n资源：cpu=0.5 mem=1\n# 任务\n' > .factory/queue/ph1/brief.md
start_pump
waitfor '! kill -0 "$PUMPPID" 2>/dev/null'; a=$?
grep -q '^叫醒：任务书写错' "$T/pump.out" && grep -q '第 1 行' "$T/pump.out"; b=$?
rm -rf .factory/queue .factory/pump
qjob ph2 审查 nosuch 0.5 ""
start_pump
waitfor '! kill -0 "$PUMPPID" 2>/dev/null'; c=$?
grep -q '^叫醒：任务书写错' "$T/pump.out" && grep -q '引擎写错' "$T/pump.out" && ! grep -q '修好机器' "$T/pump.out"; d=$?
rm -rf .factory/queue .factory/pump
qjob ph3 工人 zcode 0.5 ""
start_pump
waitfor '! kill -0 "$PUMPPID" 2>/dev/null'; e=$?
grep -q '^叫醒：任务书写错' "$T/pump.out" && grep -q '角色写错' "$T/pump.out" && ! grep -q '修好机器' "$T/pump.out"; f=$?
rm -rf .factory/queue .factory/pump
mkdir -p .factory/queue/ph0; printf '引擎：zcode\n资源：cpu=0.5 mem=1\n# 任务\n' > .factory/queue/ph0/brief.md
start_pump
waitfor '! kill -0 "$PUMPPID" 2>/dev/null'; g=$?
grep -q '^叫醒：任务书写错' "$T/pump.out" && grep -q '缺 角色：行' "$T/pump.out" && ! grep -q '修好机器' "$T/pump.out"; h=$?
mkdir -p .factory/queue/phok; printf '角色：审查\n资源：cpu=0.5 mem=1。\n# 任务\n' > .factory/queue/phok/brief.md
PYTHONPATH="$H/scripts" python3 -c 'import pump,sys; sys.exit(0 if not pump.parse_brief(".factory/queue/phok/brief.md")["errors"] else 1)'; i=$?
[ $a = 0 ] && [ $b = 0 ] && [ $c = 0 ] && [ $d = 0 ] && [ $e = 0 ] && [ $f = 0 ] && [ $g = 0 ] && [ $h = 0 ] && [ $i = 0 ]; ok "泵·头部/角色/引擎写错：叫醒说哪行，不当作环境失败" $?
rm -rf .factory/queue .factory/pump

# 32. 依赖名写错：马上叫醒写明哪件哪行，不永远留队
qjob pddep 作者 zcode 0.5 "依赖：no-such-dep"
start_pump
waitfor '! kill -0 "$PUMPPID" 2>/dev/null'; a=$?
grep -q '^叫醒：任务书写错' "$T/pump.out" && grep -q '依赖写错' "$T/pump.out" && grep -q 'no-such-dep' "$T/pump.out"; b=$?
[ $a = 0 ] && [ $b = 0 ]; ok "泵·依赖名写错马上叫醒指明原因" $?
rm -rf .factory/queue .factory/pump

# 32b. 依赖已经 fac land 合并：就算 ready.tsv 的旧行划掉了，也算依赖满足，不再等
mkdir -p _tmp/factory/depA
printf 'x	v	factory-depA	0	0	0
' > _tmp/factory/landed.tsv
qjob depB 作者 zcode 0.5 "依赖：depA"
start_pump
waitfor 'grep -q "派：depB" "$T/pump.out" 2>/dev/null'; a=$?
fpid=$(python3 -c 'import json; print(json.load(open(".factory/pump/state.json")).get("inflight",{}).get("depB",{}).get("pid",""))' 2>/dev/null)
stop_pump; killgrp "$fpid"
[ $a = 0 ] && ! grep -q '等依赖 depA' "$T/pump.out"; ok "泵·已合并的依赖算已满足" $?
rm -rf .factory/queue .factory/pump "$CF/leases" _tmp/factory/depA _tmp/factory/depB; rm -f _tmp/factory/landed.tsv

# 33. 闸门拦下（没写退出码）：不是环境失败，叫醒带闸门原话，任务书回队
rm -f .factory/goal.md _tmp/factory/tally.jsonl; commit_factory
qjob pgate 作者 zcode 0.5 ""
start_pump
waitfor '! kill -0 "$PUMPPID" 2>/dev/null'; a=$?
grep -q '^叫醒：目标还没说清' "$T/pump.out" && ! grep -q '^叫醒：环境失败' "$T/pump.out" && [ -f .factory/queue/pgate/brief.md ]; b=$?
awk '/^>/{next} /^<.*>$/{print "写好了"; next} 1' "$H/assets/templates/goal.md" > .factory/goal.md; commit_factory
[ $a = 0 ] && [ $b = 0 ]; ok "泵·闸门退 2 不当环境失败，叫醒原因就是原话且任务书回队" $?
rm -rf .factory/queue .factory/pump

# 33b. 主检出 .factory 不一致这道闸：泵不换场所重派，叫醒原因就是闸门原话
echo x > .factory/pumpgate.tmp
qjob pmismatch 作者 zcode 0.5 ""
start_pump
waitfor '! kill -0 "$PUMPPID" 2>/dev/null'; a=$?
cnt=$(grep -c '^派：pmismatch' "$T/pump.out" 2>/dev/null); cnt=${cnt:-0}
grep -q '^叫醒：主检出的 .factory' "$T/pump.out" && grep -q '没进主线提交' "$T/pump.out" && ! grep -qE '换场所重派|环境失败' "$T/pump.out" && [ "$cnt" = 1 ] && [ -f .factory/queue/pmismatch/brief.md ]; b=$?
rm -f .factory/pumpgate.tmp
[ $a = 0 ] && [ $b = 0 ]; ok "泵·主检出配置不一致退 2：不换场所重派，叫醒原因就是闸门原话" $?
rm -rf .factory/queue .factory/pump

# 34. 永远派不出去（要 99 核，超过本机钉的 4 核）：到派不动时限叫醒，写明哪件为什么
qjob phuge 作者 zcode 99 ""
FAC_PUMP_STUCK_S=1 FAC_PUMP_POLL=0.3 bash "$F" pump > "$T/pump.out" 2>&1 & PUMPPID=$!
waitfor '! kill -0 "$PUMPPID" 2>/dev/null'; a=$?
grep -q '^叫醒：队列派不动' "$T/pump.out" && grep -q 'phuge' "$T/pump.out" && grep -q '放不下' "$T/pump.out"; b=$?
git branch factory/pwt >/dev/null 2>&1; git worktree add "$T/occupied-pwt" factory/pwt >/dev/null 2>&1
qjob pwt 作者 zcode 0.5 ""
start_pump
waitfor '! kill -0 "$PUMPPID" 2>/dev/null'; c=$?
grep -q '^叫醒：工作树建不出' "$T/pump.out" && grep -q 'pwt' "$T/pump.out"; d=$?
git worktree remove --force "$T/occupied-pwt" >/dev/null 2>&1; git branch -qD factory/pwt >/dev/null 2>&1
[ $a = 0 ] && [ $b = 0 ] && [ $c = 0 ] && [ $d = 0 ]; ok "泵·永远派不出去到时限叫醒写明活名和原因" $?
rm -rf .factory/queue .factory/pump _tmp/wt-pwt

# 35. 同名同内容入队两次：在跑时不重派，做完也不跑第二遍
qjob pdup-medium 作者 zcode 0.5 ""
cp .factory/queue/pdup-medium/brief.md "$T/dup.brief"
start_pump
waitfor 'ls "$CF/leases" 2>/dev/null | grep -q "pdup-medium-zcode"'; a=$?
mkdir -p .factory/queue/pdup-medium; cp "$T/dup.brief" .factory/queue/pdup-medium/brief.md
waitfor 'grep -q "重复入队已去掉" "$T/pump.out" 2>/dev/null'; b=$?
stop_pump
cnt=$(grep -c '^派：pdup-medium' "$T/pump.out" 2>/dev/null); cnt=${cnt:-0}
[ $a = 0 ] && [ "$cnt" = 1 ] && [ $b = 0 ]; ok "泵·同名同内容入队两次只派一次" $?
# 派出去后马上出队，不等租约登记：派出那一刻再入队的同名任务书不会被当成原件删掉（负向核对：出队挪回登记以后，红）
pl="$(python3 - "$H" "$PWD" <<'PY' 2>&1
import os, sys; sys.path.insert(0, sys.argv[1] + "/scripts"); import pump
root = sys.argv[2]; q = os.path.join(root, ".factory", "queue", "pq-race"); os.makedirs(q, exist_ok=True)
open(os.path.join(q, "brief.md"), "w").write("角色：作者\n引擎：zcode\n资源：cpu=0.1 mem=0.1\n# 任务\n旧\n")
seen = []
def fake_wait(root_, job, proc, *a, **k):   # 等租约登记的这一刻原件必须已出队；用户此刻改了内容再入队
    seen.append("pre=" + ("present" if os.path.exists(os.path.join(q, "brief.md")) else "absent")); os.makedirs(q, exist_ok=True); open(os.path.join(q, "brief.md"), "w").write("角色：作者\n引擎：zcode\n资源：cpu=0.1 mem=0.1\n# 任务\n新\n"); return True
pump.wait_lease_registered = fake_wait; pump.make_worktree = lambda root_, name: (root_, "")
pump.fac_path = lambda: "/bin/true"; pump.save_state = lambda *a, **k: None
st = {"inflight": {}}; spec = {"name": "pq-race", "role": "作者", "brief": os.path.join(q, "brief.md"), "_engine": "zcode"}
pump.launch(root, "pq-race", spec, st, {})
b = os.path.join(q, "brief.md"); print(" ".join(seen), "left=" + (open(b).read().strip().splitlines()[-1] if os.path.exists(b) else "none"))
PY
)"; rm -rf .factory/queue/pq-race _tmp/factory/pq-race .factory/pump/pq-race.*; has "$pl" 'pre=absent' && has "$pl" 'left=新'; ok "泵·派出那一刻再入队的同名任务书留在队里，不被当成原件删掉 $pl" $?
rm -rf .factory/queue .factory/pump "$CF/leases"

# 35b. 同一轮连派两件也要等租约入账再估下一件：受控假场所 3 核已占 1 核，两件 2 核只起一件
setup_cap_host
sleep 600 & HOLDPID=$!   # 伪造的占用挂在这个占位进程上，不用自检自己的进程号
python3 - "$H" "$HOLDPID" <<'PYL'
import sys,time
sys.path.insert(0,sys.argv[1]+"/scripts")
import placing
pid=int(sys.argv[2])
row={"kind":"worker","cpu":1,"mem":0.2,"pid":pid,"proc_start":placing.process_start(pid),"ts":time.time(),"remote_pid":"","job":"capbusy","engine":"zcode","role":"作者","project":"schedproj","place":"fh","place_type":"host","conn":"fh","group":"fh"}
with placing.lease_lock(): placing.write_lease(row)
PYL
qjob pcap1-slow 作者 zcode 2 ""; qjob pcap2-slow 作者 zcode 2 ""
start_cap_pump 3
waitfor 'ls "$CF/leases" 2>/dev/null | grep -q "pcap.*-slow-zcode"'; a=$?
base=$(pump_settled); wait_pump_settled "$base"; w=$?
cnt=$(grep -c '^派：pcap' "$T/pump.out" 2>/dev/null); cnt=${cnt:-0}
[ "$w" = 0 ] && [ "$cnt" = 1 ] && { [ -f .factory/queue/pcap1-slow/brief.md ] || [ -f .factory/queue/pcap2-slow/brief.md ]; }; b=$?
fpids=$(python3 -c 'import json; print(" ".join(str(x.get("pid","")) for x in json.load(open(".factory/pump/state.json")).get("inflight",{}).values()))' 2>/dev/null)
stop_pump; for fp in $fpids; do killgrp "$fp"; done
[ $a = 0 ] && [ $b = 0 ]; ok "泵·同一轮派活等租约入账，不重复估价超派" $?
kill "$HOLDPID" 2>/dev/null; wait "$HOLDPID" 2>/dev/null
rm -rf .factory/queue .factory/pump "$CF/leases" _tmp/wt-pcap1-slow _tmp/wt-pcap2-slow; clear_cap_host

# 35c. 容量只够 2 件入队 3 件：泵同一时刻最多起 2 个 fac run；第 3 件等第 1 件做完才起；长跑 150 秒不算环境失败
setup_cap_host
qjob cap1-short 作者 zcode 2 "优先：9"; qjob cap2-long 作者 zcode 2 "优先：8"; qjob cap3-short 作者 zcode 2 "优先：7"
: > "$T/capcount"; caproot="$PWD"; t0cap=$(date +%s)
start_cap_pump 4
( while kill -0 "$PUMPPID" 2>/dev/null; do
    cnt=$(ps -eo pgid,args= 2>/dev/null | awk -v root="$caproot/_tmp/wt-cap" 'index($0,"/scripts" "/fac run") && index($0,root) { if (!($1 in seen)) { seen[$1]=1; cnt++ } } END { print cnt+0 }')
    echo "$cnt" >> "$T/capcount"
    sleep 0.2
  done ) & MONCAP=$!
a=1; for i in $(seq 1 600); do kill -0 "$PUMPPID" 2>/dev/null || { a=0; break; }; sleep 0.5; done
wait "$MONCAP" 2>/dev/null || :; t1cap=$(date +%s)
maxcap=$(python3 -c 'import sys; print(max([int(x) for x in open(sys.argv[1]) if x.strip()] or [0]))' "$T/capcount")
python3 - "$T/pump.out" <<'PYO'
import sys
lines=open(sys.argv[1],encoding="utf-8").read().splitlines()
def at(prefix):
    for i,x in enumerate(lines):
        if x.startswith(prefix): return i
    return -1
s1,s2,s3,d1=at("派：cap1-short"),at("派：cap2-long"),at("派：cap3-short"),at("收：cap1-short")
sys.exit(0 if min(s1,s2,s3,d1)>=0 and s1<d1<s3 and s2<s3 else 1)
PYO
ordercap=$?
tail -1 "$T/pump.out" | grep -q '^叫醒：队列空了'; endedcap=$?
! grep -q '环境失败' "$T/pump.out"; noenvcap=$?
[ $a = 0 ] && [ "$maxcap" -le 2 ] && [ $ordercap = 0 ] && [ $endedcap = 0 ] && [ $noenvcap = 0 ] && [ $((t1cap-t0cap)) -ge 140 ]; ok "泵·容量只够 2 件入队 3 件：最多起 2 个，第 3 件等空位，150 秒长跑不算环境失败（峰值 ${maxcap}）" $?
rm -rf .factory/queue .factory/pump "$CF/leases" _tmp/wt-cap1-short _tmp/wt-cap2-long _tmp/wt-cap3-short; clear_cap_host

# 36. 正常做完：环境失败重派名额清零
dp=$(python3 -c 'import subprocess; p=subprocess.Popen(["true"]); p.wait(); print(p.pid)')
mkdir -p _tmp/factory/preset/out-zcode .factory/pump
printf '0' > _tmp/factory/preset/out-zcode/rc; printf '报告\n' > _tmp/factory/preset/out-zcode/stdout.txt
python3 -c 'import json,time,sys; json.dump({"inflight":{"preset":{"pid":int(sys.argv[1]),"engine":"zcode","role":"作者","started":time.time()-0.2}},"env_retries":{"preset":1},"verdicts":{},"rounds":{}},open(".factory/pump/state.json","w"))' "$dp"
start_pump
waitfor '! kill -0 "$PUMPPID" 2>/dev/null'; a=$?
python3 -c 'import json; sys=__import__("sys"); sys.exit(0 if "preset" not in json.load(open(".factory/pump/state.json")).get("env_retries",{}) else 1)'; b=$?
[ $a = 0 ] && [ $b = 0 ]; ok "泵·活正常做完重派名额清零" $?
rm -rf .factory/queue .factory/pump _tmp/factory/preset

# 37. 作者重新交活：清掉上一轮 YES 和旧待合并行，不带进这一轮
dp=$(python3 -c 'import subprocess; p=subprocess.Popen(["true"]); p.wait(); print(p.pid)')
mkdir -p _tmp/factory/pre/out-zcode .factory/pump .factory/queue
printf '0' > _tmp/factory/pre/out-zcode/rc; printf '报告\n' > _tmp/factory/pre/out-zcode/stdout.txt
printf '1	pre
' > .factory/queue/ready.tsv
python3 -c 'import json,time,sys; json.dump({"inflight":{"pre":{"pid":int(sys.argv[1]),"engine":"zcode","role":"作者","started":time.time()-0.2}},"env_retries":{},"verdicts":{"pre":{"验收":"YES"}},"rounds":{}},open(".factory/pump/state.json","w"))' "$dp"
start_pump
waitfor '! kill -0 "$PUMPPID" 2>/dev/null'; a=$?
! grep -q '	pre' .factory/queue/ready.tsv 2>/dev/null; b=$?
python3 -c 'import json; sys=__import__("sys"); sys.exit(0 if not json.load(open(".factory/pump/state.json")).get("verdicts",{}).get("pre") else 1)'; c=$?
[ $a = 0 ] && [ $b = 0 ] && [ $c = 0 ]; ok "泵·返工后清旧结论和旧待合并行" $?
rm -rf .factory/queue .factory/pump _tmp/factory/pre

# 38. 上一轮旧结论不算这一轮：旧 YES 不能进 ready，也不许误写旧 NO 的轮次
dp=$(python3 -c 'import subprocess; p=subprocess.Popen(["true"]); p.wait(); print(p.pid)')
mkdir -p _tmp/factory/stale-审查/out-devin .factory/pump .factory/queue
printf '0' > _tmp/factory/stale-审查/out-devin/rc; printf '报告\n结论：YES\n' > _tmp/factory/stale-审查/out-devin/stdout.txt
touch_rel -20 _tmp/factory/stale-审查/out-devin/rc
python3 -c 'import json,time,sys; json.dump({"inflight":{"stale-审查":{"pid":int(sys.argv[1]),"engine":"devin","role":"审查","started":time.time()}},"env_retries":{},"verdicts":{},"rounds":{}},open(".factory/pump/state.json","w"))' "$dp"
FAC_PUMP_STUCK_S=5 FAC_PUMP_POLL=0.3 bash "$F" pump > "$T/pump.out" 2>&1 & PUMPPID=$!
waitfor '! kill -0 "$PUMPPID" 2>/dev/null'; w=$?
stop_pump
[ $w = 0 ] && [ ! -e .factory/queue/ready.tsv ] && ! grep -q '双 YES' "$T/pump.out"; a=$?
python3 -c 'import json; sys=__import__("sys"); d=json.load(open(".factory/pump/state.json")); sys.exit(0 if not d.get("rounds",{}) and not d.get("verdicts",{}) else 1)'; b=$?
[ $a = 0 ] && [ $b = 0 ]; ok "泵·上一轮旧结论不算这一轮" $?
rm -rf .factory/queue .factory/pump _tmp/factory/stale-审查

# 38b. 返工途中上一轮审查才结束：旧 YES/NO 都不算新一轮；同名同文的审查任务书不被去掉，审查要重派第二次
mkdir -p .factory/queue/prace
printf '角色：作者\n引擎：zcode\n资源：cpu=0.5 mem=1\n# 任务\n' > .factory/queue/prace/brief.md
printf '角色：验收\n资源：cpu=0.5 mem=1\n# 验\n' > .factory/queue/prace/accept.md
printf '角色：审查\n资源：cpu=0.5 mem=1\n# 审\n' > .factory/queue/prace/review.md
start_pump
waitfor '! kill -0 "$PUMPPID" 2>/dev/null'; a=$?
cp "$T/pump.out" "$T/prace1.out"
grep -q '^叫醒：验收 NO' "$T/prace1.out"; b=$?
qjob prace 作者 zcode 0.5 ""
start_pump
waitfor 'grep -q "	prace" .factory/queue/ready.tsv 2>/dev/null' 240; c=$?
stop_pump
cnt=$(cat "$T/prace1.out" "$T/pump.out" 2>/dev/null | grep -c '^派：prace-审查'); cnt=${cnt:-0}
grep -q '上一轮审查结果' "$T/pump.out"; d=$?
[ $a = 0 ] && [ $b = 0 ] && [ $c = 0 ] && [ "$cnt" = 2 ] && [ $d = 0 ]; ok "泵·返工途中旧评审结果不算，审查重派第二次" $?
rm -rf .factory/queue .factory/pump "$CF/leases" _tmp/wt-prace

# 38c. 旧审查在返工还没交时就先结束：也不能把上一轮 NO 叫醒/记一轮
mkdir -p .factory/queue/prearly
printf '角色：作者\n引擎：zcode\n资源：cpu=0.5 mem=1\n# 任务\n' > .factory/queue/prearly/brief.md
printf '角色：验收\n资源：cpu=0.5 mem=1\n# 验\n' > .factory/queue/prearly/accept.md
printf '角色：审查\n资源：cpu=0.5 mem=1\n# 审\n' > .factory/queue/prearly/review.md
start_pump
waitfor '! kill -0 "$PUMPPID" 2>/dev/null'; a=$?
grep -q '^叫醒：验收 NO' "$T/pump.out"; b=$?
qjob prearly 作者 zcode 0.5 ""
start_pump
waitfor 'grep -q "	prearly" .factory/queue/ready.tsv 2>/dev/null' 240; c=$?
stop_pump
cnt=$(grep -c '^派：prearly-审查' "$T/pump.out" 2>/dev/null); cnt=${cnt:-0}
grep -q '上一轮审查结果' "$T/pump.out"; d=$?
! grep -q '^叫醒：审查 NO' "$T/pump.out"; e=$?
[ $a = 0 ] && [ $b = 0 ] && [ $c = 0 ] && [ "$cnt" = 1 ] && [ $d = 0 ] && [ $e = 0 ]; r=$?; [ $r = 0 ] || { echo "--38c $a$b$c cnt=$cnt $d$e--"; cat "$T/pump.out"; cat .factory/queue/ready.tsv 2>/dev/null; }
ok "泵·旧审查先于返工交活结束也不叫醒不记轮" $r
rm -rf .factory/queue .factory/pump "$CF/leases" _tmp/wt-prearly

# 38d. 旧审查在两次泵之间的空档结束：返工已排队，泵重起先收旧结果也不能算新一轮
mkdir -p .factory/queue/pgap
printf '角色：作者\n引擎：zcode\n资源：cpu=0.5 mem=1\n# 任务\n' > .factory/queue/pgap/brief.md
printf '角色：验收\n资源：cpu=0.5 mem=1\n# 验\n' > .factory/queue/pgap/accept.md
printf '角色：审查\n资源：cpu=0.5 mem=1\n# 审\n' > .factory/queue/pgap/review.md
start_pump
waitfor '! kill -0 "$PUMPPID" 2>/dev/null'; a=$?
grep -q '^叫醒：验收 NO' "$T/pump.out"; b=$?
qjob pgap 作者 zcode 0.5 ""
waitfor 'ls _tmp/factory/pgap-审查/out-*/rc >/dev/null 2>&1' 240   # 返工一排队旧审查就在空档里结束，不靠固定 sleep
start_pump
waitfor 'grep -q "	pgap" .factory/queue/ready.tsv 2>/dev/null' 240; c=$?
stop_pump
cnt=$(grep -c '^派：pgap-审查' "$T/pump.out" 2>/dev/null); cnt=${cnt:-0}
grep -q '上一轮审查结果' "$T/pump.out"; d=$?
! grep -q '^叫醒：审查 NO' "$T/pump.out"; e=$?
[ $a = 0 ] && [ $b = 0 ] && [ $c = 0 ] && [ "$cnt" = 1 ] && [ $d = 0 ] && [ $e = 0 ]; ok "泵·旧审查在起泵空档结束也不算新一轮" $?
rm -rf .factory/queue .factory/pump "$CF/leases" _tmp/wt-pgap _tmp/factory/pgap.gap

# 39. 待合并表：重复的划掉，fac land 合过的划掉，不再拿旧行叫醒
mkdir -p .factory/queue _tmp/factory; rts=$(date +%s); printf '%s\tj1\n%s\tj1\n%s\tj2\n%s\tj3\n' "$rts" "$rts" "$rts" "$rts" > .factory/queue/ready.tsv
printf 'x	v	factory-j1	0	0	0
' > _tmp/factory/landed.tsv
start_pump
waitfor '! kill -0 "$PUMPPID" 2>/dev/null'; a=$?; stop_pump
! grep -q '	j1' .factory/queue/ready.tsv && [ "$(grep -c '	j2' .factory/queue/ready.tsv)" = 1 ] && ! grep -q '^叫醒：该合一批' "$T/pump.out"; b=$?
[ $a = 0 ] && [ $b = 0 ]; ok "泵·待合并表去重并划掉已合并" $?

# 40. 单实例锁：第二个泵说明已有泵并退出，不重复派（39 留下的 .factory/pump 先清，不然 waitfor 立刻返回、第二个泵抢到锁）
rm -rf .factory/queue .factory/pump
qjob plock 作者 zcode 99 ""
start_pump
waitfor '[ -f .factory/pump/state.json ]'
FAC_PUMP_POLL=0.3 bash "$F" pump > "$T/pump2.out" 2>&1; a=$?
grep -q '已有泵在跑' "$T/pump2.out"; b=$?
stop_pump
[ "$a" = 2 ] && [ $b = 0 ]; ok "泵·单实例锁拦住第二个泵" $?
rm -rf .factory/queue .factory/pump

# 41. 自己起的子进程用 waitpid/poll 判活：僵尸不依赖 /proc 也不会被当成活着
python3 - "$H" <<'PYZ'
import os,subprocess,sys,time
sys.path.insert(0,sys.argv[1]+"/scripts")
import pump
p=subprocess.Popen(["true"]); time.sleep(0.2)
zombie=pump.child_or_process_alive({"pid":p.pid},{p.pid:p})
reused=pump.child_or_process_alive({"pid":os.getpid(),"proc_start":"不是这个启动时间"},{})
nostart=pump.child_or_process_alive({"pid":os.getpid()},{})
sys.exit(0 if not zombie and not reused and not nostart else 1)
PYZ
ok "泵·自己起的子进程用 waitpid 判活" $?

# 42. 作者活不是泵起的：从派工账认出作者那家；验收审查任务书就算写了它，也换一家
printf '{"t":"x","job":"pm-ext","engine":"zcode","role":"作者","br":"factory-pm-ext","ver":"x"}
' >> _tmp/factory/tally.jsonl
qjob pm-ext-审查 审查 zcode 0.5 ""
start_pump
waitfor 'grep -q "派：pm-ext-审查" "$T/pump.out" 2>/dev/null'; a=$?
stop_pump
grep -q '派：pm-ext-审查（devin' "$T/pump.out"; b=$?
[ $a = 0 ] && [ $b = 0 ]; ok "泵·验收审查自带引擎行也避开作者那家" $?
rm -rf .factory/queue .factory/pump "$CF/leases"

# 43. 没写结论/判不了：当没过叫醒并记一轮
qjob pinc 审查 zcode 0.5 ""
start_pump
waitfor '! kill -0 "$PUMPPID" 2>/dev/null'; a=$?
grep -q '^叫醒：审查 判不了' "$T/pump.out"; b=$?
python3 -c 'import json; sys=__import__("sys"); sys.exit(0 if json.load(open(".factory/pump/state.json")).get("rounds",{}).get("pinc")==1 else 1)'; c=$?
[ $a = 0 ] && [ $b = 0 ] && [ $c = 0 ]; ok "泵·判不了当没过叫醒" $?
rm -rf .factory/queue .factory/pump

# 43b. 报告第一行写着别的轮的轮次（这一轮发的是 r1-*），末尾“结论：YES”：泵走 round_result 读结论，记判不了叫醒，不记 YES、不进待合并
#      （负向核对：read_outcome 退回自己解析 stdout.txt，读到 YES，泵到时限才退、没叫醒，红）
qjob pround-审查 审查 zcode 0.5 ""
start_pump
waitfor '! kill -0 "$PUMPPID" 2>/dev/null'; a=$?; stop_pump
grep -q '^叫醒：审查 判不了' "$T/pump.out" && ! grep -q '^收：pround' "$T/pump.out" && [ ! -s .factory/queue/ready.tsv ]; b=$?
python3 -c 'import json,sys; v=json.load(open(".factory/pump/state.json")).get("verdicts",{}).get("pround",{}); sys.exit(0 if v.get("审查")!="YES" else 1)'; c=$?
[ $a = 0 ] && [ $b = 0 ] && [ $c = 0 ]; ok "泵·报告写着别的轮的轮次：这一轮记判不了叫醒，不记 YES" $?
rm -rf .factory/queue .factory/pump

# 44. 队列信号去抖：连续改写不空转（loops 有界；去掉去抖会涨几个数量级）
qjob pdeb 作者 zcode 99 ""
start_pump
wait_pump_settled 0; w0=$?
l0=$(python3 -c 'import json; print(json.load(open(".factory/pump/state.json")).get("loops",0))')
for i in $(seq 1 20); do touch .factory/queue/pdeb/brief.md; sleep 0.05; done
base=$(pump_settled); wait_pump_settled "$base"; w1=$?
l1=$(python3 -c 'import json; print(json.load(open(".factory/pump/state.json")).get("loops",0))')
stop_pump
[ $w0 = 0 ] && [ $w1 = 0 ] && [ $((l1-l0)) -lt 30 ]; ok "泵·队列信号去抖不空转" $?
rm -rf .factory/queue .factory/pump

# 45. 新项目还没 fac init 时选人：装在本机的两家工人也算候选；fac next 自建/缺 tally 都输出第一个词就是工人名
rm -rf _tmp/factory
save_engines="$FAC_ENGINES"; unset FAC_ENGINES
pick="$(bash "$F" next 作者 2>/dev/null | awk '{print $1}')"
printf 'x\n' > _tmp/factory/tally.jsonl; chmod 000 _tmp/factory/tally.jsonl
pick2="$(bash "$F" next 作者 2>/dev/null | awk '{print $1}')"
chmod 600 _tmp/factory/tally.jsonl
export FAC_ENGINES="$save_engines"
isengine() { case "$1" in ''|*[!A-Za-z0-9_-]*) return 1;; esac; [ -x "$CF/engines/$1" ] || [ -x "$H/scripts/engines/$1" ]; }   # 选谁看机器上装了几家，只要求是真有启动脚本的工人名
isengine "$pick" && isengine "$pick2"; ok "泵·新项目首次选人不会选成说明文字" $?

rm -f .factory/goal.md .factory/config
export FAC_ENGINES="enga engb"

cd "$T/rb" 2>/dev/null || cd "$H"
rm -f "$CF/places" "$CF/migrate" "$CF/policy" "$CF/ext/remote.sh"; rm -rf "$CF/probe" "$CF/leases"
printf 'ph host fh
' > "$CF/places"   # health 的授权提示要有一处场所可问；调度段落用完的清掉

# 9. fac health 提示有没问过的授权，退出码不变
rm -f "$HOME/.config/factory/migrate" "$HOME/.config/factory/policy"
bash "$F" health > "$T/o" 2>&1; rc1=$?; grep -q '授权还没问过' "$T/o"; a=$?
PL --grant code-to-colab=no >/dev/null 2>&1; PL --grant code-to-kaggle=no >/dev/null 2>&1; PL --grant fake-as-machine=no >/dev/null 2>&1; PL --grant code-to-fake-cloud=no >/dev/null 2>&1   # 后两个是假插件 meta 声明的键
for w in devin zcode agy codex pi dsh; do PL --grant "$w * 先问" >/dev/null 2>&1; done   # 工人清单里有 dsh，它也要记一笔才不再提示
bash "$F" health > "$T/o2" 2>&1; rc2=$?; ! grep -q '授权还没问过' "$T/o2"; b=$?
[ "$a" = 0 ] && [ "$b" = 0 ] && [ $rc1 = $rc2 ]; ok "fac health 提示没问过的授权，写全后不再提示，退出码不变" $?
rm -f "$HOME/.config/factory/places" "$HOME/.config/factory/hosts" "$HOME/.config/factory/migrate" "$HOME/.config/factory/policy"; rm -rf "$HOME/.config/factory/probe"

# 公开仓库和本机配置的边界：本机登记过的机器名、ssh 地址、会话号，不许出现在仓库跟踪的文件里（CI 上没有本机登记，自然过）
RH="$(python3 -c 'import os,pwd; print(pwd.getpwuid(os.getuid()).pw_dir)')"; RC="$RH/.config/factory"
pw="$( { cat "$RC/hosts" "$RC/places" 2>/dev/null | grep -v '^#' | awk '{print $1; print $2; print $3}' | tr ',' '\n'
  for h in $(cat "$RC/hosts" "$RC/places" 2>/dev/null | grep -v '^#' | awk '{print $1; print $3}'); do ssh -G "$h" 2>/dev/null | awk '$1=="hostname"||$1=="user"{print $2}'; done; } | grep -E '.{6,}' | grep -vxE 'devin|zcode|local|host|shared|batch|colab|kaggle|ubuntu|root|localhost|[a-z-]+=[a-z]+' | sort -u)"
hit=""; [ -n "$pw" ] && hit="$(git -C "$H" grep -nIF -f <(printf '%s\n' "$pw") -- . 2>/dev/null | head -3)"
[ -z "$hit" ] || echo "$hit" | sed 's/^/    /'; [ -z "$hit" ]; ok "仓库里没有本机登记的机器名、地址、会话号" $?

# README 不写自检项数：每加一条用例就得改两份 README，各分支一起改必冲突（巡园台账新9）。项数只在自检输出里
! grep -qE '[0-9]+ 项全过|All [0-9]+ checks' "$H/README.md" "$H/README.en.md"; ok "README 不写自检项数，项数只看自检输出" $?
shims1="$(command -v npm);$(command -v curl);$(command -v ssh)"
[ "$shims0" = "$T/bin/npm;$T/bin/curl;$T/bin/ssh" ] && [ "$shims1" = "$shims0" ]; ok "自检全程 PATH 上的 npm/curl/ssh 都是替身" $?
# 计数守卫：ok 每调一次打一行“过/没过”，也往 SC_LINES 记一笔，两个数要相等。不等就是计数被冲掉了——ok 在子 shell（$( )、管道、( ) 里）里调，
# 或者哪条用例拿 n 当了临时变量——那以后没过的也不让整份变红（真出过：打了 362 行，结尾只报 113 项）。不等当没过
scl="$(wc -l < "$SC_LINES" | tr -d ' ')"; [ "$scl" = "$n" ]; r=$?
[ $r = 0 ] || { echo "  没过 自检计数：ok 打了 ${scl} 行“过/没过”，n 只记了 ${n}（有 ok 在子 shell 里调，或哪条用例拿 n 当了临时变量）"; bad=1; SC_FAILS=$((SC_FAILS+1)); }
# 两样都得干净：ok 记的 SC_FAILS，和几处直接写 bad=1 的；bad 被哪条用例改成别的值（例：bad=""）也当没过，不放过
echo "== 共 $n 项，$([ "$SC_FAILS" = 0 ] && [ "$bad" = 0 ] && echo 全过 || echo "有没过的（ok 记了 $SC_FAILS 项，bad=${bad}）")"; [ "$SC_FAILS" = 0 ] && [ "$bad" = 0 ]
