echo "== 开工流程（fac start 一次一步、关口三处同一函数、同家验收）"
export FAC_NONINTERACTIVE=1
# 这一节从公共夹具接着来：HOME 是假的，PATH 里有替身 gh，git 全局署名配好。
# 新项目都建在 $T/st 下，不受公共夹具那个老项目标记的影响。
SK="$H/scripts/start.py"
runf() { env -u FAC_INTERNAL "$@"; }
jget() { python3 - "$1" "$2" <<'PYJ'
import json,sys
try:
    d=json.load(open(sys.argv[1],encoding="utf-8"))
except Exception:
    print("badjson"); sys.exit(0)
for x in d.get("steps",[]):
    if x.get("id")==sys.argv[2]:
        print(x.get("status",""), x.get("detail",""), x.get("summary",""), x.get("evidence",""), x.get("warning",""))
        break
else: print("missing")
PYJ
}
jnext() { python3 -c 'import json,sys
try: d=json.load(open(sys.argv[1],encoding="utf-8"))
except Exception: print("badjson"); sys.exit(0)
print(d.get("next",""))' "$1"; }
jtier() { python3 -c 'import json,sys
try: d=json.load(open(sys.argv[1],encoding="utf-8"))
except Exception: print("badjson"); sys.exit(0)
print(d.get("tier",""))' "$1"; }
np() { local n="$1"; mkdir -p "$T/st"; git init -q --bare "$T/st/$n.git"; git clone -q "$T/st/$n.git" "$T/st/$n" 2>/dev/null || return 1; cd "$T/st/$n" || exit 2
  printf '_tmp/\n' > .gitignore; git add -A; git commit -qm init; git push -q origin HEAD:main; git fetch -q origin; }
addverify() { mkdir -p .agents/skills; cp -r "$T/r/.agents/skills/verify-x" .agents/skills/; }
addland() { mkdir -p .factory; printf 'FAC_CHECK=true\nFAC_UI=no\n' > .factory/config
  cat > .factory/land <<'E'
#!/usr/bin/env bash
git -C "$1" push -q origin "HEAD:main"
E
  chmod +x .factory/land; }
addgoal() { cat > .factory/goal.md <<'E'
# 目标：把一件小事做顺

## 给谁用
想试工厂的人

## 他现在怎么办
手工一步步来

## 走一遍
打开就能用

## 怎么算成
走通一遍

## 不做什么
别的

## 走歪了会怎样
坏掉

## 受什么限制
无

## 先这么假设
无

## 换家复述
讲得对

## 用户点头
- 2026-12-16：用户说“就这样开工”
E
}
addvers() { cat > .factory/versions.md <<'E'
# 版本规划：试跑

| 版本 | 发完谁能做成什么 | 含哪几件 | 怎样算完 | 状态 |
|---|---|---|---|---|
| v1 | 能用 | 1 | 走通 | 在做 |
E
}
skill_ver_copy() {  # skill_ver_copy <隔离目录> <版本号>：拷一份自检 skill 并在副本 SKILL.md 里写指定版本，真工作树不动
  local dst="$1" ver="$2"
  { mkdir -p "$dst" && cp -a "$H/scripts" "$H/assets" "$H/references" "$H/.agents" "$dst/" && cp "$H/SKILL.md" "$dst/SKILL.md" && \
    python3 - "$dst/SKILL.md" "$ver" <<'PYVER'
import re, sys
p, ver = sys.argv[1], sys.argv[2]
t = open(p, encoding="utf-8").read()
n = re.sub(r"^> [0-9][^ ]* ", "> %s " % ver, t, count=1, flags=re.M)
if not re.search(r"^> %s " % re.escape(ver), n, re.M):
    raise SystemExit("isolated SKILL.md version not changed")
open(p, "w", encoding="utf-8").write(n)
PYVER
  } || return 1
}
# 这一节自己的假工人：M2 探活回一句话；P6 作者真改文件并提交；验收写 verdict；审查判 YES
for nm in waga wagb; do cat > "$EN/$nm" <<'E'
#!/usr/bin/env bash
sleep 0.05
job="$(basename "$(dirname "$3")")"
printf '报告 %s\n结论：YES\n' "$job" > "$3/stdout.txt"
case "$job" in
  start-m2) : ;;
  *-验收)
    [ ! -e "@BAD@-验收" ] || sn=NOT_
    tok="$(sed -n 's/^轮次：//p' "$2" | head -1)"
    mkdir -p "$1/_tmp/evidence"
    { printf "${sn:-}"'VERIFIED\n轮次：%s\n体检：0\n跳过的地图行：无\n' "$tok"; } > "$1/_tmp/evidence/verdict"
    echo 步骤 > "$1/_tmp/evidence/1.txt" ;;
  *-审查) [ ! -e "@BAD@-审查" ] || printf '有中等问题\n结论：NO\n' > "$3/stdout.txt" ;;
  start-trial|start-trial-[0-9]*) [ ! -e @BAD@ ] || { echo 坏了 >&2; echo 1 > "$3/rc"; exit 1; }; [ ! -e "@BAD@-slow" ] || sleep 4; echo 开工试跑 > "$1/START-TRIAL.md"; git -C "$1" add -A; git -C "$1" -c user.name=t -c user.email=t@example.invalid commit -qm 试跑 ;;
  verifier) mkdir -p "$1/.agents/skills"; cp -r @VSRC@ "$1/.agents/skills/"; git -C "$1" add -A; git -C "$1" -c user.name=t -c user.email=t@example.invalid commit -qm '验收 skill' ;;
  *) echo "开工试跑 $job" > "$1/start-$job.txt"; git -C "$1" add -A; git -C "$1" -c user.name=t -c user.email=t@example.invalid commit -qm "$job 作者改动" ;;
esac
echo 0 > "$3/rc"; exit 0
E
sed "s#@VSRC@#'$T/r/.agents/skills/verify-x'#; s#@BAD@#$T/st/bad#g" "$EN/$nm" > "$EN/$nm.t" && mv "$EN/$nm.t" "$EN/$nm"; chmod +x "$EN/$nm"; done

# ---------- A1 空仓库 fac add：不收、没登记、说清第一步、退出码固定 78 ----------
# 负向核对：queue_add 不调 gate_job 时这件会放进队列并返回 0，红
np a1; mkdir -p _tmp/factory/a1j; printf '角色：作者\n引擎：waga 自检\n资源：cpu=0.1 mem=0.1\n地盘：start/a1/**\n预估：20 分 100 行\n\n# 任务\n' > _tmp/factory/a1j/brief.md
rm -rf "$HOME/.config/factory/start" "$HOME/.config/factory/dispatch"
runf env FAC_ENGINES=waga bash "$F" add a1j > "$T/a1.out" 2>&1; a=$?
has "$(cat "$T/a1.out")" '开工流程没过' && has "$(cat "$T/a1.out")" 'M2' && has "$(cat "$T/a1.out")" 'fac start' && has "$(cat "$T/a1.out")" '不能写理由绕过' && [ ! -e .factory/queue/a1j/brief.md ] && ! grep -qx "$PWD" "$HOME/.config/factory/dispatch/projects" 2>/dev/null && [ ! -e .factory/queue/a1j ]; b=$?
[ "$a" = 78 ] && [ "$b" = 0 ]; r=$?; [ $r = 0 ] || echo "--a1 rc=$a b=$b-- $(cat "$T/a1.out")"
ok "A1 空仓库 fac add 不收、没进队列、没登记调度室、说清第一步和 fac start；退出码固定 78" $r

# ---------- T05 _tmp/ 已被 Git 追踪：P1 明确说“已被 Git 追踪”并给 git rm -r --cached _tmp 解绑命令；解绑提交后 P1 过 ----------
# 负向核对：只报“_tmp 没被忽略”不给被追踪原因与解绑命令时，第一条红；解绑后 check-ignore 恢复为 0，第二条绿
np t05
mkdir -p _tmp/factory
printf '{}\n' > _tmp/factory/start.json
printf '_tmp/\n' >> .git/info/exclude
git add -f _tmp/factory/start.json && git commit -qm '误提交 _tmp' && git push -q origin HEAD:main
runf env FAC_ENGINES='waga wagb' bash "$F" start --json > "$T/t05.1" 2>&1; a=$?
python3 - "$T/t05.1" <<'PYT05'
import json,sys
d=json.load(open(sys.argv[1],encoding="utf-8"))
p1=[s for s in d.get("steps",[]) if s.get("id")=="P1"][0]
text=" ".join([p1.get("detail",""),p1.get("todo","")," ".join(p1.get("evidence",[]))])
assert p1.get("status")=="failed", p1
assert "已被 Git 追踪" in text, text
assert "_tmp/factory/start.json" in text, text
assert "git rm -r --cached _tmp" in text, text
PYT05
b=$?
git rm -r --cached _tmp >/dev/null && git commit -qm '解除 _tmp 追踪' && git push -q origin HEAD:main
runf env FAC_ENGINES='waga wagb' bash "$F" start --json > "$T/t05.2" 2>&1
python3 - "$T/t05.2" <<'PYT05B'
import json,sys
d=json.load(open(sys.argv[1],encoding="utf-8"))
p1=[s for s in d.get("steps",[]) if s.get("id")=="P1"][0]
assert p1.get("status")=="passed", p1
PYT05B
c=$?
[ "$a" = 1 ] && [ "$b" = 0 ] && [ "$c" = 0 ]; r=$?
[ $r = 0 ] || { echo "--t05 a=$a b=$b c=$c--"; cat "$T/t05.1" "$T/t05.2"; }
ok "T05 _tmp 已被 Git 追踪：.git/info/exclude 已写 _tmp/ 但 _tmp/factory/start.json 被追踪时，P1 明确报“已被 Git 追踪”并列出样本、给出 git rm -r --cached _tmp；执行并提交后重跑 P1 通过" $r
cd "$T/r" || exit 2

# ---------- A2 假工人从空仓库 fac start 一步一步到 P6 过，全过后 fac add 收 ----------
# 负向核对：每次把后面几步一起打出来（不只提示一步）红；P6 不真跑只写 passed 的假象，靠现实证据那条红
np a2; addland
git add -A; git commit -qm land; git push -q origin HEAD:main; git fetch -q origin
export FAC_COMMANDS=off
runf env FAC_ENGINES='waga wagb' bash "$F" start > "$T/a2.1" 2>&1; a=$?
has "$(cat "$T/a2.1")" '停在 P3' && has "$(cat "$T/a2.1")" 'fac goal' && ! has "$(cat "$T/a2.1")" '停在 P4' && ! has "$(cat "$T/a2.1")" 'P6'; b=$?
[ $a = 1 ] && [ $b = 0 ]; r=$?; [ $r = 0 ] || { echo "--a2 step1 a=$a b=$b--"; cat "$T/a2.1"; }
ok "A2 开工流程每次只提示第一步：没写目标时停在 P3，不说后面的" $r
addgoal; git add -A; git commit -qm goal; git push -q origin HEAD:main; git fetch -q origin
runf env FAC_ENGINES='waga wagb' bash "$F" start > "$T/a2.2" 2>&1; a=$?
has "$(cat "$T/a2.2")" '停在 P4' && ! has "$(cat "$T/a2.2")" '停在 P5' && ! has "$(cat "$T/a2.2")" 'P6'; b=$?
[ $a = 1 ] && [ $b = 0 ]; r=$?; [ $r = 0 ] || { echo "--a2 step2 a=$a b=$b--"; cat "$T/a2.2"; }
ok "A2 目标补上后停在 P4（这一版做什么），不往后跳" $r
# 版本写好还没提交：停在 P5，先叫提交并推上主线（给出整条命令），不叫派工人；模板给绝对路径。负向核对：去掉 unpushed_factory，直接叫 fac verifier，红
has "$(cat "$T/a2.2")" "照 $(cd "$H" && pwd -P)/assets/templates/plan/versions.md" || has "$(cat "$T/a2.2")" "照 $H/assets/templates/plan/versions.md"; c=$?
addvers; runf env FAC_ENGINES='waga wagb' bash "$F" start > "$T/a2.2b" 2>&1; a=$?
has "$(cat "$T/a2.2b")" '停在 P5' && has "$(cat "$T/a2.2b")" 'git push origin HEAD:main' && ! has "$(cat "$T/a2.2b")" 'fac verifier'; b=$?
[ $a = 1 ] && [ $b = 0 ] && [ $c = 0 ]; r=$?; [ $r = 0 ] || { echo "--a2 push a=$a b=$b c=$c--"; cat "$T/a2.2b"; }
ok "A2 .factory 写好没推上主线：先叫提交推送再派工人；模板给绝对路径" $r
git add -A; git commit -qm versions; git push -q origin HEAD:main; git fetch -q origin
runf env FAC_ENGINES='waga wagb' bash "$F" start > "$T/a2.3" 2>&1; a=$?
has "$(cat "$T/a2.3")" '停在 P5' && has "$(cat "$T/a2.3")" 'fac verifier' && ! has "$(cat "$T/a2.3")" '停在 P6'; b=$?
[ $a = 1 ] && [ $b = 0 ]; r=$?; [ $r = 0 ] || { echo "--a2 step3 a=$a b=$b--"; cat "$T/a2.3"; }
ok "A2 版本补上后停在 P5（验收手段），不往后跳" $r
addverify; git add -A; git commit -qm verify; git push -q origin HEAD:main; git fetch -q origin
runf env FAC_ENGINES='waga wagb' bash "$F" start --json > "$T/a2.4" 2>&1; a=$?
jc="$(jnext "$T/a2.4")"; m6="$(jget "$T/a2.4" P6)"; has "$m6" 'passed'; b=$?
r=0
[ $a = 0 ] || r=1
[ -z "$jc" ] || r=1
[ $b = 0 ] || r=1
[ -s _tmp/factory/landed.tsv ] || r=1
grep -q 'factory-start-trial' _tmp/factory/landed.tsv || r=1
git log -1 --format=%s origin/main | grep -q '开工试跑' || r=1
[ -s _tmp/factory/start.json ] || r=1
[ $r = 0 ] || { echo "--a2 P6 a=$a jc=[$jc] b=$b m6=$m6 landed=$([ -s _tmp/factory/landed.tsv ] && echo yes || echo no) subj=$(git log -1 --format=%s origin/main) sj=$([ -s _tmp/factory/start.json ] && echo yes || echo no)--"; cat "$T/a2.4"; cat _tmp/factory/landed.tsv 2>/dev/null; }
ok "A2 P6 真派一件最小真活：写、审、验、CI 走完并合并；start.json 记下每步和指纹" $r
mkdir -p _tmp/factory/a2j; printf '角色：作者\n引擎：waga 自检\n资源：cpu=0.1 mem=0.1\n地盘：start/a2/**\n预估：20 分 100 行\n\n# 任务\n' > _tmp/factory/a2j/brief.md
runf env FAC_ENGINES='waga wagb' bash "$F" add a2j > "$T/a2.5" 2>&1; a=$?
[ $a = 0 ] && [ -f .factory/queue/a2j/brief.md ]; ok "A2 开工全过后 fac add 收活了 $a" $?

# ---------- A3 手写/改坏 start.json、事后删 goal.md：重核不认 ----------
# 负向核对：gate/evaluate 信 start.json 的 passed 不看现实时，这两条红
python3 - "$T/st/a2/_tmp/factory/start.json" <<'PYA3'
import json,sys
d=json.load(open(sys.argv[1],encoding="utf-8"))
for s in d["steps"]:
    s["status"]="passed"; s["evidence"]=["手写：过了"]
d["next"]=""
json.dump(d,open(sys.argv[1],"w",encoding="utf-8"),ensure_ascii=False)
PYA3
rm -f .factory/goal.md
runf env FAC_ENGINES='waga wagb' bash "$F" start --json > "$T/a3.1" 2>&1; a=$?
n3="$(jget "$T/a3.1" P3)"; has "$n3" failed; b=$?
mkdir -p _tmp/factory/a3j; printf '角色：作者\n引擎：waga 自检\n资源：cpu=0.1 mem=0.1\n地盘：start/a3/**\n预估：20 分 100 行\n\n# 任务\n' > _tmp/factory/a3j/brief.md
runf env FAC_ENGINES='waga wagb' bash "$F" add a3j > "$T/a3.2" 2>&1; c=$?
[ $a = 1 ] && [ $b = 0 ] && [ $c = 78 ] && [ ! -e .factory/queue/a3j ]; r=$?
[ $r = 0 ] || { echo "--a3 hand a=$a b=$b c=$c--"; cat "$T/a3.1" "$T/a3.2"; }
ok "A3 手写 start.json 全 passed、事后删 goal.md：重核不认，fac start 停在 P3，fac add 退 78" $r
printf '{坏掉的 json' > _tmp/factory/start.json
runf env FAC_ENGINES='waga wagb' bash "$F" start --json > "$T/a3.3" 2>&1; a=$?
python3 -m json.tool _tmp/factory/start.json >/dev/null 2>&1; jok=$?
[ $a = 1 ] && [ $jok = 0 ] && has "$(jget "$T/a3.3" P3)" failed; r=$?
[ $r = 0 ] || { echo "--a3 broken a=$a jok=$jok--"; cat "$T/a3.3"; }
ok "A3 改坏 start.json（非法 JSON）：不炸、不认旧状态，重核停在 P3 并重写成合法 JSON" $r
rm -rf _tmp/factory/start.json; addgoal; git add -A; git commit -qm goalback; git push -q origin HEAD:main; git fetch -q origin

# ---------- A4 一家都没有 / 装了但没登录 / 只有一家能用 ----------
np a4
runf env FAC_HOME="$T/h4empty" FAC_ENGINES='' bash "$F" start --json > "$T/a4.1" 2>&1; a=$?
m2="$(jget "$T/a4.1" M2)"; has "$m2" 'failed' && has "$m2" '一家都没有'; b=$?
[ $a = 1 ] && [ $b = 0 ]; r=$?; [ $r = 0 ] || { echo "--a4 none a=$a--"; cat "$T/a4.1"; cat "$T/a4.1" | head -30; }
ok "A4 一家都没有：停在 M2，说得清“一家都没有”" $r
# v016 试跑运行时 T09：一家都没有时 M2 的提示说真路径——工人脚本目录是这次用的 FAC_HOME/engines（不写死 ~/.config/factory/engines/），
#     装法指向仓库 scripts/engines/README.md 的绝对路径；真跑的 fac start --json（真核那条路，核 detail 和 todo）和直接调 check_m2(cache_only=True)
#     两条路各核一遍。（负向核对：start.py 真核那条路的说明去掉 README、或改回写死的 ~/.config/factory/engines/，rlh 变 False，红；
#     cache_only 那条改坏，rdh 变 False，红）
rlh="$(python3 - "$T/a4.1" "$T/h4empty" "$H" <<'PYVLH'
import json, os, re, sys
try:
    d = json.load(open(sys.argv[1], encoding="utf-8"))
except Exception:
    print("rlh badjson"); sys.exit(0)
step = [x for x in d.get("steps", []) if x.get("id") == "M2"]
if not step:
    print("rlh missing"); sys.exit(0)
blob = " ".join(str(step[0].get(k) or "") for k in ("detail", "todo"))
hit = re.search(r"/\S*/engines/README\.md", blob)
p = hit.group(0) if hit else ""
print("rlh", os.path.join(sys.argv[2], "engines") in blob,
      bool(p) and os.path.isabs(p) and os.path.realpath(p) == os.path.realpath(os.path.join(sys.argv[3], "scripts", "engines", "README.md")),
      "~/.config/factory" not in blob)
PYVLH
)"; rlh_a=$?
has "$rlh" 'rlh True True True'; rlh_b=$?
rdh="$(env -u FAC_INTERNAL FAC_HOME="$T/h4empty2" FAC_ENGINES=none python3 - "$H" "$PWD" <<'PYVHH'
import os, sys
sys.path.insert(0, sys.argv[1] + "/scripts"); import start
det = start.check_m2(sys.argv[2], cache_only=True).get("detail", "")
readme = os.path.join(os.path.dirname(os.path.abspath(start.__file__)), "engines", "README.md")
print("rdh", os.path.join(os.environ["FAC_HOME"], "engines") in det, readme in det and os.path.isabs(readme), "~/.config/factory" not in det)
PYVHH
)"; rdh_a=$?
has "$rdh" 'rdh True True True'; rdh_c=$?
[ "$rlh_a$rlh_b$rdh_a$rdh_c" = 0000 ] || { echo "--v016 m2 hint real_a=$rlh_a real_b=$rlh_b a=$rdh_a c=$rdh_c--"; echo "$rlh"; echo "$rdh"; echo "$m2"; }
ok "v016 T09 一家都没有的 M2 提示说真路径：工人脚本目录是这次用的 FAC_HOME/engines，装法指向仓库 scripts/engines/README.md 的绝对路径（真跑 fac start --json 与 check_m2(cache_only) 两条路）" $(( rlh_a | rlh_b | rdh_a | rdh_c ))
mkdir -p "$T/h4b/engines"; cat > "$T/h4b/engines/bad" <<'E'
#!/usr/bin/env bash
echo '未登录，请先登录' >&2; echo 1 > "$3/rc"; exit 1
E
chmod +x "$T/h4b/engines/bad"
runf env FAC_HOME="$T/h4b" FAC_ENGINES='bad' bash "$F" start --json > "$T/a4.2" 2>&1; a=$?
m2="$(jget "$T/a4.2" M2)"; has "$m2" 'failed' && has "$m2" '装了但没登录'; b=$?
[ $a = 1 ] && [ $b = 0 ]; r=$?; [ $r = 0 ] || { echo "--a4 login a=$a--"; cat "$T/a4.2"; }
ok "A4 装了但没登录：停在 M2，说得清是“装了但没登录”" $r
mkdir -p "$T/h4c/engines"; cp "$EN/waga" "$T/h4c/engines/only"
runf env FAC_HOME="$T/h4c" FAC_ENGINES='only' bash "$F" start --json > "$T/a4.3" 2>&1
m2="$(jget "$T/a4.3" M2)"; has "$m2" 'passed' && has "$m2" 'opencode' && has "$m2" '只有一家'; ok "A4 只有一家能用：M2 过，提示可再装一家免费的 opencode（不拦）" $?

# ---------- A5 直接往队列目录放任务书：泵同样拦，只叫一次 ----------
# 负向核对：dispatch_one 不调 gate_job，泵会把这件派出去，红；挂起不去重，事件两条，红
np a5; mkdir -p .factory/queue/j5; printf '角色：作者\n引擎：waga 自检\n资源：cpu=0.1 mem=0.1\n地盘：start/j5/**\n预估：20 分 100 行\n\n# 任务\n' > .factory/queue/j5/brief.md
rm -f .factory/pump/events.jsonl
runf env FAC_ENGINES=waga bash "$F" pump --step --max 1 > "$T/a5.1" 2>&1; a=$?
runf env FAC_ENGINES=waga bash "$F" pump --step --max 1 > "$T/a5.2" 2>&1; b=$?
evn="$(grep -c '"job": "j5".*"reason": "开工没过"' .factory/pump/events.jsonl 2>/dev/null)"; [ -n "$evn" ] || evn=0
[ $a = 0 ] && [ $b = 0 ] && [ "$evn" = 1 ] && [ -f .factory/queue/j5/brief.md ] && [ ! -e _tmp/factory/j5/out-waga ] && grep -q '开工没过' .factory/pump/events.jsonl; r=$?
[ $r = 0 ] || { echo "--a5 a=$a b=$b n=$evn--"; cat "$T/a5.1" "$T/a5.2" .factory/pump/events.jsonl 2>/dev/null; }
ok "A5 直接往队列目录放任务书：泵同样拦、挂起留队、只叫一次" $r
mkdir -p _tmp/factory/verifier; printf '角色：作者\n引擎：waga 自检\n资源：cpu=0.1 mem=0.1\n地盘：.agents/skills/**\n预估：20 分 100 行\n\n# 建验收 skill\n' > _tmp/factory/verifier/brief.md
runf env FAC_ENGINES=waga bash "$F" add verifier > "$T/a5.3" 2>&1; a=$?
[ $a = 0 ] && [ -f .factory/queue/verifier/brief.md ]; ok "A5 没过的项目只放行开工自己要的活（建验收 skill：verifier 照收）" $?

# ---------- A6 老项目照常派活，有提示；已在跑的和已排队的不受影响 ----------
# 负向核对：老项目不认 landed 记录、直接按新项目拦，a/b 红。
# 版本固定到 0.13.0 的隔离副本里验“老项目只提示不拦”：真工作树升到 0.14.0 时这几条仍应验老版本行为，不能误红
H13_BEFORE="$(cksum < "$H/SKILL.md")"; L13="$T/lg13"; F13="$L13/scripts/fac"
skill_ver_copy "$L13" 0.13.0 && [ -f "$L13/scripts/start.py" ] && [ "$(sed -n 's/^> \([0-9][^ ]*\) .*/\1/p' "$L13/SKILL.md" | head -1)" = 0.13.0 ] && [ "$(cksum < "$H/SKILL.md")" = "$H13_BEFORE" ]; r=$?
ok "A6 老项目提示夹具：隔离副本固定 0.13.0，真工作树 SKILL.md 不动" $r
np a6; mkdir -p _tmp/factory; printf '2026-01-01T00:00:00Z\t0.10.0\tfactory-old\t1\t1\t0\n' > _tmp/factory/landed.tsv
mkdir -p _tmp/factory/oldj; printf '角色：作者\n引擎：waga 自检\n资源：cpu=0.1 mem=0.1\n地盘：start/old/**\n预估：20 分 100 行\n\n# 任务\n' > _tmp/factory/oldj/brief.md
runf env FAC_ENGINES=waga bash "$F13" add oldj > "$T/a6.1" 2>&1; a=$?
has "$(cat "$T/a6.1")" '老项目' && has "$(cat "$T/a6.1")" '只提示不拦' && has "$(cat "$T/a6.1")" '0.14.0'; b=$?
[ $a = 0 ] && [ $b = 0 ] && [ -f .factory/queue/oldj/brief.md ] && [ -s _tmp/factory/start.json ]; r=$?
[ $r = 0 ] || { echo "--a6 add a=$a b=$b--"; cat "$T/a6.1"; }
ok "A6 老项目第一次碰到自动核一遍（写 start.json），fac add 照常收并提示“这一版只提示不拦、0.14.0 起拦”" $r
runf env FAC_ENGINES=waga bash "$F13" pump --step --max 1 > "$T/a6.2" 2>&1; c=$?
grep -qF -- '"launched": ["oldj"]' "$T/a6.2"; d=$?
[ $c = 0 ] && [ $d = 0 ]; r=$?; [ $r = 0 ] || { echo "--a6 pump c=$c d=$d--"; cat "$T/a6.2"; cat .factory/pump/events.jsonl 2>/dev/null; }
ok "A6 老项目已排队的活泵照样派得出去（不受新闸影响）" $r
sleep 1
runf env FAC_ENGINES=waga bash "$F13" start > "$T/a6.3" 2>&1; a=$?
has "$(cat "$T/a6.3")" '老项目' && has "$(cat "$T/a6.3")" '不拦'; b=$?
[ $a = 0 ] && [ $b = 0 ]; r=$?; [ $r = 0 ] || { echo "--a6 start a=$a b=$b--"; cat "$T/a6.3"; }
ok "A6 老项目 fac start 也只提示不拦（退出 0）" $r

# ---------- A6 回归：0.14.0 起拦老项目、0.13.0 只提示；成熟仓库真实合并+VERIFIED 回执认作 P6 通过、伪造/缺项不认 ----------
# ① 负向核对：LEGACY_BLOCK_FROM 仍写 0.13.0（或 legacy_blocked 不看版本）时红；老项目缺真实回执与目标仍被放行时红
R1="$T/reg1"; mkdir -p "$R1/_tmp/factory"
printf '2026-01-01T00:00:00Z\t0.11.0\tfactory-old\t1\t1\t0\n' > "$R1/_tmp/factory/landed.tsv"
env FAC_HOME="$T/reg1home" python3 - "$H" "$R1" <<'PYREG1'
import contextlib, io, os, sys
H, root = sys.argv[1], sys.argv[2]
sys.path.insert(0, os.path.join(H, "scripts"))
import start
start.current_version = lambda: "0.13.0"
assert start.legacy_blocked() is False, "0.13.0 should not block"
start.current_version = lambda: "0.14.0"
assert start.legacy_blocked() is True, "0.14.0 should block"
assert start.is_old_project(root), "fixture should be old project"
assert start.old_allowed(root) is False, "old project with only landed record should be blocked"
ok, msg, warn = start.gate_job(root, "oldj")
assert ok is False, msg
err = io.StringIO()
with contextlib.redirect_stderr(err):
    rc = start.main(["gate", "--job", "oldj", "--root", root])
assert rc == 78, rc
assert "开工流程没过" in err.getvalue(), err.getvalue()
PYREG1
r=$?; [ $r = 0 ] || echo "--reg1--"
ok "A6 回归①：0.13.0 下 legacy_blocked 为假、0.14.0 下为真；只有 landed.tsv 缺回执与目标的老项目 gate_job 拒收、gate 退 78" $r
# ② 正向：真实合并行 + 分支匹配的 VERIFIED v2 回执（>=7 列）即算 P6 证据，不要求 factory-start-trial
# 负向核对：p6_evidence 仍只认 factory-start-trial 时，这个没有试跑记录的成熟仓库红
R2="$T/reg2"; mkdir -p "$R2/_tmp/factory/receipts"
printf '2026-12-19T00:00:00Z\t0.12.0\tfactory-real-pr1\t1\t1\t0\n' > "$R2/_tmp/factory/landed.tsv"
printf 'VERIFIED\t2026-12-20T00:00:00Z\tfactory-real-pr1\twaga\tv2\t1\thash\tsha\n' > "$R2/_tmp/factory/receipts/v2-real1"
env FAC_HOME="$T/reg2home" python3 - "$H" "$R2" <<'PYREG2'
import os, sys
H, root = sys.argv[1], sys.argv[2]
sys.path.insert(0, os.path.join(H, "scripts"))
import start
start.current_version = lambda: "0.14.0"
lines, rec = start.p6_evidence(root)
assert lines and rec, (lines, rec)
assert all("factory-start-trial" not in x for x in lines), lines
res = start.check_p6(root, run_it=False)
assert res.get("status") == "passed", res
PYREG2
r=$?; [ $r = 0 ] || echo "--reg2--"
ok "A6 回归②：只有真实 landed.tsv 与匹配的 VERIFIED v2-* 回执、无 start-trial，p6_evidence 非空且 0.14.0 下 check_p6 直接 passed" $r
# ③ 负向：只有 landed 无回执 / USER 非 VERIFIED / 分支不匹配 / 回执不足 7 列，一律不认
# 负向核对：回退不看 VERIFIED、列数或分支匹配，任一假证据会被误判 passed 红
R3="$T/reg3"; mkdir -p "$R3"
env FAC_HOME="$T/reg3home" python3 - "$H" "$R3" <<'PYREG3'
import os, sys
H, base = sys.argv[1], sys.argv[2]
sys.path.insert(0, os.path.join(H, "scripts"))
import start
start.current_version = lambda: "0.14.0"
landed = "2026-12-19T00:00:00Z\t0.12.0\tfactory-real-pr1\t1\t1\t0\n"
cases = {
    "only_landed": {},
    "user_receipt": {"v2-u": "USER\t2026-12-20T00:00:00Z\tfactory-real-pr1\twaga\tv2\t1\thash\tsha\n"},
    "branch_mismatch": {"v2-m": "VERIFIED\t2026-12-20T00:00:00Z\tfactory-other-pr\twaga\tv2\t1\thash\tsha\n"},
    "short_cols": {"v2-s": "VERIFIED\t2026-12-20T00:00:00Z\tfactory-real-pr1\twaga\tv2\t1\n"},
}
bad = []
for name, recs in cases.items():
    root = os.path.join(base, name)
    os.makedirs(os.path.join(root, "_tmp", "factory"), exist_ok=True)
    with open(os.path.join(root, "_tmp", "factory", "landed.tsv"), "w", encoding="utf-8") as f:
        f.write(landed)
    if recs:
        os.makedirs(os.path.join(root, "_tmp", "factory", "receipts"), exist_ok=True)
        for fn, txt in recs.items():
            with open(os.path.join(root, "_tmp", "factory", "receipts", fn), "w", encoding="utf-8") as f:
                f.write(txt)
    lines, rec = start.p6_evidence(root)
    res = start.check_p6(root, run_it=False)
    if lines or rec or res.get("status") != "failed":
        bad.append((name, lines, rec, res.get("status")))
assert not bad, bad
# 正面对照：同一套夹具换成真实匹配的 VERIFIED 回执必须认（把回退去掉就红）
ctrl = os.path.join(base, "control")
os.makedirs(os.path.join(ctrl, "_tmp", "factory", "receipts"), exist_ok=True)
with open(os.path.join(ctrl, "_tmp", "factory", "landed.tsv"), "w", encoding="utf-8") as f:
    f.write(landed)
with open(os.path.join(ctrl, "_tmp", "factory", "receipts", "v2-real"), "w", encoding="utf-8") as f:
    f.write("VERIFIED\t2026-12-20T00:00:00Z\tfactory-real-pr1\twaga\tv2\t1\thash\tsha\n")
lines, rec = start.p6_evidence(ctrl)
assert lines and rec, ("control", lines, rec)
res = start.check_p6(ctrl, run_it=False)
assert res.get("status") == "passed", ("control", res)
PYREG3
r=$?; [ $r = 0 ] || echo "--reg3--"
ok "A6 回归③：只有 landed 无回执、USER 回执、分支不匹配、回执不足 7 列四种假证据下 p6_evidence 均空、check_p6 均 failed；真回执对照 passed" $r

# ④ 端到端版本模拟：只在隔离副本里把 SKILL.md 标成 0.14.0；未开工老项目 fac add 硬拦退 78，补齐开工并跑过 fac start 后照收退 0
# 负向核对：真工作树的 SKILL.md 不能被这条改；隔离副本缺 scripts/start.py 或没改成 0.14.0 时马上红
E2="$T/reg014"; RS="$E2/skill"; H14_BEFORE="$(cksum < "$H/SKILL.md")"
skill_ver_copy "$RS" 0.14.0
r=$?; [ $r = 0 ] && [ -f "$RS/scripts/start.py" ] && [ "$(sed -n 's/^> \([0-9][^ ]*\) .*/\1/p' "$RS/SKILL.md" | head -1)" = 0.14.0 ] && [ "$(cksum < "$H/SKILL.md")" = "$H14_BEFORE" ]; r=$?
ok "A6 回归④准备：版本模拟只落在隔离副本，真工作树 SKILL.md 不动" $r
RF="$RS/scripts/fac"; PO="$E2/origin.git"; PR="$E2/proj"
git init -q --bare "$PO"; git clone -q "$PO" "$PR" 2>/dev/null; cd "$PR" || exit 2
printf '_tmp/\n' > .gitignore; echo x > app.txt
mkdir -p .agents/skills; cp -r "$T/r/.agents/skills/verify-x" .agents/skills/
git add -A; git commit -qm init; git push -q origin HEAD:main; git fetch -q origin
mkdir -p _tmp/factory/lg014
printf '2026-01-01T00:00:00Z\t0.10.0\tfactory-lg-old\t1\t1\t0\n' > _tmp/factory/landed.tsv
printf '角色：作者\n引擎：waga 自检\n资源：cpu=0.1 mem=0.1\n地盘：app.txt\n预估：1 分 1 行\n\n# 任务\n' > _tmp/factory/lg014/brief.md
runf env FAC_ENGINES='waga wagb' bash "$RF" add lg014 > "$T/reg014-add1" 2>&1; a=$?
[ $a = 78 ] && [ ! -e .factory/queue/lg014/brief.md ] && has "$(cat "$T/reg014-add1")" '开工流程没过' && has "$(cat "$T/reg014-add1")" '先跑 fac start'; b=$?
[ $b = 0 ] || { echo "--reg014 blocked a=$a b=$b--"; cat "$T/reg014-add1"; }
ok "A6 回归④拦截：模拟 0.14.0 下只有老 landed 记录、没开工的项目 fac add 硬拦退 78、不进队列" $b
runf env FAC_ENGINES='waga wagb' bash "$RF" init > "$T/reg014-init" 2>&1; a=$?
mkdir -p .factory; addgoal; addvers
git add .factory; git commit -qm '开工：目标和版本'; git push -q origin HEAD:main; git fetch -q origin
mkdir -p _tmp/factory/receipts
printf 'VERIFIED\t2026-01-02T00:00:00Z\tfactory-lg-old\twaga\tv2\t1\thash\tsha\n' > _tmp/factory/receipts/v2-lg-old
runf env FAC_ENGINES='waga wagb' bash "$RF" start > "$T/reg014-start" 2>&1; b=$?
[ $a = 0 ] && [ $b = 0 ] && has "$(cat "$T/reg014-start")" '开工流程全过' && [ -s _tmp/factory/start.json ]; c=$?
[ $c = 0 ] || { echo "--reg014 start init=$a start=$b c=$c--"; cat "$T/reg014-init" "$T/reg014-start"; }
ok "A6 回归④开工：同一个老项目补齐目标、版本、验收与真实合并回执后 fac start 全过退 0" $c
runf env FAC_ENGINES='waga wagb' bash "$RF" add lg014 > "$T/reg014-add2" 2>&1; a=$?
[ $a = 0 ] && [ -f .factory/queue/lg014/brief.md ]; r=$?
[ $r = 0 ] || { echo "--reg014 add2 a=$a--"; cat "$T/reg014-add2"; }
ok "A6 回归④放行：补齐开工后 fac add 立即放行退 0、进队列" $r

# ---------- A7 写理由绕不过；带用户原话能过并记账；FAC_URGENT 照走 ----------
# 负向核对：gate 认任务书头部“绕过：开工”或 FAC_NO_START 时 a 红；用户原话不记账 c 红；FAC_URGENT 不放行 e 红
np a7; mkdir -p _tmp/factory/a7j; printf '角色：作者\n引擎：waga 自检\n资源：cpu=0.1 mem=0.1\n地盘：start/a7/**\n预估：20 分 100 行\n绕过：开工 我就要做\n\n# 任务\n' > _tmp/factory/a7j/brief.md
runf env FAC_ENGINES=waga bash "$F" add a7j > "$T/a7.1" 2>&1; a=$?
runf env FAC_ENGINES=waga FAC_NO_START=急事 bash "$F" add a7j > "$T/a7.2" 2>&1; b=$?
[ $a = 78 ] && [ $b = 78 ] && [ ! -e .factory/queue/a7j ] && has "$(cat "$T/a7.1")" '不能写理由绕过'; c=$?
[ $c = 0 ]; r=$?; [ $r = 0 ] || { echo "--a7 reason a=$a b=$b--"; cat "$T/a7.1" "$T/a7.2"; }
ok "A7 写理由（任务书头部“绕过：开工”、FAC_NO_START=理由）绕不过，退 78、没进队列" $r
runf env FAC_ENGINES=waga bash "$F" start --user '用户说这一件先做，别的不急' > "$T/a7.3" 2>&1; a=$?
grep -q $'\t开工\t开工\t用户原话：用户说这一件先做' _tmp/factory/bypass.tsv 2>/dev/null && python3 - "$PWD/_tmp/factory/start.json" <<'PYA7'
import json, sys
d = json.load(open(sys.argv[1], encoding="utf-8"))
rows = d.get("user_consent") or []
assert any(x.get("target") == "开工" and x.get("quote") == "用户说这一件先做，别的不急" for x in rows), rows
PYA7
b=$?
runf env FAC_ENGINES=waga bash "$F" add a7j > "$T/a7.4" 2>&1; c=$?
[ $a = 0 ] && [ $b = 0 ] && [ $c = 0 ] && [ -f .factory/queue/a7j/brief.md ]; r=$?
[ $r = 0 ] || { echo "--a7 user a=$a b=$b c=$c--"; cat "$T/a7.3" "$T/a7.4"; cat _tmp/factory/bypass.tsv 2>/dev/null; }
ok "A7 带用户原话（fac start --user）能过并记账（bypass.tsv + start.json），随后 fac add 收" $r
np a7b; mkdir -p _tmp/factory/urgj; printf '角色：作者\n引擎：waga 自检\n资源：cpu=0.1 mem=0.1\n地盘：start/urg/**\n预估：20 分 100 行\n\n# 任务\n' > _tmp/factory/urgj/brief.md
runf env FAC_ENGINES=waga FAC_URGENT=线上坏了 bash "$F" add urgj > "$T/a7.5" 2>&1; a=$?
grep -q $'\t开工\turgj\t急：线上坏了' _tmp/factory/bypass.tsv 2>/dev/null && [ -f .factory/queue/urgj/brief.md ]; b=$?
[ $a = 0 ] && [ $b = 0 ]; r=$?; [ $r = 0 ] || { echo "--a7 urgent a=$a b=$b--"; cat "$T/a7.5"; cat _tmp/factory/bypass.tsv 2>/dev/null; }
ok "A7 急修 FAC_URGENT 照旧能走并记一笔" $r

# ---------- A8 小活一档：第二件不收、发版不放行 ----------
# 负向核对：gate 不看小活档位，第二件收下 b 红；fac ready 不拦小活 d 红
np a8; mkdir -p .factory; printf '# 目标：做一件小事\n\n## 用户点头\n- 用户说“就做这一件”\n' > .factory/goal.md
runf env FAC_ENGINES='waga wagb' bash "$F" start --小活 --json > "$T/a8.1" 2>&1; a=$?
[ "$(jtier "$T/a8.1")" = small ] && has "$(jget "$T/a8.1" M1)" passed && has "$(jget "$T/a8.1" M2)" passed && has "$(jget "$T/a8.1" P1)" passed && has "$(jget "$T/a8.1" P3)" passed && [ "$(jnext "$T/a8.1")" = "" ]; b=$?
[ $a = 0 ] && [ $b = 0 ]; r=$?; [ $r = 0 ] || { echo "--a8 start a=$a b=$b--"; cat "$T/a8.1"; }
ok "A8 小活一档只核 M1 M2 P1 P3（目标一句话），全过" $r
mkdir -p _tmp/factory/s1 _tmp/factory/s2
printf '角色：作者\n引擎：waga 自检\n资源：cpu=0.1 mem=0.1\n地盘：start/s1/**\n预估：20 分 100 行\n\n# 一\n' > _tmp/factory/s1/brief.md
printf '角色：作者\n引擎：waga 自检\n资源：cpu=0.1 mem=0.1\n地盘：start/s2/**\n预估：20 分 100 行\n\n# 二\n' > _tmp/factory/s2/brief.md
runf env FAC_ENGINES='waga wagb' bash "$F" add s1 > "$T/a8.2" 2>&1; c=$?
runf env FAC_ENGINES='waga wagb' bash "$F" add s2 > "$T/a8.3" 2>&1; d=$?
has "$(cat "$T/a8.3")" '第二件不收' && [ ! -e .factory/queue/s2 ]; e=$?
[ $c = 0 ] && [ $d = 78 ] && [ $e = 0 ]; r=$?; [ $r = 0 ] || { echo "--a8 second c=$c d=$d e=$e--"; cat "$T/a8.2" "$T/a8.3"; }
ok "A8 小活一档第二件不收（退 78、不进队列）" $r
runf env FAC_ENGINES='waga wagb' bash "$F" ready any > "$T/a8.4" 2>&1; f=$?
[ $f = 2 ] && has "$(cat "$T/a8.4")" '小活一档不许发版'; r=$?
[ $r = 0 ] || { echo "--a8 ready f=$f--"; cat "$T/a8.4"; }
ok "A8 小活一档发版不放行（fac ready 退 2）" $r

# ---------- A9 只有一家工人时从空仓库走到 P6、合并；回执标同家验收；第二家能用照旧拦；风险活要用户原话 ----------
# 负向核对：fac accept 对只有一家仍按同家拦，a 红；不写同家验收标记，b 红；风险闸去掉，f 红；用户原话后不放行，g 红
np a9; addland; addgoal; addvers; addverify
git add -A; git commit -qm setup; git push -q origin HEAD:main; git fetch -q origin
runf env FAC_ENGINES=waga bash "$F" start --json > "$T/a9.1" 2>&1; a=$?
has "$(jget "$T/a9.1" P6)" passed; b=$?
[ "$(cut -f10 _tmp/factory/start-trial-验收/accept.tsv 2>/dev/null)" = 同家验收 ] && grep -q '同家验收' _tmp/factory/receipts/v2-* 2>/dev/null && grep -q '同家验收' _tmp/factory/pr-factory-start-trial.md 2>/dev/null; c=$?
[ $a = 0 ] && [ $b = 0 ] && [ $c = 0 ]; r=$?; [ $r = 0 ] || { echo "--a9 single a=$a b=$b c=$c--"; cat "$T/a9.1"; cat _tmp/factory/start-trial-验收/accept.tsv 2>/dev/null; cat _tmp/factory/pr-factory-start-trial.md 2>/dev/null; }
ok "A9 只有一家工人：从空仓库 fac start 到 P6 过并合并；验收台账、回执、合并说明都标“同家验收”" $r
# 第二家能用时，同家验收照旧拦
runf bash "$F" wt same >/dev/null 2>&1; cd "$T/st/a9" || exit 2; echo x > _tmp/wt-same/x; git -C _tmp/wt-same add x; git -C _tmp/wt-same commit -qm same
mkdir -p _tmp/factory/same-验收; printf '角色：验收\n引擎：waga 自检\n作者工作树：_tmp/wt-same\n改动作者：waga\n需要：无界面\n\n# 验\n## 照样要能用的\n没有收紧\n' > _tmp/factory/same-验收/brief.md
env FAC_ENGINES='waga wagb' FAC_AUTHOR=waga FAC_UI=no bash "$F" accept same-验收 waga _tmp/wt-same 60 > "$T/a9.2" 2>&1; d=$?
[ $d = 2 ] && has "$(cat "$T/a9.2")" '换一家验'; r=$?
[ $r = 0 ] || { echo "--a9 second d=$d--"; cat "$T/a9.2"; }
ok "A9 有第二家能用时同家验收照旧拦（fac accept 退 2 叫换一家验）" $r
rm -rf _tmp/wt-same; git branch -qD factory/same >/dev/null 2>&1
# 风险是数据：同家验收不够，合并前要用户原话
runf bash "$F" wt risky >/dev/null 2>&1; cd "$T/st/a9" || exit 2; echo risk > _tmp/wt-risky/r.txt; git -C _tmp/wt-risky add r.txt; git -C _tmp/wt-risky commit -qm risky
mkdir -p _tmp/factory/risky _tmp/factory/risky-验收; printf '角色：作者\n引擎：waga 自检\n资源：cpu=0.1 mem=0.1\n地盘：start/risky/**\n预估：20 分 100 行\n风险：数据\n\n# 任务\n' > _tmp/factory/risky/brief.md
printf '角色：验收\n引擎：waga 自检\n作者工作树：_tmp/wt-risky\n改动作者：waga\n需要：无界面\n\n# 验\n## 照样要能用的\n没有收紧\n' > _tmp/factory/risky-验收/brief.md
date +%s > _tmp/factory/last-sweep
FAC_ENGINES=waga FAC_AUTHOR=waga FAC_UI=no bash "$F" accept risky-验收 waga _tmp/wt-risky 60 > "$T/a9.3" 2>&1; e=$?
FAC_ENGINES=waga bash "$F" receipt _tmp/wt-risky risky-验收 > "$T/a9.4" 2>&1; f=$?
echo 正文 > "$T/a9.body"; om="$(git rev-parse origin/main)"
FAC_ENGINES=waga bash "$F" land _tmp/wt-risky 标题 "$T/a9.body" > "$T/a9.5" 2>&1; g=$?
[ $e = 0 ] && [ $f = 0 ] && [ $g != 0 ] && has "$(cat "$T/a9.5")" '同家验收不够' && has "$(cat "$T/a9.5")" '用户原话' && [ "$(git rev-parse origin/main)" = "$om" ]; h=$?; [ $h = 0 ] || { echo "--a9 risk e=$e f=$f g=$g--"; cat "$T/a9.3" "$T/a9.5"; }
FAC_ENGINES=waga bash "$F" receipt _tmp/wt-risky --user '用户说这个风险我确认，可以合' > "$T/a9.6" 2>&1; i=$?
FAC_ENGINES=waga bash "$F" land _tmp/wt-risky 标题 "$T/a9.body" > "$T/a9.7" 2>&1; j=$?
[ $i = 0 ] && [ $j = 0 ] && [ "$(git rev-parse origin/main)" != "$om" ]; k=$?
[ $h = 0 ] && [ $k = 0 ]; r=$?; [ $r = 0 ] || { echo "--a9 risk2 i=$i j=$j--"; cat "$T/a9.6" "$T/a9.7"; }
ok "A9 风险是数据的活只有同家验收：合并前拦下要用户原话；fac receipt --user 后来才放行合并" $r
cd "$T/r" || exit 2

# ---------- A10 从空仓库开始，只照它打印的“敲：”一条条敲，能走到头 ----------
# 例外只有人该写的三样，写完不许替它提交、推送（这么干过，漏掉了第六步不叫人推这条）。要人写的只有目标、版本、合并脚本三样，别的一律照抄它给的命令（<引擎> 换成 waga）。同一条命令敲完还叫敲同一条就是原地打转
# 负向核对：去掉 built_verifier，P5 一直叫 fac verifier，红；need_push 不分情形，只放本地那一轮叫人推送，红
walk() {  # walk <项目> <输出>：走到头返回 0
  local i=0 out cmd last="" at
  while [ $i -lt 12 ]; do i=$((i+1))
    out="$(runf env FAC_ENGINES='waga wagb' bash "$F" start 2>&1)" && { echo "走到头：第 $i 次" >> "$2"; return 0; }
    at="$(printf '%s\n' "$out" | sed -n 's/^停在 \([PM][0-9]\).*/\1/p' | head -1)"; cmd="$(printf '%s\n' "$out" | sed -n 's/^敲：//p' | head -1)"
    printf '%s\n----\n' "$out" >> "$2"
    case "$at" in P3) addgoal; last=""; continue;; P4) addvers; last=""; continue;; esac
    case "$out" in *.factory/land*) [ -x .factory/land ] || { addland; last=""; continue; };; esac   # 只写文件：提交、推送得由它叫
    [ "$cmd" != "$last" ] || { echo "原地打转：$cmd" >> "$2"; return 1; }
    last="$cmd"; cmd="$(printf '%s' "$cmd" | sed "s#<引擎>#waga#g; s#^fac #runf env FAC_ENGINES='waga wagb' bash '$F' #")"
    eval "$cmd" >> "$2" 2>&1 < /dev/null
  done; return 1; }
np a10; : > "$T/a10"; walk a10 "$T/a10"; r=$?
git ls-tree -r --name-only origin/main | grep -q '^.agents/skills/verify-x/SKILL.md' || r=1
grep -q '^敲：git add .factory' "$T/a10" && grep -q '^敲：.*git merge --no-ff .* factory/verifier' "$T/a10" || r=1
[ $r = 0 ] || { echo "--a10--"; cat "$T/a10"; }
ok "A10 空仓库只照打印的命令敲：推上主线、建验收 skill、合进主线、试跑，走到头，不打转" $r
# 只放本地的项目同样走一遍：不许叫它把 .factory 推上去，缺 rules.md 时给的是能照抄的一条
np a11; runf bash "$F" factory local --ack 用户说只放本地 >/dev/null 2>&1; printf '.factory/\n' >> .git/info/exclude; : > "$T/a11"; walk a11 "$T/a11" local; r=$?
grep -q '^敲：git add .factory' "$T/a11" && r=1; git ls-tree -r --name-only origin/main | grep -q '^.factory/' && r=1
grep -q '^敲：cp .*/assets/templates/project-rules.md .factory/rules.md' "$T/a11" || r=1
[ $r = 0 ] || { echo "--a11--"; cat "$T/a11"; }
ok "A10 .factory 只放本地的项目照着敲也走到头：不叫推 .factory，缺 rules.md 给能照抄的命令" $r
# 走到一半被打乱：停在别的分支、远端主线有人推了新的、.factory 有没提交的改动，三样一起来，照着敲还能走到头；队列、泵状态、运行记录不许被带进主线
np a12; mkdir -p .factory; : > "$T/a12"; addgoal; addvers; mkdir -p .agents/skills; cp -r "$T/r/.agents/skills/verify-x" .agents/skills/; runf env FAC_ENGINES='waga wagb' bash "$F" start > /dev/null 2>&1
addland; git add -A; git commit -qm all; git push -q origin HEAD:main
git clone -q "$T/st/a12.git" "$T/st/a12o" 2>/dev/null; ( cd "$T/st/a12o" && echo 别人加的 > .factory/rules2.md && git add -A && git commit -qm other && git push -q origin HEAD:main )
git switch -q -c elsewhere; echo 又补一句 >> .factory/goal.md; echo 没提交的代码 > .gitignore.bak; git add .gitignore.bak
walk a12 "$T/a12"; r=$?
grep -q '^敲：git switch main' "$T/a12" && grep -q '^敲：git add .factory .*pull --rebase' "$T/a12" || r=1
git show origin/main:.factory/goal.md | grep -q 又补一句 && git show origin/main:.factory/rules2.md >/dev/null 2>&1 || r=1
git ls-tree -r --name-only origin/main | grep -qE '^.factory/(queue|pump|start.json)|^_tmp/|gitignore.bak' && r=1
[ $r = 0 ] || { echo "--a12--"; cat "$T/a12"; git status --short | head; git ls-tree -r --name-only origin/main | head -30; }
ok "A10 停在别的分支、远端有新提交、.factory 没提交三样一起：照着敲走到头，运行态和别的改动没被带上主线" $r
# 试跑失败过：修好以后再敲 fac start 就是重试，不许一直停在上一回的错上
# 负向核对：run_p6 不调 retry_trial 时红
np a13; mkdir -p .factory; : > "$T/a13"; addgoal; addvers; addland; mkdir -p .agents/skills; cp -r "$T/r/.agents/skills/verify-x" .agents/skills/; git add -A; git commit -qm all; git push -q origin HEAD:main
: > "$T/st/bad"; walk a13 "$T/a13"; a=$?; rm -f "$T/st/bad"; k="$(grep -c '^停在 P6' "$T/a13")"
walk a13 "$T/a13.2"; b=$?; [ -z "$(ls -d _tmp/wt-start-trial* 2>/dev/null)" ] || b=8   # 前几回的试跑工作树要收掉
[ $a = 1 ] && [ "$k" -ge 1 ] && [ $b = 0 ]; r=$?; [ $r = 0 ] || { echo "--a13 a=$a b=$b--"; cat "$T/a13" "$T/a13.2"; cat .factory/pump/events.jsonl; }
ok "A10 试跑停过一回（工人坏了），修好再敲 fac start 就重试并走到头" $r
# 审查、验收判了 NO，没修就多敲两次，再修好：不许被复审闸、共同前提闸卡死。负向核对：重试不换活名时红
for who in 审查 验收; do
  np "a14$who"; mkdir -p .factory; : > "$T/a14"; addgoal; addvers; addland; mkdir -p .agents/skills; cp -r "$T/r/.agents/skills/verify-x" .agents/skills/; git add -A; git commit -qm all; git push -q origin HEAD:main
  : > "$T/st/bad-$who"; for k in 1 2 3; do runf env FAC_ENGINES='waga wagb' bash "$F" start >> "$T/a14" 2>&1 && echo "不该过" >> "$T/a14"; done; rm -f "$T/st/bad-$who"
  grep -q '不该过\|复审闸\|共同前提闸' "$T/a14"; a=$?; walk "a14$who" "$T/a14"; b=$?
  [ $a = 1 ] && [ $b = 0 ]; r=$?; [ $r = 0 ] || { echo "--a14 $who a=$a b=$b--"; cat "$T/a14"; }
  ok "A10 试跑被${who}判 NO，没修多敲三次，修好再敲照样走到头" $r
done
# 验收 skill 是自己拷进来的、没提交：叫人提交推送，不叫人再建一份
np a15; mkdir -p .factory; : > "$T/a15"; addgoal; addvers; addland; git add -A; git commit -qm all; git push -q origin HEAD:main; mkdir -p .agents/skills; cp -r "$T/r/.agents/skills/verify-x" .agents/skills/
walk a15 "$T/a15"; r=$?; grep -q '^敲：git add .agents/skills/verify-x ' "$T/a15" || r=1; grep -q '^敲：fac verifier' "$T/a15" && r=1
[ $r = 0 ] || { echo "--a15--"; cat "$T/a15"; }
ok "A10 验收 skill 自己拷进来没提交：叫提交推送，照着敲走到头" $r
# 试跑还在走时再敲：两个同时开，后一个等前一个；盯着的那个被停掉，再敲接着等同一件。都不报失败、不另起一份
# 负向核对：trial_started 一直返回 False 时红
np a16; mkdir -p .factory; addgoal; addvers; addland; mkdir -p .agents/skills; cp -r "$T/r/.agents/skills/verify-x" .agents/skills/; git add -A; git commit -qm all; git push -q origin HEAD:main; : > "$T/st/bad-slow"
runf env FAC_ENGINES='waga wagb' python3 "$SK" --root "$PWD" > "$T/a16.1" 2>&1 & p1=$!
for i in $(seq 1 100); do ls _tmp/factory/running 2>/dev/null | grep -q '^start-trial-' && break; sleep 0.1; done
runf env FAC_ENGINES='waga wagb' bash "$F" start > "$T/a16.2" 2>&1 & p2=$!
sleep 1; kill -KILL "$p1" 2>/dev/null; wait "$p1" 2>/dev/null; wait "$p2"; a=$?; rm -f "$T/st/bad-slow"
grep -q '任务书失败\|换个活名' "$T/a16.2"; b=$?
[ $a = 0 ] && [ $b = 1 ] && grep -q '另一个 fac start 在盯着' "$T/a16.2" && [ "$(git log --format=%s origin/main | grep -c '开工试跑')" = 1 ] && [ ! -e _tmp/factory/start-trial.attempt ]; r=$?
[ $r = 0 ] || { echo "--a16 a=$a b=$b--"; cat "$T/a16.1" "$T/a16.2"; git log --format=%s origin/main | head; ls _tmp/factory; }
ok "A10 试跑还在走时再敲：等着、接着看同一件，头一个被停掉也接得上，只合一次" $r

# 试跑不受“等主控处理到 3 件”的宽度刹车拦：造 3 条普通未读事件，fac start 的 P6 照样跑通并合并
# 负向核对：试跑作者也算宽度位时，宽度 limit=0 会把它挂起，P6 到超时还停在“写”，这条红
np a17; mkdir -p .factory; addgoal; addvers; addland; addverify
git add -A; git commit -qm setup; git push -q origin HEAD:main; git fetch -q origin
mkdir -p .factory/pump
python3 - "$PWD/.factory/pump/events.jsonl" <<'PY'
import json,sys
with open(sys.argv[1],"w",encoding="utf-8") as f:
    for i in (1,2,3):
        f.write(json.dumps({"id":i,"t":"2026-12-16T00:00:0%dZ"%i,"job":"oldj%d"%i,"reason":"普通未读","action":"留着等主控看"},ensure_ascii=False)+"\n")
PY
runf env FAC_ENGINES='waga wagb' FAC_START_P6_TMO=45 bash "$F" start --json > "$T/a17.out" 2>&1; a=$?
has "$(jget "$T/a17.out" P6)" 'passed' && has "$(jnext "$T/a17.out")" '' && grep -q 'factory-start-trial' _tmp/factory/landed.tsv 2>/dev/null && git log -1 --format=%s origin/main | grep -q '开工试跑'; b=$?
[ $a = 0 ] && [ $b = 0 ]; r=$?; [ $r = 0 ] || { echo "--a17 a=$a b=$b--"; cat "$T/a17.out"; cat _tmp/factory/landed.tsv 2>/dev/null; cat .factory/pump/events.jsonl 2>/dev/null; }
ok "A17 已有 3 条普通未读事件：试跑活不被宽度刹车拦住，fac start 的 P6 照常跑通并合并" $r

# ---------- A18 issue_report：工厂自身 Bug 白名单判定（业务失败/审查 NO/限流不算、不落草稿） ----------
IR1="$T/ir1"; mkdir -p "$IR1"
python3 - "$H" "$IR1" <<'PYIR1'
import os, sys
sys.path.insert(0, os.path.join(sys.argv[1], "scripts"))
import issue_report as ir
home = sys.argv[2]
tb = ('Traceback (most recent call last):\n'
      '  File "%s", line 42, in run\n'
      '    tick()\nAssertionError: loop broke' % os.path.join(sys.argv[1], "scripts", "pump.py"))
checks = []
r = ir.classify(tb, source="scripts/pump.py")
checks.append(("factory", r.get("is_factory_bug") is True and r.get("reason") == "factory_bug"))
for name, text, src, cmd in [
    ("unit", "AssertionError in app/order.py\npytest tests/test_order.py", "", "pytest"),
    ("review", "审查结论：NO", "", ""),
    ("rate", "第三方 CLI 返回 429 rate limit", "", ""),
]:
    c = ir.classify(text, source=src, cmd=cmd)
    checks.append((name, c.get("is_factory_bug") is False and c.get("reason") == "not_factory_bug"))
    h = os.path.join(home, name)
    rr = ir.record_candidate(text, source=src, cmd=cmd, fac_home=h)
    checks.append((name + "_no_draft", rr.get("status") == "not_factory_bug"
                   and not os.path.isdir(os.path.join(h, "patrol", "issue-drafts"))))
bad = [n for n, ok in checks if not ok]
if bad:
    print("failed:", bad)
    sys.exit(1)
PYIR1
r=$?; [ $r = 0 ] || echo "--IR1 classify--"; ok "IR1 分类：scripts/pump.py Traceback 判工厂自身 Bug；业务单测/审查 NO/429 限流判 not_factory_bug 且不生成草稿" $r

# ---------- A19 issue_report：强制脱敏 + sanitize.py 二次复扫 fail-closed ----------
IR1B="$T/ir1b"; mkdir -p "$IR1B"
python3 - "$H" "$IR1B" "$T" <<'PYIR2'
import json, os, sys
H, base, T = sys.argv[1], sys.argv[2], sys.argv[3]
sys.path.insert(0, os.path.join(H, "scripts"))
import issue_report as ir
home = os.path.join(base, "redact")
os.makedirs(os.path.join(home, "dispatch"), exist_ok=True)
proj = os.path.join(base, "secret-project"); os.makedirs(proj, exist_ok=True)
with open(os.path.join(home, "dispatch", "projects"), "w", encoding="utf-8") as f:
    f.write(proj + "\n")
with open(os.path.join(home, "places"), "w", encoding="utf-8") as f:
    f.write("privbox host ssh://alice@privhost.internal\n")
secret = "ghp_" + "AbCdEfGhIjKlMnOpQrStUvWxYz012345"
tb = ('Traceback (most recent call last):\n'
      '  File "scripts/pump.py", line 42, in run\n'
      'AssertionError: boom $HOME/work %s/scripts/pump.py /home/alice/secret-project/app.py '
      'privbox privhost.internal 10.42.7.9 alice@example.com %s' % (proj, secret))
os.environ["FAC_AUTO_ISSUE"] = "off"
priv = ir._private_values(home)
red = ir._redact_text(tb, priv)
bad_red = [x for x in ("secret-project", "privbox", "privhost.internal", "10.42.7.9",
                       "alice@example.com", secret, "$HOME", "/home/alice") if x in red]
if bad_red or "<PATH>" not in red or "<REDACTED>" not in red:
    print("redact_text failed", bad_red); sys.exit(1)
r = ir.record_candidate(tb, source="scripts/pump.py", fac_home=home)
if r.get("status") != "draft":
    print("not draft", r); sys.exit(1)
fp = r["fp"]
draft = ir._read_json(ir._draft_path(fp, home))
with open(os.path.join(home, "patrol", "issue-drafts", fp + ".md"), encoding="utf-8") as f:
    md = f.read()
blob = draft.get("title", "") + "\n" + draft.get("body", "") + "\n" + md
bad = [x for x in ("secret-project", "privbox", "privhost.internal", "10.42.7.9",
                   "alice@example.com", secret, "$HOME", "/home/alice", "boom") if x in blob]
if bad or draft.get("status") != "draft":
    print("redact failed", bad); sys.exit(1)
# 绕过结构化外发：人为让残留绝对路径进入标题/正文，二次复扫必须熔断且绝不调假 gh
home2 = os.path.join(base, "block"); os.makedirs(home2, exist_ok=True)
os.environ["FAC_AUTO_ISSUE"] = "auto"
binp = os.path.join(base, "blockbin"); os.makedirs(binp, exist_ok=True)
log = os.path.join(T, "ir-block.log")
gh = os.path.join(binp, "gh")
with open(gh, "w", encoding="utf-8") as f:
    f.write('#!/usr/bin/env bash\nprintf "%s\\n" "$*" >> "$IR_BLOCK_GH_LOG"\nexit 0\n')
os.chmod(gh, 0o755)
os.environ["PATH"] = binp + os.pathsep + os.environ.get("PATH", "")
os.environ["IR_BLOCK_GH_LOG"] = log
orig_build = ir._build_report
def leaky_build(cls, error_text, source, cmd, priv, occurrences=1):
    res = orig_build(cls, error_text, source, cmd, priv, occurrences)
    res["body"] = res["body"] + "\n" + "/home/alice/secret-project/app.py"
    return res
ir._build_report = leaky_build
try:
    rb = ir.record_candidate(tb, source="scripts/pump.py", fac_home=home2)
finally:
    ir._build_report = orig_build
d2 = ir._read_json(ir._draft_path(rb.get("fp", ""), home2)) if rb.get("fp") else {}
gh_called = os.path.exists(log) and os.path.getsize(log) > 0
if (rb.get("status") != "blocked_sensitive" or d2.get("status") != "blocked_sensitive"
        or rb.get("url") or d2.get("url") or gh_called or not rb.get("block_reason")):
    print("block failed", rb, d2, gh_called); sys.exit(1)
PYIR2
r=$?; [ $r = 0 ] || echo "--IR2 sanitize--"; ok "IR2 强制脱敏 + fail-closed：路径/项目名/机器名/IP/邮箱/密钥替换为 <PATH>/<REDACTED>；绕过清洗残留命中二次复扫 blocked_sensitive 且不调假 gh" $r

# ---------- A20 issue_report：全机共享指纹去重、24h 日限 3 条、远端已存在同指纹跳过 ----------
IR2="$T/ir2"; mkdir -p "$IR2" "$T/irbin"
cat > "$T/irbin/gh" <<'E'
#!/usr/bin/env bash
printf '%s\n' "$1 $2" >> "$IR_GH_LOG"
case "$1 $2" in
  "auth status") exit 0 ;;
  "issue list") if [ -n "${IR_GH_LIST:-}" ]; then printf '%s\n' "$IR_GH_LIST"; else printf '[]\n'; fi; exit 0 ;;
  "issue create")
    n=0; [ -f "$IR_GH_CNT" ] && n="$(cat "$IR_GH_CNT")"
    n=$((n + 1)); printf '%s\n' "$n" > "$IR_GH_CNT"
    printf 'https://github.com/DwDestiny/agent-factory/issues/%s\n' "$n"; exit 0 ;;
esac
exit 0
E
chmod +x "$T/irbin/gh"
python3 - "$H" "$T/ir2" "$T" <<'PYIR3'
import json, os, sys
H, base, T = sys.argv[1], sys.argv[2], sys.argv[3]
sys.path.insert(0, os.path.join(H, "scripts"))
import issue_report as ir
binp = os.path.join(T, "irbin")
os.environ["PATH"] = binp + os.pathsep + os.environ.get("PATH", "")
def tb(line, msg):
    return ('Traceback (most recent call last):\n  File "scripts/pump.py", line %d, in run\nAssertionError: %s' % (line, msg))
def drafts_json(home):
    d = os.path.join(home, "patrol", "issue-drafts")
    return sorted(x for x in os.listdir(d) if x.endswith(".json")) if os.path.isdir(d) else []
# 跨项目共享指纹去重（同一 FAC_HOME）
home = os.path.join(base, "dup"); os.makedirs(os.path.join(home, "dispatch"), exist_ok=True)
with open(os.path.join(home, "dispatch", "projects"), "w", encoding="utf-8") as f:
    f.write("/work/proj-a\n/work/proj-b\n")
log = os.path.join(base, "dup.log"); os.environ["IR_GH_LOG"] = log
os.environ["FAC_AUTO_ISSUE"] = "ask"
r1 = ir.record_candidate(tb(10, "same"), source="scripts/pump.py", fac_home=home)
r2 = ir.record_candidate(tb(10, "same"), source="scripts/pump.py", fac_home=home)
d1 = ir._read_json(ir._draft_path(r1.get("fp", ""), home))
blob = json.dumps(d1, ensure_ascii=False)
if (r1.get("status") != "draft" or r2.get("status") != "duplicate"
        or d1.get("occurrences") != 2 or len(drafts_json(home)) != 1
        or "proj-a" in blob or "proj-b" in blob):
    print("dup failed", r1, r2, d1, drafts_json(home)); sys.exit(1)
# auto 连续 4 个不同指纹：前 3 条 sent，第 4 条 rate_limited 留本地草稿
home2 = os.path.join(base, "cap"); os.makedirs(home2, exist_ok=True)
log2 = os.path.join(base, "cap.log"); cnt2 = os.path.join(base, "cap.cnt")
os.environ["IR_GH_LOG"] = log2; os.environ["IR_GH_CNT"] = cnt2
os.environ["FAC_AUTO_ISSUE"] = "auto"
os.environ.pop("IR_GH_LIST", None)
statuses = []
for i in range(4):
    statuses.append(ir.record_candidate(tb(100 + i, "bug %d" % i), source="scripts/pump.py", fac_home=home2).get("status"))
creates = open(log2, encoding="utf-8").read().count("issue create") if os.path.exists(log2) else 0
fp4 = ir.classify(tb(103, "bug 3"), source="scripts/pump.py").get("fingerprint")
d4 = ir._read_json(ir._draft_path(fp4, home2))
if (statuses != ["sent", "sent", "sent", "rate_limited"] or creates != 3
        or ir.sent_24h(home2) != 3 or d4.get("status") != "draft"):
    print("cap failed", statuses, creates, d4.get("status")); sys.exit(1)
# 远端 issue list 已含同 fac-fp：跳过开单、写回执、返回 duplicate
home3 = os.path.join(base, "remote"); os.makedirs(home3, exist_ok=True)
log3 = os.path.join(base, "remote.log"); cnt3 = os.path.join(base, "remote.cnt")
os.environ["IR_GH_LOG"] = log3; os.environ["IR_GH_CNT"] = cnt3
os.environ["IR_GH_LIST"] = '[{"number":5,"url":"https://github.com/DwDestiny/agent-factory/issues/5"}]'
r3 = ir.record_candidate(tb(200, "remote"), source="scripts/pump.py", fac_home=home3)
log3txt = open(log3, encoding="utf-8").read() if os.path.exists(log3) else ""
d3 = ir._read_json(ir._draft_path(r3.get("fp", ""), home3)) if r3.get("fp") else {}
if (r3.get("status") != "duplicate" or r3.get("number") != 5
        or "issue create" in log3txt or not d3.get("receipt", {}).get("duplicate")):
    print("remote failed", r3, log3txt, d3.get("receipt")); sys.exit(1)
PYIR3
r=$?; [ $r = 0 ] || echo "--IR3 dedup/cap--"; ok "IR3 跨项目同指纹只 1 份草稿并累计 occurrences；auto 前 3 条 sent、第 4 条 rate_limited 留草稿；远端 gh issue list 已有同 fac-fp 时跳过开单" $r

# ---------- A21 issue_report：三档授权与 gh / 预填 URL 双通道（含无 gh 优雅降级、安全截断） ----------
IR3="$T/ir3"; mkdir -p "$IR3"
python3 - "$H" "$T/ir3" "$T" <<'PYIR4'
import json, os, sys
H, base, T = sys.argv[1], sys.argv[2], sys.argv[3]
sys.path.insert(0, os.path.join(H, "scripts"))
import issue_report as ir
binp = os.path.join(T, "irbin")
os.environ["PATH"] = binp + os.pathsep + os.environ.get("PATH", "")
def tb(line, msg):
    return ('Traceback (most recent call last):\n  File "scripts/pump.py", line %d, in run\nAssertionError: %s' % (line, msg))
# off：只落本地草稿，不调 gh
home_off = os.path.join(base, "off"); os.makedirs(home_off, exist_ok=True)
log_off = os.path.join(base, "off.log"); os.environ["IR_GH_LOG"] = log_off
os.environ["FAC_AUTO_ISSUE"] = "off"
r = ir.record_candidate(tb(300, "off"), source="scripts/pump.py", fac_home=home_off)
if r.get("status") != "draft" or r.get("url") or os.path.exists(log_off) or not ir.list_drafts(home_off):
    print("off failed", r); sys.exit(1)
# ask：落草稿 + 合法预填 URL；不调 gh；send 后调假 gh 成功
home_ask = os.path.join(base, "ask"); os.makedirs(home_ask, exist_ok=True)
log_ask = os.path.join(base, "ask.log"); cnt_ask = os.path.join(base, "ask.cnt")
os.environ["IR_GH_LOG"] = log_ask; os.environ["IR_GH_CNT"] = cnt_ask
os.environ["FAC_AUTO_ISSUE"] = "ask"
r = ir.record_candidate(tb(301, "ask"), source="scripts/pump.py", fac_home=home_ask)
url = r.get("url", "")
prefix = "https://github.com/DwDestiny/agent-factory/issues/new?template=bug_report.yml"
if (r.get("status") != "draft" or not url.startswith(prefix) or len(url) > 3500
        or os.path.exists(log_ask)):
    print("ask failed", r, len(url)); sys.exit(1)
r2 = ir.send_draft(r["fp"], fac_home=home_ask)
logtxt = open(log_ask, encoding="utf-8").read() if os.path.exists(log_ask) else ""
if r2.get("status") != "sent" or "issue create" not in logtxt or "issues/1" not in r2.get("url", ""):
    print("send failed", r2, logtxt); sys.exit(1)
# 无 gh：auto / send 都优雅降级为草稿 + 安全长度预填 URL，长正文截断 <= 3500
empty = os.path.join(base, "noghbin"); os.makedirs(empty, exist_ok=True)
os.environ["PATH"] = empty
os.environ["FAC_AUTO_ISSUE"] = "auto"
home_nogh = os.path.join(base, "nogh"); os.makedirs(home_nogh, exist_ok=True)
r = ir.record_candidate(tb(302, "n" * 8000), source="scripts/pump.py", fac_home=home_nogh)
u1 = r.get("url", "")
if (r.get("status") != "draft" or not r.get("degraded") or not u1.startswith(prefix)
        or len(u1) > 3500):
    print("nogh auto failed", r.get("status"), len(u1)); sys.exit(1)
r2 = ir.send_draft(r["fp"], fac_home=home_nogh)
u2 = r2.get("url", "")
if r2.get("status") != "draft" or not u2.startswith(prefix) or len(u2) > 3500:
    print("nogh send failed", r2.get("status"), len(u2)); sys.exit(1)
PYIR4
r=$?; [ $r = 0 ] || echo "--IR4 modes--"; ok "IR4 三档授权与双通道：off 不调 gh；ask 生成合法预填 URL、send 调假 gh 成功；无 gh 时 auto/send 降级草稿 + 截断 URL（<=3500）" $r
# CLI mode --json 输出合法 JSON 含 mode
IR3M="$T/ir3m"; mkdir -p "$IR3M"
mj="$(env -u FAC_AUTO_ISSUE PATH="$T/irbin:$PATH" FAC_HOME="$IR3M" python3 "$H/scripts/issue_report.py" mode --json 2>&1)"; r=$?
has "$mj" '"mode"'; b=$?; [ $r = 0 ] && [ $b = 0 ]; r=$?; [ $r = 0 ] || echo "--IR4 mode-- $mj"; ok "IR4 issue_report.py mode --json 退出 0 且输出合法 JSON（含 mode）" $r

# ---------- A22 start.py 首次授权向导：--auto-issue / 非交互默认 ask / 非法值退 2 / --json 字段 / 二次不追问 ----------
np irw
IR4="$T/ir4"; IR4B="$T/ir4b"; IR4C="$T/ir4c"
runf env -u FAC_AUTO_ISSUE -u FAC_NONINTERACTIVE FAC_HOME="$IR4" FAC_ENGINES='' bash "$F" start < /dev/null > "$T/irw1" 2>&1; a=$?
grep -q '^FAC_AUTO_ISSUE=ask' "$IR4/config" 2>/dev/null && has "$(cat "$T/irw1")" '--auto-issue ask|auto|off' && ! has "$(cat "$T/irw1")" '请选择'; b=$?
[ "$a" = 1 ] && [ "$b" = 0 ]; r=$?; [ $r = 0 ] || { echo "--IR5 noninteractive a=$a b=$b--"; cat "$T/irw1"; cat "$IR4/config" 2>/dev/null; }
ok "IR5 start.py 非交互模式：不阻塞、自动采用默认 ask 并提示可用 --auto-issue 修改" $r
runf env -u FAC_AUTO_ISSUE FAC_HOME="$IR4B" FAC_ENGINES='' bash "$F" start --auto-issue auto < /dev/null > "$T/irw2" 2>&1; a=$?
grep -q '^FAC_AUTO_ISSUE=auto' "$IR4B/config" 2>/dev/null && has "$(cat "$T/irw2")" '已记录' ; b=$?
runf env -u FAC_AUTO_ISSUE FAC_HOME="$IR4B" FAC_ENGINES='' bash "$F" start < /dev/null > "$T/irw3" 2>&1; c=$?
grep -q '^FAC_AUTO_ISSUE=auto' "$IR4B/config" && ! has "$(cat "$T/irw3")" '请选择' && ! has "$(cat "$T/irw3")" '首次启动'; d=$?
[ "$a" = 1 ] && [ "$b" = 0 ] && [ "$c" = 1 ] && [ "$d" = 0 ]; r=$?; [ $r = 0 ] || { echo "--IR5 auto a=$a b=$b c=$c d=$d--"; cat "$T/irw2" "$T/irw3"; cat "$IR4B/config" 2>/dev/null; }
ok "IR5 start.py --auto-issue auto 写入 <FAC_HOME>/config，二次运行不再追问" $r
runf env -u FAC_AUTO_ISSUE FAC_HOME="$IR4C" FAC_ENGINES='' bash "$F" start --auto-issue bogus < /dev/null > "$T/irw4" 2>&1; a=$?
has "$(cat "$T/irw4")" 'ask、auto 或 off'; b=$?
[ "$a" = 2 ] && [ "$b" = 0 ] && [ ! -e "$IR4C/config" ]; r=$?; [ $r = 0 ] || { echo "--IR5 bogus a=$a b=$b--"; cat "$T/irw4"; }
ok "IR5 start.py --auto-issue bogus 退出 2 并给清晰提示" $r
runf env -u FAC_AUTO_ISSUE FAC_HOME="$IR4B" FAC_ENGINES='' bash "$F" start --json < /dev/null > "$T/irw5" 2>&1; a=$?
python3 - "$T/irw5" <<'PYW'
import json, sys
d = json.load(open(sys.argv[1], encoding="utf-8"))
sys.exit(0 if d.get("auto_issue_mode") == "auto" and isinstance(d.get("steps"), list) else 1)
PYW
b=$?
[ "$a" = 1 ] && [ "$b" = 0 ]; r=$?; [ $r = 0 ] || { echo "--IR5 json a=$a b=$b--"; cat "$T/irw5"; }
ok "IR5 start.py --json 附带 auto_issue_mode 且既有字段保留" $r
IR4D="$T/ir4d"
python3 - "$H" "$PWD" "$IR4D" <<'PYIRPTY'
import os, pty, select, subprocess, sys, time
H, proj, home = sys.argv[1], sys.argv[2], sys.argv[3]
master, slave = pty.openpty()
env = dict(os.environ)
env["FAC_HOME"] = home
env["FAC_ENGINES"] = ""
env.pop("FAC_NONINTERACTIVE", None)
env.pop("FAC_AUTO_ISSUE", None)
p = subprocess.Popen([sys.executable, os.path.join(H, "scripts", "start.py"), "--root", proj],
                     stdin=slave, stdout=slave, stderr=slave, env=env, cwd=proj)
os.close(slave)
buf = b""
sent = False
t0 = time.time()
while time.time() - t0 < 10:
    r, _, _ = select.select([master], [], [], 0.2)
    if r:
        try:
            chunk = os.read(master, 4096)
        except OSError:
            break
        if not chunk:
            break
        buf += chunk
        if not sent and b"1/2/3" in buf:
            os.write(master, b"2\n")
            sent = True
    if p.poll() is not None:
        break
try:
    p.wait(timeout=3)
except Exception:
    p.kill(); p.wait()
try:
    os.close(master)
except OSError:
    pass
text = buf.decode("utf-8", "replace")
conf = ""
try:
    conf = open(os.path.join(home, "config"), encoding="utf-8").read()
except OSError:
    pass
ok = sent and "FAC_AUTO_ISSUE=auto" in conf and "首次启动" in text and "1. ask" in text and "3. off" in text
if not ok:
    print("pty failed", sent, repr(text[:400]), repr(conf))
    sys.exit(1)
PYIRPTY
r=$?; [ $r = 0 ] || echo "--IR5 pty--"; ok "IR5 start.py 交互终端首次三选一：选 2 写入 auto，只问这一次" $r

# ---------- A23 返工 F1～F8 回归：工厂归因严格白名单 ----------
IRF1="$T/irf1"; mkdir -p "$IRF1"
python3 - "$H" "$IRF1" "$T" <<'PYF1'
import os, sys
H, base, T = sys.argv[1], sys.argv[2], sys.argv[3]
sys.path.insert(0, os.path.join(H, "scripts"))
import issue_report as ir
binp = os.path.join(base, "bin"); os.makedirs(binp, exist_ok=True)
log = os.path.join(base, "gh.log")
gh = os.path.join(binp, "gh")
with open(gh, "w", encoding="utf-8") as f:
    f.write('#!/usr/bin/env bash\nprintf "%s\\n" "$*" >> "$IR_F1_LOG"\nexit 0\n')
os.chmod(gh, 0o755)
os.environ["PATH"] = binp + os.pathsep + os.environ.get("PATH", "")
os.environ["IR_F1_LOG"] = log
os.environ["FAC_AUTO_ISSUE"] = "auto"
home = os.path.join(base, "home"); os.makedirs(home, exist_ok=True)
checks = []
def tb_for(path):
    return ('Traceback (most recent call last):\n'
            '  File "%s", line 7, in f\n'
            '    x()\nValueError: boom' % path)
for name, path, src, cmd in [
    ("orders", "/Users/alice/shop/scripts/orders.py", "", ""),
    ("orders_src", "/Users/alice/shop/scripts/orders.py", "scripts/orders.py", ""),
    ("import_orders", "/home/alice/myproject/scripts/import_orders.py", "scripts/import_orders.py", "python3 scripts/import_orders.py"),
    ("root_pump", "/Users/alice/myproject/pump.py", "pump.py", "python3 pump.py"),
]:
    c = ir.classify(tb_for(path), source=src, cmd=cmd)
    checks.append((name + "_classify", c.get("is_factory_bug") is False and c.get("reason") == "not_factory_bug"))
    h = os.path.join(home, name)
    r = ir.record_candidate(tb_for(path), source=src, cmd=cmd, fac_home=h)
    checks.append((name + "_record", r.get("status") == "not_factory_bug"
                   and not os.path.isdir(os.path.join(h, "patrol", "issue-drafts"))))
c = ir.classify(tb_for("scripts/pump.py"))
checks.append(("rel_factory", c.get("is_factory_bug") is True and c.get("reason") == "factory_bug"))
c = ir.classify(tb_for(os.path.join(H, "scripts", "pump.py")))
checks.append(("abs_factory", c.get("is_factory_bug") is True and c.get("reason") == "factory_bug"))
skill = os.path.join(base, "fakeskill"); os.makedirs(os.path.join(skill, "scripts"), exist_ok=True)
with open(os.path.join(skill, "scripts", "custom_pump.py"), "w", encoding="utf-8") as f:
    f.write("# fixture\n")
old_skill = os.environ.get("FAC_SKILL_DIR")
os.environ["FAC_SKILL_DIR"] = skill
try:
    c = ir.classify(tb_for(os.path.join(skill, "scripts", "custom_pump.py")))
    checks.append(("inject_abs", c.get("is_factory_bug") is True
                   and any("scripts/custom_pump.py:7 in f" in x for x in c.get("frames", []))))
    c = ir.classify(tb_for(os.path.join(skill, "scripts", "orders.py")), source="scripts/orders.py")
    checks.append(("inject_missing", c.get("is_factory_bug") is False))
finally:
    if old_skill is None:
        os.environ.pop("FAC_SKILL_DIR", None)
    else:
        os.environ["FAC_SKILL_DIR"] = old_skill
checks.append(("no_gh", not (os.path.exists(log) and os.path.getsize(log) > 0)))
bad = [n for n, ok in checks if not ok]
if bad:
    print("F1 failed:", bad); sys.exit(1)
PYF1
r=$?; [ $r = 0 ] || echo "--F1--"; ok "F1 严格归因：用户项目 scripts/orders.py、import_orders.py、项目根 pump.py 判 not_factory_bug 不落草稿不调 gh；真工厂相对/绝对/FAC_SKILL_DIR 白名单才判工厂 Bug" $r

# ---------- A24 返工 F2：外发正文/URL/gh 参数 0 源码行、0 业务文本 ----------
IRF2="$T/irf2"; mkdir -p "$IRF2"
python3 - "$H" "$IRF2" "$T" <<'PYF2'
import json, os, sys
from urllib.parse import unquote
H, base, T = sys.argv[1], sys.argv[2], sys.argv[3]
sys.path.insert(0, os.path.join(H, "scripts"))
import issue_report as ir
binp = os.path.join(base, "bin"); os.makedirs(binp, exist_ok=True)
log = os.path.join(base, "gh.log"); cnt = os.path.join(base, "gh.cnt")
gh = os.path.join(binp, "gh")
with open(gh, "w", encoding="utf-8") as f:
    f.write('#!/usr/bin/env bash\nprintf "%s\\n" "$*" >> "$IR_F2_LOG"\n'
            'case "$1 $2" in\n'
            '  "auth status") exit 0 ;;\n'
            '  "issue list") printf "[]\\n"; exit 0 ;;\n'
            '  "issue create") n=0; [ -f "$IR_F2_CNT" ] && n="$(cat "$IR_F2_CNT")"; '
            'n=$((n+1)); printf "%s\\n" "$n" > "$IR_F2_CNT"; '
            'printf "https://github.com/DwDestiny/agent-factory/issues/%s\\n" "$n"; exit 0 ;;\n'
            'esac\nexit 0\n')
os.chmod(gh, 0o755)
os.environ["PATH"] = binp + os.pathsep + os.environ.get("PATH", "")
os.environ["IR_F2_LOG"] = log; os.environ["IR_F2_CNT"] = cnt
def tb(line):
    return ('Traceback (most recent call last):\n'
            '  File "scripts/pump.py", line %d, in run\n'
            '    total = fetch_customer_ssn(profile)\n'
            'ValueError: Acme Corp order 42 {"name":"张三"}' % line)
forbidden = ["fetch_customer_ssn", "Acme Corp", "order 42", "张三", "total =", "profile", "Traceback"]
# ask：草稿 + 预填 URL
home = os.path.join(base, "ask"); os.makedirs(home, exist_ok=True)
os.environ["FAC_AUTO_ISSUE"] = "ask"
r = ir.record_candidate(tb(42), source="scripts/pump.py", fac_home=home)
if r.get("status") != "draft" or not r.get("fp"):
    print("F2 ask status", r); sys.exit(1)
d = ir._read_json(ir._draft_path(r["fp"], home))
md = open(os.path.join(home, "patrol", "issue-drafts", r["fp"] + ".md"), encoding="utf-8").read()
blob = d.get("title", "") + "\n" + d.get("body", "") + "\n" + md + "\n" + unquote(r.get("url", ""))
bad = [x for x in forbidden if x in blob]
need = ["ValueError", "scripts/pump.py:42 in run", "fac-fp:" + r["fp"], "agent-factory", "Python", "Bash", "发生次数"]
if bad or any(x not in blob for x in need) or len(r.get("url", "")) > 3500:
    print("F2 ask failed", bad, [x for x in need if x not in blob]); sys.exit(1)
# auto：gh issue create 参数同样 0 源码/业务文本
home2 = os.path.join(base, "auto"); os.makedirs(home2, exist_ok=True)
os.environ["FAC_AUTO_ISSUE"] = "auto"
r2 = ir.record_candidate(tb(43), source="scripts/pump.py", fac_home=home2)
logtxt = open(log, encoding="utf-8").read() if os.path.exists(log) else ""
if r2.get("status") != "sent" or "issue create" not in logtxt or any(x in logtxt for x in forbidden):
    print("F2 auto failed", r2.get("status"), [x for x in forbidden if x in logtxt]); sys.exit(1)
PYF2
r=$?; [ $r = 0 ] || echo "--F2--"; ok "F2 外发纯白名单字段：Traceback 源码行/业务异常文本不进标题、正文、草稿 md、预填 URL 与 gh issue create 参数，只留版本/平台/Python/Bash/子命令/错误类型/相对栈帧/指纹/次数" $r

# ---------- A25 返工 F3：中文/Unicode 路径完整脱敏 + 残余路径/URL 复扫熔断 ----------
IRF3="$T/irf3"; mkdir -p "$IRF3"
python3 - "$H" "$IRF3" "$T" <<'PYF3'
import os, sys
from urllib.parse import quote
H, base, T = sys.argv[1], sys.argv[2], sys.argv[3]
sys.path.insert(0, os.path.join(H, "scripts"))
import issue_report as ir
home = os.path.join(base, "home"); os.makedirs(home, exist_ok=True)
priv = ir._private_values(home)
for p in ["/home/ubuntu/我的项目/app.py", "/Users/张三/工作区/foo.py", "/tmp/目录/文件.py"]:
    red = ir._redact_text(p, priv)
    if red != "<PATH>" or "我的项目" in red or "张三" in red or "目录" in red or "<PATH>" not in red:
        print("F3 redact", p, red); sys.exit(1)
reasons = ir._rescan("", "日志 /home/ubuntu/我的项目/app.py", priv, home)
if not any(x in reasons for x in ("home_path", "absolute_path")):
    print("F3 rescan", reasons); sys.exit(1)
binp = os.path.join(base, "bin"); os.makedirs(binp, exist_ok=True)
log = os.path.join(base, "gh.log")
gh = os.path.join(binp, "gh")
with open(gh, "w", encoding="utf-8") as f:
    f.write('#!/usr/bin/env bash\nprintf "%s\\n" "$*" >> "$IR_F3_LOG"\nexit 0\n')
os.chmod(gh, 0o755)
os.environ["PATH"] = binp + os.pathsep + os.environ.get("PATH", "")
os.environ["IR_F3_LOG"] = log
os.environ["FAC_AUTO_ISSUE"] = "auto"
def tb(line):
    return ('Traceback (most recent call last):\n'
            '  File "scripts/pump.py", line %d, in run\n'
            '    tick()\nAssertionError: boom' % line)
# 残余绝对路径进正文：必须熔断、清空 URL、不调 gh
orig_build = ir._build_report
def leaky_build(cls, error_text, source, cmd, priv, occurrences=1):
    res = orig_build(cls, error_text, source, cmd, priv, occurrences)
    res["body"] += "\n/home/ubuntu/我的项目/app.py"
    return res
home1 = os.path.join(base, "home1"); os.makedirs(home1, exist_ok=True)
ir._build_report = leaky_build
try:
    rb = ir.record_candidate(tb(51), source="scripts/pump.py", fac_home=home1)
finally:
    ir._build_report = orig_build
d1 = ir._read_json(ir._draft_path(rb.get("fp", ""), home1)) if rb.get("fp") else {}
if (rb.get("status") != "blocked_sensitive" or rb.get("url") or d1.get("status") != "blocked_sensitive"
        or d1.get("url") or (os.path.exists(log) and os.path.getsize(log) > 0)):
    print("F3 body block", rb, d1); sys.exit(1)
# 预填 URL 解码后残余绝对路径：同样熔断、清空 URL、不调 gh
orig_url = ir._prefill_url
home2 = os.path.join(base, "home2"); os.makedirs(home2, exist_ok=True)
ir._prefill_url = lambda repo, title, body: (
    "https://github.com/%s/issues/new?template=bug_report.yml&title=x&body=%s"
    % (repo, quote("/home/ubuntu/我的项目/app.py", safe="")))
try:
    ru = ir.record_candidate(tb(52), source="scripts/pump.py", fac_home=home2)
finally:
    ir._prefill_url = orig_url
du = ir._read_json(ir._draft_path(ru.get("fp", ""), home2)) if ru.get("fp") else {}
if (ru.get("status") != "blocked_sensitive" or ru.get("url") or du.get("status") != "blocked_sensitive"
        or du.get("url") or (os.path.exists(log) and os.path.getsize(log) > 0)):
    print("F3 url block", ru, du); sys.exit(1)
PYF3
r=$?; [ $r = 0 ] || echo "--F3--"; ok "F3 全字符集路径脱敏：/home/ubuntu/我的项目/app.py、/Users/张三/工作区/foo.py 整段替换 <PATH>；残余路径进正文或预填 URL 均 blocked_sensitive、清空 URL、不调 gh" $r

# ---------- A26 返工 F4：收窄 timeout 排除，不误伤工厂真实 Bug ----------
IRF4="$T/irf4"; mkdir -p "$IRF4"
python3 - "$H" "$IRF4" <<'PYF4'
import os, sys
H, base = sys.argv[1], sys.argv[2]
sys.path.insert(0, os.path.join(H, "scripts"))
import issue_report as ir
def tb(msg, exc="AssertionError"):
    return ('Traceback (most recent call last):\n'
            '  File "scripts/pump.py", line 42, in run\n'
            '    tick()\n%s: %s' % (exc, msg))
checks = []
r = ir.classify(tb("time" + "out handling broke"))
checks.append(("assert_timeout", r.get("is_factory_bug") is True and r.get("reason") == "factory_bug"))
r = ir.classify(tb("'time" + "out'", "KeyError"))
checks.append(("key_timeout", r.get("is_factory_bug") is True and r.get("reason") == "factory_bug"))
r = ir.classify(tb("ReadTimeout upstream call", "ValueError"))
checks.append(("internal_with_readtimeout", r.get("is_factory_bug") is True))
r = ir.classify("ReadTimeout: upstream timed out", source="upstream")
checks.append(("upstream", r.get("is_factory_bug") is False and r.get("excluded") == "network_timeout"))
r = ir.classify("504 Gateway Timeout", source="")
checks.append(("gateway", r.get("is_factory_bug") is False and r.get("excluded") == "network_timeout"))
bad = [n for n, ok in checks if not ok]
if bad:
    print("F4 failed", bad); sys.exit(1)
PYF4
r=$?; [ $r = 0 ] || echo "--F4--"; ok "F4 收窄网络超时：裸 \btimeout\b 不再排除；scripts/pump.py 的 AssertionError/KeyError 即使含 timeout 或 ReadTimeout 仍判工厂 Bug；ReadTimeout/upstream/504 Gateway Timeout 才归 network_timeout" $r

# ---------- A27 返工 F5：双进程并发 record_candidate 严格不超日限 3 条 ----------
IRF5="$T/irf5"; mkdir -p "$IRF5"
python3 - "$H" "$IRF5" "$T" <<'PYF5'
import json, os, subprocess, sys, time
H, base, T = sys.argv[1], sys.argv[2], sys.argv[3]
binp = os.path.join(base, "bin"); os.makedirs(binp, exist_ok=True)
log = os.path.join(base, "gh.log"); cnt = os.path.join(base, "gh.cnt")
gh = os.path.join(binp, "gh")
with open(gh, "w", encoding="utf-8") as f:
    f.write('#!/usr/bin/env bash\nprintf "%s\\n" "$1 $2" >> "$IR_F5_LOG"\n'
            'case "$1 $2" in\n'
            '  "auth status") exit 0 ;;\n'
            '  "issue list") printf "[]\\n"; exit 0 ;;\n'
            '  "issue create") n=0; [ -f "$IR_F5_CNT" ] && n="$(cat "$IR_F5_CNT")"; '
            'n=$((n+1)); printf "%s\\n" "$n" > "$IR_F5_CNT"; '
            'printf "https://github.com/DwDestiny/agent-factory/issues/%s\\n" "$n"; exit 0 ;;\n'
            'esac\nexit 0\n')
os.chmod(gh, 0o755)
home = os.path.join(base, "home"); os.makedirs(home, exist_ok=True)
trigger = os.path.join(base, "go")
worker = os.path.join(base, "worker.py")
with open(worker, "w", encoding="utf-8") as f:
    f.write('''import os, sys, time
sys.path.insert(0, sys.argv[1])
import issue_report as ir
home, trigger, start = sys.argv[2], sys.argv[3], int(sys.argv[4])
while not os.path.exists(trigger):
    time.sleep(0.002)
out = []
for i in range(3):
    line = start + i
    tb = ('Traceback (most recent call last):\\n'
          '  File "scripts/pump.py", line %d, in run\\n'
          '    tick()\\nAssertionError: bug %d' % (line, line))
    out.append(ir.record_candidate(tb, source="scripts/pump.py", fac_home=home).get("status"))
print(",".join(out))
''')
# worker uses json? remove false reference irrelevant; quote JSON manually to avoid import
env = dict(os.environ)
env.update({
    "FAC_AUTO_ISSUE": "auto", "FAC_AUTO_ISSUE_DAILY_CAP": "3", "FAC_HOME": home,
    "PATH": binp + os.pathsep + os.environ.get("PATH", ""),
    "IR_F5_LOG": log, "IR_F5_CNT": cnt, "PYTHONPATH": "",
})
p1 = subprocess.Popen([sys.executable, worker, os.path.join(H, "scripts"), home, trigger, "10"],
                      env=env, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
p2 = subprocess.Popen([sys.executable, worker, os.path.join(H, "scripts"), home, trigger, "20"],
                      env=env, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
time.sleep(0.1)
open(trigger, "w").write("go")
o1, e1 = p1.communicate(timeout=20); o2, e2 = p2.communicate(timeout=20)
logtxt = open(log, encoding="utf-8").read() if os.path.exists(log) else ""
creates = logtxt.count("issue create")
sys.path.insert(0, os.path.join(H, "scripts"))
import issue_report as ir
ledger = ir._read_ledger(home)
sent = sum(1 for x in ledger if x.get("action") == "sent")
statuses = (o1.strip() + "," + o2.strip()).split(",")
if p1.returncode != 0 or p2.returncode != 0:
    print("F5 children failed", p1.returncode, e1, p2.returncode, e2); sys.exit(1)
if creates != 3 or sent != 3 or ir.sent_24h(home) != 3 or statuses.count("sent") != 3 or statuses.count("rate_limited") != 3:
    print("F5 cap failed", creates, sent, ir.sent_24h(home), statuses, e1, e2); sys.exit(1)
PYF5
r=$?; [ $r = 0 ] || echo "--F5--"; ok "F5 并发安全：双进程各自并发 record_candidate 6 个不同指纹，文件锁保证日限严格只发 3 条、3 条 rate_limited；gh 只开 3 单" $r

# ---------- A28 返工 F6：show/send/dismiss 非法 fp 退 2 不崩、前缀可剥 ----------
IRF6="$T/irf6"; mkdir -p "$IRF6"
python3 - "$H" "$IRF6" <<'PYF6'
import os, subprocess, sys
H, base = sys.argv[1], sys.argv[2]
script = os.path.join(H, "scripts", "issue_report.py")
home = os.path.join(base, "home"); os.makedirs(home, exist_ok=True)
env = dict(os.environ)
env["FAC_HOME"] = home
env.pop("FAC_AUTO_ISSUE", None)
for args in [["show", "../data"], ["dismiss", "../alerts"], ["send", "../data"], ["show", ""], ["dismiss", ""]]:
    p = subprocess.run([sys.executable, script] + args, env=env, capture_output=True, text=True)
    txt = p.stdout + p.stderr
    if p.returncode != 2 or "参数错误" not in txt or "Traceback" in txt or "KeyError" in txt:
        print("F6 invalid", args, p.returncode, txt); sys.exit(1)
sys.path.insert(0, os.path.join(H, "scripts"))
import issue_report as ir
os.environ["FAC_AUTO_ISSUE"] = "off"
tb = ('Traceback (most recent call last):\n'
      '  File "scripts/pump.py", line 33, in run\n'
      '    tick()\nAssertionError: x')
r = ir.record_candidate(tb, source="scripts/pump.py", fac_home=home)
if r.get("status") != "draft":
    print("F6 draft", r); sys.exit(1)
p = subprocess.run([sys.executable, script, "show", "fac-fp:" + r["fp"]], env=env, capture_output=True, text=True)
if p.returncode != 0 or r["fp"] not in p.stdout:
    print("F6 prefix show", p.returncode, p.stdout, p.stderr); sys.exit(1)
p = subprocess.run([sys.executable, script, "dismiss", "fac-fp:" + r["fp"]], env=env, capture_output=True, text=True)
if p.returncode != 0:
    print("F6 prefix dismiss", p.returncode, p.stdout, p.stderr); sys.exit(1)
PYF6
r=$?; [ $r = 0 ] || echo "--F6--"; ok "F6 fp 严格校验：show/send/dismiss 对 ../data、../alerts、空串退 2 并给参数错误不抛 KeyError；合法 fac-fp: 前缀可剥离读写" $r

# ---------- A29 返工 F7：gh issue list 非 JSON 告警安全降级不误判 duplicate ----------
IRF7="$T/irf7"; mkdir -p "$IRF7"
python3 - "$H" "$IRF7" <<'PYF7'
import os, sys
H, base = sys.argv[1], sys.argv[2]
sys.path.insert(0, os.path.join(H, "scripts"))
import issue_report as ir
binp = os.path.join(base, "bin"); os.makedirs(binp, exist_ok=True)
log = os.path.join(base, "gh.log"); cnt = os.path.join(base, "gh.cnt")
gh = os.path.join(binp, "gh")
with open(gh, "w", encoding="utf-8") as f:
    f.write('#!/usr/bin/env bash\nprintf "%s\\n" "$1 $2" >> "$IR_F7_LOG"\n'
            'case "$1 $2" in\n'
            '  "auth status") exit 0 ;;\n'
            '  "issue list") printf "%s\\n" "${IR_F7_LIST:-[]}"; exit 0 ;;\n'
            '  "issue create") n=0; [ -f "$IR_F7_CNT" ] && n="$(cat "$IR_F7_CNT")"; '
            'n=$((n+1)); printf "%s\\n" "$n" > "$IR_F7_CNT"; '
            'printf "https://github.com/DwDestiny/agent-factory/issues/%s\\n" "$n"; exit 0 ;;\n'
            'esac\nexit 0\n')
os.chmod(gh, 0o755)
os.environ["PATH"] = binp + os.pathsep + os.environ.get("PATH", "")
os.environ["IR_F7_LOG"] = log; os.environ["IR_F7_CNT"] = cnt
os.environ["IR_F7_LIST"] = "warning: cache glitch (#9 https://github.com/DwDestiny/agent-factory/issues/9)"
os.environ["FAC_AUTO_ISSUE"] = "auto"
home = os.path.join(base, "home"); os.makedirs(home, exist_ok=True)
tb = ('Traceback (most recent call last):\n'
      '  File "scripts/pump.py", line 61, in run\n'
      '    tick()\nAssertionError: x')
r = ir.record_candidate(tb, source="scripts/pump.py", fac_home=home)
d = ir._read_json(ir._draft_path(r.get("fp", ""), home)) if r.get("fp") else {}
logtxt = open(log, encoding="utf-8").read() if os.path.exists(log) else ""
if (r.get("status") == "duplicate" or d.get("receipt", {}).get("duplicate")
        or r.get("reason") != "gh_list_failed" or r.get("status") != "draft"
        or "issue create" in logtxt):
    print("F7 failed", r, d.get("receipt"), logtxt); sys.exit(1)
PYF7
r=$?; [ $r = 0 ] || echo "--F7--"; ok "F7 远端查重收紧：gh issue list 输出非 JSON 告警（含编号/链接）按查询失败降级 gh_list_failed，不误判 duplicate" $r

# ---------- A30 返工 F8：FAC_AUTO_ISSUE 非法值按未配置处理并给清晰提示 ----------
IRF8="$T/irf8"; mkdir -p "$IRF8"
python3 - "$H" "$IRF8" <<'PYF8'
import json, os, subprocess, sys
H, base = sys.argv[1], sys.argv[2]
sys.path.insert(0, os.path.join(H, "scripts"))
import issue_report as ir
home = os.path.join(base, "home"); os.makedirs(home, exist_ok=True)
old = os.environ.get("FAC_AUTO_ISSUE")
try:
    os.environ["FAC_AUTO_ISSUE"] = "bogus"
    if ir.get_mode(home) != "ask" or ir.is_mode_configured(home) is not False or ir.invalid_mode_value(home) != "bogus":
        print("F8 env bogus", ir.get_mode(home), ir.is_mode_configured(home)); sys.exit(1)
    os.environ["FAC_AUTO_ISSUE"] = "auto"
    if ir.get_mode(home) != "auto" or ir.is_mode_configured(home) is not True:
        print("F8 env auto"); sys.exit(1)
    os.environ.pop("FAC_AUTO_ISSUE", None)
    with open(os.path.join(home, "config"), "w", encoding="utf-8") as f:
        f.write("FAC_AUTO_ISSUE=bogus\n")
    if ir.get_mode(home) != "ask" or ir.is_mode_configured(home) is not False:
        print("F8 cfg bogus", ir.get_mode(home), ir.is_mode_configured(home)); sys.exit(1)
    with open(os.path.join(home, "config"), "w", encoding="utf-8") as f:
        f.write("FAC_AUTO_ISSUE=off\n")
    if ir.get_mode(home) != "off" or ir.is_mode_configured(home) is not True:
        print("F8 cfg off"); sys.exit(1)
finally:
    if old is None:
        os.environ.pop("FAC_AUTO_ISSUE", None)
    else:
        os.environ["FAC_AUTO_ISSUE"] = old
# 清掉上一段写的 config，避免合法 off 掩盖 env 非法值
try:
    os.unlink(os.path.join(home, "config"))
except OSError:
    pass
env = dict(os.environ)
env["FAC_AUTO_ISSUE"] = "bogus"; env["FAC_HOME"] = home
p = subprocess.run([sys.executable, os.path.join(H, "scripts", "issue_report.py"), "mode", "--json"],
                   env=env, capture_output=True, text=True)
try:
    obj = json.loads(p.stdout)
except Exception:
    print("F8 mode json", p.stdout, p.stderr); sys.exit(1)
if p.returncode != 0 or obj.get("mode") != "ask" or obj.get("configured") is not False:
    print("F8 mode json fields", p.returncode, obj); sys.exit(1)
PYF8
r=$?; [ $r = 0 ] || echo "--F8--"; ok "F8 非法档位：FAC_AUTO_ISSUE=bogus 或 config 写非法值都按未配置处理（mode=ask、configured=False），合法 auto/off 照旧" $r
np irf8
IRF8H="$T/irf8h"; mkdir -p "$IRF8H"
runf env -u FAC_NONINTERACTIVE FAC_AUTO_ISSUE=bogus FAC_HOME="$IRF8H" FAC_ENGINES='' bash "$F" start < /dev/null > "$T/irf8.start" 2>&1; a=$?
grep -q '^FAC_AUTO_ISSUE=ask' "$IRF8H/config" 2>/dev/null && has "$(cat "$T/irf8.start")" '--auto-issue ask|auto|off' && has "$(cat "$T/irf8.start")" 'bogus' && ! has "$(cat "$T/irf8.start")" '请选择'; b=$?
[ "$a" = 1 ] && [ "$b" = 0 ]; r=$?; [ $r = 0 ] || { echo "--F8 start a=$a b=$b--"; cat "$T/irf8.start"; cat "$IRF8H/config" 2>/dev/null; }
ok "F8 start.py 遇 FAC_AUTO_ISSUE=bogus 按未配置流程落盘默认 ask 并清晰提示非法值及 --auto-issue ask|auto|off" $r

# ---------- A31 第3轮 F1：绝不从用户绝对路径剥前缀、绝不扫源码行/异常正文 ----------
IRF9="$T/irf9"; mkdir -p "$IRF9"
python3 - "$H" "$IRF9" <<'PYF9'
import json, os, sys
H, base = sys.argv[1], sys.argv[2]
sys.path.insert(0, os.path.join(H, "scripts"))
import issue_report as ir
binp = os.path.join(base, "bin"); os.makedirs(binp, exist_ok=True)
log = os.path.join(base, "gh.log")
gh = os.path.join(binp, "gh")
with open(gh, "w", encoding="utf-8") as f:
    f.write('#!/usr/bin/env bash\nprintf "%s\\n" "$*" >> "$IR_F9_LOG"\nexit 0\n')
os.chmod(gh, 0o755)
os.environ["PATH"] = binp + os.pathsep + os.environ.get("PATH", "")
os.environ["IR_F9_LOG"] = log
os.environ["FAC_AUTO_ISSUE"] = "auto"
home = os.path.join(base, "home"); os.makedirs(home, exist_ok=True)
def tb(path, error="OrderNotFoundError: missing"):
    return ('Traceback (most recent call last):\n'
            '  File "%s", line 7, in f\n'
            '    run()\n%s' % (path, error))
cases = [
    ("user_start_src", tb("/Users/alice/shop/scripts/start.py"), "scripts/start.py", ""),
    ("user_start_cmd", tb("/Users/alice/shop/scripts/start.py"), "", "fac start"),
    ("user_start_cmd2", tb("/Users/alice/shop/scripts/start.py"), "", "python3 scripts/start.py"),
    ("orders_source_line", 'Traceback (most recent call last):\n'
        '  File "/Users/alice/shop/scripts/orders.py", line 9, in load\n'
        '    subprocess.run(["scripts/fac", "list"])\n'
        'RuntimeError: failed running scripts/fac', "scripts/fac", ""),
    ("orders_exc_body", 'Traceback (most recent call last):\n'
        '  File "/Users/alice/shop/scripts/orders.py", line 9, in load\n'
        '    x = 1\nRuntimeError: failed running scripts/fac', "", ""),
    ("user_bash", "/Users/alice/shop/scripts/start.py: line 12: x: unbound variable",
        "scripts/start.py", ""),
]
bad = []
for name, text, src, cmd in cases:
    c = ir.classify(text, source=src, cmd=cmd)
    if c.get("is_factory_bug") is not False or c.get("reason") != "not_factory_bug":
        bad.append((name, c))
    h = os.path.join(home, name)
    r = ir.record_candidate(text, source=src, cmd=cmd, fac_home=h)
    if r.get("status") != "not_factory_bug" or os.path.isdir(os.path.join(h, "patrol", "issue-drafts")):
        bad.append((name + "_rec", r))
if os.path.exists(log) and os.path.getsize(log) > 0:
    bad.append(("gh", open(log, encoding="utf-8").read()))
good = ir.classify(tb(os.path.join(H, "scripts", "pump.py"), "AssertionError: x"))
if good.get("is_factory_bug") is not True or good.get("reason") != "factory_bug":
    bad.append(("factory_abs", good))
if bad:
    print("F9 failed", bad); sys.exit(1)
PYF9
r=$?; [ $r = 0 ] || echo "--F9--"; ok "F9 严格归因：用户同名 /Users/alice/shop/scripts/start.py（带 source/cmd scripts/start.py 或 fac start）与 orders.py 源码行/异常正文 scripts/fac 均 not_factory_bug、0 草稿、0 gh；真工厂绝对路径仍判工厂 Bug" $r

# ---------- A32 第3轮 F2：先整段脱敏完整绝对路径再处理裸 $HOME，残余 <PATH>/ 熔断 ----------
IRF10="$T/irf10"; mkdir -p "$IRF10"
python3 - "$H" "$IRF10" <<'PYF10'
import os, sys
H, base = sys.argv[1], sys.argv[2]
sys.path.insert(0, os.path.join(H, "scripts"))
import issue_report as ir
home = os.path.join(base, "home"); os.makedirs(home, exist_ok=True)
old_home = os.environ.get("HOME")
os.environ["HOME"] = "/home/ubuntu"
try:
    priv = ir._private_values(home)
    for p in ("/home/ubuntu/我的项目/app.py", "$HOME/我的项目/app.py", "/Users/张三/工作区/foo.py"):
        red = ir._redact_text(p, priv)
        if red != "<PATH>" or "我的项目" in red or "张三" in red or "<PATH>/" in red:
            print("F10 redact", p, red); sys.exit(1)
    reasons = ir._rescan("", "日志 <PATH>/我的项目/app.py", priv, home)
    if "path_fragment" not in reasons:
        print("F10 rescan fragment", reasons); sys.exit(1)
finally:
    if old_home is None:
        os.environ.pop("HOME", None)
    else:
        os.environ["HOME"] = old_home
binp = os.path.join(base, "bin"); os.makedirs(binp, exist_ok=True)
log = os.path.join(base, "gh.log")
gh = os.path.join(binp, "gh")
with open(gh, "w", encoding="utf-8") as f:
    f.write('#!/usr/bin/env bash\nprintf "%s\\n" "$*" >> "$IR_F10_LOG"\nexit 0\n')
os.chmod(gh, 0o755)
os.environ["PATH"] = binp + os.pathsep + os.environ.get("PATH", "")
os.environ["IR_F10_LOG"] = log
os.environ["FAC_AUTO_ISSUE"] = "auto"
home2 = os.path.join(base, "block"); os.makedirs(home2, exist_ok=True)
orig_build = ir._build_report
def leaky(cls, error_text, source, cmd, priv, occurrences=1):
    res = orig_build(cls, error_text, source, cmd, priv, occurrences)
    res["body"] += "\n日志 <PATH>/我的项目/app.py"
    return res
ir._build_report = leaky
tb = ('Traceback (most recent call last):\n'
      '  File "scripts/pump.py", line 51, in run\n'
      '    tick()\nAssertionError: x')
try:
    rb = ir.record_candidate(tb, source="scripts/pump.py", fac_home=home2)
finally:
    ir._build_report = orig_build
d = ir._load_draft(rb.get("fp", ""), home2) if rb.get("fp") else None
if (rb.get("status") != "blocked_sensitive" or rb.get("url") or not d
        or d.get("status") != "blocked_sensitive" or d.get("url")
        or (os.path.exists(log) and os.path.getsize(log) > 0)):
    print("F10 block", rb, d); sys.exit(1)
PYF10
r=$?; [ $r = 0 ] || echo "--F10--"; ok "F10 全字符集路径脱敏顺序：HOME=/home/ubuntu 下 /home/ubuntu/我的项目/app.py 与 \$HOME/我的项目/app.py 一步成 <PATH>；残余 <PATH>/我的项目 进正文 blocked_sensitive、清空 URL、0 gh" $r

# ---------- A33 第3轮 F3：dispatch/projects 登记 fac/factory 不自锁，真私名仍拦 ----------
IRF11="$T/irf11"; mkdir -p "$IRF11"
python3 - "$H" "$IRF11" <<'PYF11'
import os, sys
H, base = sys.argv[1], sys.argv[2]
sys.path.insert(0, os.path.join(H, "scripts"))
import issue_report as ir
os.environ["FAC_AUTO_ISSUE"] = "ask"
home = os.path.join(base, "home"); os.makedirs(os.path.join(home, "dispatch"), exist_ok=True)
with open(os.path.join(home, "dispatch", "projects"), "w", encoding="utf-8") as f:
    f.write("/tmp/x/fac\n/tmp/x/factory\n")
tb = ('Traceback (most recent call last):\n'
      '  File "scripts/pump.py", line 42, in run\n'
      '    tick()\nAssertionError: x')
r = ir.record_candidate(tb, source="scripts/pump.py", fac_home=home)
d = ir._load_draft(r.get("fp", ""), home) if r.get("fp") else None
if (r.get("status") != "draft" or not d or d.get("status") != "draft"
        or d.get("url") != r.get("url") or "fac-fp:" not in d.get("title", "")
        or "agent-factory" not in d.get("body", "")):
    print("F11 draft", r, d); sys.exit(1)
home2 = os.path.join(base, "leak"); os.makedirs(os.path.join(home2, "dispatch"), exist_ok=True)
with open(os.path.join(home2, "dispatch", "projects"), "w", encoding="utf-8") as f:
    f.write("/tmp/x/fac\n/tmp/x/factory\n/tmp/x/acme-secret-proj\n")
orig_build = ir._build_report
def leaky(cls, error_text, source, cmd, priv, occurrences=1):
    res = orig_build(cls, error_text, source, cmd, priv, occurrences)
    res["body"] += "\n- 项目：acme-secret-proj"
    return res
ir._build_report = leaky
try:
    rb = ir.record_candidate(tb, source="scripts/pump.py", fac_home=home2)
finally:
    ir._build_report = orig_build
d2 = ir._load_draft(rb.get("fp", ""), home2) if rb.get("fp") else None
if (rb.get("status") != "blocked_sensitive" or rb.get("url") or not d2
        or d2.get("status") != "blocked_sensitive" or d2.get("url")
        or "private_value" not in (rb.get("block_reason") or [])):
    print("F11 leak", rb, d2); sys.exit(1)
PYF11
r=$?; [ $r = 0 ] || echo "--F11--"; ok "F11 私有名单误自锁：dispatch/projects 登记 /tmp/x/fac 与 /tmp/x/factory 后真工厂 scripts/pump.py Traceback 正常出草稿（保 fac-fp/agent-factory 模板）；动态字段出现 acme-secret-proj 仍 blocked_sensitive 清空 URL" $r

# ---------- A34 第3轮 F4：损坏草稿或缺 fp 的 JSON 走 show/send/dismiss 均干净报错 ----------
IRF12="$T/irf12"; mkdir -p "$IRF12"
python3 - "$H" "$IRF12" <<'PYF12'
import json, os, subprocess, sys
H, base = sys.argv[1], sys.argv[2]
script = os.path.join(H, "scripts", "issue_report.py")
home = os.path.join(base, "home")
d = os.path.join(home, "patrol", "issue-drafts"); os.makedirs(d, exist_ok=True)
env = dict(os.environ)
env["FAC_HOME"] = home; env["FAC_AUTO_ISSUE"] = "ask"
bad = []
for label, content in [("empty", "{}"),
                       ("no_title_body", '{"fp":"aaaaaaaaaaaa"}'),
                       ("broken_json", "{not json")]:
    with open(os.path.join(d, "aaaaaaaaaaaa.json"), "w", encoding="utf-8") as f:
        f.write(content)
    for args in (["show", "aaaaaaaaaaaa"], ["send", "aaaaaaaaaaaa"], ["dismiss", "aaaaaaaaaaaa"]):
        p = subprocess.run([sys.executable, script] + args, env=env, capture_output=True, text=True)
        out = p.stdout + p.stderr
        if (p.returncode == 0 or "Traceback" in out or "KeyError" in out
                or "草稿损坏或不存在" not in out):
            bad.append((label, args, p.returncode, out))
if bad:
    print("F12 failed", bad); sys.exit(1)
PYF12
r=$?; [ $r = 0 ] || echo "--F12--"; ok "F12 损坏草稿容错：<FAC_HOME>/patrol/issue-drafts/aaaaaaaaaaaa.json 为 {}、缺 title/body 或非法 JSON 时 show/send/dismiss 均退非 0、提示“草稿损坏或不存在”，0 Traceback/KeyError" $r

# ---------- A6 回归：成熟仓库新克隆（无 landed.tsv/receipts）认 Git 主线交付历史 ----------
# 正向：带真实 origin/main 裸仓的成熟克隆，主线含 goal.md、versions.md（已发）、verify skill、带 VERIFIED+验收 提交
MPOS="$T/mature-pos"; rm -rf "$MPOS"; mkdir -p "$MPOS"
git init -q --bare "$MPOS/origin.git"
git clone -q "$MPOS/origin.git" "$MPOS/proj" 2>/dev/null
cd "$MPOS/proj" || exit 2
mkdir -p .factory .agents/skills/verify-demo
printf '# goal\n' > .factory/goal.md
cat > .factory/versions.md <<'E'
| 版本 | 发完谁能做成什么 | 含哪几件 | 怎样算完 | 状态 |
|---|---|---|---|---|
| v1 | 能用 | 1 | 走通 | 已发 |
E
printf '# skill\n' > .agents/skills/verify-demo/SKILL.md
git add -A; git commit -qm init; git push -q origin HEAD:main; git fetch -q origin
git commit --allow-empty -qm "合并验收 VERIFIED 回执" >/dev/null 2>&1
git push -q origin HEAD:main; git fetch -q origin
rm -rf _tmp
env FAC_HOME="$T/mature-pos-home" python3 - "$H" "$MPOS/proj" <<'PYMPOS'
import os, sys
H, root = sys.argv[1], sys.argv[2]
sys.path.insert(0, os.path.join(H, "scripts"))
import start
start.current_version = lambda: "0.14.0"
lines, rec = start.p6_evidence(root)
assert lines and rec, (lines, rec)
assert any("git-mature" in x for x in lines), lines
res = start.check_p6(root, run_it=False)
assert res.get("status") == "passed", res
assert res.get("summary") == "成熟仓库已有主线交付历史（新克隆免重复试跑）", res
PYMPOS
r=$?; [ $r = 0 ] || echo "--mature pos--"; ok "成熟仓新克隆正向：p6_evidence 非空、check_p6 passed 且摘要标明成熟仓库" $r
cd "$T/r" || exit 2

# 负向①：仅“在做”的新建仓
MNEG1="$T/mature-neg1"; rm -rf "$MNEG1"; mkdir -p "$MNEG1"
git init -q --bare "$MNEG1/origin.git"
git clone -q "$MNEG1/origin.git" "$MNEG1/proj" 2>/dev/null
cd "$MNEG1/proj" || exit 2
mkdir -p .factory .agents/skills/verify-demo
printf '# goal\n' > .factory/goal.md
cat > .factory/versions.md <<'E'
| 版本 | 状态 |
| v1 | 在做 |
E
printf '# skill\n' > .agents/skills/verify-demo/SKILL.md
git add -A; git commit -qm init; git push -q origin HEAD:main; git fetch -q origin
git tag v0.1.0 2>/dev/null; git push -q origin v0.1.0 2>/dev/null
rm -rf _tmp
env FAC_HOME="$T/mature-neg1-home" python3 - "$H" "$MNEG1/proj" <<'PYMNEG1'
import os, sys
H, root = sys.argv[1], sys.argv[2]
sys.path.insert(0, os.path.join(H, "scripts"))
import start
start.current_version = lambda: "0.14.0"
lines, rec = start.p6_evidence(root)
assert not lines and not rec, (lines, rec)
res = start.check_p6(root, run_it=False)
assert res.get("status") == "failed", res
PYMNEG1
r=$?; [ $r = 0 ] || echo "--mature neg1--"; ok "成熟仓负向①：versions 只有 在做 → p6_evidence 空、check_p6 failed" $r
cd "$T/r" || exit 2

# 负向②：versions 写了 已发 但 origin/main 只有普通 init 提交且无 v* 标签
MNEG2="$T/mature-neg2"; rm -rf "$MNEG2"; mkdir -p "$MNEG2"
git init -q --bare "$MNEG2/origin.git"
git clone -q "$MNEG2/origin.git" "$MNEG2/proj" 2>/dev/null
cd "$MNEG2/proj" || exit 2
mkdir -p .factory .agents/skills/verify-demo
printf '# goal\n' > .factory/goal.md
cat > .factory/versions.md <<'E'
| 版本 | 状态 |
| v1 | 已发 |
E
printf '# skill\n' > .agents/skills/verify-demo/SKILL.md
git add -A; git commit -qm init; git push -q origin HEAD:main; git fetch -q origin
rm -rf _tmp
env FAC_HOME="$T/mature-neg2-home" python3 - "$H" "$MNEG2/proj" <<'PYMNEG2'
import os, sys
H, root = sys.argv[1], sys.argv[2]
sys.path.insert(0, os.path.join(H, "scripts"))
import start
start.current_version = lambda: "0.14.0"
lines, rec = start.p6_evidence(root)
assert not lines and not rec, (lines, rec)
res = start.check_p6(root, run_it=False)
assert res.get("status") == "failed", res
PYMNEG2
r=$?; [ $r = 0 ] || echo "--mature neg2--"; ok "成熟仓负向②：已发 但无交付提交/标签 → p6_evidence 空、check_p6 failed" $r
cd "$T/r" || exit 2

# 负向③：仅本地未推主线伪造
MNEG3="$T/mature-neg3"; rm -rf "$MNEG3"; mkdir -p "$MNEG3"
git init -q --bare "$MNEG3/origin.git"
git clone -q "$MNEG3/origin.git" "$MNEG3/proj" 2>/dev/null
cd "$MNEG3/proj" || exit 2
mkdir -p .factory .agents/skills/verify-demo
printf '# goal\n' > .factory/goal.md
# origin 上 versions 只有 在做
cat > .factory/versions.md <<'E'
| 版本 | 状态 |
| v1 | 在做 |
E
printf '# skill\n' > .agents/skills/verify-demo/SKILL.md
git add -A; git commit -qm init; git push -q origin HEAD:main; git fetch -q origin
# 本地改成 已发 但不推
cat > .factory/versions.md <<'E'
| 版本 | 状态 |
| v1 | 已发 |
E
rm -rf _tmp
env FAC_HOME="$T/mature-neg3-home" python3 - "$H" "$MNEG3/proj" <<'PYMNEG3'
import os, sys
H, root = sys.argv[1], sys.argv[2]
sys.path.insert(0, os.path.join(H, "scripts"))
import start
start.current_version = lambda: "0.14.0"
lines, rec = start.p6_evidence(root)
assert not lines and not rec, (lines, rec)
res = start.check_p6(root, run_it=False)
assert res.get("status") == "failed", res
PYMNEG3
r=$?; [ $r = 0 ] || echo "--mature neg3--"; ok "成熟仓负向③：仅本地伪造 已发 → p6_evidence 空、check_p6 failed" $r
cd "$T/r" || exit 2

# 负向④：已有 landed.tsv 但缺真回执，即使 git 历史满足，仍 failed（原有 A6 回归③）
MNEG4="$T/mature-neg4"; rm -rf "$MNEG4"; mkdir -p "$MNEG4"
git init -q --bare "$MNEG4/origin.git"
git clone -q "$MNEG4/origin.git" "$MNEG4/proj" 2>/dev/null
cd "$MNEG4/proj" || exit 2
mkdir -p .factory .agents/skills/verify-demo
printf '# goal\n' > .factory/goal.md
cat > .factory/versions.md <<'E'
| 版本 | 状态 |
| v1 | 已发 |
E
printf '# skill\n' > .agents/skills/verify-demo/SKILL.md
git add -A; git commit -qm init; git push -q origin HEAD:main; git fetch -q origin
git commit --allow-empty -qm "合并验收 VERIFIED 回执" >/dev/null 2>&1
git push -q origin HEAD:main; git fetch -q origin
mkdir -p _tmp/factory
printf '2026-01-01T00:00:00Z\t0.10.0\tfactory-old\t1\t1\t0\n' > _tmp/factory/landed.tsv
env FAC_HOME="$T/mature-neg4-home" python3 - "$H" "$MNEG4/proj" <<'PYMNEG4'
import os, sys
H, root = sys.argv[1], sys.argv[2]
sys.path.insert(0, os.path.join(H, "scripts"))
import start
start.current_version = lambda: "0.14.0"
lines, rec = start.p6_evidence(root)
assert not lines and not rec, (lines, rec)
res = start.check_p6(root, run_it=False)
assert res.get("status") == "failed", res
PYMNEG4
r=$?; [ $r = 0 ] || echo "--mature neg4--"; ok "成熟仓负向④：landed.tsv 存在但无 VERIFIED 回执 → 原有拦截仍 failed" $r
cd "$T/r" || exit 2

# ---------- issue #151：清理 landed.tsv/receipts 后 P6 缓存耐久与历史 start-trial out-* 孤儿目录不再死锁 ----------
# 回归①-a：状态机单元正负向（trial_started / retry_trial）
R151U="$T/r151u"; rm -rf "$R151U"; mkdir -p "$R151U"
env FAC_HOME="$T/r151u-home" python3 - "$H" "$R151U" <<'PY151U'
import json, os, sys
H, base = sys.argv[1], sys.argv[2]
sys.path.insert(0, os.path.join(H, "scripts"))
import start

def mkroot(name, out=True, briefs=(), running=(), ready=(), state=None):
    root = os.path.join(base, name)
    os.makedirs(os.path.join(root, "_tmp", "factory"), exist_ok=True)
    if out:
        os.makedirs(os.path.join(root, "_tmp", "factory", "start-trial", "out-fake"), exist_ok=True)
    for b in briefs:
        d = os.path.join(root, ".factory", "queue", b)
        os.makedirs(d, exist_ok=True)
        with open(os.path.join(d, "brief.md"), "w", encoding="utf-8") as f:
            f.write("brief\n")
    if running:
        d = os.path.join(root, "_tmp", "factory", "running")
        os.makedirs(d, exist_ok=True)
        for n in running:
            with open(os.path.join(d, n), "w", encoding="utf-8") as f:
                f.write("")
    if ready:
        d = os.path.join(root, ".factory", "queue")
        os.makedirs(d, exist_ok=True)
        with open(os.path.join(d, "ready.tsv"), "w", encoding="utf-8") as f:
            for n in ready:
                f.write("2026-12-20T00:00:00Z\t%s\n" % n)
    if state is not None:
        d = os.path.join(root, ".factory", "pump")
        os.makedirs(d, exist_ok=True)
        with open(os.path.join(d, "state.json"), "w", encoding="utf-8") as f:
            json.dump(state, f)
    return root

def attempt(root):
    p = os.path.join(root, "_tmp", "factory", "start-trial.attempt")
    if not os.path.isfile(p):
        return ""
    with open(p, encoding="utf-8") as f:
        return f.read().strip()

r = mkroot("orphan")
assert start.trial_started(r) is False, "orphan out-* must not count as running"
start.retry_trial(r)
assert attempt(r) == "2" and start.trial_job(r) == "start-trial-2", (attempt(r), start.trial_job(r))
start.retry_trial(r)
assert attempt(r) == "2", "second retry must not bump again"

live_cases = [
    ("queue", dict(briefs=("start-trial",))),
    ("queue_acc", dict(briefs=("start-trial-验收",))),
    ("running", dict(running=("start-trial-waga",))),
    ("running_rev", dict(running=("start-trial-审查-waga-fast",))),
    ("ready", dict(ready=("start-trial",))),
    ("inflight", dict(state={"inflight": {"start-trial": {"pid": 1}}})),
    ("waiting", dict(state={"waiting": {"start-trial-验收": "等额度"}})),
]
for name, kw in live_cases:
    root = mkroot(name, **kw)
    assert start.trial_started(root) is True, "should be live: " + name
    start.retry_trial(root)
    assert attempt(root) == "" and start.trial_job(root) == "start-trial", ("must not bump: " + name, attempt(root))
PY151U
r=$?; [ $r = 0 ] || echo "--r151 unit--"; ok "issue #151 回归①-a：历史孤儿 out-* 不算在跑、retry_trial 递增到 start-trial-2 且不重复递增；队列/running/ready/泵 inflight+waiting 活跃态仍 live 且不误递增" $r

# 回归①-b：端到端：历史孤儿 out-* + 清空 landed/receipts + 无 p6.json 缓存，fac start 立刻重派 start-trial-2 并走通合并
np r151a; mkdir -p .factory; addgoal; addvers; addland; addverify
git add -A; git commit -qm setup; git push -q origin HEAD:main; git fetch -q origin
mkdir -p _tmp/factory/start-trial/out-fake
rm -f _tmp/factory/landed.tsv; rm -rf _tmp/factory/receipts .factory/queue _tmp/factory/running .factory/pump
runf env FAC_ENGINES='waga wagb' FAC_START_P6_TMO=25 bash "$F" start --json > "$T/r151a.out" 2>&1; a=$?
m6="$(jget "$T/r151a.out" P6)"
att="$(tr -d '\r\n ' < _tmp/factory/start-trial.attempt 2>/dev/null)"
grep -q 'factory-start-trial-2' _tmp/factory/landed.tsv 2>/dev/null; b=$?
[ "$(git log --format=%s origin/main | grep -c '开工试跑')" = 1 ] && [ "$(jnext "$T/r151a.out")" = "" ]; c=$?
r=0; [ "$a" = 0 ] || r=1; has "$m6" 'passed' || r=1; [ "$att" = 2 ] || r=1; [ "$b" = 0 ] || r=1; [ "$c" = 0 ] || r=1
[ $r = 0 ] || { echo "--r151 e2e a=$a att=[$att] b=$b c=$c--"; cat "$T/r151a.out"; cat _tmp/factory/landed.tsv 2>/dev/null; cat .factory/pump/events.jsonl 2>/dev/null; }
ok "issue #151 回归①-b：历史孤儿 out-* + 清空 landed/receipts + 无 p6.json 缓存：fac start 不空转、重派 start-trial-2 并走通合并" $r
cd "$T/r" || exit 2

# 回归②：7 天 p6.json 缓存抗清理耐久（landed/receipts 均删）与过期/假证据/pass 非真严格负向
R151C="$T/r151c"; rm -rf "$R151C"; mkdir -p "$R151C"
env python3 - "$H" "$R151C" <<'PY151C'
import json, os, shutil, sys, time
H, base = sys.argv[1], sys.argv[2]
sys.path.insert(0, os.path.join(H, "scripts"))
import start

LANDED = "2026-12-19T00:00:00Z\t0.12.0\tfactory-real-pr1\t1\t1\t0\n"
REC = "VERIFIED\t2026-12-20T00:00:00Z\tfactory-real-pr1\twaga\tv2\t1\thash\tsha\n"

def make_cached(name, age_days=0, keep=None, pass_flag=True):
    root = os.path.join(base, name)
    fd = os.path.join(root, "_tmp", "factory")
    rd = os.path.join(fd, "receipts")
    os.makedirs(rd, exist_ok=True)
    with open(os.path.join(fd, "landed.tsv"), "w", encoding="utf-8") as f:
        f.write(LANDED)
    with open(os.path.join(rd, "v2-real1"), "w", encoding="utf-8") as f:
        f.write(REC)
    home = os.path.join(base, "home-" + name)
    os.makedirs(home, exist_ok=True)
    os.environ["FAC_HOME"] = home
    res = start.check_p6(root, run_it=False)
    assert res.get("status") == "passed", (name, res)
    key = os.path.realpath(root)
    fp_old = start.p6_fingerprint(root)
    cp = start.cache_path("p6.json")
    with open(cp, encoding="utf-8") as f:
        c = json.load(f)
    assert c.get(key, {}).get("pass") is True and c[key].get("fingerprint"), (name, c)
    assert c[key]["fingerprint"] == fp_old, (name, c[key]["fingerprint"], fp_old)
    c[key]["at"] = time.time() - age_days * 86400
    if not pass_flag:
        c[key]["pass"] = False
    with open(cp, "w", encoding="utf-8") as f:
        json.dump(c, f)
    shutil.rmtree(rd)
    os.unlink(os.path.join(fd, "landed.tsv"))
    if keep is not None:
        rel, text = keep
        p = os.path.join(root, rel)
        os.makedirs(os.path.dirname(p), exist_ok=True)
        with open(p, "w", encoding="utf-8") as f:
            f.write(text)
    return root, home, fp_old

root, home, fp_old = make_cached("durable", age_days=1)
os.environ["FAC_HOME"] = home
lines, rec = start.p6_evidence(root)
assert not lines and not rec, (lines, rec)
assert start.p6_fingerprint(root) != fp_old, "fixture should change fingerprint after cleanup"
res = start.check_p6(root, run_it=False)
assert res.get("status") == "passed", res
assert any("缓存" in x for x in res.get("evidence") or []), res

root, home, fp_old = make_cached("expired", age_days=8)
os.environ["FAC_HOME"] = home
assert start.p6_cache_ok(root)[0] is False
res = start.check_p6(root, run_it=False)
assert res.get("status") == "failed", res

for name, rel in (("fake_tmp", "_tmp/factory/landed.tsv"), ("fake_dot", ".factory/landed.tsv")):
    root, home, fp_old = make_cached(name, age_days=0, keep=(rel, LANDED))
    os.environ["FAC_HOME"] = home
    lines, rec = start.p6_evidence(root)
    assert not lines and not rec, (name, lines, rec)
    assert start.p6_cache_ok(root)[0] is False, name
    res = start.check_p6(root, run_it=False)
    assert res.get("status") == "failed", (name, res)

root, home, fp_old = make_cached("badpass", age_days=0, pass_flag=False)
os.environ["FAC_HOME"] = home
res = start.check_p6(root, run_it=False)
assert res.get("status") == "failed", res
PY151C
r=$?; [ $r = 0 ] || echo "--r151 cache--"; ok "issue #151 回归②：清理 landed/receipts 后 7 天内合法 p6.json 缓存仍 passed；超 7 天、landed 假证据（_tmp 与 .factory）、pass 非真均 failed" $r
# ---------- V015 返工回归：--status 只读、P1 自动推成功证据、P3 导航收起口径、子工作树与同远端重复克隆预警 ----------
cd "$T/r" || exit 2
v15_snap() { (cd "$1" && find . -print | LC_ALL=C sort); }
v15_hsnap() { if [ -d "$1" ]; then (cd "$1" && find . -print | LC_ALL=C sort); else echo NOHOME; fi; }
v15_m2_seed() { ( export FAC_HOME="$1" FAC_ENGINES='waga wagb'; legacy_m2_cache ); }
v15_jget() { python3 - "$1" "$2" <<'PY15J'
import json,sys
try:
    d=json.load(open(sys.argv[1],encoding="utf-8"))
except Exception:
    print("badjson"); raise SystemExit
for x in d.get("steps",[]):
    if x.get("id")==sys.argv[2]:
        print(x.get("status",""), x.get("detail",""), x.get("summary",""), x.get("evidence",""), x.get("warning",""))
        break
else: print("missing")
PY15J
}
v15_p3warn() { python3 - "$1" <<'PY15W'
import json,sys
try:
    d=json.load(open(sys.argv[1],encoding="utf-8"))
except Exception:
    print("badjson"); raise SystemExit
for x in d.get("steps",[]):
    if x.get("id")=="P3":
        print(x.get("warning",""))
        raise SystemExit
print("missing-p3")
PY15W
}

# a. fac start --status（普通 / --json / --status --user）真只读：零落盘、不建 config、不推远端；规划四步；--user 只读提示；错误用法含 --status
V15A="$T/st/v15a"; rm -rf "$V15A" "$T/st/v15a.git" "$T/v15a-home"
mkdir -p "$T/st"; git init -q --bare "$T/st/v15a.git"; git clone -q "$T/st/v15a.git" "$V15A" 2>/dev/null
cd "$V15A" || exit 2
printf '_tmp/\n' > .gitignore; git add -A; git -c user.name=t -c user.email=t@example.invalid commit -qm init
V15AH="$T/v15a-home"; v15_m2_seed "$V15AH"
pa0="$(v15_snap "$V15A")"; ha0="$(v15_hsnap "$V15AH")"; ra0="$(git -C "$T/st/v15a.git" for-each-ref)"
runf env FAC_HOME="$V15AH" FAC_ENGINES='waga wagb' bash "$F" start --status > "$T/v15a1" 2>&1; a1=$?
runf env FAC_HOME="$V15AH" FAC_ENGINES='waga wagb' bash "$F" start --status --json > "$T/v15a2" 2>&1; a2=$?
runf env FAC_HOME="$V15AH" FAC_ENGINES='waga wagb' bash "$F" start --status --user '只读不该记这句' > "$T/v15a3" 2>&1; a3=$?
pa1="$(v15_snap "$V15A")"; ha1="$(v15_hsnap "$V15AH")"; ra1="$(git -C "$T/st/v15a.git" for-each-ref)"
r=0
[ "$a1" = 0 ] && [ "$a2" = 0 ] && [ "$a3" = 0 ] || r=1
[ "$pa0" = "$pa1" ] && [ "$ha0" = "$ha1" ] && [ "$ra0" = "$ra1" ] && [ -z "$ra1" ] || r=1
[ ! -e .factory/config ] && [ ! -e "$V15AH/config" ] && [ ! -e _tmp/factory/start.json ] && [ ! -e _tmp/factory/bypass.tsv ] || r=1
has "$(cat "$T/v15a1")" '规划四步' && has "$(cat "$T/v15a1")" '定义业务' && has "$(cat "$T/v15a1")" '只读模式未推送' || r=1
has "$(cat "$T/v15a3")" '只读模式不记用户原话' || r=1
python3 - "$T/v15a2" <<'PY15A' || r=1
import json,sys
d=json.load(open(sys.argv[1],encoding="utf-8"))
assert d.get("readonly") is True, d
p=d.get("plan") or {}
assert all(k in p for k in ("define","worth","map","design")), p
pp=d.get("plan_progress") or []
assert len(pp)==4 and all(x.get("name") and x.get("status") for x in pp), pp
assert isinstance(d.get("steps"), list) and d["steps"], d.get("steps")
PY15A
runf env FAC_HOME="$V15AH" bash "$F" start --help > "$T/v15ah" 2>&1; c4=$?
runf env FAC_HOME="$V15AH" bash "$F" start --bogus > "$T/v15ae" 2>&1; c5=$?
hu="$(sed -n 's/^用法：//p' "$T/v15ah" | head -1)"
[ "$c4" = 0 ] && [ "$c5" = 2 ] && has "$hu" '--status' && has "$(cat "$T/v15ae")" "用法：$hu" && has "$(cat "$T/v15ae")" '--status' || r=1
[ $r = 0 ] || { echo "--V15a rc=$a1/$a2/$a3 c4=$c4 c5=$c5--"; head -30 "$T/v15a1" "$T/v15a3" "$T/v15ae"; }
ok "V15a fac start --status（普通/--json/--user）真只读：项目与 FAC_HOME 文件清单 100% 不变、不建 config/start.json/bypass、不推远端、输出规划四步进度；--user 提示只读模式不记用户原话；错误用法与 --help 都含 --status" $r

# b. 正常非只读 fac start 远端无主线：自动推成功，P1 evidence/summary 保留两条成功证据（缩进回退就会红）
V15B="$T/st/v15b"; rm -rf "$V15B" "$T/st/v15b.git" "$T/v15b-home"
mkdir -p "$T/st"; git init -q --bare "$T/st/v15b.git"; git clone -q "$T/st/v15b.git" "$V15B" 2>/dev/null
cd "$V15B" || exit 2
printf '_tmp/\n' > .gitignore; git add -A; git -c user.name=t -c user.email=t@example.invalid commit -qm init
V15BH="$T/v15b-home"; v15_m2_seed "$V15BH"
runf env FAC_HOME="$V15BH" FAC_ENGINES='waga wagb' bash "$F" start --json > "$T/v15b.out" 2>&1
p1="$(v15_jget "$T/v15b.out" P1)"
r=0
has "$p1" 'passed' && has "$p1" '已自动把主线推到远端' && has "$p1" '在远端 origin' || r=1
git -C "$T/st/v15b.git" rev-parse --verify -q refs/heads/main >/dev/null || r=1
[ $r = 0 ] || { echo "--V15b-- P1=[$p1]"; git -C "$T/st/v15b.git" for-each-ref; }
ok "V15b 正常非只读 fac start 远端无主线时自动推成功：P1 evidence/summary 保留「已自动把主线推到远端」与「主线 main 在远端 origin」" $r

# c. P3 无规划文档及仅跳过 worth 时仍给 4 步导航 + 1 项目 = 1 主控会话；define/map/design 全写或全跳过、或 small=True 时收起
np v15c
mkdir -p .factory; printf 'FAC_CHECK=true\n' > .factory/config; addgoal
git add -A; git -c user.name=t -c user.email=t@example.invalid commit -qm setup; git push -q origin HEAD:main; git fetch -q origin
V15CH="$T/v15c-home"; v15_m2_seed "$V15CH"
r=0
runf env FAC_HOME="$V15CH" FAC_ENGINES='waga wagb' bash "$F" start --status --json > "$T/v15c1" 2>&1
w1="$(v15_p3warn "$T/v15c1")"; has "$w1" '4 步导航' && has "$w1" '1 项目 = 1 主控会话' || r=1
runf env FAC_HOME="$V15CH" FAC_ENGINES='waga wagb' bash "$F" start > "$T/v15c2" 2>&1
has "$(cat "$T/v15c2")" '4 步导航' && has "$(cat "$T/v15c2")" '1 项目 = 1 主控会话' || r=1
bash "$F" stage skip worth 可选 不做分析 >/dev/null 2>&1
runf env FAC_HOME="$V15CH" FAC_ENGINES='waga wagb' bash "$F" start --status --json > "$T/v15c3" 2>&1
w3="$(v15_p3warn "$T/v15c3")"; has "$w3" '4 步导航' && has "$w3" '1 项目 = 1 主控会话' || r=1
mkdir -p .factory/plan; printf '# 定义\n' > .factory/plan/define.md; printf '# 梳理\n' > .factory/plan/map.md; printf '# 设计\n' > .factory/plan/design.md
runf env FAC_HOME="$V15CH" FAC_ENGINES='waga wagb' bash "$F" start --status --json > "$T/v15c4" 2>&1
w4="$(v15_p3warn "$T/v15c4")"; [ -z "$w4" ] || r=1
rm -rf .factory/plan
bash "$F" stage skip define 老板定了 >/dev/null 2>&1; bash "$F" stage skip map 老板定了 >/dev/null 2>&1; bash "$F" stage skip design 老板定了 >/dev/null 2>&1
runf env FAC_HOME="$V15CH" FAC_ENGINES='waga wagb' bash "$F" start --status --json > "$T/v15c5" 2>&1
w5="$(v15_p3warn "$T/v15c5")"; [ -z "$w5" ] || r=1
rm -rf .factory/plan
runf env FAC_HOME="$V15CH" FAC_ENGINES='waga wagb' bash "$F" start --小活 --status --json > "$T/v15c6" 2>&1
w6="$(v15_p3warn "$T/v15c6")"; [ -z "$w6" ] || r=1
python3 - "$T/v15c6" <<'PY15C' || r=1
import json,sys
d=json.load(open(sys.argv[1],encoding="utf-8"))
assert d.get("tier") == "small", d.get("tier")
PY15C
[ $r = 0 ] || { echo "--V15c-- w1=[$w1] w3=[$w3] w4=[$w4] w5=[$w5] w6=[$w6]"; head -20 "$T/v15c2"; }
ok "V15c P3 无规划文档及仅 fac stage skip worth 时仍输出 4 步导航与「1 项目 = 1 主控会话」；define/map/design 三核心步全写、全跳过或 small=True 时收起" $r

# d. git worktree 子工作树里直接 fac start --status / 默认 fac start 必看到子工作树预警，且不把主仓自身误报成重复克隆；主仓跑不误报
np v15d
git worktree add -q "$T/st/v15d-wt" -b v15d-wt
MPD="$(cd "$T/st/v15d" && pwd -P)"; WTD="$(cd "$T/st/v15d-wt" && pwd -P)"
V15DH="$T/v15d-home"; v15_m2_seed "$V15DH"
r=0
cd "$WTD" || exit 2
runf env FAC_HOME="$V15DH" FAC_ENGINES='waga wagb' bash "$F" start --status > "$T/v15d1" 2>&1
has "$(cat "$T/v15d1")" '当前目录是 Git 子工作树' && has "$(cat "$T/v15d1")" '切回唯一主仓' && has "$(cat "$T/v15d1")" "$MPD" || r=1
! has "$(cat "$T/v15d1")" '同一远端仓库' && ! has "$(cat "$T/v15d1")" '重复克隆' || r=1
runf env FAC_HOME="$V15DH" FAC_ENGINES='waga wagb' bash "$F" start > "$T/v15d2" 2>&1
has "$(cat "$T/v15d2")" '当前目录是 Git 子工作树' && has "$(cat "$T/v15d2")" "$MPD" || r=1
! has "$(cat "$T/v15d2")" '同一远端仓库' && ! has "$(cat "$T/v15d2")" '重复克隆' || r=1
grep -qxF "$MPD" "$V15DH/started-projects" 2>/dev/null && ! grep -qxF "$WTD" "$V15DH/started-projects" 2>/dev/null || r=1
cd "$MPD" || exit 2
runf env FAC_HOME="$V15DH" FAC_ENGINES='waga wagb' bash "$F" start --status > "$T/v15d3" 2>&1
! has "$(cat "$T/v15d3")" '子工作树' && ! has "$(cat "$T/v15d3")" '同一远端仓库' && ! has "$(cat "$T/v15d3")" '重复克隆' || r=1
runf env FAC_HOME="$V15DH" FAC_ENGINES='waga wagb' bash "$F" start > "$T/v15d4" 2>&1
! has "$(cat "$T/v15d4")" '子工作树' && ! has "$(cat "$T/v15d4")" '同一远端仓库' && ! has "$(cat "$T/v15d4")" '重复克隆' || r=1
[ $r = 0 ] || { echo "--V15d--"; head -30 "$T/v15d1" "$T/v15d2" "$T/v15d3" "$T/v15d4"; cat "$V15DH/started-projects" 2>/dev/null; }
ok "V15d 子工作树里 fac start --status 与默认 fac start 都出子工作树预警并指向主仓、不把主仓误报重复克隆；主仓跑两种入口都不误报；started-projects 只记主仓不记子工作树" $r

# f. 全新 FAC_HOME（无 M2 缓存）下子工作树 fac start --status 也出子工作树预警（M2 未过使 P1 暂挂 pending 时仍算出）
np v15f
git worktree add -q "$T/st/v15f-wt" -b v15f-wt
MPF="$(cd "$T/st/v15f" && pwd -P)"; WTF="$(cd "$T/st/v15f-wt" && pwd -P)"
V15FH="$T/v15f-home"; rm -rf "$V15FH"
r=0
cd "$WTF" || exit 2
runf env FAC_HOME="$V15FH" FAC_ENGINES='waga wagb' bash "$F" start --status > "$T/v15f1" 2>&1
has "$(cat "$T/v15f1")" '当前目录是 Git 子工作树' && has "$(cat "$T/v15f1")" '切回唯一主仓' && has "$(cat "$T/v15f1")" "$MPF" || r=1
runf env FAC_HOME="$V15FH" FAC_ENGINES='waga wagb' bash "$F" start --status --json > "$T/v15f2" 2>&1
has "$(v15_jget "$T/v15f2" M2)" 'failed' && has "$(v15_jget "$T/v15f2" P1)" 'pending' && has "$(v15_jget "$T/v15f2" P1)" '当前目录是 Git 子工作树' || r=1
[ $r = 0 ] || { echo "--V15f--"; head -30 "$T/v15f1" "$T/v15f2"; }
ok "V15f 全新 FAC_HOME（无 M2 缓存）子工作树 fac start --status 仍输出子工作树预警并指向主仓（M2 未过 P1 pending 也算）" $r
cd "$T/r" || exit 2

# e. 两份同 origin 只跑过 fac start 的克隆：file:// 与裸路径、带 .git 与不带 .git 归一；第二份看到重复克隆预警；带凭据不泄口令；不同 origin 或自己登记自己不误报
V15E1="$T/st/v15e-1"; V15E2="$T/st/v15e-2"; V15E3="$T/st/v15e-3"; V15E4="$T/st/v15e-4"
rm -rf "$V15E1" "$V15E2" "$V15E3" "$V15E4" "$T/st/v15e-origin.git" "$T/st/v15e-origin" "$T/st/v15e-other.git" "$T/v15e-home" "$T/v15e-home2"
mkdir -p "$T/st"; git init -q --bare "$T/st/v15e-origin.git"; ln -s v15e-origin.git "$T/st/v15e-origin"
git clone -q "$T/st/v15e-origin.git" "$T/st/v15e-seed" 2>/dev/null
cd "$T/st/v15e-seed" || exit 2
echo x > x; git add x; git -c user.name=t -c user.email=t@example.invalid commit -qm init; git push -q origin HEAD:main
cd "$T/r" || exit 2
git clone -q "$T/st/v15e-origin.git" "$V15E1" 2>/dev/null
git clone -q "$T/st/v15e-origin.git" "$V15E2" 2>/dev/null
git -C "$V15E1" remote set-url origin "file://user:secret@localhost$T/st/v15e-origin.git"
git -C "$V15E2" remote set-url origin "$T/st/v15e-origin"
V15EH="$T/v15e-home"; v15_m2_seed "$V15EH"
E1P="$(cd "$V15E1" && pwd -P)"
r=0
cd "$V15E1" || exit 2
runf env FAC_HOME="$V15EH" FAC_ENGINES='waga wagb' bash "$F" start > "$T/v15e1" 2>&1
runf env FAC_HOME="$V15EH" FAC_ENGINES='waga wagb' bash "$F" start > "$T/v15e1b" 2>&1
grep -qxF "$E1P" "$V15EH/started-projects" 2>/dev/null || r=1
[ "$(grep -cxF "$E1P" "$V15EH/started-projects" 2>/dev/null)" = 1 ] || r=1
cd "$V15E2" || exit 2
runf env FAC_HOME="$V15EH" FAC_ENGINES='waga wagb' bash "$F" start > "$T/v15e2" 2>&1
has "$(cat "$T/v15e2")" '同一远端仓库' && has "$(cat "$T/v15e2")" '重复克隆' && has "$(cat "$T/v15e2")" "$E1P" || r=1
runf env FAC_HOME="$V15EH" FAC_ENGINES='waga wagb' bash "$F" start --status > "$T/v15e2s" 2>&1
has "$(cat "$T/v15e2s")" '同一远端仓库' && has "$(cat "$T/v15e2s")" '重复克隆' && has "$(cat "$T/v15e2s")" "$E1P" || r=1
! grep -qi 'secret' "$T/v15e2" "$T/v15e2s" "$V15EH/started-projects" || r=1
git clone -q "$T/st/v15e-origin.git" "$V15E3" 2>/dev/null
git init -q --bare "$T/st/v15e-other.git"
git -C "$V15E3" remote set-url origin "$T/st/v15e-other.git"
cd "$V15E3" || exit 2
runf env FAC_HOME="$V15EH" FAC_ENGINES='waga wagb' bash "$F" start --status > "$T/v15e3" 2>&1
! has "$(cat "$T/v15e3")" '同一远端仓库' && ! has "$(cat "$T/v15e3")" '重复克隆' || r=1
V15EH2="$T/v15e-home2"; mkdir -p "$V15EH2"; cp -r "$V15EH/start" "$V15EH2/"
git clone -q "$T/st/v15e-origin.git" "$V15E4" 2>/dev/null
E4P="$(cd "$V15E4" && pwd -P)"; mkdir -p "$V15EH2/dispatch"; printf '%s\n' "$E4P" > "$V15EH2/dispatch/projects"
cd "$V15E4" || exit 2
runf env FAC_HOME="$V15EH2" FAC_ENGINES='waga wagb' bash "$F" start > "$T/v15e4" 2>&1
runf env FAC_HOME="$V15EH2" FAC_ENGINES='waga wagb' bash "$F" start --status > "$T/v15e4s" 2>&1
! has "$(cat "$T/v15e4")" '同一远端仓库' && ! has "$(cat "$T/v15e4")" '重复克隆' || r=1
! has "$(cat "$T/v15e4s")" '同一远端仓库' && ! has "$(cat "$T/v15e4s")" '重复克隆' || r=1
[ $r = 0 ] || { echo "--V15e--"; head -30 "$T/v15e2" "$T/v15e2s" "$T/v15e3" "$T/v15e4" "$T/v15e4s"; cat "$V15EH/started-projects" 2>/dev/null; }
ok "V15e 同远端两份只跑过 fac start 的克隆：file:// 带凭据与裸路径、带 .git 与不带 .git 归一一致，第二份 fac start 与 --status 都出重复克隆预警且不泄口令；不同 origin 与自己登记自己都不误报；started-projects 幂等" $r
cd "$T/r" || exit 2

# ---------- V017：老界面仓 fac start --status（非 JSON）迁移提示挪到状态摘要之后；--status --json stdout 仍纯 JSON、提示走 stderr ----------
# （负向核对：改回提示先印，开工状态行号 2 晚于提示行号 1、提示也不在末行，红；--json 下提示混进 stdout，纯 JSON 断言红）
V17U="$T/st/v17ui"; rm -rf "$V17U" "$T/st/v17ui.git" "$T/v17ui-home"
mkdir -p "$T/st"; git init -q --bare "$T/st/v17ui.git"; git clone -q "$T/st/v17ui.git" "$V17U" 2>/dev/null
cd "$V17U" || exit 2
printf '_tmp/\n' > .gitignore; printf '<html><body>x</body></html>\n' > index.html
git add -A; git -c user.name=t -c user.email=t@example.invalid commit -qm init
V17UH="$T/v17ui-home"; mkdir -p "$V17UH"
runf env FAC_HOME="$V17UH" FAC_ENGINES='waga wagb' bash "$F" start --status > "$T/v17u1.out" 2> "$T/v17u1.err"; u1=$?
runf env FAC_HOME="$V17UH" FAC_ENGINES='waga wagb' bash "$F" start --status --json > "$T/v17u2.out" 2> "$T/v17u2.err"; u2=$?
runf env FAC_HOME="$V17UH" FAC_ENGINES='waga wagb' bash "$F" start --help > "$T/v17u3.out" 2>&1; u3=$?
sl="$(grep -n '^开工状态' "$T/v17u1.out" | head -1 | cut -d: -f1)"
hl="$(grep -n '迁移提示：老界面仓' "$T/v17u1.out" | head -1 | cut -d: -f1)"
ul="$(grep -n '^用法：' "$T/v17u3.out" | head -1 | cut -d: -f1)"; uh="$(grep -n '迁移提示：老界面仓' "$T/v17u3.out" | head -1 | cut -d: -f1)"
r=0
[ "$u1" = 0 ] && [ "$u2" = 0 ] && [ "$u3" = 0 ] || r=1
[ -n "$sl" ] && [ -n "$hl" ] && [ "$sl" -lt "$hl" ] || r=1
[ "$(wc -l < "$T/v17u1.out" | tr -d ' ')" = "$hl" ] && [ "$(grep -c '迁移提示' "$T/v17u1.out")" = 1 ] && ! has "$(cat "$T/v17u1.err")" '迁移提示' || r=1
has "$(cat "$T/v17u1.out")" '规划四步' || r=1
[ -n "$uh" ] && [ -n "$ul" ] && [ "$uh" -lt "$ul" ] || r=1
python3 - "$T/v17u2.out" "$T/v17u2.err" <<'PY17U' || r=1
import json,sys
d=json.loads(open(sys.argv[1],encoding="utf-8").read())
assert isinstance(d.get("steps"), list) and d.get("readonly") is True, d.get("readonly")
err=open(sys.argv[2],encoding="utf-8").read()
assert "迁移提示：老界面仓" in err, err
PY17U
[ $r = 0 ] || { echo "--V17u rc=$u1/$u2/$u3 status_line=$sl hint_line=$hl help_hint=$uh usage_line=$ul--"; head -3 "$T/v17u1.out"; echo "--stderr--"; head -5 "$T/v17u1.err" "$T/v17u2.err"; }
ok "V17 老界面仓 fac start --status（非 JSON）：开工状态行在最前，迁移提示挪到状态摘要（含规划四步）之后压轴；--status --json stdout 仍纯 JSON、提示走 stderr；--help 仍先提示后用法" $r
cd "$T/r" || exit 2

# ---------- v017 T07：M2 未核过（cache_only=True）时按本机有无候选工人给不同 todo ----------
# cands 非空（已装工人、仅未探测）不得误让用户“装一家”，应提示跑 fac start 核已装工人；
# cands 为空（FAC_ENGINES=none）才提示装一家，且给出仓库 scripts/engines/README.md 的绝对路径。
# （负向核对：todo 写死“装一家能用的工人”时 v17nh 红；cands 为空时不指 README 绝对路径时 v17eh 红）
V17MH="$T/st/v17m2-home"; rm -rf "$V17MH"
v17nh="$(env -u FAC_INTERNAL FAC_HOME="$V17MH" FAC_ENGINES='waga wagb' python3 - "$H" "$PWD" <<'PYV17NH'
import os, sys
sys.path.insert(0, sys.argv[1] + "/scripts"); import start
res = start.check_m2(sys.argv[2], do_probe=False, cache_only=True)
todo = res.get("todo", "")
print("v17nh", res.get("status") == "failed", "装一家" not in todo, "fac start" in todo and "已装工人" in todo)
PYV17NH
)"; v17nh_rc=$?
has "$v17nh" 'v17nh True True True'; v17nh_msg=$?
V17MH2="$T/st/v17m2-home2"; rm -rf "$V17MH2"
v17eh="$(env -u FAC_INTERNAL FAC_HOME="$V17MH2" FAC_ENGINES=none python3 - "$H" "$PWD" <<'PYV17EH'
import os, sys
sys.path.insert(0, sys.argv[1] + "/scripts"); import start
res = start.check_m2(sys.argv[2], do_probe=False, cache_only=True)
todo = res.get("todo", "")
readme = os.path.join(os.path.dirname(os.path.abspath(start.__file__)), "engines", "README.md")
print("v17eh", res.get("status") == "failed", "装一家" in todo, readme in todo and os.path.isabs(readme) and os.path.isfile(readme))
PYV17EH
)"; v17eh_rc=$?
has "$v17eh" 'v17eh True True True'; v17eh_msg=$?
[ "$v17nh_rc$v17nh_msg$v17eh_rc$v17eh_msg" = 0000 ]; r=$?
[ $r = 0 ] || { echo "--v17 T07 nh=[$v17nh] eh=[$v17eh]--"; }
ok "v017 T07 M2 cache_only：cands 非空时 todo 不提“装一家”而提示跑 fac start 核已装工人；cands 为空时 todo 提示装一家并含 scripts/engines/README.md 绝对路径" $r
cd "$T/r" || exit 2
