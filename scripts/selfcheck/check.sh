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

# ── 远程硬化回归（纯本地假 ssh / 假 rsync / 假仓，不连真机器）：#43 脱敏与断连、#70 _ref、#79 旧副本、Docker 临时清理容错 ──
RR="$T/rrt"; RRH="$T/rrhome"; mkdir -p "$RR/bin" "$RR/badbin" "$RRH"
cat > "$RR/bin/ssh" <<'PYSSH'
#!/usr/bin/env python3
import os, sys, subprocess
args = sys.argv[1:]
if '-G' in args:
    print('controlpath none'); sys.exit(0)
if '-O' in args:
    sys.exit(0)
takes = {'-o','-p','-l','-i','-F','-S','-L','-R','-D','-J','-W','-b','-c','-m','-E','-e','-I','-Q','-w'}
i = 0; host = None
while i < len(args):
    a = args[i]
    if a in takes:
        i += 2; continue
    if a.startswith('-'):
        i += 1; continue
    host = a; i += 1; break
if not host:
    sys.stderr.write('fake ssh: 没有目标主机\n'); sys.exit(2)
cmd = args[i:]
root = os.environ.get('RR_HOME', '/nonexistent')
home = os.path.join(root, host)
os.makedirs(home, exist_ok=True)
log = os.environ.get('RR_SSH_LOG', '')
if log:
    with open(log, 'a', encoding='utf-8') as f:
        f.write('%s\t%s\n' % (host, (cmd[0][:80] if cmd else '')))
ff = os.path.join(home, '.sshfail')
if os.path.isfile(ff) and cmd:
    try:
        mode, cnt = open(ff, encoding='utf-8').read().split()
        mode, cnt = int(mode), int(cnt)
    except Exception:
        mode, cnt = 255, 0
    if cnt > 0:
        cnt -= 1
        if cnt > 0:
            open(ff, 'w', encoding='utf-8').write('%d %d\n' % (mode, cnt))
        else:
            os.remove(ff)
        sys.stderr.write('ssh: connect to host %s port 22: No route to host\n' % host)
        sys.exit(mode)
env = dict(os.environ); env['HOME'] = home; env['FAKE_HOST'] = host
try:
    import pwd
    host_home = pwd.getpwuid(os.getuid()).pw_dir.rstrip('/')
except Exception:
    host_home = ''
rr_home = os.environ.get('RR_HOME') or ''
rr_root = os.path.dirname(os.path.abspath(rr_home)) if rr_home else ''
def under(p, root):
    return bool(root) and root != '/' and (p == root or p.startswith(root.rstrip('/') + '/'))
hp = [os.path.join(home, '.local', 'bin')]
for d in os.environ.get('PATH', '').split(':'):
    if not d or d in hp:
        continue
    if host_home and under(d, host_home) and not under(d, rr_root):
        continue
    hp.append(d)
for d in ('/usr/local/bin', '/usr/bin', '/bin'):
    if d not in hp:
        hp.append(d)
env['PATH'] = ':'.join(hp)
if not cmd:
    sys.exit(0)
if len(cmd) == 1:
    r = subprocess.run(['bash', '-c', cmd[0]], cwd=home, env=env)
else:
    r = subprocess.run(cmd, cwd=home, env=env)
sys.exit(r.returncode)
PYSSH
cat > "$RR/bin/rsync" <<'PYRS'
#!/usr/bin/env python3
import fnmatch, os, sys, shutil
raw = sys.argv[1:]
args = []; excludes = []; delete = False; delete_excluded = False
i = 0
while i < len(raw):
    a = raw[i]
    if a == '--exclude' and i + 1 < len(raw):
        excludes.append(raw[i + 1]); i += 2; continue
    if a.startswith('--exclude='):
        excludes.append(a.split('=', 1)[1]); i += 1; continue
    if a == '--delete':
        delete = True; i += 1; continue
    if a == '--delete-excluded':
        delete = True; delete_excluded = True; i += 1; continue
    if a.startswith('-'):
        i += 1; continue
    args.append(a); i += 1
if len(args) < 2:
    sys.exit(1)
srcs, dest = args[:-1], args[-1]
root = os.environ.get('RR_HOME', '/nonexistent')
def mp(p):
    if ':' in p and not p.startswith('/'):
        h, r = p.split(':', 1)
        return os.path.join(root, h, r)
    return p
def xm(rel):
    for pat in excludes:
        p = pat.rstrip('/')
        if fnmatch.fnmatchcase(rel, p) or any(fnmatch.fnmatchcase(part, p) for part in rel.split('/')):
            return True
    return False
def cp_tree(src, dst, rel=''):
    os.makedirs(dst, exist_ok=True)
    for x in sorted(os.listdir(src)):
        r = x if not rel else rel + '/' + x
        if xm(r):
            continue
        a = os.path.join(src, x); b = os.path.join(dst, x)
        if os.path.islink(a):
            try: os.unlink(b)
            except OSError: pass
            os.symlink(os.readlink(a), b)
        elif os.path.isdir(a):
            cp_tree(a, b, r)
        else:
            shutil.copy2(a, b)
def rm_excluded(dst, rel=''):
    if not os.path.isdir(dst) or os.path.islink(dst):
        return
    for x in sorted(os.listdir(dst)):
        r = x if not rel else rel + '/' + x
        a = os.path.join(dst, x)
        if xm(r):
            if os.path.islink(a) or not os.path.isdir(a):
                os.unlink(a)
            else:
                shutil.rmtree(a)
        elif os.path.isdir(a) and not os.path.islink(a):
            rm_excluded(a, r)
dest = mp(dest)
for s in srcs:
    s = mp(s)
    if s.endswith('/'):
        os.makedirs(dest, exist_ok=True)
        cp_tree(s, dest)
        if delete_excluded:
            rm_excluded(dest)
    elif os.path.isdir(s):
        os.makedirs(dest, exist_ok=True)
        tgt = os.path.join(dest, os.path.basename(s.rstrip('/')))
        cp_tree(s, tgt, os.path.basename(s.rstrip('/')))
        if delete_excluded:
            rm_excluded(tgt, os.path.basename(s.rstrip('/')))
    else:
        if os.path.isdir(dest):
            dest = os.path.join(dest, os.path.basename(s))
        else:
            os.makedirs(os.path.dirname(dest), exist_ok=True)
        shutil.copy2(s, dest)
PYRS
cat > "$RR/badbin/rm" <<'EBADRM'
#!/usr/bin/env bash
m="${FAKE_RM_FAIL_MARKER:-}"
for a in "$@"; do case "$a" in -*) continue;; esac
  if [ -e "$a" ] && [ -d "$a" ] && find "$a" -name "$m" 2>/dev/null | grep -q .; then echo "rm: cannot remove: Permission denied" >&2; exit 1; fi
done
exec /bin/rm "$@"
EBADRM
cat > "$RR/badbin/chmod" <<'EBADCH'
#!/usr/bin/env bash
m="${FAKE_RM_FAIL_MARKER:-}"
for a in "$@"; do case "$a" in -*) continue;; esac
  if [ -e "$a" ] && [ -d "$a" ] && find "$a" -name "$m" 2>/dev/null | grep -q .; then exit 1; fi
done
exec /bin/chmod "$@"
EBADCH
chmod +x "$RR/bin/ssh" "$RR/bin/rsync" "$RR/badbin/rm" "$RR/badbin/chmod"

# 准备一个假项目、一个假工作树（在项目 _tmp 下）、假引擎脚本和不连网的假远程家
RRP="$RR/proj"; mkdir -p "$RRP"; git init -q -b main "$RRP"; git -C "$RRP" config user.name t; git -C "$RRP" config user.email t@e
echo init > "$RRP/a.txt"; git -C "$RRP" add a.txt; git -C "$RRP" commit -qm init
RRWT="$RRP/_tmp/wt-rr"; git -C "$RRP" worktree add -q -b rrw "$RRWT"
mkdir -p "$RRP/_tmp/factory/rrj"; printf '# 任务\n资源：cpu=0.5 mem=1。\n' > "$RRP/_tmp/factory/rrj/brief.md"
RROUT="$RRP/_tmp/factory/rrj/out-zcode"; mkdir -p "$RROUT"
printf '#!/bin/sh\nexit 0\n' > "$RR/eng"; chmod +x "$RR/eng"
RRJ=rrj; RRBRIEF="$RRP/_tmp/factory/rrj/brief.md"
rr() { local act="$1"; shift; env PATH="$RR/bin:$PATH" RR_HOME="$RRH" RR_SSH_LOG="$RR/ssh.log" FAC_HOST=rh FAC_JOB="$RRJ" FAC_ENGINE=zcode FAC_ROLE=审查 FAC_WORKTREE="$RRWT" FAC_BRIEF="$RRBRIEF" FAC_OUT="$RROUT" FAC_TMO=60 FAC_BASE=main FAC_PROJECT_ROOT="$RRP" FAC_PROJECT=rrproj FAC_ENGINE_SCRIPT="$RR/eng" "$@" bash "$H/scripts/drivers/remote.sh" "$act"; }
rr_env() { local act="$1"; shift; env PATH="$RR/bin:$PATH" RR_HOME="$RRH" RR_SSH_LOG="$RR/ssh.log" FAC_HOST=rh FAC_JOB="$RRJ" FAC_ENGINE=zcode FAC_ROLE=审查 FAC_WORKTREE="$RRWT" FAC_BRIEF="$RRBRIEF" FAC_OUT="$RROUT" FAC_TMO=60 FAC_BASE=main FAC_PROJECT_ROOT="$RRP" FAC_PROJECT=rrproj FAC_ENGINE_SCRIPT="$RR/eng" "$@" bash "$H/scripts/drivers/remote.sh" "$act"; }

# 1) #43 sanitize.py：.factory/no-ship 单提交剔除 + 密钥扫描退出 2、只报文件行号不回显原文
MAT="$T/sanmat"; mkdir -p "$MAT/.factory" "$MAT/sub"; git init -q "$MAT"; git -C "$MAT" config user.name t; git -C "$MAT" config user.email t@e
echo keep > "$MAT/keep.txt"; echo secret > "$MAT/.env"; echo log > "$MAT/debug.log"; echo nested > "$MAT/sub/nested.log"
printf '.env\n*.log\nsub/\n' > "$MAT/.factory/no-ship"
git -C "$MAT" add -A; git -C "$MAT" commit -qm one
snap="$(python3 "$H/scripts/sanitize.py" snapshot --root "$MAT" --rev HEAD 2> "$T/sanerr")"; sr=$?
git -C "$MAT" cat-file -p "$snap" > "$T/sanp" 2>/dev/null; ! grep -q '^parent ' "$T/sanp"; p1=$?
names="$(git -C "$MAT" ls-tree -r --name-only "$snap" 2>/dev/null)"
has "$names" keep.txt && ! has "$names" .env && ! has "$names" debug.log && ! has "$names" sub/nested.log && [ "$(git -C "$MAT" rev-list --count "$snap" 2>/dev/null)" = 1 ]; p2=$?
BAD="$T/sanbad"; mkdir -p "$BAD"; printf 'first\nAPI_KEY=sk-checksecretabcdefghijklmnop\nhttps://user:supersecretpass@example.com/x\n-----BEGIN OPENSSH PRIVATE KEY-----\n' > "$BAD/leak.txt"
python3 "$H/scripts/sanitize.py" scan --root "$BAD" > "$T/sano" 2> "$T/sane"; sc=$?
grep -q 'leak.txt:2' "$T/sane" && grep -q 'leak.txt:3' "$T/sane" && grep -q 'leak.txt:4' "$T/sane" && [ "$sc" = 2 ]; p3=$?
! grep -q 'sk-checksecret' "$T/sane" && ! grep -q 'supersecretpass' "$T/sane" && ! grep -q 'BEGIN OPENSSH' "$T/sane"; p4=$?
python3 "$H/scripts/sanitize.py" scan --root "$MAT" >/dev/null 2>&1; cleanrc=$?
python3 "$H/scripts/sanitize.py" --help > "$T/sanhelp" 2>&1; helprc=$?
grep -Fq 'check-manifest --rev <提交> [--root <项目根>]' "$T/sanhelp"; p5=$?
[ "$sr" = 0 ] && [ "$p1" = 0 ] && [ "$p2" = 0 ] && [ "$p3" = 0 ] && [ "$p4" = 0 ] && [ "$cleanrc" = 0 ] && [ "$helprc" = 0 ] && [ "$p5" = 0 ]; r=$?
ok "脱敏模块：#43 sanitize.py --help 退出 0 且 usage 明写 check-manifest --rev <提交> [--root <项目根>]；.factory/no-ship 剔除 .env/*.log/sub/ 后造无父单提交；扫描命中私钥/API key/口令 URL 退 2 且指明文件行号、不回显密钥原文；干净目录退 0" $r

# 1b) #43 relay.sh 接入：默认扫描命中密钥拦下不出门（退出 2、不回显原文）；有 .factory/no-ship 时只推剔除后的孤儿单提交快照，不是原提交历史
. "$H/scripts/selfcheck/relayfix.sh"
REL="$T/relproj"; mkdir -p "$REL"; git init -q -b main "$REL"; git -C "$REL" config user.name t; git -C "$REL" config user.email t@e
echo hist > "$REL/history.txt"; git -C "$REL" add history.txt; git -C "$REL" commit -qm hist
printf 'API_KEY=sk-relchecksecretabcdefghijklmnop\n' > "$REL/leak.txt"; git -C "$REL" add leak.txt; git -C "$REL" commit -qm leak
git -C "$REL" remote add origin https://git.example.com/team/relproj.git
RELST="$(python3 -c 'import time; print(time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(time.time()-60)))')"
printf 'relay-github=yes # ack=%s\n' "$RELST" > "$CF/policy"; printf '%s\t同意开中转\n' "$RELST" > "$CF/policy.ack"
FAC_PROJECT_ROOT="$REL" FAC_PROJECT=relproj REnv bash "$RLY" push HEAD feat/leak > "$T/relout" 2>&1; rr1=$?
[ "$rr1" = 2 ] && has "$(cat "$T/relout")" 'leak.txt:1' && has "$(cat "$T/relout")" '没往外推' && ! has "$(cat "$T/relout")" 'sk-relchecksecret' && [ -z "$(git -C "$RLB" for-each-ref --format='%(refname)')" ]; q1=$?
mkdir -p "$REL/.factory"; printf 'leak.txt\n' > "$REL/.factory/no-ship"
FAC_PROJECT_ROOT="$REL" FAC_PROJECT=relproj REnv bash "$RLY" push HEAD feat/leak > "$T/relout2" 2>&1; rr2=$?
rline="$(cat "$T/relout2")"; rref="${rline%% *}"; rsha="${rline#* }"
git -C "$RLB" cat-file -p "$rsha" > "$T/relp" 2>/dev/null; ! grep -q '^parent ' "$T/relp"; e1=$?
rnames="$(git -C "$RLB" ls-tree -r --name-only "$rsha" 2>/dev/null)"
has "$rnames" history.txt && ! has "$rnames" leak.txt && [ "$(git -C "$RLB" rev-list --count "$rsha" 2>/dev/null)" = 1 ] && [ "$rsha" != "$(git -C "$REL" rev-parse HEAD)" ] && [ "$(git -C "$RLB" rev-parse "$rref" 2>/dev/null)" = "$rsha" ]; e2=$?
case "$rref" in refs/heads/*/feat/leak) e3=0;; *) e3=1;; esac
[ "$rr2" = 0 ] && [ "$e1" = 0 ] && [ "$e2" = 0 ] && [ "$e3" = 0 ] && [ "$q1" = 0 ]; r=$?
[ "$r" = 0 ] || { echo "--relay rr1=$rr1 q1=$q1 rr2=$rr2 e1=$e1 e2=$e2 e3=$e3 refs=[$(git -C "$RLB" for-each-ref --format='%(refname)')] rline=[$rline]--"; cat "$T/relout" "$T/relout2" 2>/dev/null | tail -12; }
ok "中转接入：#43 relay.sh 命中密钥直接退出 2 拦下、不打原文、中转仓没进分支；有 .factory/no-ship 时推的是剔除清单后的孤儿单提交（无父、历史文件保留、密钥文件不在、提交号变快照号）" $r

# 2) #43 remote.sh prepare：SSH 255/124 短退避重试一次，仍失败报连接失败不误报缺工人命令；确实缺命令仍报缺命令
mkdir -p "$RRH/rh/fac/kit/zcode" "$RRH/rh/.local/bin"; cp "$H/scripts/engines/fac-path.sh" "$RRH/rh/fac/kit/zcode/"
printf '#!/bin/sh\nexit 0\n' > "$RRH/rh/.local/bin/zcode"; chmod +x "$RRH/rh/.local/bin/zcode"
: > "$RR/ssh.log"
rm -f "$RRH/rh/.local/bin/zcode" "$RRH/rh/.sshfail"
RRJ=rrj rr_env prepare FAC_SSH_RETRY_SLEEP=0 > "$T/prep0" 2>&1; c0=$?
[ "$c0" = 1 ] && has "$(cat "$T/prep0")" '远程缺工人命令：zcode' && ! has "$(cat "$T/prep0")" '远程连接失败'; a=$?
printf '#!/bin/sh\nexit 0\n' > "$RRH/rh/.local/bin/zcode"; chmod +x "$RRH/rh/.local/bin/zcode"
printf '255 1\n' > "$RRH/rh/.sshfail"; : > "$RR/ssh.log"
RRJ=rrj rr_env prepare FAC_SSH_RETRY_SLEEP=0 > "$T/prep1" 2>&1; c1=$?
[ "$c1" = 0 ] && has "$(cat "$T/prep1")" '重试成功' && [ "$(grep -c '短退避' "$T/prep1")" = 1 ] && ! has "$(cat "$T/prep1")" '仍连不上'; b=$?
printf '255 5\n' > "$RRH/rh/.sshfail"; : > "$RR/ssh.log"
RRJ=rrj rr_env prepare FAC_SSH_RETRY_SLEEP=0 > "$T/prep2" 2>&1; c2=$?
[ "$c2" = 1 ] && has "$(cat "$T/prep2")" '远程连接失败（退出 255）' && ! has "$(cat "$T/prep2")" '缺工人命令' && [ "$(grep -c '远程连接失败（退出 255）' "$T/prep2")" = 2 ]; c=$?
printf '124 5\n' > "$RRH/rh/.sshfail"; : > "$RR/ssh.log"
RRJ=rrj rr_env prepare FAC_SSH_RETRY_SLEEP=0 > "$T/prep3" 2>&1; c3=$?
[ "$c3" = 1 ] && has "$(cat "$T/prep3")" '远程连接失败（退出 124）' && ! has "$(cat "$T/prep3")" '缺工人命令' && [ "$(grep -c '远程连接失败（退出 124）' "$T/prep3")" = 2 ]; d=$?
rm -f "$RRH/rh/.sshfail"
[ "$a" = 0 ] && [ "$b" = 0 ] && [ "$c" = 0 ] && [ "$d" = 0 ]; r=$?
[ "$r" = 0 ] || { echo "--prep a=$a($c0) b=$b($c1) c=$c($c2) d=$d($c3)--"; cat "$T/prep0" "$T/prep1" "$T/prep2" "$T/prep3" 2>/dev/null | tail -20; }
ok "prepare 断连语义：真缺命令退 1 报“远程缺工人命令”；255 第一次失败重试成功；255/124 两次都失败报“远程连接失败（退出 255/124）”，不误报缺工人命令" $r

# 3) #70 _ref：安全（非软链接、项目根内、不含密钥）时 rsync 到远程并写 git info/exclude、只读；软链接/密钥拦下不传
mkdir -p "$RRWT/_ref"; echo 参考材料 > "$RRWT/_ref/note.txt"
git -C "$RRWT" rev-parse --git-path info/exclude > "$T/exf"; EXD="$(dirname "$(cat "$T/exf")")"; mkdir -p "$EXD"; printf '_ref/\n' >> "$EXD/exclude"
RRJ=rrj rr_env push > "$T/refpush" 2>&1; a1=$?
[ "$a1" = 0 ] && [ -f "$RRH/rh/fac/out/rrj/ref/note.txt" ]; a=$?
RRB="$RRH/rh/fac/rrproj.git"
rm -rf "$RRH/rh/fac/work/rrj"; git clone -q "$RRB" "$RRH/rh/fac/work/rrj" 2>/dev/null; git -C "$RRH/rh/fac/work/rrj" checkout -q rrw 2>/dev/null || :
RRJ=rrj rr_env push > "$T/refpush2" 2>&1; a2=$?
RF="$RRH/rh/fac/work/rrj/_ref/note.txt"
[ "$a2" = 0 ] && [ "$(cat "$RF" 2>/dev/null)" = 参考材料 ] && [ ! -w "$RF" ] && grep -qxF '_ref/' "$RRH/rh/fac/work/rrj/.git/info/exclude" && [ -z "$(git -C "$RRH/rh/fac/work/rrj" status --short)" ]; b=$?
# 软链接 / 含密钥：拦下不传
mkdir -p "$T/outside"; echo OUTSIDE > "$T/outside/outside.txt"; rm -rf "$RRWT/_ref"; ln -s "$T/outside" "$RRWT/_ref"
RRJ=rrj rr_env push > "$T/refsym" 2>&1; c1=$?
[ "$c1" != 0 ] && has "$(cat "$T/refsym")" '_ref' && has "$(cat "$T/refsym")" '软链接' && [ ! -e "$RRH/rh/fac/work/rrj/_ref/outside.txt" ]; c=$?
rm -f "$RRWT/_ref"; mkdir -p "$RRWT/_ref"; printf 'API_KEY=sk-refsecretabcdefghijklmnop\n' > "$RRWT/_ref/leak.txt"
RRJ=rrj rr_env push > "$T/refsec" 2>&1; d1=$?
[ "$d1" != 0 ] && has "$(cat "$T/refsec")" '_ref' && has "$(cat "$T/refsec")" '密钥' && [ ! -e "$RRH/rh/fac/out/rrj/ref/leak.txt" ]; d=$?
[ "$a" = 0 ] && [ "$b" = 0 ] && [ "$c" = 0 ] && [ "$d" = 0 ]; r=$?
ok "#70 _ref 只读参考目录：安全时 push 用 rsync 带到远程（结果目录和已有工作树），工作树 _ref 只读、写进 .git/info/exclude、git status 干净；软链接和含密钥的 _ref 被拦下不传" $r

# 4) #79 旧副本：远程头已在本机可达引用且远程干净无工人 -> 自动记日志并重置继续推；本机没有的新提交/脏改动/在跑工人仍严格拦下
OB="$RR/oldproj"; mkdir -p "$OB"; git init -q -b main "$OB"; git -C "$OB" config user.name t; git -C "$OB" config user.email t@e
echo base > "$OB/base.txt"; git -C "$OB" add base.txt; git -C "$OB" commit -qm base
OWT="$OB/_tmp/wt-old"; git -C "$OB" worktree add -q -b oldw "$OWT"
echo old > "$OWT/old.txt"; git -C "$OWT" add old.txt; git -C "$OWT" commit -qm old; OLD="$(git -C "$OWT" rev-parse HEAD)"
OBARE="$RRH/rh/fac/oldproj.git"; git init -q --bare "$OBARE"; git --git-dir="$OBARE" symbolic-ref HEAD refs/heads/main
git -C "$OB" push -q "$OBARE" main:refs/heads/main; git -C "$OWT" push -q "$OBARE" HEAD:refs/heads/oldw
mkdir -p "$OB/_tmp/factory/oldj" "$OB/_tmp/factory/oldj2" "$OB/_tmp/factory/oldj3" "$OB/_tmp/factory/oldj4"
printf '# 任务\n资源：cpu=0.5 mem=1。\n' > "$OB/_tmp/factory/oldj/brief.md"
printf '# 任务\n资源：cpu=0.5 mem=1。\n' > "$OB/_tmp/factory/oldj2/brief.md"
printf '# 任务\n资源：cpu=0.5 mem=1。\n' > "$OB/_tmp/factory/oldj3/brief.md"
printf '# 任务\n资源：cpu=0.5 mem=1。\n' > "$OB/_tmp/factory/oldj4/brief.md"
mkdir -p "$OB/_tmp/factory/oldj/out-zcode" "$OB/_tmp/factory/oldj2/out-zcode" "$OB/_tmp/factory/oldj3/out-zcode" "$OB/_tmp/factory/oldj4/out-zcode"
OWT_ENV() { local act="$1" job="$2"; shift 2; env PATH="$RR/bin:$PATH" RR_HOME="$RRH" RR_SSH_LOG="$RR/ssh.log" FAC_HOST=rh FAC_JOB="$job" FAC_ENGINE=zcode FAC_ROLE=审查 FAC_WORKTREE="$OWT" FAC_BRIEF="$OB/_tmp/factory/$job/brief.md" FAC_OUT="$OB/_tmp/factory/$job/out-zcode" FAC_TMO=60 FAC_BASE=main FAC_PROJECT_ROOT="$OB" FAC_PROJECT=oldproj FAC_ENGINE_SCRIPT="$RR/eng" "$@" bash "$H/scripts/drivers/remote.sh" "$act"; }
# 4a 自动重置：本机变基后旧头 OLD 留在 refs/backup/oldw，远程工作目录干净、无工人
git -C "$OWT" reset -q --hard main; echo new > "$OWT/new.txt"; git -C "$OWT" add new.txt; git -C "$OWT" commit -qm new; NEW="$(git -C "$OWT" rev-parse HEAD)"
git -C "$OWT" update-ref refs/backup/oldw "$OLD"
rm -rf "$RRH/rh/fac/work/oldj"; git clone -q "$OBARE" "$RRH/rh/fac/work/oldj"; git -C "$RRH/rh/fac/work/oldj" checkout -q oldw
OWT_ENV push oldj > "$T/old1" 2>&1; o1=$?
[ "$o1" = 0 ] && has "$(cat "$T/old1")" '旧副本已安全重置' && has "$(cat "$T/old1")" 'refs/backup/oldw' && grep -q '旧副本已安全重置' "$OB/_tmp/factory/oldj/out-zcode/old-copy.log" && [ "$(git --git-dir="$OBARE" rev-parse refs/heads/oldw)" = "$NEW" ] && [ ! -d "$RRH/rh/fac/work/oldj" ]; a=$?
# 4b 非祖先：远程唯一新提交 D 不在本机可达引用，仍拦下并列出新提交；inspect-old 也报不能清
git -C "$OWT" update-ref -d refs/backup/oldw; rm -rf "$RR/tmpcl"; git clone -q "$OBARE" "$RR/tmpcl"; git -C "$RR/tmpcl" checkout -q main; echo unique > "$RR/tmpcl/unique.txt"; git -C "$RR/tmpcl" add unique.txt; git -C "$RR/tmpcl" -c user.name=t -c user.email=t@e commit -qm remote-new; DN="$(git -C "$RR/tmpcl" rev-parse HEAD)"
git -C "$RR/tmpcl" push -q -f origin HEAD:refs/heads/oldw
rm -rf "$RRH/rh/fac/work/oldj2"; git clone -q "$OBARE" "$RRH/rh/fac/work/oldj2"; git -C "$RRH/rh/fac/work/oldj2" checkout -q oldw
OWT_ENV inspect-old oldj2 > "$T/oldoci" 2>&1; ci=$?
OWT_ENV push oldj2 > "$T/old2" 2>&1; o2=$?
[ "$ci" != 0 ] && has "$(cat "$T/oldoci")" '旧副本不能清' && has "$(cat "$T/oldoci")" '本机没有的新提交' && [ "$o2" != 0 ] && has "$(cat "$T/old2")" '重派保护' && has "$(cat "$T/old2")" "本机没有的新提交" && has "$(cat "$T/old2")" "$DN" && [ "$(git --git-dir="$OBARE" rev-parse refs/heads/oldw)" = "$DN" ] && [ -d "$RRH/rh/fac/work/oldj2" ]; b=$?
# 4c 脏改动：旧头在本机 refs/backup，远程工作目录有未跟踪文件 -> 不自动重置，仍拦
git -C "$OWT" update-ref refs/backup/oldw "$OLD"
git -C "$OWT" push -q -f "$OBARE" "$OLD:refs/heads/oldw"
rm -rf "$RRH/rh/fac/work/oldj3"; git clone -q "$OBARE" "$RRH/rh/fac/work/oldj3"; git -C "$RRH/rh/fac/work/oldj3" checkout -q -B oldw "$OLD"; echo dirty > "$RRH/rh/fac/work/oldj3/dirty.txt"
OWT_ENV push oldj3 > "$T/old3" 2>&1; o3=$?
[ "$o3" != 0 ] && ! has "$(cat "$T/old3")" '旧副本已安全重置' && has "$(cat "$T/old3")" '重派保护' && [ -d "$RRH/rh/fac/work/oldj3" ]; c=$?
# 4d 在跑工人：worker.pid 活着 -> 不重置，明确说还有工人在跑
rm -rf "$RRH/rh/fac/work/oldj4"; git clone -q "$OBARE" "$RRH/rh/fac/work/oldj4"; git -C "$RRH/rh/fac/work/oldj4" checkout -q -B oldw "$OLD"
git --git-dir="$OBARE" update-ref refs/heads/oldw "$OLD"; mkdir -p "$RRH/rh/fac/out/oldj4"; sleep 30 & op=$!; echo "$op" > "$RRH/rh/fac/out/oldj4/worker.pid"
OWT_ENV push oldj4 > "$T/old4" 2>&1; o4=$?; kill "$op" 2>/dev/null; wait "$op" 2>/dev/null
has "$(cat "$T/old4")" '还在跑'; d1=$?; has "$(cat "$T/old4")" '旧副本已安全重置'; d2=$?; [ "$(git --git-dir="$OBARE" rev-parse refs/heads/oldw)" = "$OLD" ]; d3=$?; [ -d "$RRH/rh/fac/work/oldj4" ]; d4=$?
[ "$o4" != 0 ] && [ "$d1" = 0 ] && [ "$d2" != 0 ] && [ "$d3" = 0 ] && [ "$d4" = 0 ]; d=$?
[ "$a" = 0 ] && [ "$b" = 0 ] && [ "$c" = 0 ] && [ "$d" = 0 ]; r=$?
[ "$r" = 0 ] || { echo "--old a=$a(rc=$o1) b=$b(ci=$ci rc=$o2) c=$c(rc=$o3) d=$d(rc=$o4 d1=$d1 d2=$d2 d3=$d3 d4=$d4) DN=$DN NEW=$NEW OLD=$OLD--"; for f in old1 oldoci old2 old3 old4; do echo "[$f]"; tail -6 "$T/$f" 2>/dev/null; done; echo "[refs]"; git --git-dir="$OBARE" for-each-ref; }
ok "#79 变基旧副本：远程旧头在 refs/backup 且远程干净无工人时自动记日志并安全重置继续推；不在本机可达引用的新提交仍拦下并一次列出新提交号；远程有脏改动或在跑工人时不重置" $r

# 4e 正反回归：远程提交严格领先本机 HEAD 且已在 refs/fac/<活名> -> 不算分叉旧副本，绝不自动重置删目录，
#     必须走“已先拉回”把提交快进并进本机 HEAD；本机变基分叉（双方互不为祖先）且旧提交在 refs/fac/<活名> 时仍触发 #79 安全重置
AX="$RR/axproj"; mkdir -p "$AX"; git init -q -b main "$AX"; git -C "$AX" config user.name t; git -C "$AX" config user.email t@e
echo base > "$AX/base.txt"; git -C "$AX" add base.txt; git -C "$AX" commit -qm base
AXWT="$AX/_tmp/wt-ax"; git -C "$AX" worktree add -q -b axw "$AXWT"
echo local > "$AXWT/local.txt"; git -C "$AXWT" add local.txt; git -C "$AXWT" commit -qm local; AXOLD="$(git -C "$AXWT" rev-parse HEAD)"
AXBARE="$RRH/rh/fac/axproj.git"; git init -q --bare "$AXBARE"; git --git-dir="$AXBARE" symbolic-ref HEAD refs/heads/main
git -C "$AX" push -q "$AXBARE" main:refs/heads/main; git -C "$AXWT" push -q "$AXBARE" HEAD:refs/heads/axw
for j in axj axj2; do mkdir -p "$AX/_tmp/factory/$j/out-zcode"; printf '# 任务\n资源：cpu=0.5 mem=1。\n' > "$AX/_tmp/factory/$j/brief.md"; done
AX_ENV() { local act="$1" job="$2"; shift 2; env PATH="$RR/bin:$PATH" RR_HOME="$RRH" RR_SSH_LOG="$RR/ssh.log" FAC_HOST=rh FAC_JOB="$job" FAC_ENGINE=zcode FAC_ROLE=审查 FAC_WORKTREE="$AXWT" FAC_BRIEF="$AX/_tmp/factory/$job/brief.md" FAC_OUT="$AX/_tmp/factory/$job/out-zcode" FAC_TMO=60 FAC_BASE=main FAC_PROJECT_ROOT="$AX" FAC_PROJECT=axproj FAC_ENGINE_SCRIPT="$RR/eng" "$@" bash "$H/scripts/drivers/remote.sh" "$act"; }
# 正：AXAHEAD 严格领先本机 HEAD，且已在 refs/fac/axj；远程工作目录干净、没有工人
rm -rf "$RR/axside"; git clone -q "$AXBARE" "$RR/axside"; git -C "$RR/axside" checkout -q axw; echo ahead > "$RR/axside/ahead.txt"; git -C "$RR/axside" add ahead.txt; git -C "$RR/axside" -c user.name=t -c user.email=t@e commit -qm ahead; AXAHEAD="$(git -C "$RR/axside" rev-parse HEAD)"
git -C "$RR/axside" push -q origin HEAD:refs/heads/axw
rm -rf "$RRH/rh/fac/work/axj"; git clone -q "$AXBARE" "$RRH/rh/fac/work/axj"; git -C "$RRH/rh/fac/work/axj" checkout -q axw
git -C "$AXWT" fetch -q "$AXBARE" "+refs/heads/axw:refs/fac/axj"
AX_ENV push axj > "$T/ax1" 2>&1; xa=$?
[ "$xa" = 0 ] && has "$(cat "$T/ax1")" '已先拉回' && ! has "$(cat "$T/ax1")" '旧副本已安全重置' && ! grep -q '旧副本已安全重置' "$AX/_tmp/factory/axj/out-zcode/old-copy.log" 2>/dev/null && [ "$(git -C "$AXWT" rev-parse HEAD)" = "$AXAHEAD" ] && [ "$(git -C "$AXWT" rev-parse refs/fac/axj)" = "$AXAHEAD" ] && [ -d "$RRH/rh/fac/work/axj" ] && [ "$(git --git-dir="$AXBARE" rev-parse refs/heads/axw)" = "$AXAHEAD" ]; xa_ok=$?
# 正：本机变基分叉（AXFORK 与 AXOLD 互不为祖先），旧提交 AXOLD 在 refs/fac/axj2 -> 仍触发 #79 安全重置删旧目录
git -C "$AXWT" reset -q --hard main; echo fork > "$AXWT/fork.txt"; git -C "$AXWT" add fork.txt; git -C "$AXWT" commit -qm fork; AXFORK="$(git -C "$AXWT" rev-parse HEAD)"
git -C "$AXWT" update-ref -d refs/fac/axj; git --git-dir="$AXBARE" update-ref refs/heads/axw "$AXOLD"
rm -rf "$RRH/rh/fac/work/axj2"; git clone -q "$AXBARE" "$RRH/rh/fac/work/axj2"; git -C "$RRH/rh/fac/work/axj2" checkout -q -B axw "$AXOLD"
git -C "$AXWT" update-ref refs/fac/axj2 "$AXOLD"
AX_ENV push axj2 > "$T/ax2" 2>&1; xb=$?
[ "$xb" = 0 ] && has "$(cat "$T/ax2")" '旧副本已安全重置' && has "$(cat "$T/ax2")" 'refs/fac/axj2' && ! has "$(cat "$T/ax2")" '已先拉回' && grep -q '旧副本已安全重置' "$AX/_tmp/factory/axj2/out-zcode/old-copy.log" && [ ! -d "$RRH/rh/fac/work/axj2" ] && [ "$(git -C "$AXWT" rev-parse HEAD)" = "$AXFORK" ] && [ "$(git --git-dir="$AXBARE" rev-parse refs/heads/axw)" = "$AXFORK" ]; xb_ok=$?
[ "$xa_ok$xb_ok" = 00 ]; r=$?
[ "$r" = 0 ] || { echo "--F2-ahead xa=$xa($xa_ok) xb=$xb($xb_ok) AXAHEAD=$AXAHEAD AXOLD=$AXOLD AXFORK=$AXFORK--"; for f in ax1 ax2; do echo "[$f]"; tail -8 "$T/$f" 2>/dev/null; done; git -C "$AXWT" log --oneline --all --decorate -8; }
ok "F2 领先提交在 refs/fac 中走已先拉回、不误删远程旧副本：远程严格领先本机 HEAD 时快进合并、保留工作目录且不记安全重置；本机变基分叉且旧提交在 refs/fac 时仍触发 #79 安全重置" $r

# 5) Docker 临时残留容错：_tmp 清不掉留清晰警告不算失败；非 _tmp 目录仍严格报错；chmod 兜底能删普通只读目录
mkdir -p "$RRH/rh/fac/work/dock1/_tmp" "$RRH/rh/fac/out/dock1/o"; echo rootjunk > "$RRH/rh/fac/work/dock1/_tmp/ROOTFILE"
env PATH="$RR/badbin:$RR/bin:$PATH" RR_HOME="$RRH" FAKE_RM_FAIL_MARKER=ROOTFILE FAC_HOST=rh FAC_JOB=dock1 FAC_ENGINE=zcode FAC_ROLE=审查 FAC_WORKTREE="$RRWT" FAC_BRIEF="$RRBRIEF" FAC_OUT="$RROUT" FAC_TMO=60 FAC_BASE=main FAC_PROJECT_ROOT="$RRP" FAC_PROJECT=rrproj FAC_ENGINE_SCRIPT="$RR/eng" bash "$H/scripts/drivers/remote.sh" destroy files > "$T/dk1" 2>&1; k1=$?
[ "$k1" = 0 ] && has "$(cat "$T/dk1")" '警告' && has "$(cat "$T/dk1")" '_tmp' && [ -f "$RRH/rh/fac/work/dock1/_tmp/ROOTFILE" ]; p1=$?
mkdir -p "$RRH/rh/fac/work/dock2/src" "$RRH/rh/fac/out/dock2/o"; echo rootjunk > "$RRH/rh/fac/work/dock2/src/ROOTFILE"
env PATH="$RR/badbin:$RR/bin:$PATH" RR_HOME="$RRH" FAKE_RM_FAIL_MARKER=ROOTFILE FAC_HOST=rh FAC_JOB=dock2 FAC_ENGINE=zcode FAC_ROLE=审查 FAC_WORKTREE="$RRWT" FAC_BRIEF="$RRBRIEF" FAC_OUT="$RROUT" FAC_TMO=60 FAC_BASE=main FAC_PROJECT_ROOT="$RRP" FAC_PROJECT=rrproj FAC_ENGINE_SCRIPT="$RR/eng" bash "$H/scripts/drivers/remote.sh" destroy files > "$T/dk2" 2>&1; k2=$?
[ "$k2" != 0 ] && has "$(cat "$T/dk2")" '远程目录没删' && [ -f "$RRH/rh/fac/work/dock2/src/ROOTFILE" ]; p2=$?
mkdir -p "$RRH/rh/fac/work/dock3/_tmp/ro" "$RRH/rh/fac/out/dock3/o"; echo x > "$RRH/rh/fac/work/dock3/_tmp/ro/f"; chmod 555 "$RRH/rh/fac/work/dock3/_tmp/ro"
env PATH="$RR/bin:$PATH" RR_HOME="$RRH" FAC_HOST=rh FAC_JOB=dock3 FAC_ENGINE=zcode FAC_ROLE=审查 FAC_WORKTREE="$RRWT" FAC_BRIEF="$RRBRIEF" FAC_OUT="$RROUT" FAC_TMO=60 FAC_BASE=main FAC_PROJECT_ROOT="$RRP" FAC_PROJECT=rrproj FAC_ENGINE_SCRIPT="$RR/eng" bash "$H/scripts/drivers/remote.sh" destroy files > "$T/dk3" 2>&1; k3=$?
[ "$k3" = 0 ] && [ ! -e "$RRH/rh/fac/work/dock3" ]; p3=$?
rm -rf "$RRH/rh/fac/work/dock1" "$RRH/rh/fac/work/dock2" "$RRH/rh/fac/out/dock1" "$RRH/rh/fac/out/dock2"
[ "$p1" = 0 ] && [ "$p2" = 0 ] && [ "$p3" = 0 ]; r=$?
ok "Docker root 属主临时文件容错：工作树 _tmp/ 清不掉只留清晰警告、destroy files 仍成功；非 _tmp/ 目录清不掉照旧报错；普通只读目录 chmod 兜底能清干净" $r

# 6) F4 #43 sanitize.py scan --rev 大仓防管道死锁：3000+ 文件分批读，秒级结束且照常检出后面的密钥文件（负向核对：改回一次写完全部 SHA 再读 stdout，这条超时/红）
BIGS="$T/sanbig"; mkdir -p "$BIGS"; git init -q "$BIGS"; git -C "$BIGS" config user.name t; git -C "$BIGS" config user.email t@e
python3 - "$BIGS" <<'PYBIG'
import os,sys
root=sys.argv[1]
for i in range(3200):
    d=os.path.join(root,"d%02d"%(i%40)); os.makedirs(d,exist_ok=True)
    with open(os.path.join(d,"f%04d.txt"%i),"w",encoding="utf-8") as f:
        f.write("line %d\nok\n"%i)
PYBIG
git -C "$BIGS" add -A; git -C "$BIGS" commit -qm big-clean
t0="$(date +%s)"; "$H/scripts/compat/timeout" 30 python3 "$H/scripts/sanitize.py" scan --root "$BIGS" --rev HEAD >/dev/null 2> "$T/bigerr0"; b0=$?; t1="$(date +%s)"
mkdir -p "$BIGS/zzz"; printf 'API_KEY=bigsecretvalue123456\n' > "$BIGS/zzz/leak.json"; git -C "$BIGS" add zzz/leak.json; git -C "$BIGS" commit -qm big-leak
"$H/scripts/compat/timeout" 30 python3 "$H/scripts/sanitize.py" scan --root "$BIGS" --rev HEAD >/dev/null 2> "$T/bigerr1"; b1=$?
[ "$b0" = 0 ] && [ "$b1" = 2 ] && grep -q 'zzz/leak.json:1' "$T/bigerr1" && ! grep -q 'bigsecretvalue123456' "$T/bigerr1" && [ $((t1 - t0)) -le 20 ]; r=$?
[ "$r" = 0 ] || { echo "--F4 b0=$b0($(date +%s)-$t0) b1=$b1--"; cat "$T/bigerr0" "$T/bigerr1" 2>/dev/null | tail -5; }
ok "F4 sanitize.py 大仓扫描：3200 文件 --rev 退出 0 且秒级结束（$((t1 - t0)) 秒），加密钥文件后退出 2 并报到文件行号不回显原文" $r

# 7) F5 #43 sanitize.py 密钥赋值认带引号的键：JSON/JS/YAML 的双引号、单引号键都拦，退出 2 只报文件行号、不回显原文（负向核对：正则不留键名两侧引号，JSON 三条漏放，红）
JQ="$T/sanjson"; mkdir -p "$JQ"
printf '{"api_key":"jsonsecretvalue1234"}\n' > "$JQ/conf.json"
printf '{\n  "password": "anothersecret9999"\n}\n' > "$JQ/conf2.json"
printf "'auth_token': 'singlequoteSecret88'\n" > "$JQ/conf.js"
printf 'token: yamlsecretvalue7777\n' > "$JQ/conf.yml"
printf '%s\n' '-----BEGIN OPENSSH PRIVATE KEY-----' 'MIIFakeKeyBody' '-----END OPENSSH PRIVATE KEY-----' > "$JQ/id_key"
python3 "$H/scripts/sanitize.py" scan --root "$JQ" > "$T/jsano" 2> "$T/jsane"; jrc=$?
[ "$jrc" = 2 ] && grep -q 'conf.json:1' "$T/jsane" && grep -q 'conf2.json:2' "$T/jsane" && grep -q 'conf.js:1' "$T/jsane" && grep -q 'conf.yml:1' "$T/jsane" && grep -q 'id_key:1' "$T/jsane"; a=$?
! grep -q 'jsonsecretvalue1234' "$T/jsane" && ! grep -q 'anothersecret9999' "$T/jsane" && ! grep -q 'singlequoteSecret88' "$T/jsane" && ! grep -q 'yamlsecretvalue7777' "$T/jsane" && ! grep -q 'MIIFakeKeyBody' "$T/jsane"; b=$?
[ "$a$b" = 00 ]; r=$?
[ "$r" = 0 ] || { echo "--F5 rc=$jrc a=$a b=$b--"; cat "$T/jsane"; }
ok "F5 sanitize.py 引号键：JSON 双引号 api_key/password、JS 单引号 auth_token、YAML 键都退 2 拦下并报文件行号，私钥头也拦，输出不回显任何密钥原文" $r

# 8) F3 #70 _ref 同步目标软链接防护：远程已有工作树的 _ref（或父目录、结果目录 ref）是软链接时拒绝同步，不跟随写入/删除外部目录；正常目标照常同步只读
RF3="$RR/ref3proj"; mkdir -p "$RF3"; git init -q -b main "$RF3"; git -C "$RF3" config user.name t; git -C "$RF3" config user.email t@e
echo base > "$RF3/base.txt"; git -C "$RF3" add base.txt; git -C "$RF3" commit -qm base
RFWT="$RF3/_tmp/wt-rf3"; git -C "$RF3" worktree add -q -b rf3w "$RFWT"
mkdir -p "$RF3/_tmp/factory/rf3j/out-zcode"; printf '# 任务\n资源：cpu=0.5 mem=1。\n' > "$RF3/_tmp/factory/rf3j/brief.md"
RF3B="$RRH/rh/fac/ref3proj.git"; git init -q --bare "$RF3B"; git --git-dir="$RF3B" symbolic-ref HEAD refs/heads/rf3w; git -C "$RFWT" push -q "$RF3B" HEAD:refs/heads/rf3w
mkdir -p "$RFWT/_ref"; echo safe-ref > "$RFWT/_ref/safe.txt"
RF3EX="$(git -C "$RFWT" rev-parse --git-path info/exclude)"; mkdir -p "$(dirname "$RF3EX")"; printf '_ref/\n' >> "$RF3EX"
RWROOT="$RRH/rh/fac/work/rf3j"; git clone -q "$RF3B" "$RWROOT" 2>/dev/null; git -C "$RWROOT" checkout -q rf3w
RF3_ENV() { local act="$1"; shift; env PATH="$RR/bin:$PATH" RR_HOME="$RRH" RR_SSH_LOG="$RR/ssh.log" FAC_HOST=rh FAC_JOB=rf3j FAC_ENGINE=zcode FAC_ROLE=审查 FAC_WORKTREE="$RFWT" FAC_BRIEF="$RF3/_tmp/factory/rf3j/brief.md" FAC_OUT="$RF3/_tmp/factory/rf3j/out-zcode" FAC_TMO=60 FAC_BASE=main FAC_PROJECT_ROOT="$RF3" FAC_PROJECT=ref3proj FAC_ENGINE_SCRIPT="$RR/eng" "$@" bash "$H/scripts/drivers/remote.sh" "$act"; }
chmod -R u+w "$RWROOT/_ref" 2>/dev/null || :; rm -rf "$RWROOT/_ref" "$RRH/rh/fac/out/rf3j/ref"
OUT3="$T/ref-outer"; mkdir -p "$OUT3" "$RRH/rh/fac/out/rf3j"; echo OUTKEEP > "$OUT3/keep.txt"; echo OUTVICTIM > "$OUT3/victim.txt"
ln -s "$OUT3" "$RWROOT/_ref"
RF3_ENV push > "$T/refsym2" 2>&1; c1=$?
[ "$c1" != 0 ] && has "$(cat "$T/refsym2")" '_ref' && has "$(cat "$T/refsym2")" '软链接' && [ "$(cat "$OUT3/keep.txt")" = OUTKEEP ] && [ -f "$OUT3/victim.txt" ] && [ ! -e "$OUT3/safe.txt" ] && [ -L "$RWROOT/_ref" ]; a=$?
mv "$RWROOT" "$RWROOT.bak"; ln -s "$OUT3" "$RWROOT"
RF3_ENV push > "$T/refsym3" 2>&1; c2=$?
[ "$c2" != 0 ] && has "$(cat "$T/refsym3")" '软链接' && has "$(cat "$T/refsym3")" '_ref' && [ "$(cat "$OUT3/keep.txt")" = OUTKEEP ] && [ -f "$OUT3/victim.txt" ] && [ ! -e "$OUT3/safe.txt" ] && [ ! -e "$OUT3/_ref" ]; b=$?
rm -f "$RWROOT"; mv "$RWROOT.bak" "$RWROOT"; rm -f "$RWROOT/_ref"
rm -rf "$RRH/rh/fac/out/rf3j/ref"; ln -s "$OUT3" "$RRH/rh/fac/out/rf3j/ref"
RF3_ENV push > "$T/refsym4" 2>&1; c3=$?
[ "$c3" != 0 ] && has "$(cat "$T/refsym4")" '软链接' && has "$(cat "$T/refsym4")" '_ref' && [ "$(cat "$OUT3/keep.txt")" = OUTKEEP ] && [ -f "$OUT3/victim.txt" ] && [ ! -e "$OUT3/safe.txt" ]; c=$?
rm -f "$RRH/rh/fac/out/rf3j/ref"
RF3_ENV push > "$T/refpos" 2>&1; c4=$?
[ "$c4" = 0 ] && [ "$(cat "$RWROOT/_ref/safe.txt" 2>/dev/null)" = safe-ref ] && [ "$(cat "$OUT3/keep.txt")" = OUTKEEP ] && [ ! -e "$OUT3/safe.txt" ] && [ -f "$OUT3/victim.txt" ]; d=$?
[ "$a$b$c$d" = 0000 ]; r=$?
[ "$r" = 0 ] || { echo "--F3 a=$a(rc$c1) b=$b(rc$c2) c=$c(rc$c3) d=$d(rc$c4)--"; for f in refsym2 refsym3 refsym4 refpos; do echo "[$f]"; tail -4 "$T/$f" 2>/dev/null; done; ls -la "$OUT3"; }
ok "F3 _ref 远程软链接防护：目标和父目录是软链接时拒绝同步（报软链接），结果目录 ref 是软链接也拒绝，不穿写不删外部文件；正常目标照常同步" $r

# 9) F1 #79 清旧副本前先 save_extra：自动重置和 inspect-old --clean 删工作目录前把旧副本里另开的分支/tag/stash 取回本机；取不回就拒绝清理、目录和分支都不动
OX="$RR/oxproj"; mkdir -p "$OX"; git init -q -b main "$OX"; git -C "$OX" config user.name t; git -C "$OX" config user.email t@e
echo base > "$OX/base.txt"; git -C "$OX" add base.txt; git -C "$OX" commit -qm base
OXWT="$OX/_tmp/wt-ox"; git -C "$OX" worktree add -q -b oxw "$OXWT"
echo old > "$OXWT/old.txt"; git -C "$OXWT" add old.txt; git -C "$OXWT" commit -qm old; OXOLD="$(git -C "$OXWT" rev-parse HEAD)"
OXBARE="$RRH/rh/fac/oxproj.git"; git init -q --bare "$OXBARE"; git --git-dir="$OXBARE" symbolic-ref HEAD refs/heads/main
git -C "$OX" push -q "$OXBARE" main:refs/heads/main; git -C "$OXWT" push -q "$OXBARE" HEAD:refs/heads/oxw
for j in ox1 ox2 ox3 ox4 ox5 ox6; do mkdir -p "$OX/_tmp/factory/$j/out-zcode"; printf '# 任务\n资源：cpu=0.5 mem=1。\n' > "$OX/_tmp/factory/$j/brief.md"; done
OX_ENV() { local act="$1" job="$2"; shift 2; env PATH="$RR/bin:$PATH" RR_HOME="$RRH" RR_SSH_LOG="$RR/ssh.log" FAC_HOST=rh FAC_JOB="$job" FAC_ENGINE=zcode FAC_ROLE=审查 FAC_WORKTREE="$OXWT" FAC_BRIEF="$OX/_tmp/factory/$job/brief.md" FAC_OUT="$OX/_tmp/factory/$job/out-zcode" FAC_TMO=60 FAC_BASE=main FAC_PROJECT_ROOT="$OX" FAC_PROJECT=oxproj FAC_ENGINE_SCRIPT="$RR/eng" "$@" bash "$H/scripts/drivers/remote.sh" "$act"; }
ox_remote() { local job="$1" extra="${2:-}"; rm -rf "$RRH/rh/fac/work/$job"; git clone -q "$OXBARE" "$RRH/rh/fac/work/$job" 2>/dev/null; git -C "$RRH/rh/fac/work/$job" checkout -q -B oxw "$OXOLD"; mkdir -p "$RRH/rh/fac/out/$job"
  if [ -n "$extra" ]; then git -C "$RRH/rh/fac/work/$job" checkout -q -B "$extra"; echo "$extra" > "$RRH/rh/fac/work/$job/$extra.txt"; git -C "$RRH/rh/fac/work/$job" add "$extra.txt"; git -C "$RRH/rh/fac/work/$job" -c user.name=t -c user.email=t@e commit -qm "$extra"; git -C "$RRH/rh/fac/work/$job" checkout -q oxw; fi; }
ox_extra_sha() { git -C "$RRH/rh/fac/work/$1" rev-parse "refs/heads/$2"; }
ox_stash() { echo change > "$RRH/rh/fac/work/$1/base.txt"; git -C "$RRH/rh/fac/work/$1" -c user.name=t -c user.email=t@e stash push -q -m st; }
ox_hook() { mkdir -p "$OXBARE/hooks"; printf '#!/bin/sh\nwhile read old new ref; do case "$ref" in refs/fac-extra/*) echo rejected >&2; exit 1;; esac; done\nexit 0\n' > "$OXBARE/hooks/pre-receive"; chmod +x "$OXBARE/hooks/pre-receive"; }
ox_nohook() { rm -f "$OXBARE/hooks/pre-receive"; }
# 本地前进成分叉状态：HEAD=OXNEW，旧头 OXOLD 留在 refs/backup/oxw
git -C "$OXWT" reset -q --hard main; echo new > "$OXWT/new.txt"; git -C "$OXWT" add new.txt; git -C "$OXWT" commit -qm new; OXNEW="$(git -C "$OXWT" rev-parse HEAD)"; git -C "$OXWT" update-ref refs/backup/oxw "$OXOLD"
# F1a 正：旧副本有旁支、tag、stash，自动重置前先取回本机 refs/fac/ox1-extra/，再删旧目录继续推
git --git-dir="$OXBARE" update-ref refs/heads/oxw "$OXOLD"; ox_remote ox1 side1; OX_SIDE="$(ox_extra_sha ox1 side1)"; git -C "$RRH/rh/fac/work/ox1" tag vtag1 "$OX_SIDE"; ox_stash ox1
OX_ENV push ox1 > "$T/ox1" 2>&1; x1=$?
[ "$x1" = 0 ] && has "$(cat "$T/ox1")" '旧副本已安全重置' && grep -q '旧副本已安全重置' "$OX/_tmp/factory/ox1/out-zcode/old-copy.log" && [ "$(git --git-dir="$OXBARE" rev-parse refs/heads/oxw)" = "$OXNEW" ] && [ ! -d "$RRH/rh/fac/work/ox1" ] && [ "$(git -C "$OXWT" rev-parse refs/fac/ox1-extra/side1 2>/dev/null)" = "$OX_SIDE" ] && [ "$(git -C "$OXWT" rev-parse refs/fac/ox1-extra/tags/vtag1 2>/dev/null)" = "$OX_SIDE" ] && git -C "$OXWT" for-each-ref --format='%(refname)' refs/fac/ox1-extra/ | grep -q 'stash-' && grep -q 'side1' "$OX/_tmp/factory/ox1/out-zcode/extra.txt" && [ -z "$(git --git-dir="$OXBARE" for-each-ref refs/fac-extra)" ]; a=$?
# F1b 反：额外分支推不回（钩子拒绝）时拒绝自动清理：旧工作目录、远程分支都不动，本机拿不到识别不吞
git --git-dir="$OXBARE" update-ref refs/heads/oxw "$OXOLD"; ox_remote ox2 side2; OX_SIDE2="$(ox_extra_sha ox2 side2)"; ox_hook
OX_ENV push ox2 > "$T/ox2" 2>&1; x2=$?; ox_nohook
[ "$x2" != 0 ] && has "$(cat "$T/ox2")" '重派保护' && has "$(cat "$T/ox2")" '没能推回' && [ "$(git --git-dir="$OXBARE" rev-parse refs/heads/oxw)" = "$OXOLD" ] && [ -d "$RRH/rh/fac/work/ox2" ] && [ "$(git -C "$RRH/rh/fac/work/ox2" rev-parse refs/heads/side2)" = "$OX_SIDE2" ] && ! git -C "$OXWT" rev-parse -q --verify refs/fac/ox2-extra/side2 >/dev/null 2>&1; b=$?
# F1c 正：inspect-old 不带清理只报可清；带 FAC_INSPECT_CLEAN=1 清前先取回额外分支再删工作目录和远程分支
git --git-dir="$OXBARE" update-ref refs/heads/oxw "$OXOLD"; ox_remote ox3 side3; OX_SIDE3="$(ox_extra_sha ox3 side3)"
OX_ENV inspect-old ox3 > "$T/ox3i" 2>&1; xi=$?
[ "$xi" = 0 ] && has "$(cat "$T/ox3i")" '旧副本可清' && [ -d "$RRH/rh/fac/work/ox3" ] && [ "$(git --git-dir="$OXBARE" rev-parse refs/heads/oxw)" = "$OXOLD" ] && ! git -C "$OXWT" rev-parse -q --verify refs/fac/ox3-extra/side3 >/dev/null 2>&1; c1=$?
OX_ENV inspect-old ox3 FAC_INSPECT_CLEAN=1 > "$T/ox3c" 2>&1; xc=$?
[ "$xc" = 0 ] && has "$(cat "$T/ox3c")" '已清掉远程旧副本' && [ ! -d "$RRH/rh/fac/work/ox3" ] && ! git --git-dir="$OXBARE" rev-parse -q --verify refs/heads/oxw >/dev/null 2>&1 && [ "$(git -C "$OXWT" rev-parse refs/fac/ox3-extra/side3 2>/dev/null)" = "$OX_SIDE3" ]; c2=$?
# F1d 反：inspect-old --clean 遇到取不回额外分支时拒绝清理，旧目录和远程分支都在
git --git-dir="$OXBARE" update-ref refs/heads/oxw "$OXOLD"; ox_remote ox4 side4; OX_SIDE4="$(ox_extra_sha ox4 side4)"; ox_hook
OX_ENV inspect-old ox4 FAC_INSPECT_CLEAN=1 > "$T/ox4c" 2>&1; xd=$?; ox_nohook
[ "$xd" != 0 ] && has "$(cat "$T/ox4c")" '旧副本不能清' && has "$(cat "$T/ox4c")" '没能推回' && [ -d "$RRH/rh/fac/work/ox4" ] && [ "$(git --git-dir="$OXBARE" rev-parse refs/heads/oxw)" = "$OXOLD" ] && [ "$(git -C "$RRH/rh/fac/work/ox4" rev-parse refs/heads/side4)" = "$OX_SIDE4" ]; c3=$?
[ "$a$b" = 00 ] && [ "$c1$c2$c3" = 000 ]; r=$?
[ "$r" = 0 ] || { echo "--F1 a=$a($x1) b=$b($x2) c1=$c1 xi=$xi c2=$c2 xc=$xc c3=$c3 xd=$xd--"; for f in ox1 ox2 ox3i ox3c ox4c; do echo "[$f]"; tail -6 "$T/$f" 2>/dev/null; done; git -C "$OXWT" for-each-ref refs/fac; }
ok "F1 清旧副本前先取回额外分支/tag/stash：自动重置和 inspect-old --clean 都把旁支取回本机 refs/fac/活名-extra/ 再删；取不回时拒绝清理，目录/分支/额外提交都还在" $r

# 10) F7 inspect-old 清理开关别名：FAC_OLD_CLEAN=1 与 FAC_INSPECT_CLEAN=1 同样安全清掉；FAC_OLD_CLEAN=0 不清、只报可清
git --git-dir="$OXBARE" update-ref refs/heads/oxw "$OXOLD"; ox_remote ox5 side5; OX_SIDE5="$(ox_extra_sha ox5 side5)"
OX_ENV inspect-old ox5 FAC_OLD_CLEAN=1 > "$T/ox5c" 2>&1; y1=$?
[ "$y1" = 0 ] && has "$(cat "$T/ox5c")" '已清掉远程旧副本' && [ ! -d "$RRH/rh/fac/work/ox5" ] && ! git --git-dir="$OXBARE" rev-parse -q --verify refs/heads/oxw >/dev/null 2>&1 && [ "$(git -C "$OXWT" rev-parse refs/fac/ox5-extra/side5 2>/dev/null)" = "$OX_SIDE5" ]; a=$?
git --git-dir="$OXBARE" update-ref refs/heads/oxw "$OXOLD"; ox_remote ox6
OX_ENV inspect-old ox6 FAC_OLD_CLEAN=0 > "$T/ox6c" 2>&1; y2=$?
[ "$y2" = 0 ]; b1=$?
has "$(cat "$T/ox6c")" '旧副本可清'; b2=$?
! has "$(cat "$T/ox6c")" '已清掉'; b3=$?
[ -d "$RRH/rh/fac/work/ox6" ]; b4=$?
[ "$(git --git-dir="$OXBARE" rev-parse -q --verify refs/heads/oxw 2>/dev/null)" = "$OXOLD" ]; b5=$?
[ "$b1$b2$b3$b4$b5" = 00000 ]; b=$?
[ "$a$b" = 00 ]; r=$?
[ "$r" = 0 ] || { echo "--F7 a=$a($y1) b=$b($y2 b1=$b1 b2=$b2 b3=$b3 b4=$b4 b5=$b5)--"; tail -6 "$T/ox5c" "$T/ox6c" 2>/dev/null; }
ok "F7 FAC_OLD_CLEAN 别名与注释一致：FAC_OLD_CLEAN=1 安全清掉旧副本并取回额外分支；FAC_OLD_CLEAN=0 只报可清不清" $r

# 11) F6 stop-job 核对 WIP 推回：push.rc 非 0 时明确报原因、不释放占用、保留远程目录；推回成功后照常取回提交并释放占用
ST="$RR/stproj"; mkdir -p "$ST"; git init -q -b main "$ST"; git -C "$ST" config user.name t; git -C "$ST" config user.email t@e
echo base > "$ST/base.txt"; git -C "$ST" add base.txt; git -C "$ST" commit -qm base; STBASE="$(git -C "$ST" rev-parse HEAD)"
STWT="$ST/_tmp/wt-st"; git -C "$ST" worktree add -q -b stw "$STWT"
STBARE="$RRH/rh/fac/stproj.git"; git init -q --bare "$STBARE"; git --git-dir="$STBARE" symbolic-ref HEAD refs/heads/stw; git -C "$STWT" push -q "$STBARE" HEAD:refs/heads/stw
rm -rf "$RRH/rh/fac/work/stj"; git clone -q "$STBARE" "$RRH/rh/fac/work/stj" 2>/dev/null; git -C "$RRH/rh/fac/work/stj" checkout -q stw
mkdir -p "$RRH/rh/fac/out/stj/o" "$ST/_tmp/factory/stj/out-zcode"; printf '# 任务\n资源：cpu=0.5 mem=1。\n' > "$ST/_tmp/factory/stj/brief.md"
echo dirty > "$RRH/rh/fac/work/stj/dirty.txt"
STLF="$(python3 - "$H" <<'PYSTLF'
import os,sys,time
sys.path.insert(0,sys.argv[1]+"/scripts")
import placing
row={"kind":"worker","cpu":0.5,"mem":1,"pid":999999999,"proc_start":"","ts":time.time(),"remote_pid":"","job":"stj","engine":"zcode","role":"审查","project":"stproj","place":"rh","place_type":"host","conn":"rh","group":""}
with placing.lease_lock(): print(placing.write_lease(row))
PYSTLF
)"
ST_ENV() { local act="$1"; shift; env PATH="$RR/bin:$PATH" RR_HOME="$RRH" RR_SSH_LOG="$RR/ssh.log" FAC_HOST=rh FAC_JOB=stj FAC_ENGINE=zcode FAC_ROLE=审查 FAC_WORKTREE="$STWT" FAC_BRIEF="$ST/_tmp/factory/stj/brief.md" FAC_OUT="$ST/_tmp/factory/stj/out-zcode" FAC_TMO=60 FAC_BASE=main FAC_PROJECT_ROOT="$ST" FAC_PROJECT=stproj FAC_ENGINE_SCRIPT="$RR/eng" "$@" bash "$H/scripts/drivers/remote.sh" "$act"; }
mkdir -p "$STBARE/hooks"; printf '#!/bin/sh\ncat >/dev/null\necho rejected >&2\nexit 1\n' > "$STBARE/hooks/pre-receive"; chmod +x "$STBARE/hooks/pre-receive"
ST_ENV stop-job FAC_LEASE_FILE="$STLF" > "$T/st1" 2>&1; s1=$?
[ "$s1" != 0 ] && has "$(cat "$T/st1")" 'WIP' && has "$(cat "$T/st1")" 'push.rc=' && has "$(cat "$T/st1")" '占用' && has "$(cat "$T/st1")" '不释放' && [ -e "$STLF" ] && [ -d "$RRH/rh/fac/work/stj" ] && [ "$(git --git-dir="$STBARE" rev-parse refs/heads/stw)" = "$STBASE" ]; a=$?
rm -f "$STBARE/hooks/pre-receive"
ST_ENV stop-job FAC_LEASE_FILE="$STLF" > "$T/st2" 2>&1; s2=$?
WIPHEAD="$(git -C "$RRH/rh/fac/work/stj" rev-parse HEAD)"
[ "$s2" = 0 ] && [ ! -e "$STLF" ] && [ "$WIPHEAD" != "$STBASE" ] && [ "$(git --git-dir="$STBARE" rev-parse refs/heads/stw)" = "$WIPHEAD" ] && [ "$(git -C "$STWT" rev-parse refs/fac/stj 2>/dev/null)" = "$WIPHEAD" ]; b=$?
[ "$a$b" = 00 ]; r=$?
[ "$r" = 0 ] || { echo "--F6 a=$a(rc$s1) b=$b(rc$s2) lf=$(ls "$CF/leases" 2>/dev/null)--"; tail -8 "$T/st1" "$T/st2" 2>/dev/null; }
ok "F6 stop-job 核对 WIP 推回：push.rc 非 0 时退出非 0、明确说原因、占用不释放、远程目录保留；修好后 WIP 推回、提交取回本机、占用释放" $r

# 12) F2 #43 SSH 推送前脱敏：默认扫描密钥命中就退 2 拦下且远程没进分支/不回显原文；有 .factory/no-ship 时推剔除清单的无父单提交快照（工作分支和 main 基线都不带历史）；FAC_RELAY_SANITIZE=off 可关
SEC="$RR/secproj"; mkdir -p "$SEC"; git init -q -b main "$SEC"; git -C "$SEC" config user.name t; git -C "$SEC" config user.email t@e
echo hist > "$SEC/history.txt"; git -C "$SEC" add history.txt; git -C "$SEC" commit -qm hist; SECBASE="$(git -C "$SEC" rev-parse HEAD)"
printf 'API_KEY=sk-secpushsecretabcdefghijklmnop\n' > "$SEC/leak.txt"; git -C "$SEC" add leak.txt; git -C "$SEC" commit -qm leak; SECHEAD="$(git -C "$SEC" rev-parse HEAD)"
git init -q --bare "$RR/sec-origin.git"; git -C "$SEC" remote add origin "$RR/sec-origin.git"; git -C "$SEC" push -q origin main; git -C "$SEC" fetch -q origin
SECWT="$SEC/_tmp/wt-sec"; git -C "$SEC" worktree add -q -b secw "$SECWT"
mkdir -p "$SEC/_tmp/factory/secj/out-zcode"; printf '# 任务\n资源：cpu=0.5 mem=1。\n' > "$SEC/_tmp/factory/secj/brief.md"
SECBARE="$RRH/rh/fac/secproj.git"
SEC_ENV() { local act="$1"; shift; env PATH="$RR/bin:$PATH" RR_HOME="$RRH" RR_SSH_LOG="$RR/ssh.log" FAC_HOST=rh FAC_JOB=secj FAC_ENGINE=zcode FAC_ROLE=审查 FAC_WORKTREE="$SECWT" FAC_BRIEF="$SEC/_tmp/factory/secj/brief.md" FAC_OUT="$SEC/_tmp/factory/secj/out-zcode" FAC_TMO=60 FAC_BASE=main FAC_PROJECT_ROOT="$SEC" FAC_PROJECT=secproj FAC_ENGINE_SCRIPT="$RR/eng" "$@" bash "$H/scripts/drivers/remote.sh" "$act"; }
SEC_ENV push > "$T/sec1" 2>&1; s01=$?
[ "$s01" = 2 ] && has "$(cat "$T/sec1")" 'leak.txt:1' && has "$(cat "$T/sec1")" '没往外推' && ! has "$(cat "$T/sec1")" 'sk-secpushsecret' && [ -z "$(git --git-dir="$SECBARE" for-each-ref refs/heads 2>/dev/null)" ]; a=$?
mkdir -p "$SECWT/.factory"; printf 'leak.txt\n' > "$SECWT/.factory/no-ship"
SEC_ENV push > "$T/sec2" 2>&1; s02=$?
SW="$(git --git-dir="$SECBARE" rev-parse refs/heads/secw 2>/dev/null)"; SM="$(git --git-dir="$SECBARE" rev-parse refs/heads/main 2>/dev/null)"
git --git-dir="$SECBARE" cat-file -p "$SW" > "$T/secp1" 2>/dev/null; ! grep -q '^parent ' "$T/secp1"; p1=$?
SWN="$(git --git-dir="$SECBARE" ls-tree -r --name-only "$SW" 2>/dev/null)"
has "$SWN" history.txt && ! has "$SWN" leak.txt; p2=$?
git --git-dir="$SECBARE" cat-file -p "$SM" > "$T/secp2" 2>/dev/null; ! grep -q '^parent ' "$T/secp2"; p3=$?
SMN="$(git --git-dir="$SECBARE" ls-tree -r --name-only "$SM" 2>/dev/null)"; has "$SMN" history.txt && ! has "$SMN" leak.txt; p4=$?
[ "$s02" = 0 ] && [ -n "$SW" ] && [ "$SW" != "$SECHEAD" ] && [ "$SW" != "$SECBASE" ] && [ "$(git --git-dir="$SECBARE" rev-list --count "$SW" 2>/dev/null)" = 1 ] && [ -n "$SM" ] && [ "$SM" != "$SECBASE" ] && [ "$(git --git-dir="$SECBARE" rev-list --count "$SM" 2>/dev/null)" = 1 ] && ! git --git-dir="$SECBARE" cat-file -e "$SECHEAD^{commit}" 2>/dev/null && ! git --git-dir="$SECBARE" cat-file -e "$SECBASE^{commit}" 2>/dev/null; p5=$?
[ "$p1$p2$p3$p4$p5" = 00000 ]; b=$?
rm -rf "$SECBARE"
SEC_ENV push FAC_RELAY_SANITIZE=off > "$T/sec3" 2>&1; s03=$?
SW3="$(git --git-dir="$SECBARE" rev-parse refs/heads/secw 2>/dev/null)"
[ "$s03" = 0 ] && [ "$SW3" = "$SECHEAD" ] && git --git-dir="$SECBARE" rev-parse -q --verify "$SECBASE^{commit}" >/dev/null 2>&1 && git --git-dir="$SECBARE" ls-tree -r --name-only "$SW3" | grep -qx leak.txt; c=$?
[ "$a$b" = 00 ] && [ "$c" = 0 ]; r=$?
[ "$r" = 0 ] || { echo "--F2 a=$a(rc$s01) b=$b(rc$s02 p=$p1$p2$p3$p4$p5) c=$c(rc$s03) SW=$SW SM=$SM SECHEAD=$SECHEAD SECBASE=$SECBASE--"; tail -8 "$T/sec1" "$T/sec2" "$T/sec3" 2>/dev/null; git --git-dir="$SECBARE" for-each-ref; }
ok "F2 SSH push 脱敏：密钥命中退出 2 拦下、远程不进分支、不回显原文；有 .factory/no-ship 时 secw 和 main 都推剔除清单的无父单提交快照（不带历史）；FAC_RELAY_SANITIZE=off 可关" $r

# 13) F1 #43 .factory/no-ship 单提交快照推送后的 pull 收尾：push 记 noship.base；假远程工人基于快照新增提交后 pull 退 0，
#     按原作者合回本机分支、本机 private.txt 完好、远程 private.txt 从未出现；合入后清理远程目录并释放占用
NS="$RR/nsproj"; mkdir -p "$NS/.factory"; git init -q -b main "$NS"; git -C "$NS" config user.name t; git -C "$NS" config user.email t@e
echo hist > "$NS/history.txt"; git -C "$NS" add history.txt; git -C "$NS" commit -qm hist
printf 'private.txt\n' > "$NS/.factory/no-ship"
printf 'API_KEY=sk-noshipsecretabcdefghijklmnop\n' > "$NS/private.txt"
git -C "$NS" add -A; git -C "$NS" commit -qm private
NSWT="$NS/_tmp/wt-ns"; git -C "$NS" worktree add -q -b nsw "$NSWT"
NSHEAD0="$(git -C "$NSWT" rev-parse HEAD)"
mkdir -p "$NS/_tmp/factory/nsj/out-zcode" "$NS/_tmp/factory/nsj/out-zcode/o"; printf '# 任务\n资源：cpu=0.5 mem=1。\n' > "$NS/_tmp/factory/nsj/brief.md"
NSBARE="$RRH/rh/fac/nsproj.git"
NS_ENV() { local act="$1"; shift; env PATH="$RR/bin:$PATH" RR_HOME="$RRH" RR_SSH_LOG="$RR/ssh.log" FAC_HOST=rh FAC_JOB=nsj FAC_ENGINE=zcode FAC_ROLE=审查 FAC_WORKTREE="$NSWT" FAC_BRIEF="$NS/_tmp/factory/nsj/brief.md" FAC_OUT="$NS/_tmp/factory/nsj/out-zcode" FAC_TMO=60 FAC_BASE=main FAC_PROJECT_ROOT="$NS" FAC_PROJECT=nsproj FAC_ENGINE_SCRIPT="$RR/eng" "$@" bash "$H/scripts/drivers/remote.sh" "$act"; }
NS_ENV push > "$T/ns1" 2>&1; n1=$?
NSSNAP="$(git --git-dir="$NSBARE" rev-parse refs/heads/nsw 2>/dev/null)"
NSBASE="$NS/_tmp/factory/nsj/out-zcode/noship.base"
NSB="$(cat "$NSBASE" 2>/dev/null)"
NSN="$(git --git-dir="$NSBARE" ls-tree -r --name-only "$NSSNAP" 2>/dev/null)"
git --git-dir="$NSBARE" cat-file -p "$NSSNAP" > "$T/nsp" 2>/dev/null; ! grep -q '^parent ' "$T/nsp"; a1=$?
[ "$n1" = 0 ] && [ -n "$NSSNAP" ] && [ "$NSSNAP" != "$NSHEAD0" ]; a2=$?
has "$NSB" "snap=$NSSNAP" && has "$NSB" "head=$NSHEAD0" && [ -f "$RRH/rh/fac/out/nsj/noship.base" ] && has "$(cat "$RRH/rh/fac/out/nsj/noship.base" 2>/dev/null)" "snap=$NSSNAP"; a3=$?
has "$NSN" history.txt && ! has "$NSN" private.txt; a4=$?
# 假远程工人：克隆裸仓的 nsw（脱敏快照，没有 private.txt），新增 work.txt 提交并推回
NSRW="$RRH/rh/fac/work/nsj"; rm -rf "$NSRW"; git clone -q "$NSBARE" "$NSRW" -b nsw 2>/dev/null
[ -d "$NSRW" ] && [ ! -e "$NSRW/private.txt" ]; a5=$?
printf 'work done\n' > "$NSRW/work.txt"; git -C "$NSRW" add work.txt
git -C "$NSRW" -c user.name='工人甲' -c user.email=worker@example.invalid commit -qm '加 work.txt'
git -C "$NSRW" push -q origin HEAD:refs/heads/nsw
NSRHEAD="$(git -C "$NSRW" rev-parse HEAD)"
NSLF="$(python3 - "$H" <<'PYNSLF'
import os,sys,time
sys.path.insert(0,sys.argv[1]+"/scripts")
import placing
row={"kind":"worker","cpu":0.5,"mem":1,"pid":999999999,"proc_start":"","ts":time.time(),"remote_pid":"","job":"nsj","engine":"zcode","role":"审查","project":"nsproj","place":"rh","place_type":"host","conn":"rh","group":""}
with placing.lease_lock(): print(placing.write_lease(row))
PYNSLF
)"
NS_ENV pull FAC_RECOVER=1 FAC_LEASE_FILE="$NSLF" > "$T/ns2" 2>&1; n2=$?
[ "$n2" = 0 ]; b1=$?
has "$(cat "$T/ns2")" '合回本机分支 nsw'; b2=$?
has "$(cat "$NSWT/private.txt" 2>/dev/null)" 'sk-noshipsecret' && [ "$(git -C "$NSWT" status --porcelain --untracked-files=all 2>/dev/null)" = "" ]; b3=$?
[ "$(cat "$NSWT/work.txt" 2>/dev/null)" = 'work done' ] && [ "$(git -C "$NSWT" rev-parse HEAD)" != "$NSHEAD0" ]; b4=$?
# 合回的是新提交（保留原作者/邮箱/提交说明），原远程提交号仍留在本机 refs/fac/nsj 便于核对
[ "$(git -C "$NSWT" log -1 --format='%an|%ae|%s' 2>/dev/null)" = '工人甲|worker@example.invalid|加 work.txt' ]; b5=$?
[ "$(git -C "$NSWT" rev-parse refs/fac/nsj 2>/dev/null)" = "$NSRHEAD" ]; b6=$?
# 远程 private.txt 从未出现（裸仓里没有这个路径），合入后远程目录已清、占用已释放
! git --git-dir="$NSBARE" rev-list --objects --all 2>/dev/null | grep -q 'private.txt'; b7=$?
[ ! -d "$NSRW" ] && [ ! -d "$RRH/rh/fac/out/nsj" ] && [ ! -e "$NSLF" ]; b8=$?
[ "$b1$b2$b3$b4$b5$b6$b7$b8" = 00000000 ]; b=$?
[ "$a1$b" = 00 ]; r=$?
[ "$r" = 0 ] || { echo "--F1-noship a1=$a1 a2=$a2 a3=$a3 a4=$a4 a5=$a5 b=$b(rc=$n2 b1=$b1 b2=$b2 b3=$b3 b4=$b4 b5=$b5 b6=$b6 b7=$b7 b8=$b8 NSSNAP=$NSSNAP NSHEAD0=$NSHEAD0 NSRHEAD=$NSRHEAD)--"; echo "[ns1]"; tail -8 "$T/ns1" 2>/dev/null; echo "[ns2]"; tail -12 "$T/ns2" 2>/dev/null; echo "[base]"; cat "$NSBASE" 2>/dev/null; }
ok "F1 .factory/no-ship 快照推送收尾：push 记 noship.base（快照号+本机 HEAD，远程留证）；假远程工人基于快照提交 work.txt 后 pull 退 0，按原作者/邮箱/说明合回本机分支 nsw，本机 private.txt 完好未丢，远程 private.txt 从未出现，远程目录已清、占用已释放" $r

# 14) F3 E4 会话复用/缓存变量经 envlines -> run.env -> remote-runner 导出到假 engine 子进程，读到非空值
ENVP="$RR/envproj"; mkdir -p "$ENVP"; git init -q -b main "$ENVP"; git -C "$ENVP" config user.name t; git -C "$ENVP" config user.email t@e
echo base > "$ENVP/base.txt"; git -C "$ENVP" add base.txt; git -C "$ENVP" commit -qm base
ENVWT="$ENVP/_tmp/wt-env"; git -C "$ENVP" worktree add -q -b envw "$ENVWT"
mkdir -p "$ENVP/_tmp/factory/envj/out-zcode"; printf '# 任务\n资源：cpu=0.5 mem=1。\n' > "$ENVP/_tmp/factory/envj/brief.md"
cat > "$RR/envelop" <<'EENG'
#!/usr/bin/env bash
out="$3"
{
  printf 'FAC_SESSION_FILE=%s\n' "${FAC_SESSION_FILE:-}"
  printf 'FAC_SESSION_FORK=%s\n' "${FAC_SESSION_FORK:-}"
  printf 'FAC_SESSION_SAVE=%s\n' "${FAC_SESSION_SAVE:-}"
  printf 'FAC_SESSION_MODE=%s\n' "${FAC_SESSION_MODE:-}"
  printf 'FAC_SESSION_REUSE=%s\n' "${FAC_SESSION_REUSE:-}"
  printf 'FAC_CACHE_MODE=%s\n' "${FAC_CACHE_MODE:-}"
} > "$out/envvals.txt"
exit 0
EENG
chmod +x "$RR/envelop"
ENV_ENV() { local act="$1"; shift; env PATH="$RR/bin:$PATH" RR_HOME="$RRH" RR_SSH_LOG="$RR/ssh.log" FAC_HOST=rh FAC_JOB=envj FAC_ENGINE=zcode FAC_ROLE=审查 FAC_WORKTREE="$ENVWT" FAC_BRIEF="$ENVP/_tmp/factory/envj/brief.md" FAC_OUT="$ENVP/_tmp/factory/envj/out-zcode" FAC_TMO=60 FAC_BASE=main FAC_PROJECT_ROOT="$ENVP" FAC_PROJECT=envproj FAC_ENGINE_SCRIPT="$RR/envelop" FAC_RUN_TOKEN=tokF3 FAC_SESSION_FILE=/tmp/f3-session.jsonl FAC_SESSION_FORK=1 FAC_SESSION_SAVE=/tmp/f3-save.jsonl FAC_SESSION_MODE=resume FAC_SESSION_REUSE=1 FAC_CACHE_MODE=prefix_warm "$@" bash "$H/scripts/drivers/remote.sh" "$act"; }
ENV_ENV push > "$T/envpush" 2>&1; e1=$?
ENV_ENV start > "$T/envstart" 2>&1; e2=$?
for i in $(seq 1 100); do [ -f "$RRH/rh/fac/out/envj/o/envvals.txt" ] && break; sleep 0.1; done
for i in $(seq 1 100); do [ -f "$RRH/rh/fac/out/envj/rc" ] && break; sleep 0.1; done
EV="$(cat "$RRH/rh/fac/out/envj/o/envvals.txt" 2>/dev/null)"
has "$EV" 'FAC_SESSION_FILE=/tmp/f3-session.jsonl' && has "$EV" 'FAC_SESSION_FORK=1' && has "$EV" 'FAC_SESSION_SAVE=/tmp/f3-save.jsonl' && has "$EV" 'FAC_SESSION_MODE=resume' && has "$EV" 'FAC_SESSION_REUSE=1' && has "$EV" 'FAC_CACHE_MODE=prefix_warm'; a=$?
[ "$e1" = 0 ] && [ "$e2" = 0 ] && [ "$(cat "$RRH/rh/fac/out/envj/rc" 2>/dev/null)" = 0 ] && [ "$a" = 0 ]; r=$?
[ "$r" = 0 ] || { echo "--F3-env e1=$e1 e2=$e2 a=$a--"; echo "[push]"; tail -6 "$T/envpush" 2>/dev/null; echo "[start]"; tail -6 "$T/envstart" 2>/dev/null; echo "[envvals]"; cat "$RRH/rh/fac/out/envj/o/envvals.txt" 2>/dev/null; }
ok "F3 envlines → run.env → remote-runner 导出：假 engine 子进程读到 FAC_SESSION_FILE/FORK/SAVE/MODE/REUSE 与 FAC_CACHE_MODE 六个非空值" $r

# 15) F4 脱敏扫描/快照失败的报错以“推送必败：”开头（fac 认它不冷却、不换处），stage_failure_verdict 判 cool=False
F4P="$RR/f4proj"; mkdir -p "$F4P"; git init -q -b main "$F4P"; git -C "$F4P" config user.name t; git -C "$F4P" config user.email t@e
echo base > "$F4P/base.txt"; git -C "$F4P" add base.txt; git -C "$F4P" commit -qm base
printf 'API_KEY=sk-f4secretabcdefghijklmnop\n' > "$F4P/leak.txt"; git -C "$F4P" add leak.txt; git -C "$F4P" commit -qm leak
F4WT="$F4P/_tmp/wt-f4"; git -C "$F4P" worktree add -q -b f4w "$F4WT"
mkdir -p "$F4P/_tmp/factory/f4j/out-zcode"; printf '# 任务\n资源：cpu=0.5 mem=1。\n' > "$F4P/_tmp/factory/f4j/brief.md"
F4_ENV() { local act="$1"; shift; env PATH="$RR/bin:$PATH" RR_HOME="$RRH" RR_SSH_LOG="$RR/ssh.log" FAC_HOST=rh FAC_JOB=f4j FAC_ENGINE=zcode FAC_ROLE=审查 FAC_WORKTREE="$F4WT" FAC_BRIEF="$F4P/_tmp/factory/f4j/brief.md" FAC_OUT="$F4P/_tmp/factory/f4j/out-zcode" FAC_TMO=60 FAC_BASE=main FAC_PROJECT_ROOT="$F4P" FAC_PROJECT=f4proj FAC_ENGINE_SCRIPT="$RR/eng" "$@" bash "$H/scripts/drivers/remote.sh" "$act"; }
F4_ENV push > "$T/f4out" 2>&1; f4rc=$?
[ "$f4rc" = 2 ] && [ "$(head -n1 "$T/f4out")" = '推送必败：脱敏扫描命中敏感内容，没往外推' ] && has "$(cat "$T/f4out")" 'leak.txt:1' && has "$(cat "$T/f4out")" '没往外推' && ! has "$(cat "$T/f4out")" 'sk-f4secret' && [ -z "$(git --git-dir="$RRH/rh/fac/f4proj.git" for-each-ref refs/heads 2>/dev/null)" ]; a=$?
python3 - "$H" "$T/f4out" >/dev/null 2>&1 <<'PYF4'
import sys
sys.path.insert(0, sys.argv[1] + "/scripts")
import placing
log = open(sys.argv[2], encoding="utf-8", errors="replace").read()
v = placing.stage_failure_verdict("rh", log, 2, "", "push")
assert v.get("cool") is False, v
PYF4
b=$?
printf '推送必败：脱敏快照造不出来，没往外推\n' > "$T/f4snap"
python3 - "$H" "$T/f4snap" >/dev/null 2>&1 <<'PYF4S'
import sys
sys.path.insert(0, sys.argv[1] + "/scripts")
import placing
log = open(sys.argv[2], encoding="utf-8", errors="replace").read()
v = placing.stage_failure_verdict("rh", log, 1, "", "push")
assert v.get("cool") is False, v
PYF4S
c=$?
[ "$a$b$c" = 000 ]; r=$?
[ "$r" = 0 ] || { echo "--F4 a=$a(rc=$f4rc first=$(head -n1 "$T/f4out" 2>/dev/null)) b=$b c=$c--"; tail -8 "$T/f4out" 2>/dev/null; }
ok "F4 脱敏拦截以“推送必败：”开头：扫描命中退出 2、远程没进分支、不回显原文；stage_failure_verdict 对扫描命中与快照失败文本都判 cool=False（不冷却、不换处）" $r

# 16) F2 .factory/no-ship 首次 push 后未跑工人再次 push：识别 noship.base，远程头就是快照且干净/无额外分支/无工人时安全重推；
#     远程快照之后有新提交仍保护不覆盖；远程工作目录有额外未推回分支也不覆盖
NS2="$RR/ns2proj"; mkdir -p "$NS2/.factory"; git init -q -b main "$NS2"; git -C "$NS2" config user.name t; git -C "$NS2" config user.email t@e
echo hist > "$NS2/history.txt"; git -C "$NS2" add history.txt; git -C "$NS2" commit -qm hist
printf 'private.txt\n' > "$NS2/.factory/no-ship"
printf 'API_KEY=sk-ns2secretabcdefghijklmnop\n' > "$NS2/private.txt"
git -C "$NS2" add -A; git -C "$NS2" commit -qm private
NS2WT="$NS2/_tmp/wt-ns2"; git -C "$NS2" worktree add -q -b ns2w "$NS2WT"
NS2HEAD0="$(git -C "$NS2WT" rev-parse HEAD)"
mkdir -p "$NS2/_tmp/factory/ns2j/out-zcode" "$NS2/_tmp/factory/ns2j/out-zcode/o"; printf '# 任务\n资源：cpu=0.5 mem=1。\n' > "$NS2/_tmp/factory/ns2j/brief.md"
NS2BARE="$RRH/rh/fac/ns2proj.git"
NS2_ENV() { local act="$1"; shift; env PATH="$RR/bin:$PATH" RR_HOME="$RRH" RR_SSH_LOG="$RR/ssh.log" FAC_HOST=rh FAC_JOB=ns2j FAC_ENGINE=zcode FAC_ROLE=审查 FAC_WORKTREE="$NS2WT" FAC_BRIEF="$NS2/_tmp/factory/ns2j/brief.md" FAC_OUT="$NS2/_tmp/factory/ns2j/out-zcode" FAC_TMO=60 FAC_BASE=main FAC_PROJECT_ROOT="$NS2" FAC_PROJECT=ns2proj FAC_ENGINE_SCRIPT="$RR/eng" "$@" bash "$H/scripts/drivers/remote.sh" "$act"; }
NS2_ENV push > "$T/ns2a" 2>&1; p1=$?
NS2SNAP1="$(git --git-dir="$NS2BARE" rev-parse refs/heads/ns2w 2>/dev/null)"
NS2NAMES="$(git --git-dir="$NS2BARE" ls-tree -r --name-only "$NS2SNAP1" 2>/dev/null)"
git --git-dir="$NS2BARE" cat-file -p "$NS2SNAP1" > "$T/ns2p1" 2>/dev/null; ! grep -q '^parent ' "$T/ns2p1"; x1=$?
[ "$p1" = 0 ] && [ -n "$NS2SNAP1" ] && [ "$NS2SNAP1" != "$NS2HEAD0" ] && has "$NS2NAMES" history.txt && ! has "$NS2NAMES" private.txt && [ "$x1" = 0 ]; a1=$?
# 连续第二次 push（远程还没工作目录、工人未新提交）：安全重推放行
NS2_ENV push > "$T/ns2b" 2>&1; p2=$?
NS2SNAP2="$(git --git-dir="$NS2BARE" rev-parse refs/heads/ns2w 2>/dev/null)"
NS2NAMES2="$(git --git-dir="$NS2BARE" ls-tree -r --name-only "$NS2SNAP2" 2>/dev/null)"
[ "$p2" = 0 ] && has "$(cat "$T/ns2b")" '安全重推' && ! has "$(cat "$T/ns2b")" '重派保护' && [ -n "$NS2SNAP2" ] && has "$NS2NAMES2" history.txt && ! has "$NS2NAMES2" private.txt && has "$(cat "$NS2/_tmp/factory/ns2j/out-zcode/noship.base")" "snap=$NS2SNAP2"; a2=$?
# 第三次 push（远程有干净工作目录、头就是快照）：仍安全重推
rm -rf "$RRH/rh/fac/work/ns2j"; git clone -q "$NS2BARE" "$RRH/rh/fac/work/ns2j" -b ns2w 2>/dev/null
NS2_ENV push > "$T/ns2c" 2>&1; p3=$?
NS2SAFE="$(git --git-dir="$NS2BARE" rev-parse refs/heads/ns2w 2>/dev/null)"
NS2NAMES3="$(git --git-dir="$NS2BARE" ls-tree -r --name-only "$NS2SAFE" 2>/dev/null)"
[ "$p3" = 0 ] && has "$(cat "$T/ns2c")" '安全重推' && ! has "$(cat "$T/ns2c")" '重派保护' && has "$NS2NAMES3" history.txt && ! has "$NS2NAMES3" private.txt; a3=$?
# 负向：远程快照之后有工人新提交，push 仍保护不覆盖
rm -rf "$RRH/rh/fac/work/ns2j"; git clone -q "$NS2BARE" "$RRH/rh/fac/work/ns2j" -b ns2w 2>/dev/null
printf 'worker done\n' > "$RRH/rh/fac/work/ns2j/worker.txt"; git -C "$RRH/rh/fac/work/ns2j" add worker.txt
git -C "$RRH/rh/fac/work/ns2j" -c user.name=t -c user.email=t@e commit -qm 'worker commit'
git -C "$RRH/rh/fac/work/ns2j" push -q origin HEAD:refs/heads/ns2w
NS2W="$(git -C "$RRH/rh/fac/work/ns2j" rev-parse HEAD)"
NS2_ENV push > "$T/ns2d" 2>&1; p4=$?
[ "$p4" != 0 ] && has "$(cat "$T/ns2d")" '重派保护' && has "$(cat "$T/ns2d")" '新提交' && [ "$(git --git-dir="$NS2BARE" rev-parse refs/heads/ns2w)" = "$NS2W" ] && [ -d "$RRH/rh/fac/work/ns2j" ]; a4=$?
# 负向：远程工作目录有额外未推回分支（头仍是快照、无脏改动）也不覆盖
git --git-dir="$NS2BARE" update-ref refs/heads/ns2w "$NS2SAFE"
git -C "$NS2WT" update-ref -d refs/fac/ns2j 2>/dev/null || :
rm -rf "$RRH/rh/fac/work/ns2j"; git clone -q "$NS2BARE" "$RRH/rh/fac/work/ns2j" -b ns2w 2>/dev/null
git -C "$RRH/rh/fac/work/ns2j" checkout -q -b side "$NS2SAFE"; echo side > "$RRH/rh/fac/work/ns2j/side.txt"
git -C "$RRH/rh/fac/work/ns2j" add side.txt; git -C "$RRH/rh/fac/work/ns2j" -c user.name=t -c user.email=t@e commit -qm side
git -C "$RRH/rh/fac/work/ns2j" checkout -q ns2w
NS2_ENV push > "$T/ns2e" 2>&1; p5=$?
[ "$p5" != 0 ] && has "$(cat "$T/ns2e")" '重派保护' && has "$(cat "$T/ns2e")" '额外' && [ "$(git --git-dir="$NS2BARE" rev-parse refs/heads/ns2w)" = "$NS2SAFE" ]; a5=$?
[ "$a1$a2$a3$a4$a5" = 00000 ]; r=$?
[ "$r" = 0 ] || { echo "--F2-noship a1=$a1(rc$p1) a2=$a2(rc$p2) a3=$a3(rc$p3) a4=$a4(rc$p4) a5=$a5(rc$p5) SNAP1=$NS2SNAP1 SNAP2=$NS2SNAP2 SAFE=$NS2SAFE W=$NS2W--"; for f in ns2a ns2b ns2c ns2d ns2e; do echo "[$f]"; tail -8 "$T/$f" 2>/dev/null; done; }
ok "F2 .factory/no-ship 连续两次 push：远程头就是脱敏快照且干净/无额外分支/无工人时安全重推放行（无工作目录和有干净工作目录都过），远程快照后新提交或额外未推回分支仍重派保护不覆盖" $r

# 17) F1 FAC_MATERIAL 材料分支/提交推送前走同一套脱敏：命中密钥报“推送必败：…”退 2 拦下；有 .factory/no-ship 时推
#     剔除清单的无父单提交快照（不送清单命中的文件或原历史），prepare/start 按 mat-map 核对与建引用；FAC_RELAY_SANITIZE=off 可关
F1P="$RR/f1proj"; mkdir -p "$F1P/.factory"; git init -q -b main "$F1P"; git -C "$F1P" config user.name t; git -C "$F1P" config user.email t@e
echo hist > "$F1P/history.txt"; git -C "$F1P" add history.txt; git -C "$F1P" commit -qm hist; F1H0="$(git -C "$F1P" rev-parse HEAD)"
printf 'private.txt\n' > "$F1P/.factory/no-ship"
printf 'API_KEY=sk-f1privatesecretabcdefghijklmnop\n' > "$F1P/private.txt"
echo keep > "$F1P/keep.txt"; git -C "$F1P" add -A; git -C "$F1P" commit -qm 'private+manifest'; F1OK="$(git -C "$F1P" rev-parse HEAD)"
F1WT="$F1P/_tmp/wt-f1"; git -C "$F1P" worktree add -q -b f1w "$F1WT"
F1LWT="$F1P/_tmp/wt-f1leak"; git -C "$F1P" worktree add -q -b matleak "$F1LWT"
printf 'API_KEY=sk-f1materialleakabcdefghijklmnop\n' > "$F1LWT/leak.txt"; git -C "$F1LWT" add leak.txt
git -C "$F1LWT" -c user.name=t -c user.email=t@e commit -qm leak; F1LEAK="$(git -C "$F1LWT" rev-parse HEAD)"
F1OUT="$F1P/_tmp/factory/f1j/out-zcode"; mkdir -p "$F1OUT"; printf '# 任务\n资源：cpu=0.5 mem=1。\n' > "$F1P/_tmp/factory/f1j/brief.md"
F1BARE="$RRH/rh/fac/f1proj.git"
F1_ENV() { local act="$1"; shift; env PATH="$RR/bin:$PATH" RR_HOME="$RRH" RR_SSH_LOG="$RR/ssh.log" FAC_HOST=rh FAC_JOB=f1j FAC_ENGINE=zcode FAC_ROLE=审查 FAC_WORKTREE="$F1WT" FAC_BRIEF="$F1P/_tmp/factory/f1j/brief.md" FAC_OUT="$F1OUT" FAC_TMO=60 FAC_BASE=main FAC_PROJECT_ROOT="$F1P" FAC_PROJECT=f1proj FAC_ENGINE_SCRIPT="$RR/eng" "$@" bash "$H/scripts/drivers/remote.sh" "$act"; }
F1_MATOK="$(python3 -c 'import json,sys; print(json.dumps({"branches":[{"name":"matok","ref":"refs/heads/matok","sha":sys.argv[1]}],"commits":[{"name":sys.argv[1],"sha":sys.argv[1]}]}))' "$F1OK")"
F1_MATLEAK="$(python3 -c 'import json,sys; print(json.dumps({"branches":[{"name":"matleak","ref":"refs/heads/matleak","sha":sys.argv[1]}],"commits":[]}))' "$F1LEAK")"
# 反：材料提交里含未列入清单的密钥 -> 退 2 拦下，报“推送必败：”，不回显原文，远程没进任何分支，原始提交对象没送出去
F1_ENV push FAC_MATERIAL="$F1_MATLEAK" > "$T/f1a" 2>&1; f1rc=$?
[ "$f1rc" = 2 ] && [ "$(head -n1 "$T/f1a")" = '推送必败：脱敏扫描命中敏感内容，没往外推' ] && has "$(cat "$T/f1a")" 'leak.txt:1' && ! has "$(cat "$T/f1a")" 'sk-f1materialleak' && [ -z "$(git --git-dir="$F1BARE" for-each-ref 2>/dev/null)" ] && ! git --git-dir="$F1BARE" cat-file -e "$F1LEAK^{commit}" 2>/dev/null && [ ! -e "$F1OUT/mat-map" ]; a=$?
# 正：项目有 .factory/no-ship -> 材料分支/提交都推剔除清单的无父单提交快照，不带 private.txt 和原历史；mat-map 记原号->快照号
F1_ENV push FAC_MATERIAL="$F1_MATOK" > "$T/f1b" 2>&1; f1b_rc=$?
F1MATREF="refs/heads/fac/mat-${F1OK:0:12}"
F1MSNAP="$(git --git-dir="$F1BARE" rev-parse "$F1MATREF" 2>/dev/null)"
F1MTREE="$(git --git-dir="$F1BARE" ls-tree -r --name-only "$F1MSNAP" 2>/dev/null)"
git --git-dir="$F1BARE" cat-file -p "$F1MSNAP" > "$T/f1mp" 2>/dev/null; ! grep -q '^parent ' "$T/f1mp"; b1=$?
[ "$f1b_rc" = 0 ] && [ -n "$F1MSNAP" ] && [ "$F1MSNAP" != "$F1OK" ] && has "$F1MTREE" history.txt && has "$F1MTREE" keep.txt && ! has "$F1MTREE" private.txt && [ "$(git --git-dir="$F1BARE" rev-list --count "$F1MSNAP" 2>/dev/null)" = 1 ] && [ "$b1" = 0 ]; b2=$?
! git --git-dir="$F1BARE" cat-file -e "$F1OK^{commit}" 2>/dev/null && ! git --git-dir="$F1BARE" cat-file -e "$F1H0^{commit}" 2>/dev/null && ! git --git-dir="$F1BARE" rev-list --objects --all 2>/dev/null | grep -q 'private.txt' && has "$(cat "$F1OUT/mat-map" 2>/dev/null)" "$F1OK $F1MSNAP"; b3=$?
# start 按 mat-map 在远程克隆里建材料分支引用，指到实际推上去的快照而不是本地没有的原提交
F1_ENV start FAC_MATERIAL="$F1_MATOK" > "$T/f1start" 2>&1; f1s_rc=$?
for i in $(seq 1 100); do p="$(cat "$RRH/rh/fac/out/f1j/worker.pid" 2>/dev/null)"; [ -n "$p" ] && ! alive "$p" && break; sleep 0.1; done
[ "$f1s_rc" = 0 ] && [ "$(git -C "$RRH/rh/fac/work/f1j" rev-parse refs/heads/matok 2>/dev/null)" = "$F1MSNAP" ] && [ ! -e "$RRH/rh/fac/work/f1j/private.txt" ]; b4=$?
rm -rf "$RRH/rh/fac/work/f1j" "$RRH/rh/fac/out/f1j"
# 快照造不出来也报“推送必败：”（此处用不存在的材料提交号触发）
F1_MATBAD='{"branches":[],"commits":[{"name":"bad","sha":"0000000000000000000000000000000000000000"}]}'
F1_ENV push FAC_MATERIAL="$F1_MATBAD" > "$T/f1c" 2>&1; f1c_rc=$?
[ "$f1c_rc" = 1 ] && grep -qx '推送必败：脱敏快照造不出来，没往外推' "$T/f1c"; c1=$?
python3 - "$H" "$T/f1c" >/dev/null 2>&1 <<'PYF1F4'
import sys
sys.path.insert(0, sys.argv[1] + "/scripts")
import placing
log = open(sys.argv[2], encoding="utf-8", errors="replace").read()
assert placing.stage_failure_verdict("rh", log, 1, "", "push").get("cool") is False
PYF1F4
c2=$?
# FAC_RELAY_SANITIZE=off 可关：材料含密钥也照原提交推
F1_ENV push FAC_RELAY_SANITIZE=off FAC_MATERIAL="$F1_MATLEAK" > "$T/f1d" 2>&1; f1d_rc=$?
F1MLEAKREF="refs/heads/fac/mat-${F1LEAK:0:12}"
[ "$f1d_rc" = 0 ] && [ "$(git --git-dir="$F1BARE" rev-parse "$F1MLEAKREF" 2>/dev/null)" = "$F1LEAK" ] && git --git-dir="$F1BARE" ls-tree -r --name-only "$F1MLEAKREF" 2>/dev/null | grep -qx leak.txt; d1=$?
[ "$a$b1$b2$b3$b4$c1$c2$d1" = 00000000 ] && [ "$f1b_rc" = 0 ] && [ "$f1s_rc" = 0 ]; r=$?
[ "$r" = 0 ] || { echo "--F1mat a=$a rcA=$f1rc b1=$b1 b2=$b2(rcB=$f1b_rc) b3=$b3 b4=$b4(rcS=$f1s_rc) c1=$c1(rcC=$f1c_rc) c2=$c2 d1=$d1(rcD=$f1d_rc) OK=$F1OK SNAP=$F1MSNAP LEAK=$F1LEAK--"; for f in f1a f1b f1start f1c f1d; do echo "[$f]"; tail -6 "$T/$f" 2>/dev/null; done; }
ok "F1 FAC_MATERIAL 材料分支/提交走脱敏：含密钥退 2 报“推送必败：”、不回显原文、远程不进分支；有 .factory/no-ship 推剔除清单的无父单提交快照（不送清单命中文件/原历史），start 按映射建引用；快照失败也以“推送必败：”开头且 stage_failure_verdict 不冷却；FAC_RELAY_SANITIZE=off 可关" $r

# 18) sanitize.py 精准度回归（P0）：本仓库真实 HEAD 零误报；假 git 仓的代码表达式/注释 URL/夹具路径/allow/行内标记全放行；
#     业务源码、配置、私钥、非 git 临时目录里的真密钥照拦退 2、报准确 文件:行号 且不回显原文
#     （负向核对：放宽赋值/URL/私钥规则、去掉夹具跳过或 allow，对应条红）
python3 "$H/scripts/sanitize.py" scan --root "$H" --rev HEAD > "$T/prec0o" 2> "$T/prec0e"; p0=$?
[ "$p0" = 0 ] && [ ! -s "$T/prec0e" ]; r=$?
[ "$r" = 0 ] || { echo "--san-prec-repo rc=$p0--"; head -20 "$T/prec0e"; }
ok "sanitize 精准度：本仓库真实 HEAD 扫描退出 0（零误报）" $r

PREC="$T/precpos"; mkdir -p "$PREC/src" "$PREC/tests" "$PREC/.factory"
cat > "$PREC/src/app.py" <<'PYPOS'
token = os.environ.get("X")
"callback_token": data.get("token")
tok="FAC_RUN_TOKEN="+sys.argv[1]
SECRET="do-not-print-me"
token="ok"
PYPOS
printf '%s\n' '# https://用户:口令@主机/…' '"""https://user:token@host/…"""' > "$PREC/src/notes.md"
printf 'API_KEY="sk-live-RealFixtureSecret9988776655"\n' > "$PREC/tests/test_sec.py"
printf 'allowed.txt\n' > "$PREC/.factory/sanitize-allow"
printf 'API_KEY="sk-live-AllowedPlainSecret9988776655"\n' > "$PREC/allowed.txt"
printf 'token = "ghp_RealTokenAbCdEfGhIjKlMnOpQrStUv"  # fac-sanitize-ok\n' > "$PREC/src/marked.py"
git init -q "$PREC"; git -C "$PREC" config user.name t; git -C "$PREC" config user.email t@e
git -C "$PREC" add -A; git -C "$PREC" commit -qm pos
python3 "$H/scripts/sanitize.py" scan --root "$PREC" --rev HEAD > "$T/prec1o" 2> "$T/prec1e"; p1=$?
python3 "$H/scripts/sanitize.py" scan --root "$PREC" > "$T/prec2o" 2> "$T/prec2e"; p2=$?
rm -f "$PREC/.factory/sanitize-allow"
python3 "$H/scripts/sanitize.py" scan --root "$PREC" --rev HEAD > "$T/prec3o" 2> "$T/prec3e"; p3=$?
[ "$p1" = 0 ] && [ ! -s "$T/prec1e" ] && [ "$p2" = 0 ] && [ ! -s "$T/prec2e" ] && [ "$p3" = 0 ] && [ ! -s "$T/prec3e" ]; r=$?
[ "$r" = 0 ] || { echo "--san-prec-pos p1=$p1 p2=$p2 p3=$p3--"; head -20 "$T/prec1e" "$T/prec2e" "$T/prec3e"; }
ok "sanitize 精准度：假 git 仓里代码表达式、注释/文档 URL、tests/ 夹具、.factory/sanitize-allow（工作树和 --rev 树）与行内 fac-sanitize-ok 全放行，退出 0" $r

PRECN="$T/precneg"; mkdir -p "$PRECN/src" "$PRECN/config" "$PRECN/keys" "$PRECN/scripts"
printf 'x = 1\nAPI_KEY="sk-live-RealSecretKey9988776655"\n' > "$PRECN/src/config.py"
printf 'token = "ghp_RealTokenAbCdEfGhIjKlMnOpQrStUv"\n' > "$PRECN/.env"
printf 'DATABASE_URL=postgres://admin:ProdP4ssw0rd99!@db.company.com/app\n' > "$PRECN/config/app.conf"
printf -- '-----BEGIN OPENSSH PRIVATE KEY-----\n' > "$PRECN/keys/id_rsa"
printf 'API_KEY=sk-live-LeakFileSecret9988776655\n' > "$PRECN/leak.txt"
printf 'API_KEY = "sk-live-RealSourceSecret9988776655"\n' > "$PRECN/scripts/real.py"
git init -q "$PRECN"; git -C "$PRECN" config user.name t; git -C "$PRECN" config user.email t@e
git -C "$PRECN" add -A; git -C "$PRECN" commit -qm neg
python3 "$H/scripts/sanitize.py" scan --root "$PRECN" --rev HEAD > "$T/prec4o" 2> "$T/prec4e"; p4=$?
python3 "$H/scripts/sanitize.py" scan --root "$PRECN" > "$T/prec5o" 2> "$T/prec5e"; p5=$?
NONG="$T/precnongit"; mkdir -p "$NONG/tests"
printf 'token = "ghp_NonGitFixtureSecretAbCdEfGhIj123456"\n' > "$NONG/tests/test_sec.py"
python3 "$H/scripts/sanitize.py" scan --root "$NONG" > "$T/prec6o" 2> "$T/prec6e"; p6=$?
a=0
for spec in 'src/config.py:2' '.env:1' 'config/app.conf:1' 'keys/id_rsa:1' 'leak.txt:1' 'scripts/real.py:1'; do
  has "$(cat "$T/prec4e")" "$spec" || a=1; has "$(cat "$T/prec5e")" "$spec" || a=1
done
has "$(cat "$T/prec6e")" 'tests/test_sec.py:1' || a=1
! grep -qE 'RealSecretKey9988776655|RealTokenAbCdEfGhIjKlMnOpQrStUv|ProdP4ssw0rd99|LeakFileSecret9988776655|RealSourceSecret9988776655|OPENSSH|NonGitFixtureSecret' "$T/prec4e" "$T/prec5e" "$T/prec6e"; b=$?
[ "$p4" = 2 ] && [ "$p5" = 2 ] && [ "$p6" = 2 ] && [ "$a" = 0 ] && [ "$b" = 0 ]; r=$?
[ "$r" = 0 ] || { echo "--san-prec-neg p4=$p4 p5=$p5 p6=$p6 a=$a b=$b--"; head -30 "$T/prec4e" "$T/prec5e" "$T/prec6e"; }
ok "sanitize 精准度：业务源码/配置/根目录/非 git 临时目录（含 tests/）里的真硬编码密钥与私钥头全部退 2，报准确 文件:行号 且不回显原文" $r

# 18b) sanitize.py git-ignore 根扫描：.gitignore（含 _tmp/ 与普通忽略目录）未跟踪含密文件跳过；显式传参/未忽略未跟踪/强制跟踪 _tmp/ 与非 git 目录仍拦
GITIGN="$T/gitignr"; rm -rf "$GITIGN"; mkdir -p "$GITIGN/_tmp/wt-demo" "$GITIGN/ignored_dir"
printf 'API_KEY=sk-live-RealSecretKey9988776655\n' > "$GITIGN/_tmp/wt-demo/leak.py"
printf 'API_KEY=sk-live-IgnoredDirSecret9988776655\n' > "$GITIGN/ignored_dir/secret.env"
printf '_tmp/\nignored_dir/\n' > "$GITIGN/.gitignore"
git init -q "$GITIGN"; git -C "$GITIGN" config user.name t; git -C "$GITIGN" config user.email t@e
git -C "$GITIGN" add .gitignore; git -C "$GITIGN" commit -qm init
python3 "$H/scripts/sanitize.py" scan --root "$GITIGN" > "$T/gi0o" 2> "$T/gi0e"; gi0=$?
[ "$gi0" = 0 ]; r0=$?
python3 "$H/scripts/sanitize.py" scan --root "$GITIGN" _tmp/wt-demo/leak.py > "$T/gi1o" 2> "$T/gi1e"; gi1=$?
has "$(cat "$T/gi1e")" "_tmp/wt-demo/leak.py:1" && [ "$gi1" = 2 ]; r1=$?
printf 'token = "ghp_RealTokenAbCdEfGhIjKlMnOpQrStUv"\n' > "$GITIGN/untracked_secret.py"
python3 "$H/scripts/sanitize.py" scan --root "$GITIGN" > "$T/gi2o" 2> "$T/gi2e"; gi2=$?
has "$(cat "$T/gi2e")" "untracked_secret.py:1" && [ "$gi2" = 2 ]; r2=$?
printf 'API_KEY="sk-live-TrackedTmpSecret9988776655"\n' > "$GITIGN/_tmp/tracked_secret.py"
git -C "$GITIGN" add -f _tmp/tracked_secret.py
python3 "$H/scripts/sanitize.py" scan --root "$GITIGN" > "$T/gi3o" 2> "$T/gi3e"; gi3=$?
has "$(cat "$T/gi3e")" "_tmp/tracked_secret.py:1" && [ "$gi3" = 2 ]; r3=$?
GITNO="$T/gitnoig"; rm -rf "$GITNO"; mkdir -p "$GITNO/_tmp"
printf 'API_KEY=sk-live-NoIgnoreTmpSecret9988776655\n' > "$GITNO/_tmp/scratch.env"
git init -q "$GITNO"; git -C "$GITNO" config user.name t; git -C "$GITNO" config user.email t@e
python3 "$H/scripts/sanitize.py" scan --root "$GITNO" > "$T/gn0o" 2> "$T/gn0e"; gn0=$?
[ "$gn0" = 0 ]; r4=$?
git -C "$GITNO" add -f _tmp/scratch.env
python3 "$H/scripts/sanitize.py" scan --root "$GITNO" > "$T/gn1o" 2> "$T/gn1e"; gn1=$?
has "$(cat "$T/gn1e")" "_tmp/scratch.env:1" && [ "$gn1" = 2 ]; r5=$?
NONG2="$T/nong2ig"; rm -rf "$NONG2"; mkdir -p "$NONG2/_tmp"
printf 'API_KEY=sk-live-NonGitTmpSecret9988776655\n' > "$NONG2/_tmp/leak.env"
python3 "$H/scripts/sanitize.py" scan --root "$NONG2" > "$T/ng0o" 2> "$T/ng0e"; ng0=$?
has "$(cat "$T/ng0e")" "_tmp/leak.env:1" && [ "$ng0" = 2 ]; r6=$?
! grep -qE 'RealSecretKey9988776655|IgnoredDirSecret9988776655|RealTokenAbCdEfGhIjKlMnOpQrStUv|TrackedTmpSecret9988776655|NoIgnoreTmpSecret9988776655|NonGitTmpSecret9988776655' "$T/gi0e" "$T/gi1e" "$T/gi2e" "$T/gi3e" "$T/gn0e" "$T/gn1e" "$T/ng0e"; r7=$?
[ "$r0" = 0 ] && [ "$r1" = 0 ] && [ "$r2" = 0 ] && [ "$r3" = 0 ] && [ "$r4" = 0 ] && [ "$r5" = 0 ] && [ "$r6" = 0 ] && [ "$r7" = 0 ]; r=$?
[ "$r" = 0 ] || { echo "--gitign gi0=$gi0 gi1=$gi1 gi2=$gi2 gi3=$gi3 gn0=$gn0 gn1=$gn1 ng0=$ng0--"; for f in gi0e gi1e gi2e gi3e gn0e gn1e ng0e; do echo "[$f]"; cat "$T/$f"; done; }
ok "sanitize git-ignore：git 仓根扫描跳过 .gitignore 与未写 ignore 的顶层 _tmp 未跟踪含密文件（退出 0），显式传参/未忽略未跟踪/强制跟踪的 _tmp 与非 git 目录仍退 2 报 路径:行号 且不回显原文" $r

# 19) sanitize.py 返工安全回归（F1/F2）：shell 无引号真口令、8～15 位非前缀真口令、注释行私钥头、
#     docs/CHANGELOG/scripts/ci 里的真密钥全部退 2 拦住且不回显原文；shell 表达式与正则模式定义行仍放行
RF1="$T/refix1"; mkdir -p "$RF1"
printf 'export DB_PASSWORD=Sup3rS3cretPass99\nexport API_KEY=MySuperSecretRandomValue42\n' > "$RF1/deploy.sh"
printf 'export API_KEY="$(get_key)"\nexport TOKEN="${MY_TOKEN}"\nPASSWORD=$DB_PASS\nAPI_KEY=prefix"$VAR"\n' > "$RF1/expr.sh"
git init -q "$RF1"; git -C "$RF1" config user.name t; git -C "$RF1" config user.email t@e
git -C "$RF1" add -A; git -C "$RF1" commit -qm shell
python3 "$H/scripts/sanitize.py" scan --root "$RF1" --rev HEAD > "$T/rf1o" 2> "$T/rf1e"; r1=$?
a=0
for spec in 'deploy.sh:1' 'deploy.sh:2'; do has "$(cat "$T/rf1e")" "$spec" || a=1; done
has "$(cat "$T/rf1e")" 'expr.sh' && a=1
! grep -qE 'Sup3rS3cretPass99|MySuperSecretRandomValue42' "$T/rf1e"; b=$?
[ "$r1" = 2 ] && [ "$a" = 0 ] && [ "$b" = 0 ]; r=$?
[ "$r" = 0 ] || { echo "--san-refix1 r1=$r1 a=$a b=$b--"; cat "$T/rf1e"; }
ok "sanitize 返工：deploy.sh 的 export DB_PASSWORD=... / export API_KEY=... 无引号真口令退 2，shell 表达式放行，不回显原文" $r

RF2="$T/refix2"; mkdir -p "$RF2/config" "$RF2/src"
printf 'PASSWORD=Tr0ub4dor&3\nPASSWORD=admin123\n' > "$RF2/config/prod.env"
printf 'password="Tr0ub4dor&3xyz"\ntoken = "authorization"\n' > "$RF2/src/app.py"
printf '{"password": "Tr0ub4dor&3xyz"}\n' > "$RF2/conf.json"
git init -q "$RF2"; git -C "$RF2" config user.name t; git -C "$RF2" config user.email t@e
git -C "$RF2" add -A; git -C "$RF2" commit -qm pw8
python3 "$H/scripts/sanitize.py" scan --root "$RF2" --rev HEAD > "$T/rf2o" 2> "$T/rf2e"; r2=$?
a=0
for spec in 'config/prod.env:1' 'config/prod.env:2' 'src/app.py:1' 'conf.json:1'; do has "$(cat "$T/rf2e")" "$spec" || a=1; done
! has "$(cat "$T/rf2e")" 'src/app.py:2' && ! grep -qE 'Tr0ub4dor|admin123' "$T/rf2e"; b=$?
[ "$r2" = 2 ] && [ "$a" = 0 ] && [ "$b" = 0 ]; r=$?
[ "$r" = 0 ] || { echo "--san-refix2 r2=$r2 a=$a b=$b--"; cat "$T/rf2e"; }
ok "sanitize 返工：8～15 位非前缀真口令（Tr0ub4dor&3 / Tr0ub4dor&3xyz / admin123）在 env/代码/JSON 里退 2，纯单类词 authorization 不误报，不回显原文" $r

RF3="$T/refix3"; mkdir -p "$RF3/src"
printf '# -----BEGIN OPENSSH PRIVATE KEY-----\n' > "$RF3/src/notes.py"
printf 'PATTERNS = [r"-----BEGIN OPENSSH PRIVATE KEY-----"]\n' > "$RF3/src/patterns.py"
printf 'rx = re.compile(r"-----BEGIN OPENSSH PRIVATE KEY-----")\n' > "$RF3/src/compiled.py"
git init -q "$RF3"; git -C "$RF3" config user.name t; git -C "$RF3" config user.email t@e
git -C "$RF3" add -A; git -C "$RF3" commit -qm pkey
git -C "$RF3" add -A >/dev/null 2>&1
python3 "$H/scripts/sanitize.py" scan --root "$RF3" --rev HEAD > "$T/rf3o" 2> "$T/rf3e"; r3=$?
has "$(cat "$T/rf3e")" 'src/notes.py:1'; a=$?
! has "$(cat "$T/rf3e")" 'src/patterns.py' && ! has "$(cat "$T/rf3e")" 'src/compiled.py' && ! grep -qE 'OPENSSH|PRIVATE KEY' "$T/rf3e"; b=$?
[ "$r3" = 2 ] && [ "$a" = 0 ] && [ "$b" = 0 ]; r=$?
[ "$r" = 0 ] || { echo "--san-refix3 r3=$r3 a=$a b=$b--"; cat "$T/rf3e"; }
ok "sanitize 返工：注释行 # -----BEGIN ... PRIVATE KEY----- 退 2 拦下，re.compile / PATTERNS 正则定义行放行，不回显原文" $r

RF4="$T/refix4"; mkdir -p "$RF4/docs" "$RF4/scripts/ci" "$RF4/tests" "$RF4/scripts/selfcheck" "$RF4/.agents/skills/verify-fixture"
printf 'API_KEY="sk-live-RealSecretKey9988776655"\n' > "$RF4/docs/runbook.md"
printf 'API_KEY="sk-live-RealSecretKey9988776655"\n' > "$RF4/scripts/ci/deploy.sh"
printf 'API_KEY="sk-live-RealSecretKey9988776655"\n' > "$RF4/CHANGELOG.md"
printf 'API_KEY="sk-live-RealSecretKey9988776655"\n' > "$RF4/tests/test_fixture.py"
printf 'API_KEY="sk-live-RealSecretKey9988776655"\n' > "$RF4/scripts/selfcheck/fixture.sh"
printf 'API_KEY="sk-live-RealSecretKey9988776655"\n' > "$RF4/.agents/skills/verify-fixture/doc.md"
git init -q "$RF4"; git -C "$RF4" config user.name t; git -C "$RF4" config user.email t@e
git -C "$RF4" add -A; git -C "$RF4" commit -qm skips
python3 "$H/scripts/sanitize.py" scan --root "$RF4" --rev HEAD > "$T/rf4o" 2> "$T/rf4e"; r4=$?
a=0
for spec in 'docs/runbook.md:1' 'scripts/ci/deploy.sh:1' 'CHANGELOG.md:1'; do has "$(cat "$T/rf4e")" "$spec" || a=1; done
for skip in 'tests/test_fixture.py' 'scripts/selfcheck/fixture.sh' '.agents/skills/verify-fixture/doc.md'; do has "$(cat "$T/rf4e")" "$skip" && a=1; done
! grep -qE 'RealSecretKey9988776655|sk-live-' "$T/rf4e"; b=$?
[ "$r4" = 2 ] && [ "$a" = 0 ] && [ "$b" = 0 ]; r=$?
[ "$r" = 0 ] || { echo "--san-refix4 r4=$r4 a=$a b=$b--"; cat "$T/rf4e"; }
ok "sanitize 返工：docs/runbook.md、scripts/ci/deploy.sh、CHANGELOG.md 里的真密钥退 2 拦下，tests/、scripts/selfcheck/、verify-* 夹具仍跳过，不回显原文" $r

# 20) sanitize.py 返工收口（F1/F2）：无扩展名 #!/usr/bin/env bash 脚本、shell 赋值后跟命令/连接符/重定向必须退 2 且不回显原文
RF5="$T/refix5"; mkdir -p "$RF5/bin" "$RF5/scripts"
printf '#!/usr/bin/env bash\nexport DB_PASSWORD=Sup3rS3cretPass99\n' > "$RF5/bin/deploy"
printf '#!/usr/bin/env sh\nexport DB_PASSWORD=Sup3rS3cretPass88\n' > "$RF5/bin/deploy-sh"
printf '#!/usr/bin/env zsh\nexport DB_PASSWORD=Sup3rS3cretPass77\n' > "$RF5/bin/deploy-zsh"
printf '#!/usr/bin/env -S bash\nexport DB_PASSWORD=Sup3rS3cretPass66\n' > "$RF5/bin/deploy-s"
printf 'DB_PASSWORD=Sup3rS3cretPass99 ./run.sh\nexport API_KEY=MySuperSecretRandomValue42 && echo started\nAPI_KEY=Tr0ub4dor99 || true\nAPI_KEY=MySecretVal999 >/dev/null\nAPI_KEY=MySecretVal888&&echo ok\n' > "$RF5/scripts/runs.sh"
git init -q "$RF5"; git -C "$RF5" config user.name t; git -C "$RF5" config user.email t@e
git -C "$RF5" add -A; git -C "$RF5" commit -qm shell-edge
python3 "$H/scripts/sanitize.py" scan --root "$RF5" --rev HEAD > "$T/rf5o" 2> "$T/rf5e"; r5=$?
a=0
for spec in 'bin/deploy:2' 'bin/deploy-sh:2' 'bin/deploy-zsh:2' 'bin/deploy-s:2' 'scripts/runs.sh:1' 'scripts/runs.sh:2' 'scripts/runs.sh:3' 'scripts/runs.sh:4' 'scripts/runs.sh:5'; do has "$(cat "$T/rf5e")" "$spec" || a=1; done
! grep -qE 'Sup3rS3cretPass|MySuperSecretRandomValue42|Tr0ub4dor99|MySecretVal999|MySecretVal888' "$T/rf5e"; b=$?
[ "$r5" = 2 ] && [ "$a" = 0 ] && [ "$b" = 0 ]; r=$?
[ "$r" = 0 ] || { echo "--san-refix5 r5=$r5 a=$a b=$b--"; cat "$T/rf5e"; }
ok "sanitize 返工收口：无扩展名 #!/usr/bin/env bash/sh/zsh/-S bash 脚本与 shell 赋值后跟命令/&&/||/重定向/紧邻连接符全部退 2 拦下，不回显原文" $r

# 21) sanitize.py 第三轮收口（F1/F2/F3）：shell 引号赋值后跟 ./cmd 或紧贴重定向必须退 2 且不回显原文；路径与 <...> 模板占位放行
RF6="$T/refix6"; mkdir -p "$RF6/bin"
cat > "$RF6/deploy.sh" <<'EOS'
DB_PASSWORD="Sup3rS3cretPass99" ./run.sh
DB_PASSWORD='Sup3rS3cretPass99' ./run.sh
API_KEY="Sup3rS3cretPass99">/dev/null
EOS
cat > "$RF6/bin/deploy" <<'EOS'
#!/usr/bin/env bash
DB_PASSWORD="Sup3rS3cretPass99" ./run.sh
DB_PASSWORD='Sup3rS3cretPass99' ./run.sh
API_KEY="Sup3rS3cretPass99">/dev/null
EOS
RF6P="$T/refix6pos"; mkdir -p "$RF6P"
cat > "$RF6P/config.py" <<'EOS'
DEFAULT_TOKEN = "~/.config/codeup/token"
{"response_token": "sha256=<base64>"}
EOS
git init -q "$RF6"; git -C "$RF6" config user.name t; git -C "$RF6" config user.email t@e
git -C "$RF6" add -A; git -C "$RF6" commit -qm quoted-shell
git init -q "$RF6P"; git -C "$RF6P" config user.name t; git -C "$RF6P" config user.email t@e
git -C "$RF6P" add -A; git -C "$RF6P" commit -qm path-placeholder
python3 "$H/scripts/sanitize.py" scan --root "$RF6" --rev HEAD > "$T/rf6o" 2> "$T/rf6e"; r6=$?
python3 "$H/scripts/sanitize.py" scan --root "$RF6P" --rev HEAD > "$T/rf6po" 2> "$T/rf6pe"; p6=$?
a=0
for spec in 'deploy.sh:1' 'deploy.sh:2' 'deploy.sh:3' 'bin/deploy:2' 'bin/deploy:3' 'bin/deploy:4'; do has "$(cat "$T/rf6e")" "$spec" || a=1; done
! grep -qE 'Sup3rS3cretPass' "$T/rf6e"; b=$?
[ "$r6" = 2 ] && [ "$a" = 0 ] && [ "$b" = 0 ] && [ "$p6" = 0 ] && [ ! -s "$T/rf6pe" ]; r=$?
[ "$r" = 0 ] || { echo "--san-refix6 r6=$r6 a=$a b=$b p6=$p6--"; cat "$T/rf6e" "$T/rf6pe"; }
ok "sanitize 第三轮收口：.sh 与无扩展名 bash 脚本里引号口令赋值后跟 ./run.sh 或紧贴重定向退 2 拦下，路径与 <...> 模板占位放行退 0，不回显原文" $r

# 22) sanitize.py 第四轮收口（F1/F2）：shell 引号赋值彻底去掉 after 白名单，闭合引号后跟 @/_/数字重定向/$/字母仍必拦；
#     外层字符串闭合引号不误报（代码表达式放行），JSON 双引号键值仍拦
RF7="$T/refix7"; mkdir -p "$RF7/bin"
cat > "$RF7/deploy.sh" <<'EOS'
DB_PASSWORD="Sup3rS3cretPass99"@db.internal
DB_PASSWORD="Sup3rS3cretPass99"2>/dev/null
DB_PASSWORD='Sup3rS3cretPass99'_prod
DB_PASSWORD="Sup3rS3cretPass99"$EXTRA
DB_PASSWORD="Sup3rS3cretPass99"tail
EOS
cat > "$RF7/bin/deploy" <<'EOS'
#!/usr/bin/env bash
DB_PASSWORD="Sup3rS3cretPass99"@db.internal
DB_PASSWORD="Sup3rS3cretPass99"2>/dev/null
DB_PASSWORD='Sup3rS3cretPass99'_prod
DB_PASSWORD="Sup3rS3cretPass99"$EXTRA
DB_PASSWORD="Sup3rS3cretPass99"tail
EOS
RF7P="$T/refix7pos"; mkdir -p "$RF7P"
cat > "$RF7P/expr.py" <<'EOS'
tok="FAC_RUN_TOKEN="+sys.argv[1]
tok="FAC_RUN_TOKEN="+foo("Sup3rS3cretPass99")
EOS
RF7J="$T/refix7json"; mkdir -p "$RF7J"
printf '{"api_key": "Sup3rS3cretPass99"}\n' > "$RF7J/conf.json"
git init -q "$RF7"; git -C "$RF7" config user.name t; git -C "$RF7" config user.email t@e
git -C "$RF7" add -A; git -C "$RF7" commit -qm quoted-tail
git init -q "$RF7P"; git -C "$RF7P" config user.name t; git -C "$RF7P" config user.email t@e
git -C "$RF7P" add -A; git -C "$RF7P" commit -qm quoted-expr
git init -q "$RF7J"; git -C "$RF7J" config user.name t; git -C "$RF7J" config user.email t@e
git -C "$RF7J" add -A; git -C "$RF7J" commit -qm json-quoted
python3 "$H/scripts/sanitize.py" scan --root "$RF7" --rev HEAD > "$T/rf7o" 2> "$T/rf7e"; r7=$?
python3 "$H/scripts/sanitize.py" scan --root "$RF7P" --rev HEAD > "$T/rf7po" 2> "$T/rf7pe"; p7=$?
python3 "$H/scripts/sanitize.py" scan --root "$RF7J" --rev HEAD > "$T/rf7jo" 2> "$T/rf7je"; j7=$?
a=0
for spec in 'deploy.sh:1' 'deploy.sh:2' 'deploy.sh:3' 'deploy.sh:4' 'deploy.sh:5' 'bin/deploy:2' 'bin/deploy:3' 'bin/deploy:4' 'bin/deploy:5' 'bin/deploy:6'; do has "$(cat "$T/rf7e")" "$spec" || a=1; done
has "$(cat "$T/rf7je")" 'conf.json:1' || a=1
! grep -qE 'Sup3rS3cretPass' "$T/rf7o" "$T/rf7e" "$T/rf7po" "$T/rf7pe" "$T/rf7jo" "$T/rf7je"; b=$?
[ "$r7" = 2 ] && [ "$a" = 0 ] && [ "$b" = 0 ] && [ "$p7" = 0 ] && [ ! -s "$T/rf7pe" ] && [ "$j7" = 2 ]; r=$?
[ "$r" = 0 ] || { echo "--san-refix7 r7=$r7 a=$a b=$b p7=$p7 j7=$j7--"; cat "$T/rf7e" "$T/rf7pe" "$T/rf7je"; }
ok "sanitize 第四轮收口：.sh 与无扩展名 bash 脚本里引号口令赋值后跟 @/_/2>/dev/null/$/tail 全退 2 拦下，外层字符串闭合引号表达式退 0 不误报，JSON 双引号确值仍退 2 拦下，不回显原文" $r

# 23) issue #102 脱敏精准度与 worktree 白名单回退：常量名/键名/i18n/UA/data-cf-beacon 不误报；
#     高熵/hex/前缀密钥/私钥头/URL 凭据严拦且不回显；旧 worktree 合并读主检出与基线分支 .factory/sanitize-allow
P102="$T/p102pos"; mkdir -p "$P102"
cat > "$P102/consts.py" <<'EOP102'
ENV_HOOK_TOKEN = "APP_HOOK_TOKEN"
PROBE_NAME_NPM_PREFIX = "npm_prefix_g"
CSS_VAR = "color-brand-primary"
CSS_TOKEN = "color-brand-primary"
i18n_key = "auth.token.invalid"
MSG_KEY = "auth.token.expired"
UA_TOKEN = "Googlebot/2.1"
UA_OTHER = "Mozilla/5.0"
UA_WEBKIT = "AppleWebKit/537.36"
UA_BING = "Bingbot/2.0"
api_key_missing = "api_key_missing"
v1_api_token_key = "v1_api_token_key"
SENTINEL_TOKEN = "[[CW_UNREFRESHED_PAGE_SENTINEL]]"
SENTINEL_TOKEN = "{{PLACEHOLDER_AUTH_TOKEN}}"
SENTINEL_TOKEN = "<API_TOKEN_PLACEHOLDER>"
SENTINEL_TOKEN = "[[YOUR_API_KEY_HERE]]"
SENTINEL_TOKEN = "<DUMMY_ACCESS_KEY>"
SENTINEL_TOKEN = "<<DUMMY_ACCESS_KEY>>"
EOP102
# v017 巡厂误报：业务代码里对称包一层的全大写占位外壳（[[..]] / {{..}} / <..>）不是密钥，代码与 shell 赋值都退 0
cat > "$P102/sentinel.sh" <<'EOS102'
#!/usr/bin/env bash
export SENTINEL_TOKEN="[[CW_UNREFRESHED_PAGE_SENTINEL]]"
EOS102
cat > "$P102/beacon.html" <<'EOB102'
<script defer src="https://static.cloudflareinsights.com/beacon.min.js" data-cf-beacon='{"token": "0123456789abcdef0123456789abcdef"}'></script>
EOB102
python3 "$H/scripts/sanitize.py" scan --root "$P102" > "$T/p102po" 2> "$T/p102pe"; p102=$?
[ "$p102" = 0 ] && [ ! -s "$T/p102pe" ]; r=$?
[ "$r" = 0 ] || { echo "--p102pos rc=$p102--"; cat "$T/p102pe"; }
ok "issue #102 常量/键名/i18n/UA/data-cf-beacon：全大写环境变量名、npm_ 低熵前缀常量、小写连字符/点分键名、爬虫 UA、公开客户端分析标签、对称包一层的 [[..]]/{{..}}/<..> 全大写占位外壳（代码与 shell 赋值）退 0 不误报" $r

P102N="$T/p102neg"; mkdir -p "$P102N"
printf '%s\n' \
  'API_KEY = "aB9xK2mP7qR4zL8n"' \
  'SECRET_TOKEN = "9f86d081884c7d659a2feaa0c55ad015"' \
  'TOKEN = "sk-live-realKey987654321"' \
  'API_KEY = "SecretPass123!"' \
  'API_KEY = "my-secret-8f9a2c4e1b"' \
  'API_KEY = "AbCdEfGh12345678"' \
  '-----BEGIN RSA PRIVATE KEY-----' \
  'DATABASE_URL = "postgres://admin:ProdP4ssw0rd99!@db.example.com/app"' \
  'TOKEN = "ok_live_abcdefgh12345678"' > "$P102N/leak.py"
printf 'TOKEN = "%s%s"\n' 'ghp_' 'RealTokenAbCdEfGhIjKlMnOpQrStUv' >> "$P102N/leak.py"
cat > "$P102N/beaconbad.html" <<'EOBBAD'
<script data-cf-beacon='{"token": "0123456789abcdef0123456789abcdef"}' data-x="sk-live-realKey987654321"></script>
<script data-cf-beacon='{"token": "x"}'></script> -----BEGIN RSA PRIVATE KEY-----
EOBBAD
cat > "$P102N/beacon_smuggle.txt" <<'EOBSMUG'
API_KEY="aB9xK2mP7qR4zL8n" # data-cf-beacon
PASSWORD="Tr0ub4dor&3xyz" # data-cf-beacon
<script data-cf-beacon='{"token": "0123456789abcdef0123456789abcdef"}'></script> const API_KEY = "aB9xK2mP7qR4zL8n"
EOBSMUG
printf '%s\n' \
  'API_KEY="aB9xK2mP7qR4zL8n/1.2.3"' \
  'TOKEN="xK9mP2qR7zL4nW8v/2.0"' \
  'API_KEY="AbCdEfGhIjKlMnOp/1.2.3"' > "$P102N/ua_leak.py"
# v017 占位外壳只认对称一层且壳里是带元音的全大写常量名：真实前缀、无下划线高熵、含数字、壳不对称、混大小写照样拦（负向核对：把壳里放宽到任意字符，这五行漏放，红）
# 返工 F1：包壳分支收紧后，随机全大写高熵串包一层壳不算占位，夹带占位词也不放行（负向核对：包壳的退回只看含元音，后两行漏放，红）
cat > "$P102N/sentinel_wrap.py" <<'EOSW102'
SENTINEL_TOKEN = "[[sk-live-AbCd1234EfGh5678]]"
SENTINEL_TOKEN = "[[XKPQWRTMNVBZLQ]]"
SENTINEL_TOKEN = "[[CW_A9B8C7D6E5]]"
SENTINEL_TOKEN = "[[FOO_BAR]"
SENTINEL_TOKEN = "[[sk_live_AbCd1234EfGh]]"
SENTINEL_TOKEN = "[[BGFMDEGC_UHRUUTNS]]"
SENTINEL_TOKEN = "[[PLACEHOLDER_BGFMDEGC_UHRUUTNS]]"
EOSW102
python3 "$H/scripts/sanitize.py" scan --root "$P102N" > "$T/p102no" 2> "$T/p102ne"; n102=$?
a=0
for spec in 'leak.py:1:' 'leak.py:2:' 'leak.py:3:' 'leak.py:4:' 'leak.py:5:' 'leak.py:6:' 'leak.py:7:' 'leak.py:8:' 'leak.py:9:' 'leak.py:10:' 'beaconbad.html:1:' 'beaconbad.html:2:' 'beacon_smuggle.txt:1:' 'beacon_smuggle.txt:2:' 'beacon_smuggle.txt:3:' 'ua_leak.py:1:' 'ua_leak.py:2:' 'ua_leak.py:3:' 'sentinel_wrap.py:1:' 'sentinel_wrap.py:2:' 'sentinel_wrap.py:3:' 'sentinel_wrap.py:4:' 'sentinel_wrap.py:5:' 'sentinel_wrap.py:6:' 'sentinel_wrap.py:7:'; do has "$(cat "$T/p102ne")" "$spec" || a=1; done
! grep -qE 'aB9xK2mP7qR4zL8n|9f86d081884c7d659a2feaa0c55ad015|sk-live-realKey|RealTokenAbCdEfGhIjKlMnOpQrStUv|SecretPass123|my-secret-8f9a2c4e1b|AbCdEfGh12345678|ProdP4ssw0rd99|ok_live_abcdefgh12345678|BEGIN RSA|Tr0ub4dor&3xyz|xK9mP2qR7zL4nW8v|AbCdEfGhIjKlMnOp|sk-live-AbCd1234EfGh5678|XKPQWRTMNVBZLQ|CW_A9B8C7D6E5|sk_live_AbCd1234EfGh|BGFMDEGC_UHRUUTNS' "$T/p102ne"; b=$?
[ "$n102" = 2 ] && [ "$a" = 0 ] && [ "$b" = 0 ]; r=$?
[ "$r" = 0 ] || { echo "--p102neg rc=$n102 a=$a b=$b--"; cat "$T/p102ne"; }
ok "issue #102 负向严拦：高熵混合密钥、16+ 位 hex、sk-/ghp_（动态拼接）/ok_live_ 前缀、混合口令、私钥头、URL userinfo 凭据全退 2 逐行报出且不回显原文；data-cf-beacon 同行夹带前缀/私钥头/赋值、高熵 UA 串均拦；包壳值里真实前缀/无下划线高熵/含数字/壳不对称/混大小写照拦，包壳的随机全大写高熵串与夹带占位词的照样拦" $r
# v017 返工 F1：包壳的随机全大写高熵串不算占位——固定种子造 20 个 8+8 串，_secret_value 全部判为密钥（修前 13 个漏放）；
# 任务书点名的合法占位照旧认，双尖括号按多层不认
python3 - "$H" > "$T/p102rnd" 2>&1 <<'PYW102'
import random, sys
sys.path.insert(0, sys.argv[1] + "/scripts")
import sanitize
rnd = random.Random(20261230)
esc = 0
for _ in range(20):
    inner = "".join(rnd.choice("ABCDEFGHIJKLMNOPQRSTUVWXYZ") for _ in range(8)) + "_" + "".join(rnd.choice("ABCDEFGHIJKLMNOPQRSTUVWXYZ") for _ in range(8))
    if sanitize._secret_value("[[%s]]" % inner) is not True:
        esc += 1
legit = ["[[CW_UNREFRESHED_PAGE_SENTINEL]]", "{{PLACEHOLDER_AUTH_TOKEN}}", "<API_TOKEN_PLACEHOLDER>", "[[YOUR_API_KEY_HERE]]", "<DUMMY_ACCESS_KEY>"]
mis = sum(1 for v in legit if sanitize._is_upper_const_name(v) is not True)
mis += sanitize._is_upper_const_name("<<DUMMY_ACCESS_KEY>>") is not False
print(esc, mis)
PYW102
[ "$(cat "$T/p102rnd")" = "0 0" ]; r=$?
[ "$r" = 0 ] || { echo "--p102rnd--"; cat "$T/p102rnd"; }
ok "issue #102 包壳高熵串：固定种子 20 个随机全大写 8+8 包壳串 _secret_value 全部判为密钥无一漏放；带占位词的可读占位照旧认，双尖括号按多层不认" $r
# v0.17 红队 T02：壳里夹了小写/数字高熵段、又带个占位词的包壳值（[[FAKE_API_KEY_<32 位 hex>]]、[[PLACEHOLDER_<随机串>]]、[[EXAMPLE_sk_live_…]]）
# 以前因为 FAKE/PLACEHOLDER/EXAMPLE 是占位词直接放行；现在先查壳里有没有密钥段，命中就拦，可读的包壳占位照旧退 0
# （负向核对：把 _secret_value 里 _wrap_carries_secret 那两行拿掉，头三条漏放、scan 退 0，红）
mkdir -p "$T/p102t02"
printf 'API_KEY = "[[FAKE_API_KEY_9f8e7d6c5b4a39281706f5e4d3c2b1a0]]"\nTOKEN = "[[PLACEHOLDER_Zx9Qp2Lm7Rt4Vw8Ks3Nc6Hf1Jd5Bg0]]"\nSECRET = "[[EXAMPLE_sk_live_9a8b7c6d5e4f3a2b1c0d]]"\n' > "$T/p102t02/leak.py"
printf 'API_KEY = "<your-api-key>"\nTOKEN = "[[your_token_here]]"\nSECRET = "{{example_secret}}"\nKEY = "[[YOUR_API_KEY]]"\n' > "$T/p102t02/ok.py"
python3 - "$H" > "$T/p102t02r" 2>&1 <<'PYT02'
import sys
sys.path.insert(0, sys.argv[1] + "/scripts")
import sanitize
bad = ["[[FAKE_API_KEY_9f8e7d6c5b4a39281706f5e4d3c2b1a0]]", "[[PLACEHOLDER_Zx9Qp2Lm7Rt4Vw8Ks3Nc6Hf1Jd5Bg0]]", "[[EXAMPLE_sk_live_9a8b7c6d5e4f3a2b1c0d]]"]
good = ["<your-api-key>", "[[your_token_here]]", "{{example_secret}}", "[[YOUR_API_KEY]]"]
print(sum(sanitize._secret_value(v) is not True for v in bad), sum(sanitize._secret_value(v) is not False for v in good))
PYT02
python3 "$H/scripts/sanitize.py" scan --root "$T/p102t02" > "$T/p102t02o" 2> "$T/p102t02e"; t02rc=$?
[ "$(cat "$T/p102t02r")" = "0 0" ] && [ "$t02rc" = 2 ] && has "$(cat "$T/p102t02e")" 'leak.py:1:' && has "$(cat "$T/p102t02e")" 'leak.py:2:' && has "$(cat "$T/p102t02e")" 'leak.py:3:' && ! has "$(cat "$T/p102t02e")" 'ok.py' && ! grep -qE '9f8e7d6c5b4a39281706f5e4d3c2b1a0|Zx9Qp2Lm7Rt4Vw8Ks3Nc6Hf1Jd5Bg0|9a8b7c6d5e4f3a2b1c0d' "$T/p102t02e"; r=$?
[ "$r" = 0 ] || { echo "--p102t02 rc=$t02rc $(cat "$T/p102t02r")--"; cat "$T/p102t02e"; }
rm -rf "$T/p102t02"
ok "issue #102 包壳夹带密钥段（红队 T02）：[[FAKE_API_KEY_<hex>]]、[[PLACEHOLDER_<随机串>]]、[[EXAMPLE_sk_live_…]] _secret_value 判为密钥、scan 退 2 逐行报出且不回显原文，不再因壳里带占位词放行；<your-api-key>、[[your_token_here]]、{{example_secret}}、[[YOUR_API_KEY]] 照旧放行" "$r"

WT102="$T/p102wt"; mkdir -p "$WT102"; git init -q -b main "$WT102"; git -C "$WT102" config user.name t; git -C "$WT102" config user.email t@e
printf 'API_KEY = "aB9xK2mP7qR4zL8n"\n' > "$WT102/hit.py"
echo ok > "$WT102/clean.txt"
git -C "$WT102" add -A; git -C "$WT102" commit -qm old
OLD102="$(git -C "$WT102" rev-parse HEAD)"
WT102W="$WT102/_tmp/wt-old"; git -C "$WT102" worktree add -q -b old-wt "$WT102W" "$OLD102"
python3 "$H/scripts/sanitize.py" scan --root "$WT102W" --rev "$OLD102" > "$T/p102w0o" 2> "$T/p102w0e"; w0=$?
[ "$w0" = 2 ] && has "$(cat "$T/p102w0e")" 'hit.py:1'; w0ok=$?
mkdir -p "$WT102/.factory"; printf 'hit.py\n' > "$WT102/.factory/sanitize-allow"
[ "$(git -C "$WT102W" rev-parse HEAD)" = "$OLD102" ] && ! git -C "$WT102" cat-file -e "$OLD102:.factory/sanitize-allow" 2>/dev/null && [ -z "$(git -C "$WT102W" status --porcelain)" ]; w1=$?
python3 "$H/scripts/sanitize.py" scan --root "$WT102W" --rev "$OLD102" > "$T/p102w1o" 2> "$T/p102w1e"; w1rc=$?
[ "$w1rc" = 0 ] && [ ! -s "$T/p102w1e" ]; w2=$?
printf 'SECRET_TOKEN = "9f86d081884c7d659a2feaa0c55ad015"\n' > "$WT102W/other.py"
git -C "$WT102W" add other.py; git -C "$WT102W" commit -qm other
NEW102="$(git -C "$WT102W" rev-parse HEAD)"
python3 "$H/scripts/sanitize.py" scan --root "$WT102W" --rev "$NEW102" > "$T/p102w2o" 2> "$T/p102w2e"; w3rc=$?
[ "$w3rc" = 2 ] && has "$(cat "$T/p102w2e")" 'other.py:1' && ! has "$(cat "$T/p102w2e")" 'hit.py' && ! grep -q '9f86d081884c7d659a2feaa0c55ad015' "$T/p102w2e"; w3=$?
OR102="$T/p102orig"; mkdir -p "$OR102"; git init -q -b main "$OR102"; git -C "$OR102" config user.name t; git -C "$OR102" config user.email t@e
printf 'API_KEY = "aB9xK2mP7qR4zL8n"\n' > "$OR102/hit.py"; git -C "$OR102" add hit.py; git -C "$OR102" commit -qm old
OLDOR="$(git -C "$OR102" rev-parse HEAD)"
OR102W="$OR102/_tmp/wt-old"; git -C "$OR102" worktree add -q -b old-wt "$OR102W" "$OLDOR"
git init -q --bare "$T/p102origin.git"
git -C "$OR102" remote add origin "$T/p102origin.git"
git -C "$OR102" push -q origin main:refs/heads/main
ORCL="$T/p102clone"; git clone -q "$T/p102origin.git" "$ORCL" 2>/dev/null; git -C "$ORCL" config user.name t; git -C "$ORCL" config user.email t@e
mkdir -p "$ORCL/.factory"; printf 'hit.py\n' > "$ORCL/.factory/sanitize-allow"
git -C "$ORCL" add .factory/sanitize-allow; git -C "$ORCL" commit -qm allow
git -C "$ORCL" push -q origin HEAD:refs/heads/main
git -C "$OR102" fetch -q origin
python3 "$H/scripts/sanitize.py" scan --root "$OR102W" --rev "$OLDOR" > "$T/p102o0" 2> "$T/p102o0e"; orc=$?
[ "$orc" = 0 ] && [ ! -s "$T/p102o0e" ]; w4=$?
[ "$w0ok$w1$w2$w3$w4" = 00000 ]; r=$?
[ "$r" = 0 ] || { echo "--p102wt w0=$w0($w0ok) w1=$w1 w2=$w2(rc$w1rc) w3=$w3(rc$w3rc) w4=$w4(rc$orc)--"; cat "$T/p102w0e" "$T/p102w1e" "$T/p102w2e" "$T/p102o0e" 2>/dev/null; }
ok "issue #102 worktree 白名单回退：旧 worktree/旧提交初始退 2，主检出新增 .factory/sanitize-allow（旧树和旧提交不动）后旧 worktree --rev 旧提交退 0；白名单外敏感文件仍退 2；origin/main 基线白名单也能回退读到" $r

# 23b) issue #102 返工 F3：.factory/no-ship 只读当前 root/rev（旧 worktree 对旧提交建快照不受主检出/基线清单串改），
#      root 本地清单与显式 --manifest 仍照常生效；.factory/sanitize-allow 的主检出+基线回退保持见上一段
MF102="$T/p102mf"; mkdir -p "$MF102"; git init -q -b main "$MF102"; git -C "$MF102" config user.name t; git -C "$MF102" config user.email t@e
echo keep > "$MF102/keep.txt"; git -C "$MF102" add keep.txt; git -C "$MF102" commit -qm old
MFOLD="$(git -C "$MF102" rev-parse HEAD)"
MF102W="$MF102/_tmp/wt-old"; git -C "$MF102" worktree add -q -b old-wt "$MF102W" "$MFOLD"
git init -q --bare "$T/p102mf-origin.git"
git -C "$MF102" remote add origin "$T/p102mf-origin.git"
git -C "$MF102" push -q origin main:refs/heads/main
snaphas() {  # $1=根 $2=提交 $3=文件名：0 快照有该文件，1 快照无该文件，2 快照命令失败
  local rc names
  python3 "$H/scripts/sanitize.py" snapshot --root "$1" --rev "$2" > "$T/p102mf.sha" 2> "$T/p102mf.err"; rc=$?
  [ "$rc" = 0 ] || return 2
  names="$(git -C "$MF102" ls-tree -r --name-only "$(cat "$T/p102mf.sha")" 2>/dev/null)"
  has "$names" "$3"
}
snaphas "$MF102W" "$MFOLD" keep.txt; m0=$?
mkdir -p "$MF102/.factory"; printf 'keep.txt\n' > "$MF102/.factory/no-ship"
snaphas "$MF102W" "$MFOLD" keep.txt; m1=$?
git -C "$MF102" add .factory/no-ship; git -C "$MF102" commit -qm manifest
git -C "$MF102" push -q origin main:refs/heads/main
git -C "$MF102" fetch -q origin
rm -f "$MF102/.factory/no-ship"
snaphas "$MF102W" "$MFOLD" keep.txt; m2=$?
mkdir -p "$MF102W/.factory"; printf 'keep.txt\n' > "$MF102W/.factory/no-ship"
snaphas "$MF102W" "$MFOLD" keep.txt; m3=$?
[ "$m3" = 1 ]; m3n=$?
rm -f "$MF102W/.factory/no-ship"
python3 "$H/scripts/sanitize.py" check-manifest --root "$MF102W" --rev "$MFOLD" > "$T/p102cm0" 2> "$T/p102cm0e"; cm0=$?
[ "$cm0" = 0 ] && [ ! -s "$T/p102cm0" ]; m4=$?
printf 'keep.txt\n' > "$T/p102man.txt"
python3 "$H/scripts/sanitize.py" check-manifest --root "$MF102W" --rev "$MFOLD" --manifest "$T/p102man.txt" > "$T/p102cm1" 2> "$T/p102cm1e"; cm1=$?
[ "$cm1" = 0 ] && grep -qxF -- 'keep.txt' "$T/p102cm1"; m5=$?
[ "$m0$m1$m2$m3n$m4$m5" = 000000 ]; r=$?
[ "$r" = 0 ] || { echo "--p102mf m0=$m0 m1=$m1 m2=$m2 m3=$m3($m3n) m4=$m4 cm0=$cm0 m5=$m5 cm1=$cm1--"; cat "$T/p102mf.err" "$T/p102cm0e" "$T/p102cm1e" 2>/dev/null; }
ok "issue #102 F3 清单口径：.factory/no-ship 只读当前 root/rev，旧 worktree 对旧提交建快照不受主检出本地清单及 origin/main 基线清单串改；root 本地清单、显式 --manifest 与 check-manifest 仍生效" $r

# 24) issue #102 第三轮换层收口（F1～F5）：UA 改为已知产品名白名单 + 任意多段版本号；data-cf-beacon 改为 json.loads 结构校验，仅放行纯公开 beacon JSON；
#     白名单外随机/大小写 UA 串与 beacon 夹带真密钥严拦；行号断言带冒号边界防 leak.py:1 命中 leak.py:10
PFX_POS="$T/p102fixpos"; mkdir -p "$PFX_POS"
cat > "$PFX_POS/ua.py" <<'EOPFXPOS'
API_KEY = "Chrome/120.0.0.0"
API_KEY = "Edg/120.0.0.0"
API_KEY = "OPR/105.0.0.0"
API_KEY = "Mozilla/5.0"
API_KEY = "Googlebot/2.1"
EOPFXPOS
cat > "$PFX_POS/beacon.html" <<'EOPFXPOSB'
<script defer src="https://static.cloudflareinsights.com/beacon.min.js" data-cf-beacon='{"token": "0123456789abcdef0123456789abcdef"}'></script>
<script data-cf-beacon='{"token": "0123456789abcdef0123456789abcdef", "spa": false}'></script>
EOPFXPOSB
python3 "$H/scripts/sanitize.py" scan --root "$PFX_POS" > "$T/pfxpo" 2> "$T/pfxpe"; pfxp=$?
[ "$pfxp" = 0 ] && [ ! -s "$T/pfxpe" ]; pr=$?

PFX_NEG="$T/p102fixneg"; mkdir -p "$PFX_NEG"
cat > "$PFX_NEG/ua_leak.py" <<'EOPFXNEG'
API_KEY="XQZKPVMBWRTYNLHF/1.2.3"
PASSWORD="xmrktvpzlswndb/1.2.3"
PASSWORD="xmrktvpZlswNdb/1.2.3"
API_KEY="aB9xK2mP7qR4zL8n/1.2.3"
EOPFXNEG
cat > "$PFX_NEG/beacon_bad.html" <<'EOPFXNEGB'
<script data-cf-beacon='{"token":"0123456789abcdef0123456789abcdef","api_key":"aB9xK2mP7qR4zL8n"}'></script>
EOPFXNEGB
cat > "$PFX_NEG/beacon_ext.txt" <<'EOPFXNEGE'
<script data-cf-beacon='{"token": "0123456789abcdef0123456789abcdef"}'></script> const API_KEY = "aB9xK2mP7qR4zL8n"
EOPFXNEGE
cat > "$PFX_NEG/beacon_broken.html" <<'EOPFXNEGBR'
<script data-cf-beacon='{"token":"0123456789abcdef0123456789abcdef",, "api_key":"aB9xK2mP7qR4zL8n"}'></script>
EOPFXNEGBR
python3 "$H/scripts/sanitize.py" scan --root "$PFX_NEG" > "$T/pfxno" 2> "$T/pfxne"; pfxn=$?
a=0
for spec in 'ua_leak.py:1:' 'ua_leak.py:2:' 'ua_leak.py:3:' 'ua_leak.py:4:' 'beacon_bad.html:1:' 'beacon_ext.txt:1:' 'beacon_broken.html:1:'; do has "$(cat "$T/pfxne")" "$spec" || a=1; done
! grep -qE 'XQZKPVMBWRTYNLHF|xmrktvpzlswndb|xmrktvpZlswNdb|aB9xK2mP7qR4zL8n' "$T/pfxne"; b=$?
[ "$pfxn" = 2 ] && [ "$a" = 0 ] && [ "$b" = 0 ]; nr=$?
[ "$pr$nr" = 00 ]; r=$?
[ "$r" = 0 ] || { echo "--p102fix pos=$pfxp neg=$pfxn a=$a b=$b--"; cat "$T/pfxpe" "$T/pfxne"; }
ok "issue #102 第三轮换层收口：已知 UA 产品名（Chrome/Edg/OPR/Mozilla/Googlebot）与纯公开 data-cf-beacon（含 spa=false）退 0 放行；白名单外随机/大小写 UA 串、beacon 内夹带 api_key、JSON 损坏、beacon 同行外部夹带真密钥全退 2 精确报行号且不回显原文" $r

# 25) issue #102 第四轮闭式收口（F1～F4）：常见客户端 UA 白名单放行、随机 UA 严拦；
#     常量/键名严格闭式规则（禁数字/禁混用分隔符/长辅音段）；跨行 data-cf-beacon 放行与夹带拦截且行号精确；
#     scan --root 路径不存在退出 2 并报中文错误
R4F1P="$T/r4f1pos"; mkdir -p "$R4F1P"
cat > "$R4F1P/ua.py" <<'EOR4F1P'
API_KEY = "python-requests/2.31.0"
API_KEY = "Go-http-client/1.1"
API_KEY = "okhttp/4.9.3"
API_KEY = "PostmanRuntime/7.36.0"
API_KEY = "Dalvik/2.1.0"
API_KEY = "node-fetch/1.0"
API_KEY = "Apache-HttpClient/4.5.13"
API_KEY = "undici/5.28.0"
API_KEY = "libwww-perl/6.72"
API_KEY = "Chrome/120.0.0.0"
API_KEY = "python-httpx/0.25.0"
API_KEY = "aiohttp/3.8.5"
API_KEY = "SemrushBot/7~bl"
API_KEY = "MJ12bot/v1.4.8"
EOR4F1P
python3 "$H/scripts/sanitize.py" scan --root "$R4F1P" > "$T/r4f1po" 2> "$T/r4f1pe"; r4f1p=$?
R4F1N="$T/r4f1neg"; mkdir -p "$R4F1N"
cat > "$R4F1N/ua_bad.py" <<'EOR4F1N'
API_KEY="XQZKPVMBWRTYNLHF/1.2.3"
PASSWORD="xmrktvpzlswndb/1.2.3"
EOR4F1N
python3 "$H/scripts/sanitize.py" scan --root "$R4F1N" > "$T/r4f1no" 2> "$T/r4f1ne"; r4f1n=$?
a=0
for spec in 'ua_bad.py:1:' 'ua_bad.py:2:'; do has "$(cat "$T/r4f1ne")" "$spec" || a=1; done
! grep -qE 'XQZKPVMBWRTYNLHF|xmrktvpzlswndb' "$T/r4f1po" "$T/r4f1pe" "$T/r4f1no" "$T/r4f1ne"; b=$?
[ "$r4f1p" = 0 ] && [ ! -s "$T/r4f1pe" ] && [ "$r4f1n" = 2 ] && [ "$a" = 0 ] && [ "$b" = 0 ]; r=$?
[ "$r" = 0 ] || { echo "--r4f1 pos=$r4f1p neg=$r4f1n a=$a b=$b--"; cat "$T/r4f1pe" "$T/r4f1ne"; }
ok "issue #102 第四轮 F1 UA 白名单：python-requests/Go-http-client/okhttp/PostmanRuntime/Dalvik/node-fetch/Apache-HttpClient/undici/libwww-perl 与 Chrome 等退 0 放行；白名单外随机串退 2 拦下且不回显原文" $r

R4F2P="$T/r4f2pos"; mkdir -p "$R4F2P"
cat > "$R4F2P/const_ok.py" <<'EOR4F2P'
ENV_HOOK_TOKEN = "APP_HOOK_TOKEN"
API_KEY = "OPENAI_API_KEY"
PROBE_NAME_NPM_PREFIX = "npm_prefix_g"
CSS_VAR = "color-brand-primary"
i18n_key = "auth.token.invalid"
EOR4F2P
python3 "$H/scripts/sanitize.py" scan --root "$R4F2P" > "$T/r4f2po" 2> "$T/r4f2pe"; r4f2p=$?
R4F2N="$T/r4f2neg"; mkdir -p "$R4F2N"
cat > "$R4F2N/const_bad.py" <<'EOR4F2N'
API_KEY = "XQZKPVMBWRTYNLHF1"
API_KEY = "XQZKPVMBWRTYNLHF_2024"
API_KEY = "SECRET1234"
API_KEY = "ADMIN_PASSWORD1"
API_KEY = "prod.password99"
API_KEY = "my.secret12"
API_KEY = "npm_abc.def"
EOR4F2N
python3 "$H/scripts/sanitize.py" scan --root "$R4F2N" > "$T/r4f2no" 2> "$T/r4f2ne"; r4f2n=$?
a=0
for spec in 'const_bad.py:1:' 'const_bad.py:2:' 'const_bad.py:3:' 'const_bad.py:4:' 'const_bad.py:5:' 'const_bad.py:6:' 'const_bad.py:7:'; do has "$(cat "$T/r4f2ne")" "$spec" || a=1; done
! grep -qE 'XQZKPVMBWRTYNLHF1|XQZKPVMBWRTYNLHF_2024|SECRET1234|ADMIN_PASSWORD1|prod\.password99|my\.secret12|npm_abc\.def' "$T/r4f2po" "$T/r4f2pe" "$T/r4f2no" "$T/r4f2ne"; b=$?
[ "$r4f2p" = 0 ] && [ ! -s "$T/r4f2pe" ] && [ "$r4f2n" = 2 ] && [ "$a" = 0 ] && [ "$b" = 0 ]; r=$?
[ "$r" = 0 ] || { echo "--r4f2 pos=$r4f2p neg=$r4f2n a=$a b=$b--"; cat "$T/r4f2pe" "$T/r4f2ne"; }
ok "issue #102 第四轮 F2 常量/键名闭式规则：APP_HOOK_TOKEN/OPENAI_API_KEY/npm_prefix_g/color-brand-primary/auth.token.invalid 退 0；带数字、混用分隔符、随机长串 XQZKPVMBWRTYNLHF1/…_2024/SECRET1234/ADMIN_PASSWORD1/prod.password99/my.secret12/npm_abc.def 退 2 逐行报出且不回显原文" $r

R4F3P="$T/r4f3pos"; mkdir -p "$R4F3P"
cat > "$R4F3P/beacon.html" <<'EOR4F3P'
<script defer src="https://static.cloudflareinsights.com/beacon.min.js" data-cf-beacon='{"token": "0123456789abcdef0123456789abcdef"}'></script>
<script defer src="https://static.cloudflareinsights.com/beacon.min.js" data-cf-beacon='{
  "token": "0123456789abcdef0123456789abcdef"
}'></script>
EOR4F3P
python3 "$H/scripts/sanitize.py" scan --root "$R4F3P" > "$T/r4f3po" 2> "$T/r4f3pe"; r4f3p=$?
R4F3N="$T/r4f3neg"; mkdir -p "$R4F3N"
cat > "$R4F3N/beacon_bad_multi.html" <<'EOR4F3N1'
<script defer src="https://static.cloudflareinsights.com/beacon.min.js" data-cf-beacon='{
  "token": "0123456789abcdef0123456789abcdef",
  "api_key": "aB9xK2mP7qR4zL8n"
}'></script>
EOR4F3N1
cat > "$R4F3N/beacon_bad_single.html" <<'EOR4F3N2'
<script data-cf-beacon='{"token": "0123456789abcdef0123456789abcdef", "api_key": "aB9xK2mP7qR4zL8n"}'></script>
EOR4F3N2
python3 "$H/scripts/sanitize.py" scan --root "$R4F3N" > "$T/r4f3no" 2> "$T/r4f3ne"; r4f3n=$?
a=0
for spec in 'beacon_bad_multi.html:3:' 'beacon_bad_single.html:1:'; do has "$(cat "$T/r4f3ne")" "$spec" || a=1; done
has "$(cat "$T/r4f3ne")" 'beacon_bad_multi.html:2:' && a=1
! grep -qE 'aB9xK2mP7qR4zL8n' "$T/r4f3po" "$T/r4f3pe" "$T/r4f3no" "$T/r4f3ne"; b=$?
[ "$r4f3p" = 0 ] && [ ! -s "$T/r4f3pe" ] && [ "$r4f3n" = 2 ] && [ "$a" = 0 ] && [ "$b" = 0 ]; r=$?
[ "$r" = 0 ] || { echo "--r4f3 pos=$r4f3p neg=$r4f3n a=$a b=$b--"; cat "$T/r4f3pe" "$T/r4f3ne"; }
ok "issue #102 第四轮 F3 跨行 data-cf-beacon：单行与跨行合法标签退 0 放行；单行或跨行夹带 api_key 仍退 2 且行号精确（multi:3、single:1，token 行不误报），不回显原文" $r

R4F4="$T/r4f4/no/such/root"
python3 "$H/scripts/sanitize.py" scan --root "$R4F4" > "$T/r4f4o" 2> "$T/r4f4e"; r4f4=$?
python3 "$H/scripts/sanitize.py" scan --root "$R4F4" --rev HEAD > "$T/r4f4o2" 2> "$T/r4f4e2"; r4f4b=$?
[ "$r4f4" = 2 ] && [ ! -s "$T/r4f4o" ] && has "$(cat "$T/r4f4e")" '不存在' && has "$(cat "$T/r4f4e")" "$R4F4" && [ "$r4f4b" = 2 ] && [ ! -s "$T/r4f4o2" ] && has "$(cat "$T/r4f4e2")" '不存在' && has "$(cat "$T/r4f4e2")" "$R4F4"; r=$?
[ "$r" = 0 ] || { echo "--r4f4 rc=$r4f4/$r4f4b--"; cat "$T/r4f4e" "$T/r4f4e2"; }
ok "issue #102 第四轮 F4 scan --root 路径不存在：向 stderr 打印清晰中文报错并退出 2，不静默返回 0" $r

# 26) issue #102 第五轮收尾（F1/F2）：放行纯小写下划线 npm_ 常量，严拦混分隔符与真实 npm_ 令牌（含引号拼接）；
#     data-cf-beacon 仅掩蔽已核验 token 键值对，其余字段原样送扫，真实公开字段放行、夹带密钥严拦且跨行行号精确
R5NPM_P="$T/r5npmp"; mkdir -p "$R5NPM_P"
cat > "$R5NPM_P/const_ok.py" <<'EOR5NPMP'
PROBE_NAME_NPM_PREFIX = "npm_prefix_g"
TOKEN = "npm_prefix_g"
EOR5NPMP
python3 "$H/scripts/sanitize.py" scan --root "$R5NPM_P" > "$T/r5npmp_o" 2> "$T/r5npmp_e"; r5npmp=$?
R5NPM_N="$T/r5npmn"; mkdir -p "$R5NPM_N"
cat > "$R5NPM_N/npm_bad.py" <<'EOR5NPMN'
TOKEN = "npm_abc.def"
TOKEN = "npm_" + "AbCd1234EfGh5678"
TOKEN = "npm_AbCd1234EfGh5678"
EOR5NPMN
python3 "$H/scripts/sanitize.py" scan --root "$R5NPM_N" > "$T/r5npmn_o" 2> "$T/r5npmn_e"; r5npmn=$?
a=0
for spec in 'npm_bad.py:1:' 'npm_bad.py:2:' 'npm_bad.py:3:'; do has "$(cat "$T/r5npmn_e")" "$spec" || a=1; done
! grep -qE 'npm_abc\.def|npm_AbCd1234EfGh5678|AbCd1234EfGh5678' "$T/r5npmp_o" "$T/r5npmp_e" "$T/r5npmn_o" "$T/r5npmn_e"; b=$?
[ "$r5npmp" = 0 ] && [ ! -s "$T/r5npmp_e" ] && [ "$r5npmn" = 2 ] && [ "$a" = 0 ] && [ "$b" = 0 ]; r=$?
[ "$r" = 0 ] || { echo "--r5npm pos=$r5npmp neg=$r5npmn a=$a b=$b--"; cat "$T/r5npmp_e" "$T/r5npmn_e"; }
ok "issue #102 第五轮 F1 npm_ 常量：npm_prefix_g 赋值退 0 放行；混分隔符 npm_abc.def 与 npm_ 字母数字令牌（含引号拼接）退 2 逐行报出且不回显原文" $r

R5BCN_P="$T/r5bcnp"; mkdir -p "$R5BCN_P"
cat > "$R5BCN_P/beacon.html" <<'EOR5BCNP'
<script defer src="https://static.cloudflareinsights.com/beacon.min.js" data-cf-beacon='{"token":"0123456789abcdef0123456789abcdef","rayId":"8a1b2c3d4e5f6789","version":"1.0.0","r":1,"serverTiming":{"name":"cf"},"spa":false}'></script>
<script defer src="https://static.cloudflareinsights.com/beacon.min.js" data-cf-beacon='{
  "token": "0123456789abcdef0123456789abcdef",
  "rayId": "8a1b2c3d4e5f6789",
  "version": "1.0.0",
  "r": 1,
  "serverTiming": {"name": "cf"},
  "spa": false
}'></script>
EOR5BCNP
python3 "$H/scripts/sanitize.py" scan --root "$R5BCN_P" > "$T/r5bcnp_o" 2> "$T/r5bcnp_e"; r5bcnp=$?
R5BCN_N="$T/r5bcnn"; mkdir -p "$R5BCN_N"
cat > "$R5BCN_N/beacon_bad_single.html" <<'EOR5BCNN1'
<script data-cf-beacon='{"token":"0123456789abcdef0123456789abcdef","api_key":"aB9xK2mP7qR4zL8n"}'></script>
EOR5BCNN1
cat > "$R5BCN_N/beacon_bad_multi.html" <<'EOR5BCNN2'
<script defer src="https://static.cloudflareinsights.com/beacon.min.js" data-cf-beacon='{
  "token": "0123456789abcdef0123456789abcdef",
  "rayId": "8a1b2c3d4e5f6789",
  "secret": "Tr0ub4dor&3xyz"
}'></script>
EOR5BCNN2
python3 "$H/scripts/sanitize.py" scan --root "$R5BCN_N" > "$T/r5bcnn_o" 2> "$T/r5bcnn_e"; r5bcnn=$?
a=0
for spec in 'beacon_bad_single.html:1:' 'beacon_bad_multi.html:4:'; do has "$(cat "$T/r5bcnn_e")" "$spec" || a=1; done
for tokline in 'beacon_bad_multi.html:2:' 'beacon_bad_multi.html:3:'; do has "$(cat "$T/r5bcnn_e")" "$tokline" && a=1; done
! grep -qE 'aB9xK2mP7qR4zL8n|Tr0ub4dor&3xyz|0123456789abcdef0123456789abcdef' "$T/r5bcnp_o" "$T/r5bcnp_e" "$T/r5bcnn_o" "$T/r5bcnn_e"; b=$?
[ "$r5bcnp" = 0 ] && [ ! -s "$T/r5bcnp_e" ] && [ "$r5bcnn" = 2 ] && [ "$a" = 0 ] && [ "$b" = 0 ]; r=$?
[ "$r" = 0 ] || { echo "--r5bcn pos=$r5bcnp neg=$r5bcnn a=$a b=$b--"; cat "$T/r5bcnp_e" "$T/r5bcnn_e"; }
ok "issue #102 第五轮 F2 data-cf-beacon：含 rayId/version/r/serverTiming/spa 的真实公开 beacon（单行与跨行）退 0 放行；夹带 api_key/secret 退 2 且跨行行号精确（multi:4、single:1），token 行不误报、不回显原文" $r

# 27) 0.12 边界收口：已知密钥前缀（除 npm_ 纯小写标识符外）严格 fail-closed，不因全小写标识符或 fake/example 等占位词放行；
#     npm_ 纯小写常量、非前缀占位值、行内 fac-sanitize-ok 继续放行
R5PFX_P="$T/r5pfxp"; mkdir -p "$R5PFX_P"
cat > "$R5PFX_P/prefix_ok.py" <<'EOR5PFXP'
TOKEN = "npm_prefix_g"
SECRET = "do-not-print-me"
API_KEY = "your_placeholder_here"
token = "ghp_abcdefghijklmnopqrstuvwx"  # fac-sanitize-ok
EOR5PFXP
python3 "$H/scripts/sanitize.py" scan --root "$R5PFX_P" > "$T/r5pfxp_o" 2> "$T/r5pfxp_e"; r5pfxp=$?
R5PFX_N="$T/r5pfxn"; mkdir -p "$R5PFX_N"
cat > "$R5PFX_N/prefix_bad.py" <<'EOR5PFXN'
ghp_abcdefghijklmnopqrstuvwx
sk-ant-abcdefghijklmnopqrstuvwx
GITHUB_TOKEN="ghp_fake1234567890abcdef"
ANTHROPIC_API_KEY="sk-ant-api03-example1234567890"
ghp_fake1234567890abcdef
ACCESS_KEY = "AKIAEXAMPLE1234"
EOR5PFXN
python3 "$H/scripts/sanitize.py" scan --root "$R5PFX_N" > "$T/r5pfxn_o" 2> "$T/r5pfxn_e"; r5pfxn=$?
a=0
for spec in 'prefix_bad.py:1:' 'prefix_bad.py:2:' 'prefix_bad.py:3:' 'prefix_bad.py:4:' 'prefix_bad.py:5:' 'prefix_bad.py:6:'; do has "$(cat "$T/r5pfxn_e")" "$spec" || a=1; done
! grep -qE 'ghp_abcdefghijklmnopqrstuvwx|sk-ant-abcdefghijklmnopqrstuvwx|ghp_fake1234567890abcdef|sk-ant-api03-example1234567890|AKIAEXAMPLE1234' "$T/r5pfxp_o" "$T/r5pfxp_e" "$T/r5pfxn_o" "$T/r5pfxn_e"; b=$?
[ "$r5pfxp" = 0 ] && [ ! -s "$T/r5pfxp_e" ] && [ "$r5pfxn" = 2 ] && [ "$a" = 0 ] && [ "$b" = 0 ]; r=$?
[ "$r" = 0 ] || { echo "--r5pfx pos=$r5pfxp neg=$r5pfxn a=$a b=$b--"; cat "$T/r5pfxp_e" "$T/r5pfxn_e"; }
ok "0.12 边界：全小写裸写 ghp_/sk-ant-、含 fake/example 的已知前缀赋值/裸写/短 AKIA 全部退 2 逐行报 文件:行号 且不回显原文；npm_prefix_g、do-not-print-me、your_placeholder_here 与带 fac-sanitize-ok 的已知前缀退 0、stderr 为空" $r

# ── #106 远程依赖缓存与 ui-shots 工具包（离线假 ssh/rsync，不连网；含负向核对：撤掉 exclude 写入或 .ready 校验时下面必红）──
RD="$RR/rdproj"; mkdir -p "$RD"; git init -q -b main "$RD"; git -C "$RD" config user.name t; git -C "$RD" config user.email t@e
echo base > "$RD/base.txt"; git -C "$RD" add base.txt; git -C "$RD" commit -qm base
RDWT="$RD/_tmp/wt-rd"; git -C "$RD" worktree add -q -b rdw "$RDWT"
printf '{"lockfileVersion":3,"name":"rd","dependencies":{}}\n' > "$RDWT/package-lock.json"
printf '{"name":"rd","version":"1.0.0"}\n' > "$RDWT/package.json"
printf 'requests==2.0.0\n' > "$RDWT/requirements.txt"
printf '_tmp/\n' > "$RDWT/.gitignore"
git -C "$RDWT" add -A; git -C "$RDWT" commit -qm deps
RDOUT="$RD/_tmp/factory/rdj/out-zcode"; mkdir -p "$RDOUT"; printf '# 任务\n资源：cpu=0.5 mem=1。\n' > "$RD/_tmp/factory/rdj/brief.md"
RDBARE="$RRH/rh/fac/rdproj.git"
RD_ENV() { local act="$1"; shift; env PATH="$RR/bin:$PATH" RR_HOME="$RRH" RR_SSH_LOG="$RR/ssh.log" FAC_HOST=rh FAC_JOB=rdj FAC_ENGINE=zcode FAC_ROLE=审查 FAC_WORKTREE="$RDWT" FAC_BRIEF="$RD/_tmp/factory/rdj/brief.md" FAC_OUT="$RDOUT" FAC_TMO=60 FAC_BASE=main FAC_PROJECT_ROOT="$RD" FAC_PROJECT=rdproj FAC_ENGINE_SCRIPT="$RR/eng" "$@" bash "$H/scripts/drivers/remote.sh" "$act"; }
mkdir -p "$RRH/rh/.local/bin"; printf '#!/bin/sh\nexit 0\n' > "$RRH/rh/.local/bin/zcode"; chmod +x "$RRH/rh/.local/bin/zcode"
rm -rf "$RRH/rh/fac/tools" "$RRH/rh/fac/cache" "$RRH/rh/fac/out/rdj" "$RRH/rh/fac/work/rdj"
RDDEPS="$RRH/rh/fac/tools/deps/rdproj"
NH="$(python3 -c 'import hashlib,sys; print(hashlib.sha256(open(sys.argv[1],"rb").read()).hexdigest())' "$RDWT/package-lock.json")"
PH="$(python3 -c 'import hashlib,sys; print(hashlib.sha256(open(sys.argv[1],"rb").read()).hexdigest())' "$RDWT/requirements.txt")"
mkdir -p "$RDDEPS/node-$NH/node_modules/pkg" "$RDDEPS/py-$PH/.venv/bin"
printf 'node-cache\n' > "$RDDEPS/node-$NH/node_modules/pkg/marker"; printf '%s\n' "$NH" > "$RDDEPS/node-$NH/.ready"
printf 'py-cache\n' > "$RDDEPS/py-$PH/.venv/bin/marker"; printf '%s\n' "$PH" > "$RDDEPS/py-$PH/.ready"
# ① ui-shots 随 push 同步到假远程 ~/fac/tools/ui-shots，幂等（指纹没变不重写 marker）；指纹变了才重新同步
RD_ENV push > "$T/rdpush1" 2>&1; rd_r1=$?
UI="$RRH/rh/fac/tools/ui-shots"
[ "$rd_r1" = 0 ] && [ -f "$UI/shots.mjs" ] && [ -f "$UI/measure.js" ] && [ -f "$UI/gate.py" ] && [ -f "$UI/gate_lib/verify.py" ] && cmp -s "$H/scripts/ui/shots.mjs" "$UI/shots.mjs" && [ -s "$RRH/rh/fac/tools/.ui-shots.sha" ]; rd_u1=$?
touch_rel -60 "$RRH/rh/fac/tools/.ui-shots.sha"
RD_ENV push > "$T/rdpush2" 2>&1; rd_r2=$?
rd_mt="$(python3 -c 'import os,sys; print(int(os.stat(sys.argv[1]).st_mtime))' "$RRH/rh/fac/tools/.ui-shots.sha")"
[ "$rd_r2" = 0 ] && [ "$rd_mt" -le $(( $(date +%s) - 30 )) ] && cmp -s "$H/scripts/ui/measure.js" "$UI/measure.js"; rd_u2=$?
printf 'broken\n' > "$UI/shots.mjs"
printf 'stale\n' > "$RRH/rh/fac/tools/.ui-shots.sha"
RD_ENV push FAC_REMOTE_DEPS_INSTALL=off > "$T/rdprepui" 2>&1; rd_r3=$?
[ "$rd_r3" = 0 ] && cmp -s "$H/scripts/ui/shots.mjs" "$UI/shots.mjs" && grep -qE '^[0-9a-f]{64}$' "$RRH/rh/fac/tools/.ui-shots.sha" && ! grep -qxF 'stale' "$RRH/rh/fac/tools/.ui-shots.sha"; rd_u3=$?
[ "$rd_u1$rd_u2$rd_u3" = 000 ]; r=$?
[ "$r" = 0 ] || { echo "--rd-ui r=$rd_r1/$rd_r2/$rd_r3 u=$rd_u1$rd_u2$rd_u3--"; tail -6 "$T/rdpush1" "$T/rdpush2" "$T/rdprepui" 2>/dev/null; }
ok "#106 ui-shots 随 push 同步到远程 ~/fac/tools/ui-shots（shots.mjs/measure.js/gate.py/gate_lib 齐全）、指纹不变幂等跳过不覆盖现场文件、指纹变了才重同步" $r

# ② 缓存命中（带 .ready）：prepare 把 node_modules / .venv 软链接进远程工作树并写 .git/info/exclude，git status 干净；
#    start 把 FAC_UI_SHOTS_DIR 经 run.env 导出给工人子进程；destroy files 只清工作树软链接、不删共享缓存
rd_wt_clone() { rm -rf "$RRH/rh/fac/work/rdj"; git clone -q "$RDBARE" "$RRH/rh/fac/work/rdj" -b rdw 2>/dev/null; }
rd_wt_clone
RD_ENV prepare > "$T/rdprep" 2>&1; rd_p=$?
RWTD="$RRH/rh/fac/work/rdj"
[ "$rd_p" = 0 ] && [ -L "$RWTD/node_modules" ] && [ "$(readlink "$RWTD/node_modules")" = "$RDDEPS/node-$NH/node_modules" ] && [ -L "$RWTD/.venv" ] && [ "$(readlink "$RWTD/.venv")" = "$RDDEPS/py-$PH/.venv" ]; rd_h1=$?
grep -qxF 'node_modules' "$RWTD/.git/info/exclude" 2>/dev/null && grep -qxF '.venv' "$RWTD/.git/info/exclude" 2>/dev/null; rd_h2=$?
[ -z "$(git -C "$RWTD" status --porcelain --untracked-files=all 2>/dev/null)" ] && [ -f "$RWTD/node_modules/pkg/marker" ] && [ -f "$RWTD/.venv/bin/marker" ]; rd_h3=$?
mkdir -p "$RRH/rh/fac/kit/zcode" "$RRH/rh/fac/out/rdj"
cat > "$RRH/rh/fac/kit/zcode/engine" <<'EENG'
#!/usr/bin/env bash
printf '%s\n' "${FAC_UI_SHOTS_DIR:-}" > "$3/uishots_dir.txt"
exit 0
EENG
chmod +x "$RRH/rh/fac/kit/zcode/engine"
RD_ENV start > "$T/rdstart" 2>&1; rd_s=$?
for rd_i in $(seq 1 100); do [ -f "$RRH/rh/fac/out/rdj/rc" ] && break; sleep 0.1; done
rd_ui_dir="$(cat "$RRH/rh/fac/out/rdj/o/uishots_dir.txt" 2>/dev/null)"
[ "$rd_s" = 0 ] && grep -q 'FAC_UI_SHOTS_DIR=' "$RRH/rh/fac/out/rdj/run.env" && [ -n "$rd_ui_dir" ] && [ -f "$rd_ui_dir/shots.mjs" ]; rd_h4=$?
RD_ENV destroy > "$T/rddestroy" 2>&1; rd_d=$?
[ "$rd_d" = 0 ] && [ ! -e "$RWTD" ] && [ -f "$RDDEPS/node-$NH/node_modules/pkg/marker" ] && [ -f "$RDDEPS/py-$PH/.venv/bin/marker" ] && [ -f "$RDDEPS/node-$NH/.ready" ] && [ -f "$RDDEPS/py-$PH/.ready" ]; rd_h5=$?
[ "$rd_h1$rd_h2$rd_h3$rd_h4$rd_h5" = 00000 ]; r=$?
[ "$r" = 0 ] || { echo "--rd-hit p=$rd_p s=$rd_s d=$rd_d h=$rd_h1$rd_h2$rd_h3$rd_h4$rd_h5 ui=[$rd_ui_dir]--"; tail -10 "$T/rdprep" "$T/rdstart" "$T/rddestroy" 2>/dev/null; git -C "$RWTD" status --short 2>/dev/null; }
ok "#106 远程依赖缓存命中：prepare 自动把 node_modules/.venv 软链接到 TOOLS_DIR/deps/rdproj 并写 .git/info/exclude、git status 干净；start 导出的 FAC_UI_SHOTS_DIR 工人子进程读得到；destroy 只清工作树软链接、共享缓存保留" $r

# ③ FAC_REMOTE_DEPS=off（项目 .factory/config 与环境变量）严格跳过不建链
rd_wt_clone
RD_ENV prepare FAC_REMOTE_DEPS=off > "$T/rdoffenv" 2>&1; rd_o1=$?
[ "$rd_o1" = 0 ] && [ ! -e "$RWTD/node_modules" ] && [ ! -L "$RWTD/node_modules" ] && [ ! -e "$RWTD/.venv" ] && [ ! -L "$RWTD/.venv" ] && { [ ! -f "$RWTD/.git/info/exclude" ] || ! grep -q 'node_modules' "$RWTD/.git/info/exclude"; }; rd_o2=$?
rd_wt_clone
mkdir -p "$RDWT/.factory"; printf 'FAC_REMOTE_DEPS=off\n' > "$RDWT/.factory/config"
RD_ENV prepare > "$T/rdoffcfg" 2>&1; rd_o3=$?
rm -f "$RDWT/.factory/config"; rmdir "$RDWT/.factory" 2>/dev/null || :
[ "$rd_o3" = 0 ] && [ ! -e "$RWTD/node_modules" ] && [ ! -L "$RWTD/node_modules" ] && [ ! -e "$RWTD/.venv" ] && [ ! -L "$RWTD/.venv" ] && { [ ! -f "$RWTD/.git/info/exclude" ] || ! grep -q 'node_modules' "$RWTD/.git/info/exclude"; }; rd_o4=$?
[ "$rd_o2$rd_o4" = 00 ]; r=$?
[ "$r" = 0 ] || { echo "--rd-off env=$rd_o1($rd_o2) cfg=$rd_o3($rd_o4)--"; tail -6 "$T/rdoffenv" "$T/rdoffcfg" 2>/dev/null; }
ok "#106 FAC_REMOTE_DEPS=off（环境变量与项目 .factory/config 两处）严格跳过：不建 node_modules/.venv 软链接、不写 exclude" $r

# ④ 半截缓存（缺 .ready）不被误复用：即使目录和依赖内容都在，也不建链、不覆盖，日志写清并降级成功
printf '{"lockfileVersion":3,"fixture":"half"}\n' > "$RDWT/package-lock.json"
printf 'requests==9.9.9\n' > "$RDWT/requirements.txt"
NH2="$(python3 -c 'import hashlib,sys; print(hashlib.sha256(open(sys.argv[1],"rb").read()).hexdigest())' "$RDWT/package-lock.json")"
PH2="$(python3 -c 'import hashlib,sys; print(hashlib.sha256(open(sys.argv[1],"rb").read()).hexdigest())' "$RDWT/requirements.txt")"
mkdir -p "$RDDEPS/node-$NH2/node_modules/pkg" "$RDDEPS/py-$PH2/.venv/bin"
printf 'half-node\n' > "$RDDEPS/node-$NH2/node_modules/pkg/marker"; printf 'half-py\n' > "$RDDEPS/py-$PH2/.venv/bin/marker"
rd_wt_clone
RD_ENV prepare FAC_REMOTE_DEPS_INSTALL=off > "$T/rdhalf" 2>&1; rd_x1=$?
[ "$rd_x1" = 0 ] && [ ! -e "$RWTD/node_modules" ] && [ ! -L "$RWTD/node_modules" ] && [ ! -e "$RWTD/.venv" ] && [ ! -L "$RWTD/.venv" ] && [ ! -e "$RDDEPS/node-$NH2/.ready" ] && [ ! -e "$RDDEPS/py-$PH2/.ready" ] && [ -f "$RDDEPS/node-$NH2/node_modules/pkg/marker" ]; rd_x2=$?
has "$(cat "$T/rdhalf")" '缓存未就绪' && has "$(cat "$T/rdhalf")" '.ready'; rd_x3=$?
[ "$rd_x2$rd_x3" = 00 ]; r=$?
[ "$r" = 0 ] || { echo "--rd-half rc=$rd_x1 x=$rd_x2$rd_x3--"; tail -10 "$T/rdhalf" 2>/dev/null; ls -la "$RWTD" 2>/dev/null; }
ok "#106 半截缓存（缺 .ready）不被复用：node/py 目录内容都在也不建软链接、不写完成标记，打“缓存未就绪（缺 .ready）”日志并降级退出 0" $r

# ⑤ 未命中缓存时按 lockfile 构建共享缓存：远程有 npm、允许备场 -> 构建 node_modules 并写 .ready，软链接进工作树、git status 干净
#   负向核对：撤回 .ready 校验（③④ 会复用半截缓存）或撤回 exclude 写入（② git status/exclude 断言红），本段必红
printf '{"lockfileVersion":3,"fixture":"build"}\n' > "$RDWT/package-lock.json"
NH3="$(python3 -c 'import hashlib,sys; print(hashlib.sha256(open(sys.argv[1],"rb").read()).hexdigest())' "$RDWT/package-lock.json")"
cat > "$RRH/rh/.local/bin/npm" <<'ENPM'
#!/usr/bin/env bash
[ "${1:-}" = ci ] || exit 1
mkdir -p node_modules/fake && printf 'built\n' > node_modules/fake/marker
exit 0
ENPM
chmod +x "$RRH/rh/.local/bin/npm"
rd_wt_clone
RD_ENV prepare FAC_REMOTE_DEPS=node > "$T/rdbuild" 2>&1; rd_b1=$?
[ "$rd_b1" = 0 ] && [ -f "$RDDEPS/node-$NH3/.ready" ] && [ -f "$RDDEPS/node-$NH3/node_modules/fake/marker" ] && [ -L "$RWTD/node_modules" ] && [ "$(readlink "$RWTD/node_modules")" = "$RDDEPS/node-$NH3/node_modules" ] && grep -qxF 'node_modules' "$RWTD/.git/info/exclude" && [ -z "$(git -C "$RWTD" status --porcelain --untracked-files=all 2>/dev/null)" ]; r=$?
[ "$r" = 0 ] || { echo "--rd-build rc=$rd_b1 NH3=$NH3--"; tail -12 "$T/rdbuild" 2>/dev/null; ls -la "$RDDEPS" 2>/dev/null; git -C "$RWTD" status --short 2>/dev/null; }
ok "#106 未命中缓存按 lockfile 构建：远程有 npm 且允许备场时构建 node_modules、写 .ready、软链接进工作树并写 exclude 保持 git status 干净" $r
rm -f "$RRH/rh/.local/bin/npm"

# ── #106 返工 F1–F4：工具目录统一到 TOOLS_DIR、只读缓存、bwrap 沙箱实测、软链接边界守卫、自定义 lockfile 与 FAC_TOOLS_DIR ──
DEFAULT_TOOLS="$RRH/rh/fac/tools"
rd_sha() { python3 -c 'import hashlib,sys; print(hashlib.sha256(open(sys.argv[1],"rb").read()).hexdigest())' "$1"; }
box_engine_probe() {   # <远程家目录> <远程工作树> <run.env> <沙箱内命令>：真走 scripts/engines/engine-lib.sh 的 bwrap 沙箱
  local rh="$1" wd="$2" re="$3" cmd="$4"
  ( cd "$wd" || exit 1
    set +u
    . "$re"
    set -u
    env HOME="$rh" PATH="/usr/local/bin:/usr/bin:/bin:$RR/bin" FAC_PATH_SH="$H/scripts/engines/fac-path.sh" \
      bash "$H/scripts/engines/zcode" --probe "$cmd" )
}
BOX_HAS=0
if command -v bwrap >/dev/null 2>&1 && bwrap --dev-bind / / -- true >/dev/null 2>&1; then BOX_HAS=1; fi

# F3 共享依赖缓存构建完为只读（touch 写共享缓存失败）；destroy 仍只清工作树软链接、共享缓存完好保留
if touch "$RDDEPS/node-$NH3/node_modules/fake/evil" 2>/dev/null; then f3_touch=1; else f3_touch=0; fi
if printf x >> "$RDDEPS/node-$NH3/.ready" 2>/dev/null; then f3_ready=1; else f3_ready=0; fi
[ "$f3_touch" = 0 ] && [ "$f3_ready" = 0 ] && [ ! -e "$RDDEPS/node-$NH3/node_modules/fake/evil" ] && [ ! -w "$RDDEPS/node-$NH3" ] && [ -f "$RDDEPS/node-$NH3/node_modules/fake/marker" ]; f3_a=$?
RD_ENV destroy > "$T/rd_f3_destroy" 2>&1; f3_d=$?
[ "$f3_d" = 0 ] && [ ! -e "$RWTD" ] && [ -f "$RDDEPS/node-$NH3/node_modules/fake/marker" ] && [ -f "$RDDEPS/node-$NH3/.ready" ] && [ ! -w "$RDDEPS/node-$NH3" ]; f3_b=$?
[ "$f3_a$f3_b" = 00 ]; r=$?
[ "$r" = 0 ] || { echo "--F3 touch=$f3_touch ready=$f3_ready destroy=$f3_d a=$f3_a b=$f3_b--"; tail -8 "$T/rd_f3_destroy" 2>/dev/null; ls -ld "$RDDEPS/node-$NH3" 2>/dev/null; }
ok "F3 共享依赖缓存构建完 chmod -R a-w 只读（touch 写缓存目录、node_modules、.ready 全部失败）；destroy 只删工作树软链接、共享缓存与 .ready 完好保留" $r

# F1 默认 ENGINE_SANDBOX=auto 下真经 engine-lib.sh 的 bwrap 沙箱：工作树 node_modules / .venv 软链接目标与 FAC_UI_SHOTS_DIR/shots.mjs 可读，写软链接目标被只读挂载拦住
printf '{"lockfileVersion":3,"name":"rd","dependencies":{}}\n' > "$RDWT/package-lock.json"
printf 'requests==2.0.0\n' > "$RDWT/requirements.txt"
RD_ENV push FAC_REMOTE_DEPS_INSTALL=off > "$T/rd_box_push" 2>&1; f1_push=$?
rd_wt_clone
RD_ENV prepare FAC_REMOTE_DEPS_INSTALL=off > "$T/rd_box_prep" 2>&1; f1_p=$?
RD_ENV start > "$T/rd_box_start" 2>&1; f1_s=$?
for f1_i in $(seq 1 100); do [ -f "$RRH/rh/fac/out/rdj/rc" ] && break; sleep 0.1; done
F1R="$RRH/rh/fac/out/rdj/run.env"
grep -q '^export FAC_TOOLS_DIR=' "$F1R" 2>/dev/null && grep -q '^export FAC_UI_SHOTS_DIR=' "$F1R" 2>/dev/null; f1_e=$?
f1_box=0; f1_out=""
if [ "$BOX_HAS" = 1 ] && [ "$f1_p" = 0 ] && [ "$f1_s" = 0 ]; then
  f1_cmd='set -e
[ -f node_modules/pkg/marker ] || { echo NO_NODE; exit 11; }
[ -f .venv/bin/marker ] || { echo NO_VENV; exit 12; }
[ -f "$FAC_UI_SHOTS_DIR/shots.mjs" ] || { echo NO_UI; exit 13; }
if ( : > node_modules/fac-evil ) 2>/dev/null; then echo WRITABLE_NODE; exit 14; fi
if ( : > .venv/fac-evil ) 2>/dev/null; then echo WRITABLE_VENV; exit 15; fi
if ( : > "$FAC_UI_SHOTS_DIR/fac-evil" ) 2>/dev/null; then echo WRITABLE_UI; exit 16; fi
echo BOXOK'
  box_engine_probe "$RRH/rh" "$RRH/rh/fac/work/rdj" "$F1R" "$f1_cmd" > "$T/rd_box_out" 2> "$T/rd_box_err"; f1_rc=$?
  f1_out="$(cat "$T/rd_box_out" 2>/dev/null)"
  [ "$f1_rc" = 0 ] && [ "$f1_out" = BOXOK ] && [ ! -e "$DEFAULT_TOOLS/ui-shots/fac-evil" ] && [ ! -e "$RDDEPS/node-$NH/node_modules/fac-evil" ] && [ ! -e "$RDDEPS/py-$PH/.venv/fac-evil" ]; f1_box=$?
else
  f1_box=0
fi
[ "$f1_push" = 0 ] && [ "$f1_p" = 0 ] && [ "$f1_s" = 0 ] && [ "$f1_e" = 0 ] && [ "$f1_box" = 0 ]; r=$?
[ "$r" = 0 ] || { echo "--F1 push=$f1_push p=$f1_p s=$f1_s e=$f1_e box=$f1_box BOX_HAS=$BOX_HAS out=[$f1_out]--"; tail -8 "$T/rd_box_push" "$T/rd_box_prep" "$T/rd_box_start" "$T/rd_box_out" "$T/rd_box_err" 2>/dev/null; sed -n '1,30p' "$F1R" 2>/dev/null; }
ok "F1 真 bwrap 沙箱（默认 ENGINE_SANDBOX=auto）：run.env 透传 FAC_TOOLS_DIR/FAC_UI_SHOTS_DIR；沙箱内可读工作树 node_modules、.venv 软链接目标与 ui-shots/shots.mjs，往软链接目标写入被只读挂载拦住" $r
RD_ENV destroy > "$T/rd_box_destroy" 2>&1 || :

# F4.2 自定义 Node lockfile（npm-shrinkwrap.json）拷进构建临时目录时统一命名 package-lock.json，npm ci 不因文件名不匹配失败
cat > "$RRH/rh/.local/bin/npm" <<'ENPM'
#!/usr/bin/env bash
[ "${1:-}" = ci ] || exit 1
[ -f package-lock.json ] || exit 1
grep -q '"fixture":"shrinkwrap"' package-lock.json || exit 1
mkdir -p node_modules/fake && printf 'built-shrink\n' > node_modules/fake/marker
exit 0
ENPM
chmod +x "$RRH/rh/.local/bin/npm"
printf '{"lockfileVersion":3,"fixture":"shrinkwrap"}\n' > "$RDWT/npm-shrinkwrap.json"
SH="$(rd_sha "$RDWT/npm-shrinkwrap.json")"
rd_wt_clone
RD_ENV prepare FAC_REMOTE_DEPS=node:npm-shrinkwrap.json > "$T/rd_shrink" 2>&1; sh_r=$?
[ "$sh_r" = 0 ] && [ -f "$RDDEPS/node-$SH/.ready" ] && [ -f "$RDDEPS/node-$SH/node_modules/fake/marker" ] && grep -qx 'built-shrink' "$RDDEPS/node-$SH/node_modules/fake/marker" && [ -L "$RWTD/node_modules" ] && [ "$(readlink "$RWTD/node_modules")" = "$RDDEPS/node-$SH/node_modules" ] && [ ! -w "$RDDEPS/node-$SH" ]; r=$?
[ "$r" = 0 ] || { echo "--F4.2 rc=$sh_r SH=$SH--"; tail -12 "$T/rd_shrink" 2>/dev/null; ls -la "$RDDEPS" 2>/dev/null; }
ok "F4 自定义 Node lockfile（npm-shrinkwrap.json）拷入构建临时目录时统一命名为 package-lock.json，npm ci 能读到并成功构建共享缓存" $r

# F4.3 FAC_REMOTE_DEPS_LOCK_WAIT 显式透传到远端备场命令环境：锁被占时按传入的 1 秒超时跳过安装、不卡默认 120 秒
printf '{"lockfileVersion":3,"fixture":"lockwait"}\n' > "$RDWT/package-lock.json"
NH4="$(rd_sha "$RDWT/package-lock.json")"
LOCKF="$RDDEPS/.lock-node-${NH4:0:16}"
python3 - "$LOCKF" <<'PYLOCK' &
import fcntl, sys, time
f = open(sys.argv[1], "w")
fcntl.flock(f, fcntl.LOCK_EX)
open(sys.argv[1] + ".held", "w").close()
time.sleep(30)
PYLOCK
lockpid=$!
for lw_i in $(seq 1 100); do [ -f "$LOCKF.held" ] && break; sleep 0.1; done
lw_t0="$(date +%s)"
RD_ENV prepare FAC_REMOTE_DEPS=node FAC_REMOTE_DEPS_LOCK_WAIT=1 > "$T/rd_lockwait" 2>&1; lw_r=$?
lw_t1="$(date +%s)"
kill "$lockpid" 2>/dev/null || :; wait "$lockpid" 2>/dev/null || :
rm -f "$LOCKF.held"
lw_el=$((lw_t1 - lw_t0))
[ "$lw_r" = 0 ] && has "$(cat "$T/rd_lockwait")" '等安装锁失败或超时' && [ "$lw_el" -ge 1 ] && [ "$lw_el" -le 15 ] && [ ! -e "$RDDEPS/node-$NH4" ]; r=$?
[ "$r" = 0 ] || { echo "--F4.3 rc=$lw_r elapsed=$lw_el--"; tail -10 "$T/rd_lockwait" 2>/dev/null; }
ok "F4 FAC_REMOTE_DEPS_LOCK_WAIT 透传到远端备场命令环境：锁被占时等传入的 1 秒后写“等安装锁失败或超时”并降级成功（${lw_el} 秒），不卡默认 120 秒" $r

# F4.4 自定义 FAC_TOOLS_DIR：ui-shots 与 deps 都落自定义工具目录内，run.env 透传、软链接指向自定义目录、bwrap 沙箱可读只读
CFG_RH="$RRH/rh/.config/factory/config"
mkdir -p "$(dirname "$CFG_RH")"
cp "$CFG_RH" "$T/config.rh.bak" 2>/dev/null || rm -f "$T/config.rh.bak"
printf 'FAC_TOOLS_DIR=~/custom-tools\n' > "$CFG_RH"
CUSTOM_TOOLS="$RRH/rh/custom-tools"; CUSTOM_DEPS="$CUSTOM_TOOLS/deps/rdproj"
rm -rf "$CUSTOM_TOOLS"
mkdir -p "$CUSTOM_DEPS/node-$NH/node_modules/pkg" "$CUSTOM_DEPS/py-$PH/.venv/bin"
printf 'custom-node\n' > "$CUSTOM_DEPS/node-$NH/node_modules/pkg/marker"; printf '%s\n' "$NH" > "$CUSTOM_DEPS/node-$NH/.ready"
printf 'custom-py\n' > "$CUSTOM_DEPS/py-$PH/.venv/bin/marker"; printf '%s\n' "$PH" > "$CUSTOM_DEPS/py-$PH/.ready"
printf '{"lockfileVersion":3,"name":"rd","dependencies":{}}\n' > "$RDWT/package-lock.json"
printf 'requests==2.0.0\n' > "$RDWT/requirements.txt"
RD_ENV push FAC_REMOTE_DEPS_INSTALL=off > "$T/rd_custom_push" 2>&1; cu_push=$?
rd_wt_clone
RD_ENV prepare FAC_REMOTE_DEPS_INSTALL=off > "$T/rd_custom_prep" 2>&1; cu_prep=$?
RD_ENV start > "$T/rd_custom_start" 2>&1; cu_start=$?
for cu_i in $(seq 1 100); do [ -f "$RRH/rh/fac/out/rdj/rc" ] && break; sleep 0.1; done
CUR="$RRH/rh/fac/out/rdj/run.env"
[ -f "$CUSTOM_TOOLS/ui-shots/shots.mjs" ] && [ -f "$CUSTOM_TOOLS/.ui-shots.sha" ]; cu_ui=$?
[ -L "$RWTD/node_modules" ] && [ "$(readlink "$RWTD/node_modules")" = "$CUSTOM_DEPS/node-$NH/node_modules" ] && [ -L "$RWTD/.venv" ] && [ "$(readlink "$RWTD/.venv")" = "$CUSTOM_DEPS/py-$PH/.venv" ]; cu_link=$?
cu_env="$( ( set +u; . "$CUR" >/dev/null 2>&1; printf '%s|%s' "${FAC_TOOLS_DIR:-}" "${FAC_UI_SHOTS_DIR:-}" ) )"
[ "$cu_env" = "$CUSTOM_TOOLS|$CUSTOM_TOOLS/ui-shots" ]; cu_envr=$?
cu_box=0
if [ "$BOX_HAS" = 1 ] && [ "$cu_push" = 0 ] && [ "$cu_prep" = 0 ] && [ "$cu_start" = 0 ]; then
  cu_cmd='set -e
[ -f node_modules/pkg/marker ] || { echo NO_NODE; exit 11; }
[ -f .venv/bin/marker ] || { echo NO_VENV; exit 12; }
[ -f "$FAC_UI_SHOTS_DIR/shots.mjs" ] || { echo NO_UI; exit 13; }
if ( : > node_modules/fac-evil ) 2>/dev/null; then echo WRITABLE_NODE; exit 14; fi
if ( : > .venv/fac-evil ) 2>/dev/null; then echo WRITABLE_VENV; exit 15; fi
if ( : > "$FAC_UI_SHOTS_DIR/fac-evil" ) 2>/dev/null; then echo WRITABLE_UI; exit 16; fi
echo CUSTOMBOXOK'
  box_engine_probe "$RRH/rh" "$RRH/rh/fac/work/rdj" "$CUR" "$cu_cmd" > "$T/rd_custom_box" 2> "$T/rd_custom_box_err"; cu_rc=$?
  [ "$cu_rc" = 0 ] && [ "$(cat "$T/rd_custom_box" 2>/dev/null)" = CUSTOMBOXOK ]; cu_box=$?
fi
[ "$cu_push" = 0 ] && [ "$cu_prep" = 0 ] && [ "$cu_start" = 0 ] && [ "$cu_ui" = 0 ] && [ "$cu_link" = 0 ] && [ "$cu_envr" = 0 ] && [ "$cu_box" = 0 ]; r=$?
[ "$r" = 0 ] || { echo "--F4.4 push=$cu_push prep=$cu_prep start=$cu_start ui=$cu_ui link=$cu_link env=[$cu_env] box=$cu_box BOX_HAS=$BOX_HAS--"; tail -8 "$T/rd_custom_push" "$T/rd_custom_prep" "$T/rd_custom_start" "$T/rd_custom_box" "$T/rd_custom_box_err" 2>/dev/null; cat "$CUR" 2>/dev/null; }
ok "F4 自定义 FAC_TOOLS_DIR：ui-shots（含指纹）与 deps 缓存都落自定义工具目录内，node_modules/.venv 软链接指向它，run.env 导出 FAC_TOOLS_DIR/FAC_UI_SHOTS_DIR，bwrap 沙箱只读可读" $r
RD_ENV destroy > "$T/rd_custom_destroy" 2>&1 || :
rm -f "$CFG_RH"
if [ -f "$T/config.rh.bak" ]; then cp "$T/config.rh.bak" "$CFG_RH"; fi

# F4.1 prepare 也按需同步 ui-shots（幂等快跳过；指纹/现场坏了才重新同步），与 push 两处一致
printf 'broken-prepare\n' > "$UI/shots.mjs"
printf 'stale\n' > "$DEFAULT_TOOLS/.ui-shots.sha"
RD_ENV prepare FAC_REMOTE_DEPS=off > "$T/rd_prepsync" 2>&1; ps_r=$?
[ "$ps_r" = 0 ] && cmp -s "$H/scripts/ui/shots.mjs" "$UI/shots.mjs" && grep -qE '^[0-9a-f]{64}$' "$DEFAULT_TOOLS/.ui-shots.sha" && ! grep -qxF 'stale' "$DEFAULT_TOOLS/.ui-shots.sha"; r=$?
[ "$r" = 0 ] || { echo "--F4.1 rc=$ps_r--"; tail -10 "$T/rd_prepsync" 2>/dev/null; }
ok "F4 prepare 也按需同步 ui-shots：现场被改坏、指纹过期时重新同步恢复 shots.mjs 与 64 位指纹（push 侧原有回归照旧）" $r

# F2 边界守卫负向回归：预先在 ui-shots、deps、deps/<repo-key> 任一级换成指向外部目录的软链接，同步/备场必须拒绝（返回非零、报软链接），外部目录文件完好无损
NEG_UI="$T/neg-ui-outer"; NEG_DEPS="$T/neg-deps-outer"
mkdir -p "$NEG_UI" "$NEG_DEPS"
printf 'UIKEEP\n' > "$NEG_UI/keep.txt"; printf 'UIVICTIM\n' > "$NEG_UI/victim.txt"
printf 'DEPKEEP\n' > "$NEG_DEPS/keep.txt"; printf 'DEPVICTIM\n' > "$NEG_DEPS/victim.txt"
rm -rf "$UI"; ln -s "$NEG_UI" "$UI"
RD_ENV prepare FAC_REMOTE_DEPS=off > "$T/neg_ui_prep" 2>&1; neg_u1=$?
RD_ENV push FAC_REMOTE_DEPS_INSTALL=off > "$T/neg_ui_push" 2>&1; neg_u2=$?
[ "$neg_u1" != 0 ] && [ "$neg_u2" != 0 ] && has "$(cat "$T/neg_ui_prep")" '软链接' && has "$(cat "$T/neg_ui_push")" '软链接' && [ "$(cat "$NEG_UI/keep.txt")" = UIKEEP ] && [ -f "$NEG_UI/victim.txt" ] && [ ! -e "$NEG_UI/shots.mjs" ] && [ -L "$UI" ]; neg_u=$?
rm -f "$UI"
RD_ENV prepare FAC_REMOTE_DEPS=off > "$T/neg_ui_restore" 2>&1; neg_ur=$?
[ "$neg_ur" = 0 ] && [ ! -L "$UI" ] && cmp -s "$H/scripts/ui/shots.mjs" "$UI/shots.mjs" && [ "$(cat "$NEG_UI/keep.txt")" = UIKEEP ]; neg_u3=$?
mv "$DEFAULT_TOOLS/deps" "$T/deps.neg.bak"
ln -s "$NEG_DEPS" "$DEFAULT_TOOLS/deps"
rd_wt_clone
RD_ENV prepare FAC_REMOTE_DEPS=node > "$T/neg_deps" 2>&1; neg_d1=$?
[ "$neg_d1" != 0 ] && has "$(cat "$T/neg_deps")" '软链接' && [ "$(cat "$NEG_DEPS/keep.txt")" = DEPKEEP ] && [ -f "$NEG_DEPS/victim.txt" ] && [ ! -e "$NEG_DEPS/rdproj" ] && [ ! -e "$NEG_DEPS/deps" ] && [ ! -e "$RWTD/node_modules" ] && [ ! -L "$RWTD/node_modules" ]; neg_d=$?
rm -f "$DEFAULT_TOOLS/deps"
mv "$T/deps.neg.bak" "$DEFAULT_TOOLS/deps"
mv "$RDDEPS" "$T/rdproj.neg.bak"
ln -s "$NEG_DEPS" "$RDDEPS"
rd_wt_clone
RD_ENV prepare FAC_REMOTE_DEPS=node > "$T/neg_repokey" 2>&1; neg_k1=$?
[ "$neg_k1" != 0 ] && has "$(cat "$T/neg_repokey")" '软链接' && [ "$(cat "$NEG_DEPS/keep.txt")" = DEPKEEP ] && [ -f "$NEG_DEPS/victim.txt" ] && [ ! -e "$NEG_DEPS/node-$NH" ] && [ ! -e "$NEG_DEPS/.lock-node" ]; neg_k=$?
rm -f "$RDDEPS"
mv "$T/rdproj.neg.bak" "$RDDEPS"
[ "$neg_u" = 0 ] && [ "$neg_u3" = 0 ] && [ "$neg_d" = 0 ] && [ "$neg_k" = 0 ]; r=$?
[ "$r" = 0 ] || { echo "--F2 ui=(rc$neg_u1/rc$neg_u2,ok$neg_u) restore=(rc$neg_ur,ok$neg_u3) deps=(rc$neg_d1,ok$neg_d) repo=(rc$neg_k1,ok$neg_k)--"; tail -8 "$T/neg_ui_prep" "$T/neg_ui_push" "$T/neg_ui_restore" "$T/neg_deps" "$T/neg_repokey" 2>/dev/null; }
ok "F2 远端 ui-shots / deps / deps 下项目级任一级是软链接时：push/prepare 立刻拒绝并返回非零、报软链接，不执行 rsync --delete/rm/写入，外部目录 keep/victim 文件完好无损；恢复正常目录后照常同步" $r

# F5 远端旧工作树含旧 lockfile 时，构建必须以本机暂存到 deps-manifest 的新清单为准并核对 sha256：新缓存产物必须是 NEW 不是 OLD
cat > "$RRH/rh/.local/bin/npm" <<'ENPM'
#!/usr/bin/env bash
[ "${1:-}" = ci ] || exit 1
[ -f package-lock.json ] || exit 1
m="$(sed -n 's/.*"fixture":"\([^"]*\)".*/\1/p' package-lock.json | head -1)"
[ -n "$m" ] || exit 1
mkdir -p node_modules/fake && printf '%s\n' "$m" > node_modules/fake/marker
exit 0
ENPM
chmod +x "$RRH/rh/.local/bin/npm"
printf '{"lockfileVersion":3,"fixture":"OLD-F5"}\n' > "$T/f5-old.lock"
printf '{"lockfileVersion":3,"fixture":"NEW-F5"}\n' > "$RDWT/package-lock.json"
NH5="$(rd_sha "$RDWT/package-lock.json")"
mkdir -p "$RRH/rh/fac/work/rdj"
cp "$T/f5-old.lock" "$RRH/rh/fac/work/rdj/package-lock.json"
printf '{"name":"rd","version":"1.0.0"}\n' > "$RRH/rh/fac/work/rdj/package.json"
rm -rf "$RDDEPS/node-$NH5"
RD_ENV prepare FAC_REMOTE_DEPS=node > "$T/rd_f5" 2>&1; f5_r=$?
[ "$f5_r" = 0 ] && [ -f "$RDDEPS/node-$NH5/.ready" ] && [ -f "$RDDEPS/node-$NH5/node_modules/fake/marker" ] && grep -qx 'NEW-F5' "$RDDEPS/node-$NH5/node_modules/fake/marker" && ! grep -qx 'OLD-F5' "$RDDEPS/node-$NH5/node_modules/fake/marker" && grep -q 'NEW-F5' "$RRH/rh/fac/out/rdj/deps-manifest/package-lock.json"; r=$?
[ "$r" = 0 ] || { echo "--F5 rc=$f5_r NH5=$NH5--"; tail -12 "$T/rd_f5" 2>/dev/null; ls -la "$RDDEPS/node-$NH5" 2>/dev/null; cat "$RDDEPS/node-$NH5/node_modules/fake/marker" 2>/dev/null; cat "$RRH/rh/fac/out/rdj/deps-manifest/package-lock.json" 2>/dev/null; }
ok "F5 远端旧工作树同路径 lockfile 是旧内容时必须用本机暂存的 deps-manifest 并核对 sha256 构建：新缓存产物含 NEW 而非 OLD" $r
rm -f "$RRH/rh/.local/bin/npm"

# F6 工作树内父目录是软链接且越界：node:link/secret.lock 必须被逐级校验告警忽略，绝不进 deps_plan 与远端 deps-manifest
F6EXT="$T/f6-ext"; mkdir -p "$F6EXT"; printf 'F6SECRET\n' > "$F6EXT/secret.lock"
rm -f "$RDWT/link"; ln -s "$F6EXT" "$RDWT/link"
mkdir -p "$RDWT/.factory"; printf 'FAC_REMOTE_DEPS=node:link/secret.lock\n' > "$RDWT/.factory/config"
rm -rf "$RRH/rh/fac/out/rdj/deps-manifest"
RD_ENV prepare > "$T/rd_f6" 2>&1; f6_r=$?
[ "$f6_r" = 0 ] && has "$(cat "$T/rd_f6")" '软链接' && has "$(cat "$T/rd_f6")" 'link/secret.lock' && [ "$(cat "$F6EXT/secret.lock")" = F6SECRET ] && [ ! -e "$RRH/rh/fac/out/rdj/deps-manifest/secret.lock" ] && [ ! -L "$RRH/rh/fac/out/rdj/deps-manifest/secret.lock" ]; r=$?
[ "$r" = 0 ] || { echo "--F6 rc=$f6_r--"; tail -12 "$T/rd_f6" 2>/dev/null; ls -la "$RRH/rh/fac/out/rdj/deps-manifest" 2>/dev/null; }
ok "F6 工作树内父目录软链接越界（node:link/secret.lock）被逐级校验告警忽略，外部文件不进入远端 deps-manifest" $r
rm -f "$RDWT/link" "$RDWT/.factory/config"; rmdir "$RDWT/.factory" 2>/dev/null || :

# 验收 F1 远端 deps-manifest 目标软链接防覆写：prepare 必须拒绝，外部受害目录原文件完好不被覆盖
VICTIM="$T/deps-manifest-victim"; mkdir -p "$VICTIM"
printf 'ORIGINAL-LOCK\n' > "$VICTIM/package-lock.json"
printf 'VICTIM-KEEP\n' > "$VICTIM/keep.txt"
mkdir -p "$RRH/rh/fac/out/rdj"
rm -rf "$RRH/rh/fac/out/rdj/deps-manifest"
ln -s "$VICTIM" "$RRH/rh/fac/out/rdj/deps-manifest"
printf '{"lockfileVersion":3,"fixture":"NEW-F5"}\n' > "$RDWT/package-lock.json"
RD_ENV prepare FAC_REMOTE_DEPS=node > "$T/rd_f1_neg" 2>&1; f1n_r=$?
[ "$f1n_r" != 0 ] && has "$(cat "$T/rd_f1_neg")" '软链接' && has "$(cat "$T/rd_f1_neg")" 'deps-manifest' && [ "$(cat "$VICTIM/package-lock.json")" = ORIGINAL-LOCK ] && [ "$(cat "$VICTIM/keep.txt")" = VICTIM-KEEP ] && [ -L "$RRH/rh/fac/out/rdj/deps-manifest" ]; r=$?
[ "$r" = 0 ] || { echo "--F1-neg rc=$f1n_r--"; tail -12 "$T/rd_f1_neg" 2>/dev/null; ls -la "$RRH/rh/fac/out/rdj" "$VICTIM" 2>/dev/null; }
ok "验收 F1 远端 deps-manifest 是指向外部目录的软链接时：prepare 逐级校验立刻拒绝报软链接并返回非零，外部目录原文件完好不被覆盖" $r
rm -f "$RRH/rh/fac/out/rdj/deps-manifest"

# ── #139 顶层未跟踪软链 .venv/node_modules 不算脏（不触发重派保护死锁），worktree 的 info/exclude 也写得对（离线假 ssh/rsync，不连网）──
SYM="$RR/symproj"; mkdir -p "$SYM"; git init -q -b main "$SYM"; git -C "$SYM" config user.name t; git -C "$SYM" config user.email t@e
printf '.venv/\nnode_modules/\n' > "$SYM/.gitignore"
echo base > "$SYM/base.txt"; git -C "$SYM" add -A; git -C "$SYM" commit -qm init
SYMWT="$SYM/_tmp/wt-sym"; git -C "$SYM" worktree add -q -b symw "$SYMWT"
SYMBARE="$RRH/rh/fac/symproj.git"; git init -q --bare "$SYMBARE"; git --git-dir="$SYMBARE" symbolic-ref HEAD refs/heads/symw
git -C "$SYM" push -q "$SYMBARE" main:refs/heads/main; git -C "$SYMWT" push -q "$SYMBARE" HEAD:refs/heads/symw
SYMDEPS="$T/sym-cache"; mkdir -p "$SYMDEPS/venv" "$SYMDEPS/nm"; printf 'venv-cache\n' > "$SYMDEPS/venv/marker"; printf 'nm-cache\n' > "$SYMDEPS/nm/marker"
SYM_ENV() { local job="$1" act="$2"; shift 2; mkdir -p "$SYM/_tmp/factory/$job/out-zcode"; printf '# 任务\n资源：cpu=0.5 mem=1。\n' > "$SYM/_tmp/factory/$job/brief.md"; env PATH="$RR/bin:$PATH" RR_HOME="$RRH" RR_SSH_LOG="$RR/ssh.log" FAC_HOST=rh FAC_JOB="$job" FAC_ENGINE=zcode FAC_ROLE=审查 FAC_WORKTREE="$SYMWT" FAC_BRIEF="$SYM/_tmp/factory/$job/brief.md" FAC_OUT="$SYM/_tmp/factory/$job/out-zcode" FAC_TMO=60 FAC_BASE=main FAC_PROJECT_ROOT="$SYM" FAC_PROJECT=symproj FAC_ENGINE_SCRIPT="$RR/eng" "$@" bash "$H/scripts/drivers/remote.sh" "$act"; }
sym_remote() { local job="$1"; rm -rf "$RRH/rh/fac/work/$job"; git clone -q "$SYMBARE" "$RRH/rh/fac/work/$job" -b symw 2>/dev/null; ln -s "$SYMDEPS/venv" "$RRH/rh/fac/work/$job/.venv"; ln -s "$SYMDEPS/nm" "$RRH/rh/fac/work/$job/node_modules"; }
# 正向 A：只有顶层软链（没有真实改动），不提前写 info/exclude；push 不得死锁，也不把软链收进提交
SYMHEAD0="$(git -C "$SYMWT" rev-parse HEAD)"
sym_remote symj
SYM_ENV symj push > "$T/sympush1" 2>&1; sym1=$?
[ "$sym1" = 0 ] && ! has "$(cat "$T/sympush1")" '重派保护：远程工作目录还有没进提交的东西' && [ "$(git -C "$SYMWT" rev-parse HEAD)" = "$SYMHEAD0" ] && ! git -C "$SYMWT" ls-tree -r --name-only HEAD | grep -qE '^(\.venv|node_modules)$'; sym_a=$?
# 正向 B：顶层软链 + 一处真实未提交代码改动；WIP 收进真实改动、不收软链，软链写进实际 info/exclude，同步回本机
sym_remote symj2; echo real-change > "$RRH/rh/fac/work/symj2/base.txt"
SYM_ENV symj2 push > "$T/sympush2" 2>&1; sym2=$?
SYMRW2="$RRH/rh/fac/work/symj2"
[ "$sym2" = 0 ] && ! has "$(cat "$T/sympush2")" '重派保护：远程工作目录还有没进提交的东西' && has "$(git -C "$SYMWT" log -1 --format=%s)" 'fac 在被掐断时替工人保存' && [ "$(git -C "$SYMWT" show HEAD:base.txt 2>/dev/null)" = real-change ] && ! git -C "$SYMWT" ls-tree -r --name-only HEAD | grep -qE '^(\.venv|node_modules)$' && [ "$(git --git-dir="$SYMBARE" rev-parse refs/heads/symw)" = "$(git -C "$SYMWT" rev-parse HEAD)" ] && grep -qxF '.venv' "$SYMRW2/.git/info/exclude" && grep -qxF 'node_modules' "$SYMRW2/.git/info/exclude" && [ -z "$(git -C "$SYMRW2" status --short --untracked-files=all 2>/dev/null)" ] && [ -L "$SYMRW2/.venv" ] && [ -L "$SYMRW2/node_modules" ] && [ "$(cat "$SYMDEPS/venv/marker")" = venv-cache ] && [ "$(cat "$SYMDEPS/nm/marker")" = nm-cache ]; sym_b=$?
[ "$sym_a" = 0 ] && [ "$sym_b" = 0 ]; sym_r=$?
[ "$sym_r" = 0 ] || { echo "--#139 pos sym1=$sym1 sym2=$sym2 a=$sym_a b=$sym_b--"; for f in sympush1 sympush2; do echo "[$f]"; tail -10 "$T/$f" 2>/dev/null; done; git -C "$SYMWT" log --oneline -3; git -C "$SYMWT" ls-tree -r --name-only HEAD; cat "$SYMRW2/.git/info/exclude" 2>/dev/null | tail -5; git -C "$SYMRW2" status --short 2>/dev/null; }
ok "#139 正向：.gitignore 写带尾斜杠 .venv/ 和 node_modules/、远程顶层是这两个软链（不提前写 info/exclude）时 remote.sh push 退 0 不报重派保护脏东西；只有软链不收进提交，带真实改动时 WIP 收进真实改动且不含软链、软链写进 info/exclude 且 git status 干净" $sym_r

# worktree（.git 是普通文件指向 gitdir）里 prepare 的 add_exclude 也要写进真实 info/exclude，父目录不存在时建出来
WTM="$RR/wtmain"; mkdir -p "$WTM"; git init -q -b main "$WTM"; git -C "$WTM" config user.name t; git -C "$WTM" config user.email t@e
echo base > "$WTM/base.txt"; git -C "$WTM" add base.txt; git -C "$WTM" commit -qm base
mkdir -p "$RRH/rh/fac/work"; rm -rf "$RRH/rh/fac/work/wtj"; git -C "$WTM" worktree add -q -b wtw "$RRH/rh/fac/work/wtj"
rm -rf "$WTM/.git/info" "$RRH/rh/fac/work/wtj/node_modules" "$RRH/rh/fac/work/wtj/.venv"
WTP="$RR/wtproj"; mkdir -p "$WTP"; git init -q -b main "$WTP"; git -C "$WTP" config user.name t; git -C "$WTP" config user.email t@e
printf '{"lockfileVersion":3,"fixture":"wt"}\n' > "$WTP/package-lock.json"; printf 'requests==2.0.0\n' > "$WTP/requirements.txt"
echo base > "$WTP/base.txt"; git -C "$WTP" add -A; git -C "$WTP" commit -qm init
WTWT="$WTP/_tmp/wt-wt"; git -C "$WTP" worktree add -q -b wtlocal "$WTWT"
mkdir -p "$WTP/_tmp/factory/wtj/out-zcode"; printf '# 任务\n资源：cpu=0.5 mem=1。\n' > "$WTP/_tmp/factory/wtj/brief.md"
WTDEPS="$RRH/rh/fac/tools/deps/wtproj"
WNH="$(python3 -c 'import hashlib,sys; print(hashlib.sha256(open(sys.argv[1],"rb").read()).hexdigest())' "$WTWT/package-lock.json")"
WPH="$(python3 -c 'import hashlib,sys; print(hashlib.sha256(open(sys.argv[1],"rb").read()).hexdigest())' "$WTWT/requirements.txt")"
mkdir -p "$WTDEPS/node-$WNH/node_modules/pkg" "$WTDEPS/py-$WPH/.venv/bin"
printf 'node-cache\n' > "$WTDEPS/node-$WNH/node_modules/pkg/marker"; printf '%s\n' "$WNH" > "$WTDEPS/node-$WNH/.ready"
printf 'py-cache\n' > "$WTDEPS/py-$WPH/.venv/bin/marker"; printf '%s\n' "$WPH" > "$WTDEPS/py-$WPH/.ready"
mkdir -p "$RRH/rh/.local/bin" "$RRH/rh/fac/kit/zcode"; cp "$H/scripts/engines/fac-path.sh" "$RRH/rh/fac/kit/zcode/"; printf '#!/bin/sh\nexit 0\n' > "$RRH/rh/.local/bin/zcode"; chmod +x "$RRH/rh/.local/bin/zcode"
env PATH="$RR/bin:$PATH" RR_HOME="$RRH" RR_SSH_LOG="$RR/ssh.log" FAC_HOST=rh FAC_JOB=wtj FAC_ENGINE=zcode FAC_ROLE=审查 FAC_WORKTREE="$WTWT" FAC_BRIEF="$WTP/_tmp/factory/wtj/brief.md" FAC_OUT="$WTP/_tmp/factory/wtj/out-zcode" FAC_TMO=60 FAC_BASE=main FAC_PROJECT_ROOT="$WTP" FAC_PROJECT=wtproj FAC_ENGINE_SCRIPT="$RR/eng" FAC_REMOTE_DEPS_INSTALL=off bash "$H/scripts/drivers/remote.sh" prepare > "$T/wtprep" 2>&1; wt_r=$?
WTEX="$(git -C "$RRH/rh/fac/work/wtj" rev-parse --git-path info/exclude 2>/dev/null)"; case "$WTEX" in /*) ;; '') ;; *) WTEX="$RRH/rh/fac/work/wtj/$WTEX";; esac
[ "$wt_r" = 0 ] && [ -f "$RRH/rh/fac/work/wtj/.git" ] && [ ! -d "$RRH/rh/fac/work/wtj/.git" ] && [ -L "$RRH/rh/fac/work/wtj/node_modules" ] && [ -L "$RRH/rh/fac/work/wtj/.venv" ] && [ -n "$WTEX" ] && [ -f "$WTEX" ] && grep -qxF 'node_modules' "$WTEX" && grep -qxF '.venv' "$WTEX" && [ -z "$(git -C "$RRH/rh/fac/work/wtj" status --porcelain --untracked-files=all 2>/dev/null)" ]; wt_ok=$?
[ "$wt_ok" = 0 ] || { echo "--#139 worktree rc=$wt_r ex=[$WTEX]--"; tail -10 "$T/wtprep" 2>/dev/null; ls -la "$RRH/rh/fac/work/wtj" 2>/dev/null; cat "$WTEX" 2>/dev/null; }
ok "#139 worktree 兼容：远程工作目录的 .git 是普通文件（git worktree gitdir）、info 目录不存在时，prepare 的 add_exclude 仍经 git rev-parse --git-path info/exclude 建父目录并把 node_modules/.venv 写进真实 exclude，git status 干净" $wt_ok

# 负向：真实普通文件 .venv/node_modules（非软链）绝不能被过滤，rstate 照旧报脏并触发 WIP 收尾
RP="$RR/realproj"; mkdir -p "$RP"; git init -q -b main "$RP"; git -C "$RP" config user.name t; git -C "$RP" config user.email t@e
printf '.venv/\nnode_modules/\n' > "$RP/.gitignore"; echo base > "$RP/base.txt"; git -C "$RP" add -A; git -C "$RP" commit -qm init
RPWT="$RP/_tmp/wt-real"; git -C "$RP" worktree add -q -b realw "$RPWT"
RPBARE="$RRH/rh/fac/realproj.git"; git init -q --bare "$RPBARE"; git --git-dir="$RPBARE" symbolic-ref HEAD refs/heads/realw; git -C "$RP" push -q "$RPBARE" main:refs/heads/main; git -C "$RPWT" push -q "$RPBARE" HEAD:refs/heads/realw
RPRW="$RRH/rh/fac/work/realj"; rm -rf "$RPRW"; git clone -q "$RPBARE" "$RPRW" -b realw 2>/dev/null; printf 'real-venv-file\n' > "$RPRW/.venv"; printf 'real-nm-file\n' > "$RPRW/node_modules"
mkdir -p "$RP/_tmp/factory/realj/out-zcode"; printf '# 任务\n资源：cpu=0.5 mem=1。\n' > "$RP/_tmp/factory/realj/brief.md"
env PATH="$RR/bin:$PATH" RR_HOME="$RRH" RR_SSH_LOG="$RR/ssh.log" FAC_HOST=rh FAC_JOB=realj FAC_ENGINE=zcode FAC_ROLE=审查 FAC_WORKTREE="$RPWT" FAC_BRIEF="$RP/_tmp/factory/realj/brief.md" FAC_OUT="$RP/_tmp/factory/realj/out-zcode" FAC_TMO=60 FAC_BASE=main FAC_PROJECT_ROOT="$RP" FAC_PROJECT=realproj FAC_ENGINE_SCRIPT="$RR/eng" bash "$H/scripts/drivers/remote.sh" push > "$T/realpush" 2>&1; real_r=$?
[ "$real_r" = 0 ] && ! has "$(cat "$T/realpush")" '重派保护：远程工作目录还有没进提交的东西' && [ "$(git -C "$RPWT" show HEAD:.venv 2>/dev/null)" = real-venv-file ] && [ "$(git -C "$RPWT" show HEAD:node_modules 2>/dev/null)" = real-nm-file ] && git -C "$RPWT" ls-tree HEAD .venv | grep -q '^100644 '; real_ok=$?
[ "$real_ok" = 0 ] || { echo "--#139 real rc=$real_r--"; tail -10 "$T/realpush" 2>/dev/null; git -C "$RPWT" ls-tree -r HEAD 2>/dev/null; }
ok "#139 负向：远程工作目录放的是真实普通文件 .venv/node_modules（非软链）时 rstate 绝不过滤，仍触发 WIP 收尾把它们按普通文件收进提交并同步，不会被当成软链忽略" $real_ok

# 负向：已被跟踪的软链被修改（非 ??）绝不能被过滤，照旧报脏触发重派保护
TP="$RR/trkproj"; mkdir -p "$TP"; git init -q -b main "$TP"; git -C "$TP" config user.name t; git -C "$TP" config user.email t@e
mkdir -p "$T/trk-targetA" "$T/trk-targetB"; echo A > "$T/trk-targetA/a"; echo B > "$T/trk-targetB/b"
ln -s "$T/trk-targetA" "$TP/.venv"; git -C "$TP" add .venv; git -C "$TP" commit -qm init
TPWT="$TP/_tmp/wt-trk"; git -C "$TP" worktree add -q -b trkw "$TPWT"
TPBARE="$RRH/rh/fac/trkproj.git"; git init -q --bare "$TPBARE"; git --git-dir="$TPBARE" symbolic-ref HEAD refs/heads/trkw; git -C "$TP" push -q "$TPBARE" main:refs/heads/main; git -C "$TPWT" push -q "$TPBARE" HEAD:refs/heads/trkw
TPRW="$RRH/rh/fac/work/trkj"; rm -rf "$TPRW"; git clone -q "$TPBARE" "$TPRW" -b trkw 2>/dev/null; rm -f "$TPRW/.venv"; ln -s "$T/trk-targetB" "$TPRW/.venv"
mkdir -p "$TP/_tmp/factory/trkj/out-zcode"; printf '# 任务\n资源：cpu=0.5 mem=1。\n' > "$TP/_tmp/factory/trkj/brief.md"
env PATH="$RR/bin:$PATH" RR_HOME="$RRH" RR_SSH_LOG="$RR/ssh.log" FAC_HOST=rh FAC_JOB=trkj FAC_ENGINE=zcode FAC_ROLE=审查 FAC_WORKTREE="$TPWT" FAC_BRIEF="$TP/_tmp/factory/trkj/brief.md" FAC_OUT="$TP/_tmp/factory/trkj/out-zcode" FAC_TMO=60 FAC_BASE=main FAC_PROJECT_ROOT="$TP" FAC_PROJECT=trkproj FAC_ENGINE_SCRIPT="$RR/eng" bash "$H/scripts/drivers/remote.sh" push > "$T/trkpush" 2>&1; trk_r=$?
[ "$trk_r" != 0 ] && has "$(cat "$T/trkpush")" '重派保护：远程工作目录还有没进提交的东西' && has "$(cat "$T/trkpush")" 'M .venv' && [ -d "$TPRW" ]; trk_ok=$?
[ "$trk_ok" = 0 ] || { echo "--#139 tracked rc=$trk_r--"; tail -10 "$T/trkpush" 2>/dev/null; git -C "$TPRW" status --short 2>/dev/null; }
ok "#139 负向：已被跟踪的软链 .venv 被改成指向别处（状态是 M 不是 ??）时 rstate 绝不过滤，照旧报脏触发重派保护并保留远程工作目录" $trk_ok

# v014 远程基线 ref 区分：主仓有 origin/main（旧正式版）与 origin/beta（含未转正提交），当前在基于 origin/main 的 hotfix 分支走 remote.sh 推送逻辑；
# 沙箱内 origin/main 必须是真实主线（hotfix 祖先），origin/beta 是真实 beta（不是 hotfix 祖先），不再把 beta 冒充 origin/main；BASE=main 的默认仓库行为不变。
RFP="$RR/refproj"; mkdir -p "$RFP"; git init -q -b main "$RFP"; git -C "$RFP" config user.name t; git -C "$RFP" config user.email t@e
printf 'main-old\n' > "$RFP/ver.txt"; git -C "$RFP" add ver.txt; git -C "$RFP" commit -qm main-old; RFMAIN="$(git -C "$RFP" rev-parse HEAD)"
git -C "$RFP" checkout -q -b beta; printf 'beta-new\n' > "$RFP/beta.txt"; git -C "$RFP" add beta.txt; git -C "$RFP" commit -qm beta-new; RFBETA="$(git -C "$RFP" rev-parse HEAD)"
git -C "$RFP" checkout -q main
git -C "$RFP" update-ref refs/remotes/origin/main "$RFMAIN"
git -C "$RFP" update-ref refs/remotes/origin/beta "$RFBETA"
RFWT="$RFP/_tmp/wt-ref"; git -C "$RFP" worktree add -q -b hotfix "$RFWT" "$RFMAIN"
printf 'fix\n' > "$RFWT/fix.txt"; git -C "$RFWT" add fix.txt; git -C "$RFWT" commit -qm hotfix-fix; RFHOT="$(git -C "$RFWT" rev-parse HEAD)"
mkdir -p "$RFP/_tmp/factory/refj/out-zcode"; printf '# 任务\n资源：cpu=0.5 mem=1。\n' > "$RFP/_tmp/factory/refj/brief.md"
REF_ENV() { local act="$1" job="$2"; shift 2; env PATH="$RR/bin:$PATH" RR_HOME="$RRH" RR_SSH_LOG="$RR/ssh.log" FAC_HOST=rh FAC_JOB="$job" FAC_ENGINE=zcode FAC_ROLE=审查 FAC_WORKTREE="$RFWT" FAC_BRIEF="$RFP/_tmp/factory/$job/brief.md" FAC_OUT="$RFP/_tmp/factory/$job/out-zcode" FAC_TMO=60 FAC_BASE=beta FAC_PROJECT_ROOT="$RFP" FAC_PROJECT=refproj FAC_ENGINE_SCRIPT="$RR/eng" "$@" bash "$H/scripts/drivers/remote.sh" "$act"; }
REF_ENV push refj > "$T/refpush" 2>&1; rfrc=$?
RFBARE="$RRH/rh/fac/refproj.git"
rm -rf "$RR/refclone"; git clone -q -b hotfix "$RFBARE" "$RR/refclone" 2>/dev/null; RCL="$RR/refclone"
rf_a=0; { [ "$rfrc" = 0 ] && [ "$(git --git-dir="$RFBARE" rev-parse refs/heads/main 2>/dev/null)" = "$RFMAIN" ] && [ "$(git --git-dir="$RFBARE" rev-parse refs/heads/beta 2>/dev/null)" = "$RFBETA" ] && [ "$(git --git-dir="$RFBARE" rev-parse refs/heads/hotfix 2>/dev/null)" = "$RFHOT" ]; } || rf_a=1
rf_b=0; { [ "$(git -C "$RCL" rev-parse origin/main 2>/dev/null)" = "$RFMAIN" ] && [ "$(git -C "$RCL" rev-parse origin/beta 2>/dev/null)" = "$RFBETA" ] && git -C "$RCL" merge-base --is-ancestor origin/main HEAD 2>/dev/null && ! git -C "$RCL" merge-base --is-ancestor origin/beta HEAD 2>/dev/null; } || rf_b=1
# 对照（默认分支就是 main，无 beta）：行为与既有完全一致，只推远程 main 和干活分支，不凭空造 beta ref
RFM="$RR/refmain"; mkdir -p "$RFM"; git init -q -b main "$RFM"; git -C "$RFM" config user.name t; git -C "$RFM" config user.email t@e
printf 'base\n' > "$RFM/base.txt"; git -C "$RFM" add base.txt; git -C "$RFM" commit -qm base; RFMMAIN="$(git -C "$RFM" rev-parse HEAD)"
git -C "$RFM" update-ref refs/remotes/origin/main "$RFMMAIN"
RFMWT="$RFM/_tmp/wt-refm"; git -C "$RFM" worktree add -q -b hotfix "$RFMWT" "$RFMMAIN"
printf 'fixm\n' > "$RFMWT/fix.txt"; git -C "$RFMWT" add fix.txt; git -C "$RFMWT" commit -qm hotfix-fixm; RFMHOT="$(git -C "$RFMWT" rev-parse HEAD)"
mkdir -p "$RFM/_tmp/factory/refmj/out-zcode"; printf '# 任务\n资源：cpu=0.5 mem=1。\n' > "$RFM/_tmp/factory/refmj/brief.md"
env PATH="$RR/bin:$PATH" RR_HOME="$RRH" RR_SSH_LOG="$RR/ssh.log" FAC_HOST=rh FAC_JOB=refmj FAC_ENGINE=zcode FAC_ROLE=审查 FAC_WORKTREE="$RFMWT" FAC_BRIEF="$RFM/_tmp/factory/refmj/brief.md" FAC_OUT="$RFM/_tmp/factory/refmj/out-zcode" FAC_TMO=60 FAC_BASE=main FAC_PROJECT_ROOT="$RFM" FAC_PROJECT=refmproj FAC_ENGINE_SCRIPT="$RR/eng" bash "$H/scripts/drivers/remote.sh" push > "$T/refmpush" 2>&1; rfrcm=$?
RFMBARE="$RRH/rh/fac/refmproj.git"
rf_c=0; { [ "$rfrcm" = 0 ] && [ "$(git --git-dir="$RFMBARE" rev-parse refs/heads/main 2>/dev/null)" = "$RFMMAIN" ] && [ "$(git --git-dir="$RFMBARE" rev-parse refs/heads/hotfix 2>/dev/null)" = "$RFMHOT" ] && [ -z "$(git --git-dir="$RFMBARE" rev-parse -q --verify refs/heads/beta 2>/dev/null)" ]; } || rf_c=1
[ "$rf_a$rf_b$rf_c" = 000 ]; rf_r=$?
[ "$rf_r" = 0 ] || { echo "--v014 remote refs rfrc=$rfrc rf_a=$rf_a rf_b=$rf_b rfrcm=$rfrcm rf_c=$rf_c MAIN=$RFMAIN BETA=$RFBETA HOT=$RFHOT--"; for f in refpush refmpush; do echo "[$f]"; tail -8 "$T/$f" 2>/dev/null; done; echo '[refs]'; git --git-dir="$RFBARE" for-each-ref 2>/dev/null; git --git-dir="$RFMBARE" for-each-ref 2>/dev/null; }
ok "v014 远程基线 ref 区分：BASE=beta 时远程 origin/main 是真实主线（hotfix 祖先）、origin/beta 是真实 beta（不是 hotfix 祖先），不再把 beta 冒充 origin/main；BASE=main 默认仓库行为与既有完全一致" $rf_r

# 28) v015 sanitize 安全漏口回归：--all 全量扫描与 ref_ok、非法 UTF-8 文件名、未跟踪嵌套 git 仓、损坏 .git 退回全目录、半跟踪 _tmp/
#     HELP/标签口径：无显式路径的 git 仓根扫描按 git ls-files --cached --others --exclude-standard 遵循 git 标准忽略规则
#     （.gitignore、.git/info/exclude、全局 core.excludesFile），仅当 --cached 无顶层 _tmp/ 文件时跳过未跟踪顶层 _tmp/；
#     --all 或显式路径强制全量（只跳过 .git）；git 枚举失败或 toplevel 不一致退回全目录扫描并提示、照常扫 _tmp/
V15ROOT="$T/v15san"; rm -rf "$V15ROOT"; mkdir -p "$V15ROOT"
V15REF="$V15ROOT/refgit"; mkdir -p "$V15REF"; git init -q "$V15REF"; git -C "$V15REF" config user.name t; git -C "$V15REF" config user.email t@e
printf '.env\n' > "$V15REF/.gitignore"; echo ref > "$V15REF/readme.txt"; git -C "$V15REF" add -A; git -C "$V15REF" commit -qm init
printf 'API_KEY=sk-live-RefGitIgnoreSecret99887766\n' > "$V15REF/.env"
python3 "$H/scripts/sanitize.py" scan --all --root "$V15REF" > "$T/v15allo" 2> "$T/v15alle"; v15a=$?
python3 "$H/scripts/sanitize.py" scan --root "$V15REF" > "$T/v15plo" 2> "$T/v15ple"; v15ap=$?
has "$(cat "$T/v15alle")" '.env:1:' && ! grep -q 'RefGitIgnoreSecret99887766' "$T/v15allo" "$T/v15alle"; v15a1=$?
[ "$v15a" = 2 ] && [ "$v15a1" = 0 ] && [ "$v15ap" = 0 ] && [ ! -s "$T/v15ple" ]; v15aok=$?
V15IGN="$V15ROOT/ign"; mkdir -p "$V15IGN/_tmp/wt-demo"; git init -q "$V15IGN"; git -C "$V15IGN" config user.name t; git -C "$V15IGN" config user.email t@e
printf '_tmp/\n' > "$V15IGN/.gitignore"; git -C "$V15IGN" add .gitignore; git -C "$V15IGN" commit -qm init
printf 'API_KEY=sk-live-IgnoredTmpLeak99887766\n' > "$V15IGN/_tmp/wt-demo/leak.py"
python3 "$H/scripts/sanitize.py" scan --root "$V15IGN" > "$T/v15ign0o" 2> "$T/v15ign0e"; v15i0=$?
python3 "$H/scripts/sanitize.py" scan --all --root "$V15IGN" > "$T/v15ign1o" 2> "$T/v15ign1e"; v15i1=$?
has "$(cat "$T/v15ign1e")" '_tmp/wt-demo/leak.py:1:' && ! grep -q 'IgnoredTmpLeak99887766' "$T/v15ign0o" "$T/v15ign0e" "$T/v15ign1o" "$T/v15ign1e"; v15i2=$?
[ "$v15i0" = 0 ] && [ "$v15i1" = 2 ] && [ "$v15i2" = 0 ]; v15iok=$?
# ref_ok 必须用 --all：只读参考目录本身是忽略 .env 的 git 仓时拒推（退非 0，远程收不到 .env）
V15RP="$RR/v15proj"; rm -rf "$V15RP"; mkdir -p "$V15RP"; git init -q -b main "$V15RP"; git -C "$V15RP" config user.name t; git -C "$V15RP" config user.email t@e
echo base > "$V15RP/base.txt"; git -C "$V15RP" add base.txt; git -C "$V15RP" commit -qm base
V15WT="$V15RP/_tmp/wt-v15"; git -C "$V15RP" worktree add -q -b v15w "$V15WT"
mkdir -p "$V15RP/_tmp/factory/v15j/out-zcode"; printf '# 任务\n资源：cpu=0.5 mem=1。\n' > "$V15RP/_tmp/factory/v15j/brief.md"
mkdir -p "$V15WT/_ref"; git init -q "$V15WT/_ref"; git -C "$V15WT/_ref" config user.name t; git -C "$V15WT/_ref" config user.email t@e
printf '.env\n' > "$V15WT/_ref/.gitignore"; echo ref > "$V15WT/_ref/note.txt"; git -C "$V15WT/_ref" add -A; git -C "$V15WT/_ref" commit -qm init
printf 'API_KEY=sk-live-RefGitIgnoreSecret99887766\n' > "$V15WT/_ref/.env"
env PATH="$RR/bin:$PATH" RR_HOME="$RRH" RR_SSH_LOG="$RR/ssh.log" FAC_HOST=rh FAC_JOB=v15j FAC_ENGINE=zcode FAC_ROLE=审查 FAC_WORKTREE="$V15WT" FAC_BRIEF="$V15RP/_tmp/factory/v15j/brief.md" FAC_OUT="$V15RP/_tmp/factory/v15j/out-zcode" FAC_TMO=60 FAC_BASE=main FAC_PROJECT_ROOT="$V15RP" FAC_PROJECT=v15proj FAC_ENGINE_SCRIPT="$RR/eng" bash "$H/scripts/drivers/remote.sh" push > "$T/v15push" 2>&1; v15prc=$?
has "$(cat "$T/v15push")" '_ref' && has "$(cat "$T/v15push")" '密钥' && [ ! -e "$RRH/rh/fac/out/v15j/ref/.env" ] && [ ! -e "$RRH/rh/fac/work/v15j/_ref/.env" ]; v15p1=$?
[ "$v15prc" != 0 ] && [ "$v15p1" = 0 ]; v15pok=$?
# 非法 UTF-8 字节文件名（已跟踪含密文件）根扫描必退 2、报路径行号且不回显原文；macOS APFS 拒创建时跳过该子断言
V15NU="$V15ROOT/nu"; mkdir -p "$V15NU"; git init -q "$V15NU"; git -C "$V15NU" config user.name t; git -C "$V15NU" config user.email t@e
v15nu_skip=0; v15nuok=1
if python3 - "$V15NU" <<'EOV15NU'
import os, sys
try:
    p = os.path.join(sys.argv[1], os.fsdecode(b"bad\xff.py"))
    with open(p, "w") as f:
        f.write('token = "ghp_RealTokenAbCdEfGhIjKlMnOpQrStUv"\n')
except OSError:
    sys.exit(3)
EOV15NU
then
  git -C "$V15NU" add -A; git -C "$V15NU" commit -qm init
  python3 "$H/scripts/sanitize.py" scan --root "$V15NU" > "$T/v15nuo" 2> "$T/v15nue"; v15nrc=$?
  has "$(cat "$T/v15nue" | cat -v)" 'bad' && has "$(cat "$T/v15nue" | cat -v)" '.py:1:' && ! grep -q 'RealTokenAbCdEfGhIjKlMnOpQrStUv' "$T/v15nuo" "$T/v15nue"; v15nu2=$?
  [ "$v15nrc" = 2 ] && [ "$v15nu2" = 0 ]; v15nuok=$?
else
  v15nu_skip=1
fi
# 仓内嵌未跟踪子 git 仓：目录条目必须递归扫描（跳 .git），含真密钥必退 2
V15NEST="$V15ROOT/nest"; mkdir -p "$V15NEST"; git init -q "$V15NEST"; git -C "$V15NEST" config user.name t; git -C "$V15NEST" config user.email t@e
echo base > "$V15NEST/base.txt"; git -C "$V15NEST" add base.txt; git -C "$V15NEST" commit -qm init
mkdir -p "$V15NEST/inner"; git init -q "$V15NEST/inner"; printf 'API_KEY=sk-live-NestedRepoSecret99887766\n' > "$V15NEST/inner/leak.txt"
python3 "$H/scripts/sanitize.py" scan --root "$V15NEST" > "$T/v15no" 2> "$T/v15ne"; v15nrc=$?
has "$(cat "$T/v15ne")" 'inner/leak.txt:1:' && ! grep -q 'NestedRepoSecret99887766' "$T/v15no" "$T/v15ne"; v15n1=$?
[ "$v15nrc" = 2 ] && [ "$v15n1" = 0 ]; v15nestok=$?
# 损坏/空 .git 目录（外层仓忽略目录内 + 仓外）：toplevel 不一致或 git 枚举失败都退回全目录扫描并打提示，_tmp/x.env 必扫必拦
V15BO="$V15ROOT/brokenouter"; mkdir -p "$V15BO"; git init -q "$V15BO"; git -C "$V15BO" config user.name t; git -C "$V15BO" config user.email t@e
printf 'ignored/\n' > "$V15BO/.gitignore"; git -C "$V15BO" add .gitignore; git -C "$V15BO" commit -qm init
mkdir -p "$V15BO/ignored/badrepo/.git" "$V15BO/ignored/badrepo/_tmp"; printf 'API_KEY=sk-live-BrokenGitSecret99887766\n' > "$V15BO/ignored/badrepo/_tmp/x.env"
python3 "$H/scripts/sanitize.py" scan --root "$V15BO/ignored/badrepo" > "$T/v15b1o" 2> "$T/v15b1e"; v15b1=$?
V15BA="$V15ROOT/brokenalone"; mkdir -p "$V15BA/.git" "$V15BA/_tmp"; printf 'API_KEY=sk-live-AloneBrokenSecret99887766\n' > "$V15BA/_tmp/x.env"
python3 "$H/scripts/sanitize.py" scan --root "$V15BA" > "$T/v15b2o" 2> "$T/v15b2e"; v15b2=$?
has "$(cat "$T/v15b1e")" '提示：git 枚举失败，已退回全目录扫描' && has "$(cat "$T/v15b1e")" '_tmp/x.env:1:' && has "$(cat "$T/v15b2e")" '提示：git 枚举失败，已退回全目录扫描' && has "$(cat "$T/v15b2e")" '_tmp/x.env:1:' && ! grep -qE 'BrokenGitSecret99887766|AloneBrokenSecret99887766' "$T/v15b1o" "$T/v15b1e" "$T/v15b2o" "$T/v15b2e"; v15b3=$?
[ "$v15b1" = 2 ] && [ "$v15b2" = 2 ] && [ "$v15b3" = 0 ]; v15brok=$?
# 半跟踪 _tmp/（无 .gitignore、先 git add _tmp/keep.txt 再新增未跟踪含密 _tmp/new_leak.py）根扫描必退 2
V15HALF="$V15ROOT/half"; mkdir -p "$V15HALF/_tmp"; git init -q "$V15HALF"; git -C "$V15HALF" config user.name t; git -C "$V15HALF" config user.email t@e
echo keep > "$V15HALF/_tmp/keep.txt"; git -C "$V15HALF" add _tmp/keep.txt
printf 'API_KEY=sk-live-HalfTrackedSecret99887766\n' > "$V15HALF/_tmp/new_leak.py"
python3 "$H/scripts/sanitize.py" scan --root "$V15HALF" > "$T/v15ho" 2> "$T/v15he"; v15h=$?
has "$(cat "$T/v15he")" '_tmp/new_leak.py:1:' && ! grep -q 'HalfTrackedSecret99887766' "$T/v15ho" "$T/v15he"; v15h1=$?
[ "$v15h" = 2 ] && [ "$v15h1" = 0 ]; v15halfok=$?
python3 "$H/scripts/sanitize.py" --help > "$T/v15help" 2>&1; v15hrc=$?
has "$(cat "$T/v15help")" '--all' && has "$(cat "$T/v15help")" 'core.excludesFile' && has "$(cat "$T/v15help")" '--show-toplevel' && has "$(cat "$T/v15help")" '退回全目录扫描'; v15h2=$?
[ "$v15hrc" = 0 ] && [ "$v15h2" = 0 ]; v15helpok=$?
[ "$v15aok" = 0 ] && [ "$v15iok" = 0 ] && [ "$v15pok" = 0 ] && { [ "$v15nu_skip" = 1 ] || [ "$v15nuok" = 0 ]; } && [ "$v15nestok" = 0 ] && [ "$v15brok" = 0 ] && [ "$v15halfok" = 0 ] && [ "$v15helpok" = 0 ]; r=$?
[ "$r" = 0 ] || { echo "--v15 a=$v15a/$v15aok($v15ap) i=$v15i0/$v15i1/$v15iok p=$v15prc/$v15pok nu=${v15nu_skip}/$v15nuok nest=$v15nrc/$v15nestok brok=$v15b1/$v15b2/$v15brok half=$v15h/$v15halfok help=$v15hrc/$v15helpok--"; for f in v15alle v15ign1e v15push v15nue v15ne v15b1e v15b2e v15he v15help; do echo "[$f]"; cat "$T/$f" 2>/dev/null | cat -v; done; }
ok "v015 sanitize 安全回归：无显式路径的 git 仓根扫描按 git ls-files --cached --others --exclude-standard 遵循 git 标准忽略规则（.gitignore/.git/info/exclude/core.excludesFile，全未跟踪顶层 _tmp/ 跳过），--all/显式路径强制全量（--all 扫忽略的 .env/_tmp 洩漏与 ref_ok 拒推）；非法 UTF-8 文件名已跟踪含密退 2 报路径行号；未跟踪嵌套 git 仓递归扫描必拦；空/损坏 .git（仓内外）提示并退回全目录扫描照扫 _tmp/；半跟踪 _tmp/new_leak.py 必拦；均不回显原文；HELP 写明 git 标准忽略规则、--all/显式路径全量、toplevel 核对与退回行为" $r

# 29) v015 返工收口：F1 参考目录 .git/config 带口令 URL 双防线（sanitize --all 扫 .git/config + remote ref_ok 拒推 + ref_stage rsync exclude .git）
#     F2 scan 显式不存在的路径退 2 报中文错；F3 --rev 非 UTF-8 路径与工作区报错文件名完全一致（无 U+FFFD）
V16ROOT="$T/v015r2"; rm -rf "$V16ROOT"; mkdir -p "$V16ROOT"
V16CFG="$V16ROOT/refcfg"; mkdir -p "$V16CFG"; git init -q "$V16CFG"; git -C "$V16CFG" config user.name t; git -C "$V16CFG" config user.email t@e
echo ref > "$V16CFG/readme.txt"; git -C "$V16CFG" add -A; git -C "$V16CFG" commit -qm init
git -C "$V16CFG" remote add origin 'https://user:Secr3tPass99!@git.example.com/org/repo.git'
python3 "$H/scripts/sanitize.py" scan --all --root "$V16CFG" > "$T/v16cfgo" 2> "$T/v16cfge"; v16cfgr=$?
has "$(cat "$T/v16cfge")" '.git/config:' && has "$(cat "$T/v16cfge")" 'URL 里的口令' && ! grep -q 'Secr3tPass99' "$T/v16cfgo" "$T/v16cfge"; v16cfg1=$?
V16NEST="$V16ROOT/nested"; mkdir -p "$V16NEST/sub"; echo ok > "$V16NEST/a.txt"; git init -q "$V16NEST/sub"; git -C "$V16NEST/sub" config user.name t; git -C "$V16NEST/sub" config user.email t@e
git -C "$V16NEST/sub" remote add origin 'https://user:NestedSecr3t88!@git.example.com/x.git'
python3 "$H/scripts/sanitize.py" scan --all --root "$V16NEST" > "$T/v16nesto" 2> "$T/v16neste"; v16nestr=$?
has "$(cat "$T/v16neste")" 'sub/.git/config:' && ! grep -q 'NestedSecr3t88' "$T/v16nesto" "$T/v16neste"; v16nest1=$?
V16P="$RR/v15r2proj"; rm -rf "$V16P"; mkdir -p "$V16P"; git init -q -b main "$V16P"; git -C "$V16P" config user.name t; git -C "$V16P" config user.email t@e
echo base > "$V16P/base.txt"; git -C "$V16P" add base.txt; git -C "$V16P" commit -qm base
V16WT="$V16P/_tmp/wt-v15r2"; git -C "$V16P" worktree add -q -b v15r2w "$V16WT"
for j in v15r2j v15r2k; do mkdir -p "$V16P/_tmp/factory/$j/out-zcode"; printf '# 任务\n资源：cpu=0.5 mem=1。\n' > "$V16P/_tmp/factory/$j/brief.md"; done
mkdir -p "$V16WT/_ref"; git init -q "$V16WT/_ref"; git -C "$V16WT/_ref" config user.name t; git -C "$V16WT/_ref" config user.email t@e
echo ref > "$V16WT/_ref/note.txt"; git -C "$V16WT/_ref" add -A; git -C "$V16WT/_ref" commit -qm init
git -C "$V16WT/_ref" remote add origin 'https://user:Secr3tPass99!@git.example.com/org/repo.git'
env PATH="$RR/bin:$PATH" RR_HOME="$RRH" RR_SSH_LOG="$RR/ssh.log" FAC_HOST=rh FAC_JOB=v15r2j FAC_ENGINE=zcode FAC_ROLE=审查 FAC_WORKTREE="$V16WT" FAC_BRIEF="$V16P/_tmp/factory/v15r2j/brief.md" FAC_OUT="$V16P/_tmp/factory/v15r2j/out-zcode" FAC_TMO=60 FAC_BASE=main FAC_PROJECT_ROOT="$V16P" FAC_PROJECT=v15r2proj FAC_ENGINE_SCRIPT="$RR/eng" bash "$H/scripts/drivers/remote.sh" push > "$T/v16refrej" 2>&1; v16rej=$?
has "$(cat "$T/v16refrej")" '_ref' && has "$(cat "$T/v16refrej")" '密钥' && ! grep -q 'Secr3tPass99' "$T/v16refrej" && [ ! -e "$RRH/rh/fac/out/v15r2j/ref/note.txt" ] && [ ! -e "$RRH/rh/fac/out/v15r2j/ref/.git/config" ]; v16rej1=$?
rm -rf "$V16WT/_ref"; mkdir -p "$V16WT/_ref"; git init -q "$V16WT/_ref"; git -C "$V16WT/_ref" config user.name t; git -C "$V16WT/_ref" config user.email t@e
echo cleanref > "$V16WT/_ref/note.txt"; git -C "$V16WT/_ref" add -A; git -C "$V16WT/_ref" commit -qm init
mkdir -p "$RRH/rh/fac/out/v15r2k/ref/.git"; echo stale > "$RRH/rh/fac/out/v15r2k/ref/.git/config"
env PATH="$RR/bin:$PATH" RR_HOME="$RRH" RR_SSH_LOG="$RR/ssh.log" FAC_HOST=rh FAC_JOB=v15r2k FAC_ENGINE=zcode FAC_ROLE=审查 FAC_WORKTREE="$V16WT" FAC_BRIEF="$V16P/_tmp/factory/v15r2k/brief.md" FAC_OUT="$V16P/_tmp/factory/v15r2k/out-zcode" FAC_TMO=60 FAC_BASE=main FAC_PROJECT_ROOT="$V16P" FAC_PROJECT=v15r2proj FAC_ENGINE_SCRIPT="$RR/eng" bash "$H/scripts/drivers/remote.sh" push > "$T/v16refok" 2>&1; v16okr=$?
[ "$v16okr" = 0 ] && [ "$(cat "$RRH/rh/fac/out/v15r2k/ref/note.txt" 2>/dev/null)" = cleanref ] && [ ! -e "$RRH/rh/fac/out/v15r2k/ref/.git" ]; v16ok1=$?
{ [ "$v16cfgr" = 2 ] && [ "$v16cfg1" = 0 ] && [ "$v16nestr" = 2 ] && [ "$v16nest1" = 0 ] && [ "$v16rej" != 0 ] && [ "$v16rej1" = 0 ] && [ "$v16ok1" = 0 ]; }; v16f1ok=$?
# F2：显式不存在的路径不得静默退 0；存在的显式路径照常扫描
V16F2="$V16ROOT/pathexist"; mkdir -p "$V16F2"; echo ok > "$V16F2/a.txt"
python3 "$H/scripts/sanitize.py" scan --root "$V16F2" no_such_file.py > "$T/v16f2o" 2> "$T/v16f2e"; v16f2r=$?
python3 "$H/scripts/sanitize.py" scan --root "$V16F2" a.txt > "$T/v16f2po" 2> "$T/v16f2pe"; v16f2pr=$?
has "$(cat "$T/v16f2e")" '扫描路径不存在' && has "$(cat "$T/v16f2e")" 'no_such_file.py' && [ ! -s "$T/v16f2o" ] && [ ! -s "$T/v16f2pe" ]; v16f2a=$?
[ "$v16f2r" = 2 ] && [ "$v16f2pr" = 0 ] && [ "$v16f2a" = 0 ]; v16f2ok=$?
# F3：非 UTF-8 文件名含密文件，工作区根扫描与 --rev HEAD 都退 2，报错路径显示完全一致且无 U+FFFD（macOS APFS 不支持时跳过）
V16NU="$V16ROOT/nu2"; mkdir -p "$V16NU"; git init -q "$V16NU"; git -C "$V16NU" config user.name t; git -C "$V16NU" config user.email t@e
v16nu_skip=0; v16nuok=1
if python3 - "$V16NU" <<'EOV16NU2'
import os, sys
try:
    p = os.path.join(sys.argv[1], os.fsdecode(b"bad\xff.py"))
    with open(p, "w") as f:
        f.write('token = "ghp_RealTokenAbCdEfGhIjKlMnOpQrStUv"\n')
except OSError:
    sys.exit(3)
EOV16NU2
then
  git -C "$V16NU" add -A; git -C "$V16NU" commit -qm init
  python3 "$H/scripts/sanitize.py" scan --root "$V16NU" > "$T/v16nuwso" 2> "$T/v16nuse"; v16nuws=$?
  python3 "$H/scripts/sanitize.py" scan --root "$V16NU" --rev HEAD > "$T/v16nurevo" 2> "$T/v16nureve"; v16nurev=$?
  v16nuwsl="$(grep '^敏感内容：' "$T/v16nuse" | head -1)"
  v16nurevl="$(grep '^敏感内容：' "$T/v16nureve" | head -1)"
  python3 - "$T/v16nuse" "$T/v16nureve" <<'EOV16NU3'
import sys
bad = b"\xef\xbf\xbd"
sys.exit(1 if any(bad in open(p, "rb").read() for p in sys.argv[1:]) else 0)
EOV16NU3
  v16nofd=$?
  [ "$v16nuws" = 2 ] && [ "$v16nurev" = 2 ] && [ -n "$v16nuwsl" ] && [ "$v16nuwsl" = "$v16nurevl" ] && has "$v16nuwsl" 'bad\xff.py:1:' && [ "$v16nofd" = 0 ] && ! grep -q 'RealTokenAbCdEfGhIjKlMnOpQrStUv' "$T/v16nuwso" "$T/v16nuse" "$T/v16nurevo" "$T/v16nureve"; v16nuok=$?
else
  v16nu_skip=1
fi
[ "$v16f1ok" = 0 ] && [ "$v16f2ok" = 0 ] && { [ "$v16nu_skip" = 1 ] || [ "$v16nuok" = 0 ]; }; r=$?
[ "$r" = 0 ] || { echo "--v16 f1=$v16f1ok(cfg=$v16cfgr/$v16cfg1 nest=$v16nestr/$v16nest1 rej=$v16rej/$v16rej1 ok=$v16okr/$v16ok1) f2=$v16f2ok($v16f2r/$v16f2pr/$v16f2a) nu=${v16nu_skip}/$v16nuok(ws=$v16nuws rev=$v16nurev wsline=[$v16nuwsl] revline=[$v16nurevl])--"; for f in v16cfge v16neste v16refrej v16refok v16f2e v16nuse v16nureve; do echo "[$f]"; cat "$T/$f" 2>/dev/null | cat -v; done; }
ok "v015 返工收口：参考目录 git 仓 .git/config 带口令 URL 时 sanitize --all 退 2（顶层/嵌套仓都扫且不回显口令）、remote.sh ref_ok 拒推且 ref_stage rsync --exclude .git --delete-excluded 后远程无 .git；scan 显式不存在路径退 2 报“扫描路径不存在”且存在路径照常扫；非 UTF-8 文件名工作区与 --rev HEAD 报错路径一致为 bad\xff.py 无 U+FFFD" $r

# ── #225 远端递归子目录 lockfile 与 Node 主版本探测/切换/不满足快退（全假 node 替身、离线）──
NDP="$T/ndplan"; mkdir -p "$NDP/shell" "$NDP/web" "$NDP/apps/x" "$NDP/deep/one/two" "$NDP/node_modules/x"
printf '{"workspaces":["apps/*"]}\n' > "$NDP/package.json"
printf '{"lockfileVersion":3,"n":1}\n' > "$NDP/package-lock.json"
printf '{"lockfileVersion":3,"n":2}\n' > "$NDP/shell/package-lock.json"
printf 'lock\n' > "$NDP/web/pnpm-lock.yaml"; printf 'lock\n' > "$NDP/apps/x/yarn.lock"
printf 'lock\n' > "$NDP/deep/one/two/package-lock.json"; printf 'lock\n' > "$NDP/node_modules/x/package-lock.json"
printf 'requests==1\n' > "$NDP/shell/requirements.txt"
python3 - "$H/scripts" "$NDP" <<'PYND'
import sys; sys.path.insert(0, sys.argv[1]); import remote_deps
rows = remote_deps.plan(sys.argv[2])
assert rows and rows[0]["rel_dir"] == "." and rows[0]["slot"] == "00__root__package-lock.json", rows
slots = [r["slot"] for r in rows]; assert len(slots) == len(set(slots)), slots
rels = {(r["rel_dir"], r["lock_name"]) for r in rows}
assert ("shell","package-lock.json") in rels and ("web","pnpm-lock.yaml") in rels and ("apps/x","yarn.lock") in rels and ("shell","requirements.txt") in rels, rels
assert not any("deep/one/two" in r["rel"] or "node_modules" in r["rel"] for r in rows), rows
for r in rows:
    assert ".." not in r["rel"].split("/") and not r["rel"].startswith("/") and r["rel_dir"] in (".", "shell", "web", "apps/x"), r
assert any("__shell__package-lock.json" in s for s in slots), slots
PYND
nd_p1=$?
NDN="$T/ndnode"; mkdir -p "$NDN/shell"; printf '{"engines":{"node":">=96"}}\n' > "$NDN/package.json"
printf '{"engines":{"node":"^98.0.0"}}\n' > "$NDN/shell/package.json"; printf '{"lockfileVersion":3}\n' > "$NDN/shell/package-lock.json"
printf '90.11.0\n' > "$NDN/.nvmrc"
python3 - "$H/scripts" "$NDN" "$T/ndnone" <<'PYNDM'
import os, sys; sys.path.insert(0, sys.argv[1]); import remote_deps
w = sys.argv[2]
assert remote_deps.required_node_major(w, {"FAC_NODE_MIN":"98"}) == 98
assert remote_deps.required_node_major(w, {}) == 90
os.remove(w + "/.nvmrc")
assert remote_deps.required_node_major(w, {}) == 98
for spec in ("98", "98.x", "^98.0.0", ">=98"): assert remote_deps.spec_minimum_major(spec) == 98, spec
os.makedirs(sys.argv[3], exist_ok=True)
assert remote_deps.required_node_major(sys.argv[3], {}) is None
PYNDM
nd_p2=$?

# Node 主版本探测：假 node v94 在 PATH(.local/bin)、v96 在 fnm、v98 在 nvm -> prepare 选 v98 写 FAC_EXTRA_PATH；
# 多目录缓存命中后 shell/node_modules 软链到共享缓存、exclude 写 /shell/node_modules、git status 干净；start 工人 PATH 拿到 v98
ND="$RR/ndproj"; mkdir -p "$ND/shell"; git init -q -b main "$ND"; git -C "$ND" config user.name t; git -C "$ND" config user.email t@e
echo base > "$ND/base.txt"; printf '{"name":"nd","engines":{"node":">=98"}}\n' > "$ND/package.json"
printf '{"lockfileVersion":3,"fixture":"nd-root"}\n' > "$ND/package-lock.json"
printf '{"name":"shell"}\n' > "$ND/shell/package.json"; printf '{"lockfileVersion":3,"fixture":"nd-shell"}\n' > "$ND/shell/package-lock.json"
printf '_tmp/\n' > "$ND/.gitignore"; git -C "$ND" add -A; git -C "$ND" commit -qm nd
NDWT="$ND/_tmp/wt-nd"; git -C "$ND" worktree add -q -b ndw "$NDWT"
mkdir -p "$ND/_tmp/factory/ndj/out-zcode"; printf '# 任务\n资源：cpu=0.5 mem=1。\n' > "$ND/_tmp/factory/ndj/brief.md"
NDBARE="$RRH/rh/fac/ndproj.git"
ND_ENV() { local act="$1"; shift; env PATH="$RR/bin:$PATH" RR_HOME="$RRH" RR_SSH_LOG="$RR/ssh.log" FAC_HOST=rh FAC_JOB=ndj FAC_ENGINE=zcode FAC_ROLE=审查 FAC_WORKTREE="$NDWT" FAC_BRIEF="$ND/_tmp/factory/ndj/brief.md" FAC_OUT="$ND/_tmp/factory/ndj/out-zcode" FAC_TMO=60 FAC_BASE=main FAC_PROJECT_ROOT="$ND" FAC_PROJECT=ndproj FAC_ENGINE_SCRIPT="$RR/eng" "$@" bash "$H/scripts/drivers/remote.sh" "$act"; }
mkdir -p "$RRH/rh/.local/bin" "$RRH/rh/.nvm/versions/node/v98.2.0/bin" "$RRH/rh/.fnm/node-versions/v96.0.0/installation/bin"
printf '#!/bin/sh\necho v94.19.5\n' > "$RRH/rh/.local/bin/node"; chmod +x "$RRH/rh/.local/bin/node"
printf '#!/bin/sh\necho v96.1.0\n' > "$RRH/rh/.fnm/node-versions/v96.0.0/installation/bin/node"; chmod +x "$RRH/rh/.fnm/node-versions/v96.0.0/installation/bin/node"
printf '#!/bin/sh\necho v98.2.0\n' > "$RRH/rh/.nvm/versions/node/v98.2.0/bin/node"; chmod +x "$RRH/rh/.nvm/versions/node/v98.2.0/bin/node"
printf '#!/bin/sh\nexit 0\n' > "$RRH/rh/.local/bin/zcode"; chmod +x "$RRH/rh/.local/bin/zcode"
ND_ENV push > "$T/ndpush" 2>&1; nd_push=$?
NDDEPS="$RRH/rh/fac/tools/deps/ndproj"
NDH="$(python3 -c 'import hashlib,sys; print(hashlib.sha256(open(sys.argv[1],"rb").read()).hexdigest())' "$NDWT/package-lock.json")"
NDSH="$(python3 -c 'import hashlib,sys; print(hashlib.sha256(open(sys.argv[1],"rb").read()).hexdigest())' "$NDWT/shell/package-lock.json")"
mkdir -p "$NDDEPS/node-$NDH/node_modules/pkg" "$NDDEPS/node-$NDSH/node_modules/pkg"
printf 'root-cache\n' > "$NDDEPS/node-$NDH/node_modules/pkg/marker"; printf '%s\n' "$NDH" > "$NDDEPS/node-$NDH/.ready"
printf 'shell-cache\n' > "$NDDEPS/node-$NDSH/node_modules/pkg/marker"; printf '%s\n' "$NDSH" > "$NDDEPS/node-$NDSH/.ready"
rm -rf "$RRH/rh/fac/work/ndj"; git clone -q "$NDBARE" "$RRH/rh/fac/work/ndj" -b ndw 2>/dev/null
ND_ENV prepare FAC_REMOTE_DEPS_INSTALL=off > "$T/ndprep" 2>&1; nd_prep=$?
NDRW="$RRH/rh/fac/work/ndj"
NDEX="$(git -C "$NDRW" rev-parse --git-path info/exclude 2>/dev/null)"; case "$NDEX" in /*) ;; '') ;; *) NDEX="$NDRW/$NDEX";; esac
[ "$nd_prep" = 0 ] && [ "$(cat "$RRH/rh/fac/out/ndj/node-bin" 2>/dev/null)" = "$RRH/rh/.nvm/versions/node/v98.2.0/bin" ] && [ -L "$NDRW/shell/node_modules" ] && [ "$(readlink "$NDRW/shell/node_modules")" = "$NDDEPS/node-$NDSH/node_modules" ] && [ -L "$NDRW/node_modules" ] && [ "$(readlink "$NDRW/node_modules")" = "$NDDEPS/node-$NDH/node_modules" ]; nd_a=$?
grep -qxF 'node_modules' "$NDEX" 2>/dev/null && grep -qxF '/shell/node_modules' "$NDEX" 2>/dev/null && [ -z "$(git -C "$NDRW" status --porcelain --untracked-files=all 2>/dev/null)" ] && ls "$RRH/rh/fac/out/ndj/deps-manifest" 2>/dev/null | grep -q '__shell__package-lock.json' && [ -f "$RRH/rh/fac/out/ndj/deps-manifest/package-lock.json" ]; nd_b=$?
mkdir -p "$RRH/rh/fac/kit/zcode"
cat > "$RRH/rh/fac/kit/zcode/engine" <<'EENG'
#!/usr/bin/env bash
{ printf 'node=%s\n' "$(node --version 2>/dev/null)"; printf 'extra=%s\n' "${FAC_EXTRA_PATH:-}"; printf 'path=%s\n' "$PATH"; } > "$3/nd_node.txt"
exit 0
EENG
chmod +x "$RRH/rh/fac/kit/zcode/engine"
ND_ENV start > "$T/ndstart" 2>&1; nd_start=$?
for nd_i in $(seq 1 100); do [ -f "$RRH/rh/fac/out/ndj/rc" ] && break; sleep 0.1; done
NDOUT="$RRH/rh/fac/out/ndj/o/nd_node.txt"
[ "$nd_start" = 0 ] && grep -q "FAC_EXTRA_PATH=.*v98.2.0/bin" "$RRH/rh/fac/out/ndj/run.env" && grep -qx 'node=v98.2.0' "$NDOUT" 2>/dev/null && grep -qx "extra=$RRH/rh/.nvm/versions/node/v98.2.0/bin" "$NDOUT" 2>/dev/null && grep -q "$RRH/rh/.nvm/versions/node/v98.2.0/bin" "$NDOUT" 2>/dev/null; nd_c=$?
# 负向：整机没有满足 >=99 的 Node -> prepare 立刻退非 0，报清原因
ND_ENV prepare FAC_NODE_MIN=99 FAC_REMOTE_DEPS_INSTALL=off > "$T/ndnomatch" 2>&1; nd_nm=$?
[ "$nd_nm" != 0 ] && has "$(cat "$T/ndnomatch")" '没有满足 Node' && has "$(cat "$T/ndnomatch")" '99' && has "$(cat "$T/ndnomatch")" '提前退出'; nd_d=$?
# 负向：子目录 lockfile 变了、离线且没有对应缓存 -> prepare 立刻退非 0，不降级空跑
printf '{"lockfileVersion":3,"fixture":"nd-shell-new"}\n' > "$NDWT/shell/package-lock.json"; git -C "$NDWT" add shell/package-lock.json; git -C "$NDWT" commit -qm nd-shell-new
ND_ENV prepare FAC_REMOTE_DEPS_INSTALL=off > "$T/ndmiss" 2>&1; nd_ms=$?
[ "$nd_ms" != 0 ] && has "$(cat "$T/ndmiss")" '缺少必填子目录依赖缓存' && has "$(cat "$T/ndmiss")" 'shell'; nd_e=$?
[ "$nd_p1$nd_p2$nd_a$nd_b$nd_c$nd_d$nd_e" = 0000000 ]; nd_r=$?
[ "$nd_r" = 0 ] || { echo "--nd p=$nd_p1/$nd_p2 push=$nd_push prep=$nd_prep a=$nd_a b=$nd_b start=$nd_start c=$nd_c nm=$nd_nm/$nd_d ms=$nd_ms/$nd_e--"; tail -8 "$T/ndpush" "$T/ndprep" "$T/ndstart" "$T/ndnomatch" "$T/ndmiss" 2>/dev/null; cat "$NDOUT" 2>/dev/null; cat "$NDEX" 2>/dev/null | tail -5; }
ok "#225 多子目录 lockfile + Node 主版本：plan 递归识别根/workspace/两级子目录并跳过深层与 node_modules；required_node_major 按 FAC_NODE_MIN→.nvmrc→engines.node 取最低主版本；prepare 选最高满足版本写入 FAC_EXTRA_PATH，shell/node_modules 软链共享缓存并写 /shell/node_modules 到 info/exclude、git status 干净，start 工人 PATH 用上 v98；无匹配 Node 或离线缺子目录缓存 prepare 立刻退非 0" $nd_r
# v016 试跑运行时 T08：远程依赖扫描跳过 Python 环境/工具缓存目录——.venv、venv、.tox、.mypy_cache 下的清单（根下和两级子目录下）都不进 plan，
#     lib/requirements.txt、tools/lib/requirements.txt 这类项目自己的清单照进（试跑里 .venv 里的 requirements.txt 被当成项目清单传去远程打工机）。
#     （负向核对：SKIP_DIRS 去掉 .venv/venv/.tox/.mypy_cache，plan 多出 5 行、rels 和 rdsk 都变，红）
NDV="$T/ndvenvskip"; mkdir -p "$NDV/.venv" "$NDV/venv" "$NDV/.tox" "$NDV/.mypy_cache" "$NDV/lib" "$NDV/tools/.tox" "$NDV/tools/lib"
printf 'requests==2.31.0\n' > "$NDV/.venv/requirements.txt"; printf 'requests==2.31.0\n' > "$NDV/venv/requirements.txt"
printf 'pytest==8.0.0\n' > "$NDV/.tox/requirements-dev.txt"; printf 'mypy==1.9.0\n' > "$NDV/.mypy_cache/requirements.txt"
printf 'pytest==8.0.0\n' > "$NDV/tools/.tox/requirements-dev.txt"; printf 'pydantic==2.6.0\n' > "$NDV/lib/requirements.txt"; printf 'click==8.1.0\n' > "$NDV/tools/lib/requirements.txt"
ndv_p="$(python3 - "$H/scripts" "$NDV" <<'PYVSK'
import sys; sys.path.insert(0, sys.argv[1]); import remote_deps
rows = remote_deps.plan(sys.argv[2])
rels = sorted(r["rel"] for r in rows)
print("rels", rels)
print("rdsk", rels == ["lib/requirements.txt", "tools/lib/requirements.txt"], all(r["kind"] == "py" and r["rel_dir"] in ("lib", "tools/lib") for r in rows))
PYVSK
)"; ndv_a=$?
has "$ndv_p" "rels ['lib/requirements.txt', 'tools/lib/requirements.txt']" && has "$ndv_p" 'rdsk True True'; ndv_b=$?
rm -rf "$NDV"
[ "$ndv_a$ndv_b" = 00 ] || { echo "--ndvenv a=$ndv_a b=$ndv_b--"; echo "$ndv_p"; }
ok "v016 T08 远程依赖扫描跳过环境目录：.venv / venv / .tox / .mypy_cache 下的 requirements*.txt（根下和两级子目录下）都不进 plan，lib/ 与 tools/lib/ 的 requirements.txt 照进" $(( ndv_a | ndv_b ))

# PROBE_SH 记录 node_ver；缺 node 时记空且不报错（假 node/curl，离线）
NDPB="$T/ndprobebin"; NDNB="$T/ndnobin"; mkdir -p "$NDPB" "$NDNB" "$T/ndhome" "$T/ndtools"
printf '#!/bin/sh\necho v24.3.0\n' > "$NDPB/node"; printf '#!/bin/sh\necho 000\n' > "$NDPB/curl"; chmod +x "$NDPB/node" "$NDPB/curl"
for nd_cmd in uname awk df tr head wc sed id ls sleep cat date sysctl vm_stat sh; do nd_path="$(command -v "$nd_cmd" 2>/dev/null || :)"; [ -n "$nd_path" ] && ln -sf "$nd_path" "$NDNB/$nd_cmd"; done
python3 - "$H/scripts" "$NDPB" "$NDNB" "$T/ndhome" "$T/ndtools" <<'PYNDP'
import os, subprocess, sys
sys.path.insert(0, sys.argv[1]); import places
assert places.key_class("FAC_NODE_MIN") == "project", places.key_class("FAC_NODE_MIN")
fake, nobin, home, tools = sys.argv[2], sys.argv[3], sys.argv[4], sys.argv[5]
sh = os.path.join(nobin, "sh")
def run(path):
    env = os.environ.copy(); env.update(PATH=path, HOME=home, FAC_TOOLS_DIR=tools)
    r = subprocess.run([sh, "-c", places.PROBE_SH], capture_output=True, text=True, env=env, timeout=30)
    return r, places.parse_probe(r.stdout)
r, f = run(fake + ":/usr/bin:/bin")
assert r.returncode == 0 and f and f.get("node_ver") == "v24.3.0", (r.returncode, f, r.stdout[-200:], r.stderr)
r2, f2 = run(nobin)
assert r2.returncode == 0 and f2 and f2.get("node_ver") == "", (r2.returncode, f2, r2.stdout[-200:], r2.stderr)
PYNDP
nd_probe=$?
ok "#225 PROBE_SH 记录 node_ver（假 node 输出 v24.3.0）；PATH 里没有 node 时 node_ver 为空且探测照常成功不报错" $nd_probe

# ── 远程依赖准备 PATH 对齐 fac_path cli：非交互 SSH 受限 PATH（不含 ~/.local/bin 与 FAC_TOOLS_DIR/*/bin）下识别 ~/.local/bin/npm、FAC_TOOLS_DIR/*/bin/pnpm 与 ~/.local/bin/node ──
DP="$T/depspath"; DPH="$DP/rhome"; DPB="$DP/bin"; DPSYS="$DP/sysbin"
mkdir -p "$DP/proj/subpkg" "$DP/proj/subpnpm" "$DPH/rh/.local/bin" "$DPH/rh/fac/tools/pnpm/bin" "$DPH/rh/random-bin" "$DPB" "$DPSYS"
# 构造纯净受限系统 PATH（模拟非交互 SSH 的 /usr/bin:/bin，刻意不含 node/npm/pnpm/yarn）
for dp_c in bash sh base64 git git-upload-pack git-receive-pack grep sed awk cat mkdir mv rm cp ln chmod dirname basename tr head tail readlink flock shasum python3 date env wc touch find; do
  dp_p="$(command -v "$dp_c" 2>/dev/null || :)"
  [ -n "$dp_p" ] && ln -sf "$dp_p" "$DPSYS/$dp_c"
done
cat > "$DPB/ssh" <<'PYDPSSH'
#!/usr/bin/env python3
import os, sys, subprocess, shutil
REAL_BASH = shutil.which('bash') or '/bin/bash'
args = sys.argv[1:]
if '-G' in args:
    print('controlpath none'); sys.exit(0)
if '-O' in args:
    sys.exit(0)
takes = {'-o','-p','-l','-i','-F','-S','-L','-R','-D','-J','-W','-b','-c','-m','-E','-e','-I','-Q','-w'}
i = 0; host = None; no_stdin = False
while i < len(args):
    a = args[i]
    if a == '-n':
        no_stdin = True; i += 1; continue
    if a in takes:
        i += 2; continue
    if a.startswith('-'):
        i += 1; continue
    host = a; i += 1; break
cmd = args[i:]
home = os.path.join(os.environ['DP_HOME'], host)
os.makedirs(home, exist_ok=True)
env = dict(os.environ)
env['HOME'] = home
if 'DP_REMOTE_PATH' in os.environ:
    env['PATH'] = os.environ['DP_REMOTE_PATH']
else:
    env['PATH'] = os.environ['DP_SYSBIN']   # 严格受限 PATH：不含 ~/.local/bin 也不含 FAC_TOOLS_DIR/*/bin
if not cmd:
    sys.exit(0)
si = subprocess.DEVNULL if no_stdin else None
if len(cmd) == 1:
    r = subprocess.run([REAL_BASH, '-c', cmd[0]], cwd=home, env=env, stdin=si)
else:
    r = subprocess.run(cmd, cwd=home, env=env, stdin=si)
sys.exit(r.returncode)
PYDPSSH
cp "$RR/bin/rsync" "$DPB/rsync"
chmod +x "$DPB/ssh" "$DPB/rsync"
git init -q -b main "$DP/proj"; git -C "$DP/proj" config user.name t; git -C "$DP/proj" config user.email t@e
printf '_tmp/\n' > "$DP/proj/.gitignore"
printf '{"name":"subpkg"}\n' > "$DP/proj/subpkg/package.json"
printf '{"lockfileVersion":3,"fixture":"dp-local-npm"}\n' > "$DP/proj/subpkg/package-lock.json"
printf '{"name":"subpnpm"}\n' > "$DP/proj/subpnpm/package.json"
printf 'lockfileVersion: 9.0\n# dp-tools-pnpm\n' > "$DP/proj/subpnpm/pnpm-lock.yaml"
git -C "$DP/proj" add -A; git -C "$DP/proj" commit -qm dpinit
DPWT="$DP/proj/_tmp/wt-dp"; git -C "$DP/proj" worktree add -q -b dpw "$DPWT"
mkdir -p "$DP/proj/_tmp/factory/dpj/out-zcode"
printf '# 任务\n资源：cpu=0.5 mem=1。\n' > "$DP/proj/_tmp/factory/dpj/brief.md"
printf '#!/bin/sh\nexit 0\n' > "$DPH/rh/.local/bin/zcode"; chmod +x "$DPH/rh/.local/bin/zcode"
cat > "$DPH/rh/.local/bin/npm" <<'EDPNPM'
#!/usr/bin/env bash
[ "${1:-}" = ci ] || exit 1
mkdir -p node_modules/from_local_bin && printf 'local-npm-ok\n' > node_modules/from_local_bin/ok
exit 0
EDPNPM
cat > "$DPH/rh/fac/tools/pnpm/bin/pnpm" <<'EDPPNPM'
#!/usr/bin/env bash
[ "${1:-}" = install ] || exit 1
mkdir -p node_modules/from_tools_dir && printf 'tools-pnpm-ok\n' > node_modules/from_tools_dir/ok
exit 0
EDPPNPM
printf '#!/bin/sh\necho v98.5.0\n' > "$DPH/rh/.local/bin/node"
chmod +x "$DPH/rh/.local/bin/npm" "$DPH/rh/fac/tools/pnpm/bin/pnpm" "$DPH/rh/.local/bin/node"
DP_ENV() { local act="$1"; shift; env PATH="$DPB:$PATH" DP_HOME="$DPH" RR_HOME="$DPH" DP_SYSBIN="$DPSYS" FAC_HOST=rh FAC_JOB=dpj FAC_ENGINE=zcode FAC_ROLE=审查 FAC_WORKTREE="$DPWT" FAC_BRIEF="$DP/proj/_tmp/factory/dpj/brief.md" FAC_OUT="$DP/proj/_tmp/factory/dpj/out-zcode" FAC_TMO=60 FAC_BASE=main FAC_PROJECT_ROOT="$DP/proj" FAC_PROJECT=dpproj FAC_ENGINE_SCRIPT="$RR/eng" "$@" bash "$H/scripts/drivers/remote.sh" "$act"; }
DP_ENV push FAC_REMOTE_DEPS=off > "$T/dppush" 2>&1; dp_push=$?
rm -rf "$DPH/rh/fac/work/dpj"; git clone -q "$DPH/rh/fac/dpproj.git" "$DPH/rh/fac/work/dpj" -b dpw 2>/dev/null
# 正向 1：受限 PATH 下 deps_script_body 自动识别 ~/.local/bin/npm（含 kit/fac-path.sh 路径）并构建子目录共享缓存，不再误报“远程没有 npm”/exit 4
DP_ENV prepare FAC_REMOTE_DEPS=node:subpkg/package-lock.json > "$T/dpprep1" 2>&1; dp_p1=$?
[ "$dp_p1" = 0 ] && [ -L "$DPH/rh/fac/work/dpj/subpkg/node_modules" ] && grep -qx 'local-npm-ok' "$DPH/rh/fac/work/dpj/subpkg/node_modules/from_local_bin/ok" 2>/dev/null && ! grep -q '远程没有 npm' "$T/dpprep1"; dp_a=$?
# 正向 2：受限 PATH 下 deps_script_body 自动识别 FAC_TOOLS_DIR/*/bin/pnpm 并构建子目录共享缓存
DP_ENV prepare FAC_REMOTE_DEPS=node:subpnpm/pnpm-lock.yaml > "$T/dpprep2" 2>&1; dp_p2=$?
[ "$dp_p2" = 0 ] && [ -L "$DPH/rh/fac/work/dpj/subpnpm/node_modules" ] && grep -qx 'tools-pnpm-ok' "$DPH/rh/fac/work/dpj/subpnpm/node_modules/from_tools_dir/ok" 2>/dev/null && ! grep -q '远程没有 pnpm' "$T/dpprep2"; dp_b=$?
# 正向 3：受限 PATH 下 remote_node_select 同样识别 ~/.local/bin/node（v98.5.0）并写入 node-bin
DP_ENV prepare FAC_NODE_MIN=98 FAC_REMOTE_DEPS=off > "$T/dpprep3" 2>&1; dp_p3=$?
[ "$dp_p3" = 0 ] && [ "$(cat "$DPH/rh/fac/out/dpj/node-bin" 2>/dev/null)" = "$DPH/rh/.local/bin" ]; dp_c=$?
# 负向 4：npm 放在越权随机目录（不在 ~/.local/bin 也不在 FAC_TOOLS_DIR/*/bin）时严格不放开，缓存未命中按缺必填子目录依赖退出非 0
mv "$DPH/rh/.local/bin/npm" "$DPH/rh/random-bin/npm"
printf '{"lockfileVersion":3,"fixture":"dp-local-npm-miss"}\n' > "$DPWT/subpkg/package-lock.json"
DP_ENV prepare FAC_REMOTE_DEPS=node:subpkg/package-lock.json > "$T/dpprep4" 2>&1; dp_p4=$?
[ "$dp_p4" != 0 ] && grep -q '远程没有 npm' "$T/dpprep4" && grep -q '缺少必填子目录依赖缓存' "$T/dpprep4"; dp_d=$?
[ "$dp_push$dp_a$dp_b$dp_c$dp_d" = 00000 ]; dp_r=$?
[ "$dp_r" = 0 ] || { echo "--dp push=$dp_push p=$dp_p1/$dp_p2/$dp_p3/$dp_p4 abcd=$dp_a$dp_b$dp_c$dp_d--"; tail -8 "$T/dppush" "$T/dpprep1" "$T/dpprep2" "$T/dpprep3" "$T/dpprep4" 2>/dev/null; }
ok "远程依赖准备 PATH 对齐 fac_path cli：受限 PATH 下识别 ~/.local/bin/npm、FAC_TOOLS_DIR/*/bin/pnpm 与 ~/.local/bin/node 不再误报“远程没有 npm”/exit 4；未授权随机目录严格不放开" "$dp_r"

# ── 纵深防御：远端 FAC_TOOLS_DIR 为相对路径、/、家目录或含 .. 段时不放开；相对 PATH 节点不选、空 PATH 兜底拼接无尾冒号 ──
dd_r=0
DD_REMOTE="$DPH/rh"
DD_DECODE="$T/dddecode"
cat > "$DD_REMOTE/.local/bin/node" <<'EDDNODE'
#!/bin/sh
printf '%s\n' "$PATH" > "$HOME/node-path.log"
echo v98.5.0
EDDNODE
chmod +x "$DD_REMOTE/.local/bin/node"
# 空 PATH 下 remote_node_select 仍要跑 head/tr/mkdir/mv 等命令：把这些命令软链进 ~/.local/bin，让兜底只靠 ~/.local/bin
for dd_f in "$DPSYS"/*; do
  [ -e "$dd_f" ] || continue
  dd_b="${dd_f##*/}"
  [ -e "$DD_REMOTE/.local/bin/$dd_b" ] || [ -L "$DD_REMOTE/.local/bin/$dd_b" ] || ln -s "$dd_f" "$DD_REMOTE/.local/bin/$dd_b"
done
mkdir -p "$DD_REMOTE/reltools/bin" "$DD_REMOTE/relonly" "$DPH/evil/bin" "$DD_REMOTE/hometool/bin" "$DD_REMOTE/emptytools"
cat > "$DD_REMOTE/reltools/bin/node" <<'EDDREL'
#!/bin/sh
printf 'ran\n' > "$HOME/rel-node-ran"
echo v99.0.0
EDDREL
cat > "$DD_REMOTE/relonly/node" <<'EDDRELO'
#!/bin/sh
printf 'ran\n' > "$HOME/relonly-node-ran"
echo v99.0.0
EDDRELO
cat > "$DPH/evil/bin/node" <<'EDDEVL'
#!/bin/sh
printf 'ran\n' > "$HOME/evil-node-ran"
echo v99.0.0
EDDEVL
cat > "$DD_REMOTE/hometool/bin/node" <<'EDDHOM'
#!/bin/sh
printf 'ran\n' > "$HOME/home-node-ran"
echo v99.0.0
EDDHOM
chmod +x "$DD_REMOTE/reltools/bin/node" "$DD_REMOTE/relonly/node" "$DPH/evil/bin/node" "$DD_REMOTE/hometool/bin/node"
# FAC_ENGINE 换一个凑不出 kit 的名字，逼 remote_node_select 走 else 兜底分支；prepare 后续探测失败不影响已写出的 node-bin
dd_prep() { local tag="$1"; shift; rm -f "$DD_REMOTE/fac/out/dpj/node-bin" "$DD_REMOTE/node-path.log" "$DD_REMOTE/home-node-ran"; DP_ENV prepare FAC_NODE_MIN=98 FAC_REMOTE_DEPS=off FAC_ENGINE=nokit "$@" > "$T/dd_$tag" 2>&1; }
dd_want="$DD_REMOTE/.local/bin"
dd_path="$dd_want:$DPSYS"
dd_prep rel FAC_TOOLS_DIR=reltools
[ "$(cat "$DD_REMOTE/fac/out/dpj/node-bin" 2>/dev/null)" = "$dd_want" ] && [ ! -e "$DD_REMOTE/rel-node-ran" ] && [ "$(cat "$DD_REMOTE/node-path.log" 2>/dev/null)" = "$dd_path" ] || dd_r=1
dd_prep slash FAC_TOOLS_DIR=/
[ "$(cat "$DD_REMOTE/fac/out/dpj/node-bin" 2>/dev/null)" = "$dd_want" ] && [ "$(cat "$DD_REMOTE/node-path.log" 2>/dev/null)" = "$dd_path" ] || dd_r=1
dd_prep dotdot FAC_TOOLS_DIR="$DD_REMOTE/../evil"
[ "$(cat "$DD_REMOTE/fac/out/dpj/node-bin" 2>/dev/null)" = "$dd_want" ] && [ ! -e "$DD_REMOTE/evil-node-ran" ] && [ "$(cat "$DD_REMOTE/node-path.log" 2>/dev/null)" = "$dd_path" ] || dd_r=1
dd_prep home FAC_TOOLS_DIR="$DD_REMOTE"
[ "$(cat "$DD_REMOTE/fac/out/dpj/node-bin" 2>/dev/null)" = "$dd_want" ] && [ ! -e "$DD_REMOTE/home-node-ran" ] && [ "$(cat "$DD_REMOTE/node-path.log" 2>/dev/null)" = "$dd_path" ] || dd_r=1
# 重复斜杠：FAC_TOOLS_DIR="$HOME//" 与 /// 折叠归一后同样命中家目录 / 根目录守卫，不放开、不执行其中的 node（折叠前 $HOME// 剥一个尾斜杠仍是家目录 + 斜杠，绕过守卫）
dd_prep home2 FAC_TOOLS_DIR="$DD_REMOTE//"
[ "$(cat "$DD_REMOTE/fac/out/dpj/node-bin" 2>/dev/null)" = "$dd_want" ] && [ ! -e "$DD_REMOTE/home-node-ran" ] && [ "$(cat "$DD_REMOTE/node-path.log" 2>/dev/null)" = "$dd_path" ] || dd_r=1
dd_prep slash3 FAC_TOOLS_DIR=///
[ "$(cat "$DD_REMOTE/fac/out/dpj/node-bin" 2>/dev/null)" = "$dd_want" ] && [ ! -e "$DD_REMOTE/home-node-ran" ] && [ "$(cat "$DD_REMOTE/node-path.log" 2>/dev/null)" = "$dd_path" ] || dd_r=1
# 相对 PATH 项里的 v99 节点绝不能被 try_node 选中写进 node-bin
dd_prep relpath FAC_TOOLS_DIR="$DD_REMOTE/emptytools" DP_REMOTE_PATH="relonly:$DPSYS"
[ "$(cat "$DD_REMOTE/fac/out/dpj/node-bin" 2>/dev/null)" = "$dd_want" ] && [ ! -e "$DD_REMOTE/relonly-node-ran" ] || dd_r=1
# 空 PATH：外层解码仍可用 sh（跑 sh -c '...'）、base64、bash，内层脚本 PATH 为空；兜底后 ~/.local/bin 不以 : 结尾
mkdir -p "$DD_DECODE"
ln -sf "$(command -v base64)" "$DD_DECODE/base64"
ln -sf "$(command -v sh)" "$DD_DECODE/sh"   # 非交互 ssh 的默认 PATH 一定有 sh：rsh_t 解码串外层的 sh -c '...' 靠它
printf '#!/bin/sh\nPATH=\nexport PATH\nexec %s "$@"\n' "$(command -v bash)" > "$DD_DECODE/bash"
chmod +x "$DD_DECODE/bash"
dd_prep empty FAC_TOOLS_DIR="$DD_REMOTE/emptytools" DP_SYSBIN="$DD_DECODE"
dd_log="$(cat "$DD_REMOTE/node-path.log" 2>/dev/null || :)"
[ "$(cat "$DD_REMOTE/fac/out/dpj/node-bin" 2>/dev/null)" = "$dd_want" ] && [ "$dd_log" = "$dd_want" ] || dd_r=1
case "$dd_log" in *:) dd_r=1;; esac
[ "$dd_r" = 0 ] || { echo "--dd rel/slash/dotdot/home/home2/slash3/relpath/empty--"; for dd_t in rel slash dotdot home home2 slash3 relpath empty; do echo "== $dd_t"; tail -4 "$T/dd_$dd_t" 2>/dev/null; done; echo "node-bin=$(cat "$DD_REMOTE/fac/out/dpj/node-bin" 2>/dev/null) path=$(cat "$DD_REMOTE/node-path.log" 2>/dev/null)"; }
ok "纵深防御：远端 FAC_TOOLS_DIR 相对路径、/、家目录或含 .. 段均不放开，\$HOME// 与 /// 重复斜杠折叠归一后同样拒绝、不执行其中的 node，相对 PATH 节点不入 node-bin，空 PATH 兜底拼接无尾冒号" "$dd_r"
# ── 纵深防御（正常 kit 路径）：kit 的 fac-path.sh 真在（FAC_ENGINE=zcode，push 上去的）时 FAC_TOOLS_DIR 照样过同一道守卫，不再经 fac_path cli 绕过 ──
dk_r=0
[ -f "$DD_REMOTE/fac/kit/zcode/fac-path.sh" ] && [ ! -L "$DD_REMOTE/fac/kit/zcode/fac-path.sh" ] || dk_r=1   # 前提：下面走的确实是正常 kit 路径
mkdir -p "$DD_REMOTE/goodtools/nv/bin"
cat > "$DD_REMOTE/goodtools/nv/bin/node" <<'EDKGOOD'
#!/bin/sh
printf 'ran\n' > "$HOME/good-node-ran"
echo v98.9.0
EDKGOOD
chmod +x "$DD_REMOTE/goodtools/nv/bin/node"
# FAC_ENGINE=zcode：kit 在，remote_node_select 读完 fac_tools_dir 仍要过守卫；prepare 后续步骤失败不影响已写出的 node-bin
dk_prep() { local tag="$1"; shift; rm -f "$DD_REMOTE/fac/out/dpj/node-bin" "$DD_REMOTE/node-path.log" "$DD_REMOTE/home-node-ran" "$DD_REMOTE/evil-node-ran" "$DD_REMOTE/rel-node-ran" "$DD_REMOTE/good-node-ran"; DP_ENV prepare FAC_NODE_MIN=98 FAC_REMOTE_DEPS=off FAC_ENGINE=zcode "$@" > "$T/dk_$tag" 2>&1; }
dk_bin() { cat "$DD_REMOTE/fac/out/dpj/node-bin" 2>/dev/null; }
dk_log() { cat "$DD_REMOTE/node-path.log" 2>/dev/null; }
dk_deny() {   # dk_deny <标签>：node-bin 仍是 ~/.local/bin、PATH 只有 ~/.local/bin 与受限系统目录（无尾冒号）、三个诱饵 node 一个都没执行
  [ "$(dk_bin)" = "$dd_want" ] && [ "$(dk_log)" = "$dd_path" ] || dk_r=1
  case "$(dk_log)" in *:) dk_r=1;; esac
  [ ! -e "$DD_REMOTE/home-node-ran" ] && [ ! -e "$DD_REMOTE/evil-node-ran" ] && [ ! -e "$DD_REMOTE/rel-node-ran" ] && [ ! -e "$DD_REMOTE/good-node-ran" ] || dk_r=1
}
dk_prep home FAC_TOOLS_DIR="$DD_REMOTE"; dk_deny home
dk_prep home2 FAC_TOOLS_DIR="$DD_REMOTE//"; dk_deny home2
dk_prep tilde FAC_TOOLS_DIR='~'; dk_deny tilde
dk_prep slash FAC_TOOLS_DIR=/; dk_deny slash
dk_prep slash3 FAC_TOOLS_DIR=///; dk_deny slash3
dk_prep dotdot FAC_TOOLS_DIR="$DD_REMOTE/../evil"; dk_deny dotdot
dk_prep rel FAC_TOOLS_DIR=reltools; dk_deny rel
# 正向：合法工具目录的 */bin 与 ~/.local/bin 照常识别（工具目录的 v98.9 高于 ~/.local/bin 的 v98.5，写进 node-bin）
dk_good="$DD_REMOTE/goodtools/nv/bin"
dk_prep good FAC_TOOLS_DIR="$DD_REMOTE/goodtools"
[ "$(dk_bin)" = "$dk_good" ] && [ -e "$DD_REMOTE/good-node-ran" ] && [ "$(dk_log)" = "$dk_good:$dd_path" ]; dk_g=$?
[ "$dk_g" = 0 ] || dk_r=1
# 空 PATH：正常 kit 路径下同样只靠 ~/.local/bin 兜底、无尾冒号，家目录工具不放开
dk_prep empty FAC_TOOLS_DIR="$DD_REMOTE" DP_SYSBIN="$DD_DECODE"
[ "$(dk_bin)" = "$dd_want" ] && [ "$(dk_log)" = "$dd_want" ] && [ ! -e "$DD_REMOTE/home-node-ran" ] || dk_r=1
case "$(dk_log)" in *:) dk_r=1;; esac
[ "$dk_r" = 0 ] || { echo "--dk kit 路径--"; for dk_t in home home2 tilde slash slash3 dotdot rel good empty; do echo "== $dk_t"; tail -4 "$T/dk_$dk_t" 2>/dev/null; done; echo "node-bin=$(dk_bin) path=$(dk_log)"; }
ok "纵深防御（正常 kit 路径）：kit 的 fac-path.sh 在时 FAC_TOOLS_DIR 为家目录、\$HOME//、~、/、///、含 .. 段、相对路径照样拒绝、不执行其中的 node；合法工具目录的 */bin 与 ~/.local/bin 照常识别；空 PATH 无尾冒号" "$dk_r"
if [ -d "$DPH/rh/fac/tools" ]; then chmod -R u+w "$DPH/rh/fac/tools" 2>/dev/null || :; fi

# 自检临时目录里有只读缓存目录：收尾前补回写权限，方便自检自己的临时目录清理（生产共享缓存仍是只读）
if [ -d "$DEFAULT_TOOLS" ]; then chmod -R u+w "$DEFAULT_TOOLS" 2>/dev/null || :; fi
if [ -d "$RRH/rh/custom-tools" ]; then chmod -R u+w "$RRH/rh/custom-tools" 2>/dev/null || :; fi
