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
