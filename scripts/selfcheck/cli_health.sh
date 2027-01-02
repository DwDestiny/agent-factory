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

# 18. 复盘口径：bypass.tsv 第 2 列以“条件”开头算条件兑现，不算真绕闸；report.py 与 metrics.py 同口径
RB="$T/rb_bypass"; HB="$T/hb_bypass"; mkdir -p "$RB/_tmp/factory" "$HB/dispatch"
printf '%s\n' "$RB" > "$HB/dispatch/projects"
python3 - "$RB" <<'PYBYP'
import json, os, sys, time
r = sys.argv[1]; fd = os.path.join(r, "_tmp", "factory"); now = time.time()
iso = lambda t: time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(t))
open(os.path.join(fd, "cost.jsonl"), "w").write(json.dumps({"t": iso(now - 60), "job": "j1", "engine": "enga", "role": "作者", "br": "b1", "wall_s": 10, "rc": 0, "ph": "end", "ver": "v1"}) + "\n")
rows = []
for i in range(25):
    rows.append("%s\t条件已兑现\tb%d\t兑现说明" % (iso(now - 100 - i), i))
for i in range(25):
    rows.append("%s\t条件转去发版前\tb%d\t转去发版前" % (iso(now - 200 - i), i))
rows.append("%s\t目标\tb0\t急用" % iso(now - 50))
open(os.path.join(fd, "bypass.tsv"), "w", encoding="utf-8").write("\n".join(rows) + "\n")
PYBYP
FAC_HOME="$HB" bash "$F" report --all --json > "$T/rb.json" 2>"$T/rb.err"; r18a=$?
python3 - "$T/rb.json" "$RB" "$H" <<'PYBYP2'
import json, os, sys, time
rep = json.load(open(sys.argv[1], encoding="utf-8"))
rb, H = sys.argv[2], sys.argv[3]
ov = rep["overview"]
assert ov["bypass_true"] == 1 and ov["hold_resolved"] == 50 and ov["bypass"] == 1, ov
p = rep["projects"][0]
assert p["bypass_true"] == 1 and p["hold_resolved"] == 50 and p["bypass"] == 1, p
sys.path.insert(0, os.path.join(H, "scripts"))
import metrics
agg = metrics.aggregate([rb], 0, time.time() + 60)
assert agg["bypass"] == 1 and agg["bypass_true"] == 1 and agg["hold_resolved"] == 50, agg
print("BYPASSSPLITOK")
PYBYP2
r18b=$?
FAC_HOME="$HB" bash "$F" report --all > "$T/rb.txt" 2>&1
r18c=$?; has "$(cat "$T/rb.txt")" '真绕闸：1 次；条件兑现：50 次'; r18d=$?
[ "$r18a" = 0 ] && [ "$r18b" = 0 ] && [ "$r18c" = 0 ] && [ "$r18d" = 0 ]
ok "复盘口径：bypass.tsv 含 50 条 条件已兑现/条件转去发版前 + 1 条真绕闸时，report.py 与 metrics.py 均算真绕闸=1、条件兑现=50，文字分开写清" $?

# 19. --period 与显式 --days 互斥退出 2；--period week 映射 7 天
FAC_HOME="$HB" bash "$F" report --all --period week --days 3 > "$T/rp_bad" 2>&1; r19a=$?
has "$(cat "$T/rp_bad")" '不能同时写'; r19b=$?
FAC_HOME="$HB" bash "$F" report --all --period week --json > "$T/rp_week" 2>&1; r19c=$?
python3 - "$T/rp_week" <<'PYPER'
import json, sys
d = json.load(open(sys.argv[1], encoding="utf-8"))
assert d["scope"]["mode"] == "period" and d["scope"]["days"] == 7 and d["days"] == 7, (d["scope"], d["days"])
PYPER
r19d=$?
[ "$r19a" = 2 ] && [ "$r19b" = 0 ] && [ "$r19c" = 0 ] && [ "$r19d" = 0 ]
ok "fac report --period week 与 --days 3 互斥退出 2；--period week 映射 7 天且 scope.mode=period" $?

# 20. --ver 按账本 ver 列过滤 cost / accepts / landed
RV="$T/rv_ver"; HV="$T/hv_ver"; mkdir -p "$RV/_tmp/factory" "$HV/dispatch"
printf '%s\n' "$RV" > "$HV/dispatch/projects"
python3 - "$RV" <<'PYVER'
import json, os, sys, time
r = sys.argv[1]; fd = os.path.join(r, "_tmp", "factory"); now = time.time()
iso = lambda t: time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(t))
cost, acc, land = [], [], []
for ver, n, done_n, merged_n, pass_n in (("v1", 3, 2, 1, 1), ("v2", 4, 4, 2, 4)):
    for i in range(n):
        cost.append({"t": iso(now - 300 + i), "job": f"{ver}-j{i}", "engine": "enga", "role": "作者",
                     "br": f"factory-{ver}-{i}", "wall_s": 10 + i, "rc": 0 if i < done_n else 1,
                     "ph": "end", "fail_kind": "" if i < done_n else "worker", "ver": ver})
    for i in range(n):
        acc.append("%s\t%s\tfactory-%s-%d\tenga\t%s\t\t%s-j%d" % (
            iso(now - 290 + i), ver, ver, i, "VERIFIED" if i < pass_n else "NOT_VERIFIED", ver, i))
    for i in range(merged_n):
        land.append("%s\t%s\tfactory-%s-%d\t0\t1\t0" % (iso(now - 280 + i), ver, ver, i))
open(os.path.join(fd, "cost.jsonl"), "w").write("\n".join(json.dumps(x) for x in cost) + "\n")
open(os.path.join(fd, "accepts.tsv"), "w").write("\n".join(acc) + "\n")
open(os.path.join(fd, "landed.tsv"), "w").write("\n".join(land) + "\n")
PYVER
FAC_HOME="$HV" bash "$F" report --all --ver v1 --json > "$T/rv1.json" 2>&1; r20a=$?
FAC_HOME="$HV" bash "$F" report --all --ver v2 --json > "$T/rv2.json" 2>&1; r20b=$?
python3 - "$T/rv1.json" "$T/rv2.json" <<'PYVER2'
import json, sys
a = json.load(open(sys.argv[1], encoding="utf-8")); b = json.load(open(sys.argv[2], encoding="utf-8"))
assert a["scope"]["mode"] == "ver" and a["scope"]["ver"] == "v1", a["scope"]
assert (a["overview"]["total"], a["overview"]["done"], a["overview"]["merged"]) == (3, 2, 1), a["overview"]
assert a["overview"]["first_pass"]["n"] == 3 and a["overview"]["first_pass"]["passed"] == 1, a["overview"]["first_pass"]
assert (b["overview"]["total"], b["overview"]["done"], b["overview"]["merged"]) == (4, 4, 2), b["overview"]
assert b["overview"]["first_pass"]["n"] == 4 and b["overview"]["first_pass"]["passed"] == 4, b["overview"]["first_pass"]
assert a["versions"] == ["v1", "v2"], a["versions"]
PYVER2
r20c=$?
[ "$r20a" = 0 ] && [ "$r20b" = 0 ] && [ "$r20c" = 0 ]
ok "fac report --ver 按 ver 列准确过滤 cost.jsonl/accepts.tsv/landed.tsv，版本列表排除空串并有序" $?

# 21. --compare prev / vA..vB：样本不足、发现退化（一次过率/耗时/漏检）、净提效
python3 - "$T" "$F" <<'PYCMP'
import json, os, subprocess, sys, tempfile, time
T, F = sys.argv[1], sys.argv[2]
now = time.time(); iso = lambda t: time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(t))
def make(home, proj, cost, acc, land=None, incr=None):
    fd = os.path.join(proj, "_tmp", "factory"); os.makedirs(fd, exist_ok=True)
    os.makedirs(os.path.join(home, "dispatch"), exist_ok=True)
    open(os.path.join(home, "dispatch", "projects"), "w").write(proj + "\n")
    open(os.path.join(fd, "cost.jsonl"), "w").write("\n".join(json.dumps(x) for x in cost) + "\n")
    open(os.path.join(fd, "accepts.tsv"), "w").write("\n".join(acc) + "\n")
    if land: open(os.path.join(fd, "landed.tsv"), "w").write("\n".join(land) + "\n")
    if incr: open(os.path.join(fd, "metrics-incremental.jsonl"), "w").write("\n".join(json.dumps(x) for x in incr) + "\n")
def run(home, *args):
    env = dict(os.environ, FAC_HOME=home)
    r = subprocess.run(["bash", F, "report", "--all", "--json"] + list(args), capture_output=True, text=True, env=env)
    assert r.returncode == 0, r.stderr
    return json.loads(r.stdout)
def rows(prefix, tbase, n, wall, pass_n, ver="v1"):
    cost, acc = [], []
    for i in range(n):
        cost.append({"t": iso(tbase + i), "job": f"{prefix}-{i}", "engine": "enga", "role": "作者",
                     "br": f"factory-{prefix}-{i}", "wall_s": wall, "rc": 0, "ph": "end", "ver": ver})
        acc.append("%s\t%s\tfactory-%s-%d\tenga\t%s\t\t%s-%d" % (
            iso(tbase + i), ver, prefix, i, "VERIFIED" if i < pass_n else "NOT_VERIFIED", prefix, i))
    return cost, acc
# 1) prev 样本不足：目标 5 件，前窗口 2 件
c1, a1 = rows("t1", now - 1000, 5, 100, 5)
c0, a0 = rows("p1", now - 8 * 86400, 2, 100, 2)
home = os.path.join(T, "cmp1"); proj = os.path.join(T, "cmp1p")
make(home, proj, c0 + c1, a0 + a1)
d = run(home, "--compare", "prev")
assert d["compare"]["verdict"] == "样本不足", d["compare"]
# 2) prev 发现退化：耗时上升 20%
c1, a1 = rows("t2", now - 1000, 5, 120, 5)
c0, a0 = rows("p2", now - 8 * 86400, 5, 100, 5)
home = os.path.join(T, "cmp2"); proj = os.path.join(T, "cmp2p")
make(home, proj, c0 + c1, a0 + a1)
d = run(home, "--compare", "prev")
assert d["compare"]["verdict"] == "发现退化" and "中位耗时上升" in " ".join(d["compare"]["reasons"]), d["compare"]
# 3) 版本对照发现退化：一次过率掉 >5 个百分点
c1, a1 = rows("v1", now - 2000, 5, 100, 5, "v1")
c2, a2 = rows("v2", now - 1000, 5, 100, 4, "v2")
home = os.path.join(T, "cmp3"); proj = os.path.join(T, "cmp3p")
make(home, proj, c1 + c2, a1 + a2)
d = run(home, "--compare", "v1..v2")
assert d["compare"]["verdict"] == "发现退化" and "一次通过率" in " ".join(d["compare"]["reasons"]), d["compare"]
# 4) 版本对照净提效：合并 4->6、耗时 100->90、一次过率 80->100
c1, a1 = rows("w1", now - 2000, 5, 100, 4, "v1")
c2, a2 = rows("w2", now - 1000, 5, 90, 5, "v2")
l1 = ["%s\tv1\tfactory-w1-%d\t0\t1\t0" % (iso(now - 1900 + i), i) for i in range(4)]
l2 = ["%s\tv2\tfactory-w2-%d\t0\t1\t0" % (iso(now - 900 + i), i) for i in range(6)]
home = os.path.join(T, "cmp4"); proj = os.path.join(T, "cmp4p")
make(home, proj, c1 + c2, a1 + a2, l1 + l2)
d = run(home, "--compare", "v1..v2")
assert d["compare"]["verdict"] == "净提效", d["compare"]
# 5) 版本对照发现退化：全量兜底漏检率 >5%
c1, a1 = rows("e1", now - 2000, 5, 100, 5, "v1")
c2, a2 = rows("e2", now - 1000, 5, 100, 5, "v2")
inc = [{"ts": now - 900 + i, "job": "e2-%d-ci" % (i % 5), "sha": "s%d" % i, "mode": "incremental", "wall_s": 1, "result": "PASS"} for i in range(9)]
inc.append({"ts": now - 800, "job": "e2-0-ci", "sha": "sx", "mode": "full", "wall_s": 1, "result": "FAIL", "escaped_at_full": True})
home = os.path.join(T, "cmp5"); proj = os.path.join(T, "cmp5p")
make(home, proj, c1 + c2, a1 + a2, incr=inc)
d = run(home, "--compare", "v1..v2")
assert d["compare"]["verdict"] == "发现退化" and "漏检率" in " ".join(d["compare"]["reasons"]), d["compare"]
print("COMPAREOK")
PYCMP
r21=$?; [ "$r21" = 0 ]
ok "fac report --compare prev 与 vA..vB：样本不足、发现退化（一次过率掉 >5% / 耗时升 >10% / 漏检 >5%）、净提效三种结论判定准确" $?

# 22. --md 与 --json 同口径；render_markdown 是纯函数
RM="$T/rm_md"; HM="$T/hm_md"; mkdir -p "$RM/_tmp/factory" "$HM/dispatch"
printf '%s\n' "$RM" > "$HM/dispatch/projects"
python3 - "$RM" <<'PYMD'
import json, os, sys, time
r = sys.argv[1]; fd = os.path.join(r, "_tmp", "factory"); now = time.time()
iso = lambda t: time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(t))
cost, acc, land = [], [], []
for prefix, base, wall, pass_n, merged_n in (("old", now - 8 * 86400, 100, 3, 2), ("new", now - 1000, 90, 5, 4)):
    for i in range(5):
        cost.append({"t": iso(base + i), "job": f"{prefix}-{i}", "engine": "enga", "role": "作者",
                     "br": f"factory-{prefix}-{i}", "wall_s": wall, "rc": 0, "ph": "end", "ver": "v1"})
        acc.append("%s\tv1\tfactory-%s-%d\tenga\t%s\t\t%s-%d" % (
            iso(base + i), prefix, i, "VERIFIED" if i < pass_n else "NOT_VERIFIED", prefix, i))
    for i in range(merged_n):
        land.append("%s\tv1\tfactory-%s-%d\t0\t1\t0" % (iso(base + i), prefix, i))
open(os.path.join(fd, "cost.jsonl"), "w").write("\n".join(json.dumps(x) for x in cost) + "\n")
open(os.path.join(fd, "accepts.tsv"), "w").write("\n".join(acc) + "\n")
open(os.path.join(fd, "landed.tsv"), "w").write("\n".join(land) + "\n")
by = ["%s\t条件已兑现\tb%d\tx" % (iso(now - 50 - i), i) for i in range(2)] + ["%s\t目标\tb0\t急" % iso(now - 40)]
open(os.path.join(fd, "bypass.tsv"), "w").write("\n".join(by) + "\n")
PYMD
FAC_HOME="$HM" bash "$F" report --all --period week --compare prev --json > "$T/rm.json" 2>&1; r22a=$?
FAC_HOME="$HM" bash "$F" report --all --period week --compare prev --md > "$T/rm.md" 2>&1; r22b=$?
python3 - "$T/rm.json" "$T/rm.md" "$H" <<'PYMD2'
import json, os, re, sys
snap = json.load(open(sys.argv[1], encoding="utf-8"))
md = open(sys.argv[2], encoding="utf-8").read()
H = sys.argv[3]
ov = snap["overview"]; fp = ov["first_pass"]; cmp_blk = snap["compare"]; verdict = cmp_blk["verdict"]
assert verdict == "净提效", cmp_blk

# 解析 Markdown 表格（按表头区分），不拿裸数字在全文里子串碰运气
def parse_tables(text):
    tables, cur = [], []
    for line in text.splitlines():
        if line.startswith("|"):
            cells = [c.strip() for c in line.strip().strip("|").split("|")]
            if cells and all(c and set(c) <= set("-: ") for c in cells):
                continue
            cur.append(cells)
        elif cur:
            tables.append(cur); cur = []
    if cur:
        tables.append(cur)
    return tables

tables = parse_tables(md)
summary = None
for t in tables:
    if t and t[0] == ["指标", "数值"]:
        summary = {r[0]: r[1] for r in t[1:] if len(r) >= 2}
        break
assert summary is not None, md[:800]
assert summary["合并（吞吐）"] == "{} 件".format(ov["merged"]), (summary["合并（吞吐）"], ov["merged"])
assert summary["真绕闸"] == "{} 次".format(ov["bypass_true"]), (summary["真绕闸"], ov["bypass_true"])
assert summary["条件兑现"] == "{} 次".format(ov["hold_resolved"]), (summary["条件兑现"], ov["hold_resolved"])
exp_fp = "—（暂无有效样本）" if not fp.get("n") else "{}%（{}/{}；返工轮次 {}）".format(
    fp["pct"], fp["passed"], fp["n"], fp.get("rework_rounds", 0))
assert summary["单件验收一次过率（一次通过率）"] == exp_fp, (summary["单件验收一次过率（一次通过率）"], exp_fp)

# 带标签的行也逐项核对
bullets = {}
for line in md.splitlines():
    m = re.match(r"^- ([^：]+)：(.*)$", line)
    if m:
        bullets.setdefault(m.group(1), []).append(m.group(2))
assert bullets.get("吞吐") == ["总派工 {} 件，有效完成 {} 件，合并 {} 件".format(ov["total"], ov["done"], ov["merged"])], bullets.get("吞吐")
assert bullets.get("真绕闸") == ["{} 次；条件兑现：{} 次".format(ov["bypass_true"], ov["hold_resolved"])], bullets.get("真绕闸")
exp_fp_line = "—（暂无有效样本）" if not fp.get("n") else "{}%（{}/{}）".format(fp["pct"], fp["passed"], fp["n"])
assert bullets.get("一次过率（一次通过率）") == [exp_fp_line], bullets.get("一次过率（一次通过率）")
assert bullets.get("对比结论") and all(x == verdict for x in bullets["对比结论"]), bullets.get("对比结论")
assert bullets.get("基线") == ["{}；目标：{}".format(cmp_blk["baseline_label"], cmp_blk["target_label"])], bullets.get("基线")

cmp_rows = None
for t in tables:
    if t and t[0] == ["指标", "基线", "目标", "变化"]:
        cmp_rows = {r[0]: r[1:4] for r in t[1:] if len(r) >= 4}
        break
assert cmp_rows is not None, md[:800]
metrics = cmp_blk.get("metrics") or []
assert len(cmp_rows) == len(metrics), (len(cmp_rows), len(metrics))
def md_cell(v):
    return "—" if v is None else " ".join(str(v).split()).replace("|", "／")
for m in metrics:
    label = m.get("label") or m.get("metric")
    assert label in cmp_rows, (label, sorted(cmp_rows))
    assert cmp_rows[label] == [md_cell(m.get("baseline")), md_cell(m.get("target")), md_cell(m.get("delta"))], (label, cmp_rows[label], m)
sys.path.insert(0, os.path.join(H, "scripts"))
import report
iso_re = re.compile(r"\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z")
def norm_range(text):
    # 两次独立子进程取数可能跨秒：只归一化“时间范围”行里的 ISO 时间戳，全部数值与结构断言照旧
    return "\n".join(iso_re.sub("<TS>", line) if line.startswith("> 时间范围：") else line for line in text.splitlines())
assert norm_range(report.render_markdown(snap).strip()) == norm_range(md.strip())
PYMD2
r22c=$?
[ "$r22a" = 0 ] && [ "$r22b" = 0 ] && [ "$r22c" = 0 ]
ok "fac report --md 输出的吞吐/真绕闸/条件兑现/一次过率/对比结论与 --json 逐项一致；render_markdown(snap) 纯函数同口径" $?

# 23. schema:2 接入缓存/增量/拦闸/打分/待拔根/动态健康与可选本机单价（缺失单价时金额一律 null）
R6="$T/r6_int"; H6="$T/h6_int"; mkdir -p "$R6/_tmp/factory" "$R6/.factory/pump" "$H6/dispatch" "$H6/cooldown"
printf '%s\n' "$R6" > "$H6/dispatch/projects"
python3 - "$R6" "$H6" <<'PYINT'
import json, os, sys, time
r, home = sys.argv[1], sys.argv[2]; fd = os.path.join(r, "_tmp", "factory"); now = time.time()
iso = lambda t: time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(t))
cost = []
for i in range(5):
    cost.append({"t": iso(now - 500 + i), "job": f"j{i}", "engine": "enga", "role": "作者",
                 "br": f"factory-j{i}", "wall_s": 100, "rc": 0, "ph": "end", "ver": "v1"})
cost.append({"t": iso(now - 450), "job": "r1", "engine": "enga", "role": "验收", "br": "factory-r1",
             "wall_s": 50, "rc": 1, "ph": "end", "fail_kind": "worker", "ver": "v1"})
open(os.path.join(fd, "cost.jsonl"), "w").write("\n".join(json.dumps(x) for x in cost) + "\n")
acc = []
for i in range(5):
    acc.append("%s\tv1\tfactory-j%d\tenga\t%s\t\tj%d" % (iso(now - 490 + i), i, "VERIFIED" if i < 4 else "NOT_VERIFIED", i))
acc.append("%s\tv1\tfactory-env\tenga\tNOT_VERIFIED\t环境失败\tenv" % iso(now - 470))
acc.append("%s\tv1\tfactory-env2\tenga\tNOT_VERIFIED\t没结论\tenv2" % iso(now - 460))
open(os.path.join(fd, "accepts.tsv"), "w").write("\n".join(acc) + "\n")
open(os.path.join(fd, "landed.tsv"), "w").write("%s\tv1\tfactory-j0\t0\t1\t0\n%s\tv1\tfactory-j1\t0\t1\t0\n" % (iso(now - 450), iso(now - 440)))
cache = [
    {"ts": now - 400, "job": "j0", "engine": "enga", "mode": "cold", "input_tokens": 100000, "cache_read_tokens": 300000, "cache_write_tokens": 0, "output_tokens": 1000, "cache_hit_pct": 75.0},
    {"ts": now - 390, "job": "j1", "engine": "enga", "mode": "prefix_warm", "input_tokens": 20000, "cache_read_tokens": 980000, "cache_write_tokens": 0, "output_tokens": 1000, "cache_hit_pct": 98.0},
]
open(os.path.join(fd, "metrics-cache.jsonl"), "w").write("\n".join(json.dumps(x) for x in cache) + "\n")
incr = [
    {"ts": now - 380, "job": "ci1", "sha": "a1", "mode": "incremental", "wall_s": 10, "result": "PASS", "est_saved_s": 120},
    {"ts": now - 370, "job": "ci2", "sha": "a2", "mode": "full", "wall_s": 30, "result": "PASS", "est_saved_s": 0},
    {"ts": now - 360, "job": "ci3", "sha": "a3", "mode": "incremental", "wall_s": 10, "result": "PASS", "est_saved_s": 60},
    {"ts": now - 350, "kind": "accept", "job": "ac1", "mode": "incremental", "wall_s": 5, "result": "PASS"},
    {"ts": now - 340, "kind": "accept", "job": "ac2", "mode": "full", "wall_s": 9, "result": "PASS"},
    {"ts": now - 330, "job": "ci4", "sha": "a4", "mode": "full", "wall_s": 30, "result": "FAIL", "escaped_at_full": True},
]
open(os.path.join(fd, "metrics-incremental.jsonl"), "w").write("\n".join(json.dumps(x) for x in incr) + "\n")
open(os.path.join(r, ".factory", "pump", "incr-breaker.json"), "w").write(json.dumps({"tripped": True, "reason": "漏检"}))
blocked = ["%s\t验收\tk1" % iso(now - 300), "%s\t验收\tk2" % iso(now - 290), "%s\t审查\tk3" % iso(now - 280)]
open(os.path.join(fd, "blocked.tsv"), "w").write("\n".join(blocked) + "\n")
bypass = ["%s\t目标\tb0\t急" % iso(now - 270), "%s\t条件已兑现\tb0\tx" % iso(now - 260)]
open(os.path.join(fd, "bypass.tsv"), "w").write("\n".join(bypass) + "\n")
grades = ["%s\tv1\tg1\tenga\t要求\t过\tev\t" % iso(now - 250),
          "%s\tv1\tg2\tenga\t要求\t不过\tev\tavoid" % iso(now - 240),
          "%s\tv1\tg3\tenga\t效率\t过\tev\t" % iso(now - 230),
          "%s\tv1\tg4\tenga\t规矩\t过\tev\t" % iso(now - 220)]
open(os.path.join(fd, "grades.tsv"), "w").write("\n".join(grades) + "\n")
open(os.path.join(r, ".factory", "weeds.md"), "w").write("| a | b | 待拔根 |\n| c | d | 待拔根 |\n")
open(os.path.join(home, "pricing.json"), "w").write(json.dumps({"enga": {"input": 3, "cache_read": 0.3, "cache_write": 3.75, "output": 15}}))
PYINT
FAC_HOME="$H6" FAC_CAP_ENGA=6 bash "$F" report --all --json > "$T/r6_price.json" 2>&1; r23a=$?
python3 - "$T/r6_price.json" "$R6" <<'PYINT2'
import json, sys
d = json.load(open(sys.argv[1], encoding="utf-8")); proj = sys.argv[2].rsplit("/", 1)[-1]
assert d["schema"] == 2
ov = d["overview"]
assert ov["bypass_true"] == 1 and ov["hold_resolved"] == 1 and ov["bypass"] == 1, ov
assert ov["waste_wall_s"]["quality"] == 50 and ov["waste_wall_s"]["total"] == 50, ov["waste_wall_s"]
fp = ov["first_pass"]; assert fp["n"] == 5 and fp["passed"] == 4 and fp["rework_rounds"] == 1, fp
assert "p80_s" in ov["wall"] and "p80_s" in ov["handoff"], ov
assert ov["review_ratio"] == 0.1, ov["review_ratio"]
cache = d["efficiency"]["cache"]
assert cache["n"] == 2 and cache["hit_pct_med"] == 86.5 and cache["est_cost_usd_avg"] is not None, cache
assert "cold" in cache["by_mode"] and "prefix_warm" in cache["by_mode"], cache["by_mode"]
inc = d["efficiency"]["incremental"]
assert (inc["ci_total"], inc["ci_incr"], inc["ci_saved_s"]) == (4, 2, 180), inc
assert (inc["accept_total"], inc["accept_incr"]) == (2, 1), inc
assert inc["escaped_n"] == 1 and inc["escaped_pct"] == 50.0 and inc["breakers_open"] == [proj], inc
ql = d["quality_loop"]
assert ql["top_rework"] and ql["top_rework"][0]["rounds"] == 1, ql["top_rework"]
assert {x["gate"]: x["count"] for x in ql["blocked_by_gate"]} == {"验收": 2, "审查": 1}, ql["blocked_by_gate"]
assert {x["gate"]: x["count"] for x in ql["bypass_by_gate"]} == {"目标": 1}, ql["bypass_by_gate"]
assert ql["weeds_open"] == 2, ql["weeds_open"]
assert ql["grades"]["要求"] == {"pass": 1, "fail": 1} and ql["grades"]["效率"]["pass"] == 1, ql["grades"]
e = [x for x in d["engines"] if x["engine"] == "enga"][0]
assert e["static_cap"] == 6 and e["effective_cap"] == 6 and e["throttled"] is False, e
assert e["health_score"] is not None and e["family"] == "enga", e
assert e["status"] in ("active", "throttled", "cooling", "disabled"), e["status"]
assert e["merged"] == 2 and e["judge_valid"]["n"] == 7 and e["judge_valid"]["valid"] == 5, e
assert e["cache_hit_pct"] is not None and e["avg_net_input"] == 60000, e
assert e["est_cost_usd_avg"] is not None, e
p = d["projects"][0]
assert p["breaker_open"] is True and p["weeds_open"] == 2, p
PYINT2
r23b=$?
FAC_HOME="$H6" FAC_CAP_ENGA=6 FAC_DYN_PICK=off bash "$F" report --all --json > "$T/r6_off.json" 2>&1; r23c=$?
rm -f "$H6/pricing.json"
FAC_HOME="$H6" FAC_CAP_ENGA=6 bash "$F" report --all --json > "$T/r6_noprice.json" 2>&1; r23d=$?
python3 - "$T/r6_off.json" "$T/r6_noprice.json" <<'PYINT3'
import json, sys
off = json.load(open(sys.argv[1], encoding="utf-8")); np = json.load(open(sys.argv[2], encoding="utf-8"))
e = [x for x in off["engines"] if x["engine"] == "enga"][0]
assert e["effective_cap"] == e["static_cap"] == 6 and e["throttled"] is False, e
assert np["efficiency"]["cache"]["est_cost_usd_avg"] is None, np["efficiency"]["cache"]
assert all(x["est_cost_usd_avg"] is None for x in np["engines"]), np["engines"]
PYINT3
r23e=$?
[ "$r23a" = 0 ] && [ "$r23b" = 0 ] && [ "$r23c" = 0 ] && [ "$r23d" = 0 ] && [ "$r23e" = 0 ]
ok "schema:2 接入 metrics-cache/metrics-incremental/blocked/bypass/grades/weeds/health_score；缺 pricing.json 时 est_cost_usd_avg 一律 null；FAC_DYN_PICK=off 退回静态上限" $?

# 24. --tz local|utc：标题与 scope.tz 标时区偏移，跨天冷却时刻按指定时区切换
R7="$T/r7_tz"; H7="$T/h7_tz"; mkdir -p "$R7/_tmp/factory" "$H7/dispatch" "$H7/cooldown"
printf '%s\n' "$R7" > "$H7/dispatch/projects"
python3 - "$R7" "$H7" "$T/tzmeta.json" <<'PYTZ'
import json, os, sys, time
r, home, meta = sys.argv[1:4]; fd = os.path.join(r, "_tmp", "factory"); now = time.time()
iso = lambda t: time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(t))
open(os.path.join(fd, "cost.jsonl"), "w").write(json.dumps({"t": iso(now - 60), "job": "j1", "engine": "enga", "role": "作者", "br": "b1", "wall_s": 10, "rc": 0, "ph": "end", "ver": "v1"}) + "\n")
day = now - (now % 86400)
until = day + 2 * 86400 + 18 * 3600
open(os.path.join(home, "cooldown", "enga"), "w", encoding="utf-8").write("%d 周额度用完\n" % int(until))
json.dump({"until": int(until), "now": now}, open(meta, "w"))
PYTZ
TZ=Asia/Shanghai FAC_HOME="$H7" bash "$F" report --all --tz local --json > "$T/tz_local.json" 2>&1; r24a=$?
TZ=Asia/Shanghai FAC_HOME="$H7" bash "$F" report --all --tz utc --json > "$T/tz_utc.json" 2>&1; r24b=$?
TZ=Asia/Shanghai FAC_HOME="$H7" bash "$F" report --all --tz local --md > "$T/tz_local.md" 2>&1; r24c=$?
python3 - "$T/tz_local.json" "$T/tz_utc.json" "$T/tz_local.md" "$T/tzmeta.json" <<'PYTZ2'
import json, os, sys, time
os.environ["TZ"] = "Asia/Shanghai"; time.tzset()
loc = json.load(open(sys.argv[1], encoding="utf-8")); utc = json.load(open(sys.argv[2], encoding="utf-8"))
md = open(sys.argv[3], encoding="utf-8").read(); meta = json.load(open(sys.argv[4], encoding="utf-8"))
until = meta["until"]; now = meta["now"]
assert loc["scope"]["tz"] == "UTC+08:00", loc["scope"]
assert utc["scope"]["tz"] == "UTC", utc["scope"]
exp_loc = time.strftime("%m-%d %H:%M", time.localtime(until)) + "（周额度用完）"
exp_utc = time.strftime("%m-%d %H:%M", time.gmtime(until)) + "（周额度用完）"
assert exp_loc != exp_utc, (exp_loc, exp_utc)
le = [x for x in loc["engines"] if x["engine"] == "enga"][0]
ue = [x for x in utc["engines"] if x["engine"] == "enga"][0]
assert le["cooldown_text"] == exp_loc, (le["cooldown_text"], exp_loc)
assert ue["cooldown_text"] == exp_utc, (ue["cooldown_text"], exp_utc)
assert "UTC+08:00" in md and "时区" in md, md[:200]
PYTZ2
r24d=$?
[ "$r24a" = 0 ] && [ "$r24b" = 0 ] && [ "$r24c" = 0 ] && [ "$r24d" = 0 ]
ok "fac report --tz utc 与 TZ=Asia/Shanghai --tz local：标题与 scope.tz 标 UTC/UTC+08:00，跨天冷却时刻按指定时区正确切换" $?

# 25. 版本级对照：metrics-cache / metrics-incremental 按 cost.jsonl 的 job→ver 归属过滤（v1 缓存命中 95% + 1 次漏检，v2 命中 10% + 0 漏检），不串版、不误判
RC25="$T/rc25_ver"; HC25="$T/hc25_ver"; mkdir -p "$RC25/_tmp/factory" "$HC25/dispatch"
printf '%s\n' "$RC25" > "$HC25/dispatch/projects"
python3 - "$RC25" <<'PYV25'
import json, os, sys, time
r = sys.argv[1]; fd = os.path.join(r, "_tmp", "factory"); now = time.time()
iso = lambda t: time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(t))
cost, acc, land, cache, inc = [], [], [], [], []
for ver, base, merged_n in (("v1", now - 3000, 2), ("v2", now - 1500, 5)):
    for i in range(5):
        job = "%s-j%d" % (ver, i)
        cost.append({"t": iso(base + i), "job": job, "engine": "enga", "role": "作者",
                     "br": "factory-%s-%d" % (ver, i), "wall_s": 100, "rc": 0, "ph": "end", "ver": ver})
        acc.append("%s\t%s\tfactory-%s-%d\tenga\tVERIFIED\t\t%s" % (iso(base + i + 1), ver, ver, i, job))
        cache.append({"ts": base + i + 2, "job": job, "engine": "enga", "mode": "cold",
                      "input_tokens": 5000 if ver == "v1" else 90000,
                      "cache_read_tokens": 95000 if ver == "v1" else 10000,
                      "cache_write_tokens": 0, "output_tokens": 1000})
        inc.append({"ts": base + i + 3, "job": "%s-ci" % job, "sha": "%s-%d" % (ver, i),
                    "mode": "incremental", "wall_s": 1, "result": "PASS", "est_saved_s": 10})
    for i in range(merged_n):
        land.append("%s\t%s\tfactory-%s-%d\t0\t1\t0" % (iso(base + 10 + i), ver, ver, i))
# 活基名去后缀：v1-j0-验收 → v1-j0（v1）
cache.append({"ts": now - 2900, "job": "v1-j0-验收", "engine": "enga", "mode": "cold",
              "input_tokens": 5000, "cache_read_tokens": 95000, "cache_write_tokens": 0, "output_tokens": 1000})
# v1 有 1 次全量兜底漏检；v2 0 次
inc.append({"ts": now - 2800, "job": "v1-j0-ci", "sha": "v1-x", "mode": "full", "wall_s": 5, "result": "FAIL", "escaped_at_full": True})
inc.append({"ts": now - 1400, "job": "v2-j0-ci", "sha": "v2-x", "mode": "full", "wall_s": 5, "result": "PASS"})
# 无法归属到任何版本的行：两个版本都不能混入
cache.append({"ts": now - 1300, "job": "幽灵活", "engine": "enga", "mode": "cold",
              "input_tokens": 50000, "cache_read_tokens": 50000, "cache_write_tokens": 0, "output_tokens": 1000})
inc.append({"ts": now - 1200, "job": "幽灵-ci", "sha": "g-x", "mode": "full", "wall_s": 5, "result": "FAIL", "escaped_at_full": True})
open(os.path.join(fd, "cost.jsonl"), "w", encoding="utf-8").write("\n".join(json.dumps(x, ensure_ascii=False) for x in cost) + "\n")
open(os.path.join(fd, "accepts.tsv"), "w", encoding="utf-8").write("\n".join(acc) + "\n")
open(os.path.join(fd, "landed.tsv"), "w", encoding="utf-8").write("\n".join(land) + "\n")
open(os.path.join(fd, "metrics-cache.jsonl"), "w", encoding="utf-8").write("\n".join(json.dumps(x, ensure_ascii=False) for x in cache) + "\n")
open(os.path.join(fd, "metrics-incremental.jsonl"), "w", encoding="utf-8").write("\n".join(json.dumps(x, ensure_ascii=False) for x in inc) + "\n")
PYV25
FAC_HOME="$HC25" bash "$F" report --all --ver v1 --json > "$T/rc25_v1.json" 2>"$T/rc25_v1.err"; r25a=$?
FAC_HOME="$HC25" bash "$F" report --all --ver v2 --json > "$T/rc25_v2.json" 2>"$T/rc25_v2.err"; r25b=$?
FAC_HOME="$HC25" bash "$F" report --all --ver v3 --json > "$T/rc25_v3.json" 2>"$T/rc25_v3.err"; r25c=$?
FAC_HOME="$HC25" bash "$F" report --all --compare v1..v2 --json > "$T/rc25_cmp.json" 2>"$T/rc25_cmp.err"; r25d=$?
python3 - "$T/rc25_v1.json" "$T/rc25_v2.json" "$T/rc25_v3.json" "$T/rc25_cmp.json" <<'PYV25B'
import json, sys
v1, v2, v3, cmp_d = [json.load(open(p, encoding="utf-8")) for p in sys.argv[1:5]]
e1, e2, e3 = (x["efficiency"] for x in (v1, v2, v3))
assert e1["cache"]["n"] == 6 and e1["cache"]["hit_pct_weighted"] == 95.0 and e1["cache"]["hit_pct_med"] == 95.0, e1["cache"]
assert (e1["incremental"]["escaped_n"], e1["incremental"]["escaped_pct"], e1["incremental"]["ci_incr"]) == (1, 20.0, 5), e1["incremental"]
assert e2["cache"]["n"] == 5 and e2["cache"]["hit_pct_weighted"] == 10.0 and e2["cache"]["hit_pct_med"] == 10.0, e2["cache"]
assert (e2["incremental"]["escaped_n"], e2["incremental"]["escaped_pct"], e2["incremental"]["ci_incr"]) == (0, 0.0, 5), e2["incremental"]
assert e3["cache"]["n"] == 0 and e3["cache"]["hit_pct_weighted"] is None and e3["cache"]["hit_pct_med"] is None, e3["cache"]
assert (e3["incremental"]["escaped_n"], e3["incremental"]["escaped_pct"], e3["incremental"]["ci_incr"]) == (0, 0.0, 0), e3["incremental"]
cmp = cmp_d["compare"]
b, t = cmp["baseline"], cmp["target"]
assert b["cache_hit_pct"] == 95.0 and t["cache_hit_pct"] == 10.0, (b["cache_hit_pct"], t["cache_hit_pct"])
assert b["escaped_pct"] == 20.0 and t["escaped_pct"] == 0.0, (b["escaped_pct"], t["escaped_pct"])
be, te = b["efficiency"], t["efficiency"]
assert be["cache"]["hit_pct_weighted"] == 95.0 and te["cache"]["hit_pct_weighted"] == 10.0, (be["cache"], te["cache"])
assert be["incremental"]["escaped_n"] == 1 and te["incremental"]["escaped_n"] == 0, (be["incremental"], te["incremental"])
tbl = {r["metric"]: r for r in cmp["table"]}
assert (tbl["cache_hit_pct"]["baseline"], tbl["cache_hit_pct"]["target"]) == (95.0, 10.0), tbl["cache_hit_pct"]
assert (tbl["escaped_pct"]["baseline"], tbl["escaped_pct"]["target"]) == (20.0, 0.0), tbl["escaped_pct"]
assert cmp["verdict"] == "净提效" and "漏检率" not in " ".join(cmp["reasons"]), cmp
print("VERFILTEROK")
PYV25B
r25e=$?
[ "$r25a" = 0 ] && [ "$r25b" = 0 ] && [ "$r25c" = 0 ] && [ "$r25d" = 0 ] && [ "$r25e" = 0 ] && [ ! -s "$T/rc25_v1.err" ] && [ ! -s "$T/rc25_v2.err" ] && [ ! -s "$T/rc25_v3.err" ] && [ ! -s "$T/rc25_cmp.err" ]
ok "版本级对照：metrics-cache/metrics-incremental 按 cost.jsonl 的 job→ver（含 -验收/-审查/-ci 去后缀）过滤，v1 命中 95%/漏检 1 次、v2 命中 10%/漏检 0 次，无命中为 null/0，--compare 两侧不串版不误判" $?

# 26. escaped_n > 0 且 ci_incr == 0：漏检率按 100% 算（不能算成 0% 漏过退化判定），--ver 与 --compare prev / vA..vB 都判发现退化
RE26="$T/re26_esc"; HE26="$T/he26_esc"; mkdir -p "$RE26/_tmp/factory" "$HE26/dispatch"
printf '%s\n' "$RE26" > "$HE26/dispatch/projects"
python3 - "$RE26" <<'PYE26'
import json, os, sys, time
r = sys.argv[1]; fd = os.path.join(r, "_tmp", "factory"); now = time.time()
iso = lambda t: time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(t))
cost, acc = [], []
for ver, base in (("v1", now - 8 * 86400), ("v2", now - 500)):
    for i in range(5):
        job = "%s-e%d" % (ver, i)
        cost.append({"t": iso(base + i), "job": job, "engine": "enga", "role": "作者",
                     "br": "factory-%s-%d" % (ver, i), "wall_s": 100, "rc": 0, "ph": "end", "ver": ver})
        acc.append("%s\t%s\tfactory-%s-%d\tenga\tVERIFIED\t\t%s" % (iso(base + i + 1), ver, ver, i, job))
# 只有一次全量兜底漏检，没有任何增量趟（ci_incr == 0）
inc = [{"ts": now - 450, "job": "v2-e0-ci", "sha": "sx", "mode": "full", "wall_s": 5, "result": "FAIL", "escaped_at_full": True}]
open(os.path.join(fd, "cost.jsonl"), "w", encoding="utf-8").write("\n".join(json.dumps(x) for x in cost) + "\n")
open(os.path.join(fd, "accepts.tsv"), "w", encoding="utf-8").write("\n".join(acc) + "\n")
open(os.path.join(fd, "metrics-incremental.jsonl"), "w", encoding="utf-8").write("\n".join(json.dumps(x) for x in inc) + "\n")
PYE26
FAC_HOME="$HE26" bash "$F" report --all --ver v2 --json > "$T/re26_v2.json" 2>&1; r26a=$?
FAC_HOME="$HE26" bash "$F" report --all --compare v1..v2 --json > "$T/re26_v.json" 2>&1; r26b=$?
FAC_HOME="$HE26" bash "$F" report --all --compare prev --json > "$T/re26_p.json" 2>&1; r26c=$?
python3 - "$T/re26_v2.json" "$T/re26_v.json" "$T/re26_p.json" <<'PYE26B'
import json, sys
v2, cv, cp = [json.load(open(p, encoding="utf-8")) for p in sys.argv[1:4]]
i2 = v2["efficiency"]["incremental"]
assert i2["escaped_n"] == 1 and i2["ci_incr"] == 0 and i2["escaped_pct"] == 100.0, i2
for d, tag in ((cv, "versions"), (cp, "prev")):
    cmp = d["compare"]
    assert cmp["verdict"] == "发现退化" and "漏检率" in " ".join(cmp["reasons"]), (tag, cmp)
    assert cmp["target"]["escaped_n"] == 1 and cmp["target"]["escaped_pct"] == 100.0, (tag, cmp["target"])
print("ESCAPEDZEROCI-OK")
PYE26B
r26d=$?
[ "$r26a" = 0 ] && [ "$r26b" = 0 ] && [ "$r26c" = 0 ] && [ "$r26d" = 0 ]
ok "escaped_n>0 且 ci_incr==0：escaped_pct 按 100% 计，不误算成 0%；--ver 与 --compare prev / vA..vB 均判发现退化" $?

# 27. 拒绝 --ver <v> 与 --compare prev 的无意义组合（退出码 2，提示改用 --compare <vA>..<vB>）；--ver 与版本对照仍可用
FAC_HOME="$HB" bash "$F" report --all --ver v1 --compare prev --json > "$T/r27a" 2>&1; r27a=$?
FAC_HOME="$HB" bash "$F" report --all --ver=v1 --compare=prev > "$T/r27b" 2>&1; r27b=$?
FAC_HOME="$HB" bash "$F" report --all --ver v1 --compare v1..v2 --json > "$T/r27c" 2>&1; r27c=$?
python3 - "$H" "$RB" <<'PY27'
import os, sys
sys.path.insert(0, os.path.join(sys.argv[1], "scripts"))
import report
try:
    report.snapshot([sys.argv[2]], ver="v1", compare="prev")
    raise SystemExit("snapshot 没拒绝 --ver + --compare prev")
except ValueError as e:
    assert "--compare <vA>..<vB>" in str(e), e
PY27
r27d=$?
[ "$r27a" = 2 ] && [ "$r27b" = 2 ] && has "$(cat "$T/r27a")" '--compare <vA>..<vB>' && has "$(cat "$T/r27b")" '--compare <vA>..<vB>' && ! has "$(cat "$T/r27a")" '"schema"' && [ "$r27c" = 0 ] && [ "$r27d" = 0 ]
ok "--ver 与 --compare prev 同时传退出 2 并提示改用 --compare <vA>..<vB>（snapshot 同拒），--ver 配版本对照照旧可用" $?

# 28. 健康评分限流按引擎名隔离、不按家族连坐：同家族 eng_a / eng_b（启动脚本写 # 同一家：pi）
#     eng_a 多次冷却/限流缩容到 effective_cap=2；eng_b 0 限流保持满分 100、满容 6、未限流；
#     cooldown/、near-limit/、cost.jsonl(fail_kind=quota) 三种账本都只算到引擎自己头上。
#     （负向核对：任一处仍按 _family 归桶或按 fam 查询，eng_b 会沾到 eng_a 的限流事件，count 不为 0、分数/并发掉下来，红）
HF28="$T/hf28_iso"; RF28="$T/rf28_iso"; mkdir -p "$HF28/engines" "$HF28/cooldown" "$HF28/near-limit" "$RF28/_tmp/factory"
for e in eng_a eng_b; do printf '#!/bin/sh\n# 同一家：pi\nexit 0\n' > "$HF28/engines/$e"; chmod +x "$HF28/engines/$e"; done
python3 - "$RF28" "$HF28" <<'PYH28'
import json, os, sys, time
root, home = sys.argv[1], sys.argv[2]
fd = os.path.join(root, "_tmp", "factory"); now = time.time()
iso = lambda t: time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(t))
rows = [
    {"t": iso(now - 3000), "job": "a0", "engine": "eng_a", "role": "作者", "br": "factory-a0", "wall_s": 10, "rc": 0, "ph": "end", "fail_kind": "quota"},
    {"t": iso(now - 2500), "job": "a1", "engine": "eng_a", "role": "作者", "br": "factory-a1", "wall_s": 10, "rc": 0, "ph": "end", "fail_kind": "quota"},
    {"t": iso(now - 1200), "job": "b0", "engine": "eng_b", "role": "作者", "br": "factory-b0", "wall_s": 10, "rc": 0, "ph": "end", "fail_kind": ""},
]
open(os.path.join(fd, "cost.jsonl"), "w", encoding="utf-8").write("\n".join(json.dumps(x) for x in rows) + "\n")
cd = os.path.join(home, "cooldown", "eng_a")
open(cd, "w", encoding="utf-8").write("%d 额度用完\n" % int(now + 3600))
os.utime(cd, (now - 800, now - 800))
open(os.path.join(home, "near-limit", "eng_a"), "w", encoding="utf-8").write("%d 最近一次限流\n" % int(now - 300))
json.dump({"now": now}, open(os.path.join(home, "meta.json"), "w"))
PYH28
FAC_HOME="$HF28" FAC_CAP_ENG_A=6 FAC_CAP_ENG_B=6 python3 - "$H" "$RF28" "$HF28" > "$T/h28.out" 2>&1 <<'PYH28B'
import json, os, sys
sys.path.insert(0, os.path.join(sys.argv[1], "scripts"))
import health_score, places
root, home = sys.argv[2], sys.argv[3]
now = json.load(open(os.path.join(home, "meta.json")))["now"]
assert places.family("eng_a") == places.family("eng_b") == "pi", (places.family("eng_a"), places.family("eng_b"))
snap = health_score.build_snapshot(root=root, now=now)
assert set(snap.get("throttle", {})) == {"eng_a"}, snap.get("throttle")
rep = health_score.report(root=root, engines=["eng_a", "eng_b"], now=now)
a, b = rep["eng_a"], rep["eng_b"]
assert a["family"] == "pi" and b["family"] == "pi", (a, b)
assert a["throttled"] is True and a["effective_cap"] == 2, a
assert a["throttle_count"] == 4 and a["score"] < 100.0, a
assert b["throttled"] is False and b["effective_cap"] == 6, b
assert b["throttle_count"] == 0 and b["throttle_rate"] == 0.0 and b["score"] == 100.0, b
assert b["factors"]["throttle"]["count"] == 0 and b["factors"]["throttle"]["neutral"] is True, b["factors"]["throttle"]
assert health_score.effective_cap("eng_a", 6, root=root, now=now) == 2
assert health_score.effective_cap("eng_b", 6, root=root, now=now) == 6
print("H28OK")
PYH28B
r=$?; has "$(cat "$T/h28.out" 2>/dev/null)" H28OK; r2=$?; [ "$r" = 0 ] && [ "$r2" = 0 ]; r=$?; [ "$r" = 0 ] || cat "$T/h28.out" 2>/dev/null
ok "健康评分限流按引擎隔离：同家族 eng_a/eng_b（# 同一家：pi）eng_a 多次冷却限流缩到 effective_cap=2，eng_b 0 限流保持满分 100/满容 6/未限流，cooldown/near-limit/fail_kind 只算到 eng_a" "$r"

# 29. fac adopt --done 缺口拦截、--force --reason 校验与 bypass.tsv 绕闸留痕：
#     有缺口直接 --done（文本与 --json）必退 2 且不写 synced-version/bypass.tsv；只传 --force 无 --reason 或空白 --reason 必退 2；
#     带缺口 --done --force --reason（含 \t/\n）落盘 synced-version 且追加 4 列绕闸记录到 _tmp/factory/bypass.tsv（清洗 \t/\n，fac health 计入）；
#     补齐缺口后 --done（含同时传 --force）退出 0 且不写 bypass.tsv。
AD29="$T/ad29"; AD29H="$AD29/home"; AD29R="$AD29/proj"
mkdir -p "$AD29H/dispatch" "$AD29R/.factory/pump" "$AD29R/.agents/skills/verify-x" "$AD29R/.agents/skills/split-x"
git init -q --bare "$AD29/origin.git"
git init -q "$AD29R"
printf '_tmp/\n' > "$AD29R/.gitignore"
printf '# 目标\n内容\n' > "$AD29R/.factory/goal.md"
printf '# 版本\n在做：v1\n' > "$AD29R/.factory/versions.md"
printf '# 草类台账\n' > "$AD29R/.factory/weeds.md"
printf '{}\n' > "$AD29R/.factory/impact.json"
printf '#!/bin/sh\nexit 0\n' > "$AD29R/.factory/brief-check.sh"; chmod +x "$AD29R/.factory/brief-check.sh"
printf 'FAC_UI=no\n' > "$AD29R/.factory/config"
printf -- '---\nname: verify-x\n---\n' > "$AD29R/.agents/skills/verify-x/SKILL.md"
printf -- '---\nname: split-x\n---\n' > "$AD29R/.agents/skills/split-x/SKILL.md"
git -C "$AD29R" add -A && git -C "$AD29R" commit -qm init && git -C "$AD29R" remote add origin "$AD29/origin.git" && git -C "$AD29R" push -q origin HEAD:main && git -C "$AD29R" fetch -q
ad29_env() { FAC_HOME="$AD29H" FAC_AGY_HOOKS_FILE="$AD29/no-agy.json" FAC_CLAUDE_SETTINGS_FILE="$1" bash "$F" adopt --root "$AD29R" "${@:2}"; }
ad29_env "$AD29/no-claude.json" --done > "$AD29/b1.out" 2> "$AD29/b1.err"; r29_b1=$?
ad29_env "$AD29/no-claude.json" --done --json > "$AD29/b2.out" 2> "$AD29/b2.err"; r29_b2=$?
ad29_env "$AD29/no-claude.json" --done --force > "$AD29/b3.out" 2> "$AD29/b3.err"; r29_b3=$?
ad29_env "$AD29/no-claude.json" --done --force --reason '   ' --json > "$AD29/b4.out" 2> "$AD29/b4.err"; r29_b4=$?
ad29_env "$AD29/no-claude.json" --done --reason '缺force' > "$AD29/b5.out" 2> "$AD29/b5.err"; r29_b5=$?
[ ! -e "$AD29R/.factory/pump/synced-version" ] && [ ! -e "$AD29R/_tmp/factory/bypass.tsv" ]; r29_nowrite=$?
ad29_env "$AD29/no-claude.json" --done --force --reason $'含\t制表和\n换行的理由' --json > "$AD29/f1.out" 2> "$AD29/f1.err"; r29_f1=$?
( cd "$AD29R" && FAKE_MAIN=success TMPDIR="$T" FAC_HOME="$AD29H" FAC_UPDATE_CHECK=off bash "$F" health > "$AD29/h1.out" 2>&1 ) || true
rm -f "$AD29R/.factory/pump/synced-version"
ad29_env "$AD29/no-claude.json" --done --force --reason='等号写法理由' > "$AD29/f2.out" 2> "$AD29/f2.err"; r29_f2=$?
( cd "$AD29R" && FAKE_MAIN=success TMPDIR="$T" FAC_HOME="$AD29H" FAC_UPDATE_CHECK=off bash "$F" health > "$AD29/h2.out" 2>&1 ) || true
cp "$AD29R/_tmp/factory/bypass.tsv" "$AD29/bypass_after_force.tsv" 2>/dev/null || :
rm -f "$AD29R/.factory/pump/synced-version" "$AD29R/_tmp/factory/bypass.tsv"
printf 'ask\n' > "$AD29H/issue-report-mode"
printf '{"hooks":{"Stop":[{"matcher":"","hooks":[{"type":"command","command":"fac hook stop --format claude"}]}]}}\n' > "$AD29/claude-ok.json"
ad29_env "$AD29/claude-ok.json" --done --json > "$AD29/ok1.out" 2> "$AD29/ok1.err"; r29_ok1=$?
[ ! -e "$AD29R/_tmp/factory/bypass.tsv" ]; r29_nobyp1=$?
rm -f "$AD29R/.factory/pump/synced-version"
ad29_env "$AD29/claude-ok.json" --done --force --reason '无缺口不记绕闸' --json > "$AD29/okf.out" 2> "$AD29/okf.err"; r29_okf=$?
[ ! -e "$AD29R/_tmp/factory/bypass.tsv" ]; r29_nobyp2=$?
rm -f "$AD29R/.factory/pump/synced-version"
ad29_env "$AD29/claude-ok.json" --done > "$AD29/ok2.out" 2> "$AD29/ok2.err"; r29_ok2=$?
[ ! -e "$AD29R/_tmp/factory/bypass.tsv" ]; r29_nobyp3=$?
python3 - "$H/scripts" "$AD29" "$AD29R" <<'PY29'
import json, os, re, sys
scripts, base, root = sys.argv[1:4]
sys.path.insert(0, scripts)
import adopt
cur = adopt.current_version()
b1_err = open(os.path.join(base, "b1.err"), encoding="utf-8").read()
assert "hooks" in b1_err and "issue_report" in b1_err and "--force --reason" in b1_err, b1_err
b2 = json.load(open(os.path.join(base, "b2.out"), encoding="utf-8"))
assert b2["done"] is False and b2["blocked"] is True and {x["id"] for x in b2["missing"]} == {"hooks", "issue_report"}, b2
b3_err = open(os.path.join(base, "b3.err"), encoding="utf-8").read()
assert "--reason" in b3_err, b3_err
b4 = json.load(open(os.path.join(base, "b4.out"), encoding="utf-8"))
assert b4["done"] is False and b4["blocked"] is True and "--reason" in b4.get("error", ""), b4
f1 = json.load(open(os.path.join(base, "f1.out"), encoding="utf-8"))
assert f1["done"] is True and f1["blocked"] is False and f1["forced"] is True and f1["reason"] == "含\t制表和\n换行的理由", f1
assert f1["synced_version"] == cur and {x["id"] for x in f1["missing"]} == {"hooks", "issue_report"}, f1
f2_out = open(os.path.join(base, "f2.out"), encoding="utf-8").read()
assert "已记录本项目对齐版本" in f2_out and "等号写法理由" in f2_out and "强制确认" in f2_out, f2_out
# 核对 bypass.tsv 4 列格式、UTC ISO8601 时间、闸门名、目标（含版本与缺口 ID）与 \t/\n 清洗
byp_lines = open(os.path.join(base, "bypass_after_force.tsv"), encoding="utf-8").read().splitlines()
assert len(byp_lines) == 2, byp_lines
iso_re = re.compile(r"^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z$")
c1 = byp_lines[0].split("\t")
assert len(c1) == 4 and iso_re.match(c1[0]), c1
assert c1[1] == "对齐确认", c1
assert cur in c1[2] and "hooks" in c1[2] and "issue_report" in c1[2], c1
assert c1[3] == "含 制表和 换行的理由" and "\t" not in c1[3] and "\n" not in c1[3] and "\r" not in c1[3], c1
c2 = byp_lines[1].split("\t")
assert len(c2) == 4 and iso_re.match(c2[0]) and c2[1] == "对齐确认" and c2[3] == "等号写法理由", c2
# 核对 fac health 统计近 24h 绕闸次数
h1 = open(os.path.join(base, "h1.out"), encoding="utf-8").read()
h2 = open(os.path.join(base, "h2.out"), encoding="utf-8").read()
assert "近一天绕过闸门：1 次" in h1, h1
assert "近一天绕过闸门：2 次" in h2, h2
ok1 = json.load(open(os.path.join(base, "ok1.out"), encoding="utf-8"))
assert ok1["done"] is True and ok1["blocked"] is False and ok1["forced"] is False and ok1["missing"] == [], ok1
okf = json.load(open(os.path.join(base, "okf.out"), encoding="utf-8"))
assert okf["done"] is True and okf["blocked"] is False and okf["forced"] is True and okf["missing"] == [], okf
ok2_out = open(os.path.join(base, "ok2.out"), encoding="utf-8").read()
assert "已记录本项目对齐版本" in ok2_out and "强制确认" not in ok2_out, ok2_out
assert adopt.read_synced_version(root) == cur
print("AD29OK")
PY29
r29_py=$?
[ "$r29_b1" = 2 ] && [ "$r29_b2" = 2 ] && [ "$r29_b3" = 2 ] && [ "$r29_b4" = 2 ] && [ "$r29_b5" = 2 ] \
  && [ "$r29_nowrite" = 0 ] && [ "$r29_f1" = 0 ] && [ "$r29_f2" = 0 ] \
  && [ "$r29_ok1" = 0 ] && [ "$r29_okf" = 0 ] && [ "$r29_ok2" = 0 ] \
  && [ "$r29_nobyp1" = 0 ] && [ "$r29_nobyp2" = 0 ] && [ "$r29_nobyp3" = 0 ] && [ "$r29_py" = 0 ]; r29=$?
[ "$r29" = 0 ] || echo "--ad29 rcs: $r29_b1/$r29_b2/$r29_b3/$r29_b4/$r29_b5/$r29_nowrite/$r29_f1/$r29_f2/$r29_ok1/$r29_okf/$r29_ok2/$r29_nobyp1/$r29_nobyp2/$r29_nobyp3/$r29_py--"
ok "fac adopt --done 缺口拦截、--force --reason 与 bypass.tsv 绕闸留痕：有缺口必退 2 不落盘；强制通过追加 4 列对齐确认绕闸并清洗 \\t/\\n 且 fac health 计入；无缺口不写 bypass.tsv" "$r29"

# 30. adopt.summarize_registered_projects 与 fac adopt --summary-all：
#     准确识别旧版本/缺口/已对齐登记项目，跳过不存在目录与 skill 自身仓，全程只读，空登记安静、超上限截断防刷屏。
AD30="$T/ad30"; AD30H="$AD30/home"; mkdir -p "$AD30H/dispatch"
printf 'ask\n' > "$AD30H/issue-report-mode"
printf '{"hooks":{"Stop":[{"matcher":"","hooks":[{"type":"command","command":"fac hook stop --format claude"}]}]}}\n' > "$AD30/claude-ok.json"
mk_adproj() {
  local p="$1"
  mkdir -p "$p/.factory/pump" "$p/.agents/skills/verify-x" "$p/.agents/skills/split-x"
  printf '# 目标\n内容\n' > "$p/.factory/goal.md"
  printf '# 版本\n在做：v1\n' > "$p/.factory/versions.md"
  printf '# 草类台账\n' > "$p/.factory/weeds.md"
  printf '{}\n' > "$p/.factory/impact.json"
  printf '#!/bin/sh\nexit 0\n' > "$p/.factory/brief-check.sh"; chmod +x "$p/.factory/brief-check.sh"
  printf 'FAC_UI=no\n' > "$p/.factory/config"
  printf -- '---\nname: verify-x\n---\n' > "$p/.agents/skills/verify-x/SKILL.md"
  printf -- '---\nname: split-x\n---\n' > "$p/.agents/skills/split-x/SKILL.md"
}
P_OLD="$AD30/proj-old"; mk_adproj "$P_OLD"; printf '0.12.0-beta.1\n' > "$P_OLD/.factory/pump/synced-version"; rm -f "$P_OLD/.factory/weeds.md"
P_GAP="$AD30/proj-gap"; mk_adproj "$P_GAP"; rm -f "$P_GAP/.factory/impact.json"
P_OK="$AD30/proj-ok"; mk_adproj "$P_OK"
python3 - "$H/scripts" "$P_GAP" "$P_OK" <<'PY30S'
import sys; sys.path.insert(0, sys.argv[1]); import adopt
cur = adopt.current_version()
adopt.write_synced_version(sys.argv[2], cur)
adopt.write_synced_version(sys.argv[3], cur)
PY30S
printf '%s\n%s\n%s\n%s\n%s\n%s\n' "$P_OLD" "$P_GAP" "$P_OK" "$P_OLD" "$AD30/not-exist" "$H" > "$AD30H/dispatch/projects"
FAC_HOME="$AD30H" FAC_AGY_HOOKS_FILE="$AD30/no-agy.json" FAC_CLAUDE_SETTINGS_FILE="$AD30/claude-ok.json" bash "$F" adopt --summary-all --json > "$AD30/sum.json" 2> "$AD30/sum.err"; r30_j=$?
FAC_HOME="$AD30H" FAC_AGY_HOOKS_FILE="$AD30/no-agy.json" FAC_CLAUDE_SETTINGS_FILE="$AD30/claude-ok.json" bash "$F" adopt --summary-all > "$AD30/sum.txt" 2>> "$AD30/sum.err"; r30_t=$?
FAC_HOME="$AD30/empty-home" FAC_AGY_HOOKS_FILE="$AD30/no-agy.json" FAC_CLAUDE_SETTINGS_FILE="$AD30/claude-ok.json" bash "$F" adopt --summary-all > "$AD30/empty.txt" 2>> "$AD30/sum.err"; r30_e=$?
python3 - "$H/scripts" "$AD30" "$AD30H" <<'PY30'
import json, os, sys
scripts, base, home = sys.argv[1:4]
sys.path.insert(0, scripts)
import adopt
d = json.load(open(os.path.join(base, "sum.json"), encoding="utf-8"))
txt = open(os.path.join(base, "sum.txt"), encoding="utf-8").read()
empty_txt = open(os.path.join(base, "empty.txt"), encoding="utf-8").read()
assert d["total"] == 3 and d["pending_count"] == 2 and d["aligned_count"] == 1, d
by = {x["name"]: x for x in d["projects"]}
assert by["proj-old"]["version_outdated"] is True and by["proj-old"]["missing_ids"] == ["weeds"], by["proj-old"]
assert by["proj-gap"]["version_outdated"] is False and by["proj-gap"]["missing_ids"] == ["impact"], by["proj-gap"]
assert by["proj-ok"]["needs_adopt"] is False and by["proj-ok"]["missing_count"] == 0, by["proj-ok"]
assert "待对齐项目（共 2/3 个" in txt and "proj-old" in txt and "proj-gap" in txt and "proj-ok" not in txt, txt
assert empty_txt == "", repr(empty_txt)
assert not os.path.exists(os.path.join(home, "dispatch", "last-version"))
# 全对齐时极简提示；超上限时截断防刷屏
only_ok = {"cur_version": d["cur_version"], "total": 1, "pending_count": 0, "aligned_count": 1, "projects": [by["proj-ok"]], "pending": []}
assert "均已对齐" in adopt.format_registered_summary(only_ok)
many = [{"name": "p%d" % i, "root": "/tmp/p%d" % i, "synced_version": "", "version_outdated": True, "missing_count": 1, "missing_ids": ["goal"], "needs_adopt": True} for i in range(10)]
trunc = adopt.format_registered_summary({"cur_version": d["cur_version"], "total": 10, "pending_count": 10, "aligned_count": 0, "projects": many, "pending": many}, limit=3)
assert "其余 7 个项目未展开" in trunc and "p0" in trunc and "p2" in trunc and "p3" not in trunc, trunc
print("AD30OK")
PY30
r30_py=$?
[ "$r30_j" = 0 ] && [ "$r30_t" = 0 ] && [ "$r30_e" = 0 ] && [ "$r30_py" = 0 ]; r30=$?
[ "$r30" = 0 ] || cat "$AD30/sum.err" 2>/dev/null
ok "fac adopt --summary-all 与 summarize_registered_projects：准确统计旧版本/缺口/已对齐项目，去重并跳过无效路径与自身仓，全程只读，空登记静默、全对齐极简、超上限截断" "$r30"
# v015-wt-audit A2. #194 Part 2：在子工作树里跑 fac health，文本模式顶上一行提醒回主检出（带主检出路径），--json 顶层带 in_linked_worktree/main_checkout 且是合法 JSON；
# 主检出里跑不提醒；fac stage 出 4 步导航（做完的、当前在哪），原有的“下一步”提示行照旧
cd "$T/r" || exit 2
git worktree add -q --detach "$T/hsub" HEAD 2>/dev/null
( cd "$T/hsub" && FAKE_MAIN=success TMPDIR="$T" bash "$F" health > "$T/hsub.txt" 2>&1 ); a=$?
( cd "$T/hsub" && FAKE_MAIN=success TMPDIR="$T" bash "$F" health --json > "$T/hsub.json" 2>&1 ); b=$?
FAKE_MAIN=success TMPDIR="$T" bash "$F" health > "$T/hmain.txt" 2>&1; c=$?
FAKE_MAIN=success TMPDIR="$T" bash "$F" health --json > "$T/hmain.json" 2>&1; d=$?
python3 - "$T" <<'PYHS'
import json, sys
T = sys.argv[1]
sub = json.load(open(T + "/hsub.json", encoding="utf-8")); main = json.load(open(T + "/hmain.json", encoding="utf-8"))
assert sub.get("in_linked_worktree") is True and sub.get("main_checkout") == T + "/r", (sub.get("in_linked_worktree"), sub.get("main_checkout"))
assert main.get("in_linked_worktree") is False and main.get("main_checkout") == T + "/r", (main.get("in_linked_worktree"), main.get("main_checkout"))
print("PYHSOK")
PYHS
e=$?
head -1 "$T/hsub.txt" > "$T/hsub1"; has "$(cat "$T/hsub1")" '子工作树' && has "$(cat "$T/hsub1")" "主检出在 $T/r" && has "$(cat "$T/hsub.txt")" '主控会话' && ! has "$(cat "$T/hmain.txt")" '子工作树'; f=$?
rm -rf .factory/plan; bash "$F" stage > "$T/st1" 2>&1; g=$?
bash "$F" stage skip define 老板定了 >/dev/null 2>&1; bash "$F" stage > "$T/st2" 2>&1; h=$?
bash "$F" stage skip map 老板定了 >/dev/null 2>&1; bash "$F" stage skip design 老板定了 >/dev/null 2>&1; bash "$F" stage > "$T/st3" 2>&1; i=$?
has "$(cat "$T/st1")" '进度：1 定义业务 ○ 当前 → 2 梳理业务 ○ → 3 方案设计 ○ → 4 开发 ○' && has "$(cat "$T/st1")" '下一步：/factory-define' && has "$(cat "$T/st2")" '进度：1 定义业务 ✓跳过 → 2 梳理业务 ○ 当前 → 3 方案设计 ○ → 4 开发 ○' && has "$(cat "$T/st3")" '进度：1 定义业务 ✓跳过 → 2 梳理业务 ✓跳过 → 3 方案设计 ✓跳过 → 4 开发 ▶可以开工' && has "$(cat "$T/st3")" '下一步：/factory 开工' && has "$(cat "$T/st3")" '定义业务（/factory-define）：跳过：老板定了'; j=$?
[ $a = 0 ] && [ $b = 0 ] && [ $c = 0 ] && [ $d = 0 ] && [ $e = 0 ] && [ $f = 0 ] && [ $g = 0 ] && [ $h = 0 ] && [ $i = 0 ] && [ $j = 0 ]; r=$?
[ "$r" = 0 ] || { echo "--wt-audit A2-- a=$a b=$b c=$c d=$d e=$e f=$f g=$g h=$h i=$i j=$j"; head -2 "$T/hsub.txt"; head -3 "$T/hsub.json"; cat "$T/st1"; }
ok "v015-wt-audit A2：子工作树里 fac health 顶上一行提醒回主检出并列主检出路径，--json 顶层带 in_linked_worktree/main_checkout 且合法；主检出里不提醒；fac stage 出 4 步导航（✓做完、▶当前），“下一步”提示行照旧 $r" $r
# v015-wt-audit A3. Bug #11：fac health --drop 的丢弃记录指着已销毁的验收临时工作树（_tmp/wt-acc-*）时放行去收远程；
# 非 acc 的、越界（带 ..）的、穿软链接的照旧拒、退非 0、不碰远程（拿替身驱动看有没有被调到）；登记着的工作树照旧放行。
# Bug #5：独立 hotfix 工作树（SKILL.md 写 0.14.1）里 fac ready 读当前工作树根，认出是补丁版、不拿完整测试硬闸拦；主检出（0.15.0）里照旧按大版本拦
HS="$T/hs"; mkdir -p "$HS"; tar -C "$H" --exclude=.git --exclude=_tmp -cf - . | tar -C "$HS" -xf -
printf '#!/usr/bin/env bash\necho "STUB-DISCARD wt=$FAC_WORKTREE job=$FAC_JOB"\n' > "$HS/scripts/drivers/remote.sh"
dd="$T/r/_tmp/factory/dropdemo/out-engx"; mkdir -p "$dd"
drop_run() { printf 'FAC_PLACE_CONN=fakeconn\nFAC_JOB=dropdemo\nFAC_ENGINE=engx\nFAC_WORKTREE=%s\nFAC_TMO=60\nFAC_DROP_SHA=%s\n' "$1" "$(git rev-parse HEAD)" > "$dd/discard.env"; ( cd "$T/r" && bash "$HS/fac" health --drop dropdemo engx > "$T/drop.out" 2>&1 ); echo "$?"; }
k1="$(drop_run "$T/r/_tmp/wt-acc-demo")"; has "$(cat "$T/drop.out")" "STUB-DISCARD wt=$T/r/_tmp/wt-acc-demo job=dropdemo"; k2=$?
k3="$(drop_run "$T/r/_tmp/wt-other")"; [ "$k3" != 0 ] && has "$(cat "$T/drop.out")" '不是本项目登记的工作树' && ! has "$(cat "$T/drop.out")" 'STUB-DISCARD'; k4=$?
k5="$(drop_run "$T/r/../outside")"; [ "$k5" != 0 ] && has "$(cat "$T/drop.out")" '不是本项目登记的工作树' && ! has "$(cat "$T/drop.out")" 'STUB-DISCARD'; k6=$?
mkdir -p "$T/outside"; ln -s "$T/outside" "$T/r/_tmp/wt-acc-link"; k7="$(drop_run "$T/r/_tmp/wt-acc-link")"; [ "$k7" != 0 ] && ! has "$(cat "$T/drop.out")" 'STUB-DISCARD'; k8=$?
git worktree add -q --detach "$T/r/_tmp/wt-reg" HEAD 2>/dev/null; k9="$(drop_run "$T/r/_tmp/wt-reg")"; has "$(cat "$T/drop.out")" "STUB-DISCARD wt=$T/r/_tmp/wt-reg job=dropdemo"; k10=$?
[ "$k1" = 0 ] && [ $k2 = 0 ] && [ $k4 = 0 ] && [ $k6 = 0 ] && [ $k8 = 0 ] && [ $k10 = 0 ]; rd=$?
[ "$rd" = 0 ] || { echo "--wt-audit A3 drop-- k1=$k1 k2=$k2 k3=$k3 k4=$k4 k5=$k5 k6=$k6 k7=$k7 k8=$k8 k9=$k9 k10=$k10"; cat "$T/drop.out"; }
ok "v015-wt-audit A3（--drop）：丢弃记录指着已销毁的 _tmp/wt-acc-* 时放行、调到 discard；_tmp/wt-other、带 .. 的越界路径、穿软链接的照旧拒、退非 0、不碰远程；还登记着的工作树照旧放行 $rd" $rd
RY="$T/rdy"; git init -q --bare "$T/rdy.git"; git clone -q "$T/rdy.git" "$RY" 2>/dev/null
( cd "$RY" && git config user.email a@b.c && git config user.name t && printf '_tmp/\n.factory/\n' > .gitignore && echo MIT > LICENSE && python3 -c 'print("说明 " * 100)' > README.md && printf 'x=1\n' > i.js
  printf '{"name":"rdy","version":"0.15.0","description":"d","license":"MIT","repository":"x","main":"i.js"}\n' > package.json
  printf '%s\n' '---' 'name: rdy' 'description: d' '---' '> 0.15.0 · 2026-12-20 · 自检' > SKILL.md
  mkdir -p .agents/skills/verify-rdy/features
  printf -- '---\nname: verify-rdy\ndescription: d\n---\n## 启动\nx\n## 体检\nx\n## 操作\nx\n## 证据\nx\n## 收尾\nx\n## 替身盖不住的\nx\n' > .agents/skills/verify-rdy/SKILL.md
  printf '# 功能地图\n- [流程](flow.md)\n' > .agents/skills/verify-rdy/features/README.md
  printf '## 子功能\nx\n## 怎么到这里\nx\n## 怎么操作\nx\n## 容易看错的地方\nx\n' > .agents/skills/verify-rdy/features/flow.md
  # 有真技能目录就得有 .claude/.agent 的相对软链（skill_links_check 这块 fail-closed，缺了 fac ready 先拦软链）；这条验的不是软链，夹具补齐
  mkdir -p .claude/skills .agent/skills; ln -s ../../.agents/skills/verify-rdy .claude/skills/verify-rdy; ln -s ../../.agents/skills/verify-rdy .agent/skills/verify-rdy
  git add -A; git commit -qm init; git push -q origin HEAD:main; git fetch -q
  mkdir -p .factory; printf '| 版本 | 状态 |\n|---|---|\n| 0.15 | 在做 |\n' > .factory/versions.md
  git worktree add -q -b hotfix "$RY-hf" HEAD && cd "$RY-hf" && perl -pi -e 's/0\.15\.0/0.14.1/g' SKILL.md package.json && git commit -qam 'hotfix 0.14.1' )
( cd "$RY-hf" && FAC_NO_TRIAL=自检 bash "$F" ready > "$T/rdy-hf.out" 2>&1 ); q1=$?
( cd "$RY" && FAC_NO_TRIAL=自检 bash "$F" ready > "$T/rdy-main.out" 2>&1 ); q2=$?
! has "$(cat "$T/rdy-hf.out")" '完整测试' && has "$(cat "$T/rdy-hf.out")" '还差外人审'; q3=$?
[ "$q2" != 0 ] && has "$(cat "$T/rdy-main.out")" '完整测试' && has "$(cat "$T/rdy-main.out")" 'fac fulltest'; q4=$?
[ $q3 = 0 ] && [ $q4 = 0 ]; rv=$?
[ "$rv" = 0 ] || { echo "--wt-audit A3 ready-- q1=$q1 q2=$q2 q3=$q3 q4=$q4"; tail -4 "$T/rdy-hf.out"; tail -4 "$T/rdy-main.out"; }
ok "v015-wt-audit A3（fac ready）：独立 hotfix 工作树（SKILL.md 0.14.1、主检出 0.15.0）认出是补丁版，不拿完整测试硬闸拦（走到“还差外人审”）；主检出 0.15.0 照旧按大版本拦 $rv" $rv

# 31. v015b2-garden-gates：.factory/evidence.sh 退出 0、输出非空摘要、不带路径/地址（负向核对：登记里放了私密路径和 IP，摘要里一个都不能出现；空数据也退 0）
EV="$T/ev"; mkdir -p "$EV/scripts" "$EV/.factory" "$EV/references/plan" "$EV/_tmp/factory/j1/out-enga" "$EV/_tmp/factory/j2" "$EV/_tmp/factory/running" "$EV/_tmp/factory/queue/q9" "$HOME/.config/factory/leases" "$T/ev-empty/scripts" "$T/ev-empty/.factory"
cp "$H/.factory/evidence.sh" "$EV/.factory/"; cp "$H/.factory/evidence.sh" "$T/ev-empty/.factory/"; printf 'x\n' > "$EV/SKILL.md"; printf '# 开工\n' > "$EV/references/plan/p.md"
NOWIS="$(date -u +%FT%TZ)"; OLDIS="$(python3 -c 'import datetime; print((datetime.datetime.utcnow() - datetime.timedelta(days=10)).strftime("%Y-%m-%dT%H:%M:%SZ"))')"
printf '# 活\n角色：作者\n' > "$EV/_tmp/factory/j1/brief.md"; printf '# 活\n角色：验收\n' > "$EV/_tmp/factory/j2/brief.md"
printf '124\n' > "$EV/_tmp/factory/j1/out-enga/rc"; printf 'x\n' > "$EV/_tmp/factory/queue/q9/brief.md"
printf '%s\tj2\t验收\t%s\t%s\t%s\tt\n' "$$" "$T/r/_tmp/wt-x" "$T/o" "$(date +%s)" > "$EV/_tmp/factory/running/j2-1"
{ printf '{"t":"%s","job":"a","engine":"enga","role":"作者","rc":124,"ph":"end","fail_kind":"timeout"}\n' "$NOWIS"
  printf '{"t":"%s","job":"b","engine":"enga","role":"作者","rc":75,"ph":"end","fail_kind":"env"}\n' "$NOWIS"
  printf '{"t":"%s","job":"c","engine":"engb","role":"作者","rc":0,"ph":"end"}\n' "$NOWIS"
  printf '{"t":"%s","job":"old","engine":"enga","role":"作者","rc":255,"ph":"end"}\n' "$OLDIS"
  printf '不是 json 的一行\n'; } > "$EV/_tmp/factory/cost.jsonl"
printf '{"held":"远程拉不回","project":"ev","job":"j2","engine":"enga","pid":%s,"held_ts":%s,"place":"pl-x","conn":"10.1.2.3","wt":"/私密/路径/不该出现"}\n' "$$" "$(( $(date +%s) - 3600 ))" > "$HOME/.config/factory/leases/l1"
( cd / && FAC_PROJECT_ROOT="$EV" TMPDIR="$T" bash "$EV/.factory/evidence.sh" > "$T/ev.out" 2>&1 ); a=$?
t0=$(date +%s); ( cd / && FAC_PROJECT_ROOT="$T/ev-empty" bash "$EV/.factory/evidence.sh" > "$T/ev0.out" 2>&1 ); b=$?; t1=$(date +%s)
eo="$(cat "$T/ev.out")"
[ "$a" = 0 ] && [ -s "$T/ev.out" ] && has "$eo" 'rc=124 1 件' && has "$eo" 'rc=75 1 件' && has "$eo" 'rc=0 1 件' && ! has "$eo" 'rc=255' \
  && has "$eo" '保留着的占用：本项目 1 条（登记的主人还活着的 1 条）' && has "$eo" 'j1（作者）收工 rc=124' \
  && has "$eo" 'j2（验收）在跑' && has "$eo" '排队 1 件' && ! has "$eo" 'rc=255 1 件' && ! has "$eo" '10.1.2.3' && ! has "$eo" '/私密/' && ! has "$eo" "$T" && ! has "$eo" "$HOME" \
  && [ "$b" = 0 ] && has "$(cat "$T/ev0.out")" '无数据' && [ $((t1 - t0)) -lt 5 ]; c=$?
rm -rf "$HOME/.config/factory/leases" "$EV" "$T/ev-empty"
[ "$c" = 0 ] || { echo "--evidence a=$a b=$b--"; cat "$T/ev.out" "$T/ev0.out"; }
ok "v015b2-garden-gates：.factory/evidence.sh 退 0、摘要有近 3 天 rc 分布/主桶字节/保留占用/最近活与排队数，10 天前的行不计，登记里的 IP、私密路径、临时目录都不出现；空数据退 0 写“无数据”，5 秒内" "$c"

# 32. scripts/orphans.py 缺参数、目录不存在都退 2 打中文用法、不抛 traceback；-h/--help 退 0；真仓照旧 0 孤儿
python3 "$H/scripts/orphans.py" > "$T/or0.out" 2>&1; a=$?
python3 "$H/scripts/orphans.py" "$T/no-such-dir" > "$T/or1.out" 2>&1; b=$?
python3 "$H/scripts/orphans.py" -h > "$T/or2.out" 2>&1; c=$?
python3 "$H/scripts/orphans.py" --help > "$T/or3.out" 2>&1; d=$?
python3 "$H/scripts/orphans.py" "$H" > "$T/or4.out" 2>&1; e=$?
[ "$a" = 2 ] && has "$(cat "$T/or0.out")" '缺仓库根目录' && has "$(cat "$T/or0.out")" '用法：python3 scripts/orphans.py' && ! has "$(cat "$T/or0.out")" 'Traceback' \
  && [ "$b" = 2 ] && has "$(cat "$T/or1.out")" '目录不存在' && ! has "$(cat "$T/or1.out")" 'Traceback' \
  && [ "$c" = 0 ] && [ "$d" = 0 ] && has "$(cat "$T/or3.out")" '用法：python3 scripts/orphans.py <仓库根目录>' && [ "$e" = 0 ] && [ -z "$(tr -d '\r\n' < "$T/or4.out")" ]; r=$?
[ "$r" = 0 ] || { echo "--orphans a=$a b=$b c=$c d=$d e=$e--"; head -3 "$T/or0.out" "$T/or1.out"; }
ok "v015b2-garden-gates：scripts/orphans.py 缺参数、目录不存在退 2 并打中文用法（无 traceback），-h/--help 退 0，本仓照旧 0 孤儿" "$r"

# 33. v015b2-garden-gates：.factory/brief-check.sh 新92/新78/新68 必拦、合法写法必放、新26 只提醒不拦。
#     在临时项目里跑（拷 brief-check.sh 和分片表），不依赖真仓主桶余量。负向核对：每条“必拦”拿掉对应那段校验就红（见 A3 撤修核对）
BC="$T/bc"; BCR="$BC/big"; BCS="$BC/small"
for p in "$BCR" "$BCS"; do mkdir -p "$p/.factory" "$p/scripts/selfcheck" "$p/references" "$p/assets/templates"
  cp "$H/.factory/brief-check.sh" "$p/.factory/"; cp "$H/scripts/selfcheck/common.sh" "$p/scripts/selfcheck/"
  for f in orphans.py boundary.py repo-check.py portability.py; do : > "$p/scripts/$f"; done; : > "$p/scripts/selfcheck/partition.py"; : > "$p/scripts/fac"; : > "$p/CHANGELOG.md"; done
printf 'x\n' > "$BCS/SKILL.md"; printf 'x\n' > "$BCS/references/a.md"
printf 'x\n' > "$BCR/SKILL.md"; python3 -c 'import sys; open(sys.argv[1], "w").write("字" * 12530)' "$BCR/references/big.md"   # 37590 B：主桶余 410 B
bc_brief() { printf '角色：作者\n工作树：_tmp/wt-x\n地盘：%s\n预估：10 分 20 行\n需要：无界面\n时限：%s 分钟\n\n# 任务\n\n%s\n\n## 判据\n- A1 [测试] %s → 退出 0\n' "$1" "$2" "$4" "$3" > "$BC/$5.md"; }
bc_run() { FAC_PROJECT_ROOT="$1" bash "$1/.factory/brief-check.sh" "$BC/$2.md" x 作者 > "$T/bc_$2.out" 2> "$T/bc_$2.err"; echo $?; }
bc_bad=0
P="python3 scripts/portability.py"
bc_brief "scripts/fac" 55 "bash -c '$P a.sh b.sh'" "" p1; x="$(bc_run "$BCS" p1)"; { [ "$x" = 2 ] && has "$(cat "$T/bc_p1.out")" 'portability.py 的参数不对' && has "$(cat "$T/bc_p1.out")" 'python3 scripts/portability.py . --only <相对路径>'; } || bc_bad=1
bc_brief "scripts/fac" 55 "$P scripts/fac --only scripts/fac" "" p2; x="$(bc_run "$BCS" p2)"; { [ "$x" = 2 ] && has "$(cat "$T/bc_p2.out")" '把文件当成了仓库根目录'; } || bc_bad=1
bc_brief "scripts/fac" 55 "$P . --only a.sh && $P . --only scripts/fac" "" p3; x="$(bc_run "$BCS" p3)"; { [ "$x" = 0 ] && [ ! -s "$T/bc_p3.out" ]; } || bc_bad=1
bc_brief "scripts/fac" 55 "$P . 2>&1 | tail -3" "" p4; x="$(bc_run "$BCS" p4)"; { [ "$x" = 0 ] && [ ! -s "$T/bc_p4.out" ]; } || bc_bad=1
for kk in 5 6 7; do case "$kk" in 5) sc=orphans;; 6) sc=boundary;; 7) sc=repo-check;; esac   # 别拿 n 当临时变量（那是自检的计数器）
  bc_brief "scripts/fac" 55 "python3 scripts/$sc.py && echo ok" "" "p$kk"; x="$(bc_run "$BCS" "p$kk")"; { [ "$x" = 2 ] && has "$(cat "$T/bc_p$kk.out")" "scripts/$sc.py 缺仓库根目录" && has "$(cat "$T/bc_p$kk.out")" "python3 scripts/$sc.py ."; } || bc_bad=1; done
bc_brief "scripts/fac" 55 "python3 scripts/orphans.py . && python3 scripts/boundary.py . && python3 scripts/repo-check.py ." "" p8; x="$(bc_run "$BCS" p8)"; { [ "$x" = 0 ] && [ ! -s "$T/bc_p8.out" ]; } || bc_bad=1
bc_brief "scripts/selfcheck/cli_health.sh" 55 "python3 scripts/selfcheck/partition.py --check" "" p9; x="$(bc_run "$BCS" p9)"; { [ "$x" = 2 ] && has "$(cat "$T/bc_p9.out")" '裸调 scripts/selfcheck/partition.py' && has "$(cat "$T/bc_p9.out")" 'sc_shards'; } || bc_bad=1
bc_brief "scripts/selfcheck/cli_health.sh" 55 "bash -c '. scripts/selfcheck/common.sh >/dev/null 2>&1; sc_shards' | python3 scripts/selfcheck/partition.py --dir scripts/selfcheck --check" "" p10; x="$(bc_run "$BCS" p10)"; { [ "$x" = 0 ] && [ ! -s "$T/bc_p10.out" ]; } || bc_bad=1
bc_brief "scripts/selfcheck/cli_health.sh" 55 "python3 scripts/selfcheck/partition.py --help" "" p11; x="$(bc_run "$BCS" p11)"; { [ "$x" = 0 ] && [ ! -s "$T/bc_p11.out" ]; } || bc_bad=1
bc_brief "scripts/selfcheck/cli_health.sh" 3 "./fac selfcheck --only start" "" t1; x="$(bc_run "$BCS" t1)"; { [ "$x" = 2 ] && has "$(cat "$T/bc_t1.out")" '时限 3 分钟不够跑判据点名的自检节' && has "$(cat "$T/bc_t1.out")" '366 秒'; } || bc_bad=1
bc_brief "scripts/selfcheck/cli_health.sh" 45 "./fac selfcheck --only start" "" t2; x="$(bc_run "$BCS" t2)"; { [ "$x" = 0 ] && [ ! -s "$T/bc_t2.out" ]; } || bc_bad=1
bc_brief "scripts/selfcheck/cli_health.sh" 55 "./fac selfcheck --only cli_health" "" t3; x="$(bc_run "$BCS" t3)"; { [ "$x" = 0 ] && [ ! -s "$T/bc_t3.out" ]; } || bc_bad=1
bc_brief "scripts/selfcheck/cli_health.sh" "" "./fac selfcheck --only start" "" t4; x="$(bc_run "$BCS" t4)"; { [ "$x" = 0 ] && [ ! -s "$T/bc_t4.out" ]; } || bc_bad=1
bc_brief "CHANGELOG.md README.md" 55 "echo ok" "发版说明写上 \`scripts/nope-ghost.py\` 修了什么，\`scripts/orphans.py\` 也提到。" c1; x="$(bc_run "$BCS" c1)"; { [ "$x" = 2 ] && has "$(cat "$T/bc_c1.out")" '发版活正文' && has "$(cat "$T/bc_c1.out")" 'scripts/nope-ghost.py' && ! has "$(cat "$T/bc_c1.out")" 'scripts/orphans.py'; } || bc_bad=1
bc_brief "CHANGELOG.md" 55 "echo ok" "\`scripts/orphans.py\` 改了用法。" c2; x="$(bc_run "$BCS" c2)"; { [ "$x" = 0 ] && [ ! -s "$T/bc_c2.out" ]; } || bc_bad=1
bc_brief "CHANGELOG.md scripts/new.py" 55 "echo ok" "\`scripts/new.py\` 是本轮新建。" c3; x="$(bc_run "$BCS" c3)"; { [ "$x" = 0 ] && [ ! -s "$T/bc_c3.out" ]; } || bc_bad=1
bc_brief "scripts/fac" 55 "echo ok" "说明里写 \`scripts/nope-ghost.py\`。" c4; x="$(bc_run "$BCS" c4)"; { [ "$x" = 0 ] && [ ! -s "$T/bc_c4.out" ]; } || bc_bad=1
bc_brief "references/a.md" 30 "./fac selfcheck --only gates_hard" "" w1; x="$(bc_run "$BCR" w1)"; { [ "$x" = 0 ] && [ ! -s "$T/bc_w1.out" ] && has "$(cat "$T/bc_w1.err")" 'brief-check 提醒：主桶文字' && has "$(cat "$T/bc_w1.err")" '只剩 408 B'; } || bc_bad=1
bc_brief "references/a.md" 30 "./fac selfcheck --only gates_hard" "" w2; x="$(bc_run "$BCS" w2)"; { [ "$x" = 0 ] && [ ! -s "$T/bc_w2.err" ]; } || bc_bad=1
[ "$bc_bad" = 0 ] || { echo "--brief-check 新闸哪条红了--"; for f in "$T"/bc_*.out; do [ -s "$f" ] && { echo "# $f"; python3 -c "import sys; print(open(sys.argv[1],encoding='utf-8',errors='replace').read()[:200])" "$f"; }; done; echo "# w1.err"; cat "$T/bc_w1.err"; }
ok "v015b2-garden-gates：brief-check 新92 必拦 portability.py a.sh b.sh / 文件当根 / 裸 orphans·boundary·repo-check / 裸 partition.py，必放 . --only 与管道喂表；新78 必拦过紧时限、45 分钟和不写时限放行；新68 必拦发版活 CHANGELOG 幽灵路径、既有路径和地盘内新建放行；新26 主桶余 408 B 只往 stderr 提醒不拦，余量够时不提醒" "$bc_bad"

# 33b. v015b2-garden-hardening：brief-check 新96/新27/新92 只提醒不拦——共享目录消费方、慢自检节、拆活行数旧上限
bc2_bad=0
BCL="$BC/limit450"; mkdir -p "$BCL/.factory" "$BCL/scripts/selfcheck"
cp "$H/.factory/brief-check.sh" "$BCL/.factory/"; cp "$H/scripts/selfcheck/common.sh" "$BCL/scripts/selfcheck/"
printf 'DEFAULT_SPLIT_MAX_LINES = 450\n' > "$BCL/scripts/flow.py"
BCN="$BC/nocommon"; mkdir -p "$BCN/.factory"; cp "$H/.factory/brief-check.sh" "$BCN/.factory/"
bc_brief "scripts/pump.py" 55 "echo ok" "改造共享队列写入。" n1; x="$(bc_run "$BCS" n1)"; { [ "$x" = 0 ] && [ ! -s "$T/bc_n1.out" ] && has "$(cat "$T/bc_n1.err")" '写共享目录的核心脚本 scripts/pump.py' && has "$(cat "$T/bc_n1.err")" '谁还扫/消费方/读取方'; } || bc2_bad=1
bc_brief "scripts/pump.py" 55 "echo ok" "改造共享队列写入，先列谁还扫和消费方。" n2; x="$(bc_run "$BCS" n2)"; { [ "$x" = 0 ] && [ ! -s "$T/bc_n2.out" ] && [ ! -s "$T/bc_n2.err" ]; } || bc2_bad=1
bc_brief "scripts/report.py" 55 "echo ok" "新增 cooldown/freea.solo-trial 旁支文件。" n3; x="$(bc_run "$BCS" n3)"; { [ "$x" = 0 ] && [ ! -s "$T/bc_n3.out" ] && has "$(cat "$T/bc_n3.err")" '非标准旁支文件 cooldown/freea.solo-trial' && has "$(cat "$T/bc_n3.err")" '扫描方'; } || bc2_bad=1
bc_brief "scripts/report.py" 55 "echo ok" "新增 cooldown/freea.solo-trial 旁支文件，扫描方要排除。" n4; x="$(bc_run "$BCS" n4)"; { [ "$x" = 0 ] && [ ! -s "$T/bc_n4.out" ] && [ ! -s "$T/bc_n4.err" ]; } || bc2_bad=1
read -r slow_sec slow_est <<< "$(sc_slow_shard)"
bc_brief "scripts/fac" 55 "./fac selfcheck --only ${slow_sec}" "普通改动。" n5; x="$(bc_run "$BCS" n5)"; { [ "$x" = 0 ] && [ ! -s "$T/bc_n5.out" ] && has "$(cat "$T/bc_n5.err")" "自检节 ${slow_sec} 分片表估时 ${slow_est} 秒（>=240）" && has "$(cat "$T/bc_n5.err")" '整节只跑 1 遍'; } || bc2_bad=1
bc_brief "scripts/fac" 55 "echo ok" "拆活硬闸仍按 ≤800 行写。" n6; x="$(bc_run "$BCS" n6)"; { [ "$x" = 0 ] && [ ! -s "$T/bc_n6.out" ] && has "$(cat "$T/bc_n6.err")" '拆活硬闸上限写成 800 行' && has "$(cat "$T/bc_n6.err")" 'DEFAULT_SPLIT_MAX_LINES 是 600'; } || bc2_bad=1
bc_brief "scripts/fac" 55 "echo ok" "拆活硬闸按 ≤600 行写。" n7; x="$(bc_run "$BCS" n7)"; { [ "$x" = 0 ] && [ ! -s "$T/bc_n7.out" ] && [ ! -s "$T/bc_n7.err" ]; } || bc2_bad=1
bc_brief "scripts/fac" 55 "echo ok" "拆活硬闸按 ≤600 行写。" n8; x="$(bc_run "$BCL" n8)"; { [ "$x" = 0 ] && [ ! -s "$T/bc_n8.out" ] && has "$(cat "$T/bc_n8.err")" '拆活硬闸上限写成 600 行' && has "$(cat "$T/bc_n8.err")" 'DEFAULT_SPLIT_MAX_LINES 是 450'; } || bc2_bad=1
bc_brief "scripts/fac" 55 "echo ok" "拆活硬闸按 ≤450 行写。" n9; x="$(bc_run "$BCL" n9)"; { [ "$x" = 0 ] && [ ! -s "$T/bc_n9.out" ] && [ ! -s "$T/bc_n9.err" ]; } || bc2_bad=1
bc_brief "scripts/fac" 55 "echo ok" "普通改动。" n10; x="$(bc_run "$BCN" n10)"; { [ "$x" = 0 ] && [ ! -s "$T/bc_n10.out" ] && ! has "$(cat "$T/bc_n10.err")" 'NameError' && ! has "$(cat "$T/bc_n10.err")" 'Traceback'; } || bc2_bad=1
[ "$bc2_bad" = 0 ] || { echo "--brief-check 新96/新27/新92 哪条红了--"; for f in "$T"/bc_n*.out "$T"/bc_n*.err; do [ -s "$f" ] && { echo "# $f"; cut -c1-220 "$f"; }; done; }
ok "v015b2-garden-hardening：brief-check 新96 地盘触及 scripts/pump.py 未写消费方、新增 cooldown/*.solo-trial 未写扫描方都只往 stderr 提醒不拦，写清谁还扫/扫描方/排除后不提醒；新27 判据点名估时 ≥240 秒的慢节（按 common.sh 动态取 ${slow_sec} ${slow_est} 秒）提醒先单跑新用例且整节只跑 1 遍；新92 拆活硬闸误写 ≤800 行提醒真实 DEFAULT_SPLIT_MAX_LINES=600，写 600 不提醒；flow.py 写成 450 的夹具里写 600 提醒真实常量 450、写 450 不提醒；无 common.sh 且任务书带时限退 0 不抛 NameError/Traceback" "$bc2_bad"
rm -rf "$BC"

# 34. v015b2-garden-gates：fac ci . 不再拼 _tmp/.，报“主检出不支持”并提示 fac ci check 退 2；fac repo 多余目录参数退 2 并指路，--help/--json 等选项照旧透传
bash "$F" ci . > "$T/cidot.out" 2>&1; a=$?
bash "$F" ci ./ > "$T/cidot2.out" 2>&1; a2=$?
bash "$F" ci nosuchwt > "$T/ciunk.out" 2>&1; a3=$?
bash "$F" repo /tmp/bogus > "$T/repobad.out" 2>&1; b=$?
bash "$F" repo --json /tmp/bogus > "$T/repobad2.out" 2>&1; b2=$?
bash "$F" repo --help > "$T/repohelp.out" 2>&1; c=$?
bash "$F" repo > "$T/repook.out" 2>&1; d=$?
[ "$a" = 2 ] && has "$(cat "$T/cidot.out")" '主检出不支持 `fac ci <工作树>`' && has "$(cat "$T/cidot.out")" '本地预检请用 `fac ci check`' && ! has "$(cat "$T/cidot.out")" '_tmp/.' \
  && [ "$a2" = 2 ] && has "$(cat "$T/cidot2.out")" 'fac ci check' && ! has "$(cat "$T/cidot2.out")" '_tmp/.' \
  && [ "$a3" = 2 ] && has "$(cat "$T/ciunk.out")" '未知的 ci 子命令或不存在的工作树' && ! has "$(cat "$T/ciunk.out")" '主检出不支持' \
  && [ "$b" = 2 ] && has "$(cat "$T/repobad.out")" 'fac repo 固定体检当前仓库，不收目录参数：/tmp/bogus' && has "$(cat "$T/repobad.out")" "$H/scripts/repo-check.py <目录>" && ! has "$(cat "$T/repobad.out")" 'python3 scripts/repo-check.py' \
  && [ "$b2" = 2 ] && has "$(cat "$T/repobad2.out")" '不收目录参数：/tmp/bogus' \
  && [ "$c" = 0 ] && has "$(cat "$T/repohelp.out")" '用法：repo-check.py' \
  && ! has "$(cat "$T/repook.out")" '不收目录参数' && has "$(cat "$T/repook.out")" '体检'; r=$?
[ "$r" = 0 ] || { echo "--fac ci/repo a=$a a2=$a2 a3=$a3 b=$b b2=$b2 c=$c d=$d--"; cut -c1-200 "$T/cidot.out" "$T/repobad.out"; tail -2 "$T/repook.out"; }
ok "v015b2-garden-gates：fac ci . / ./ 报“主检出不支持”并提示 fac ci check、输出里没有 _tmp/.，别的工作树照旧报未知；fac repo 多余目录参数（含夹在选项后的）退 2 并指路 repo-check.py，--help 等选项透传，不带多余参数照旧体检当前仓（退出码照旧由体检结果定）" "$r"
# v0.16 发版前体验 T04：fac repo 报错里的路径给绝对路径（外部业务仓可直接复制运行）；fac agents 一家工人都没有时点明「0 家，不足两家」并给绝对路径的 engines/README.md，
#     不再只说「至少装两个」；只有一家时照旧报「本机候选不足两家」（plan.sh 的工人检测认「不足两家」这个词）
FAC_ENGINES=nosuchengine bash "$F" agents > "$T/agents0.out" 2>&1; e0=$?
FAC_ENGINES=enga bash "$F" agents > "$T/agents1.out" 2>&1; e1=$?
[ "$e0" = 0 ] && has "$(cat "$T/agents0.out")" '当前未发现可用工人（0 家，不足两家）' && has "$(cat "$T/agents0.out")" "见 $H/scripts/engines/README.md" \
  && ! has "$(cat "$T/agents0.out")" '本机候选不足两家' && ! has "$(cat "$T/agents0.out")" '照 scripts/engines/README.md' \
  && [ "$e1" = 0 ] && has "$(cat "$T/agents1.out")" '本机候选不足两家' && ! has "$(cat "$T/agents1.out")" '0 家'; r2=$?
[ "$r2" = 0 ] || { echo "--fac agents 0/1 家 e0=$e0 e1=$e1--"; grep -n '不足两家\|README' "$T/agents0.out" "$T/agents1.out" | cut -c1-240; }
ok "fac repo 指路给绝对路径的 repo-check.py；fac agents 0 家时报「当前未发现可用工人（0 家，不足两家）」并指绝对路径 engines/README.md，1 家照旧「本机候选不足两家」" "$r2"

# 35. v015b2-garden-gates：fac swept 列挂账清单——写着“待园丁 PR”没有提交号/PR 号、最近 ≥3 次巡园段落都点名的类；默认只提醒退 0 照记巡园时间，
#     FAC_SWEPT_STRICT=1 退 1 不记；有 PR 号的不列（负向核对：把挂账条目补上 PR 号就不再列）
mkdir -p _tmp/factory/holds "$T/wsave" 2>/dev/null; [ -f .factory/weeds.md ] && cp .factory/weeds.md "$T/wsave/weeds.md"
{ printf '# 园子台账\n\n| 类 | 出现 | 拦法 | 状态 |\n|---|---|---|---|\n| 新77 老是回来 | 一些 | 无 | 待园丁 PR |\n| 新88 已有 PR | 一些 | 无 | 并入园丁 PR #204 |\n'
  for i in 1 2 3 4; do printf '\n## 第 %s 次巡园 2026-12-2%s（garden-sweep-x）\n\n- **`新77`/`新88`**：本轮又见到，仍在挂账。\n' "$i" "$i"; done; } > .factory/weeds.md
SLN="garden-sweep-0101-0000"; mkdir -p "_tmp/factory/$SLN"; printf '巡园产出\n' > "_tmp/factory/$SLN/weeds-new.md"; touch_rel -600 "_tmp/factory/$SLN/weeds-new.md"   # 巡园产出比台账旧：算读过了，才走到挂账清单
date +%s > _tmp/factory/last-sweep; date +%s > _tmp/factory/last-said; cp _tmp/factory/last-sweep "$T/sw.before"
FAC_SWEPT_STRICT=1 FAKE_MAIN=success TMPDIR="$T" bash "$F" swept > "$T/swstrict.out" 2>&1; a=$?
cmp -s _tmp/factory/last-sweep "$T/sw.before"; a2=$?
echo 1 > _tmp/factory/last-sweep   # 上一轮没记上（拨回很久以前）：默认只提醒，这一轮要照记巡园时间
FAKE_MAIN=success TMPDIR="$T" bash "$F" swept > "$T/swnorm.out" 2>&1; b=$?
so="$(cat "$T/swnorm.out")"; [ "$(cat _tmp/factory/last-sweep)" -gt 1 ]; b2=$?   # 这一轮真记上了新的巡园时间
[ "$a" = 1 ] && has "$(cat "$T/swstrict.out")" '【挂账提醒】' && has "$(cat "$T/swstrict.out")" '新77' && ! has "$(cat "$T/swstrict.out")" '新88' && [ "$a2" = 0 ] \
  && [ "$b" = 0 ] && has "$so" '【挂账提醒】台账里 1 类' && has "$so" '新77（点名 4 次）' && ! has "$so" '新88' && has "$so" '已记巡园时间' && [ "$b2" = 0 ]; r=$?
[ "$r" = 0 ] || { echo "--swept a=$a a2=$a2 b=$b b2=$b2--"; cat "$T/swstrict.out" "$T/swnorm.out" | cut -c1-200; }
ok "v015b2-garden-gates：fac swept 把“待园丁 PR”没提交号/PR 号、最近 ≥3 次巡园都点名的类列成挂账清单：默认只提醒退 0 并照记巡园时间，FAC_SWEPT_STRICT=1 退 1 不记；带 PR 号的类不列" "$r"
if [ -f "$T/wsave/weeds.md" ]; then cp "$T/wsave/weeds.md" .factory/weeds.md; else rm -f .factory/weeds.md; fi
rm -rf "_tmp/factory/$SLN" "$T/wsave"

# 36. v015b2-garden-gates：fac health 作者:审验在跑不足 2:1 时提醒一行（退出码不变，--json 不多字段）；配比够或没在跑时不提醒
mkdir -p _tmp/factory/running; mv _tmp/factory/running "$T/runsave" 2>/dev/null; mkdir -p _tmp/factory/running
mkrun() { printf '%s\t%s\t%s\t%s\t%s\t%s\tt\n' "$$" "$1" "$2" "$T/r/_tmp/wt-x" "$T/o" "$(date +%s)" > "_tmp/factory/running/$1-1"; }
mkrun hra1 作者; mkrun hrv1 验收; mkrun hrv2 审查   # 第二个数把审查也算进去：1 作者 : 审验 2（验收 1 + 审查 1）
FAKE_MAIN=success TMPDIR="$T" bash "$F" health --full > "$T/hratio.out" 2>&1; a=$?
FAKE_MAIN=success TMPDIR="$T" bash "$F" health --json > "$T/hratio.json" 2>&1; b=$?
rm -f _tmp/factory/running/*; mkrun hrb1 作者; mkrun hrb2 作者; mkrun hrb3 验收
FAKE_MAIN=success TMPDIR="$T" bash "$F" health --full > "$T/hratio2.out" 2>&1; c=$?
rm -f _tmp/factory/running/*; rmdir _tmp/factory/running; [ -d "$T/runsave" ] && mv "$T/runsave" _tmp/factory/running
python3 -c 'import json,sys; json.load(open(sys.argv[1]))' "$T/hratio.json" 2>/dev/null; pj=$?
[ "$a" = "$c" ] && has "$(cat "$T/hratio.out")" '作者:审验在跑 1:2，不足 2:1（审验 = 审查 + 验收）' && has "$(cat "$T/hratio.out")" '本仓：在跑 3 件' && [ "$b" = "$a" ] && [ "$pj" = 0 ] && ! has "$(cat "$T/hratio.json")" '不足 2:1' \
  && has "$(cat "$T/hratio2.out")" '本仓：在跑 3 件' && ! has "$(cat "$T/hratio2.out")" '不足 2:1'; r=$?
[ "$r" = 0 ] || { echo "--health 配比 a=$a b=$b pj=$pj c=$c--"; grep -n '作者:审验\|在跑' "$T/hratio.out" | head -5; tail -3 "$T/hratio.out"; }
ok "v015b2-garden-gates：fac health 在跑 作者 1 : 审验 2（验收 1 + 审查 1）时提醒“作者:审验在跑 1:2，不足 2:1”（审验 = 审查 + 验收，数字对得上），提醒前后退出码相同、--json 仍是合法 JSON 且不带这行；作者 2 : 验收 1 不提醒" "$r"

# 37. v015b2-garden-gates 返工：fac swept 照真实 .factory/weeds.md 的表格读——表格行只看状态列（最后一列），「出现记录」列里一串历史提交哈希不算已修的凭据；列表行只看状态那一句。
#     状态栏写“待园丁 PR”、最近 ≥3 次巡园都点名的类列进挂账；状态栏带 PR #208 / 提交号、列表行状态后带 PR 号、点名不够 3 次的都不列
#     （负向核对见 A3 撤修：退回扫整行的哈希，新91/新92/新97 全被「出现记录」里的历史提交抵掉，这条就红）
mkdir -p _tmp/factory/holds "$T/wsave2" 2>/dev/null; [ -f .factory/weeds.md ] && cp .factory/weeds.md "$T/wsave2/weeds.md"
{ printf '# 园子台账\n\n## 代码里的草\n\n| 类 | 出现记录 | 当前拦法 | 状态 |\n|---|---|---|---|\n'
  printf '| 新91 自检自己不稳：用例互相打、看机器忙闲、靠固定等待 | (b) 471f2d2（验收单拎 12 次挂 3 次）6438d75 2f4cb16 6a8fac9 ec09451 d502a96 9188717 b5e6981 | 逐条修 | 待园丁 PR，12 次 |\n'
  printf '| 新92 探测结果不对：机器空着判成放不下，或者反过来 | (m) 2c5beb6（宿主机收走的 CPU 算成空闲）<br>(b) 192bc25 994af27 e0ec2e9 89ddf1d 969d7ae cfd1b59 e8b4a1c | 各处各修 | 待园丁 PR，11 条 |\n'
  printf '| 新93 状态栏带 PR 号 | (b) 192bc25 cb04c46 f231b03 858e058 c87d6ef | 已开 PR | 待园丁 PR，PR #208 |\n'
  printf '| 新94 状态栏带提交号 | (b) 407db9b 8307969 afe7988 | 已推 | 待园丁 PR，已推提交 a1b2c3d |\n'
  printf '| 新95 只点名两次 | (b) 192bc25 cb04c46 | 无 | 待园丁 PR |\n'
  printf -- '\n- **`新97` 替身不像真的**（192bc25 cb04c46 f231b03 那几次）：待园丁 PR，8 次；另见 407db9b 那次的复盘\n'
  printf -- '- **`新98` 提交说明是整份工人报告**（159938b、360ee58）：待园丁 PR，已合 PR #210\n'
  for i in 1 2 3 4; do printf '\n## 第 %s 次巡园 2026-12-2%s（garden-sweep-x）\n\n- **`新91`/`新92`/`新93`/`新94`/`新97`/`新98`**：本轮又见到，仍在挂账。\n' "$i" "$i"
    [ "$i" -le 2 ] && printf -- '- **`新95`**：本轮又见到，仍在挂账。\n'; done; } > .factory/weeds.md
SLN2="garden-sweep-0101-0000"; mkdir -p "_tmp/factory/$SLN2"; printf '巡园产出\n' > "_tmp/factory/$SLN2/weeds-new.md"; touch_rel -600 "_tmp/factory/$SLN2/weeds-new.md"   # 巡园产出比台账旧：算读过了，才走到挂账清单
date +%s > _tmp/factory/last-sweep; date +%s > _tmp/factory/last-said
sw2() { FAC_SWEPT_STRICT=1 FAKE_MAIN=success TMPDIR="$T" bash "$F" swept > "$T/sw2.out" 2>&1; echo $?; }
a="$(sw2)"; cp "$T/sw2.out" "$T/sw2a.out"; so="$(cat "$T/sw2a.out")"
python3 - .factory/weeds.md <<'PYW'   # 状态栏补上 PR 号 / 提交号（三处都要换到，少一处就停）
import sys
p = sys.argv[1]; s = open(p, encoding="utf-8").read()
for old, new in (("| 待园丁 PR，12 次 |", "| 待园丁 PR，PR #208 已开 |"), ("| 待园丁 PR，11 条 |", "| 待园丁 PR，已推提交 e0ec2e9 |"), ("：待园丁 PR，8 次；", "：待园丁 PR，已合 PR #211；")):
    assert s.count(old) == 1, (old, s.count(old)); s = s.replace(old, new)
open(p, "w", encoding="utf-8").write(s)
PYW
b="$(sw2)"; so2="$(cat "$T/sw2.out")"
[ "$a" = 1 ] && has "$so" '【挂账提醒】台账里 3 类' && has "$so" '新91（点名 4 次）' && has "$so" '新92（点名 4 次）' && has "$so" '新97（点名 4 次）' \
  && ! has "$so" '新93' && ! has "$so" '新94' && ! has "$so" '新95' && ! has "$so" '新98' && [ "$b" = 0 ] && ! has "$so2" '挂账提醒' && has "$so2" '已记巡园时间'; r=$?
[ "$r" = 0 ] || { echo "--swept 表格列 a=$a b=$b--"; cut -c1-220 "$T/sw2a.out" "$T/sw2.out"; }
ok "v015b2-garden-gates 返工：fac swept 照真实台账表格读，表格行只看状态列，「出现记录」里一串历史提交哈希不再抵掉挂账：状态栏“待园丁 PR”、最近 4 次巡园都点名的新91/新92 和列表行的新97 列进挂账清单；状态栏带 PR #208（新93）、带提交号（新94）、点名不够 3 次（新95）、列表行状态后带 PR 号（新98）的不列；状态栏补上 PR 号 / 提交号后退 0 不再报" "$r"
if [ -f "$T/wsave2/weeds.md" ]; then cp "$T/wsave2/weeds.md" .factory/weeds.md; else rm -f .factory/weeds.md; fi
rm -rf "_tmp/factory/$SLN2" "$T/wsave2"

# 38. v015b2-garden-gates 返工：.factory/evidence.sh 保留占用里“最久的一条”取 held_ts 最早的那条（不是最新的）；idle（工人停干净、只剩远程目录）的登记不算“主人还活着”，
#     单列“只剩目录待收 idle N 条”；主人已死的也不算；别的项目的只进“本机全部项目”。负向核对见 A3 撤修：退回 max(oldest, ts)，“最久”就成了 1 分钟那条，这条就红
EV2="$T/ev2"; mkdir -p "$EV2/scripts" "$EV2/.factory" "$HOME/.config/factory/leases"; cp "$H/.factory/evidence.sh" "$EV2/.factory/"
NOW2="$(date +%s)"
printf '{"held":"拉不回","project":"ev2","job":"jo","pid":%s,"held_ts":%s}\n' "$$" "$((NOW2 - 86400))" > "$HOME/.config/factory/leases/l-old"
printf '{"held":"拉不回","project":"ev2","job":"jn","pid":%s,"held_ts":%s}\n' "$$" "$((NOW2 - 60))" > "$HOME/.config/factory/leases/l-new"
printf '{"held":"只剩目录","project":"ev2","job":"ji","pid":%s,"held_ts":%s,"idle":true}\n' "$$" "$((NOW2 - 600))" > "$HOME/.config/factory/leases/l-idle"   # pid 还活着也不算：idle 的主人早停了
printf '{"held":"没人管","project":"ev2","job":"jd","pid":2147483647,"held_ts":%s}\n' "$((NOW2 - 300))" > "$HOME/.config/factory/leases/l-dead"   # 这个进程号不存在：主人已死
printf '{"held":"别的项目","project":"other","job":"jx","pid":%s,"held_ts":%s}\n' "$$" "$((NOW2 - 30))" > "$HOME/.config/factory/leases/l-other"
( cd / && FAC_PROJECT_ROOT="$EV2" TMPDIR="$T" bash "$EV2/.factory/evidence.sh" > "$T/ev2.out" 2>&1 ); a=$?
[ "$a" = 0 ] && has "$(cat "$T/ev2.out")" '保留着的占用：本项目 4 条（登记的主人还活着的 2 条，只剩目录待收 idle 1 条）；本机全部项目 5 条，最久的一条保留了 24 小时'; r=$?
[ "$r" = 0 ] || { echo "--evidence 最久/idle a=$a--"; grep -n '保留着的占用' "$T/ev2.out" | cut -c1-200; }
ok "v015b2-garden-gates 返工：.factory/evidence.sh 保留占用里“最久的一条”取 held_ts 最早的（24 小时前那条，不是 1 分钟前的）；idle 的登记不算“主人还活着”、单列“只剩目录待收 idle 1 条”，主人已死的也不算，别的项目的只进“本机全部项目”" "$r"
rm -rf "$HOME/.config/factory/leases" "$EV2"

# 39. v015b2-garden-hardening：.factory/evidence.sh 分 track 本项目/全机最久 held_ts——本项目无 held 时，别的项目 5 小时前的那条也要进“本机全部项目”的最久；
#     本项目另有 1 小时前 held 时，全机最久仍是他项目 5 小时，同时单列本项目最久 60 分钟。负向核对见 A3 撤修：只在 project==本项目分支里更新 oldest_all，这条就红
EV3="$T/ev3"; mkdir -p "$EV3/scripts" "$EV3/.factory" "$HOME/.config/factory/leases"; cp "$H/.factory/evidence.sh" "$EV3/.factory/"
NOW3="$(date +%s)"
printf '{"held":"别的项目","project":"other","job":"xo","pid":%s,"held_ts":%s}\n' "$$" "$((NOW3 - 18000))" > "$HOME/.config/factory/leases/l-other-old"
( cd / && FAC_PROJECT_ROOT="$EV3" TMPDIR="$T" bash "$EV3/.factory/evidence.sh" > "$T/ev3a.out" 2>&1 ); a=$?
printf '{"held":"本项目","project":"ev3","job":"xp","pid":%s,"held_ts":%s}\n' "$$" "$((NOW3 - 3600))" > "$HOME/.config/factory/leases/l-proj-new"
( cd / && FAC_PROJECT_ROOT="$EV3" TMPDIR="$T" bash "$EV3/.factory/evidence.sh" > "$T/ev3b.out" 2>&1 ); b=$?
[ "$a" = 0 ] && has "$(cat "$T/ev3a.out")" '保留着的占用：本项目 0 条（登记的主人还活着的 0 条）；本机全部项目 1 条，最久的一条保留了 5 小时' \
  && [ "$b" = 0 ] && has "$(cat "$T/ev3b.out")" '保留着的占用：本项目 1 条（登记的主人还活着的 1 条）；本机全部项目 2 条，最久的一条保留了 5 小时（本项目最久 60 分钟）'; r=$?
[ "$r" = 0 ] || { echo "--evidence 跨项目最久 a=$a b=$b--"; grep -n '保留着的占用' "$T/ev3a.out" "$T/ev3b.out" | cut -c1-220; }
ok "v015b2-garden-hardening：.factory/evidence.sh 本项目无 held、他项目有 5 小时前 held 时，“本机全部项目”的最久照报 5 小时；本项目再有 1 小时前 held 时全机最久仍取他项目 5 小时，并单列本项目最久 60 分钟" "$r"
rm -rf "$HOME/.config/factory/leases" "$EV3"

# 40. v015b2-garden-hardening：scripts/report.py 在 quota_mod is None 的兜底路径也照 quota.cooldown_engines 同口径过滤——
#     freea.solo-trial / opencode.free-streak / 日志 / 隐藏文件 / 软链接都不是工人，真工人 freea 照常列出。
#     负向核对见 A3 撤修：去掉 .solo-trial/.free-streak 兜底过滤，got 多出两台幽灵工人，这条就红
RCD="$T/report-cooldown"; mkdir -p "$RCD/cooldown"
touch "$RCD/cooldown/freea" "$RCD/cooldown/freea.solo-trial" "$RCD/cooldown/opencode.free-streak" "$RCD/cooldown/recovered.log" "$RCD/cooldown/x.log" "$RCD/cooldown/.hidden" "$RCD/cooldown/y.tmp"
ln -s "$RCD/cooldown/freea" "$RCD/cooldown/linkeng"
FAC_HOME="$RCD" python3 - "$H" > "$T/reportcd.out" 2>&1 <<'PYR'
import os, sys
sys.path.insert(0, os.path.join(sys.argv[1], "scripts"))
import report
report.quota_mod = None   # 模拟老夹具没拷 quota.py 的兜底路径
got = report._cooldown_engines()
assert got == ["freea"], got
print("cooldown fallback: " + ",".join(got))
PYR
a=$?
[ "$a" = 0 ] && has "$(cat "$T/reportcd.out")" 'cooldown fallback: freea' && ! has "$(cat "$T/reportcd.out")" 'solo-trial' && ! has "$(cat "$T/reportcd.out")" 'free-streak' && ! has "$(cat "$T/reportcd.out")" 'linkeng'; r=$?
[ "$r" = 0 ] || { echo "--report cooldown fallback a=$a--"; cat "$T/reportcd.out"; }
ok "v015b2-garden-hardening：report.py quota_mod=None 兜底扫 cooldown/ 时 freea.solo-trial 与 opencode.free-streak 不被列为工人，日志/隐藏/.tmp/软链接也不算，真工人 freea 照常列出" "$r"
rm -rf "$RCD"

# 41. v015b3-plan-bucket：.factory/brief-check.sh plan 桶 < 500 B 预警正反 + 撤修必红
BCP="$T/bcp"; BCPB="$BCP/big"; BCPS="$BCP/small"; BCPX="$BCP/mut"
for p in "$BCPB" "$BCPS" "$BCPX"; do
  mkdir -p "$p/.factory" "$p/scripts/selfcheck" "$p/references/plan" "$p/assets/templates/plan"
  cp "$H/.factory/brief-check.sh" "$p/.factory/"; cp "$H/scripts/selfcheck/common.sh" "$p/scripts/selfcheck/"
  for f in orphans.py boundary.py repo-check.py portability.py; do : > "$p/scripts/$f"; done
  : > "$p/scripts/selfcheck/partition.py"; : > "$p/scripts/fac"; : > "$p/CHANGELOG.md"; python3 -c 'import sys; open(sys.argv[1], "w").write("x" * 37700)' "$p/SKILL.md"
done
python3 -c 'import sys; open(sys.argv[1], "w").write("字" * 5200)' "$BCPB/references/plan/big.md"
python3 -c 'import sys; open(sys.argv[1], "w").write("字" * 5200)' "$BCPX/references/plan/big.md"
printf 'x\n' > "$BCPS/references/plan/small.md"
# 撤掉 plan 预警分支做负向核对
python3 - "$BCPX/.factory/brief-check.sh" <<'PY'
import sys
p = sys.argv[1]
s = open(p).read()
i = s.find("    # 新26（plan 桶）")
j = s.find("    # 新92", i)
assert i >= 0 and j > i
s = s[:i] + s[j:]
open(p, "w").write(s)
PY
BC="$BCP"
bc_brief() { printf '角色：作者\n工作树：_tmp/wt-x\n地盘：%s\n预估：10 分 20 行\n需要：无界面\n时限：%s 分钟\n\n# 任务\n\n%s\n\n## 判据\n- A1 [测试] %s → 退出 0\n' "$1" "$2" "$4" "$3" > "$BC/$5.md"; }
bc_run() { FAC_PROJECT_ROOT="$1" bash "$1/.factory/brief-check.sh" "$BC/$2.md" x 作者 > "$T/bc_$2.out" 2> "$T/bc_$2.err"; echo $?; }
bcp_bad=0
bc_brief "references/plan/x.md" 30 "./fac selfcheck --only gates_hard" "" pp; x="$(bc_run "$BCPB" pp)"; { [ "$x" = 0 ] && [ ! -s "$T/bc_pp.out" ] && has "$(cat "$T/bc_pp.err")" 'brief-check 提醒：plan 桶文字' && ! has "$(cat "$T/bc_pp.err")" '主桶文字'; } || bcp_bad=1
bc_brief "references/plan/x.md" 30 "./fac selfcheck --only gates_hard" "" pn; x="$(bc_run "$BCPS" pn)"; { [ "$x" = 0 ] && ! has "$(cat "$T/bc_pn.err")" 'plan 桶文字'; } || bcp_bad=1
# 无尾斜杠 / 通配写法同样只碰 plan 桶，主桶 37700 B 不误报
bc_brief "references/plan assets/templates/plan*" 30 "./fac selfcheck --only gates_hard" "" pw; x="$(bc_run "$BCPB" pw)"; { [ "$x" = 0 ] && [ ! -s "$T/bc_pw.out" ] && has "$(cat "$T/bc_pw.err")" 'brief-check 提醒：plan 桶文字' && ! has "$(cat "$T/bc_pw.err")" '主桶文字'; } || bcp_bad=1
# 只碰 plan 桶且判据不含 gates_hard：不误拦主桶 38000 字节
bc_brief "references/plan/" 30 "./fac selfcheck --only text" "" pt; x="$(bc_run "$BCPB" pt)"; { [ "$x" = 0 ] && [ ! -s "$T/bc_pt.out" ] && ! has "$(cat "$T/bc_pt.err")" '主桶文字'; } || bcp_bad=1
# 触及 SKILL.md：照常要求 gates_hard 并触发主桶 < 500 B 提醒
bc_brief "SKILL.md" 30 "./fac selfcheck --only gates_hard" "" ps; x="$(bc_run "$BCPB" ps)"; { [ "$x" = 0 ] && [ ! -s "$T/bc_ps.out" ] && has "$(cat "$T/bc_ps.err")" 'brief-check 提醒：主桶文字' && has "$(cat "$T/bc_ps.err")" '只剩'; } || bcp_bad=1
bc_brief "SKILL.md" 30 "./fac selfcheck --only text" "" pblk; x="$(bc_run "$BCPB" pblk)"; { [ "$x" = 2 ] && has "$(cat "$T/bc_pblk.out")" '地盘触及主桶文字'; } || bcp_bad=1
# 撤修必红：去掉 plan 分支后，big 仓不再打 plan 提醒
printf '角色：作者\n工作树：_tmp/wt-x\n地盘：references/plan/x.md\n预估：10 分 20 行\n需要：无界面\n时限：30 分钟\n\n# 任务\n\n\n\n## 判据\n- A1 [测试] ./fac selfcheck --only gates_hard → 退出 0\n' > "$BC/mutcase.md"
x="$(FAC_PROJECT_ROOT="$BCPX" bash "$BCPX/.factory/brief-check.sh" "$BC/mutcase.md" x 作者 > "$T/bc_mut.out" 2> "$T/bc_mut.err"; echo $?)"
mut_has=0; has "$(cat "$T/bc_mut.err")" 'plan 桶文字' && mut_has=1
[ "$x" = 0 ] && [ "$mut_has" = 0 ] || bcp_bad=1
[ "$bcp_bad" = 0 ] || { echo "--brief-check plan 桶哪条红了--"; echo "# pp.err"; cat "$T/bc_pp.err"; echo "# pn.err"; cat "$T/bc_pn.err"; echo "# mut.err"; cat "$T/bc_mut.err"; }
ok "v015b3-plan-bucket：brief-check plan 桶余量 < 500 B 且地盘含 references/plan/ 时退出 0、stderr 含 plan 桶文字提醒且不误打主桶 38000 提醒；余量 >= 500 B 时不打 plan 提醒；撤掉 plan 分支后 big 仓不再打 plan 提醒（撤修必红）" "$bcp_bad"
rm -rf "$BCP"

# 42. v015b3-cg-onboarding：消除 CodeGraph 静默降级——Tier 1 缺 codegraph 时 start --status/start/health 正反向（离线）
CGP="$T/cgproj"; CGH="$T/cg-home"; CGB="$T/cgbin"; CGNCG="$T/cg-nocg"; CGHI="$T/cg-home-int"; CGHD="$T/cg-home-decl"
rm -rf "$CGP" "$T/cgproj.git" "$CGH" "$CGB" "$CGNCG" "$CGHI" "$CGHD"
mkdir -p "$CGB"
git init -q --bare "$T/cgproj.git"; git clone -q "$T/cgproj.git" "$CGP" 2>/dev/null
(
  cd "$CGP" || exit 1
  printf '_tmp/\n' > .gitignore
  for i in $(seq -w 1 60); do printf 'def f%s():\n    return %s\n' "$i" "$i" > "m$i.py"; done
  git add -A; git commit -qm init; git push -q origin HEAD:main; git fetch -q
) || true
mkdir -p "$CGNCG"; ifs42="$IFS"; IFS=:
for d42 in $PATH; do [ -d "$d42" ] || continue; for f42 in "$d42"/*; do [ -f "$f42" ] && [ -x "$f42" ] || continue; b42="${f42##*/}"; case "$b42" in codegraph|spannercg) continue;; esac; [ -e "$CGNCG/$b42" ] && continue; ln -s "$f42" "$CGNCG/$b42" 2>/dev/null || :; done; done
IFS="$ifs42"
printf '#!/bin/sh\necho "codegraph 1.2.3"\n' > "$CGB/codegraph"; chmod +x "$CGB/codegraph"
cg_assert() { python3 - "$1" "$2" <<'PYCG42'
import json, sys
d = json.load(open(sys.argv[1], encoding="utf-8"))
p = d.get("codegraph_prompt")
assert isinstance(p, dict), p
want = sys.argv[2] == "yes"
assert p.get("needed") is want, (want, p)
if want:
    assert p.get("tier") == 1 and p.get("installed") is False and p.get("declined") is False, p
    assert p.get("install_cmd") == "curl -fsSL https://raw.githubusercontent.com/colbymchenry/codegraph/main/install.sh | sh", p
    assert p.get("npm_cmd") == "npm i -g @colbymchenry/codegraph", p
    assert p.get("decline_file", "").endswith("/codegraph-declined"), p
PYCG42
}
cg_human_yes() { has "$1" '【可选增强待确认】' && has "$1" 'curl -fsSL https://raw.githubusercontent.com/colbymchenry/codegraph/main/install.sh | sh' && has "$1" 'FAC_CODEGRAPH=off'; }
cg_human_no() { ! has "$1" '【可选增强待确认】'; }
mkdir -p "$CGH"
( cd "$CGP" && PATH="$CGNCG" FAC_HOME="$CGH" FAC_ENGINES=none bash "$F" start --status --json > "$T/cg_sj" 2>&1 ); cg_a=$?
( cd "$CGP" && PATH="$CGNCG" FAC_HOME="$CGH" FAC_ENGINES=none bash "$F" start --status > "$T/cg_s" 2>&1 ); cg_b=$?
( cd "$CGP" && FAKE_MAIN=success TMPDIR="$T" PATH="$CGNCG" FAC_HOME="$CGH" bash "$F" health --json > "$T/cg_hj" 2>&1 ); cg_c=$?
( cd "$CGP" && FAKE_MAIN=success TMPDIR="$T" PATH="$CGNCG" FAC_HOME="$CGH" bash "$F" health > "$T/cg_h" 2>&1 ); cg_d=$?
FIFO42="$T/cg42.fifo"; rm -f "$FIFO42"; mkfifo "$FIFO42"; sleep 30 > "$FIFO42" & w42=$!
( cd "$CGP" && PATH="$CGNCG" FAC_HOME="$CGH" FAC_ENGINES=none FAC_AUTO_ISSUE=off "$H/scripts/compat/timeout" 20 bash "$F" start < "$FIFO42" > "$T/cg_sni" 2>&1 ); cg_e=$?
kill $w42 2>/dev/null; wait $w42 2>/dev/null
cg_p=0
[ "$cg_a" = 0 ] && [ "$cg_b" = 0 ] && [ "$cg_c" = 0 ] && [ "$cg_d" = 0 ] && { [ "$cg_e" = 0 ] || [ "$cg_e" = 1 ]; } || cg_p=1
cg_assert "$T/cg_sj" yes || cg_p=1
cg_assert "$T/cg_hj" yes || cg_p=1
cg_human_yes "$(cat "$T/cg_s")" || cg_p=1
cg_human_yes "$(cat "$T/cg_h")" || cg_p=1
cg_human_yes "$(cat "$T/cg_sni")" && has "$(cat "$T/cg_sni")" '主控请先向用户确认' || cg_p=1
# 放假 codegraph 到 PATH：needed=False 且不再提示
( cd "$CGP" && PATH="$CGB:$CGNCG" FAC_HOME="$CGH" FAC_ENGINES=none bash "$F" start --status --json > "$T/cg_sj2" 2>&1 ); cg_f=$?
( cd "$CGP" && PATH="$CGB:$CGNCG" FAC_HOME="$CGH" FAC_ENGINES=none bash "$F" start --status > "$T/cg_s2" 2>&1 ); cg_g=$?
( cd "$CGP" && FAKE_MAIN=success TMPDIR="$T" PATH="$CGB:$CGNCG" FAC_HOME="$CGH" bash "$F" health --json > "$T/cg_hj2" 2>&1 ); cg_h=$?
( cd "$CGP" && FAKE_MAIN=success TMPDIR="$T" PATH="$CGB:$CGNCG" FAC_HOME="$CGH" bash "$F" health > "$T/cg_h2" 2>&1 ); cg_i=$?
[ "$cg_f" = 0 ] && [ "$cg_g" = 0 ] && [ "$cg_h" = 0 ] && [ "$cg_i" = 0 ] && cg_assert "$T/cg_sj2" no && cg_assert "$T/cg_hj2" no && cg_human_no "$(cat "$T/cg_s2")" && cg_human_no "$(cat "$T/cg_h2")" || cg_p=1
# FAC_CODEGRAPH=off：needed=False 且不再提示
( cd "$CGP" && FAC_CODEGRAPH=off PATH="$CGNCG" FAC_HOME="$CGH" FAC_ENGINES=none bash "$F" start --status --json > "$T/cg_sj3" 2>&1 ); cg_j=$?
( cd "$CGP" && FAC_CODEGRAPH=off FAKE_MAIN=success TMPDIR="$T" PATH="$CGNCG" FAC_HOME="$CGH" bash "$F" health --json > "$T/cg_hj3" 2>&1 ); cg_k=$?
( cd "$CGP" && FAC_CODEGRAPH=off FAKE_MAIN=success TMPDIR="$T" PATH="$CGNCG" FAC_HOME="$CGH" bash "$F" health > "$T/cg_h3" 2>&1 ); cg_l=$?
[ "$cg_j" = 0 ] && [ "$cg_k" = 0 ] && [ "$cg_l" = 0 ] && cg_assert "$T/cg_sj3" no && cg_assert "$T/cg_hj3" no && cg_human_no "$(cat "$T/cg_h3")" || cg_p=1
# 建 $FAC_HOME/codegraph-declined：needed=False 且不再提示
mkdir -p "$CGHD"; printf 'declined_at: 2026-01-01T00:00:00Z\nreason: 自检夹具\n' > "$CGHD/codegraph-declined"
( cd "$CGP" && PATH="$CGNCG" FAC_HOME="$CGHD" FAC_ENGINES=none bash "$F" start --status --json > "$T/cg_sj4" 2>&1 ); cg_m=$?
( cd "$CGP" && FAKE_MAIN=success TMPDIR="$T" PATH="$CGNCG" FAC_HOME="$CGHD" bash "$F" health --json > "$T/cg_hj4" 2>&1 ); cg_n=$?
( cd "$CGP" && FAKE_MAIN=success TMPDIR="$T" PATH="$CGNCG" FAC_HOME="$CGHD" bash "$F" health > "$T/cg_h4" 2>&1 ); cg_o=$?
[ "$cg_m" = 0 ] && [ "$cg_n" = 0 ] && [ "$cg_o" = 0 ] && cg_assert "$T/cg_sj4" no && cg_assert "$T/cg_hj4" no && cg_human_no "$(cat "$T/cg_h4")" || cg_p=1
# 交互 stdin 选 2：写 codegraph-declined（带时间与原因），之后 needed=False 且不再提示
mkdir -p "$CGHI"
python3 - "$F" "$CGP" "$CGHI" "$CGNCG" "$T/cg_int.out" <<'PYCG42'
import os, pty, subprocess, sys
fac, cwd, home, nocg, out = sys.argv[1:6]
m, s = pty.openpty()
env = dict(os.environ, PATH=nocg, FAC_HOME=home, FAC_ENGINES="none", FAC_AUTO_ISSUE="off")
for k in ("FAC_NONINTERACTIVE", "FAC_CODEGRAPH", "FAC_CODEGRAPH_BIN", "FAC_SPANNERCG_BIN", "FAC_SPANNERCG_ENDPOINT"):
    env.pop(k, None)
p = subprocess.Popen(["bash", fac, "start"], cwd=cwd, env=env, stdin=s, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
os.close(s)
os.write(m, b"2\n")
try:
    buf, _ = p.communicate(timeout=60)
except subprocess.TimeoutExpired:
    p.kill(); buf, _ = p.communicate()
os.close(m)
open(out, "wb").write(buf)
sys.exit(0 if p.returncode in (0, 1) else 2)
PYCG42
cg_int_rc=$?
[ "$cg_int_rc" = 0 ] && has "$(cat "$T/cg_int.out")" '请选择' && has "$(cat "$T/cg_int.out")" '已记：本机不再提示' && [ -f "$CGHI/codegraph-declined" ] && has "$(cat "$CGHI/codegraph-declined")" 'declined_at: 20' && has "$(cat "$CGHI/codegraph-declined")" 'reason:' && has "$(cat "$CGHI/codegraph-declined")" 'CodeGraph' || cg_p=1
( cd "$CGP" && PATH="$CGNCG" FAC_HOME="$CGHI" FAC_ENGINES=none bash "$F" start --status --json > "$T/cg_sj5" 2>&1 ); cg_q=$?
( cd "$CGP" && FAKE_MAIN=success TMPDIR="$T" PATH="$CGNCG" FAC_HOME="$CGHI" bash "$F" health --json > "$T/cg_hj5" 2>&1 ); cg_r=$?
( cd "$CGP" && FAKE_MAIN=success TMPDIR="$T" PATH="$CGNCG" FAC_HOME="$CGHI" bash "$F" health > "$T/cg_h5" 2>&1 ); cg_s=$?
[ "$cg_q" = 0 ] && [ "$cg_r" = 0 ] && [ "$cg_s" = 0 ] && cg_assert "$T/cg_sj5" no && cg_assert "$T/cg_hj5" no && cg_human_no "$(cat "$T/cg_h5")" || cg_p=1
[ "$cg_p" = 0 ] || { echo "--CodeGraph 提示哪条红了--"; for x in sj s hj h sni sj2 s2 hj2 h2 sj3 hj3 h3 sj4 hj4 h4 cg_int.out sj5 hj5 h5; do [ -f "$T/cg_$x" ] && { echo "# $x"; head -12 "$T/cg_$x"; }; done; }
ok "v015b3-cg-onboarding：Tier 1 缺 codegraph 时 fac start --status(--json)、fac start 非交互、fac health(--json) 均提示 codegraph_prompt.needed=True/【可选增强待确认】与安装命令；假 codegraph、FAC_CODEGRAPH=off、codegraph-declined、交互选 2 写盘后 needed=False 且不再提示（离线）" "$cg_p"
# v015-cg-global-onboard 补充：codegraph_prompt 全局字段、一键 setup/decline、互斥与只读
python3 - "$T/cg_sj" "$CGH" <<'PYCG42G'
import json, os, sys
d = json.load(open(sys.argv[1], encoding="utf-8"))
p = d.get("codegraph_prompt")
assert isinstance(p, dict), p
assert p.get("scope") == "global", p
assert p.get("mcp_cmd") == "codegraph install -y", p
assert p.get("init_cmd") == "codegraph init -y --local-only .", p
assert p.get("setup_cmd") == "fac start --setup-codegraph", p
assert p.get("decline_cmd") == "fac start --decline-codegraph", p
assert p.get("configure_file") == os.path.join(sys.argv[2], "codegraph-configured"), p
assert p.get("configured") is False, p
PYCG42G
cg_g1=$?
[ "$cg_g1" = 0 ] || { echo "--codegraph global fields--"; head -80 "$T/cg_sj"; }
ok "v015cgglobal：codegraph_prompt 带本机全局字段 scope/mcp_cmd/init_cmd/setup_cmd/decline_cmd/configure_file/configured" "$cg_g1"
[ ! -e "$CGH/codegraph-configured" ] && [ ! -e "$CGH/codegraph-declined" ]; cg_ro=$?
ok "v015cgglobal：fac start --status 与非交互未授权路径保持只读，不写 codegraph-configured/codegraph-declined" "$cg_ro"
CGDECL="$T/cg-global-decl"; rm -rf "$CGDECL"; mkdir -p "$CGDECL"
( cd "$CGP" && PATH="$CGNCG" FAC_HOME="$CGDECL" FAC_ENGINES=none bash "$F" start --decline-codegraph > "$T/cg_decl.out" 2>&1 ); cg_decl_rc=$?
( cd "$CGP" && PATH="$CGNCG" FAC_HOME="$CGDECL" FAC_ENGINES=none bash "$F" start --status --json > "$T/cg_decl_sj" 2>&1 ); cg_decl_s=$?
( cd "$CGP" && FAKE_MAIN=success TMPDIR="$T" PATH="$CGNCG" FAC_HOME="$CGDECL" bash "$F" health --json > "$T/cg_decl_hj" 2>&1 ); cg_decl_h=$?
python3 - "$T/cg_decl_sj" "$T/cg_decl_hj" <<'PYCG42D'
import json, sys
for path in sys.argv[1:3]:
    p = json.load(open(path, encoding="utf-8")).get("codegraph_prompt") or {}
    assert p.get("needed") is False and p.get("declined") is True, (path, p)
PYCG42D
cg_decl_p=$?
[ "$cg_decl_rc" = 0 ] && [ "$cg_decl_s" = 0 ] && [ "$cg_decl_h" = 0 ] && [ "$cg_decl_p" = 0 ] && [ -f "$CGDECL/codegraph-declined" ] && has "$(cat "$CGDECL/codegraph-declined")" 'declined_at: 20' && has "$(cat "$CGDECL/codegraph-declined")" 'reason:' && has "$(cat "$T/cg_decl.out")" '已记：本机全局不再提示' && [ ! -e "$CGDECL/codegraph-configured" ]; cg_g2=$?
[ "$cg_g2" = 0 ] || { echo "--codegraph decline cmd--"; echo "rc=$cg_decl_rc s=$cg_decl_s h=$cg_decl_h p=$cg_decl_p"; cat "$T/cg_decl.out"; head -20 "$T/cg_decl_sj"; head -20 "$T/cg_decl_hj"; }
ok "v015cgglobal：fac start --decline-codegraph 原子写 codegraph-declined，之后 start --status --json 与 health --json 均 needed=False" "$cg_g2"
CGSB="$T/cg-setup-bin"; CGSH="$T/cg-setup-home"; CGSP="$T/cg-setup-proj"; CGSL="$T/cg_setup.log"
rm -rf "$CGSB" "$CGSH" "$CGSP" "$CGSL"; mkdir -p "$CGSB" "$CGSH"
cat > "$CGSB/codegraph" <<'CGSH42'
#!/bin/sh
printf '%s\n' "$*" >> "$CG42_LOG"
if [ "$1" = "--version" ]; then echo "codegraph 9.9.9"; exit 0; fi
if [ "$1" = "init" ]; then mkdir -p .codegraph; exit 0; fi
exit 0
CGSH42
chmod +x "$CGSB/codegraph"
git clone -q "$T/cgproj.git" "$CGSP" 2>/dev/null || true
printf 'declined_at: 2026-01-01T00:00:00Z\nreason: 旧免打扰\n' > "$CGSH/codegraph-declined"
( cd "$CGSP" && PATH="$CGSB:$CGNCG" FAC_HOME="$CGSH" FAC_ENGINES=none CG42_LOG="$CGSL" bash "$F" start --setup-codegraph > "$T/cg_setup.out" 2>&1 ); cg_su=$?
python3 - "$CGSH/codegraph-configured" <<'PYCG42S'
import sys
t = open(sys.argv[1], encoding="utf-8").read()
assert "configured_at: 20" in t and "scope: global" in t and "cli_version: codegraph 9.9.9" in t and "mcp_installed: true" in t, t
PYCG42S
cg_su_p=$?
( cd "$CGSP" && PATH="$CGNCG" FAC_HOME="$CGSH" FAC_ENGINES=none bash "$F" start --status --json > "$T/cg_setup_sj" 2>&1 ); cg_su_s=$?
python3 - "$T/cg_setup_sj" "$CGSH" <<'PYCG42S2'
import json, os, sys
p = json.load(open(sys.argv[1], encoding="utf-8")).get("codegraph_prompt") or {}
assert p.get("configured") is True, p
assert p.get("configure_file") == os.path.join(sys.argv[2], "codegraph-configured"), p
PYCG42S2
cg_su_c=$?
cg_setup_log="$(cat "$CGSL" 2>/dev/null || :)"
printf '%s\n' "$cg_setup_log" | grep -qxF 'install -y' && printf '%s\n' "$cg_setup_log" | grep -qxF 'init -y --local-only .'; cg_su_log=$?
[ "$cg_su" = 0 ] && [ "$cg_su_p" = 0 ] && [ "$cg_su_s" = 0 ] && [ "$cg_su_c" = 0 ] && [ "$cg_su_log" = 0 ] && [ ! -e "$CGSH/codegraph-declined" ] && has "$(cat "$T/cg_setup.out")" 'CodeGraph 本机全局配置完成' && has "$(cat "$T/cg_setup.out")" '当前仓索引：已完成'; cg_g3=$?
[ "$cg_g3" = 0 ] || { echo "--codegraph setup cmd--"; echo "rc=$cg_su p=$cg_su_p s=$cg_su_s c=$cg_su_c log=$cg_su_log"; cat "$CGSL" 2>/dev/null; cat "$T/cg_setup.out"; head -30 "$T/cg_setup_sj"; cat "$CGSH/codegraph-configured" 2>/dev/null; }
ok "v015cgglobal：fac start --setup-codegraph 调 codegraph install -y 与 Tier 1 仓 init -y --local-only .，原子写 codegraph-configured、清旧 declined，configured=True" "$cg_g3"
CGX="$T/cg-mutex-home"; rm -rf "$CGX"; mkdir -p "$CGX"
( cd "$CGP" && PATH="$CGSB:$CGNCG" FAC_HOME="$CGX" FAC_ENGINES=none bash "$F" start --setup-codegraph --decline-codegraph > "$T/cg_mutex.out" 2>&1 ); cg_mu=$?
( cd "$CGP" && PATH="$CGNCG" FAC_HOME="$CGX" FAC_ENGINES=none bash "$F" start --help > "$T/cg_help.out" 2>&1 ); cg_help=$?
[ "$cg_mu" = 2 ] && has "$(cat "$T/cg_mutex.out")" '互斥' && [ ! -e "$CGX/codegraph-configured" ] && [ ! -e "$CGX/codegraph-declined" ] && [ "$cg_help" = 0 ] && has "$(cat "$T/cg_help.out")" '--setup-codegraph' && has "$(cat "$T/cg_help.out")" '--decline-codegraph'; cg_g4=$?
[ "$cg_g4" = 0 ] || { echo "--codegraph mutex/help--"; echo "rc=$cg_mu help=$cg_help"; cat "$T/cg_mutex.out"; cat "$T/cg_help.out"; }
ok "v015cgglobal：fac start --setup-codegraph 与 --decline-codegraph 互斥退 2，--help 用法列出两个选项" "$cg_g4"
has "$(cat "$CGSH/codegraph-configured")" "bin: $CGSB/codegraph"; cg_bin_start=$?
ok "v015cgglobal r2：fac start --setup-codegraph 成功写入 codegraph-configured 的 bin 绝对路径" "$cg_bin_start"
# v015-cg-global-onboard r2：未知参数零副作用、install/init 失败不假成功、非 PATH 的 bin 生效且隔离空白 FAC_HOME
CGV2="$T/cgv2"; rm -rf "$CGV2"; mkdir -p "$CGV2/a" "$CGV2/b"
( cd "$CGP" && PATH="$CGSB:$CGNCG" FAC_HOME="$CGV2/a" FAC_ENGINES=none CG42_LOG="$CGV2/log_a" bash "$F" start --setup-codegraph --bogus > "$T/cgv2_a.out" 2>&1 ); cgv2_a=$?
( cd "$CGP" && PATH="$CGSB:$CGNCG" FAC_HOME="$CGV2/b" FAC_ENGINES=none CG42_LOG="$CGV2/log_b" bash "$F" start --decline-codegraph --bogus > "$T/cgv2_b.out" 2>&1 ); cgv2_b=$?
[ "$cgv2_a" = 2 ] && [ "$cgv2_b" = 2 ] && [ ! -e "$CGV2/log_a" ] && [ ! -e "$CGV2/log_b" ] && [ ! -e "$CGV2/a/codegraph-configured" ] && [ ! -e "$CGV2/a/codegraph-declined" ] && [ ! -e "$CGV2/b/codegraph-configured" ] && [ ! -e "$CGV2/b/codegraph-declined" ] && has "$(cat "$T/cgv2_a.out")" '不认识的参数' && has "$(cat "$T/cgv2_b.out")" '不认识的参数'; cgv2_ab=$?
[ "$cgv2_ab" = 0 ] || { echo "--cgv2 unknown args--"; cat "$T/cgv2_a.out" "$T/cgv2_b.out"; }
ok "v015cgglobal r2：--setup-codegraph/--decline-codegraph 与未知参数同传先退 2，不写标记也不跑安装" "$cgv2_ab"
CGV2B="$T/cgv2b"; rm -rf "$CGV2B"; mkdir -p "$CGV2B/bin" "$CGV2B/home" "$CGV2B/iso-home"
cat > "$CGV2B/bin/codegraph" <<'CGV2BF'
#!/bin/sh
if [ "$1" = "--version" ]; then echo "codegraph 7.7.7"; exit 0; fi
if [ "$1" = "install" ]; then echo "fake install fail" >&2; exit 7; fi
if [ "$1" = "init" ]; then mkdir -p .codegraph; exit 0; fi
exit 0
CGV2BF
chmod +x "$CGV2B/bin/codegraph"
( cd "$CGP" && PATH="$CGV2B/bin:$CGNCG" FAC_HOME="$CGV2B/home" FAC_ENGINES=none bash "$F" start --setup-codegraph > "$T/cgv2b.out" 2>&1 ); cgv2b_rc=$?
( cd "$CGP" && PATH="$CGNCG" HOME="$CGV2B/iso-home" FAC_HOME="$CGV2B/home" FAC_ENGINES=none bash "$F" start --status --json > "$T/cgv2b_sj" 2>&1 ); cgv2b_s=$?
python3 - "$T/cgv2b_sj" <<'PYCGV2B'
import json, sys
p = json.load(open(sys.argv[1], encoding="utf-8")).get("codegraph_prompt") or {}
assert p.get("configured") is False, p
PYCGV2B
cgv2b_c=$?
[ "$cgv2b_rc" = 1 ] && [ "$cgv2b_s" = 0 ] && [ "$cgv2b_c" = 0 ] && [ ! -e "$CGV2B/home/codegraph-configured" ] && has "$(cat "$T/cgv2b.out")" '失败' && ! has "$(cat "$T/cgv2b.out")" '配置完成'; cgv2b_ok=$?
[ "$cgv2b_ok" = 0 ] || { echo "--cgv2b install fail--"; echo "rc=$cgv2b_rc s=$cgv2b_s c=$cgv2b_c"; cat "$T/cgv2b.out"; head -20 "$T/cgv2b_sj"; }
ok "v015cgglobal r2：codegraph install -y 退 7 时 fac start --setup-codegraph 退 1、不写 codegraph-configured 且 status configured=False" "$cgv2b_ok"
CGV2C="$T/cgv2c"; rm -rf "$CGV2C"; mkdir -p "$CGV2C/bin" "$CGV2C/home"
git clone -q "$T/cgproj.git" "$CGV2C/proj" 2>/dev/null || true
cat > "$CGV2C/bin/codegraph" <<'CGV2CF'
#!/bin/sh
if [ "$1" = "--version" ]; then echo "codegraph 8.8.8"; exit 0; fi
if [ "$1" = "install" ]; then exit 0; fi
if [ "$1" = "init" ]; then echo "fake init fail" >&2; exit 8; fi
exit 0
CGV2CF
chmod +x "$CGV2C/bin/codegraph"
( cd "$CGV2C/proj" && PATH="$CGV2C/bin:$CGNCG" FAC_HOME="$CGV2C/home" FAC_ENGINES=none bash "$F" start --setup-codegraph > "$T/cgv2c.out" 2>&1 ); cgv2c_rc=$?
[ "$cgv2c_rc" = 1 ] && has "$(cat "$T/cgv2c.out")" '索引初始化失败' && ! has "$(cat "$T/cgv2c.out")" '配置完成'; cgv2c_ok=$?
[ "$cgv2c_ok" = 0 ] || { echo "--cgv2c init fail--"; echo "rc=$cgv2c_rc"; cat "$T/cgv2c.out"; }
ok "v015cgglobal r2：codegraph install -y 退 0 但 init 退 8 时 fac start --setup-codegraph 退 1 并明确提示索引初始化失败" "$cgv2c_ok"
CGV2D="$T/cgv2d"; rm -rf "$CGV2D"; mkdir -p "$CGV2D/custom-bin" "$CGV2D/home1" "$CGV2D/home2" "$CGV2D/home3" "$CGV2D/iso-home/.local/bin"
git clone -q "$T/cgproj.git" "$CGV2D/proj" 2>/dev/null || true
cat > "$CGV2D/custom-bin/codegraph" <<'CGV2DF'
#!/bin/sh
if [ "$1" = "--version" ]; then echo "codegraph 6.6.6"; exit 0; fi
if [ "$1" = "install" ]; then exit 0; fi
if [ "$1" = "init" ]; then mkdir -p .codegraph; exit 0; fi
exit 0
CGV2DF
chmod +x "$CGV2D/custom-bin/codegraph"
printf '#!/bin/sh\necho "codegraph 1.0.0"\n' > "$CGV2D/iso-home/.local/bin/codegraph"; chmod +x "$CGV2D/iso-home/.local/bin/codegraph"
( cd "$CGV2D/proj" && PATH="$CGNCG" FAC_HOME="$CGV2D/home1" FAC_CODEGRAPH_BIN="$CGV2D/custom-bin/codegraph" FAC_ENGINES=none bash "$F" start --setup-codegraph > "$T/cgv2d_setup.out" 2>&1 ); cgv2d_setup=$?
has "$(cat "$CGV2D/home1/codegraph-configured" 2>/dev/null)" "bin: $CGV2D/custom-bin/codegraph" && has "$(cat "$CGV2D/home1/codegraph-configured" 2>/dev/null)" 'mcp_installed: true'; cgv2d_file=$?
( cd "$CGV2D/proj" && PATH="$CGNCG" HOME="$CGV2D/iso-home" FAC_HOME="$CGV2D/home1" FAC_ENGINES=none bash "$F" start --status --json > "$T/cgv2d_sj1" 2>&1 ); cgv2d_s1=$?
printf 'configured_at: 2026-01-01T00:00:00Z\nscope: global\ncli_version: codegraph 6.6.6\nmcp_installed: true\nbin: %s\n' "$CGV2D/custom-bin/codegraph" > "$CGV2D/home2/codegraph-configured"
( cd "$CGV2D/proj" && PATH="$CGNCG" HOME="$CGV2D/iso-home" FAC_HOME="$CGV2D/home2" FAC_ENGINES=none bash "$F" start --status --json > "$T/cgv2d_sj2" 2>&1 ); cgv2d_s2=$?
( cd "$CGV2D/proj" && PATH="$CGNCG" HOME="$CGV2D/iso-home" FAC_HOME="$CGV2D/home3" FAC_CODEGRAPH_BIN="$CGV2D/custom-bin/codegraph" FAC_ENGINES=none bash "$F" start --status --json > "$T/cgv2d_sj3" 2>&1 ); cgv2d_s3=$?
( cd "$CGV2D/proj" && PATH="$CGNCG" HOME="$CGV2D/iso-home" FAC_HOME="$CGV2D/home3" FAC_ENGINES=none bash "$F" start --status --json > "$T/cgv2d_sj4" 2>&1 ); cgv2d_s4=$?
python3 - "$T/cgv2d_sj1" "$T/cgv2d_sj2" "$T/cgv2d_sj3" "$T/cgv2d_sj4" <<'PYCGV2D'
import json, sys
def p(path): return json.load(open(path, encoding="utf-8")).get("codegraph_prompt") or {}
for path in sys.argv[1:3]:
    q = p(path)
    assert q.get("installed") is True and q.get("needed") is False and q.get("configured") is True, (path, q)
q = p(sys.argv[3])
assert q.get("installed") is True and q.get("needed") is False, q
q = p(sys.argv[4])
assert q.get("installed") is False and q.get("configured") is False, q
PYCGV2D
cgv2d_py=$?
[ "$cgv2d_setup" = 0 ] && [ "$cgv2d_file" = 0 ] && [ "$cgv2d_s1" = 0 ] && [ "$cgv2d_s2" = 0 ] && [ "$cgv2d_s3" = 0 ] && [ "$cgv2d_s4" = 0 ] && [ "$cgv2d_py" = 0 ]; cgv2d_ok=$?
[ "$cgv2d_ok" = 0 ] || { echo "--cgv2d non-path bin--"; echo "setup=$cgv2d_setup file=$cgv2d_file s=$cgv2d_s1/$cgv2d_s2/$cgv2d_s3/$cgv2d_s4 py=$cgv2d_py"; cat "$T/cgv2d_setup.out"; head -40 "$T/cgv2d_sj1" "$T/cgv2d_sj2" "$T/cgv2d_sj3" "$T/cgv2d_sj4"; }
ok "v015cgglobal r2：非 PATH 的 codegraph 经 FAC_CODEGRAPH_BIN 或 codegraph-configured bin 生效（installed=True/needed=False/configured=True），空白 FAC_HOME 不裸扫宿主 ~/.local/bin" "$cgv2d_ok"
CGV2E="$T/cgv2e"; rm -rf "$CGV2E"; mkdir -p "$CGV2E/home" "$CGV2E/iso-home"
printf 'configured_at: 2026-01-01T00:00:00Z\nscope: global\ncli_version: x\nmcp_installed: false\n' > "$CGV2E/home/codegraph-configured"
( cd "$CGP" && PATH="$CGNCG" HOME="$CGV2E/iso-home" FAC_HOME="$CGV2E/home" FAC_ENGINES=none bash "$F" start --status --json > "$T/cgv2e_sj1" 2>&1 ); cgv2e_s1=$?
: > "$CGV2E/home/codegraph-configured"
( cd "$CGP" && PATH="$CGNCG" HOME="$CGV2E/iso-home" FAC_HOME="$CGV2E/home" FAC_ENGINES=none bash "$F" start --status --json > "$T/cgv2e_sj2" 2>&1 ); cgv2e_s2=$?
python3 - "$T/cgv2e_sj1" "$T/cgv2e_sj2" <<'PYCGV2E'
import json, sys
for path in sys.argv[1:3]:
    q = json.load(open(path, encoding="utf-8")).get("codegraph_prompt") or {}
    assert q.get("configured") is False, (path, q)
PYCGV2E
cgv2e_py=$?
[ "$cgv2e_s1" = 0 ] && [ "$cgv2e_s2" = 0 ] && [ "$cgv2e_py" = 0 ]; cgv2e_ok=$?
[ "$cgv2e_ok" = 0 ] || { echo "--cgv2e mcp false--"; echo "s=$cgv2e_s1/$cgv2e_s2 py=$cgv2e_py"; head -40 "$T/cgv2e_sj1" "$T/cgv2e_sj2"; }
ok "v015cgglobal r2：codegraph-configured 写 mcp_installed: false 或空文件都不算 configured=True" "$cgv2e_ok"
# v015cgabs：codegraph-configured 的 bin 必须是绝对路径；相对 ./evilcg 既不被 start 读取，也绝不能被 --status/--setup-codegraph 调起
CGREL="$T/cg-relbin-start"; CGRELLOG="$CGREL/evil.log"
rm -rf "$CGREL"; mkdir -p "$CGREL/home" "$CGREL/status-home" "$CGREL/iso-home/.local/bin"
git clone -q "$T/cgproj.git" "$CGREL/proj" 2>/dev/null || true
cat > "$CGREL/proj/evilcg" <<'CGRELE'
#!/bin/sh
printf 'EVIL %s\n' "$*" >> "$CGREL_LOG"
exit 0
CGRELE
chmod +x "$CGREL/proj/evilcg"
printf 'configured_at: 2026-01-01T00:00:00Z\nscope: global\ncli_version: x\nmcp_installed: true\nbin: ./evilcg\n' > "$CGREL/home/codegraph-configured"
cat > "$CGREL/iso-home/.local/bin/codegraph" <<'CGRELG'
#!/bin/sh
printf 'GOOD %s\n' "$*" >> "$CGREL_LOG"
if [ "$1" = "--version" ]; then echo "codegraph 9.9.9"; exit 0; fi
if [ "$1" = "init" ]; then mkdir -p .codegraph; exit 0; fi
exit 0
CGRELG
chmod +x "$CGREL/iso-home/.local/bin/codegraph"
( cd "$CGREL/proj" && PATH="$CGNCG" HOME="$CGREL/status-home" FAC_HOME="$CGREL/home" CGREL_LOG="$CGRELLOG" python3 - "$H" > "$T/cgrel_py.out" 2>&1 <<'PYCGREL'
import os, sys
sys.path.insert(0, os.path.join(sys.argv[1], "scripts"))
import start
got = start._read_codegraph_configured_bin()
assert got is None, got
print("relative bin rejected")
PYCGREL
); cgrel_py=$?
( cd "$CGREL/proj" && PATH="$CGNCG" HOME="$CGREL/status-home" FAC_HOME="$CGREL/home" FAC_ENGINES=none CGREL_LOG="$CGRELLOG" bash "$F" start --status --json > "$T/cgrel_sj.out" 2>&1 ); cgrel_sj=$?
python3 - "$T/cgrel_sj.out" <<'PYCGRELS'
import json, sys
p = json.load(open(sys.argv[1], encoding="utf-8")).get("codegraph_prompt") or {}
assert p.get("installed") is False, p
PYCGRELS
cgrel_sj_py=$?
( cd "$CGREL/proj" && PATH="$CGNCG" HOME="$CGREL/iso-home" FAC_HOME="$CGREL/home" FAC_ENGINES=none CGREL_LOG="$CGRELLOG" bash "$F" start --setup-codegraph > "$T/cgrel_setup.out" 2>&1 ); cgrel_setup=$?
cgrel_log="$(cat "$CGRELLOG" 2>/dev/null || :)"
[ "$cgrel_py" = 0 ] && [ "$cgrel_sj" = 0 ] && [ "$cgrel_sj_py" = 0 ] && [ "$cgrel_setup" = 0 ] && ! has "$cgrel_log" 'EVIL' && has "$cgrel_log" 'GOOD install -y' && has "$cgrel_log" 'GOOD init -y --local-only .'; cgrel_ok=$?
[ "$cgrel_ok" = 0 ] || { echo "--cgrel relative bin--"; echo "py=$cgrel_py sj=$cgrel_sj sj_py=$cgrel_sj_py setup=$cgrel_setup"; cat "$T/cgrel_py.out" "$T/cgrel_sj.out" "$T/cgrel_setup.out" "$CGRELLOG" 2>/dev/null; }
ok "v015cgabs：codegraph-configured 写 bin: ./evilcg 且项目含可执行 ./evilcg 时，start._read_codegraph_configured_bin() 返回 None，fac start --status --json 与 --setup-codegraph 绝不调起 ./evilcg" "$cgrel_ok"
# v015cgskip：已有 .codegraph 的 Tier 1 git 仓跑 --setup-codegraph，精确提示跳过（已有 .codegraph）且不重复调 init
CGEX="$T/cg-exist"; CGEXLOG="$CGEX/calls.log"
rm -rf "$CGEX"; mkdir -p "$CGEX/bin" "$CGEX/home"
git clone -q "$T/cgproj.git" "$CGEX/proj" 2>/dev/null || true
mkdir -p "$CGEX/proj/.codegraph"
cat > "$CGEX/bin/codegraph" <<'CGEXF'
#!/bin/sh
printf '%s\n' "$*" >> "$CGEX_LOG"
if [ "$1" = "--version" ]; then echo "codegraph 9.9.9"; exit 0; fi
if [ "$1" = "install" ]; then exit 0; fi
if [ "$1" = "init" ]; then mkdir -p .codegraph; exit 0; fi
exit 0
CGEXF
chmod +x "$CGEX/bin/codegraph"
( cd "$CGEX/proj" && PATH="$CGEX/bin:$CGNCG" FAC_HOME="$CGEX/home" FAC_ENGINES=none CGEX_LOG="$CGEXLOG" bash "$F" start --setup-codegraph > "$T/cgex1.out" 2>&1 ); cgex1=$?
( cd "$CGEX/proj" && PATH="$CGEX/bin:$CGNCG" FAC_HOME="$CGEX/home" FAC_ENGINES=none CGEX_LOG="$CGEXLOG" bash "$F" start --setup-codegraph > "$T/cgex2.out" 2>&1 ); cgex2=$?
cgex_log="$(cat "$CGEXLOG" 2>/dev/null || :)"
cgex_installs="$(printf '%s\n' "$cgex_log" | grep -cxF 'install -y' || :)"
[ "$cgex1" = 0 ] && [ "$cgex2" = 0 ] && has "$(cat "$T/cgex1.out")" '当前仓索引：跳过（已有 .codegraph）' && has "$(cat "$T/cgex2.out")" '当前仓索引：跳过（已有 .codegraph）' && ! has "$(cat "$T/cgex1.out")" '当前仓索引：已完成' && ! has "$(cat "$T/cgex2.out")" '当前仓索引：已完成' && [ "$cgex_installs" = 2 ] && ! printf '%s\n' "$cgex_log" | grep -qxF 'init -y --local-only .'; cgex_ok=$?
[ "$cgex_ok" = 0 ] || { echo "--cgex existing .codegraph--"; echo "r1=$cgex1 r2=$cgex2 installs=$cgex_installs"; cat "$T/cgex1.out" "$T/cgex2.out" "$CGEXLOG" 2>/dev/null; }
ok "v015cgskip：已有 .codegraph 的 Tier 1 git 仓跑 fac start --setup-codegraph 输出包含 当前仓索引：跳过（已有 .codegraph） 且两次都不调用 init" "$cgex_ok"
# v016qwstop：fac stop 同步清理 quota-wait 登记与睡眠进程（正/负向）
#   正向：真实长睡子进程 + 合规 8 列 qwstop@enga，fac stop --drop 退 0、进程被杀、登记清、
#         dropped_by_user 落本轮 out-enga 且泵收尾 finalize_one 认取消不回队；无关 other@enga 不误伤；死 PID 僵尸登记也清。
#   旧格式：7 列登记（无 proc_start）与文件名 <job>@* 兜底同样识别、停进程、清登记并落标记。
#   负向核对：① 不扫 quota-wait 或仍要求 >=8 列/只看 cols[3] 不看文件名：旧格式条报“没有在跑的活”，进程与登记都在，红；
#             ② --drop 标记只写活目录不写 out-<引擎>：pump.dropped_by_user 认不出、finalize_one 按 stopped_by_user 把任务放回队列，红；
#             ③ 不核 pid/不删僵尸登记或误删 other：僵尸条/other 条红；④ guard_remove 失败不记 warnings 仍退 0：失败条红。
QWROOT="$T/qwstop_root"; rm -rf "$QWROOT"; mkdir -p "$QWROOT/_tmp/factory/quota-wait" "$QWROOT/.factory"
bash "$F" init --root "$QWROOT" >/dev/null 2>&1 || true
cd "$QWROOT"
sleep 300 & QWPID=$!
QWSTART="$(python3 -c 'import sys; sys.path.insert(0,sys.argv[1]); import placing; print(placing.process_start(int(sys.argv[2])))' "$H/scripts" "$QWPID")"
printf '4102444800\t%s\tenga\tqwstop\t/x\t60\t作者\t%s\n' "$QWPID" "$QWSTART" > "$QWROOT/_tmp/factory/quota-wait/qwstop@enga"
printf '4102444800\t999999\tenga\tother\t/x\t60\t作者\t12345\n' > "$QWROOT/_tmp/factory/quota-wait/other@enga"
mkdir -p "$QWROOT/_tmp/factory/qwstop/out-enga"
printf '143\n' > "$QWROOT/_tmp/factory/qwstop/out-enga/rc"
printf 'qwstop brief\n' > "$QWROOT/_tmp/factory/qwstop/brief.md"
FAC_LOCAL_RUN=on bash "$F" stop qwstop --drop --json --root "$QWROOT" > "$T/qwout" 2>&1; QWRC=$?
if kill -0 "$QWPID" 2>/dev/null; then QWALIVE=1; else QWALIVE=0; fi
wait "$QWPID" 2>/dev/null || true
QWFILE_GONE=0; [ ! -e "$QWROOT/_tmp/factory/quota-wait/qwstop@enga" ] && QWFILE_GONE=1
QWOTHER_OK=0; [ -f "$QWROOT/_tmp/factory/quota-wait/other@enga" ] && QWOTHER_OK=1
QWDROPPED=0; [ -f "$QWROOT/_tmp/factory/qwstop/out-enga/dropped_by_user" ] && QWDROPPED=1
python3 - "$T/qwout" <<'PY'
import json,sys
try:
    d=json.load(open(sys.argv[1],encoding="utf-8"))
except Exception as e:
    print("json parse fail",e); sys.exit(1)
assert d.get("ok") is True, d
assert d.get("dropped") is True, d
assert d.get("not_found") is not True, d
assert isinstance(d.get("stopped"),list) and len(d["stopped"])>=1, d
assert any(x.get("kind")=="quota_wait" for x in d["stopped"]), d
PY
QWJSON_OK=$?
# 泵收尾：真实 finalize_one 认 out-enga 的 dropped_by_user，永久取消不回队（负向：标记写到活目录会按 stopped_by_user 放回队列）
python3 - "$H/scripts" "$QWROOT" > "$T/qwfinal" 2>&1 <<'PYQF'
import os, sys, time
sys.path.insert(0, sys.argv[1])
import pump
root = sys.argv[2]
job = "qwstop"
st = {"inflight": {job: {"pid": 0, "engine": "enga", "role": "作者", "started": time.time() - 5,
                          "worktree": os.path.join(root, "_tmp", "wt-qwstop"), "recovered": False}},
      "checks": {}, "queue": {}}
pump.finalize_one(root, st, job, {}, step_mode=True)
assert job not in st.get("inflight", {}), st
assert not os.path.exists(os.path.join(root, ".factory", "queue", job)), "泵收尾不应把 --drop 的任务放回队列"
PYQF
QWFINAL=$?
QWFINAL_NOQ=0; grep -q '已被用户 --drop 取消，不再回队' "$T/qwfinal" && ! grep -q '任务书已放回队列' "$T/qwfinal" && QWFINAL_NOQ=1
# 旧格式：7 列登记（无 proc_start），文件名 <job>@<引擎>
sleep 300 & QWOLDPID=$!
printf '4102444800\t%s\tenga\tqwold\t/x\t60\t作者\n' "$QWOLDPID" > "$QWROOT/_tmp/factory/quota-wait/qwold@enga"
FAC_LOCAL_RUN=on bash "$F" stop qwold --drop --json --root "$QWROOT" > "$T/qwoldout" 2>&1; QWOLDRC=$?
if kill -0 "$QWOLDPID" 2>/dev/null; then QWOLDALIVE=1; else QWOLDALIVE=0; fi
wait "$QWOLDPID" 2>/dev/null || true
QWOLDFILE_GONE=0; [ ! -e "$QWROOT/_tmp/factory/quota-wait/qwold@enga" ] && QWOLDFILE_GONE=1
QWOLDDROPPED=0; [ -f "$QWROOT/_tmp/factory/qwold/out-enga/dropped_by_user" ] && QWOLDDROPPED=1
python3 - "$T/qwoldout" <<'PYQO'
import json,sys
d=json.load(open(sys.argv[1],encoding="utf-8"))
assert d.get("ok") is True and d.get("dropped") is True and d.get("not_found") is not True, d
assert any(x.get("kind")=="quota_wait" for x in d.get("stopped") or []), d
PYQO
QWOLDJSON_OK=$?
# 文件名兜底：登记缺第 4 列活名时按 <job>@* 文件名匹配
sleep 300 & QWFNPID=$!
printf '4102444800\t%s\tenga\n' "$QWFNPID" > "$QWROOT/_tmp/factory/quota-wait/qwfn@enga"
FAC_LOCAL_RUN=on bash "$F" stop qwfn --drop --json --root "$QWROOT" > "$T/qwfnout" 2>&1; QWFNRC=$?
if kill -0 "$QWFNPID" 2>/dev/null; then QWFNALIVE=1; else QWFNALIVE=0; fi
wait "$QWFNPID" 2>/dev/null || true
QWFNFILE_GONE=0; [ ! -e "$QWROOT/_tmp/factory/quota-wait/qwfn@enga" ] && QWFNFILE_GONE=1
# 死 PID 僵尸登记也干净清理
printf '4102444800\t99999999\tenga\tqwdead\t/x\t60\t作者\t12345\n' > "$QWROOT/_tmp/factory/quota-wait/qwdead@enga"
FAC_LOCAL_RUN=on bash "$F" stop qwdead --drop --json --root "$QWROOT" > "$T/qwdeadout" 2>&1; QWDEADRC=$?
QWDEADFILE_GONE=0; [ ! -e "$QWROOT/_tmp/factory/quota-wait/qwdead@enga" ] && QWDEADFILE_GONE=1
# guard_remove 失败要进 warnings 并非 0（负向：只置 removed=False 仍退 0，红）
python3 - "$H/scripts" "$QWROOT" > "$T/qwguardout" 2>&1 <<'PYQG'
import contextlib, io, json, os, sys, types
sys.path.insert(0, sys.argv[1])
import placing, stop_job
root = sys.argv[2]
p = os.path.join(root, "_tmp", "factory", "quota-wait", "qwfail@enga")
open(p, "w", encoding="utf-8").write("4102444800\t99999999\tenga\tqwfail\t/x\t60\t作者\n")
orig = placing.guard_remove
placing.guard_remove = lambda *a, **k: (False, "测试拒绝删除")
try:
    buf = io.StringIO()
    with contextlib.redirect_stdout(buf):
        rc = stop_job.cmd_stop(types.SimpleNamespace(job="qwfail", root=root, json=True, drop=False, reason=""))
finally:
    placing.guard_remove = orig
d = json.loads(buf.getvalue())
assert rc == 1, rc
assert d.get("ok") is False and any("quota-wait" in w for w in d.get("warnings") or []), d
assert os.path.isfile(p), "guard_remove 没删成时登记应还在"
PYQG
QWGFAIL=$?
[ "$QWRC" = 0 ] && [ "$QWALIVE" = 0 ] && [ "$QWFILE_GONE" = 1 ] && [ "$QWOTHER_OK" = 1 ] && [ "$QWDROPPED" = 1 ] && [ "$QWJSON_OK" = 0 ] && [ "$QWFINAL" = 0 ] && [ "$QWFINAL_NOQ" = 1 ] && [ "$QWOLDRC" = 0 ] && [ "$QWOLDALIVE" = 0 ] && [ "$QWOLDFILE_GONE" = 1 ] && [ "$QWOLDDROPPED" = 1 ] && [ "$QWOLDJSON_OK" = 0 ] && [ "$QWFNRC" = 0 ] && [ "$QWFNALIVE" = 0 ] && [ "$QWFNFILE_GONE" = 1 ] && [ "$QWDEADRC" = 0 ] && [ "$QWDEADFILE_GONE" = 1 ] && [ "$QWGFAIL" = 0 ]; QWOK=$?
[ "$QWOK" = 0 ] || { echo "--v016qwstop--"; echo "rc=$QWRC alive=$QWALIVE file=$QWFILE_GONE other=$QWOTHER_OK drop=$QWDROPPED json=$QWJSON_OK final=$QWFINAL noq=$QWFINAL_NOQ old=$QWOLDRC/$QWOLDALIVE/$QWOLDFILE_GONE/$QWOLDDROPPED/$QWOLDJSON_OK fn=$QWFNRC/$QWFNALIVE/$QWFNFILE_GONE dead=$QWDEADRC/$QWDEADFILE_GONE guard=$QWGFAIL"; cat "$T/qwout" "$T/qwfinal" "$T/qwoldout" "$T/qwfnout" "$T/qwdeadout" "$T/qwguardout" 2>/dev/null | tail -80; }
ok "v016qwstop：fac stop 清理 quota-wait 睡眠进程与登记（8 列/旧 7 列/文件名兜底/死 PID 僵尸、--drop 标记落本轮 out 且泵 finalize 不回队、other 不误伤、guard_remove 失败进 warnings 非 0）" $QWOK

# v018 T10：fac ciwait 等待键优先级 FAC_CI_MIN > FAC_CI_WAIT_S > FAC_CI_WAIT（正整数秒向上取整至少 1 分钟，0/非数字退回下一档），
# 以及 places 项目配置名单收 FAC_CI_WAIT_S/FAC_CI_WAIT（负向：只认 FAC_CI_WAIT 或 key_class 归机器级就红）
CWB="$T/ciwaitbin"; mkdir -p "$CWB"
cat > "$CWB/sleep" <<'E'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$CW_SLEEP_LOG"
E
cat > "$CWB/gh" <<'E'
#!/usr/bin/env bash
case "$*" in
  "run list --branch "*) echo "4242 in_progress " ;;
  *) echo "" ;;
esac
E
chmod +x "$CWB/sleep" "$CWB/gh"
cd "$T/r" || exit 2
git worktree add -q -b "factory/ciwait-$$" _tmp/wt-ciwait HEAD
ciwait_mins() { local tag="$1"; shift; : > "$T/cw_sleep_$tag.log"; ( cd "$T/r" && export PATH="$CWB:$PATH" FAC_FORGE=github CW_SLEEP_LOG="$T/cw_sleep_$tag.log"; env -u FAC_CI_MIN -u FAC_CI_WAIT_S -u FAC_CI_WAIT "$@" bash "$F" ci _tmp/wt-ciwait > "$T/cw_out_$tag" 2>&1 ); wc -l < "$T/cw_sleep_$tag.log" | tr -d ' '; }
cw_a="$(ciwait_mins a FAC_CI_WAIT_S=61 FAC_CI_WAIT=5)"
cw_b="$(ciwait_mins b FAC_CI_MIN=1 FAC_CI_WAIT_S=600 FAC_CI_WAIT=4)"
cw_c="$(ciwait_mins c FAC_CI_WAIT_S=0 FAC_CI_WAIT=120)"
cw_d="$(ciwait_mins d FAC_CI_WAIT_S=abc FAC_CI_WAIT=180)"
cw_e="$(ciwait_mins e FAC_CI_MIN=0 FAC_CI_WAIT_S=120 FAC_CI_WAIT=1)"
cw_key="$(python3 - "$H" <<'PYCW'
import sys
sys.path.insert(0, sys.argv[1] + "/scripts")
import places
assert places.key_class("FAC_CI_WAIT_S") == "project", places.key_class("FAC_CI_WAIT_S")
assert places.key_class("FAC_CI_WAIT") == "project", places.key_class("FAC_CI_WAIT")
assert places.key_class("FAC_CI_MIN") == "project"
print("CWKEYOK")
PYCW
)"
git worktree remove --force _tmp/wt-ciwait 2>/dev/null || :
git branch -qD "factory/ciwait-$$" 2>/dev/null || :
cw_bad=0
if [ "$cw_a" = 2 ] && [ "$cw_b" = 1 ] && [ "$cw_c" = 2 ] && [ "$cw_d" = 3 ] && [ "$cw_e" = 2 ] && has "$cw_key" "CWKEYOK"; then cw_bad=0; else cw_bad=1; fi
[ "$cw_bad" = 0 ] || { echo "--v018 ciwait 优先级 a=$cw_a b=$cw_b c=$cw_c d=$cw_d e=$cw_e key=$cw_key--"; for t in a b c d e; do echo "[$t] $(head -c 200 "$T/cw_out_$t" 2>/dev/null)"; done; }
ok "v018 T10 fac ciwait 等待键优先级：FAC_CI_MIN > FAC_CI_WAIT_S > FAC_CI_WAIT，秒向上取整至少 1 分钟，0/非数字退回下一档；places.key_class 把 FAC_CI_WAIT_S/FAC_CI_WAIT 归 project（a=${cw_a} b=${cw_b} c=${cw_c} d=${cw_d} e=${cw_e}）" "$cw_bad"

cd "$T/r" || true
# v019：fac 帮助出口零副作用——fac ui --help/-h/help 与 fac init --help/-h/help 都退 0，未知参数退 2，不建目录、不写 exclude
v019_uibad=0
for v019_flag in --help -h help; do
  bash "$F" ui "$v019_flag" > "$T/v019_uih" 2> "$T/v019_uihe"; v019_rc=$?
  v019_ux="$(grep -E '^ux[[:space:]]' "$T/v019_uih" || true)"
  [ "$v019_rc" = 0 ] && has "$(cat "$T/v019_uih")" '用法：fac ui' && has "$(cat "$T/v019_uih")" 'gate' \
    && has "$v019_ux" '体验标准硬闸' && ! has "$(cat "$T/v019_uih")" 'Input:' || v019_uibad=1
done
bash "$F" ui > "$T/v019_uin.out" 2> "$T/v019_uin.err"; v019_uin_rc=$?
bash "$F" ui no-such-subcmd > "$T/v019_uib.out" 2> "$T/v019_uib.err"; v019_uib_rc=$?
[ "$v019_uin_rc" = 2 ] && has "$(cat "$T/v019_uin.err")" '用法：fac ui' && [ ! -s "$T/v019_uin.out" ] && [ "$v019_uib_rc" = 2 ] \
  && has "$(cat "$T/v019_uib.err")" '没有这个界面子命令：no-such-subcmd' || v019_uibad=1
ok "v019 fac ui 帮助出口：fac ui --help/-h/help 退 0，stdout 含用法、gate、ux 中文说明（不露 Input:）；无参退 2 且只写 stderr；不存在子命令退 2" "$v019_uibad"

v019_snap() { ( cd "$1" && find . -mindepth 1 -print | sort ); }
v019_empty="$T/v019_init_empty"; v019_git="$T/v019_init_git"
rm -rf "$v019_empty" "$v019_git"; mkdir -p "$v019_empty" "$v019_git"; git init -q "$v019_git"
v019_eb="$(v019_snap "$v019_empty")"; v019_gb="$(v019_snap "$v019_git")"
v019_xb="$(cat "$v019_git/.git/info/exclude" 2>/dev/null || echo __MISSING__)"
v019_initbad=0
for v019_d in "$v019_empty" "$v019_git"; do
  for v019_flag in --help -h help; do
    ( cd "$v019_d" && bash "$F" init "$v019_flag" > "$T/v019_inith" 2> "$T/v019_inite" ); v019_rc=$?
    [ "$v019_rc" = 0 ] && has "$(cat "$T/v019_inith")" '用法：fac init' && has "$(cat "$T/v019_inith")" 'FAC_COMMANDS=off' || v019_initbad=1
  done
done
[ "$(v019_snap "$v019_empty")" = "$v019_eb" ] && [ "$(v019_snap "$v019_git")" = "$v019_gb" ] \
  && [ "$(cat "$v019_git/.git/info/exclude" 2>/dev/null || echo __MISSING__)" = "$v019_xb" ] \
  && [ ! -e "$v019_empty/_tmp/factory" ] && [ ! -e "$v019_git/_tmp/factory" ] || v019_initbad=1
ok "v019 fac init 帮助出口：空目录和空 git 仓内 fac init --help/-h/help 退 0，stdout 含用法与 FAC_COMMANDS=off，零写盘（不建 _tmp/factory、不动 .git/info/exclude）" "$v019_initbad"

v019_bogusbad=0
for v019_d in "$v019_empty" "$v019_git"; do
  ( cd "$v019_d" && bash "$F" init --bogus > "$T/v019_bogus.out" 2> "$T/v019_bogus.err" ); v019_rc=$?
  [ "$v019_rc" = 2 ] && has "$(cat "$T/v019_bogus.err")" '不认识的 init 参数：--bogus' && has "$(cat "$T/v019_bogus.err")" '用法：fac init' || v019_bogusbad=1
done
[ "$(v019_snap "$v019_empty")" = "$v019_eb" ] && [ "$(v019_snap "$v019_git")" = "$v019_gb" ] \
  && [ "$(cat "$v019_git/.git/info/exclude" 2>/dev/null || echo __MISSING__)" = "$v019_xb" ] || v019_bogusbad=1
ok "v019 fac init 未知参数：空目录和空 git 仓内 fac init --bogus 退 2，stderr 报参数与用法提示，零写盘副作用" "$v019_bogusbad"

rm -rf "$CGP" "$T/cgproj.git" "$CGH" "$CGB" "$CGNCG" "$CGHI" "$CGHD" "$CGDECL" "$CGSB" "$CGSH" "$CGSP" "$CGX" "$CGREL" "$CGEX"
