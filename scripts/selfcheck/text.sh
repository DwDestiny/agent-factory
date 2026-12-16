echo "== 文字"
# 跨平台写法：只在 Linux 的 GNU 工具、bash 4/5 下对、macOS 自带的 bash 3.2 和 BSD 工具下不对的写法，一条条登记在 scripts/portability.py，自检扫全仓库。
# 挨了新坑先登记再修；一时改不了的写进 scripts/portability.allow，名单只许减：名单外的新命中红，名单里已经不命中的行也红
port="$(python3 "$H/scripts/portability.py" "$H" 2>&1)"; rc=$?
[ $rc = 0 ]; ok "脚本不用 macOS 自带的 bash 3.2 和 BSD 工具下不对的写法（登记表 scripts/portability.py，名单 scripts/portability.allow）$port" $?
python3 "$H/scripts/portability.py" --selftest "$H/scripts/fac" 2>&1; ok "跨平台登记表负向核对：往 scripts/fac 的副本里插一条 bash 3.2 没有的写法就红，报错里写了正确写法；名单按文件、规则、指纹认，行号只是提示（写错了照样过）；名单一条只放行一处（照抄名单内的那一行，副本照红）；.md 第二段 bash 代码块里的也红（第一段关上以后曾经整段不扫）；登记表补的几样（case 落到下一支的两种写法、typeset 的变量引用、touch 的 --date、sed 的 --in-place 和 -i 带空后缀）各写一行都报；引号里、echo 后面说的 sed -i、date -d 这些不报，真跑的（sh -c 后面、命令替换里的）照报；.py 里当参数名、变量名、键名用的 timeout（判空、赋默认值那种写法）不报，嵌在字符串里要到 shell 里跑的 timeout 命令照报，带引号的 timeout 单独成一个元素的、字符串只装了个 timeout 再往下拼的也报；补 PATH 兜底只认 shell 脚本代码行里那一种固定写法，注释里、python 和 markdown 里写的都不算，timeout 照红" $?
bash -n "$H/fac" && bash -n "$H/scripts/fac" && bash -n "$H/scripts/update.sh" && bash -n "$H/scripts/verify-check.sh" && ( for e in "$H"/scripts/engines/*; do [ -x "$e" ] || continue; bash -n "$e" || exit 1; done ); ok "fac 语法" $?
hp=0; for i in $(seq 1 20); do (set -o pipefail; bash "$H/fac" help | grep -q 'fac add') || hp=$((hp+1)); done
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
open(p, "w").write("角色：作者\n引擎：zcode 自检\n资源：cpu=1 mem=1\n需要：node\n需要：java\n# 任务\n")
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
own=os.path.realpath(os.path.join(sys.argv[1],".factory"))   # 本仓库自己的检出不算工厂项目，同一台机器上的另一份克隆（里面有 scripts/fac）也不算
for dp,ds,fs in os.walk(sys.argv[2]):
    if dp.count(os.sep)-sys.argv[2].rstrip("/").count(os.sep)>=3: ds[:]=[]   # 只看三层，同 find -maxdepth 3
    for d in ds:
        if d == ".factory": p = os.path.realpath(os.path.join(dp, d)); p != own and not os.path.isfile(os.path.join(dp, "scripts", "fac")) and print(os.path.basename(os.path.dirname(p)))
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

# 借用别家平台机器的接法不进公开仓库，只放本机插件：仓库里（不含 _tmp、.git，和 .factory 下被忽略的运行日志 pump、queue）出现这些词就红。词拆开拼，守卫自己不能带着它们
dw=devin; leak="$(grep -rnIiE --exclude-dir=_tmp --exclude-dir=.git --exclude-dir=pump --exclude-dir=queue -- "${dw}-box|${dw}-agent|cloud""-slots|${dw} ssh|${dw} --cloud|云端""位" "$H" | cut -c1-120)"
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
