# 远程活收尾、卡住和没派出去

## 子功能

| 形态 × 入口 | 状态 |
|---|---|
| 假 ssh/假 rsync × `remote.sh` | `scripts/selfcheck.sh` 覆盖 |
| #106 远程工具包同步 × `scripts/drivers/remote.sh`（`ui_shots_sync`，push/prepare 两处）：按 `scripts/ui/` 内容指纹幂等同步到 `$FAC_TOOLS_DIR/ui-shots`（默认 `~/fac/tools/ui-shots`），指纹落 `.ui-shots.sha`；`start` 经 `run.env` 导出 `FAC_TOOLS_DIR` 与 `FAC_UI_SHOTS_DIR` | `scripts/selfcheck/check.sh` 覆盖；真远程要复验 |
| #106 远程共享依赖缓存 × `scripts/drivers/remote.sh`（`remote_deps_plan`/`deps_script_body`/`remote_deps_apply`）：按 lockfile sha256 共享只读 `$FAC_TOOLS_DIR/deps/<repo-key>/node\|py-<hash>`，`FAC_REMOTE_DEPS=auto\|off\|清单`（环境变量优先、也读 `.factory/config`）；prepare 把清单暂存到远端结果目录 `deps-manifest` 并逐级核 sha256 与软链接边界，构建后写 `.ready` 再 `chmod -R a-w` 防写，命中则把 `node_modules`/`.venv` 软链接进工作树并写 `.git/info/exclude` | `scripts/selfcheck/check.sh` 覆盖；真远程要复验 |
| #225 远程递归子目录依赖与 Node 主版本 × `scripts/remote_deps.py`/`scripts/drivers/remote.sh`：递归扫描根/workspace/子目录 lockfile 并按槽位共享缓存（跳过 `node_modules` 与深层目录），按 `FAC_NODE_MIN` → `.nvmrc`/`.node-version` → `package.json#engines.node` 解析最低 Node 主版本，prepare/start 在 PATH、`~/.nvm`、`~/.fnm`、`~/.volta`、`~/fac/tools`、Homebrew 中选满足要求的最高版本写入 `node-bin`/`FAC_EXTRA_PATH`，无匹配版本提前退非 0 | `scripts/selfcheck/check.sh` 覆盖；真远程要复验 |
| 远程依赖扫描跳过虚拟环境 × `scripts/remote_deps.py` `SKIP_DIRS`：在 `node_modules`/`.git`/`_tmp`/`_ref`/`dist`/`build`/`vendor`/`__pycache__` 之外再跳过 `.venv`/`venv`/`.tox`/`.mypy_cache`，虚拟环境里的 `requirements.txt` 不再被当成项目依赖清单 | `scripts/selfcheck/check.sh` 覆盖 |
| #254/`#258` 远程脚本经 stdin 传输 × `scripts/drivers/remote.sh` `rsh_t`：脚本 base64 走 ssh 标准输入（`SSHSTDIN`，不带 `-n`），远端只收固定一句 `sh -c '… base64 -d | bash'`（`base64 -d` 不认就 `base64 -D`），不再把 base64 拼进命令行参数，避开 Linux 单参数 128 KB `MAX_ARG_STRLEN` 的 `Argument list too long`；外层 `sh -c '…'` 让 `csh`/`tcsh`/`fish` 登录壳也不碰 `$(...)` 与 `if`；本机 mux 坏套接字重试 1 次时重新完整喂入 stdin；`sshrun`/`alive`/`mux_clean_sock` 照旧走 `SSHOPTS` | `scripts/selfcheck/places.sh`（`4v2`）与 `check.sh` 覆盖；真远程要复验 |
| 远程 PATH 与 `FAC_TOOLS_DIR` 守卫 × `remote_deps_apply prepare` 的 `deps_script_body` 与 `remote_node_select`：按 `fac_path cli` 同口径给 PATH 补 `$HOME/.local/bin` 与 `$FAC_TOOLS_DIR/*/bin`（环境变量 → 远端 `~/.config/factory/config` → 缺省 `~/fac/tools`），非交互 SSH 的受限 PATH 不再误报「远程没有 npm / Node」退 `exit 4`；读到的原始值先折叠重复斜杠、去尾斜杠，再拦根目录、家目录、相对路径与含 `..`/`.` 段的值（不直接调不守卫的 `fac_path cli`）；兜底拼接用 `${PATH:+:$PATH}` 防 `PATH` 为空时拖一个尾冒号 | `scripts/selfcheck/places.sh`（`4v2`）与 `check.sh` 覆盖；真远程要复验 |
| 本机白名单全局 Skill × `scripts/skill_sync.py`（`scripts/fac` 远程 push 前调用）：只读本机 `~/.config/factory/config` 或环境变量 `FAC_REMOTE_SKILLS`（默认空不启用），脱敏同步到工作树 `_ref/skills/` 只读目录（0444/0555，临时副本在 `_tmp` 扫过才原子移入）；硬拒 `lark-*`/`wecomcli-*`/隐藏文件/`.env*`/超 256KB/二进制/逃逸软链，`scripts/sanitize.py` 封闭复扫（不读项目 allow、剥 `# fac-sanitize-ok`）命中即删并退 2；经 `git rev-parse --git-path info/exclude` 写 `_ref/` 保持零脏树 | `scripts/selfcheck/sched_b.sh` 覆盖；真远程要复验 |
| #106 远程沙箱与降级 × `scripts/engines/engine-lib.sh`：按 `run.env` 的 `FAC_TOOLS_DIR` 用 `bwrap --ro-bind` 把工具目录和依赖缓存只读挂进沙箱；远程缺 `npm`/`python3`、安装失败、等锁超时或 `FAC_REMOTE_DEPS_INSTALL=off` 时降级跳过，不改工作树、不发布半截 `.ready` 缓存 | `scripts/selfcheck/check.sh` 覆盖；真远程要复验 |
| #139 远程 worktree 排除与共享依赖软链 × `scripts/drivers/remote.sh`（`add_exclude`/`rstate`/WIP 收尾）：排除路径走 `git rev-parse --git-path info/exclude`（支持 git worktree，父目录不存在时建）；WIP 收尾把未跟踪的顶层 `node_modules`/`.venv` 软链写进 exclude 且不收进提交，远端 `rstate` 过滤这两类未跟踪软链（真实普通文件、已跟踪软链改动照旧算脏） | `scripts/selfcheck/check.sh` 覆盖；真远程要复验 |
| `FAC_BASE` 非 `main` 基线 × `scripts/drivers/remote.sh`（push）：`FAC_BASE=beta` 等非 `main` 基线按实际基线名保留远端 `refs/heads/$BASE`（工人看 `origin/$BASE`）并单独同步真实 `origin/main`，不再用 `$BASE` 覆盖 `origin/main`；`BASE=main` 行为不变，扫作者分支时也跳过 `$BASE` | `scripts/selfcheck/check.sh` 覆盖；真远程要复验 |
| 真远程打工机 | 替身盖不住，要主幕僚复验 |

## 怎么到这里

项目里登记 `host` 或只带 `connect` 的场所后，`fac run` 选到远程，驱动走 `scripts/drivers/remote.sh` 的 push/prepare/start/poll/pull/destroy。

## 怎么操作

沙箱无 SSH 可直接执行的本地核对块（不必连真远程；在仓库根目录把整块原样拷给 `bash -euo pipefail`，三项都过才退 0）：

```bash
# 在仓库根目录跑，整块原样拷给 bash -euo pipefail：三项都过才退 0
test -f scripts/drivers/remote.sh || { echo "要先 cd 到仓库根目录" >&2; exit 1; }
die() { echo "核对失败：$*" >&2; exit 1; }
tmp="$(mktemp -d)" || exit 1
trap 'rm -rf -- "$tmp"' EXIT
# 1. 语法
bash -n scripts/drivers/remote.sh
# 2. 超时 0：带齐动作和必填变量，驱动走到 tmo_var 才拦，退 2 并写明是哪个变量、范围多少
rc=0
err="$(FAC_PLACE_CONN=fakeh FAC_JOB=probe FAC_ENGINE=fake FAC_WORKTREE=. FAC_BRIEF=/dev/null FAC_OUT="$tmp/out" FAC_SSH_TIMEOUT=0 bash scripts/drivers/remote.sh poll 2>&1 >/dev/null)" || rc=$?
[ "$rc" -eq 2 ] || die "FAC_SSH_TIMEOUT=0 应退 2，实际退 ${rc}：${err}"
printf '%s\n' "$err" | grep -qF '超时变量不合法：FAC_SSH_TIMEOUT=0' || die "标准错误没写“超时变量不合法：FAC_SSH_TIMEOUT=0”，实际：${err}"
# 3. add_exclude：临时自建一个隔离的小仓库和它的关联工作树（不碰本仓库的工作树），调用以前排除文件里没有 node_modules
repo="$tmp/repo"; wt="$tmp/wt"
git -c init.defaultBranch=main init -q "$repo"
git -C "$repo" -c user.name=probe -c user.email=probe@example.invalid -c commit.gpgsign=false commit -q --allow-empty -m init
git -C "$repo" worktree add -q "$wt" HEAD
ex="$(git -C "$wt" rev-parse --git-path info/exclude)"
[ -f "$wt/.git" ] || die "关联工作树的 .git 该是普通文件：${wt}"
fn="$(sed -n '/^add_exclude()/,/^}/p' scripts/drivers/remote.sh)"
case "$fn" in 'add_exclude() {'*) ;; *) die "没从 scripts/drivers/remote.sh 取到 add_exclude 的函数定义";; esac
eval "$fn"
type add_exclude >/dev/null 2>&1 || die "add_exclude 没定义上"
rw="$wt"
if grep -qxF 'node_modules' "$ex" 2>/dev/null; then die "还没调 add_exclude，排除文件里就有 node_modules：${ex}"; fi
add_exclude node_modules
grep -qxF 'node_modules' "$ex" || die "调过 add_exclude，排除文件里没有 node_modules：${ex}"
# 排除文件落在仓库的真实 gitdir 里，不是关联工作树根目录那个 .git 文件
exdir="$(cd "$(dirname "$ex")" && pwd -P)" || die "排除文件所在目录进不去：${ex}"
gd="$(cd "$repo/.git" && pwd -P)"
case "$exdir/" in "$gd/"*) ;; *) die "排除文件不在真实 gitdir ${gd} 里：${exdir}";; esac
printf '超时 0：退 %s，%s\n' "$rc" "$err"
printf 'add_exclude：node_modules 已写进 %s（关联工作树 %s 的 .git 是文件）\n' "$ex" "$wt"
echo "remote-lifecycle 沙箱核对块：3 项都过"
```

真 SSH 连接与真远程机写进 `must-real.txt`（标 `发版前：`），本页不得整页跳过。

验收替身不连 ssh；要看的行为在自检里核对：

- #106 远程工具包与依赖缓存：`push`/`prepare` 按 `scripts/ui/` 内容指纹幂等同步到 `$FAC_TOOLS_DIR/ui-shots`（指纹落 `.ui-shots.sha`），`start` 在 `run.env` 导出 `FAC_TOOLS_DIR` 与 `FAC_UI_SHOTS_DIR`；按 lockfile sha256 共享只读缓存 `$FAC_TOOLS_DIR/deps/<repo-key>/node|py-<hash>`，开关 `FAC_REMOTE_DEPS=auto|off|清单`（环境变量优先，也读 `.factory/config`），`prepare` 把清单暂存到远端结果目录 `deps-manifest` 并逐级核 sha256/软链接边界，构建后写 `.ready` 再 `chmod -R a-w` 防写；命中时把 `node_modules`/`.venv` 软链接进工作树并写 `.git/info/exclude`，远程缺 `npm`/`python3`、安装失败、等锁超时或 `FAC_REMOTE_DEPS_INSTALL=off` 时降级跳过、不改工作树、不发布半截缓存；`scripts/engines/engine-lib.sh` 用 `bwrap --ro-bind` 只读挂入 `$FAC_TOOLS_DIR`。
- #139 与基线引用：远程依赖缓存写 exclude（`prepare` 的 `add_exclude` 与 WIP 收尾）走 `git rev-parse --git-path info/exclude`，git worktree 的 `.git` 是普通文件时也写到真实 gitdir；WIP 收尾不提交未跟踪的顶层 `node_modules`/`.venv` 软链并补写 exclude，远端 `rstate` 过滤这些未跟踪软链，但普通文件/目录和已跟踪软链的改动照旧算脏。`FAC_BASE=beta`（非 `main` 基线）时 `remote.sh push` 按实际基线名推 `refs/heads/$BASE`（远端 `origin/$BASE`），主仓另有真实 `origin/main` 且不同时单独同步，不再拿 `beta` 覆盖 `origin/main`；`BASE=main` 行为不变。
- #254/`#258`：`rsh_t <秒> <脚本>` 把脚本 base64 经 stdin 传给远端固定的 `sh -c 'if [ "$(printf YQ== | base64 -d 2>/dev/null)" = a ]; then base64 -d; else base64 -D; fi | bash'`，单条远程命令的长度不再受 Linux 128 KB 单参数上限约束，`csh`/`tcsh`/`fish` 登录壳也能跑；`prepare` 与 Node 选型给 PATH 补 `$HOME/.local/bin` 和 `$FAC_TOOLS_DIR/*/bin`，`FAC_TOOLS_DIR` 折叠重复斜杠后是根目录、家目录、相对路径或带 `..` 段的一律不补；`scripts/remote_deps.py` 扫依赖时跳过 `.venv`/`venv`/`.tox`/`.mypy_cache`。

- 到点或被停：先按 `FAC_RUN_TOKEN` 清本轮进程树，未提交改动收成 WIP，`handover.md` 指回去。
- “远程这份能不能丢”只由 `remote.sh` 的 `settle` 一处回答，正常收尾、超时收尾、恢复命令、重派前拉回都走它。三样全核过才删远程工作目录、释放占用、报成功：远程工作目录的 HEAD 按提交号已在本机仓库；没有未提交的改动（有就先收成 WIP 再核）；本轮推回的退出码是 0。任一不过：退出非 0、保远程目录、占用标保留、打印一条 `remote.sh pull` 恢复命令。
- 恢复命令一律带 `FAC_RECOVER=1 FAC_SAVE_WIP=1`，照抄执行后提交和没进提交的改动都要回本机，核对过了目录才删、占用才释放。
- runner 留下 `push.rc`（推回失败）时不算成功：`fac run` 非零退出、远程目录还在、占用标保留；恢复命令那一轮重推，推成才过。
- 重派同名活时远程还有没拉回的提交，push 前先拉回本机（能快进就并进本机分支）再派；快进不了先比内容（合并提交、取不到指纹的改动、二进制/改权限/改名都要对得上，远程每个提交对本机一份没用过的），对得上当已拉回并把远程提交另存 `refs/fac/<活名>-<短提交号>`，放不下或内容真不同就拦；被拦的这轮内容真不同时释放本轮占用，不冷却、不换处，照实非零退出。
- 内容真不同时驱动把丢弃记录写成数据 `out-<工人>/discard.env`（键值白名单，不执行）；丢掉远程走 `fac health --drop <活名> <工人>`，删前重核本机引用、远程分支头、远程工人没在跑、远程工作目录干净且头是要丢的提交或它的祖先，任一条不成立或看不清都拒绝、远程不动。
- 驱动里每条 ssh、rsync、走 ssh 的 git 都有上限（`FAC_SSH_TIMEOUT`、`FAC_XFER_TIMEOUT`、`FAC_ALIVE_TIMEOUT`、`FAC_CONNECT_TIMEOUT`，秒；自动拉回整段限 `FAC_PULL_TIMEOUT`）；只许 1 到 86400 的整数，0、负数、非整数报错退出并写明变量和范围，不当不限时、不传给 `timeout`。拉回超时按拉回失败处理：非零退出、远程目录和占用都保留。带着保留占用的同名活重派：不排队，先自动再拉一次（就是那条恢复命令，带 WIP）；拉回来就接着派，拉不回才退出 73 并给出恢复命令。
- `fac health` 列出保留着的占用：哪件活、哪处、多久了、恢复命令；只列，不改退出码。
- 干完自动清理：工人的临时文件关在 `~/fac/out/<活>/tmp`（runner 把它导出成 `TMPDIR`，路径太长换 `/tmp/fac-<uid>/<活>` 并登记）；正常结束、失败、到点被掐断三种都不留。拉回、`settle` 核过以后 `~/fac/out/<活>`（连临时目录）和 `~/fac/work/<活>` 一起删；核对没过的结果目录留着（恢复命令还要用），恢复成功后才删。
- 派工前顺手扫（`remote.sh push`，扫失败不影响派工）：`~/fac/out`、`~/fac/work` 里超过 `FAC_KEEP_DAYS` 天没动、没人在用、主控机没有占用登记、工作目录干净且都推上了的才删；有一样说不准就留下并说一句（进 `out-<工人>/remote-sweep.txt`，`fac run` 也打出来）。材料分支 `fac/mat-<提交号>` 过期就删；作者分支没有对应目录、过期、提交在主控机仓库里都有才删。
- 复用主连接（ssh 配置里有 `ControlPath`）每个动作开头先用一条带超时的真命令验活，不活就 `-O exit` 重建；替身造“主连接失效、每条 ssh 都卡住”核对。
- poll 带回 `hb` 行时三项进展不变到 `FAC_STALL_MIN` 报“卡住”；`done rc=75` 且带“没派出去：”时没钉场所就冷却并换处重派一次。

## 容易看错的地方

- 远程 `fac/out/<活>` 还在不等于活还在跑：它留着说明上一次收尾没核对过（拉回失败、等恢复），恢复成功才会删。
- 远程打工机的 CodeGraph 探测与共享建库（`scripts/places.py` 探测远端 `codegraph` 版本，`FAC_REMOTE_CODEGRAPH=auto|off`，远端 `~/fac/codegraph/<repo_key>` 共享缓存、工作树隔离快照、缺 CLI/超时无感降级）见 [codegraph.md](codegraph.md)。
- `FAC_REMOTE_SKILLS` 默认空不启用，不写任何文件也不调 git/sanitize；命中硬过滤或封闭复扫即删除目标技能目录并退 2 拦截，不要把 `_ref/skills` 当成可写工作树内容。
- 插件自带 driver 不经过 `remote.sh`；它是否清进程、做 WIP 要看插件自己的 `capabilities` 和契约实现。
- 假 ssh 把“远程”映到本机目录，能证明收尾顺序和账本，不证明真 ssh 主连接、真远程机器和云端插件。
