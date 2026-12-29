echo "== 调度·中段（远程驱动、交接与恢复）"
command -v timeout >/dev/null 2>&1 || export PATH="$H/scripts/compat:$PATH"   # 这节里有真跑的 timeout；各片开头（common.sh）已经补过，这里是按文件认的那一行
sc_sched_proj
shq() { (export LC_ALL=C; printf '%q' "$1"); }   # held_say 也按 LC_ALL=C 打 %q：中文路径会变转义写法

# 18a. 仓库里的真 remote.sh 跑完整七个动作（只替 ssh/rsync）：相对 _tmp 工作树不重复前缀，note.sh 真到远程，输出/记账由主体收口
printf 'fh host fh\n' > "$CF/places"; printf 'zcode * 自动\n' > "$CF/migrate"; rm -f "$CF/ext/remote.sh"; rm -rf "$CF/probe" "$CF/leases"
DRH="$T/driver-remote-home"; mkdir -p "$DRH/.local/bin"; printf '#!/bin/sh\necho remote-worker-report\n' > "$DRH/.local/bin/zcode"; chmod +x "$DRH/.local/bin/zcode"
git worktree add -q _tmp/wt-dr -b drw 2>/dev/null || git worktree add -q _tmp/wt-dr
mkdir -p _tmp/factory/dr1; printf '# 任务\n资源：cpu=0.5 mem=1。\n' > _tmp/factory/dr1/brief.md
rtmpd() { local p="$DRH/fac/out/$1/tmp"; [ "${#p}" -le 64 ] || p="/tmp/fac-$(id -u)/$1"; echo "$p"; }   # 这件活的远程临时目录该在哪：路径超过 64 字节换短目录（macOS 的家目录夹具就长）
cp "$EN/zcode" "$T/zcode-normal"
cat > "$EN/zcode" <<'EZT18'
#!/usr/bin/env bash
cd "$1" || exit 2
mkdir -p "$3"; echo 留下的临时文件 > "${TMPDIR:-/tmp}/fac-tmp-probe.txt"; printf '%s\n' "${TMPDIR:-}" > "$3/tmpdir.txt"   # 工人往 TMPDIR 留一个临时文件，记下 TMPDIR 是哪
[ -f "$(dirname "$3")/notes/note.sh" ] && : > "$HOME/note-reached"   # note.sh 真到了远程：结果目录跑完会删，记号留在外面
echo remote-worker-report > "$3/stdout.txt"
EZT18
chmod +x "$EN/zcode"
c0=$(wc -l < _tmp/factory/cost.jsonl 2>/dev/null || echo 0); c0=${c0//[[:space:]]/}
DRIVER_REMOTE_HOME="$DRH" PCPU=7 PMEMTOT=13 PMEMFREE=9 PLOAD1=1 PCLI_ZCODE=yes PATH="$PB:$PATH" FAC_DRIVER_POLL=0.1 FAC_HOST=fh bash "$F" run zcode dr1 _tmp/wt-dr 60 审查 > "$T/o" 2>&1; a=$?
c1=$(wc -l < _tmp/factory/cost.jsonl 2>/dev/null || echo 0); c1=${c1//[[:space:]]/}
python3 -c 'import json,sys; f=json.load(open(sys.argv[1]))["facts"]; sys.exit(0 if (f.get("cpu"),f.get("memtot"),f.get("memfree"),f.get("loadfree")) == ("7","13","9","6.0") else 1)' "$CF/probe/fh"; pf=$?
# 干完自动清理：临时文件关进 ~/fac/out/<活名>/tmp（TMPDIR），拉回核过以后结果目录连临时目录、工作目录一起删（以前结果目录从不删，几十件堆到 GB 级）
[ "$a" = 0 ] && [ "$pf" = 0 ] && grep -q remote-worker-report _tmp/factory/dr1/out-zcode/stdout.txt && [ "$(cat _tmp/factory/dr1/out-zcode/rc 2>/dev/null)" = 0 ] && [ $((c1-c0)) = 2 ] && tail -1 _tmp/factory/cost.jsonl | grep -q '"host":"fh"' && [ -f "$DRH/note-reached" ] && [ "$(cat _tmp/factory/dr1/out-zcode/tmpdir.txt)" = "$(rtmpd dr1)" ] && [ ! -e "$(rtmpd dr1)" ] && [ ! -e "$DRH/fac/out/dr1" ] && [ ! -d "$DRH/fac/work/dr1" ]; rc18a=$?; [ $rc18a = 0 ] || { echo "--18a fac out--"; cat "$T/o"; cat "$CF/probe/fh" 2>/dev/null; ls "$DRH/fac/out/dr1" "$DRH/fac/kit/zcode" 2>&1 | head -20; cat "$DRH/fac/out/dr1/driver.log" 2>/dev/null | tail -5; }
ok "真 remote.sh 跑通七步：_tmp 相对工作树不重复，note.sh 带到远程，主体写 rc/cost，跑完 destroy 清克隆和结果目录（临时目录在里面）；探测吃注入的假资源" $rc18a
# 18a2. 活名带中文（“×-验收”是工厂自己起的名字）也要走完全程：证据拉得回来、远程删干净、占用放掉；0.11 写下的转义过的 tmpdir 认得出
#      （负向核对：start 里改回 "…/$(q "$JOB")"，tmpdir 记成 $'\\351…'，收尾不干净、占用留着，红；pull 改回 "\$HOME/$(q "$RW")/_tmp/evidence"，证据算没有，红）
cnj="dr-很长很长的中文活名-验收"; mkdir -p "_tmp/factory/$cnj"; printf '# 任务\n资源：cpu=0.5 mem=1。\n' > "_tmp/factory/$cnj/brief.md"; rm -rf "$CF/leases" _tmp/wt-dr/_tmp/evidence
printf '%s\n' 'mkdir -p _tmp/evidence _tmp/out; echo 证据 > _tmp/evidence/a.txt; echo 文档 > _tmp/out/d.md' >> "$EN/zcode"
DRIVER_REMOTE_HOME="$DRH" PCPU=7 PMEMTOT=13 PMEMFREE=9 PLOAD1=1 PCLI_ZCODE=yes PATH="$PB:$PATH" FAC_DRIVER_POLL=0.1 FAC_HOST=fh bash "$F" run zcode "$cnj" _tmp/wt-dr 60 审查 > "$T/o" 2>&1; a=$?
grep -q '^evidence-synced' "_tmp/factory/$cnj/out-zcode/evidence.sync" && [ "$(cat _tmp/wt-dr/_tmp/evidence/a.txt)" = 证据 ] && [ "$(cat "_tmp/factory/$cnj/out-zcode/deliver/d.md")" = 文档 ]; b=$?
[ "$(cat "_tmp/factory/$cnj/out-zcode/tmpdir.txt")" = "$(LC_ALL=C; rtmpd "$cnj")" ] && [ ! -e "$DRH/fac/out/$cnj" ] && [ ! -e "$DRH/fac/work/$cnj" ] && [ ! -e "/tmp/fac-$(id -u)/$cnj" ] && ! ls "$CF/leases" | grep -q dr-; c=$?
mkdir -p "$DRH/fac/out/$cnj" "/tmp/fac-$(id -u)/$cnj"; (export LC_ALL=C; printf '/tmp/fac-%s/%q\n' "$(id -u)" "$cnj") > "$DRH/fac/out/$cnj/tmpdir"
{ sed -n "/^IFS= read -r -d '' GUARD/,/^EOG$/p" "$H/scripts/drivers/remote.sh" | sed '1d;$d'; echo "rmtmp '$cnj' || { echo \"\$DELWHY\"; exit 3; }"; } | HOME="$DRH" bash > "$T/o2" 2>&1; d=$?; [ ! -e "/tmp/fac-$(id -u)/$cnj" ]; e=$?
[ "$a$b$c$d$e" = 00000 ]; r=$?; [ $r = 0 ] || { echo "--18a2 fac=$a 证据=$b 收干净=$c 老记录=$d$e--"; tail -20 "$T/o"; cat "$T/o2"; cat "_tmp/factory/$cnj/out-zcode/tmpdir.txt"; ls "$CF/leases"; }
ok "远程·活名带中文：证据和文档拉得回来，远程目录和短临时目录删干净，占用放掉；老版本写的转义 tmpdir 认得出" $r
rm -rf "_tmp/factory/$cnj" "$DRH/fac/out/$cnj" _tmp/wt-dr/_tmp/evidence _tmp/wt-dr/_tmp/out
cp "$T/zcode-normal" "$EN/zcode"; chmod +x "$EN/zcode"

# 18b. 远程验收的起止负载在远程那台读：runner 起止各记一行（机器写场所名），随输出带回，fac accept 写进证据目录的 load.txt；忙不忙、记不记环境失败只看远程那台。
#      远程忙（钉 9999）提醒、记环境失败；主控机忙（FAC_LOADAVG 钉 9999）、远程不忙（钉 0.1）不记，load.txt 里没有主控机的数
#      （负向核对：fac accept 拿主控机取的负载判忙，第三条红；runner 不记、或不随输出带回，第一、二条红）
git worktree add -q _tmp/wt-accr -b factory/accr 2>/dev/null || git worktree add -q _tmp/wt-accr
mkdir -p _tmp/wt-accr/.agents/skills; cp -r "$T/r/.agents/skills/verify-x" _tmp/wt-accr/.agents/skills/; echo acc > _tmp/wt-accr/acc.txt
git -C _tmp/wt-accr add -A; git -C _tmp/wt-accr commit -qm acc
mkdir -p _tmp/factory/racc; printf '# 验收\n资源：cpu=0.5 mem=1。\n需要：无界面\n## 照样要能用的\n没有收紧\n' > _tmp/factory/racc/brief.md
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
printf '%s\n' "${FAC_RUN_TOKEN:-}" > "$HOME/saw-token"   # 结果目录跑完会删：本轮令牌另存一份在远程的家里，收尾后核对进程清干净了没有
echo wip-remote > wip.txt
python3 -c "import os,time; os.setsid(); time.sleep(90)" >/dev/null 2>&1 &
python3 -c "import subprocess,sys;
try: subprocess.run([\"sleep\",\"90\"],timeout=float(sys.argv[1]))
except subprocess.TimeoutExpired: sys.exit(124)" "$4"
EZCUT
chmod +x "$EN/zcode"
mkdir -p _tmp/factory/dcut; printf '# 任务\n资源：cpu=0.5 mem=1。\n' > _tmp/factory/dcut/brief.md
DRIVER_REMOTE_HOME="$DRH" PCLI_ZCODE=yes PATH="$PB:$PATH" FAC_DRIVER_POLL=0.1 FAC_HOST=fh bash "$F" run zcode dcut _tmp/wt-cut 2 审查 > "$T/o" 2>&1; a=$?
tok="$(cat "$DRH/saw-token" 2>/dev/null)"; wip="$(cat _tmp/factory/dcut/out-zcode/fac-wip.sha 2>/dev/null)"
[ "$a" = 124 ] && [ -n "$wip" ] && git -C _tmp/wt-cut merge-base --is-ancestor "$wip" HEAD 2>/dev/null && grep -q 'wip.txt' _tmp/factory/dcut/out-zcode/fac-wip-status.txt && grep -q 'fac 在被掐断时替工人保存' _tmp/factory/dcut/out-zcode/fac-wip-log.txt && [ -s _tmp/factory/dcut/out-zcode/handover.md ] && grep -q '交接清单' "$T/o" && token_gone "$tok" && [ ! -d "$DRH/fac/work/dcut" ] && [ ! -e "$DRH/fac/out/dcut" ]; rc19a=$?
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
( i=0; while [ ! -f "$DRH/fac/out/dcut2/stop.pids" ] && [ $i -lt 1000 ]; do sleep 0.01; i=$((i+1)); done; [ -f "$DRH/fac/out/dcut2/stop.pids" ] && touch "$DRH/down" && echo "$(( $(date +%s)+900 )) 五小时额度" > _tmp/factory/dcut2/out-zcode/cooldown ) & wp=$!   # 同时额度用完：占用照样要留着（以前额度那段先把占用放了，远程的东西没人认得）
DRIVER_REMOTE_HOME="$DRH" PCLI_ZCODE=yes PATH="$PB:$PATH" FAC_DRIVER_POLL=0.1 FAC_HOST=fh bash "$F" run zcode dcut2 _tmp/wt-cut 60 审查 > "$T/o" 2>&1; a=$?
kill "$wp" 2>/dev/null || :; rm -f "$CF/cooldown/zcode"
firstbad="$(cat "$T/o")"
rhead="$(git --git-dir="$DRH/fac/schedproj.git" rev-parse cutw 2>/dev/null)"
[ "$a" != 0 ] && has "$firstbad" '拉回失败' && has "$firstbad" '远程路径：fh:~/fac/work/dcut2' && has "$firstbad" '重连后一条命令拉回' && has "$firstbad" "$(shq "$H/scripts/drivers/remote.sh") pull" && has "$firstbad" 'FAC_RECOVER=1' && [ -d "$DRH/fac/work/dcut2" ] && [ -d "$DRH/fac/out/dcut2" ] && find "$CF/leases" -maxdepth 1 -type f ! -name .lock 2>/dev/null | grep -q .; rc19b=$?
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
[ "$h" = 73 ] && [ "$hel" -lt 20 ] && has "$hrep" '这件活上次没收干净，不排队、不重派' && has "$hrep" '先恢复再重派' && has "$hrep" 'FAC_RECOVER=1' && has "$hrep" "$(shq "$H/scripts/drivers/remote.sh") pull" && has "$hrep" "$(shq "FAC_LEASE_FILE=$lf") " && [ -e "$lf" ] && [ -d "$DRH/fac/work/dcut2" ]; rc19h=$?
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
[ "$c" = 0 ] && git -C _tmp/wt-cut merge-base --is-ancestor "$rhead" HEAD 2>/dev/null && [ ! -d "$DRH/fac/work/dcut2" ] && [ ! -e "$DRH/fac/out/dcut2" ] && [ ! -e "$lf" ]; rc19d=$?
[ "$rc19b" = 0 ] || { echo "--19b first fac=$a--"; cat "$T/o"; ls -la "$DRH/fac/work" "$CF/leases" 2>&1; }
[ "$rc19c" = 0 ] || { echo "--19c repush=$b--"; cat "$T/repush"; }
[ "$rc19d" = 0 ] || { echo "--19d repull=$c--"; cat "$T/repull"; }
ok "断主连接后拉回核对失败：退出非 0、保远程目录和占用，重连后一条命令拉回" $rc19b
ok "没拉回的远程提交还在、拉不回（本机分叉）：push 前停下报出提交号，远程提交不被盖掉" $rc19c
ok "没拉回的远程提交拉得回：push 前先拉回并进本机分支，再接着派" $rc19c2
ok "拉回失败留下的占用标保留：不被过期回收，仍算在用" $rc19hold
ok "重连后用给出的 remote.sh pull 命令能把远程提交拉回" $rc19d
cp "$T/zcode-normal" "$EN/zcode"; chmod +x "$EN/zcode"

# 20b. 远程：每件活的临时文件关进自己的目录（TMPDIR 是 ~/fac/out/<活名>/tmp），正常结束、失败、到点被掐断三种都不留——拉回核过以后结果目录连临时目录、工作目录一起删
#      （负向核对：runner 不导出 TMPDIR，三份 tmpdir.txt 里是空的，红；destroy files 只删工作目录不删结果目录，三处“结果目录不在了”红）
cat > "$EN/zcode" <<'EZT20'
#!/usr/bin/env bash
cd "$1" || exit 2
mkdir -p "$3"; echo 留下的临时文件 > "${TMPDIR:-/tmp}/fac-tmp-probe.txt"; printf '%s\n' "${TMPDIR:-}" > "$3/tmpdir.txt"
case "$FAC_JOB" in *-fail) echo 坏在这里 > "$3/stderr.txt"; exit 3;; *-cut) python3 -c "import subprocess,sys
try: subprocess.run(['sleep','90'],timeout=float(sys.argv[1]))
except subprocess.TimeoutExpired: sys.exit(124)" "$4"; exit $?;; esac
echo remote-tmp-report > "$3/stdout.txt"
EZT20
chmod +x "$EN/zcode"; tmr=""
for st in ok fail cut; do job="tm-$st"; mkdir -p "_tmp/factory/$job"; printf '# 任务\n资源：cpu=0.5 mem=1。\n' > "_tmp/factory/$job/brief.md"
  tmo=60; [ "$st" != cut ] || tmo=2
  DRIVER_REMOTE_HOME="$DRH" PCLI_ZCODE=yes PATH="$PB:$PATH" FAC_DRIVER_POLL=0.1 FAC_HOST=fh bash "$F" run zcode "$job" _tmp/wt-cut "$tmo" 调研 > "$T/o" 2>&1; a=$?   # 用调研：审查按分支数轮数，成功一轮会让后面用这根工作树的复审闸错位
  case "$st" in ok) [ "$a" = 0 ];; fail) [ "$a" != 0 ] && [ "$a" != 124 ];; cut) [ "$a" = 124 ];; esac || tmr+=" ${st}:fac=$a"
  [ "$(cat "_tmp/factory/$job/out-zcode/tmpdir.txt" 2>/dev/null)" = "$(rtmpd "$job")" ] && [ ! -e "$(rtmpd "$job")" ] && [ ! -e "$DRH/fac/out/$job" ] && [ ! -e "$DRH/fac/work/$job" ] || tmr+=" ${st}:目录或 tmpdir.txt 不对（$(cat "_tmp/factory/$job/out-zcode/tmpdir.txt" 2>/dev/null)）"; done
[ -z "$tmr" ] || { echo "--20b $tmr--"; tail -12 "$T/o" | cut -c1-300; }
ok "远程：临时文件关进这件活自己的目录，正常结束、失败、到点被掐断三种都不留 tmp，结果目录、工作目录都删$([ -z "$tmr" ] || echo " --$tmr")" $([ -z "$tmr" ] && echo 0 || echo 1)
cp "$T/zcode-normal" "$EN/zcode"; chmod +x "$EN/zcode"

# 20a. 派工前顺手扫这台远程机（remote.sh push）：只看 ~/fac/out/<活名>、~/fac/work/<活名> 和这个项目裸仓库里的分支。四样都核过才删：超过 FAC_KEEP_DAYS 天没动、
#      没有进程在用、主控机上没有它的占用登记（在用、待恢复的都不删）、工作目录没有未提交的改动也没有没推上裸仓库的提交；材料分支 fac/mat-<提交号> 过期就删，
#      作者分支要没有对应的工作目录和结果目录、过期、提交在主控机仓库里都有才删。有一样说不准就留下并说一句；名字带空格的、软链接不碰
#      （负向核对：sweep_dirs 不问占用登记，“留 hel”没了、hel 被删，红；不等 git 核对就删，dir、unp 被删，红；okname 认带空格的名字，sp ace 被删，红；
#       候选分支不回主控机核提交，ghost 被删，红；rmjob/facroot 不验软链接，lnk 指向的目录被删，红）
ref="$T/oldref"; : > "$ref"; touch_rel -400000 "$ref"; mkdir -p "$T/elsewhere"; BG="$DRH/fac/schedproj.git"
mkout() { mkdir -p "$DRH/fac/out/$1/o"; echo x > "$DRH/fac/out/$1/o/stdout.txt"; printf 'FAC_CTL=%s\nFAC_AT=1\n' "$MYCTL" > "$DRH/fac/out/$1/fac-ctl"; }   # 这里的目录都打着自己这台主控机的标记（fac-ctl，主控机编号在 FAC_HOME/ctl-id，20c 核它），按 FAC_KEEP_DAYS 算过期；没有标记的、别的主控机派的在 20c
MYCTL=0123456789abcdef; printf '%s\n' "$MYCTL" > "$CF/ctl-id"   # 这台主控机的随机编号：和占用登记在同一个 FAC_HOME 里，不另指
mkwork() { git clone -q "$BG" "$DRH/fac/work/$1" -b cutw 2>/dev/null; }
age() { find "$1" -type f -exec touch -r "$ref" {} + 2>/dev/null; }
rm -rf "$DRH/fac/out" "$DRH/fac/work"; mkout old1; mkwork old1; age "$DRH/fac/out/old1"; age "$DRH/fac/work/old1"   # 过期、干净、提交都在裸仓库：删
# 有的云端机器自带的服务会往新克隆里放 git cat-file --batch… 助手：不算有人在用，照删，删前收掉它（负向核对：busy 不放过它，old1 留着，红）
mkfifo "$T/lfsin"; sleep 60 > "$T/lfsin" & lfs0=$!; (cd "$DRH/fac/work/old1" && exec git cat-file --batch-check < "$T/lfsin" > /dev/null 2>&1) & lfs1=$!
mkout rec   # 没过期：留
mkout use; sleep 60 & upid=$!; echo "$upid" > "$DRH/fac/out/use/worker.pid"; age "$DRH/fac/out/use"   # 工人进程还在：留
mkout hel; age "$DRH/fac/out/hel"   # 主控机上有保留的占用登记：留
mkout dir; mkwork dir; echo 改动 > "$DRH/fac/work/dir/dirty.txt"; age "$DRH/fac/out/dir"; age "$DRH/fac/work/dir"   # 有没提交的改动：留
mkout unp; mkwork unp; echo 没推 > "$DRH/fac/work/unp/unpushed.txt"; git -C "$DRH/fac/work/unp" add unpushed.txt; git -C "$DRH/fac/work/unp" commit -qm unpushed; git -C "$DRH/fac/work/unp" push -q "$BG" HEAD:refs/heads/ghost; age "$DRH/fac/out/unp"; age "$DRH/fac/work/unp"   # 提交没推上裸仓库的 cutw（只在 ghost 上）：留；ghost 的提交主控机仓库里没有
refw="$T/refw"; : > "$refw"; touch_rel -1728000 "$refw"; mkwork onlyw; find "$DRH/fac/work/onlyw" -type f -exec touch -r "$refw" {} + 2>/dev/null   # 只剩工作目录（没有标记的老目录要满 20 天），干净、都推上了：删
mkout lnk; rm -rf "$DRH/fac/out/lnk"; ln -s "$T/elsewhere" "$DRH/fac/out/lnk"   # 软链接：不碰
mkout "sp ace"; age "$DRH/fac/out/sp ace"; mkdir -p "$DRH/fac/out/-weird"; age "$DRH/fac/out/-weird"   # 名字带空格、- 开头：不像活名，留
lhel="$(python3 - "$H" <<'PYHL'
import os,sys,time
sys.path.insert(0,sys.argv[1]+"/scripts"); import placing
row={"place":"fh","place_type":"host","conn":"fh","project":"schedproj","job":"hel","engine":"zcode","role":"审查","pid":os.getpid(),"proc_start":placing.process_start(os.getpid()),"held":"测试：待恢复","ts":int(time.time())}
with placing.lease_lock(): print(placing.write_lease(row))
PYHL
)"
csha="$(git -C _tmp/wt-cut rev-parse HEAD)"; gsha="$(git -C "$DRH/fac/work/unp" rev-parse HEAD)"
git --git-dir="$BG" update-ref refs/heads/fac/mat-old "$csha"; touch_rel -400000 "$BG/refs/heads/fac/mat-old"   # 过期的材料分支：删
git --git-dir="$BG" update-ref refs/heads/fac/mat-new "$csha"   # 没过期：留
git --git-dir="$BG" update-ref refs/heads/br2 "$csha"; touch_rel -400000 "$BG/refs/heads/br2"   # 作者分支：没有对应目录、过期、提交主控机仓库里有：删
git --git-dir="$BG" update-ref refs/heads/br1 "$csha"; touch_rel -400000 "$BG/refs/heads/br1"; mkdir -p "$DRH/fac/out/br1job"; printf 'BRANCH=br1\n' > "$DRH/fac/out/br1job/run.env"   # 还有结果目录记着它：留
touch_rel -400000 "$BG/refs/heads/ghost"   # 提交主控机仓库里没有（只在裸仓库的 ghost 上）：留
senv="FAC_PLACE_CONN=fh FAC_JOB=swp1 FAC_ENGINE=zcode FAC_ROLE=审查 FAC_WORKTREE=$SP/_tmp/wt-cut FAC_BRIEF=$SP/_tmp/factory/dcut2/brief.run.md FAC_TMO=60 FAC_BASE=main FAC_PROJECT_ROOT=$SP FAC_PROJECT=schedproj DRIVER_REMOTE_HOME=$DRH"
rm -rf _tmp/factory/swp1; mkdir -p _tmp/factory/swp1/out-zcode   # fac run 会先建好这件活的 out 目录，扫描的说明写在这里
env $senv FAC_OUT="$SP/_tmp/factory/swp1/out-zcode" PATH="$PB:$PATH" bash "$H/scripts/drivers/remote.sh" push > "$T/swpush" 2>&1; sw=$?
swtxt="$(cat _tmp/factory/swp1/out-zcode/remote-sweep.txt 2>/dev/null)"; swb=""
has "$swtxt" '远程 fh 残留：删 old1' && has "$swtxt" '留 rec：3 天内动过' && grep -q '留 use：工人进程 [0-9]* 还在' <<<"$swtxt" && has "$swtxt" '留 hel：主控机上有它的占用登记（在用，或待恢复）' && has "$swtxt" '留 dir：工作目录有没提交的改动' && has "$swtxt" '留 unp：工作目录的提交没推上裸仓库（或看不出）' && has "$swtxt" '删 onlyw' && grep -q '留 lnk：.*fac/out/lnk 是软链接，删下去会删到别处' <<<"$swtxt" && has "$swtxt" '留 sp ace：名字不像活名' && has "$swtxt" '删材料分支 fac/mat-old' && has "$swtxt" "删分支 br2（提交 $csha 主控机仓库里有）" && has "$swtxt" '留分支 br1：还有结果目录记着它' || swb="${swb} 第2处;"
[ ! -e "$DRH/fac/out/old1" ] && [ ! -e "$DRH/fac/work/old1" ] && [ ! -e "$DRH/fac/work/onlyw" ] || swb="${swb} 第3处;"
for d in out/rec out/use out/hel out/dir work/dir out/unp work/unp "out/sp ace" out/-weird out/br1job; do [ -d "$DRH/fac/$d" ] || swb="${swb} 第4处;"; done
[ -L "$DRH/fac/out/lnk" ] && [ -d "$T/elsewhere" ] || swb="${swb} 第5处;"
git --git-dir="$BG" rev-parse -q --verify refs/heads/fac/mat-old >/dev/null 2>&1 && swb="${swb} 第6处;"; git --git-dir="$BG" rev-parse -q --verify refs/heads/br2 >/dev/null 2>&1 && swb="${swb} 第6处;"
for b in main cutw fac/mat-new br1 ghost; do git --git-dir="$BG" rev-parse -q --verify "refs/heads/$b" >/dev/null 2>&1 || swb="${swb} 第7处;"; done
[ "$sw" = 0 ] || swb="${swb} 第8处;"
kill "$lfs0" 2>/dev/null; wait "$lfs1" 2>/dev/null; lfs2=$?; rm -f "$T/lfsin"; [ ! -d /proc ] || [ "$lfs2" = 143 ] || swb="${swb} 第9处;"   # 删前收掉了（没收，它等到输入关了才自己退，退出码是 0）
swd="$swb"; [ -n "$swb" ] && swb=1 || swb=0   # 哪处没对写进说明，退出码只看有没有
[ "$swb" = 0 ] || { echo "--20a push=$sw 哪处没对：$swd 助手退出码=$lfs2--"; cut -c1-300 "$T/swpush" | tail -15; ls "$DRH/fac/out" "$DRH/fac/work"; }
ok "派工前顺手扫远程：过期、没人在用、没占用登记、干净且都推上了的才删；没过期、在用、有占用、有改动、没推回、名字带空格、软链接的都留并说一句；过期材料分支删，作者分支没有对应目录、过期、提交主控机有才删 $swtxt" $swb
kill "$upid" 2>/dev/null; rm -f "$lhel"; rm -rf "$DRH/fac/out" "$DRH/fac/work" _tmp/factory/swp1 "$T/elsewhere"
for b in fac/mat-new br1 ghost; do git --git-dir="$BG" update-ref -d "refs/heads/$b"; done; true

# 一闪而过的进程正好停在目录里不算有人在用，一直在的算（负向核对：busy 看到就算、不隔一下再看，第一条红）；没有 /proc 就用 lsof，两样都没有算看不清、留着（负向核对：查不了当没人用，后两条红）
BTXT="$(sed -n "/^IFS= read -r -d '' GUARD/,/^EOG$/p" "$H/scripts/drivers/remote.sh" | sed '1d;$d')"; bw="$T/busyw"; mkdir -p "$bw"; ln -s "$bw" "$T/busyl"
bsy() { { printf '%s\n' "$BTXT" "${1:-}"; echo 'busy /nonexistent "$BW"'; } | BW="$T/busyl" bash; }   # 路径经过软链接（家目录是软链接的机器）也认得出
(cd "$bw" && exec sleep 0.5) & bp=$!; b1="$(bsy)"; r1=$?; wait "$bp"; (cd "$bw" && exec sleep 30) & bp=$!; sleep 0.1; b2="$(bsy)"; r2=$?; 
b3="$(bsy 'cwds() { return 1; }')"; r3=$?; r4=0
if command -v lsof >/dev/null 2>&1; then b4="$(bsy "$(printf '%s\n' "$BTXT" | sed -n '/^cwds() {/,/esac; }$/p' | sed 's#-d /proc/self#-d /no-proc#')")"; r4=$?; has "$b4" 'sleep 30' || r4=1; fi
kill "$bp"; wait "$bp" 2>/dev/null; rm -f "$T/busyl"
[ "$r3" = 0 ] && has "$b3" '看不清有没有进程在用' && [ "$r4" = 0 ] && [ "$r1" = 1 ] && [ -z "$b1" ] && [ "$r2" = 0 ] && has "$b2" '有进程的工作目录在里面（' && has "$b2" 'sleep 30'; r=$?; [ $r = 0 ] || echo "--20a2 路过=$r1 [$b1] 在用=$r2 [$b2] 看不清=$r3 [$b3] lsof=$r4 [${b4:-}]--"
ok "扫远程目录：一闪而过的进程不算有人在用，一直停在里面的算，报出是哪个进程；没有 /proc 用 lsof 查，查不了的留着" $r; rm -rf "$bw"

# 20c. 删远程活的目录只走一处核对（GUARD 里的 delok/rmdel/rmtmp/rmjob）+ 顺手扫的几样，审查 c3r 的五组复现各成一条：
#      ① 从 ~/fac 到目标哪一级是软链接都不删（以前 rmtmp 先删后验：out/<活名> 链到别处，别处的 tmp/KEEP 被删；rmjob 只验活名那一级：out 链到 ~/fac、活名叫 <项目>.git，
#      裸仓库被删）；② 工作目录里被忽略的文件也算没取回的：_tmp/evidence、非依赖缓存的都留并报出来，只有 node_modules、__pycache__ 这类才删；
#      ③ 候选分支的提交要被主控机的有效引用包含：commit-tree 造的游离提交推成裸仓库的分支，主控机对象库里有、没有引用包含，不删；
#      ④ 远程 out/<活名>/fac-ctl 记主控机编号（push 写，随机生成、不写机器名）：别的主控机派的不碰，没有标记的老目录不满 14 天不动；
#      ⑤ 结果目录记了短临时目录（路径太长时 /tmp/fac-<uid>/<活名>）的，destroy 连它一起清；记的不是这一种写法、那一级是软链接的都不删（只碰自己建的那一件活的目录）；
#      ⑥ 顺手扫的远程命令最长 60 秒（FAC_SSH_TIMEOUT 再大也是 60），装死超时也不影响派工
#      （负向核对：① delok 不逐级查软链接、rmtmp 不先验结果目录，两处 KEEP 被删，红；② sweep_dirs 不问 --ignored，evi、ign 被删，红；③ 候选还用 cat-file -e，ghost2 被删，红；
#       ④ sweep 不看 fac-ctl，oth、old4 被删，红；push 不写 fac-ctl，swp2 的标记核对红；⑤ rmjob 不先读 tmpdir，短目录还在，红；⑥ 两条命令还用 T_SSH，日志里是 timeout 300，红）
GTXT="$(sed -n "/^IFS= read -r -d '' GUARD/,/^EOG$/p" "$H/scripts/drivers/remote.sh" | sed '1d;$d')"   # GUARD 原样取出来，在假家目录里直接调（审查就是这么复现的）
gsh() { { printf '%s\n' "$GTXT" "$@"; } | HOME="$DRH" bash; }
dsh() { local da="$1"; shift; env $senv "$@" PATH="$PB:$PATH" bash "$H/scripts/drivers/remote.sh" $da > "$T/c3out" 2>&1; }   # dsh <动作> 变量=值…：senv 后面的同名变量盖过它（换活名用）
X20="$T/x20c"; mkdir -p "$X20/tmp" "$DRH/fac/out" "$DRH/fac/schedproj.git"; echo KEEP > "$X20/tmp/KEEP"
ln -s "$X20" "$DRH/fac/out/symj"; gsh 'rmtmp symj; r=$?; echo "WHY=$DELWHY"; exit $r' > "$T/c1"; c1=$?
[ "$c1" != 0 ] && [ -f "$X20/tmp/KEEP" ] && has "$(cat "$T/c1")" 'fac/out/symj 是软链接'; wa=$?
rm "$DRH/fac/out/symj"; rmdir "$DRH/fac/out"; echo K > "$DRH/fac/schedproj.git/KEEP"; ln -s "$DRH/fac" "$DRH/fac/out"
gsh 'rmjob schedproj.git; r=$?; echo "WHY=$DELWHY"; exit $r' > "$T/c2"; c2=$?; [ "$c2" != 0 ] && [ -f "$DRH/fac/schedproj.git/KEEP" ] && has "$(cat "$T/c2")" 'fac/out 是软链接'; wb=$?
dsh "destroy files" FAC_JOB=schedproj.git FAC_OUT="$SP/_tmp/factory/swp2/out-zcode"; c3=$?; [ "$c3" != 0 ] && [ -f "$DRH/fac/schedproj.git/KEEP" ] && has "$(cat "$T/c3out")" '远程目录没删'; wc=$?
rm "$DRH/fac/out"; mkdir -p "$DRH/fac/out/race/o" "$X20/race"; echo KEEP > "$X20/race/KEEP"   # 核完到删之间 out 被换成链到别处的软链接：不删、说没删掉（负向核对：rmdel 还按整条路径 rm -rf，别处的 KEEP 被删，红）
gsh 'eval "delok0() $(declare -f delok | sed 1d)"; delok() { delok0 "$@" || return; mv "$HOME/fac/out" "$HOME/fac/out.real"; ln -s '"'$X20'"' "$HOME/fac/out"; }; rmdel out race; r=$?; echo "WHY=$DELWHY"; exit $r' > "$T/c4" 2>&1; c4=$?
[ "$c4" != 0 ] && [ -f "$X20/race/KEEP" ] && [ -d "$DRH/fac/out.real/race" ] && has "$(cat "$T/c4")" '核完以后目录被换过'; wr=$?
rm "$DRH/fac/out"; rm -rf "$DRH/fac/out.real"; mkdir -p "$DRH/fac/out"
LJ="tmplong-xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx"; SO="$DRH/fac/out/$LJ"; ST="/tmp/fac-$(id -u)/$LJ"; SWO="FAC_OUT=$SP/_tmp/factory/swp2/out-zcode"
hadst=0; [ -d "${ST%/*}" ] || hadst=1   # /tmp/fac-<uid> 本来没有的是这次建的，用完拆掉
mkdir -p "$SO/o" "$DRH/fac/work/$LJ" "$ST" 2>/dev/null && echo KEEP > "$ST/KEEP" && printf '%s\n' "$ST" > "$SO/tmpdir"; e0=$?
dsh "destroy files" FAC_JOB="$LJ" "$SWO"; e1=$?
[ "$e0" = 0 ] && [ "$e1" = 0 ] && [ ! -e "$SO" ] && [ ! -e "$DRH/fac/work/$LJ" ] && [ ! -e "$ST" ]; we=$?
mkdir -p "$SO/o" "$DRH/fac/work/$LJ" "$X20/else"; echo KEEP > "$X20/else/KEEP"; printf '%s\n' "$X20/else" > "$SO/tmpdir"   # 记的不是那一种写法：都不删
dsh "destroy files" FAC_JOB="$LJ" "$SWO"; e2=$?
[ "$e2" != 0 ] && [ -d "$SO" ] && [ -d "$DRH/fac/work/$LJ" ] && [ -f "$X20/else/KEEP" ] && has "$(cat "$T/c3out")" 'tmpdir 记的不是'; wf=$?
printf '%s\n' "$ST" > "$SO/tmpdir"; ln -sfn "$X20" "$ST"   # 短目录那一级是软链接：都不删
dsh "destroy files" FAC_JOB="$LJ" "$SWO"; e3=$?
[ "$e3" != 0 ] && [ -f "$X20/tmp/KEEP" ] && [ -d "$SO" ] && has "$(cat "$T/c3out")" '里有软链接'; wg=$?
rm -f "$ST"; [ "$hadst" = 1 ] && rmdir "${ST%/*}" 2>/dev/null; rm -rf "$SO" "$DRH/fac/work/$LJ"
[ "${wa}${wb}${wc}${we}${wf}${wg}${wr}" = 0000000 ]; r=$?; [ $r = 0 ] || { echo "--20c 删目录核对 活名级软链=$wa out链到fac=$wb destroy=$wc 短目录=$we 记错=$wf 短目录软链=$wg 中途换目录=$wr--"; cut -c1-260 "$T/c1" "$T/c2" "$T/c4" "$T/c3out"; }
ok "删远程活的目录只走一处核对：~/fac 到目标哪一级是软链接都不删、说清哪一级（rmtmp、rmjob、destroy files），核完到删之间被换掉也不删错；登记过短临时目录的一起清，记的不是那一种写法、那一级是软链接的都不删" $r

# 20d. 停远程活：活名带命令行记号的，直接调驱动也不收、不执行；老版本派的活没有令牌、又不理 TERM 的，停到真没了才算停干净；不沿用环境里别人的令牌
#      （负向核对：去掉驱动入口那条 case，inj 被建出来，红；leftpids 换回 scanpids，进程还在却退 0，红；去掉开头清空令牌那句，旁人的进程被停，红）
rm -f "$DRH/inj"; dsh poll FAC_JOB='x$(touch inj)' FAC_OUT="$T/injo"; a=$?; dsh "destroy stop" FAC_JOB='x$(touch inj)' FAC_OUT="$T/injo"; b=$?; [ "$a" = 2 ] && [ "$b" = 2 ] && [ ! -e "$DRH/inj" ] && [ ! -e inj ]; wa=$?
mkdir -p "$DRH/fac/out/notok"; bash -c 'trap "" TERM; while :; do sleep 0.2; done' & np=$!; echo $np > "$DRH/fac/out/notok/worker.pid"
FAC_RUN_TOKEN="sc20d-$$" sleep 120 & op=$!; sleep 0.3
dsh "destroy stop" FAC_JOB=notok FAC_RUN_TOKEN="sc20d-$$" FAC_OUT="$T/injo"; a=$?; np_st="$(ps -o stat= -p $np 2>/dev/null)"; case "$np_st" in ''|Z*) wb=0;; *) wb=1;; esac; [ "$a" = 0 ] || wb=2
kill -0 $op 2>/dev/null; wc=$?; kill -9 $np $op 2>/dev/null; wait $np $op 2>/dev/null; rm -rf "$DRH/fac/out/notok" "$T/injo"
[ "$wa$wb$wc" = 000 ]; r=$?; [ $r = 0 ] || { echo "--20d 活名=$wa 没令牌的停净=$wb 旁人的没动=$wc--"; cat "$T/c3out"; }
ok "停远程活：带命令行记号的活名驱动也不收；没令牌又不理 TERM 的停到真没了才算停；环境里别人的令牌不沿用" $r

# 20d2. 工人自己起的浏览器、服务不带令牌：停活时按工作目录认得出；目录已经删了还在跑的，删目录时、下次派活前停掉；别的活的不动（2026-12-15：一个无头浏览器留在删掉的目录里占了 6.5 个核一小时四十多分钟）
#       （负向核对：scanpids 去掉按目录认的那句，第一半红；reapgone 直接返回，第二半红；去掉“已删”的判断，别的活的进程被停，红）
for x in cwdj othj; do mkdir -p "$DRH/fac/work/$x/sub" "$DRH/fac/out/$x"; done
p1="$(cd "$DRH/fac/work/cwdj/sub" && { env -u FAC_RUN_TOKEN sleep 300 >/dev/null 2>&1 & echo $!; })"; p2="$(cd "$DRH/fac/work/othj" && { sleep 300 >/dev/null 2>&1 & echo $!; })"
dead() { local s; s="$(ps -o stat= -p "$1" 2>/dev/null)"; case "$s" in ''|Z*) return 0;; esac; return 1; }
dsh "destroy stop" FAC_JOB=cwdj FAC_OUT="$T/injo2"; a=$?; dead "$p1"; b=$?; dead "$p2" && c=1 || c=0
d=0; if [ -d /proc/self ]; then
  p3="$(cd "$DRH/fac/work/cwdj/sub" && { sleep 300 >/dev/null 2>&1 & echo $!; })"; rm -rf "$DRH/fac/work/cwdj"; gsh 'reapgone' > "$T/o"; dead "$p3" && has "$(cat "$T/o")" '停掉 1 个进程' || d=1; dead "$p2" && d=2; kill -9 "$p3" 2>/dev/null
  mkdir -p "$DRH/fac/work/othj/build"; p4="$(cd "$DRH/fac/work/othj/build" && { sleep 300 >/dev/null 2>&1 & echo $!; })"; rm -rf "$DRH/fac/work/othj/build"; mkdir "$DRH/fac/work/othj/build"; gsh 'reapgone' > "$T/o"; dead "$p4" && d=3; kill -9 "$p4" 2>/dev/null; fi   # 子目录重建过、活的目录还在：不动
kill -9 "$p1" "$p2" 2>/dev/null; rm -rf "$DRH/fac/work/cwdj" "$DRH/fac/work/othj" "$DRH/fac/out/cwdj" "$DRH/fac/out/othj" "$T/injo2"
[ "$a$b$c$d" = 0000 ]; r=$?; [ $r = 0 ] || { echo "--20d2 停=$a 按目录认=$b 旁人的没动=$c 已删的=$d--"; cat "$T/c3out" "$T/o"; }
ok "工人自己起的、不带令牌的进程：停活时按工作目录停掉；工作目录已经删了还在跑的也停；别的活的不动" $r

ref4="$T/ref4"; : > "$ref4"; touch_rel -345600 "$ref4"; ref20="$T/ref20"; : > "$ref20"; touch_rel -1728000 "$ref20"   # 4 天前（过了 3 天、没过 14 天）、20 天前
OTHER=fedcba9876543210
mkout2() { mkdir -p "$DRH/fac/out/$1/o"; echo x > "$DRH/fac/out/$1/o/stdout.txt"; [ -z "${2:-}" ] || printf 'FAC_CTL=%s\nFAC_AT=1\n' "$2" > "$DRH/fac/out/$1/fac-ctl"; }
age2() { find "$1" -type f -exec touch -r "$2" {} + 2>/dev/null; }
rm -rf "$DRH/fac/out" "$DRH/fac/work"
mkout2 evi "$MYCTL"; mkwork evi; mkdir -p "$DRH/fac/work/evi/_tmp/evidence"; echo 重要 > "$DRH/fac/work/evi/_tmp/evidence/important.txt"; age2 "$DRH/fac/out/evi" "$ref4"; age2 "$DRH/fac/work/evi" "$ref4"   # 证据没取回：留
mkout2 ign "$MYCTL"; mkwork ign; echo 秘密 > "$DRH/fac/work/ign/secret.log"; printf 'secret.log\n' >> "$DRH/fac/work/ign/.git/info/exclude"; age2 "$DRH/fac/out/ign" "$ref4"; age2 "$DRH/fac/work/ign" "$ref4"   # 被忽略的非依赖缓存：留
mkout2 dep "$MYCTL"; mkwork dep; mkdir -p "$DRH/fac/work/dep/node_modules/x" "$DRH/fac/work/dep/__pycache__"; echo a > "$DRH/fac/work/dep/node_modules/x/a"; echo b > "$DRH/fac/work/dep/__pycache__/b.pyc"; printf 'node_modules/\n__pycache__/\n' >> "$DRH/fac/work/dep/.git/info/exclude"; age2 "$DRH/fac/out/dep" "$ref4"; age2 "$DRH/fac/work/dep" "$ref4"   # 只有依赖缓存：删
mkout2 oth "$OTHER"; mkwork oth; age2 "$DRH/fac/out/oth" "$ref20"; age2 "$DRH/fac/work/oth" "$ref20"   # 别的主控机派的：留
mkout2 old4; echo 任务 > "$DRH/fac/out/old4/brief.run.md"; mkwork old4; age2 "$DRH/fac/out/old4" "$ref4"; age2 "$DRH/fac/work/old4" "$ref4"   # 没有标记、4 天：留
mkout2 misc; age2 "$DRH/fac/out/misc" "$ref20"   # 没有标记、也没有派工留下的文件（别人自己放的）、20 天：留（负向核对：不问 ours，misc 被删，红）
mkout2 old20; echo 任务 > "$DRH/fac/out/old20/brief.run.md"; mkwork old20; age2 "$DRH/fac/out/old20" "$ref20"; age2 "$DRH/fac/work/old20" "$ref20"   # 没有标记、20 天、干净：删
mkout2 badm; mkwork badm; echo 乱写 > "$DRH/fac/out/badm/fac-ctl"; age2 "$DRH/fac/out/badm" "$ref20"; age2 "$DRH/fac/work/badm" "$ref20"   # 标记读不出：留
gsha3="$(git -C _tmp/wt-cut commit-tree "$csha^{tree}" -p "$csha" -m 游离提交 2>/dev/null)"   # 游离提交：主控机对象库里有，没有任何引用包含
git -C _tmp/wt-cut push -q "$BG" "$gsha3:refs/heads/ghost2" 2>/dev/null; touch_rel -400000 "$BG/refs/heads/ghost2"
git --git-dir="$BG" update-ref refs/heads/br3 "$csha"; touch_rel -400000 "$BG/refs/heads/br3"   # 正向对照：提交被主控机的分支包含，删
git --git-dir="$BG" update-ref refs/heads/br4 "$csha"; git --git-dir="$BG" worktree add -q "$T/extwt" br4 2>/dev/null; touch_rel -400000 "$BG/refs/heads/br4"   # 裸仓库挂在别处的工作树正检出它：留（负向核对：不问 worktree list，br4 被删，红）
rm -rf _tmp/factory/swp2; mkdir -p _tmp/factory/swp2/out-zcode
env $senv FAC_JOB=swp2 "$SWO" SSH_LOG_TIMEOUT="$T/swtmo" PATH="$PB:$PATH" bash "$H/scripts/drivers/remote.sh" push > "$T/sw2push" 2>&1; sw2=$?
sw2txt="$(cat _tmp/factory/swp2/out-zcode/remote-sweep.txt 2>/dev/null)"
has "$sw2txt" '留 evi：工作目录里有 _tmp/evidence（证据没取回）' && [ -f "$DRH/fac/work/evi/_tmp/evidence/important.txt" ] && has "$sw2txt" '留 ign：工作目录里有被忽略的文件没取回：secret.log' && [ -f "$DRH/fac/work/ign/secret.log" ] && has "$sw2txt" '删 dep' && [ ! -e "$DRH/fac/out/dep" ] && [ ! -e "$DRH/fac/work/dep" ]; wh=$?
[ -n "$gsha3" ] && ! has "$sw2txt" '删分支 ghost2' && git --git-dir="$BG" rev-parse -q --verify refs/heads/ghost2 >/dev/null 2>&1 && has "$sw2txt" "删分支 br3（提交 $csha" && has "$sw2txt" '留分支 br4：裸仓库挂着的工作树正检出它' && git --git-dir="$BG" rev-parse -q --verify refs/heads/br4 >/dev/null 2>&1; wi=$?
has "$sw2txt" "留 oth：是别的主控机（${OTHER}）派的" && [ -d "$DRH/fac/out/oth" ] && has "$sw2txt" '留 old4：没有标记的老目录，14 天内动过' && [ -d "$DRH/fac/out/old4" ] && has "$sw2txt" '删 old20' && [ ! -e "$DRH/fac/out/old20" ] && ! has "$sw2txt" '删 badm' && has "$sw2txt" '留 misc：没有标记，也没有派工留下的文件' && [ -f "$DRH/fac/out/misc/o/stdout.txt" ]; wj=$?
[ "$sw2" = 0 ] && [ "$(head -1 "$DRH/fac/out/swp2/fac-ctl" 2>/dev/null)" = "FAC_CTL=$MYCTL" ] && grep -q '^FAC_AT=[0-9]' "$DRH/fac/out/swp2/fac-ctl"; wk=$?   # push 把自己这台主控机的标记写进了这件活的结果目录
[ "${wh}${wi}${wj}${wk}" = 0000 ]; r=$?; [ $r = 0 ] || { echo "--20c 扫残留 被忽略=$wh 游离提交=$wi 主控标记=$wj 写标记=$wk push=$sw2--"; cut -c1-260 "$T/sw2push" | tail -12; ls "$DRH/fac/out" "$DRH/fac/work"; }
ok "顺手扫：被忽略的文件也算没取回的（_tmp/evidence、非依赖缓存的留并报出来，只有 node_modules、__pycache__ 这类才删）；只删自己这台主控机派的（fac-ctl 标记，push 写），别的主控机派的不碰，没有标记的老目录不满 14 天不动、没有派工留下的文件的不动；候选分支的提交要被主控机的有效引用包含，游离提交不删，裸仓库挂着的工作树正检出的也不删。$sw2txt" $r
# 派工时说给人听的那份：删了的逐条说，留下的多于 3 个收成一行（一台机器常年躺着几十个老目录，每派一件都列一遍，要紧的话就被刷没了）
{ for i in 1 2 3 4; do echo "远程 fh 残留：留 o${i}：没有标记的老目录，14 天内动过"; done; echo "远程 fh 残留：删 old1"; echo "远程 fh 残留：留 use：工人进程 17 还在"; } > "$T/swsay"
( eval "$(sed -n '/^sweep_say() {/,/^  END/p' "$H/scripts/fac")"; sweep_say "$T/swsay"; echo ==; sed -n 1,2p "$T/swsay" > "$T/swsay2"; sweep_say "$T/swsay2" ) > "$T/swsayo" 2>&1
[ "$(cat "$T/swsayo")" = "远程 fh 残留：删 old1
远程 fh 残留：留着 5 个没删（没有标记的老目录 4、工人进程还在 1），明细在 driver-push.log
==
远程 fh 残留：留 o1：没有标记的老目录，14 天内动过
远程 fh 残留：留 o2：没有标记的老目录，14 天内动过" ]; r=$?; [ $r = 0 ] || cat "$T/swsayo"
ok "派工时说远程残留：删了的逐条说，留着的多于 3 个收成一行、写各种原因几个" $r
[ "$sw2" = 0 ] && grep -qE '(^|[/ ])timeout 60 ssh ' "$T/swtmo" && ! grep -qE '(^|[/ ])timeout 300 ' "$T/swtmo"; wm=$?
env $senv FAC_JOB=swp2 "$SWO" SSH_HANG_SWEEP=1 FAC_SSH_TIMEOUT=2 PATH="$PB:$PATH" bash "$H/scripts/drivers/remote.sh" push > "$T/sw3push" 2>&1; sw3=$?
[ "$sw3" = 0 ] && has "$(cat "$T/sw3push")" '顺手扫 fh 没扫成（2 秒内没返回（超时）），不影响派工' && [ -f "$DRH/fac/out/swp2/pushed" ]; wn=$?
[ "${wm}${wn}" = 00 ]; r=$?; [ $r = 0 ] || { echo "--20c 扫描上限 60秒=${wm} 装死=${wn}（rc=${sw3}）--"; cat "$T/swtmo" | cut -c1-80; tail -5 "$T/sw3push" | cut -c1-240; }
ok "顺手扫的远程命令最长 60 秒（FAC_SSH_TIMEOUT 缺省 300 也是 60），装死到点算没扫成，不影响派工" $r
rm -rf "$DRH/fac/out" "$DRH/fac/work" _tmp/factory/swp2 "$X20"; rm -f "$CF/ctl-id"; git --git-dir="$BG" worktree remove --force "$T/extwt" 2>/dev/null; for b in ghost2 br3 br4; do git --git-dir="$BG" update-ref -d "refs/heads/$b" 2>/dev/null; done; true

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
# 19j. 没钉场所时重派保护拦下 push（远程分支头不在本机分支里、内容也和本机不同，比过内容才拦的）：不冷却、不换处，照驱动的退出码非零退出，远程提交不被盖掉，
#      已取回、留在本机 refs/fac/活名。被拦的这一轮没启动过工人，它自己的占用释放（以前标保留又不过期，名额一直占着）；丢弃命令留在 out 目录
#      （负向核对：退回“push 失败就冷却、重选”，场所换了、有冷却记录，这条红；退回“被拦的占用标保留”，这条也红）
lhead="$(git -C _tmp/wt-cut rev-parse HEAD)"; git -C _tmp/wt-cut commit -q --allow-empty -m 本机分叉-19j   # 本机和远程各走一步，远程头拉不回
rsha2="$(remake_drec remote-only-2)"
printf 'fh host fh\nf2 host f2\n' > "$CF/places"; rm -rf "$CF/probe" "$CF/leases/cooldowns"; busy_local
DRIVER_REMOTE_HOME="$DRH" PCLI_ZCODE=yes PATH="$PB:$PATH" FAC_DRIVER_POLL=0.1 FAC_QUEUE_MAX=3 FAC_QUEUE_POLL=0.2 "$H/scripts/compat/timeout" 60 bash "$F" run zcode drec _tmp/wt-cut 60 审查 > "$T/reprot" 2>&1; b=$?
free_local
[ "$b" != 0 ] && [ "$b" != 75 ] && has "$(cat "$T/reprot")" '重派保护' && has "$(cat "$T/reprot")" '占用已释放；不冷却、不换处' && ! has "$(cat "$T/reprot")" '重选' && [ "$(grep -c '^场所：' _tmp/factory/drec/out-zcode/placement.txt)" = 1 ] && ! heldlease && ! find "$CF/leases/cooldowns" -type f 2>/dev/null | grep -q . && [ "$(git --git-dir="$DRH/fac/schedproj.git" rev-parse cutw 2>/dev/null)" = "$rsha2" ] && [ "$(git -C _tmp/wt-cut rev-parse refs/fac/drec 2>/dev/null)" = "$rsha2" ] && [ -s _tmp/factory/drec/out-zcode/discard.env ]; rc19j=$?
[ "$rc19j" = 0 ] || { echo "--19j fac=$b--"; cat "$T/reprot"; cat _tmp/factory/drec/out-zcode/placement.txt 2>&1; ls "$CF/leases" "$CF/leases/cooldowns" 2>&1; }
ok "没钉场所时重派保护拦下 push（内容真不同）：不冷却、不换处，照实非零退出，远程提交不被盖掉、留在本机 refs/fac；这轮没启动过工人，占用释放" $rc19j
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
rcmd="$(awk '/^  env FAC_/ && /remote\.sh/ && / pull$/ {x=$0} END{print x}' "$T/o")"
[ "$a" != 0 ] && [ "$a" != 124 ] && [ -d "$DRH/fac/work/drk" ] && [ -n "$lfk" ] && [ -n "$c3" ] && [ -n "$rcmd" ] && has "$rcmd" 'FAC_RECOVER=1' && has "$rcmd" 'FAC_SAVE_WIP=1' && has "$rcmd" "FAC_LEASE_FILE=$(shq "$lfk")"; rc19k1=$?
DRIVER_REMOTE_HOME="$DRH" PATH="$PB:$PATH" bash -c "$rcmd" > "$T/rk" 2>&1; r=$?
wipk="$(cat _tmp/factory/drk/out-zcode/fac-wip.sha 2>/dev/null)"
[ "$r" = 0 ] && has "$(cat "$T/rk")" '恢复完成' && [ -n "$wipk" ] && git -C _tmp/wt-cut merge-base --is-ancestor "$c3" HEAD 2>/dev/null && git -C _tmp/wt-cut merge-base --is-ancestor "$wipk" HEAD 2>/dev/null && [ "$(git -C _tmp/wt-cut show "HEAD:left.txt" 2>/dev/null)" = uncommitted ] && [ ! -d "$DRH/fac/work/drk" ] && [ ! -e "$lfk" ]; rc19k2=$?
[ "$rc19k2" = 0 ] || { echo "--19k fac=$a recover=$r c3=$c3 wip=$wipk--"; cat "$T/o" | tail -8; cat "$T/rk"; ls "$CF/leases" 2>&1; }
ok "拉回超时留下的保留占用：打的恢复命令带 FAC_RECOVER=1、FAC_SAVE_WIP=1 和登记文件；远程目录还在" $rc19k1
ok "照恢复命令原样执行：3 个提交和没进提交的改动都回本机，核对过了才删远程目录、释放占用" $rc19k2

# 19k2. 中文路径回归：工作树在含中文子目录下时，恢复命令里的 %q 转义照样能严格核对、原样执行
#      （负向核对：断言拿中文路径原文直接比，或提取仍要求 pull 前没有转义尾巴，这条红）
git worktree add -q "_tmp/中文工作树" -b cncut 2>/dev/null || git worktree add -q "_tmp/中文工作树"
FSIM="$T/中文工厂"; mkdir -p "$FSIM"; cp -a "$H/scripts" "$H/assets" "$H/references" "$H/.agents" "$FSIM/" 2>/dev/null; cp "$H/SKILL.md" "$FSIM/SKILL.md"; FC="$FSIM/scripts/fac"
mkdir -p _tmp/factory/drkc; printf '# 任务\n资源：cpu=0.5 mem=1。\n' > _tmp/factory/drkc/brief.md
DRIVER_REMOTE_HOME="$DRH" PCLI_ZCODE=yes PATH="$PB:$PATH" FAC_DRIVER_POLL=0.1 FAC_HOST=fh FAC_XFER_TIMEOUT=2 RSYNC_HANG=/drkc/o/ "$H/scripts/compat/timeout" 90 bash "$FC" run zcode drkc "_tmp/中文工作树" 60 调研 > "$T/o" 2>&1; a=$?
lfc="$(python3 - "$H" <<'PYLFC'
import sys
sys.path.insert(0,sys.argv[1]+"/scripts")
import placing
r=placing.find_lease("fh","schedproj","drkc","zcode")
print(r["file"] if r else "")
PYLFC
)"
ccn="$(git -C "$DRH/fac/work/drkc" rev-parse HEAD 2>/dev/null)"
rcmdc="$(awk '/^  env FAC_/ && /remote\.sh/ && / pull$/ {x=$0} END{print x}' "$T/o")"
[ "$a" != 0 ] && [ "$a" != 124 ] && [ -d "$DRH/fac/work/drkc" ] && [ -n "$lfc" ] && [ -n "$ccn" ] && [ -n "$rcmdc" ] && has "$rcmdc" 'FAC_RECOVER=1' && has "$rcmdc" 'FAC_SAVE_WIP=1' && has "$rcmdc" "FAC_LEASE_FILE=$(shq "$lfc")" && has "$rcmdc" "FAC_WORKTREE=$(shq "$SP/_tmp/中文工作树")"; rc19k3=$?
DRIVER_REMOTE_HOME="$DRH" PATH="$PB:$PATH" bash -c "$rcmdc" > "$T/rkc" 2>&1; r=$?
wipc="$(cat _tmp/factory/drkc/out-zcode/fac-wip.sha 2>/dev/null)"
[ "$r" = 0 ] && has "$(cat "$T/rkc")" '恢复完成' && [ -n "$wipc" ] && git -C "_tmp/中文工作树" merge-base --is-ancestor "$ccn" HEAD 2>/dev/null && git -C "_tmp/中文工作树" merge-base --is-ancestor "$wipc" HEAD 2>/dev/null && [ "$(git -C "_tmp/中文工作树" show "HEAD:left.txt" 2>/dev/null)" = uncommitted ] && [ ! -d "$DRH/fac/work/drkc" ] && [ ! -e "$lfc" ]; rc19k4=$?
[ "$rc19k3" = 0 ] && [ "$rc19k4" = 0 ] || { echo "--19k2 fac=$a recover=$r ccn=$ccn wip=$wipc--"; cat "$T/o" | tail -8; cat "$T/rkc"; ls "$CF/leases" 2>&1; }
ok "中文工作树路径：恢复命令按同一套 %q 转义严格核对，worktree/lease 都在命令里" $rc19k3
ok "中文工作树路径：照恢复命令原样执行，提交和未提交改动回本机后才删远程目录、释放占用" $rc19k4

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
rcmd="$(awk '/^  env FAC_/ && /remote\.sh/ && / pull$/ {x=$0} END{print x}' "$T/o")"
[ "$a" != 0 ] && [ "$a" != 124 ] && [ -d "$DRH/fac/work/drl" ] && [ -n "$lfl" ] && [ -n "$u3" ] && [ -n "$rcmd" ] && has "$rcmd" 'FAC_SAVE_WIP=1' && has "$(cat "$T/o")" 'push.rc=128' && has "$(cat "$T/o")" '重连后一条命令拉回' && ! git -C _tmp/wt-cut merge-base --is-ancestor "$u3" HEAD 2>/dev/null; rc19l1=$?
DRIVER_REMOTE_HOME="$DRH" PATH="$PB:$PATH" bash -c "$rcmd" > "$T/rl" 2>&1; r=$?
[ "$r" = 0 ] && has "$(cat "$T/rl")" '恢复完成' && git -C _tmp/wt-cut merge-base --is-ancestor "$u3" HEAD 2>/dev/null && [ ! -d "$DRH/fac/work/drl" ] && [ ! -e "$lfl" ]; rc19l2=$?
[ "$rc19l1" = 0 ] && [ "$rc19l2" = 0 ] || { echo "--19l fac=$a recover=$r u3=$u3--"; cat "$T/o" | tail -8; cat "$T/rl"; ls "$CF/leases" 2>&1; }
ok "runner 留下 push.rc=128：fac run 非零退出，远程目录还在、占用标保留、打恢复命令，提交没丢" $rc19l1
ok "照恢复命令执行：这一轮重推，3 个提交回本机，核对过了才删远程目录、释放占用" $rc19l2
# 19o. 正常收尾（这一轮没有 FAC_SAVE_WIP）时远程工作目录里还留着没进提交的改动：settle 的第②样照样管——先收成 WIP 拉回本机，核过了才删远程目录
#      （负向核对：settle 只在带 FAC_SAVE_WIP 时才看没进提交的东西，forgotten.txt 随目录一起没了、fac run 还退 0，这条红）。
#      参考资料 _ref/ 里有中文、带空格的文件名，也认得出是参考资料，不算没收干净（负向核对：grep 改回不认引号，远程目录和占用都留着，红）
cat > "$EN/zcode" <<'EZO'
#!/usr/bin/env bash
cd "$1" || exit 2
echo normal > committed.txt; git add committed.txt; git commit -qm normal-commit
echo left-behind > forgotten.txt
mkdir -p _ref; echo 参考 > "_ref/部署 说明.md"
echo done > "$3/stdout.txt"
EZO
chmod +x "$EN/zcode"; rm -rf "$CF/probe" "$CF/leases"
mkdir -p _tmp/factory/dro; printf '# 任务\n资源：cpu=0.5 mem=1。\n' > _tmp/factory/dro/brief.md
DRIVER_REMOTE_HOME="$DRH" PCLI_ZCODE=yes PATH="$PB:$PATH" FAC_DRIVER_POLL=0.1 FAC_HOST=fh "$H/scripts/compat/timeout" 90 bash "$F" run zcode dro _tmp/wt-cut 60 审查 > "$T/o" 2>&1; a=$?
[ "$a" = 0 ] && [ "$(git -C _tmp/wt-cut show HEAD:forgotten.txt 2>/dev/null)" = left-behind ] && has "$(git -C _tmp/wt-cut log -1 --format=%s)" '替工人保存' && [ ! -d "$DRH/fac/work/dro" ] && ! find "$CF/leases" -maxdepth 1 -type f ! -name .lock 2>/dev/null | grep -q .; rc19o=$?
[ "$rc19o" = 0 ] || { echo "--19o fac=$a--"; tail -6 "$T/o"; }
ok "正常收尾时远程还有没进提交的改动：也先收成 WIP 拉回本机，核过了才删远程目录、释放占用" $rc19o
# 19o2. 工人把 _ref/ 里的文件改名成产品文件、没提交：这是产品改动，不当参考资料放过，照样收回本机（负向核对：not_ref 不看改名那两格，远程目录删了、moved.txt 没回来，红）
cat > "$EN/zcode" <<'EZO2'
#!/usr/bin/env bash
cd "$1" || exit 2
mkdir -p _ref; echo 原来是参考 > _ref/old.txt; git add -f _ref/old.txt; git commit -qm ref-in; git mv _ref/old.txt moved.txt
echo done > "$3/stdout.txt"
EZO2
chmod +x "$EN/zcode"; rm -rf "$CF/probe" "$CF/leases"
mkdir -p _tmp/factory/dro2; printf '# 任务\n资源：cpu=0.5 mem=1。\n' > _tmp/factory/dro2/brief.md
DRIVER_REMOTE_HOME="$DRH" PCLI_ZCODE=yes PATH="$PB:$PATH" FAC_DRIVER_POLL=0.1 FAC_HOST=fh "$H/scripts/compat/timeout" 90 bash "$F" run zcode dro2 _tmp/wt-cut 60 调研 > "$T/o" 2>&1; a=$?
[ "$(git -C _tmp/wt-cut show HEAD:moved.txt 2>/dev/null)" = 原来是参考 ] || [ "$(git -C "$DRH/fac/work/dro2" show :moved.txt 2>/dev/null)" = 原来是参考 ]; rc19o2=$?
[ "$rc19o2" = 0 ] || { echo "--19o2 fac=$a--"; tail -6 "$T/o"; git -C _tmp/wt-cut log --oneline -4; }
ok "从参考资料改名出来的产品文件没提交：不当参考资料丢掉，收回本机或留在远程" $rc19o2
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
lfdhl="$(python3 - "$H" <<'PYHL2'
import sys,time
sys.path.insert(0,sys.argv[1]+"/scripts")
import placing
base={"kind":"worker","cpu":0.5,"mem":1,"pid":999999999,"proc_start":"","ts":time.time()-2400,"remote_pid":"","engine":"zcode","role":"审查","project":"schedproj","place":"fh","place_type":"host","conn":"fh","group":"","held":"拉回或清理失败，待恢复","held_ts":int(time.time())-1800}
with placing.lease_lock():
    p=placing.write_lease(dict(base,job="dhl",wt="/nowhere/wt-dhl",tmo="60"))
    placing.write_lease(dict(base,job="dhl2"))
print(p)
PYHL2
)"
bash "$F" health > "$T/h1" 2>&1; h1=$?; hh="$(cat "$T/h1")"
bash "$F" health --full > "$T/h1f" 2>&1; h1f=$?; hf="$(cat "$T/h1f")"
[ "$h1" = "$h0" ] && [ "$h1f" = "$h0" ] && has "$hh" '【要处理】保留的占用：dhl（zcode，审查）在 fh，保留了 30 分钟：拉回或清理失败，待恢复' && ! has "$hh" 'FAC_WORKTREE=' && \
  has "$hf" "$(shq 'FAC_WORKTREE=/nowhere/wt-dhl')" && \
  has "$hf" "$(shq "FAC_BRIEF=$SP/_tmp/factory/dhl/brief.run.md")" && \
  has "$hf" "$(shq 'FAC_TMO=60')" && \
  has "$hf" "$(shq 'FAC_BASE=main')" && \
  has "$hf" "$(shq 'FAC_RECOVER=1')" && \
  has "$hf" "$(shq 'FAC_SAVE_WIP=1')" && \
  has "$hf" "$(shq "FAC_LEASE_FILE=$lfdhl")" && \
  has "$hf" "$(shq "$H/scripts/drivers/remote.sh") pull" && \
  has "$hf" 'release --path'; a=$?
[ "$h1" = "$h0" ] && has "$hh" '保留的占用：dhl2（zcode，审查）在 fh，保留了 30 分钟' && has "$hf" '没有现成的拉回命令' && [ "$(printf '%s\n' "$hh" | grep -c '保留的占用：')" = 2 ]; b=$?
python3 - "$H" <<'PYHL3'
import sys
sys.path.insert(0,sys.argv[1]+"/scripts")
import placing
for x in placing.read_leases():
    if x.get("job") in ("dhl","dhl2"): placing.release_lease(x["file"])
PYHL3
bash "$F" health > "$T/h2" 2>&1; h2=$?; bash "$F" health --full > "$T/h2f" 2>&1; ! has "$(cat "$T/h2")" '保留的占用' && ! has "$(cat "$T/h2f")" '保留的占用' && [ "$h2" = "$h0" ]; c=$?
[ "$a" = 0 ] && [ "$b" = 0 ] || { echo "--19n health rc=${h0}/${h1}--"; grep -A3 '保留的占用' "$T/h1"; }
ok "fac health 默认一行列保留占用（哪件活、哪处、多久了、为什么），--full 给恢复命令（带 WIP、带登记文件），退出码不变" $a
ok "登记里没记工作树的保留占用：说清没有现成命令，给出释放办法；释放后不再列" $(( b + c ))

# 19n2. 照 fac health 打的恢复命令原样用 bash -c 跑（角色、活名、路径带中文，路径还带空格）：命令前面加 env，照抄真能跑起来
#      （负向核对：恢复命令不带 env，中文/空格让 %q 整段引起来，shell 当成命令名报 command not found，跑不通、收不干净）
rm -f "$CF/ext/remote.sh"
WTCN="$SP/_tmp/wt-中文 空间"; JOBCN="恢复-中文活"
git -C "$SP" worktree add -q -b factory/hfcn "$WTCN" || { rm -rf "$WTCN"; git -C "$SP" worktree prune 2>/dev/null; git -C "$SP" branch -qD factory/hfcn 2>/dev/null; git -C "$SP" worktree add -q -b factory/hfcn "$WTCN"; }
git -C "$WTCN" push -q "$DRH/fac/schedproj.git" "HEAD:refs/heads/factory/hfcn"
rm -rf "$DRH/fac/work/$JOBCN" "$DRH/fac/out/$JOBCN"
git clone -q "$DRH/fac/schedproj.git" "$DRH/fac/work/$JOBCN" -b factory/hfcn
mkdir -p "$DRH/fac/out/$JOBCN/o"
( cd "$DRH/fac/work/$JOBCN" && echo cn > cn.txt && git add cn.txt && git -c user.name=t -c user.email=t@t commit -qm cn && git push -q origin HEAD:refs/heads/factory/hfcn && echo left-cn > left-cn.txt )
cnsha="$(git -C "$DRH/fac/work/$JOBCN" rev-parse HEAD)"
lcn="$(python3 - "$H" "$SP" "$WTCN" "$JOBCN" <<'PYCN'
import sys,time
sys.path.insert(0,sys.argv[1]+"/scripts"); import placing
root,wt,job=sys.argv[2],sys.argv[3],sys.argv[4]
with placing.lease_lock():
    p=placing.write_lease({"kind":"worker","cpu":0.5,"mem":1,"pid":999999999,"proc_start":"","ts":time.time()-600,"remote_pid":"","job":job,"engine":"zcode","role":"审查","project":"schedproj","root":root,"wt":wt,"tmo":"60","place":"fh","place_type":"host","conn":"fh","group":"","held":"拉回或清理失败，待恢复","held_ts":int(time.time())-300})
print(p)
PYCN
)"
rcmd="$(bash "$F" health --full 2>/dev/null | awk '/^  env FAC_/ && /remote\.sh/ && / pull$/ {x=$0} END{print x}')"
( cd "$SP" && DRIVER_REMOTE_HOME="$DRH" PATH="$PB:$PATH" bash -c "$rcmd" ) > "$T/rcn.out" 2>&1; crc=$?
[ -n "$rcmd" ] && has "$rcmd" 'env FAC_PLACE_CONN=' && [ "$crc" = 0 ] && has "$(cat "$T/rcn.out")" '恢复完成' && git -C "$WTCN" merge-base --is-ancestor "$cnsha" HEAD 2>/dev/null && [ "$(git -C "$WTCN" show HEAD:left-cn.txt 2>/dev/null)" = left-cn ] && [ ! -d "$DRH/fac/work/$JOBCN" ] && [ ! -e "$lcn" ]; a=$?
[ "$a" = 0 ] || { echo "--19n2 rc=$crc lcn=$lcn rcmd=$rcmd--"; tail -12 "$T/rcn.out"; cat "$T/rcn.out" | head -5; }
git -C "$SP" worktree remove --force "$WTCN" 2>/dev/null; git -C "$SP" branch -qD factory/hfcn 2>/dev/null; git --git-dir="$DRH/fac/schedproj.git" update-ref -d refs/heads/factory/hfcn 2>/dev/null; rm -rf "$DRH/fac/work/$JOBCN" "$DRH/fac/out/$JOBCN" "$SP/_tmp/factory/$JOBCN"
ok "照 fac health 打的恢复命令原样 bash -c 跑（角色、活名、路径带中文、路径带空格）：env 让赋值生效，提交和没提交的改动都收回、占用释放" $a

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
[ $((c1-c0)) = 2 ] && tail -1 _tmp/factory/cost.jsonl | grep -q '"host":"fakebox:fb"' && ! find "$CF/leases" -maxdepth 1 -type f ! -name .lock | grep -q .; s2=$?
[ -s "$SSH_ARGS_LOG" ] && ! grep -vF -- "$OPT" "$SSH_ARGS_LOG" | grep -q . && ! grep -v ' fakehost ' "$SSH_ARGS_LOG" | grep -q . && grep -F -- "$OPT" "$SSH_ARGS_LOG" | grep -q 'git-receive-pack' && grep -F -- "$OPT" "$SSH_ARGS_LOG" | grep -q 'git-upload-pack' && grep -F -- "$OPT" "$SSH_ARGS_LOG" | grep -q 'base64'; s3=$?   # 每次调 ssh 都带这串选项、都连它给的主机名；git 推和取、驱动的 rsh 都在其中（git 自己还会加 -o SendEnv）
[ -s "$T/rsyncrsh" ] && ! grep -vF -- "$OPT" "$T/rsyncrsh" | grep -q . && ! grep -- ' -n ' "$T/rsyncrsh"; s4=$?
b=$([ "${s1}${s2}${s3}${s4}" = 0000 ]; echo $?)
[ "$a" = 0 ] && [ "$b" = 0 ]; rc16d=$?; [ $rc16d = 0 ] || { echo "--16d fac=$a 跑完=$s1 记账=$s2 ssh=$s3 rsync=$s4"; head -12 "$T/o"; tail -1 _tmp/factory/cost.jsonl | cut -c1-160; ls "$CF/leases"; echo "ssh 参数共 $(wc -l < "$SSH_ARGS_LOG" | tr -d ' ') 行，不带 connect 选项的："; grep -vnF -- "$OPT" "$SSH_ARGS_LOG" | cut -c1-200; echo "rsync："; head -3 "$T/rsyncrsh"; }
ok "只带 connect 的插件场所走仓库的 remote.sh：ssh、rsync、git 都用 connect 打的 ssh 选项；主体写 rc/cost（host 记 <类型>:<名>）并释放租约" $rc16d

# 16d2. 插件通道拉提交：打成一个包、限速取（几件活共用一条连接，直接取大包会冲断，同一台上别的活跟着掉线），包里只有本机没有的那截，取完两头都不留；
#       打不了包的退回直接取；怎么都取不回来的，说“还没取回本机”，不说“留在本机、没丢”（负向核对：pull_back 改回只有 git fetch，前半红；去掉 pbnone，后半红）
cp "$EN/zcode" "$T/zcode-16d2"; cat > "$EN/zcode" <<'E'
#!/usr/bin/env bash
cd "$1" || exit 2; echo "$3" > "big-$(basename "$(dirname "$3")").txt"; git add -A; git commit -qm 大截图
case "$3" in *bnd1*) b="$(git symbolic-ref --short HEAD)"; git checkout -q -b side; echo s > side.txt; git add side.txt; git commit -qm 旁支的活; git checkout -q "$b"; echo 暂存 > st.txt; git stash push -qu -m x; printf '.env\n' >> "$(git rev-parse --git-path info/exclude)"; echo k > .env;; esac
echo 报告 > "$3/stdout.txt"; echo 0 > "$3/rc"
E
chmod +x "$EN/zcode"; git worktree add -q _tmp/wt-bnd -b bndw 2>/dev/null
bnd() { mkdir -p "_tmp/factory/$1"; printf '# 任务\n资源：cpu=0.5 mem=1。\n' > "_tmp/factory/$1/brief.md"; : > "$T/rsargs"
  RSYNC_ARGS_LOG="$T/rsargs" DRIVER_REMOTE_HOME="$DRH" PCLI_ZCODE=yes PATH="$2:$PB:$PATH" FAC_DRIVER_POLL=0.1 FAC_HOST=fb bash "$F" run zcode "$1" _tmp/wt-bnd 60 调研 > "$T/o" 2>&1; }
bnd bnd1 "$PB"; a=$?; [ "$(git -C _tmp/wt-bnd log -1 --format=%s)" = 大截图 ] && grep -q -- '--bwlimit=1500.*bnd1/pull.bundle' "$T/rsargs"; b=$?; [ ! -e _tmp/factory/bnd1/out-zcode/pull.bundle ] && [ ! -e "$DRH/fac/out/bnd1" ]; c=$?
[ "$(git log -1 --format=%s refs/fac/bnd1-extra/side 2>/dev/null)" = 旁支的活 ] && git rev-parse -q --verify refs/fac/bnd1-extra/stash-2 >/dev/null && git show 'refs/fac/bnd1-extra/stash-2^3:st.txt' 2>/dev/null | grep -q 暂存 && grep -q 'side' _tmp/factory/bnd1/out-zcode/extra.txt && grep -q '没带回来：.env' _tmp/factory/bnd1/out-zcode/extra.txt && [ -z "$(git --git-dir="$DRH/fac/schedproj.git" for-each-ref refs/fac-extra)" ]; x=$?
ok "工人在远程另开的分支和 stash 删目录以前取回本机（refs/fac/<活名>-extra/），被 .gitignore 挡住的文件点名说一声" $x; [ $x = 0 ] || { echo "--16d2x--"; tail -15 "$T/o"; cat _tmp/factory/bnd1/out-zcode/extra.txt; git for-each-ref refs/fac; }
mkdir -p "$T/nofetch"; printf '#!/usr/bin/env bash\nfor x in "$@"; do case "$x" in fetch) exit 128;; esac; done\nexec %s "$@"\n' "$(command -v git)" > "$T/nofetch/git"; chmod +x "$T/nofetch/git"
h0="$(git -C _tmp/wt-bnd rev-parse HEAD)"; bnd bnd2 "$T/nofetch"; d=$?; has "$(cat "$T/o")" '还没取回本机' && ! has "$(cat "$T/o")" '没丢' && [ -d "$DRH/fac/work/bnd2" ] && [ "$(git -C _tmp/wt-bnd rev-parse HEAD)" = "$h0" ]; e=$?
[ "$a$b$c$e" = 0000 ] && [ "$d" != 0 ]; r=$?; [ $r = 0 ] || { echo "--16d2 跑=$a 打包限速=$b 不留包=$c 取不回=$d$e--"; tail -15 "$T/o"; cat "$T/rsargs"; }
ok "插件通道拉提交：打包、限速取回，两头不留包；取不回来照实说，远程那份留着" $r
cp "$T/zcode-16d2" "$EN/zcode"; chmod +x "$EN/zcode"; rm -rf "$CF/leases" "$DRH/fac/work/bnd2" "$DRH/fac/out/bnd2"; git worktree remove --force _tmp/wt-bnd 2>/dev/null; git branch -qD bndw 2>/dev/null

# 16e. 插件自带 driver：fac run 直接调它的七个动作，不走 remote.sh（一次 ssh、rsync 都不发）；主体照样写 rc/cost
#      （负向核对：有 driver 还走 remote.sh，ssh 参数日志会多出几行，红）
printf 'rh host fh\nfb fakesess sess-1\n' > "$CF/places"; printf 'zcode * 自动\ndevin * 自动\n' > "$CF/migrate"; printf 'code-to-fake-cloud=yes\nfake-as-machine=yes\n' > "$CF/policy"; rm -rf "$CF/probe" "$CF/leases"
mkdir -p _tmp/factory/pe; printf '# 任务\n资源：cpu=0.5 mem=1。\n' > _tmp/factory/pe/brief.md
: > "$SSH_ARGS_LOG"; : > "$T/rsyncrsh"; : > "$T/drvlog"; export FAKE_DRV_LOG="$T/drvlog"
c0=$(wc -l < _tmp/factory/cost.jsonl 2>/dev/null || echo 0); c0=${c0//[[:space:]]/}
PATH="$PB:$PATH" FAC_DRIVER_POLL=0.1 FAC_HOST=fb bash "$F" run devin pe _tmp/wt-pl 60 审查 > "$T/o" 2>&1; a=$?
c1=$(wc -l < _tmp/factory/cost.jsonl 2>/dev/null || echo 0); c1=${c1//[[:space:]]/}
[ "$a" = 0 ] && grep -q fakesess _tmp/factory/pe/out-devin/stdout.txt && [ "$(cat _tmp/factory/pe/out-devin/rc 2>/dev/null)" = 0 ] && [ $((c1-c0)) = 2 ] && tail -1 _tmp/factory/cost.jsonl | grep -q '"host":"fakesess:fb"' && ! find "$CF/leases" -maxdepth 1 -type f ! -name .lock | grep -q . && [ "$(grep -v '^probe ' "$T/drvlog" | sed 's/ conn=.*//' | tr '\n' ' ')" = 'push prepare start poll poll capabilities pull destroy ' ] && ! grep -q . "$SSH_ARGS_LOG" && ! grep -q . "$T/rsyncrsh"; b=$?
[ "$a" = 0 ] && [ "$b" = 0 ]; rc16e=$?; [ $rc16e = 0 ] || { echo "--16e fac=$a"; head -20 "$T/o"; cat "$T/drvlog"; }
ok "插件自带 driver：fac run 直接调它的七个动作，不走 remote.sh；主体写 rc/cost（host 记 <类型>:<名>）并释放租约" $rc16e
rm -rf "$CF/ext/places/fakesess"; printf 'rh host fh\n' > "$CF/places"

# 16e2. 心跳的进展数：往证据目录写、接着改已经改过的文件，都算在动（_tmp 被忽略、改动文件数不变）；什么都没写的不变
#       （负向核对：beat 不算证据目录，第二个数不变，红；不算 git diff，第三个数不变，红）
mkdir -p "$T/hb/wt/_tmp/evidence" "$T/hb/out/o"
(cd "$T/hb/wt" && git init -q && echo _tmp > .gitignore && echo a > f && git add -A && git -c user.name=t -c user.email=t@t commit -qm a && echo b >> f
  out="$T/hb/out"; eval "$(sed -n '/^beat() {/,/^}/p' "$H/scripts/drivers/remote-runner.sh")"
  beat; beat; echo 证据 > _tmp/evidence/e; beat; echo c >> f; beat)
read -r h1 h2 h3 h4 _ <<<"$(awk '{printf "%s ", $2 ":" $3}' "$T/hb/out/heartbeat")"
[ -n "$h4" ] && [ "$h1" = "$h2" ] && [ "$h2" != "$h3" ] && [ "$h3" != "$h4" ]; ok "心跳：往证据目录写、接着改同一个文件都算有进展，没动的不算（${h1} ${h2} ${h3} ${h4}）" $?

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
env -u FAC_NO_QUEUE PATH="$PB:$PATH" PCPU=2 PMEMTOT=4 PMEMFREE=4 PLOAD1=2 PCLI_ZCODE=yes FAC_QUEUE_MAX=1 FAC_QUEUE_POLL=0.2 FAC_HOST=fq bash "$F" run zcode to1 "$SP" 60 审查 > "$T/o" 2>&1; a=$?
[ "$a" = 75 ] && [ "$(tail -1 "$T/o")" = '没派出去：排队超过 0 分钟，各处都放不下' ] && [ "$(cat _tmp/factory/to1/out-zcode/rc)" = 75 ] && [ ! -e _tmp/factory/to1/out-zcode/stdout.txt ] && [ ! -e "$CF/leases/cooldowns/fq__schedproj" ]; ok "排队超时退出 75（不是 0），最后一行写明没派出去，没启动工人，也不走 poll 的冷却重派 $a" $?

# 20-大. 没有一处整台装得下的：当场退 2、说清改哪一行，不排队空等；正文里引用的“资源：cpu=99”不算这件活的要求
#      （负向核对：拿掉 nowhere_fits，退 75 而且说的是排队超过，红；资源行不锚行首，plan 说要 99 核，红）
mkdir -p _tmp/factory/tb1 _tmp/factory/tb2; printf '# 任务\n资源：cpu=99 mem=3。\n' > _tmp/factory/tb1/brief.md
printf '# 复审\n上一轮的复现：`printf "资源：cpu=99 mem=1"`\n- 引用一句：资源：cpu=99 mem=1\n资源：cpu=1 mem=1。\n' > _tmp/factory/tb2/brief.md
rm -rf "$CF/probe" "$CF/leases"; env -u FAC_NO_QUEUE PATH="$PB:$PATH" PCPU=2 PMEMTOT=4 PMEMFREE=4 PLOAD1=0 PCLI_ZCODE=yes FAC_QUEUE_MAX=1 FAC_QUEUE_POLL=0.2 FAC_HOST=fq bash "$F" run zcode tb1 "$SP" 60 审查 > "$T/o" 2>&1; a=$?
has "$(tail -1 "$T/o")" '没有一处整台装得下' && has "$(cat "$T/o")" '整台都装不下（要 99 核、3G，整台 2 核、4G）'; b=$?
PATH="$PB:$PATH" PCPU=2 PMEMTOT=4 PMEMFREE=4 PLOAD1=0 PCLI_ZCODE=yes bash "$F" plan tb2 zcode 审查 > "$T/o2" 2>&1; has "$(cat "$T/o2")" '要 cpu 1.0 核、内存 1.0G'; c=$?
[ "$a" = 2 ] && [ "$b" = 0 ] && [ "$c" = 0 ] || { echo "--装不下 a=$a b=$b c=$c--"; cat "$T/o" "$T/o2"; }
[ "$a" = 2 ] && [ "$b" = 0 ] && [ "$c" = 0 ]; ok "没有一处整台装得下：当场退 2 说清改资源行，不排队；正文引用的资源不算数" $?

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
env -u FAC_NO_QUEUE PATH="$PB:$PATH" PCPU=2 PMEMTOT=4 PMEMFREE=4 PLOAD1=2 PCLI_ZCODE=yes FAC_QUEUE_MAX=120 FAC_QUEUE_POLL=0.2 FAC_HOST=fq bash "$F" run zcode wh2 "$SP" 60 审查 > "$T/wh2" 2>&1 & wh2pid=$!
for i in $(seq 1 40); do grep -q '排队：第 1 位（共 1 件在等）' "$T/wh2" 2>/dev/null && break; sleep 0.2; done
env -u FAC_NO_QUEUE PATH="$PB:$PATH" PCPU=2 PMEMTOT=4 PMEMFREE=4 PLOAD1=2 PCLI_ZCODE=yes FAC_QUEUE_MAX=1 FAC_QUEUE_POLL=0.2 FAC_HOST=fq bash "$F" run zcode wh3 "$SP" 60 审查 > "$T/wh3" 2>&1; a=$?
kill -TERM $wh2pid 2>/dev/null; wait $wh2pid 2>/dev/null || :   # 前一件一直排到后一件看完再收掉：只等 4 秒的话，慢机器上后一件起来时它已经不排了（2026-12-16 macOS CI 红过）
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
mkdir -p "$HOME/legacy-dispatch"
printf '#!/usr/bin/env bash
grep x "$HOME/.gitconfig"
exec "$HOME/.local/share/zcode-auth/login.bin" "$@"
' > "$HOME/legacy-dispatch/zcode-run.sh"; chmod +x "$HOME/legacy-dispatch/zcode-run.sh"
printf '# 头部\n' > "$HOME/legacy-dispatch/brief-header.md"
printf 'fake-gitconfig\n' > "$HOME/.gitconfig"; mkdir -p "$HOME/.local/share/zcode-auth"; printf 'SECRET\n' > "$HOME/.local/share/zcode-auth/login.bin"
mkdir -p "$T/masterkit2"
printf '#!/usr/bin/env bash\nexport ZCODE_SLICED=1; exec bash "$HOME/legacy-dispatch/zcode-run.sh" "$1" "$2" "$3" "$4"\n' > "$T/masterkit2/zcode"; chmod +x "$T/masterkit2/zcode"
printf '$HOME/legacy-dispatch\n# 注释行\n\n' > "$T/masterkit2/zcode.kit"
rm -rf "$DRH/fac/kit"
DRIVER_REMOTE_HOME="$DRH" PATH="$PB:$PATH" FAC_PLACE_CONN=fh FAC_JOB=k2 FAC_ENGINE=zcode FAC_ROLE=审查 FAC_WORKTREE="$SP/_tmp/wt-dr" FAC_BRIEF="$SP/_tmp/factory/dr1/brief.md" FAC_OUT="$SP/_tmp/factory/k2/out-zcode" FAC_TMO=60 FAC_BASE=main FAC_PROJECT_ROOT="$SP" FAC_ENGINE_SCRIPT="$T/masterkit2/zcode" bash "$H/scripts/drivers/remote.sh" push > "$T/o" 2>&1; a=$?
[ $a = 0 ] && [ -f "$DRH/fac/kit/zcode/refs0/zcode-run.sh" ] && [ -f "$DRH/fac/kit/zcode/refs0/brief-header.md" ] && ! grep -q 'legacy-dispatch' "$DRH/fac/kit/zcode/engine" && grep -q 'fac/kit/zcode/refs0/zcode-run.sh' "$DRH/fac/kit/zcode/engine" && grep -q '\$HOME/.gitconfig' "$DRH/fac/kit/zcode/refs0/zcode-run.sh" && grep -q '\$HOME/.local/share/zcode-auth' "$DRH/fac/kit/zcode/refs0/zcode-run.sh" && ! find "$DRH/fac/kit" -name '.gitconfig' 2>/dev/null | grep -q . && ! find "$DRH/fac/kit" -name 'login.bin' 2>/dev/null | grep -q .; ok "清单列的目录进 kit 引用改写；清单外（.gitconfig、登录态）引用原样、没被拷" $?

# 20c. 没有 .kit → 什么都不额外拷：引擎目录照进，refs 一个都没有
rm -f "$T/masterkit2/zcode.kit"
rm -rf "$DRH/fac/kit"
DRIVER_REMOTE_HOME="$DRH" PATH="$PB:$PATH" FAC_PLACE_CONN=fh FAC_JOB=k3 FAC_ENGINE=zcode FAC_ROLE=审查 FAC_WORKTREE="$SP/_tmp/wt-dr" FAC_BRIEF="$SP/_tmp/factory/dr1/brief.md" FAC_OUT="$SP/_tmp/factory/k3/out-zcode" FAC_TMO=60 FAC_BASE=main FAC_PROJECT_ROOT="$SP" FAC_ENGINE_SCRIPT="$T/masterkit2/zcode" bash "$H/scripts/drivers/remote.sh" push > "$T/o" 2>&1; a=$?
nd=$(find "$DRH/fac/kit/zcode" -maxdepth 1 -type d -name 'refs*' 2>/dev/null | wc -l | tr -d ' ')
[ $a = 0 ] && [ "$nd" = 0 ] && [ -f "$DRH/fac/kit/zcode/engine" ]; ok "没有 .kit 什么都不额外拷：refs 一个没有，引擎目录照进" $?
rm -rf "$HOME/legacy-dispatch" "$HOME/.local/share/zcode-auth"; rm -f "$HOME/.gitconfig"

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

# 20f. 远程推 agy（含软链接变体）自动把上一级 scripts/agy-acp.py 补进 kit 同目录，推别的引擎（zcode）不多拷
rm -rf "$DRH/fac/kit" "$T/agyvar"; mkdir -p "$T/agyvar"
ln -s "$H/scripts/engines/agy" "$T/agyvar/agy-pro"
DRIVER_REMOTE_HOME="$DRH" PATH="$PB:$PATH" FAC_PLACE_CONN=fh FAC_JOB=k6a FAC_ENGINE=agy FAC_ROLE=审查 FAC_WORKTREE="$SP/_tmp/wt-dr" FAC_BRIEF="$SP/_tmp/factory/dr1/brief.md" FAC_OUT="$SP/_tmp/factory/k6a/out-agy" FAC_TMO=60 FAC_BASE=main FAC_PROJECT_ROOT="$SP" FAC_ENGINE_SCRIPT="$H/scripts/engines/agy" bash "$H/scripts/drivers/remote.sh" push > "$T/o" 2>&1; k6a=$?
DRIVER_REMOTE_HOME="$DRH" PATH="$PB:$PATH" FAC_PLACE_CONN=fh FAC_JOB=k6b FAC_ENGINE=agy-pro FAC_ROLE=审查 FAC_WORKTREE="$SP/_tmp/wt-dr" FAC_BRIEF="$SP/_tmp/factory/dr1/brief.md" FAC_OUT="$SP/_tmp/factory/k6b/out-agy-pro" FAC_TMO=60 FAC_BASE=main FAC_PROJECT_ROOT="$SP" FAC_ENGINE_SCRIPT="$T/agyvar/agy-pro" bash "$H/scripts/drivers/remote.sh" push > "$T/o2" 2>&1; k6b=$?
DRIVER_REMOTE_HOME="$DRH" PATH="$PB:$PATH" FAC_PLACE_CONN=fh FAC_JOB=k6c FAC_ENGINE=zcode FAC_ROLE=审查 FAC_WORKTREE="$SP/_tmp/wt-dr" FAC_BRIEF="$SP/_tmp/factory/dr1/brief.md" FAC_OUT="$SP/_tmp/factory/k6c/out-zcode" FAC_TMO=60 FAC_BASE=main FAC_PROJECT_ROOT="$SP" FAC_ENGINE_SCRIPT="$T/masterkit4/zcode" bash "$H/scripts/drivers/remote.sh" push > "$T/o3" 2>&1; k6c=$?
[ "$k6a$k6b$k6c" = 000 ] && [ -f "$DRH/fac/kit/agy/agy-acp.py" ] && [ -x "$DRH/fac/kit/agy/engine" ] && [ -f "$DRH/fac/kit/agy-pro/agy-acp.py" ] && [ ! -e "$DRH/fac/kit/zcode/agy-acp.py" ]; r=$?
ok "远程推 agy 及其软链变体自动随带 agy-acp.py 进 kit 同目录，其它引擎 kit 不多拷（${k6a}${k6b}${k6c}）" "$r"

# 21. 同名活再派同一处：旧 rc 不挡新一轮（start 幂等只看 pid）；顺带核 run.env 不写空模型串、evidence 取回、destroy 清克隆
printf '#!/usr/bin/env bash\nmkdir -p "$1/_tmp/evidence"; echo ev > "$1/_tmp/evidence/1.txt"; echo remote-worker-report > "$3/stdout.txt"; cp "$(dirname "$3")/run.env" "$3/run.env.got"\n' > "$EN/zcode"; chmod +x "$EN/zcode"   # run.env 带回本机一份：远程的结果目录跑完会删
rm -rf "$DRH/fac/out/dr2" "$DRH/fac/work/dr2" "$SP/_tmp/wt-dr/_tmp/evidence"
mkdir -p "$DRH/fac/out/dr2"; echo 0 > "$DRH/fac/out/dr2/rc"   # 上一轮留的旧 rc：不该挡新一轮
printf 'fh host fh\n' > "$CF/places"; rm -f "$CF/ext/remote.sh"; rm -rf "$CF/probe" "$CF/leases"
mkdir -p _tmp/factory/dr2; printf '# 任务\n资源：cpu=0.5 mem=1。\n' > _tmp/factory/dr2/brief.md
DRIVER_REMOTE_HOME="$DRH" PCLI_ZCODE=yes PATH="$PB:$PATH" FAC_DRIVER_POLL=0.1 FAC_HOST=fh bash "$F" run zcode dr2 _tmp/wt-dr 60 审查 > "$T/o" 2>&1; a=$?
[ "$a" = 0 ] && grep -q remote-worker-report _tmp/factory/dr2/out-zcode/stdout.txt && [ -f "$SP/_tmp/wt-dr/_tmp/evidence/1.txt" ] && [ ! -d "$DRH/fac/work/dr2" ] && [ ! -e "$DRH/fac/out/dr2" ] && ! grep -q "FAC_DEVIN_MODEL=''" _tmp/factory/dr2/out-zcode/run.env.got; rc21=$?; [ $rc21 = 0 ] || { echo "--21 a=$a ev=$([ -f "$SP/_tmp/wt-dr/_tmp/evidence/1.txt" ] && echo y || echo n) work=$([ -d "$DRH/fac/work/dr2" ] && echo y || echo n)--"; cat "$DRH/fac/out/dr2/run.env" 2>/dev/null; echo "--21 fac out--"; cat "$T/o"; ls "$DRH/fac/out/dr2" "$DRH/fac/out/dr2/o" 2>&1 | head; cat "$DRH/fac/out/dr2/driver.log" 2>/dev/null | tail -5; ls "$DRH/fac/work" 2>&1; tail -1 _tmp/factory/cost.jsonl; }
ok "同名再派清旧状态重跑；evidence 取回本机；destroy 清远程克隆和结果目录；run.env 不写空模型串" $rc21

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



# 18e. 远程证据落点只写在 pull_evidence 一处（pull 和本机工作树没了时的 pull_missing_wt 共用它）：工作树就是主检出（WT == ROOT）且不是验收角色时，
#      主检出只有一份 _tmp/evidence，几件远端活各落 _tmp/factory/<活名>/evidence 互不覆盖；独立工作树、验收角色照旧落工作树的 _tmp/evidence；
#      远程没有证据目录写 evidence-none；工作树的 _tmp 是软链接时拦住（evidence-error、回非 0），不往别处写；拉取失败时真实退出码写进原因（超时说超时）。
#      （负向核对：pull_evidence 不分活名都落 _tmp/evidence，两活互相盖，红；验收角色/独立工作树也隔离，红；软链接不拦，红；
#        拉取失败写成 elif ! pullrs 再取 $?，退出码恒 0、超时 124 丢失，红）
PE="$(sed -n '/^pull_evidence() {$/,/^}$/p' "$H/scripts/drivers/remote.sh")"; PEH="$H"   # 驱动里远程主机也叫 H：仓库根先另记一份
PEW="$(sed -n '/^twhy() {/p' "$H/scripts/drivers/remote.sh")"   # 失败那条要用驱动里真的 twhy：它才看得出退出码保住没有
PER="$T/pe"; rm -rf "$PER"; mkdir -p "$PER/root/_tmp/factory/fulltest" "$PER/root/_tmp/factory/rel-test" "$PER/root/_tmp/wt-x/_tmp" "$PER/root/_tmp/wt-s" "$PER/elsewhere" "$PER/out"
pe_run() {   # $1=工作树 $2=角色 $3=活名 $4=远程有没有证据目录 $5=远程证据内容 $6=拉取失败的退出码（空=拉成功）：真跑 pull_evidence，只替 rsh / pullrs（不出网），边界闸用真的 placing.py
  ( cd "$T" && export ROOT="$PER/root" WT="$1" FAC_ROLE="$2" JOB="$3" OUT="$PER/out" RW="fac/work/$3" H="fh" T_XFER=传输 PERR="" FAC_PROJECT_ROOT="$PER/root"
    local have="$4" txt="$5" fail="${6:-}"
    rsh() { [ "$have" = 1 ]; }; q() { printf '%s' "$1"; }
    if [ -n "$fail" ]; then eval "$PEW"; else twhy() { printf '传输出错'; }; fi
    guard_local() { local op="$1" path="$2"; shift 2; python3 "$PEH/scripts/placing.py" guard --root "${FAC_PROJECT_ROOT:-$WT}" --op "$op" --path "$path" "$@" 2>&1; }
    pullrs() { [ -z "$fail" ] || { PERR="rsync: connection unexpectedly closed"; return "$fail"; }; mkdir -p "$2"; printf '%s\n' "$txt" > "$2/a.txt"; }
    eval "$PE"; rm -f "$OUT/evidence.sync"; pull_evidence; local rc=$?
    printf 'rc=%s dir=%s why=%s sync=%s\n' "$rc" "${EVIDENCE_DIR#"$PER"/}" "${EVIDENCE_WHY:-无}" "$(tr '\t' '|' < "$OUT/evidence.sync" | sed "s#$PER/##g")" )
}
o1="$(pe_run "$PER/root" 作者 fulltest 1 证据A)"
o2="$(pe_run "$PER/root" 作者 rel-test 1 证据B)"
[ ! -e "$PER/root/_tmp/evidence" ]; e2b=$?   # 主检出的 _tmp/evidence 没被建出来（后面验收角色那条会用到它，所以在这里就看）
o3="$(pe_run "$PER/root/_tmp/wt-x" 作者 fulltest 1 证据C)"
o4="$(pe_run "$PER/root" 验收 acc-验收 1 证据D)"
o5="$(pe_run "$PER/root" 作者 noev 0 '')"
ln -s "$PER/elsewhere" "$PER/root/_tmp/wt-s/_tmp"
o6="$(pe_run "$PER/root/_tmp/wt-s" 作者 sym 1 证据E)"; rm -f "$PER/root/_tmp/wt-s/_tmp"
o7="$(pe_run "$PER/root" 作者 failt 1 证据F 124)"; o8="$(pe_run "$PER/root" 作者 failr 1 证据G 23)"
printf '%s\n' "$o1" "$o2" "$o3" "$o4" "$o5" "$o6" "$o7" "$o8" > "$T/pe.out"
has "$o1" 'rc=0 dir=root/_tmp/factory/fulltest/evidence why=无 sync=evidence-synced|1|root/_tmp/factory/fulltest/evidence' && [ "$(cat "$PER/root/_tmp/factory/fulltest/evidence/a.txt")" = 证据A ]; e1=$?
has "$o2" 'rc=0 dir=root/_tmp/factory/rel-test/evidence why=无 sync=evidence-synced|1|root/_tmp/factory/rel-test/evidence' && [ "$(cat "$PER/root/_tmp/factory/rel-test/evidence/a.txt")" = 证据B ] && [ "$(cat "$PER/root/_tmp/factory/fulltest/evidence/a.txt")" = 证据A ] && [ "$e2b" = 0 ]; e2=$?
has "$o3" 'rc=0 dir=root/_tmp/wt-x/_tmp/evidence why=无 sync=evidence-synced|1' && [ "$(cat "$PER/root/_tmp/wt-x/_tmp/evidence/a.txt")" = 证据C ] && [ "$(cat "$PER/root/_tmp/factory/fulltest/evidence/a.txt")" = 证据A ]; e3=$?
has "$o4" 'rc=0 dir=root/_tmp/evidence why=无 sync=evidence-synced|1' && [ "$(cat "$PER/root/_tmp/evidence/a.txt")" = 证据D ] && [ ! -e "$PER/root/_tmp/factory/acc-验收/evidence" ]; e4=$?
has "$o5" 'rc=0 dir=root/_tmp/factory/noev/evidence why=无 sync=evidence-none' && [ ! -e "$PER/root/_tmp/factory/noev" ]; e5=$?
has "$o6" 'rc=1 dir=root/_tmp/wt-s/_tmp/evidence' && has "$o6" 'sync=evidence-error' && has "$o6" '软链接' && [ ! -e "$PER/elsewhere/evidence" ]; e6=$?
has "$o7" 'rc=1 dir=root/_tmp/factory/failt/evidence why=传输 秒内没返回（超时）：rsync: connection unexpectedly closed sync=evidence-error'; e7=$?
has "$o8" 'rc=1 dir=root/_tmp/factory/failr/evidence why=退出 23：rsync: connection unexpectedly closed sync=evidence-error'; e8=$?
[ "$e1$e2$e3$e4$e5$e6$e7$e8" = 00000000 ]; r=$?; [ $r = 0 ] || { echo "--18e 落点=$e1 两活隔离=$e2 独立树=$e3 验收=$e4 没有=$e5 软链接=$e6 超时码=$e7 退出码=$e8--"; cat "$T/pe.out"; }
rm -rf "$PER" "$T/pe.out"
ok "远程证据落点 pull_evidence：WT == ROOT 非验收时两件远端活各落 _tmp/factory/<活名>/evidence 互不覆盖；独立工作树、验收角色仍落工作树 _tmp/evidence；远程没有写 evidence-none；工作树 _tmp 是软链接拦住不往别处写" $r

# W2-B 本机白名单全局 Skill 脱敏同步到工作树只读参考目录 _ref/skills/（离线正反回归）：
# 白名单命中同步、解引用/只读/零脏树、配置与环境变量两路；非白名单与 lark-*/wecomcli-* 硬拒；硬过滤隐藏/.env/大文件/二进制/专属名 references/逃逸软链；
# 含疑似密钥时 sanitize.py 复扫熔断删目录并拦截；fac 远程 push 前调用并在 brief.run.md 尾段加提示，被拦时不派工
SKR="$HOME/.claude/skills"; mkdir -p "$SKR"
python3 - "$SKR" "$T" <<'PYSK'
import os, sys
skr, t = sys.argv[1], sys.argv[2]
def w(rel, data):
    p = os.path.join(skr, rel); os.makedirs(os.path.dirname(p), exist_ok=True)
    mode = "wb" if isinstance(data, bytes) else "w"
    with open(p, mode) as f: f.write(data)
w("good-skill/SKILL.md", "# good skill\n")
w("good-skill/references/guide.md", "指南\n")
w("good-skill/small.txt", "small\n")
w("good-skill/.hidden", "hidden\n")
w("good-skill/.env", "ENV=1\n")
w("good-skill/big.txt", "a" * (256 * 1024 + 1))
w("good-skill/bin.dat", b"\x00\x01\x02binary")
w("machine-skill/SKILL.md", "机器 fh\n")
w("other-skill/SKILL.md", "# other\n")
w("lark-private/SKILL.md", "# lark\n")
w("wecomcli-chat/SKILL.md", "# wecom\n")
w("secret-skill/SKILL.md", "API_KEY=sk-live-AbCdEfGhIjKlMnOpQrSt\n")
w("allow-skill/SKILL.md", "API_KEY=sk-live-AbCdEfGhIjKlMnOpQrSt\n")
w("marker-skill/SKILL.md", "API_KEY=sk-live-AbCdEfGhIjKlMnOpQrSt  # fac-sanitize-ok\n")
w("rmlink-skill/SKILL.md", "# rmlink\n")
w("badref-skill/SKILL.md", "# badref\n")
w("badref-skill/references/private.md", "内部项目 secret-term 的说明\n")
w("sym-skill/SKILL.md", "# sym\n")
w("cfg-skill/SKILL.md", "# cfg\n")
with open(os.path.join(t, "outside-skill.txt"), "w") as f: f.write("OUTSIDE\n")
os.symlink(os.path.join(t, "outside-skill.txt"), os.path.join(skr, "sym-skill", "leak.txt"))
os.symlink(".env", os.path.join(skr, "good-skill", "env-link.txt"))
PYSK
printf 'secret-term\n' > "$CF/project-terms"
printf '# 任务\n技能：good-skill\n资源：cpu=0.1 mem=0.1。\n' > "$T/sk-brief.md"
git worktree add -q _tmp/wt-skl -b sklw 2>/dev/null || git worktree add -q _tmp/wt-skl
WTSK="$SP/_tmp/wt-skl"
mkdir -p "$WTSK/_ref/skills/.tmp-stale"; printf 'stale\n' > "$WTSK/_ref/skills/.tmp-stale/leak.txt"
FAC_REMOTE_SKILLS='good-skill' python3 "$H/scripts/skill_sync.py" sync --root "$SP" --wt "$WTSK" --brief "$T/sk-brief.md" > "$T/sk1.out" 2> "$T/sk1.err"; sk1=$?
EXSK="$(git -C "$WTSK" rev-parse --git-path info/exclude)"; case "$EXSK" in /*) ;; *) EXSK="$WTSK/$EXSK";; esac
[ "$sk1" = 0 ] && [ -f "$WTSK/_ref/skills/good-skill/SKILL.md" ] && [ "$(cat "$WTSK/_ref/skills/good-skill/SKILL.md")" = '# good skill' ] && [ -f "$WTSK/_ref/skills/good-skill/references/guide.md" ] && [ ! -e "$WTSK/_ref/skills/other-skill" ] && [ ! -e "$WTSK/_ref/skills/good-skill/.hidden" ] && [ ! -e "$WTSK/_ref/skills/good-skill/.env" ] && [ ! -e "$WTSK/_ref/skills/good-skill/env-link.txt" ] && [ ! -e "$WTSK/_ref/skills/good-skill/big.txt" ] && [ ! -e "$WTSK/_ref/skills/good-skill/bin.dat" ] && [ ! -e "$WTSK/_ref/skills/.tmp-stale" ] && [ ! -w "$WTSK/_ref/skills/good-skill/SKILL.md" ] && { grep -qxF '_ref/' "$EXSK" || grep -qxF '/_ref/' "$EXSK"; } && [ -z "$(git -C "$WTSK" status --porcelain)" ] && git -C "$WTSK" check-ignore -q _ref/skills/good-skill/SKILL.md; sk2=$?
ok "W2-B 白名单命中同步：按任务书点名与白名单求交拷入 _ref/skills/<技能>/（只读、解引用），隐藏/.env/超 256KB/二进制不拷入；经 git rev-parse --git-path info/exclude 写排除规则，linked worktree 工作树零脏树" $sk2
mkdir -p "$T/skhome"; printf 'FAC_REMOTE_SKILLS=cfg-skill\n' > "$T/skhome/config"
env -u FAC_REMOTE_SKILLS FAC_HOME="$T/skhome" python3 "$H/scripts/skill_sync.py" sync --root "$SP" --wt "$WTSK" --brief /dev/null > "$T/skcfg.out" 2> "$T/skcfg.err"; sk3=$?
[ "$sk3" = 0 ] && [ -f "$WTSK/_ref/skills/cfg-skill/SKILL.md" ] && [ ! -e "$WTSK/_ref/skills/good-skill" ] && [ -z "$(git -C "$WTSK" status --porcelain)" ]; sk4=$?
ok "W2-B 白名单也能从本机 ~/.config/factory/config 读（FAC_HOME）；同步时清掉不在本次命中集合里的旧技能目录，工作树仍零脏树" $sk4
FAC_REMOTE_SKILLS='good-skill' python3 "$H/scripts/skill_sync.py" sync --root "$SP" --wt "$WTSK" --brief <(printf '技能：other-skill\n') > "$T/sknw.out" 2> "$T/sknw.err"; sk5=$?
FAC_REMOTE_SKILLS='lark-private' python3 "$H/scripts/skill_sync.py" sync --root "$SP" --wt "$WTSK" --brief /dev/null > "$T/sklark.out" 2> "$T/sklark.err"; sk6=$?
FAC_REMOTE_SKILLS='wecomcli-chat' python3 "$H/scripts/skill_sync.py" sync --root "$SP" --wt "$WTSK" --brief /dev/null > "$T/skwc.out" 2> "$T/skwc.err"; sk7=$?
[ "$sk5" != 0 ] && [ "$sk6" != 0 ] && [ "$sk7" != 0 ] && [ ! -e "$WTSK/_ref/skills/other-skill" ] && [ ! -e "$WTSK/_ref/skills/lark-private" ] && [ ! -e "$WTSK/_ref/skills/wecomcli-chat" ] && has "$(cat "$T/sknw.err")" '非白名单' && has "$(cat "$T/sklark.err")" '拒绝' && has "$(cat "$T/skwc.err")" '拒绝'; sk8=$?
ok "W2-B 非白名单技能与 lark-*/wecomcli-* 硬拒：任务书点名白名单外技能、白名单写 lark-/wecomcli- 都退出非 0，目标目录不建、不拷" $sk8
FAC_REMOTE_SKILLS='badref-skill' python3 "$H/scripts/skill_sync.py" sync --root "$SP" --wt "$WTSK" --brief /dev/null > "$T/skbr.out" 2> "$T/skbr.err"; sk9=$?
FAC_REMOTE_SKILLS='sym-skill' python3 "$H/scripts/skill_sync.py" sync --root "$SP" --wt "$WTSK" --brief /dev/null > "$T/sksy.out" 2> "$T/sksy.err"; sk10=$?
FAC_REMOTE_SKILLS='secret-skill' python3 "$H/scripts/skill_sync.py" sync --root "$SP" --wt "$WTSK" --brief /dev/null > "$T/sksec.out" 2> "$T/sksec.err"; sk11=$?
[ "$sk9" = 0 ] && [ -f "$WTSK/_ref/skills/badref-skill/SKILL.md" ] && [ ! -e "$WTSK/_ref/skills/badref-skill/references/private.md" ] && [ "$sk10" != 0 ] && [ "$sk11" != 0 ] && [ ! -e "$WTSK/_ref/skills/sym-skill" ] && [ ! -e "$WTSK/_ref/skills/secret-skill" ] && [ "$(cat "$T/outside-skill.txt")" = OUTSIDE ] && has "$(cat "$T/skbr.err")" '专属名' && has "$(cat "$T/sksy.err")" '逃逸软链' && has "$(cat "$T/sksec.err")" 'sanitize' && has "$(cat "$T/sksec.err")" '拦截' && [ -z "$(git -C "$WTSK" status --porcelain)" ]; sk12=$?
ok "W2-B 硬过滤与脱敏熔断：references/ 含其他仓库专属名的文件不拷入、逃逸软链被拦；含疑似密钥经 sanitize.py scan --all --root 复扫命中后删除该技能目录并报错拦截（退出非 0），工作树仍零脏树" $sk12
printf 'fh host fh\n' > "$CF/places"
FAC_REMOTE_SKILLS='machine-skill' python3 "$H/scripts/skill_sync.py" sync --root "$SP" --wt "$WTSK" --brief /dev/null > "$T/skmh.out" 2> "$T/skmh.err"; skm=$?
[ "$skm" != 0 ] && [ ! -e "$WTSK/_ref/skills/machine-skill" ] && has "$(cat "$T/skmh.err")" '机器名' && has "$(cat "$T/skmh.err")" '拦截' && [ -z "$(git -C "$WTSK" status --porcelain)" ]; skmok=$?
ok "W2-B 短机器名也熔断：places 里两字母的 fh 写进技能正文，复扫命中后删目录、退出非 0，工作树仍零脏树" $skmok
# 封闭复扫：项目 .factory/sanitize-allow 放行 SKILL.md、密钥行尾带 # fac-sanitize-ok 都不能绕过，仍强拦截删目录退 2
printf 'SKILL.md\n' > "$SP/.factory/sanitize-allow"
FAC_REMOTE_SKILLS='allow-skill' python3 "$H/scripts/skill_sync.py" sync --root "$SP" --wt "$WTSK" --brief /dev/null > "$T/skallow.out" 2> "$T/skallow.err"; ska=$?
rm -f "$SP/.factory/sanitize-allow"
FAC_REMOTE_SKILLS='marker-skill' python3 "$H/scripts/skill_sync.py" sync --root "$SP" --wt "$WTSK" --brief /dev/null > "$T/skmarker.out" 2> "$T/skmarker.err"; skb=$?
[ "$ska" = 2 ] && [ ! -e "$WTSK/_ref/skills/allow-skill" ] && has "$(cat "$T/skallow.err")" 'sanitize' && has "$(cat "$T/skallow.err")" '拦截' && [ -z "$(git -C "$WTSK" status --porcelain)" ]; skallowok=$?
[ "$skb" = 2 ] && [ ! -e "$WTSK/_ref/skills/marker-skill" ] && has "$(cat "$T/skmarker.err")" 'sanitize' && has "$(cat "$T/skmarker.err")" '拦截' && [ -z "$(git -C "$WTSK" status --porcelain)" ]; skmarkerok=$?
ok "W2-B 封闭复扫：项目 .factory/sanitize-allow 放行 SKILL.md 仍被强拦截，删目录、退出 2、工作树零脏树" $skallowok
ok "W2-B 封闭复扫：密钥行尾带 # fac-sanitize-ok 仍被强拦截，删目录、退出 2、工作树零脏树" $skmarkerok
# 删旧目标目录不跟随软链接改权限：预置指向外部 0600 文件的软链接，同步后外部文件权限不变
printf 'external secret\n' > "$T/sklink-target"; chmod 600 "$T/sklink-target"
mkdir -p "$WTSK/_ref/skills/rmlink-skill"; ln -s "$T/sklink-target" "$WTSK/_ref/skills/rmlink-skill/leak.txt"
FAC_REMOTE_SKILLS='rmlink-skill' python3 "$H/scripts/skill_sync.py" sync --root "$SP" --wt "$WTSK" --brief /dev/null > "$T/skrmlink.out" 2> "$T/skrmlink.err"; skl=$?
[ "$skl" = 0 ] && [ -f "$WTSK/_ref/skills/rmlink-skill/SKILL.md" ] && [ ! -L "$WTSK/_ref/skills/rmlink-skill/leak.txt" ] && python3 -c 'import os,sys; sys.exit(0 if (os.stat(sys.argv[1]).st_mode & 0o777)==0o600 else 1)' "$T/sklink-target" && [ -z "$(git -C "$WTSK" status --porcelain)" ]; sklinkok=$?
ok "W2-B 删旧目标目录不跟随软链接改权限：预置指向外部 0600 文件的软链接，同步后外部文件仍是 0600" $sklinkok
# fac 远程 push 前按需调用 + brief.run.md 尾段提示；密钥技能被拦时根本不 push
printf 'fh host fh\n' > "$CF/places"; printf 'zcode * 自动\n' > "$CF/migrate"; : > "$CF/policy"; rm -f "$CF/ext/remote.sh"; rm -rf "$CF/probe" "$CF/leases"
mkdir -p "$DRH/.local/bin"; printf '#!/bin/sh\nexit 0\n' > "$DRH/.local/bin/zcode"; chmod +x "$DRH/.local/bin/zcode"
SKPB="$T/skpb"; mkdir -p "$SKPB"
cat > "$SKPB/rsync" <<EW2B
#!/usr/bin/env bash
args=()
skip=0
for a in "\$@"; do
  if [ "\$skip" = 1 ]; then skip=0; continue; fi
  case "\$a" in --exclude) skip=1;; --delete-excluded) ;; *) args+=("\$a");; esac
done
last=""
for a in "\${args[@]}"; do last="\$a"; done
case "\$last" in *:*) rel="\${last#*:}"; [ -z "\${DRIVER_REMOTE_HOME:-}" ] || chmod -R u+w "\$DRIVER_REMOTE_HOME/\${rel#/}" 2>/dev/null || :;; esac
exec "$PB/rsync" "\${args[@]}"
EW2B
chmod +x "$SKPB/rsync"
cp "$EN/zcode" "$T/zcode-w2b"
cat > "$EN/zcode" <<'EZW2B'
#!/usr/bin/env bash
cd "$1" || exit 2
mkdir -p "$3"
cat _ref/skills/good-skill/SKILL.md > "$3/got-skill" 2>/dev/null || echo missing > "$3/got-skill"
grep -q '只读参考技能已同步' "$2" && echo brief-ok > "$3/got-brief" || echo brief-no > "$3/got-brief"
echo w2b-report > "$3/stdout.txt"
EZW2B
chmod +x "$EN/zcode"; mkdir -p _tmp/factory/skj1; printf '# 任务\n技能：good-skill\n资源：cpu=0.5 mem=1。\n' > _tmp/factory/skj1/brief.md
DRIVER_REMOTE_HOME="$DRH" PCLI_ZCODE=yes PATH="$SKPB:$PB:$PATH" FAC_DRIVER_POLL=0.1 FAC_HOST=fh FAC_REMOTE_SKILLS=good-skill bash "$F" run zcode skj1 _tmp/wt-skl 60 审查 > "$T/skfac.out" 2>&1; sk13=$?
[ "$sk13" = 0 ] && [ "$(cat _tmp/factory/skj1/out-zcode/got-skill 2>/dev/null)" = '# good skill' ] && [ "$(cat _tmp/factory/skj1/out-zcode/got-brief 2>/dev/null)" = brief-ok ] && grep -q '只读参考技能已同步到工作树参考技能目录 _ref/skills/' _tmp/factory/skj1/brief.run.md && has "$(cat "$T/skfac.out")" '同步只读参考技能'; sk14=$?
ok "W2-B fac 远程 push 前调用 skill_sync：brief.run.md 尾段追加只读参考技能已同步到 _ref/skills/ 看 SKILL.md 的提示，随 remote.sh ref_ok 校验并带进远程沙箱（假远程读到技能内容）" $sk14
mkdir -p _tmp/factory/skj2; printf '# 任务\n资源：cpu=0.5 mem=1。\n' > _tmp/factory/skj2/brief.md
DRIVER_REMOTE_HOME="$DRH" PCLI_ZCODE=yes PATH="$SKPB:$PB:$PATH" FAC_DRIVER_POLL=0.1 FAC_HOST=fh FAC_REMOTE_SKILLS=secret-skill bash "$F" run zcode skj2 _tmp/wt-skl 60 审查 > "$T/skfac2.out" 2>&1; sk15=$?
[ "$sk15" != 0 ] && [ ! -d "$DRH/fac/work/skj2" ] && [ ! -e "$DRH/fac/out/skj2/pushed" ] && [ ! -e "$WTSK/_ref/skills/secret-skill" ] && has "$(cat "$T/skfac2.out")" '拦截'; sk16=$?
ok "W2-B 含疑似密钥的技能在 fac 远程 push 前被拦下：退出非 0、不启动远程工人、不写远程 pushed、目录已删" $sk16
cp "$T/zcode-w2b" "$EN/zcode"; chmod +x "$EN/zcode"
rm -f "$CF/project-terms"; rm -rf "$T/skhome" "$SP/_tmp/factory/skj1" "$SP/_tmp/factory/skj2"
chmod -R u+w _tmp/wt-skl/_ref 2>/dev/null || :; git worktree remove --force _tmp/wt-skl 2>/dev/null || :; git branch -qD sklw 2>/dev/null || :
