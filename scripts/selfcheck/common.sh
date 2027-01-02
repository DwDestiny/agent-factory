# 自检的公共部分，不单独跑：各片的开头（run.sh 先 source 它）、公共夹具 sc_fixture、分片表 sc_shards、各片的结尾 sc_wrap。调度器是上一级的 selfcheck.sh
# 每一节的正文在同目录 <节>.sh；哪一片按什么顺序跑哪几节，列在下面的 sc_shards
set -u
# 外面带进来的 FAC_ 变量先全清掉（派工环境里有 FAC_NO_VERIFIER 这类绕闸的，留着自检会误红）：下面用到的都是自己设的
unset ${!FAC_@}
export FAC_LOADAVG='0.1 0.1 0.1'; export FAC_DRIVER_POLL=0.1   # 自检里不等默认的 15 秒问一次进度，夹具明写小的   # 跑自检的机器自己忙（CI 上常有），会把验收记成环境失败；缺省钉成不忙，要测忙的那几条自己写 9999
H="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd -P)"; bad=0; n=0; SC_FAILS=0
# macOS 没有 timeout：fac selfcheck 起的已经放了 compat，直接 bash scripts/selfcheck.sh 跑的这里补（下面的替身、假远程都照写 timeout）
command -v timeout >/dev/null 2>&1 || export PATH="$H/scripts/compat:$PATH"
# ZCode 沙箱在 /usr/local/sbin 放了一层 git 包装（挡住 stash 这类跨工作树命令）；自检的假远程是在本机模拟另一台机器，
# 工人要能正常 git stash（16d2 验远程 stash 收回），所以这里改用系统自带的 /usr/bin/git，别让包装混进假远程。
if [ "$(command -v git 2>/dev/null)" = /usr/local/sbin/git ] && [ -x /usr/bin/git ]; then export PATH="/usr/bin:$PATH"; fi
SC_LINES="$(mktemp)"; trap 'rm -f "$SC_LINES"' EXIT   # ok 每调一次记一笔，结尾核对这个行数和 n（见文件末尾）
# nvm 装好的 node 不一定在 PATH（非交互 shell 不读 ~/.bashrc）；安装测试要跑真 install.mjs，补一串通用 nvm 路径
if ! command -v node >/dev/null 2>&1; then for nd in "$HOME"/.nvm/versions/node/*/bin; do [ -x "$nd/node" ] && PATH="$nd:$PATH" && break; done; export PATH; fi
ok() { n=$((n+1)); if [ "$2" = 0 ]; then echo "  过 $1"; else echo "  没过 $1"; bad=1; SC_FAILS=$((SC_FAILS+1)); fi; echo x >> "$SC_LINES"; }   # 结果只看 SC_FAILS：用例里拿 bad 当临时变量（bad=""）清不掉前面的红   # 标签里带命令替换的，先把退出码存进变量再 ok，不然命令替换会把它冲成自己的退出码，这条永远绿
has() { grep -qF -- "$2" <<<"$1"; }
token_gone() { python3 - "$1" <<'PYTOKCHK'
import os,subprocess,sys
tok=("FAC_RUN_TOKEN="+sys.argv[1]).encode() if len(sys.argv)>1 and sys.argv[1] else b""
if not tok: sys.exit(1)
found=[]
if os.path.isdir("/proc"):
    for n in os.listdir("/proc"):
        if not n.isdigit(): continue
        try:
            st=open("/proc/%s/stat"%n,"rb").read(); rest=st[st.rfind(b")")+2:].split()
            env=open("/proc/%s/environ"%n,"rb").read()
        except OSError: continue
        if rest and rest[0]!=b"Z" and tok in env.split(b"\0"): found.append(n)
else:
    try: out=subprocess.check_output(["ps","eww","-eo","pid=,command="],stderr=subprocess.DEVNULL).decode("utf-8","replace")
    except (OSError,subprocess.CalledProcessError): out=""
    for line in out.splitlines():
        p=line.strip().split(None,1)
        if p and p[0].isdigit() and tok.decode() in line: found.append(p[0])
if found: print("token 进程还在："+" ".join(found),file=sys.stderr)
sys.exit(1 if found else 0)
PYTOKCHK
}
touch_rel() { local off="$1"; shift; python3 -c 'import os,sys,time; t=time.time()+float(sys.argv[1]); [os.utime(p,(t,t)) for p in sys.argv[2:]]' "$off" "$@"; }

legacy_m2_cache() {   # 自检里临时换 FAC_ENGINES 的段落用：按当前/给定工人集合把本机 M2 缓存记成已核，开工闸在 gate_mode 只认这份指纹
  local engines="${1-}"
  if [ "$#" -gt 0 ]; then FAC_ENGINES="$engines" python3 - "$H" <<'PYM2SC'
import sys, time
sys.path.insert(0, sys.argv[1] + "/scripts")
import start
cands = start.engine_candidates(); fp = start.engine_fingerprint(cands)
fams = []
for n in cands:
    f = start.family(n)
    if f not in fams: fams.append(f)
start.save_cache("m2.json", {"at": time.time(), "iso": start.now_iso(), "fingerprint": fp, "pass": True,
    "usable": cands, "families": fams, "evidence": ["自检夹具：假工人集合不重复真探"], "summary": "工人能用", "warning": ""})
PYM2SC
  else
    python3 - "$H" <<'PYM2SC'
import sys, time
sys.path.insert(0, sys.argv[1] + "/scripts")
import start
cands = start.engine_candidates(); fp = start.engine_fingerprint(cands)
fams = []
for n in cands:
    f = start.family(n)
    if f not in fams: fams.append(f)
start.save_cache("m2.json", {"at": time.time(), "iso": start.now_iso(), "fingerprint": fp, "pass": True,
    "usable": cands, "families": fams, "evidence": ["自检夹具：假工人集合不重复真探"], "summary": "工人能用", "warning": ""})
PYM2SC
  fi
}

legacy_start_ready() {   # 0.14.0 起老项目缺的开工步骤也拦：把夹具补成已经补齐开工的成熟老项目。用法：legacy_start_ready [local] [--root 目录] [--engines "工人列表"]
  local local_factory="" root="" engines="" oldpwd="$PWD" a
  while [ $# -gt 0 ]; do
    case "$1" in
      local) local_factory=local; shift ;;
      --root) root="${2:-}"; shift; [ $# -eq 0 ] || shift ;;
      --root=*) root="${1#--root=}"; shift ;;
      --engines) engines="${2:-}"; shift; [ $# -eq 0 ] || shift ;;
      --engines=*) engines="${1#--engines=}"; shift ;;
      *) [ -z "$root" ] && [ -d "$1" ] && root="$1"; shift ;;
    esac
  done
  root="${root:-$PWD}"; engines="${engines:-${FAC_ENGINES:-enga engb}}"
  cd "$root" || return 1
  bash "$F" init > "$T/legacy-init.out" 2>&1 || { cat "$T/legacy-init.out"; cd "$oldpwd"; return 1; }
  mkdir -p .factory
  awk '/^>/{next} /^<.*>$/{print "写好了"; next} 1' "$H/assets/templates/goal.md" > .factory/goal.md
  cat > .factory/versions.md <<'E'
# 版本规划：自检夹具

| 版本 | 发完谁能做成什么 | 含哪几件 | 怎样算完 | 状态 |
|---|---|---|---|---|
| v1 | 能用 | 1 | 走通 | 在做 |
E
  mkdir -p _tmp/factory/receipts
  grep -qF $'2026-01-01T00:00:00Z\t0.10.0\tfactory-legacy-ready\t1\t1\t0' _tmp/factory/landed.tsv 2>/dev/null || \
    printf '2026-01-01T00:00:00Z\t0.10.0\tfactory-legacy-ready\t1\t1\t0\n' >> _tmp/factory/landed.tsv
  printf 'VERIFIED\t2026-01-02T00:00:00Z\tfactory-legacy-ready\tenga\tv2\t1\thash\tsha\n' > _tmp/factory/receipts/v2-legacy-ready
  if [ "$local_factory" = local ]; then
    cat > .factory/rules.md <<'E'
# 完整测试夹具的工厂规矩

- CI：自检替身，不联网。
- 验收：.agents/skills/verify-ft。
- 分支：main。
- 发版：只测 fac ready 的闸门。
E
    bash "$F" factory local --ack '用户说完整测试夹具的 .factory 只放本地' >> "$T/legacy-init.out" 2>&1 || { cat "$T/legacy-init.out"; cd "$oldpwd"; return 1; }
  else
    commit_factory
  fi
  env -u FAC_INTERNAL FAC_COMMANDS=off FAC_ENGINES="$engines" FAC_NONINTERACTIVE=1 bash "$F" start < /dev/null > "$T/legacy-start.out" 2>&1 || { cat "$T/legacy-start.out"; cd "$oldpwd"; return 1; }
  [ "$local_factory" = local ] || commit_factory
  cd "$oldpwd"
}

sc_ticket() {   # 自检夹具的内部入口，只在夹具里成立：给本进程发一张常票（fac 的 internal_ok 只认本进程的子孙带着它）。真环境里只有泵和 fac 自己发票，外面敲 run、accept 转进队列
  mkdir -p "$HOME/.config/factory/internal"; FAC_INTERNAL="sc-$(od -An -N8 -tx1 /dev/urandom | tr -d ' \n')"; printf '自检 %s\n' "$$" > "$HOME/.config/factory/internal/$FAC_INTERNAL"; export FAC_INTERNAL; }
sc_fixture() {   # 公共夹具：每片自己建一遍——临时目录、假家目录、替身、一次性仓库，片和片之间不共享
T="$(cd "$(mktemp -d)" && pwd -P)"; trap 'rm -rf "$T"; rm -f "$SC_LINES"' EXIT
printf '%s\n' "$T" > "${SC_TFILE:-/dev/null}"   # 把临时目录告诉调度器：片被硬杀、自己的收尾没跑到时由调度器删
export HOME="$T/home" XDG_RUNTIME_DIR="$T/run" GIT_CONFIG_GLOBAL="$T/gitconfig"; unset GIT_AUTHOR_NAME GIT_AUTHOR_EMAIL GIT_COMMITTER_NAME GIT_COMMITTER_EMAIL; unset FAC_FORGE FAC_CHECK FAC_ACCEPT FAC_MAX_REVIEWS FAC_EXTRA_REVIEW FAC_NO_ACCEPT FAC_SKIP_SWEEP_GATE FAC_FIX_MAIN FAC_HOST FAC_BASE FAC_ENGINES
export FAC_NO_QUEUE=1   # 替身不占资源，机器忙时也别排队
export FAC_PROBE_TIMEOUT=30 FAC_PROBE_COOLDOWN=90   # 探测超时留到慢机器也站得住；冷却不真等，过期的用例直接拨缓存时间戳
export FAC_SELF_LOCAL="cpu=4 memtot=8 memfree=8 loadfree=4 diskfree=40 inodefree=80"   # 本机容量全程钉死（磁盘、inode 也在内：低于下限就不派）；只有 1b 那条真探测脚本用例读真机
export FAC_RESERVE_CPU=0 FAC_RESERVE_MEM=0   # 旧夹具按精确整核算满载；保留阈值默认行为在 flow.sh f6c 里显式清空测
unset CLAUDECODE FAC_INVOKED XDG_CONFIG_HOME FAC_HOME FAC_LEAD FAC_LOCAL_RUN FAC_WORKER_ROLE FAC_COMMANDS CLAUDE_CONFIG_DIR GEMINI_CONFIG_DIR; EN="$HOME/.config/factory/engines"
mkdir -p "$EN" "$XDG_RUNTIME_DIR" "$T/bin"
git config --global user.name t; git config --global user.email t@example.invalid; git config --global init.defaultBranch main
# 替身：资源组直接执行；工人按 $FAKE_RC 退出并写报告；gh 的主线结论由 $FAKE_MAIN 给
cat > "$T/bin/systemd-run" <<'E'
#!/usr/bin/env bash
while [ "$1" != -- ]; do shift; done; shift; exec "$@"
E
printf '#!/bin/sh\nexit 0\n' > "$T/bin/systemctl"
# 调度会探本机网络、体检会试打包；自检全程不联网，先放一进去就失败的 curl、ssh 和只认本地 dry-run 的 npm。场所盘点段落用 PB/curl、PB/ssh 覆盖前两个
printf '#!/bin/sh\nprintf 000; exit 7\n' > "$T/bin/curl"
# 打开的 issue 由 $FAKE_ISSUES 给（一行一个编号）；$FAKE_GH_DOWN 时 gh 报错，像没登录、连不上
printf '#!/bin/sh\necho "自检不许真 ssh" >&2; exit 99\n' > "$T/bin/ssh"
cat > "$T/bin/npm" <<'E'
#!/usr/bin/env python3
# 自检替身 npm：不联网。只实现 repo-check 用到的 pack --dry-run --json；别的子命令不许跑，免得误当真 npm。
import fnmatch,json,os,sys
if sys.argv[1:] == ["--version"]:
    print("10.0.0-selfcheck"); sys.exit(0)
args=sys.argv[1:]
if len(args) < 3 or args[0] != "pack" or "--dry-run" not in args or "--json" not in args:
    print("自检替身 npm 只认 pack --dry-run --json", file=sys.stderr); sys.exit(99)
try:
    pkg=json.load(open("package.json",encoding="utf-8"))
except (OSError,ValueError):
    sys.exit(1)
def flat(x):
    if isinstance(x,str): yield x
    elif isinstance(x,list):
        for y in x: yield from flat(y)
pats=list(flat(pkg.get("files") or []))
def always(p):
    base=os.path.basename(p).upper()
    return p == "package.json" or base.startswith(("README","LICENCE","LICENSE","COPYING"))
def wanted(p):
    if always(p) or not pats: return True
    return any(fnmatch.fnmatch(p,pat) or p == pat.rstrip("/") or p.startswith(pat.rstrip("/") + "/") for pat in pats)
out=[]
for dp,ds,fs in os.walk("."):
    ds[:]=[d for d in ds if d not in (".git","node_modules","__pycache__","_tmp")]
    for f in fs:
        p=os.path.normpath(os.path.join(dp,f)).replace(os.sep,"/")
        p=p[2:] if p.startswith("./") else p
        if p in (".npmrc",".gitignore") or f == ".DS_Store": continue
        if wanted(p): out.append(p)
print(json.dumps([{"name":pkg.get("name",""),"version":pkg.get("version",""),"files":[{"path":p} for p in sorted(set(out))]}]))
E
cat > "$T/bin/gh" <<'E'
#!/usr/bin/env bash
R='{"allow_merge_commit":true,"allow_rebase_merge":true,"allow_squash_merge":true}'   # 仓库设置的形状照 gh api 的真输出
case "$*" in "run list -b main"*) echo "$FAKE_MAIN abc1234";; "api repos/{owner}/{repo}") echo "${FAKE_REPO:-$R}";; "issue list"*) [ -n "${FAKE_GH_DOWN:-}" ] && exit 1; echo "${FAKE_ISSUES:-}";; *) echo 0;; esac
E
cat > "$EN/engb" <<'E'
#!/usr/bin/env bash
sleep "${FAKE_SLEEP:-0}"; printf '报告 %s\n%s\n' $RANDOM "${FAKE_SAY:-}" > "$3/stdout.txt"; cp "$2" "$3/got.md"
# 验收活照真验收人：verdict 第一行是结论，后面带这一轮的令牌（抄任务书头部的“轮次：”）、体检退出码、没走到的地图行；证据默认写工作树的 _tmp/evidence
[ -n "${FAKE_VERDICT:-}" ] && { tok="$(sed -n 's/^轮次：//p' "$2" | head -1)"; [ -n "${FAKE_NOTOK:-}" ] && [ "${FAKE_NOTOK:-}" != none ] && tok=r0-别的轮
  d="${FAKE_EVD:-$1/_tmp/evidence}${FAKE_SUB:+/$FAKE_SUB}"; mkdir -p "$d"
  { printf '%s\n' "$FAKE_VERDICT"; [ "${FAKE_NOTOK:-}" = none ] || printf '轮次：%s\n' "$tok"; [ "${FAKE_CHECK:-0}" != none ] && printf '体检：%s\n' "${FAKE_CHECK:-0}"; [ -n "${FAKE_SKIP:-}" ] && printf '跳过的地图行：\n- %s\n' "$FAKE_SKIP"; true; } > "$d/${FAKE_VNAME:-verdict}"   # FAKE_VNAME：验收人把结论文件写成别的名字（verdict.txt、result.txt）
  [ -n "${FAKE_NOEV:-}" ] || echo 截图 > "$d/1.txt"; [ -n "${FAKE_REAL:-}" ] && echo "$FAKE_REAL" > "$d/must-real.txt"; }
# 同一轮多出一份结论不一样的 verdict：放在证据子目录里，带同一轮的令牌
[ -n "${FAKE_SUBV:-}" ] && { s="${FAKE_EVD:-$1/_tmp/evidence}/sub"; mkdir -p "$s"; printf '%s\n轮次：%s\n体检：0\n' "$FAKE_SUBV" "$(sed -n 's/^轮次：//p' "$2" | head -1)" > "$s/verdict"; }
 echo "坏在这里" > "$3/stderr.txt"; echo "${FAKE_RC:-0}" > "$3/rc"; exit "${FAKE_RC:-0}"
E
cp "$EN/engb" "$EN/enga"; chmod +x "$T"/bin/* "$EN"/*; export FAC_ENGINES="enga engb"; export PATH="$T/bin:$PATH"
sc_ticket   # 各节从外面敲 run、accept 的量大：夹具发了下面这张常票，照旧真跑
shims0="$(command -v npm);$(command -v curl);$(command -v ssh)"
git init -q --bare "$T/o.git"; git clone -q "$T/o.git" "$T/r" 2>/dev/null; cd "$T/r" || exit 2
echo a > a; echo 0.0.1 > VERSION; echo _tmp/ > .gitignore; mkdir -p .agents/skills/verify-x/features; printf -- '---\nname: verify-x\ndescription: 验收 x\n---\n## 启动\nx\n## 体检\nx\n## 操作\nx\n## 证据\nx\n## 收尾\nx\n## 替身盖不住的\nx\n' > .agents/skills/verify-x/SKILL.md; printf '# 功能地图\n- [下单](order.md)\n' > .agents/skills/verify-x/features/README.md; printf '## 子功能\nx\n## 怎么到这里\nx\n## 怎么操作\nx\n## 容易看错的地方\nx\n' > .agents/skills/verify-x/features/order.md; git add -A; git commit -qm init; git push -q origin HEAD:main; git fetch -q
F="$H/fac"; bash "$F" init >/dev/null; mkdir -p .factory _tmp/factory/j1; printf '# 任务\n资源：cpu=0.1 mem=0.1。\n' > _tmp/factory/j1/brief.md; date +%s > _tmp/factory/last-sweep; : > _tmp/factory/.legacy-start
commit_factory() { [ -d .factory ] || return 0; git add -A -- .factory && { git diff --cached --quiet || { git commit -qm 项目配置 >/dev/null && git fetch -q origin && git rebase -q origin/main && git push -q origin HEAD:main; }; } && git fetch -q origin; }
mk() { bash "$F" wt "$1" >/dev/null 2>&1; echo "$2" > "_tmp/wt-$1/$1"; git -C "_tmp/wt-$1" add -A; git -C "_tmp/wt-$1" commit -qm "$1"; }
mk x one; X="$T/r/_tmp/wt-x"; echo 正文 > "$T/body"
}

sc_sched_proj() {   # 调度后两节单跑用的轻量初始化：建调度项目、假工人和登记，不跑 schedproj.sh 里的租约用例（那两条只在 sched.sh 报一次）
  CF="$HOME/.config/factory"; mkdir -p "$CF/ext"
  XF="$CF/ext/places"; mkdir -p "$XF/fakesess"
  printf 'order.build=6\norder.worker=0\norder.light=4\npolicy=code-to-fake-cloud\nrepo=code-to-fake-cloud\ngroup=fakeg\nshare=one\naccount_cap=no\n' > "$XF/fakesess/meta"
  cat > "$XF/fakesess/driver" <<'ECSC'
#!/usr/bin/env bash
# 假 driver，照七个动作的契约：probe 吐一行探测事实（这家装了 devin）；其余动作记下名字，第二次 poll 报做完，pull 写一份报告
echo "$1 conn=${FAC_PLACE_CONN:-} connect=${FAC_PLACE_CONNECT:-未带}" >> "${FAKE_DRV_LOG:-/dev/null}"
case "${1:-}" in
  probe) echo "FACPROBE1 type=fakesess os=linux arch=x86_64 cpu=4 memtot=16 memfree=16 loadfree=4 steal=0 yieldfree=ok net=ok cli.devin=yes" ;;
  poll) n=$(cat "${FAC_OUT:?}/fake-n" 2>/dev/null || echo 0); n=$((n+1)); echo "$n" > "$FAC_OUT/fake-n"; [ "$n" -ge 2 ] && echo "done rc=0" || echo running ;;
  pull) printf 'fakesess 报告\n' > "${FAC_OUT:?}/stdout.txt" ;;
esac; exit 0
ECSC
  chmod +x "$XF/fakesess/driver"
  SP="$T/schedproj"; git init -q --bare "$T/sp.git"; git clone -q "$T/sp.git" "$SP" 2>/dev/null; cd "$SP" || exit 2
  echo a > a; echo _tmp/ > .gitignore; mkdir -p .agents/skills/verify-x/features
  printf -- '---\nname: verify-x\ndescription: 验收 x\n---\n## 启动\nx\n## 体检\nx\n## 操作\nx\n## 证据\nx\n## 收尾\nx\n## 替身盖不住的\nx\n' > .agents/skills/verify-x/SKILL.md
  printf '# 功能地图\n- [下单](order.md)\n' > .agents/skills/verify-x/features/README.md
  printf '## 子功能\nx\n## 怎么到这里\nx\n## 怎么操作\nx\n## 容易看错的地方\nx\n' > .agents/skills/verify-x/features/order.md
  git add -A; git commit -qm init; git push -q origin HEAD:main; git fetch -q
  cp "$EN/engb" "$EN/zcode"; chmod +x "$EN/zcode"
  mkdir -p .factory _tmp/factory/sq1; printf '# 任务\n资源：cpu=0.5 mem=1。\n' > _tmp/factory/sq1/brief.md; : > _tmp/factory/.legacy-start
  legacy_start_ready --engines "${FAC_ENGINES:-enga engb}"
  printf 'fh host fh\n' > "$CF/places"; printf 'zcode * 自动\n' > "$CF/migrate"; rm -f "$CF/ext/remote.sh"; rm -rf "$CF/probe" "$CF/leases"
}
busy_local() { python3 - "$H" "$$" <<'PYB'
import sys,time
sys.path.insert(0,sys.argv[1]+"/scripts")
import placing
pid=int(sys.argv[2])
row={"kind":"worker","cpu":99,"mem":1,"pid":pid,"proc_start":placing.process_start(pid),"ts":time.time(),"remote_pid":"","job":"busy","engine":"zcode","role":"作者","project":"schedproj","place":"本机","place_type":"local","conn":"","group":""}
with placing.lease_lock(): placing.write_lease(row)
PYB
}
free_local() { python3 - "$H" <<'PYF'
import sys
sys.path.insert(0,sys.argv[1]+"/scripts")
import placing
r=placing.find_lease("本机","schedproj","busy","zcode")
if r: placing.release_lease(r["file"],r.get("pid"))
PYF
}

sc_shards() {   # 分片表：编号、这一片按顺序 source 的节、估计秒数。带 + 的只搭状态、不报结果（ok 换成空的），不带的照常报；每一节只在一片里报结果
               # 输出按编号的顺序打，和起的先后无关；估计长的先起。只跑一节：fac selfcheck --only <节名或编号>
  printf '%s\n' \
    "1	text.sh	15" \
    "2	gates.sh	153" \
    "3	+goal.sh plan.sh	17" \
    "4	gates2a.sh	117" \
    "5	gates2b.sh	320" \
    "6	gates2c.sh	420" \
    "7	batch.sh	90" \
    "8	+batch.sh +goal.sh +cipre.sh ci.sh	178" \
    "9	repo.sh	69" \
    "10	install.sh	13" \
    "11	places.sh	66" \
    "12	+places.sh sched.sh	332" \
    "13	+places.sh +schedproj.sh +rb.sh pump.sh	265" \
    "14	pstep.sh	253" \
    "15	dloop.sh	67" \
    "16	queue.sh	83" \
    "17	pick.sh	76" \
    "18	engine.sh	14" \
    "19	board.sh	40" \
    "20	start.sh	366" \
    "21	uipair.sh	3" \
    "22	uimeasure.sh	38" \
    "23	flow.sh	185" \
    "24	engines.sh	8" \
    "25	uishots.sh	2" \
    "26	uiimg.sh	7" \
    "27	+places.sh forms.sh	147" \
    "28	check.sh	92" \
    "29	cli_health.sh	86" \
    "30	wakehook.sh	87" \
    "31	gates_hard.sh	36" \
    "32	projloop.sh	130" \
    "33	autocheck.sh	22" \
    "34	+places.sh eff_cache.sh	85" \
    "35	metrics.sh	2" \
    "36	+places.sh sched_b.sh	351" \
    "37	+places.sh sched_c.sh	330" \
    "38	proto.sh	25" \
    "39	codegraph.sh	55" \
    "40	+places.sh +schedproj.sh +rb.sh pump_b.sh	290" \
    "41	pstep_b.sh	225" \
    "42	adopt_patch.sh	10" \
    "43	ux_gate.sh	6"
}

sc_slow_shard() {   # 慢自检节（分片表估时 >=240 秒）：优先 pstep；它降到 <240 就取表里首个 >=240 的节。输出“节名 估时”，给提醒用例按真实表核对
  sc_shards | awk -F'\t' '
    { n=split($2, a, " "); rep=""
      for (i=1; i<=n; i++) if (a[i] !~ /^\+/) { rep=a[i]; break }
      sub(/\.sh$/, "", rep); est=$3+0
      if (rep=="pstep") { pname=rep; pest=est }
      if (slow=="" && est>=240) { slow=rep; slowest=est }
    }
    END {
      if (pest>=240) print pname, pest
      else if (slow!="") print slow, slowest
      else print pname, pest
    }'
}

sc_wrap() {   # 每片的结尾：计数守卫、这一片的合计，再给调度器写状态文件（没写上就是中途崩了，调度器算没过）
# 计数守卫：ok 每调一次打一行“过/没过”，也往 SC_LINES 记一笔，两个数要相等。不等就是计数被冲掉了——ok 在子 shell（$( )、管道、( ) 里）里调，
# 或者哪条用例拿 n 当了临时变量——那以后没过的也不让整份变红（真出过：打了 362 行，结尾只报 113 项）。不等当没过
scl="$(wc -l < "$SC_LINES" | tr -d ' ')"; [ "$scl" = "$n" ]; r=$?
[ $r = 0 ] || { echo "  没过 自检计数：ok 打了 ${scl} 行“过/没过”，n 只记了 ${n}（有 ok 在子 shell 里调，或哪条用例拿 n 当了临时变量）"; bad=1; SC_FAILS=$((SC_FAILS+1)); }
echo "== 片「${SC_SHARD}」共 $n 项，$([ "$SC_FAILS" = 0 ] && [ "$bad" = 0 ] && echo 全过 || echo "有没过的（ok 记了 $SC_FAILS 项，bad=${bad}）")"
sc_r=0; [ "$SC_FAILS" = 0 ] && [ "$bad" = 0 ] || sc_r=1
printf '%s\t%s\t%s\n' "$n" "$SC_FAILS" "$bad" > "$SC_STATUS"
exit "$sc_r"
}

# 自检共用的 PNG 夹具：uipng <路径> <宽> <高> [two|white|solid|palette|16bit|adam7] [filter=1..4]
# 纯标准库 struct+zlib，默认 two：1-bit 灰度非空白（黑底+左上小块白像素）；white 为 8-bit RGB 纯白
uipng() {
python3 - "$@" <<'PYPNG'
import struct, sys, zlib
path, w, h = sys.argv[1], int(sys.argv[2]), int(sys.argv[3])
rest = sys.argv[4:]
mode = "two"
opts = {}
for a in rest:
    if "=" in a:
        k, v = a.split("=", 1)
        opts[k] = v
    else:
        mode = a
filt = int(opts.get("filter", "0"))

def chunk(tag, data):
    return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data) & 0xffffffff)

def paeth(a, b, c):
    p = a + b - c
    pa, pb, pc = abs(p - a), abs(p - b), abs(p - c)
    return a if pa <= pb and pa <= pc else (b if pb <= pc else c)

def apply_filter(row, prev, bpp, f):
    if f == 0:
        return b"\x00" + row
    out = bytearray(len(row))
    for i in range(len(row)):
        a = row[i - bpp] if i >= bpp else 0
        b = prev[i] if prev is not None else 0
        c = prev[i - bpp] if prev is not None and i >= bpp else 0
        if f == 1:
            pr = a
        elif f == 2:
            pr = b
        elif f == 3:
            pr = (a + b) >> 1
        else:
            pr = paeth(a, b, c)
        out[i] = (row[i] - pr) & 255
    return bytes([f]) + bytes(out)

ADAM7 = ((0, 0, 8, 8), (4, 0, 8, 8), (0, 4, 4, 8), (2, 0, 4, 4), (0, 2, 2, 4), (1, 0, 2, 2), (0, 1, 1, 2))
plte = None
interlace = 0
if mode == "white":
    bit_depth, color_type, bpp = 8, 2, 3
    row = b"\xff\xff\xff" * w
    rows = [row] * h
elif mode == "palette":
    bit_depth, color_type, bpp = 8, 3, 1
    plte = b"\xff\x00\x00\x00\x00\x00"
    bw = max(1, min(4, w))
    rows = [bytes([0]) * bw + bytes([1]) * (w - bw)] * h
elif mode == "16bit":
    bit_depth, color_type, bpp = 16, 0, 2
    bw = max(1, min(4, w))
    rows = [(b"\xff\xff" * bw + b"\x00\x00" * (w - bw))] * h
elif mode == "adam7":
    bit_depth, color_type, bpp, interlace = 8, 0, 1, 1
    rows = None
elif mode == "solid":
    bit_depth, color_type, bpp = 1, 0, 1
    rb = (w + 7) // 8
    rows = [b"\xff" * rb] * h
else:
    bit_depth, color_type, bpp = 1, 0, 1
    rb = (w + 7) // 8
    bw, bh = max(1, min(4, rb)), max(1, min(8, h))
    row1 = b"\xff" * bw + b"\x00" * (rb - bw)
    row0 = b"\x00" * rb
    rows = [row1 if y < bh else row0 for y in range(h)]

raw = bytearray()
if interlace == 1:
    for x0, y0, dx, dy in ADAM7:
        pw = 0 if w <= x0 else (w - x0 + dx - 1) // dx
        ph = 0 if h <= y0 else (h - y0 + dy - 1) // dy
        if not pw or not ph:
            continue
        prev = None
        for j in range(ph):
            row = bytearray(pw)
            if j == 0 and x0 == 0 and y0 == 0:
                row[0] = 255
            r = bytes(row)
            raw.extend(apply_filter(r, prev, bpp, filt))
            prev = r
else:
    prev = None
    for r in rows:
        raw.extend(apply_filter(r, prev, bpp, filt))
        prev = r

ihdr = struct.pack(">IIBBBBB", w, h, bit_depth, color_type, 0, 0, interlace)
out = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", ihdr)
if plte is not None:
    out += chunk(b"PLTE", plte)
out += chunk(b"IDAT", zlib.compress(bytes(raw))) + chunk(b"IEND", b"")
open(path, "wb").write(out)
PYPNG
}
export -f uipng
