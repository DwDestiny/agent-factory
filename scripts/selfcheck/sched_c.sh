echo "== 调度·后段（重派保护、验收、巡园与心跳）"
sc_sched_proj

# ===== B1：#34 同名分支、推送必败；#35 压提交后重派、比内容、丢弃 =====
DRH="$T/driver-remote-home"; mkdir -p "$DRH/.local/bin"; printf '#!/bin/sh\necho remote-worker-report\n' > "$DRH/.local/bin/zcode"; chmod +x "$DRH/.local/bin/zcode"
RUNJ() { (cd "$1" && FAC_HOST="${NOHOST:-fh}" DRIVER_REMOTE_HOME="$DRH" PCLI_ZCODE=yes PATH="$PB:$PATH" FAC_DRIVER_POLL=0.1 "$H/scripts/compat/timeout" 150 bash "$F" run zcode "${@:2}"); }
DROP() { (cd "$1" && FAC_HOST="${NOHOST:-fh}" DRIVER_REMOTE_HOME="$DRH" PCLI_ZCODE=yes PATH="$PB:$PATH" FAC_DRIVER_POLL=0.1 bash "$F" health --drop "$2" "${3:-zcode}") ; }
LEASE() { python3 - "$H" "$1" "$2" "$3" "$4" <<'PYL'
import sys
sys.path.insert(0,sys.argv[1]+"/scripts")
import placing
r=placing.find_lease(sys.argv[2],sys.argv[3],sys.argv[4],sys.argv[5])
print((r["file"]+" held="+str(bool(r.get("held")))) if r else "")
PYL
}
cat > "$EN/zcode" <<'EZB1'
#!/usr/bin/env bash
cd "$1" || exit 2
git rev-parse --abbrev-ref HEAD > "$3/branch.txt"; git rev-parse HEAD > "$3/start-head.txt"; git rev-parse origin/main > "$3/baseline.txt" 2>/dev/null
j="$(basename "$(dirname "$3")")"; echo "change-$j" > "committed-$j.txt"; git add "committed-$j.txt"; git commit -qm "工人提交 $j"
git rev-parse HEAD > "$3/end-head.txt"; echo remote-worker-report > "$3/stdout.txt"
[ -f "$HOME/slow" ] && { touch "$(dirname "$3")/committed"; sleep 10; }; exit 0
EZB1
chmod +x "$EN/zcode"
printf 'zcode * 自动\n' > "$CF/migrate"; printf 'fh host fh\n' > "$CF/places"; rm -rf "$CF/probe" "$CF/leases" "$DRH/fac"

# 34a. 主检出停在主线分支 main（和基线同名）派远程：只推工作树的 HEAD 一份，推得上、跑得完（负向核对：同名时照旧把 HEAD 和 origin 那份推到同一个目标，
#      或 wbranch 不改用活名分支，这条红：远程报 dst ref … more than one src，或者工人在 main 上提交）
SM="$T/sameproj"; git clone -q "$T/sp.git" "$SM" 2>/dev/null
echo local-ahead > "$SM/ahead.txt"; git -C "$SM" add -A; git -C "$SM" commit -qm 本机超前未推
mkdir -p "$SM/.factory" "$SM/_tmp/factory/sm1"; printf '# 任务\n资源：cpu=0.5 mem=1。\n' > "$SM/_tmp/factory/sm1/brief.md"
h0="$(git -C "$SM" rev-parse HEAD)"
RUNJ "$SM" sm1 "$SM" 60 调研 > "$T/o" 2>&1; a=$?
OM="$SM/_tmp/factory/sm1/out-zcode"; w1="$(git -C "$SM" rev-parse HEAD)"; BAR="--git-dir=$DRH/fac/sameproj.git"
[ "$a" = 0 ] && [ "$(cat "$OM/branch.txt" 2>/dev/null)" = fac/sm1 ] && [ "$(cat "$OM/baseline.txt" 2>/dev/null)" = "$h0" ] && [ "$(cat "$OM/start-head.txt" 2>/dev/null)" = "$h0" ] && [ "$(git -C "$SM" rev-parse HEAD~1)" = "$h0" ] && [ "$(git $BAR rev-parse main)" = "$h0" ] && [ "$(git $BAR rev-parse fac/sm1)" = "$w1" ] && [ "$(cat "$OM/end-head.txt" 2>/dev/null)" = "$w1" ] && [ ! -d "$DRH/fac/work/sm1" ] && ! has "$(cat "$T/o")" 'more than one src' && ! has "$(cat "$T/o")" 'dst ref'; rc34a=$?
[ "$rc34a" = 0 ] || { echo "--34a fac=$a branch=$(cat "$OM/branch.txt" 2>&1) base=$(cat "$OM/baseline.txt" 2>&1) h0=$h0--"; head -40 "$T/o"; git $BAR for-each-ref; }
ok "34a 主检出停在主线分支（和基线同名）派远程：只推工作树的 HEAD 一份，推得上、跑得完；工人在活名分支上，看到的基线是工作树的 HEAD，远程的 main 不被工人动" $rc34a

# 34b. 换哪处都一样失败的推送（这里用“工作树一个提交也没有”：refspec 类）：不冷却、不换处、当场停，git 原文带进失败原因，占用释放
#      （负向核对：fac run 不认“推送必败：”，冷却 fh、换到 fh2 重试，placement.txt 里有两处场所，这条红；结尾不带驱动 push 的输出，仍说“工人没留下错误信息”，也红）
#      RUNJ 里是 ${NOHOST:-fh}：NOHOST 写成空的照样落到 fh，FAC_HOST 一直限定着 fh。所以另外认两句只属于“推送必败”那条路的：换哪处都一样会失败；失败那一行不是“…限定了 fh，不冷却、不重选”（选场所的说明行里也有“你用 FAC_HOST 限定了 fh，只看这一处”，不能拿它认）
#      （负向核对 2026-12-16：fac run 不认“推送必败：”时，走的是“你用 FAC_HOST 限定了 fh，不冷却、不重选”，以前这两句没认，34b 照样绿）
UB="$T/unborn"; git init -q "$UB"; mkdir -p "$UB/_tmp/factory/ub1"; printf '# 任务\n资源：cpu=0.5 mem=1。\n' > "$UB/_tmp/factory/ub1/brief.md"
NOHOST= DRIVER_REMOTE_HOME_fh2="$T/drh-fh2" RUNJ "$UB" ub1 "$UB" 60 调研 > "$T/o" 2>&1; a=$?
OU="$UB/_tmp/factory/ub1/out-zcode"; ubrep="$(cat "$T/o")"
[ "$a" != 0 ] && has "$ubrep" '推送必败' && has "$ubrep" 'src refspec' && has "$ubrep" '换哪处都一样会失败' && ! has "$ubrep" '限定了 fh，不冷却、不重选' && has "$ubrep" '不冷却、不重选' && has "$ubrep" '（驱动 push 的输出末尾）' && ! has "$ubrep" '工人没留下错误信息' && [ "$(grep -c '^场所：' "$OU/placement.txt" 2>/dev/null)" = 1 ] && ! grep -q fh2 "$OU/placement.txt" && [ -z "$(ls "$CF/leases/cooldowns" 2>/dev/null)" ] && [ -z "$(LEASE fh unborn ub1 zcode)" ]; rc34b=$?
[ "$rc34b" = 0 ] || { echo "--34b fac=$a--"; head -40 "$T/o"; echo "[placement]"; cat "$OU/placement.txt"; echo "[leases]"; LEASE fh unborn ub1 zcode; ls "$CF/leases" "$CF/leases/cooldowns" 2>&1; }
python3 - "$H" <<'PYR'
import sys
sys.path.insert(0,sys.argv[1]+"/scripts")
import placing
r=placing.find_lease("本机","unborn","busy","zcode")
if r: placing.release_lease(r["file"], r.get("pid"))
PYR
ok "34b 工作树一个提交也没有（refspec 类，换哪处都一样）：不冷却、不换处，当场停；git 原文带进失败原因；占用释放" $rc34b

# 35a. 作者活交回 → 压成一个提交 → 同一工作树另派新活名到同一台：树一样当已拉回，派得出去（负向核对：settle 不比内容，照旧报重派保护，这条红）
printf 'fh host fh\n' > "$CF/places"; rm -rf "$CF/probe" "$CF/leases"
SQ="$T/sq35"; git clone -q "$T/sp.git" "$SQ" 2>/dev/null; git -C "$SQ" checkout -q -b sqw; mkdir -p "$SQ/.factory"
mkb35() { mkdir -p "$SQ/_tmp/factory/$1"; printf '# 任务\n资源：cpu=0.5 mem=1。\n' > "$SQ/_tmp/factory/$1/brief.md"; }
BS="--git-dir=$DRH/fac/sq35.git"
mkb35 sq1; RUNJ "$SQ" sq1 "$SQ" 60 调研 > "$T/o" 2>&1; a1=$?; r1="$(git $BS rev-parse sqw)"   # 作者活交回：远程裸仓库的分支头 r1 已并进本机
git -C "$SQ" reset -q --soft origin/main; git -C "$SQ" commit -qm 压成一个; s1="$(git -C "$SQ" rev-parse HEAD)"
mkb35 sq2; RUNJ "$SQ" sq2 "$SQ" 60 调研 > "$T/o2" 2>&1; a2=$?; r2="$(cat "$T/o2")"
[ "$a1" = 0 ] && [ "$a2" = 0 ] && ! git -C "$SQ" merge-base --is-ancestor "$r1" HEAD && [ "$(git -C "$SQ" rev-parse "$s1^{tree}")" = "$(git -C "$SQ" rev-parse "${r1}^{tree}")" ] && has "$(cat "$SQ/_tmp/factory/sq2/out-zcode/driver-push.log" 2>/dev/null)" "当已拉回" && has "$(cat "$SQ/_tmp/factory/sq2/out-zcode/driver-push.log" 2>/dev/null)" "树和本机提交" && git -C "$SQ" merge-base --is-ancestor "$s1" HEAD && [ "$(git -C "$SQ" rev-parse "refs/fac/sq2-$(git -C "$SQ" rev-parse --short "$r1")" 2>/dev/null)" = "$r1" ] && has "$(cat "$SQ/_tmp/factory/sq2/out-zcode/driver-push.log" 2>/dev/null)" "refs/fac/sq2-"; rc35a=$?
[ "$rc35a" = 0 ] || { echo "--35a a1=$a1 a2=$a2--"; head -40 "$T/o2"; }
ok "35a 作者活交回、压成一个提交后，同一工作树另派新活名到同一台：树一样当已拉回，派得出去；放行前远程的提交另存进本机 refs/fac/活名-短提交号" $rc35a

# 35a2. 早先那轮在远程留下的旧目录：里面干净、头早在本机分支里（本机已经往前走了），同名活照样派得出去；目录里有没提交的东西，照样拦
#      （负向核对：settle 去掉 home 那一段，旧提交往回推、推不动，报重派保护退出 1，这条红；home 不看 rdirty，第二半红）
OD="$T/od35"; git clone -q "$T/sp.git" "$OD" 2>/dev/null; git -C "$OD" checkout -q -b odw; mkdir -p "$OD/.factory" "$OD/_tmp/factory/od1"; printf '# 任务\n资源：cpu=0.5 mem=1。\n' > "$OD/_tmp/factory/od1/brief.md"; BO="$DRH/fac/od35.git"
RUNJ "$OD" od1 "$OD" 60 调研 > "$T/o" 2>&1; a=$?; od0="$(git -C "$OD" rev-parse HEAD)"
git -C "$OD" commit -q --allow-empty -m 本机往前走; git -C "$OD" push -q "$BO" HEAD:refs/heads/odw
odold() { rm -rf "$DRH/fac/work/od1" "$DRH/fac/out/od1"; git clone -q "$BO" "$DRH/fac/work/od1" 2>/dev/null; git -C "$DRH/fac/work/od1" checkout -q -B odw "$od0"; mkdir -p "$DRH/fac/out/od1"; echo 1 > "$DRH/fac/out/od1/push.rc"; }
odold; RUNJ "$OD" od1 "$OD" 60 调研 > "$T/o2" 2>&1; b=$?; [ ! -e "$DRH/fac/work/od1" ]; c=$?
git -C "$OD" push -qf "$BO" HEAD:refs/heads/odw; odold; echo 没提交的 > "$DRH/fac/work/od1/left.txt"; RUNJ "$OD" od1 "$OD" 60 调研 > "$T/o3" 2>&1; d=$?; has "$(cat "$T/o3")" 重派保护 && [ -e "$DRH/fac/work/od1/left.txt" ]; e=$?
[ "$a$b$c$e" = 0000 ] && [ "$d" != 0 ]; r=$?; [ $r = 0 ] || { echo "--35a2 头轮=$a 旧目录再派=$b 收干净=$c 有没提交的拦=$d$e--"; tail -25 "$T/o2"; echo ----; tail -25 "$T/o3"; }
ok "35a2 远程留着早先那轮的旧目录、里面的提交早在本机：同名活照样派得出去；目录里有没提交的东西照样拦、不删" $r
rm -rf "$DRH/fac/work/od1" "$DRH/fac/out/od1" "$CF/leases"

# 35b. 本机变基过（主线前进、树不一样，逐个提交 patch-id 对得上）：当已拉回，派得出去（负向核对：same_work 只认树、不比 patch-id，这条红）
# 主线前进一个带内容的提交（临时索引造，不动工作树），本机分支变基上去：提交的树和远程的不一样了，改动还是那些
echo base-moved > "$T/base.txt"; bi="$(git -C "$SQ" hash-object -w "$T/base.txt")"; export GIT_INDEX_FILE="$T/sq35.idx"
git -C "$SQ" read-tree origin/main; git -C "$SQ" update-index --add --cacheinfo "100644,$bi,base.txt"; nb="$(git -C "$SQ" commit-tree "$(git -C "$SQ" write-tree)" -p origin/main -m 主线前进)"; unset GIT_INDEX_FILE
git -C "$SQ" update-ref refs/remotes/origin/main "$nb"; git -C "$SQ" rebase -q origin/main
mkb35 sq3; r3pre="$(git $BS rev-parse sqw 2>/dev/null)"; RUNJ "$SQ" sq3 "$SQ" 60 调研 > "$T/o3" 2>&1; a3=$?; r3="$(cat "$T/o3")"; w3="$(git -C "$SQ" rev-parse HEAD)"
[ "$a3" = 0 ] && has "$(cat "$SQ/_tmp/factory/sq3/out-zcode/driver-push.log" 2>/dev/null)" "当已拉回" && has "$(cat "$SQ/_tmp/factory/sq3/out-zcode/driver-push.log" 2>/dev/null)" "patch-id" && [ "$(git -C "$SQ" rev-parse "$s1^{tree}")" != "$(git -C "$SQ" rev-parse "HEAD~1^{tree}")" ] && [ -n "$r3pre" ] && [ "$(git -C "$SQ" rev-parse "refs/fac/sq3-$(git -C "$SQ" rev-parse --short "$r3pre")" 2>/dev/null)" = "$r3pre" ] && has "$(cat "$SQ/_tmp/factory/sq3/out-zcode/driver-push.log" 2>/dev/null)" "refs/fac/sq3-"; rc35b=$?
[ "$rc35b" = 0 ] || { echo "--35b a3=$a3 r3pre=$r3pre--"; head -40 "$T/o3"; cat "$SQ/_tmp/factory/sq3/out-zcode/driver-push.log" 2>/dev/null; }
ok "35b 本机变基过（树不一样、逐个提交 patch-id 对得上）：当已拉回，派得出去；远程的提交另存进本机 refs/fac/活名-短提交号" $rc35b

# 35c. 真有差异才拦：报出远程提交号、差的文件、比较命令、丢弃命令；提交留在 refs/fac/活名；被拦的新活不留占用，原来保留的照旧
#      （负向核对：比内容不比就放行，退出 0、不报重派保护，红；fac run 把被拦这轮的占用标保留，“不留占用”红）
oh="$(python3 - "$H" "$$" <<'PYO'
import sys,time
sys.path.insert(0,sys.argv[1]+"/scripts")
import placing
pid=int(sys.argv[2])
row={"kind":"worker","cpu":1,"mem":1,"pid":pid,"proc_start":placing.process_start(pid),"ts":time.time(),"remote_pid":"","job":"oldheld","engine":"zcode","role":"作者","project":"sq35","place":"fh","place_type":"host","conn":"fh","group":""}
with placing.lease_lock(): p=placing.write_lease(row)
print(p)
PYO
)"; python3 "$H/scripts/placing.py" hold --path "$oh" --why 测试保留 --wt "$SQ" --tmo 60 --role 作者 >/dev/null 2>&1
git -C "$SQ" reset -q --hard origin/main; echo other > "$SQ/other.txt"; git -C "$SQ" add other.txt; git -C "$SQ" commit -qm 本机另改   # 和远程分叉、内容也不同
mkb35 sq4; RUNJ "$SQ" sq4 "$SQ" 60 调研 > "$T/o4" 2>&1; a4=$?; r4="$(cat "$T/o4")"
[ "$a4" != 0 ] && has "$r4" "重派保护：远程提交 $w3" && has "$r4" '内容也不同' && has "$r4" 'committed-sq1.txt' && has "$r4" 'committed-sq3.txt' && has "$r4" '比较：git -C' && has "$r4" 'fac health --drop sq4' && [ "$(git -C "$SQ" rev-parse refs/fac/sq4)" = "$w3" ] && [ "$(git $BS rev-parse sqw)" = "$w3" ] && has "$r4" '占用已释放' && [ -z "$(LEASE fh sq35 sq4 zcode)" ] && [ -n "$oh" ] && [ -e "$oh" ] && [ -s "$SQ/_tmp/factory/sq4/out-zcode/discard.env" ] && ! has "$r4" '或照抄'; rc35c=$?
[ "$rc35c" = 0 ] || { echo "--35c a4=$a4 oh=$oh--"; head -40 "$T/o4"; echo "[lease sq4] $(LEASE fh sq35 sq4 zcode)"; ls "$CF/leases" 2>&1 | head; }
ok "35c 真有差异才拦：报出远程提交号、差的文件、比较命令、丢弃命令；提交留在 refs/fac/活名；被拦的新活不留占用，原来保留的照旧" $rc35c

# 35d. 丢弃命令：本机没有引用就拒绝、远程不动；有引用才删远程分支，别的活的保留不动（负向核对：discard 不核本机引用，前半红；核了却不删远程分支，后半红）
git -C "$SQ" update-ref -d refs/fac/sq4; DROP "$SQ" sq4 > "$T/od" 2>&1; d1=$?; rd="$(cat "$T/od")"
[ "$d1" != 0 ] && has "$rd" '不丢' && [ "$(git $BS rev-parse sqw)" = "$w3" ]; rc35d1=$?
git -C "$SQ" update-ref refs/fac/sq4 "$w3"; DROP "$SQ" sq4 > "$T/od2" 2>&1; d2=$?; rd2="$(cat "$T/od2")"
! git $BS rev-parse -q --verify refs/heads/sqw >/dev/null 2>&1 && has "$rd2" '丢弃完成' && [ -e "$oh" ]; rc35d2=$?
[ "$rc35d1" = 0 ] && [ "$rc35d2" = 0 ]; rc35d=$?
[ "$rc35d" = 0 ] || { echo "--35d d1=$d1 d2=$d2--"; cat "$T/od"; echo ---; cat "$T/od2"; }
ok "35d 丢弃命令：本机没有引用就拒绝、远程不动；有引用才删远程分支（别的活的保留不动）" $rc35d

# 35e. 收尾时拦下（fac run 退出 73）：占用标保留、留下丢弃命令；丢弃后远程分支、远程工作目录、占用一起清
#      （负向核对：收尾拦下的不标保留，或 discard 不删远程工作目录、不释放占用，这条红）
# 收尾时拦下的那轮：占用标保留、给丢弃命令；丢弃后远程工作目录和占用一起清
touch "$DRH/slow"; mkb35 sq5
RUNJ "$SQ" sq5 "$SQ" 60 调研 > "$T/o5" 2>&1 & p5=$!
i=0; while [ ! -f "$DRH/fac/out/sq5/committed" ] && [ $i -lt 300 ]; do sleep 0.1; i=$((i+1)); done
git -C "$SQ" commit -q --allow-empty -m 本机分叉
wait "$p5" 2>/dev/null; a5=$?; rm -f "$DRH/slow"; r5="$(cat "$T/o5")"; w5="$(git $BS rev-parse sqw 2>/dev/null)"
lh="$(LEASE fh sq35 sq5 zcode)"
[ "$a5" = 73 ] && has "$r5" '内容也不同' && [ -d "$DRH/fac/work/sq5" ] && has "$lh" 'held=True' && [ -s "$SQ/_tmp/factory/sq5/out-zcode/discard.env" ] && [ -n "$w5" ]; rc35e=$?
# 35j. discard 删以前重核远程（审查：只核分支头，没核远程工作目录）：工人还在跑、工作目录有没跟踪的东西、头本机没有（看不出是不是要丢的提交的祖先）、连不上——
#      各自拒绝、说清哪条，远程分支、工作目录、占用、丢弃记录都还在（负向核对：不核就删，这几条各自把远程分支或工作目录删掉，红）
RW5="$DRH/fac/work/sq5"; sleep 30 & sp=$!
printf '%s\n' "$sp" > "$DRH/fac/out/sq5/worker.pid"; DROP "$SQ" sq5 > "$T/oj" 2>&1; j1=$?; rm -f "$DRH/fac/out/sq5/worker.pid"; kill "$sp" 2>/dev/null; wait "$sp" 2>/dev/null
f5="$(git -C "$RW5" ls-files | head -1)"; echo edit >> "$RW5/$f5"; DROP "$SQ" sq5 > "$T/ojm" 2>&1; jm=$?; git -C "$RW5" reset -q --hard HEAD
echo left-behind > "$RW5/untracked.txt"; DROP "$SQ" sq5 > "$T/oj2" 2>&1; j2=$?; rm -f "$RW5/untracked.txt"
git -C "$RW5" commit -q --allow-empty -m 远程多出的提交; DROP "$SQ" sq5 > "$T/oj3" 2>&1; j3=$?
git -C "$RW5" push -q "$DRH/fac/sq35.git" HEAD:refs/heads/fac-extra; git -C "$SQ" fetch -q "$DRH/fac/sq35.git" refs/heads/fac-extra; git --git-dir="$DRH/fac/sq35.git" update-ref -d refs/heads/fac-extra
DROP "$SQ" sq5 > "$T/oj3b" 2>&1; j3b=$?; git -C "$RW5" reset -q --hard HEAD~1
touch "$DRH/down"; DROP "$SQ" sq5 > "$T/oj4" 2>&1; j4=$?; rm -f "$DRH/down"
[ "$j1" != 0 ] && has "$(cat "$T/oj")" '还在跑' && [ "$jm" != 0 ] && has "$(cat "$T/ojm")" '没提交' && [ "$j2" != 0 ] && has "$(cat "$T/oj2")" '没跟踪' && [ "$j3" != 0 ] && has "$(cat "$T/oj3")" '本机没有' && [ "$j3b" != 0 ] && has "$(cat "$T/oj3b")" '也不是它的祖先' && [ "$j4" != 0 ] && has "$(cat "$T/oj4")" '取不到远程分支' && [ -d "$RW5" ] && [ "$(git $BS rev-parse sqw)" = "$w5" ] && [ -e "$SQ/_tmp/factory/sq5/out-zcode/discard.env" ] && [ -n "$(LEASE fh sq35 sq5 zcode)" ]; rc35j=$?
[ "$rc35j" = 0 ] || { echo "--35j j=$j1/$jm/$j2/$j3/$j3b/$j4--"; cat "$T/oj" "$T/ojm" "$T/oj2" "$T/oj3" "$T/oj3b" "$T/oj4"; }
ok "35j 丢弃前重核远程：工人还在跑、有没提交的改动、有没跟踪的东西、头本机没有（看不出是不是祖先）、头不是要丢的提交也不是祖先、连不上，各自拒绝并说清哪条，远程分支、工作目录、占用、记录都还在" $rc35j
DROP "$SQ" sq5 > "$T/od5" 2>&1; d5=$?; rd5="$(cat "$T/od5")"
[ "$d5" = 0 ] && has "$rd5" '丢弃完成' && [ ! -d "$DRH/fac/work/sq5" ] && [ -z "$(LEASE fh sq35 sq5 zcode)" ] && ! git $BS rev-parse -q --verify refs/heads/sqw >/dev/null 2>&1; rc35f=$?
[ "$rc35e" = 0 ] && [ "$rc35f" = 0 ]; rc35e=$?
[ "$rc35e" = 0 ] || { echo "--35e a5=$a5 d5=$d5 lh=$lh--"; tail -30 "$T/o5"; echo ---; cat "$T/od5"; }
ok "35e 收尾时拦下：占用标保留、留下丢弃命令；丢弃后远程分支、远程工作目录、占用一起清" $rc35e

# 35i. 审查复现：fac health --drop ../../evil 把活名拼进路径、bash -c 执行读到的 discard.cmd（项目里一个文件的内容被执行了）。
#      现在记录只是数据、不执行：活名过 okjob、工人名只许字母数字下划线减号、文件解开软链接要在本项目 _tmp/factory/<活名>/out-<工人>/ 里、
#      键要白名单、值不带控制字符、活名工人要对得上、工作树是本项目登记的（负向核对：改回 bash -c 执行记录，前三条各自留下标记文件，红）
mkdir -p "$SQ/evil/out-x" "$T/elsewhere"; printf 'touch %s\n' "$T/evil1" > "$SQ/evil/out-x/discard.cmd"
DROP "$SQ" ../../evil > "$T/oi" 2>&1; i1=$?
DROP "$SQ" sq5 "zcode;touch $T/evil2" > "$T/oi2" 2>&1; i2=$?
P="$SQ/_tmp/factory/sqpoison/out-zcode"; mkdir -p "$P"
printf 'FAC_PLACE_CONN=fh\nFAC_JOB=sqpoison\nFAC_ENGINE=zcode\nFAC_WORKTREE=%s\nFAC_TMO=60\nFAC_DROP_SHA=%s\nFAC_EVIL=$(touch %s)\n' "$SQ" "$w3" "$T/evil3" > "$P/discard.env"
DROP "$SQ" sqpoison > "$T/oi3" 2>&1; i3=$?
printf 'FAC_PLACE_CONN=fh\r\nFAC_JOB=sqpoison\nFAC_ENGINE=zcode\nFAC_WORKTREE=%s\nFAC_TMO=60\nFAC_DROP_SHA=%s\n' "$SQ" "$w3" > "$P/discard.env"; DROP "$SQ" sqpoison > "$T/oi4" 2>&1; i4=$?
printf 'FAC_PLACE_CONN=fh\nFAC_JOB=otherjob\nFAC_ENGINE=zcode\nFAC_WORKTREE=%s\nFAC_TMO=60\nFAC_DROP_SHA=%s\n' "$SQ" "$w3" > "$P/discard.env"; DROP "$SQ" sqpoison > "$T/oi5" 2>&1; i5=$?
REC='FAC_PLACE_CONN=fh\nFAC_JOB=sqpoison\nFAC_ENGINE=zcode\nFAC_WORKTREE=%s\nFAC_TMO=60\nFAC_DROP_SHA=%s\n'
printf "$REC" "$T" "$w3" > "$P/discard.env"; DROP "$SQ" sqpoison > "$T/oi6" 2>&1; i6=$?
printf "$REC" "$SQ" "$w3" > "$T/elsewhere/discard.env"; mkdir -p "$SQ/_tmp/factory/sqsym"; ln -s "$T/elsewhere" "$SQ/_tmp/factory/sqsym/out-zcode"
DROP "$SQ" sqsym > "$T/oi7" 2>&1; i7=$?; rm -rf "$SQ/_tmp/factory/sqsym"
printf 'FAC_PLACE_CONN=fh\000\n' > "$P/discard.env"; DROP "$SQ" sqpoison > "$T/oi8" 2>&1; i8=$?
printf "$REC" "$SQ" "$w3" > "$P/discard.env"; { printf 'FAC_PLACE_CONN=fh\n'; cat "$P/discard.env"; } > "$P/d2"; mv "$P/d2" "$P/discard.env"; DROP "$SQ" sqpoison > "$T/oi9" 2>&1; i9=$?
printf 'touch %s\n' "$T/evil9" > "$P/discard.cmd"; rm -f "$P/discard.env"; DROP "$SQ" sqpoison > "$T/oi10" 2>&1; i10=$?
[ "$i1" != 0 ] && has "$(cat "$T/oi")" '活名不对' && [ "$i2" != 0 ] && has "$(cat "$T/oi2")" '工人名不对' && [ "$i3" != 0 ] && has "$(cat "$T/oi3")" '不在白名单里' && [ "$i4" != 0 ] && has "$(cat "$T/oi4")" '控制字符' && [ "$i5" != 0 ] && has "$(cat "$T/oi5")" '对不上' && [ "$i6" != 0 ] && has "$(cat "$T/oi6")" '不是本项目登记的工作树' && [ "$i7" != 0 ] && has "$(cat "$T/oi7")" '解开软链接' && [ "$i8" != 0 ] && has "$(cat "$T/oi8")" 'NUL' && [ "$i9" != 0 ] && has "$(cat "$T/oi9")" '出现了两次' && [ "$i10" != 0 ] && has "$(cat "$T/oi10")" '没有可丢的' && [ ! -e "$T/evil1" ] && [ ! -e "$T/evil2" ] && [ ! -e "$T/evil3" ] && [ ! -e "$T/evil9" ] && ! git $BS rev-parse -q --verify refs/heads/sqw >/dev/null 2>&1; rc35i=$?
[ "$rc35i" = 0 ] || { echo "--35i i=$i1/$i2/$i3/$i4/$i5/$i6/$i7/$i8/$i9/$i10--"; for f in "$T"/oi*; do echo "[$f]"; cat "$f"; done; }
ok "35i fac health --drop 不执行记录：../../evil 被拒、坏工人名被拒、白名单外的键、控制字符、活名对不上、别处的工作树、软链接指到别处、NUL、重复的键各自拒绝，远程没动" $rc35i
rm -rf "$SQ/evil" "$SQ/_tmp/factory/sqpoison" "$T/elsewhere"

# 35f. 审查阻断的复现：远程两个相同 patch-id 的提交（重复块里各改一处）、本机只有一个。以前查清单不消耗，两份都放行，push -f 盖掉远程独有的改动。
#      现在远程每个提交要对上本机一份还没用过的：第二份没有，算对不上，拦；丢弃后重派得出去（负向核对：改回 grep 查清单，退出 0、远程分支头被换掉，红）
cat > "$EN/zcode" <<'EZD'
#!/usr/bin/env bash
cd "$1" || exit 2
j="$(basename "$(dirname "$3")")"
dup() { { printf 'top\ntop2\ntop3\ntop4\n'; printf 'p1\np2\np3\n%s\nq1\nq2\nq3\n' "$1"; printf 's1\ns2\ns3\ns4\ns5\ns6\ns7\ns8\ns9\ns10\n'; printf 'p1\np2\np3\n%s\nq1\nq2\nq3\n' "$2"; printf 'end\nend2\nend3\n'; } > dup.txt; }
case "$j" in
dq1) dup 'x = 1' 'x = 1'; git add dup.txt; git commit -qm 加文件; dup 'x = 3' 'x = 1'; git commit -qam 改第一块; dup 'x = 3' 'x = 3'; git commit -qam 改第二块 ;;
dm1) echo a > a.txt; git add a.txt; git commit -qm 加a; m="$(git commit-tree 'HEAD^{tree}' -p HEAD -p HEAD~1 -m 空合并)"; git reset -q --hard "$m" ;;
bh1) printf 'x\000y\000X' > bin.dat; git add bin.dat; git commit -qm 二进制 ;;
bh3) printf 'm\n' > mode.txt; git add mode.txt; git commit -qm 加; chmod +x mode.txt; git commit -qam 改权限 ;;
bh5) echo old > old.txt; git add old.txt; git commit -qm 加; git mv old.txt new.txt; git commit -qm 改名 ;;
esac
echo remote-worker-report > "$3/stdout.txt"
EZD
chmod +x "$EN/zcode"
printf 'fh host fh\n' > "$CF/places"; rm -rf "$CF/probe" "$CF/leases"
DQ="$T/dq35"; git clone -q "$T/sp.git" "$DQ" 2>/dev/null; git -C "$DQ" checkout -q -b dqw; mkdir -p "$DQ/.factory"; DB="--git-dir=$DRH/fac/dq35.git"
mkdq() { mkdir -p "$DQ/_tmp/factory/$1"; printf '# 任务\n资源：cpu=0.5 mem=1。\n' > "$DQ/_tmp/factory/$1/brief.md"; }
dup35() { { printf 'top\ntop2\ntop3\ntop4\n'; printf 'p1\np2\np3\n%s\nq1\nq2\nq3\n' "$1"; printf 's1\ns2\ns3\ns4\ns5\ns6\ns7\ns8\ns9\ns10\n'; printf 'p1\np2\np3\n%s\nq1\nq2\nq3\n' "$2"; printf 'end\nend2\nend3\n'; } > "$DQ/dup.txt"; }
mkdq dq1; RUNJ "$DQ" dq1 "$DQ" 60 调研 > "$T/o" 2>&1; a1=$?; rq="$(git $DB rev-parse dqw 2>/dev/null)"   # 远程三份提交（加文件、改第一块、改第二块），都并进了本机
pid35() { git -C "$DQ" diff-tree -p --no-color "$1" | git patch-id --stable | cut -d' ' -f1; }
samepid() { [ "$(pid35 "$rq^")" = "$(pid35 "$rq")" ]; }   # 前提：改第一块、改第二块两份提交的 patch-id 一样，不一样这条用例没考到东西
git -C "$DQ" reset -q --hard origin/main; dup35 'x = 1' 'x = 1'; git -C "$DQ" add dup.txt; git -C "$DQ" commit -qm 本机加文件; dup35 'x = 3' 'x = 1'; git -C "$DQ" commit -qam 本机改第一块; lq="$(git -C "$DQ" rev-parse HEAD)"   # 本机只留前两份
mkdq dq2; RUNJ "$DQ" dq2 "$DQ" 60 调研 > "$T/o6" 2>&1; a6=$?; r6="$(cat "$T/o6")"
[ "$a1" = 0 ] && samepid && [ "$a6" != 0 ] && [ "$a6" != 75 ] && has "$r6" "重派保护：远程提交 $rq" && has "$r6" '内容也不同' && has "$r6" 'dup.txt' && [ "$(git $DB rev-parse dqw)" = "$rq" ] && [ "$(git -C "$DQ" rev-parse HEAD)" = "$lq" ] && [ "$(git -C "$DQ" rev-parse refs/fac/dq2)" = "$rq" ] && ! git -C "$DQ" rev-parse -q --verify "refs/fac/dq2-$(git -C "$DQ" rev-parse --short "$rq")" >/dev/null 2>&1 && [ -s "$DQ/_tmp/factory/dq2/out-zcode/discard.env" ]; rc35f=$?
[ "$rc35f" = 0 ] || { samepid; sp=$?; echo "--35f a1=$a1 a6=$a6 samepid=$sp pidrq=$(pid35 "$rq") pidrqp=$(pid35 "$rq^")--"; head -40 "$T/o6"; }
ok "35f 远程两个相同 patch-id 的提交（重复块里各改一处）、本机只有一个：算对不上，拦下、不被 -f 盖掉；提交留在本机 refs/fac/活名，留下丢弃记录" $rc35f
DROP "$DQ" dq2 > "$T/od6" 2>&1; d6=$?; gone6=0; git $DB rev-parse -q --verify refs/heads/dqw >/dev/null 2>&1 || gone6=1
mkdq dq3; RUNJ "$DQ" dq3 "$DQ" 60 调研 > "$T/o7" 2>&1; a7=$?
[ "$d6" = 0 ] && has "$(cat "$T/od6")" '丢弃完成' && [ "$gone6" = 1 ] && [ "$a7" = 0 ] && [ "$(git $DB rev-parse dqw 2>/dev/null)" = "$lq" ] && [ ! -d "$DRH/fac/work/dq3" ]; rc35f2=$?
[ "$rc35f2" = 0 ] || { echo "--35f2 d6=$d6 gone6=$gone6 a7=$a7--"; cat "$T/od6"; head -40 "$T/o7"; }
ok "35f2 丢掉以后同名分支重派得出去：远程分支头就是本机的头，远程工作目录收尾后删掉" $rc35f2

# 35g. 远程带着合并提交（哪怕是空的：合并已经合过的分支）：一律算对不上，不放行（负向核对：空合并当没带改动跳过，放行、push -f 盖掉，红）
git $DB update-ref -d refs/heads/dqw; git -C "$DQ" reset -q --hard origin/main
mkdq dm1; RUNJ "$DQ" dm1 "$DQ" 60 调研 > "$T/o8" 2>&1; a8=$?; rm1="$(git $DB rev-parse dqw 2>/dev/null)"
git -C "$DQ" reset -q --hard origin/main; echo a > "$DQ/a.txt"; git -C "$DQ" add a.txt; GIT_COMMITTER_DATE='2026-01-02T00:00:00Z' git -C "$DQ" commit -qm 加a --date='2026-01-02T00:00:00Z'; lm="$(git -C "$DQ" rev-parse HEAD)"   # 本机只有加a那一份，没有那个合并
mkdq dm2; RUNJ "$DQ" dm2 "$DQ" 60 调研 > "$T/o9" 2>&1; a9=$?; r9="$(cat "$T/o9")"
[ "$a8" = 0 ] && [ "$a9" != 0 ] && [ "$a9" != 75 ] && has "$r9" "重派保护：远程提交 $rm1" && has "$r9" '内容也不同' && [ "$(git $DB rev-parse dqw)" = "$rm1" ] && [ "$(git -C "$DQ" rev-parse HEAD)" = "$lm" ]; rc35g=$?
[ "$rc35g" = 0 ] || { echo "--35g a8=$a8 a9=$a9--"; head -40 "$T/o9"; }
ok "35g 远程带着合并提交（空的也算）：算对不上，拦下、不被 -f 盖掉" $rc35g
DROP "$DQ" dm2 > "$T/od9" 2>&1; d9=$?
[ "$d9" = 0 ] && has "$(cat "$T/od9")" '丢弃完成' && [ -z "$(LEASE fh dq35 dm2 zcode)" ]; rc35g2=$?
ok "35g2 丢弃合并那份：丢弃完成、占用不留" $rc35g2

# 35h. 二进制、改权限、改名也要进比对：内容指纹另外带改动的路径/前后权限/增删改和二进制前后内容号，光凭 patch-id 不算对得上
#      （负向核对：pid_sig 只留 patch-id 时，同路径同大小二进制、纯改权限、改名各自当对不上这条红）
git -C "$DQ" reset -q --hard origin/main
mkdq bh1; RUNJ "$DQ" bh1 "$DQ" 60 调研 > "$T/oh1" 2>&1; h1=$?; rb="$(git $DB rev-parse dqw 2>/dev/null)"
git -C "$DQ" reset -q --hard origin/main; printf 'x\000y\000Y' > "$DQ/bin.dat"; git -C "$DQ" add bin.dat; git -C "$DQ" commit -qm 本机二进制; lb="$(git -C "$DQ" rev-parse HEAD)"
mkdq bh2; RUNJ "$DQ" bh2 "$DQ" 60 调研 > "$T/oh2" 2>&1; h2=$?; rh2="$(cat "$T/oh2")"; rb2="$(git $DB rev-parse dqw 2>/dev/null)"; lb2="$(git -C "$DQ" rev-parse HEAD)"
DROP "$DQ" bh2 >/dev/null 2>&1
git -C "$DQ" reset -q --hard origin/main
mkdq bh3; RUNJ "$DQ" bh3 "$DQ" 60 调研 > "$T/oh3" 2>&1; h3=$?; rmode="$(git $DB rev-parse dqw 2>/dev/null)"
git -C "$DQ" reset -q --hard origin/main; printf 'm\n' > "$DQ/mode.txt"; git -C "$DQ" add mode.txt; git -C "$DQ" commit -qm 本机加; lmode="$(git -C "$DQ" rev-parse HEAD)"
mkdq bh4; RUNJ "$DQ" bh4 "$DQ" 60 调研 > "$T/oh4" 2>&1; h4=$?; rh4="$(cat "$T/oh4")"; rm2="$(git $DB rev-parse dqw 2>/dev/null)"; lm2="$(git -C "$DQ" rev-parse HEAD)"
DROP "$DQ" bh4 >/dev/null 2>&1
git -C "$DQ" reset -q --hard origin/main
mkdq bh5; RUNJ "$DQ" bh5 "$DQ" 60 调研 > "$T/oh5" 2>&1; h5=$?; rren="$(git $DB rev-parse dqw 2>/dev/null)"
git -C "$DQ" reset -q --hard origin/main; echo old > "$DQ/old.txt"; git -C "$DQ" add old.txt; git -C "$DQ" commit -qm 本机加; lren="$(git -C "$DQ" rev-parse HEAD)"
mkdq bh6; RUNJ "$DQ" bh6 "$DQ" 60 调研 > "$T/oh6" 2>&1; h6=$?; rh6="$(cat "$T/oh6")"; rr2="$(git $DB rev-parse dqw 2>/dev/null)"; lr2="$(git -C "$DQ" rev-parse HEAD)"
DROP "$DQ" bh6 >/dev/null 2>&1
[ "$h1" = 0 ] && [ "$h2" != 0 ] && [ "$h2" != 75 ] && has "$rh2" '内容也不同' && [ "$rb2" = "$rb" ] && [ "$lb2" = "$lb" ] && [ "$h3" = 0 ] && [ "$h4" != 0 ] && has "$rh4" '内容也不同' && [ "$rm2" = "$rmode" ] && [ "$lm2" = "$lmode" ] && [ "$h5" = 0 ] && [ "$h6" != 0 ] && has "$rh6" '内容也不同' && [ "$rr2" = "$rren" ] && [ "$lr2" = "$lren" ]; rc35h=$?
[ "$rc35h" = 0 ] || { echo "--35h h=$h1/$h2/$h3/$h4/$h5/$h6 rb=[$rb/$rb2] rmode=[$rmode/$rm2] rren=[$rren/$rr2]--"; head -30 "$T/oh2" "$T/oh4" "$T/oh6"; }
ok "35h 二进制、改权限、改名：内容对不上算对不上，拦下不被 -f 盖掉" $rc35h
# 35k. 合成功以后收掉只剩文件的占用：作者活在远程交了提交，本机分支分叉拉不回来（占用标 held、idle，护着远程目录）；主幕僚把内容捡回来、合进主线以后，
#      远程那份提交还在本机 refs/fac/活名、对得上丢弃记录，fac land 就走 fac health --drop 收掉：占用没了、远程目录没了、refs/fac/活名 还在。
#      提交对不上的不收；连不上时合并照样成功、留着并说清怎么收（负向核对：land 里不调 land_held，占用和远程目录都还在，红）
LND() { (cd "$SQ" && FAC_FACTORY_MISMATCH=自检 FAC_HOST="${NOHOST:-fh}" DRIVER_REMOTE_HOME="$DRH" PCLI_ZCODE=yes PATH="$PB:$PATH" FAC_DRIVER_POLL=0.1 bash "$F" land "$1" 标题 "$T/lhbody"); }
LH="$SQ/_tmp/wt-lh"; git -C "$SQ" worktree add -q -b factory/lh "$LH" origin/main; mkb35 lh
# 假工人换成会提交、提交完等一会儿的那种：前面 35h 把 $EN/zcode 换掉了，不换回来工人不提交，分叉造不出来
cat > "$EN/zcode" <<'EZLH'
#!/usr/bin/env bash
cd "$1" || exit 2
echo change-lh > committed-lh.txt; git add committed-lh.txt; git commit -qm "工人提交 lh"
echo remote-worker-report > "$3/stdout.txt"; touch "$(dirname "$3")/committed"; sleep 10; exit 0
EZLH
chmod +x "$EN/zcode"
RUNJ "$SQ" lh _tmp/wt-lh 60 调研 > "$T/ok1" 2>&1 & pk=$!
i=0; while [ ! -f "$DRH/fac/out/lh/committed" ] && [ $i -lt 1500 ]; do sleep 0.1; i=$((i+1)); done   # 等到工人在远程落了提交再叫本机分叉；机器慢时派活走到工人要几十秒，上限照那次派活自己的时限（150 秒）
git -C "$LH" commit -q --allow-empty -m 本机分叉; wait "$pk" 2>/dev/null; k1=$?
wl="$(git -C "$SQ" rev-parse -q --verify refs/fac/lh 2>/dev/null)"; lhf="$(LEASE fh sq35 lh zcode)"
idle="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get("idle"))' "${lhf%% *}" 2>/dev/null)"
# 合并要的：项目自己的远端（不动别的用例的裸仓库）、没有 CI 的项目要的全量检查和 land 脚本。派活以后才写：项目配置闸派活时也在看 .factory
git init -q --bare "$T/lho.git"; git -C "$SQ" push -q "$T/lho.git" refs/remotes/origin/main:refs/heads/main; git -C "$SQ" remote set-url origin "$T/lho.git"; git -C "$SQ" fetch -q origin
printf 'FAC_CHECK=true\n' > "$SQ/.factory/config"; printf '#!/usr/bin/env bash\ngit -C "$1" push -q origin "HEAD:main"\n' > "$SQ/.factory/land"; chmod +x "$SQ/.factory/land"
mkdir -p "$SQ/_tmp/factory"; date +%s > "$SQ/_tmp/factory/last-sweep"; printf '正文\n' > "$T/lhbody"
git -C "$LH" cherry-pick "refs/fac/lh" >/dev/null 2>&1; (cd "$SQ" && bash "$F" receipt _tmp/wt-lh --user 看过 >/dev/null 2>&1); kdw=0; [ -d "$DRH/fac/work/lh" ] && kdw=1
LND _tmp/wt-lh > "$T/ok2" 2>&1; k2=$?; rk2="$(cat "$T/ok2")"
[ "$k1" = 73 ] && [ -n "$wl" ] && has "$lhf" 'held=True' && [ "$idle" = True ] && [ "$kdw" = 1 ] && [ "$k2" = 0 ] && has "$rk2" '顺手收掉只剩文件的占用：lh（zcode）' && [ -z "$(LEASE fh sq35 lh zcode)" ] && [ ! -d "$DRH/fac/work/lh" ] && [ "$(git -C "$SQ" rev-parse refs/fac/lh)" = "$wl" ] && ! git --git-dir="$DRH/fac/sq35.git" rev-parse -q --verify refs/heads/factory/lh >/dev/null 2>&1; rk35k1=$?
# 手造一条只剩文件的占用和丢弃记录：lhmk <活名> <丢弃记录里写的提交号>。工作树在 factory/<活名> 上，带一个提交和用户原话的回执，合得进去
lhmk() { local w="$SQ/_tmp/wt-$1" lf; git -C "$SQ" worktree add -q -b "factory/$1" "$w" origin/main; echo "$1" > "$w/$1"; git -C "$w" add -A; git -C "$w" commit -qm "$1"
  mkdir -p "$SQ/_tmp/factory/$1/out-zcode"; printf 'FAC_PLACE_CONN=fh\nFAC_JOB=%s\nFAC_ENGINE=zcode\nFAC_WORKTREE=%s\nFAC_TMO=60\nFAC_DROP_SHA=%s\n' "$1" "$w" "$2" > "$SQ/_tmp/factory/$1/out-zcode/discard.env"
  (cd "$SQ" && bash "$F" receipt "_tmp/wt-$1" --user 看过 >/dev/null 2>&1)
  lf="$(python3 - "$H" "$1" <<'PYLH'
import sys, time
sys.path.insert(0, sys.argv[1] + "/scripts")
import placing
with placing.lease_lock(): print(placing.write_lease({"kind":"worker","cpu":1,"mem":1,"pid":999999999,"proc_start":"","ts":time.time()-600,"remote_pid":"","job":sys.argv[2],"engine":"zcode","role":"作者","project":"sq35","place":"fh","place_type":"host","conn":"fh","group":""}))
PYLH
)"
  python3 "$H/scripts/placing.py" hold --path "$lf" --why 测试保留 --idle --wt "$w" --tmo 60 --role 作者 >/dev/null 2>&1; echo "$lf"; }
lhmk lh2 "$(git -C "$SQ" rev-parse origin/main)"; LND _tmp/wt-lh2 > "$T/ok3" 2>&1; k3=$?; rk3="$(cat "$T/ok3")"; l2="$(LEASE fh sq35 lh2 zcode)"
[ "$k3" = 0 ] && has "$rk3" '对不上，远程没动' && [ -n "$l2" ]; rk35k2=$?
o3="$(git -C "$SQ" rev-parse origin/main)"; lhmk lh3 "$o3"; git -C "$SQ" update-ref refs/fac/lh3 "$o3"   # 对得上，可这时连不上
touch "$DRH/down"; LND _tmp/wt-lh3 > "$T/ok4" 2>&1; k4=$?; rm -f "$DRH/down"; rk4="$(cat "$T/ok4")"; l3="$(LEASE fh sq35 lh3 zcode)"
[ "$k4" = 0 ] && has "$rk4" '没收掉' && has "$rk4" '以后 fac health --drop 会拒绝' && [ -n "$l3" ] && [ "$(git -C "$SQ" rev-parse refs/fac/lh3)" = "$o3" ]; rk35k3=$?
python3 "$H/scripts/placing.py" release --path "${l2%% *}" >/dev/null 2>&1; python3 "$H/scripts/placing.py" release --path "${l3%% *}" >/dev/null 2>&1
[ "$rk35k1$rk35k2$rk35k3" = 000 ]; rc35k=$?
[ "$rc35k" = 0 ] || { echo "--35k ${rk35k1}${rk35k2}${rk35k3} k=$k1/$k2/$k3/$k4 wl=$wl idle=$idle lhf=[$lhf]--"; tail -n 12 "$T/ok1" "$T/ok2" "$T/ok3" "$T/ok4"; }
ok "35k 合成功以后收掉只剩文件的占用：占用没了、远程目录没了、refs/fac/活名 还在；提交对不上的不收；连不上时合并照样成功、留着并说清怎么收" $rc35k
python3 "$H/scripts/placing.py" release --path "$oh" >/dev/null 2>&1
printf 'fh host fh\n' > "$CF/places"; rm -rf "$CF/probe" "$CF/leases"; cp "$EN/engb" "$EN/zcode"; chmod +x "$EN/zcode"; cd "$SP"

# 28. rc=0 也把“不能快进留在 refs/fac”打出来：fac 退出打印段读 driver-pull.log（负向核对：删掉就红）
grep -q '不能快进' "$H/scripts/fac"; ok "rc=0 也把不能快进留在 refs/fac 打出来" $?


# 31. 验收证据一律写工作树 _tmp/evidence（相对路径），远端真走 push/start/pull 拉回本机；任务书头部不出现主控机绝对路径。
#     负向核对真做：把 scripts/fac 副本改回写主控机绝对路径，同一条相对路径检查红
newacc() { local n="$1"; git worktree add -q "_tmp/wt-$n" -b "factory/$n" 2>/dev/null || git worktree add -q "_tmp/wt-$n" -b "factory/$n"; mkdir -p "_tmp/wt-$n/.agents/skills"; cp -r "$T/r/.agents/skills/verify-x" "_tmp/wt-$n/.agents/skills/"; echo "$n" > "_tmp/wt-$n/a-$n.txt"; git -C "_tmp/wt-$n" add -A; git -C "_tmp/wt-$n" commit -qm "$n"; }
evbrief() { mkdir -p "_tmp/factory/$1"; printf '# 验收\n资源：cpu=0.5 mem=1。\n需要：无界面\n## 照样要能用的\n没有收紧\n' > "_tmp/factory/$1/brief.md"; }
EVACC() { local job="$1" wt="$2" fac="${3:-$F}"; DRIVER_REMOTE_HOME="$DRH" PCLI_ZCODE=yes PCPU=7 PMEMTOT=13 PMEMFREE=9 PLOAD1=1 PATH="$PB:$PATH" FAC_DRIVER_POLL=0.1 FAC_HOST=fh FAC_AUTHOR=devin FAC_LOADAVG='0.1 0.1 0.1' bash "$fac" accept "$job" zcode "$wt" 60 > "$T/o$job" 2>&1; }
printf 'fh host fh\n' > "$CF/places"; printf 'zcode * 自动\n' > "$CF/migrate"; : > "$CF/policy"; rm -f "$CF/ext/remote.sh"; rm -rf "$CF/probe" "$CF/leases"
cat > "$EN/zcode" <<'EZW1'
#!/usr/bin/env bash
tok="$(sed -n 's/^轮次：//p' "$2" | head -1)"
cp "$2" "$3/got.md"; mkdir -p "$1/_tmp/evidence"
echo 截图 > "$1/_tmp/evidence/1.txt"
printf 'VERIFIED\n轮次：%s\n体检：0\n跳过的地图行：无\n' "$tok" > "$1/_tmp/evidence/verdict"
echo remote-worker-report > "$3/stdout.txt"; echo 0 > "$3/rc"
EZW1
chmod +x "$EN/zcode"
newacc ae1; evbrief ev1; EVACC ev1 _tmp/wt-ae1; a=$?; ev="$(ls -td _tmp/factory/ev1/evidence-* | head -1)"
hdr="$(sed -n 's/^证据目录：//p' _tmp/factory/ev1/out-zcode/got.md | head -1)"
[ "$a" = 0 ] && has "$(cat "$T/oev1")" '== 验收 ev1：VERIFIED' && [ "$hdr" = '_tmp/evidence/' ] && ! grep -q "^证据目录：/" _tmp/factory/ev1/out-zcode/got.md && [ -s "$ev/verdict" ] && [ -f "$ev/1.txt" ]; rc31=$?
[ "$rc31" = 0 ] || { echo "--31 fac=$a hdr=$hdr ev=$ev--"; cat "$T/oev1"; ls -la "$ev" 2>&1; }
ok "远端验收：任务书头部只写工作树的相对路径 _tmp/evidence/，不出现主控机绝对路径；远端 verdict 和证据随 pull 带回本机，结论 VERIFIED" $rc31
# 负向核对真做：改回写主控机绝对路径，同一条检查要红
MUT="$T/facmut"; mkdir -p "$MUT"; cp -R "$H/scripts" "$H/assets" "$H/references" "$H/agents" "$H/fac" "$MUT/"
python3 - "$MUT/scripts/fac" <<'PYMUT'
import sys
p=sys.argv[1]; s=open(p,encoding='utf-8').read()
old="printf '证据目录：_tmp/evidence/\\nverdict、must-real.txt 和证据都放这里（相对工作树的路径，不要写主控机绝对路径）。\\n'"
new="printf '证据目录：%s/_tmp/evidence/\\nverdict、must-real.txt 和证据都放这里。\\n' \"$ROOT\""
assert old in s
open(p,'w',encoding='utf-8').write(s.replace(old,new))
PYMUT
newacc ae1m; evbrief ev1m; EVACC ev1m _tmp/wt-ae1m "$MUT/fac"; a=$?; hdrm="$(sed -n 's/^证据目录：//p' _tmp/factory/ev1m/out-zcode/got.md | head -1)"
[ "$hdrm" != '_tmp/evidence/' ] && grep -q "^证据目录：/" _tmp/factory/ev1m/out-zcode/got.md; rc31n=$?
[ "$rc31n" = 0 ] || { echo "--31负向 a=$a hdrm=$hdrm--"; cat "$T/oev1m" 2>/dev/null; }
ok "负向核对：把证据目录改回写主控机绝对路径，任务书头部相对路径用例红（${hdrm}）" $rc31n
rm -rf "$MUT"

# 32. 派验收前清掉验收工作树的 _tmp/evidence，远端那份也不带着上一轮的（含被分支跟踪的旧 evidence 文件）
newacc ae2; mkdir -p "_tmp/wt-ae2/_tmp/evidence"; echo 上一轮 > "_tmp/wt-ae2/_tmp/evidence/old.txt"; git -C _tmp/wt-ae2 add -f _tmp/evidence/old.txt; git -C _tmp/wt-ae2 commit -qm 上一轮证据
evbrief ev2
cat > "$EN/zcode" <<'EZW2'
#!/usr/bin/env bash
tok="$(sed -n 's/^轮次：//p' "$2" | head -1)"
cp "$2" "$3/got.md"; [ -e "$1/_tmp/evidence/old.txt" ] && echo old-present > "$3/old-check.txt"
mkdir -p "$1/_tmp/evidence"; echo 新的 > "$1/_tmp/evidence/new.txt"
printf 'VERIFIED\n轮次：%s\n体检：0\n跳过的地图行：无\n' "$tok" > "$1/_tmp/evidence/verdict"
echo remote-worker-report > "$3/stdout.txt"; echo 0 > "$3/rc"
EZW2
chmod +x "$EN/zcode"; EVACC ev2 _tmp/wt-ae2; a=$?; ev="$(ls -td _tmp/factory/ev2/evidence-* | head -1)"
[ "$a" = 0 ] && ! grep -q '验收人动过' "$T/oev2" && [ ! -e _tmp/factory/ev2/out-zcode/old-check.txt ] && [ ! -e "$ev/old.txt" ] && [ -f "$ev/new.txt" ] && has "$(cat "$T/oev2")" '== 验收 ev2：VERIFIED'; rc32=$?
[ "$rc32" = 0 ] || { echo "--32 a=$a--"; cat "$T/oev2"; ls -la "$ev" 2>&1; cat _tmp/factory/ev2/out-zcode/old-check.txt 2>&1; }
ok "派验收前清掉验收工作树和远端的 _tmp/evidence，上一轮留下的不混进来" $rc32
# 32b. 验收人改了产品文件、加了新文件：本机、远程都要报出来，证据目录里的不报（负向核对：排除证据目录的写法 git 不认，一条也报不出来，红。2026-12-15 验收 e1a 抓到的）
cat > "$EN/zcode" <<'EZW2B'
#!/usr/bin/env bash
tok="$(sed -n 's/^轮次：//p' "$2" | head -1)"; for f in "$1"/a-*.txt; do echo 动了 >> "$f"; done; echo x > "$1/product-new.txt"
mkdir -p "$1/_tmp/evidence"; echo 新的 > "$1/_tmp/evidence/new.txt"; printf 'VERIFIED\n轮次：%s\n体检：0\n跳过的地图行：无\n' "$tok" > "$1/_tmp/evidence/verdict"
echo 报告 > "$3/stdout.txt"; echo 0 > "$3/rc"
EZW2B
chmod +x "$EN/zcode"; newacc ae2b; w2=""; for j in ev2r ev2l; do evbrief $j; if [ $j = ev2r ]; then EVACC $j _tmp/wt-ae2b; else rm -rf "$CF/probe" "$CF/leases"; FAC_LOCAL_RUN=on FAC_AUTHOR=devin FAC_LOADAVG='0.1 0.1 0.1' PATH="$PB:$PATH" bash "$F" accept $j zcode _tmp/wt-ae2b 60 > "$T/o$j" 2>&1; fi
  n2="$(sed -n '/^验收人动过这些文件/,/^==/p' "$T/o$j")"; has "$n2" a-ae2b.txt && has "$n2" product-new.txt && ! has "$n2" _tmp/evidence && ! has "$(cat "$T/o$j")" 'fatal:' || w2="$w2 $j"; done
[ -z "$w2" ]; r=$?; [ $r = 0 ] || { echo "--32b$w2--"; tail -12 "$T/oev2r"; tail -12 "$T/oev2l"; }
ok "验收人动了产品文件、加了新文件：本机、远程都报出来，证据目录里的不报" $r

# 33. 证据没拉回：写明哪台、失败原因、怎么再取一次，真的再取一次再下结论；没拉回不算工人没验完（退出码用工人的 0、记环境失败）
cat > "$EN/zcode" <<'EZW3'
#!/usr/bin/env bash
tok="$(sed -n 's/^轮次：//p' "$2" | head -1)"
mkdir -p "$1/_tmp/evidence"; echo 截图 > "$1/_tmp/evidence/1.txt"
printf 'VERIFIED\n轮次：%s\n体检：0\n跳过的地图行：无\n' "$tok" > "$1/_tmp/evidence/verdict"
echo remote-worker-report > "$3/stdout.txt"; echo 0 > "$3/rc"
EZW3
chmod +x "$EN/zcode"; newacc ae3; evbrief ev3; echo 6 > "$T/evcut"
DRIVER_REMOTE_HOME="$DRH" PCLI_ZCODE=yes PCPU=7 PMEMTOT=13 PMEMFREE=9 PLOAD1=1 PATH="$PB:$PATH" FAC_DRIVER_POLL=0.1 FAC_HOST=fh FAC_AUTHOR=devin FAC_LOADAVG='0.1 0.1 0.1' RSYNC_CUT='fac/work/ev3/_tmp/evidence/='"$T/evcut" bash "$F" accept ev3 zcode _tmp/wt-ae3 60 > "$T/oev3" 2>&1; a=$?
line3="$(grep '== 验收 ev3：' "$T/oev3")"; cmd3="$(printf '%s\n' "$line3" | sed 's/.*怎么再取一次：//')"
rrc3="$(cut -f5 _tmp/factory/ev3/accept.tsv)"; env3="$(LC_ALL=C awk -F'\t' '$3=="factory-ae3"{v=$6}END{print v}' _tmp/factory/accepts.tsv)"
[ "$a" = 1 ] && has "$line3" '== 验收 ev3：INCONCLUSIVE' && has "$line3" '证据没拉回' && has "$line3" 'fh' && has "$line3" '远程证据没取回本机' && has "$line3" '怎么再取一次' && has "$line3" 'remote.sh' && ! has "$line3" '没找到 verdict' && ! has "$line3" '拉回来了但没有' && [ "$rrc3" = 0 ] && [ "$env3" = 环境失败 ] && [ "$(cat "$T/evcut")" = 0 ]; rc33=$?
[ "$rc33" = 0 ] || { echo "--33 a=$a rrc=$rrc3 env=$env3 cut=$(cat "$T/evcut")--"; cat "$T/oev3"; cat _tmp/factory/ev3/accept.tsv 2>&1; }
ok "证据没拉回：写明哪台 fh、失败原因、怎么再取一次，并真的再取一次再下结论；不算工人没验完（验收记工人退出码 0，环境失败）" $rc33
# 照输出里的“怎么再取一次”真跑一次，证据和 verdict 取回来
eval "DRIVER_REMOTE_HOME=\$DRH PATH=\$PB:\$PATH $cmd3" > "$T/ev3rec" 2>&1; r3=$?; evw="_tmp/wt-acc-ev3/_tmp/evidence"
[ "$r3" = 0 ] && [ -s "$evw/verdict" ] && [ -f "$evw/1.txt" ]; rc33b=$?
[ "$rc33b" = 0 ] || { echo "--33b rc=$r3 cmd=$cmd3--"; cat "$T/ev3rec"; ls -la "$evw" 2>&1; }
ok "按“怎么再取一次”的命令照抄执行能把证据和 verdict 拉回来" $rc33b

# 34. 拉回来了但没有这一轮的 verdict（证据文件有，verdict 没有）：和“证据没拉回”“verdict 轮次不对”分开说
cat > "$EN/zcode" <<'EZW4'
#!/usr/bin/env bash
mkdir -p "$1/_tmp/evidence"; echo 截图 > "$1/_tmp/evidence/pic.txt"
echo remote-worker-report > "$3/stdout.txt"; echo 0 > "$3/rc"
EZW4
chmod +x "$EN/zcode"; newacc ae4; evbrief ev4; EVACC ev4 _tmp/wt-ae4; a=$?; ev="$(ls -td _tmp/factory/ev4/evidence-* | head -1)"
line4="$(grep '== 验收 ev4：' "$T/oev4")"
[ "$a" = 1 ] && has "$line4" '== 验收 ev4：INCONCLUSIVE' && has "$line4" '拉回来了但没有这一轮的 verdict' && ! has "$line4" '证据没拉回' && [ "$(cut -f7 _tmp/factory/ev4/accept.tsv)" = 1 ] && [ -f "$ev/pic.txt" ]; rc34=$?
[ "$rc34" = 0 ] || { echo "--34 a=$a--"; cat "$T/oev4"; ls -la "$ev" 2>&1; cat _tmp/factory/ev4/accept.tsv 2>&1; }
ok "拉回来了但没有这一轮的 verdict：有证据文件、没有 verdict，记 INCONCLUSIVE 并这么说明" $rc34

# 35. verdict 有但轮次不对：和“拉回来了但没有这一轮的 verdict”分开说
cat > "$EN/zcode" <<'EZW5'
#!/usr/bin/env bash
mkdir -p "$1/_tmp/evidence"; echo 截图 > "$1/_tmp/evidence/1.txt"
printf 'VERIFIED\n轮次：r0-别的轮\n体检：0\n' > "$1/_tmp/evidence/verdict"
echo remote-worker-report > "$3/stdout.txt"; echo 0 > "$3/rc"
EZW5
chmod +x "$EN/zcode"; newacc ae5; evbrief ev5; EVACC ev5 _tmp/wt-ae5; a=$?; line5="$(grep '== 验收 ev5：' "$T/oev5")"
[ "$a" = 1 ] && has "$line5" '== 验收 ev5：INCONCLUSIVE' && has "$line5" 'verdict 轮次不对' && has "$line5" '没带这一轮的令牌' && ! has "$line5" '拉回来了但没有' && ! has "$line5" '证据没拉回'; rc35=$?
[ "$rc35" = 0 ] || { echo "--35 a=$a--"; cat "$T/oev5"; }
ok "verdict 有但轮次不对：记 INCONCLUSIVE，写明轮次不对（不是“没找到 verdict”）" $rc35

# 36. 工人退出 0、证据 0 份、场所不是本机：驱动有 pull 就再调一次 pull 再数；插件没带回来算证据没拉回
mkdir -p "$XF/evplug"; : > "$T/evpluglog"
printf 'order.worker=0\norder.light=0\npolicy=ev-ok\nrepo=ev-ok\naccount_cap=no\n' > "$XF/evplug/meta"
cat > "$XF/evplug/driver" <<'EVP'
#!/usr/bin/env bash
echo "$1" >> "${EVPLUG_LOG:?}"
case "${1:-}" in
  probe) echo "FACPROBE1 type=evplug os=linux arch=x86_64 cpu=4 memtot=16 memfree=16 loadfree=4 steal=0 yieldfree=ok net=ok cli.zcode=yes" ;;
  start) echo started ;;
  poll) echo "done rc=0" ;;
  pull) echo evplug-report > "${FAC_OUT:?}/stdout.txt" ;;
  capabilities) echo destroy-split ;;
  destroy) exit 0 ;;
esac
exit 0
EVP
chmod +x "$XF/evplug/driver"
printf 'ep evplug sess\n' > "$CF/places"; printf 'zcode * 自动\n' > "$CF/migrate"; printf 'ev-ok=yes\n' > "$CF/policy"; rm -rf "$CF/probe" "$CF/leases"
newacc ae6; evbrief ev6
EVPLUG_LOG="$T/evpluglog" PATH="$PB:$PATH" FAC_DRIVER_POLL=0.1 FAC_HOST=ep FAC_AUTHOR=devin FAC_LOADAVG='0.1 0.1 0.1' bash "$F" accept ev6 zcode _tmp/wt-ae6 60 > "$T/oev6" 2>&1; a=$?
line6="$(grep '== 验收 ev6：' "$T/oev6")"; npull="$(grep -c '^pull' "$T/evpluglog")"
[ "$a" = 1 ] && [ "$npull" = 2 ] && has "$line6" '== 验收 ev6：INCONCLUSIVE' && has "$line6" '证据没拉回' && has "$line6" '场所插件没带回来' && has "$line6" '怎么再取一次'; rc36=$?
[ "$rc36" = 0 ] || { echo "--36 a=$a pull=$npull--"; cat "$T/oev6"; cat "$T/evpluglog"; }
ok "工人退出 0、证据 0 份、场所不是本机：驱动有 pull 就再调一次再数（pull 调了 2 次）；插件没带回来算“证据没拉回：场所插件没带回来”" $rc36
rm -rf "$XF/evplug"; printf 'fh host fh\n' > "$CF/places"; : > "$CF/policy"; rm -rf "$CF/probe" "$CF/leases"

# 37. 额度恢复后接着跑（FAC_RESUME，同一轮）：干到一半的证据不清，本机、远程都接得上；新的一轮照清
#     （负向核对：清之前不看 FAC_RESUME，本机那条红；push 不带 evidence-prev，远程那条红）
cat > "$EN/zcode" <<'EZW7'
#!/usr/bin/env bash
if [ -f "$1/_tmp/evidence/half.txt" ]; then echo 接上了 > "$3/half.txt"; else echo 没有 > "$3/half.txt"; fi
mkdir -p "$1/_tmp/evidence" "$1/_tmp/out"; echo 后半 > "$1/_tmp/evidence/rest.txt"; echo 方案 > "$1/_tmp/out/plan.md"
echo 报告 > "$3/stdout.txt"; echo 0 > "$3/rc"
EZW7
chmod +x "$EN/zcode"; newacc ae7; evbrief ev7; mkdir -p _tmp/wt-ae7/_tmp/evidence
ev7() { rm -rf "$CF/probe" "$CF/leases"; echo 前半 > _tmp/wt-ae7/_tmp/evidence/half.txt; env "$@" DRIVER_REMOTE_HOME="$DRH" PCLI_ZCODE=yes PCPU=7 PMEMTOT=13 PMEMFREE=9 PLOAD1=1 PATH="$PB:$PATH" FAC_DRIVER_POLL=0.1 bash "$F" run zcode ev7 _tmp/wt-ae7 60 验收 > "$T/oev7" 2>&1; cat _tmp/factory/ev7/out-zcode/half.txt 2>/dev/null; }
h1="$(ev7 FAC_LOCAL_RUN=on FAC_RESUME=1 FAC_ROUND=r1-fixed)"; h2="$(ev7 FAC_HOST=fh FAC_RESUME=1 FAC_ROUND=r1-fixed)"; o2="$(cat "$T/oev7")"
[ -f _tmp/wt-ae7/_tmp/evidence/half.txt ] && [ -f _tmp/wt-ae7/_tmp/evidence/rest.txt ]; e7=$?
h3="$(ev7 FAC_LOCAL_RUN=on)"; h4="$(ev7 FAC_HOST=fh)"
[ "$h1$h2$h3$h4" = 接上了接上了没有没有 ] && [ "$e7" = 0 ]; rc37=$?; [ "$rc37" = 0 ] || { echo "--37 本机续=$h1 远程续=$h2 本机新=$h3 远程新=$h4 拉回=$e7--"; printf '%s\n' "$o2" | tail -8; tail -5 "$T/oev7"; }
ok "额度恢复后接着跑的验收：干到一半的证据本机、远程都还在，跑完两段一起拉回；新的一轮照清" $rc37
# 远程工人写在 _tmp/out/ 的文档跟着拉回来（负向核对：pull 不取 _tmp/out，红。2026-12-15 一份方案就这么丢的）
[ "$(cat _tmp/factory/ev7/out-zcode/deliver/plan.md 2>/dev/null)" = 方案 ] && has "$(cat "$T/oev7")" '交付物（工人写在 _tmp/out/ 的）'; ok "远程工人写在 _tmp/out/ 的文档拉回 out 目录的 deliver/，fac run 说在哪" $?

# 38. _tmp 是软链接就不派，别处的文件一个不动（负向核对：tmp_real 空着，别处的 KEEP 没了、被盖掉，红）：工作树里是的（验收）、提交进分支的（哪个角色都不派）；
#     干到一半被换成软链接的，拉回时不写过去，算拉回失败、远程留着
mkdir -p "$T/victim/evidence"; echo KEEP > "$T/victim/evidence/1.txt"; newacc ae8; evbrief ev8; rm -rf _tmp/wt-ae8/_tmp; ln -s "$T/victim" _tmp/wt-ae8/_tmp
REV() { rm -rf "$CF/probe" "$CF/leases"; env "${@:4}" DRIVER_REMOTE_HOME="$DRH" PCLI_ZCODE=yes PCPU=7 PMEMTOT=13 PMEMFREE=9 PLOAD1=1 PATH="$PB:$PATH" FAC_DRIVER_POLL=0.1 bash "$F" run zcode "$1" "_tmp/wt-$2" 60 "$3" > "$T/oev8" 2>&1; }
w8=""; for h in FAC_LOCAL_RUN=on FAC_HOST=fh; do REV ev8 ae8 验收 $h; [ $? != 0 ] && has "$(cat "$T/oev8")" '_tmp 是软链接' || w8="$w8 验收$h"; done
git -C _tmp/wt-ae8 add -f _tmp; git -C _tmp/wt-ae8 commit -qm 软链接进了分支
REV ev8 ae8 调研 FAC_HOST=fh; [ $? != 0 ] && has "$(cat "$T/oev8")" '分支里的 _tmp 是软链接' || w8="$w8 进分支"
cat > "$EN/zcode" <<'EZW8'
#!/usr/bin/env bash
mkdir -p "$1/_tmp/evidence"; echo 远程的 > "$1/_tmp/evidence/1.txt"; rm -rf "$SWAP8/_tmp"; ln -s "$VIC8" "$SWAP8/_tmp"; echo 报告 > "$3/stdout.txt"; echo 0 > "$3/rc"
EZW8
chmod +x "$EN/zcode"; newacc ae9; evbrief ev9; sed -i.bak "s#\$SWAP8#$SP/_tmp/wt-ae9#g; s#\$VIC8#$T/victim#g" "$EN/zcode"; rm -f "$EN/zcode.bak"
REV ev9 ae9 验收 FAC_HOST=fh; [ $? != 0 ] && has "$(cat "$T/oev8")" '_tmp 是软链接' && [ -f "$DRH/fac/work/ev9/_tmp/evidence/1.txt" ] || w8="$w8 中途换"
[ "$(cat "$T/victim/evidence/1.txt")" = KEEP ] && [ "$(ls "$T/victim/evidence")" = 1.txt ] || w8="$w8 别处被动过"
[ -z "$w8" ]; r=$?; [ $r = 0 ] || { echo "--38$w8--"; ls -R "$T/victim"; tail -6 "$T/oev8"; }
ok "_tmp 是软链接：验收不派、提交进分支的哪个角色都不派，中途换成软链接的不写过去、远程留着，别处的文件一个没动" $r

# 39. 远程写在 _tmp/out/ 的文档取不回：算拉回失败、远程留着，不说有交付物；没写文档的不说（负向核对：取不回只提醒一句，远程目录被删，红）
cat > "$EN/zcode" <<'EZW9'
#!/usr/bin/env bash
mkdir -p "$1/_tmp/out"; [ "$FAC_JOB" = ev11 ] || echo 方案 > "$1/_tmp/out/plan.md"; echo 报告 > "$3/stdout.txt"; echo 0 > "$3/rc"
EZW9
chmod +x "$EN/zcode"; newacc ae10; evbrief ev10; evbrief ev11; echo 9 > "$T/evcut"
REV ev10 ae10 调研 FAC_HOST=fh RSYNC_CUT="fac/work/ev10/_tmp/out/=$T/evcut"; a=$?; o10="$(cat "$T/oev8")"
[ "$a" != 0 ] && has "$o10" '_tmp/out 里的文档没取回本机' && ! has "$o10" '交付物（' && [ -f "$DRH/fac/work/ev10/_tmp/out/plan.md" ]; r1=$?
REV ev11 ae10 调研 FAC_HOST=fh; a=$?; [ "$a" = 0 ] && ! has "$(cat "$T/oev8")" '交付物（'; r2=$?
[ "${r1}${r2}" = 00 ]; r=$?; [ $r = 0 ] || { echo "--39 取不回=$r1 没写=$r2--"; printf '%s\n' "$o10" | tail -8; tail -5 "$T/oev8"; }
ok "远程 _tmp/out/ 里的文档取不回：算拉回失败、远程那份留着，不谎报有交付物；没写文档的也不报" $r
for x in ae7 ae8 ae9 ae10; do rm -f "_tmp/wt-$x/_tmp" 2>/dev/null; git worktree remove --force "_tmp/wt-$x" 2>/dev/null; done; rm -rf "$T/victim" "$CF/probe" "$CF/leases" "$DRH/fac/work/ev9" "$DRH/fac/work/ev10" "$DRH/fac/out/ev9" "$DRH/fac/out/ev10"


# ===== 巡园（#34 后半）：默认只放本机、本机放不下就排队；明写去远程先核台账带不带得过去；收尾核产出；fac swept 只认最近一次 =====
# 用自己的一份干净项目 swproj：台账在仓库里，一开始没有远程机。活名里的时间用替身 date 钉住（FAKE_SWEEP_STAMP）：几次巡园各是一个目录，不挤在同一分钟里
SWP="$T/swproj"; git clone -q "$T/o.git" "$SWP" 2>/dev/null; git init -q --bare "$T/sw.git"; git -C "$SWP" remote set-url origin "$T/sw.git"
mkdir -p "$SWP/.factory"; printf '# 台账\n| 类 | 出现 |\n|---|---|\n' > "$SWP/.factory/weeds.md"
awk '/^>/{next} /^<.*>$/{print "写好了"; next} 1' "$H/assets/templates/goal.md" > "$SWP/.factory/goal.md"   # 作者活有“目标没说清不派”的闸：照别的用例的写法填一份
 git -C "$SWP" add -A; git -C "$SWP" commit -qm 台账进仓库; git -C "$SWP" push -q origin HEAD:main; git -C "$SWP" fetch -q
cat > "$EN/sgp" <<'EZS'
#!/usr/bin/env bash
printf '巡园报告\n' > "$3/stdout.txt"; [ -n "${FAKE_SWEEP_OUT:-}" ] && printf '| 类 | 出现 |\n|---|---|\n| 甲 | 两次 |\n' > "$(dirname "$3")/weeds-new.md"; echo 0 > "$3/rc"; exit 0
EZS
chmod +x "$EN/sgp"; export FAC_ENGINES="enga engb sgp"
mkdir -p "$T/swbin"; swdate="$(command -v date)"; cat > "$T/swbin/date" <<EZSD   # 用 here-doc 写：printf 的格式串会把 +%m%d 当成格式符
#!/usr/bin/env bash
[ "\$*" = "-u +%m%d-%H%M" ] && [ -n "\${FAKE_SWEEP_STAMP:-}" ] && { echo "\$FAKE_SWEEP_STAMP"; exit 0; }
[ "\$*" = "-u +%m%d" ] && [ -n "\${FAKE_SWEEP_TODAY:-}" ] && { echo "\$FAKE_SWEEP_TODAY"; exit 0; }
exec $swdate "\$@"
EZSD
chmod +x "$T/swbin/date"
SW() { (cd "$SWP" && env -u FAC_NO_QUEUE -u FAC_LOCAL_RUN FAC_QUEUE_MAX="${SWQ:-1}" FAC_QUEUE_POLL=0.2 PATH="$T/swbin:$T/bin:$PATH" "$@" bash "$F" "${SWA[@]}"); }
SWD() { printf '%s\n' "$SWP/_tmp/factory/garden-sweep-$1"; }   # 某一次巡园的活目录
rm -rf "$CF/places" "$CF/probe" "$CF/leases"

# 34c. 没有远程机的项目巡园照跑：默认只放本机，替身写了 weeds-new.md 才退出 0
SWA=(sweep sgp); FAKE_SWEEP_STAMP=1216-1000 FAKE_SWEEP_OUT=1 SW > "$T/swc" 2>&1; a=$?
[ "$a" = 0 ] && has "$(cat "$T/swc")" '巡园只放本机' && grep -qx '场所：本机（local）' "$(SWD 1216-1000)/out-sgp/placement.txt" && [ -s "$(SWD 1216-1000)/weeds-new.md" ]; rc34c=$?
[ "$rc34c" = 0 ] || { echo "--34c fac=$a--"; head -20 "$T/swc"; }
ok "34c 没有远程机的项目巡园照跑：默认只放本机，交了 weeds-new.md 退出 0" $rc34c

# 34d. 有远程机、本机占满：巡园只在本机排队（退出 75），不去远程、不启动工人（负向核对：fac sweep 不带 FAC_LOCAL_RUN，本机满就派到 fh，这条红）
printf 'fh host fh\n' > "$CF/places"; rm -rf "$CF/probe" "$CF/leases"
python3 - "$H" "$$" <<'PYBS'
import sys,time
sys.path.insert(0,sys.argv[1]+"/scripts")
import placing
pid=int(sys.argv[2])
row={"kind":"worker","cpu":99,"mem":1,"pid":pid,"proc_start":placing.process_start(pid),"ts":time.time(),"remote_pid":"","job":"busy","engine":"zcode","role":"作者","project":"swproj","place":"本机","place_type":"local","conn":"","group":""}
with placing.lease_lock(): placing.write_lease(row)
PYBS
SWA=(sweep sgp); FAKE_SWEEP_STAMP=1216-1001 FAKE_SWEEP_OUT=1 SW > "$T/swd" 2>&1; a=$?
[ "$a" = 75 ] && has "$(cat "$T/swd")" '巡园只放本机' && has "$(cat "$T/swd")" '没派出去：排队超过' && ! LC_ALL=C grep -q '^远程 ' "$(SWD 1216-1001)/out-sgp/placement.err" && [ ! -e "$(SWD 1216-1001)/out-sgp/driver-push.log" ] && [ ! -e "$DRH/fac/work/garden-sweep-1216-1001" ] && [ ! -e "$(SWD 1216-1001)/weeds-new.md" ]; rc34d=$?
[ "$rc34d" = 0 ] || { echo "--34d fac=$a--"; head -20 "$T/swd"; head -8 "$(SWD 1216-1001)/out-sgp/placement.err" 2>/dev/null; }
ok "34d 有远程机、本机占满：巡园只在本机排队（退出 75），不去远程、不启动工人" $rc34d
python3 - "$H" <<'PYBS2'
import sys
sys.path.insert(0,sys.argv[1]+"/scripts")
import placing
r=placing.find_lease("本机","swproj","busy","zcode")
if r: placing.release_lease(r["file"], r.get("pid"))
PYBS2

# 34e. 明写去远程（FAC_HOST=fh）：巡园要读的台账带不过去就不派，说缺什么，不留空的巡园目录（负向核对：不核材料，照派到 fh、活目录建出来，这条红）
n0="$(ls -d "$SWP"/_tmp/factory/garden-sweep-* 2>/dev/null | wc -l)"
SWA=(sweep sgp); FAKE_SWEEP_STAMP=1216-1002 FAC_HOST=fh SW > "$T/swe" 2>&1; a=$?
[ "$a" != 0 ] && has "$(cat "$T/swe")" '巡园不去 fh' && has "$(cat "$T/swe")" '带不过去' && has "$(cat "$T/swe")" 'cost.jsonl' && has "$(cat "$T/swe")" 'out-*' && ! has "$(cat "$T/swe")" 'weeds.md（' && [ ! -d "$(SWD 1216-1002)" ] && [ "$(ls -d "$SWP"/_tmp/factory/garden-sweep-* 2>/dev/null | wc -l)" = "$n0" ] && [ ! -e "$DRH/fac/work/garden-sweep-1216-1002" ]; rc34e=$?
[ "$rc34e" = 0 ] || { echo "--34e fac=$a--"; cat "$T/swe"; }
ok "34e 明写去远程：台账、费用记录、各活的 out-* 不在仓库里，带不过去就不派，说缺什么，也不留空的巡园目录" $rc34e
# 34e2. 明写去本机（FAC_HOST=local）：照跑
SWA=(sweep sgp); FAKE_SWEEP_STAMP=1216-1003 FAC_HOST=local FAKE_SWEEP_OUT=1 SW > "$T/swe2" 2>&1; a=$?
[ "$a" = 0 ] && grep -qx '场所：本机（local）' "$(SWD 1216-1003)/out-sgp/placement.txt" && [ -s "$(SWD 1216-1003)/weeds-new.md" ]; rc34e2=$?
ok "34e2 明写去本机（FAC_HOST=local）：巡园照跑" $rc34e2

# 34f. 工人退出 0 却没写 weeds-new.md：巡园不算做成，退出码不是 0，out/rc 也是 1（负向核对：fac run 收尾不核产出，退出 0，这条红）
SWA=(sweep sgp); FAKE_SWEEP_STAMP=1216-1004 SW > "$T/swf" 2>&1; a=$?
[ "$a" != 0 ] && has "$(cat "$T/swf")" '巡园没交产出' && [ "$(cat "$(SWD 1216-1004)/out-sgp/rc" 2>/dev/null)" = 1 ] && [ "$(cd "$SWP" && bash "$F" result garden-sweep-1216-1004 2>/dev/null | cut -f1)" = 1 ]; rc34f=$?
[ "$rc34f" = 0 ] || { echo "--34f fac=$a--"; tail -6 "$T/swf"; }
ok "34f 巡园的工人退出 0 却没交 weeds-new.md：不算做成（退出 1，out/rc 也是 1），说清缺哪个文件、怎么重跑" $rc34f

# 34g. fac swept 只认最近一次巡园目录里的产出：更早一次留着的 weeds-new.md 不捡（负向核对：fac swept 还按文件新旧捡 weeds-new.md，把更早那次记成巡过了，这条红）
mkdir -p "$(SWD 1215-0900)"; printf '| 类 |\n' > "$(SWD 1215-0900)/weeds-new.md"; touch_rel 9 "$SWP/.factory/weeds.md"; date +%s > "$SWP/_tmp/factory/last-said"
rm -f "$SWP/_tmp/factory/last-sweep"
SWA=(swept); SW > "$T/swg" 2>&1; a=$?
[ "$a" != 0 ] && has "$(cat "$T/swg")" '最近一次巡园 garden-sweep-1216-1004' && has "$(cat "$T/swg")" 'fac sweep' && [ ! -e "$SWP/_tmp/factory/last-sweep" ]; rc34g=$?
[ "$rc34g" = 0 ] || { echo "--34g fac=$a--"; cat "$T/swg"; }
ok "34g fac swept 只认最近一次巡园目录（garden-sweep-1216-1004）里的产出：那一次没交就拒，说清是哪一次、怎么重跑；更早一次留下的不捡，不记巡园时间" $rc34g
printf '| 类 |\n' > "$(SWD 1216-1004)/weeds-new.md"; SWA=(swept); SW > "$T/swg2" 2>&1; a=$?
[ "$a" = 0 ] && has "$(cat "$T/swg2")" '已记巡园时间' && [ -s "$SWP/_tmp/factory/last-sweep" ]; rc34g2=$?
ok "34g2 最近一次巡园交了产出：fac swept 照记" $rc34g2
# 34g3. 跨年也认：一月份看，去年 12-31 那次比今年 1 月的早（负向核对：sweep_last 只按名字排，去年 12 月那次被当成最近一次，这条红）
mkdir -p "$(SWD 0105-1010)" "$(SWD 1231-2359)"
SWA=(swept); FAKE_SWEEP_TODAY=0116 SW > "$T/swg3" 2>&1
has "$(cat "$T/swg3")" '最近一次巡园 garden-sweep-0105-1010'; rc34g3=$?
mkdir -p "$(SWD 1205-1010)"; FAKE_SWEEP_TODAY=1206 SW > "$T/swg3" 2>&1   # 年底看：比今天还晚的 12-31 是去年的，最近的是 12-05
has "$(cat "$T/swg3")" '最近一次巡园 garden-sweep-1205-1010'; rc34g3=$((rc34g3+$?))
rm -rf "$(SWD 0105-1010)" "$(SWD 1231-2359)" "$(SWD 1205-1010)"
ok "34g3 最近一次巡园按活名里的时间排，跨年也认：一月里看，去年 12-31 那次不算最近" $rc34g3
# 34g4. 自动入队的 q 前缀也认，且按剥掉 q 后的时间排，不被 q 字母颠倒（负向核对：不剥 q 或拿带 q 的原文当比较键，这条红）
sed -n '/^sweep_last() {/,/^}/p' "$H/scripts/fac" > "$T/swlast.sh"; printf 'FD="$1"; sweep_last\n' >> "$T/swlast.sh"
SWLAST() { PATH="$T/swbin:$T/bin:$PATH" FAKE_SWEEP_TODAY=1230 bash "$T/swlast.sh" "$SWP/_tmp/factory"; }
mkdir -p "$(SWD 1221-0737)" "$(SWD q1222-1212)"
g1="$(SWLAST)"; mkdir -p "$(SWD 1222-1213)"; g2="$(SWLAST)"
[ "$g1" = 'garden-sweep-q1222-1212' ] && [ "$g2" = 'garden-sweep-1222-1213' ]; rc34g4=$?
[ "$rc34g4" = 0 ] || { echo "--34g4 仅前两者=[$g1] 三者都在=[$g2]--"; }
rm -rf "$(SWD 1221-0737)" "$(SWD q1222-1212)" "$(SWD 1222-1213)"
ok "34g4 最近一次巡园认自动入队的 q 前缀（仅前两者时取 garden-sweep-q1222-1212），三项都在时取 garden-sweep-1222-1213，不被 q 字母颠倒" $rc34g4

# 34h. 平时能用的不许坏：巡园改完，审查活、作者活照样派远程（FAC_HOST=fh）
cat > "$EN/zcode" <<'EZB1S'
#!/usr/bin/env bash
cd "$1" || exit 2
git rev-parse --abbrev-ref HEAD > "$3/branch.txt"; git rev-parse HEAD > "$3/start-head.txt"; git rev-parse origin/main > "$3/baseline.txt" 2>/dev/null
j="$(basename "$(dirname "$3")")"; echo "change-$j" > "committed-$j.txt"; git add "committed-$j.txt"; git commit -qm "工人提交 $j"
git rev-parse HEAD > "$3/end-head.txt"; echo remote-worker-report > "$3/stdout.txt"
[ -f "$HOME/slow" ] && { touch "$(dirname "$3")/committed"; sleep 10; }; exit 0
EZB1S
chmod +x "$EN/zcode"; printf 'fh host fh\n' > "$CF/places"; rm -rf "$CF/probe" "$CF/leases"
mksw() { mkdir -p "$SWP/_tmp/factory/$1"; printf '# 任务\n资源：cpu=0.5 mem=1。\n' > "$SWP/_tmp/factory/$1/brief.md"; }
mksw swr1; RUNJ "$SWP" swr1 "$SWP" 60 审查 > "$T/swh1" 2>&1; a1=$?
mksw swa1; RUNJ "$SWP" swa1 "$SWP" 60 作者 > "$T/swh2" 2>&1; a2=$?
[ "$a1" = 0 ] && grep -qx '场所：fh（host）' "$SWP/_tmp/factory/swr1/out-zcode/placement.txt" && [ "$a2" = 0 ] && grep -qx '场所：fh（host）' "$SWP/_tmp/factory/swa1/out-zcode/placement.txt" && has "$(cat "$SWP/_tmp/factory/swa1/out-zcode/stdout.txt" 2>/dev/null)" remote-worker-report; rc34h=$?
[ "$rc34h" = 0 ] || { echo "--34h 审查=$a1 作者=$a2--"; tail -8 "$T/swh1"; tail -8 "$T/swh2"; }
ok "34h 平时能用的不许坏：审查活、作者活照样派远程（fh）" $rc34h
rm -rf "$DRH/fac/work/swr1" "$DRH/fac/work/swa1" "$DRH/fac/out/swr1" "$DRH/fac/out/swa1" "$SWP"

# ===== 35. 探测超时先看占用账里的心跳：这处上有活、心跳 1 分钟前更新过 → 不算连不上，照旧派得到，说明里带“探测超时，但上面的活还在动”，不再等两倍限时那一次；
#       心跳 10 分钟前 → 照次数冷却；冷却里排着的原因只说连不上和几秒后再试，不列差工人、差构建、核不够（从空结果推出来的假原因）
#       （负向核对：判连不上前不看心跳，前半排队；心跳旧的也算活着，中段派过去；原因照空事实接着推，最后一条红） =====
HBP="$T/hbproj"; git clone -q "$T/sp.git" "$HBP" 2>/dev/null; git init -q --bare "$T/hb.git"; git -C "$HBP" remote set-url origin "$T/hb.git"
printf 'fh host fh\n' > "$CF/places"; rm -rf "$CF/probe" "$CF/leases"; : > "$SSH_LOG"
mkdir -p "$HBP/_tmp/factory/hb1"; printf '# 任务\n资源：cpu=0.5 mem=1。\n需要：无界面\n' > "$HBP/_tmp/factory/hb1/brief.md"
HBFH() { grep -c '^fh ' "$SSH_LOG"; }   # 这一轮对 fh 发了几次 ssh
hbage() { python3 -c 'import json,sys; p=sys.argv[1]; d=json.load(open(p)); d["dynamic_ts"]-=121; d["ts"]-=121; json.dump(d,open(p,"w"))' "$CF/probe/fh"; }   # 动态项拨过期：fac plan 不带 --fresh 照旧用缓存，逼它重探
HBSLOW() { (cd "$HBP" && FAC_HOST=fh SSH_DELAY=15 FAC_PROBE_TIMEOUT=1 PCLI_ZCODE=yes PATH="$PB:$PATH" bash "$F" plan hb1 zcode 审查 > "$T/ohb" 2>&1); }   # 假 ssh 装死，探测 1 秒就超时
(cd "$HBP" && FAC_HOST=fh PCLI_ZCODE=yes PATH="$PB:$PATH" bash "$F" plan hb1 zcode 审查 > "$T/ohb0" 2>&1)   # 先探通一次，留下这处的静态结果
hblease() { python3 - "$H" "$HBP" "$$" "$1" <<'PYHB'
import os,sys,time
sys.path.insert(0,sys.argv[1]+"/scripts")
import placing
root,pid,ago=sys.argv[2],int(sys.argv[3]),float(sys.argv[4])   # fh 上登记一件活 hbjob，它的心跳文件最后一行是 ago 秒前
old=placing.find_lease("fh","hbproj","hbjob","zcode")
if old: placing.release_lease(old["file"])
row={"kind":"worker","cpu":1,"mem":2,"pid":pid,"proc_start":placing.process_start(pid),"ts":time.time(),"remote_pid":"","job":"hbjob","engine":"zcode","role":"审查","project":"hbproj","place":"fh","place_type":"host","conn":"fh","group":""}
with placing.lease_lock(): placing.write_lease(row)
d=os.path.join(root,"_tmp","factory","hbjob","out-zcode"); os.makedirs(d,exist_ok=True)
open(os.path.join(d,"heartbeat"),"w").write("%d 3 1200 abcdef\n" % int(time.time()-ago))
PYHB
}
hblease 60; hbage; : > "$SSH_LOG"; HBSLOW
grep -q '^决定：host:fh' "$T/ohb" && grep -q '探测超时，但上面的活还在动' "$T/ohb" && [ "$(HBFH)" = 1 ]; a=$?   # 还能派到这台；心跳顶用就不等两倍限时那一次
hblease 600; : > "$SSH_LOG"; HBSLOW
grep -q '^决定：排队' "$T/ohb" && grep -qx '远程 fh：连不上，60 秒后再试' "$T/ohb" && [ "$(HBFH)" = 2 ]; b=$?   # 心跳旧了：照次数冷却，第一次 60 秒
: > "$SSH_LOG"; HBSLOW
grep -q '^决定：排队' "$T/ohb" && grep -qE '^远程 fh：连不上，[0-9]+ 秒后再试$' "$T/ohb" && ! grep '^远程 fh' "$T/ohb" | grep -qE '差 工人|差 构建|核不够' && [ "$(HBFH)" = 0 ]; c=$?   # 冷却里：只说连不上和几秒后再试，不再探
[ "$a" = 0 ] && [ "$b" = 0 ] && [ "$c" = 0 ]; r=$?; [ "$r" = 0 ] || { echo "--35 ${a}${b}${c}--"; cat "$T/ohb0" "$T/ohb"; }
ok "探测超时先看占用账：心跳 1 分钟前照旧派得到，10 分钟前照次数冷却；冷却里排队原因只说连不上和几秒后再试" "$r"
rm -rf "$HBP" "$T/hb.git" "$CF/leases"
