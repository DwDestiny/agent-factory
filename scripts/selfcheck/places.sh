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
  *base64*)
    b64=$(printf '%s\n' "$last" | sed -n 's/^(echo \([^ ]*\).*/\1/p')
    # 顺手扫那两条远程命令（20c）：带了 SSH_LOG_TIMEOUT 就记下外层 timeout 给了几秒（ssh 的父进程就是它）；带了 SSH_HANG_SWEEP 就装死
    case "$(printf '%s' "$b64" | base64 -d 2>/dev/null)" in *sweep_*)
      [ -z "${SSH_LOG_TIMEOUT:-}" ] || ps -o args= -p "$PPID" >> "$SSH_LOG_TIMEOUT"
      [ -z "${SSH_HANG_SWEEP:-}" ] || sleep 1000;;
    esac
    if printf '%s' "$b64" | base64 -d 2>/dev/null | grep -q 'FACPROBE1'; then FAKE_PROBE_HOME="$rh" exec "$FR" "$last"; fi   # 探测也在这个家里跑：和 prepare 看到的是同一份 config
    printf '%s' "$b64" | base64 -d | bash;;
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
