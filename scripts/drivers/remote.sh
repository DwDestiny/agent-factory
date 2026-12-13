#!/usr/bin/env bash
# 远程打工机驱动。契约（fac run ↔ 七个动作）：
# 输入只用环境变量：FAC_PLACE_CONN/FAC_HOST=ssh 名；FAC_JOB、FAC_ENGINE、FAC_ROLE、FAC_WORKTREE、FAC_BRIEF、FAC_OUT、FAC_TMO、FAC_BASE、FAC_PROJECT_ROOT、FAC_NOTE_DIR、FAC_ENGINE_SCRIPT。
# push/prepare/start 返回 0 才算这步成功；poll 查询成功时输出一行 running、done rc=N 或 missing（连不上退出 10）；pull 取回输出、笔记、提交和 _tmp/evidence；destroy 清工作区。start 幂等只看 pid 文件：在跑才不重复启动，上一轮留下的 rc 不挡新一轮。kit 只用自己的副本：引擎目录整个推过去，主控机绝对路径改写成远程 kit 路径；脚本里引用（绝对路径和 $HOME 两种写法）的主控机文件，所在目录整个拷进 kit/refsN 并把引用改写过去。
# 驱动不写 out/rc、不写 cost.jsonl：fac run 主体统一写。机器名只在 ~/.config/factory 登记，脚本里不写死。
set -u
act="${1:?动作}"; shift || :
HERE="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
H="${FAC_PLACE_CONN:-${FAC_HOST:?缺 FAC_PLACE_CONN}}"
JOB="${FAC_JOB:?缺 FAC_JOB}"; ENG="${FAC_ENGINE:?缺 FAC_ENGINE}"; ROLE="${FAC_ROLE:-作者}"
WT="${FAC_WORKTREE:?缺 FAC_WORKTREE}"; BRIEF="${FAC_BRIEF:?缺 FAC_BRIEF}"; OUT="${FAC_OUT:?缺 FAC_OUT}"
TMO="${FAC_TMO:-3600}"; BASE="${FAC_BASE:-main}"; ROOT="${FAC_PROJECT_ROOT:-$WT}"; PROJECT="${FAC_PROJECT:-$(basename "$ROOT")}"
BARE="fac/$PROJECT.git"; RW="fac/work/$JOB"; ROUT="fac/out/$JOB"; KIT="fac/kit/$ENG"
SSHOPTS=(-n -o BatchMode=yes -o ConnectTimeout=6)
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
  python3 - "$HERE/.." "$H" <<'PYPROBE'
import sys
sys.path.insert(0,sys.argv[1])
import places
rc,out=places.rsh(sys.argv[2],places.PROBE_SH)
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
  EPDIR="$(cd "$(dirname "$(readlink -f "$EP")")" && pwd)"
  # kit 只用自己的副本：引擎脚本所在目录整个推过去，副本里写死的主控机绝对路径改写成远程 kit 路径
  kittmp="$(mktemp -d)"; trap 'rm -rf "$kittmp"' EXIT
  cp -r "$EPDIR/." "$kittmp/" 2>/dev/null || cp "$EP" "$kittmp/"
  python3 - "$EPDIR" "\$HOME/$KIT" "$kittmp" <<'PYREW' || { echo "kit 引用收集失败，push 停下" >&2; exit 1; }
import os,sys,re,shutil
src,dst=sys.argv[1],sys.argv[2]
kitdir=sys.argv[3]
home=os.path.expanduser("~")
sysdirs=re.compile(r'^/(usr|bin|sbin|etc|lib|lib64|dev|proc|sys|var|tmp|opt|System|Library)(/|$)')
tok=re.compile("(\\$\\{?HOME\\}?/[^\\s\"'`<>,;:|)]+|/[^\\s\"'`<>,;:|)]+)")
refd={}
def dirsize(d):
    tot=0
    for dp,ds,fs in os.walk(d, followlinks=False):
        for ff in fs:
            try: tot+=os.lstat(os.path.join(dp,ff)).st_size
            except OSError: pass
    return tot
def scan(x):
    out=[]
    for m in tok.finditer(x):
        w=m.group(0)
        real=re.sub(r'^\$\{?HOME\}?',home,w)
        if w.startswith('/') and sysdirs.match(w): continue
        out.append((w,real))
    return out
# 找出脚本里引用的、主控机上存在的文件（绝对路径和 $HOME 两种写法）：所在目录整个拷进 kit/refsN，引用改写成远程 kit 路径；新拷进来的也扫，至多 5 轮
for rnd in range(5):
    new=0
    for dp,ds,fs in os.walk(kitdir):
        for fn in fs:
            p=os.path.join(dp,fn)
            if os.path.islink(p): continue   # 链接不改写：open(w) 会跟到主控机原文件
            try: x=open(p,encoding="utf-8").read()
            except (UnicodeDecodeError,OSError): continue
            changed=False
            for w,real in sorted(scan(x),key=lambda r:-len(r[0])):   # 长的先替，免得短引用先把长引用啃坏
                if os.path.islink(real) or not os.path.isfile(real): continue   # 只收普通文件，符号链接不跟
                rp=os.path.realpath(real)
                if rp.startswith(os.path.realpath(kitdir)+os.sep): continue   # 已在 kit 里
                if rp.startswith(os.path.realpath(src)+os.sep): continue      # 引擎目录里的，EPDIR 改写管
                sd=os.path.dirname(real)   # 按字面引用取所在目录，不递归往上
                if sd in (home,"/",""):
                    print("引用 %s 所在目录太大，不能进 kit：%s"%(w,sd),file=sys.stderr); sys.exit(3)
                if sd not in refd:
                    sz=dirsize(sd)
                    if sz>50*1024*1024:
                        print("引用 %s 所在目录 %s 有 %dM，超过 50M 上限，不能进 kit"%(w,sd,sz//1048576),file=sys.stderr); sys.exit(3)
                    sub="refs%d"%len(refd)
                    try: shutil.copytree(sd,os.path.join(kitdir,sub),symlinks=True)
                    except OSError: continue
                    refd[sd]=sub; new+=1
                rel=os.path.relpath(rp,sd)
                x=x.replace(w,"%s/%s/%s"%(dst,refd[sd],rel)); changed=True
            if changed: open(p,"w",encoding="utf-8").write(x)
    if not new: break
for dp,ds,fs in os.walk(kitdir):
    for f in fs:
        p=os.path.join(dp,f)
        if os.path.islink(p): continue
        try:
            x=open(p,encoding="utf-8").read()
        except (UnicodeDecodeError,OSError):
            continue   # 二进制原样拷
        if src in x:
            open(p,"w",encoding="utf-8").write(x.replace(src,dst))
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
  script=$(cat <<EOS
set -e
$envs
out="\$HOME/\$ROUT"
if [ -f "\$out/worker.pid" ] && kill -0 "\$(cat "\$out/worker.pid")" 2>/dev/null; then
  if [ -f "\$out/pushed" ] && [ "\$out/pushed" -nt "\$out/worker.pid" ]; then
    echo "上一轮的远端工人还在跑（pid \$(cat "\$out/worker.pid")），不悄悄接旧活：先 fac ws collect 取回、或等它完、或 ssh 上去掐掉再派" >&2; exit 3
  fi
  echo running; exit 0
fi
rm -f "\$out/rc" "\$out/push.rc" "\$out/driver.log" "\$out/worker.pid"
rm -rf "\$HOME/\$RW"
git clone -q "\$HOME/fac/$PROJECT.git" "\$HOME/\$RW" -b "\$BRANCH"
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
