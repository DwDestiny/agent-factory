echo "== CLI 呈现（fac health / dispatch status）"
# 1. 5 个已合进主线的老分支带大段合并前条件：默认一屏（≤45 行）自动归档老条件，活跃分支只报计数；
#    --holds 逐条展开；--json 合法。负向核对：没合/没 landed 的活跃分支不能归档，默认不能把条件原文铺出来。
mkdir -p _tmp/factory/holds
for br in b6queue b8status b9small b10 b11; do
  git checkout -q -b "factory/$br" main
  echo "$br" > "$br.txt"; git add "$br.txt"; git commit -qm "$br"
  git checkout -q main; git merge -q --no-ff -m "merge-$br" "factory/$br"   # 独立分支经合并提交并入主线（尖端不在主线第一父链上）
done
git push -q origin HEAD:main; git fetch -q
git branch -qD factory/b10   # 本地分支已删，靠 landed.tsv 认它合过
printf '%s\t9.9.9\tfactory-b10\t0\t1\t0\n' "$(date -u +%FT%TZ)" > _tmp/factory/landed.tsv
for br in b6queue b8status b9small b10 b11; do
  for i in 1 2 3 4 5 6 7 8 9 10 11 12; do echo "老条件 $br 第 $i 条"; done > "_tmp/factory/holds/factory-$br"
done
touch_rel -5 _tmp/factory/holds/factory-b10   # 这条靠 landed.tsv 认：老条件是合入以前挂的，修改时间拨到早于 landed.tsv 的合入时间（晚于合入时间的算新挂的，不归档，见第 11 条）
git checkout -q -b factory/active1 origin/main; echo act > act.txt; git add act.txt; git commit -qm active; git checkout -q main
printf '活动条件甲\n活动条件乙\n' > _tmp/factory/holds/factory-active1
printf '发版条件A\n' > _tmp/factory/holds/factory-active1.release
printf '%s\t%s\t%s\t%s\t%s\n' "$(date -u +%FT%TZ)" factory/active1 - 发版条件B 欠着 > _tmp/factory/release-vR.tsv
FAKE_MAIN=success TMPDIR="$T" bash "$F" health > "$T/hcli" 2>&1; hrc=$?
hl="$(wc -l < "$T/hcli" | tr -d ' ')"
hout="$(cat "$T/hcli")"
arch_ok=0; [ -f _tmp/factory/holds/archive/factory-b6queue ] && [ ! -e _tmp/factory/holds/factory-b6queue ] && [ -f _tmp/factory/holds/archive/factory-b10 ] && [ ! -e _tmp/factory/holds/factory-b10 ] && [ -f _tmp/factory/holds/archive/factory-b11 ] && arch_ok=1
[ "$hrc" = 0 ] && [ "$hl" -le 45 ] && has "$hout" '挂着的条件：1 个活跃分支共 2 条（fac health --holds 展开）' && has "$hout" '发版前核对：2 条来自 1 个分支（fac health --holds --release 展开）' && ! has "$hout" '老条件 b6queue' && ! has "$hout" '活动条件甲' && [ "$arch_ok" = 1 ] && [ -f _tmp/factory/holds/factory-active1 ]
ok "fac health 默认一屏（${hl} 行 ≤45）：5 个大段老条件自动归档进 holds/archive，活跃分支只报计数，没合的分支不误归档" $?

# 2. --holds 逐条分行缩进展开活跃条件；--holds --release 只看发版前；不改默认一屏
FAKE_MAIN=success TMPDIR="$T" bash "$F" health --holds > "$T/hholds" 2>&1; a=$?
FAKE_MAIN=success TMPDIR="$T" bash "$F" health --holds --release > "$T/hrel" 2>&1; b=$?
FAKE_MAIN=success TMPDIR="$T" bash "$F" health --holds factory-active1 > "$T/hone" 2>&1; c=$?
ho="$(cat "$T/hholds")"; hr="$(cat "$T/hrel")"; h1="$(cat "$T/hone")"
[ "$a" = 0 ] && has "$ho" '  factory-active1：活动条件甲' && has "$ho" '  factory-active1：活动条件乙' && ! has "$ho" '老条件 b6queue' && [ "$b" = 0 ] && has "$hr" ' 挂着的发版前条件：factory-active1：发版条件A' && has "$hr" '还欠的发版前条件（vR）：factory/active1（PR -）：发版条件B' && ! has "$hr" '活动条件甲' && [ "$c" = 0 ] && has "$h1" '活动条件甲'
ok "fac health --holds 逐条分行缩进展开（可按分支过滤），--holds --release 只看发版前条件" $?

# 3. --full 展开细节；--json 输出合法 JSON 且带结构化计数（负向核对：把 JSON 当普通文本或少了 holds 计数都红）
FAKE_MAIN=success TMPDIR="$T" bash "$F" health --full > "$T/hfull" 2>&1; d=$?
FAKE_MAIN=success TMPDIR="$T" bash "$F" health --json > "$T/hjson" 2>&1; e=$?
hf="$(cat "$T/hfull")"
python3 - "$T/hjson" <<'PYJ'
import json, sys
d = json.load(open(sys.argv[1], encoding="utf-8"))
assert d["holds"]["count"] == 2 and d["holds"]["branches"] == 1, d.get("holds")
assert d["release_holds"]["count"] == 2, d.get("release_holds")
assert d["unverified_merged"]["count"] == 0, d.get("unverified_merged")
assert "factory-b6queue" in d["archived_holds"], d.get("archived_holds")
PYJ
pj=$?
[ "$d" = 0 ] && has "$hf" '  factory-active1：活动条件甲' && has "$hf" '还欠的发版前条件（vR）：factory/active1（PR -）：发版条件B' && has "$hf" '已归档：factory-b6queue' && [ "$e" = 0 ] && [ "$pj" = 0 ] && ! has "$(cat "$T/hjson")" '【在跑与排队】'
ok "fac health --full 展开完整细节（含已归档历史），--json 是合法结构化 JSON（holds/release/归档计数对得上）" $?

# 4. 非 TTY 不上色；TTY + NO_COLOR=1 也不上色；TTY 不带 NO_COLOR 才上克制 ANSI（负向核对：TUI 那条要真出现 ESC[，否则三条一起红）
FAKE_MAIN=success TMPDIR="$T" bash "$F" health > "$T/hplain" 2>&1
python3 - "$T/hplain" "$T/htty" "$T/hnocolor" "$F" "$T" <<'PYY'
import os, pty, subprocess, sys
plain, ttyf, nocol, fac, tmp = sys.argv[1:6]
def check(path):
    data = open(path, "rb").read()
    return (b"\x1b[" in data)
def run_tty(outpath, env):
    m, s = pty.openpty()
    p = subprocess.Popen(["bash", fac, "health"], stdin=subprocess.DEVNULL, stdout=s, stderr=s, cwd=os.getcwd(), env=env)
    os.close(s)
    buf = b""
    while True:
        try:
            d = os.read(m, 65536)
        except OSError:
            break
        if not d:
            break
        buf += d
    os.close(m)
    rc = p.wait()
    open(outpath, "wb").write(buf)
    return rc
base = dict(os.environ, FAKE_MAIN="success", TMPDIR=tmp, TERM="xterm")
bad = 0
if check(plain): bad |= 1
e1 = dict(base); e1.pop("NO_COLOR", None)
if run_tty(ttyf, e1) != 0 or not check(ttyf): bad |= 2
e2 = dict(base); e2["NO_COLOR"] = "1"
if run_tty(nocol, e2) != 0 or check(nocol): bad |= 4
sys.exit(bad)
PYY
ptyrc=$?
[ "$ptyrc" = 0 ]
ok "fac health 非 TTY 无 ANSI 码；TTY + NO_COLOR=1 无 ANSI 码；TTY 才上色（负向核对：TTY 路径真出 ESC[）" $?

# 5. fac dispatch status：队列为空且只是降宽时不误报「不放新活：宽度 0」；过期「等主控处理」快照在空队列/无在跑/无未读/suspended 清空后不展示；
#    确有排队被限宽时照旧提示；--json 合法。负向核对：有排队时仍要提示「不放新活：宽度 0，等主控处理…」。
MP="$T/mp"; mkdir -p "$MP/.factory/pump" "$MP/_tmp/factory" "$HOME/.config/factory/dispatch"
printf '%s\n' "$MP" > "$HOME/.config/factory/dispatch/projects"
printf '{"inflight":{},"suspended":{},"width":{"limit":0,"why":"最近 10 件单件验收一次过 1/10，不到 3 件，宽度降到 2"}}\n' > "$MP/.factory/pump/state.json"
so="$(FAKE_MAIN=success TMPDIR="$T" bash "$F" dispatch status 2>&1)"; s1=$?
! has "$so" '不放新活：宽度 0' && has "$so" '宽度上限降到 2（验收一次过偏低）' && [ "$s1" = 0 ]
ok "fac dispatch status 队列为空且只是降宽：不误打「不放新活：宽度 0」，改说宽度上限降到 2" $?
printf '{"inflight":{},"suspended":{},"width":{"limit":0,"why":"等主控处理的件到 3 件（线 3），不放新件"}}\n' > "$MP/.factory/pump/state.json"
so="$(FAKE_MAIN=success TMPDIR="$T" bash "$F" dispatch status 2>&1)"; s2=$?
! has "$so" '等主控处理' && ! has "$so" '不放新件' && ! has "$so" '不放新活' && [ "$s2" = 0 ]
ok "fac dispatch status 队列为空、suspended 已清空：不展示缓存里过期的「等主控处理」旧刹车快照" $?
mkdir -p "$MP/.factory/queue/q1"; echo x > "$MP/.factory/queue/q1/brief.md"
so="$(FAKE_MAIN=success TMPDIR="$T" bash "$F" dispatch status 2>&1)"; s3=$?
has "$so" '不放新活：宽度 0，等主控处理的件到 3 件（线 3），不放新件' && [ "$s3" = 0 ]
ok "fac dispatch status 确有排队被刹车拦住：照旧提示不放新活和原因（负向核对）" $?
rm -rf "$MP/.factory/queue"
FAKE_MAIN=success TMPDIR="$T" bash "$F" dispatch status --json > "$T/sjson" 2>&1; s4=$?
python3 - "$T/sjson" <<'PYS'
import json, sys
d = json.load(open(sys.argv[1], encoding="utf-8"))
p = d["projects"][0]
assert p["name"] == "mp" and p["queued"] == 0 and p["running"] == 0, p
assert p["width"] is None, p.get("width")
assert d["paused"] == ""
PYS
ps=$?
[ "$s4" = 0 ] && [ "$ps" = 0 ]
ok "fac dispatch status --json 是合法 JSON（项目、队列、宽度字段齐）" $?
rm -rf "$MP" "$HOME/.config/factory/dispatch/projects"

# 6. 从主线新开的 0 提交分支挂条件：它是主线祖先、又在主线第一父链上，不能当“已合老分支”归档掉；--holds 仍可见，land 仍被拦
bash "$F" wt zero >/dev/null 2>&1; zrc=$?
bash "$F" hold wt-zero 零提交分支条件 >/dev/null 2>&1; hrc2=$?
FAKE_MAIN=success TMPDIR="$T" bash "$F" health > "$T/hz" 2>&1; a=$?
FAKE_MAIN=success TMPDIR="$T" bash "$F" health --holds > "$T/hzh" 2>&1; b=$?
printf '正文\n' > "$T/zero.body"; date +%s > _tmp/factory/last-sweep   # 让巡园闸不拦，核到条件闸
FAKE_MAIN=success TMPDIR="$T" bash "$F" land _tmp/wt-zero 零提交分支 "$T/zero.body" > "$T/hzl" 2>&1; c=$?
[ "$zrc" = 0 ] && [ "$hrc2" = 0 ] && [ "$a" = 0 ] && [ -f _tmp/factory/holds/factory-zero ] && [ ! -e _tmp/factory/holds/archive/factory-zero ] && [ "$b" = 0 ] && has "$(cat "$T/hzh")" 'factory-zero：零提交分支条件' && [ "$c" != 0 ] && has "$(cat "$T/hzl")" '有条件没兑现：零提交分支条件' && [ -z "$(git rev-list origin/main --grep=零提交分支)" ]
ok "从主线新开的 0 提交分支挂条件：health 不误归档（仍在 holds/，archive/ 没有），--holds 可见，land 仍被这条条件拦住" $?

# 7. TTY + TERM=dumb（不设 NO_COLOR）也不上色：输出健康内容但不出 ESC[
python3 - "$T/hdumb" "$F" "$T" <<'PYD'
import os, pty, subprocess, sys
out, fac, tmp = sys.argv[1:4]
m, s = pty.openpty()
env = dict(os.environ, FAKE_MAIN="success", TMPDIR=tmp, TERM="dumb")
env.pop("NO_COLOR", None)
p = subprocess.Popen(["bash", fac, "health"], stdin=subprocess.DEVNULL, stdout=s, stderr=s, cwd=os.getcwd(), env=env)
os.close(s)
buf = b""
while True:
    try:
        d = os.read(m, 65536)
    except OSError:
        break
    if not d:
        break
    buf += d
os.close(m)
rc = p.wait()
open(out, "wb").write(buf)
want = "挂着的条件".encode()
sys.exit(0 if rc == 0 and want in buf and b"\x1b[" not in buf else 1)
PYD
ok "fac health 在 TTY + TERM=dumb（未设 NO_COLOR）下输出健康内容且无 ANSI 转义序列" $?

# 8. 0 条保留项时 --holds 和 --holds --release 的空态文案
mkdir -p "$T/hsave"
mv _tmp/factory/holds "$T/hsave/holds"
for f in _tmp/factory/release-*.tsv; do [ -e "$f" ] && mv "$f" "$T/hsave/"; done
FAKE_MAIN=success TMPDIR="$T" bash "$F" health --holds > "$T/hempty1" 2>&1; a=$?
FAKE_MAIN=success TMPDIR="$T" bash "$F" health --holds --release > "$T/hempty2" 2>&1; b=$?
mv "$T/hsave/holds" _tmp/factory/holds
for f in "$T/hsave"/release-*.tsv; do [ -e "$f" ] && mv "$f" _tmp/factory/; done
[ "$a" = 0 ] && [ "$(cat "$T/hempty1")" = '没有挂着的条件' ] && [ "$b" = 0 ] && [ "$(cat "$T/hempty2")" = '没有挂着的发版前条件' ]
ok "fac health --holds 和 --holds --release 在 0 条保留项时输出清晰空态文案" $?

# 9. dispatch 未知选项一律退 2 且无副作用（不登记/不退登/不装单元/不起常驻）
DP="$HOME/.config/factory/dispatch"; mkdir -p "$DP"
ZP="$T/zj"; mkdir -p "$ZP"; git -C "$ZP" init -q
d_bad=0
chk_d() { { [ "$1" = 2 ] && has "$2" '用法：fac dispatch'; } || d_bad=1; }
rm -f "$DP/projects"
o="$(cd "$ZP" && FAKE_MAIN=success TMPDIR="$T" bash "$F" dispatch join --bogus 2>&1)"; r=$?
chk_d "$r" "$o"; [ ! -e "$DP/projects" ] || d_bad=1
printf '%s\n' "$(cd "$ZP" && pwd -P)" > "$DP/projects"; cp "$DP/projects" "$T/proj.before"
o="$(cd "$ZP" && FAKE_MAIN=success TMPDIR="$T" bash "$F" dispatch leave --bogus 2>&1)"; r=$?
chk_d "$r" "$o"; cmp -s "$DP/projects" "$T/proj.before" || d_bad=1
o="$(cd "$ZP" && FAKE_MAIN=success TMPDIR="$T" bash "$F" dispatch health --bogus 2>&1)"; r=$?
chk_d "$r" "$o"
UNIT="$HOME/.config/systemd/user/factory-dispatch.service"; mkdir -p "$HOME/.config/systemd/user"; rm -f "$UNIT"
o="$(cd "$ZP" && FAKE_MAIN=success TMPDIR="$T" bash "$F" dispatch on --bogus 2>&1)"; r=$?
chk_d "$r" "$o"; [ ! -e "$UNIT" ] || d_bad=1
printf '[Unit]\n' > "$UNIT"
o="$(cd "$ZP" && FAKE_MAIN=success TMPDIR="$T" bash "$F" dispatch off --bogus 2>&1)"; r=$?
chk_d "$r" "$o"; [ -f "$UNIT" ] && [ "$(cat "$UNIT")" = '[Unit]' ] || d_bad=1
rm -f "$UNIT"
o="$(cd "$ZP" && FAKE_MAIN=success TMPDIR="$T" "$H/scripts/compat/timeout" 5 bash "$F" dispatch run --bogus 2>&1)"; r=$?
chk_d "$r" "$o"; [ ! -e "$HOME/.config/factory/dispatch/alive" ] || d_bad=1
rm -f "$DP/projects"
[ "$d_bad" = 0 ]
ok "fac dispatch health/join/leave/on/off/run 带未知选项一律退出 2 且无副作用（不登记/不退登/不装单元/不起常驻）" $?

# 10. dispatch status 的工人列表不含辅助脚本 git-guard.sh
so="$(FAKE_MAIN=success TMPDIR="$T" bash "$F" dispatch status 2>&1)"; r=$?
[ "$r" = 0 ] && has "$so" 'enga' && ! has "$so" 'git-guard.sh' && ! has "$so" 'engine-classify.py'
ok "fac dispatch status 工人列表含真工人、不含 git-guard.sh 等辅助脚本" $?

# 11. 同名分支复用：factory-reuse 以前合过（landed.tsv 里有早于现在的旧合入记录），后来从主线新开同名 0 提交分支 factory/reuse、挂了新条件。
#     新条件挂在上次合入之后，不能凭老合入记录归档：留在 holds/、--holds 可见、land 仍被它拦住
#     （负向核对：拿掉 archive_merged_holds 里“条件文件的修改时间不晚于最后一次合入”这一步，这条红）
printf '%s\t9.9.9\tfactory-reuse\t0\t1\t0\n' "$(python3 -c 'import datetime; print((datetime.datetime.now(datetime.timezone.utc) - datetime.timedelta(seconds=60)).strftime("%Y-%m-%dT%H:%M:%SZ"))')" >> _tmp/factory/landed.tsv
bash "$F" wt reuse >/dev/null 2>&1; zrc=$?
bash "$F" hold wt-reuse '同名分支新挂的条件' >/dev/null 2>&1; hrc2=$?
FAKE_MAIN=success TMPDIR="$T" bash "$F" health > "$T/hr" 2>&1; a=$?
FAKE_MAIN=success TMPDIR="$T" bash "$F" health --holds > "$T/hrh" 2>&1; b=$?
printf '正文\n' > "$T/reuse.body"
FAKE_MAIN=success TMPDIR="$T" bash "$F" land _tmp/wt-reuse 同名复用分支 "$T/reuse.body" > "$T/hrl" 2>&1; c=$?
[ "$zrc" = 0 ] && [ "$hrc2" = 0 ] && [ "$a" = 0 ] && [ -f _tmp/factory/holds/factory-reuse ] && [ ! -e _tmp/factory/holds/archive/factory-reuse ] && [ "$b" = 0 ] && has "$(cat "$T/hrh")" 'factory-reuse：同名分支新挂的条件' && [ "$c" != 0 ] && has "$(cat "$T/hrl")" '有条件没兑现：同名分支新挂的条件' && [ -z "$(git rev-list origin/main --grep=同名复用分支)" ]
ok "同名分支合过以后从主线新开、挂的新条件：health 不凭 landed.tsv 的老合入记录归档（仍在 holds/，archive/ 没有），--holds 可见，land 仍被这条条件拦住" $?

# 12. 账本 Schema：开工行 rc=null、wall_s=0；收工行带 fail_kind（六类覆盖）与 host_cores（本机整数）；FAC_COST=v1 老格式不变
cat > "$EN/engcost" <<'E'
#!/usr/bin/env bash
# 替身：按 MK/MK_RC 造各种收尾现场（$1 工作树 $2 任务书 $3 输出目录 $4 时限）
case "${MK:-}" in
  quota) printf '1 周额度用完\n' > "$3/cooldown"; echo x > "$3/quota-exhausted.txt" ;;
  fault) printf '上游故障 502\n' > "$3/engine-fault.txt" ;;
esac
[ -n "${MK_RC:-}" ] && { echo "${MK_RC}" > "$3/rc"; exit "${MK_RC}"; }
echo 1 > "$3/rc"; exit 1
E
chmod +x "$EN/engcost"
mkjob() { mkdir -p "_tmp/factory/$1"; printf '# 记账\n资源：cpu=0.1 mem=0.1。\n' > "_tmp/factory/$1/brief.md"; }
for j in c_ok c_worker c_quota c_fault c_timeout c_stopped c_env c_prio; do mkjob "$j"; done
FAC_LOCAL_RUN=on MK_RC=0 bash "$F" run engcost c_ok "$X" 60 调研 >/dev/null 2>&1
FAC_LOCAL_RUN=on MK_RC=1 bash "$F" run engcost c_worker "$X" 60 调研 >/dev/null 2>&1
FAC_LOCAL_RUN=on MK=quota MK_RC=1 bash "$F" run engcost c_quota "$X" 60 调研 >/dev/null 2>&1
FAC_LOCAL_RUN=on MK=fault MK_RC=1 bash "$F" run engcost c_fault "$X" 60 调研 >/dev/null 2>&1
FAC_LOCAL_RUN=on MK_RC=124 bash "$F" run engcost c_timeout "$X" 60 调研 >/dev/null 2>&1
FAC_LOCAL_RUN=on MK_RC=143 bash "$F" run engcost c_stopped "$X" 60 调研 >/dev/null 2>&1
FAC_LOCAL_RUN=on MK_RC=75 bash "$F" run engcost c_env "$X" 60 调研 >/dev/null 2>&1
FAC_LOCAL_RUN=on MK=quota MK_RC=124 bash "$F" run engcost c_prio "$X" 60 调研 >/dev/null 2>&1
mkjob c_v1
FAC_COST=v1 FAC_LOCAL_RUN=on MK_RC=0 bash "$F" run engcost c_v1 "$X" 60 调研 >/dev/null 2>&1
rm -f "$HOME/.config/factory/cooldown/engcost" 2>/dev/null
python3 - "$PWD/_tmp/factory/cost.jsonl" <<'PYCS'
import json, sys
rows = [json.loads(l) for l in open(sys.argv[1], encoding="utf-8") if l.strip()]
by = {}
for d in rows:
    by.setdefault(d.get("job"), []).append(d)
for j in ("c_ok", "c_worker", "c_quota", "c_fault", "c_timeout", "c_stopped", "c_env", "c_prio"):
    st = [x for x in by.get(j, []) if x.get("ph") == "start"]
    en = [x for x in by.get(j, []) if x.get("ph", "end") == "end"]
    assert len(st) == 1 and len(en) == 1, (j, st, en)
    assert st[0].get("rc") is None and st[0].get("wall_s") == 0, (j, st[0])
    assert isinstance(en[0].get("host_cores"), int) and en[0]["host_cores"] > 0, (j, en[0].get("host_cores"))
expect = {"c_ok": "", "c_worker": "worker", "c_quota": "quota", "c_fault": "engine_fault",
          "c_timeout": "timeout", "c_stopped": "stopped", "c_env": "env", "c_prio": "quota"}
for j, fk in expect.items():
    en = [x for x in by[j] if x.get("ph", "end") == "end"][0]
    assert en.get("fail_kind") == fk, (j, en.get("fail_kind"), fk)
v1 = by.get("c_v1", [])
assert len(v1) == 1 and "ph" not in v1[0] and "fail_kind" not in v1[0] and "host_cores" not in v1[0], v1
print("COSTSCHEMAOK")
PYCS
r12=$?; [ "$r12" = 0 ]; ok "账本 Schema：开工行 rc=null、wall_s=0；收工行带 fail_kind（quota/engine_fault/timeout/stopped/env/worker 六类 + 优先级）与 host_cores；FAC_COST=v1 老格式不变" $?

# 13. 限流/故障验收归环境失败；accepts.tsv 7 列带 job（前 5 列不变、第 6 列备注、第 7 列验收活名）
printf '{"t":"%s","job":"x","engine":"engb","role":"作者","br":"factory-x","ver":"自检"}\n' "$(date -u +%FT%TZ)" >> _tmp/factory/tally.jsonl
cat > "$EN/englim" <<'E'
#!/usr/bin/env bash
# 替身：在输出目录留下非空的限流/故障标记，没写 verdict，退出 1
[ -n "${MKACC:-}" ] && printf '1 周额度用完\n' > "$3/$MKACC"
echo 限流了 > "$3/stderr.txt"
echo 1 > "$3/rc"; exit 1
E
chmod +x "$EN/englim"
for j in acc_c acc_q acc_f acc_ok; do mkdir -p "_tmp/factory/$j"; printf '# 验收\n资源：cpu=0.1 mem=0.1。\n需要：无界面\n## 照样要能用的\n没有收紧\n' > "_tmp/factory/$j/brief.md"; done
FAC_AUTHOR=engb MKACC=cooldown bash "$F" accept acc_c englim "$X" 60 >/dev/null 2>&1 || :
FAC_AUTHOR=engb MKACC=quota-exhausted.txt bash "$F" accept acc_q englim "$X" 60 >/dev/null 2>&1 || :
FAC_AUTHOR=engb MKACC=engine-fault.txt bash "$F" accept acc_f englim "$X" 60 >/dev/null 2>&1 || :
FAC_AUTHOR=engb FAKE_VERDICT=VERIFIED bash "$F" accept acc_ok enga "$X" 60 >/dev/null 2>&1 || :
python3 - "$PWD/_tmp/factory/accepts.tsv" <<'PYAC'
import sys
rows = [l.rstrip("\n").split("\t") for l in open(sys.argv[1], encoding="utf-8") if l.strip()]
by = {}
for r in rows:
    assert len(r) == 7, r
    by[r[6]] = r
for j, remark in (("acc_c", "环境失败"), ("acc_q", "环境失败"), ("acc_f", "环境失败")):
    assert j in by, (j, sorted(by))
    assert by[j][4] == "INCONCLUSIVE" and by[j][5] == remark, (j, by[j])
assert "acc_ok" in by and by["acc_ok"][4] == "VERIFIED" and by["acc_ok"][5] == "" and by["acc_ok"][6] == "acc_ok", by.get("acc_ok")
print("ACCEPTOK")
PYAC
r13=$?; [ "$r13" = 0 ]; ok "限流/额度/引擎故障的验收记环境失败（非没结论）；accepts.tsv 7 列带 job，前 5 列与第 6 列备注不变" $?

# 14. 剔除环境失败/没结论后的 first_pass 与 fac stats 准确值；短行防御性跳过
NOWISO="$(date -u +%FT%TZ)"
{ printf '%s\tvt\tvtA\tenga\tNOT_VERIFIED\n' "$NOWISO"
  printf '%s\tvt\tvtA\tenga\tVERIFIED\n' "$NOWISO"
  printf '%s\tvt\tvtB\tenga\tVERIFIED\t环境失败\n' "$NOWISO"
  printf '%s\tvt\tvtB\tenga\tVERIFIED\n' "$NOWISO"
  printf '%s\tvt\tvtC\tenga\tVERIFIED\t没结论\n' "$NOWISO"
  printf '%s\tvt\tvtC\tenga\tNOT_VERIFIED\n' "$NOWISO"
  printf '%s\tvt\tvtD\tenga\t环境失败\n' "$NOWISO"
  printf '%s\tvt\tvtD\tenga\tVERIFIED\n' "$NOWISO"
  printf '%s\tvt\tvtE\tenga\tVERIFIED\t\tvtE-验收\n' "$NOWISO"
  printf '%s\tvt\tvtF\tenga\tVERIFIED\t没结论\tvtF-验收\n' "$NOWISO"
  printf '%s\tvt\tvtF\tenga\tVERIFIED\t\tvtF-验收\n' "$NOWISO"
  printf '坏行没有制表符\n'
} >> _tmp/factory/accepts.tsv
so="$(bash "$F" stats 2>&1)"; sr=$?
ok14=0
[ "$sr" = 0 ] && has "$so" '100%(1/1)' && printf '%s\n' "$so" | awk -F'\t' '$1=="vt" && $8=="66%(4/6)"{f=1} END{exit !f}' && ok14=1
FPT="$T/fptest"; mkdir -p "$FPT/_tmp/factory"
cp _tmp/factory/accepts.tsv "$FPT/_tmp/factory/accepts.tsv"
printf '{"t":"%s","job":"x","engine":"enga","role":"作者","wall_s":1,"rc":0}\n' "$NOWISO" > "$FPT/_tmp/factory/cost.jsonl"
# 隔离副本带着第 13 步的 4 条验收行（3 条环境失败被剔除 + 1 条 VERIFIED），和 vt 的 6 件合起来 7 件 5 过
python3 - "$FPT" "$H" <<'PYFP2'
import os, sys, time
root, H = sys.argv[1], sys.argv[2]
sys.path.insert(0, os.path.join(H, "scripts"))
import report, metrics
rows = report.read_accept_rows(root)
fp = report.first_pass(rows)
assert fp == {"n": 7, "passed": 5, "pct": 71.4}, fp
agg = metrics.aggregate([root], 0, time.time() + 60)
assert agg["first_pass"] == {"n": 7, "pct": 71.4}, agg["first_pass"]
assert report.accept_skipped(["坏行"]) and report.accept_skipped(["t", "v", "br", "e"]) and report.accept_skipped(["t", "v", "br", "e", "环境失败"])
print("FPOK")
PYFP2
r14=$?; [ "$ok14" = 1 ] && [ "$r14" = 0 ]; ok "剔除环境失败/没结论后的 first_pass（report::first_pass、metrics::aggregate 同口径）与 fac stats 准确值；短行/旧误写第 5 列防御性跳过" $?

# 15. 跨轮 handover.md 不污染下一轮 fail_kind：上一轮留下的 handover.md（- 怎么停的：cutoff）新一轮开工前归档进 old/，本轮 rc=1 普通失败照记 worker；
#     本轮自己写的 cutoff/stopped 交接清单照旧记 timeout/stopped
#     （负向核对：stash_old 不归档 handover.md，第一段红；cost_fail_kind 不看本轮 handover，后两条红）
cat > "$EN/engho" <<'E'
#!/usr/bin/env bash
mkdir -p "$3"
[ -n "${HO_WHY:-}" ] && printf '# 交接清单\n\n- 怎么停的：%s\n' "$HO_WHY" > "$3/handover.md"
echo "${HO_RC:-1}" > "$3/rc"; exit "${HO_RC:-1}"
E
chmod +x "$EN/engho"
for j in c_ho c_ho_stop c_ho_cut; do mkjob "$j"; done
mkdir -p "_tmp/factory/c_ho/out-engcost"
printf '# 交接清单\n\n- 怎么停的：cutoff\n' > "_tmp/factory/c_ho/out-engcost/handover.md"
FAC_LOCAL_RUN=on MK_RC=1 bash "$F" run engcost c_ho "$X" 60 调研 >/dev/null 2>&1
FAC_LOCAL_RUN=on HO_WHY=stopped bash "$F" run engho c_ho_stop "$X" 60 调研 >/dev/null 2>&1
FAC_LOCAL_RUN=on HO_WHY=cutoff bash "$F" run engho c_ho_cut "$X" 60 调研 >/dev/null 2>&1
python3 - "$PWD/_tmp/factory/cost.jsonl" <<'PYHO'
import json, sys
rows = [json.loads(l) for l in open(sys.argv[1], encoding="utf-8") if l.strip()]
by = {}
for d in rows:
    if d.get("job") in ("c_ho", "c_ho_stop", "c_ho_cut") and d.get("ph", "end") == "end":
        by.setdefault(d["job"], []).append(d)
expect = {"c_ho": "worker", "c_ho_stop": "stopped", "c_ho_cut": "timeout"}
for j, fk in expect.items():
    assert len(by.get(j, [])) == 1 and by[j][0].get("fail_kind") == fk, (j, by.get(j))
print("HOFKOK")
PYHO
r15a=$?
old_ho="$(find "$PWD/_tmp/factory/c_ho/out-engcost/old" -type f -name handover.md 2>/dev/null | head -1)"
[ -n "$old_ho" ] && [ ! -e "$PWD/_tmp/factory/c_ho/out-engcost/handover.md" ] && [ "$r15a" = 0 ]; r15=$?
ok "跨轮 handover.md：上一轮留下的 cutoff 交接清单新一轮开工前归档 old/，本轮普通失败 rc=1 记 worker；本轮自己写出的 stopped/cutoff 照旧记 stopped/timeout" $r15

# 16. fac health 冷却展示：跨本地日期（+3 天）用 MM-DD HH:MM 且保留原因；当天（+30 分）保持 HH:MM 且保留原因
#     （负向核对：IFS= read 不拆原因，原因只剩“额度用完”；跨天仍用 +%H:%M，跨天用例红）
python3 - "$HOME/.config/factory/cooldown" "$T/coolmeta.json" <<'PYCF'
import json, os, sys, time
cd, meta = sys.argv[1], sys.argv[2]
os.makedirs(cd, exist_ok=True)
now = int(time.time())
cross = now + 3 * 86400 + 300
day_end = time.mktime(time.localtime(now)[:3] + (23, 59, 59, 0, 0, -1))
same_delta = 1800 if day_end - now >= 1805 else max(1, int(day_end - now) - 1)
same = now + same_delta
open(os.path.join(cd, "enga"), "w").write("%d 周额度用完\n" % cross)
open(os.path.join(cd, "engb"), "w").write("%d 五小时 额度\n" % same)
def exp(t):
    if time.strftime("%Y-%m-%d", time.localtime(t)) == time.strftime("%Y-%m-%d", time.localtime(now)):
        return time.strftime("%H:%M", time.localtime(t))
    return time.strftime("%m-%d %H:%M", time.localtime(t))
json.dump({"cross": int(cross), "same": int(same), "cross_exp": exp(cross), "same_exp": exp(same),
           "same_day": time.strftime("%Y-%m-%d", time.localtime(same)) == time.strftime("%Y-%m-%d", time.localtime(now))},
          open(meta, "w"), ensure_ascii=False)
PYCF
FAKE_MAIN=success TMPDIR="$T" bash "$F" health > "$T/hcool" 2>&1; hcr=$?
python3 - "$T/coolmeta.json" "$T/hcool" <<'PYCL'
import json, sys
meta = json.load(open(sys.argv[1], encoding="utf-8"))
out = open(sys.argv[2], encoding="utf-8", errors="replace").read()
assert "额度用完：enga，到 %s 恢复（周额度用完）" % meta["cross_exp"] in out, out
assert "额度用完：engb，到 %s 恢复（五小时 额度）" % meta["same_exp"] in out, out
if meta["same_day"]:
    assert len(meta["same_exp"]) == 5 and "-" not in meta["same_exp"], meta
else:
    assert meta["same_exp"].count("-") == 2, meta
print("COOLOK")
PYCL
r16a=$?; rm -f "$HOME/.config/factory/cooldown/enga" "$HOME/.config/factory/cooldown/engb"
[ "$hcr" = 0 ] && [ "$r16a" = 0 ]; r16=$?
ok "fac health 冷却展示：跨天（+3 天）用 MM-DD HH:MM 且保留原因，当天（+30 分）保持 HH:MM 且保留原因" $r16

# 17. macOS 现场：本机包装在 /sys/fs/cgroup 不存在时把 $out/cpu_s 写成 0 字节；工人也可能留下非数字垃圾。
#     append_cost 必须把空/垃圾记成 JSON null，cost.jsonl 每行都合法，正常整数仍写数字
#     （负向核对：append_cost 不改，0 字节/垃圾会写出 "cpu_s":, / "cpu_s":abc，json.loads 失败）
cat > "$EN/engcpu" <<'E'
#!/usr/bin/env bash
# 替身：按 MK_CPU 造 cpu_s 现场（$1 工作树 $2 任务书 $3 输出目录 $4 时限）
mkdir -p "$1/_tmp/bin"
case "${MK_CPU:-empty}" in
  empty) printf '#!/bin/sh\nexit 0\n' > "$1/_tmp/bin/awk" ;;
  dot) printf '#!/bin/sh\nprintf "."\n' > "$1/_tmp/bin/awk" ;;
  junk) printf '#!/bin/sh\nprintf "abc"\n' > "$1/_tmp/bin/awk" ;;
  good) printf '#!/bin/sh\nprintf "12"\n' > "$1/_tmp/bin/awk" ;;
esac
chmod +x "$1/_tmp/bin/awk"
case "${MK_CPU:-empty}" in
  empty) : > "$3/cpu_s" ;;
  dot) printf '.' > "$3/cpu_s" ;;
  junk) printf 'abc' > "$3/cpu_s" ;;
  good) printf '12' > "$3/cpu_s" ;;
esac
echo 0 > "$3/rc"; exit 0
E
chmod +x "$EN/engcpu"
for j in c_cpu0 c_cpudot c_cpujunk c_cpu12; do mkjob "$j"; done
FAC_LOCAL_RUN=on MK_CPU=empty bash "$F" run engcpu c_cpu0 "$X" 60 调研 >/dev/null 2>&1
FAC_LOCAL_RUN=on MK_CPU=dot bash "$F" run engcpu c_cpudot "$X" 60 调研 >/dev/null 2>&1
FAC_LOCAL_RUN=on MK_CPU=junk bash "$F" run engcpu c_cpujunk "$X" 60 调研 >/dev/null 2>&1
FAC_LOCAL_RUN=on MK_CPU=good bash "$F" run engcpu c_cpu12 "$X" 60 调研 >/dev/null 2>&1
rm -f "$X/_tmp/bin/awk"
python3 - "$PWD/_tmp/factory/cost.jsonl" <<'PYCPU'
import json, sys
rows = []
for i, l in enumerate(open(sys.argv[1], encoding="utf-8"), 1):
    if not l.strip(): continue
    try:
        rows.append(json.loads(l))
    except Exception as e:
        raise AssertionError("cost.jsonl 第 %d 行不是合法 JSON：%s：%s" % (i, e, l[:200]))
by = {}
for d in rows:
    if d.get("job") in ("c_cpu0", "c_cpudot", "c_cpujunk", "c_cpu12"):
        by.setdefault(d["job"], []).append(d)
for j in ("c_cpu0", "c_cpudot", "c_cpujunk"):
    en = [x for x in by.get(j, []) if x.get("ph", "end") == "end"]
    assert len(en) == 1, (j, en)
    assert en[0].get("cpu_s") is None, (j, en[0])
en = [x for x in by.get("c_cpu12", []) if x.get("ph", "end") == "end"]
assert len(en) == 1 and en[0].get("cpu_s") == 12, en
print("CPUSAFEOK")
PYCPU
r17=$?; [ "$r17" = 0 ]
ok "cpu_s 为 0 字节/./非数字垃圾时 cost.jsonl 每行仍合法 JSON 且 cpu_s=null；正常整数 12 仍原样写数字 12（macOS 现场回归）" $r17
