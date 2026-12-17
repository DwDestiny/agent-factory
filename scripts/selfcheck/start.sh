echo "== 开工流程（fac start 一次一步、关口三处同一函数、同家验收）"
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
np a1; mkdir -p _tmp/factory/a1j; printf '角色：作者\n引擎：waga 自检\n资源：cpu=0.1 mem=0.1\n\n# 任务\n' > _tmp/factory/a1j/brief.md
rm -rf "$HOME/.config/factory/start" "$HOME/.config/factory/dispatch"
runf env FAC_ENGINES=waga bash "$F" add a1j > "$T/a1.out" 2>&1; a=$?
has "$(cat "$T/a1.out")" '开工流程没过' && has "$(cat "$T/a1.out")" 'M2' && has "$(cat "$T/a1.out")" 'fac start' && has "$(cat "$T/a1.out")" '不能写理由绕过' && [ ! -e .factory/queue/a1j/brief.md ] && ! grep -qx "$PWD" "$HOME/.config/factory/dispatch/projects" 2>/dev/null && [ ! -e .factory/queue/a1j ]; b=$?
[ "$a" = 78 ] && [ "$b" = 0 ]; r=$?; [ $r = 0 ] || echo "--a1 rc=$a b=$b-- $(cat "$T/a1.out")"
ok "A1 空仓库 fac add 不收、没进队列、没登记调度室、说清第一步和 fac start；退出码固定 78" $r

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
mkdir -p _tmp/factory/a2j; printf '角色：作者\n引擎：waga 自检\n资源：cpu=0.1 mem=0.1\n\n# 任务\n' > _tmp/factory/a2j/brief.md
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
mkdir -p _tmp/factory/a3j; printf '角色：作者\n引擎：waga 自检\n资源：cpu=0.1 mem=0.1\n\n# 任务\n' > _tmp/factory/a3j/brief.md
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
np a5; mkdir -p .factory/queue/j5; printf '角色：作者\n引擎：waga 自检\n资源：cpu=0.1 mem=0.1\n\n# 任务\n' > .factory/queue/j5/brief.md
rm -f .factory/pump/events.jsonl
runf env FAC_ENGINES=waga bash "$F" pump --step --max 1 > "$T/a5.1" 2>&1; a=$?
runf env FAC_ENGINES=waga bash "$F" pump --step --max 1 > "$T/a5.2" 2>&1; b=$?
evn="$(grep -c '"job": "j5".*"reason": "开工没过"' .factory/pump/events.jsonl 2>/dev/null)"; [ -n "$evn" ] || evn=0
[ $a = 0 ] && [ $b = 0 ] && [ "$evn" = 1 ] && [ -f .factory/queue/j5/brief.md ] && [ ! -e _tmp/factory/j5/out-waga ] && grep -q '开工没过' .factory/pump/events.jsonl; r=$?
[ $r = 0 ] || { echo "--a5 a=$a b=$b n=$evn--"; cat "$T/a5.1" "$T/a5.2" .factory/pump/events.jsonl 2>/dev/null; }
ok "A5 直接往队列目录放任务书：泵同样拦、挂起留队、只叫一次" $r
mkdir -p _tmp/factory/verifier; printf '角色：作者\n引擎：waga 自检\n资源：cpu=0.1 mem=0.1\n\n# 建验收 skill\n' > _tmp/factory/verifier/brief.md
runf env FAC_ENGINES=waga bash "$F" add verifier > "$T/a5.3" 2>&1; a=$?
[ $a = 0 ] && [ -f .factory/queue/verifier/brief.md ]; ok "A5 没过的项目只放行开工自己要的活（建验收 skill：verifier 照收）" $?

# ---------- A6 老项目照常派活，有提示；已在跑的和已排队的不受影响 ----------
# 负向核对：老项目不认 landed 记录、直接按新项目拦，a/b 红
np a6; mkdir -p _tmp/factory; printf '2026-01-01T00:00:00Z\t0.10.0\tfactory-old\t1\t1\t0\n' > _tmp/factory/landed.tsv
mkdir -p _tmp/factory/oldj; printf '角色：作者\n引擎：waga 自检\n资源：cpu=0.1 mem=0.1\n\n# 任务\n' > _tmp/factory/oldj/brief.md
runf env FAC_ENGINES=waga bash "$F" add oldj > "$T/a6.1" 2>&1; a=$?
has "$(cat "$T/a6.1")" '老项目' && has "$(cat "$T/a6.1")" '只提示不拦' && has "$(cat "$T/a6.1")" '0.12.0'; b=$?
[ $a = 0 ] && [ $b = 0 ] && [ -f .factory/queue/oldj/brief.md ] && [ -s _tmp/factory/start.json ]; r=$?
[ $r = 0 ] || { echo "--a6 add a=$a b=$b--"; cat "$T/a6.1"; }
ok "A6 老项目第一次碰到自动核一遍（写 start.json），fac add 照常收并提示“这一版只提示不拦、0.12.0 起拦”" $r
runf env FAC_ENGINES=waga bash "$F" pump --step --max 1 > "$T/a6.2" 2>&1; c=$?
grep -qF -- '"launched": ["oldj"]' "$T/a6.2"; d=$?
[ $c = 0 ] && [ $d = 0 ]; r=$?; [ $r = 0 ] || { echo "--a6 pump c=$c d=$d--"; cat "$T/a6.2"; cat .factory/pump/events.jsonl 2>/dev/null; }
ok "A6 老项目已排队的活泵照样派得出去（不受新闸影响）" $r
sleep 1
runf env FAC_ENGINES=waga bash "$F" start > "$T/a6.3" 2>&1; a=$?
has "$(cat "$T/a6.3")" '老项目' && has "$(cat "$T/a6.3")" '不拦'; b=$?
[ $a = 0 ] && [ $b = 0 ]; r=$?; [ $r = 0 ] || { echo "--a6 start a=$a b=$b--"; cat "$T/a6.3"; }
ok "A6 老项目 fac start 也只提示不拦（退出 0）" $r

# ---------- A7 写理由绕不过；带用户原话能过并记账；FAC_URGENT 照走 ----------
# 负向核对：gate 认任务书头部“绕过：开工”或 FAC_NO_START 时 a 红；用户原话不记账 c 红；FAC_URGENT 不放行 e 红
np a7; mkdir -p _tmp/factory/a7j; printf '角色：作者\n引擎：waga 自检\n资源：cpu=0.1 mem=0.1\n绕过：开工 我就要做\n\n# 任务\n' > _tmp/factory/a7j/brief.md
runf env FAC_ENGINES=waga bash "$F" add a7j > "$T/a7.1" 2>&1; a=$?
runf env FAC_ENGINES=waga FAC_NO_START=急事 bash "$F" add a7j > "$T/a7.2" 2>&1; b=$?
[ $a = 78 ] && [ $b = 78 ] && [ ! -e .factory/queue/a7j ] && has "$(cat "$T/a7.1")" '不能写理由绕过'; c=$?
[ $c = 0 ]; r=$?; [ $r = 0 ] || { echo "--a7 reason a=$a b=$b--"; cat "$T/a7.1" "$T/a7.2"; }
ok "A7 写理由（任务书头部“绕过：开工”、FAC_NO_START=理由）绕不过，退 78、没进队列" $r
runf env FAC_ENGINES=waga bash "$F" start --user '用户说这一件先做，别的不急' > "$T/a7.3" 2>&1; a=$?
grep -q $'\t开工\t开工\t用户原话：用户说这一件先做' _tmp/factory/bypass.tsv 2>/dev/null && grep -q '用户原话' _tmp/factory/start.json 2>/dev/null; b=$?
runf env FAC_ENGINES=waga bash "$F" add a7j > "$T/a7.4" 2>&1; c=$?
[ $a = 0 ] && [ $b = 0 ] && [ $c = 0 ] && [ -f .factory/queue/a7j/brief.md ]; r=$?
[ $r = 0 ] || { echo "--a7 user a=$a b=$b c=$c--"; cat "$T/a7.3" "$T/a7.4"; cat _tmp/factory/bypass.tsv 2>/dev/null; }
ok "A7 带用户原话（fac start --user）能过并记账（bypass.tsv + start.json），随后 fac add 收" $r
np a7b; mkdir -p _tmp/factory/urgj; printf '角色：作者\n引擎：waga 自检\n资源：cpu=0.1 mem=0.1\n\n# 任务\n' > _tmp/factory/urgj/brief.md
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
printf '角色：作者\n引擎：waga 自检\n资源：cpu=0.1 mem=0.1\n\n# 一\n' > _tmp/factory/s1/brief.md
printf '角色：作者\n引擎：waga 自检\n资源：cpu=0.1 mem=0.1\n\n# 二\n' > _tmp/factory/s2/brief.md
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
mkdir -p _tmp/factory/risky _tmp/factory/risky-验收; printf '角色：作者\n引擎：waga 自检\n资源：cpu=0.1 mem=0.1\n风险：数据\n\n# 任务\n' > _tmp/factory/risky/brief.md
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
runf env FAC_ENGINES='waga wagb' FAC_START_P6_TMO=20 bash "$F" start --json > "$T/a17.out" 2>&1; a=$?
has "$(jget "$T/a17.out" P6)" 'passed' && has "$(jnext "$T/a17.out")" '' && grep -q 'factory-start-trial' _tmp/factory/landed.tsv 2>/dev/null && git log -1 --format=%s origin/main | grep -q '开工试跑'; b=$?
[ $a = 0 ] && [ $b = 0 ]; r=$?; [ $r = 0 ] || { echo "--a17 a=$a b=$b--"; cat "$T/a17.out"; cat _tmp/factory/landed.tsv 2>/dev/null; cat .factory/pump/events.jsonl 2>/dev/null; }
ok "A17 已有 3 条普通未读事件：试跑活不被宽度刹车拦住，fac start 的 P6 照常跑通并合并" $r
