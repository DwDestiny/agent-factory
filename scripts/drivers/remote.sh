#!/usr/bin/env bash
# 远程打工机驱动，也接只带 connect 的场所插件（FAC_PLACE_CONNECT，通道由它备，ssh/rsync/git 都走它）。契约（fac run ↔ 七个动作）：
# 输入只用环境变量：FAC_PLACE_CONN/FAC_HOST=ssh 名；FAC_JOB、FAC_ENGINE、FAC_ROLE、FAC_WORKTREE、FAC_BRIEF、FAC_OUT、FAC_TMO、FAC_BASE、FAC_PROJECT_ROOT、FAC_NOTE_DIR、FAC_ENGINE_SCRIPT。
# push/prepare/start 返回 0 才算这步成功；poll 查询成功时输出一行 running、done rc=N 或 missing（连不上退出 10）；pull 取回输出、笔记、提交和 _tmp/evidence；destroy 清工作区。start 幂等只看 pid 文件：在跑才不重复启动，上一轮留下的 rc 不挡新一轮。start 把主控机作者工作树的 user.name、user.email 写进远程克隆的本地 config（取不到不写、提示一行）。kit 只用自己的副本：引擎目录整个推过去，主控机绝对路径改写成远程 kit 路径；要带上的外部目录或文件写在启动脚本旁边的 <引擎>.kit 清单里（每行一个），只拷清单列的进 kit/refsN 并改写引用，清单之外一律不碰。
# 驱动不写 out/rc、不写 cost.jsonl：fac run 主体统一写。机器名只在 ~/.config/factory 登记，脚本里不写死。
set -u
# 文件所在目录的真路径：文件本身是软链接就逐级解开，目录里的软链接交给 cd 和 pwd -P。不用 readlink -f：旧 macOS 没有
rdir() { local p="$1" d r n=0; while [ -L "$p" ] && [ "$n" -lt 40 ]; do d="$(cd "$(dirname "$p")" && pwd -P)" || break; r="$(readlink "$p")" || break
  case "$r" in /*) p="$r";; *) p="$d/$r";; esac; n=$((n+1)); done; cd "$(dirname "$p")" && pwd -P; }
act="${1:?动作}"; shift || :
HERE="$(rdir "$0")"
H="${FAC_PLACE_CONN:-${FAC_HOST:?缺 FAC_PLACE_CONN}}"
JOB="${FAC_JOB:?缺 FAC_JOB}"; ENG="${FAC_ENGINE:?缺 FAC_ENGINE}"; ROLE="${FAC_ROLE:-作者}"
WT="${FAC_WORKTREE:?缺 FAC_WORKTREE}"; BRIEF="${FAC_BRIEF:?缺 FAC_BRIEF}"; OUT="${FAC_OUT:?缺 FAC_OUT}"
TMO="${FAC_TMO:-3600}"; BASE="${FAC_BASE:-main}"; ROOT="${FAC_PROJECT_ROOT:-$WT}"; PROJECT="${FAC_PROJECT:-$(basename "$ROOT")}"
BARE="fac/$PROJECT.git"; RW="fac/work/$JOB"; ROUT="fac/out/$JOB"; KIT="fac/kit/$ENG"
# 场所插件带 connect 的（fac 传 FAC_PLACE_CONNECT=<插件>/connect）：先让它把通道备好，标准输出一行 ssh 选项、一行主机名
# （通道自己吐的东西在前面，取末尾两行）。之后 ssh、rsync（RSYNC_RSH）、git（GIT_SSH_COMMAND）都走这条通道；
# 没带的照旧拿连接方式当 ssh 名。这类场所就当普通远程机驱动，仓库不知道通道是怎么备的。
SSHX=""; if [ -n "${FAC_PLACE_CONNECT:-}" ]; then
  cout="$("$FAC_PLACE_CONNECT" "$H" </dev/null)" || { echo "connect 没备好通道（退出 $?）：$H" >&2; exit 1; }   # stdin 给 /dev/null：备通道多半要包一层 pty，会吃调用方的输入
  cout="$(printf '%s\n' "$cout" | tr -d '\r\000')"   # 通道多半包了一层 pty：行尾的 \r、NUL 不剥掉会粘进选项里
  SSHX="$(printf '%s\n' "$cout" | sed '/^[[:space:]]*$/d' | tail -n 2 | head -n 1)"
  H="$(printf '%s\n' "$cout" | sed '/^[[:space:]]*$/d' | tail -n 1)"
  [ -n "$SSHX" ] && [ -n "$H" ] || { echo "connect 要在标准输出打一行 ssh 选项、一行主机名" >&2; exit 1; }
fi
SSHB=(-o BatchMode=yes -o ConnectTimeout=6)
if [ -n "$SSHX" ]; then SSHB+=($SSHX); export RSYNC_RSH="ssh ${SSHB[*]}" GIT_SSH_COMMAND="ssh ${SSHB[*]}"; fi   # 选项按空白拆；rsync、git 靠 stdin/stdout 传数据，不带 -n
SSHOPTS=(-n "${SSHB[@]}")
q() { printf '%q' "$1"; }
rsh() { local script="$1" b64; b64=$(printf '%s\n' "$script" | base64 | tr -d '\n'); ssh "${SSHOPTS[@]}" "$H" "(echo $b64 | base64 -d 2>/dev/null || echo $b64 | base64 -D) | bash"; }
envlines() {
  printf 'JOB=%q\nENG=%q\nROLE=%q\nTMO=%q\nBRANCH=%q\nRW=%q\nROUT=%q\nKIT=%q\n' "$JOB" "$ENG" "$ROLE" "$TMO" "$BRANCH" "$RW" "$ROUT" "$KIT"
  printf 'FAC_WORKER_ROLE=%q\n' "$ROLE"
  local v
  for v in FAC_DEVIN_MODEL FAC_ZCODE_MODEL FAC_ZCODE_MODE FAC_PI_PROVIDER FAC_PI_MODEL FAC_AGY_MODEL FAC_CODEX_MODEL; do
    [ -n "${!v:-}" ] && printf '%s=%q\n' "$v" "${!v}"
  done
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
  rsync -a "$kittmp/" "$H:$KIT/" || { rm -rf "$kittmp"; exit 1; }
  rsync -a "$kittmp/engine" "$H:$KIT/engine" 2>/dev/null || rsync -a "$kittmp/$(basename "$EP")" "$H:$KIT/engine" 2>/dev/null || :
  rm -rf "$kittmp"
  ssh "${SSHOPTS[@]}" "$H" "chmod +x $(q "$KIT/engine") $(q "$KIT")/*.sh 2>/dev/null; [ -x $(q "$KIT/engine") ]" || { echo "kit 里没有能执行的 engine：启动脚本引用的主控机路径没进 kit" >&2; exit 1; }
  rsync -a "$HERE/remote-runner.sh" "$H:$KIT/runner" || exit 1
  rsync -a "$HERE/../note.sh" "$H:$ROUT/notes/note.sh" || exit 1
  [ -d "${FAC_NOTE_DIR:-}" ] && rsync -a "$FAC_NOTE_DIR/" "$H:$ROUT/notes/" 2>/dev/null || :
  rsync -a "$BRIEF" "$H:$ROUT/brief.run.md" || exit 1
  refs=("HEAD:refs/heads/$BRANCH")
  git -C "$WT" rev-parse -q --verify "refs/remotes/origin/$BASE" >/dev/null && refs+=("refs/remotes/origin/$BASE:refs/heads/main")
  git -C "$WT" push -q -f "$H:$BARE" "${refs[@]}" || exit 1
  rsh "touch $(q "$ROUT/pushed")" || exit 1 ;;
prepare)
  rsh "export PATH=\"\$HOME/.local/bin:\$PATH\"; command -v $(q "$ENG") >/dev/null" || { echo "远程缺工人命令：$ENG" >&2; exit 1; } ;;
start)
  BRANCH="$(git -C "$WT" rev-parse --abbrev-ref HEAD)"; envs="$(envlines)"
  # 远程机多半没配署名，工人第一次提交报 Author identity unknown：把主控机作者工作树的 user.name、user.email（生效值）写进远程克隆的本地 config，不碰远程全局配置。
  # 主控机取不到的项不写，提示一行。值经 q 转义：引号、空格、中文原样过去
  idconf=""; idmiss=""
  git_name="$(git -C "$WT" config user.name 2>/dev/null)"; git_email="$(git -C "$WT" config user.email 2>/dev/null)"
  [ -n "$git_name" ] && idconf+="git -C \"\$HOME/\$RW\" config user.name $(q "$git_name")"$'\n' || idmiss="user.name"
  [ -n "$git_email" ] && idconf+="git -C \"\$HOME/\$RW\" config user.email $(q "$git_email")"$'\n' || idmiss="${idmiss:+${idmiss}、}user.email"
  [ -z "$idmiss" ] || echo "提示：主控机作者工作树没配提交署名（差 ${idmiss}），远程克隆没写这几项，远程工人提交会报 Author identity unknown 或自己猜一个：在作者工作树 git config 设好再派" >&2
  script=$(cat <<EOS
set -e
$envs
out="\$HOME/\$ROUT"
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
nohup bash "\$HOME/\$KIT/runner" "\$out" > "\$out/driver.log" 2>&1 < /dev/null &
echo \$! > "\$out/worker.pid"
echo started
EOS
)
  rsh "$script" ;;
poll)
  script=$(cat <<EOS
out="\$HOME/$ROUT"
if [ -f "\$out/worker.pid" ] && kill -0 "\$(cat "\$out/worker.pid")" 2>/dev/null; then echo running
elif [ -f "\$out/rc" ]; then echo "done rc=\$(cat "\$out/rc")"
elif [ -f "\$out/worker.pid" ]; then echo missing
else echo missing; fi
EOS
)
  rsh "$script" || exit 10 ;;
pull)
  mkdir -p "$OUT"
  rsync -a "$H:$ROUT/o/" "$OUT/" 2>/dev/null || :
  [ -d "${FAC_NOTE_DIR:-}" ] && rsync -a "$H:$ROUT/notes/" "$FAC_NOTE_DIR/" 2>/dev/null || :
  ssh "${SSHOPTS[@]}" "$H" "cat $(q "$ROUT/rc") 2>/dev/null" > "$OUT/remote.rc" 2>/dev/null || :
  mkdir -p "$WT/_tmp/evidence" 2>/dev/null || :
  rsync -a "$H:$RW/_tmp/evidence/" "$WT/_tmp/evidence/" 2>/dev/null || :
  ssh "${SSHOPTS[@]}" "$H" "tail -c 2000 $(q "$ROUT/driver.log") 2>/dev/null" > "$OUT/driver-remote.log" 2>/dev/null || :
  br="$(git -C "$WT" rev-parse --abbrev-ref HEAD)"
  if git -C "$WT" fetch -q "$H:$BARE" "refs/heads/$br" 2>/dev/null; then
    git -C "$WT" merge -q --ff-only FETCH_HEAD 2>/dev/null || { git -C "$WT" update-ref "refs/fac/$JOB" FETCH_HEAD 2>/dev/null; echo "取回的提交不能快进，留在 refs/fac/$JOB" >&2; }
  fi ;;
destroy)
  rsh "rm -rf $(q "$RW"); rm -f $(q "$ROUT/worker.pid")" ;;
run)   # 兼容旧本机接法：完整跑一遍，仍不写 rc/cost
  "$0" push && "$0" prepare && "$0" start || exit $?
  while :; do line=$("$0" poll) || exit $?; case "$line" in done\ rc=*) rc=${line#done rc=}; "$0" pull; exit "$rc";; missing) "$0" pull; exit 76;; esac; sleep "${FAC_DRIVER_POLL:-5}"; done ;;
*) echo "用法：remote.sh probe|push|prepare|start|poll|pull|destroy|run" >&2; exit 2 ;;
esac
