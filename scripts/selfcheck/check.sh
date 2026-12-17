echo "== fac check（假 ssh：远程脚本当本机脚本跑，家目录换成假远程的，不连真机器）"
# 假 ssh：每次调用记一笔（目标、脚本头一行）。探测给一行定好事实，余量按目标改（FAKE_SSH_LOAD_ra、FAKE_SSH_MEM_rb）；FAKE_SSH_DOWN 里的目标连不上；
# FAKE_SSH_DROP 里的目标跑到一半断线（运行脚本已在后台起着，像真断线）。远程那边的 FAKE_HOST 是目标名，命令靠它分在哪台
RH="$T/rhome"; mkdir -p "$RH"; CF="$HOME/.config/factory"; SSHLOG="$T/ssh.log"; : > "$SSHLOG"
cat > "$T/bin/ssh" <<'E'
#!/usr/bin/env bash
tgt="${@: -2:1}"; s="${@: -1}"
up=0; run=0; case "$s" in *src.tgz*) up=1;; esac; case "$s" in *run.pid*) run=1;; esac
printf '%s\t%s\tup=%s run=%s\n' "$tgt" "$(printf '%s' "$s" | head -1)" "$up" "$run" >> "$FAKE_SSH_LOG"
case " ${FAKE_SSH_DOWN:-} " in *" $tgt "*) echo "ssh: connect to host $tgt port 22: No route to host" >&2; exit 255;; esac
case "$s" in '(echo '*)
  v="FAKE_SSH_LOAD_$tgt"; load="${!v:-${FAKE_SSH_LOAD:-4}}"; v="FAKE_SSH_MEM_$tgt"; mem="${!v:-${FAKE_SSH_MEM:-8}}"
  printf 'FACPROBE1 os=linux arch=x86_64 cpu=4 memtot=8 memfree=%s loadfree=%s steal=0 yieldfree=ok diskfree=40 net=ok node=ok java=ok python3=ok docker=no chrome=no tools=%%20 ws=0\n' "$mem" "$load"; exit 0;;
esac
mkdir -p "$FAKE_SSH_HOME/$tgt"
case " ${FAKE_SSH_DROP:-} " in *" $tgt "*) case "$s" in *run.pid*)
  (HOME="$FAKE_SSH_HOME/$tgt" FAKE_HOST="$tgt" sh -c "$s" </dev/null >/dev/null 2>&1 &); sleep 1
  echo "ssh: packet_write_wait: Connection to $tgt port 22: Broken pipe" >&2; exit 255;; esac;; esac
HOME="$FAKE_SSH_HOME/$tgt" FAKE_HOST="$tgt" exec sh -c "$s"
E
export FAKE_SSH_HOME="$RH" FAKE_SSH_LOG="$SSHLOG"
ckreset() { rm -rf "$CF/probe" "$CF/leases/cooldowns" "$RH"/fac; : > "$SSHLOG"; unset FAKE_SSH_DROP FAKE_SSH_DOWN FAKE_SSH_LOAD_ra FAKE_SSH_LOAD_rb FAKE_SSH_MEM_ra FAKE_SSH_MEM_rb; }
alive() { local st; st="$(ps -o stat= -p "$1" 2>/dev/null | tr -d ' ')"; [ -n "$st" ] && [ "${st#Z}" = "$st" ]; }   # 还在跑才算活着：僵尸是死了没人收
ckclean() { [ -z "$(find "$RH"/fac/check -name src -o -name src.tgz -o -name run.pid 2>/dev/null)" ] && [ -z "$(find "$CF/leases" -maxdepth 1 -type f ! -name '.lock' 2>/dev/null)" ]; }   # 远程目录清了、占用放了
printf 'b\n' > b; git add b; git commit -qm b
printf 'ra host ra\nrb host rb\n' > "$CF/places"

ckreset; bash "$F" check -- 'echo ok-remote; test -f b' > "$T/o" 2> "$T/e"; r=$?
has "$(cat "$T/o")" ok-remote && [ "$r" = 0 ] && ckclean && has "$(cat "$T/e")" '第 1 次：远程 ra'; ok "A1 成功：输出带回、退出 0，远程目录清掉，占用释放" $?
# 负向核对：命令自己失败照实算没过，不换机重跑
ckreset; bash "$F" check -- sh -c 'echo boom >&2; exit 7' > "$T/o" 2> "$T/e"; r=$?
[ "$r" = 7 ] && has "$(cat "$T/e")" boom && ckclean && ! has "$(cat "$T/e")" 换一台重跑; ok "A1 命令失败：退出码照原样（7），不算断线、不换机" $?
# A3 命令自己退 255：远程写了 run.rc 就以它为准，不换机器，退出码原样带回
ckreset; bash "$F" check -- 'exit 255' > "$T/o" 2> "$T/e"; r=$?
[ "$r" = 255 ] && ! has "$(cat "$T/e")" 换一台重跑 && has "$(cat "$T/e")" '第 1 次：远程 ra' && ! grep -q '^rb.*run=1' "$SSHLOG" && ckclean; ok "A3 命令自己退 255：写 run.rc 就不算断线、不换机器，退 255（${r}）" $?
# 负向核对：ra 排在前面（rb 余量小），跑到一半断线 → 换 rb 重跑；ra 上起了的那个进程被停掉、目录清掉
ckreset; export FAKE_SSH_LOAD_rb=3 FAKE_SSH_DROP=ra   # 打工机留 10% 核保留阈值（1.2 核）：3 空 − 0.4 保留 ≥ 2，仍能接默认 2 核的检查
bash "$F" check -- sh -c 'echo run-on-$FAKE_HOST; if [ "$FAKE_HOST" = ra ]; then echo $$ > "$HOME/ra-job.pid"; sleep 60; fi' > "$T/o" 2> "$T/e"; r=$?; unset FAKE_SSH_LOAD_rb FAKE_SSH_DROP
a=$?; [ "$r" = 0 ] && has "$(cat "$T/o")" run-on-rb && ! has "$(cat "$T/o")" run-on-ra && has "$(cat "$T/e")" 换一台重跑 && ckclean; b=$?
rp="$(cat "$RH/ra/ra-job.pid" 2>/dev/null)"; [ -n "$rp" ] && ! alive "$rp" && ! kill -0 "$(cat "$RH/ra/fac/check/"*/run.pid 2>/dev/null)" 2>/dev/null; c=$?
ok "A1 断线换机：换一台重跑完，断掉那台的进程停了、目录清了（$r$a$b${c}）" $((a + b + c))
# 负向核对：都连不上 → 固定退出 78，说清是哪台、为什么；不退回本机跑
ckreset; export FAKE_SSH_DOWN="ra rb"
bash "$F" check -- 'echo should-not-run' > "$T/o" 2> "$T/e"; r=$?; unset FAKE_SSH_DOWN
[ -n "${CK_DEBUG:-}" ] && cat "$T/e" >&2
[ "$r" = 78 ] && [ ! -s "$T/o" ] && has "$(cat "$T/e")" '没有一台机器能跑这个检查' && has "$(cat "$T/e")" 连不上 && ! has "$(cat "$T/e")" '决定：排队' && ckclean; ok "A1 都连不上：退 78、说清哪台连不上，没有矛盾的“决定：排队”，没在本机跑" $?
# A2 跟踪的、改了的、中文带空格的新文件到；被忽略的、.env、内容里有真密钥的不到
ckreset; echo changed > a; printf '新 内容\n' > "新 文件.txt"; printf 'SECRET=1\n' > .env; printf 'x\n' > ignored.log; printf '*.log\n' >> .gitignore; git add -f ignored.log
mkdir keys; printf 'token=github_pat_abcdefghijklmnopqrstuvwx\n' > cfg.txt; printf 'KEY=sk-abcdefghijklmnopqrstuvwx\n' > keys/id_ed25519
bash "$F" check -- sh -c 'ls -1A > "$HOME/../list.txt"; cat a >> "$HOME/../list.txt"' > "$T/o" 2> "$T/e"; r=$?
[ -n "${CK_DEBUG:-}" ] && { cat "$T/e" >&2; cat "$RH/list.txt" >&2 2>&1; }
L="$(cat "$RH/list.txt" 2>/dev/null)"; a=$?
has "$L" changed && has "$L" '新 文件.txt' && has "$L" b && ! has "$L" .env && ! has "$L" ignored.log && ! has "$L" cfg.txt && ! has "$L" id_ed25519; b=$?
has "$(cat "$T/e")" '带密钥的文件' && has "$(cat "$T/e")" '被 Git 忽略的' && [ "$r" = 0 ]; c=$?
ok "A2 该传的到了（未提交改动、中文带空格的文件名），.env、被忽略的、带密钥的没到，打了说明（${r}${a}${b}${c}）" $((a + b + c))
# --committed 只传已提交的：上面那些没提交的一样都不去
ckreset; bash "$F" check --committed -- 'ls -1A > "$HOME/../list2.txt"' >/dev/null 2>&1; r=$?
L="$(cat "$RH/list2.txt" 2>/dev/null)"; [ "$r" = 0 ] && has "$L" b && ! has "$L" changed && ! has "$L" '新 文件.txt' && ! has "$L" cfg.txt; ok "A2 --committed 读 HEAD：未提交的改动不传" $?
git rm -q --cached ignored.log; git checkout -q -- a .gitignore; rm -f "新 文件.txt" .env ignored.log cfg.txt; rm -rf keys
# 已经提交的不按密钥筛（credentials.ts、测试里的假密钥），改动里新写进去的真密钥照拦。负向核对：blocked 换回 secret，前两个红
ckreset; printf '{"name":"x"}\n' > package.json; echo 'export const a=1' > credentials.ts; printf 'K=sk-abcdefghijklmnopqrstuvwx\n' > fake.txt; echo ok > later.txt; git add -A; git commit -qm 有假密钥
echo '// 改一行' >> fake.txt; printf 'K=sk-zyxwvutsrqponmlkjihgfedcba\n' >> later.txt
bash "$F" check -- 'ls -1A > "$HOME/../list3.txt"' > "$T/o" 2> "$T/e"; r=$?; L="$(cat "$RH/list3.txt" 2>/dev/null)"
[ "$r" = 0 ] && has "$L" credentials.ts && has "$L" fake.txt && ! has "$L" later.txt && has "$(cat "$T/e")" later.txt; x=$?; [ $x = 0 ] || { cat "$T/e"; echo "$L"; }
ok "A2 已提交的照传（credentials.ts、假密钥），新写进去的真密钥不传；有 package.json 的项目也找得到机器" $x
git checkout -q -- fake.txt later.txt; git rm -q package.json credentials.ts fake.txt later.txt; git commit -qm 收
# A3 没授权：插件场所要 policy 里 code-to-boxp=yes，没记录就是不许 → 不传，说清差哪条
ckreset; mkdir -p "$CF/ext/places/boxp"; printf 'repo=code-to-boxp\norder.build=1\n' > "$CF/ext/places/boxp/meta"; printf 'rp boxp rp\n' > "$CF/places"
bash "$F" check -- true > "$T/o" 2> "$T/e"; r=$?
[ "$r" = 78 ] && has "$(cat "$T/e")" '要 code-to-boxp=yes' && ! grep -q 'up=1' "$SSHLOG" && ckclean; ok "A3 没授权的场所不传，说清差哪条（code-to-boxp=yes）" $?
rm -rf "$CF/ext/places/boxp"
# A4 中途 Ctrl-C：远程进程和它的子进程停掉，占用释放，退出 130
ckreset; printf 'ra host ra\n' > "$CF/places"
bash "$F" check -- sh -c 'echo $$ > "$HOME/job.pid"; sleep 60 & echo $! > "$HOME/kid.pid"; wait' > "$T/o" 2> "$T/e" & ckpid=$!
for i in $(seq 1 100); do [ -s "$RH/ra/job.pid" ] && [ -s "$RH/ra/kid.pid" ] && break; sleep 0.1; done
kill -INT "$ckpid"; wait "$ckpid"; r=$?
jp="$(cat "$RH/ra/job.pid" 2>/dev/null)"; kp="$(cat "$RH/ra/kid.pid" 2>/dev/null)"; [ -n "$jp" ] && ! alive "$jp" && [ -n "$kp" ] && ! alive "$kp"; a=$?; [ "$r" = 130 ] && ckclean; b=$?
ok "A4 Ctrl-C：退 130，远程进程和子进程停了，占用释放（${r}${a}${b}）" $((a + b))
# A5 没登记远程 → 本机跑，不烦；--local 有远程也在本机跑，不连远程
ckreset; rm -f "$CF/places"; bash "$F" check -- 'pwd' > "$T/o" 2> "$T/e"; r=$?
[ "$r" = 0 ] && [ "$(cat "$T/o")" = "$PWD" ] && has "$(cat "$T/e")" 没登记远程打工机 && [ ! -s "$SSHLOG" ]; ok "A5 没登记远程：在本机跑" $?
printf 'ra host ra\n' > "$CF/places"; ckreset; bash "$F" check --local -- 'pwd' > "$T/o" 2> "$T/e"; r=$?
[ "$r" = 0 ] && [ "$(cat "$T/o")" = "$PWD" ] && [ ! -s "$SSHLOG" ] && has "$(cat "$T/e")" 降优先级; ok "A5 --local：有远程也在本机跑，限一件、降优先级" $?
# 负向核对：有远程但全满 → 排队等，写明在等什么；等到头退 78，不退回本机
ckreset; printf 'ra host ra\n' > "$CF/places"; export FAKE_SSH_LOAD_ra=0.5
FAC_QUEUE_MAX=2 FAC_QUEUE_POLL=1 bash "$F" check -- 'echo should-not-run' > "$T/o" 2> "$T/e"; r=$?; unset FAKE_SSH_LOAD_ra
[ "$r" = 78 ] && [ ! -s "$T/o" ] && has "$(cat "$T/e")" '排队：第 1 位' && has "$(cat "$T/e")" '在等空位：远程 ra' && has "$(cat "$T/e")" 空出核不够 && has "$(cat "$T/e")" '排队超过'; ok "A5 有远程但全满：排队等、写明在等什么，等到头退 78" $?
# A6 FAC_CHECK 写“远程：<命令>”：fac land 合并前的检查走 fac check；老写法照旧在本机的全新检出里跑
ckreset; printf 'ra host ra\n' > "$CF/places"
cat > .factory/land <<'E'
#!/usr/bin/env bash
git -C "$1" push -q origin "HEAD:main"
E
chmod +x .factory/land
landsetup() { printf 'FAC_CHECK=%s\n' "$1" > .factory/config; commit_factory   # landsetup <FAC_CHECK> <活名>
  rm -rf "_tmp/wt-$2"; bash "$F" wt "$2" >/dev/null 2>&1; echo "$2" > "_tmp/wt-${2}/${2}"; git -C "_tmp/wt-$2" add -A; git -C "_tmp/wt-$2" commit -qm "$2"
  bash "$F" receipt "wt-$2" --user 看过了 >/dev/null 2>&1; date +%s > _tmp/factory/last-sweep; : > "$SSHLOG"; }
landsetup '远程：test -f b' c1; bash "$F" land _tmp/wt-c1 标题 "$T/body" > "$T/o" 2>&1; a=$?; grep -q 'up=1' "$SSHLOG"; b=$?
landsetup 'test -f b' c2; bash "$F" land _tmp/wt-c2 标题 "$T/body" > "$T/o" 2>&1; c=$?; ! grep -q 'up=1' "$SSHLOG"; d=$?
[ "$a" = 0 ] && [ "$b" = 0 ] && [ "$c" = 0 ] && [ "$d" = 0 ]; ok "A6 “远程：…”走远程、老写法照旧，都合进去了（${a}${b}${c}${d}）" $?
landsetup '远程：test -f no-such-file' c3; bash "$F" land _tmp/wt-c3 标题 "$T/body" > "$T/o" 2>&1; a=$?; has "$(cat "$T/o")" 全新检出里没过; b=$?
[ "$a" != 0 ] && [ "$b" = 0 ]; ok "A6 远程那趟没过就不合（${a}${b}）" $?
rm -rf .factory/land _tmp/wt-c3; ckreset; printf 'ra host ra\nrb host rb\n' > "$CF/places"
# A5 依赖缓存：锁文件没变第二次用上缓存；锁文件变了就不用旧的
ckreset; printf 'ra host ra\n' > "$CF/places"
printf '{"lockfileVersion":1}\n' > package-lock.json; git add package-lock.json; git commit -qm cache-test
bash "$F" check -- sh -c 'if [ -f node_modules/marker ]; then echo reused; else printf first > node_modules/marker; echo built; fi' > "$T/o1" 2> "$T/e1"; r1=$?
bash "$F" check -- sh -c 'if [ -f node_modules/marker ]; then echo reused; else printf second > node_modules/marker; echo built-again; fi' > "$T/o2" 2> "$T/e2"; r2=$?
printf '{"lockfileVersion":2}\n' > package-lock.json; git add package-lock.json; git commit -qm cache-lock
bash "$F" check -- sh -c 'if [ -f node_modules/marker ]; then echo reused; else printf fresh > node_modules/marker; echo rebuilt; fi' > "$T/o3" 2> "$T/e3"; r3=$?
[ "$r1" = 0 ] && [ "$(cat "$T/o1")" = built ] && [ "$r2" = 0 ] && [ "$(cat "$T/o2")" = reused ] && [ "$r3" = 0 ] && [ "$(cat "$T/o3")" = rebuilt ] && ckclean; st=$?
ok "A5 依赖缓存：第二次用上缓存，锁文件变了重建（${r1}${r2}${r3} $(cat "$T/o1")/$(cat "$T/o2")/$(cat "$T/o3")）" "$st"
