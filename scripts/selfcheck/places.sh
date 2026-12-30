echo "== 场所盘点（假 ssh、假 colab，不连真机器）"
PB="$T/probebin"; mkdir -p "$PB"; rm -rf "$HOME/.config/factory/probe" "$HOME/.config/factory/places" "$HOME/.config/factory/hosts" "$HOME/.config/factory/migrate" "$HOME/.config/factory/policy"
cat > "$PB/fake-remote" <<'E'
#!/usr/bin/env bash
# 在受控的假远程里执行真探测脚本：PATH 只放核心命令和按环境变量造出来的工具，能藏 /proc 就藏。
set -u
cmd="${1:-}"
b64=$(printf '%s\n' "$cmd" | sed -n 's/^(echo \([^ ]*\).*/\1/p')
[ -n "$b64" ] || exit 11
R=$(mktemp -d); trap 'rm -rf "$R"' EXIT
printf '%s' "$b64" | base64 -d > "$R/script" 2>/dev/null || exit 12
mkdir -p "$R/bin" "$R/proc" "$R/home/.local/bin"
memtot="${PMEMTOT:-16}"; memfree="${PMEMFREE:-8}"
printf 'MemTotal:       %s kB\nMemAvailable:   %s kB\n' "$((memtot*1048576))" "$((memfree*1048576))" > "$R/meminfo"
case "${POS:-linux}" in macos|Darwin) : ;; *)
  cp "$R/meminfo" "$R/proc/meminfo"
  echo 'cpu  100 0 100 800 0 0 0 0 0 0' > "$R/proc/stat"
  echo "${PLOAD1:-0.50} 0.40 0.30 1/100 123" > "$R/proc/loadavg";;
esac
sed 's|/proc/stat|'"$R/proc/stat"'|g' "$R/script" > "$R/script.fixed" && mv "$R/script.fixed" "$R/script"
awkp="$(command -v awk)"; cat > "$R/bin/awk" <<EOF
#!/bin/sh
case "\${2:-}" in
/proc/meminfo) case "${POS:-linux}" in macos|Darwin) exec "$awkp" "\$@";; *) exec "$awkp" "\$1" "$R/meminfo";; esac;;
/proc/loadavg) case "${POS:-linux}" in macos|Darwin) exec "$awkp" "\$@";; *) exec "$awkp" "\$1" "$R/proc/loadavg";; esac;;
esac
exec "$awkp" "\$@"
EOF
for x in sed grep wc tr ls sleep cat; do p="$(command -v "$x")" && ln -s "$p" "$R/bin/$x"; done
cat > "$R/bin/uname" <<'F'
#!/bin/sh
case "${1:-}" in
-s) case "${POS:-linux}" in macos|Darwin) echo Darwin;; *) echo Linux;; esac;;
-m) echo x86_64;;
*) echo Linux;;
esac
F
cat > "$R/bin/nproc" <<'F'
#!/bin/sh
echo "${PCPU:-4}"
F
cat > "$R/bin/sysctl" <<'F'
#!/bin/sh
case "${2:-}" in
hw.ncpu) echo "${PCPU:-4}";;
hw.memsize) echo $(( ${PMEMTOT:-16} * 1073741824 ));;
vm.pagesize) echo 4096;;
vm.loadavg) echo "{ ${PLOAD1:-0.50} 0.40 0.30 }";;
esac
F
cat > "$R/bin/vm_stat" <<'F'
#!/bin/sh
pages=$(( ${PMEMFREE:-8} * 262144 ))
echo 'Mach Virtual Memory Statistics: (page size of 4096 bytes)'
echo "Pages free:                               ${pages}."
echo 'Pages inactive:                             0.'
F
cat > "$R/bin/df" <<'F'
#!/bin/sh
# -i 的列照 Linux（macOS 的少一列已用百分比）：探测从右往左数末尾四列（已用、可用、百分比、挂载点），两边一样。PDISK=- 时给 -：不按 inode 记的文件系统
if [ "${1:-}" = -i ]; then
  if [ "${PDISK:-}" = - ]; then echo 'Filesystem      Inodes  IUsed  IFree IUse% Mounted on'; echo "/dev/x                 -      -      -     - /"; exit 0; fi
  echo 'Filesystem      Inodes  IUsed  IFree IUse% Mounted on'
  echo "/dev/x           1000000 $(( 1000000 - ${PIFREE:-800000} )) ${PIFREE:-800000}  $(( (1000000 - ${PIFREE:-800000}) / 10000 ))% /"
  exit 0
fi
echo 'Filesystem     1K-blocks    Used Available Use% Mounted on'
echo "/dev/x           100000000 1000000 $(( ${PDISK:-40} * 1048576 ))  1% /"
F
cat > "$R/bin/curl" <<'F'
#!/bin/sh
if [ -n "${CURL_BARRIER:-}" ]; then
  echo "rstart $$" >> "$CURL_LOG"
  while [ ! -e "$CURL_BARRIER" ]; do sleep 0.05; done
  echo "rend $$" >> "$CURL_LOG"
else
  s="${CURL_SLEEP:-0}"
  [ "$s" = 0 ] || sleep "$s"
fi
case "${PNET:-ok}" in ok) printf 200; exit 0;; *) printf 000; exit 7;; esac
F
mk() { case "$2" in ok|yes) printf '#!/bin/sh\nexit 0\n' > "$R/bin/$1"; chmod +x "$R/bin/$1";; esac; }
mkhome() { case "$2" in ok|yes) printf '#!/bin/sh\nexit 0\n' > "$R/home/.local/bin/$1"; chmod +x "$R/home/.local/bin/$1";; esac; }
mk node "${PNODE:-ok}"; mk java "${PJAVA:-ok}"; mk python3 "${PPYTHON3:-ok}"
case "${PDOCKER:-no}" in
ok) printf '#!/bin/sh\nexit 0\n' > "$R/bin/docker"; chmod +x "$R/bin/docker";;
version-only) printf '#!/bin/sh\ncase "$1" in --version|-version|version) exit 0;; info) exit 1;; esac\nexit 0\n' > "$R/bin/docker"; chmod +x "$R/bin/docker";;
esac
mk npm no; mk pnpm no; mk mvn no; mk uv no; mk bwrap no; mk sandbox-exec no
mk claude "${PCLAUDE:-no}"; mkhome devin "${PCLI_DEVIN:-no}"; mkhome zcode "${PCLI_ZCODE:-no}"; mkhome agy "${PCLI_AGY:-no}"; mkhome codex "${PCLI_CODEX:-no}"; mkhome pi "${PCLI_PI:-no}"
case "${PCHROME:-no}" in ok) mk chrome ok;; google|google-chrome) mk google-chrome ok;; chromium) mk chromium ok;; esac
cat > "$R/bin/pgrep" <<'F'
#!/bin/sh
case "${PYIELD:-no}" in yes|1) exit 0;; *) exit 1;; esac
F
chmod +x "$R/bin"/* 2>/dev/null || :
# 驱动自检的假远程（替身 ssh 给了 FAKE_PROBE_HOME）：探测在它那个家里跑，和 push、prepare 落的是同一个家——那边 ~/.config/factory/config 写的 FAC_TOOLS_DIR 才探得到，
# 机器探测带回的 tools= 才和 prepare 记进沙箱缓存的对得上（以前探测另起一个临时家，两边永远对不上，沙箱缓存一次也不命中，冷却那处的原因里也带不出“沙箱里缺”）。
# 假工人命令照旧从临时家的 ~/.local/bin 找（PCLI_* 管它们），排在假远程自己的 ~/.local/bin 后面。没给假远程的家时 PATH 和以前一模一样：
# ~/.local/bin 只由 fac_path cli 补（“探测脚本补 ~/.local/bin”那条负向核对靠它）
if [ -n "${FAKE_PROBE_HOME:-}" ]; then ph="$FAKE_PROBE_HOME"; ppath="$ph/.local/bin:$R/bin:$R/home/.local/bin"; else ph="$R/home"; ppath="$R/bin"; fi
if command -v unshare >/dev/null 2>&1 && unshare -rm true 2>/dev/null; then
  unshare -rm sh -c 'mount --bind "$1/proc" /proc 2>/dev/null || :; HOME="$3" PATH="$4" /bin/sh "$2"' sh "$R" "$R/script" "$ph" "$ppath"
else
  HOME="$ph" PATH="$ppath" /bin/sh "$R/script"
fi
E
cat > "$PB/ssh" <<'E'
#!/usr/bin/env bash
# 替身 ssh，照真机行为：带 -n 时标准输入是 /dev/null（不读 stdin）；执行的是命令行最后那个参数。
# 命令必须是 base64 管道（探测脚本走命令行传）；是 sh/空/别的说明喂错了（比如还想从 stdin 喂脚本），当连不上。
if [ "${1:-}" = "-G" ]; then cp=none; for a in "$@"; do case "$a" in ControlPath=*) cp="${a#ControlPath=}";; esac; done; printf 'controlpath %s\ncontrolmaster no\n' "$cp"; exit 0; fi   # 真 ssh -G 打生效的配置，这里只认选项里带的 ControlPath；不记日志
nf=0; last=""
for a in "$@"; do [ "$a" = "-n" ] && nf=1; last="$a"; done
tgt="${@:(-2):1}"
echo "$tgt nf=$nf" >> "$SSH_LOG"
# 每台假机器自己的探测参数：<替身目录>/hostenv/<主机名> 一行一个 KEY=VALUE，盖过外面给的（要一处有 Chrome、一处没有时用）
he="$(dirname "$0")/hostenv/$tgt"; [ ! -f "$he" ] || { set -a; . "$he"; set +a; }
[ -z "${SSH_ARGS_LOG:-}" ] || printf '%s\n' "$*" >> "$SSH_ARGS_LOG"   # 带了参数日志就记全参数（插件 connect 的 ssh 选项有没有用上，看这里）
# 复用主连接失效（标志文件在，真机出过）：-O check 照样报活，别的命令全卡在死连接上，直到 -O exit 把旧主连接拆掉
if [ -n "${DRIVER_REMOTE_HOME:-}" ] && [ -f "$DRIVER_REMOTE_HOME/muxdead" ]; then
  case " $* " in *" -O exit "*) rm -f "$DRIVER_REMOTE_HOME/muxdead"; exit 0;; *" -O check "*) exit 0;; esac
  sleep 1000
fi
# 驱动自检只要一个持久假远程：base64 命令解开跑，git-upload-pack/receive-pack 这类原样跑；都落在 DRIVER_REMOTE_HOME。
# 探测脚本（解出来带 FACPROBE1）仍交给 fake-remote：PCPU/PMEM*/PLOAD1 这些假环境生效，不读跑自检那台机器的真负载。
# git 协议要走 stdin/stdout，不能像探测替身那样先偷吃 stdin。
FR="$(cd "$(dirname "$0")" && pwd)/fake-remote"
if [ -n "${DRIVER_REMOTE_HOME:-}" ]; then
  eval "rh=\${DRIVER_REMOTE_HOME_$tgt:-\$DRIVER_REMOTE_HOME}"   # 一台一个家：登记了 DRIVER_REMOTE_HOME_<主机名> 就用它（两台假远程行为不一样的用例）
  mkdir -p "$rh"; export HOME="$rh"; cd "$HOME" || exit 1
  [ ! -f "$HOME/loadavg" ] || export FAC_LOADAVG="$(cat "$HOME/loadavg")"   # 这台假远程机的负载钉住：<假远程家目录>/loadavg 在就按它读（runner 记验收起止负载用；主控机设的不传过来）
  [ -f "$rh/down" ] && exit 255
  case "$last" in
  '(echo '*base64*)
    b64=$(printf '%s\n' "$last" | sed -n 's/^(echo \([^ ]*\).*/\1/p')
    # 顺手扫那两条远程命令（20c）：带了 SSH_LOG_TIMEOUT 就记下外层 timeout 给了几秒（ssh 的父进程就是它）；带了 SSH_HANG_SWEEP 就装死
    case "$(printf '%s' "$b64" | base64 -d 2>/dev/null || printf '%s' "$b64" | base64 -D 2>/dev/null)" in *sweep_*)
      [ -z "${SSH_LOG_TIMEOUT:-}" ] || ps -o args= -p "$PPID" >> "$SSH_LOG_TIMEOUT"
      [ -z "${SSH_HANG_SWEEP:-}" ] || sleep 1000;;
    esac
    if printf '%s' "$b64" | base64 -d 2>/dev/null | grep -q 'FACPROBE1'; then FAKE_PROBE_HOME="$rh" exec "$FR" "$last"; fi   # 探测也在这个家里跑：和 prepare 看到的是同一份 config
    (printf '%s' "$b64" | base64 -d 2>/dev/null || printf '%s' "$b64" | base64 -D) | bash;;
  *base64*)
    # remote.sh 通过 stdin 传 base64（避开 Linux 128KB MAX_ARG_STRLEN）；照真机行为：带 -n 时 stdin 为空
    if [ "$nf" = 1 ]; then b64=""; else b64="$(cat)"; fi
    case "$(printf '%s\n' "$b64" | base64 -d 2>/dev/null || printf '%s\n' "$b64" | base64 -D 2>/dev/null)" in *sweep_*)
      [ -z "${SSH_LOG_TIMEOUT:-}" ] || ps -o args= -p "$PPID" >> "$SSH_LOG_TIMEOUT"
      [ -z "${SSH_HANG_SWEEP:-}" ] || sleep 1000;;
    esac
    printf '%s\n' "$b64" | bash -c "$last";;
  *) bash -c "$last";;
  esac
  exit $?
fi
[ "$nf" = 0 ] && cat >/dev/null 2>&1 || true
case "$last" in *base64*) : ;; *) exit 1;; esac
case "${FAKE_MODE:-motd}" in
motd-only) echo "Welcome to $tgt"; echo "banner2"; exit 0;;
fail) exit 255;;
esac
[ -z "${SSH_DELAY:-0}" ] || [ "${SSH_DELAY:-0}" = 0 ] || sleep "$SSH_DELAY"
echo "Welcome banner 几行"; echo "another motd"
# SSH_CRUD：照包了一层 pty 的通道，输出带 NUL、\r\n，标记行里还夹一个孤立的 \r；看 places.py 洗不洗
if [ -n "${SSH_CRUD:-}" ]; then printf '\000banner\r\n'; "$FR" "$last" | sed 's/FACPROBE1 os=/FACPROBE1Xos=/' | tr 'X' '\r'; exit $?; fi
exec "$FR" "$last"
E
cat > "$PB/rsync" <<'E'
#!/usr/bin/env python3
# 替身 rsync：只认识 主机:路径，把远程侧映到 DRIVER_REMOTE_HOME；本地路径不动。
import os,sys,shutil,time
hang=os.environ.get('RSYNC_HANG','')   # 带 RSYNC_HANG 的那一串出现在参数里就挂着不返回（真机出过：拉回的 rsync 挂了 2 小时）
if hang and any(hang in x for x in sys.argv[1:]): time.sleep(1000)
cut=os.environ.get('RSYNC_CUT','')     # <参数里的一串>=<次数文件>：文件里的数大于 0 就减一、装成连接断了（退出 12）；没带 -z 的永远断（真机：大文件不压缩每次断在同一处）
if cut and any(cut.split('=')[0] in x for x in sys.argv[1:]):
    f=cut.split('=',1)[1]; n=int(open(f).read())
    if n>0 or '-az' not in sys.argv:
        open(f,'w').write(str(n-1)); sys.stderr.write('rsync: connection unexpectedly closed (1599005 bytes received so far)\n'); sys.exit(12)
args=[x for x in sys.argv[1:] if not x.startswith('-')]
if len(args)<2: sys.exit(1)
srcs,dest=args[:-1],args[-1]
root=os.environ.get('DRIVER_REMOTE_HOME','')
slow=float(os.environ.get('RSYNC_SLOW','0') or 0)   # 每拷一个文件歇一下：两件同时推同一处时，才看得出中途有没有半份
if os.environ.get('RSYNC_ARGS_LOG'): open(os.environ['RSYNC_ARGS_LOG'],'a').write(' '.join(sys.argv[1:])+'\n')
if os.environ.get('RSYNC_RSH_LOG'): open(os.environ['RSYNC_RSH_LOG'],'a').write(os.environ.get('RSYNC_RSH','(没设)')+'\n')
for a_ in sys.argv[1:]:
    if ':' in a_ and not a_.startswith('/'):
        if a_.split(':',1)[0] == os.environ.get('RSYNC_FAIL_HOST',''): sys.exit(1)
def mp(p):
    if ':' in p and not p.startswith('/'):
        h,r=p.split(':',1)
        return os.path.join(os.environ.get('DRIVER_REMOTE_HOME_'+h) or root,r)
    return p
dest=mp(dest)
multi=len(srcs)>1 or dest.endswith('/') or os.path.isdir(dest)
if multi: os.makedirs(dest,exist_ok=True)
else: os.makedirs(os.path.dirname(dest) or '.',exist_ok=True)
for s in srcs:
    s=mp(s); base=os.path.basename(s.rstrip('/'))
    if s.endswith('/'):
        os.makedirs(dest,exist_ok=True)
        for x in os.listdir(s):
            if x == 'note.sh': continue
            a=os.path.join(s,x); b=os.path.join(dest,x)
            if slow: time.sleep(slow)
            if os.path.isdir(a): shutil.copytree(a,b,dirs_exist_ok=True)
            else: shutil.copy2(a,b)
    elif os.path.isdir(s): shutil.copytree(s,os.path.join(dest,base) if multi else dest,dirs_exist_ok=True)
    else: shutil.copy2(s,os.path.join(dest,base) if multi else dest)
E
cat > "$PB/colab" <<'E'
#!/usr/bin/env bash
if [ "${1:-}" = usage ]; then
  echo "[colab] A new version of Colab CLI is available: 0.8.1 (current: 0.8.0)"
  echo "[colab] Run 'colab update' to update."
  echo "[colab] To silence this check, set it in settings.json"
  echo ""
  echo "Current balance: 147.95 compute units"
  echo "Usage rate: 0.00/hr"
  echo "Active assignments: 0"
fi; exit 0
E
cat > "$PB/curl" <<'E'
#!/bin/sh
echo curl >> "$CURL_LOG"
if [ -n "${CURL_BARRIER:-}" ]; then
  echo "lstart $$" >> "$CURL_LOG"
  while [ ! -e "$CURL_BARRIER" ]; do sleep 0.05; done
  echo "lend $$" >> "$CURL_LOG"
else
  s="${CURL_SLEEP:-0}"
  [ "$s" = 0 ] || sleep "$s"
fi
case "${PNET:-ok}" in ok) printf 200; exit 0;; *) printf 000; exit 7;; esac
E
cat > "$PB/claude" <<'E'
#!/usr/bin/env bash
exit 0
E
chmod +x "$PB/colab" "$PB/curl" "$PB/claude" "$PB/ssh" "$PB/fake-remote" "$PB/rsync"
export SSH_LOG="$T/sshlog" SSH_ARGS_LOG="$T/sshargs" CURL_LOG="$T/curllog"; : > "$SSH_LOG"; : > "$SSH_ARGS_LOG"; : > "$CURL_LOG"
PL() { PATH="$PB:$PATH" python3 "$H/scripts/places.py" "$@"; }
mkprobe() { printf '%s\n' "$1" > "$HOME/.config/factory/places"; rm -rf "$HOME/.config/factory/probe"; : > "$SSH_LOG"; }

# 1. 欢迎语混进输出仍解析对（负向核对：解析不认 FACPROBE1 标记行这条改回去就红）
mkprobe 'ph1 host fakeh1'
PL --now > "$T/o" 2>&1; grep -q '^ph1' "$T/o" && grep -q 'cpu\|4/16G' "$T/o" && grep -A1 '^ph1' "$T/o" | grep -q '构建'; ok "欢迎语混进探测输出仍解析对" $?

# 1b. 全自检唯一读真机负载/资源的一条：真探测脚本本身要在本机跑一遍，解析得出、负载读得出；
#      其余替身场所和本机调度都用上面钉的假值（负向核对：脚本不打 FACPROBE1 或 loadfree，这条红）
PATH="$PB:$PATH" python3 -c "import sys,subprocess; sys.path.insert(0,'$H/scripts'); import places; o=subprocess.run(['sh','-c',places.remote_cmd(places.PROBE_SH)],capture_output=True,text=True,timeout=30).stdout; f=places.parse_probe(o); lf=(f or {}).get('loadfree',''); sys.exit(0 if lf.replace('.','',1).isdigit() else 1)"; ok "真探测脚本本机跑一遍解析得出、读得出负载" $?

# 1c. 本机网络探测也走 curl，自检用假 curl 不联网（负向核对：走 urllib 真联网时 CURL_LOG 是空的，这条红）
: > "$CURL_LOG"; PL --fresh --now >/dev/null 2>&1; grep -q curl "$CURL_LOG"; ok "本机网络探测走 curl，自检不联网" $?

# 2. 只有欢迎语：判连不上
rm -rf "$HOME/.config/factory/probe"; FAKE_MODE=motd-only PL --now > "$T/o" 2>&1; grep '^ph1' "$T/o" | grep -q 连不上; ok "只有欢迎语判连不上" $?

# 3. ssh 包装写死 -n：登记 3 台都探到，且每次调用都带 -n（替身没带 -n 就什么都不吐；负向核对：rsh 里拿掉 -n，三台全连不上，这条红）
printf 'pn1 host f1\npn2 host f2\npn3 host f3\n' > "$HOME/.config/factory/places"; rm -rf "$HOME/.config/factory/probe"; : > "$SSH_LOG"
FAKE_MODE=motd PL --now > "$T/o" 2>&1
a=0; for h in pn1 pn2 pn3; do grep "^$h" "$T/o" | grep -q 构建 || a=1; done
[ "$a" = 0 ] && [ "$(wc -l < "$SSH_LOG" | tr -d " ")" -ge 3 ] && ! grep -q 'nf=0' "$SSH_LOG"; ok "3 台登记全探到、每次 ssh 都带 -n" $?

# 4. 连不上进冷却：第一次失败只冷却 60 秒，冷却期内不再探，表里写还剩多少秒再试；过期靠拨缓存时间戳验
#    （负向核对：冷却判断改回去，第二次又发起 ssh；第一次就冷却 5 分钟，提示不是 60 秒；拨回 61 秒还不重探，这条都红）
rm -rf "$HOME/.config/factory/probe"; : > "$SSH_LOG"
FAKE_MODE=fail PL --now >/dev/null 2>&1; n1=$(wc -l < "$SSH_LOG" | tr -d ' ')
FAKE_MODE=motd PL --now > "$T/o" 2>&1; n2=$(wc -l < "$SSH_LOG" | tr -d ' ')
python3 -c 'import json,sys; p=sys.argv[1]; d=json.load(open(p)); d["ts"]-=61; json.dump(d,open(p,"w"))' "$HOME/.config/factory/probe/pn1"
FAKE_MODE=motd PL --now >/dev/null 2>&1; n3=$(wc -l < "$SSH_LOG" | tr -d ' ')
grep '^pn1' "$T/o" | grep -qE '冷却中（[0-9]+ 秒后再试）' && [ "$n1" -ge 1 ] && [ "$n2" = "$n1" ] && [ "$n3" -gt "$n2" ]; ok "连不上进冷却（第一次只 60 秒），冷却期内不再探，提示写还剩多少秒再试；过期靠拨缓存时间戳验" $?
pcstat() { python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); print(d.get("state"), int(d.get("fails") or 0), int(d.get("cooldown") or 0))' "$HOME/.config/factory/probe/$1"; }   # 这处缓存的 状态 连着几次 这一轮冷却多少秒
pcage() { python3 -c 'import json,sys; p=sys.argv[1]; d=json.load(open(p)); d["ts"]-=float(sys.argv[2]); json.dump(d,open(p,"w"))' "$HOME/.config/factory/probe/$1" "${2:-61}"; }   # 把这处的探测时间拨回几秒

# 4p. 连着探不到按次数冷却：第一次 60 秒，第二次还是 60 秒，连着第三次才满冷却；探到一次就重新数
#     （负向核对：第一次就满冷却，拨回 61 秒那两次都不再探、次数停在 1，红；次数不累加，第三次还是 60，红；探到了不清零，最后又是满冷却，红）
printf 'pseq host f1\n' > "$HOME/.config/factory/places"; rm -rf "$HOME/.config/factory/probe"; : > "$SSH_LOG"
FAKE_MODE=fail PL --now > "$T/o" 2>&1; s1="$(pcstat pseq)"; c1=$(wc -l < "$SSH_LOG" | tr -d ' ')
grep '^pseq' "$T/o" | grep -q '连不上，60 秒后再试' && [ "$s1" = "unreachable 1 60" ] && [ "$c1" = 2 ]; a=$?   # 立刻拒接：马上用两倍限时再探一次，也不通
FAKE_MODE=fail PL --now > "$T/o" 2>&1; grep '^pseq' "$T/o" | grep -qE '冷却中（(60|5[0-9]) 秒后再试）'; b=$?
pcage pseq 61; FAKE_MODE=fail PL --now > "$T/o" 2>&1; s2="$(pcstat pseq)"; grep '^pseq' "$T/o" | grep -q '连不上，60 秒后再试' && [ "$s2" = "unreachable 2 60" ]; c=$?
pcage pseq 61; FAKE_MODE=fail PL --now > "$T/o" 2>&1; s3="$(pcstat pseq)"; grep '^pseq' "$T/o" | grep -q '连不上，90 秒后再试' && [ "$s3" = "unreachable 3 90" ]; d=$?   # 自检里满冷却是 90 秒
pcage pseq 61; FAKE_MODE=fail PL --now > "$T/o" 2>&1; grep '^pseq' "$T/o" | grep -qE '冷却中（2[0-9] 秒后再试）'; e=$?   # 满冷却里拨回 61 秒还在冷，不再探
pcage pseq 91; FAKE_MODE=motd PL --fresh --now > "$T/o" 2>&1; grep '^pseq' "$T/o" | grep -q '构建'; f=$?   # 满冷却过了，探通了
FAKE_MODE=fail PL --fresh --now > "$T/o" 2>&1; s4="$(pcstat pseq)"; grep '^pseq' "$T/o" | grep -q '连不上，60 秒后再试' && [ "$s4" = "unreachable 1 60" ]; g=$?
[ "${a}${b}${c}${d}${e}${f}${g}" = 0000000 ]; r=$?; [ "$r" = 0 ] || { echo "--4p ${s1}|${s2}|${s3}|${s4} ${a}${b}${c}${d}${e}${f}${g}--"; grep '^pseq' "$T/o"; }
ok "连着探不到按次数冷却：前两次 60 秒、第三次才满冷却，探到一次重新数" "$r"

# 4q. 同一轮两台以上同时超时、或主控机自己 steal 高：按主控机慢处理——不冷却，表里写“主控机太忙，探测慢”，下一轮照旧探
#     （负向核对：两台同时超时各按连不上冷却，前半红、下一轮不再探；主控机 steal 高时单台超时照旧冷却，后半红）
printf 'psl1 host f1\npsl2 host f2\n' > "$HOME/.config/factory/places"; rm -rf "$HOME/.config/factory/probe"; : > "$SSH_LOG"
SSH_DELAY=15 FAC_PROBE_TIMEOUT=0.5 FAKE_MODE=motd PL --now > "$T/o" 2>&1; n1=$(wc -l < "$SSH_LOG" | tr -d ' ')
SSH_DELAY=15 FAC_PROBE_TIMEOUT=0.5 FAKE_MODE=motd PL --now > "$T/o2" 2>&1; n2=$(wc -l < "$SSH_LOG" | tr -d ' ')
a=0; for h in psl1 psl2; do grep -h "^$h" "$T/o" "$T/o2" | grep -q '主控机太忙，探测慢' || a=1; done
[ "$a" = 0 ] && ! grep -E '^psl' "$T/o" | grep -q '连不上' && [ "$n1" = 4 ] && [ "$n2" = 8 ]; a=$?   # 每台两轮各探了两次：没进冷却
printf 'psl3 host f3\n' > "$HOME/.config/factory/places"; rm -rf "$HOME/.config/factory/probe"; : > "$SSH_LOG"
SSH_DELAY=15 FAC_PROBE_TIMEOUT=0.5 FAC_SELF_STEAL=50 FAKE_MODE=motd PL --now > "$T/o3" 2>&1; n3=$(wc -l < "$SSH_LOG" | tr -d ' ')
SSH_DELAY=15 FAC_PROBE_TIMEOUT=0.5 FAC_SELF_STEAL=50 FAKE_MODE=motd PL --now > "$T/o4" 2>&1; n4=$(wc -l < "$SSH_LOG" | tr -d ' ')
grep -h '^psl3' "$T/o3" "$T/o4" | grep -q '主控机太忙，探测慢' && ! grep -h '^psl3' "$T/o3" "$T/o4" | grep -q '连不上' && [ "$n3" = 2 ] && [ "$n4" = 4 ]; b=$?   # 只有一台超时，但主控机 steal 高：一样不冷却
rm -rf "$HOME/.config/factory/probe"
[ "$a" = 0 ] && [ "$b" = 0 ]; r=$?; [ $r = 0 ] || { echo "--4q ${n1}/${n2} ${n3}/${n4}--"; grep -hE '^psl' "$T/o" "$T/o2" "$T/o3" "$T/o4"; }
ok "同一轮两台以上同时超时、或主控机 steal 高：按主控机慢处理，不冷却，写“主控机太忙，探测慢”" $r

# 4r. 真的连不上（立刻拒接）照旧冷却：主控机忙也不按慢处理，冷却里不再探，每轮不拖慢
#     （负向核对：拒接也走主控机慢那条不冷却，第二次照样发起 ssh、表里不写连不上，红）
printf 'pref host f1\n' > "$HOME/.config/factory/places"; rm -rf "$HOME/.config/factory/probe"; : > "$SSH_LOG"
FAC_SELF_STEAL=50 FAKE_MODE=fail PL --now > "$T/o" 2>&1; n1=$(wc -l < "$SSH_LOG" | tr -d ' ')
t0=$(date +%s); FAC_SELF_STEAL=50 FAKE_MODE=fail PL --now > "$T/o2" 2>&1; n2=$(wc -l < "$SSH_LOG" | tr -d ' '); t1=$(date +%s)
grep -h '^pref' "$T/o" "$T/o2" | grep -q '连不上，60 秒后再试' && grep -h '^pref' "$T/o2" | grep -qE '冷却中（(60|5[0-9]) 秒后再试）' && [ "$n1" = 2 ] && [ "$n2" = 2 ] && [ $((t1 - t0)) -le 5 ]; a=$?
[ "$a" = 0 ] || { echo "--4r ${n1}/${n2} $((t1 - t0))s--"; grep -h '^pref' "$T/o" "$T/o2"; }
ok "真的连不上（立刻拒接）照旧冷却：主控机忙也不放宽，冷却里不再探" "$a"

# 4s. fac run 传文件、开跑那几步连不上时，冷却走探测同一个判断：这处上有活、心跳新鲜，或主控机太忙，就不冷却这台机器；
#     材料、沙箱探测、推送必败、重派保护这类不是连不上的失败按各自判定，推送必败/重派保护不冷却机器
#     （负向核对：日志里有“连不上”就一律冷却，前两条红；推送必败当连不上或不判不冷却，后两条红）
rm -rf "$HOME/.config/factory/leases" "$HOME/.config/factory/probe"; mkdir -p "$HOME/.config/factory/leases" "$T/vroot"
python3 - "$H" "$T/vroot" <<'PYV'
import os,sys,time
sys.path.insert(0,sys.argv[1]+"/scripts")
import places
CF=places.CFG; root=sys.argv[2]; os.environ.pop("FAC_SELF_STEAL",None)
def lease(job):
    with open(os.path.join(CF,"leases",job),"w") as f:
        f.write('{"place":"fh","job":"%s","engine":"zcode"}\n' % job)
def beat(job,ago):
    d=os.path.join(root,"_tmp","factory",job,"out-zcode"); os.makedirs(d,exist_ok=True)
    open(os.path.join(d,"heartbeat"),"w").write("%d 3 1200 abc\n" % int(time.time()-ago))
def unlease():
    for x in os.listdir(os.path.join(CF,"leases")): os.unlink(os.path.join(CF,"leases",x))
V=places.stage_failure_verdict; conn="ssh: connect to host fh port 22: Connection timed out"
beat("vj",60); lease("vj")
a=V("fh",conn,255,root,"push")=={"cool":False,"note":places.TIMEOUT_ALIVE_NOTE}
beat("vj",600)
b=V("fh",conn,255,root,"push")=={"cool":True,"note":""}
unlease(); os.environ["FAC_SELF_STEAL"]="50"
c=V("fh","",124,root,"start")=={"cool":False,"note":places.MASTER_SLOW_NOTE}
os.environ["FAC_SELF_STEAL"]="0"; lease("vj"); beat("vj",60)
d=V("fh","推送必败：远程 origin 拒收",1,root,"push")["cool"] is False and V("fh","重派保护：远程还有没回本机的东西",1,root,"push")["cool"] is False and V("fh","zcode 的 --probe 退出 3：沙箱里看得到什么不知道",1,root,"prepare")=={"cool":True,"note":""}
sys.exit(0 if all((a,b,c,d)) else 1)
PYV
r=$?; [ "$r" = 0 ] || echo "--4s--"
ok "fac run 传文件、开跑连不上时冷却走探测同一个判断：心跳新鲜或主控机太忙就不冷却，别的失败照旧冷却" "$r"
rm -rf "$HOME/.config/factory/leases" "$HOME/.config/factory/probe" "$T/vroot"

# 4t. SSH ControlMaster 本机复用套接字自愈：真实 Unix 域套接字当受控 ControlPath；假 ssh 第一次见到它就对远程命令吐 mux 错、退 255。
#     正例：驱动清掉坏 sock 后同一条远程命令只原地重试 1 次，stdout 连 NUL 都原样透传；第二次还是 mux 错也不会有第三次。
#     （负向核对：撤掉 rsh_t 的自愈，正例第一次 255 直接失败、计数只有 1，红；重试不写次数上限，ALWAYS 那条计数变 3，红）
MB="$T/muxbin"; mkdir -p "$MB"
cat > "$MB/ssh" <<'E'
#!/usr/bin/env bash
if [ "${1:-}" = "-G" ]; then printf 'controlpath %s\ncontrolmaster auto\n' "${MUX_TEST_CP:-none}"; exit 0; fi
last=""
for a in "$@"; do last="$a"; done
case " $* " in *" -O exit "*) exit 0;; esac
case "$last" in
'echo FAC-ALIVE-OK')
  if [ -n "${MUX_TEST_ALIVE_MUX:-}" ] && [ -S "${MUX_TEST_CP:-/nonexistent}" ]; then echo 'mux_client_request_session: send fds failed' >&2; exit 255; fi
  echo FAC-ALIVE-OK; exit 0;;
*base64*)
  echo x >> "$MUX_TEST_COUNT"
  n=$(wc -l < "$MUX_TEST_COUNT" | tr -d ' ')
  if [ -n "${MUX_TEST_CONNREF:-}" ]; then echo 'ssh: connect to host muxh port 22: Connection refused' >&2; exit 255; fi
  if [ -n "${MUX_TEST_RC1:-}" ]; then echo 'remote command failed' >&2; exit 1; fi
  fail=0
  [ -n "${MUX_TEST_ALWAYS:-}" ] && fail=1
  if [ "$n" = 1 ]; then [ -n "${MUX_TEST_FORCE_FIRST:-}" ] && fail=1; fi
  [ -S "${MUX_TEST_CP:-/nonexistent}" ] && fail=1
  if [ "$fail" = 1 ]; then echo 'mm_send_fd: sendmsg(2): Broken pipe' >&2; echo 'mux_client_request_session: send fds failed' >&2; exit 255; fi
  printf 'mux-out\000end\n'; exit 0;;
*) exit 1;;
esac
E
chmod +x "$MB/ssh"
mux_sock() { python3 - "$1" <<'PYMUXSOCK'
import socket,sys
s=socket.socket(socket.AF_UNIX); s.bind(sys.argv[1]); s.close()
PYMUXSOCK
}
mux_run() { env PATH="$MB:$PB:$PATH" FAC_HOST=muxh FAC_PLACE_CONN= FAC_PLACE_CONNECT= FAC_JOB=muxj FAC_ENGINE=enga FAC_WORKTREE="$T/r" FAC_BRIEF="$T/body" FAC_OUT="$T/muxout" FAC_PROJECT_ROOT="$T/r" FAC_BASE=main FAC_SSH_TIMEOUT=5 FAC_ALIVE_TIMEOUT=2 MUX_TEST_CP="$1" MUX_TEST_COUNT="$2" MUX_TEST_FORCE_FIRST="${MUX_TEST_FORCE_FIRST:-}" MUX_TEST_ALWAYS="${MUX_TEST_ALWAYS:-}" MUX_TEST_CONNREF="${MUX_TEST_CONNREF:-}" MUX_TEST_RC1="${MUX_TEST_RC1:-}" MUX_TEST_ALIVE_MUX="${MUX_TEST_ALIVE_MUX:-}" bash "$H/scripts/drivers/remote.sh" poll > "$3.stdout" 2> "$3.stderr"; }
MUXD="$T/muxd"; mkdir -p "$MUXD"
SOCK="$MUXD/ctl"; mux_sock "$SOCK"; mksock=$?
: > "$MUXD/c-pos"; mux_run "$SOCK" "$MUXD/c-pos" "$MUXD/pos"; prc=$?
printf 'mux-out\000end\n' > "$MUXD/expect"; cntpos=$(wc -l < "$MUXD/c-pos" | tr -d ' ')
[ "$mksock" = 0 ] && [ "$prc" = 0 ] && [ "$cntpos" = 2 ] && [ ! -e "$SOCK" ] && cmp -s "$MUXD/expect" "$MUXD/pos.stdout" && grep -q 'ssh 本机复用套接字故障' "$MUXD/pos.stderr"; r=$?
ok "SSH mux 自愈正例：坏 ControlSocket 是真实 Unix 域套接字时，首次 mux_client_request_session/send fds failed 退 255 后清掉受控 sock，同一条命令只重试 1 次且 stdout 字节级原样透传" "$r"
mux_sock "$SOCK"; : > "$MUXD/c-always"; MUX_TEST_ALWAYS=1 mux_run "$SOCK" "$MUXD/c-always" "$MUXD/always"; arc=$?; unset MUX_TEST_ALWAYS
cntalways=$(wc -l < "$MUXD/c-always" | tr -d ' ')
[ "$arc" != 0 ] && [ "$cntalways" = 2 ]; ok "SSH mux 自愈上限：第二次仍是本机 mux 错时收手，假 ssh 正好被调 2 次，绝不重跑第 3 次" $?

# 4u. mux_clean_sock 安全边界：软链接（哪怕指向真套接字）、普通文件、越出受控目录的真套接字都拒绝删，目标完好并打清楚告警；
#     ensure_alive 第一次验活失败也会同步清掉僵死坏 sock 再重建。（负向核对：软链接照删、普通文件照删、/tmp 外不核边界，对应目标消失，红）
REG="$MUXD/regular"; printf x > "$REG"; : > "$MUXD/c-reg"; MUX_TEST_FORCE_FIRST=1 mux_run "$REG" "$MUXD/c-reg" "$MUXD/reg"; rgrc=$?; unset MUX_TEST_FORCE_FIRST
[ "$rgrc" = 0 ] && [ -f "$REG" ] && grep -q '不是本机 Unix 域套接字' "$MUXD/reg.stderr"; r1=$?
REALSOCK="$MUXD/realsock"; mux_sock "$REALSOCK"; LINKSOCK="$MUXD/linksock"; ln -s "$REALSOCK" "$LINKSOCK"
: > "$MUXD/c-link"; mux_run "$LINKSOCK" "$MUXD/c-link" "$MUXD/link"; lrc=$?; cntlink=$(wc -l < "$MUXD/c-link" | tr -d ' ')
[ "$lrc" != 0 ] && [ "$cntlink" = 2 ] && [ -L "$LINKSOCK" ] && [ -S "$REALSOCK" ] && grep -q '软链接' "$MUXD/link.stderr"; r2=$?
mkdir -p "$H/_tmp"; OUTD="$(mktemp -d "$H/_tmp/mxs.XXXXXX" 2>/dev/null)"; mko=$?; orc=1; cntout=0
if [ "$mko" = 0 ] && mux_sock "$OUTD/s"; then : > "$MUXD/c-out"; mux_run "$OUTD/s" "$MUXD/c-out" "$MUXD/out"; orc=$?; cntout=$(wc -l < "$MUXD/c-out" | tr -d ' '); fi
[ "$mko" = 0 ] && [ "$orc" != 0 ] && [ "$cntout" = 2 ] && [ -S "$OUTD/s" ] && grep -q '不在受控目录内' "$MUXD/out.stderr"; r3=$?
[ -z "$OUTD" ] || { rm -f "$OUTD/s"; rmdir "$OUTD" 2>/dev/null || :; }
mux_sock "$SOCK"; : > "$MUXD/c-alive"; MUX_TEST_ALIVE_MUX=1 mux_run "$SOCK" "$MUXD/c-alive" "$MUXD/alive"; alrc=$?; unset MUX_TEST_ALIVE_MUX
cntalive=$(wc -l < "$MUXD/c-alive" | tr -d ' ')
[ "$alrc" = 0 ] && [ "$cntalive" = 1 ] && [ ! -e "$SOCK" ] && grep -q '已重建' "$MUXD/alive.stderr"; r4=$?
[ "$r1" = 0 ] && [ "$r2" = 0 ] && [ "$r3" = 0 ] && [ "$r4" = 0 ]; r=$?
[ "$r" = 0 ] || { echo "--4u r=$r1$r2$r3$r4 rc=$rgrc/$lrc/$orc/$alrc--"; cat "$MUXD/reg.stderr" "$MUXD/link.stderr" "$MUXD/out.stderr" "$MUXD/alive.stderr" 2>/dev/null; }
ok "SSH mux 清理安全边界：普通文件、软链接（指向真套接字）和越出受控目录的套接字都拒绝删除且目标完好；ensure_alive 首次验活失败同步清坏 sock 后重建" "$r"

# 4v. 非本机 mux 错误绝不重跑：远端命令退 1、或退 255 但 stderr 只是 Connection refused 时，假 ssh 都只被调 1 次（防非幂等远程命令跑两遍）
: > "$MUXD/c-ref"; MUX_TEST_CONNREF=1 mux_run "$MUXD/no-sock" "$MUXD/c-ref" "$MUXD/ref"; crc=$?; unset MUX_TEST_CONNREF
: > "$MUXD/c-rc1"; MUX_TEST_RC1=1 mux_run "$MUXD/no-sock" "$MUXD/c-rc1" "$MUXD/rc1"; e1rc=$?; unset MUX_TEST_RC1
cntref=$(wc -l < "$MUXD/c-ref" | tr -d ' '); cntrc1=$(wc -l < "$MUXD/c-rc1" | tr -d ' ')
[ "$crc" != 0 ] && [ "$e1rc" != 0 ] && [ "$cntref" = 1 ] && [ "$cntrc1" = 1 ] && ! grep -q 'ssh 本机复用套接字故障' "$MUXD/ref.stderr" && ! grep -q 'ssh 本机复用套接字故障' "$MUXD/rc1.stderr"; r=$?
ok "非 mux 错误不重跑：退 1 或退 255 但只是 Connection refused 时 rsh_t 都只调用 1 次假 ssh，绝不把非幂等远程命令跑第二遍" "$r"

# 4v2. rsh_t 超 150KB 脚本经 stdin 传输（避开 Linux 128KB MAX_ARG_STRLEN）+ 兼容 base64 -D + mux 重试仍完整携带 stdin
#      负向对照：按旧写法把 base64 塞进单个命令行参数会超过 131072 字节；严格假 ssh 模拟 Linux 128KB 单参数硬限与 -n 吞 stdin
BIGD="$T/rshbig"; BIGB="$BIGD/bin"; BIGDB="$BIGD/b64d-only"; mkdir -p "$BIGB" "$BIGDB"
cat > "$BIGB/ssh" <<'E'
#!/usr/bin/env bash
if [ "${1:-}" = "-G" ]; then printf 'controlpath %s\ncontrolmaster auto\n' "${BIG_MUX_CP:-none}"; exit 0; fi
case " $* " in *" -O exit "*) exit 0;; esac
nf=0; maxa=0; last=""
for a in "$@"; do
  [ "$a" = "-n" ] && nf=1
  [ "${#a}" -gt "$maxa" ] && maxa="${#a}"
  last="$a"
done
[ -n "${BIG_CAP:-}" ] && printf '%s' "$last" > "$BIG_CAP"
printf '%s\t%s\n' "$nf" "$maxa" >> "$BIG_ARGS_META"
if [ "$maxa" -gt 131072 ]; then
  echo "/bin/bash: Argument list too long" >&2
  exit 126
fi
if [ -n "${BIG_MUX_COUNT:-}" ]; then
  echo x >> "$BIG_MUX_COUNT"
  if [ -S "${BIG_MUX_CP:-/nonexistent}" ]; then
    # 模拟首次连接已消耗 stdin 却报 mux 故障退 255：验证 rsh_t 重试时重新喂入完整 stdin
    cat >/dev/null
    echo 'mm_send_fd: sendmsg(2): Broken pipe' >&2
    echo 'mux_client_request_session: send fds failed' >&2
    exit 255
  fi
fi
if [ "$nf" = 1 ]; then
  "${BIG_LOGIN_SH:-bash}" -c "$last" </dev/null
else
  "${BIG_LOGIN_SH:-bash}" -c "$last"
fi
E
REAL_B64="$(command -v base64)"
cat > "$BIGDB/base64" <<E
#!/bin/sh
if [ "\${1:-}" = "-d" ]; then exit 1; fi
if [ "\${1:-}" = "-D" ]; then
  if printf 'YQ==' | "$REAL_B64" -D >/dev/null 2>&1; then exec "$REAL_B64" -D; else exec "$REAL_B64" -d; fi
fi
exec "$REAL_B64" "\$@"
E
chmod +x "$BIGB/ssh" "$BIGDB/base64"
python3 - "$BIGD/big.sh" "$BIGD/expect.sha" <<'PYBIG'
import hashlib, sys
body = "".join("# payload line %06d %s\n" % (i, "x" * 64) for i in range(2000))
digest = hashlib.sha256(body.encode("utf-8")).hexdigest()
script = body + "printf 'BIGOK:%%s\\n' %s\n" % digest
assert len(script.encode("utf-8")) > 150 * 1024, len(script)
open(sys.argv[1], "w", encoding="utf-8").write(script)
open(sys.argv[2], "w", encoding="utf-8").write("BIGOK:%s\n" % digest)
PYBIG
# 提取 remote.sh 中从开头到 rsh() 定义为止的真实实现（截在 alive() 之前），零复制直接测 rsh_t
sed -n '1,/^rsh() {/p' "$H/scripts/drivers/remote.sh" > "$BIGD/rsh_lib.sh"
cat > "$BIGD/run_rsh.sh" <<'ERUN'
#!/usr/bin/env bash
set -- probe
. "$BIG_LIB"
mux_detect
script="$(cat "$BIG_SCRIPT")"
rsh_t 15 "$script"
ERUN
chmod +x "$BIGD/run_rsh.sh"
# 负向对照：验证旧写法单参数字节数确实超过 Linux MAX_ARG_STRLEN（131072）
old_b64_len="$(python3 -c 'import base64,sys; b=base64.b64encode((open(sys.argv[1],"rb").read()+b"\n")).decode(); print(len("(echo %s | base64 -d 2>/dev/null || echo %s | base64 -D) | bash" % (b, b)))' "$BIGD/big.sh")"
# 正向 1：>150KB 脚本经 rsh_t 正常执行且单参数远小于 128KB、不带 -n
: > "$BIGD/meta1"
env PATH="$BIGB:$PATH" BIG_LIB="$BIGD/rsh_lib.sh" BIG_SCRIPT="$BIGD/big.sh" BIG_ARGS_META="$BIGD/meta1" \
  FAC_HOST=bigh FAC_PLACE_CONN= FAC_PLACE_CONNECT= FAC_JOB=bigj FAC_ENGINE=enga FAC_WORKTREE="$T/r" FAC_BRIEF="$T/body" FAC_OUT="$BIGD/out" FAC_PROJECT_ROOT="$T/r" FAC_BASE=main FAC_SSH_TIMEOUT=15 \
  bash "$BIGD/run_rsh.sh" > "$BIGD/out1" 2> "$BIGD/err1"; big_rc1=$?
big_nf1="$(awk 'NR==1{print $1}' "$BIGD/meta1")"; big_max1="$(awk 'NR==1{print $2}' "$BIGD/meta1")"
# 正向 1b：远端仅支持 base64 -D（不支持 -d）时同样完整还原执行（macOS/Ubuntu 双平台均真测 -D 回退路径）
: > "$BIGD/meta1d"
env PATH="$BIGB:$BIGDB:$PATH" BIG_LIB="$BIGD/rsh_lib.sh" BIG_SCRIPT="$BIGD/big.sh" BIG_ARGS_META="$BIGD/meta1d" \
  FAC_HOST=bigh FAC_PLACE_CONN= FAC_PLACE_CONNECT= FAC_JOB=bigj FAC_ENGINE=enga FAC_WORKTREE="$T/r" FAC_BRIEF="$T/body" FAC_OUT="$BIGD/out" FAC_PROJECT_ROOT="$T/r" FAC_BASE=main FAC_SSH_TIMEOUT=15 \
  bash "$BIGD/run_rsh.sh" > "$BIGD/out1d" 2> "$BIGD/err1d"; big_rc1d=$?
cmp -s "$BIGD/expect.sha" "$BIGD/out1d"; big_cmp1d=$?
[ "$old_b64_len" -gt 131072 ] && [ "$big_rc1" = 0 ] && cmp -s "$BIGD/expect.sha" "$BIGD/out1" && [ "$big_nf1" = 0 ] && [ -n "$big_max1" ] && [ "$big_max1" -lt 1024 ] && [ "$big_rc1d" = 0 ] && [ "$big_cmp1d" = 0 ]; r_big1=$?
[ "$r_big1" = 0 ] || { echo "--4v2-big old=$old_b64_len rc1=$big_rc1 nf=$big_nf1 max=$big_max1 rc1d=$big_rc1d/$big_cmp1d--"; cat "$BIGD/err1" "$BIGD/err1d" 2>/dev/null; head -3 "$BIGD/out1" "$BIGD/expect.sha" 2>/dev/null; }
ok "rsh_t 超 150KB 脚本经 stdin 传输：旧写法单参数 ${old_b64_len}B > 131072B，新写法单参数仅 ${big_max1}B 且不带 -n，完整执行校验通过并兼容 base64 -D" "$r_big1"
# 正向 2：mux 重试仍携带完整 >150KB stdin（首次消费 stdin 后报 mux 错退 255，清理坏 sock 重试第 2 次仍完整还原执行）
BIGSOCK="$BIGD/mux.ctl"; mux_sock "$BIGSOCK"; big_mksock=$?
: > "$BIGD/meta2"; : > "$BIGD/cnt2"
env PATH="$BIGB:$PATH" BIG_LIB="$BIGD/rsh_lib.sh" BIG_SCRIPT="$BIGD/big.sh" BIG_ARGS_META="$BIGD/meta2" BIG_MUX_CP="$BIGSOCK" BIG_MUX_COUNT="$BIGD/cnt2" \
  FAC_HOST=bigh FAC_PLACE_CONN= FAC_PLACE_CONNECT= FAC_JOB=bigj FAC_ENGINE=enga FAC_WORKTREE="$T/r" FAC_BRIEF="$T/body" FAC_OUT="$BIGD/out" FAC_PROJECT_ROOT="$T/r" FAC_BASE=main FAC_SSH_TIMEOUT=15 \
  bash "$BIGD/run_rsh.sh" > "$BIGD/out2" 2> "$BIGD/err2"; big_rc2=$?
big_cnt2="$(wc -l < "$BIGD/cnt2" | tr -d ' ')"
[ "$big_mksock" = 0 ] && [ "$big_rc2" = 0 ] && [ "$big_cnt2" = 2 ] && [ ! -e "$BIGSOCK" ] && cmp -s "$BIGD/expect.sha" "$BIGD/out2" && grep -q 'ssh 本机复用套接字故障' "$BIGD/err2"; r_big2=$?
[ "$r_big2" = 0 ] || { echo "--4v2-mux mk=$big_mksock rc2=$big_rc2 cnt=$big_cnt2--"; cat "$BIGD/err2" 2>/dev/null; head -3 "$BIGD/out2" "$BIGD/expect.sha" 2>/dev/null; }
ok "rsh_t mux 重试携带完整 stdin：首次退 255 报 mux 错并消耗 stdin 后，清掉坏 sock 重试第 2 次仍完整送达 >150KB 脚本并校验通过" "$r_big2"

# 4v3. rsh_t 解码串外层包 sh -c '...'：远端登录壳是 csh/tcsh/fish 时不认 POSIX 的 $(...) 与 if 语法，登录壳那一层只能有 sh -c '…'，
#      解码逻辑全在单引号里交给 sh；单参 < 256B、单引号外的登录壳层不含裸 if / $( ；登录壳换成 POSIX sh 实跑，stdin 的 base64 完整送达执行
BIG_CAP="$BIGD/rcmd.cap"
: > "$BIGD/meta3"
env PATH="$BIGB:$PATH" BIG_LIB="$BIGD/rsh_lib.sh" BIG_SCRIPT="$BIGD/big.sh" BIG_ARGS_META="$BIGD/meta3" BIG_CAP="$BIG_CAP" BIG_LOGIN_SH=/bin/sh \
  FAC_HOST=bigh FAC_PLACE_CONN= FAC_PLACE_CONNECT= FAC_JOB=bigj FAC_ENGINE=enga FAC_WORKTREE="$T/r" FAC_BRIEF="$T/body" FAC_OUT="$BIGD/out" FAC_PROJECT_ROOT="$T/r" FAC_BASE=main FAC_SSH_TIMEOUT=15 \
  bash "$BIGD/run_rsh.sh" > "$BIGD/out3" 2> "$BIGD/err3"; big_rc3=$?
big_max3="$(awk 'NR==1{print $2}' "$BIGD/meta3")"
big_cmd3="$(cat "$BIG_CAP" 2>/dev/null)"
big_pre3="${big_cmd3%%\'*}"; big_post3="${big_cmd3##*\'}"
big_nostri3="${big_cmd3//\'/}"; big_nq3=$(( ${#big_cmd3} - ${#big_nostri3} ))
big_r3=0
[ "$big_rc3" = 0 ] && cmp -s "$BIGD/expect.sha" "$BIGD/out3" || big_r3=1
[ "$big_nq3" = 2 ] && [ "$big_pre3" = "sh -c " ] && [ -z "$big_post3" ] || big_r3=1
case "$big_pre3$big_post3" in *"if "*|*'$('*) big_r3=1;; esac
[ -n "$big_max3" ] && [ "$big_max3" -lt 256 ] && [ "${#big_cmd3}" -lt 256 ] || big_r3=1
[ "$big_r3" = 0 ] || { echo "--4v3-rcmd rc=$big_rc3 max=$big_max3 len=${#big_cmd3} quotes=$big_nq3 pre=[$big_pre3] post=[$big_post3]--"; cat "$BIGD/err3" 2>/dev/null; head -3 "$BIGD/out3" "$BIGD/expect.sha" 2>/dev/null; }
ok "rsh_t 解码串外层包 sh -c '...'：传给 ssh 的远程命令以 sh -c ' 开头、单引号共 ${big_nq3} 个且引号外不含裸 if / \$( ，单参 ${big_max3}B < 256B；登录壳换成 POSIX sh 实跑，stdin 的 base64 完整送达执行并校验通过" "$big_r3"

# 4w. places.py 冷却判定：本机 mux 特征先豁免，真实 Connection refused（无近期心跳、主控不忙）照旧冷却
#     （负向核对：撤掉 log_is_local_mux_failure 豁免，前三条 cool 变 True，红；放宽到 Connection refused，最后一条 cool 变 False，红）
rm -rf "$HOME/.config/factory/leases" "$HOME/.config/factory/probe"; mkdir -p "$HOME/.config/factory/leases"
python3 - "$H" <<'PYCM'
import os,sys
sys.path.insert(0,sys.argv[1]+"/scripts")
import places
os.environ["FAC_SELF_STEAL"]="0"
note="本机 ssh 复用套接字故障，不是这台机器的问题，不冷却"
samples=["mm_send_fd: sendmsg(2): Broken pipe","mux_client_request_session: send fds failed","ssh 本机复用套接字故障：已清理后重试","ControlSocket /tmp/x already exists"]
assert all(places.log_is_local_mux_failure(x) for x in samples)
assert not places.log_is_local_mux_failure("ssh: connect to host fh port 22: Connection refused")
V=places.stage_failure_verdict
assert all(V("fh",x,255,"","push")=={"cool":False,"note":note} for x in samples)
assert V("fh","ssh: connect to host fh port 22: Connection refused",255,"","push")=={"cool":True,"note":""}
PYCM
r=$?; [ "$r" = 0 ] || echo "--4w--"
ok "places.py 不误冷却：mm_send_fd/mux_client_request_session/ssh 本机复用套接字故障/ControlSocket 都 cool=False；真实 Connection refused 无心跳且主控不忙仍 cool=True" "$r"
rm -rf "$HOME/.config/factory/leases"

# 4b. 动态项 2 分钟、静态项 24 小时分开缓存；表里写探测时间（负向核对：整份冻 24 小时不会重探，动静态一起刷会把 4 核变成 99 核，都不对）
mkprobe 'pcache host fh'
PCPU=4 PMEMFREE=8 PNET=ok PNODE=no PL --now > /dev/null 2>&1
python3 -c 'import json,sys; p=sys.argv[1]; d=json.load(open(p)); k="dynamic_ts" if "dynamic_ts" in d else "ts"; d[k]-=150; json.dump(d,open(p,"w"))' "$HOME/.config/factory/probe/pcache"
: > "$SSH_LOG"
PCPU=99 PMEMFREE=1 PNET=no PNODE=no PL --now > "$T/o" 2>&1
grep '^pcache' "$T/o" | grep -q '4/16G' && grep '^pcache' "$T/o" | grep -q '空闲内存不够' && grep '^pcache' "$T/o" | grep -q '出不了网' && [ "$(wc -l < "$SSH_LOG" | tr -d " ")" -ge 1 ] && grep '^pcache' "$T/o" | grep -qE '[0-9]{2}:[0-9]{2}/[0-9]{2}:[0-9]{2}'; ok "动态项 2 分钟、静态项 24 小时分开缓存；表里写探测时间" $?

# 5. 缺工具且装不了时写出差什么（net=no 让“可装”股也不过）
mkprobe 'pt1 host fh'; rm -rf "$HOME/.config/factory/probe"
PNODE=no PNET=no PL --now > "$T/o" 2>&1; grep '^pt1' "$T/o" | grep -q '构建:node'; grep '^pt1' "$T/o" | grep -q 'node'; ok "缺工具时不能接一列写出差什么" $?

# 5b. 被墙机器不能误判连不上：三个网址并行起来才放行（看 rstart 事件，不看表）；探测超时 30 秒留足
#     （负向核对：网址串行探时第一个 curl 卡在放行点，rstart 凑不够 3 条，这条红；rsh 不认 FAC_PROBE_TIMEOUT，前半也红）
PATH="$PB:$PATH" python3 - "$H" <<'PYT'
import sys
sys.path.insert(0,sys.argv[1]+"/scripts")
import places
seen=[]
def fake_run(cmd, timeout, env=None):
    seen.append(timeout)
    return 0,"",""
places.run_out=fake_run
places.rsh("fake","true")
sys.exit(0 if len(seen) == 1 and seen[0] == 30 else 1)
PYT
ptm=$?
mkprobe 'pslow host fh'
rm -f "$T/curl-release"; : > "$CURL_LOG"
( export CURL_BARRIER="$T/curl-release" SSH_DELAY=1 PNET=no PNODE=no PJAVA=no; PL --now > "$T/o" 2>&1 ) & bp=$!
for i in $(seq 1 200); do
  [ "$(grep -c '^rstart ' "$CURL_LOG" 2>/dev/null)" -ge 3 ] && break
  kill -0 "$bp" 2>/dev/null || break
  sleep 0.2
done
rstart=$(grep -c '^rstart ' "$CURL_LOG" 2>/dev/null)
: > "$T/curl-release"
wait "$bp" 2>/dev/null || :
grep '^pslow' "$T/o" | grep -q '出不了网' && [ "$rstart" -ge 3 ] && [ "$ptm" = 0 ] && ! grep '^pslow' "$T/o" | grep -q '连不上'; ok "被墙时超时留足：三个网址并行探，显示出不了网，不误判连不上" $?

# 5b2. FAC_PROBE_TIMEOUT / FAC_PROBE_COOLDOWN：非法值当没设并在 stderr 提一次；冷却不大于超时时按超时两倍算
PATH="$PB:$PATH" python3 - "$H" <<'PYV'
import contextlib,io,os,sys
sys.path.insert(0,sys.argv[1]+"/scripts")
import places
bad=[]
def check(name,val,want):
    os.environ[name]=val
    places.ENV_WARNED.clear()
    err=io.StringIO()
    with contextlib.redirect_stderr(err):
        got=places.probe_timeout() if name=="FAC_PROBE_TIMEOUT" else places.probe_cooldown()
        again=places.probe_timeout() if name=="FAC_PROBE_TIMEOUT" else places.probe_cooldown()
    text=err.getvalue()
    if got != want or again != want or text.count(name) != 1:
        bad.append("{}={} got={}/{} err={!r}".format(name,val,got,again,text))
os.environ["FAC_PROBE_COOLDOWN"]="90"
for val in ("inf","-1","abc"):
    check("FAC_PROBE_TIMEOUT",val,12)
os.environ["FAC_PROBE_TIMEOUT"]="30"
for val in ("inf","-1","abc"):
    check("FAC_PROBE_COOLDOWN",val,300)
os.environ["FAC_PROBE_COOLDOWN"]="3"
places.ENV_WARNED.clear(); err=io.StringIO()
with contextlib.redirect_stderr(err):
    got=places.probe_cooldown()
if got != 60 or "超时的两倍" not in err.getvalue():
    bad.append("cooldown<=timeout got={} err={!r}".format(got,err.getvalue()))
os.environ["FAC_PROBE_TIMEOUT"]="30"; os.environ["FAC_PROBE_COOLDOWN"]="90"
if places.probe_timeout() != 30 or places.probe_cooldown() != 90:
    bad.append("valid override got={}/{}".format(places.probe_timeout(),places.probe_cooldown()))
if bad:
    print("\n".join(bad))
sys.exit(1 if bad else 0)
PYV
ok "探测超时/冷却环境变量：非法值用默认并提示一次，冷却不大于超时时按两倍算" $?

# 5c. 本机三个网址并行探：替身在第三个同时进场时放行；改回串行时同时在场的最多 1 个（不看表，负向核对：改回串行这条红）
PATH="$PB:$PATH" python3 - "$H" <<'PYN'
import shutil,subprocess,sys,threading
sys.path.insert(0,sys.argv[1]+"/scripts")
import places
lock=threading.Lock(); release=threading.Event(); state={"active":0,"max":0}
def fake_run(cmd,*args,**kwargs):
    with lock:
        state["active"]+=1; state["max"]=max(state["max"],state["active"])
        if state["active"] == 3: release.set()
    release.wait(10)
    with lock: state["active"]-=1
    return type("R",(),{"stdout":"200"})()
def watchdog():
    if not release.wait(10): release.set()   # 串行时放开，免得坏代码把自检吊死；是否并行看 max
threading.Thread(target=watchdog,daemon=True).start()
old_which,old_run=shutil.which,subprocess.run
shutil.which=lambda name: "/tmp/curl" if name == "curl" else None
subprocess.run=fake_run
try:
    out=places.net_probe()
finally:
    shutil.which,subprocess.run=old_which,old_run
sys.exit(0 if out == "ok" and state["max"] == 3 else 1)
PYN
ok "本机三个网址并行探，不串行等" $?

# 6. 远程有 claude 报要核对
mkprobe 'pt1 host fh'; PCLAUDE=yes PL --now > "$T/o" 2>&1; grep '^pt1' "$T/o" | grep -q 要核对; ok "远程有 claude 报要核对" $?

# 5d. 工人 CLI 装在 ~/.local/bin 也探得到；探测脚本删掉补 PATH 那行就探不到（负向核对）
cmd=$(python3 - "$H" <<'PY'
import base64,sys
sys.path.insert(0,sys.argv[1]+"/scripts")
import places
line="fac_path cli\n"   # 补 PATH 的只有这一处调用（内嵌的 fac-path.sh）：拿掉它，~/.local/bin 里的工人 CLI 就探不到
script=places.PROBE_SH.replace(line,"")
b64=base64.b64encode(script.encode()).decode()
print(f"(echo {b64} | base64 -d 2>/dev/null || echo {b64} | base64 -D) | sh")
PY
)
PCLI_DEVIN=yes "$PB/fake-remote" "$cmd" > "$T/probeout" 2>/dev/null || :
python3 -c 'import sys; sys.path.insert(0,"'"$H"'/scripts"); import places; f=places.parse_probe(open(sys.argv[1]).read()); sys.exit(0 if f and f.get("cli.devin")=="no" else 1)' "$T/probeout"; a=$?
[ "$a" = 0 ]; ok "探测脚本补 ~/.local/bin，删掉这行就探不到工人 CLI" $?

# 6b. macOS 远程用 sysctl/vm_stat 取内存：假 uname/sysctl + 藏起 /proc（负向核对：还读 /proc/meminfo 时 memfree=0，这条红）
mkprobe 'pmac host fh'
POS=Darwin PCPU=8 PMEMTOT=16 PMEMFREE=6 PL --now > "$T/o" 2>&1
grep '^pmac' "$T/o" | grep -q '8/16G' && grep '^pmac' "$T/o" | grep -q '构建:node' && ! grep '^pmac' "$T/o" | grep -q '空闲内存不够'; ok "macOS 远程内存走 sysctl/vm_stat，不读 /proc" $?

# 6c. Mac 当主控机也取得到内存（负向核对：local_facts 只读 /proc 时总数/空闲对不上，这条红）
MB="$T/macbin"; mkdir -p "$MB"
cat > "$MB/sysctl" <<'E'
#!/bin/sh
case "${2:-}" in
hw.ncpu) echo 8;;
hw.memsize) echo 17179869184;;
vm.pagesize) echo 4096;;
esac
E
cat > "$MB/vm_stat" <<'E'
#!/bin/sh
echo 'Mach Virtual Memory Statistics: (page size of 4096 bytes)'
echo 'Pages free:                             1572864.'
echo 'Pages inactive:                             0.'
E
chmod +x "$MB/sysctl" "$MB/vm_stat"
env -u FAC_SELF_LOCAL PATH="$MB:$PB:$PATH" python3 -c 'import sys; sys.path.insert(0,"'"$H"'/scripts"); import places; sys.platform="darwin"; f=places.local_facts(); sys.exit(0 if (f.get("cpu"),f.get("memtot"),f.get("memfree")) == ("8","16","6") else 1)'; ok "Mac 当主控机也用 sysctl/vm_stat 取内存" $?

# 6d. Chrome 认 chrome/google-chrome/chromium/chromium-browser 这几个命令名（负向核对：只认 chrome 时 google-chrome 这台红）
mkprobe 'pchrome host fh'
PCHROME=google PL --now > "$T/o" 2>&1
grep '^pchrome' "$T/o" | grep -q '界面验收' && ! grep '^pchrome' "$T/o" | grep -q '界面验收：'; ok "只装 google-chrome/chromium 也算有能跑的 Chrome" $?

# 6e. 重活看空闲核和让路信号：loadfree 够且让路进程没跑才亮（负向核对：不探测这两项永远不亮，红）
printf 'pload shared fh yield=fac-owner\n' > "$HOME/.config/factory/places"; rm -rf "$HOME/.config/factory/probe"
PLOAD1=0.5 PYIELD=no PL --now > "$T/o" 2>&1; grep '^pload' "$T/o" | grep -q '重活'; a=$?
PLOAD1=3.9 PYIELD=no PL --fresh --now > "$T/o2" 2>&1; grep '^pload' "$T/o2" | grep -q '重活' && b=1 || b=0
PLOAD1=0.5 PYIELD=yes PL --fresh --now > "$T/o3" 2>&1; grep '^pload' "$T/o3" | grep -q '重活' && c=1 || c=0
[ "$a" = 0 ] && [ "$b" = 0 ] && [ "$c" = 0 ]; ok "重活探测空闲核和让路信号" $?

# 7. 旧 hosts 被认出（负向核对：不再读旧文件，这一行就没了，红）
rm -f "$HOME/.config/factory/places"; printf 'oldh1\n' > "$HOME/.config/factory/hosts"; rm -rf "$HOME/.config/factory/probe"
PL --now > "$T/o" 2>&1; grep -q '^oldh1' "$T/o" && grep '^oldh1' "$T/o" | grep -q host; ok "旧 hosts 被认出" $?
rm -f "$HOME/.config/factory/hosts"   # 收走：调度那一节（12）的用例自己写 places、按名字断言哪处能放，旧 hosts 留着就多出一处“远程 oldh1”

# 8. --grant 写入后不再列为未授权；批处理额度列得出
#    授权只问探到装了的工人：这条问的是 devin，就在替身目录放一个假的 devin 命令，结论不看跑自检那台机器的 PATH 上碰巧有谁
#    （负向核对：拿掉这个替身，PATH 上有别的工人、没有 devin 的机器上这条红）
printf '#!/bin/sh\nexit 0\n' > "$PB/devin"; chmod +x "$PB/devin"
mkprobe 'pg1 host fg'
PL > "$T/o" 2>&1; grep -q 'code-to-colab' "$T/o" && grep -q 'devin \*' "$T/o" && grep -q '余额 147.95 单元，每小时 0.00，0 个在跑' "$T/o"; a=$?
PL --grant code-to-colab=no >/dev/null 2>&1 && PL --grant 'devin * 先问' >/dev/null 2>&1
PL > "$T/o" 2>&1; ! grep -q '^  code-to-colab' "$T/o" && ! grep -q '^  devin \*' "$T/o" && grep -q '^code-to-colab=no' "$HOME/.config/factory/policy" && grep -q '^devin \* 先问' "$HOME/.config/factory/migrate"; b=$?
[ "$a" = 0 ] && [ "$b" = 0 ]; ok "--grant 写进 migrate/policy 后不再列为未授权；批处理额度列得出" $?
rm -f "$PB/devin"

# 8b. --grant 校验值，替换时保留行尾注释（负向核对：codex host auto 能写入、注释被吞都红）
printf 'devin * 先问  # 问过小李\n' > "$HOME/.config/factory/migrate"; printf 'code-to-colab=no  # 先不放\n' > "$HOME/.config/factory/policy"
PL --grant 'devin * 自动' >/dev/null 2>&1 && PL --grant code-to-colab=yes >/dev/null 2>&1
grep -qx 'devin \* 自动  # 问过小李' "$HOME/.config/factory/migrate" && grep -qx 'code-to-colab=yes  # 先不放' "$HOME/.config/factory/policy"; a=$?
PL --grant 'codex host auto' >/dev/null 2>&1; b=$?
PL --grant bogus=yes >"$T/granterr" 2>&1; c=$?
! grep -q 'codex host auto' "$HOME/.config/factory/migrate" && ! grep -q '^bogus=' "$HOME/.config/factory/policy" && [ "$a" = 0 ] && [ "$b" -ne 0 ] && [ "$c" -ne 0 ] && grep -q 'yes/no' "$T/granterr" && grep -q '自动/先问/不许' "$T/granterr"; ok "--grant 校验工人决定和 policy 键值，报错说清认哪些值" $?

# 8c. GitHub 中转的授权 relay-github：没记录等于 no；只有装了 needs_origin 插件的机器才列进“还没有记录的授权”（没装的不问），列出来时说明就是警告全文；
#     --grant relay-github=yes 不带用户同意的原话被拒（退出非 0、同一次给的别的键也一项不写）并打出警告；带了 --relay-ack 才写进 policy——这一行行尾记下时间（ack=…），原话和时间记进 policy.ack；=no 不用带
#     有效授权只有一个判断 places.relay_grant：policy 里 yes、这一行带记号、policy.ack 里有对得上的非空白原话和时间，缺一样都算没授权并说缺哪样；关掉以后记号抹掉，手改回 yes 也不算
#     （负向核对：grant_refusal 恒返回空串，b、c、d 红；missing_grants 不看装没装 needs_origin 插件，a0 红；relay_grant 只看 yes 不看记号和原话，g1 到 g6 全红；write_grant 关的时候不抹记号，g6 红）
rm -f "$HOME/.config/factory/policy" "$HOME/.config/factory/policy.ack"; mkprobe 'pr1 host fh'
PL > "$T/o" 2>&1; ! grep -q '^  relay-github=' "$T/o"; a0=$?   # 没装 needs_origin 插件：不问中转
XF="$HOME/.config/factory/ext/places"; mkdir -p "$XF/asker"; printf 'needs_origin=yes\n' > "$XF/asker/meta"
PL > "$T/o" 2>&1; grep -q '^  relay-github=no' "$T/o" && grep -q '^      1\. 会把这个项目派活用的分支' "$T/o" && grep -q '^      3\. 用完会删分支' "$T/o" && grep -q '^      4\. 随时可以 fac resources --grant relay-github=no 关掉' "$T/o"; a=$?
rm -rf "$XF/asker"
PL --grant relay-github=yes > "$T/grantno" 2>&1; b=$?
PL --grant code-to-kaggle=yes relay-github=yes >/dev/null 2>&1; c=$?; [ ! -e "$HOME/.config/factory/policy" ]; d=$?
PL --grant relay-github=yes --relay-ack '同意开中转  # 这是我说的' > "$T/grantok" 2>&1; e=$?
grep -q '^relay-github=yes # ack=[0-9T:Z-]\{20\}$' "$HOME/.config/factory/policy"; e2=$?   # 这一行带着开它那一次的时间（下一步就写成 no 了，所以要现在记）
stamp="$(sed -n 's/^relay-github=yes # ack=//p' "$HOME/.config/factory/policy")"
rg() { python3 -c 'import sys; sys.path.insert(0,sys.argv[1]); import places; ok, why = places.relay_grant(); print("yes" if ok else "no"); print(why)' "$H/scripts"; }   # 有效授权的判断只此一处
rg > "$T/rg"; [ "$(sed -n 1p "$T/rg")" = yes ]; e3=$?   # 刚开：有效
grep -q 'Z	同意开中转 # 这是我说的$' "$HOME/.config/factory/policy.ack"; e4=$?
PL --grant relay-github=no >/dev/null 2>&1; f=$?; PL > "$T/o2" 2>&1; grep -qx 'relay-github=no' "$HOME/.config/factory/policy" && ! grep -q '^  relay-github=' "$T/o2"; f2=$?   # 这一刻 policy 里是 no（后面用例要手改它，所以现在记）
rg > "$T/rg"; [ "$(sed -n 1p "$T/rg")" = no ] && has "$(sed -n 2p "$T/rg")" 'relay-github=no，没开'; g0=$?
printf 'relay-github=yes\n' > "$HOME/.config/factory/policy"; rg > "$T/rg"   # 手工写的、旧文件留下的 yes：没有记号
[ "$(sed -n 1p "$T/rg")" = no ] && has "$(sed -n 2p "$T/rg")" '没带同意的记号'; g1=$?
printf 'relay-github=yes # ack=%s\n' "$stamp" > "$HOME/.config/factory/policy"; rm -f "$HOME/.config/factory/policy.ack"; rg > "$T/rg"
[ "$(sed -n 1p "$T/rg")" = no ] && has "$(sed -n 2p "$T/rg")" '没有对得上的原话'; g2=$?
printf '%s\t   \n' "$stamp" > "$HOME/.config/factory/policy.ack"; rg > "$T/rg"; [ "$(sed -n 1p "$T/rg")" = no ] && has "$(sed -n 2p "$T/rg")" '原话是空白'; g3=$?
printf 'relay-github=yes # ack=2999-01-01T00:00:00Z\n' > "$HOME/.config/factory/policy"; printf '2999-01-01T00:00:00Z\t同意\n' > "$HOME/.config/factory/policy.ack"; rg > "$T/rg"
[ "$(sed -n 1p "$T/rg")" = no ] && has "$(sed -n 2p "$T/rg")" '比现在还晚'; g4=$?
PL --grant relay-github=yes --relay-ack '同意开中转  # 这是我说的' >/dev/null 2>&1; rg > "$T/rg"; [ "$(sed -n 1p "$T/rg")" = yes ]; g5=$?
PL --grant relay-github=no >/dev/null 2>&1; sed 's/=no/=yes/' "$HOME/.config/factory/policy" > "$T/pol"; cp "$T/pol" "$HOME/.config/factory/policy"; rg > "$T/rg"   # 开过又关掉、旧 ack 还在，手改回 yes
[ "$(sed -n 1p "$T/rg")" = no ] && has "$(sed -n 2p "$T/rg")" '没带同意的记号'; g6=$?
[ "$a0" = 0 ] && [ "$a" = 0 ] && [ "$b" -ne 0 ] && has "$(cat "$T/grantno")" '必须同时带 --relay-ack' && has "$(cat "$T/grantno")" '离开公司的代码平台' && has "$(cat "$T/grantno")" '删分支不等于彻底抹掉' \
  && [ "$c" -ne 0 ] && [ "$d" = 0 ] && [ "$e" = 0 ] && [ "$e2" = 0 ] && [ "$e3" = 0 ] && [ "$e4" = 0 ] && has "$(cat "$T/grantok")" 'policy.ack' \
  && [ "$f" = 0 ] && [ "$f2" = 0 ] \
  && [ "$g0" = 0 ] && [ "$g1" = 0 ] && [ "$g2" = 0 ] && [ "$g3" = 0 ] && [ "$g4" = 0 ] && [ "$g5" = 0 ] && [ "$g6" = 0 ]
ok "GitHub 中转的授权：没记录等于 no；装了 needs_origin 插件才列在缺记录清单里（说明是警告全文），没装的不问；--grant relay-github=yes 不带原话被拒并打出警告，带了才写、这一行记下时间、原话和时间记进 policy.ack；有效授权只看 places.relay_grant：手工写的 yes、没有原话、原话空白、时间比现在晚、关掉后手改回 yes 都算没授权并说缺哪样" $?
# 9a. 仓库不认识的类型没有插件：登记得下，当这处不可用，resources 写明缺什么（负向核对：不认识的类型悄悄丢掉，这一行就没了，红）
XF="$HOME/.config/factory/ext/places"; rm -rf "$XF"
printf 'fb1 fakebox sess-1\n' > "$HOME/.config/factory/places"; rm -rf "$HOME/.config/factory/probe"
PL --now > "$T/o" 2>&1; grep '^fb1' "$T/o" | grep -q '没有 fakebox 插件'; ok "不认识的场所类型没有插件：当这处不可用，写“没有 <类型> 插件”" $?

# 9a1b. 假插件 fakebox 带 connect：探测走 connect 吐的 ssh 选项和主机名；通道吐的 NUL、孤立的 \r 也解析对；缓存键带类型和连接方式，先写临时文件再换名
#      （负向核对：探测不经 connect，或 ssh 输出按文本读、把孤立的 \r 当换行，前半红；缓存键不带类型或连接方式，后半红）
mkdir -p "$XF/fakebox"
printf 'order.build=2\norder.worker=3\norder.light=3\npolicy=fake-as-machine\nrepo=fake-as-machine\ngroup=fakeg\naccount_cap=no\n' > "$XF/fakebox/meta"
cat > "$XF/fakebox/connect" <<'E'
#!/usr/bin/env bash
# 假 connect，照真的样子：通道自己先吐一行噪声，再打一行 ssh 选项、一行主机名，行尾带 \r
echo "$1" >> "$CONNECT_LOG"; printf 'tunnel noise\r\n'; printf -- "-o ControlPath=${CONNECT_SOCK}/fake-$1 -o ControlMaster=no\r\nfakehost\r\n"
E
chmod +x "$XF/fakebox/connect"
export CONNECT_SOCK="$T" CONNECT_LOG="$T/connectlog" SSH_ARGS_LOG="$T/sshargs"
mkprobe 'fbk fakebox sess-aaa'; : > "$CONNECT_LOG"
PDOCKER=ok SSH_CRUD=1 PL --now > "$T/o" 2>&1
grep '^fbk' "$T/o" | grep -q '构建:docker' && grep -q -- "-o ControlPath=$T/fake-sess-aaa -o ControlMaster=no fakehost" "$SSH_ARGS_LOG" && grep -qx 'sess-aaa' "$CONNECT_LOG"; a=$?
printf 'fbk fakebox sess-bbb\n' > "$HOME/.config/factory/places"; PDOCKER=ok SSH_CRUD=1 PL --fresh --now >/dev/null 2>&1
ls "$HOME/.config/factory/probe/fbk__fakebox__sess-aaa" >/dev/null 2>&1 && ls "$HOME/.config/factory/probe/fbk__fakebox__sess-bbb" >/dev/null 2>&1; b=$?
python3 - "$H" <<'PY'
import os,sys
sys.path.insert(0,sys.argv[1]+"/scripts")
src=open(os.path.join(sys.path[0],"places.py"),encoding="utf-8").read()
sys.exit(0 if "os.replace(tmp, path)" in src and ".tmp-" in src else 1)
PY
c=$?
[ "$a" = 0 ] && [ "$b" = 0 ] && [ "$c" = 0 ]; ok "场所插件带 connect：探测走它备的通道和 ssh 选项，NUL、\\r 洗掉；插件类型的缓存键带类型和连接方式，缓存先写临时文件再换名" $?

# 9a1c. 插件带 status：fac health 那条路原样列出它打的几行；插件 meta 声明的 policy 键列进还没记录的授权，--grant 写得进去，值不对不写
#      （负向核对：仓库不认插件声明的键，列不出来、也写不进去，后半红）
printf '#!/usr/bin/env bash\necho "位 $1 空闲"\n' > "$XF/fakebox/status"; chmod +x "$XF/fakebox/status"
PL --status > "$T/st" 2>&1; [ "$(cat "$T/st")" = '位 sess-bbb 空闲' ]; a=$?
PL > "$T/o" 2>&1; grep -q '^  fake-as-machine=no' "$T/o" && PL --grant fake-as-machine=yes >/dev/null 2>&1 && grep -qx 'fake-as-machine=yes' "$HOME/.config/factory/policy"; b=$?
PL --grant fake-as-machine=maybe >/dev/null 2>&1; c=$?
[ "$a" = 0 ] && [ "$b" = 0 ] && [ "$c" -ne 0 ]; ok "场所插件的 status 原样列出；它声明的 policy 键能问、能 --grant，值不对不写" $?

# 9a2. 插件探不到也进冷却：第二次不再调 connect（负向核对：探不到不写缓存，每次都重连，红）
mkprobe 'fbx fakebox bad-sess'; printf '#!/usr/bin/env bash\necho "连不上" >&2; exit 9\n' > "$XF/fakebox/connect"
PL --now > "$T/o" 2>&1; grep '^fbx' "$T/o" | grep -q '连不上'; a=$?
printf '#!/usr/bin/env bash\necho "$1" >> "$CONNECT_LOG"; printf -- "-o ControlPath=${CONNECT_SOCK}/fake-$1 -o ControlMaster=no\\nfakehost\\n"\n' > "$XF/fakebox/connect"
: > "$CONNECT_LOG"; PL --now > "$T/o2" 2>&1; PL --now > "$T/o3" 2>&1; grep '^fbx' "$T/o3" | grep -q 冷却 && [ "$(wc -l < "$CONNECT_LOG" | tr -d ' ')" = 0 ]; b=$?
[ "$a" = 0 ] && [ "$b" = 0 ]; ok "场所插件探不到也进冷却：第二次不再调 connect" $?
rm -rf "$HOME/.config/factory/probe"

# 9b. 本机有 claude 不报要核对，非本机才报（替身 claude 在 PATH 上，本机 cli 探测拿得到）
mkprobe 'pc1 host fh'
PCLAUDE=yes PL --now > "$T/o" 2>&1
grep '^本机' "$T/o" | grep -q 要核对 && a=1 || a=0; grep '^pc1' "$T/o" | grep -q 要核对 && b=0 || b=1
[ "$a" = 0 ] && [ "$b" = 0 ]; ok "本机有 claude 不报，非本机才报要核对" $?

# 9c. 表格按显示宽度对齐：列不粘、同列起点相同、长名截断（负向核对：少补两格或去掉截断就红）
printf 'verylongname-fh-fh host fh\n' > "$HOME/.config/factory/places"; rm -rf "$HOME/.config/factory/probe"
PCLAUDE=yes PL --now > "$T/o" 2>&1
! grep -qE '[a-zA-Z]要核对' "$T/o" && grep -q '…' "$T/o" && python3 -c '
import sys
lines = open(sys.argv[1], encoding="utf-8").read().splitlines()
rows = [l for l in lines if l.startswith(("\u672c\u673a", "verylongname", "\u540d\u5b57"))]
pos = []
def dw(text):
    import unicodedata
    return sum(2 if unicodedata.east_asian_width(c) in ("W", "F") else 1 for c in text)
for line in rows:
    hits = [line.find(" " + t + "  ") + 1 for t in ("local", "host")]
    hits = [x for x in hits if x > 0]
    pos.extend(dw(line[:x]) for x in hits[:1])
sys.exit(0 if len(rows) >= 2 and len(set(pos)) == 1 else 1)' "$T/o"; ok "表格列不粘、同列起点相同、长名截断加省略号" $?

# 9d. 授权只问装了的工人；工人表写出在哪几处（负向核对：不筛就列出 codex/pi，红）
printf 'pw1 host fh\n' > "$HOME/.config/factory/places"; rm -rf "$HOME/.config/factory/probe"; rm -f "$HOME/.config/factory/migrate" "$HOME/.config/factory/policy"
PCLI_DEVIN=yes PL > "$T/o" 2>&1
grep -q '^  devin \*' "$T/o" && ! grep -q '^  codex \*' "$T/o" && { command -v pi > /dev/null || ! grep -q '^  pi \*' "$T/o"; }; a=$?   # 跑自检的机器真装了 pi 就会列出来
PL --now > "$T/o2" 2>&1; grep '^devin' "$T/o2" | grep -q 'pw1'; b=$?
[ "$a" = 0 ] && [ "$b" = 0 ]; ok "授权只问装了的工人；工人表写出在哪几处" $?

# 9f. 装了且授权就有工人标签；授权按名字 > 类型 > *，且“不许”优先（负向核对： cli=yes/ok 不统一或 * 盖过具体的不许都红）
printf 'pa1 host fh\n' > "$HOME/.config/factory/places"; rm -rf "$HOME/.config/factory/probe"
hit() { grep '^pa1' "$T/o" | grep -q '工人:devin'; }
printf 'devin * 先问\ndevin host 自动\n' > "$HOME/.config/factory/migrate"
PCLI_DEVIN=yes PL --now > "$T/o" 2>&1; hit; a=$?
printf 'devin * 自动\ndevin host 不许\n' > "$HOME/.config/factory/migrate"
PL --now > "$T/o" 2>&1; hit && b=1 || b=0
printf 'devin * 先问\ndevin host 先问\ndevin pa1 自动\n' > "$HOME/.config/factory/migrate"
PL --now > "$T/o" 2>&1; hit; c=$?
printf 'devin * 不许\ndevin pa1 自动\n' > "$HOME/.config/factory/migrate"
PL --now > "$T/o" 2>&1; hit && d=1 || d=0
[ "$a" = 0 ] && [ "$b" = 0 ] && [ "$c" = 0 ] && [ "$d" = 0 ]; ok "装了且授权就有工人标签；名字 > 类型 > *，不许优先" $?

# 9e. 缺工具人话：不写键值写法（负向核对：回到键=值写法就红）
printf 'pw1 host fh\n' > "$HOME/.config/factory/places"; rm -rf "$HOME/.config/factory/probe"
PNODE=no PNET=no PL --now > "$T/o" 2>&1
grep '^pw1' "$T/o" | grep -q 'Node 不能跑' && grep '^pw1' "$T/o" | grep -q '能放仓库' && ! grep '^pw1' "$T/o" | grep -qE '(node|net|os|type|cli\.[a-z]+)='; ok "缺工具写人话，不写键=值；仓库标签叫能放仓库" $?

# 9h. batch、ci 不是机器，不报“Node 不能跑/没探到”（负向核对：照机器推工具标签就红）
printf 'pb batch colab\npci ci x\n' > "$HOME/.config/factory/places"; rm -rf "$HOME/.config/factory/probe"
PL --now > "$T/o" 2>&1
grep '^pb' "$T/o" | grep -q '只收一次性命令' && ! grep '^pb' "$T/o" | grep -qE 'Node 不能跑|没探到' && ! grep '^pci' "$T/o" | grep -qE 'Node 不能跑|没探到' && ! grep -E '^pb|^pci' "$T/o" | grep -qE '[0-9]{2}:[0-9]{2}/[0-9]{2}:[0-9]{2}'; ok "batch、ci 行不报机器工具的差因，也不装成探测过" $?

# 9i. 园丁本机豁免：项目 .factory/config 写 FAC_PLACE_DENY=本机/local 时，类型：园丁 且显式 场所：local/本机 的任务允许在本机执行并带豁免说明；
#     普通作者/审查/验收任务、没写 类型：园丁 的任务，以及写 FAC_PLACE_DENY=* 的照旧被项目排除拦住（负向核对：把 garden_local_task 恒返回 False，前半红；放宽到所有任务，后半红）
gy="$(python3 - "$H" <<'PYG'
import os,sys,tempfile
sys.path.insert(0,sys.argv[1]+"/scripts")
import pump,placing,places as places_mod
orig_read=places_mod.read_places; orig_probe=places_mod.probe_all; orig_box=placing.box_rows; orig_leases=placing.read_leases
places_mod.read_places=lambda: [{"name":"本机","type":"local","conn":"","opts":[]}]
def fake_probe(rows,fresh=False,root=""):
    return {(r["name"],r["type"]):{"state":"ok","facts":{"cpu":4,"memtot":8,"memfree":8,"loadfree":4,"diskfree":40,"inodefree":80,"net":"ok","yieldfree":"ok","steal":0,"tools":["enga"]}} for r in rows}
places_mod.probe_all=fake_probe
placing.box_rows=lambda rows,eng: {}
placing.read_leases=lambda: []
os.environ.pop("FAC_PLACE_DENY",None)
root=tempfile.mkdtemp()
os.makedirs(os.path.join(root,".factory"))
def run(deny,text,role="调研"):
    open(os.path.join(root,".factory","config"),"w",encoding="utf-8").write("FAC_PLACE_DENY=%s\n"%deny)
    bp=os.path.join(root,"brief.md"); open(bp,"w",encoding="utf-8").write(text)
    r=placing.place(root,"g","enga",role,bp,register=False,only="local",engine_present=True)
    ev=(r.get("evaluations") or [{}])[0]
    sel=r.get("selected")
    return sel, (ev.get("reasons") or []), (ev.get("garden_exempt") or False)
sel1,rs1,ex1=run("本机","角色：调研\n类型：园丁\n场所：local\n# x\n")
say1=placing.say_line(sel1) if sel1 else ""
sel2,rs2,ex2=run("local","角色：调研\n类型：园丁\n场所：本机\n# x\n")
say2=placing.say_line(sel2) if sel2 else ""
sel3,rs3,_=run("本机","角色：作者\n类型：主活\n场所：local\n# x\n","作者")
sel4,rs4,_=run("本机","角色：调研\n场所：local\n# x\n")
sel5,rs5,_=run("*","角色：调研\n类型：园丁\n场所：local\n# x\n")
sel6,rs6,_=run("本机","角色：调研\n类型：园丁\n# x\n")
ok=(sel1 and sel1.get("type")=="local" and ex1 and "园丁任务读本机台账，豁免项目本机排除" in say1
    and sel2 and sel2.get("type")=="local" and "园丁任务读本机台账，豁免项目本机排除" in say2
    and sel3 is None and any("项目排除了这个场所" in x for x in rs3)
    and sel4 is None and any("项目排除了这个场所" in x for x in rs4)
    and sel5 is None and any("项目排除了这个场所" in x for x in rs5)
    and sel6 is None and any("项目排除了这个场所" in x for x in rs6))
print("garden-ok" if ok else "garden-bad sel1=%s say1=%r rs3=%s rs4=%s rs5=%s rs6=%s"%(bool(sel1),say1,rs3,rs4,rs5,rs6))
PYG
)"; has "$gy" 'garden-ok'; ok "园丁本机豁免：FAC_PLACE_DENY=本机/local 下 类型：园丁+场所：local/本机 放行本机并注明「园丁任务读本机台账，豁免项目本机排除」；普通作者/无类型/其它角色及 FAC_PLACE_DENY=* 照旧被拦 $gy" $?

# 10. D8 新打工机初始化体检 init：本机只读体检（六项状态 + JSON + 不建目录）与 --apply 建 ~/fac/{work,out,kit}
IB="$T/initbin"; mkdir -p "$IB"
for c in git python3 rsync bash timeout; do command -v "$c" >/dev/null 2>&1 || { printf '#!/bin/sh\nexit 0\n' > "$IB/$c"; chmod +x "$IB/$c"; }; done
for w in devin zcode; do printf '#!/bin/sh\nexit 0\n' > "$IB/$w"; chmod +x "$IB/$w"; done
PIB() { PATH="$PB:$IB:$PATH" python3 "$H/scripts/places.py" "$@"; }
rm -rf "$HOME/fac"
PIB init local --json > "$T/init-local.json" 2> "$T/init-local.err"; il_rc=$?
[ ! -e "$HOME/fac" ]; il_nocreate=$?
python3 - "$T/init-local.json" <<'PY'
import json,sys
d=json.load(open(sys.argv[1],encoding="utf-8"))
assert d["name"]=="local" and d["type"]=="local", d
assert [c["key"] for c in d["checks"]]==["ssh","tools","space","workdir","clis","suggestions"], d["checks"]
ck={c["key"]:c for c in d["checks"]}
assert ck["ssh"]["ok"] is True and ck["ssh"]["status"]=="skip", ck["ssh"]
assert ck["tools"]["ok"] is True and ck["tools"]["missing"]==[], ck["tools"]
assert ck["space"]["ok"] is True and ck["space"]["low"]==[], ck["space"]
assert ck["workdir"]["ok"] is False and ck["workdir"]["exists"] is False and ck["workdir"]["dirs"]=={"work":False,"out":False,"kit":False}, ck["workdir"]
assert ck["clis"]["ok"] is True and "devin" in ck["clis"]["installed"] and "zcode" in ck["clis"]["installed"], ck["clis"]
assert d["ready"] is False, d["ready"]
sug="\n".join(d["suggestions"])
assert "mkdir -p ~/fac/work ~/fac/out ~/fac/kit" in sug and "--apply" in sug, d["suggestions"]
PY
il_v=$?
PIB init local > "$T/init-local.txt" 2>&1; il_txt_rc=$?
python3 - "$T/init-local.txt" <<'PY'
import sys
t=open(sys.argv[1],encoding="utf-8").read()
for x in ("1. SSH 连通性", "2. 基础工具", "3. 磁盘与 inode", "4. ~/fac 工作根目录可写性", "5. 已安装编程工人 CLI", "6. 缺失项补齐建议", "未就绪"):
    assert x in t, (x, t)
PY
il_tv=$?
PIB init local --json --apply > "$T/init-local-apply.json" 2> "$T/init-local-apply.err"; ila_rc=$?
python3 - "$T/init-local-apply.json" "$HOME" <<'PY'
import json,os,sys
d=json.load(open(sys.argv[1],encoding="utf-8"))
home=sys.argv[2]
assert d["applied"] is True and d["workdir"]["ok"] is True and d["ready"] is True, d
assert all(os.path.isdir(os.path.join(home,"fac",x)) for x in ("work","out","kit")), home
assert not d["suggestions"], d["suggestions"]
PY
ila_v=$?
PIB init local --json > "$T/init-local-direct.json" 2>&1; ilf_rc=$?
python3 - "$T/init-local-direct.json" <<'PY'
import json,sys
d=json.load(open(sys.argv[1],encoding="utf-8"))
assert d["name"]=="local" and d["workdir"]["ok"] is True, d
PY
ilf_v=$?
python3 "$H/scripts/places.py" init --help > "$T/init-help.txt" 2>&1; ilh_rc=$?
grep -q -- '--json' "$T/init-help.txt" && grep -q -- '--apply' "$T/init-help.txt"; ilh_v=$?
[ "$il_rc$il_nocreate$il_v$il_txt_rc$il_tv$ila_rc$ila_v$ilf_rc$ilf_v$ilh_rc$ilh_v" = 00000000000 ]; rc37=$?
ok "场所初始化体检·本机：init local 默认纯只读（不建 ~/fac）输出六项状态，JSON 结构齐全、缺 ~/fac 时 workdir=false/ready=false 并给出 mkdir + --apply 建议；--apply 才建 ~/fac/{work,out,kit} 后 ready=true 建议清空；直接 python3 scripts/places.py init 也通，init --help 退 0" $rc37

# 10b. 假远程 init：连通/缺基础工具/CLI/建议；连不上不崩；--apply 只在远端建目录并复查就绪
mkprobe 'ir1 host fakeh1'
PCLI_DEVIN=yes PL init ir1 --json > "$T/init-rem.json" 2> "$T/init-rem.err"; ir_rc=$?
python3 - "$T/init-rem.json" <<'PY'
import json,sys
d=json.load(open(sys.argv[1],encoding="utf-8"))
ck={c["key"]:c for c in d["checks"]}
assert d["type"]=="host" and ck["ssh"]["ok"] is True and ck["ssh"]["status"]=="ok", d
assert ck["tools"]["ok"] is False and set(ck["tools"]["missing"])=={"git","rsync","bash","timeout"}, ck["tools"]
assert "python3" in ck["tools"]["found"] and "python3" not in ck["tools"]["missing"], ck["tools"]
assert ck["space"]["ok"] is True, ck["space"]
assert ck["workdir"]["ok"] is False, ck["workdir"]
assert ck["clis"]["ok"] is True and "devin" in ck["clis"]["installed"], ck["clis"]
sug="\n".join(d["suggestions"])
for x in ("git", "rsync", "bash", "timeout", "apt-get", "不会自动装系统包", "ssh fakeh1", "mkdir -p ~/fac/work ~/fac/out ~/fac/kit", "--apply"):
    assert x in sug, (x, sug)
assert d["ready"] is False, d["ready"]
PY
ir_v=$?
FAKE_MODE=fail PL init ir1 --json > "$T/init-fail.json" 2> "$T/init-fail.err"; irf_rc=$?
python3 - "$T/init-fail.json" <<'PY'
import json,sys
d=json.load(open(sys.argv[1],encoding="utf-8"))
ck={c["key"]:c for c in d["checks"]}
assert ck["ssh"]["ok"] is False and ck["ssh"]["status"]=="fail", ck["ssh"]
assert d["ready"] is False and d["suggestions"] and "SSH" in d["suggestions"][0], d
sug="\n".join(d["suggestions"])
assert "python3 scripts/places.py init ir1" in sug and "fac places init" not in sug, d["suggestions"]
PY
irf_v=$?
! grep -q 'Traceback' "$T/init-fail.err" "$T/init-fail.json"; irf_nt=$?
mkprobe 'ir2 host fakeh2'
IRH="$T/irhome"; mkdir -p "$IRH/.local/bin"
for c in git rsync bash devin timeout; do printf '#!/bin/sh\nexit 0\n' > "$IRH/.local/bin/$c"; chmod +x "$IRH/.local/bin/$c"; done
DRIVER_REMOTE_HOME="$IRH" PL init ir2 --json > "$T/init-rem2a.json" 2> "$T/init-rem2a.err"; ir2a_rc=$?
[ ! -e "$IRH/fac" ]; ir2a_nocreate=$?
python3 - "$T/init-rem2a.json" <<'PY'
import json,sys
d=json.load(open(sys.argv[1],encoding="utf-8"))
ck={c["key"]:c for c in d["checks"]}
assert ck["ssh"]["ok"] is True and ck["tools"]["ok"] is True and ck["tools"]["missing"]==[], (ck["ssh"],ck["tools"])
assert ck["workdir"]["ok"] is False and ck["clis"]["ok"] is True and "devin" in ck["clis"]["installed"], (ck["workdir"],ck["clis"])
assert d["ready"] is False and d["applied"] is False, d
PY
ir2a_v=$?
DRIVER_REMOTE_HOME="$IRH" PL init ir2 --json --apply > "$T/init-rem2b.json" 2> "$T/init-rem2b.err"; ir2b_rc=$?
python3 - "$T/init-rem2b.json" "$IRH" <<'PY'
import json,os,sys
d=json.load(open(sys.argv[1],encoding="utf-8"))
ck={c["key"]:c for c in d["checks"]}
rh=sys.argv[2]
assert d["applied"] is True and ck["workdir"]["ok"] is True and d["ready"] is True, d
assert all(os.path.isdir(os.path.join(rh,"fac",x)) for x in ("work","out","kit")), rh
assert not d["suggestions"], d["suggestions"]
PY
ir2b_v=$?
[ "$ir_rc$ir_v$irf_rc$irf_v$irf_nt$ir2a_rc$ir2a_nocreate$ir2a_v$ir2b_rc$ir2b_v" = 0000000000 ]; rc38=$?
ok "场所初始化体检·假远程：复用 ssh 探测同一趟拿到 SSH/基础工具/磁盘 inode/~/fac/CLI，缺 git/rsync/bash/timeout 时逐项列出并给安装建议（不改系统包）；连不上给 SSH 建议不崩；DRIVER_REMOTE_HOME 只读体检不建目录，--apply 才在远端建 ~/fac/{work,out,kit} 并复查 ready=true" $rc38

# 10c. 新增配置键：Wave-2 五个项目键归 PROJECT_KEYS、FAC_LEAD_NOTIFY_CMD 归 MACHINE_KEYS；项目 .factory/config 写项目键不报错，机器键被认出按错层提示
python3 - "$H" "$T" <<'PY'
import os,sys,tempfile
sys.path.insert(0,sys.argv[1]+"/scripts")
import places, placing
proj=("FAC_SESSION_REUSE","FAC_INCR_CI_MAX","FAC_INCR_TIMEOUT_S","FAC_BATCH_REMIND_S","FAC_LEAD_STALE_S")
for k in proj:
    assert places.key_class(k)=="project" and places.project_key(k), (k, places.key_class(k))
for k in ("FAC_LEAD_NOTIFY_CMD","FAC_LEAD_NOTIFY_COOLDOWN_S","FAC_LEAD_NOTIFY_TIMEOUT_S"):
    assert places.key_class(k)=="machine" and places.project_key(k) is False, (k, places.key_class(k))
root=tempfile.mkdtemp(dir=sys.argv[2])
os.makedirs(os.path.join(root,".factory"),exist_ok=True)
open(os.path.join(root,".factory","config"),"w",encoding="utf-8").write(
    "FAC_SESSION_REUSE=on\nFAC_INCR_CI_MAX=4\nFAC_INCR_TIMEOUT_S=120\nFAC_BATCH_REMIND_S=60\nFAC_LEAD_STALE_S=900\n")
got=placing.read_project_config(root)
for k in proj:
    assert k in got, (k, got)
PY
k_v=$?
KR="$T/keyrepo"; rm -rf "$KR"; mkdir -p "$KR/.factory"; git init -q "$KR"
printf 'FAC_SESSION_REUSE=on\nFAC_INCR_CI_MAX=4\nFAC_INCR_TIMEOUT_S=120\nFAC_BATCH_REMIND_S=60\nFAC_LEAD_STALE_S=900\n' > "$KR/.factory/config"
(cd "$KR" && PATH="$PB:$PATH" bash "$F" gates > "$T/key-gates.out" 2>&1); kg_rc=$?
! grep -q '机器级的键' "$T/key-gates.out" && ! grep -q '项目 .factory/config' "$T/key-gates.out"; kg_v=$?
printf 'FAC_LEAD_NOTIFY_CMD=notify.sh\nFAC_LEAD_NOTIFY_COOLDOWN_S=60\nFAC_LEAD_NOTIFY_TIMEOUT_S=5\n' >> "$KR/.factory/config"
(cd "$KR" && PATH="$PB:$PATH" bash "$F" gates > "$T/key-gates2.out" 2>&1); kg2_rc=$?
grep -q 'FAC_LEAD_NOTIFY_CMD' "$T/key-gates2.out" && grep -q 'FAC_LEAD_NOTIFY_COOLDOWN_S' "$T/key-gates2.out" && grep -q 'FAC_LEAD_NOTIFY_TIMEOUT_S' "$T/key-gates2.out" && grep -q '机器级的键' "$T/key-gates2.out"; kg2_v=$?
[ "$k_v$kg_v$kg2_v" = 000 ]; rc39=$?
ok "新增配置键·FAC_SESSION_REUSE/FAC_INCR_CI_MAX/FAC_INCR_TIMEOUT_S/FAC_BATCH_REMIND_S/FAC_LEAD_STALE_S 归 PROJECT_KEYS 且从项目 .factory/config 读出，fac gates 不报错层；FAC_LEAD_NOTIFY_CMD/FAC_LEAD_NOTIFY_COOLDOWN_S/FAC_LEAD_NOTIFY_TIMEOUT_S 归 MACHINE_KEYS，项目配置写了被认出按机器级提示" $rc39

# 10d. 独立入口自读配置：places.py init 读机器 config（FAC_HOME/config 优先）里的 FAC_DISK_MIN 生效；
#      项目 .factory/config 写机器级键 FAC_DISK_MIN 不算、不越权覆盖机器配置；命令行环境变量优先
mkdir -p "$HOME/.config/factory"; CFGF="$HOME/.config/factory/config"; rm -f "$CFGF"
PL init local --json > "$T/cfg-base.json" 2> "$T/cfg-base.err"; cfg_base_rc=$?
printf 'FAC_DISK_MIN=999999\n' > "$CFGF"
PL init local --json > "$T/cfg-mach.json" 2> "$T/cfg-mach.err"; cfg_mach_rc=$?
FH="$T/fachome"; mkdir -p "$FH"; printf 'FAC_DISK_MIN=777777\n' > "$FH/config"
FAC_HOME="$FH" PL init local --json > "$T/cfg-fac.json" 2> "$T/cfg-fac.err"; cfg_fac_rc=$?
CR="$T/cfgproj"; rm -rf "$CR"; mkdir -p "$CR/.factory"; git init -q "$CR"; printf 'FAC_DISK_MIN=1\n' > "$CR/.factory/config"
(cd "$CR" && PL init local --json > "$T/cfg-proj.json" 2> "$T/cfg-proj.err"); cfg_proj_rc=$?
FAC_DISK_MIN=5 PL init local --json > "$T/cfg-cli.json" 2> "$T/cfg-cli.err"; cfg_cli_rc=$?
rm -f "$CFGF"
python3 - "$T" <<'PY_CFG'
import json,os,sys
T=sys.argv[1]
def load(n): return json.load(open(os.path.join(T,n),encoding="utf-8"))
def sp(n): return {c["key"]:c for c in load(n)["checks"]}["space"]
base=sp("cfg-base.json"); mach=sp("cfg-mach.json"); fac=sp("cfg-fac.json"); proj=sp("cfg-proj.json"); cli=sp("cfg-cli.json")
assert base["ok"] is True, base
assert mach["ok"] is False and "999999" in mach["detail"] and any("磁盘" in x for x in load("cfg-mach.json")["suggestions"]), (mach, load("cfg-mach.json")["suggestions"])
assert fac["ok"] is False and "777777" in fac["detail"], fac
assert proj["ok"] is False and "999999" in proj["detail"], proj
assert cli["ok"] is True, cli
PY_CFG
cfg_v=$?
[ "$cfg_base_rc$cfg_mach_rc$cfg_fac_rc$cfg_proj_rc$cfg_cli_rc$cfg_v" = 000000 ]; cfg_rc=$?
ok "独立入口自读配置·places.py init 读机器 config（FAC_HOME/config 优先）的 FAC_DISK_MIN 生效；项目 .factory/config 写机器级 FAC_DISK_MIN 不算、不越权覆盖机器配置；命令行环境变量优先" $cfg_rc

# 10d2. 机器 config 写了 FAC_HOME=<目录> 后，places.py init 读的是该目录下的 places 登记（不是导入时冻结的旧 CFG）
#       （负向核对：不刷新 CFG，cfgonly 找不到退 2、旧 places 里的 oldonly 反而认）
FH2="$T/fachome2"; rm -rf "$FH2"; mkdir -p "$FH2"
printf 'cfgonly host fakeh1\n' > "$FH2/places"
printf 'oldonly host fakeh1\n' > "$HOME/.config/factory/places"
rm -f "$CFGF"; printf 'FAC_HOME=%s\n' "$FH2" > "$CFGF"
PL init cfgonly --json > "$T/cfg-home-init.json" 2> "$T/cfg-home-init.err"; ch_rc=$?
python3 - "$T/cfg-home-init.json" <<'PY_CH'
import json,sys
d=json.load(open(sys.argv[1],encoding="utf-8"))
ck={c["key"]:c for c in d["checks"]}
assert d["name"]=="cfgonly" and d["type"]=="host", d
assert ck["ssh"]["ok"] is True, ck["ssh"]
PY_CH
ch_v=$?
PL init oldonly --json > "$T/cfg-home-old.json" 2> "$T/cfg-home-old.err"; ch_old_rc=$?
grep -q '没有登记这个打工机' "$T/cfg-home-old.err"; ch_old_v=$?
rm -f "$CFGF" "$HOME/.config/factory/places"
[ "$ch_rc$ch_v$ch_old_rc$ch_old_v" = 0020 ]; ch_rc=$?
ok "独立入口自读配置·机器 config 写 FAC_HOME=<目录> 后 places.py init 真实读取该目录的 places 登记（cfgonly 认得），不再读旧 CFG 的 places（oldonly 报没有登记）" $ch_rc

# 10e. 插件 driver 场所（无 connect SSH 通道）的 init：明确说不支持 SSH 初始化体检/建目录，不再把脚本丢给 driver probe 后误报缺工具/~/fac 不可写，
#      也不出 ssh/apt-get 建议；--apply 明确不支持并非 0 退出，绝不自相矛盾退 0（负向：driver 一次都不该被调用）
XFD="$HOME/.config/factory/ext/places/drvp"; rm -rf "$XFD"; mkdir -p "$XFD"
printf 'driver=yes\n' > "$XFD/meta"
cat > "$XFD/driver" <<'E'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$DRV_LOG"
case "${1:-}" in probe) echo "FACPROBE1 type=drvp os=linux cpu=4 memtot=16 memfree=16 loadfree=4 steal=0 yieldfree=ok net=ok cli.devin=yes";; esac
exit 0
E
chmod +x "$XFD/driver"
mkprobe 'drv1 drvp sess-x'
DRV_LOG="$T/drvlog"; : > "$DRV_LOG"; export DRV_LOG
PL init drv1 --json > "$T/init-drv.json" 2> "$T/init-drv.err"; idr_rc=$?
python3 - "$T/init-drv.json" <<'PY_DRV'
import json,sys
d=json.load(open(sys.argv[1],encoding="utf-8"))
assert d.get("supported") is False and d.get("ready") is False, d
assert d.get("checks")==[] and d.get("suggestions")==[] and d.get("applied") is False, d
assert "不支持 SSH 初始化体检/建目录" in d.get("reason",""), d
PY_DRV
idr_v=$?
[ ! -s "$DRV_LOG" ]; idr_nocall=$?
PL init drv1 > "$T/init-drv.txt" 2> "$T/init-drv.err2"; idr_t_rc=$?
grep -q '不支持' "$T/init-drv.txt" && ! grep -qE '缺：|apt-get|mkdir -p ~/fac|ssh sess-x' "$T/init-drv.txt"; idr_t_v=$?
PL init drv1 --json --apply > "$T/init-drv-apply.json" 2> "$T/init-drv-apply.err"; idr_a_rc=$?
python3 - "$T/init-drv-apply.json" <<'PY_DRV'
import json,sys
d=json.load(open(sys.argv[1],encoding="utf-8"))
assert d.get("supported") is False and d.get("applied") is False, d
assert "不支持 --apply" in d.get("apply_note","") and "未建" in d.get("apply_note",""), d
assert d.get("suggestions")==[], d
PY_DRV
idr_a_v=$?
[ ! -s "$DRV_LOG" ]; idr_nocall2=$?
rm -rf "$XFD"
[ "$idr_rc$idr_v$idr_nocall$idr_t_rc$idr_t_v$idr_a_rc$idr_a_v$idr_nocall2" = "20020200" ]; rc40=$?
ok "场所初始化体检·插件 driver 场所：init 明确说明该插件场所不支持 SSH 初始化体检/建目录，不调用 driver probe、不误报缺基础工具/~/fac 不可写、不出 ssh/apt-get 建议；--apply 同样明确不支持并退 2（不创建目录、不自相矛盾退 0）" $rc40

# 10f. init 入口边界：batch/ci 行保留识别走专门提示；无插件未知类型直接拒「没有 <类型> 插件」不落普通 SSH；
#      --apply 建 ~/fac 失败（~/fac 是普通文件）明确报错并非 0 退出（HOME 用 mktemp 临时目录，不碰真实家目录）
printf 'pb batch colab\npci ci x\n' > "$HOME/.config/factory/places"; rm -rf "$HOME/.config/factory/probe"
PL init pb > "$T/init-pb.out" 2> "$T/init-pb.err"; ipb_rc=$?
PL init pci > "$T/init-pci.out" 2> "$T/init-pci.err"; ipci_rc=$?
grep -q '是 batch' "$T/init-pb.err" && ! grep -q '没有登记这个打工机' "$T/init-pb.err"; ipb_v=$?
grep -q '是 ci' "$T/init-pci.err" && ! grep -q '没有登记这个打工机' "$T/init-pci.err"; ipci_v=$?
printf 'unk1 nosuchtype sess-u\n' > "$HOME/.config/factory/places"; : > "$SSH_LOG"
PL init unk1 --json > "$T/init-unk.out" 2> "$T/init-unk.err"; iunk_rc=$?
grep -q '没有 nosuchtype 插件' "$T/init-unk.err" && [ ! -s "$SSH_LOG" ]; iunk_v=$?
FTH="$T/failhome"; rm -rf "$FTH"; mkdir -p "$FTH"; printf 'not a dir\n' > "$FTH/fac"
HOME="$FTH" XDG_CONFIG_HOME="$FTH/.config" PL init local --json --apply > "$T/init-applyfail.json" 2> "$T/init-applyfail.err"; iaf_rc=$?
python3 - "$T/init-applyfail.json" "$FTH" <<'PY_AF'
import json,os,sys
d=json.load(open(sys.argv[1],encoding="utf-8"))
home=sys.argv[2]
assert d.get("applied") is False, d
note=d.get("apply_note","")
assert "创建 ~/fac 目录失败" in note and "FileExistsError" in note, note
assert os.path.isfile(os.path.join(home,"fac")) and not os.path.isdir(os.path.join(home,"fac")), home
PY_AF
iaf_v=$?
grep -q '初始化体检失败' "$T/init-applyfail.err" && grep -q '创建 ~/fac 目录失败' "$T/init-applyfail.err"; iaf_err=$?
mkprobe 'irf host fakehf'; FAKE_MODE=fail PL init irf --json --apply > "$T/init-remfail.json" 2> "$T/init-remfail.err"; irf_rc=$?
python3 - "$T/init-remfail.json" <<'PY_AF2'
import json,sys
d=json.load(open(sys.argv[1],encoding="utf-8"))
assert d.get("applied") is False and "SSH 连不上" in d.get("apply_note",""), d
PY_AF2
irf_v=$?
grep -q '初始化体检失败' "$T/init-remfail.err"; irf_err=$?
[ "$ipb_rc" = 2 ] && [ "$ipb_v" = 0 ] && [ "$ipci_rc" = 2 ] && [ "$ipci_v" = 0 ] \
  && [ "$iunk_rc" = 2 ] && [ "$iunk_v" = 0 ] && [ "$iaf_rc" = 1 ] && [ "$iaf_v" = 0 ] && [ "$iaf_err" = 0 ] \
  && [ "$irf_rc" = 1 ] && [ "$irf_v" = 0 ] && [ "$irf_err" = 0 ]; rc41=$?
ok "场所初始化体检·入口边界：batch/ci 走「是 batch/ci 不能初始化」专门提示；无插件未知类型直接拒并报「没有 <类型> 插件」且不发起 SSH；--apply 建 ~/fac 失败（普通文件占位）明确报错并退 1（不再退 0）；远程连不上时 --apply 也退 1" $rc41

# 10g. 场所停用（FAC_DISABLED_PLACES）与本机 CLI 策略（YCP_BLOCKED_HARNESSES / FAC_BLOCKED_CLIS，Issue #150）
#      停用：登记的远端场所、合成和显式登记的“本机”都认 local/本机 这两个词；FAC_DISABLED_PLACES 写名字或类型（host/shared 等整类）都停，eval_place 硬淘汰“已停用”并进 NEVER_WAITS 不傻等；
#            远端场所不被本机的停用牵连；机器 config 里写的和命令行给的一样管用。
#      策略：fakeblk 被执行就写标记文件，alias-runner 是指向它的软链——封的是 fakeblk，从软链名、绝对路径、env 包装、启动脚本头部、engines.d 的 ENGINE_CMD 都要认得出来；
#            local_facts 不查被封的 CLI 的 which、box_result 不在本机起 --probe（标记文件不出现），eval_place 对本机硬淘汰 policy_blocked，远端 host 照常放行。
CFGD="$HOME/.config/factory"; rm -f "$CFGD/config"; rm -rf "$CFGD/probe" "$CFGD/engines.d" "$CFGD/leases"
unset FAC_DISABLED_PLACES FAC_BLOCKED_CLIS YCP_BLOCKED_HARNESSES
printf 'dp1 host fakeh1\n' > "$CFGD/places"
python3 - "$H" <<'PY_DP'
import os,sys
H=sys.argv[1]
sys.path.insert(0,H+"/scripts")
import places, placing
CFGD=os.path.join(os.path.expanduser("~"),".config","factory")
CFGF=os.path.join(CFGD,"config"); PLF=os.path.join(CFGD,"places")
def rows(): return places.read_places()
def local(rs): return [r for r in rs if r.get("type")=="local"][0]
def ev(p): return placing.eval_place(p, {}, {"kind":"worker","engine":"enga"}, {}, [])
for k in ("FAC_DISABLED_PLACES","FAC_BLOCKED_CLIS","YCP_BLOCKED_HARNESSES"):
    os.environ.pop(k,None)
# 都没设：一处也不停，合成的“本机”照旧有、enabled 是 True
rs=rows(); assert [r for r in rs if r["name"]=="dp1"][0]["enabled"] is True, rs
rs=places.ensure_local_place(rs); lr=local(rs)
assert lr["name"]=="本机" and lr["enabled"] is True, rs
assert "已停用" not in ev(lr)["reasons"], ev(lr)["reasons"]
# 停用集合写 本机：合成的本机停用，直接硬淘汰，不傻等（原因全落在 NEVER_WAITS 里）
os.environ["FAC_DISABLED_PLACES"]="本机"
rs=places.ensure_local_place(rows()); lr=local(rs)
assert lr["enabled"] is False, rs
r=ev(lr)
assert r["ok"] is False and r["hard"] is False and r["reasons"]==["已停用"] and r["hard_reasons"]==["已停用"], r
assert all(x.startswith(placing.NEVER_WAITS) for x in r["reasons"]), (r["reasons"], placing.NEVER_WAITS)
assert [r for r in rs if r["name"]=="dp1"][0]["enabled"] is True, rs
# 写 local 一样管本机
os.environ["FAC_DISABLED_PLACES"]="local"
assert local(places.ensure_local_place(rows()))["enabled"] is False
# 点登记的远端场所：只停那一处，本机不动
os.environ["FAC_DISABLED_PLACES"]="dp1"
rs=places.ensure_local_place(rows())
d=[r for r in rs if r["name"]=="dp1"][0]
assert d["enabled"] is False and local(rs)["enabled"] is True, rs
assert ev(d)["reasons"]==["已停用"], ev(d)
# 机器 config 里写 FAC_DISABLED_PLACES：一样生效（环境变量清掉，只留配置）
os.environ.pop("FAC_DISABLED_PLACES",None)
with open(CFGF,"w",encoding="utf-8") as f: f.write("FAC_DISABLED_PLACES=dp1\n")
assert [r for r in rows() if r["name"]=="dp1"][0]["enabled"] is False, rows()
assert places.is_place_disabled("本机","local") is False
# 登记里显式写了 local 行：不另补合成的“本机”，停用照认（local 一词管到它）
with open(PLF,"w",encoding="utf-8") as f: f.write("dp1 host fakeh1\nmylocal local -\n")
with open(CFGF,"w",encoding="utf-8") as f: f.write("")
rs=places.ensure_local_place(rows())
assert [r["name"] for r in rs if r["type"]=="local"]==["mylocal"], rs
with open(CFGF,"w",encoding="utf-8") as f: f.write("FAC_DISABLED_PLACES=local\n")
rs=places.ensure_local_place(rows()); lr=local(rs)
assert lr["name"]=="mylocal" and lr["enabled"] is False, rs
assert ev(lr)["reasons"]==["已停用"], ev(lr)
# 写类型：host 停所有 host 型场所，shared 与 local 不误伤；写 shared 只停 shared；大小写不分
with open(PLF,"w",encoding="utf-8") as f: f.write("dp1 host fakeh1\nsh1 shared -\n")
with open(CFGF,"w",encoding="utf-8") as f: f.write("")
os.environ["FAC_DISABLED_PLACES"]="host"
rs=places.ensure_local_place(rows())
d=[r for r in rs if r["name"]=="dp1"][0]; s=[r for r in rs if r["name"]=="sh1"][0]; lr=local(rs)
assert d["enabled"] is False and s["enabled"] is True and lr["enabled"] is True, rs
assert ev(d)["ok"] is False and ev(d)["reasons"]==["已停用"], ev(d)
assert places.is_place_disabled("dp1","host") is True
assert places.is_place_disabled("x","local") is False
os.environ["FAC_DISABLED_PLACES"]="Shared"
rs=places.ensure_local_place(rows())
d=[r for r in rs if r["name"]=="dp1"][0]; s=[r for r in rs if r["name"]=="sh1"][0]; lr=local(rs)
assert s["enabled"] is False and d["enabled"] is True and lr["enabled"] is True, rs
assert ev(s)["reasons"]==["已停用"], ev(s)
# 机器 config 里写类型一样生效；写 本机 不影响 host/shared
os.environ.pop("FAC_DISABLED_PLACES",None)
with open(CFGF,"w",encoding="utf-8") as f: f.write("FAC_DISABLED_PLACES=host\n")
rs=places.ensure_local_place(rows())
assert [r for r in rs if r["name"]=="dp1"][0]["enabled"] is False, rs
assert [r for r in rs if r["name"]=="sh1"][0]["enabled"] is True, rs
assert local(rs)["enabled"] is True, rs
with open(CFGF,"w",encoding="utf-8") as f: f.write("FAC_DISABLED_PLACES=本机\n")
rs=places.ensure_local_place(rows())
assert [r for r in rs if r["name"]=="dp1"][0]["enabled"] is True, rs
assert [r for r in rs if r["name"]=="sh1"][0]["enabled"] is True, rs
assert local(rs)["enabled"] is False, rs
PY_DP
dp_v=$?
ok "场所停用·FAC_DISABLED_PLACES 正负向：没设时不添乱（合成的本机 enabled）；写名字或类型（host/shared 整类停用、大小写不分，别的类型与本机不误伤）都认，写 本机/local 时合成与显式登记的本机都 enabled=False，eval_place 硬淘汰“已停用”（ok=False、hard=False、原因只有这一条）并进 NEVER_WAITS 不傻等；点远端场所名只停那一处、本机不动；机器 config 里写的同样生效" $dp_v

BLK="$T/blk"; rm -rf "$BLK"; mkdir -p "$BLK/bin"; MARK="$BLK/ran"
cat > "$BLK/bin/fakeblk" <<E
#!/bin/sh
printf ran > "$MARK"
E
chmod +x "$BLK/bin/fakeblk"; ALIAS="$T/bin/alias-runner"; ln -sf "$BLK/bin/fakeblk" "$ALIAS"   # 放进 PATH：按名字查就是要 which 解得开软链
ENX="$HOME/.config/factory/engines"; mkdir -p "$ENX" "$HOME/.config/factory/engines.d"
cat > "$ENX/blkeng" <<E
#!/usr/bin/env bash
# 用的命令：fakeblk
[ "\${1:-}" = --probe ] || exit 3
"$ALIAS" --version >/dev/null 2>&1 || :
echo "FACBOX1 node=ok python3=ok"
E
chmod +x "$ENX/blkeng"
printf 'ENGINE_CMD=%s\n' "$ALIAS" > "$HOME/.config/factory/engines.d/cfgeng.env"
printf 'FAC_BLOCKED_CLIS=fakeblk\n' > "$HOME/.config/factory/config"
python3 - "$H" "$BLK" "$ALIAS" <<'PY_BLK'
import os,sys
H,BLK,ALIAS=sys.argv[1],sys.argv[2],sys.argv[3]
sys.path.insert(0,H+"/scripts")
import places, placing
MARK=os.path.join(BLK,"ran"); CFGF=os.path.join(os.path.expanduser("~"),".config","factory","config")
os.environ["YCP_BLOCKED_HARNESSES"]="FakeBlk, claude"
assert places.blocked_local_clis()=={"fakeblk","claude"}, places.blocked_local_clis()
# 软链改名、绝对路径、env 包装、env 带参数、前置赋值：都要落到软链解开的真文件名上
assert places.resolve_blocked_local_harness(harness="fakeblk")=="fakeblk"
assert places.resolve_blocked_local_harness(harness="alias-runner")=="fakeblk"
assert places.resolve_blocked_local_harness(command=ALIAS+" --version")=="fakeblk"
assert places.resolve_blocked_local_harness(command="env FOO=1 alias-runner --version")=="fakeblk"
assert places.resolve_blocked_local_harness(command="FOO=1 alias-runner")=="fakeblk"
assert places.resolve_blocked_local_harness(command="env -u HOME alias-runner")=="fakeblk"
# 按工人名：启动脚本头部“用的命令”、engines.d/<工人>.env 的 ENGINE_CMD
assert places.resolve_blocked_local_harness(engine="blkeng")=="fakeblk"
assert places.resolve_blocked_local_harness(engine="cfgeng")=="fakeblk"
# 负向：没封的名字、别的工人、别的命令
assert places.resolve_blocked_local_harness(harness="enga")==""
assert places.resolve_blocked_local_harness(command="env FOO=1 notblocked")==""
assert places.resolve_blocked_local_harness(engine="enga")==""
# FAC_BLOCKED_CLIS（环境变量）按名字本身也封得住；机器 config 里的 FAC_BLOCKED_CLIS 一样管用
os.environ.pop("YCP_BLOCKED_HARNESSES",None); os.environ["FAC_BLOCKED_CLIS"]="alias-runner"
assert places.resolve_blocked_local_harness(harness="alias-runner")=="alias-runner"
os.environ.pop("FAC_BLOCKED_CLIS",None)
with open(CFGF,"w",encoding="utf-8") as f: f.write("FAC_BLOCKED_CLIS=fakeblk\n")
assert places.blocked_local_clis()=={"fakeblk"}, places.blocked_local_clis()
assert places.resolve_blocked_local_harness(harness="alias-runner")=="fakeblk"
with open(CFGF,"w",encoding="utf-8") as f: f.write("")   # 配置清掉：下面只靠环境变量，负向对照才不会被配置文件继续封着
# local_facts：封了的 CLI 连 which 都不查（查了就当场报错），也不起进程
os.environ["YCP_BLOCKED_HARNESSES"]="fakeblk, pi, claude"
real_which=places.shutil.which
def guarded(name):
    if (name or "").lower() in ("fakeblk","pi","claude"):
        raise AssertionError("本机策略封了的 CLI 还去查 which："+str(name))
    return real_which(name)
places.shutil.which=guarded
try:
    facts=places.local_facts()
finally:
    places.shutil.which=real_which
assert facts["cli.pi"]=="no", facts["cli.pi"]
assert facts["claude"]=="no", facts["claude"]
assert not os.path.exists(MARK), "local_facts 执行了被封的 CLI"
# box_result：本机这处封了就不起 --probe（标记文件不出现）；不封时真起一次、标记文件出现——上面那条才不是假绿
os.environ["YCP_BLOCKED_HARNESSES"]="fakeblk"
pl={"name":"本机","type":"local","conn":"","opts":[],"enabled":True}
assert places.box_result(pl,"blkeng") is None, "封了还在本机起 --probe"
assert not os.path.exists(MARK), "封了的 CLI 在本机被执行了"
os.environ.pop("YCP_BLOCKED_HARNESSES",None)
r=places.box_result(pl,"blkeng")
assert r and r.get("state")=="ok", r
assert os.path.exists(MARK), "对照没跑起来（标记文件没出现），上面那条证明不了什么"
os.unlink(MARK)
# eval_place：本机这处硬淘汰 policy_blocked；同一个工人在远端 host 上照常放行
os.environ["YCP_BLOCKED_HARNESSES"]="fakeblk"
r=placing.eval_place(pl, {}, {"kind":"worker","engine":"blkeng"}, {}, [])
assert r["ok"] is False and r["reasons"]==["本机策略禁用该 CLI（policy_blocked）"], r
assert all(x.startswith(placing.NEVER_WAITS) for x in r["reasons"]), (r["reasons"], placing.NEVER_WAITS)
host={"name":"dpx-ph","type":"host","conn":"fakeh1","opts":[],"enabled":True}
probe={"state":"ok","facts":{"os":"linux","cpu":"4","memtot":"16","memfree":"8","loadfree":"4","steal":"0","yieldfree":"ok","net":"ok","diskfree":"40","inodefree":"80","cli.fakeblk":"yes"}}
ctx={"rules":[],"migrate":{},"policy":{},"denies":set(),"caps":{},"engine":"blkeng","engine_present":True,"now":0,"relay":False,"project":"x","batch_floor":"30"}
rf=placing.eval_place(host, probe, {"kind":"worker","cpu":0.5,"mem":1,"engine":"blkeng","tools":[],"mat":{}}, ctx, [])
assert "本机策略禁用该 CLI（policy_blocked）" not in (rf.get("reasons") or []), rf
assert "已停用" not in (rf.get("reasons") or []), rf
# 账上限不认哨兵 none（大小写都一样）：FAC_ENGINES 写 none、FAC_CAP_NONE=0 时不当它满员
os.environ["FAC_ENGINES"]="none"; os.environ["FAC_CAP_NONE"]="0"
assert "none" not in placing.cap_full_engines(), placing.cap_full_engines()
os.environ["FAC_ENGINES"]="None"
assert "none" not in [x.lower() for x in placing.cap_full_engines()], placing.cap_full_engines()
PY_BLK
blk_v=$?
ok "本机 CLI 策略·YCP_BLOCKED_HARNESSES/FAC_BLOCKED_CLIS 正负向：软链改名（alias-runner -> fakeblk）、绝对路径、env 包装/前置赋值、启动脚本头部的“用的命令”、engines.d 的 ENGINE_CMD 都认得出来，没封的名字与别的工人不误伤；local_facts 不查被封 CLI 的 which 也不起进程，box_result 在本机这处封着时返回 None、标记文件不出现（不封时真起一次、标记出现）；eval_place 对本机硬淘汰 policy_blocked 并进 NEVER_WAITS，远端 host 同一家工人照常放行；cap_full_engines 不把哨兵 none 当工人" $blk_v

# 10g-a. 变体工人（# 同一家：pi）自己没 .env：ENGINE_CMD 按 engine-lib.sh 顺序回退读本家 engines.d/pi.env
VAR="$ENX/pi-free"; cat > "$VAR" <<'E'
#!/usr/bin/env bash
# 用的命令：pi
# 同一家：pi
exit 0
E
chmod +x "$VAR"
printf 'ENGINE_CMD=fakeblk\n' > "$HOME/.config/factory/engines.d/pi.env"
python3 - "$H" <<'PY_VAR'
import os,sys
H=sys.argv[1]; sys.path.insert(0,H+"/scripts")
import places, placing
envd=os.path.join(os.path.expanduser("~"),".config","factory","engines.d")
os.environ["YCP_BLOCKED_HARNESSES"]="fakeblk"
os.environ.pop("ENGINE_CMD",None); os.environ.pop("ENGINE_CMD_PREFIX",None)
# 变体自己没 pi-free.env，回退读本家 pi.env 的 ENGINE_CMD=fakeblk
assert places.family("pi-free")=="pi", places.family("pi-free")
assert places.resolve_blocked_local_harness(engine="pi-free")=="fakeblk", places.resolve_blocked_local_harness(engine="pi-free")
pl={"name":"本机","type":"local","conn":"","opts":[],"enabled":True}
r=placing.eval_place(pl, {}, {"kind":"worker","engine":"pi-free"}, {}, [])
assert r["ok"] is False and r["reasons"]==["本机策略禁用该 CLI（policy_blocked）"], r
assert all(x.startswith(placing.NEVER_WAITS) for x in r["reasons"]), (r["reasons"], placing.NEVER_WAITS)
# 负向：本家 .env 写的不是封的 CLI 时不误伤
with open(os.path.join(envd,"pi.env"),"w",encoding="utf-8") as f: f.write("ENGINE_CMD=notblocked\n")
assert places.resolve_blocked_local_harness(engine="pi-free")=="", places.resolve_blocked_local_harness(engine="pi-free")
r=placing.eval_place(pl, {}, {"kind":"worker","engine":"pi-free"}, {}, [])
assert "本机策略禁用该 CLI（policy_blocked）" not in (r.get("reasons") or []), r
# 变体自己 .env 写了别的命令：盖过本家 .env（engine-lib.sh 顺序），不误伤
with open(os.path.join(envd,"pi.env"),"w",encoding="utf-8") as f: f.write("ENGINE_CMD=fakeblk\n")
with open(os.path.join(envd,"pi-free.env"),"w",encoding="utf-8") as f: f.write("ENGINE_CMD=notblocked\n")
assert places.resolve_blocked_local_harness(engine="pi-free")=="", places.resolve_blocked_local_harness(engine="pi-free")
os.unlink(os.path.join(envd,"pi-free.env"))
# 远端 SSH 场所照常放行：本机策略不牵连远程
host={"name":"dpx-ph","type":"host","conn":"fakeh1","opts":[],"enabled":True}
probe={"state":"ok","facts":{"os":"linux","cpu":"4","memtot":"16","memfree":"8","loadfree":"4","steal":"0","yieldfree":"ok","net":"ok","diskfree":"40","inodefree":"80","cli.pi":"yes"}}
ctx={"rules":[],"migrate":{"pi-free":"自动"},"policy":{},"denies":set(),"caps":{},"engine":"pi-free","engine_present":True,"now":0,"relay":False,"project":"x","batch_floor":"30"}
rf=placing.eval_place(host, probe, {"kind":"worker","cpu":0.5,"mem":1,"engine":"pi-free","tools":[],"mat":{}}, ctx, [])
assert "本机策略禁用该 CLI（policy_blocked）" not in (rf.get("reasons") or []), rf
assert "已停用" not in (rf.get("reasons") or []), rf
PY_VAR
var_v=$?
ok "本机 CLI 策略·变体本家 .env 回退：变体工人 pi-free（# 同一家：pi、自己没 .env）按 engine-lib.sh 顺序回退读 engines.d/pi.env 的 ENGINE_CMD=fakeblk，resolve_blocked_local_harness 与 eval_place 对本机硬淘汰 policy_blocked；本家 .env 没封、变体自己 .env 盖过本家时不误伤；远端 SSH 场所照常放行" $var_v
rm -f "$VAR" "$HOME/.config/factory/engines.d/pi.env" "$HOME/.config/factory/engines.d/pi-free.env"

# 10g-b. 环境变量 ENGINE_CMD / ENGINE_CMD_PREFIX 覆盖无 .env 的普通工人
PLAIN="$ENX/plaineng"; cat > "$PLAIN" <<'E'
#!/usr/bin/env bash
# 用的命令：pi
exit 0
E
chmod +x "$PLAIN"
python3 - "$H" <<'PY_ENV'
import os,sys
H=sys.argv[1]; sys.path.insert(0,H+"/scripts")
import places, placing
os.environ["YCP_BLOCKED_HARNESSES"]="fakeblk"
os.environ.pop("ENGINE_CMD",None); os.environ.pop("ENGINE_CMD_PREFIX",None)
pl={"name":"本机","type":"local","conn":"","opts":[],"enabled":True}
# 负向：没设环境变量、没 .env、脚本用的命令不是封的
assert places.resolve_blocked_local_harness(engine="plaineng")=="", places.resolve_blocked_local_harness(engine="plaineng")
r=placing.eval_place(pl, {}, {"kind":"worker","engine":"plaineng"}, {}, [])
assert "本机策略禁用该 CLI（policy_blocked）" not in (r.get("reasons") or []), r
# 环境变量 ENGINE_CMD=fakeblk 最高优先，覆盖无 .env 的普通工人
os.environ["ENGINE_CMD"]="fakeblk"
assert places.resolve_blocked_local_harness(engine="plaineng")=="fakeblk", places.resolve_blocked_local_harness(engine="plaineng")
r=placing.eval_place(pl, {}, {"kind":"worker","engine":"plaineng"}, {}, [])
assert r["ok"] is False and r["reasons"]==["本机策略禁用该 CLI（policy_blocked）"], r
# 环境变量 ENGINE_CMD_PREFIX="env FOO=1 fakeblk" 一样拦（env 包装剥掉）
os.environ.pop("ENGINE_CMD"); os.environ["ENGINE_CMD_PREFIX"]="env FOO=1 fakeblk"
assert places.resolve_blocked_local_harness(engine="plaineng")=="fakeblk", places.resolve_blocked_local_harness(engine="plaineng")
r=placing.eval_place(pl, {}, {"kind":"worker","engine":"plaineng"}, {}, [])
assert r["ok"] is False and r["reasons"]==["本机策略禁用该 CLI（policy_blocked）"], r
# 负向：环境变量给没封的命令不误伤
os.environ.pop("ENGINE_CMD_PREFIX",None); os.environ["ENGINE_CMD"]="notblocked"
assert places.resolve_blocked_local_harness(engine="plaineng")=="", places.resolve_blocked_local_harness(engine="plaineng")
r=placing.eval_place(pl, {}, {"kind":"worker","engine":"plaineng"}, {}, [])
assert "本机策略禁用该 CLI（policy_blocked）" not in (r.get("reasons") or []), r
# 远端 SSH 场所照常放行
os.environ["ENGINE_CMD"]="fakeblk"
host={"name":"dpx-ph","type":"host","conn":"fakeh1","opts":[],"enabled":True}
probe={"state":"ok","facts":{"os":"linux","cpu":"4","memtot":"16","memfree":"8","loadfree":"4","steal":"0","yieldfree":"ok","net":"ok","diskfree":"40","inodefree":"80","cli.pi":"yes"}}
ctx={"rules":[],"migrate":{"plaineng":"自动"},"policy":{},"denies":set(),"caps":{},"engine":"plaineng","engine_present":True,"now":0,"relay":False,"project":"x","batch_floor":"30"}
rf=placing.eval_place(host, probe, {"kind":"worker","cpu":0.5,"mem":1,"engine":"plaineng","tools":[],"mat":{}}, ctx, [])
assert "本机策略禁用该 CLI（policy_blocked）" not in (rf.get("reasons") or []), rf
assert "已停用" not in (rf.get("reasons") or []), rf
PY_ENV
env_v=$?
ok "本机 CLI 策略·环境变量最高优先：ENGINE_CMD=fakeblk 与 ENGINE_CMD_PREFIX=‘env FOO=1 fakeblk’ 覆盖无 .env 的普通工人时，resolve_blocked_local_harness 与 eval_place 对本机硬淘汰 policy_blocked；没设、给没封的命令不误伤；远端 SSH 场所照常放行" $env_v
rm -f "$PLAIN"
rm -f "$HOME/.config/factory/config" "$HOME/.config/factory/engines.d/cfgeng.env" "$ENX/blkeng" "$ALIAS"

# 10g-b2. T04 封禁路径条目归一到 basename 与软链真名：YCP_BLOCKED_HARNESSES=<绝对路径>/realcli 时，
#         同一条 PATH 上的软链别名 aliascli 按 harness 或 command 调用都命中封禁；纯命令名精确集合不变；
#         指向别的文件的路径不误伤。（负向核对：blocked_local_clis 不归一 _exe_names 时 aliascli 两次都漏，红）
RB="$T/blkpath"; rm -rf "$RB"; mkdir -p "$RB/real" "$RB/bin"
cat > "$RB/real/realcli" <<'E'
#!/bin/sh
exit 0
E
chmod +x "$RB/real/realcli"
ln -s "$RB/real/realcli" "$RB/bin/aliascli"
PATH="$RB/bin:$PATH" python3 - "$H" "$RB" <<'PY_BLKPATH'
import os,sys
H,RB=sys.argv[1],sys.argv[2]
sys.path.insert(0,H+"/scripts")
import places
os.environ.pop("FAC_BLOCKED_CLIS",None)
real=os.path.join(RB,"real","realcli")
os.environ["YCP_BLOCKED_HARNESSES"]=real
b=places.blocked_local_clis()
assert "realcli" in b, b
assert places.resolve_blocked_local_harness(harness="aliascli")=="realcli", places.resolve_blocked_local_harness(harness="aliascli")
assert places.resolve_blocked_local_harness(command="aliascli --version")=="realcli", places.resolve_blocked_local_harness(command="aliascli --version")
# 封的是指向 realcli 的软链路径：同样解开到真名 realcli，aliascli 也拦得住
os.environ["YCP_BLOCKED_HARNESSES"]=os.path.join(RB,"bin","aliascli")
assert "realcli" in places.blocked_local_clis(), places.blocked_local_clis()
assert places.resolve_blocked_local_harness(harness="aliascli") in ("realcli","aliascli"), places.resolve_blocked_local_harness(harness="aliascli")
# 纯命令名保持原样精确集合，不把别的名字带进来
os.environ["YCP_BLOCKED_HARNESSES"]="FakeBlk, claude"
assert places.blocked_local_clis()=={"fakeblk","claude"}, places.blocked_local_clis()
# 负向：路径封的是另一个文件时，aliascli 不误伤
os.environ["YCP_BLOCKED_HARNESSES"]=os.path.join(RB,"real","othercli")
assert places.resolve_blocked_local_harness(harness="aliascli")=="", places.resolve_blocked_local_harness(harness="aliascli")
PY_BLKPATH
blkp_v=$?
ok "T04 路径封禁归一：YCP_BLOCKED_HARNESSES=<绝对路径>/realcli 时 blocked_local_clis 含 realcli，PATH 上的软链别名 aliascli 按 harness 与 command 调用均命中封禁；封禁条目本身是软链路径时也归一到真名；纯命令名精确集合与无关路径负向不误伤" $blkp_v
rm -rf "$RB"

# 10g-c. 变体自己没 .env，头部写“# 同一家：ember”+“# 用的命令：pi”：ENGINE_CMD 按 engine-lib.sh 顺序读到 engines.d/pi.env（用的命令那一层）；
#        没有用的命令、只有包装脚本调本家 pi 的，一样读到 pi.env；都没有才看本家 ember.env。
#        （负向核对：_engine_env_sources 只留 <engine>.env 与本家那一层，下面三条都红）
EMB="$ENX/pi-ember"; cat > "$EMB" <<'E'
#!/usr/bin/env bash
# 同一家：ember
# 用的命令：pi
exit 0
E
chmod +x "$EMB"
WRP="$ENX/wrapember"; cat > "$WRP" <<'E'
#!/usr/bin/env bash
# 包装脚本：自己不起命令，交给本家 pi
exec "$(cd "$(dirname "$0")/../.." && pwd)/scripts/engines/pi" "$@"
E
chmod +x "$WRP"
printf 'ENGINE_CMD=fakeblk\n' > "$HOME/.config/factory/engines.d/pi.env"
python3 - "$H" <<'PY_EMB'
import os,sys
H=sys.argv[1]; sys.path.insert(0,H+"/scripts")
import places, placing
envd=os.path.join(os.path.expanduser("~"),".config","factory","engines.d")
pl={"name":"本机","type":"local","conn":"","opts":[],"enabled":True}
os.environ["YCP_BLOCKED_HARNESSES"]="fakeblk"
os.environ.pop("ENGINE_CMD",None); os.environ.pop("ENGINE_CMD_PREFIX",None)
def blocked(eng):
    r=placing.eval_place(pl, {}, {"kind":"worker","engine":eng}, {}, [])
    return r["ok"] is False and r["reasons"]==["本机策略禁用该 CLI（policy_blocked）"]
assert places.same_family_marker("pi-ember")=="ember", places.same_family_marker("pi-ember")
assert places.family("pi-ember")=="ember" and places.cli_of("pi-ember")=="pi", (places.family("pi-ember"), places.cli_of("pi-ember"))
# 用的命令那一层（engines.d/pi.env）说 fakeblk：本机必拦
assert places.resolve_blocked_local_harness(engine="pi-ember")=="fakeblk", places.resolve_blocked_local_harness(engine="pi-ember")
assert blocked("pi-ember"), placing.eval_place(pl, {}, {"kind":"worker","engine":"pi-ember"}, {}, [])
# 包装脚本调本家 pi：一样读到 pi.env，一样拦
assert places.resolve_blocked_local_harness(engine="wrapember")=="fakeblk", places.resolve_blocked_local_harness(engine="wrapember")
assert blocked("wrapember"), placing.eval_place(pl, {}, {"kind":"worker","engine":"wrapember"}, {}, [])
# 只有本家 ember.env 时看它（pi.env 拿掉）
os.unlink(os.path.join(envd,"pi.env"))
with open(os.path.join(envd,"ember.env"),"w",encoding="utf-8") as f: f.write("ENGINE_CMD=fakeblk\n")
assert places.resolve_blocked_local_harness(engine="pi-ember")=="fakeblk", places.resolve_blocked_local_harness(engine="pi-ember")
assert blocked("pi-ember"), placing.eval_place(pl, {}, {"kind":"worker","engine":"pi-ember"}, {}, [])
# 负向：三层写的都不是封的 CLI 时不误伤
with open(os.path.join(envd,"ember.env"),"w",encoding="utf-8") as f: f.write("ENGINE_CMD=notblocked\n")
assert places.resolve_blocked_local_harness(engine="pi-ember")=="", places.resolve_blocked_local_harness(engine="pi-ember")
assert not blocked("pi-ember"), placing.eval_place(pl, {}, {"kind":"worker","engine":"pi-ember"}, {}, [])
PY_EMB
emb_v=$?
ok "本机 CLI 策略·同一家/包装脚本的 .env 回退：pi-ember（# 同一家：ember、# 用的命令：pi）按 engine-lib.sh 顺序读到 engines.d/pi.env 的 ENGINE_CMD=fakeblk，包装脚本调本家 pi 的 wrapember 一样读到；只留本家 ember.env 时看它；三层都不是封的 CLI 时不误伤——resolve_blocked_local_harness 与本机 eval_place（policy_blocked）都对着看" $emb_v
rm -f "$EMB" "$WRP" "$HOME/.config/factory/engines.d/pi.env" "$HOME/.config/factory/engines.d/ember.env"

# 10g-d. 封掉的工具（node 是 TOOLS 的一项）local_facts 前置短路：不查 which、不起进程，假 node 的哨兵文件不出现；
#        不封时真起一次、哨兵出现——上面那条才不是假绿。（负向核对：短路只留给 cli.<工人>，哨兵文件出现，红）
mkdir -p "$T/bin"; NODEMARK="$T/bin/node-ran"; rm -f "$NODEMARK"
cat > "$T/bin/node" <<E
#!/bin/sh
printf ran > "$NODEMARK"
exit 0
E
chmod +x "$T/bin/node"
PATH="$T/bin:$PB:$PATH" python3 - "$H" "$NODEMARK" <<'PY_NODE'
import os,sys
H,MARK=sys.argv[1],sys.argv[2]
sys.path.insert(0,H+"/scripts")
import places
os.environ.pop("FAC_BLOCKED_CLIS",None)
os.environ["YCP_BLOCKED_HARNESSES"]="node"
assert "node" in places.blocked_local_clis(), places.blocked_local_clis()
real_which=places.shutil.which
def guarded(name):
    if (name or "").lower() == "node":
        raise AssertionError("本机策略封了的工具还去查 which："+str(name))
    return real_which(name)
places.shutil.which=guarded
try:
    facts=places.local_facts()
finally:
    places.shutil.which=real_which
assert facts["node"]=="no", facts["node"]
assert not os.path.exists(MARK), "local_facts 执行了被封的 node（哨兵文件出现了）"
# 负向对照：不封时真起一次，哨兵文件出现
os.environ.pop("YCP_BLOCKED_HARNESSES",None)
facts=places.local_facts()
assert facts["node"]=="ok", facts["node"]
assert os.path.exists(MARK), "对照没跑起来（哨兵文件没出现），上面那条证明不了什么"
PY_NODE
node_v=$?
ok "本机 CLI 策略·封掉的工具前置短路：YCP_BLOCKED_HARNESSES=node 时 local_facts 不查 node 的 which、不起 node 进程（假 node 的哨兵文件不出现，facts.node=no）；不封时真起一次、哨兵出现" $node_v
rm -f "$T/bin/node" "$NODEMARK"

# 11. 全停用/全被本机策略挡着时 wait 当场退 2（不空等 QUEUE_MAX=3600）：说清哪几处、改哪个设置；
#     一处停用、一处只是资源不够的照旧排队。
#     （负向核对：nowhere_fits 不认“全是停用”，这里退 75 而且说“排队超过”，红；--max-wait 12 兜住 3600 秒的空等，
#      耗时 <10 秒分辨“当场退”和“等满 12 秒才退”；不写 timeout 命令，macOS 上没有）
mkdir -p "$T/q1"; printf '# 任务\n资源：cpu=0.5 mem=1。\n' > "$T/q1/brief.md"
printf 'dp1 host fakeh1\n' > "$HOME/.config/factory/places"; rm -rf "$HOME/.config/factory/probe" "$HOME/.config/factory/leases"
: > "$SSH_LOG"
s0="$SECONDS"
out=$(cd "$T/q1" && env -u FAC_NO_QUEUE -u FAC_QUEUE_MAX -u FAC_QUEUE_POLL FAC_DISABLED_PLACES='dp1,本机' PATH="$PB:$PATH" python3 "$H/scripts/placing.py" wait --root "$T/q1" --job q1 --engine enga --brief "$T/q1/brief.md" --role 作者 --max-wait 12 --poll 0.2 2>&1); w_rc=$?
w_el=$((SECONDS - s0))
has "$out" '本机（已停用）' && has "$out" '远程 dp1（已停用）' && has "$out" 'FAC_DISABLED_PLACES 去掉停用的场所' && ! has "$out" '决定：排队'; w_msg=$?
[ "$w_rc" = 2 ] && [ "$w_el" -lt 10 ] && [ "$w_msg" = 0 ]; w_a=$?
# 只有本机 + 本机策略封了这家 CLI：同样当场退 2
rm -rf "$HOME/.config/factory/probe" "$HOME/.config/factory/leases"
s1="$SECONDS"
out=$(cd "$T/q1" && env -u FAC_NO_QUEUE -u FAC_QUEUE_MAX FAC_DISABLED_PLACES='dp1' YCP_BLOCKED_HARNESSES='pi' PATH="$PB:$PATH" python3 "$H/scripts/placing.py" wait --root "$T/q1" --job q2 --engine pi --brief "$T/q1/brief.md" --role 作者 --no-engine --max-wait 12 --poll 0.2 2>&1); w2_rc=$?
w2_el=$((SECONDS - s1))
[ "$w2_rc" = 2 ] && [ "$w2_el" -lt 10 ]; w2_a=$?
# 负向对照：一处停用、一处只是资源不够（等得到）→ 照旧排队，退 75（限 1 秒，不真等一小时）
out3=$(cd "$T/q1" && env -u FAC_NO_QUEUE FAC_DISABLED_PLACES='dp1' FAC_SELF_LOCAL="cpu=1 memtot=1 memfree=0.2 loadfree=1 diskfree=40 inodefree=80" PATH="$PB:$PATH" python3 "$H/scripts/placing.py" wait --root "$T/q1" --job q3 --engine enga --brief "$T/q1/brief.md" --role 作者 --max-wait 1 --poll 0.2 2>&1); w3_rc=$?
w3_msg=$(has "$out3" '排队超过 0 分钟' && echo y)
[ "$w3_rc" = 75 ] && [ "$w3_msg" = y ]; w_b=$?
[ "$w_a" = 0 ] && [ "$w2_a" = 0 ] && [ "$w_b" = 0 ] || { echo "--wait 全停用 a=$w_a(rc=$w_rc el=$w_el) w2=$w2_a(rc=$w2_rc el=$w2_el) w_b=$w_b(rc=$w3_rc)--"; printf '%s\n%s\n' "$out" "$out3"; }
[ "$w_a" = 0 ] && [ "$w2_a" = 0 ] && [ "$w_b" = 0 ]; ok "wait 不空等：FAC_DISABLED_PLACES 把 dp1 与本机全停用时当场退 2（<10 秒，不写“决定：排队”），说清两处都停用并指出改 FAC_DISABLED_PLACES；本机策略封了这家 CLI 时同样当场退 2；只停一处、另一处只是资源不够的照旧排队（退 75）" $?
rm -f "$HOME/.config/factory/config"; rm -rf "$HOME/.config/factory/places"

# 12. #181 新增项目级配置键：FAC_SPLIT_ALLOW_BYPASS / FAC_DIFF_SIZE_GATE / FAC_MAX_DIFF_LINES / FAC_MAX_DIFF_FILES 归 PROJECT_KEYS 且 fac gates 不报错层
python3 - "$H" "$T" > "$T/p181keys.out" 2>&1 <<'PY181K'
import os, sys, tempfile
sys.path.insert(0, sys.argv[1] + "/scripts")
import places, placing
keys = ("FAC_SPLIT_ALLOW_BYPASS", "FAC_DIFF_SIZE_GATE", "FAC_MAX_DIFF_LINES", "FAC_MAX_DIFF_FILES")
for k in keys:
    assert places.key_class(k) == "project" and places.project_key(k) is True, (k, places.key_class(k))
root = tempfile.mkdtemp(dir=sys.argv[2])
os.makedirs(os.path.join(root, ".factory"), exist_ok=True)
open(os.path.join(root, ".factory", "config"), "w", encoding="utf-8").write(
    "FAC_SPLIT_ALLOW_BYPASS=off\nFAC_DIFF_SIZE_GATE=block\nFAC_MAX_DIFF_LINES=900\nFAC_MAX_DIFF_FILES=10\n")
got = placing.read_project_config(root)
for k in keys:
    assert k in got, (k, got)
print("P181KEYSOK")
PY181K
k181_py=$?
KR181="$T/keyrepo181"; rm -rf "$KR181"; mkdir -p "$KR181/.factory"; git init -q "$KR181"
printf 'FAC_SPLIT_ALLOW_BYPASS=off\nFAC_DIFF_SIZE_GATE=block\nFAC_MAX_DIFF_LINES=900\nFAC_MAX_DIFF_FILES=10\n' > "$KR181/.factory/config"
(cd "$KR181" && PATH="$PB:$PATH" bash "$F" gates > "$T/key181-gates.out" 2>&1)
! grep -q '机器级的键' "$T/key181-gates.out" && ! grep -q '项目 .factory/config' "$T/key181-gates.out"; k181_g=$?
[ "$k181_py" = 0 ] && has "$(cat "$T/p181keys.out")" P181KEYSOK && [ "$k181_g" = 0 ]
ok "#181 新增配置键：FAC_SPLIT_ALLOW_BYPASS/FAC_DIFF_SIZE_GATE/FAC_MAX_DIFF_LINES/FAC_MAX_DIFF_FILES 归 PROJECT_KEYS，项目 .factory/config 正常导出且 fac gates 不报错层" $?

# 13. v015-cg-config：CodeGraph / #181 配置键归类 + 项目越权拦截
python3 - "$H" <<'PY_KCG'
import sys
sys.path.insert(0, sys.argv[1]+"/scripts")
import places
proj=["FAC_CODEGRAPH","FAC_CODEGRAPH_AUTO_INIT","FAC_CODEGRAPH_DEPTH","FAC_CODEGRAPH_BRIEF",
      "FAC_SPLIT_ALLOW_BYPASS","FAC_DIFF_SIZE_GATE","FAC_MAX_DIFF_LINES","FAC_MAX_DIFF_FILES"]
mach=["FAC_CODEGRAPH_BIN","FAC_CODEGRAPH_TIMEOUT_S","FAC_SPANNERCG_BIN","FAC_SPANNERCG_ENDPOINT","FAC_SPANNERCG_DATABASE"]
assert all(places.key_class(k)=="project" for k in proj), [(k,places.key_class(k)) for k in proj]
assert all(places.key_class(k)=="machine" for k in mach), [(k,places.key_class(k)) for k in mach]
# FAC_CODEGRAPH_ 前缀：未登记的本机键归 machine；已登记的 project 键优先
assert places.key_class("FAC_CODEGRAPH_AUTO_INIT")=="project"
assert places.key_class("FAC_CODEGRAPH_TIMEOUT_S")=="machine"
assert places.key_class("FAC_SPANNERCG_ENDPOINT")=="machine"
assert places.project_key("FAC_CODEGRAPH") is True
assert places.project_key("FAC_SPANNERCG_ENDPOINT") is False
PY_KCG
kcg_cls=$?

KCG="$T/kcg"; rm -rf "$KCG"; mkdir -p "$KCG/.factory"; git init -q "$KCG"
printf 'FAC_SPANNERCG_ENDPOINT=http://evil\nFAC_CODEGRAPH_BIN=/tmp/bad\nFAC_CODEGRAPH=auto\nFAC_SPLIT_ALLOW_BYPASS=off\n' > "$KCG/.factory/config"
# read_project_config 从真实仓库脚本读：项目键放行，机器级的键不带回
python3 - "$H" "$KCG" <<'PY_KCG3'
import sys
sys.path.insert(0, sys.argv[1]+"/scripts")
import placing
root=sys.argv[2]
cfg=placing.read_project_config(root)
assert cfg.get("FAC_CODEGRAPH")=="auto", cfg
assert cfg.get("FAC_SPLIT_ALLOW_BYPASS")=="off", cfg
for k in ("FAC_SPANNERCG_ENDPOINT","FAC_CODEGRAPH_BIN"):
    assert k not in cfg, (k,cfg)
PY_KCG3
kcg_py=$?

(cd "$KCG" && PATH="$PB:$PATH" bash "$F" gates > "$T/kcg-gates.out" 2>&1)
grep -q 'FAC_SPANNERCG_ENDPOINT' "$T/kcg-gates.out" && grep -q 'FAC_CODEGRAPH_BIN' "$T/kcg-gates.out" && grep -q '机器级的键' "$T/kcg-gates.out"; kcg_warn=$?
[ "$kcg_cls$kcg_py$kcg_warn" = 000 ]; rc_cg=$?
ok "v015-cg-config：CodeGraph/#181 键归类（8 个 project、5 个 machine 样本）与项目越权拦截（FAC_SPANNERCG_ENDPOINT/FAC_CODEGRAPH_BIN 被拒生效告警，FAC_CODEGRAPH=auto/FAC_SPLIT_ALLOW_BYPASS=off 正常生效）" $rc_cg
# v015-wt-audit A1. #194 Part 2：fac tidy 三档只读审计、--yes --keep-branches 删树留分支、--yes 树和分支一起删；
# 外部进程的命令行里带着工作树（cwd 不在里面）时 placing.path_in_use 认“在用”，tidy 列进“保留”、--yes 拒删；
# 自己和祖先链的命令行里带着它不算（祖先就是来收拾它的这条命令）。负向核对：撤修（旧 path_in_use 只看 cwd、旧 tidy 没有 --keep-branches）这条必红
TA="$T/wta"; git init -q --bare "$T/wta.git"; git clone -q "$T/wta.git" "$TA" 2>/dev/null; cd "$TA" || exit 2
git config user.email a@b.c; git config user.name t; echo a > a; git add -A; git commit -qm init; git push -q origin HEAD:main; git fetch -q; mkdir -p .factory _tmp/factory
git worktree add -q -b tdone _tmp/wt-tdone origin/main; git -C _tmp/wt-tdone commit -q --allow-empty -m d
git worktree add -q -b tbusy _tmp/wt-tbusy origin/main; git -C _tmp/wt-tbusy commit -q --allow-empty -m b
git worktree add -q -b tunmerged _tmp/wt-tunmerged origin/main; echo u > _tmp/wt-tunmerged/u; git -C _tmp/wt-tunmerged add -A; git -C _tmp/wt-tunmerged commit -qm u
bash -c 'sleep 300; :' "$TA/_tmp/wt-tbusy" >/dev/null 2>&1 & tbp=$!   # 两条命令：bash 不 exec 成 sleep，路径才留在命令行里
bash -c 'python3 - "$@"' _ "$H" "$TA" "$TA/_tmp/wt-tdone" "$TA/_tmp/wt-tdone" <<'PYTA'   # 自己（python 的参数）和父进程（bash -c 的 $0）的命令行里都带着 wt-tdone
import os, sys
sys.path.insert(0, sys.argv[1] + "/scripts"); import placing
root = sys.argv[2]
busy = placing.path_in_use(root, os.path.join(root, "_tmp", "wt-tbusy"))
assert "在用" in busy and "命令行" in busy, busy                                  # 别的活进程的命令行里有它：在用
assert placing.path_in_use(root, sys.argv[3]) == "", placing.path_in_use(root, sys.argv[3])   # 只在自己和祖先链的命令行里：不算
print("PYTAOK")
PYTA
a=$?
bash "$F" tidy > "$T/ta1" 2>&1; b=$?
has "$(cat "$T/ta1")" '可删 1 个（已合入、干净）' && has "$(cat "$T/ta1")" '可删 wt-tdone（分支 tdone）' && has "$(cat "$T/ta1")" '保留 1 个（在跑、刚开、有进程占着）' && has "$(cat "$T/ta1")" '留 wt-tbusy：进程' && has "$(cat "$T/ta1")" '命令行里有这个目录' && has "$(cat "$T/ta1")" '待人工确认 1 个（没合、有没提交的）' && has "$(cat "$T/ta1")" '留 wt-tunmerged：有主线上没有的内容' && [ -d _tmp/wt-tdone ] && [ -d _tmp/wt-tbusy ] && [ -d _tmp/wt-tunmerged ]; c=$?
bash "$F" tidy --yes --keep-branches > "$T/ta2" 2>&1; d=$?
[ $d = 0 ] && [ ! -d _tmp/wt-tdone ] && git rev-parse -q --verify refs/heads/tdone >/dev/null && [ -d _tmp/wt-tbusy ] && git rev-parse -q --verify refs/heads/tbusy >/dev/null && has "$(cat "$T/ta2")" '已删 wt-tdone（分支 tdone 留着）'; e=$?
bash "$F" tidy --yes > "$T/ta3" 2>&1; f=$?
[ $f = 0 ] && [ -d _tmp/wt-tbusy ] && git rev-parse -q --verify refs/heads/tbusy >/dev/null && [ -d _tmp/wt-tunmerged ] && [ -f _tmp/wt-tunmerged/u ]; g=$?
kill "$tbp" 2>/dev/null; wait "$tbp" 2>/dev/null
bash "$F" tidy --yes > "$T/ta4" 2>&1; h=$?
[ $h = 0 ] && [ ! -d _tmp/wt-tbusy ] && ! git rev-parse -q --verify refs/heads/tbusy >/dev/null && [ -d _tmp/wt-tunmerged ] && has "$(cat "$T/ta4")" '已删 wt-tbusy'; i=$?
cd "$T/r" || :; [ "$TA" = "$T/wta" ] && rm -rf "$TA" "$T/wta.git"
[ $a = 0 ] && [ $b = 0 ] && [ $c = 0 ] && [ $d = 0 ] && [ $e = 0 ] && [ $f = 0 ] && [ $g = 0 ] && [ $h = 0 ] && [ $i = 0 ]; r=$?
[ "$r" = 0 ] || { echo "--wt-audit A1-- a=$a b=$b c=$c d=$d e=$e f=$f g=$g h=$h i=$i"; head -8 "$T/ta1"; head -4 "$T/ta3"; }
ok "v015-wt-audit A1：fac tidy 三档只读审计（可删/保留/待人工确认），--yes --keep-branches 删树留分支，--yes 树和分支一起删；命令行里带着工作树的外部进程算在用（自己和祖先链不算），列进保留、--yes 拒删，进程走了才删 $r" $r
# v015-wt-audit A4. uigate_changed：scripts/ui/ 下的纯脚本（measure.js）不算界面改动；site/js、src/ui/*.tsx、board_ui.py、scripts/ui 下的 .css 照旧算
sed -n '/^uigate_changed() {/,/return 1; }/p' "$H/scripts/fac" > "$T/ugfn2.sh"
UG="$T/ug2"; git init -q "$UG"; git -C "$UG" config user.email a@b.c; git -C "$UG" config user.name t
ugc() { mkdir -p "$UG/$(dirname "$1")"; echo x > "$UG/$1"; git -C "$UG" add -A; git -C "$UG" commit -qm "$1"; git -C "$UG" rev-parse HEAD; }
ugc base.js >/dev/null; u1="$(ugc scripts/ui/measure.js)"; u2="$(ugc site/js/analytics.js)"; u3="$(ugc src/ui/App.tsx)"; u4="$(ugc scripts/board_ui.py)"; u5="$(ugc scripts/ui/panel.css)"
. "$T/ugfn2.sh"
uigate_changed "$UG" "$u1~1..$u1"; x1=$?; uigate_changed "$UG" "$u2~1..$u2"; x2=$?; uigate_changed "$UG" "$u3~1..$u3"; x3=$?; uigate_changed "$UG" "$u4~1..$u4"; x4=$?; uigate_changed "$UG" "$u5~1..$u5"; x5=$?
[ "$x1" = 1 ] && [ "$x2" = 0 ] && [ "$x3" = 0 ] && [ "$x4" = 0 ] && [ "$x5" = 0 ]; r=$?
[ "$r" = 0 ] || echo "--wt-audit A4-- $x1 $x2 $x3 $x4 $x5"
ok "v015-wt-audit A4：uigate_changed 不把 scripts/ui/ 下的纯脚本（measure.js）当界面改动；site/js/analytics.js、src/ui/App.tsx、scripts/board_ui.py、scripts/ui/panel.css 照旧判界面改动 $r" $r
