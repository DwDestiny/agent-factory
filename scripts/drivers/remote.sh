#!/usr/bin/env bash
# 远程打工机驱动，也接只带 connect 的场所插件（FAC_PLACE_CONNECT，通道由它备，ssh/rsync/git 都走它）。契约（fac run ↔ 七个动作，另可报 capabilities）：
# 输入只用环境变量：FAC_PLACE_CONN/FAC_HOST=ssh 名；FAC_JOB、FAC_ENGINE、FAC_ROLE、FAC_WORKTREE、FAC_BRIEF、FAC_OUT、FAC_TMO、FAC_BASE、FAC_PROJECT_ROOT、FAC_NOTE_DIR、FAC_ENGINE_SCRIPT；start 还带 FAC_RUN_TOKEN；手动恢复可用 FAC_RECOVER=1 和 FAC_LEASE_FILE。
# push/prepare/start 返回 0 才算这步成功；poll 查询成功时输出 running、done rc=N 或 missing（连不上退出 10）。“发出去才发现没派出去”写死为：poll 输出 done rc=75，并另有一行“没派出去：<原因>”。pull 取回输出、笔记、提交和 _tmp/evidence（验收活的起止负载由 runner 在远程那台记进 o/load.txt，随输出带回，主控机不替它读）；插件通道先重连一次；FAC_SAVE_WIP=1 时先把未提交改动收成 WIP（_ref/ 不进提交）并推上，WIP 推不上算拉回失败。pull 取回后由 settle（唯一出处）回答“远程这份能不能丢”：远程工作目录的 HEAD 按提交号已在本机仓库、没有未提交的改动（有就先收成 WIP 推上、拉回再核，不看这一轮有没有 FAC_SAVE_WIP）、本轮推回的退出码是 0（runner 留的 push.rc 不是 0 就判不能丢，只有带 WIP 的那一轮重推）；三样全过才许删目录（destroy files）、释放占用、报成功，任一不过就不删、占用标保留、打恢复命令、退出非 0。恢复命令一律带 FAC_SAVE_WIP=1，执行的也是 settle。push（重派前）同样先问 settle。超时变量只许 1 到 86400 的整数，0、负数、非整数报错退出。destroy 可分两步：destroy stop 先停工人（Linux 按 /proc/*/environ、macOS 用 ps eww 兜底，按 FAC_RUN_TOKEN 找整棵进程树，含脱组孙进程）并确认没了；destroy files 后删工作区。capabilities 有 destroy-split 表示实现了这两步；老驱动不实现时 fac 照旧先 pull 后一次 destroy。start 幂等只看 pid 文件：在跑才不重复启动，上一轮留下的 rc 不挡新一轮。start 把主控机作者工作树的 user.name、user.email 写进远程克隆的本地 config（取不到不写、提示一行）。kit 只用自己的副本：引擎目录整个推过去，主控机绝对路径改写成远程 kit 路径；要带上的外部目录或文件写在启动脚本旁边的 <引擎>.kit 清单里（每行一个），只拷清单列的进 kit/refsN 并改写引用，清单之外一律不碰。
# prepare 是闸（启动模型以前）：启动脚本实现了 --probe 的，在这家工人自己的沙箱里把工具真跑一遍，标准输出打一行
#   FACBOXJSON {…}（fac run 转手记进缓存，下一轮选场所用）；这件活明写要的工具（FAC_NEED_TOOLS，空格隔开）沙箱里缺、或探测没跑起来，退出非 0，fac run 冷却这处、换一处重选；
#   任务书点名的提交、分支（FAC_MATERIAL，都带提交号）push 一律推成裸仓库的 refs/heads/fac/mat-<提交号>（名字带提交号、各推各的，不带 -f、不推共用名：并发任务同一个叶名、分支在窗口期移动都盖不着别人），
#   工人要用的原名（origin/beta、某条本机分支）由 start 克隆以后在远程工作目录里按引用全名建本地引用（已有的不动）。prepare 在裸仓库里核这个名字指着那个提交，和沙箱探测同一次 --probe：缺了退出非 0，标准错误一行“材料缺：”、标准输出一行“FACMATSKIP 提交 x、分支 y”，
#   fac run 认它——材料的事不是机器的事，不冷却这处、这件活这一轮不再选它。插件自带的 driver 同样约定。不打这一行的驱动，要构建工具的活不当它能接。kit 整份先推到临时目录、检查能执行了再整体换名（换名加锁：内核锁，Linux 用 flock、没有 flock 命令的用 python3 的 fcntl，占锁的进程一退内核就放；最多等 FAC_KIT_LOCK_WAIT 秒，缺省 60）；kit 里带 compat（macOS 没有 timeout）poll 查询成功时输出一行 running、done rc=N 或 missing（连不上退出 10）；pull 取回输出、笔记、提交和 _tmp/evidence；destroy 清工作区。start 幂等只看 pid 文件：在跑才不重复启动，上一轮留下的 rc 不挡新一轮。start 把主控机作者工作树的 user.name、user.email 写进远程克隆的本地 config（取不到不写、提示一行）。kit 只用自己的副本：引擎目录整个推过去，主控机绝对路径改写成远程 kit 路径；要带上的外部目录或文件写在启动脚本旁边的 <引擎>.kit 清单里（每行一个），只拷清单列的进 kit/refsN 并改写引用，清单之外一律不碰。
# 驱动不写 out/rc、不写 cost.jsonl：fac run 主体统一写。机器名只在 ~/.config/factory 登记，脚本里不写死。 PATH 怎么补只写在一处：engines/fac-path.sh（随 kit 带过去）。
# #79：push 前远程旧副本与本机真正分叉（双方互不为祖先；远程严格领先本机 HEAD 不算分叉，走先拉回快进）、但远程分支头/工作目录头都已在本机可达引用里（HEAD、refs/backup/*、refs/fac/* 等的祖先，merge-base --is-ancestor 核实）且远程干净、无工人，
#   自动记一行日志（$OUT/old-copy.log）并先取回旧副本里另开的分支/tag/stash（refs/fac/<活名>-extra/）再安全重置旧工作目录继续推；真有本机没有的新提交或额外分支/tag/stash 取不回仍严格拦下并一次列出。inspect-old 查同一份状态（FAC_INSPECT_CLEAN=1 或旧名 FAC_OLD_CLEAN=1 时同样先取回再安全清掉）。
#   stop-job <活名>：复用 destroy stop 的进程树停止，再把远程未提交改动收成 WIP 并推回（WIP 没推回就不释放占用、报原因退出非 0）、把远程提交取回本机 refs/fac/<活名>、释放 FAC_LEASE_FILE，绝不清目录。
# #70：本机工作树有安全（非软链接、真路径在项目根里、经 guard_local、不含密钥）的 _ref/ 时，push 用 rsync 带到远程结果目录并同步进旧工作树（同步前在远程核目标与父路径不是软链接、真路径在预期目录内，软链接拒绝写入或删除），
#   start 克隆后把 _ref/ 放回工作树同名目录、写进远程 .git/info/exclude 并把文件设只读；pull 的 not_ref 继续把 _ref/ 当参考资料，不带进脏区。
# #43：prepare 探工人命令遇 SSH 断连/超时（退出 124、255）短退避重试一次，仍失败报“远程连接失败（退出 124/255）”，不当成缺工人命令。
# #43 推送前脱敏：SSH push 与 relay.sh 同口径接入 scripts/sanitize.py——默认扫描要推的提交树里的密钥（命中退 2 拦下、只报文件行号不回显原文）；有 .factory/no-ship 时造剔除清单的无父单提交快照再推（不带历史），快照号与当时本机 HEAD 记在 $OUT/noship.base（远程 $ROUT/noship.base 留证），pull 收尾时把快照之后的工人提交按原顺序（保留作者）合回本机当前分支，改动命中清单则拦下；FAC_RELAY_SANITIZE=off 显式关掉。
# Docker 留下的 root 属主临时文件清不掉时：rmin/rmtmp 先 chmod -R u+rwX（再试无特权容器）兜底；实在只剩 _tmp/ 或临时目录残留时留一行警告、不把已拉回的代码判失败；非临时目录仍严格报错。
# 每条 ssh、rsync、走 ssh 的 git 都有上限（FAC_SSH_TIMEOUT、FAC_XFER_TIMEOUT、FAC_ALIVE_TIMEOUT、FAC_CONNECT_TIMEOUT，秒），到点算这条命令失败：拉回超时就是拉回失败。
# 复用主连接（ControlPath）每个动作开头先用一条带超时的真命令验活，不活就 -O exit 重建；本机 mux 套接字报 mm_send_fd/mux_client_request_session 这类错时，清掉受控目录里的坏套接字后同一条命令最多原地重试 1 次（远端命令自己退 1/2、超时 124、Connection refused 这些绝不重跑）；push 前远程有还没回本机的提交先拉回，拉不回就停下，绝不 -f 盖掉。
# 干完自动清理（磁盘、inode 别用光）：每件活的临时文件关进自己的目录——start 把 FAC_TMP 写进 run.env（~/fac/out/<活名>/tmp；路径超过 64 字节放不下套接字就换 /tmp/fac-<uid>/<活名>，
# 路径登记在 <结果目录>/tmpdir），runner 能建能写才导出成 TMPDIR（工人自己的沙箱把它遮住了的，照旧落系统临时目录，driver.log 里说一行）。
# pull 取回、settle 核过以后 destroy files 把 ~/fac/out/<活名>（连临时目录）和 ~/fac/work/<活名> 一起删；拉回失败、占用标保留的不删（恢复命令还要用），恢复成功后再删。
# push 在派工前顺手扫这台远程机（扫失败不影响派工，每条远程命令最长 60 秒）：~/fac/out、~/fac/work 里超过 FAC_KEEP_DAYS 天没动、没有进程在用、主控机上没有占用登记、
# 工作目录没有未提交的改动、没有被忽略的文件（依赖缓存 node_modules、.venv、__pycache__ 这类和 fac 拷进去的 _ref/ 不算，_tmp/evidence 算）、也没有没推上裸仓库的提交的，删；
# 只删这台主控机自己派的（push 在 ~/fac/out/<活名>/fac-ctl 记主控机编号，随机生成、不写机器名），别的主控机派的不碰，没有标记的老目录超过 14 天才动。
# 这个项目裸仓库里过期的材料分支 fac/mat-<提交号> 删，作者分支要没有对应的工作目录、过期、提交被主控机仓库的有效引用包含才删；
# 有一样说不准就留下并说一句（进 $FAC_OUT/remote-sweep.txt）。别的目录、/tmp 里不是自己登记过的东西不碰。远程删活的目录以前先验，只此 remote.sh 里 GUARD 一段。
# 拉回快进不了先比内容（压过提交、变基过算已拉回，见 same_work；远程的提交另存进 refs/fac/<活名>-<短提交号>），真不同才拦：说清提交号、差的文件、比较命令、丢弃命令
# （见 drop_cmd）。多一个动作 discard：fac health --drop <活名> <工人> 调它，删以前重核本机有引用、远程分支头还是它、远程工人没在跑、远程工作目录干净且头就是
# 这个提交或它的祖先，全过才删远程分支、远程工作目录，释放占用；哪条不成立、看不清都拒绝。push 自己推不上时，换哪处都一样失败的（refspec 冲突、
# 对象缺失、工作树没有提交）打一行“推送必败：”开头的原因（fac run 认它：不冷却、不换处），别的照旧。当前分支和基线同名时远程用活名分支，见 wbranch。
set -u
# 文件所在目录的真路径：文件本身是软链接就逐级解开，目录里的软链接交给 cd 和 pwd -P。不用 readlink -f：旧 macOS 没有
rdir() { local p="$1" d r n=0; while [ -L "$p" ] && [ "$n" -lt 40 ]; do d="$(cd "$(dirname "$p")" && pwd -P)" || break; r="$(readlink "$p")" || break
  case "$r" in /*) p="$r";; *) p="$d/$r";; esac; n=$((n+1)); done; cd "$(dirname "$p")" && pwd -P; }
act="${1:?动作}"; shift || :
HERE="$(rdir "$0")"
H="${FAC_PLACE_CONN:-${FAC_HOST:?缺 FAC_PLACE_CONN}}"; CONN0="$H"
if [ "$act" = stop-job ]; then
  JOB="${1:-${FAC_JOB:-}}"; [ -n "$JOB" ] || { echo "stop-job 要写活名：remote.sh stop-job <活名>" >&2; exit 2; }
  [ $# -gt 0 ] && shift || :
  ENG="${FAC_ENGINE:-}"; ROLE="${FAC_ROLE:-作者}"
  WT="${FAC_WORKTREE:-}"; BRIEF="${FAC_BRIEF:-}"; OUT="${FAC_OUT:-}"
else
  if [ "$act" = inspect-old ] && [ $# -gt 0 ]; then JOB="$1"; shift; else JOB="${FAC_JOB:?缺 FAC_JOB}"; fi
  ENG="${FAC_ENGINE:?缺 FAC_ENGINE}"; ROLE="${FAC_ROLE:-作者}"
  WT="${FAC_WORKTREE:?缺 FAC_WORKTREE}"; BRIEF="${FAC_BRIEF:?缺 FAC_BRIEF}"; OUT="${FAC_OUT:?缺 FAC_OUT}"
fi
TMO="${FAC_TMO:-3600}"; BASE="${FAC_BASE:-main}"; ROOT="${FAC_PROJECT_ROOT:-$WT}"; PROJECT="${FAC_PROJECT:-$(basename "$ROOT")}"
if [ -z "${PROJECT:-}" ]; then [ -n "${ROOT:-}" ] && PROJECT="$(basename "$ROOT")"; fi
# 共享依赖/codegraph 缓存按项目分目录的 repo-key（唯一真源：依赖缓存和远端 codegraph 都用这一份）：只留字母数字 ._-，去掉开头的点/横线，不留下跨目录穿越
REPO_KEY="$(printf '%s' "$PROJECT" | LC_ALL=C tr -c 'A-Za-z0-9._-' '-' | sed 's/^[.-]*//')"
[ -n "$REPO_KEY" ] || REPO_KEY="project"
BARE="fac/$PROJECT.git"; RW="fac/work/$JOB"; ROUT="fac/out/$JOB"; KIT="fac/kit/$ENG"
# 活名会拼进远程的路径（~/fac/out/<活名>、~/fac/work/<活名>），删目录、扫残留都按它拼：带 / 或 .. 的会跑到别处去
case "$JOB" in ''|.*|*/*|*..*|-*) echo "活名不对：${JOB}。不能带 / 和 ..，也不能用 . 或 - 开头" >&2; exit 2;;
  *[[:space:]]*|*[\$\`\"\'\\\;\&\|\<\>\(\)\*\?]*) echo "活名不对：${JOB}。不能带空格、引号、\$ 和别的命令行记号（它要拼进远程脚本）" >&2; exit 2;; esac   # fac 入口拦过一道；恢复命令、手工调驱动走不到那里，这里再拦
# 派工前顺手扫这台远程机时，几天没动才算过期：FAC_KEEP_DAYS（缺省 3；不是正整数按 3）
KEEP="${FAC_KEEP_DAYS:-3}"; case "$KEEP" in ''|*[!0-9]*|0) KEEP=3;; esac
# 远程裸仓库里的参考基线按项目实际基线分支名保留 refs/heads/$BASE（工人在远程看 origin/$BASE，例如 BASE=beta 是 origin/beta，不再把 beta 强盖成 origin/main）。
# 主仓另有真实 origin/main 且与 $BASE 不同时，同时把真实 origin/main 推成远程的 origin/main；BASE=main 时和以前完全一样。
# 工人干活的分支：平常就是本机当前分支名，拉回、重派保护都按它找远程的头。
# 本机当前分支就是基线（或叫 main）时改成活名分支 fac/<活名>：基线那格和干活分支不能是同一个目标（同一个目标推两份，git 报 dst ref … more than one src，
# 换哪处都推不上），也不让工人在主线名的分支上提交、推回来动本机主线。本机当前分支就是基线本身时，基线就是工作树的 HEAD，只推它这一份：主检出比 origin/<基线> 超前，
# 工人看到的基线跟着超前（多出的提交在工作树里，本来就要一起交给工人）；落后也是工作树这份（工作树停在哪，工人从哪起步）。不另推 origin 那份
wbranch() { case "$1" in "$BASE"|main) printf 'fac/%s' "$(printf '%s' "$JOB" | tr -c 'A-Za-z0-9_-' '-')";; *) printf '%s' "$1";; esac; }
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
  SSHSTDIN=(-T "${SSHB[@]}")
}
SSHB=(-o BatchMode=yes -o ConnectTimeout=6); SSHOPTS=(-n "${SSHB[@]}"); SSHSTDIN=(-T "${SSHB[@]}")
if [ -n "${FAC_PLACE_CONNECT:-}" ]; then connect_channel || exit 1; fi
# 删、拷回本机这一侧也走和 fac 同一个边界闸（scripts/placing.py guard）：只碰本项目 _tmp/.factory 或工厂远程目录，在用、看不清、软链接的不动
guard_local() { local op="$1" path="$2"; shift 2; python3 "$HERE/../placing.py" guard --root "${FAC_PROJECT_ROOT:-$WT}" --op "$op" --path "$path" "$@" 2>&1; }
# ── 本机工作树的 _ref 参考目录（#70）：不是软链接、真路径在项目根里、经 guard_local、不含密钥才同步到远程工作树 ──
REF_SRC=""; REF_WHY=""
ref_ok() {
  REF_SRC=""; REF_WHY=""
  local d="$WT/_ref" rootreal real err
  [ -e "$d" ] || [ -L "$d" ] || return 0
  if [ -L "$d" ]; then REF_WHY="是软链接"; return 1; fi
  if [ ! -d "$d" ]; then REF_WHY="不是目录"; return 1; fi
  rootreal="$(cd "$ROOT" 2>/dev/null && pwd -P)" || { REF_WHY="项目根进不去"; return 1; }
  real="$(cd "$d" 2>/dev/null && pwd -P)" || { REF_WHY="进不去"; return 1; }
  case "$real" in "$rootreal"/*) ;; *) REF_WHY="越出项目根"; return 1;; esac
  if ! guard_local copy "$d" >/dev/null 2>&1; then
    [ "$real" = "$rootreal/_ref" ] || { REF_WHY="不在 Guard 允许的范围（${real}）"; return 1; }
  fi
  if [ -n "$(find "$d" -type l -print 2>/dev/null | head -1)" ]; then REF_WHY="里面有软链接"; return 1; fi
  if ! err="$(python3 "$HERE/../sanitize.py" scan --all --root "$d" 2>&1 >/dev/null)"; then
    REF_WHY="含密钥或敏感内容（$(printf '%s\n' "$err" | head -1)）"; return 1
  fi
  REF_SRC="$d"; return 0
}
ref_check() {   # ref_check <远程相对 HOME 的目录>：校验目标与父路径不是软链接、真路径严格在预期目录内；不通过原因放 REF_WHY
  local rel="$1" out rc
  REF_WHY=""
  out="$(rsh "rel=$(q "$rel")
home=\"\${HOME:-}\"
{ [ -n \"\$home\" ] && [ \"\$home\" != / ]; } || { echo '家目录说不清'; exit 3; }
parent=\"\${rel%/*}\"; base=\"\${rel##*/}\"
case \"\$rel\" in
  fac/out/*/ref) parts=\"fac fac/out \$parent\";;
  fac/work/*/_ref) parts=\"fac fac/work \$parent\";;
  *) echo \"目标路径不在预期目录里：\$rel\"; exit 3;;
esac
hr=\"\$(cd \"\$home\" 2>/dev/null && pwd -P)\" || { echo '家目录进不去'; exit 3; }
for part in \$parts; do
  p=\"\$home/\$part\"
  if [ -L \"\$p\" ]; then echo \"\$part 是软链接，拒绝同步（不跟随写入或删除）\"; exit 3; fi
  if [ -e \"\$p\" ] && [ ! -d \"\$p\" ]; then echo \"\$part 不是目录\"; exit 3; fi
done
pr=\"\$(cd \"\$home/\$parent\" 2>/dev/null && pwd -P)\" || { echo \"父目录 \$parent 不存在或进不去\"; exit 3; }
[ \"\$pr\" = \"\$hr/\$parent\" ] || { echo \"父目录真路径 \$pr 不在预期目录 \$hr/\$parent 里\"; exit 3; }
p=\"\$home/\$rel\"
if [ -L \"\$p\" ]; then echo \"目标 \$rel 是软链接，拒绝同步（不跟随写入或删除）\"; exit 3; fi
if [ -e \"\$p\" ] && [ ! -d \"\$p\" ]; then echo \"目标 \$rel 不是目录\"; exit 3; fi
if [ -e \"\$p\" ]; then
  tr=\"\$(cd \"\$p\" 2>/dev/null && pwd -P)\" || { echo \"目标 \$rel 进不去\"; exit 3; }
  [ \"\$tr\" = \"\$pr/\$base\" ] || { echo \"目标真路径 \$tr 不在预期目录 \$pr 里\"; exit 3; }
fi
exit 0" 2>&1)"; rc=$?
  [ "$rc" = 0 ] && return 0
  REF_WHY="$(printf '%s\n' "$out" | tail -n 1)"
  [ -n "$REF_WHY" ] || REF_WHY="校验没通过（$(twhy "$rc" "$T_SSH")）"
  return 1
}
ref_stage() {   # ref_stage <远程相对 HOME 的目录>：先核目标/父路径不是软链接且真路径在预期目录内，再 rsync 把本机 _ref 同步到远程这个目录（绝不带任何 .git 过去）
  local rel="$1" rc
  ref_check "$rel" || { echo "拒绝同步参考目录 _ref 到远程 ${rel}：${REF_WHY}" >&2; return 1; }
  xfer rsync -a --delete --exclude '.git' --delete-excluded "$REF_SRC/" "$H:$rel/" || { rc=$?; echo "同步参考目录 _ref 到远程失败（$(twhy "$rc" "$T_XFER")）：$H:~/${rel}" >&2; return 1; }
}
ref_wire() {   # 在远程工作树写 .git/info/exclude 排除 _ref/，文件设只读
  rsh "d=\"\$HOME/$(q "$RW")\"
if [ -d \"\$d\" ]; then
  mkdir -p \"\$d/.git/info\" 2>/dev/null || :
  e=\"\$d/.git/info/exclude\"
  [ -f \"\$e\" ] || : > \"\$e\" 2>/dev/null || :
  if [ -f \"\$e\" ] && ! grep -qxF '_ref/' \"\$e\" 2>/dev/null; then printf '_ref/\\n' >> \"\$e\"; fi
  [ ! -d \"\$d/_ref\" ] || find \"\$d/_ref\" -type f -exec chmod a-w {} + 2>/dev/null || :
fi"
}
# %q 一律在 LC_ALL=C 下打（C locale 里非 ASCII 字节一律转成八进制）：bash 3.2 按单个字节判断可不可打印，UTF-8 locale 下中文打成半截乱码
# （审\xe6\237\xa5，行里带非法 UTF-8，macOS 的 grep 认不出这一行，恢复命令没法照抄）。C locale 下 bash 3.2 和 4 以上打出同一个结果，照抄执行原样回来
q() { (export LC_ALL=C; printf '%q' "$1"); }
qp() { (export LC_ALL=C; printf "$@"); }   # 一次打多个 %q 的也走这条
sshrun() { timeout "$T_SSH" ssh "${SSHOPTS[@]}" "$@"; }   # 一条带 -n 的远程命令，到点算失败
xfer() { timeout "$T_XFER" "$@"; }                         # 一次传输：rsync，或走 ssh 的 git
# 拉回用的 rsync：压缩、断了留半份接着传；连接断（退出码 10、12、255）重连后再试，共 3 次。超时不重试。原始报错的末行放进 PERR，别吞掉。
# 真机出过（2026-12-15）：有的通道一条连接传到一两兆就断，34 兆的工人日志每次断在同一处，重连再拉也一样；压缩后 4 秒传完
# 插件通道（FAC_PLACE_CONNECT）限速：几件活共用一条主连接，一气儿传大包会把它冲断，同一台上别的活跟着掉线（2026-12-15：42 MB 不限速断两次、
# 还连累隔壁一件，限到每秒 1.5 MB 一次传完）。FAC_PULL_BW 改这个数（KB/s）
BW=""; [ -z "${FAC_PLACE_CONNECT:-}" ] || BW="${FAC_PULL_BW:-1500}"; case "$BW" in *[!0-9]*) BW=1500;; esac
pullrs() {
  local try rc=0 e
  PERR=""
  for try in 1 2 3; do
    e="$(xfer rsync -az --partial ${BW:+--bwlimit=$BW} "$@" 2>&1 >/dev/null)"; rc=$?
    [ "$rc" = 0 ] && return 0
    PERR="$(printf '%s\n' "$e" | grep -v '^$' | tail -1 | cut -c1-200)"
    case "$rc" in 10|12|255) [ "$try" = 3 ] || ensure_alive || return "$rc";; *) return "$rc";; esac
  done
  return "$rc"
}
# 本机 ControlMaster 复用套接字：路径只从 ssh -G / 插件给的 ssh 选项解析，带 % 占位符的不猜；清理只删受控目录里的真 Unix 域套接字
mux_norm_path() {
  local p="$1"
  case "$p" in ''|none|*%*) return 1;; esac
  case "$p" in
    '~') [ -n "${HOME:-}" ] || return 1; p="$HOME";;
    '~/'*) [ -n "${HOME:-}" ] || return 1; p="$HOME/${p#~/}";;
  esac
  printf '%s' "$p"
}
mux_path_from_sshx() {   # 不走 eval：SSHX 只按空白拆词，认 -o ControlPath=… / -oControlPath=… / -S … / -S…
  local cp="" ng=0
  [ -n "${SSHX:-}" ] || return 1
  case $- in *f*) ng=1;; esac
  set -f
  set -- $SSHX
  [ "$ng" = 1 ] || set +f
  while [ $# -gt 0 ]; do
    case "$1" in
      -o)
        shift
        [ $# -gt 0 ] || break
        case "$1" in [Cc]ontrol[Pp]ath=*) cp="${1#*=}";; esac
        ;;
      -o[Cc]ontrol[Pp]ath=*) cp="${1#*=}";;
      -S)
        shift
        [ $# -gt 0 ] || break
        cp="$1"
        ;;
      -S?*) cp="${1#-S}";;
    esac
    shift
  done
  mux_norm_path "$cp"
}
mux_detect() {
  local cp mp
  MUX=0; MUX_PATH=""
  cp="$(ssh -G "${SSHB[@]}" "$H" 2>/dev/null | awk '$1=="controlpath"{v=$2; for(i=3;i<=NF;i++) v=v " " $i; print v; exit}')"
  case "$cp" in ''|none) ;; *) MUX=1;; esac
  mp="$(mux_norm_path "$cp")" || mp=""
  [ -n "$mp" ] || mp="$(mux_path_from_sshx)" || mp=""
  if [ -z "$mp" ]; then case "$SSHX" in *[Cc]ontrol[Pp]ath*|*-S*) MUX=1;; esac; else MUX=1; fi
  MUX_PATH="$mp"
}
mux_is_local_err() {   # mux_is_local_err <stderr 文件>：只认本机 ControlMaster 复用套接字故障特征
  local f="$1"
  [ -f "$f" ] || return 1
  grep -Eiq -- 'mm_send_fd|mux_client_request_session|send fds failed|ControlSocket|control socket' "$f"
}
mux_dir_real() { (cd "$1" 2>/dev/null && pwd -P) 2>/dev/null; }
mux_under_dir() {   # mux_under_dir <父目录真路径> <受控根>：两边都按真路径比，根目录本身或它的后代算在里面；/ 永远不算
  local pdir="$1" root="$2" real
  [ -n "$root" ] || return 1
  case "$root" in /*) ;; *) return 1;; esac
  real="$(mux_dir_real "$root")" || return 1
  [ -n "$real" ] && [ "$real" != / ] || return 1
  case "$pdir" in "$real"|"$real"/*) return 0;; esac
  return 1
}
mux_clean_sock() {
  timeout "$T_ALIVE" ssh "${SSHOPTS[@]}" -O exit "$H" >/dev/null 2>&1 || true
  local p parent preal base root allowed
  p="${MUX_PATH:-}"
  [ -n "$p" ] || return 0
  case "$p" in *[*?%]*)
    echo "ssh 本机复用套接字清理拒绝：路径带通配符或未展开的 % 占位符：$p" >&2
    return 1;;
  esac
  if [ -L "$p" ]; then echo "ssh 本机复用套接字清理拒绝：$p 是软链接，绝不跟随删除" >&2; return 1; fi
  if [ -e "$p" ] && [ ! -S "$p" ]; then echo "ssh 本机复用套接字清理拒绝：$p 不是本机 Unix 域套接字（普通文件或目录不删）" >&2; return 1; fi
  [ -S "$p" ] || return 0
  case "$p" in
    */*) parent="${p%/*}"; [ -n "$parent" ] || parent="/"; base="${p##*/}";;
    *) parent="."; base="$p";;
  esac
  [ -n "$base" ] || { echo "ssh 本机复用套接字清理拒绝：路径没有文件名：$p" >&2; return 1; }
  preal="$(cd "$parent" 2>/dev/null && pwd -P)" || { echo "ssh 本机复用套接字清理拒绝：父目录进不去：$p" >&2; return 1; }
  allowed=0
  if [ -n "${HOME:-}" ]; then
    mux_under_dir "$preal" "$HOME/.ssh" && allowed=1
    mux_under_dir "$preal" "$HOME/.config/factory" && allowed=1
  fi
  for root in /tmp "${TMPDIR:-/tmp}" /var/folders /private/var/folders; do
    [ "$allowed" = 1 ] && break
    mux_under_dir "$preal" "$root" && allowed=1
  done
  if [ "$allowed" != 1 ] && [ -n "${FAC_MUX_SOCK_ROOTS:-}" ]; then
    while IFS= read -r root; do
      [ -n "$root" ] || continue
      mux_under_dir "$preal" "$root" && allowed=1
      [ "$allowed" = 1 ] && break
    done <<< "$FAC_MUX_SOCK_ROOTS"
  fi
  if [ "$allowed" != 1 ]; then echo "ssh 本机复用套接字清理拒绝：父目录真路径 $preal 不在受控目录内：$p" >&2; return 1; fi
  rm -f -- "$p" || { echo "ssh 本机复用套接字清理失败：$p" >&2; return 1; }
}
mux_err_tmp() { mktemp "${TMPDIR:-/tmp}/fac-mux-err.XXXXXX" 2>/dev/null || mktemp /tmp/fac-mux-err.XXXXXX 2>/dev/null; }
rsh_t() {   # rsh_t <秒> <脚本>：这条远程命令自己的上限；脚本经 stdin 传 base64（不拼进 ssh 命令行，避开 Linux 128KB MAX_ARG_STRLEN）；解码串包在 sh -c '...' 里（远端登录壳是 csh/tcsh/fish 也不碰 $(...) 与 if 语法）；stdout 原样透传，stderr 落受控临时文件，只有本机 mux 故障才清掉坏套接字重试 1 次
  local t="$1" script="$2" b64 rc errf retried rcmd
  b64=$(printf '%s\n' "$script" | base64 | tr -d '\n')
  rcmd="sh -c 'if [ \"\$(printf YQ== | base64 -d 2>/dev/null)\" = a ]; then base64 -d; else base64 -D; fi | bash'"
  errf="$(mux_err_tmp)" || errf=""
  if [ -z "$errf" ]; then
    timeout "$t" ssh "${SSHSTDIN[@]}" "$H" "$rcmd" <<< "$b64"
    rc=$?
  else
    retried=0
    while :; do
      : > "$errf"
      timeout "$t" ssh "${SSHSTDIN[@]}" "$H" "$rcmd" <<< "$b64" 2>"$errf"
      rc=$?
      cat "$errf" >&2
      if [ "$rc" = 255 ] && [ "$retried" = 0 ] && mux_is_local_err "$errf"; then
        retried=1
        mux_clean_sock || :
        echo "ssh 本机复用套接字故障：命中本机 mux 报错，执行旧主连接清理后重试 1 次：$H" >&2
        if [ -n "${FAC_PLACE_CONNECT:-}" ]; then connect_channel >/dev/null 2>&1 && mux_detect; fi
        continue
      fi
      break
    done
    rm -f "$errf"
  fi
  case "$rc" in 124|255) echo "连不上：${t} 秒内没返回或 ssh 连接失败（退出 ${rc}）" >&2;; esac
  return "$rc"
}
rsh() { rsh_t "$T_SSH" "$1"; }   # 一条经 stdin 传脚本的远程命令，到点算失败
# 复用主连接（ssh 配置里有 ControlPath）的验活：-O check 只问本机的 socket，主连接底下的 TCP 断了它照样报活，后面每条 ssh 都卡在死连接上（真机出过）。
# 所以先发一条带超时的真命令；不活就拆掉失效的旧主连接，并清掉本机留下的僵死坏套接字（插件通道再让它重备一次）重验，还不活就停下，远程那头什么都没动。
alive() { local o; o="$(timeout "$T_ALIVE" ssh "${SSHOPTS[@]}" "$H" 'echo FAC-ALIVE-OK' 2>/dev/null | tr -d '\r\000')"; [ "$o" = FAC-ALIVE-OK ]; }
ensure_alive() {
  [ "$MUX" = 1 ] || return 0
  local try
  for try in 1 2 3; do
    alive && { [ "$try" = 1 ] || echo "ssh 主连接验活没通过，已重建（第 ${try} 次验活才通）：$H" >&2; return 0; }   # 重建要留一行：事后能看出连接断过
    if [ "$try" = 1 ]; then mux_clean_sock || :; fi
    if [ "$try" = 2 ] && [ -n "${FAC_PLACE_CONNECT:-}" ]; then connect_channel >/dev/null 2>&1 && mux_detect; fi
  done
  echo "ssh 主连接不通：验活命令 ${T_ALIVE} 秒内没返回，-O exit 重建后还是不通：$H" >&2
  return 1
}
mux_detect
case "$act" in probe|push|prepare|start|poll|destroy|discard|stop-job|inspect-old) ensure_alive || exit $([ "$act" = poll ] && echo 10 || echo 1) ;; esac   # pull 自己开头验（要先重接插件通道）
# 拉回失败给主幕僚一条能照抄的恢复命令：重新拉回核对；FAC_RECOVER=1 时核对过以后顺手删远程目录、释放占用。
# 一律带 FAC_SAVE_WIP=1（不看这一轮的 save）：没进提交的东西也要收回来，runner 没推成的提交也在这一轮重推；照抄执行的还是下面同一个 settle。
recovery_cmd() {
  qp '  env FAC_PLACE_CONN=%q FAC_JOB=%q FAC_ENGINE=%q FAC_ROLE=%q FAC_WORKTREE=%q FAC_BRIEF=%q FAC_OUT=%q FAC_TMO=%q FAC_BASE=%q FAC_PROJECT_ROOT=%q FAC_PROJECT=%q FAC_NOTE_DIR=%q FAC_RECOVER=1 FAC_SAVE_WIP=1 ' "$CONN0" "$JOB" "$ENG" "$ROLE" "$WT" "$BRIEF" "$OUT" "$TMO" "$BASE" "$ROOT" "$PROJECT" "${FAC_NOTE_DIR:-}" >&2
  [ -n "${FAC_LEASE_FILE:-}" ] && qp 'FAC_LEASE_FILE=%q ' "$FAC_LEASE_FILE" >&2
  [ -n "${FAC_PLACE_CONNECT:-}" ] && qp 'FAC_PLACE_CONNECT=%q ' "$FAC_PLACE_CONNECT" >&2
  qp 'bash %q pull\n' "$HERE/remote.sh" >&2
}
envlines() {
  qp 'JOB=%q\nENG=%q\nROLE=%q\nTMO=%q\nBRANCH=%q\nRW=%q\nROUT=%q\nKIT=%q\n' "$JOB" "$ENG" "$ROLE" "$TMO" "$BRANCH" "$RW" "$ROUT" "$KIT"
  qp 'FAC_WORKER_ROLE=%q\n' "$ROLE"
  [ -n "${FAC_PLACE:-}" ] && qp 'FAC_PLACE=%q\n' "$FAC_PLACE"   # 场所名：runner 记验收起止负载时写明是哪台机器（load.txt）
  [ -n "${FAC_RUN_TOKEN:-}" ] && qp 'FAC_RUN_TOKEN=%q\n' "$FAC_RUN_TOKEN"
  local v
  for v in FAC_DEVIN_MODEL FAC_ZCODE_MODEL FAC_ZCODE_MODE FAC_PI_PROVIDER FAC_PI_MODEL FAC_AGY_MODEL FAC_CODEX_MODEL FAC_SESSION_FILE FAC_SESSION_FORK FAC_SESSION_SAVE FAC_SESSION_MODE FAC_SESSION_REUSE FAC_CACHE_MODE; do
    [ -n "${!v:-}" ] && qp '%s=%q\n' "$v" "${!v}"
  done
  # #106：仓库带了 scripts/ui/ 时，start 远端按有效工具目录把 FAC_UI_SHOTS_DIR 写进 run.env（和 FAC_TOOLS_DIR 一起导出）
  [ -d "$HERE/../ui" ] && [ ! -L "$HERE/../ui" ] && printf 'UI_SHOTS_ON=1\n'
}
# ── #106 远程工具包与项目依赖缓存 ──
# scripts/ui/（不含 __pycache__/*.pyc 等临时产物）的内容指纹；没有目录或空目录返回 1，调用方静默跳过
ui_shots_hash() {
  local d="$HERE/../ui"
  [ -d "$d" ] && [ ! -L "$d" ] || return 1
  python3 - "$d" <<'PYUIH' 2>/dev/null
import hashlib, os, sys
root = sys.argv[1]
skipd = {"__pycache__", ".git", ".pytest_cache", "node_modules", "_tmp"}
skipf = {".DS_Store"}
skipsuf = (".pyc", ".pyo", ".swp", ".swo", ".tmp", "~")
h = hashlib.sha256(); n = 0
for dp, dns, fns in os.walk(root):
    dns[:] = sorted(x for x in dns if x not in skipd)
    for fn in sorted(fns):
        if fn in skipf or fn.endswith(skipsuf): continue
        p = os.path.join(dp, fn)
        if os.path.islink(p): continue
        try:
            st = os.stat(p); data = open(p, "rb").read()
        except OSError:
            continue
        rel = os.path.relpath(p, root).replace(os.sep, "/")
        h.update(rel.encode("utf-8")); h.update(b"\0")
        h.update(oct(st.st_mode & 0o111).encode("ascii")); h.update(b"\0")
        h.update(data); h.update(b"\0"); n += 1
if not n: sys.exit(1)
print(h.hexdigest())
PYUIH
}
# 把工厂仓库 scripts/ui/ 按内容指纹同步到远端 "$TOOLS_DIR/ui-shots"（TOOLS_DIR 由远端 kit 里的 fac-path.sh 算，未配置落 $HOME/fac/tools）：
# 指纹没变就跳过；源目录不在静默跳过，普通失败只打警告不挡派工；工具目录、ui-shots 或指纹文件任一级是软链接/解析出界就拒绝并返回非零
ui_shots_sync() {
  local d h remote rc uitmp tools home target gmsg script
  d="$HERE/../ui"; [ -d "$d" ] && [ ! -L "$d" ] || return 0
  h="$(ui_shots_hash)" || return 0
  [ -n "$h" ] || return 0
  script="$(tools_remote_begin)
tools_resolve
tools_guard \"\" || { printf 'FACGUARDERR=%s\n' \"\$TOOLS_GUARD_WHY\"; exit 3; }
tools_guard \"ui-shots\" dir || { printf 'FACGUARDERR=%s\n' \"\$TOOLS_GUARD_WHY\"; exit 3; }
uireal=\"\$TOOLS_TARGET_REAL\"
tools_guard \".ui-shots.sha\" file || { printf 'FACGUARDERR=%s\n' \"\$TOOLS_GUARD_WHY\"; exit 3; }
s=''
if [ -f \"\$TOOLS_DIR/.ui-shots.sha\" ]; then s=\"\$(cat \"\$TOOLS_DIR/.ui-shots.sha\" 2>/dev/null || :)\"; fi
printf 'FACUISHA=%s\nFACTOOLS=%s\nFACHOME=%s\nFACUIREAL=%s\n' \"\$s\" \"\$TOOLS_DIR\" \"\$HOME\" \"\$uireal\"
if [ -d \"\$TOOLS_DIR/ui-shots\" ] && [ ! -L \"\$TOOLS_DIR/ui-shots\" ] && [ -f \"\$TOOLS_DIR/ui-shots/shots.mjs\" ] && [ ! -L \"\$TOOLS_DIR/ui-shots/shots.mjs\" ]; then echo FACUIOK=1; fi"
  remote="$(rsh "$script" 2>/dev/null)"; rc=$?
  if [ "$rc" != 0 ]; then
    gmsg="$(printf '%s\n' "$remote" | sed -n 's/^FACGUARDERR=//p' | tail -1)"
    if [ "$rc" = 3 ] || [ -n "$gmsg" ]; then
      echo "拒绝同步 ui-shots：远端工具目录路径越界或是软链接（${gmsg:-校验没通过}），不写入、不删除远程文件" >&2
      return 1
    fi
    echo "警告：读不到远程 ui-shots 版本指纹（$(twhy "$rc" "$T_SSH")），不挡这次派工" >&2
    return 0
  fi
  tools="$(printf '%s\n' "$remote" | sed -n 's/^FACTOOLS=//p' | tail -1)"
  home="$(printf '%s\n' "$remote" | sed -n 's/^FACHOME=//p' | tail -1)"
  [ "$(printf '%s\n' "$remote" | sed -n 's/^FACUISHA=//p' | tail -1)" = "$h" ] && printf '%s\n' "$remote" | grep -qxF 'FACUIOK=1' && return 0
  uitmp="$(mktemp -d 2>/dev/null)" || { echo "警告：ui-shots 同步暂存目录建不了，跳过同步" >&2; return 0; }
  # rsync 前先在本地按同一套过滤规则凑一份干净暂存（去掉 __pycache__、*.pyc 等临时产物；远端假 rsync 不一定认 --exclude）
  if ! python3 - "$d" "$uitmp" <<'PYUISTAGE' 2>/dev/null
import os, shutil, sys
src, dst = sys.argv[1], sys.argv[2]
skipd = {"__pycache__", ".git", ".pytest_cache", "node_modules", "_tmp"}
skipf = {".DS_Store"}
skipsuf = (".pyc", ".pyo", ".swp", ".swo", ".tmp", "~")
for dp, dns, fns in os.walk(src):
    dns[:] = sorted(x for x in dns if x not in skipd and not os.path.islink(os.path.join(dp, x)))
    rel = os.path.relpath(dp, src)
    out = dst if rel == "." else os.path.join(dst, rel)
    os.makedirs(out, exist_ok=True)
    for fn in sorted(fns):
        if fn in skipf or fn.endswith(skipsuf): continue
        p = os.path.join(dp, fn)
        if os.path.islink(p): continue
        try: shutil.copy2(p, os.path.join(out, fn))
        except OSError: pass
PYUISTAGE
  then rm -rf "$uitmp"; echo "警告：ui-shots 工具包暂存失败，跳过同步" >&2; return 0; fi
  # 建目标目录和 rsync --delete 前再逐级核一次：任一级是软链接/出界就拒绝，绝不继续
  script="$(tools_remote_begin)
tools_resolve
tools_guard \"ui-shots\" dir || { printf 'FACGUARDERR=%s\n' \"\$TOOLS_GUARD_WHY\"; exit 3; }
mkdir -p \"\$TOOLS_DIR\" \"\$TOOLS_DIR/ui-shots\" || exit 4
tools_guard \"ui-shots\" dir || { printf 'FACGUARDERR=%s\n' \"\$TOOLS_GUARD_WHY\"; exit 3; }"
  remote="$(rsh "$script" 2>/dev/null)"; rc=$?
  if [ "$rc" != 0 ]; then
    rm -rf "$uitmp"
    gmsg="$(printf '%s\n' "$remote" | sed -n 's/^FACGUARDERR=//p' | tail -1)"
    if [ "$rc" = 3 ] || [ -n "$gmsg" ]; then
      echo "拒绝同步 ui-shots：远端工具目录路径越界或是软链接（${gmsg:-校验没通过}），未执行 rsync --delete" >&2
      return 1
    fi
    echo "警告：远程 ui-shots 目录建不了（$(twhy "$rc" "$T_SSH")），跳过同步" >&2
    return 0
  fi
  case "$tools" in
    "$home"/*) target="${tools#"$home"/}/ui-shots";;
    *) target="$tools/ui-shots";;
  esac
  xfer rsync -a --delete "$uitmp/" "$H:$target/" >/dev/null 2>&1; rc=$?
  rm -rf "$uitmp"
  [ "$rc" = 0 ] || { echo "警告：ui-shots 工具包同步失败（$(twhy "$rc" "$T_XFER")）：$H:~/${target}" >&2; return 0; }
  script="$(tools_remote_begin)
tools_resolve
tools_guard \".ui-shots.sha\" file || { printf 'FACGUARDERR=%s\n' \"\$TOOLS_GUARD_WHY\"; exit 3; }
t=\"\$TOOLS_DIR/.ui-shots.sha.tmp.\$\$\"
if [ -L \"\$t\" ] || [ -e \"\$t\" ]; then printf 'FACGUARDERR=%s\n' \"暂存文件 \$t 已存在或是软链接\"; exit 3; fi
printf '%s\n' $(q "$h") > \"\$t\" && mv -f \"\$t\" \"\$TOOLS_DIR/.ui-shots.sha\""
  remote="$(rsh "$script" 2>/dev/null)"; rc=$?
  if [ "$rc" != 0 ]; then
    gmsg="$(printf '%s\n' "$remote" | sed -n 's/^FACGUARDERR=//p' | tail -1)"
    if [ "$rc" = 3 ] || [ -n "$gmsg" ]; then
      echo "拒绝写入 ui-shots 版本指纹：远端工具目录路径越界或是软链接（${gmsg:-校验没通过}）" >&2
      return 1
    fi
    echo "警告：ui-shots 版本指纹写不进远程（$(twhy "$rc" "$T_SSH")）" >&2
  fi
  return 0
}
# dep_local_guard：工作树内相对路径逐级非软链接、真路径严格在工作树内；不通过告警并返回 1（绝不进入 deps_plan/rsync）
dep_local_guard() {
  python3 - "$WT" "$1" <<'PYDEPG'
import os, sys
wt, rel = sys.argv[1], sys.argv[2].strip().replace("\\", "/")
def warn(msg):
    print("远程依赖：忽略清单路径 %s：%s" % (rel, msg), file=sys.stderr)
parts = [x for x in rel.split("/") if x not in ("", ".")]
if not rel or rel.startswith("/") or not parts or any(x == ".." for x in parts):
    warn("不在工作树内"); sys.exit(1)
cur = wt
for i, part in enumerate(parts):
    cur = os.path.join(cur, part)
    if os.path.islink(cur):
        warn("%s 是软链接" % "/".join(parts[:i+1])); sys.exit(1)
root = os.path.realpath(wt)
real = os.path.realpath(os.path.join(wt, *parts))
try:
    inside = os.path.commonpath([root, real]) == root and real != root
except ValueError:
    inside = False
if not inside:
    warn("真路径越出工作树（%s）" % real); sys.exit(1)
sys.exit(0)
PYDEPG
}
# remote_deps_plan：调 scripts/remote_deps.py plan（FAC_REMOTE_DEPS 环境变量优先，也读项目 .factory/config；缺省 auto），
# 输出每行 kind<TAB>sha256<TAB>rel<TAB>slot<TAB>rel_dir<TAB>lock_name<TAB>manager；清单扫描与 Node 主版本解析都在 scripts/remote_deps.py 里
remote_deps_plan() {
  python3 "$HERE/../remote_deps.py" plan "$WT" "$ROOT" "${FAC_REMOTE_DEPS:-}"
}
remote_node_major() {
  python3 "$HERE/../remote_deps.py" node-major "$WT" "$ROOT"
}
# 远程准备 Node：按所需最低主版本扫描 PATH、~/.nvm、~/.fnm、~/.volta、~/fac/tools、homebrew，挑满足要求的最高版本，
# 把它的 bin 目录原子写进远端 $ROUT/node-bin（start/依赖构建/探测都从这一份读），stdout 只回选中的 bin 目录
remote_node_select() {
  local need="$1" out rc best
  local script
  script="need=$(q "$need")
outrel=$(q "$ROUT")
kit=$(q "$KIT")
home=\"\${HOME:-}\"
{ [ -n \"\$home\" ] && [ \"\$home\" != / ]; } || { echo '远程没有 Node：家目录说不清' >&2; exit 3; }
# 工具目录只有这一条路：kit 在就用 kit 那份 fac_tools_dir 读原始值（环境变量、远端 ~/.config/factory/config、缺省 ~/fac/tools 都认），不在就照同样次序自己读；
# 读到的原始值不问来路都过下面同一道守卫再补 PATH。不调 fac_path cli：它不守卫，家目录、/、.. 段、相对路径都照单放开
if [ -n \"\$kit\" ] && [ -f \"\$home/\$kit/fac-path.sh\" ] && [ ! -L \"\$home/\$kit/fac-path.sh\" ]; then
  . \"\$home/\$kit/fac-path.sh\" 2>/dev/null || :
  fac_tools_dir 2>/dev/null || :
fi
_ftd=\"\${FAC_TOOLS_DIR:-}\"
if [ -z \"\$_ftd\" ] && [ -f \"\$home/.config/factory/config\" ]; then
  _ftd=\"\$(sed -n 's/^FAC_TOOLS_DIR=//p' \"\$home/.config/factory/config\" 2>/dev/null | sed -n 1p | sed 's/[[:space:]]*#.*//; s/[[:space:]]*\$//')\"
fi
[ -n \"\$_ftd\" ] || _ftd=\"\$home/fac/tools\"
case \"\$_ftd\" in \"~\") _ftd=\"\$home\";; \"~/\"*) _ftd=\"\$home/\${_ftd#\\~/}\";; esac
while :; do case \"\$_ftd\" in *//*) _ftd=\"\${_ftd%%//*}/\${_ftd#*//}\" ;; *) break ;; esac; done
_ftd=\"\${_ftd%/}\"
_fh=\"\$home\"; while :; do case \"\$_fh\" in *//*) _fh=\"\${_fh%%//*}/\${_fh#*//}\" ;; *) break ;; esac; done; _fh=\"\${_fh%/}\"
case \"\$_ftd\" in \"\"|\"/\"|\"\$_fh\") _ftd=\"\";; /*) ;; *) _ftd=\"\";; esac
case \"/\$_ftd/\" in */../*|*/./*) _ftd=\"\";; esac
PATH=\"\$home/.local/bin\${PATH:+:\$PATH}\"
if [ -n \"\$_ftd\" ]; then
  for _td in \"\$_ftd\"/*/bin; do
    [ -d \"\$_td\" ] || continue
    PATH=\"\$_td\${PATH:+:\$PATH}\"
  done
fi
export PATH
best=\"\"; bestmaj=-1; bestmin=-1; bestpat=-1; bestver=\"\"
try_node() {
  local c=\"\$1\" v n maj rest min rest2 pat
  case \"\$c\" in /*) ;; *) return 0;; esac
  [ -n \"\$c\" ] || return 0
  [ -f \"\$c\" ] || [ -L \"\$c\" ] || return 0
  [ -x \"\$c\" ] || return 0
  v=\"\$(\"\$c\" --version 2>/dev/null | head -n 1 | tr -d '\\r\\n ')\" || return 0
  case \"\$v\" in v*) n=\"\${v#v}\";; *) n=\"\$v\";; esac
  maj=\"\${n%%.*}\"; rest=\"\${n#*.}\"; [ \"\$rest\" = \"\$n\" ] && rest=0
  min=\"\${rest%%.*}\"; rest2=\"\${rest#*.}\"; [ \"\$rest2\" = \"\$rest\" ] && rest2=0
  pat=\"\${rest2%%[!0-9]*}\"; [ -n \"\$pat\" ] || pat=0
  [ -n \"\$maj\" ] && [ -n \"\$min\" ] && [ -n \"\$pat\" ] || return 0
  case \"\$maj\$min\$pat\" in *[!0-9]*) return 0;; esac
  [ \"\$maj\" -ge \"\$need\" ] || return 0
  if [ \"\$maj\" -gt \"\$bestmaj\" ] || { [ \"\$maj\" -eq \"\$bestmaj\" ] && { [ \"\$min\" -gt \"\$bestmin\" ] || { [ \"\$min\" -eq \"\$bestmin\" ] && [ \"\$pat\" -gt \"\$bestpat\" ]; }; }; }; then
    best=\"\${c%/*}\"; bestmaj=\"\$maj\"; bestmin=\"\$min\"; bestpat=\"\$pat\"; bestver=\"\$v\"
  fi
}
oldifs=\"\$IFS\"; IFS=:
for d in \${PATH:-}; do [ -n \"\$d\" ] && try_node \"\$d/node\"; done
IFS=\"\$oldifs\"
try_node /usr/local/bin/node; try_node /usr/bin/node
for c in \"\$home\"/.nvm/versions/node/v*/bin/node \"\$home\"/.nvm/versions/node/*/bin/node \\
         \"\$home\"/.fnm/aliases/*/bin/node \"\$home\"/.fnm/node-versions/*/installation/bin/node \"\$home\"/.fnm/node-versions/*/bin/node \\
         \"\$home\"/.fnm/*/bin/node \"\$home\"/.fnm/*/*/bin/node \"\$home\"/.fnm/*/*/*/bin/node \\
         \"\$home\"/.local/share/fnm/node-versions/*/installation/bin/node \\
         \"\$home\"/.volta/tools/image/node/*/bin/node \"\$home\"/.volta/bin/node \\
         \"\$home\"/fac/tools/*/bin/node \"\$home\"/fac/tools/*/*/bin/node \\
         /opt/homebrew/opt/node@*/bin/node /opt/homebrew/opt/node/bin/node \\
         /usr/local/opt/node@*/bin/node; do try_node \"\$c\"; done
if [ -z \"\$best\" ]; then
  echo \"远程没有满足 Node >= \${need} 的可用版本（需要 Node 主版本 >= \${need}；检查了 PATH、~/.nvm、~/.fnm、~/.volta、~/fac/tools、/opt/homebrew/opt/node@*/bin）\" >&2
  exit 4
fi
f=\"\$home/\$outrel/node-bin\"
mkdir -p \"\$home/\$outrel\" 2>/dev/null || { echo \"远程结果目录建不了：\$outrel\" >&2; exit 3; }
if [ -L \"\$f\" ]; then echo \"远程 \$outrel/node-bin 是软链接，拒绝写入\" >&2; exit 3; fi
tmp=\"\$f.tmp.\$\$\"
if [ -L \"\$tmp\" ] || [ -e \"\$tmp\" ]; then echo \"远程暂存文件已存在：\$tmp\" >&2; exit 3; fi
printf '%s\\n' \"\$best\" > \"\$tmp\" && mv -f \"\$tmp\" \"\$f\" || { rm -f \"\$tmp\" 2>/dev/null || :; echo \"远程 Node 选择结果写不进 \$outrel/node-bin\" >&2; exit 3; }
echo \"FACNODEBIN=\$best\"
echo \"远程 Node 已选：\${bestver:-?}（\${best}），需要 >= \${need}\" >&2
"
  out="$(rsh "$script" 2>&1)"; rc=$?
  if [ "$rc" != 0 ]; then
    printf '%s\n' "$out" | tail -n 4 >&2
    return 1
  fi
  best="$(printf '%s\n' "$out" | sed -n 's/^FACNODEBIN=//p' | tail -n 1)"
  printf '%s\n' "$out" | grep -v '^FACNODEBIN=' >&2 || :
  if [ -z "$best" ]; then echo "远程 Node 主版本选择结果为空" >&2; return 1; fi
  printf '%s' "$best"
}
# 远端 codegraph 按需共享建库：Tier 1/2、FAC_REMOTE_CODEGRAPH != off 且远端有 codegraph 时，在 ~/fac/codegraph/<REPO_KEY>
# 初始化/增量 init -y --local-only . + sync，把快照与 codegraph 所在 bin 放进结果目录；另写一份小脚本
# codegraph-apply.sh 供 start 克隆后把快照放进工作树、写 info/exclude 和 run.env 的 FAC_EXTRA_PATH（不撑大 start 的远程命令行）。
# 没装、超时、失败都只打一行非阻断诊断，照常放行（沿用主控机注入的脱敏简报）。
remote_codegraph_prepare() {
  local enabled="$1" tmo="$2" head body apply_body apply_b64 script
  IFS= read -r -d '' apply_body <<'EOA' || :
set +e
out="$1"; rw="$2"
snap="$out/codegraph-snapshot"
[ -d "$snap" ] && [ ! -L "$snap" ] || exit 0
[ -f "$out/codegraph-bin" ] && [ ! -L "$out/codegraph-bin" ] || exit 0
cgbin="$(cat "$out/codegraph-bin" 2>/dev/null || :)"
[ -n "$cgbin" ] && [ -d "$cgbin" ] || exit 0
if [ -n "$rw" ] && [ -d "$rw" ] && [ ! -L "$rw" ] && [ ! -L "$rw/.codegraph" ]; then
  rm -rf "$rw/.codegraph" 2>/dev/null || :
  if mkdir -p "$rw/.codegraph" 2>/dev/null && cp -R -p "$snap/." "$rw/.codegraph/" >/dev/null 2>&1; then
    wex="$(git -C "$rw" rev-parse --git-path info/exclude 2>/dev/null)" || wex=""
    if [ -n "$wex" ]; then
      case "$wex" in /*) ;; *) wex="$rw/$wex";; esac
      mkdir -p "$(dirname "$wex")" 2>/dev/null || :
      [ -f "$wex" ] || : > "$wex" 2>/dev/null || :
      if [ -f "$wex" ] && ! grep -qxF '.codegraph/' "$wex" 2>/dev/null; then printf '.codegraph/\n' >> "$wex" 2>/dev/null || :; fi
    fi
  else
    rm -rf "$rw/.codegraph" 2>/dev/null || :
    echo "远程 codegraph：快照复制到工作树失败，跳过远端索引，沿用主控机脱敏图谱简报" >&2
    exit 0
  fi
fi
envf="$out/run.env"
if [ -f "$envf" ] && [ ! -L "$envf" ]; then
  cur="$( ( . "$envf" >/dev/null 2>&1; printf '%s' "${FAC_EXTRA_PATH:-}" ) 2>/dev/null || :)"
  case ":$cur:" in
    *":$cgbin:"*) ;;
    *)
      new="$cgbin"; [ -z "$cur" ] || new="$cur:$cgbin"
      ( export LC_ALL=C; printf 'export FAC_EXTRA_PATH=%q\nexport PATH=%q:"$PATH"\n' "$new" "$new" ) >> "$envf" 2>/dev/null || :
      ;;
  esac
elif [ ! -e "$envf" ] && [ ! -L "$envf" ]; then
  mkdir -p "$out" 2>/dev/null || :
  ( export LC_ALL=C; printf 'export FAC_EXTRA_PATH=%q\nexport PATH=%q:"$PATH"\n' "$cgbin" "$cgbin" ) > "$envf" 2>/dev/null || :
fi
exit 0
EOA
  apply_b64="$(printf '%s' "$apply_body" | base64 | tr -d '\n')"
  head="CG_ENABLED=$(q "$enabled")
CG_TMO=$(q "$tmo")
REPO_KEY=$(q "$REPO_KEY")
KIT=$(q "$KIT")
RW=$(q "$RW")
ROUT=$(q "$ROUT")
BRANCH=$(q "$BRANCH")
BARE=$(q "$BARE")
CG_APPLY_B64=$(q "$apply_b64")
"
  IFS= read -r -d '' body <<'EOCG' || :
home="${HOME:-}"
if [ -z "$home" ] || [ "$home" = / ]; then
  echo "远程 codegraph：家目录说不清，跳过远端建库，沿用主控机脱敏图谱简报" >&2
  exit 0
fi
outdir="$home/$ROUT"
snap="$outdir/codegraph-snapshot"
binf="$outdir/codegraph-bin"
applyf="$outdir/codegraph-apply.sh"
rm -rf "$snap" "$binf" "$applyf" 2>/dev/null || :
[ "$CG_ENABLED" = 1 ] || exit 0
# 找 codegraph 与 PROBE_SH 同口径：加载 kit 里那份 fac-path.sh，fac_path cli 把 ~/.local/bin 和 FAC_TOOLS_DIR/*/bin 补进 PATH
if [ -f "$home/$KIT/fac-path.sh" ] && [ ! -L "$home/$KIT/fac-path.sh" ]; then
  . "$home/$KIT/fac-path.sh" 2>/dev/null || :
  fac_path cli 2>/dev/null || :
fi
cg=""
if command -v codegraph >/dev/null 2>&1; then cg="$(command -v codegraph)"; fi
if [ -z "$cg" ] && [ -x "$home/.local/bin/codegraph" ]; then cg="$home/.local/bin/codegraph"; fi
if [ -z "$cg" ] && [ -x "$home/.cargo/bin/codegraph" ]; then cg="$home/.cargo/bin/codegraph"; fi
if [ -z "$cg" ]; then
  echo "远程 codegraph：未检测到 codegraph 可执行文件，跳过远端建库，沿用主控机脱敏图谱简报" >&2
  exit 0
fi
case "$cg" in /*) ;; *) cg="$(cd "$(dirname "$cg")" 2>/dev/null && pwd)/$(basename "$cg")";; esac
cgbin="$(dirname "$cg")"
if [ -f "$outdir/node-bin" ] && [ ! -L "$outdir/node-bin" ]; then
  nb="$(cat "$outdir/node-bin" 2>/dev/null || :)"
  if [ -n "$nb" ] && [ -d "$nb" ]; then PATH="$nb:$PATH"; export PATH; fi
fi
case "$CG_TMO" in ''|*[!0-9.]*|*.*.*|0|0.0|.) CG_TMO=300;; esac
run_cg() {
  if command -v timeout >/dev/null 2>&1; then timeout "$CG_TMO" "$@"; return $?; fi
  if command -v python3 >/dev/null 2>&1; then
    python3 -c 'import subprocess,sys
try:
    r=subprocess.run(sys.argv[2:], timeout=float(sys.argv[1]))
    sys.exit(r.returncode)
except subprocess.TimeoutExpired:
    sys.exit(124)
except OSError:
    sys.exit(127)' "$CG_TMO" "$@"
    return $?
  fi
  "$@"
}
diag() { echo "远程 codegraph：$1，跳过远端索引，沿用主控机脱敏图谱简报" >&2; }
cachedir="$home/fac/codegraph"
cache="$cachedir/$REPO_KEY"
if [ -L "$cachedir" ] || [ -L "$cache" ]; then diag "共享缓存路径是软链接"; exit 0; fi
mkdir -p "$cachedir" 2>/dev/null || { diag "共享缓存目录建不了"; exit 0; }
lock="$cachedir/.$REPO_KEY.lock"
lockok=0
if command -v flock >/dev/null 2>&1; then
  if { exec 8>"$lock"; } 2>/dev/null; then flock -w 120 8 2>/dev/null && lockok=1; fi
elif command -v python3 >/dev/null 2>&1; then
  if { exec 8>"$lock"; } 2>/dev/null; then
    python3 -c 'import fcntl,signal,sys
def give_up(*_): sys.exit(1)
signal.signal(signal.SIGALRM, give_up); signal.alarm(int(sys.argv[1]))
fcntl.flock(int(sys.argv[2]), fcntl.LOCK_EX)' 120 8 >/dev/null 2>&1 && lockok=1
  fi
fi
if [ "$lockok" != 1 ]; then diag "等共享缓存锁失败"; exit 0; fi
bare="$home/$BARE"
if [ ! -d "$cache/.git" ]; then
  mkdir -p "$cache" 2>/dev/null || { diag "共享缓存目录建不了"; exit 0; }
  if ! git init -q "$cache" >/dev/null 2>&1; then diag "共享缓存初始化失败"; exit 0; fi
fi
if ! git -C "$cache" fetch -q "$bare" "refs/heads/$BRANCH" >/dev/null 2>&1; then diag "共享缓存拉取失败"; exit 0; fi
if ! git -C "$cache" checkout -q -f -B "$BRANCH" FETCH_HEAD >/dev/null 2>&1; then diag "共享缓存检出失败"; exit 0; fi
ex="$(git -C "$cache" rev-parse --git-path info/exclude 2>/dev/null)" || ex=""
if [ -n "$ex" ]; then
  case "$ex" in /*) ;; *) ex="$cache/$ex";; esac
  mkdir -p "$(dirname "$ex")" 2>/dev/null || :
  [ -f "$ex" ] || : > "$ex" 2>/dev/null || :
  if [ -f "$ex" ] && ! grep -qxF '.codegraph/' "$ex" 2>/dev/null; then printf '.codegraph/\n' >> "$ex" 2>/dev/null || :; fi
fi
if [ ! -d "$cache/.codegraph" ]; then
  ( cd "$cache" && run_cg "$cg" init -y --local-only . ) >/dev/null 2>&1
  rc=$?
  if [ "$rc" != 0 ]; then
    if [ "$rc" = 124 ]; then diag "建库超时（${CG_TMO} 秒）"; else diag "建库失败（退出 ${rc}）"; fi
    exit 0
  fi
fi
( cd "$cache" && run_cg "$cg" sync ) >/dev/null 2>&1
rc=$?
if [ "$rc" != 0 ]; then
  if [ "$rc" = 124 ]; then diag "sync 超时（${CG_TMO} 秒）"; else diag "sync 失败（退出 ${rc}）"; fi
  exit 0
fi
tmp="$outdir/.codegraph-snapshot.tmp.$$"
rm -rf "$tmp" 2>/dev/null || :
if ! mkdir -p "$tmp" 2>/dev/null || ! cp -R -p "$cache/.codegraph/." "$tmp/" >/dev/null 2>&1; then
  rm -rf "$tmp" 2>/dev/null || :
  diag "快照复制失败"
  exit 0
fi
rm -rf "$snap" 2>/dev/null || :
if ! mv "$tmp" "$snap" >/dev/null 2>&1; then rm -rf "$tmp" 2>/dev/null || :; diag "快照落盘失败"; exit 0; fi
if ! { printf '%s\n' "$cgbin" > "$binf.tmp.$$" 2>/dev/null && mv -f "$binf.tmp.$$" "$binf" >/dev/null 2>&1; }; then
  rm -f "$binf.tmp.$$" 2>/dev/null || :; diag "可执行目录记录失败"; exit 0
fi
if printf '%s' "$CG_APPLY_B64" | base64 -d > "$applyf.tmp.$$" 2>/dev/null || printf '%s' "$CG_APPLY_B64" | base64 -D > "$applyf.tmp.$$" 2>/dev/null; then
  mv -f "$applyf.tmp.$$" "$applyf" 2>/dev/null || { rm -f "$applyf.tmp.$$" 2>/dev/null || :; diag "应用脚本写不进结果目录"; exit 0; }
else
  rm -f "$applyf.tmp.$$" 2>/dev/null || :
  diag "应用脚本写不进结果目录"
  exit 0
fi
bash "$applyf" "$outdir" "$home/$RW" >/dev/null 2>&1 || :
exit 0
EOCG
  script="$head$body"
  rsh "$script" || :
}
# 远程侧脚本正文：按 plan（base64，避免引号/换行）查共享缓存、命中建软链接并写 exclude，未命中在锁内构建并写 .ready；全程只降级不失败
deps_script_body() {   # <plan base64> [noguard] [gate]：嵌进 start 时外层已定义过 TOOLGUARD，传 noguard 不重复印（远程命令行有长度上限）
  local b64="$1" noguard="${2:-}" gate="${3:-0}" inst="${FAC_REMOTE_DEPS_INSTALL:-on}"
  printf 'PLAN_B64=%s\nRW=%s\nROUT=%s\nDEPS_INSTALL=%s\nDEPS_GATE=%s\nREPO_KEY=%s\n' "$b64" "$(q "$RW")" "$(q "$ROUT")" "$(q "$inst")" "$(q "$gate")" "$(q "$REPO_KEY")"
  printf 'TOOLS_KIT=%s\nexport FAC_REMOTE_DEPS_LOCK_WAIT=%s\n' "$(q "$KIT")" "$(q "${FAC_REMOTE_DEPS_LOCK_WAIT:-}")"
  [ -n "$noguard" ] || printf '%s\n' "$TOOLGUARD"
  cat <<'EOD'
(
set +e
plan="$(printf '%s' "$PLAN_B64" | base64 -d 2>/dev/null || printf '%s' "$PLAN_B64" | base64 -D 2>/dev/null)"
[ -n "$plan" ] || exit 0
home="${HOME:-}"
if [ -z "$home" ] || [ "$home" = / ]; then echo "远程依赖：家目录说不清，跳过" >&2; exit 0; fi
tools_resolve
tools_guard "deps/$REPO_KEY" dir || { echo "远程依赖：拒绝准备共享缓存：$TOOLS_GUARD_WHY" >&2; exit 3; }
PATH="$home/.local/bin${PATH:+:$PATH}"   # 上面 tools_guard 核过的 $TOOLS_DIR 直接用；不再调 fac_path cli（它重读没守卫的 FAC_TOOLS_DIR）
for _td in "$TOOLS_DIR"/*/bin; do
  [ -d "$_td" ] || continue
  PATH="$_td${PATH:+:$PATH}"
done
export PATH
depsroot="$TOOLS_DIR/deps/$REPO_KEY"
rw="$home/$RW"
outdir="$home/$ROUT"
nodebin=""
if [ -f "$outdir/node-bin" ] && [ ! -L "$outdir/node-bin" ]; then
  nodebin="$(cat "$outdir/node-bin" 2>/dev/null || :)"
  if [ -n "$nodebin" ] && [ -d "$nodebin" ]; then PATH="$nodebin:$PATH"; export PATH; export FAC_EXTRA_PATH="$nodebin"; else nodebin=""; fi
fi
allow="${DEPS_INSTALL:-on}"
case "$allow" in off|0|no|false|OFF|NO|FALSE|False) allow=0;; *) allow=1;; esac
missing_required=0
mkdir -p "$depsroot" 2>/dev/null || { echo "远程依赖：共享缓存目录建不了，跳过：$depsroot" >&2; exit 0; }
tools_guard "deps/$REPO_KEY" dir || { echo "远程依赖：拒绝准备共享缓存：$TOOLS_GUARD_WHY" >&2; exit 3; }
sha256_file() {
  local f="$1" h="" c="sha256sum"
  if command -v "$c" >/dev/null 2>&1; then
    h="$("$c" "$f" 2>/dev/null)"; h="${h%% *}"
  elif command -v shasum >/dev/null 2>&1; then
    h="$(shasum -a 256 "$f" 2>/dev/null)"; h="${h%% *}"
  elif command -v python3 >/dev/null 2>&1; then
    h="$(python3 -c 'import hashlib,sys; print(hashlib.sha256(open(sys.argv[1],"rb").read()).hexdigest())' "$f" 2>/dev/null)"
  fi
  printf '%s' "$h"
}
verify_hash() {   # verify_hash <实际使用的清单文件> <计划哈希> <标签>：核对不了或不符一律拒绝
  local f="$1" want="$2" label="$3" h
  h="$(sha256_file "$f")"
  if [ -z "$h" ] || [ "$h" != "$want" ]; then
    echo "远程依赖：${label} 的 sha256 与计划 ${want:0:16} 不符（实际 ${h:-算不出}），拒绝构建缓存、不写 .ready" >&2
    return 1
  fi
  return 0
}
add_exclude() {
  local e entry="$1"
  [ -d "$rw" ] || return 0
  e="$(git -C "$rw" rev-parse --git-path info/exclude 2>/dev/null)" || return 0
  [ -n "$e" ] || return 0
  case "$e" in /*) ;; *) e="$rw/$e";; esac
  mkdir -p "$(dirname "$e")" 2>/dev/null || :
  [ -f "$e" ] || : > "$e" 2>/dev/null || return 0
  if [ -f "$e" ] && ! grep -qxF "$entry" "$e" 2>/dev/null; then printf '%s\n' "$entry" >> "$e" 2>/dev/null || :; fi
}
link_dep() {
  local cache="$1" inner="$2" name="$3" entry="$4" link target cur parent
  [ -d "$rw" ] || return 0
  target="$cache/$inner"; link="$rw/$name"; parent="${link%/*}"
  if [ "$parent" != "$rw" ] && [ "$parent" != "$link" ]; then
    [ -d "$parent" ] && [ ! -L "$parent" ] || { echo "远程依赖：$name 的父目录不在或不是目录，跳过链接" >&2; return 0; }
  fi
  if [ -L "$link" ]; then
    cur="$(readlink "$link" 2>/dev/null || : )"
    [ "$cur" = "$target" ] || rm -f "$link" 2>/dev/null || :
  fi
  if [ -L "$link" ]; then :
  elif [ -e "$link" ]; then echo "远程依赖：$name 不是软链接，保留原样不覆盖（缓存 ${cache}）" >&2
  else ln -s "$target" "$link" 2>/dev/null && echo "远程依赖：$name 已链接共享缓存 $cache" >&2 || echo "远程依赖：$name 软链接建不了（目标 ${target}）" >&2; fi
  add_exclude "$entry"
  case "$entry" in */) ;; *) add_exclude "$entry/" ;; esac
}
find_ready_cache() {
  local kind="$1" inner="$2" full="$3" d base h
  for d in "$depsroot/$kind"-*; do
    [ -d "$d" ] || continue
    [ ! -L "$d" ] || continue
    base="${d##*/}"; h="${base#${kind}-}"
    case "$h" in ''|*[!0-9a-f]*) continue;; esac
    [ "${#h}" -ge 6 ] || continue
    case "$full" in "$h"*) ;; *) continue;; esac
    if [ -f "$d/.ready" ] && [ ! -L "$d/.ready" ] && [ -d "$d/$inner" ] && [ ! -L "$d/$inner" ]; then printf '%s' "$d"; return 0; fi
  done
  return 1
}
find_incomplete_cache() {
  local kind="$1" inner="$2" full="$3" d base h
  for d in "$depsroot/$kind"-*; do
    [ -d "$d" ] || continue
    [ ! -L "$d" ] || continue
    base="${d##*/}"; h="${base#${kind}-}"
    case "$h" in ''|*[!0-9a-f]*) continue;; esac
    [ "${#h}" -ge 6 ] || continue
    case "$full" in "$h"*) ;; *) continue;; esac
    if [ ! -f "$d/.ready" ] || [ -L "$d/.ready" ] || [ ! -d "$d/$inner" ] || [ -L "$d/$inner" ]; then printf '%s' "$d"; return 0; fi
  done
  return 1
}
lock_take() {
  local lock="$1" wait="${FAC_REMOTE_DEPS_LOCK_WAIT:-120}"
  case "$wait" in ''|*[!0-9]*|0) wait=120;; esac
  if command -v flock >/dev/null 2>&1; then
    if ! { exec 8>"$lock"; } 2>/dev/null; then return 1; fi
    flock -w "$wait" 8 2>/dev/null || { { exec 8>&-; } 2>/dev/null || :; return 1; }
    return 0
  fi
  if command -v python3 >/dev/null 2>&1; then
    if ! { exec 8>"$lock"; } 2>/dev/null; then return 1; fi
    python3 -c '
import fcntl, signal, sys
def give_up(*_): sys.exit(1)
w = int(sys.argv[2])
if w > 0: signal.alarm(w)
else: sys.exit(1)
signal.signal(signal.SIGALRM, give_up)
fcntl.flock(int(sys.argv[1]), fcntl.LOCK_EX)
' 8 "$wait" >/dev/null 2>&1 || { { exec 8>&-; } 2>/dev/null || :; return 1; }
    return 0
  fi
  return 2
}
publish_ready() {
  local final="$1" hash="$2" rel="$3"
  [ -d "$final" ] && [ ! -L "$final" ] || return 1
  tools_guard "$rel" dir || { echo "远程依赖：拒绝写缓存完成标记：$TOOLS_GUARD_WHY" >&2; return 3; }
  tools_guard "$rel/.ready" file || { echo "远程依赖：拒绝写缓存完成标记：$TOOLS_GUARD_WHY" >&2; return 3; }
  if [ -L "$final/.ready.tmp.$$" ] || [ -e "$final/.ready.tmp.$$" ]; then echo "远程依赖：完成标记暂存文件已存在或是软链接：$final/.ready.tmp.$$" >&2; return 1; fi
  printf '%s\n' "$hash" > "$final/.ready.tmp.$$" 2>/dev/null || return 1
  mv -f "$final/.ready.tmp.$$" "$final/.ready" 2>/dev/null || { rm -f "$final/.ready.tmp.$$" 2>/dev/null || :; return 1; }
  chmod -R a-w "$final" 2>/dev/null || return 1
  return 0
}
clean_cache_dir() {
  local final="$1" rel="$2"
  tools_guard "$rel" dir || { echo "远程依赖：拒绝清理缓存：$TOOLS_GUARD_WHY" >&2; return 3; }
  chmod -R u+w "$final" 2>/dev/null || :
  rm -rf "$final" 2>/dev/null || :
  return 0
}
while IFS=$'\t' read -r kind full rel slot rel_dir lock_name manager; do
  [ -n "${kind:-}" ] || continue
  case "$kind" in node|py) ;; *) continue;; esac
  case "$full" in ''|*[!0-9a-f]*) continue;; esac
  [ "${#full}" -ge 32 ] || continue
  case "$rel" in ''|/*|../*|*/../*|*'/..'|*' '*|*$'\t'*|*$'\n'*|*$'\r'*) continue;; esac
  [ -n "${rel_dir:-}" ] || rel_dir="$(dirname "$rel")"
  case "$rel_dir" in /*|..|../*|*/../*|*'/..'|*' '*|*$'\t'*|*$'\n'*|*$'\r'*) continue;; esac
  [ -n "${slot:-}" ] || slot="$(basename "$rel")"
  case "$slot" in ''|*[!A-Za-z0-9._-]*) slot="$(basename "$rel")";; esac
  if [ "$kind" = node ]; then
    inner="node_modules"; tool="${manager:-npm}"
    if [ "$rel_dir" = "." ]; then name="node_modules"; entry="node_modules"; else name="$rel_dir/node_modules"; entry="/$rel_dir/node_modules"; fi
  else
    inner=".venv"; tool="python3"
    if [ "$rel_dir" = "." ]; then name=".venv"; entry=".venv"; else name="$rel_dir/.venv"; entry="/$rel_dir/.venv"; fi
  fi
  hit="$(find_ready_cache "$kind" "$inner" "$full")"
  if [ -z "$hit" ]; then
    incomplete="$(find_incomplete_cache "$kind" "$inner" "$full")"
    if [ "$allow" != 1 ]; then
      if [ -n "$incomplete" ]; then echo "远程依赖：缓存未就绪（缺 .ready）不复用：${incomplete}；安装已关（FAC_REMOTE_DEPS_INSTALL=${DEPS_INSTALL}），跳过" >&2
      else echo "远程依赖：缓存未命中（$kind-${full:0:16}），安装已关（FAC_REMOTE_DEPS_INSTALL=${DEPS_INSTALL}），降级跳过" >&2; fi
    elif ! command -v "$tool" >/dev/null 2>&1; then
      if [ -n "$incomplete" ]; then echo "远程依赖：缓存未就绪（缺 .ready）不复用：${incomplete}；远程没有 ${tool}，降级跳过" >&2
      else echo "远程依赖：缓存未命中（$kind-${full:0:16}），远程没有 ${tool}，降级跳过安装" >&2; fi
    else
      (
        rel_final="deps/$REPO_KEY/$kind-$full"
        lockrel="deps/$REPO_KEY/.lock-$kind-${full:0:16}"
        tools_guard "$lockrel" file || { echo "远程依赖：拒绝写入安装锁 ${lockrel}：$TOOLS_GUARD_WHY" >&2; exit 3; }
        lock="$depsroot/.lock-$kind-${full:0:16}"
        lock_take "$lock"; lr=$?
        if [ "$lr" = 2 ]; then echo "远程依赖：没有 flock 也没有 python3，无法加锁，跳过安装：$kind-${full:0:16}" >&2; exit 0; fi
        if [ "$lr" != 0 ]; then echo "远程依赖：等安装锁失败或超时，跳过：$lock" >&2; exit 0; fi
        hit="$(find_ready_cache "$kind" "$inner" "$full")"
        if [ -n "$hit" ]; then exit 0; fi
        tools_guard "$rel_final" dir || { echo "远程依赖：拒绝操作共享缓存 ${rel_final}：$TOOLS_GUARD_WHY" >&2; exit 3; }
        final="$depsroot/$kind-$full"
        m="$outdir/deps-manifest/$slot"
        if [ ! -f "$m" ] || [ -L "$m" ]; then m="$outdir/deps-manifest/$(basename "$rel")"; fi
        if [ ! -f "$m" ] || [ -L "$m" ]; then m="$rw/$rel"; fi
        if [ ! -f "$m" ] || [ -L "$m" ]; then echo "远程依赖：找不到清单文件 ${rel}，降级跳过安装（$kind-${full:0:16}）" >&2; exit 0; fi
        verify_hash "$m" "$full" "清单 ${rel}" || exit 1
        if [ "$kind" = node ]; then
          tmp="$depsroot/.tmp-node-$$"
          tools_guard "deps/$REPO_KEY/.tmp-node-$$" dir || { echo "远程依赖：拒绝操作临时缓存目录：$TOOLS_GUARD_WHY" >&2; exit 3; }
          rm -rf "$tmp" 2>/dev/null || :
          if ! mkdir -p "$tmp" 2>/dev/null; then echo "远程依赖：临时目录建不了，降级跳过安装" >&2; exit 0; fi
          tools_guard "deps/$REPO_KEY/.tmp-node-$$" dir || { echo "远程依赖：拒绝操作临时缓存目录：$TOOLS_GUARD_WHY" >&2; exit 3; }
          mname="package-lock.json"; cmd="npm ci --no-audit --no-fund"
          case "${manager:-npm}" in pnpm) mname="pnpm-lock.yaml"; cmd="pnpm install --frozen-lockfile";; yarn) mname="yarn.lock"; cmd="yarn install --frozen-lockfile";; esac
          cp "$m" "$tmp/$mname" 2>/dev/null || { echo "远程依赖：清单 ${rel} 拷进构建目录失败，降级跳过安装（$kind-${full:0:16}）" >&2; exit 1; }
          verify_hash "$tmp/$mname" "$full" "拷进构建目录的 ${rel}" || exit 1
          if [ "$rel_dir" = "." ]; then pj="$outdir/deps-manifest/package.json"; [ -f "$pj" ] || pj="$rw/package.json"
          else pj="$outdir/deps-manifest/$slot.package.json"; [ -f "$pj" ] || pj="$rw/$rel_dir/package.json"; fi
          [ -f "$pj" ] && [ ! -L "$pj" ] && cp "$pj" "$tmp/package.json" 2>/dev/null || :
          if ( cd "$tmp" && $cmd >"$tmp/.install.log" 2>&1 ) && [ -d "$tmp/node_modules" ] && [ ! -L "$tmp/node_modules" ]; then
            if [ -e "$final" ] || [ -L "$final" ]; then clean_cache_dir "$final" "$rel_final" || exit 3; fi
            if ! verify_hash "$tmp/$mname" "$full" "发布 .ready 前的 ${rel}"; then exit 1; fi
            if mkdir -p "$final" 2>/dev/null && mv "$tmp/node_modules" "$final/node_modules" 2>/dev/null; then
              publish_ready "$final" "$full" "$rel_final"; prc=$?
              if [ "$prc" = 0 ]; then echo "远程依赖：已构建共享缓存 $final" >&2
              elif [ "$prc" = 3 ]; then exit 3
              else echo "远程依赖：写完成标记 .ready 或设只读失败，放弃这份缓存：$final" >&2; clean_cache_dir "$final" "$rel_final" || exit 3; fi
            else echo "远程依赖：node_modules 移进共享缓存失败，降级跳过（$kind-${full:0:16}）" >&2; fi
          else
            echo "远程依赖：npm ci 安装失败（$kind-${full:0:16}，清单 ${rel}），降级跳过，工作树未改" >&2
          fi
          chmod -R u+w "$tmp" 2>/dev/null || :; rm -rf "$tmp" 2>/dev/null || :
        else
          if [ -e "$final" ] || [ -L "$final" ]; then clean_cache_dir "$final" "$rel_final" || exit 3; fi
          if mkdir -p "$final" 2>/dev/null; then
            if python3 -m venv "$final/.venv" >"$final/.install.log" 2>&1 && [ -x "$final/.venv/bin/python" ]; then
              if ! verify_hash "$m" "$full" "安装前的 ${rel}"; then clean_cache_dir "$final" "$rel_final" || exit 3; exit 1; fi
              if ( cd "$(dirname "$m")" 2>/dev/null || cd "$rw" 2>/dev/null || cd "$final"; "$final/.venv/bin/python" -m pip install -q -r "$m" ) >>"$final/.install.log" 2>&1; then
                if ! verify_hash "$m" "$full" "发布 .ready 前的 ${rel}"; then clean_cache_dir "$final" "$rel_final" || exit 3; exit 1; fi
                publish_ready "$final" "$full" "$rel_final"; prc=$?
                if [ "$prc" = 0 ]; then echo "远程依赖：已构建共享缓存 $final" >&2
                elif [ "$prc" = 3 ]; then exit 3
                else echo "远程依赖：写完成标记 .ready 或设只读失败，放弃这份缓存：$final" >&2; clean_cache_dir "$final" "$rel_final" || exit 3; fi
              else
                echo "远程依赖：pip 安装失败（$kind-${full:0:16}，清单 ${rel}），降级跳过，工作树未改" >&2; clean_cache_dir "$final" "$rel_final" || exit 3
              fi
            else
              echo "远程依赖：python3 -m venv 失败（$kind-${full:0:16}，清单 ${rel}），降级跳过，工作树未改" >&2; clean_cache_dir "$final" "$rel_final" || exit 3
            fi
          else echo "远程依赖：共享缓存目录建不了，降级跳过（$kind-${full:0:16}）" >&2; fi
        fi
        { exec 8>&-; } 2>/dev/null || :
      ); brc=$?
      if [ "$brc" = 3 ]; then exit 3; fi
      if [ "$brc" != 0 ]; then echo "远程依赖：$kind-${full:0:16} 备场失败，降级继续" >&2; fi
      hit="$(find_ready_cache "$kind" "$inner" "$full")"
    fi
  fi
  if [ -n "$hit" ]; then link_dep "$hit" "$inner" "$name" "$entry";
  elif [ "${DEPS_GATE:-0}" = 1 ] && [ "$rel_dir" != "." ]; then
    missing_required=1
    echo "远程依赖：缺少必填子目录依赖缓存（${rel_dir}/${inner}，清单 ${rel}），当前离线或无法构建；prepare 提前退出" >&2
  fi
done <<<"$plan"
if [ "${missing_required:-0}" = 1 ] && [ "${DEPS_GATE:-0}" = 1 ]; then exit 4; fi
exit 0
)
EOD
}
remote_deps_b64() {   # 有清单且未关时打 plan 的 base64；否则返回 1（不连远程、零开销）
  local plan
  plan="$(remote_deps_plan)" || return 1
  [ -n "$plan" ] || return 1
  printf '%s' "$plan" | base64 | tr -d '\n'
}
# deps_out_check <dir|file> [文件名]：远端同步 deps-manifest 前逐级核 $ROUT、$ROUT/deps-manifest 与目标文件
# 每一级非软链接、真路径严格等于家目录真路径拼出的预期位置；dir 模式负责建 deps-manifest（建前后都核），file 模式核目标文件不是软链接/不是目录
# 失败原因放 DEP_WHY，返回 1；调用方核不过绝不执行 mkdir/rsync（rsync 会跟随目标侧软链接）
deps_out_check() {
  local mode="$1" name="${2:-}" out rc
  DEP_WHY=""
  out="$(rsh "mode=$(q "$mode")
job=$(q "$JOB")
name=$(q "$name")
home=\"\${HOME:-}\"
home=\"\${home%/}\"
{ [ -n \"\$home\" ] && [ \"\$home\" != / ]; } || { echo '家目录说不清，拒绝同步 deps-manifest'; exit 3; }
hr=\"\$(cd \"\$home\" 2>/dev/null && pwd -P)\" || { echo '家目录进不去，拒绝同步 deps-manifest'; exit 3; }
rel=\"fac/out/\$job/deps-manifest\"
base=\"\"
if [ \"\$mode\" = file ]; then
  case \"\$name\" in ''|.*|*/*) echo \"依赖清单文件名不对：\$name\"; exit 3;; esac
  rel=\"\$rel/\$name\"; base=\"\$name\"
fi
walk() {
  local cur exp part oldifs real d
  cur=\"\$home\"; exp=\"\$hr\"; set -f; oldifs=\"\$IFS\"; IFS=/
  for part in \$rel; do
    IFS=\"\$oldifs\"
    if [ -z \"\$part\" ] || [ \"\$part\" = . ] || [ \"\$part\" = .. ]; then set +f; IFS=\"\$oldifs\"; echo \"路径段不对：\$rel\"; return 3; fi
    cur=\"\$cur/\$part\"; exp=\"\$exp/\$part\"
    if [ -L \"\$cur\" ]; then set +f; IFS=\"\$oldifs\"; echo \"\$part 是软链接，拒绝同步 deps-manifest（不跟随写入）\"; return 3; fi
    if [ -e \"\$cur\" ]; then
      if [ \"\$mode\" = file ] && [ \"\$cur\" = \"\$home/\$rel\" ]; then
        if [ ! -f \"\$cur\" ]; then set +f; IFS=\"\$oldifs\"; echo \"目标 \$rel 不是普通文件，拒绝同步\"; return 3; fi
        d=\"\$(cd \"\${cur%/*}\" 2>/dev/null && pwd -P)\" || { set +f; IFS=\"\$oldifs\"; echo \"目标 \$rel 进不去，拒绝同步\"; return 3; }
        real=\"\$d/\$base\"
      else
        if [ ! -d \"\$cur\" ]; then set +f; IFS=\"\$oldifs\"; echo \"\$part 不是目录，拒绝同步 deps-manifest\"; return 3; fi
        real=\"\$(cd \"\$cur\" 2>/dev/null && pwd -P)\" || { set +f; IFS=\"\$oldifs\"; echo \"\$part 进不去，拒绝同步 deps-manifest\"; return 3; }
      fi
      if [ \"\$real\" != \"\$exp\" ]; then set +f; IFS=\"\$oldifs\"; echo \"\$rel 的真路径 \$real 不在预期位置 \${exp}，拒绝同步 deps-manifest\"; return 3; fi
    fi
    IFS=/
  done
  set +f; IFS=\"\$oldifs\"
  return 0
}
walk || exit 3
if [ \"\$mode\" = dir ]; then
  mkdir -p \"\$home/\$rel\" 2>/dev/null || { echo \"deps-manifest 目录建不了：\$rel\"; exit 4; }
  walk || exit 3
fi
exit 0" 2>&1)"; rc=$?
  [ "$rc" = 0 ] && return 0
  DEP_WHY="$(printf '%s\n' "$out" | tail -n 1)"
  [ -n "$DEP_WHY" ] || DEP_WHY="校验没通过（$(twhy "$rc" "$T_SSH")）"
  return 1
}
remote_deps_apply() {   # <prepare|stage>：暂存多目录清单（槽位 ID + 根目录旧名兼容）到远端 deps-manifest；prepare 时执行前置校验
  local mode="${1:-prepare}" plan b64 rc rel slot rel_dir lock_name manager dk dh ln mg base pj gate stage
  plan="$(remote_deps_plan)" || plan=""
  [ -n "$plan" ] || return 0
  gate=0; [ "$mode" = prepare ] && gate=1
  stage=0; case "$mode" in prepare|stage) stage=1;; esac
  inst="${FAC_REMOTE_DEPS_INSTALL:-on}"
  case "$inst" in off|0|no|false|OFF|NO|FALSE|False) ;; *)
    if [ "$stage" = 1 ] && [ -z "${FAC_REMOTE_DEPS_SKIP_STAGE:-}" ]; then
      deps_out_check dir || { echo "拒绝同步依赖清单到远端 $ROUT/deps-manifest：${DEP_WHY}" >&2; return 1; }
      while IFS=$'\t' read -r dk dh rel slot rel_dir lock_name manager; do
        [ -n "${rel:-}" ] || continue
        dep_local_guard "$rel" || continue
        [ -f "$WT/$rel" ] || continue
        case "${slot:-}" in ''|*[!A-Za-z0-9._-]*) slot="$(basename "$rel")";; esac
        base="$slot"
        deps_out_check file "$base" || { echo "拒绝同步依赖清单到远端 $ROUT/deps-manifest/${base}：${DEP_WHY}" >&2; return 1; }
        xfer rsync -a "$WT/$rel" "$H:$ROUT/deps-manifest/$base" >/dev/null 2>&1 || :
        if [ "${rel_dir:-.}" = "." ]; then
          base="$(basename "$rel")"
          if [ "$base" != "$slot" ]; then
            deps_out_check file "$base" || { echo "拒绝同步依赖清单到远端 $ROUT/deps-manifest/${base}：${DEP_WHY}" >&2; return 1; }
            xfer rsync -a "$WT/$rel" "$H:$ROUT/deps-manifest/$base" >/dev/null 2>&1 || :
          fi
        fi
      done <<<"$plan"
      if printf '%s\n' "$plan" | grep -q '^node	'; then
        if [ -e "$WT/package.json" ] || [ -L "$WT/package.json" ]; then
          if dep_local_guard "package.json" && [ -f "$WT/package.json" ]; then
            deps_out_check file "package.json" || { echo "拒绝同步依赖清单到远端 $ROUT/deps-manifest/package.json：${DEP_WHY}" >&2; return 1; }
            xfer rsync -a "$WT/package.json" "$H:$ROUT/deps-manifest/package.json" >/dev/null 2>&1 || :
          fi
        fi
        while IFS=$'\t' read -r dk dh rel slot rel_dir lock_name manager; do
          [ "$dk" = node ] || continue
          [ -n "${rel_dir:-}" ] && [ "$rel_dir" != "." ] || continue
          case "${slot:-}" in ''|*[!A-Za-z0-9._-]*) continue;; esac
          pj="$rel_dir/package.json"
          dep_local_guard "$pj" || continue
          [ -f "$WT/$pj" ] || continue
          base="$slot.package.json"
          deps_out_check file "$base" || { echo "拒绝同步依赖清单到远端 $ROUT/deps-manifest/${base}：${DEP_WHY}" >&2; return 1; }
          xfer rsync -a "$WT/$pj" "$H:$ROUT/deps-manifest/$base" >/dev/null 2>&1 || :
        done <<<"$plan"
      fi
    fi ;;
  esac
  b64="$(printf '%s' "$plan" | base64 | tr -d '\n')"
  rsh "$(deps_script_body "$b64" "" "$gate")"; rc=$?
  if [ "$rc" = 3 ]; then echo "拒绝准备远程依赖：共享缓存路径越界或是软链接（见上），未写入、未删除" >&2; return 1; fi
  if [ "$rc" = 4 ]; then echo "远程依赖：缺少必填子目录依赖缓存，prepare 提前退出，请换一台已备好缓存的机器" >&2; return 1; fi
  if [ "$rc" != 0 ]; then echo "远程依赖：准备命令失败（$(twhy "$rc" "$T_SSH")），降级继续" >&2; fi
  return 0
}
# ── 远程这份能不能丢：只此一处 ──
# 正常收尾、超时收尾、恢复命令（都是 pull）、重派前拉回（push）全先问 settle（下面要 -f 推、start 要删远程工作目录重新克隆，都先问）。三样全核过才返回 0：
#   ① 远程工作目录的 HEAD（按提交号核，不看分支名）已在本机仓库；② 远程工作目录没有未提交的改动（有就先收成 WIP、推上、拉回，再核）；
#   ③ 本轮推回的退出码是 0（runner 留在 push.rc 的；这一轮自己推过就看这一轮的）。
# 任一不过：不删远程工作目录、占用标保留、打恢复命令、返回 1。调用方拿到 0 以后才许删目录（destroy files）、释放占用、报成功。
# ── 远程那头删活的目录以前先验，只此一处（GUARD 嵌进每条要删东西的远程脚本，在远程的 bash 里跑）：宁可少删不可错删 ──
# 删 ~/fac/out/<活名>、~/fac/work/<活名>、短临时目录的只有 rmdel、rmtmp（rmjob、sweep_dirs、start 重派前删旧克隆都从这两个走），别处不再自己 rm -rf 这几种目录
#   （换 kit 时拆的是这次脚本自己刚建的临时目录、锁目录，不在此列）。okname <活名>：活名合规。delok <out|work> <活名>：只核不删——路径只能是 ~/fac/out/<活名>、
#   ~/fac/work/<活名>（活名那一级下面不再有路径），从 ~/fac 起到目标逐级不许是软链接、不许不是目录（家目录自己是不是软链接不管），真路径要等于家目录真路径拼出来的
#   那一个。核不过把原因放进 DELWHY、返回非 0，什么都不动。rmdel 同 delok，核过才删。rmtmp <活名>：结果目录核过才读它的 tmpdir，短临时目录只认 /tmp/fac-<uid>/<活名>、
#   逐级不是软链接、属主是自己。owner、leftover、busy、touched：扫残留时问“哪台主控机派的、有被忽略的文件吗、有人在用吗、最近动过吗”
# 没进提交的东西里去掉 fac 拷进去的参考资料 _ref/（git status 短格式，一行一个）。文件名带中文、空格时 git 给整个路径加引号，也认。
# 改名、复制的行（头两格有 R 或 C）一律留着：从 _ref/ 改名出去的是产品改动，当成参考资料滤掉，没提交的代码就跟着远程目录一起删了
not_ref() { grep -v '^[^RC][^RC] "\{0,1\}_ref/'; }
IFS= read -r -d '' GUARD <<'EOG' || :
okname() { case "$1" in ''|.*|*/*|*..*|-*|*' '*|*$'\t'*) return 1;; esac; return 0; }   # 和 fac 的 okjob 同一条，另加：带空格、制表的不算活名（拼进远程脚本、挨个删时不跟这种名字）
DELWHY=""
delok() {
  local kind="$1" rel p part hr real
  DELWHY=""
  case "$kind" in out) rel="fac/out/$2";; work) rel="fac/work/$2";; *) DELWHY="不删：只认 out、work 两种，收到的是 ${kind}"; return 3;; esac
  p="$HOME/$rel"
  { [ -n "${HOME:-}" ] && [ "$HOME" != / ] && okname "$2"; } || { DELWHY="不删 ${p}：家目录或活名说不清"; return 3; }
  for part in "$HOME/fac" "${p%/*/*}" "${p%/*}" "$p"; do   # ~/fac、~/fac/out、~/fac/out/<活名>：哪一级是软链接都会删到别处去
    if [ -L "$part" ]; then DELWHY="不删 ${p}：${part} 是软链接，删下去会删到别处"; return 3; fi
    if [ -e "$part" ] && [ ! -d "$part" ]; then DELWHY="不删 ${p}：${part} 不是目录"; return 3; fi
  done
  [ -e "$p" ] || return 0   # 已经不在了：没什么可删
  hr="$(cd "$HOME" 2>/dev/null && pwd -P)" && real="$(cd "$p" 2>/dev/null && pwd -P)" || { DELWHY="不删 ${p}：进不去，看不清真路径"; return 3; }
  [ "$real" = "$hr/$rel" ] || { DELWHY="不删 ${p}：真路径是 ${real}，不是 ${hr}/${rel}"; return 3; }
  return 0
}
# rmwarn：远程清理留下清不掉的临时残留时留一行警告（标准错误和 ~/fac/cleanup.log）
rmwarn() { echo "警告：$*" >&2; if [ -n "${HOME:-}" ]; then mkdir -p "$HOME/fac" 2>/dev/null && printf '%s\n' "警告：$*" >> "$HOME/fac/cleanup.log" 2>/dev/null || :; fi; }
# rmin_try <路径>：先普通 rm -rf；权限不够（Docker 留下的 root 属主文件常把目录卡住）先 chmod -R u+rwX 再删；
# 还不行且本机有无特权容器运行时就只挂父目录按名字删。删掉返回 0，确实删不掉返回 1
rmin_try() {
  local p="$1" base name rt
  rm -rf -- "$p" 2>/dev/null || :
  [ -e "$p" ] || [ -L "$p" ] || return 0
  chmod -R u+rwX -- "$p" 2>/dev/null || :
  rm -rf -- "$p" 2>/dev/null || :
  [ -e "$p" ] || [ -L "$p" ] || return 0
  case "$p" in /*) base="$p";; *) base="$PWD/${p#./}";; esac
  name="$(basename "$base")"
  for rt in docker podman; do
    command -v "$rt" >/dev/null 2>&1 || continue
    { [ -S /var/run/docker.sock ] || [ -S "${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/docker.sock" ] || [ -S "${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/podman/podman.sock" ]; } || continue
    "$rt" run --rm --pull=never --network none --privileged=false -v "$(dirname "$base")":/w -w /w alpine sh -c 'rm -rf -- "./$1"' sh "$name" >/dev/null 2>&1 || :
    [ -e "$p" ] || [ -L "$p" ] || return 0
  done
  return 1
}
# rmin_temp_ok <父目录真路径> <名字>：实在删不掉时，只有临时路径（_tmp/、tmp/、短临时目录）的残留才放行并记警告
rmin_temp_ok() {
  local d="$1" n="$2" target left f rel ok=0
  target="$d/$n"
  case "$d" in /tmp/fac-*) ok=1;; esac
  case "$n" in tmp|_tmp|tmpdir) ok=1;; esac
  if [ "$ok" = 1 ]; then rmwarn "远程临时目录清不掉（多半是 Docker 留下的 root 属主文件），已跳过，不影响已拉回的代码：$target"; return 0; fi
  left="$(find "$target" -print 2>/dev/null)" || return 1
  [ -n "$left" ] || return 0
  while IFS= read -r f; do
    [ "$f" = "$target" ] && continue
    rel="${f#"$target"/}"
    case "$rel" in _tmp|_tmp/*|tmp|tmp/*) ;; *) return 1;; esac
  done <<<"$left"
  rmwarn "远程清理只留下临时残留（多半是 Docker 留下的 root 属主文件），不影响已拉回的代码：${target}（只剩 _tmp/、tmp/ 里的东西）"
  return 0
}
# rmin <父目录> <名字…>：先进父目录、核真路径，再按相对名删。核完以后父目录哪一级被换成软链接，进去的就不是它，不删；进去以后再换也影响不到已经站进来的这一个
rmin() {
  local d="$1" hr n; shift
  case "$d" in "$HOME/"*) hr="$(cd "$HOME" 2>/dev/null && pwd -P)" || return 1; hr="$hr/${d#"$HOME/"}";; /tmp/*) hr="$(cd /tmp 2>/dev/null && pwd -P)" || return 1; hr="$hr/${d#/tmp/}";; *) return 1;; esac
  ( cd "$d" 2>/dev/null && [ "$(pwd -P)" = "$hr" ] || exit 1
    for n in "$@"; do
      [ -e "./$n" ] || [ -L "./$n" ] || continue
      rmin_try "./$n" && continue
      rmin_temp_ok "$PWD" "$n" || exit 1
    done )
}
rmdel() {   # rmdel <out|work> <活名>：delok 核过才删；核不过 DELWHY 里有原因，返回非 0
  delok "$@" || return 3
  [ -e "$HOME/fac/$1/$2" ] || return 0
  [ "$1" != work ] || reap "$HOME/fac/work/$2"
  rmin "$HOME/fac/$1" "$2" || { DELWHY="删不掉 $HOME/fac/$1/$2（或核完以后目录被换过）"; return 4; }
  return 0
}
rmtmp() {   # rmtmp <活名>：这件活的临时目录。结果目录先核过才读它里面的 tmpdir；短临时目录（start 路径太长时登记的）只认 /tmp/fac-<uid>/<活名>
  local o t="" part
  delok out "$1" || { DELWHY="${DELWHY}（临时目录在它里面，也不碰）"; return 3; }
  o="$HOME/fac/out/$1"
  [ -e "$o" ] || return 0
  if [ -e "$o/tmpdir" ] || [ -L "$o/tmpdir" ]; then
    [ ! -f "$o/tmpdir" ] || [ -L "$o/tmpdir" ] || ! IFS= read -r t < "$o/tmpdir" 2>/dev/null || [ "$t" != "/tmp/fac-$(id -u)/$(export LC_ALL=C; printf '%q' "$1")" ] || t="/tmp/fac-$(id -u)/$1"   # 0.11 写下的中文活名是转义过的样子，认得出就是同一个目录
    if [ ! -f "$o/tmpdir" ] || [ -L "$o/tmpdir" ] || [ "$t" != "/tmp/fac-$(id -u)/$1" ]; then
      DELWHY="不删 ${o}：里面的 tmpdir 记的不是 /tmp/fac-$(id -u)/$1 这一种写法，短临时目录说不清"; return 3
    fi
    for part in "/tmp/fac-$(id -u)" "$t"; do   # 短目录这两级在的话：不是软链接、是目录、属主是自己（/tmp 里人人都建得了）
      if [ -L "$part" ] || { [ -e "$part" ] && { [ ! -d "$part" ] || [ ! -O "$part" ]; }; }; then DELWHY="不删 ${o}：短临时目录 ${t} 这两级里有软链接、不是目录、或不是自己的"; return 3; fi
    done
    [ ! -e "$t" ] || rmin "${t%/*}" "$1" || { DELWHY="删不掉短临时目录 ${t}（或核完以后目录被换过）"; return 4; }
  fi
  rmin "$o" tmp tmpdir || { DELWHY="删不掉 ${o} 里的临时目录（或核完以后目录被换过）"; return 4; }
  return 0
}
# cwds：这台机器上每个进程的工作目录，一行“<pid> <目录>”，一次列完。有 /proc 用它，没有（macOS）用 lsof；两样都没有，或列出来的连自己都不在里面，返回非 0——看不清，调用的人按“有人在用”算
cwds() { local l=""
  if [ -d /proc/self ]; then l="$(ls -l /proc/[0-9]*/cwd 2>/dev/null | sed -n 's#^.* /proc/\([0-9]*\)/cwd -> #\1 #p')"
  elif command -v lsof >/dev/null 2>&1; then l="$(lsof -a -d cwd -Fpn 2>/dev/null | awk '/^p/{p=substr($0,2)} /^n/{print p " " substr($0,2)}')"; fi
  case "
$l" in *"
$$ "*) printf '%s\n' "$l";; *) return 1;; esac; }
inside() { local r; for d in "$@"; do r="$(cd "$d" 2>/dev/null && pwd -P)" || continue; printf '%s\n' "$CW" | awk -v r="$r" '{p=$1; sub(/^[0-9]+ /,""); if ($0==r || index($0, r "/")==1) print p}'; done; }   # inside <目录…>：CW（cwds 的输出）里站在这几个目录里的 pid，按真路径比
cmdof() { if [ -r "/proc/$1/cmdline" ]; then tr '\0' ' ' < "/proc/$1/cmdline" 2>/dev/null; else ps -o command= -p "$1" 2>/dev/null; fi; }
# 有的云端机器自带后台服务，看到新克隆就往里放 git cat-file --batch…、git check-ignore --stdin 这类助手，工作目录停在克隆里、几个小时不退（2026-12-15 查实，一台上有 20 多个）：
# 只读对象、不是工人，不算有人在用；真要删目录时先收掉，不然它攥着已删的文件，空间还不回来
githelper() { case "$(cmdof "$1")" in git\ cat-file\ --batch*|*git\ cat-file\ --batch*|git\ check-ignore\ *--stdin*|*git\ check-ignore\ *--stdin*) return 0;; esac; return 1; }   # githelper <pid>：只认从标准输入收问题的只读 git 助手（允许带绝对路径的 git）
reap() { local p CW; CW="$(cwds)" || return 0; for p in $(inside "$1"); do githelper "$p" && kill "$p" 2>/dev/null; done; return 0; }   # reap <目录>：收掉停在里面的 git 助手
# reapgone [活名]：停掉工作目录已经删了还在跑的进程（工人自己开的浏览器、服务，没带这一轮的令牌，按令牌停不到）。2026-12-15：一个无头浏览器留在删掉的目录里画三维画了
# 一小时四十多分钟，占着 6.5 个核，派活的以为那台机器满了。只认 ~/fac/work/ 底下、系统标了“已删”的；不给活名就是这台上所有的。只有 /proc 的系统标得出，别处不做
reapgone() { local r p ps="" CW; [ -d /proc/self ] && CW="$(cwds)" && r="$(cd "$HOME" 2>/dev/null && pwd -P)/fac/work/" || return 0
  ps="$(printf '%s\n' "$CW" | awk -v r="$r" -v j="${1:-}" '{p=$1; sub(/^[0-9]+ /,"")} index($0,r)==1 && / \(deleted\)$/ {n=substr($0,length(r)+1); sub(/ \(deleted\)$/,"",n); sub(/\/.*/,"",n); if (j=="" || n==j) print p " " n}' | while read -r p n; do [ -e "$r$n" ] || echo "$p"; done)"   # 活的目录还在就不动：只是进程待过的子目录删了又建（重新构建），那件活多半还在跑
  [ -n "$ps" ] || return 0
  kill $ps 2>/dev/null; sleep 1; for p in $ps; do kill -0 "$p" 2>/dev/null && kill -9 "$p" 2>/dev/null; done
  echo "停掉 $(printf '%s\n' "$ps" | grep -c .) 个进程：工作目录已经删了还在跑"; return 0; }
# reapdone：收掉已经结束（结果目录里有 rc，而且满 30 分钟）、主控机上没有它占用的残留进程。
# 只认 cwd 在 ~/fac/work/<活名>、~/fac/out/<活名> 里的，或带着这件活登记过的 FAC_RUN_TOKEN 的（父进程是一也不管）；
# 判断不了是谁的不动。先 TERM 后 KILL，记一行（~/fac/reap.log 和标准输出）。SKIP 是正在用的（本机占用登记里的）和这次要派的活
reapdone() {
  local o w n p q tok pids clean left st secs now ro rw cw line i pid ctlv mins
  secs="${FAC_REAP_DONE_S:-1800}"; case "$secs" in ''|*[!0-9]*|0) secs=1800;; esac
  mins=$(( (secs + 59) / 60 )); [ "$mins" -ge 1 ] || mins=1
  now="$(date +%s)"
  [ -d "$HOME/fac/out" ] || return 0
  for o in "$HOME"/fac/out/*; do
    [ -d "$o" ] && [ ! -L "$o" ] || continue
    n="${o##*/}"
    okname "$n" || continue
    if [ -e "$o/fac-ctl" ] || [ -L "$o/fac-ctl" ]; then
      if [ ! -f "$o/fac-ctl" ] || [ -L "$o/fac-ctl" ]; then continue; fi
      ctlv="$(sed -n 's/^FAC_CTL=//p' "$o/fac-ctl" 2>/dev/null | head -1)"
      [ -n "$ctlv" ] || continue
      if [ -n "${CTL:-}" ] && [ "$ctlv" != "$CTL" ]; then continue; fi
    fi
    case " ${SKIP:-} " in *" $n "*) continue;; esac
    if [ -n "${JOB:-}" ] && [ "$n" = "$JOB" ]; then continue; fi
    [ -f "$o/rc" ] && [ ! -L "$o/rc" ] || continue
    [ -z "$(find "$o/rc" -mmin -"$mins" -print 2>/dev/null | head -1)" ] || continue
    w="$HOME/fac/work/$n"
    if [ -L "$w" ]; then continue; fi
    if [ -e "$w" ] && [ ! -d "$w" ]; then continue; fi
    ro="$(cd "$o" 2>/dev/null && pwd -P)" || continue
    rw=""; { [ ! -d "$w" ] || rw="$(cd "$w" 2>/dev/null && pwd -P)"; } || continue
    pids=""
    if cw="$(cwds 2>/dev/null)"; then
      pids="$(printf '%s\n' "$cw" | awk -v ro="$ro" -v rw="$rw" '{p=$1; sub(/^[0-9]+ /,""); if ($0==ro || index($0, ro "/")==1 || (rw!="" && ($0==rw || index($0, rw "/")==1))) print p}' | tr '\n' ' ')"
    fi
    tok=""; [ -f "$o/run.env" ] && tok="$(sed -n 's/^FAC_RUN_TOKEN=//p' "$o/run.env" 2>/dev/null | head -1)"
    case "$tok" in ''|*[!A-Za-z0-9_-]*) tok="";; esac
    if [ -n "$tok" ]; then
      if [ -d /proc ]; then
        for p in /proc/[0-9]*/environ; do
          [ -r "$p" ] || continue
          pid="${p#/proc/}"; pid="${pid%/environ}"
          [ "$pid" = "$$" ] && continue; [ "$pid" = "$PPID" ] && continue
          tr '\0' '\n' < "$p" 2>/dev/null | grep -qxF "FAC_RUN_TOKEN=$tok" 2>/dev/null && pids="$pids $pid"
        done
      elif command -v ps >/dev/null 2>&1; then
        pids="$pids $(ps eww -eo pid=,command= 2>/dev/null | awk -v key="FAC_RUN_TOKEN=$tok" '{pid=$1; sub(/^ *[0-9]+ +/,""); if (index($0,key)) printf "%s ", pid}')"
      fi
    fi
    clean=""
    for q in $pids; do
      case "$q" in ''|*[!0-9]*) continue;; esac
      if [ "$q" = 1 ] || [ "$q" = "$$" ] || [ "$q" = "$PPID" ]; then continue; fi
      case " $clean " in *" $q "*) continue;; esac
      st="$(ps -o stat= -p "$q" 2>/dev/null)"; case "$st" in Z*) continue;; esac
      kill -0 "$q" 2>/dev/null || continue
      clean="$clean $q"
    done
    clean="${clean# }"; [ -n "$clean" ] || continue
    kill $clean 2>/dev/null || :
    i=0; left="$clean"
    while [ "$i" -lt 2 ]; do
      left=""
      for q in $clean; do
        kill -0 "$q" 2>/dev/null || continue
        st="$(ps -o stat= -p "$q" 2>/dev/null)"; case "$st" in Z*) continue;; esac
        left="$left $q"
      done
      [ -n "$left" ] || break
      sleep 1; i=$((i+1))
    done
    if [ -n "$left" ]; then kill -9 $left 2>/dev/null || :; fi
    line="收掉残留进程：${n}（活已有退出码满 $((secs/60)) 分钟、主控机上没有它的占用）：$clean"
    mkdir -p "$HOME/fac" 2>/dev/null || :
    printf '%s %s\n' "$(date -u +%FT%TZ)" "$line" >> "$HOME/fac/reap.log" 2>/dev/null || :
    printf '%s\n' "$line"
  done
  return 0
}
rmjob() {   # rmjob <活名>：结果目录（连临时目录）、工作目录一起删，destroy files、扫残留都从这里走。短临时目录先清：它的路径记在结果目录里，结果目录一删就找不到了
  rmtmp "$1" || return
  rmdel out "$1" || return
  rmdel work "$1"
}
inuse() { case " $SKIP " in *" $1 "*) return 0;; esac; return 1; }
busy() {   # busy <结果目录> <工作目录>：有人在用打出是谁、返回 0；看不清也算在用。路过的不算：刚起来那一瞬命令行还是空的、认不出是不是助手，一闪而过的查询也会撞上，隔 0.3 秒再看，最多 3 次
  local o="$1" w="$2" p left i CW
  if [ -f "$o/worker.pid" ] && read -r pid < "$o/worker.pid" 2>/dev/null && [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null; then echo "工人进程 ${pid} 还在"; return 0; fi
  for i in 1 2 3 4; do
    CW="$(cwds)" || { echo "看不清有没有进程在用（没有 /proc，也没有 lsof）"; return 0; }
    left=""; for p in $(inside "$o" "$w"); do githelper "$p" || left="$p"; done
    [ -n "$left" ] || return 1; [ "$i" = 4 ] || sleep 0.3; done
  echo "有进程的工作目录在里面（$left $(cmdof "$left" | cut -c1-60)）"; return 0
}
touched() { local n; n="$(find "$1" -type f -mtime "-$2" -print 2>/dev/null | head -1)"; [ -n "$n" ]; }   # touched <目录> <天数>：这么多天内有文件动过
fresh_ref() { local n; n="$(find "$1" -mtime "-$KEEP" -print 2>/dev/null | head -1)"; [ -n "$n" ]; }
owner() {   # owner <结果目录>：哪台主控机派的。没打过标记的（老目录、只剩工作目录）打 old；打过、读得出打主控机编号；标记在却读不出打 bad
  local m
  [ -e "$1/fac-ctl" ] || [ -L "$1/fac-ctl" ] || { echo old; return 0; }
  if [ -f "$1/fac-ctl" ] && [ ! -L "$1/fac-ctl" ] && read -r m < "$1/fac-ctl" 2>/dev/null && [ "${m#FAC_CTL=}" != "$m" ] && [ -n "${m#FAC_CTL=}" ]; then echo "${m#FAC_CTL=}"; return 0; fi
  echo bad
}
# 工作目录里被 .gitignore 忽略的也算没取回的东西：_tmp/evidence 单独看（_tmp/ 整个被忽略时 git 只报目录名，看不到里面）；别的被忽略的，除了依赖缓存
# （node_modules、.venv、__pycache__、target、dist、build 这类目录）和 fac 自己拷进去的参考资料 _ref/，还有就留。看不出有哪些被忽略的也算留。原因放 LEFT，返回 0 是留
leftover() {
  local st
  LEFT=""
  if [ -e "$1/_tmp/evidence" ]; then LEFT="有 _tmp/evidence（证据没取回）"; return 0; fi
  if ! st="$(GIT_OPTIONAL_LOCKS=0 git -C "$1" status --porcelain --ignored=matching 2>/dev/null)"; then LEFT="看不出有哪些被忽略的文件"; return 0; fi
  st="$(printf '%s\n' "$st" | sed -n 's/^!! //p' | sed 's:/$::' | grep -v -E '^(_ref|([^/]+/)*(node_modules|\.venv|venv|__pycache__|\.pytest_cache|\.mypy_cache|\.ruff_cache|target|dist|build))$')"
  [ -n "$st" ] || return 1
  LEFT="有被忽略的文件没取回：$(printf '%s\n' "$st" | head -3 | tr '\n' ' ')"; return 0
}
# 没有标记的老目录凭什么算自己派的：结果目录里要有派工留下的文件（run.env、pushed、brief.run.md 之一）；只剩工作目录的，要是从 ~/fac 里的裸仓库克隆出来的。都没有就是别人放的，不碰
ours() { local x; if [ -e "$1" ]; then for x in run.env pushed brief.run.md; do [ -f "$1/$x" ] && return 0; done; return 1; fi; ourbare "$2"; }   # ours <结果目录> <工作目录>
ourbare() { local b hr; b="$(git -C "$1" remote get-url origin 2>/dev/null)" && b="$(cd "$b" 2>/dev/null && pwd -P)" && hr="$(cd "$HOME" 2>/dev/null && pwd -P)" || return 1; case "$b" in "$hr"/fac/*.git) return 0;; esac; return 1; }
OLD_DAYS=14   # 没有标记的老目录（不知道是哪台主控机派的）超过这么多天才动
sweep_dirs() {
  local d p n o w why st br bare bh ctl days
  for d in "$HOME/fac/out" "$HOME/fac/work"; do
    [ -d "$d" ] && [ ! -L "$d" ] || continue
    for p in "$d"/*; do
      [ -e "$p" ] || [ -L "$p" ] || continue
      n="${p##*/}"
      if ! okname "$n"; then echo "留 ${n}：名字不像活名"; continue; fi
      o="$HOME/fac/out/$n"; w="$HOME/fac/work/$n"
      if [ "$d" = "$HOME/fac/work" ] && [ -e "$o" ]; then continue; fi   # 结果目录还在的，out 那一轮按一对核过、说过了
      if ! delok out "$n" || ! delok work "$n"; then echo "留 ${n}：${DELWHY#不删 "$p"：}"; continue; fi   # 软链接、不在 ~/fac 下：一对都不碰
      [ "$n" = "$JOB" ] && continue   # 这次要派的活自己：不算残留，不用说
      ctl=old; [ -e "$o" ] && ctl="$(owner "$o")"; days="$KEEP"
      if [ "$ctl" = bad ]; then echo "留 ${n}：结果目录里的标记读不出，不知道是哪台主控机派的"; continue; fi
      if [ "$ctl" = old ]; then days=$(( KEEP > OLD_DAYS ? KEEP : OLD_DAYS )); else [ "$ctl" = "$CTL" ] || { echo "留 ${n}：是别的主控机（${ctl}）派的，它自己会扫"; continue; }; fi
      if [ "$ctl" = old ] && ! ours "$o" "$w"; then echo "留 ${n}：没有标记，也没有派工留下的文件，不像工厂建的"; continue; fi
      if inuse "$n"; then echo "留 ${n}：主控机上有它的占用登记（在用，或待恢复）"; continue; fi
      if why="$(busy "$o" "$w")"; then echo "留 ${n}：$why"; continue; fi
      if touched "$o" "$days" || touched "$w" "$days"; then
        if [ "$ctl" = old ]; then echo "留 ${n}：没有标记的老目录，${days} 天内动过"; else echo "留 ${n}：${days} 天内动过"; fi; continue
      fi
      if [ -e "$w" ]; then
        if [ ! -d "$w/.git" ]; then echo "留 ${n}：工作目录不是 git 克隆，看不出东西回来没有"; continue; fi
        if ! st="$(GIT_OPTIONAL_LOCKS=0 git -C "$w" status --porcelain --untracked-files=all 2>/dev/null)"; then echo "留 ${n}：看不出工作目录干不干净"; continue; fi
        if [ -n "$(printf '%s\n' "$st" | not_ref)" ]; then echo "留 ${n}：工作目录有没提交的改动"; continue; fi
        if leftover "$w"; then echo "留 ${n}：工作目录里${LEFT}"; continue; fi
        if ! ourbare "$w"; then echo "留 ${n}：工作目录不是从 ~/fac 里的裸仓库克隆的"; continue; fi
        br="$(git -C "$w" symbolic-ref -q --short HEAD 2>/dev/null)"; bare="$(git -C "$w" remote get-url origin 2>/dev/null)"
        bh=""; if [ -n "$br" ] && [ -n "$bare" ]; then bh="$(git --git-dir="$bare" rev-parse -q --verify "refs/heads/$br" 2>/dev/null)"; fi
        if [ -z "$bh" ] || ! git -C "$w" merge-base --is-ancestor HEAD "$bh" 2>/dev/null; then echo "留 ${n}：工作目录的提交没推上裸仓库（或看不出）"; continue; fi
      fi
      if rmjob "$n" 2>/dev/null; then echo "删 ${n}"; else echo "留 ${n}：${DELWHY}"; fi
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
  local b f br sha w has wts
  b="$HOME/fac/$PROJECT.git"; [ -d "$b/refs/heads" ] || return 0
  wts="$(git --git-dir="$b" worktree list --porcelain 2>/dev/null)" || { echo "留全部作者分支：看不出裸仓库有没有挂别的工作树"; return 0; }   # 裸仓库可能挂着别处的工作树（git worktree add），正检出的分支不删
  while IFS= read -r f; do
    br="${f#"$b/refs/heads/"}"
    case "$br" in main|"$BASE"|fac/mat-*|-*|*' '*|*$'\t'*) continue;; esac   # 基线和材料分支不是作者分支，不扫
    fresh_ref "$f" && continue
    sha="$(git --git-dir="$b" rev-parse -q --verify "refs/heads/$br" 2>/dev/null)"; [ -n "$sha" ] || continue
    has=""; for w in "$HOME"/fac/work/*; do [ -e "$w" ] || continue; [ "$(git -C "$w" symbolic-ref -q --short HEAD 2>/dev/null)" = "$br" ] && has=1; done
    if [ -n "$has" ]; then echo "留分支 ${br}：还有工作目录在它上面"; continue; fi
    if grep -qFx "branch refs/heads/$br" <<<"$wts"; then echo "留分支 ${br}：裸仓库挂着的工作树正检出它"; continue; fi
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
GUARD="$(declare -f not_ref)"$'\n'"$GUARD"   # 本机收尾（rstate）和远程扫残留用同一份 not_ref：只放进一边，另一边就是“没有这个命令”，没提交的改动全当成干净
# ── #106 远程工具目录边界守卫（ui-shots / deps 写入、删除、rsync --delete 前都先核）：─
# 有效工具目录统一在远端用 kit 里的 fac-path.sh（fac_tools_dir）解析，没配置落 $HOME/fac/tools。
# 目标与每一级子路径都不许是软链接，真路径必须严格落在工具目录根内；核不过返回 3、TOOLS_GUARD_WHY 写原因，调用方绝不跟着执行 rsync --delete / rm -rf / 写入。
IFS= read -r -d '' TOOLGUARD <<'EOT' || :
TOOLS_GUARD_WHY=""; TOOLS_REAL=""; TOOLS_DIR_REAL=""; TOOLS_TARGET_REAL=""
tools_resolve() {
  local k="${TOOLS_KIT:-}"
  if [ -n "$k" ] && [ -f "$HOME/$k/fac-path.sh" ] && [ ! -L "$HOME/$k/fac-path.sh" ]; then
    . "$HOME/$k/fac-path.sh" 2>/dev/null || :
    fac_tools_dir 2>/dev/null || :
  fi
  TOOLS_DIR="${FAC_TOOLS_DIR:-$HOME/fac/tools}"
  case "$TOOLS_DIR" in "~") TOOLS_DIR="$HOME";; "~/"*) TOOLS_DIR="$HOME/${TOOLS_DIR#\~/}";; esac
  while :; do case "$TOOLS_DIR" in *//*) TOOLS_DIR="${TOOLS_DIR%%//*}/${TOOLS_DIR#*//}" ;; *) break ;; esac; done   # 重复斜杠折叠、去尾斜杠后再核：$HOME// 与 $HOME、/// 与 / 同口径（和 remote_node_select 一样），不然只剥一个尾斜杠的家目录就绕过守卫
  TOOLS_DIR="${TOOLS_DIR%/}"
}
tools_bad() { TOOLS_GUARD_WHY="$1"; return 3; }
tools_ctrl() { (LC_ALL=C; case "$1" in *[[:cntrl:]]*) exit 0;; esac; exit 1); }
tools_guard_root() {
  local home hr tools rest pre cur part oldifs real exp
  TOOLS_GUARD_WHY=""; TOOLS_REAL=""
  home="${HOME:-}"
  if [ -z "$home" ] || [ "$home" = / ]; then tools_bad "家目录说不清，拒绝操作工具目录"; return 3; fi
  tools="${TOOLS_DIR:-}"; tools="${tools%/}"
  if [ -z "$tools" ] || [ "$tools" = / ] || [ "$tools" = "$home" ]; then tools_bad "合法工具目录说不清：${TOOLS_DIR:-（空）}，拒绝操作"; return 3; fi
  case "$tools" in /*) ;; *) tools_bad "工具目录不是绝对路径：${tools}，拒绝操作"; return 3;; esac
  if tools_ctrl "$tools"; then tools_bad "工具目录路径带控制字符，拒绝操作"; return 3; fi
  case "/$tools/" in */../*|*/./*) tools_bad "工具目录路径含 . 或 .. 段：${tools}，拒绝操作"; return 3;; esac
  hr="$(cd "$home" 2>/dev/null && pwd -P)" || { tools_bad "家目录进不去：${home}，拒绝操作"; return 3; }
  pre=""; rest=""
  case "$tools" in
    "$home"/*) pre="$home"; rest="${tools#"$home"/}";;
    "$hr"/*) pre="$hr"; rest="${tools#"$hr"/}";;
  esac
  if [ -n "$pre" ]; then
    cur="$pre"; exp="$hr"; set -f; oldifs="$IFS"; IFS=/
    for part in $rest; do
      IFS="$oldifs"
      if [ -z "$part" ] || [ "$part" = . ] || [ "$part" = .. ]; then set +f; IFS="$oldifs"; tools_bad "工具目录路径不对：${tools}，拒绝操作"; return 3; fi
      cur="$cur/$part"; exp="$exp/$part"
      if [ -L "$cur" ]; then set +f; IFS="$oldifs"; tools_bad "工具目录路径 $cur 是软链接，拒绝操作"; return 3; fi
      if [ -e "$cur" ]; then
        if [ ! -d "$cur" ]; then set +f; IFS="$oldifs"; tools_bad "工具目录路径 $cur 不是目录，拒绝操作"; return 3; fi
        real="$(cd "$cur" 2>/dev/null && pwd -P)" || { set +f; IFS="$oldifs"; tools_bad "工具目录路径 $cur 进不去，拒绝操作"; return 3; }
        if [ "$real" != "$exp" ]; then set +f; IFS="$oldifs"; tools_bad "工具目录路径真路径 $real 不等于预期 ${exp}，拒绝操作"; return 3; fi
      fi
      IFS=/
    done
    set +f; IFS="$oldifs"; TOOLS_REAL="$exp"
  else
    cur=""; exp=""; set -f; oldifs="$IFS"; IFS=/
    for part in $tools; do
      IFS="$oldifs"
      if [ -z "$part" ]; then IFS=/; continue; fi
      if [ "$part" = . ] || [ "$part" = .. ]; then set +f; IFS="$oldifs"; tools_bad "工具目录路径不对：${tools}，拒绝操作"; return 3; fi
      cur="$cur/$part"; exp="$exp/$part"
      if [ -L "$cur" ]; then set +f; IFS="$oldifs"; tools_bad "工具目录路径 $cur 是软链接，拒绝操作"; return 3; fi
      if [ -e "$cur" ]; then
        if [ ! -d "$cur" ]; then set +f; IFS="$oldifs"; tools_bad "工具目录路径 $cur 不是目录，拒绝操作"; return 3; fi
        real="$(cd "$cur" 2>/dev/null && pwd -P)" || { set +f; IFS="$oldifs"; tools_bad "工具目录路径 $cur 进不去，拒绝操作"; return 3; }
        if [ "$real" != "$exp" ]; then set +f; IFS="$oldifs"; tools_bad "工具目录路径真路径 $real 不等于预期 ${exp}，拒绝操作"; return 3; fi
      fi
      IFS=/
    done
    set +f; IFS="$oldifs"; TOOLS_REAL="$exp"
  fi
  return 0
}
tools_guard_dir_rel() {
  local rel="${1:-}" cur exp part oldifs real
  TOOLS_GUARD_WHY=""; TOOLS_DIR_REAL=""
  tools_guard_root || return $?
  cur="$TOOLS_DIR"; exp="$TOOLS_REAL"
  if [ -n "$rel" ]; then
    if tools_ctrl "$rel"; then tools_bad "路径带控制字符，拒绝操作"; return 3; fi
    case "$rel" in /*|*/|*//*|.|..|../*|*/../*|*/./*|./*) tools_bad "路径不对：${rel}，拒绝操作"; return 3;; esac
    set -f; oldifs="$IFS"; IFS=/
    for part in $rel; do
      IFS="$oldifs"
      if [ -z "$part" ] || [ "$part" = . ] || [ "$part" = .. ]; then set +f; IFS="$oldifs"; tools_bad "路径不对：${rel}，拒绝操作"; return 3; fi
      cur="$cur/$part"; exp="$exp/$part"
      if [ -L "$cur" ]; then set +f; IFS="$oldifs"; tools_bad "路径 $cur 是软链接，拒绝操作"; return 3; fi
      if [ -e "$cur" ]; then
        if [ ! -d "$cur" ]; then set +f; IFS="$oldifs"; tools_bad "路径 $cur 不是目录，拒绝操作"; return 3; fi
        real="$(cd "$cur" 2>/dev/null && pwd -P)" || { set +f; IFS="$oldifs"; tools_bad "路径 $cur 进不去，拒绝操作"; return 3; }
        if [ "$real" != "$exp" ]; then set +f; IFS="$oldifs"; tools_bad "路径真路径 ${real} 不在工具目录预期位置 ${exp}，拒绝操作"; return 3; fi
      fi
      IFS=/
    done
    set +f; IFS="$oldifs"
  fi
  TOOLS_DIR_REAL="$exp"
  return 0
}
tools_guard() {
  local rel="${1:-}" mode="${2:-any}" parent base cur expected real d
  TOOLS_GUARD_WHY=""; TOOLS_TARGET_REAL=""
  rel="${rel%/}"
  if [ -z "$rel" ]; then tools_guard_dir_rel "" || return $?; TOOLS_TARGET_REAL="$TOOLS_DIR_REAL"; return 0; fi
  if tools_ctrl "$rel"; then tools_bad "路径带控制字符，拒绝操作"; return 3; fi
  case "$rel" in /*|*//*|.|..|../*|*/../*|*/./*|./*) tools_bad "路径不对：${rel}，拒绝操作"; return 3;; esac
  parent="${rel%/*}"; [ "$parent" = "$rel" ] && parent=""
  base="${rel##*/}"
  case "$base" in ''|.|..) tools_bad "路径不对：${rel}，拒绝操作"; return 3;; esac
  tools_guard_dir_rel "$parent" || return $?
  if [ -n "$parent" ]; then cur="$TOOLS_DIR/$parent/$base"; expected="$TOOLS_DIR_REAL/$base"; else cur="$TOOLS_DIR/$base"; expected="$TOOLS_DIR_REAL/$base"; fi
  if [ -L "$cur" ]; then tools_bad "目标 $cur 是软链接，拒绝操作"; return 3; fi
  if [ -e "$cur" ]; then
    if [ "$mode" = dir ] && [ ! -d "$cur" ]; then tools_bad "目标 $cur 不是目录，拒绝操作"; return 3; fi
    if [ "$mode" = file ] && [ ! -f "$cur" ]; then tools_bad "目标 $cur 不是普通文件，拒绝操作"; return 3; fi
    if [ -d "$cur" ]; then
      real="$(cd "$cur" 2>/dev/null && pwd -P)" || { tools_bad "目标 $cur 进不去，拒绝操作"; return 3; }
    else
      d="${cur%/*}"; real="$(cd "$d" 2>/dev/null && pwd -P)/$base" || { tools_bad "目标 $cur 进不去，拒绝操作"; return 3; }
    fi
    if [ "$real" != "$expected" ]; then tools_bad "目标真路径 ${real} 不在工具目录预期位置 ${expected}，拒绝操作"; return 3; fi
  fi
  TOOLS_TARGET_REAL="$expected"
  return 0
}
EOT
tools_remote_begin() { printf 'TOOLS_KIT=%s\n%s\n' "$(q "$KIT")" "$TOOLGUARD"; }
# destroy stop 和 stop-job 共用同一段远程停进程脚本：按令牌、按工作目录认整棵进程树，先 TERM 后 KILL，确认没了才算停干净
IFS= read -r -d '' STOP_BODY <<EOS || :
FAC_RUN_TOKEN=""   # 只认这件活登记的令牌：从环境里继承来的是别人的，照它停会停错（2026-12-15：审查测这段时把自己停了）
out="\$HOME/$ROUT"
[ -f "\$out/run.env" ] && . "\$out/run.env"
scanpids() {
  [ ! -L "\$HOME/fac/work/\$JOB" ] && CW="\$(cwds)" && inside "\$HOME/fac/work/\$JOB" | grep -vx "\$\$" | tr '\n' ' '   # 工作目录停在这件活里的也算：工人自己起的浏览器、服务不一定带着令牌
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
# 还活着的：带令牌的，加上这次动手停的那几个（老版本派的活没有令牌，只认得 worker.pid，光扫令牌会当成停干净了）
leftpids() {
  scanpids
  for p in \$pids; do kill -0 "\$p" 2>/dev/null || continue
    case "\$(ps -o stat= -p "\$p" 2>/dev/null)" in (Z*) ;; (*) printf '%s ' "\$p";; esac; done
}
pids="\$(scanpids)"
if [ -z "\$pids" ] && [ -f "\$out/worker.pid" ] && kill -0 "\$(cat "\$out/worker.pid")" 2>/dev/null; then pids="\$(cat "\$out/worker.pid")"; fi
printf '%s\n' "\$pids" > "\$out/stop.pids"
[ -n "\$pids" ] || { echo "FAC-STOP-NONE"; exit 0; }
kill \$pids 2>/dev/null || :
i=0
while [ "\$i" -lt 5 ]; do
  left="\$(leftpids)"
  [ -z "\$left" ] && { echo "FAC-STOPPED \$pids"; exit 0; }
  sleep 1
  i=\$((i+1))
done
kill -9 \$left 2>/dev/null || :
sleep 1
left="\$(leftpids)"
if [ -n "\$left" ]; then echo "还有本轮远程工人进程没停掉：\$left" >&2; exit 3; fi
echo "FAC-STOPPED \$pids"
EOS
# 这台主控机的随机编号（16 位十六进制，不写机器名）：记在 FAC_HOME/ctl-id，头一回用时生成。共用一台远程机的几台主控机各有一个：push 把它写进远程
# ~/fac/out/<活名>/fac-ctl（哪台主控机、什么时候派的），顺手扫只删自己这台派的；没有标记的老目录（以前的版本派的、只剩工作目录的）超过 14 天才动。
# 写不下来（目录只读）就空着：不写标记，远程这类目录都当老目录
ctl_id() {
  local d="${FAC_HOME:-${XDG_CONFIG_HOME:-$HOME/.config}/factory}" id=""
  [ -r "$d/ctl-id" ] && read -r id < "$d/ctl-id" 2>/dev/null
  case "$id" in *[!0-9a-f]*|'') id="";; *) [ "${#id}" = 16 ] || id="";; esac
  [ -n "$id" ] && { printf '%s' "$id"; return 0; }
  mkdir -p "$d" 2>/dev/null || return 1
  id="$(head -c 8 /dev/urandom 2>/dev/null | od -An -tx1 2>/dev/null | tr -d ' \n')"
  case "$id" in *[!0-9a-f]*|'') id="$(printf '%04x%04x%04x%04x' "$RANDOM" "$RANDOM" "$RANDOM" "$RANDOM")";; esac
  printf '%s\n' "$id" > "$d/ctl-id.$$" 2>/dev/null || return 1
  mv -f "$d/ctl-id.$$" "$d/ctl-id" 2>/dev/null || { rm -f "$d/ctl-id.$$"; return 1; }
  read -r id < "$d/ctl-id" 2>/dev/null; printf '%s' "${id:-}"
}
CTLID="$(ctl_id)" || CTLID=""
# 派工前顺手扫这台远程机（说明见文件头）。候选分支的提交在不在主控机仓库里，回到主控机核了再删
remote_sweep() {
  local busyjobs skip out="" cands="" say del br sha tsw
  tsw=$(( T_SSH < 60 ? T_SSH : 60 ))   # 顺手扫的两条远程命令各最长 60 秒：扫不成不影响派工，不让一处卡住整次 push
  busyjobs="$(python3 - "$HERE/.." "${FAC_PLACE:-}" "$CONN0" 2>/dev/null <<'PYBUSY'
import sys; sys.path.insert(0, sys.argv[1]); import placing
place, conn = sys.argv[2], sys.argv[3]
print(" ".join(sorted({str(x.get("job") or "") for x in placing.active_leases(placing.read_leases())
                       if x.get("job") and ((place and x.get("place") == place) or (conn and x.get("conn") == conn))})))
PYBUSY
)"
  skip="$JOB $busyjobs"
  out="$(rsh_t "$tsw" "$(printf '%s\n' "$GUARD" "KEEP=$KEEP" "JOB=$(q "$JOB")" "PROJECT=$(q "$PROJECT")" "SKIP=$(q "$skip")" "CTL=$(q "$CTLID")" reapgone reapdone sweep_dirs sweep_mat sweep_branch_list)" 2>/dev/null)" || { echo "顺手扫 $H 没扫成（$(twhy "$?" "$tsw")），不影响派工" >&2; return 0; }
  # 候选分支的提交要被主控机的有效引用包含（分支、远程分支、标签上都算）才算“主控机仓库里有”：游离对象（以前的分支删了、对象还留着）不算，
  # 不然删了远程这份分支，这个提交在主控机就只剩没人引用的对象，会被 git 回收
  while IFS=$'\t' read -r _ br sha; do [ -n "$br" ] && [ -n "$(git -C "$ROOT" for-each-ref --contains "$sha" --format='%(refname)' 2>/dev/null | head -1)" ] && cands+="$br	$sha"$'\n'; done <<<"$out"
  if [ -n "$cands" ]; then   # 先拼好脚本再调（嵌在 out+= 的命令替换里，自检环境下曾拼出空的 LIST）
    del="$(rsh_t "$tsw" "$(printf '%s\n' "$GUARD" "PROJECT=$(q "$PROJECT")" "LIST=$(q "$cands")" sweep_branch_delete)" 2>/dev/null)"
    out+=$'\n'"$del"
  fi
  say="$(printf '%s\n' "$out" | grep -v '^CAND' | grep . | sed "s/^/远程 ${H} 残留：/")"
  [ -n "$say" ] || return 0
  { printf '%s\n' "$say" > "$OUT/remote-sweep.txt"; } 2>/dev/null; printf '%s\n' "$say" >&2
}
hold_lease() { local why="$1"; shift || :; [ -z "${FAC_LEASE_FILE:-}" ] || [ ! -e "$FAC_LEASE_FILE" ] || python3 "$HERE/../placing.py" hold --path "$FAC_LEASE_FILE" --why "$why" --wt "$WT" --tmo "$TMO" --role "$ROLE" "$@" >/dev/null 2>&1 || :; }
lsremote() { local f; f="$(mktemp)"; xfer git ls-remote "$H:$BARE" "refs/heads/$1" > "$f" 2>/dev/null; lsrc=$?; rhead="$(awk 'NR==1{print $1}' "$f")"; rm -f "$f"; }
# 取回本机：取下来能快进就并进本机分支；拉不回返回非 0，原因写在 pbwhy。不动远程
# 打成一个包再用 rsync 取：断了能续传、能限速，git 直接取两样都不行。只打本机没有的那截（远程认得本机的头时）
pull_bundle() {   # pull_bundle <分支> <提交>
  local f="$OUT/pull.bundle" rc=0 base
  base="$(git -C "$WT" merge-base HEAD "refs/remotes/origin/$BASE" 2>/dev/null)"
  rsh "cd \"\$HOME/\"$(q "$BARE") && mkdir -p \"\$HOME/\"$(q "$ROUT") && set -- $(q "refs/heads/$1") && for b in $(git -C "$WT" rev-parse HEAD) $base; do git cat-file -e \"\$b^{commit}\" 2>/dev/null && set -- \"\$@\" \"^\$b\"; done; git bundle create \"\$HOME/\"$(q "$ROUT/pull.bundle") \"\$@\"" >/dev/null 2>&1 || return 1
  pullrs "$H:$ROUT/pull.bundle" "$f" && git -C "$WT" fetch -q "$f" "refs/heads/$1" 2>/dev/null; rc=$?
  rm -f "$f"; rsh "rm -f \"\$HOME/\"$(q "$ROUT/pull.bundle")" >/dev/null 2>&1 || :
  return "$rc"
}
pull_back() {
  pbwhy=""; pbnone=""
  # 插件通道先走打包那条（直接取会冲断共用的连接）；普通 ssh 先直接取。一条不成换另一条
  if [ -n "$BW" ]; then pull_bundle "$1" "$2" || xfer git -C "$WT" fetch -q "$H:$BARE" "refs/heads/$1" 2>/dev/null
  else xfer git -C "$WT" fetch -q "$H:$BARE" "refs/heads/$1" 2>/dev/null || { [ "$?" != 124 ] && ensure_alive && pull_bundle "$1" "$2"; }; fi || { pbwhy="取回远程分支失败（$(twhy "$?" "$T_XFER")）"; pbnone=1; return 1; }
  git -C "$WT" cat-file -e "$2^{commit}" 2>/dev/null || { pbwhy="远程提交 $2 没取回本机"; return 1; }
  git -C "$WT" merge -q --ff-only "$2" 2>/dev/null && return 0
  git -C "$WT" update-ref "refs/fac/$JOB" "$2" 2>/dev/null; pbwhy="取回的提交不能快进（本机分支和它分叉了），留在 refs/fac/$JOB"; return 1
}
# 远程工作目录此刻的样子：头的提交号、没进提交的东西（_ref/ 不进提交，不算；顶层未跟踪且远端真实是软链的 node_modules/.venv 也不算脏，
# 但普通文件/目录和已被跟踪修改、改名、删除的软链照旧算脏）、runner 留的 push.rc；目录不在打 FAC_RW=missing。
# 连不上、问不出返回非 0：看不清不等于干净
rstate() {
  local o rs; rwt=""; rdirty=""; pushrc=""; rwmiss=""
  IFS= read -r -d '' rs <<'EOS' || :
if [ -d "$HOME/$RW" ]; then
  cd "$HOME/$RW" 2>/dev/null || exit 3
  h="$(git rev-parse HEAD 2>/dev/null)" || exit 4
  printf 'FAC_RWT=%s\n' "$h"
  st="$(GIT_OPTIONAL_LOCKS=0 git status --short --untracked-files=all 2>/dev/null)" || exit 4
  if [ -n "$st" ]; then
    printf '%s\n' "$st" | while IFS= read -r line; do
      drop=0
      case "$line" in
        '?? '*)
          p="${line#\?\? }"
          case "$p" in
            '"'*'"'|"'"*"'") p="${p#?}"; p="${p%?}";;
          esac
          case "$p" in
            node_modules|.venv) if [ -L "$p" ]; then drop=1; fi;;
          esac;;
      esac
      [ "$drop" = 1 ] || printf 'FAC_DIRTY:%s\n' "$line"
    done
  fi
else
  echo FAC_RW=missing
fi
[ -f "$HOME/$ROUT/push.rc" ] && printf 'FAC_PUSHRC=%s\n' "$(cat "$HOME/$ROUT/push.rc")"
exit 0
EOS
  o="$(rsh "RW=$(q "$RW"); ROUT=$(q "$ROUT")"$'\n'"$rs" 2>/dev/null)" || return 1
  rwt="$(printf '%s\n' "$o" | sed -n 's/^FAC_RWT=//p' | tail -1)"
  rdirty="$(printf '%s\n' "$o" | sed -n 's/^FAC_DIRTY://p' | not_ref)"
  pushrc="$(printf '%s\n' "$o" | sed -n 's/^FAC_PUSHRC=//p' | tail -1)"
  [ -z "$(printf '%s\n' "$o" | sed -n '/^FAC_RW=missing$/p')" ] || rwmiss=1
}
# #43 脱敏快照收尾：push 造无父快照时把快照号和当时本机 HEAD 写进 $OUT/noship.base（远程 $ROUT/noship.base 留证）。
# noship_read 读它到 NS_SNAP/NS_HEAD：不在返回 1；在却读不出/不是普通文件返回 2，原因在 NS_WHY（看不清按拦下算）
noship_read() {
  local k v
  NS_SNAP=""; NS_HEAD=""; NS_WHY=""
  [ -e "$OUT/noship.base" ] || return 1
  if [ -L "$OUT/noship.base" ] || [ ! -f "$OUT/noship.base" ]; then NS_WHY="noship.base 不是普通文件"; return 2; fi
  while IFS='=' read -r k v || [ -n "$k" ]; do
    case "$k" in snap) NS_SNAP="$v";; head) NS_HEAD="$v";; esac
  done < "$OUT/noship.base"
  case "$NS_SNAP$NS_HEAD" in ''|*[!0-9a-f]*) NS_WHY="noship.base 里的提交号不是十六进制"; return 2;; esac
  [ "${#NS_SNAP}" = 40 ] && [ "${#NS_HEAD}" = 40 ] || { NS_WHY="noship.base 里的提交号长度不对"; return 2; }
  return 0
}
# noship_try <远程头> <远程分支>：返回 0 已按脱敏快照处理完可正常收尾；1 不是脱敏快照链走原来普通分叉处理；2 拦下了（已调 settle_fail）
noship_try() {
  local r="$1" br="$2" snap="" head="" rc py n pre after log commits
  noship_read; rc=$?
  [ "$rc" = 1 ] && return 1
  [ "$rc" = 0 ] || { settle_fail "${NS_WHY}，不能核对脱敏快照，不合回"; return 2; }
  snap="$NS_SNAP"; head="$NS_HEAD"
  git -C "$WT" cat-file -e "$snap^{commit}" 2>/dev/null || { settle_fail "noship.base 记的脱敏快照 $snap 本机没有，不能自动合回"; return 2; }
  git -C "$WT" cat-file -e "$r^{commit}" 2>/dev/null || { settle_fail "远程提交 $r 没取回本机，不能核对脱敏快照"; return 2; }
  git -C "$WT" merge-base --is-ancestor "$snap" "$r" 2>/dev/null || return 1
  if [ "$r" = "$snap" ]; then
    echo "远程分支 $br 的头就是脱敏快照 ${snap}（工人没有新提交），视为无改动正常收尾" >&2
    return 0
  fi
  # 快照以来的改动路径不能命中 .factory/no-ship（清单取本机工作树与快照树里那份的并集）：命中就拦下，保护本机密件
  py="$(python3 - "$HERE/.." "$WT" "$snap" "$r" <<'PYNS' 2>&1
import os, subprocess, sys
sys.path.insert(0, sys.argv[1])
import sanitize
wt, snap, r = sys.argv[2], sys.argv[3], sys.argv[4]
texts = []
p = os.path.join(wt, ".factory", "no-ship")
if os.path.isfile(p):
    try:
        with open(p, encoding="utf-8") as f: texts.append(f.read())
    except OSError:
        pass
q = subprocess.run(["git", "-C", wt, "show", snap + ":.factory/no-ship"], stdout=subprocess.PIPE, stderr=subprocess.PIPE)
if q.returncode == 0:
    texts.append(q.stdout.decode("utf-8", "replace"))
entries = sanitize.manifest_entries("\n".join(texts))
d = subprocess.run(["git", "-C", wt, "diff", "--name-only", "-z", "--no-renames", snap, r], stdout=subprocess.PIPE, stderr=subprocess.PIPE)
if d.returncode != 0:
    sys.stderr.write((d.stderr.decode("utf-8", "replace").strip() or "git diff 失败") + "\n")
    sys.exit(2)
paths = [x.decode("utf-8", "replace") for x in d.stdout.split(b"\0") if x]
try:
    hits = [x for x in paths if sanitize.excluded_path(x, entries)]
except Exception as e:
    sys.stderr.write(str(e) + "\n")
    sys.exit(2)
if hits:
    print("\n".join(hits))
    sys.exit(1)
sys.exit(0)
PYNS
)"; rc=$?
  if [ "$rc" = 1 ]; then
    settle_fail "工人提交改动命中 .factory/no-ship 清单（$(printf '%s' "$py" | tr '\n' ' ' | cut -c1-200)），拦下不合回，保护本机密件；远程提交 $r 保留在 refs/fac/$JOB"; return 2
  elif [ "$rc" != 0 ]; then
    settle_fail "核对 .factory/no-ship 清单失败（$(printf '%s' "$py" | tail -1)），拦下不合回；远程提交 $r 保留在 refs/fac/$JOB"; return 2
  fi
  if [ -n "$(git -C "$WT" rev-list --merges "$snap..$r" 2>/dev/null)" ]; then
    settle_fail "脱敏快照以来的提交里有合并提交，不能按顺序安全合回：$r"; return 2
  fi
  commits="$(git -C "$WT" rev-list --reverse --topo-order "$snap..$r" 2>/dev/null)" || { settle_fail "列不出脱敏快照 $snap 以来的提交"; return 2; }
  [ -n "$commits" ] || { settle_fail "脱敏快照 $snap 到远程头 $r 之间没有可合回的提交"; return 2; }
  n="$(printf '%s\n' "$commits" | grep -c .)"
  pre="$(git -C "$WT" rev-parse HEAD)"
  mkdir -p "$OUT" 2>/dev/null || :
  log="$OUT/noship-merge.log"
  if ! git -C "$WT" cherry-pick $commits > "$log" 2>&1; then
    git -C "$WT" cherry-pick --abort >/dev/null 2>&1 || :
    settle_fail "工人提交按原顺序合回本机分支 $br 时冲突（详见 ${log}），远程提交 $r 保留在 refs/fac/$JOB"; return 2
  fi
  after="$(git -C "$WT" rev-parse HEAD)"
  if [ "$after" = "$pre" ] || [ "$(git -C "$WT" rev-list --count "$pre..$after" 2>/dev/null)" != "$n" ]; then
    settle_fail "工人提交合回本机分支 $br 后核对不上（合并前 ${pre}、合并后 ${after}，应合入 $n 个提交），远程提交 $r 保留在 refs/fac/$JOB"; return 2
  fi
  echo "脱敏快照 $snap 之后的 $n 个工人提交已按原顺序合回本机分支 ${br}（保留作者；新头 ${after}）" >&2
  return 0
}
# settle 判“不能丢”后的四件事里对外的那两件：说清原因、打恢复命令（不删目录由调用方拿返回码管，占用在 settle_fail 里标）
settle_fail() {
  if [ "$SETTLE_MODE" = push ]; then echo "重派保护：$1；远程工作目录保留在 $H:~/${RW}。先拉回核对再重派，不能强推盖掉" >&2
  else echo "拉回失败：$1。远程提交号：${rhead:-取不到}；远程路径：$H:~/${RW}。远程工作目录保留。重连后一条命令拉回：" >&2; fi
  if [ "$SETTLE_DIFF" = 1 ]; then
    # 内容真不同：重派前拦下的这一轮没启动过工人，它的占用不标保留（fac run 释放它），原来那一轮没拉回的保留照旧；收尾时拦下的照旧标保留、给恢复命令。
    # 再拉回还是快进不了：给丢弃命令（先核对本机有引用才删远程分支和占用）
    [ "$SETTLE_MODE" = push ] || { hold_lease "$1"; recovery_cmd; }
    drop_cmd
  else hold_lease "$1"; recovery_cmd; fi
}
# 快进不了先比内容（主幕僚把工人交回的几个提交压成一个，或者变基过：提交号变了，东西没变）。
# same_work <远程提交>：远程工作目录没有未提交的改动（rdirty 为空）时，① 远程提交的树等于本机分支从基线以来某个提交（含 HEAD）的树；
# ② 远程带着、本机没有的提交，每个都对上本机基线以来一份还没用过的提交（内容指纹一样，见 pid_sig），对上一份用掉一份：远程两份、本机一份算对不上。
# 合并提交、带了改动却取不到指纹的，一律算对不上；没带改动的空提交不算差异。对上返回 0，怎么对上的写进 samehow。
# 基线：本机有 origin/<基线> 用它，没有就用两边的共同祖先
# 内容指纹 pid_sig <提交>：打一行“<patch-id> <签名>”，合并提交、取不到 patch-id 的返回非 0。签名是 patch-id 看不见的那几样：逐个改动的
# 路径、前后权限、增删改（改名在这里是删一份、加一份），二进制文件的再带前后两份内容号。两头算得一样才算同一份改动。
# patch-id 看不见空白（多缩进、少缩进算同一个）：再带一份改动正文去掉行号以后的内容号。同一行插在两处上下文一样的地方仍分不出（变基会挪行号，没法拿它判），靠放行前另存的引用兜底
pid_sig() {
  local c="$1" p h
  p="$(git -C "$WT" diff-tree -p --root --no-color "$c" 2>/dev/null | git patch-id --stable 2>/dev/null | cut -d' ' -f1)"
  [ -n "$p" ] || return 1
  h="$(git -C "$WT" diff-tree -p --root --no-color --no-renames "$c" 2>/dev/null | LC_ALL=C sed -e 1d -e '/^index /d' -e '/^@@ /d' | git -C "$WT" hash-object --stdin 2>/dev/null)"; [ -n "$h" ] || return 1
  printf '%s %s %s\n' "$p" "$h" "$({ git -C "$WT" diff-tree -r --root --raw --no-abbrev --no-renames "$c" 2>/dev/null; git -C "$WT" diff-tree -r --root --numstat --no-renames "$c" 2>/dev/null | awk -F'\t' '{print "N\t" $0}'; } | awk -F'\t' '
    $1 ~ /^:/ { split($1, m, " "); n++; md[n] = substr(m[1], 2) " " m[2] " " m[5]; pth[n] = $2; sh[n] = m[3] " " m[4]; next }
    $1 == "N" { if ($2 == "-") bin[$4] = 1; next }
    END { for (i = 1; i <= n; i++) { p = pth[i]; gsub(/%/, "%25", p); gsub(/ /, "%20", p); gsub(/\t/, "%09", p); s = s (i > 1 ? " ; " : "") md[i] " " p " " ((pth[i] in bin) ? sh[i] : "-") } print s }')"
}
same_work() {
  local r="$1" base="" rt="" c="" keys="" k="" nk="" rcs="" n=0 l
  samehow=""; [ -z "$rdirty" ] || return 1
  base="$(git -C "$WT" rev-parse -q --verify "refs/remotes/origin/$BASE" 2>/dev/null)" || base="$(git -C "$WT" merge-base HEAD "$r" 2>/dev/null)"
  rt="$(git -C "$WT" rev-parse -q --verify "$r^{tree}" 2>/dev/null)"; [ -n "$base" ] && [ -n "$rt" ] || return 1
  rcs="$(git -C "$WT" rev-list --reverse "$r" --not "$base" 2>/dev/null)"   # 远程从基线以来的每个提交都算，别漏掉和本机某个提交号一样的
  # 合并提交、带了改动却取不到指纹的，一律算对不上：先核，树恰好一样也不放行
  for c in $rcs; do
    case "$(git -C "$WT" rev-list --parents -n1 "$c" 2>/dev/null)" in *" "*" "*) return 1;; esac
    pid_sig "$c" >/dev/null || git -C "$WT" diff-tree --quiet --root "$c" 2>/dev/null || return 1
  done
  c="$(git -C "$WT" log --format='%H %T' "$base..HEAD" 2>/dev/null | awk -v t="$rt" '$2==t{print $1; exit}')"
  [ -z "$c" ] || { samehow="它的树和本机提交 $c 的一样"; return 0; }
  keys="$(git -C "$WT" rev-list --reverse "$base..HEAD" 2>/dev/null | while IFS= read -r l; do pid_sig "$l"; done)"   # 本机基线以来每个提交一份指纹；取不到的（合并、空提交）不列
  for c in $rcs; do
    k="$(pid_sig "$c")" || continue   # 没带改动的空提交不算差异（上面已经核过：带了改动却取不到指纹的早拦了）
    nk="$(printf '%s\n' "$keys" | awk -v k="$k" '$0==k && !d { d=1; next } { print }')"; [ "$nk" != "$keys" ] || return 1   # 对上一份还没用过的本机提交，用掉这一份
    keys="$nk"; n=$((n+1))
  done
  [ "$n" -gt 0 ] || return 1
  samehow="它带的 $n 个提交逐个 patch-id 对得上本机一样内容的提交，一份对一份"; return 0
}
# 拦下时说清差在哪几个文件（远程改过、且本机现在的内容不一样的）、怎么比。接在原因句子后面，句子里不带句号
diff_say() {
  local r="$1" mb f n
  mb="$(git -C "$WT" merge-base HEAD "$r" 2>/dev/null)"; [ -n "$mb" ] || mb=HEAD
  f="$(LC_ALL=C comm -12 <(git -C "$WT" diff --name-only "$mb" "$r" 2>/dev/null | LC_ALL=C sort) <(git -C "$WT" diff --name-only HEAD "$r" 2>/dev/null | LC_ALL=C sort))"
  n="$(printf '%s\n' "$f" | grep -c .)"; [ "$n" -gt 0 ] || { printf '。和本机 HEAD 没有文件不同（只差提交本身）'; return 0; }
  printf '。和本机 HEAD 差 %s 个文件（远程改过、本机现在不一样）：%s%s。比较：git -C %s diff --stat HEAD refs/fac/%s' "$n" "$(printf '%s\n' "$f" | head -8 | tr '\n' ' ')" "$([ "$n" -gt 8 ] && printf '…（共 %s 个）' "$n")" "$WT" "$JOB"
}
# 丢弃记录：$OUT/discard.env，逐行 键=值，只是数据，谁也不执行它。fac health --drop <活名> <工人> 只读白名单里的键、按值传环境变量，去调本 skill
# 自己的 remote.sh discard（路径不从文件里来；值带换行、控制字符，或键不在白名单里，拒绝）。删远程以前 discard 自己再核一遍，见那里
discard_env() {
  { printf 'FAC_PLACE_CONN=%s\nFAC_JOB=%s\nFAC_ENGINE=%s\nFAC_WORKTREE=%s\nFAC_TMO=%s\nFAC_DROP_SHA=%s\n' "$CONN0" "$JOB" "$ENG" "$WT" "$TMO" "${rhead:-}"
    [ -z "${FAC_LEASE_FILE:-}" ] || printf 'FAC_LEASE_FILE=%s\n' "$FAC_LEASE_FILE"
    [ -z "${FAC_PLACE_CONNECT:-}" ] || printf 'FAC_PLACE_CONNECT=%s\n' "$FAC_PLACE_CONNECT"; } > "$OUT/discard.env" 2>/dev/null
}
drop_cmd() {
  discard_env || :
  echo "  远程的提交留在本机 refs/fac/${JOB}，没丢。不要远程这份就丢弃：fac health --drop ${JOB} ${ENG}（删以前会再核一遍远程工人没在跑、工作目录干净）" >&2
}
# 工人在远程另开的分支、标签、stash，远程目录一删就没了：内容不在当前分支和克隆来的分支里的，先推回裸仓库、再取进本机 refs/fac/<活名>-extra/，取不回就当没收回、不许删。
# 被 .gitignore 挡住的文件按规矩不算成果（提交、_tmp/out、_tmp/evidence 才算），只列出来说一声；装出来的依赖、缓存不列
save_extra() {
  local o kept ign rc fmode="${1:-}"
  rm -f "$OUT/extra.txt"; [ -z "$rwmiss" ] || return 0
  o="$(rsh "cd \"\$HOME/\"$(q "$RW") 2>/dev/null || exit 3
cur=\"\$(git symbolic-ref -q HEAD || :)\"
{ git for-each-ref --format='%(refname) %(objectname)' refs/heads refs/tags; git stash list --format='stash %H' 2>/dev/null; } | { i=0; while read -r r c; do
  [ \"\$r\" != \"\$cur\" ] || continue
  [ -n \"\$(git rev-list -n1 \"\$c\" --not HEAD --remotes 2>/dev/null)\" ] || continue
  i=\$((i+1)); n=\"\${r#refs/heads/}\"; n=\"\${n#refs/}\"; [ \"\$r\" != stash ] || n=\"stash-\$i\"
  git push -qf origin \"\$c:refs/fac-extra/\"$(q "$JOB")\"/\$n\" >/dev/null 2>&1 || exit 4; printf 'FAC_KEEP:%s\n' \"\$n\"
done; } || exit 4
git status --short --ignored 2>/dev/null | sed -n 's/^!! /FAC_IGN:/p' | grep -vE '(^FAC_IGN:|/)(_tmp|_ref|node_modules|target|dist|build|out|coverage|vendor|[.]venv|venv|__pycache__|[^/]*cache[^/]*|[.]next|[.]gradle|[.]idea|[.]DS_Store)(/|$)|[.](pyc|class|o|log)$' | head -8; exit 0" 2>/dev/null)"; rc=$?
  [ "$rc" = 0 ] || { if [ "$fmode" = inspect ]; then echo "旧副本不能清：工人另开的分支或 stash 没能推回，或看不清有没有（$(twhy "$rc" "$T_SSH")）" >&2; else settle_fail "工人另开的分支或 stash 没能推回，或看不清有没有（$(twhy "$rc" "$T_SSH")）"; fi; return 1; }
  kept="$(printf '%s\n' "$o" | sed -n 's/^FAC_KEEP://p')"; ign="$(printf '%s\n' "$o" | sed -n 's/^FAC_IGN://p' | tr '\n' ' ')"
  if [ -n "$kept" ]; then
    xfer git -C "$WT" fetch -q "$H:$BARE" "+refs/fac-extra/$JOB/*:refs/fac/$JOB-extra/*" 2>/dev/null || { if [ "$fmode" = inspect ]; then echo "旧副本不能清：工人另开的分支或 stash 没取回本机（$(twhy "$?" "$T_XFER")）" >&2; else settle_fail "工人另开的分支或 stash 没取回本机（$(twhy "$?" "$T_XFER")）"; fi; return 1; }
    rsh "cd \"\$HOME/\"$(q "$BARE") && git for-each-ref --format='delete %(refname)' refs/fac-extra/$(q "$JOB")/ | git update-ref --stdin" >/dev/null 2>&1 || :
    printf '工人另外留了没并进来的分支或 stash，取回本机了，在 refs/fac/%s-extra/ 下：%s\n' "$JOB" "$(printf '%s' "$kept" | tr '\n' ' ')" > "$OUT/extra.txt"
  fi
  [ -z "$ign" ] || printf '这些文件被 .gitignore 挡住、工人没提交，没带回来：%s\n' "$ign" >> "$OUT/extra.txt"
  [ ! -s "$OUT/extra.txt" ] || cat "$OUT/extra.txt" >&2
  return 0
}
# remote_worker_state：远程这件活的工人在不在跑。输出含 FAC-RUNNING 表示有；FAC-ERR 表示 run.env 看不清；空表示没有。连不上返回非 0
remote_worker_state() {
  local ws
  IFS= read -r -d '' ws <<'EOS' || :
out="$HOME/$ROUT"
if [ -f "$out/worker.pid" ]; then p="$(cat "$out/worker.pid" 2>/dev/null)" || p=""; case "$p" in ''|*[!0-9]*) ;; *) kill -0 "$p" 2>/dev/null && { echo FAC-RUNNING; exit 0; };; esac; fi
tok=""
if [ -f "$out/run.env" ]; then tok="$(sed -n 's/^FAC_RUN_TOKEN=//p' "$out/run.env" 2>/dev/null)" || { echo FAC-ERR; exit 0; }; tok="$(printf '%s\n' "$tok" | tail -1)"; fi
if [ -d "$HOME/fac/work/$RW" ]; then
  CW="$(cwds 2>/dev/null)" && [ -n "$CW" ] && for p in $(inside "$HOME/fac/work/$RW"); do githelper "$p" || { echo FAC-RUNNING; exit 0; }; done
fi
case "$tok" in ''|*[!A-Za-z0-9_-]*) [ -f "$out/run.env" ] || exit 0; echo FAC-ERR; exit 0;; esac
if [ -d /proc ]; then
  for envf in /proc/[0-9]*/environ; do [ -r "$envf" ] || continue; tr '\0' '\n' < "$envf" 2>/dev/null | grep -qxF "FAC_RUN_TOKEN=$tok" && { echo FAC-RUNNING; exit 0; }; done
else
  ps eww -eo pid=,command= 2>/dev/null | awk -v prefix="FAC_RUN_TOKEN" -v val="$tok" 'index($0, prefix "=" val){print "FAC-RUNNING"; exit}' | grep -q FAC-RUNNING && { echo FAC-RUNNING; exit 0; }
fi
exit 0
EOS
  rsh "$(printf '%s\n' "$GUARD" "RW=$(q "$RW")" "ROUT=$(q "$ROUT")"; printf '%s' "$ws")" 2>/dev/null
}
# remote_extra_refs：远程工作目录里另开的分支/标签/stash（不在当前头和已推分支里的），一行一个；连不上/看不清返回非 0
remote_extra_refs() {
  rsh "cd \"\$HOME/$RW\" 2>/dev/null || exit 3
cur=\"\$(git symbolic-ref -q HEAD || :)\"
{ git for-each-ref --format='%(refname) %(objectname)' refs/heads refs/tags; git stash list --format='stash %H' 2>/dev/null; } | while read -r r c; do
  [ -n \"\$r\" ] || continue
  [ \"\$r\" != \"\$cur\" ] || continue
  [ -n \"\$(git rev-list -n1 \"\$c\" --not HEAD --remotes 2>/dev/null)\" ] || continue
  echo \"\$r\"
done" 2>/dev/null
}
# local_ref_contains <提交>：这个提交在本机哪个可达引用里（HEAD、本地/远程分支、标签、refs/backup/*、refs/fac/* 的祖先，经 merge-base --is-ancestor 核实）；没有返回 1
local_ref_contains() {
  local sha="$1" ref
  git -C "$WT" cat-file -e "$sha^{commit}" 2>/dev/null || return 1
  git -C "$WT" merge-base --is-ancestor "$sha" HEAD 2>/dev/null && { printf 'HEAD'; return 0; }
  for ref in $(git -C "$WT" for-each-ref --format='%(refname)' refs/heads refs/remotes refs/tags refs/backup refs/fac 2>/dev/null); do
    git -C "$WT" merge-base --is-ancestor "$sha" "$ref" 2>/dev/null && { printf '%s' "$ref"; return 0; }
  done
  return 1
}
# missing_say <提交>：远程提交带的本机没有的新提交（不含本轮刚存的 refs/fac/<活名>），一次列出来
missing_say() {
  local sha="$1" args="" ref c n
  for ref in $(git -C "$WT" for-each-ref --format='%(refname)' refs/heads refs/remotes refs/tags refs/backup refs/fac 2>/dev/null); do
    [ "$ref" = "refs/fac/$JOB" ] && continue
    args="$args $ref"
  done
  c="$(git -C "$WT" rev-list --max-count=20 "$sha" --not HEAD $args 2>/dev/null | tr '\n' ' ')"
  [ -n "$c" ] || return 0
  n="$(printf '%s\n' "$c" | wc -w | tr -d ' ')"
  printf '；本机没有的新提交 %s 个：%s' "$n" "${c% }"
}
# wip_save_remote <推回选项 -f 或空> [远程分支]：远程把没提交的改动收成 WIP 提交并推到干活分支（_ref/ 不进提交）
wip_save_remote() {
  local pflag="$1" wbr="${2:-}" wipscript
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
for d in node_modules .venv; do
  if [ -L "\$d" ]; then
    git reset -q -- "\$d" 2>/dev/null || :
    if ! git ls-files --error-unmatch -- "\$d" >/dev/null 2>&1; then
      e="\$(git rev-parse --git-path info/exclude 2>/dev/null)" || e=""
      case "\$e" in /*) ;; '') ;; *) e="\$HOME/$RW/\$e";; esac
      if [ -n "\$e" ]; then
        mkdir -p "\$(dirname "\$e")" 2>/dev/null || :
        [ -f "\$e" ] || : > "\$e" 2>/dev/null || :
        if [ -f "\$e" ] && ! grep -qxF "\$d" "\$e" 2>/dev/null; then printf '%s\n' "\$d" >> "\$e" 2>/dev/null || :; fi
      fi
    fi
  fi
done
if git diff --cached --quiet 2>/dev/null; then : > "\$out/fac-wip.sha"
else git commit -q -m "fac 在被掐断时替工人保存：$JOB" >/dev/null 2>&1 || git -c user.name=fac -c user.email=fac@localhost commit -q -m "fac 在被掐断时替工人保存：$JOB" >/dev/null; fi
after=\$(git rev-parse HEAD)
[ "\$after" != "\$before" ] && printf '%s\n' "\$after" > "\$out/fac-wip.sha"
git log -5 --oneline > "\$out/fac-wip-log.txt" 2>/dev/null || :
b="$wbr"
[ -n "\$b" ] || b=\$(git symbolic-ref -q --short HEAD || git rev-parse --abbrev-ref HEAD)
if git push -q $pflag origin "HEAD:refs/heads/\$b" 2>/dev/null; then rm -f "\$HOME/$ROUT/push.rc"
else rc=\$?; echo "\$rc" > "\$HOME/$ROUT/push.rc"; echo "WIP 提交推不上远程裸仓库（rc=\${rc}），算拉回失败" >&2; fi
exit 0
EOS
  rsh "$wipscript"
}
settle() { SETTLE_EXTRA_DONE=0; settle_head "$@" && { [ "${SETTLE_EXTRA_DONE:-0}" = 1 ] || save_extra; }; }
# settle_head <pull|push>：pull 是收尾和恢复，推回带 -f（和 runner、WIP 一样）；push 是重派前，推回不带 -f（推不上就是分叉，停下）
settle_head() {
  local mode="${1:-pull}" br pflag="-f" head0="" why keep="" home="" oldreset="" oldrefs="" oldok="" r="" oldline="" wst="" NEWSAY="" nsrc="" rx="" extra="" ex=""
  SETTLE_MODE="$mode"; SETTLE_DIFF=0; SETTLE_EXTRA_DONE=0; [ "$mode" = push ] && pflag=""
  br="$(wbranch "$(git -C "$WT" rev-parse --abbrev-ref HEAD)")"   # 远程干活的分支（见 wbranch）：核远程的头、拉回都按它
  rstate || { settle_fail "看不清远程工作目录（$(twhy "$?" "$T_SSH")）"; return 1; }
  [ -n "$rwmiss" ] || [ -n "$rwt" ] || { settle_fail "取不到远程工作目录的头"; return 1; }   # 目录不在没什么可核；在却取不到头才算看不清
  lsremote "$br"
  [ "$lsrc" = 0 ] || { settle_fail "取不到远程分支头（$(twhy "$lsrc" "$T_XFER")），看不清远程有什么，不强推"; return 1; }
  # 早先那轮留下的旧目录：里面干净、头又早在本机分支里，就没有东西要收。别把旧提交往回推：推不动会被当成“没收回”，这件活再也派不出去（2026-12-15 真事）
  if [ -n "$rwt" ] && [ -z "$rdirty" ] && { [ "$rwt" != "$rhead" ] || { [ -n "$pushrc" ] && [ "$pushrc" != 0 ]; }; } && git -C "$WT" merge-base --is-ancestor "$rwt" HEAD 2>/dev/null; then home=1; pushrc=""; fi
  # ③ runner 的推回没成：远程工作目录里有没到裸仓库的提交。只有带 WIP 的那一轮（被掐断的收尾、恢复命令）重推；别的轮次直接判不能丢
  if [ -n "$pushrc" ] && [ "$pushrc" != 0 ] && [ "${FAC_SAVE_WIP:-0}" != 1 ]; then
    settle_fail "runner 的提交推不上远程裸仓库（push.rc=${pushrc}），远程工作目录的头 ${rwt:-取不到} 还没回本机"; return 1
  fi
  # #79：重派前远程旧副本和本机分支真正分叉（双方互不为祖先），但旧头（分支头、工作目录头）都已在本机可达引用里（HEAD、refs/backup/*、refs/fac/* 等的祖先，经 is-ancestor 核实），
  # 远程工作目录干净、没有在跑的工人：自动记一行日志、安全删掉旧工作目录，继续推送；远程提交严格领先本机 HEAD 不算分叉，放行走下面先拉回快进；真有本机没有的新提交或有脏改动仍走下面严格拦下的老路
  if [ "$mode" = push ] && [ -n "$rhead" ] && ! git -C "$WT" merge-base --is-ancestor "$rhead" HEAD 2>/dev/null && ! git -C "$WT" merge-base --is-ancestor HEAD "$rhead" 2>/dev/null && { [ -n "$rwmiss" ] || [ -z "$rwt" ] || ! git -C "$WT" merge-base --is-ancestor HEAD "$rwt" 2>/dev/null; }; then
    if [ -z "$rdirty" ] && { [ -z "$pushrc" ] || [ "$pushrc" = 0 ]; }; then
      wst="$(remote_worker_state 2>/dev/null)" || wst="FAC-UNKNOWN"
      case "$wst" in
        *FAC-RUNNING*) settle_fail "远程旧副本的工人还在跑，不能重置或拉回：$H:~/${RW}"; return 1;;
        *FAC-ERR*|*FAC-UNKNOWN*) oldok=0;;
        *)
          oldok=1; oldrefs=""
          if r="$(local_ref_contains "$rhead")"; then oldrefs="分支头 $rhead 在本机 $r"; else oldok=0; fi
          if [ "$oldok" = 1 ] && [ -z "$rwmiss" ] && [ -n "$rwt" ]; then
            if r="$(local_ref_contains "$rwt")"; then oldrefs="${oldrefs}；工作目录头 $rwt 在本机 $r"; else oldok=0; fi
          fi
          ;;
      esac
      if [ "$oldok" = 1 ]; then
        oldline="远程旧副本已安全重置并继续推送：$H:~/${RW}（${oldrefs}；远程工作目录干净、没有在跑的工人）"
        mkdir -p "$OUT" 2>/dev/null || :
        if [ -z "$rwmiss" ] && [ -n "$rwt" ]; then
          save_extra || return 1
          SETTLE_EXTRA_DONE=1
          rsh "$(printf '%s\n' "$GUARD" "JOB=$(q "$JOB")" 'rmdel work "$JOB" || { echo "$DELWHY" >&2; exit 3; }')" >/dev/null || { settle_fail "安全重置远程旧副本时删不掉旧工作目录：$H:~/${RW}"; return 1; }
          rwmiss=1; rwt=""
        fi
        echo "$oldline" >&2
        { printf '%s\n' "$oldline" >> "$OUT/old-copy.log"; } 2>/dev/null || :
        oldreset=1
      fi
    fi
  fi
  # ② 没进提交的先收成 WIP 并推上；头比裸仓库新的（runner 没来得及推）、带 WIP 的那一轮，也在这里推回
  if [ -z "$home" ] && [ -z "$oldreset" ] && [ -n "$rwt" ] && { [ -n "$rdirty" ] || [ "$rwt" != "$rhead" ] || [ "${FAC_SAVE_WIP:-0}" = 1 ]; }; then
    wip_save_remote "$pflag" "$br" || { settle_fail "被掐断的改动没能收成 WIP 或推不上"; return 1; }
    rstate || { settle_fail "收完 WIP 看不清远程工作目录（$(twhy "$?" "$T_SSH")）"; return 1; }
  fi
  # ③ 这一轮自己推过：退出码不是 0 就不过。② 收完 WIP 远程工作目录必须干净
  if [ -n "$pushrc" ] && [ "$pushrc" != 0 ]; then settle_fail "WIP 提交推不上远程裸仓库（rc=${pushrc}），算拉回失败"; return 1; fi
  if [ -n "$rdirty" ]; then settle_fail "远程工作目录还有没进提交的东西：$(printf '%s\n' "$rdirty" | head -3 | tr '\n' ' ')"; return 1; fi
  # ① 按提交号核：远程工作目录的头就是裸仓库的头（没留在远程），且已在本机仓库（能快进就并进本机分支）
  lsremote "$br"
  if [ "$lsrc" != 0 ] || { [ -z "$rhead" ] && [ "$mode" != push ]; }; then settle_fail "取不到远程分支头（$(twhy "$lsrc" "$T_XFER")）"; return 1; fi
  [ -n "$home" ] || [ -z "$rwt" ] || [ "$rwt" = "$rhead" ] || { settle_fail "远程工作目录的头 $rwt 没能推上裸仓库（分支头 ${rhead:-取不到}）"; return 1; }
  head0="$(git -C "$WT" rev-parse HEAD)"
  if [ -z "$oldreset" ] && [ -n "$rhead" ] && ! git -C "$WT" merge-base --is-ancestor "$rhead" HEAD 2>/dev/null; then
    # #43 重派前脱敏快照：远程头就是 push 那次生成的脱敏快照本身（$OUT/noship.base 记着），且远程工作目录无脏改动、
    # 无额外未推回分支/tag/stash、无在跑工人：视为无新提交安全重推放行；远程有快照之后的新提交仍照旧保护不覆盖
    if [ "$mode" = push ]; then
      noship_read; nsrc=$?
      if [ "$nsrc" = 0 ] && git -C "$WT" cat-file -e "$NS_SNAP^{commit}" 2>/dev/null && [ "$rhead" = "$NS_SNAP" ]; then
        if [ -n "$rdirty" ] || { [ -z "$rwmiss" ] && [ "$rwt" != "$rhead" ]; }; then
          settle_fail "脱敏快照 $NS_SNAP 上有脏改动或远程工作目录头不对，不能重推覆盖"; return 1
        fi
        wst="$(remote_worker_state 2>/dev/null)"; rx=$?
        if [ "$rx" != 0 ] || [ -n "$wst" ]; then
          settle_fail "脱敏快照 $NS_SNAP 上看不清工人状态或还有工人在跑（${wst:-问不到}），不能重推覆盖"; return 1
        fi
        if [ -z "$rwmiss" ]; then
          extra="$(remote_extra_refs 2>/dev/null)"; ex=$?
          if [ "$ex" != 0 ]; then
            settle_fail "脱敏快照 $NS_SNAP 的远程工作目录看不清有没有额外分支/tag/stash，不能重推覆盖"; return 1
          fi
          if [ -n "$extra" ]; then
            settle_fail "脱敏快照 $NS_SNAP 的远程工作目录还有额外未推回的分支/tag/stash（$(printf '%s' "$extra" | head -3 | tr '\n' ' ')），不能重推覆盖"; return 1
          fi
        fi
        echo "重派前远程头就是脱敏快照 ${NS_SNAP}（远程干净、无额外分支/tag/stash、无在跑工人），视为无新提交安全重推" >&2
        return 0
      fi
    fi
    if ! pull_back "$br" "$rhead"; then
      # 快进不了先比内容（same_work）：对得上就当已拉回，放行；对不上才拦，拦下时说清差在哪几个文件、怎么比、怎么丢（settle_fail）。
      # 放行以前把远程这个提交另存进本机 refs/fac/<活名>-<短提交号>：refs/fac/<活名> 会被下一轮同名活覆盖，这个按提交号起名，不会。判错了也找得回来，存不下不放行
      NEWSAY="$(missing_say "$rhead")"
      if [ -n "$pbnone" ]; then settle_fail "远程提交 $rhead 还没取回本机：$pbwhy${NEWSAY}"; return 1; fi   # 根本没取回来：不比内容，也不说“留在本机、没丢”
      # #43 无父脱敏快照：远程头是 push 那次脱敏快照本身或它的后代（$OUT/noship.base 记着），不能按普通分叉判死；
      # 没有工人新提交算无改动；有就核对快照以来没碰 .factory/no-ship 清单，再按原顺序保留作者合回本机当前分支
      if [ "$mode" = pull ]; then
        noship_try "$rhead" "$br"; nsrc=$?
        [ "$nsrc" = 2 ] && return 1
        [ "$nsrc" = 0 ] && return 0
      else
        noship_read; nsrc=$?
        if [ "$nsrc" = 0 ] && git -C "$WT" cat-file -e "$NS_SNAP^{commit}" 2>/dev/null && git -C "$WT" merge-base --is-ancestor "$NS_SNAP" "$rhead" 2>/dev/null; then
          settle_fail "远程分支头 $rhead 已有脱敏快照 ${NS_SNAP} 之后的新提交，不能覆盖"; return 1
        fi
      fi
      if same_work "$rhead"; then
        keep="refs/fac/$JOB-$(git -C "$WT" rev-parse --short "$rhead" 2>/dev/null)"
        if [ -n "${keep##*-}" ] && git -C "$WT" update-ref "$keep" "$rhead" 2>/dev/null; then
          echo "远程提交 $rhead 快进不了，但内容已经在本机分支里（${samehow}），当已拉回；远程的提交另存在本机 ${keep}" >&2; return 0
        fi
        SETTLE_DIFF=1; settle_fail "远程提交 $rhead 不在本机分支 $br 里，内容对得上，但没能把它另存进本机 ${keep}，不放行${NEWSAY}"; SETTLE_DIFF=0; return 1
      fi
      SETTLE_DIFF=1; settle_fail "远程提交 $rhead 不在本机分支 $br 里，内容也不同：${pbwhy}$(diff_say "$rhead")${NEWSAY}"; SETTLE_DIFF=0; return 1
    fi
    [ "$mode" != push ] || echo "重派保护：远程分支头 $rhead 还没回本机，已先拉回并进 $br" >&2
  fi
  return 0
}
# 本机工作树没了时收远程：把远程的头取回存成本机 refs/fac/<活名>，没提交的改动存成补丁放进这件活的 out 目录。
# 任何一步不确定都不删远程，但名额照放（登记改成只记远程目录还留着、不占核和内存），并写明东西在哪。
pull_nogit_keep() {
  local why="$1" msg
  msg="拉回失败：${why}。远程工作目录保留在 ${H}:~/${RW}；本机工作树没了，占用已改成只记远程目录（不占核和内存）。"
  [ -z "$sref" ] || msg="${msg}提交已存回本机 ${sref}${ssha:+（${ssha}）}；"
  [ -z "$spatch" ] || msg="${msg}没提交的改动存在 ${spatch}；"
  echo "$msg" >&2
  hold_lease "本机工作树没了：${why}" --idle --remote-dir "$H:~/${RW}" --saved-ref "$sref" --saved-sha "$ssha" --saved-patch "$spatch" --left-note "$note" --woke-ref "$woke"
  exit 1
}
pull_rm() { python3 "$HERE/../placing.py" guard --root "$ROOT" --op delete --path "$1" --apply >/dev/null 2>&1; }   # 本机的证据目录、交付目录要删也走边界闸（placing.guard_remove）：取真路径，只碰本项目 _tmp 里的，闸不让删就留着
# 远程证据拉回本机落在哪、怎么拉（两处拉回共用这一份：pull 和本机工作树没了时的 pull_missing_wt，口径只写在这里）。
# 工作树就是主检出（WT == ROOT）且不是验收角色：主检出只有一份 _tmp/evidence，几件远端活共用会互相盖，各活隔离到 _tmp/factory/<JOB>/evidence；
# 独立工作树、验收角色照旧落工作树的 _tmp/evidence。
# 成了写 $OUT/evidence.sync（evidence-synced <文件数>，隔离落点多一栏写落点；远程没有是 evidence-none）；
# 没成写 evidence-error、原因放进 EVIDENCE_WHY、回非 0，远程留不留由调用方按各自的口径说
pull_evidence() {
  local rc
  EVIDENCE_WHY=""
  if [ "$(cd "$WT" 2>/dev/null && pwd -P)" = "$(cd "$ROOT" 2>/dev/null && pwd -P)" ] && [ "${FAC_ROLE:-}" != "验收" ]; then
    EVIDENCE_DIR="$ROOT/_tmp/factory/$JOB/evidence"
    SHARED_EVIDENCE=1
  else
    EVIDENCE_DIR="$WT/_tmp/evidence"
    SHARED_EVIDENCE=0
  fi
  if ! rsh "[ -d \"\$HOME/\"$(q "$RW")/_tmp/evidence ]" >/dev/null 2>&1; then
    printf 'evidence-none\n' > "$OUT/evidence.sync"
    return 0
  fi
  if [ "$SHARED_EVIDENCE" = 0 ] && [ -L "$WT/_tmp" ]; then
    EVIDENCE_WHY="工作树的 _tmp 是软链接，拉回来会盖掉别处的文件，换成真目录再拉"
  elif ! guard_local copy "$EVIDENCE_DIR" >/dev/null; then
    EVIDENCE_WHY="工作树的 _tmp 不在本项目 _tmp 里，真路径指到别处，拉回来会盖掉别处的文件"
  elif { [ -e "$EVIDENCE_DIR" ] || [ -L "$EVIDENCE_DIR" ]; } && ! guard_local delete "$EVIDENCE_DIR" --apply --skip-out "$OUT" >/dev/null; then
    EVIDENCE_WHY="工作树的 _tmp/evidence 删不得：$(guard_local delete "$EVIDENCE_DIR")"
  elif ! mkdir -p "$EVIDENCE_DIR" 2>/dev/null; then
    EVIDENCE_WHY="证据目录建不了（${EVIDENCE_DIR}）"
  else
    # 退出码要在 || 右边接：写成 elif ! pullrs 再取 $? 拿到的是取反后的 0，超时 124、rsync 的真实退出码都丢了
    pullrs "$H:$RW/_tmp/evidence/" "$EVIDENCE_DIR/" || { rc=$?; EVIDENCE_WHY="$(twhy "$rc" "$T_XFER")${PERR:+：$PERR}"; }
  fi
  if [ -n "$EVIDENCE_WHY" ]; then
    printf 'evidence-error\n' > "$OUT/evidence.sync"
    return 1
  fi
  if [ "$SHARED_EVIDENCE" = 1 ]; then
    printf 'evidence-synced\t%s\t%s\n' "$(find "$EVIDENCE_DIR" -type f 2>/dev/null | wc -l | tr -d ' ')" "$EVIDENCE_DIR" > "$OUT/evidence.sync"
  else
    printf 'evidence-synced\t%s\n' "$(find "$EVIDENCE_DIR" -type f 2>/dev/null | wc -l | tr -d ' ')" > "$OUT/evidence.sync"
  fi
  return 0
}
pull_missing_wt() {
  local sref="" ssha="" spatch="" woke="" note="" bnd rc
  note="本机工作树没了（${WT}）：远程提交取回存成 refs/fac/${JOB}，没提交的改动存成补丁放进这件的 out 目录"
  hold_lease "拉回失败：本机工作树没了，只留远程目录待收" --idle --remote-dir "$H:~/${RW}" --left-note "$note"
  if ! git -C "$ROOT" rev-parse --git-dir >/dev/null 2>&1; then
    pull_nogit_keep "本机仓库也不在（${ROOT}），存不下 refs/fac/${JOB}"
  fi
  mkdir -p "$OUT" || pull_nogit_keep "结果目录建不了（${OUT}）"
  if [ -n "${FAC_LEASE_FILE:-}" ] && [ -e "$FAC_LEASE_FILE" ]; then
    woke="$(python3 - "$FAC_LEASE_FILE" <<'PYWOKED' 2>/dev/null || :
import json,sys
try: print(json.load(open(sys.argv[1],encoding="utf-8")).get("woke_ref") or "")
except Exception: pass
PYWOKED
)"
  fi
  rstate || pull_nogit_keep "看不清远程工作目录（$(twhy "$?" "$T_SSH")）"
  [ -z "$rwmiss" ] || pull_nogit_keep "远程工作目录不在（${H}:~/${RW}），没有头可取"
  [ -n "$rwt" ] || pull_nogit_keep "取不到远程工作目录的头"
  rsh "set -e
cd \"\$HOME/\"$(q "$RW")
mkdir -p \"\$HOME/\"$(q "$ROUT/recover")
h=\$(git rev-parse HEAD) || exit 12
printf '%s\n' \"\$h\" > \"\$HOME/\"$(q "$ROUT/recover/head")
git bundle create \"\$HOME/\"$(q "$ROUT/recover/head.bundle") HEAD >/dev/null 2>&1 || exit 13
idx=\$(mktemp \"\${TMPDIR:-/tmp}/fac-recover.XXXXXX\") || exit 14
trap 'rm -f \"\$idx\"' EXIT
GIT_INDEX_FILE=\"\$idx\" git read-tree HEAD || exit 15
GIT_INDEX_FILE=\"\$idx\" git add -A -- . >/dev/null 2>&1 || exit 16
GIT_INDEX_FILE=\"\$idx\" git reset -q -- _ref/ 2>/dev/null || :
GIT_INDEX_FILE=\"\$idx\" git diff --cached --binary HEAD > \"\$HOME/\"$(q "$ROUT/recover/wip.patch") || exit 17
GIT_OPTIONAL_LOCKS=0 git status --short > \"\$HOME/\"$(q "$ROUT/recover/status.txt") 2>/dev/null || :
git log -5 --oneline > \"\$HOME/\"$(q "$ROUT/recover/log.txt") 2>/dev/null || :" || pull_nogit_keep "在远程生成提交包和改动补丁失败（$(twhy "$?" "$T_SSH")）"
  bnd="$OUT/.fac-recover.bundle"
  pullrs "$H:$ROUT/recover/head.bundle" "$bnd" || { rm -f "$bnd"; pull_nogit_keep "远程提交包没取回本机（$(twhy "$?" "$T_XFER")${PERR:+：$PERR}）"; }
  if ! git -C "$ROOT" fetch -q "$bnd" "+HEAD:refs/fac/$JOB" 2>/dev/null || ! git -C "$ROOT" cat-file -e "$rwt^{commit}" 2>/dev/null; then
    rm -f "$bnd"; pull_nogit_keep "远程提交 ${rwt} 存不进本机 refs/fac/${JOB}"
  fi
  rm -f "$bnd"
  if ! git -C "$ROOT" update-ref "refs/fac/$JOB" "$rwt" 2>/dev/null; then pull_nogit_keep "更新本机 refs/fac/${JOB} 失败"; fi
  sref="refs/fac/$JOB"; ssha="$rwt"
  spatch="$OUT/fac-wip.patch"
  pullrs "$H:$ROUT/recover/wip.patch" "$spatch" || pull_nogit_keep "没提交的改动补丁没取回本机（$(twhy "$?" "$T_XFER")${PERR:+：$PERR}）"
  pullrs "$H:$ROUT/recover/status.txt" "$OUT/fac-wip-status.txt" || pull_nogit_keep "改动清单没取回本机（$(twhy "$?" "$T_XFER")${PERR:+：$PERR}）"
  pullrs "$H:$ROUT/recover/log.txt" "$OUT/fac-wip-log.txt" || pull_nogit_keep "远程最近的提交记录没取回本机（$(twhy "$?" "$T_XFER")${PERR:+：$PERR}）"
  # 取回的提交本机（refs/fac 以外）和主线里都没有：叫醒主控一次，说清存在哪个引用
  if [ -z "$(git -C "$ROOT" for-each-ref --contains "$rwt" --format='%(refname)' 2>/dev/null | grep -v '^refs/fac/' | head -1)" ]; then
    if [ "$woke" != "$rwt" ] && [ "$(cat "$OUT/wake-ref" 2>/dev/null)" != "$rwt" ]; then
      if ! python3 - "$HERE/.." "$ROOT" "$JOB" "$rwt" "$sref" "$spatch" <<'PYWAKE'
import sys
sys.path.insert(0, sys.argv[1])
import pump
root, job, sha, ref, patch = sys.argv[2:7]
st = pump.load_state(root)
action = "远程工作目录的提交 {} 已经取回本机，存在 {}；本机分支和主线里都没有，先看要不要合。本机工作树已经没了，没提交的改动存在 {}。".format(sha, ref, patch)
if pump.append_event(root, st, job, "远程收回的提交不在主线", action):
    pump.save_state(root, st)
PYWAKE
      then pull_nogit_keep "叫醒主控没写成（events.jsonl 写不进去）"; fi
      printf '%s\n' "$rwt" > "$OUT/wake-ref" 2>/dev/null || pull_nogit_keep "叫醒记号写不进 ${OUT}"
      woke="$rwt"
    fi
  fi
  if [ -n "$woke" ]; then
    hold_lease "本机工作树没了：提交已存回，等处理" --idle --remote-dir "$H:~/${RW}" --saved-ref "$sref" --saved-sha "$ssha" --saved-patch "$spatch" --left-note "$note" --woke-ref "$woke" >/dev/null 2>&1 || :
  fi
  # 远程证据和 _tmp/out 文档照常带回本机（工作树目录没了时只在远程真有这些目录时才建那两处分母）；落点和 pull 同一份 pull_evidence
  pull_evidence || pull_nogit_keep "远程证据没取回本机（${EVIDENCE_WHY}）"
  if rsh "[ -n \"\$(find \"\$HOME/\"$(q "$RW")/_tmp/out -type f 2>/dev/null | head -1)\" ]" >/dev/null 2>&1; then
    mkdir -p "$OUT/deliver" && pullrs "$H:$RW/_tmp/out/" "$OUT/deliver/" || { pull_rm "$OUT/deliver" || :; pull_nogit_keep "远程 _tmp/out 里的文档没取回本机（$(twhy "$?" "$T_XFER")${PERR:+：$PERR}）"; }
  fi
  if ! rmout="$(bash "$HERE/remote.sh" destroy files 2>&1)"; then
    pull_nogit_keep "提交和补丁已存回本机，但远程目录没删掉"
  fi
  [ -z "${rmout:-}" ] || printf '%s\n' "$rmout" >&2
  if [ -n "${FAC_LEASE_FILE:-}" ] && [ -e "$FAC_LEASE_FILE" ]; then
    python3 "$HERE/../placing.py" release --path "$FAC_LEASE_FILE" >/dev/null 2>&1 || pull_nogit_keep "远程目录已删，但占用登记没释放（${FAC_LEASE_FILE}）"
  fi
  echo "恢复完成：本机工作树没了；远程提交 $rwt 已取回本机 ${sref}，未提交改动存成补丁 ${spatch}；远程工作目录已删，占用已释放"
  return 0
}
# #43 推送前脱敏（和 relay.sh 同口径）：扫要出门提交树里的密钥（命中退出 2，只报文件行号、不回显原文）；
# SANITIZE_MANIFEST=1（工作树或提交里有 .factory/no-ship）时先造剔除清单的无父单提交快照，扫描并推快照（不带历史）。
# SANITIZE_ON=0（FAC_RELAY_SANITIZE=off）时跳过。结果提交号写进 SAN_SHA；失败直接退出（2 命中 / 1 跑不起来）
sanitize_push_rev() {
  local rev="$1" snap="" src=0 errf man="${SANITIZE_MANIFEST:-0}"
  SAN_SHA="$rev"
  [ -n "$rev" ] || return 0
  [ "${SANITIZE_ON:-0}" = 1 ] || return 0
  if [ "$man" != 1 ] && { [ -f "$WT/.factory/no-ship" ] || git -C "$WT" cat-file -e "$rev:.factory/no-ship" 2>/dev/null; }; then man=1; fi
  errf="$(mktemp)" || { echo "推送必败：脱敏扫描的临时文件建不了，没往外推" >&2; exit 1; }
  if [ "$man" = 1 ]; then
    snap="$(python3 "$HERE/../sanitize.py" snapshot --root "$WT" --rev "$rev" 2> "$errf")" || src=$?
    if [ "$src" != 0 ]; then echo "推送必败：脱敏快照造不出来，没往外推" >&2; tail -n 20 "$errf" >&2; rm -f "$errf"; exit 1; fi
    SAN_SHA="$(printf '%s\n' "$snap" | sed -n '1p')"
    if [ -z "$SAN_SHA" ]; then rm -f "$errf"; echo "推送必败：脱敏快照没给出提交号，没往外推" >&2; exit 1; fi
  fi
  python3 "$HERE/../sanitize.py" scan --root "$WT" --rev "$SAN_SHA" >/dev/null 2> "$errf"; src=$?
  if [ "$src" != 0 ]; then
    if [ "$src" = 2 ]; then echo "推送必败：脱敏扫描命中敏感内容，没往外推" >&2; tail -n 20 "$errf" >&2; rm -f "$errf"; exit 2; fi
    echo "推送必败：脱敏扫描跑不起来（退出 ${src}），没往外推" >&2; tail -n 20 "$errf" >&2; rm -f "$errf"; exit 1
  fi
  rm -f "$errf"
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
  lbr="$(git -C "$WT" rev-parse --abbrev-ref HEAD)"; BRANCH="$(wbranch "$lbr")"   # lbr：本机当前分支名；BRANCH：远程干活的分支（见 wbranch）
  guard_local copy "$OUT" >/dev/null || { echo "输出目录不在本项目 _tmp 里（软链接指到别处？）：$OUT" >&2; exit 1; }
  ref_ok || { echo "工作树的 _ref 不能同步到远程：${REF_WHY}" >&2; exit 1; }
  rm -f "$OUT/discard.env" "$OUT/mat-map" 2>/dev/null   # 上一轮拦下留下的丢弃记录/材料映射不作数了（这一轮 push 会重新判）
  rsh "set -e
mkdir -p $(q "$KIT") $(q "$ROUT/o") $(q "$ROUT/notes") $(q "$(dirname "$RW")")
[ -d $(q "$BARE") ] || git init -q --bare $(q "$BARE")" || exit 1
  # #70 同步参考目录前先在远程核目标/父路径：命中软链接就在 settle 前拒绝，不让它被当成脏改动收 WIP 或穿写
  if [ -n "$REF_SRC" ]; then
    ref_check "$ROUT/ref" || { echo "拒绝同步参考目录 _ref 到远程 $ROUT/ref：${REF_WHY}" >&2; exit 1; }
    if rsh "[ -d \"\$HOME/$RW\" ]" >/dev/null 2>&1; then
      ref_check "$RW/_ref" || { echo "拒绝同步参考目录 _ref 到远程 $RW/_ref：${REF_WHY}" >&2; exit 1; }
    fi
  fi
  # 重派同名活先把远程旧状态看清楚。下面要 -f 推、start 要删远程工作目录重新克隆：远程那份能不能丢只问 settle
  # （拉得回就先拉回本机再派，拉不回就停下报出来，绝不让 -f 把它盖掉）。不过时输出以“重派保护：”开头（fac run 认它：不释放占用、不冷却、不换处）
  SETTLE_MODE=push; settle push || exit 1
  # #43 推送前脱敏：先扫密钥（命中退 2 拦下），有 .factory/no-ship 时造剔除清单的无父单提交快照（不带历史）；FAC_RELAY_SANITIZE=off 关掉
  SANITIZE_ON=0; SANITIZE_MANIFEST=0
  case "${FAC_RELAY_SANITIZE:-on}" in off|0|no|OFF|NO|false|False) ;; *) SANITIZE_ON=1;; esac
  head_src="$(git -C "$WT" rev-parse HEAD 2>/dev/null)" || head_src=""
  if [ "$SANITIZE_ON" = 1 ] && [ -n "$head_src" ]; then
    [ -f "$WT/.factory/no-ship" ] && SANITIZE_MANIFEST=1
    git -C "$WT" cat-file -e "$head_src:.factory/no-ship" 2>/dev/null && SANITIZE_MANIFEST=1
  fi
  if [ -n "$head_src" ]; then sanitize_push_rev "$head_src"; head_push="$SAN_SHA"; else head_push="HEAD"; fi
  # 参考基线按实际基线分支名推成远程 origin/$BASE；主仓另有真实 origin/main 且与 $BASE 不同时，再单独同步成远程 origin/main。
  # 本机当前分支就是基线本身时，基线是工作树 HEAD（见 wbranch）；否则取 refs/remotes/origin/$BASE。
  # 两条都走同一套脱敏：非快照路径保留提交历史，.factory/no-ship 路径仍是无父单提交快照，不泄密也不漏未出门文件
  base_push=""; base_src=""; main_push=""
  if [ "$lbr" = "$BASE" ]; then base_push="$head_push"
  elif git -C "$WT" rev-parse -q --verify "refs/remotes/origin/$BASE" >/dev/null 2>&1; then
    base_src="$(git -C "$WT" rev-parse "refs/remotes/origin/$BASE")"
    sanitize_push_rev "$base_src"; base_push="$SAN_SHA"
  fi
  if [ "$BASE" != main ] && git -C "$WT" rev-parse -q --verify "refs/remotes/origin/main" >/dev/null 2>&1; then
    main_src="$(git -C "$WT" rev-parse "refs/remotes/origin/main")"
    if [ -n "$head_src" ] && [ "$main_src" = "$head_src" ]; then main_push="$head_push"
    elif [ -n "$base_src" ] && [ "$main_src" = "$base_src" ]; then main_push="$base_push"
    else sanitize_push_rev "$main_src"; main_push="$SAN_SHA"; fi
  fi
  # 任务书点名的提交、分支（FAC_MATERIAL）推送前也走同一套脱敏链路（默认开、FAC_RELAY_SANITIZE=off 关）：
  # 命中密钥报“推送必败：…”退 2 拦下；项目有 .factory/no-ship 时按每个材料提交造剔除清单的无父单提交快照再推（不带原历史），
  # 原提交号 -> 实际推的提交号记进 $OUT/mat-map，prepare 核对和 start 建本地引用时按它找（没清单/关脱敏时就是原提交本身）
  mat_push_specs=""
  if [ -n "${FAC_MATERIAL:-}" ]; then
    mat_raw="$(python3 - <<'PYMAT'
import json, os, re
try: mat = json.loads(os.environ.get("FAC_MATERIAL") or "{}")
except ValueError: mat = {}
seen = set()
for x in (mat.get("branches") or []) + (mat.get("commits") or []):
    sha = x.get("sha") or ""
    if re.fullmatch(r"[0-9a-f]{40}", sha) and sha not in seen: seen.add(sha); print(sha)
PYMAT
)"
    mat_map_data=""
    while IFS= read -r msha; do
      [ -n "$msha" ] || continue
      SANITIZE_MANIFEST=0
      sanitize_push_rev "$msha"; mpush="$SAN_SHA"
      mat_push_specs="${mat_push_specs}${mpush}:refs/heads/fac/mat-${msha:0:12}"$'\n'
      mat_map_data="${mat_map_data}${msha} ${mpush}"$'\n'
    done <<< "$mat_raw"
    if [ -n "$mat_raw" ]; then
      mkdir -p "$OUT" 2>/dev/null || :
      mat_map_tmp="$OUT/mat-map.$$"
      if { printf '%s' "$mat_map_data" > "$mat_map_tmp" && mv -f "$mat_map_tmp" "$OUT/mat-map"; }; then :; else
        rm -f "$mat_map_tmp"; echo "推送必败：材料脱敏映射写不进 $OUT/mat-map，没往外推" >&2; exit 1
      fi
    fi
  fi
  remote_sweep
  EP="${FAC_ENGINE_SCRIPT:-$HERE/../engines/$ENG}"
  [ -x "$EP" ] || { echo "没有工人启动脚本：$EP" >&2; exit 1; }
  EPDIR="$(rdir "$EP")"
  # kit 只用自己的副本：引擎脚本所在目录整个推过去，副本里写死的主控机绝对路径改写成远程 kit 路径
  kittmp="$(mktemp -d)"; trap 'rm -rf "$kittmp"' EXIT
  cp -r "$EPDIR/." "$kittmp/" 2>/dev/null || cp "$EP" "$kittmp/"
  # 启动脚本可以是本机 engines/ 里的符号链接（变体：同一个 CLI 配另一个名字）：kit 里放解开的正文，不指向主控机路径；
  # 共用层（engine-lib、转发、安全头）在符号链接目标旁边，本地 engines/ 目录里没有，要补上
  bn_ep="$(basename "$EP")"; rm -f "$kittmp/$bn_ep"; cp -L "$EP" "$kittmp/$bn_ep" || { echo "启动脚本拷不进 kit：$EP" >&2; rm -rf "$kittmp"; exit 1; }
  EPREAL="$(python3 -c 'import os,sys; print(os.path.realpath(sys.argv[1]))' "$EP" 2>/dev/null)"; EPREALDIR="$(dirname "$EPREAL" 2>/dev/null)"
  for ef in engine-lib.sh engine-relay.py engine-prompt.py engine-classify.py safety-header.md git-guard.sh; do [ -f "$EPREALDIR/$ef" ] && cp "$EPREALDIR/$ef" "$kittmp/$ef" 2>/dev/null; done
  [ -f "$kittmp/git-guard.sh" ] && chmod +x "$kittmp/git-guard.sh" 2>/dev/null; true
  # agy 依赖上一级目录的 ../agy-acp.py（不在 engines/ 内）：推 kit 时同目录没有就补进 kit，远程 engine 从同目录找得到
  if [ ! -f "$kittmp/agy-acp.py" ]; then
    need_agy=0
    case "$ENG" in agy|agy-*) need_agy=1;; esac
    [ "$need_agy" = 1 ] || ! grep -q 'agy-acp\.py' "$kittmp/$bn_ep" 2>/dev/null || need_agy=1
    if [ "$need_agy" = 1 ]; then
      for af in "$EPREALDIR/../agy-acp.py" "$HERE/../agy-acp.py"; do
        [ -f "$af" ] && { cp "$af" "$kittmp/agy-acp.py" || { echo "agy-acp.py 拷不进 kit：$af" >&2; rm -rf "$kittmp"; exit 1; }; break; }
      done
    fi
  fi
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
  # engine 是启动脚本正文，前面补一行导出工人名：远程 runner 调的是固定名字 engine，变体（pi-free 这类）靠这一行仍读自己的 engines.d 配置
  qeng="$(printf '%s' "$ENG" | sed "s/'/'\\''/g")"
  { printf "export FACENG_NAME='%s'\n" "$qeng"; cat "$kittmp/$(basename "$EP")"; } > "$kittmp/engine.new" && cp "$kittmp/engine.new" "$kittmp/engine" && rm -f "$kittmp/engine.new" && chmod +x "$kittmp/engine" && cp "$HERE/remote-runner.sh" "$kittmp/runner" && cp "$HERE/../engines/fac-path.sh" "$kittmp/fac-path.sh" && mkdir -p "$kittmp/compat" && cp -r "$HERE/../compat/." "$kittmp/compat/" || { echo "kit 凑不齐，push 停下" >&2; exit 1; }
  ktmp="$KIT.new.$$"
  xfer rsync -a "$kittmp/" "$H:$ktmp/" || { rm -rf "$kittmp"; exit 1; }
  rm -rf "$kittmp"
  # 换 kit 加锁：内核锁（flock）。Linux 有 flock 命令就用它；没有 flock 命令的（macOS）用 python3 的 fcntl，两边是同一个内核锁——kit 里带的 compat/timeout 本来就是 python3 脚本，不添新东西。
  # 两件挤在“旧 kit 已移走、新 kit 未落位”的窗口时，mv 的目标已是目录，不失败（rc=0）而是把源嵌进去（k/t），留下 zcode.new.*、后到的那份没生效。
  # 拿不到锁就等，最多 FAC_KIT_LOCK_WAIT（缺省 60）秒，超时报错退非零。锁挂在换 kit 这个 bash 的文件描述符 9 上，进程一退（被杀也算）内核就放：
  # 不留 owner、不判陈旧、不拆锁。以前那套 mkdir 锁目录 + 认陈旧锁的有窗口：等锁的把已经正常放掉的锁判成陈旧，挪走的却是别人刚拿上的活锁，
  # 两边一起进临界区（12g）。
  # 锁文件（zcode.flock，和 kit 并排）推完留着不删：占着锁的那份文件一删，等它的和后来的就落在两份文件上，一起进临界区。
  # 换名前目标还在就先挪开，挪不开、换不上名都报错退出（换不上把旧的挪回原处），哪一步失败都不留临时目录
  IFS= read -r -d '' swap <<EOSS || :   # 不把 cat 的 here-doc 套进命令替换：bash 3.2 在那里碰到 case 的 ) 会当成括号结束
set -e
t="\$HOME/$ktmp"; k="\$HOME/$KIT"; old="\$k.old.\$\$"; lock="\$k.flock"; maxwait="\${FAC_KIT_LOCK_WAIT:-60}"
lockfail() { echo "等另一件换 kit 的锁超过 \${maxwait} 秒：\$lock 还被占着（占着它的进程还活着）。占锁的进程一退内核就放，不用手拆；一直这样是有一件 push 卡在换 kit 里，看远程还在跑的 bash" >&2; rm -rf "\$t"; exit 1; }
case "\$maxwait" in ''|0|*[!0-9]*) echo "FAC_KIT_LOCK_WAIT 要写 1 以上的整数秒：\$maxwait" >&2; rm -rf "\$t"; exit 1;; esac
{ : 9>"\$lock"; } 2>/dev/null || { echo "换 kit 的锁文件 \$lock 开不了（不是普通文件，或者目录写不了）：挪开它或者修好权限再推" >&2; rm -rf "\$t"; exit 1; }
if command -v flock >/dev/null 2>&1; then
  exec 9>"\$lock"; flock -w "\$maxwait" 9 || lockfail
else
  command -v python3 >/dev/null 2>&1 || { echo "远程没有 flock 命令也没有 python3，换 kit 没法加锁：装上其中一样再推" >&2; rm -rf "\$t"; exit 1; }
  exec 9>"\$lock"
  python3 -c '
import fcntl, signal, sys
def give_up(*_): sys.exit(1)
w = int(sys.argv[2])
if w > 0: signal.alarm(w)
else: sys.exit(1)
signal.signal(signal.SIGALRM, give_up)
fcntl.flock(int(sys.argv[1]), fcntl.LOCK_EX)
' 9 "\$maxwait" || lockfail
fi
[ -x "\$t/engine" ] || { echo "kit 里没有能执行的 engine：启动脚本引用的主控机路径没进 kit" >&2; rm -rf "\$t"; exit 1; }
if [ -e "\$k" ] || [ -L "\$k" ]; then mv "\$k" "\$old" || { echo "旧的 kit 挪不开：\$k → \$old" >&2; rm -rf "\$t"; exit 1; }; fi
mv "\$t" "\$k" || { echo "新 kit 换不上名：\$t → \${k}，旧的挪回原处" >&2; mv "\$old" "\$k" 2>/dev/null || :; rm -rf "\$t"; exit 1; }
rm -rf "\$old"
EOSS
  rsh "$swap" || exit 1
  ui_shots_sync || exit 1
  remote_deps_apply stage || exit 1
  xfer rsync -a "$HERE/../note.sh" "$H:$ROUT/notes/note.sh" || exit 1
  [ -d "${FAC_NOTE_DIR:-}" ] && xfer rsync -a "$FAC_NOTE_DIR/" "$H:$ROUT/notes/" 2>/dev/null || :
  xfer rsync -a "$BRIEF" "$H:$ROUT/brief.run.md" || exit 1
  # 额度恢复后接着跑的验收（FAC_RESUME，同一轮）：上一段干到一半的证据已经拉回本机，这里带过去、start 放回新克隆，工人才接得上；别的都不带
  rsh "rm -rf $(q "$ROUT/evidence-prev")" || exit 1
  if [ "$ROLE" = 验收 ] && [ "${FAC_RESUME:-0}" != 0 ] && [ -d "$WT/_tmp/evidence" ]; then xfer rsync -a "$WT/_tmp/evidence/" "$H:$ROUT/evidence-prev/" || exit 1; fi
  refs=("$head_push:refs/heads/$BRANCH")
  [ -n "$base_push" ] && refs+=("$base_push:refs/heads/$BASE")   # 基线按实际分支名保留 refs/remotes/origin/<BASE>（BASE=main 时就是原来的 main）
  if [ "$BASE" != main ] && [ -n "$main_push" ]; then refs+=("$main_push:refs/heads/main"); fi   # 真实 origin/main 与 $BASE 不同，另外同步
  # 推不上分两类。在哪处都一样失败的（refspec 冲突、对象缺失、工作树没有提交：不是网络、权限、磁盘）换处重试只是空转：打一行“推送必败：”（fac run 认它：
  # 不冷却、不换处），带上 git 原文的末几行。连不上、超时、没权限、磁盘满这些照旧退非 0，fac run 冷却换处
  plog="$(xfer git -C "$WT" push -q -f "$H:$BARE" "${refs[@]}" 2>&1)"; prc=$?
  if [ "$prc" != 0 ]; then
    if [ "$prc" != 124 ] && printf '%s\n' "$plog" | grep -qE 'src refspec|dst ref|more than one src|multiple updates for ref|does not match any|missing|unable to read|bad object|not a valid object|checksum' && ! printf '%s\n' "$plog" | grep -qE 'Permission denied|denied|Could not resolve|timed out|Connection|No space|quota|remote repository|hung up|authentication'; then
      echo "推送必败：换哪处都一样（refspec 冲突、对象缺失，或工作树还没有提交），不是这处的问题。git 原文末尾：" >&2; printf '%s\n' "$plog" | tail -5 | sed 's/^/  /' >&2; exit 1
    fi
    printf '%s\n' "$plog" | tail -5 >&2; exit "$prc"
  fi
  # #43 无父脱敏快照：记下快照号与当时的本机 HEAD（$OUT/noship.base 和远程 $ROUT/noship.base），pull 收尾时据此把工人提交合回本机；
  # 这一轮推的不是脱敏快照（没清单或脱敏关掉）就清掉旧记录，免得 pull 拿旧快照去核对普通分支
  if [ "$SANITIZE_ON" = 1 ] && [ -n "$head_src" ] && [ "$head_push" != "$head_src" ]; then
    ns_tmp="$OUT/noship.base.$$"
    if { printf 'snap=%s\nhead=%s\n' "$head_push" "$head_src" > "$ns_tmp" && mv -f "$ns_tmp" "$OUT/noship.base"; }; then :; else rm -f "$ns_tmp"; echo "脱敏快照记录写不进 $OUT/noship.base，pull 收尾会认不出它是无父快照" >&2; exit 1; fi
    rsh "printf 'snap=%s\nhead=%s\n' $(q "$head_push") $(q "$head_src") > $(q "$ROUT/noship.base")" || { echo "脱敏快照记录写不进远程 $ROUT/noship.base" >&2; exit 1; }
  else
    rm -f "$OUT/noship.base" 2>/dev/null || :
    rsh "rm -f $(q "$ROUT/noship.base")" >/dev/null 2>&1 || :
  fi
  # 任务书点名的提交、分支（FAC_MATERIAL，fac 给的一行 JSON：commits、branches，都带提交号）也推到裸仓库，远程克隆才有（只有它们的活不让远程出局）。
  # 上面已按每个材料提交脱敏并造好要推的提交（有 .factory/no-ship 就是剔除清单的无父快照），这里推原提交号命名的 refs/heads/fac/mat-<提交号>：
  # 名字带原提交号、各推各的——并发任务引用同一个远端叶名、分支在窗口期移动，谁也盖不了谁，所以不带 -f、不推共用名（以前把本机 origin/beta 强推成远程的 beta，和主干抢名字）。
  # 工人要用的原名在 start 里建本地引用（按 $OUT/mat-map 指向实际推的提交）。一条一推、推不上不在这儿拦：prepare 核得到，按材料报
  if [ -n "${mat_push_specs:-}" ]; then
    while IFS= read -r spec; do
      [ -n "$spec" ] && { xfer git -C "$WT" push -q "$H:$BARE" "$spec" >/dev/null 2>&1 </dev/null || :; }
    done <<< "$mat_push_specs"
  fi
  # 整份推过去以后才写 pushed 和“哪台主控机派的”标记（FAC_CTL，见 ctl_id）：推到一半失败的不留标记，扫的时候当老目录
  if [ -n "$REF_SRC" ]; then
    ref_stage "$ROUT/ref" || exit 1
    if rsh "[ -d \"\$HOME/$RW\" ]" >/dev/null 2>&1; then
      ref_stage "$RW/_ref" || exit 1
      ref_wire || exit 1
    fi
  fi
  ctlw=""; [ -z "$CTLID" ] || ctlw="; printf 'FAC_CTL=%s\nFAC_AT=%s\n' $(q "$CTLID") \"\$(date +%s)\" > $(q "$ROUT/fac-ctl")"
  rsh "touch $(q "$ROUT/pushed")$ctlw" || exit 1 ;;
prepare)
  # 工人命令怎么找只写在一处：kit 里那份 fac-path.sh（fac_path cli：~/.local/bin 加工具目录下的 */bin，按远程自己的 FAC_TOOLS_DIR），和机器探测、远程 runner 是同一份。
  # 别处再写一遍就是第二份 PATH：工人 CLI 只装在工具目录下时，机器探测说有、这里却说缺
  CLI="$(python3 -c 'import sys; sys.path.insert(0, sys.argv[1]); import places; print(places.cli_of(sys.argv[2]))' "$HERE/.." "$ENG" 2>/dev/null)"; CLI="${CLI:-$ENG}"   # 启动脚本写了“用的命令”的照它找
  # 项目要求 Node 主版本时先在这台机器上找匹配版本：找不到就立刻退非 0（换机），不等到工人跑满超时才 ENV 作废
  if ! node_major="$(remote_node_major)"; then echo "Node 主版本要求解析失败（检查 FAC_NODE_MIN/.nvmrc/.node-version/package.json#engines.node）" >&2; exit 1; fi
  node_bin=""
  if [ -n "$node_major" ]; then
    if ! node_bin="$(remote_node_select "$node_major")"; then
      echo "远程没有满足 Node >= ${node_major} 的可用版本：prepare 提前退出，换一台有匹配 Node 的机器" >&2; exit 1
    fi
    echo "远程 Node 主版本满足：需要 >= ${node_major}，使用 ${node_bin}" >&2
  fi
  probe_cmd=". \"\$HOME/$(q "$KIT")/fac-path.sh\"; fac_path cli; command -v $(q "$CLI") >/dev/null || command -v $(q "$ENG") >/dev/null || command -v $(q "${ENG%-*}") >/dev/null"
  retry_sleep="${FAC_SSH_RETRY_SLEEP:-1}"; case "$retry_sleep" in ''|*[!0-9]*) retry_sleep=1;; esac
  prc=0; try=0; retried=0
  while [ "$try" -lt 2 ]; do
    rsh "$probe_cmd"; prc=$?
    [ "$prc" = 0 ] && { [ "$retried" = 0 ] || echo "远程连接断过后重试成功：$H" >&2; break; }
    case "$prc" in
      124|255)
        if [ "$try" = 0 ]; then echo "远程连接失败（退出 ${prc}）：短退避 ${retry_sleep} 秒后重试一次：$H" >&2; retried=1; sleep "$retry_sleep"; try=1; continue; fi
        echo "远程连接失败（退出 ${prc}）：重试 1 次仍连不上（124/255 是断连或超时），不能当成命令缺失：$H" >&2; exit 1;;
      *) echo "远程缺工人命令：$ENG" >&2; exit 1;;
    esac
  done
  [ "$prc" = 0 ] || { echo "远程连接失败（退出 ${prc}）：重试 1 次仍失败：$H" >&2; exit 1; }
  ui_shots_sync || exit 1
  remote_deps_apply prepare || exit 1
  BRANCH="$(wbranch "$(git -C "$WT" rev-parse --abbrev-ref HEAD)")"
  cg_line="$(python3 "$HERE/../codegraph.py" remote-plan --root "$ROOT" 2>/dev/null | python3 -c 'import json,sys
try:
    d=json.load(sys.stdin); print(("1" if d.get("enabled") else "0"), d.get("timeout_s") or 300)
except Exception:
    print("0 300")' 2>/dev/null || printf '0 300')"
  cg_enabled="${cg_line%% *}"; cg_tmo="${cg_line#* }"
  case "$cg_enabled" in 0|1) ;; *) cg_enabled=0;; esac
  case "$cg_tmo" in ''|*[!0-9.]*|*.*.*|0|0.0|.) cg_tmo=300;; esac
  remote_codegraph_prepare "$cg_enabled" "$cg_tmo" || :
  EP2="${FAC_ENGINE_SCRIPT:-$HERE/../engines/$ENG}"
  grep -q -- '--probe' "$EP2" 2>/dev/null || exit 0   # 启动脚本没实现 --probe 的没什么可探（要构建工具的活选场所时已经不放远程）
  FAC_BOX_KIT="$KIT" FAC_BOX_ENGINE="$ENG" FAC_BOX_ROUT="$ROUT" FAC_NEED_TOOLS="${FAC_NEED_TOOLS:-}" python3 - "$HERE/.." "$H" "$SSHX" <<'PYBOX'
import json, os, shlex, sys
sys.path.insert(0, sys.argv[1])
import places
kit, eng = os.environ["FAC_BOX_KIT"], os.environ["FAC_BOX_ENGINE"]
need = [t for t in os.environ.get("FAC_NEED_TOOLS", "").split() if t]
# 远程那边：PATH、工具目录按 kit 里那份 fac-path.sh 算（fac_path cli，和 runner 给工人的是同一条；远程自己的 FAC_TOOLS_DIR），先打一行有效值，再叫启动脚本的 --probe（它自己 20 秒封顶）
qkit = shlex.quote(kit)   # kit 路径不带空格和引号（fac/kit/<工人>）；下面用拼的，$HOME 要留在远程展开
q_rout = shlex.quote(os.environ.get("FAC_BOX_ROUT") or "")
script = '. "$HOME/' + qkit + '/fac-path.sh"; fac_path cli\n' + places.TOOLS_ENC_SH   # 有效值百分号编码（带空格的路径不切断这一行），和机器探测的 tools= 同一段
script += 'nb=$(cat "$HOME/' + q_rout + '/node-bin" 2>/dev/null) || nb=""\n[ -z "$nb" ] || [ ! -d "$nb" ] || { export FAC_EXTRA_PATH="$nb"; PATH="$nb:$PATH"; export PATH; }\n'
script += 'printf \'FACBOXDIR tools=%s\\n\' "$(fac_tools_enc "$FAC_TOOLS_DIR")"\n'
# 任务书点名的提交、分支（FAC_MATERIAL，fac 给的一行 JSON，都带提交号）在远程裸仓库里核（克隆就从它来）：和工具探测同一次 --probe，在工人的沙箱里跑。
# 核的是 push 推上去的 refs/heads/fac/mat-<提交号> 指着那个提交（不推共用名，各推各的）。缺了打 FACMATMISS 行，按材料报（标准错误“材料缺：”、标准输出 FACMATSKIP），
# fac run 不冷却这处、这一轮不再选它。名字、提交号不对样的一概当缺（不拿去拼命令）
import re
try: mat = json.loads(os.environ.get("FAC_MATERIAL") or "{}")
except ValueError: mat = {}
chk = [(kind, x.get("name") or "", x.get("sha") or "") for kind, key in (("分支", "branches"), ("提交", "commits")) for x in mat.get(key) or []]
chk = [(k, n, h) for k, n, h in chk if re.fullmatch(r"[0-9a-f]{40}", h) and re.fullmatch(r"[A-Za-z0-9._/\-]+", n)]
mmap = {}
try:
    with open(os.path.join(os.environ.get("FAC_OUT") or "", "mat-map"), encoding="utf-8") as mf:
        for line in mf:
            parts = line.split()
            if len(parts) == 2 and all(re.fullmatch(r"[0-9a-f]{40}", x) for x in parts):
                mmap[parts[0]] = parts[1]
except OSError:
    pass
matsh = ""
if chk:
    matsh += 'mg() { [ "$(git --git-dir="$HOME/fac/"' + shlex.quote(os.environ.get("FAC_PROJECT") or "") + '".git" rev-parse --verify -q "$1^{commit}")" = "$2" ]; }\n'
    for kind, name, sha in chk:
        want = mmap.get(sha, sha)   # 有 .factory/no-ship 时裸仓库里推的是剔除清单的无父快照，按映射核
        if not re.fullmatch(r"[0-9a-f]{40}", want):
            continue
        matsh += 'mg %s %s || echo "FACMATMISS %s %s"\n' % (shlex.quote("refs/heads/fac/mat-" + sha[:12]), want, kind, name)
script += 'bash "$HOME/' + qkit + '/engine" --probe ' + shlex.quote(places.BOX_SH + matsh)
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
miss = [l[len("FACMATMISS "):] for l in out.split("\n") if l.startswith("FACMATMISS ")]
if miss:
    print("FACMATSKIP " + "、".join(miss), flush=True)
    print("材料缺：远程 %s 的克隆里没有任务书点名的 %s：拷进工作树（_ref/）提交上去并推上分支，或改任务书，或只在本机派（FAC_LOCAL_RUN=on）" % (eng, "、".join(miss)), file=sys.stderr)
    sys.exit(1)
PYBOX
  exit $? ;;
start)
  BRANCH="$(wbranch "$(git -C "$WT" rev-parse --abbrev-ref HEAD)")"; envs="$(envlines)"
  if ! node_major="$(remote_node_major)"; then echo "Node 主版本要求解析失败（检查 FAC_NODE_MIN/.nvmrc/.node-version/package.json#engines.node）" >&2; exit 1; fi
  ref_ok || { echo "工作树的 _ref 不能同步到远程：${REF_WHY}" >&2; exit 1; }
  # 远程机多半没配署名，工人第一次提交报 Author identity unknown：把主控机作者工作树的 user.name、user.email（生效值）写进远程克隆的本地 config，不碰远程全局配置。
  # 主控机取不到的项不写，提示一行。值经 q 转义：引号、空格、中文原样过去
  idconf=""; idmiss=""
  git_name="$(git -C "$WT" config user.name 2>/dev/null)"; git_email="$(git -C "$WT" config user.email 2>/dev/null)"
  [ -n "$git_name" ] && idconf+="git -C \"\$HOME/\$RW\" config user.name $(q "$git_name")"$'\n' || idmiss="user.name"
  [ -n "$git_email" ] && idconf+="git -C \"\$HOME/\$RW\" config user.email $(q "$git_email")"$'\n' || idmiss="${idmiss:+${idmiss}、}user.email"
  [ -z "$idmiss" ] || echo "提示：主控机作者工作树没配提交署名（差 ${idmiss}），远程克隆没写这几项，远程工人提交会报 Author identity unknown 或自己猜一个：在作者工作树 git config 设好再派" >&2
  # 任务书点名的分支（FAC_MATERIAL，fac 给的一行 JSON，带提交号）：工人要用任务书里写的名字（origin/beta、某条本机分支），push 推上去的却是 fac/mat-<提交号>，克隆里没有那个名字。
  # 克隆以后在远程工作目录里按引用全名建本地引用，指到那个提交。只建没有的：克隆自己带的、已检出的分支不动（动了工人的工作分支），指着别的提交的说一行
  matref=""; matf="$(mktemp)" && python3 - > "$matf" <<'PYREF'
import json, os, re
try: mat = json.loads(os.environ.get("FAC_MATERIAL") or "{}")
except ValueError: mat = {}
mmap = {}
try:
    with open(os.path.join(os.environ.get("FAC_OUT") or "", "mat-map"), encoding="utf-8") as mf:
        for line in mf:
            parts = line.split()
            if len(parts) == 2 and all(re.fullmatch(r"[0-9a-f]{40}", x) for x in parts):
                mmap[parts[0]] = parts[1]
except OSError:
    pass
for b in mat.get("branches") or []:
    ref, sha = b.get("ref") or "", b.get("sha") or ""   # 引用全名是本机 git 给的，提交号是 fac 解析那个引用得到的；不对样的不建
    if re.fullmatch(r"refs/(heads|remotes)/[A-Za-z0-9._/\-]+", ref) and re.fullmatch(r"[0-9a-f]{40}", sha):
        sha = mmap.get(sha, sha)   # 有 .factory/no-ship 时裸仓库里是脱敏快照，本地引用按映射指过去
        if re.fullmatch(r"[0-9a-f]{40}", sha): print(ref + " " + sha)
PYREF
  while read -r mref msha; do
    [ -n "$mref" ] && [ -n "$msha" ] || continue
    # 远程那段是 set -e：没这个引用时 rev-parse 退 1，光写 r=$(…) 整段就停在这儿（第二台的 start 失败、排队到点）。接一句 || r="" 才走得到 update-ref
    matref+="r=\$(git -C \"\$HOME/\$RW\" rev-parse --verify -q $(q "$mref^{commit}") 2>/dev/null) || r=\"\"; [ -n \"\$r\" ] || git -C \"\$HOME/\$RW\" update-ref $(q "$mref") $(q "$msha")"$'\n'
    matref+="[ -z \"\$r\" ] || [ \"\$r\" = $(q "$msha") ] || echo \"引用 $(q "$mref") 克隆里已经有、指着别的提交 \${r}，没动：任务书说的那个在 refs/heads/fac/mat-* 上\" >&2"$'\n'
  done < "$matf"; rm -f "$matf"
  if [ -n "$REF_SRC" ]; then
    rsh "mkdir -p $(q "$ROUT")" >/dev/null 2>&1 || :
    ref_stage "$ROUT/ref" || exit 1
  fi
  deps_part=""
  if deps_b64="$(remote_deps_b64)"; then deps_part="$(deps_script_body "$deps_b64" noguard)"; fi
  IFS= read -r -d '' script <<EOS || :   # 不把 cat 的 here-doc 套进命令替换：bash 3.2 在那里碰到 case 的 ) 会当成括号结束
set -e
$GUARD
TOOLS_KIT=$(q "$KIT")
$TOOLGUARD
$envs
tools_resolve
if [ "\${UI_SHOTS_ON:-0}" = 1 ]; then
  tools_guard "ui-shots" dir || { echo "拒绝启动：远端工具目录路径越界或是软链接（\${TOOLS_GUARD_WHY}）" >&2; exit 3; }
fi
out="\$HOME/\$ROUT"
rmtmp "\$JOB" || { echo "\$DELWHY" >&2; exit 3; }   # 上一轮留下的临时目录（同名活重派）先清掉；结果目录是软链接、不在 ~/fac/out 下的就不清、不派
if [ -f "\$out/worker.pid" ] && kill -0 "\$(cat "\$out/worker.pid")" 2>/dev/null; then
  if [ -f "\$out/pushed" ] && [ "\$out/pushed" -nt "\$out/worker.pid" ]; then
    echo "上一轮的远端工人还在跑（pid \$(cat "\$out/worker.pid")），不悄悄接旧活：等它完再派，或 ssh 上去掐掉再派" >&2; exit 3
  fi
  echo running; exit 0
fi
rm -f "\$out/rc" "\$out/push.rc" "\$out/driver.log" "\$out/worker.pid"
rmdel work "\$JOB" || { echo "\$DELWHY" >&2; exit 3; }   # 上一轮的克隆：settle 核过才到这里，删以前照样过 delok（~/fac/work、这一级是软链接的就不删、不派）
git clone -q "\$HOME/fac/$PROJECT.git" "\$HOME/\$RW" -b "\$BRANCH"
if [ -L "\$HOME/\$RW/_tmp" ]; then echo "分支里的 _tmp 是软链接，不派：会写到、删到别处去" >&2; exit 3; fi   # fac run 派之前就拦了，这里是最后一道
rm -rf "\$HOME/\$RW/_tmp/evidence"
nodebin=""
if [ -n "$(q "$node_major")" ] && [ -f "\$out/node-bin" ] && [ ! -L "\$out/node-bin" ]; then
  nodebin="\$(cat "\$out/node-bin" 2>/dev/null || :)"
  if [ -n "\$nodebin" ] && [ -d "\$nodebin" ]; then export FAC_EXTRA_PATH="\$nodebin"; PATH="\$nodebin:\$PATH"; export PATH; else nodebin=""; fi
fi
$deps_part
if [ -n "\$nodebin" ]; then
  mkdir -p "\$HOME/\$RW/_tmp/bin" 2>/dev/null || :
  for nb_t in node npm npx pnpm yarn; do [ -x "\$nodebin/\$nb_t" ] || continue; ln -sfn "\$nodebin/\$nb_t" "\$HOME/\$RW/_tmp/bin/\$nb_t" 2>/dev/null || :; done
fi
if [ -d "\$out/ref" ]; then
  if [ -L "\$HOME/\$RW/_ref" ]; then echo "参考目录 _ref 在远程工作树里是软链接，不派" >&2; exit 3; fi
  mkdir -p "\$HOME/\$RW/_ref"
  cp -R -p "\$out/ref/." "\$HOME/\$RW/_ref/" || { echo "参考目录 _ref 放不进远程工作树" >&2; exit 3; }
  mkdir -p "\$HOME/\$RW/.git/info" 2>/dev/null || :
  e="\$HOME/\$RW/.git/info/exclude"
  [ -f "\$e" ] || : > "\$e" 2>/dev/null || :
  if [ -f "\$e" ] && ! grep -qxF '_ref/' "\$e" 2>/dev/null; then printf '_ref/\\n' >> "\$e"; fi
  find "\$HOME/\$RW/_ref" -type f -exec chmod a-w {} + 2>/dev/null || :
fi
if [ -d "\$out/evidence-prev" ]; then mkdir -p "\$HOME/\$RW/_tmp"; mv "\$out/evidence-prev" "\$HOME/\$RW/_tmp/evidence"; fi
$idconf$matref
mkdir -p "\$HOME/\$RW/_tmp/notes"
ln -sfn "\$out/notes" "\$HOME/\$RW/_tmp/notes/\$JOB-\$ENG"
cat > "\$out/run.env" <<'EOFENV'
$envs
EOFENV
# #106：把远端有效工具目录透传给 runner/工人（engine-lib.sh 照它把工具目录只读挂进 bwrap 沙箱）；FAC_UI_SHOTS_DIR 跟着指到 \$TOOLS_DIR/ui-shots
(export LC_ALL=C; printf 'export FAC_TOOLS_DIR=%q\n' "\$TOOLS_DIR") >> "\$out/run.env"
if [ "\${UI_SHOTS_ON:-0}" = 1 ]; then (export LC_ALL=C; printf 'export FAC_UI_SHOTS_DIR=%q\n' "\$TOOLS_DIR/ui-shots") >> "\$out/run.env"; fi
if [ -n "\${FAC_EXTRA_PATH:-}" ]; then (export LC_ALL=C; printf 'export FAC_EXTRA_PATH=%q\nexport PATH=%q:"\$PATH"\n' "\$FAC_EXTRA_PATH" "\$FAC_EXTRA_PATH") >> "\$out/run.env"; fi
# 这件活的临时目录：~/fac/out/<活名>/tmp，活结束连结果目录一起删。路径超过 64 字节就放不下套接字了（上限 104 字节），换短的专属目录 /tmp/fac-<uid>/<活名>，路径登记在结果目录里
t="\$HOME/fac/out/\$JOB/tmp"   # 活名用上面写进 run.env 的 JOB 变量，不在双引号里拼转义过的活名：中文会留下一串转义，收尾时对不上目录（2026-12-15）
if [ "\${#t}" -gt 64 ]; then t="/tmp/fac-\$(id -u)/\$JOB"; mkdir -p "\${t%/*}"; printf '%s\n' "\$t" > "\$out/tmpdir"; fi
(export LC_ALL=C; printf 'FAC_TMP=%q\n' "\$t") >> "\$out/run.env"
[ ! -f "\$out/codegraph-apply.sh" ] || bash "\$out/codegraph-apply.sh" "\$out" "\$HOME/\$RW" || :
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
  guard_local copy "$OUT" >/dev/null || { echo "拉回失败：输出目录不在本项目 _tmp 里（软链接指到别处？）：$OUT" >&2; exit 1; }
  mkdir -p "$OUT"
  # ssh 主连接可能已经没了：插件通道先重接一次，再用带超时的真命令验活（不活就 -O exit 重建），后面的 rsync/git 才走得通
  [ -z "${FAC_PLACE_CONNECT:-}" ] || connect_channel >/dev/null 2>&1 || :
  mux_detect
  ensure_alive || { echo "拉回失败：远程提交号：取不到；远程路径：$H:~/${RW}。远程工作目录保留。重连后一条命令拉回：" >&2; hold_lease "拉回失败：连不上远程"; recovery_cmd; exit 1; }
  # FAC_RECOVER=1（人工恢复、调度室重收）走和收尾同一条路：先把远程这一轮的工人停干净，再取回、核对、删远程、放占用
  if [ "${FAC_RECOVER:-0}" = 1 ]; then
    if ! bash "$HERE/remote.sh" destroy stop >/dev/null 2>&1; then
      echo "拉回失败：停远程工人没停干净。远程工作目录保留在 ${H}:~/${RW}。重连后一条命令拉回：" >&2
      hold_lease "停远程工人没停干净"; recovery_cmd; exit 1
    fi
  fi
  if [ ! -e "$WT/.git" ]; then pull_missing_wt; exit $?; fi
  # 拉回失败：远程工作目录不删，占用标保留，打恢复命令（settle 判不过时也是这几件事，见 settle_fail）
  pull_fail() { echo "拉回失败：$1远程工作目录保留在 ${H}:~/${RW}。重连后一条命令拉回：" >&2; hold_lease "$1"; recovery_cmd; }
  pullrs "$H:$ROUT/o/" "$OUT/" || { rc=$?; pull_fail "（$(twhy "$rc" "$T_XFER")${PERR:+：$PERR}）远程输出没取回本机；"; exit 1; }
  if [ -d "${FAC_NOTE_DIR:-}" ]; then pullrs "$H:$ROUT/notes/" "$FAC_NOTE_DIR/" || { rc=$?; pull_fail "（$(twhy "$rc" "$T_XFER")${PERR:+：$PERR}）远程笔记没取回本机；"; exit 1; }; fi
  sshrun "$H" "cat $(q "$ROUT/rc") 2>/dev/null" > "$OUT/remote.rc" 2>/dev/null || :
  rm -f "$OUT/evidence.sync"
  pull_evidence || { pull_fail "（${EVIDENCE_WHY}）远程证据没取回本机；"; exit 1; }
  # 设计、调研这类活把文档写在工作树的 _tmp/out/（不进提交）：一起带回来，不然远程目录一删就没了。有却取不回，和别的没取回一样算拉回失败、远程留着
  if rsh "[ -n \"\$(find \"\$HOME/\"$(q "$RW")/_tmp/out -type f 2>/dev/null | head -1)\" ]" >/dev/null 2>&1; then
    guard_local copy "$OUT/deliver" >/dev/null || { pull_fail "（交付物目录不在本项目 _tmp 里，软链接指到别处，不写过去）远程 _tmp/out 里的文档没取回本机；"; exit 1; }
    mkdir -p "$OUT/deliver" && pullrs "$H:$RW/_tmp/out/" "$OUT/deliver/" || { rc=$?; guard_local delete "$OUT/deliver" --apply >/dev/null 2>&1 || :; pull_fail "（$(twhy "$rc" "$T_XFER")${PERR:+：$PERR}）远程 _tmp/out 里的文档没取回本机；"; exit 1; }
  fi
  sshrun "$H" "tail -c 2000 $(q "$ROUT/driver.log") 2>/dev/null" > "$OUT/driver-remote.log" 2>/dev/null || :
  # 远程这份能不能丢只问 settle：三样全核过才往下走（FAC_RECOVER 时删目录、释放占用；否则交给 fac run）。不过时它已经标保留占用、打了恢复命令
  SETTLE_MODE=pull; settle pull || exit 1
  # WIP 的记录（fac-wip.sha 等）是 settle 在远程写的，上面那次 rsync 之后才有：再取一次
  pullrs "$H:$ROUT/o/" "$OUT/" || { rc=$?; pull_fail "（$(twhy "$rc" "$T_XFER")${PERR:+：$PERR}）WIP 的记录没取回本机；"; exit 1; }
  if [ "${FAC_RECOVER:-0}" = 1 ]; then
    rmout="$(bash "$HERE/remote.sh" destroy files 2>&1)" || { echo "提交已拉回，但远程工作目录没删掉；占用仍保留：$H:~/${RW}" >&2; exit 1; }
    [ -z "${rmout:-}" ] || printf '%s\n' "$rmout" >&2
    [ -z "${FAC_LEASE_FILE:-}" ] || [ ! -e "$FAC_LEASE_FILE" ] || python3 "$HERE/../placing.py" release --path "$FAC_LEASE_FILE" >/dev/null 2>&1 || { echo "提交已拉回、远程目录已删，但占用登记没释放：$FAC_LEASE_FILE" >&2; exit 1; }
    echo "恢复完成：提交已回本机，远程工作目录已删，占用已释放"
  fi ;;
destroy)
  phase="${1:-all}"
  # 只许在 settle 核过以后调（fac run 收尾、FAC_RECOVER 的 pull）：结果目录连临时目录、工作目录一起删，远程那头只走 rmjob（delok 验过才删；核不过退 3，目录都留着）
  rmscript="$(printf '%s\n' "$GUARD" "JOB=$(q "$JOB")" 'rmjob "$JOB" || { echo "${DELWHY}：远程目录没删，占用别释放" >&2; exit 3; }; reapgone "$JOB"')"
  stopscript="$(printf '%s\n' "$GUARD" "JOB=$(q "$JOB")"; printf '%s' "$STOP_BODY")"
  case "$phase" in
  stop) rsh "$stopscript" ;;
  files) rsh "$rmscript" ;;
  all) rsh "$stopscript" && rsh "$rmscript" ;;
  *) echo "用法：destroy [stop|files]" >&2; exit 2 ;;
  esac ;;
discard)
  # 丢弃远程没拉回的分支（settle 判内容真不同的那一轮留下 $OUT/discard.env，本机 refs/fac/<活名> 留着提交，本机这份不删）。
  # 删以前样样重核，哪一条不成立、看不清，都拒绝、远程不动，说清是哪条：① 本机 refs/fac/<活名> 有这个提交，就是 FAC_DROP_SHA 说的那个；
  # ② 远程分支头还是它（分支已经不在了只是没分支可删）；③ 远程工人没在跑；④ 远程工作目录没有未提交、未跟踪的东西（_ref/ 不进提交，不算）；
  # ⑤ 远程工作目录的头就是要丢的提交或它的祖先（不是：里面还有别的提交）。五条全过才删：先删分支，再删工作目录、释放占用
  no_drop() { echo "不丢：$1。先拉回本机再决定，远程没动" >&2; exit 1; }
  br="$(wbranch "$(git -C "$WT" rev-parse --abbrev-ref HEAD)")"; sha="$(git -C "$WT" rev-parse -q --verify "refs/fac/$JOB^{commit}" 2>/dev/null)"
  if [ -z "$sha" ] || { [ -n "${FAC_DROP_SHA:-}" ] && [ "$FAC_DROP_SHA" != "$sha" ]; }; then
    no_drop "本机没有 refs/fac/$JOB 这个引用，或它不是要丢的那个提交 ${FAC_DROP_SHA:-}"; fi
  lsremote "$br"; [ "$lsrc" = 0 ] || no_drop "取不到远程分支 $br 的头（$(twhy "$lsrc" "$T_XFER")），看不清远程有什么"
  [ -z "$rhead" ] || [ "$rhead" = "$sha" ] || no_drop "远程分支 $br 的头 ${rhead} 不是本机有引用的那个提交 ${sha}（远程后来又有新东西）"
  # ③④⑤ 远程工作目录此刻的样子。工人还在跑（runner 的 pid 活着）不算干净；目录不在没什么可核
  o="$(rsh "out=\"\$HOME/$ROUT\"
if [ -f \"\$out/worker.pid\" ]; then p=\"\$(cat \"\$out/worker.pid\" 2>/dev/null)\"; case \"\$p\" in ''|*[!0-9]*) ;; *) kill -0 \"\$p\" 2>/dev/null && { echo FAC-RUNNING; exit 0; };; esac; fi
tok=\"\"
if [ -f \"\$out/run.env\" ]; then tok=\"\$(sed -n 's/^FAC_RUN_TOKEN=//p' \"\$out/run.env\" 2>/dev/null)\" || { echo FAC-ERR; exit 4; }; tok=\"\$(printf '%s\\n' \"\$tok\" | tail -1)\"; fi
case \"\$tok\" in ''|*[!A-Za-z0-9_-]*) [ -f \"\$out/run.env\" ] || exit 0; echo FAC-ERR; exit 0;; esac
if [ -d /proc ]; then
  for envf in /proc/[0-9]*/environ; do [ -r \"\$envf\" ] || continue; tr '\\0' '\\n' < \"\$envf\" 2>/dev/null | grep -qxF \"FAC_RUN_TOKEN=\$tok\" && { echo FAC-RUNNING; exit 0; }; done
else
  ps eww -eo pid=,command= 2>/dev/null | awk -v prefix=\"FAC_RUN_TOKEN\" -v val=\"\$tok\" 'index(\$0, prefix \"=\" val){print \"FAC-RUNNING\"; exit}' | grep -q FAC-RUNNING && { echo FAC-RUNNING; exit 0; }
fi
exit 0" 2>/dev/null)" || no_drop "看不清远程工人还在不在（$(twhy "$?" "$T_SSH")）"
  case "$o" in *FAC-RUNNING*) no_drop "远程工人还在跑（pid 文件 $ROUT/worker.pid 的进程活着，或带着本轮 FAC_RUN_TOKEN 的进程还在）";; *FAC-ERR*) no_drop "看不清远程工人还在不在（run.env 读不出来，或在却没有这一轮的令牌）";; esac
  rstate || no_drop "看不清远程工作目录（$(twhy "$?" "$T_SSH")）"
  if [ -z "$rwmiss" ]; then
    [ -n "$rwt" ] || no_drop "取不到远程工作目录的头"
    [ -z "$rdirty" ] || no_drop "远程工作目录还有没提交、没跟踪的东西：$(printf '%s\n' "$rdirty" | head -3 | tr '\n' ' ')"
    git -C "$WT" cat-file -e "$rwt^{commit}" 2>/dev/null || no_drop "远程工作目录的头 $rwt 本机没有，看不清它和要丢的提交 ${sha} 的关系"
    [ "$rwt" = "$sha" ] || git -C "$WT" merge-base --is-ancestor "$rwt" "$sha" 2>/dev/null || no_drop "远程工作目录的头 $rwt 不是要丢的提交 ${sha}，也不是它的祖先：里面还有别的提交"
  fi
  if [ -z "$rhead" ]; then echo "远程分支 $br 已经不在，没有分支要删"
  else xfer git -C "$WT" push -q "$H:$BARE" ":refs/heads/$br" || no_drop "删除远程分支 $br 失败（$(twhy "$?" "$T_XFER")），占用不释放，远程工作目录没动"
    echo "已删远程分支 ${br}（提交 ${sha}；本机留在 refs/fac/${JOB}）"; fi
  bash "$HERE/remote.sh" destroy all >/dev/null 2>&1 || { echo "远程分支已删，但远程工作目录没删掉；占用仍保留：$H:~/${RW}" >&2; exit 1; }
  [ -z "${FAC_LEASE_FILE:-}" ] || [ ! -e "$FAC_LEASE_FILE" ] || python3 "$HERE/../placing.py" release --path "$FAC_LEASE_FILE" >/dev/null 2>&1 || { echo "远程分支已删、远程工作目录已删，但占用登记没释放：$FAC_LEASE_FILE" >&2; exit 1; }
  rm -f "$OUT/discard.env" 2>/dev/null
  echo "丢弃完成：远程分支和远程工作目录已删，占用已释放。要的东西本机 refs/fac/$JOB 里还有" ;;
inspect-old)
  # 查这件活的远程旧副本：只报不看，FAC_INSPECT_CLEAN=1（或 FAC_OLD_CLEAN=1）时安全清掉旧工作目录和远程分支；绝不动没有本机引用的新提交
  br="$(wbranch "$(git -C "$WT" rev-parse --abbrev-ref HEAD)")"
  rstate || { echo "旧副本状态看不清（$(twhy "$?" "$T_SSH")）：$H:~/${RW}" >&2; exit 1; }
  lsremote "$br"; [ "$lsrc" = 0 ] || { echo "取不到远程分支头（$(twhy "$lsrc" "$T_XFER")）：$H" >&2; exit 1; }
  if [ -n "$rwmiss" ] && [ -z "$rhead" ]; then echo "没有旧副本：$H:~/${RW} 和远程分支 $br 都不在"; exit 0; fi
  reasons=""; wst="$(remote_worker_state 2>/dev/null)" || wst="FAC-UNKNOWN"
  case "$wst" in *FAC-RUNNING*) reasons="${reasons}；远程工人还在跑";; *FAC-ERR*|*FAC-UNKNOWN*) reasons="${reasons}；看不清远程工人还在不在";; esac
  [ -z "$rdirty" ] || reasons="${reasons}；远程工作目录有没提交/没跟踪的脏改动"
  [ -z "$rhead" ] || r="$(local_ref_contains "$rhead")" || reasons="${reasons}；远程分支头 $rhead 不在本机可达引用里（本机没有的新提交）"
  if [ -z "$rwmiss" ] && [ -n "$rwt" ]; then r2="$(local_ref_contains "$rwt")" || reasons="${reasons}；远程工作目录头 $rwt 不在本机可达引用里（本机没有的新提交）"; fi
  if [ -n "$reasons" ]; then echo "旧副本不能清：$H:~/${RW}${reasons}" >&2; exit 1; fi
  line="旧副本可清：$H:~/${RW}（分支头 ${rhead:-无}、工作目录头 ${rwt:-无} 都已在本机可达引用里，远程干净、没有在跑工人）"
  echo "$line"
  oldclean=0
  case "${FAC_INSPECT_CLEAN:-0}" in 1|yes|on) oldclean=1;; esac
  case "${FAC_OLD_CLEAN:-0}" in 1|yes|on) oldclean=1;; esac
  if [ "$oldclean" = 1 ]; then
    if [ -z "$rwmiss" ] && [ -n "$rwt" ]; then
      mkdir -p "$OUT" 2>/dev/null || :
      save_extra inspect || exit 1
      rsh "$(printf '%s\n' "$GUARD" "JOB=$(q "$JOB")" 'rmdel work "$JOB" || { echo "$DELWHY" >&2; exit 3; }')" >/dev/null || { echo "清旧副本时删不掉旧工作目录：$H:~/${RW}" >&2; exit 1; }
    fi
    if [ -n "$rhead" ]; then xfer git -C "$WT" push -q "$H:$BARE" ":refs/heads/$br" || { echo "清旧副本时删不掉远程分支 $br" >&2; exit 1; }; fi
    echo "已清掉远程旧副本：$H:~/${RW} 分支 $br"
  fi ;;
stop-job)
  # stop-job <活名>：优雅停远程工人进程树（同 destroy stop），尽量把远程未提交改动收成 WIP 推上、把已提交改动取回本机 refs/fac/<活名>、释放占用；
  # 绝不删远程目录（目录留给 pull/恢复或人工处理）
  stopscript="$(printf '%s\n' "$GUARD" "JOB=$(q "$JOB")"; printf '%s' "$STOP_BODY")"
  stopout="$(rsh "$stopscript" 2>&1)"; src=$?
  if [ "$src" != 0 ]; then [ -z "$stopout" ] || printf '%s\n' "$stopout" >&2; echo "停远程工人没停干净（退出 ${src}）：$H 活 $JOB" >&2; exit "$src"; fi
  has_w=0; rsh "[ -d \"\$HOME/$RW\" ]" >/dev/null 2>&1 && has_w=1
  if [ "$has_w" = 1 ]; then
    wiprc=0; wip_save_remote "" "" >/dev/null 2>&1 || wiprc=$?
    if [ "$wiprc" != 0 ]; then
      echo "停止后没能把远程未提交改动收成 WIP 推回（收 WIP 的远程命令退出 ${wiprc}）：$H:~/${RW}；占用不释放、远程目录保留" >&2; exit 1
    fi
    rsrc=0; rstate || rsrc=$?
    if [ "$rsrc" != 0 ]; then
      echo "停止后看不清远程工作目录或 push.rc：$H:~/${RW}；占用不释放、远程目录保留" >&2; exit 1
    fi
    if [ -n "$pushrc" ] && [ "$pushrc" != 0 ]; then
      echo "停止后远程未提交改动没能推到远程裸仓库（push.rc=${pushrc}），WIP 没推回：$H:~/${RW}；占用不释放、远程目录保留" >&2; exit 1
    fi
  fi
  saved=""
  if [ -n "$WT" ] && git -C "$WT" rev-parse --git-dir >/dev/null 2>&1; then
    br="$(wbranch "$(git -C "$WT" rev-parse --abbrev-ref HEAD 2>/dev/null)")"
    lsremote "$br"
    if [ "$lsrc" = 0 ] && [ -n "$rhead" ]; then
      if ! git -C "$WT" cat-file -e "$rhead^{commit}" 2>/dev/null; then
        xfer git -C "$WT" fetch -q "$H:$BARE" "+refs/heads/$br:refs/fac/$JOB" 2>/dev/null || echo "提示：远程提交 ${rhead} 没取回本机（$(twhy "$?" "$T_XFER")）" >&2
      fi
      if git -C "$WT" update-ref "refs/fac/$JOB" "$rhead" 2>/dev/null; then saved="；远程提交 $rhead 已取回本机 refs/fac/$JOB"; fi
    fi
  fi
  if [ -n "${FAC_LEASE_FILE:-}" ] && [ -e "$FAC_LEASE_FILE" ]; then
    python3 "$HERE/../placing.py" release --path "$FAC_LEASE_FILE" >/dev/null 2>&1 || { echo "占用登记没释放：$FAC_LEASE_FILE" >&2; exit 1; }
  else
    python3 - "$HERE/.." "$JOB" "$CONN0" "${FAC_ENGINE:-}" <<'PYREL' >/dev/null 2>&1 || :
import sys
sys.path.insert(0, sys.argv[1])
import placing
job, conn, eng = sys.argv[2], sys.argv[3], sys.argv[4]
for r in placing.active_leases(placing.read_leases()):
    if r.get("job") != job: continue
    if conn and r.get("conn") != conn and r.get("place") != conn: continue
    if eng and r.get("engine") not in ("", eng): continue
    placing.release_lease(r["file"], r.get("pid"))
PYREL
  fi
  case "$stopout" in
    *FAC-STOP-NONE*) echo "远程没有在跑的工人：$H 活 $JOB${saved}";;
    *FAC-STOPPED*) pids="$(printf '%s\n' "$stopout" | sed -n 's/^FAC-STOPPED //p' | tail -1)"; echo "已停止远程工人进程（${pids}）：$H 活 $JOB${saved}";;
    *) echo "已停止远程工人：$H 活 $JOB${saved}";;
  esac ;;
capabilities)
  echo "destroy-split wip-pull heartbeat" ;;
run)   # 兼容旧本机接法：完整跑一遍，仍不写 rc/cost
  "$0" push && "$0" prepare && "$0" start || exit $?
  while :; do line=$("$0" poll) || exit $?; case "$line" in done\ rc=*) rc=${line#done rc=}; "$0" pull; exit "$rc";; missing) "$0" pull; exit 76;; esac; sleep "${FAC_DRIVER_POLL:-15}"; done ;;
  *) echo "用法：remote.sh probe|push|prepare|start|poll|pull|destroy|discard|inspect-old|stop-job <活名>|capabilities|run" >&2; exit 2 ;;
esac
