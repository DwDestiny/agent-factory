#!/usr/bin/env bash
# 远程打工机驱动，也接只带 connect 的场所插件（FAC_PLACE_CONNECT，通道由它备，ssh/rsync/git 都走它）。契约（fac run ↔ 七个动作，另可报 capabilities）：
# 输入只用环境变量：FAC_PLACE_CONN/FAC_HOST=ssh 名；FAC_JOB、FAC_ENGINE、FAC_ROLE、FAC_WORKTREE、FAC_BRIEF、FAC_OUT、FAC_TMO、FAC_BASE、FAC_PROJECT_ROOT、FAC_NOTE_DIR、FAC_ENGINE_SCRIPT；start 还带 FAC_RUN_TOKEN；手动恢复可用 FAC_RECOVER=1 和 FAC_LEASE_FILE。
# push/prepare/start 返回 0 才算这步成功；poll 查询成功时输出 running、done rc=N 或 missing（连不上退出 10）。“发出去才发现没派出去”写死为：poll 输出 done rc=75，并另有一行“没派出去：<原因>”。pull 取回输出、笔记、提交和 _tmp/evidence；插件通道先重连一次；FAC_SAVE_WIP=1 时先把未提交改动收成 WIP（_ref/ 不进提交）并推上，WIP 推不上算拉回失败。pull 取回后由 settle（唯一出处）回答“远程这份能不能丢”：远程工作目录的 HEAD 按提交号已在本机仓库、没有未提交的改动（有就先收成 WIP 推上、拉回再核，不看这一轮有没有 FAC_SAVE_WIP）、本轮推回的退出码是 0（runner 留的 push.rc 不是 0 就判不能丢，只有带 WIP 的那一轮重推）；三样全过才许删目录（destroy files）、释放占用、报成功，任一不过就不删、占用标保留、打恢复命令、退出非 0。恢复命令一律带 FAC_SAVE_WIP=1，执行的也是 settle。push（重派前）同样先问 settle。超时变量只许 1 到 86400 的整数，0、负数、非整数报错退出。destroy 可分两步：destroy stop 先停工人（Linux 按 /proc/*/environ、macOS 用 ps eww 兜底，按 FAC_RUN_TOKEN 找整棵进程树，含脱组孙进程）并确认没了；destroy files 后删工作区。capabilities 有 destroy-split 表示实现了这两步；老驱动不实现时 fac 照旧先 pull 后一次 destroy。start 幂等只看 pid 文件：在跑才不重复启动，上一轮留下的 rc 不挡新一轮。start 把主控机作者工作树的 user.name、user.email 写进远程克隆的本地 config（取不到不写、提示一行）。kit 只用自己的副本：引擎目录整个推过去，主控机绝对路径改写成远程 kit 路径；要带上的外部目录或文件写在启动脚本旁边的 <引擎>.kit 清单里（每行一个），只拷清单列的进 kit/refsN 并改写引用，清单之外一律不碰。
# prepare 是闸（启动模型以前）：启动脚本实现了 --probe 的，在这家工人自己的沙箱里把工具真跑一遍，标准输出打一行
#   FACBOXJSON {…}（fac run 转手记进缓存，下一轮选场所用）；这件活明写要的工具（FAC_NEED_TOOLS，空格隔开）沙箱里缺、或探测没跑起来，退出非 0，fac run 冷却这处、换一处重选；
#   不打这一行的驱动，要构建工具的活不当它能接。kit 整份先推到临时目录、检查能执行了再整体换名（换名加锁，最多等 FAC_KIT_LOCK_WAIT 秒，缺省 60；锁目录里记着持锁的 pid 和时间，持锁的 pid 已经不在、或锁超过 10 分钟，等锁的当陈旧锁拆掉重拿）；kit 里带 compat（macOS 没有 timeout）poll 查询成功时输出一行 running、done rc=N 或 missing（连不上退出 10）；pull 取回输出、笔记、提交和 _tmp/evidence；destroy 清工作区。start 幂等只看 pid 文件：在跑才不重复启动，上一轮留下的 rc 不挡新一轮。start 把主控机作者工作树的 user.name、user.email 写进远程克隆的本地 config（取不到不写、提示一行）。kit 只用自己的副本：引擎目录整个推过去，主控机绝对路径改写成远程 kit 路径；要带上的外部目录或文件写在启动脚本旁边的 <引擎>.kit 清单里（每行一个），只拷清单列的进 kit/refsN 并改写引用，清单之外一律不碰。
# 驱动不写 out/rc、不写 cost.jsonl：fac run 主体统一写。机器名只在 ~/.config/factory 登记，脚本里不写死。 PATH 怎么补只写在一处：engines/fac-path.sh（随 kit 带过去）。
# 每条 ssh、rsync、走 ssh 的 git 都有上限（FAC_SSH_TIMEOUT、FAC_XFER_TIMEOUT、FAC_ALIVE_TIMEOUT、FAC_CONNECT_TIMEOUT，秒），到点算这条命令失败：拉回超时就是拉回失败。
# 复用主连接（ControlPath）每个动作开头先用一条带超时的真命令验活，不活就 -O exit 重建；push 前远程有还没回本机的提交先拉回，拉不回就停下，绝不 -f 盖掉。
# 干完自动清理（磁盘、inode 别用光）：每件活的临时文件关进自己的目录——start 把 FAC_TMP 写进 run.env（~/fac/out/<活名>/tmp；路径超过 64 字节放不下套接字就换 /tmp/fac-<uid>/<活名>，
# 路径登记在 <结果目录>/tmpdir），runner 能建能写才导出成 TMPDIR（工人自己的沙箱把它遮住了的，照旧落系统临时目录，driver.log 里说一行）。
# pull 取回、settle 核过以后 destroy files 把 ~/fac/out/<活名>（连临时目录）和 ~/fac/work/<活名> 一起删；拉回失败、占用标保留的不删（恢复命令还要用），恢复成功后再删。
# push 在派工前顺手扫这台远程机（扫失败不影响派工）：~/fac/out、~/fac/work 里超过 FAC_KEEP_DAYS 天没动、没有进程在用、主控机上没有占用登记、工作目录没有未提交改动
# 也没有没推上裸仓库的提交的，删；这个项目裸仓库里过期的材料分支 fac/mat-<提交号> 删，作者分支要没有对应的工作目录、过期、提交在主控机仓库里都有才删；
# 有一样说不准就留下并说一句（进 $FAC_OUT/remote-sweep.txt）。别的目录、/tmp 里不是自己登记过的东西不碰。远程删东西以前先验路径，只此 remote.sh 里 GUARD 一段。
set -u
# 文件所在目录的真路径：文件本身是软链接就逐级解开，目录里的软链接交给 cd 和 pwd -P。不用 readlink -f：旧 macOS 没有
rdir() { local p="$1" d r n=0; while [ -L "$p" ] && [ "$n" -lt 40 ]; do d="$(cd "$(dirname "$p")" && pwd -P)" || break; r="$(readlink "$p")" || break
  case "$r" in /*) p="$r";; *) p="$d/$r";; esac; n=$((n+1)); done; cd "$(dirname "$p")" && pwd -P; }
act="${1:?动作}"; shift || :
HERE="$(rdir "$0")"
H="${FAC_PLACE_CONN:-${FAC_HOST:?缺 FAC_PLACE_CONN}}"; CONN0="$H"
JOB="${FAC_JOB:?缺 FAC_JOB}"; ENG="${FAC_ENGINE:?缺 FAC_ENGINE}"; ROLE="${FAC_ROLE:-作者}"
WT="${FAC_WORKTREE:?缺 FAC_WORKTREE}"; BRIEF="${FAC_BRIEF:?缺 FAC_BRIEF}"; OUT="${FAC_OUT:?缺 FAC_OUT}"
TMO="${FAC_TMO:-3600}"; BASE="${FAC_BASE:-main}"; ROOT="${FAC_PROJECT_ROOT:-$WT}"; PROJECT="${FAC_PROJECT:-$(basename "$ROOT")}"
BARE="fac/$PROJECT.git"; RW="fac/work/$JOB"; ROUT="fac/out/$JOB"; KIT="fac/kit/$ENG"
# 活名会拼进远程的路径（~/fac/out/<活名>、~/fac/work/<活名>），删目录、扫残留都按它拼：带 / 或 .. 的会跑到别处去
case "$JOB" in ''|.*|*/*|*..*|-*) echo "活名不对：${JOB}。不能带 / 和 ..，也不能用 . 或 - 开头" >&2; exit 2;; esac
# 派工前顺手扫这台远程机时，几天没动才算过期：FAC_KEEP_DAYS（缺省 3；不是正整数按 3）
KEEP="${FAC_KEEP_DAYS:-3}"; case "$KEEP" in ''|*[!0-9]*|0) KEEP=3;; esac
# 场所插件带 connect 的（fac 传 FAC_PLACE_CONNECT=<插件>/connect）：先让它把通道备好，标准输出一行 ssh 选项、一行主机名
# （通道自己吐的东西在前面，取末尾两行）。之后 ssh、rsync（RSYNC_RSH）、git（GIT_SSH_COMMAND）都走这条通道；
# 没带的照旧拿连接方式当 ssh 名。这类场所就当普通远程机驱动，仓库不知道通道是怎么备的。
SSHX=""
# 每条 ssh、rsync、走 ssh 的 git 都有上限（秒），自检里注入短值：FAC_SSH_TIMEOUT 一条远程命令（默认 300）、FAC_XFER_TIMEOUT 一次传输（rsync、git 推和取，默认 1800）、
# FAC_ALIVE_TIMEOUT 验活那一条（默认 20）、FAC_CONNECT_TIMEOUT 插件备通道（默认 60）。到点退出 124，当这条命令失败处理。真机出过：拉回的 rsync 挂了 2 小时没人管。
# 这四个变量只许 1 到 86400 的整数（秒），空着用默认值。0 会被 timeout 当成不限时，-1、abc 让 timeout 退 125、还会被当成别的失败：一律报错退出，写明哪个变量
tmo_var() {   # tmo_var <变量名> <默认秒数>：合法就把秒数打出来，不合法打原因、退 2
  local v="${!1:-$2}"
  case "$v" in *[!0-9]*) ;; *) [ "$v" -ge 1 ] && [ "$v" -le 86400 ] && { printf '%s' "$v"; return 0; } ;; esac
  echo "超时变量不合法：$1=${!1:-$2}。要 1 到 86400 的整数（秒），空着用默认值 $2；0、负数、非整数都不收，也不当不限时" >&2
  return 2
}
T_SSH="$(tmo_var FAC_SSH_TIMEOUT 300)" || exit $?; T_XFER="$(tmo_var FAC_XFER_TIMEOUT 1800)" || exit $?
T_ALIVE="$(tmo_var FAC_ALIVE_TIMEOUT 20)" || exit $?; T_CONN="$(tmo_var FAC_CONNECT_TIMEOUT 60)" || exit $?
command -v timeout >/dev/null 2>&1 || PATH="$HERE/../compat:$PATH"; export PATH   # macOS 没有 timeout：fac 把 compat 放进 PATH 了，手动跑恢复命令时这里自己补
twhy() { [ "$1" = 124 ] && printf '%s 秒内没返回（超时）' "$2" || printf '退出 %s' "$1"; }
connect_channel() {
  [ -n "${FAC_PLACE_CONNECT:-}" ] || return 0
  local cout x h
  cout="$(timeout "$T_CONN" "$FAC_PLACE_CONNECT" "$CONN0" </dev/null)" || { local rc=$?; echo "connect 没备好通道（$(twhy "$rc" "$T_CONN")）：$CONN0" >&2; return 1; }   # stdin 给 /dev/null：备通道多半要包一层 pty，会吃调用方的输入
  cout="$(printf '%s\n' "$cout" | tr -d '\r\000')"   # 通道多半包了一层 pty：行尾的 \r、NUL 不剥掉会粘进选项里
  x="$(printf '%s\n' "$cout" | sed '/^[[:space:]]*$/d' | tail -n 2 | head -n 1)"
  h="$(printf '%s\n' "$cout" | sed '/^[[:space:]]*$/d' | tail -n 1)"
  [ -n "$x" ] && [ -n "$h" ] || { echo "connect 要在标准输出打一行 ssh 选项、一行主机名" >&2; return 1; }
  SSHX="$x"; H="$h"
  SSHB=(-o BatchMode=yes -o ConnectTimeout=6)
  SSHB+=($SSHX); export RSYNC_RSH="ssh ${SSHB[*]}" GIT_SSH_COMMAND="ssh ${SSHB[*]}"   # 选项按空白拆；rsync、git 靠 stdin/stdout 传数据，不带 -n
  SSHOPTS=(-n "${SSHB[@]}")
}
SSHB=(-o BatchMode=yes -o ConnectTimeout=6); SSHOPTS=(-n "${SSHB[@]}")
if [ -n "${FAC_PLACE_CONNECT:-}" ]; then connect_channel || exit 1; fi
# %q 一律在 LC_ALL=C 下打（C locale 里非 ASCII 字节一律转成八进制）：bash 3.2 按单个字节判断可不可打印，UTF-8 locale 下中文打成半截乱码
# （审\xe6\237\xa5，行里带非法 UTF-8，macOS 的 grep 认不出这一行，恢复命令没法照抄）。C locale 下 bash 3.2 和 4 以上打出同一个结果，照抄执行原样回来
q() { (export LC_ALL=C; printf '%q' "$1"); }
qp() { (export LC_ALL=C; printf "$@"); }   # 一次打多个 %q 的也走这条
sshrun() { timeout "$T_SSH" ssh "${SSHOPTS[@]}" "$@"; }   # 一条带 -n 的远程命令，到点算失败
xfer() { timeout "$T_XFER" "$@"; }                         # 一次传输：rsync，或走 ssh 的 git
# 拉回用的 rsync：压缩、断了留半份接着传；连接断（退出码 10、12、255）重连后再试，共 3 次。超时不重试。原始报错的末行放进 PERR，别吞掉。
# 真机出过（2026-12-15）：有的通道一条连接传到一两兆就断，34 兆的工人日志每次断在同一处，重连再拉也一样；压缩后 4 秒传完
pullrs() {
  local try rc=0 e
  PERR=""
  for try in 1 2 3; do
    e="$(xfer rsync -az --partial "$@" 2>&1 >/dev/null)"; rc=$?
    [ "$rc" = 0 ] && return 0
    PERR="$(printf '%s\n' "$e" | grep -v '^$' | tail -1 | cut -c1-200)"
    case "$rc" in 10|12|255) [ "$try" = 3 ] || ensure_alive || return "$rc";; *) return "$rc";; esac
  done
  return "$rc"
}
rsh() { local script="$1" b64; b64=$(printf '%s\n' "$script" | base64 | tr -d '\n'); sshrun "$H" "(echo $b64 | base64 -d 2>/dev/null || echo $b64 | base64 -D) | bash"; }
# 复用主连接（ssh 配置里有 ControlPath）的验活：-O check 只问本机的 socket，主连接底下的 TCP 断了它照样报活，后面每条 ssh 都卡在死连接上（真机出过）。
# 所以先发一条带超时的真命令；不活就 -O exit 拆掉失效的旧主连接（插件通道再让它重备一次）重验，还不活就停下，远程那头什么都没动。
mux_detect() { MUX=0; case "$(ssh -G "${SSHB[@]}" "$H" 2>/dev/null | awk '$1=="controlpath"{print $2; exit}')" in ''|none) case "$SSHX" in *ontrolPath*) MUX=1;; esac;; *) MUX=1;; esac; }   # ssh -G 不可用时退回看插件给的选项
alive() { local o; o="$(timeout "$T_ALIVE" ssh "${SSHOPTS[@]}" "$H" 'echo FAC-ALIVE-OK' 2>/dev/null | tr -d '\r\000')"; [ "$o" = FAC-ALIVE-OK ]; }
ensure_alive() {
  [ "$MUX" = 1 ] || return 0
  local try
  for try in 1 2 3; do
    alive && { [ "$try" = 1 ] || echo "ssh 主连接验活没通过，已重建（第 ${try} 次验活才通）：$H" >&2; return 0; }   # 重建要留一行：事后能看出连接断过
    [ "$try" = 1 ] && timeout "$T_ALIVE" ssh "${SSHOPTS[@]}" -O exit "$H" >/dev/null 2>&1
    [ "$try" = 2 ] && [ -n "${FAC_PLACE_CONNECT:-}" ] && connect_channel >/dev/null 2>&1
  done
  echo "ssh 主连接不通：验活命令 ${T_ALIVE} 秒内没返回，-O exit 重建后还是不通：$H" >&2
  return 1
}
mux_detect
case "$act" in probe|push|prepare|start|poll|destroy) ensure_alive || exit $([ "$act" = poll ] && echo 10 || echo 1) ;; esac   # pull 自己开头验（要先重接插件通道）
# 拉回失败给主幕僚一条能照抄的恢复命令：重新拉回核对；FAC_RECOVER=1 时核对过以后顺手删远程目录、释放占用。
# 一律带 FAC_SAVE_WIP=1（不看这一轮的 save）：没进提交的东西也要收回来，runner 没推成的提交也在这一轮重推；照抄执行的还是下面同一个 settle。
recovery_cmd() {
  qp '  FAC_PLACE_CONN=%q FAC_JOB=%q FAC_ENGINE=%q FAC_ROLE=%q FAC_WORKTREE=%q FAC_BRIEF=%q FAC_OUT=%q FAC_TMO=%q FAC_BASE=%q FAC_PROJECT_ROOT=%q FAC_PROJECT=%q FAC_NOTE_DIR=%q FAC_RECOVER=1 FAC_SAVE_WIP=1 ' "$CONN0" "$JOB" "$ENG" "$ROLE" "$WT" "$BRIEF" "$OUT" "$TMO" "$BASE" "$ROOT" "$PROJECT" "${FAC_NOTE_DIR:-}" >&2
  [ -n "${FAC_LEASE_FILE:-}" ] && qp 'FAC_LEASE_FILE=%q ' "$FAC_LEASE_FILE" >&2
  [ -n "${FAC_PLACE_CONNECT:-}" ] && qp 'FAC_PLACE_CONNECT=%q ' "$FAC_PLACE_CONNECT" >&2
  qp 'bash %q pull\n' "$HERE/remote.sh" >&2
}
envlines() {
  qp 'JOB=%q\nENG=%q\nROLE=%q\nTMO=%q\nBRANCH=%q\nRW=%q\nROUT=%q\nKIT=%q\n' "$JOB" "$ENG" "$ROLE" "$TMO" "$BRANCH" "$RW" "$ROUT" "$KIT"
  qp 'FAC_WORKER_ROLE=%q\n' "$ROLE"
  [ -n "${FAC_RUN_TOKEN:-}" ] && qp 'FAC_RUN_TOKEN=%q\n' "$FAC_RUN_TOKEN"
  local v
  for v in FAC_DEVIN_MODEL FAC_ZCODE_MODEL FAC_ZCODE_MODE FAC_PI_PROVIDER FAC_PI_MODEL FAC_AGY_MODEL FAC_CODEX_MODEL; do
    [ -n "${!v:-}" ] && qp '%s=%q\n' "$v" "${!v}"
  done
}
# ── 远程这份能不能丢：只此一处 ──
# 正常收尾、超时收尾、恢复命令（都是 pull）、重派前拉回（push）全先问 settle（下面要 -f 推、start 要删远程工作目录重新克隆，都先问）。三样全核过才返回 0：
#   ① 远程工作目录的 HEAD（按提交号核，不看分支名）已在本机仓库；② 远程工作目录没有未提交的改动（有就先收成 WIP、推上、拉回，再核）；
#   ③ 本轮推回的退出码是 0（runner 留在 push.rc 的；这一轮自己推过就看这一轮的）。
# 任一不过：不删远程工作目录、占用标保留、打恢复命令、返回 1。调用方拿到 0 以后才许删目录（destroy files）、释放占用、报成功。
# ── 远程那头删东西以前先验，只此一段（GUARD 嵌进每条要删东西的远程脚本，在远程的 bash 里跑）：宁可漏删不可错删 ──
# okname <活名>：活名合规。facroot <绝对路径>：只认 ~/fac/out/<活名>、~/fac/work/<活名> 这两种（活名那一级下面不再有路径），家目录非空、不是 /，
#   而且软链接解开以后还在 ~/fac 里面（是跳出去的软链接就不删）。rmtmp <结果目录> <活名>：这件活的临时目录。busy、recent：扫残留时问“有人在用吗、最近动过吗”
IFS= read -r -d '' GUARD <<'EOG' || :
okname() { case "$1" in ''|.*|*/*|*..*|-*|*' '*|*$'\t'*) return 1;; esac; return 0; }   # 和 fac 的 okjob 同一条，另加：带空格、制表的不算活名（拼进远程脚本、挨个删时不跟这种名字）
facroot() {
  local rel p real hf
  [ -n "${HOME:-}" ] && [ "$HOME" != / ] || return 1
  hf="$(cd "$HOME/fac" 2>/dev/null && pwd -P)" || return 1
  rel="${1#"$HOME"/}"; case "$rel" in fac/out/*|fac/work/*) ;; *) return 1;; esac
  case "${rel#*/*/}" in ''|*/*) return 1;; esac
  p="$1"; while [ ! -e "$p" ] && [ ! -L "$p" ]; do p="${p%/*}"; done   # 这一级还不在了（上一步已经删的）：从最近的在的那一级往上查
  real="$(cd "$p" 2>/dev/null && pwd -P)" || return 1
  case "$real/" in "$hf"/*) return 0;; esac
  return 1
}
rmtmp() {
  local o="$1" t=""
  [ ! -L "$o/tmp" ] && rm -rf "$o/tmp"
  if [ -f "$o/tmpdir" ]; then
    read -r t < "$o/tmpdir"
    case "$t" in "/tmp/fac-$(id -u)/$2") [ ! -L "$t" ] && rm -rf "$t";; esac   # 短临时目录只认这一种写法
    rm -f "$o/tmpdir"
  fi
  return 0
}
rmjob() {
  local p
  for p in "$HOME/fac/out/$JOB" "$HOME/fac/work/$JOB"; do
    [ -e "$p" ] || [ -L "$p" ] || continue
    if ! facroot "$p"; then echo "不删 ${p}：不是 ~/fac/out/<活名>、~/fac/work/<活名> 这一种，或是跳出去的软链接" >&2; return 3; fi
    rm -rf "$p"
  done
  return 0
}
inuse() { case " $SKIP " in *" $1 "*) return 0;; esac; return 1; }
busy() {
  local o="$1" w="$2" c t
  if [ -f "$o/worker.pid" ] && read -r pid < "$o/worker.pid" 2>/dev/null && [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null; then echo "工人进程 ${pid} 还在"; return 0; fi
  if [ -d /proc ]; then
    for c in /proc/[0-9]*/cwd; do
      t="$(readlink "$c" 2>/dev/null)" || continue
      case "$t" in "$o"|"$o"/*|"$w"|"$w"/*) echo "有进程的工作目录在里面（${c#/proc/}）"; return 0;; esac
    done
  fi
  return 1
}
touched() { local n; n="$(find "$1" -type f -mtime "-$KEEP" -print 2>/dev/null | head -1)"; [ -n "$n" ]; }
fresh_ref() { local n; n="$(find "$1" -mtime "-$KEEP" -print 2>/dev/null | head -1)"; [ -n "$n" ]; }
sweep_dirs() {
  local d p n o w why st br bare bh
  for d in "$HOME/fac/out" "$HOME/fac/work"; do
    [ -d "$d" ] && [ ! -L "$d" ] || continue
    for p in "$d"/*; do
      [ -e "$p" ] || [ -L "$p" ] || continue
      n="${p##*/}"
      if ! okname "$n"; then echo "留 ${n}：名字不像活名"; continue; fi
      o="$HOME/fac/out/$n"; w="$HOME/fac/work/$n"
      if [ "$d" = "$HOME/fac/work" ] && [ -e "$o" ]; then continue; fi   # 结果目录还在的，out 那一轮按一对核过、说过了
      if [ -L "$o" ] || [ -L "$w" ] || { [ -e "$o" ] && ! facroot "$o"; } || { [ -e "$w" ] && ! facroot "$w"; }; then echo "留 ${n}：目录是软链接或不在 ~/fac 下"; continue; fi
      [ "$n" = "$JOB" ] && continue   # 这次要派的活自己：不算残留，不用说
      if inuse "$n"; then echo "留 ${n}：主控机上有它的占用登记（在用，或待恢复）"; continue; fi
      if why="$(busy "$o" "$w")"; then echo "留 ${n}：$why"; continue; fi
      if touched "$o" || touched "$w"; then echo "留 ${n}：${KEEP} 天内动过"; continue; fi
      if [ -e "$w" ]; then
        if [ ! -d "$w/.git" ]; then echo "留 ${n}：工作目录不是 git 克隆，看不出东西回来没有"; continue; fi
        if ! st="$(GIT_OPTIONAL_LOCKS=0 git -C "$w" status --porcelain --untracked-files=all 2>/dev/null)"; then echo "留 ${n}：看不出工作目录干不干净"; continue; fi
        if [ -n "$(printf '%s\n' "$st" | grep -v '^..._ref/')" ]; then echo "留 ${n}：工作目录有没提交的改动"; continue; fi
        br="$(git -C "$w" symbolic-ref -q --short HEAD 2>/dev/null)"; bare="$(git -C "$w" remote get-url origin 2>/dev/null)"
        bh=""; if [ -n "$br" ] && [ -n "$bare" ]; then bh="$(git --git-dir="$bare" rev-parse -q --verify "refs/heads/$br" 2>/dev/null)"; fi
        if [ -z "$bh" ] || ! git -C "$w" merge-base --is-ancestor HEAD "$bh" 2>/dev/null; then echo "留 ${n}：工作目录的提交没推上裸仓库（或看不出）"; continue; fi
      fi
      rm -rf "$o" "$w" && echo "删 ${n}"
    done
  done
}
sweep_mat() {
  local b f name sha
  b="$HOME/fac/$PROJECT.git"; [ -d "$b/refs/heads/fac" ] || return 0
  for f in "$b"/refs/heads/fac/mat-*; do
    [ -f "$f" ] || continue
    fresh_ref "$f" && continue
    name="fac/${f##*/}"; sha="$(git --git-dir="$b" rev-parse -q --verify "refs/heads/$name" 2>/dev/null)"; [ -n "$sha" ] || continue
    if git --git-dir="$b" update-ref -d "refs/heads/$name" "$sha" 2>/dev/null; then echo "删材料分支 ${name}"; else echo "留材料分支 ${name}：删的时候分支头变了，没删"; fi
  done
  return 0
}
sweep_branch_list() {
  local b f br sha w has
  b="$HOME/fac/$PROJECT.git"; [ -d "$b/refs/heads" ] || return 0
  while IFS= read -r f; do
    br="${f#"$b/refs/heads/"}"
    case "$br" in main|fac/mat-*|-*|*' '*|*$'\t'*) continue;; esac
    fresh_ref "$f" && continue
    sha="$(git --git-dir="$b" rev-parse -q --verify "refs/heads/$br" 2>/dev/null)"; [ -n "$sha" ] || continue
    has=""; for w in "$HOME"/fac/work/*; do [ -e "$w" ] || continue; [ "$(git -C "$w" symbolic-ref -q --short HEAD 2>/dev/null)" = "$br" ] && has=1; done
    if [ -n "$has" ]; then echo "留分支 ${br}：还有工作目录在它上面"; continue; fi
    if grep -qsFx "BRANCH=$br" "$HOME"/fac/out/*/run.env 2>/dev/null; then echo "留分支 ${br}：还有结果目录记着它"; continue; fi
    printf 'CAND\t%s\t%s\n' "$br" "$sha"
  done < <(find "$b/refs/heads" -type f 2>/dev/null)
  return 0
}
sweep_branch_delete() {
  local b br sha
  b="$HOME/fac/$PROJECT.git"
  printf '%s\n' "$LIST" | while IFS=$'\t' read -r br sha; do
    [ -n "$br" ] || continue
    if git --git-dir="$b" update-ref -d "refs/heads/$br" "$sha" 2>/dev/null; then echo "删分支 ${br}（提交 ${sha} 主控机仓库里有）"; else echo "留分支 ${br}：删的时候分支头变了，没删"; fi
  done
  return 0
}
EOG
# 派工前顺手扫这台远程机（说明见文件头）。候选分支的提交在不在主控机仓库里，回到主控机核了再删
remote_sweep() {
  local busyjobs skip out="" cands="" say del br sha
  busyjobs="$(python3 - "$HERE/.." "${FAC_PLACE:-}" "$CONN0" 2>/dev/null <<'PYBUSY'
import sys; sys.path.insert(0, sys.argv[1]); import placing
place, conn = sys.argv[2], sys.argv[3]
print(" ".join(sorted({str(x.get("job") or "") for x in placing.active_leases(placing.read_leases())
                       if x.get("job") and ((place and x.get("place") == place) or (conn and x.get("conn") == conn))})))
PYBUSY
)"
  skip="$JOB $busyjobs"
  out="$(rsh "$(printf '%s\n' "$GUARD" "KEEP=$KEEP" "JOB=$(q "$JOB")" "PROJECT=$(q "$PROJECT")" "SKIP=$(q "$skip")" sweep_dirs sweep_mat sweep_branch_list)" 2>/dev/null)" || { echo "顺手扫 $H 没扫成（$(twhy "$?" "$T_SSH")），不影响派工" >&2; return 0; }
  while IFS=$'\t' read -r _ br sha; do [ -n "$br" ] && git -C "$ROOT" cat-file -e "${sha}^{commit}" 2>/dev/null && cands+="$br	$sha"$'\n'; done <<<"$out"
  if [ -n "$cands" ]; then   # 先拼好脚本再调（嵌在 out+= 的命令替换里，自检环境下曾拼出空的 LIST）
    del="$(rsh "$(printf '%s\n' "$GUARD" "PROJECT=$(q "$PROJECT")" "LIST=$(q "$cands")" sweep_branch_delete)" 2>/dev/null)"
    out+=$'\n'"$del"
  fi
  say="$(printf '%s\n' "$out" | grep -v '^CAND' | grep . | sed "s/^/远程 ${H} 残留：/")"
  [ -n "$say" ] || return 0
  { printf '%s\n' "$say" > "$OUT/remote-sweep.txt"; } 2>/dev/null; printf '%s\n' "$say" >&2
}
hold_lease() { [ -z "${FAC_LEASE_FILE:-}" ] || [ ! -e "$FAC_LEASE_FILE" ] || python3 "$HERE/../placing.py" hold --path "$FAC_LEASE_FILE" --why "$1" --wt "$WT" --tmo "$TMO" --role "$ROLE" >/dev/null 2>&1 || :; }
lsremote() { local f; f="$(mktemp)"; xfer git ls-remote "$H:$BARE" "refs/heads/$1" > "$f" 2>/dev/null; lsrc=$?; rhead="$(awk 'NR==1{print $1}' "$f")"; rm -f "$f"; }
# 取回本机：取下来能快进就并进本机分支；拉不回返回非 0，原因写在 pbwhy。不动远程
pull_back() {
  pbwhy=""
  xfer git -C "$WT" fetch -q "$H:$BARE" "refs/heads/$1" 2>/dev/null || { pbwhy="取回远程分支失败（$(twhy "$?" "$T_XFER")）"; return 1; }
  git -C "$WT" cat-file -e "$2^{commit}" 2>/dev/null || { pbwhy="远程提交 $2 没取回本机"; return 1; }
  git -C "$WT" merge -q --ff-only "$2" 2>/dev/null && return 0
  git -C "$WT" update-ref "refs/fac/$JOB" "$2" 2>/dev/null; pbwhy="取回的提交不能快进（本机分支和它分叉了），留在 refs/fac/$JOB"; return 1
}
# 远程工作目录此刻的样子：头的提交号、没进提交的东西（_ref/ 不进提交，不算）、runner 留的 push.rc；目录不在打 FAC_RW=missing。
# 连不上、问不出返回非 0：看不清不等于干净
rstate() {
  local o; rwt=""; rdirty=""; pushrc=""; rwmiss=""
  o="$(rsh "if [ -d \"\$HOME/$RW\" ]; then cd \"\$HOME/$RW\" 2>/dev/null || exit 3; printf 'FAC_RWT=%s\n' \"\$(git rev-parse HEAD 2>/dev/null)\"; GIT_OPTIONAL_LOCKS=0 git status --short --untracked-files=all 2>/dev/null | sed 's/^/FAC_DIRTY:/'; else echo FAC_RW=missing; fi
[ -f \"\$HOME/$ROUT/push.rc\" ] && printf 'FAC_PUSHRC=%s\n' \"\$(cat \"\$HOME/$ROUT/push.rc\")\"; exit 0" 2>/dev/null)" || return 1
  rwt="$(printf '%s\n' "$o" | sed -n 's/^FAC_RWT=//p' | tail -1)"
  rdirty="$(printf '%s\n' "$o" | sed -n 's/^FAC_DIRTY://p' | grep -v '^..._ref/')"
  pushrc="$(printf '%s\n' "$o" | sed -n 's/^FAC_PUSHRC=//p' | tail -1)"
  [ -z "$(printf '%s\n' "$o" | sed -n '/^FAC_RW=missing$/p')" ] || rwmiss=1
}
# settle 判“不能丢”后的四件事里对外的那两件：说清原因、打恢复命令（不删目录由调用方拿返回码管，占用在 settle_fail 里标）
settle_fail() {
  if [ "$SETTLE_MODE" = push ]; then echo "重派保护：$1；远程工作目录保留在 $H:~/${RW}。先拉回核对再重派，不能强推盖掉" >&2
  else echo "拉回失败：$1。远程提交号：${rhead:-取不到}；远程路径：$H:~/${RW}。远程工作目录保留。重连后一条命令拉回：" >&2; fi
  hold_lease "$1"; recovery_cmd
}
# settle <pull|push>：pull 是收尾和恢复，推回带 -f（和 runner、WIP 一样）；push 是重派前，推回不带 -f（推不上就是分叉，停下）
settle() {
  local mode="${1:-pull}" br pflag="-f" wipscript head0="" why
  SETTLE_MODE="$mode"; [ "$mode" = push ] && pflag=""
  br="$(git -C "$WT" rev-parse --abbrev-ref HEAD)"
  rstate || { settle_fail "看不清远程工作目录（$(twhy "$?" "$T_SSH")）"; return 1; }
  [ -n "$rwmiss" ] || [ -n "$rwt" ] || { settle_fail "取不到远程工作目录的头"; return 1; }   # 目录不在没什么可核；在却取不到头才算看不清
  # ③ runner 的推回没成：远程工作目录里有没到裸仓库的提交。只有带 WIP 的那一轮（被掐断的收尾、恢复命令）重推；别的轮次直接判不能丢
  if [ -n "$pushrc" ] && [ "$pushrc" != 0 ] && [ "${FAC_SAVE_WIP:-0}" != 1 ]; then
    settle_fail "runner 的提交推不上远程裸仓库（push.rc=${pushrc}），远程工作目录的头 ${rwt:-取不到} 还没回本机"; return 1
  fi
  lsremote "$br"
  [ "$lsrc" = 0 ] || { settle_fail "取不到远程分支头（$(twhy "$lsrc" "$T_XFER")），看不清远程有什么，不强推"; return 1; }
  # ② 没进提交的先收成 WIP 并推上；头比裸仓库新的（runner 没来得及推）、带 WIP 的那一轮，也在这里推回
  if [ -n "$rwt" ] && { [ -n "$rdirty" ] || [ "$rwt" != "$rhead" ] || [ "${FAC_SAVE_WIP:-0}" = 1 ]; }; then
    IFS= read -r -d '' wipscript <<EOS || :   # 不把 cat 的 here-doc 套进命令替换：bash 3.2 在那里碰到 case 的 ) 会当成括号结束
set -e
cd "\$HOME/$RW"
out="\$HOME/$ROUT/o"
mkdir -p "\$out"
GIT_OPTIONAL_LOCKS=0 git status --short > "\$out/fac-wip-status.txt" 2>/dev/null || :
{ git diff --stat 2>/dev/null; git diff --cached --stat 2>/dev/null; } > "\$out/fac-wip-diffstat.txt"
before=\$(git rev-parse HEAD)
git add -A
git reset -q -- _ref/ 2>/dev/null || :
if git diff --cached --quiet 2>/dev/null; then : > "\$out/fac-wip.sha"
else git commit -q -m "fac 在被掐断时替工人保存：$JOB" >/dev/null; fi
after=\$(git rev-parse HEAD)
[ "\$after" != "\$before" ] && printf '%s\n' "\$after" > "\$out/fac-wip.sha"
git log -5 --oneline > "\$out/fac-wip-log.txt" 2>/dev/null || :
if git push -q $pflag origin "HEAD:refs/heads/$br" 2>/dev/null; then rm -f "\$HOME/$ROUT/push.rc"
else rc=\$?; echo "\$rc" > "\$HOME/$ROUT/push.rc"; echo "WIP 提交推不上远程裸仓库（rc=\${rc}），算拉回失败" >&2; fi
exit 0
EOS
    rsh "$wipscript" || { settle_fail "被掐断的改动没能收成 WIP 或推不上"; return 1; }
    rstate || { settle_fail "收完 WIP 看不清远程工作目录（$(twhy "$?" "$T_SSH")）"; return 1; }
  fi
  # ③ 这一轮自己推过：退出码不是 0 就不过。② 收完 WIP 远程工作目录必须干净
  if [ -n "$pushrc" ] && [ "$pushrc" != 0 ]; then settle_fail "WIP 提交推不上远程裸仓库（rc=${pushrc}），算拉回失败"; return 1; fi
  if [ -n "$rdirty" ]; then settle_fail "远程工作目录还有没进提交的东西：$(printf '%s\n' "$rdirty" | head -3 | tr '\n' ' ')"; return 1; fi
  # ① 按提交号核：远程工作目录的头就是裸仓库的头（没留在远程），且已在本机仓库（能快进就并进本机分支）
  lsremote "$br"
  if [ "$lsrc" != 0 ] || { [ -z "$rhead" ] && [ "$mode" != push ]; }; then settle_fail "取不到远程分支头（$(twhy "$lsrc" "$T_XFER")）"; return 1; fi
  [ -z "$rwt" ] || [ "$rwt" = "$rhead" ] || { settle_fail "远程工作目录的头 $rwt 没能推上裸仓库（分支头 ${rhead:-取不到}）"; return 1; }
  head0="$(git -C "$WT" rev-parse HEAD)"
  if [ -n "$rhead" ] && ! git -C "$WT" merge-base --is-ancestor "$rhead" HEAD 2>/dev/null; then
    pull_back "$br" "$rhead" || { settle_fail "远程提交 $rhead 不在本机分支 $br 里，没能拉回：${pbwhy}"; return 1; }
    [ "$mode" != push ] || echo "重派保护：远程分支头 $rhead 还没回本机，已先拉回并进 $br" >&2
  fi
  return 0
}
case "$act" in
probe)
  python3 - "$HERE/.." "$H" "$SSHX" <<'PYPROBE'
import sys
sys.path.insert(0,sys.argv[1])
import places
rc,out=places.rsh(sys.argv[2],places.PROBE_SH,ssh_opts=sys.argv[3].split())
sys.stdout.write(out)
sys.exit(0 if rc==0 and places.parse_probe(out) else 1)
PYPROBE
  ;;
push)
  BRANCH="$(git -C "$WT" rev-parse --abbrev-ref HEAD)"
  rsh "set -e
mkdir -p $(q "$KIT") $(q "$ROUT/o") $(q "$ROUT/notes") $(q "$(dirname "$RW")")
[ -d $(q "$BARE") ] || git init -q --bare $(q "$BARE")" || exit 1
  # 重派同名活先把远程旧状态看清楚。下面要 -f 推、start 要删远程工作目录重新克隆：远程那份能不能丢只问 settle
  # （拉得回就先拉回本机再派，拉不回就停下报出来，绝不让 -f 把它盖掉）。不过时输出以“重派保护：”开头（fac run 认它：不释放占用、不冷却、不换处）
  SETTLE_MODE=push; settle push || exit 1
  remote_sweep
  EP="${FAC_ENGINE_SCRIPT:-$HERE/../engines/$ENG}"
  [ -x "$EP" ] || { echo "没有工人启动脚本：$EP" >&2; exit 1; }
  EPDIR="$(rdir "$EP")"
  # kit 只用自己的副本：引擎脚本所在目录整个推过去，副本里写死的主控机绝对路径改写成远程 kit 路径
  kittmp="$(mktemp -d)"; trap 'rm -rf "$kittmp"' EXIT
  cp -r "$EPDIR/." "$kittmp/" 2>/dev/null || cp "$EP" "$kittmp/"
  EPLOG="$(cd "$(dirname "$EP")" && pwd)"   # 没解开符号链接的写法：macOS 的临时目录在 /var → /private/var，脚本里写的是这一种
  python3 - "$EPDIR" "\$HOME/$KIT" "$kittmp" "$ENG" "$EPLOG" <<'PYREW' || { echo "kit 清单收集失败，push 停下" >&2; exit 1; }
import os,sys,re,shutil
src,dst=sys.argv[1],sys.argv[2]
kitdir=sys.argv[3]
eng=sys.argv[4]
home=os.path.expanduser("~")
homeform=re.compile(r"^\$\{?HOME\}?/")
def dirsize(d):
    tot=0
    for dp,ds,fs in os.walk(d, followlinks=False):
        for ff in fs:
            try: tot+=os.lstat(os.path.join(dp,ff)).st_size
            except OSError: pass
    return tot
def resolve(w):
    if w.startswith("~/"): return os.path.join(home,w[2:])
    if homeform.match(w): return homeform.sub(home+"/",w)
    return w
# 显式清单 <引擎>.kit（启动脚本旁边）：每行一个要带上的目录或文件，允许 $HOME/ 开头，# 注释和空行忽略。
# 清单之外的路径一律不碰、不改写：登录态目录、运行时缓存是远程机自己那份的事，扫描分不清，不许猜。
manifest=os.path.join(src,eng+".kit")
items=[]
if os.path.isfile(manifest):
    for line in open(manifest,encoding="utf-8"):
        line=line.split("#",1)[0].strip()
        if line: items.append(line)
refd={}
for w in items:
    if w in ("~","$HOME","${HOME}"):   # 光杆的 ~、$HOME 不带斜杠，resolve 认不出来，得先拦：整个 HOME 不让进 kit
        print("清单项 %s 是整个 HOME，不能进 kit；要写 ${HOME}/<子目录>"%w,file=sys.stderr); sys.exit(3)
    real=resolve(w)
    if os.path.islink(real):
        print("清单项 %s 是符号链接，不跟；要写它指的真正路径"%w,file=sys.stderr); sys.exit(3)
    if not os.path.exists(real):
        print("清单项 %s 在主控机上不存在"%w,file=sys.stderr); sys.exit(3)
    if os.path.realpath(real) in (os.path.realpath(home),"/"):
        print("清单项 %s 是整个 HOME 或根目录，不能进 kit"%w,file=sys.stderr); sys.exit(3)
    sub="refs%d"%len(refd)
    target=os.path.join(kitdir,sub)
    if os.path.isdir(real):
        sz=dirsize(real)
        if sz>50*1024*1024:
            print("清单项 %s 有 %dM，超过 50M 上限，不能进 kit"%(w,sz//1048576),file=sys.stderr); sys.exit(3)
        try: shutil.copytree(real,target,symlinks=True)
        except OSError as e:
            print("清单项 %s 拷不进 kit：%s"%(w,e),file=sys.stderr); sys.exit(3)
        refd[w]=(sub,"")
    else:
        os.makedirs(target,exist_ok=True)
        shutil.copy2(real,os.path.join(target,os.path.basename(real)),follow_symlinks=False)
        refd[w]=(sub,os.path.basename(real))
# 改写：启动脚本和拷过去的文件里，对清单项的引用（绝对路径、$HOME/、${HOME}/ 三种写法）改成远程 kit 路径；清单之外的一律不碰
def forms(real):
    out=[real]
    if real.startswith(home+"/"):
        out.append("$HOME/"+real[len(home)+1:])
        out.append("${HOME}/"+real[len(home)+1:])
    return out
rew=[]
for w,(sub,bn) in refd.items():
    real=resolve(w)
    base="%s/%s"%(dst,sub)
    if bn: base=base+"/"+bn
    for f in forms(real):
        rew.append((f,base))
rew.sort(key=lambda r:-len(r[0]))
for dp,ds,fs in os.walk(kitdir):
    for fn in fs:
        p=os.path.join(dp,fn)
        if os.path.islink(p): continue   # 链接不改写：open(w) 会跟到主控机原文件
        try: x=open(p,encoding="utf-8").read()
        except (UnicodeDecodeError,OSError): continue
        changed=False
        for a,b in rew:
            if a in x: x=x.replace(a,b); changed=True
        for s_ in sorted({src, sys.argv[5] if len(sys.argv)>5 else src}, key=len, reverse=True):
            if s_ in x:
                x=x.replace(s_,dst); changed=True
        if changed: open(p,"w",encoding="utf-8").write(x)
PYREW
  # 整份 kit 先在本地凑齐：启动脚本那份副本（engine）、它目录里的东西、清单带的、runner、fac-path.sh、compat（macOS 没有 timeout：启动脚本的 --probe、
  # runner 起工人时照写的 timeout 在 kit 里找系统没有的，走这份）。推到远程的临时目录，
  # 检查能执行了再整体换名：别人要么看到旧的一份、要么看到新的一份，看不到半份。两件同时往同一处推，各推各的临时目录，换名那一步加锁，谁也不嵌进谁、
  # 谁也不盖谁（下面 swap 里）
  { [ -f "$kittmp/engine" ] || cp "$kittmp/$(basename "$EP")" "$kittmp/engine"; } && cp "$HERE/remote-runner.sh" "$kittmp/runner" && cp "$HERE/../engines/fac-path.sh" "$kittmp/fac-path.sh" && mkdir -p "$kittmp/compat" && cp -r "$HERE/../compat/." "$kittmp/compat/" || { echo "kit 凑不齐，push 停下" >&2; exit 1; }
  ktmp="$KIT.new.$$"
  xfer rsync -a "$kittmp/" "$H:$ktmp/" || { rm -rf "$kittmp"; exit 1; }
  rm -rf "$kittmp"
  # 换 kit 加锁（mkdir 锁目录，原子）：两件挤在“旧 kit 已移走、新 kit 未落位”的窗口时，mv 的目标已是目录，不失败（rc=0）而是把源嵌进去（k/t），
  # 留下 zcode.new.*、后到的那份没生效。拿不到锁就等，最多 FAC_KIT_LOCK_WAIT（缺省 60）秒，超时报错退非零；锁在退出时释放。
  # 陈旧锁：拿锁和放锁之间远程 bash 被杀（ssh 断、机器重启），锁目录留下，以前之后每次 push 都等到头报错。现在拿到锁的在锁目录里留 owner（pid 和拿锁的纪秒），
  # 等锁的发现持锁的 pid 在这台机器上已经不在、或者锁超过 10 分钟，就当陈旧的拆掉再拿（留一行日志）。
  # 换名前目标还在就先挪开，挪不开、换不上名都报错退出（换不上把旧的挪回原处），哪一步失败都不留临时目录
  IFS= read -r -d '' swap <<EOSS || :   # 不把 cat 的 here-doc 套进命令替换：bash 3.2 在那里碰到 case 的 ) 会当成括号结束
set -e
t="\$HOME/$ktmp"; k="\$HOME/$KIT"; old="\$k.old.\$\$"; lock="\$k.lock"; maxwait="\${FAC_KIT_LOCK_WAIT:-60}"; begun=\$(date +%s); stale_after=600
# stale <pid> <拿锁的纪秒>：pid 在这台机器上已经不在，或者锁拿了 stale_after 秒还没放。两个数缺一个、不是数字的不当陈旧；判断写进 why
stale() {
  pid="\${1:-}"; at="\${2:-}"; [ -n "\$pid" ] && [ -n "\$at" ] || return 1
  case "\$pid\$at" in *[!0-9]*) return 1;; esac
  kill -0 "\$pid" 2>/dev/null || { why="持锁的 pid 在这台机器上已经不在"; return 0; }
  age=\$(( \$(date +%s) - at )); [ "\$age" -ge "\$stale_after" ] && { why="拿了 \${age} 秒还没放"; return 0; }
  return 1
}
until mkdir "\$lock" 2>/dev/null; do
  if [ -f "\$lock/owner" ] && read -r pid at < "\$lock/owner" && stale "\$pid" "\$at"; then
    # 拆以前先把锁目录改名挪开：改名是原子的，同时发现陈旧的几方只有一方挪得动；挪开以后核一遍还是刚才那个持锁者才删，
    # 换了人（别的一方刚拆掉、刚拿上）就原样挪回去
    gone="\$lock.gone.\$\$"
    if mv "\$lock" "\$gone" 2>/dev/null; then
      if read -r p2 a2 < "\$gone/owner" 2>/dev/null && [ "\$p2" = "\$pid" ] && [ "\$a2" = "\$at" ]; then
        echo "换 kit 的锁 \$lock 是陈旧的（\${why}：pid \${pid}）：拆掉重拿" >&2; rm -rf "\$gone"
      elif [ ! -e "\$lock" ]; then mv "\$gone" "\$lock"
      else rm -rf "\$gone"; fi
    fi
    continue
  fi
  [ \$(( \$(date +%s) - begun )) -lt "\$maxwait" ] || { echo "等另一件换 kit 的锁超过 \${maxwait} 秒：\$lock 还在（持锁的 pid 还在、锁不满 \${stale_after} 秒，当它是活的）。换 kit 被打断留下的陈旧锁会自己拆掉；一直这样是有一件 push 卡在换 kit 里，确认以后删掉这个目录再推" >&2; rm -rf "\$t"; exit 1; }
  sleep 0.2
done
echo "\$\$ \$(date +%s)" > "\$lock/owner"
# 放锁只放自己那份（owner 里的 pid 是自己）：锁已经被别的一方拆掉重拿的，不动人家的
trap 'read -r pid _ < "\$lock/owner" 2>/dev/null && [ "\$pid" = "\$\$" ] && rm -rf "\$lock"; :' EXIT
[ -x "\$t/engine" ] || { echo "kit 里没有能执行的 engine：启动脚本引用的主控机路径没进 kit" >&2; rm -rf "\$t"; exit 1; }
if [ -e "\$k" ] || [ -L "\$k" ]; then mv "\$k" "\$old" || { echo "旧的 kit 挪不开：\$k → \$old" >&2; rm -rf "\$t"; exit 1; }; fi
mv "\$t" "\$k" || { echo "新 kit 换不上名：\$t → \${k}，旧的挪回原处" >&2; mv "\$old" "\$k" 2>/dev/null || :; rm -rf "\$t"; exit 1; }
rm -rf "\$old"
EOSS
  rsh "$swap" || exit 1
  xfer rsync -a "$HERE/../note.sh" "$H:$ROUT/notes/note.sh" || exit 1
  [ -d "${FAC_NOTE_DIR:-}" ] && xfer rsync -a "$FAC_NOTE_DIR/" "$H:$ROUT/notes/" 2>/dev/null || :
  xfer rsync -a "$BRIEF" "$H:$ROUT/brief.run.md" || exit 1
  refs=("HEAD:refs/heads/$BRANCH")
  git -C "$WT" rev-parse -q --verify "refs/remotes/origin/$BASE" >/dev/null && refs+=("refs/remotes/origin/$BASE:refs/heads/main")
  xfer git -C "$WT" push -q -f "$H:$BARE" "${refs[@]}" || exit 1
  rsh "touch $(q "$ROUT/pushed")" || exit 1 ;;
prepare)
  # 工人命令怎么找只写在一处：kit 里那份 fac-path.sh（fac_path cli：~/.local/bin 加工具目录下的 */bin，按远程自己的 FAC_TOOLS_DIR），和机器探测、远程 runner 是同一份。
  # 别处再写一遍就是第二份 PATH：工人 CLI 只装在工具目录下时，机器探测说有、这里却说缺
  rsh ". \"\$HOME/$(q "$KIT")/fac-path.sh\"; fac_path cli; command -v $(q "$ENG") >/dev/null" || { echo "远程缺工人命令：$ENG" >&2; exit 1; }
  EP2="${FAC_ENGINE_SCRIPT:-$HERE/../engines/$ENG}"
  grep -q -- '--probe' "$EP2" 2>/dev/null || exit 0   # 启动脚本没实现 --probe 的没什么可探（要构建工具的活选场所时已经不放远程）
  FAC_BOX_KIT="$KIT" FAC_BOX_ENGINE="$ENG" FAC_NEED_TOOLS="${FAC_NEED_TOOLS:-}" python3 - "$HERE/.." "$H" "$SSHX" <<'PYBOX'
import json, os, shlex, sys
sys.path.insert(0, sys.argv[1])
import places
kit, eng = os.environ["FAC_BOX_KIT"], os.environ["FAC_BOX_ENGINE"]
need = [t for t in os.environ.get("FAC_NEED_TOOLS", "").split() if t]
# 远程那边：PATH、工具目录按 kit 里那份 fac-path.sh 算（fac_path cli，和 runner 给工人的是同一条；远程自己的 FAC_TOOLS_DIR），先打一行有效值，再叫启动脚本的 --probe（它自己 20 秒封顶）
qkit = shlex.quote(kit)   # kit 路径不带空格和引号（fac/kit/<工人>）；下面用拼的，$HOME 要留在远程展开
script = '. "$HOME/' + qkit + '/fac-path.sh"; fac_path cli\n' + places.TOOLS_ENC_SH   # 有效值百分号编码（带空格的路径不切断这一行），和机器探测的 tools= 同一段
script += 'printf \'FACBOXDIR tools=%s\\n\' "$(fac_tools_enc "$FAC_TOOLS_DIR")"\n'
script += 'bash "$HOME/' + qkit + '/engine" --probe ' + shlex.quote(places.BOX_SH)
rc, out = places.rsh(sys.argv[2], script, timeout=places.BOX_TIMEOUT + 10, ssh_opts=sys.argv[3].split())
facts = places.parse_marked(out, places.BOX_MARK)
res = {"state": "ok" if rc == 0 and facts else "fail", "rc": rc, "facts": {k: facts[k] for k in places.TOOL_KEYS if k in facts} if facts else {},
       "tools": places.tools_unquote((places.parse_marked(out, "FACBOXDIR") or {}).get("tools", ""))}
print(places.BOX_JSON_MARK + " " + json.dumps(res, ensure_ascii=False))
if res["state"] != "ok":
    print("远程 %s 的沙箱里看得到什么不知道，不放这件活：%s" % (eng, "--probe 超时" if rc in (124, -1) else "--probe 没跑起来（退出 %s）" % rc), file=sys.stderr)
    sys.exit(1)
lack = [t for t in need if res["facts"].get(places.fact_key(t)) != "ok"]   # 标签里的名换成事实里的键（python → python3），只从 places.fact_key 走
if lack:
    print("远程 %s 的沙箱里缺 %s：机器上有、工人看不到。工具放进那边的 FAC_TOOLS_DIR=%s 再派" % (eng, "、".join(lack), res["tools"]), file=sys.stderr)
    sys.exit(1)
PYBOX
  exit $? ;;
start)
  BRANCH="$(git -C "$WT" rev-parse --abbrev-ref HEAD)"; envs="$(envlines)"
  # 远程机多半没配署名，工人第一次提交报 Author identity unknown：把主控机作者工作树的 user.name、user.email（生效值）写进远程克隆的本地 config，不碰远程全局配置。
  # 主控机取不到的项不写，提示一行。值经 q 转义：引号、空格、中文原样过去
  idconf=""; idmiss=""
  git_name="$(git -C "$WT" config user.name 2>/dev/null)"; git_email="$(git -C "$WT" config user.email 2>/dev/null)"
  [ -n "$git_name" ] && idconf+="git -C \"\$HOME/\$RW\" config user.name $(q "$git_name")"$'\n' || idmiss="user.name"
  [ -n "$git_email" ] && idconf+="git -C \"\$HOME/\$RW\" config user.email $(q "$git_email")"$'\n' || idmiss="${idmiss:+${idmiss}、}user.email"
  [ -z "$idmiss" ] || echo "提示：主控机作者工作树没配提交署名（差 ${idmiss}），远程克隆没写这几项，远程工人提交会报 Author identity unknown 或自己猜一个：在作者工作树 git config 设好再派" >&2
  IFS= read -r -d '' script <<EOS || :   # 不把 cat 的 here-doc 套进命令替换：bash 3.2 在那里碰到 case 的 ) 会当成括号结束
set -e
$GUARD
$envs
out="\$HOME/\$ROUT"
rmtmp "\$out" $(q "$JOB")   # 上一轮留下的临时目录（同名活重派）先清掉
if [ -f "\$out/worker.pid" ] && kill -0 "\$(cat "\$out/worker.pid")" 2>/dev/null; then
  if [ -f "\$out/pushed" ] && [ "\$out/pushed" -nt "\$out/worker.pid" ]; then
    echo "上一轮的远端工人还在跑（pid \$(cat "\$out/worker.pid")），不悄悄接旧活：等它完再派，或 ssh 上去掐掉再派" >&2; exit 3
  fi
  echo running; exit 0
fi
rm -f "\$out/rc" "\$out/push.rc" "\$out/driver.log" "\$out/worker.pid"
rm -rf "\$HOME/\$RW"
git clone -q "\$HOME/fac/$PROJECT.git" "\$HOME/\$RW" -b "\$BRANCH"
$idconf
mkdir -p "\$HOME/\$RW/_tmp/notes"
ln -sfn "\$out/notes" "\$HOME/\$RW/_tmp/notes/\$JOB-\$ENG"
cat > "\$out/run.env" <<'EOFENV'
$envs
EOFENV
# 这件活的临时目录：~/fac/out/<活名>/tmp，活结束连结果目录一起删。路径超过 64 字节就放不下套接字了（上限 104 字节），换短的专属目录 /tmp/fac-<uid>/<活名>，路径登记在结果目录里
t="\$HOME/fac/out/$(q "$JOB")/tmp"
if [ "\${#t}" -gt 64 ]; then t="/tmp/fac-\$(id -u)/$(q "$JOB")"; mkdir -p "\${t%/*}"; printf '%s\n' "\$t" > "\$out/tmpdir"; fi
printf 'FAC_TMP=%s\n' "\$t" >> "\$out/run.env"
nohup bash "\$HOME/\$KIT/runner" "\$out" > "\$out/driver.log" 2>&1 < /dev/null &
echo \$! > "\$out/worker.pid"
echo started
EOS
  rsh "$script" ;;
poll)
  IFS= read -r -d '' script <<EOS || :   # 不把 cat 的 here-doc 套进命令替换：bash 3.2 在那里碰到 case 的 ) 会当成括号结束
out="\$HOME/$ROUT"
[ -s "\$out/heartbeat" ] && echo "hb \$(tail -1 "\$out/heartbeat")"
if [ -f "\$out/worker.pid" ] && kill -0 "\$(cat "\$out/worker.pid")" 2>/dev/null; then echo running
elif [ -f "\$out/rc" ]; then echo "done rc=\$(cat "\$out/rc")"
elif [ -f "\$out/worker.pid" ]; then echo missing
else echo missing; fi
EOS
  rsh "$script" || exit 10 ;;
pull)
  mkdir -p "$OUT"
  # ssh 主连接可能已经没了：插件通道先重接一次，再用带超时的真命令验活（不活就 -O exit 重建），后面的 rsync/git 才走得通
  [ -z "${FAC_PLACE_CONNECT:-}" ] || connect_channel >/dev/null 2>&1 || :
  mux_detect
  ensure_alive || { echo "拉回失败：远程提交号：取不到；远程路径：$H:~/${RW}。远程工作目录保留。重连后一条命令拉回：" >&2; hold_lease "拉回失败：连不上远程"; recovery_cmd; exit 1; }
  # 拉回失败：远程工作目录不删，占用标保留，打恢复命令（settle 判不过时也是这几件事，见 settle_fail）
  pull_fail() { echo "拉回失败：$1远程工作目录保留在 ${H}:~/${RW}。重连后一条命令拉回：" >&2; hold_lease "$1"; recovery_cmd; }
  pullrs "$H:$ROUT/o/" "$OUT/" || { rc=$?; pull_fail "（$(twhy "$rc" "$T_XFER")${PERR:+：$PERR}）远程输出没取回本机；"; exit 1; }
  if [ -d "${FAC_NOTE_DIR:-}" ]; then pullrs "$H:$ROUT/notes/" "$FAC_NOTE_DIR/" || { rc=$?; pull_fail "（$(twhy "$rc" "$T_XFER")${PERR:+：$PERR}）远程笔记没取回本机；"; exit 1; }; fi
  sshrun "$H" "cat $(q "$ROUT/rc") 2>/dev/null" > "$OUT/remote.rc" 2>/dev/null || :
  if rsh "[ -d \"\$HOME/$(q "$RW")/_tmp/evidence\" ]" >/dev/null 2>&1; then
    mkdir -p "$WT/_tmp/evidence" 2>/dev/null || :
    pullrs "$H:$RW/_tmp/evidence/" "$WT/_tmp/evidence/" || { rc=$?; pull_fail "（$(twhy "$rc" "$T_XFER")${PERR:+：$PERR}）远程证据没取回本机；"; exit 1; }
  fi
  sshrun "$H" "tail -c 2000 $(q "$ROUT/driver.log") 2>/dev/null" > "$OUT/driver-remote.log" 2>/dev/null || :
  # 远程这份能不能丢只问 settle：三样全核过才往下走（FAC_RECOVER 时删目录、释放占用；否则交给 fac run）。不过时它已经标保留占用、打了恢复命令
  SETTLE_MODE=pull; settle pull || exit 1
  # WIP 的记录（fac-wip.sha 等）是 settle 在远程写的，上面那次 rsync 之后才有：再取一次
  pullrs "$H:$ROUT/o/" "$OUT/" || { rc=$?; pull_fail "（$(twhy "$rc" "$T_XFER")${PERR:+：$PERR}）WIP 的记录没取回本机；"; exit 1; }
  if [ "${FAC_RECOVER:-0}" = 1 ]; then
    bash "$HERE/remote.sh" destroy files >/dev/null 2>&1 || { echo "提交已拉回，但远程工作目录没删掉；占用仍保留：$H:~/${RW}" >&2; exit 1; }
    [ -z "${FAC_LEASE_FILE:-}" ] || [ ! -e "$FAC_LEASE_FILE" ] || python3 "$HERE/../placing.py" release --path "$FAC_LEASE_FILE" >/dev/null 2>&1 || { echo "提交已拉回、远程目录已删，但占用登记没释放：$FAC_LEASE_FILE" >&2; exit 1; }
    echo "恢复完成：提交已回本机，远程工作目录已删，占用已释放"
  fi ;;
destroy)
  phase="${1:-all}"
  IFS= read -r -d '' stopscript <<EOS || :   # 不把 cat 的 here-doc 套进命令替换：bash 3.2 在那里碰到 case 的 ) 会当成括号结束
out="\$HOME/$ROUT"
[ -f "\$out/run.env" ] && . "\$out/run.env"
scanpids() {
  tok="\${FAC_RUN_TOKEN:-}"
  [ -n "\$tok" ] || return 0
  if [ -d /proc ]; then
    for envf in /proc/[0-9]*/environ; do
      [ -r "\$envf" ] || continue
      pid="\${envf%/environ}"; pid="\${pid#/proc/}"
      [ "\$(sed -n 's/.*) \\([^ ]*\\).*/\\1/p' "/proc/\$pid/stat" 2>/dev/null)" = Z ] && continue
      if tr '\\0' '\\n' < "\$envf" 2>/dev/null | grep -qxF "FAC_RUN_TOKEN=\$tok" 2>/dev/null; then printf '%s ' "\$pid"; fi
    done
  else
    ps eww -eo pid=,command= 2>/dev/null | awk -v prefix="FAC_RUN_TOKEN" -v val="\$tok" '{pid=\$1; sub(/^ *[0-9]+ +/,""); key=prefix "=" val; if (index(\$0,key)) printf "%s ",pid}'
  fi
}
pids="\$(scanpids)"
if [ -z "\$pids" ] && [ -f "\$out/worker.pid" ] && kill -0 "\$(cat "\$out/worker.pid")" 2>/dev/null; then pids="\$(cat "\$out/worker.pid")"; fi
printf '%s\n' "\$pids" > "\$out/stop.pids"
[ -n "\$pids" ] || exit 0
kill \$pids 2>/dev/null || :
i=0
while [ "\$i" -lt 5 ]; do
  left="\$(scanpids)"
  [ -z "\$left" ] && exit 0
  sleep 1
  i=\$((i+1))
done
kill -9 \$left 2>/dev/null || :
sleep 1
left="\$(scanpids)"
if [ -n "\$left" ]; then echo "还有本轮远程工人进程没停掉：\$left" >&2; exit 3; fi
EOS
  case "$phase" in
  stop) rsh "$stopscript" ;;
  # 只许在 settle 核过以后调（fac run 收尾、FAC_RECOVER 的 pull）：结果目录连临时目录、工作目录一起删，路径先由远程那头的 rmjob 验过
  files) rsh "$(printf '%s\n' "$GUARD" "JOB=$(q "$JOB")" rmjob)" ;;
  all) rsh "$stopscript" && rsh "$(printf '%s\n' "$GUARD" "JOB=$(q "$JOB")" rmjob)" ;;
  *) echo "用法：destroy [stop|files]" >&2; exit 2 ;;
  esac ;;
capabilities)
  echo "destroy-split wip-pull heartbeat" ;;
run)   # 兼容旧本机接法：完整跑一遍，仍不写 rc/cost
  "$0" push && "$0" prepare && "$0" start || exit $?
  while :; do line=$("$0" poll) || exit $?; case "$line" in done\ rc=*) rc=${line#done rc=}; "$0" pull; exit "$rc";; missing) "$0" pull; exit 76;; esac; sleep "${FAC_DRIVER_POLL:-5}"; done ;;
*) echo "用法：remote.sh probe|push|prepare|start|poll|pull|destroy|capabilities|run" >&2; exit 2 ;;
esac
