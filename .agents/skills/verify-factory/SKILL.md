---
name: verify-factory
description: 验收 agent-factory 的命令行工具 fac。改这个仓库的 scripts/fac、派工、验收、合并、安装或工人启动接法时用；用本地假工人和本地 git 远端，不连真服务。
---

# 验收 factory

factory 最主要给用户的入口是**命令行**：主管在项目里直接运行 `scripts/fac`。它不是常驻服务，没有端口；验收时用临时 HOME、两个 shell 假工人和一个本地裸仓库当 origin。两份独立检出可以同时验；同一份检出不能同时验两份，因为夹具固定在 `_tmp/verify-factory/work`。

## 启动

在**这个仓库的干净工作树根目录**执行。依赖只有 bash、git、python3；不用构建，不用登录，不开端口。

```bash
export FACTORY_ROOT="$PWD"
bash "$FACTORY_ROOT/.agents/skills/verify-factory/ctl" setup "$FACTORY_ROOT"
. "$FACTORY_ROOT/_tmp/verify-factory/env"
[ -n "${FACTORY_ROOT:-}" ] && [ -n "${VF:-}" ] && [ -n "${VF_HOME:-}" ] && [ -n "${VF_PROJECT:-}" ] && [ -n "${VF_EV:-}" ] || { echo '先 source <夹具>/env'; exit 1; }
cd "$VF_PROJECT"
HOME="$VF_HOME" FAC_HOME="$VF_HOME/.config/factory" XDG_CONFIG_HOME="$VF_HOME/.config" XDG_RUNTIME_DIR="$VF/work/run" FAC_COMMANDS=off FAC_ENGINES='fakealpha fakebeta' \
  bash "$FACTORY_ROOT/scripts/fac" init > "$VF_EV/init.txt" 2>&1
a=$?; echo "$a" > "$VF_EV/init.rc"; cat "$VF_EV/init.txt"; test "$a" = 0
grep -q 'fakealpha' "$VF_EV/init.txt" && grep -q 'fakebeta' "$VF_EV/init.txt"
! grep -q '没有启动脚本' "$VF_EV/init.txt" || { echo "假工人没被找到"; exit 1; }
```

`FAC_HOME` 和 `XDG_CONFIG_HOME` 必须同时显式写：`fac` 读配置先看 `FAC_HOME`、再看 `XDG_CONFIG_HOME`、最后 `$HOME/.config`——验收人环境带着其中任何一个（有的工人沙箱就带 `XDG_CONFIG_HOME`），不传就被抢去别处找工人、找不到假工人。后面每次调 `fac` 都要带同一串环境。

“能用”的标准：`init` 退出 0，`init.txt` 里 fakealpha 和 fakebeta 两家都列出路径（不是“没有启动脚本”），且有 `工作目录：`。关闭见“收尾”；它没有后台服务。

## 体检

只读，但**先按上面「启动」跑 `ctl setup` 并 `source` 夹具的 `env`**，再跑这一条；没搭夹具直接跑会退 1 报“夹具不在”：

```bash
[ -n "${FACTORY_ROOT:-}" ] || { echo '先 source <夹具>/env'; exit 1; }
bash "$FACTORY_ROOT/.agents/skills/verify-factory/ctl" check "$FACTORY_ROOT"
```

通过时输出一行 `VERIFY_FACTORY_CHECK_OK path=<这个工作树>/scripts/fac`。它核对：`scripts/fac` 语法和入口帮助可用、路径就是被验工作树里的跟踪文件、两个工人都是带 `VERIFY_FACTORY_FAKE` 标记的 shell 替身、夹具 origin 不是 http/GitHub 真远端。

## 操作

先完成“启动”并 `source` 了 `_tmp/verify-factory/env`。主流程走命令行真实入口 `scripts/fac`；抓手用固定字符串 `VERIFY_FACTORY_WORKER_OK`、活名 `smoke`、引擎名 `fakealpha`，不用序号。

```bash
[ -n "${FACTORY_ROOT:-}" ] && [ -n "${VF:-}" ] && [ -n "${VF_HOME:-}" ] && [ -n "${VF_PROJECT:-}" ] && [ -n "${VF_EV:-}" ] || { echo '先 source <夹具>/env'; exit 1; }
cd "$VF_PROJECT"
bad=0
mkdir -p "$VF_PROJECT/_tmp/factory/smoke"
cat > "$VF_PROJECT/_tmp/factory/smoke/brief.md" <<EOF
角色：审查
引擎：fakealpha 示例点名
工作树：$VF_PROJECT
时限：5 分钟

# 冒烟审查
资源：cpu=0.1 mem=0.1。
验证标记：VERIFY_FACTORY_BRIEF
EOF
# 派活只走队列：fac add 核一遍头部放进队列（退出 0），fac pump 自己从队列派、做完叫醒（最多等 1 分钟）。从外面敲 fac run、fac accept 只会转进队列、退出 64，不起工人
HOME="$VF_HOME" FAC_HOME="$VF_HOME/.config/factory" XDG_CONFIG_HOME="$VF_HOME/.config" XDG_RUNTIME_DIR="$VF/work/run" FAC_COMMANDS=off FAC_ENGINES='fakealpha fakebeta' \
  bash "$FACTORY_ROOT/scripts/fac" add smoke > "$VF_EV/add.txt" 2>&1
a=$?; echo "$a" > "$VF_EV/add.rc"; cat "$VF_EV/add.txt"
[ "$a" = 0 ] || bad=$((bad+1))
grep -q '已放进队列：smoke' "$VF_EV/add.txt" || bad=$((bad+1))
HOME="$VF_HOME" FAC_HOME="$VF_HOME/.config/factory" XDG_CONFIG_HOME="$VF_HOME/.config" XDG_RUNTIME_DIR="$VF/work/run" FAC_COMMANDS=off FAC_ENGINES='fakealpha fakebeta' \
  bash "$FACTORY_ROOT/scripts/fac" pump 1 > "$VF_EV/pump.txt" 2>&1
cat "$VF_EV/pump.txt"; cp "$VF_PROJECT/.factory/pump/smoke.log" "$VF_EV/run.txt" 2>/dev/null   # 工人那一次的终端记录在泵的日志里
[ -s "$VF_EV/run.txt" ] || bad=$((bad+1))
grep -q '== fakealpha smoke 退出 0' "$VF_EV/run.txt" || bad=$((bad+1))
grep -q '^放置：本机' "$VF_EV/run.txt" || bad=$((bad+1))   # 选定场所后的一行说明：放哪、规则、授权、改法
grep -q 'VERIFY_FACTORY_WORKER_OK' "$VF_PROJECT/_tmp/factory/smoke/out-fakealpha/stdout.txt" || bad=$((bad+1))
[ "$(cat "$VF_PROJECT/_tmp/factory/smoke/out-fakealpha/rc" 2>/dev/null)" = 0 ] || bad=$((bad+1))
grep -q '"job":"smoke"' "$VF_PROJECT/_tmp/factory/cost.jsonl" || bad=$((bad+1))
grep -q '"host":"local"' "$VF_PROJECT/_tmp/factory/cost.jsonl" || bad=$((bad+1))
if [ "$bad" = 0 ]; then sumrc=0; else sumrc=1; fi
printf '%s\n' "$sumrc" > "$VF_EV/checks.rc"
[ "$sumrc" = 0 ]
```

全过才算过：退出码是 0，终端记录有 `== fakealpha smoke 退出 0`，工人输出有固定标记，`out-fakealpha/rc` 是 0，`cost.jsonl` 记下这件活且场所是 local。块末的 `checks.rc` 是这一段的汇总：任一条不过就是非 0，下一段按它写 verdict，不写死。

注意 smoke 是一件**审查**活，假工人只写 stdout、不交结果表（result.json）。泵只认结果表，所以这一件会被按“没出结论”自动重派 2 次，第 3 次判 BLOCKED 并叫醒“要人处理”——这是这一版检查归工厂后的预期行为，不是冒烟失败，上面的检查只核工人这一趟跑起来了、退出 0 且记了账。要让审查替身也真出结论，另开一件给 `ctl` 的假工人补交结果表和 verdict。

## 证据

验收的实际流程：验收任务书头部写着作者工作树，`fac add` 放进队列，泵在内部派 `fac accept <活名> <引擎> <作者工作树>`，`fac` 从作者工作树切出验收工作树 `_tmp/wt-acc-<活名>`，验收工人就在**那个目录**里干活——那时 `$FACTORY_ROOT` 就是验收工作树本身。这一轮的令牌和证据目录（工作树的相对路径 `_tmp/evidence/`）由 `fac` 写在验收任务书头部。工人结束后 `fac` 把验收工作树的 `_tmp/evidence/` 搬进自己的证据目录（再读被验收的工作树的 `_tmp/evidence/`）：`verdict` 第一行是 VERIFIED/NOT_VERIFIED/INCONCLUSIVE，其余非空文件算证据份数（`must-real.txt` 不算份数，但每行挂成条件，行首标“发版前：”的挂发版前、没标按合并前）。所以 verdict 和证据一律写进 **`$FACTORY_ROOT/_tmp/evidence/`**——自己这棵被验的工作树。夹具假项目 `$VF_PROJECT` 只是原料产地，`fac` 不会去读它里面的 `_tmp/evidence`。操作步骤的最后一步：

```bash
[ -n "${FACTORY_ROOT:-}" ] && [ -n "${VF:-}" ] && [ -n "${VF_HOME:-}" ] && [ -n "${VF_PROJECT:-}" ] && [ -n "${VF_EV:-}" ] || { echo '先 source <夹具>/env'; exit 1; }
mkdir -p "$FACTORY_ROOT/_tmp/evidence"
cp "$VF_PROJECT/_tmp/factory/smoke/brief.md" "$FACTORY_ROOT/_tmp/evidence/brief.md" 2>/dev/null || :
cp "$VF_PROJECT/_tmp/factory/smoke/out-fakealpha/stdout.txt" "$FACTORY_ROOT/_tmp/evidence/worker-stdout.txt" 2>/dev/null || :
cp "$VF_PROJECT/_tmp/factory/smoke/out-fakealpha/stderr.txt" "$FACTORY_ROOT/_tmp/evidence/worker-stderr.txt" 2>/dev/null || :
cp "$VF_PROJECT/_tmp/factory/smoke/out-fakealpha/rc" "$FACTORY_ROOT/_tmp/evidence/worker-rc.txt" 2>/dev/null || :
cp "$VF_PROJECT/_tmp/factory/cost.jsonl" "$FACTORY_ROOT/_tmp/evidence/cost.jsonl" 2>/dev/null || :
cp "$VF_EV/init.txt" "$VF_EV/run.txt" "$FACTORY_ROOT/_tmp/evidence/" 2>/dev/null || :
printf '替身盖不住真工人 CLI、真远端和远程、插件场所派工，见 SKILL.md「替身盖不住的」。\n' > "$FACTORY_ROOT/_tmp/evidence/must-real.txt"
if [ "$(cat "$VF_EV/checks.rc" 2>/dev/null)" = 0 ]; then verdict=VERIFIED; else verdict=NOT_VERIFIED; fi
VF_ROUND='<照抄任务书头部“轮次：”一行里的令牌>'
printf '%s\n轮次：%s\n体检：%s\n跳过的地图行：无\n' "$verdict" "$VF_ROUND" "$(cat "$VF_EV/checks.rc" 2>/dev/null || echo 没跑)" > "$FACTORY_ROOT/_tmp/evidence/verdict"
ls -l "$FACTORY_ROOT/_tmp/evidence"
```

`verdict` 第一行只能是 `VERIFIED`、`NOT_VERIFIED` 或 `INCONCLUSIVE` 一个词——是验收人自己核完上面每条检查后的结论，不是照抄；后面三行是这一轮的令牌（fac 只收带这一轮令牌的，上一轮留下的不作数）、体检的退出码（VERIFIED 时不是 0 或没写，fac 降成 INCONCLUSIVE）、没走到的地图行（照收 VERIFIED，但每行挂成合并前条件）。写法总表在 `references/acceptance-verify.md`「交什么」。`checks.rc` 为 0 才写 `VERIFIED`；任何一条没过、没跑到或汇总文件不在，都写 `NOT_VERIFIED`。`must-real.txt` 写清哪些事替身盖不住、要谁复验，每行开头标“合并前：”或“发版前：”。副作用要核 `cost.jsonl`；只看终端输出不算验过。

夹具的 fakealpha/fakebeta 任务书带 `VERIFY_FACTORY_ACCEPT` 时，会照这一节的样子把 `verdict` 和证据写进**它自己干活的工作树**的 `_tmp/evidence/`——所以用假工人真跑 `fac accept` 能走通收证据、判 VERIFIED、开回执的全链。这份备查流水同时留 `$VF_EV`（`_tmp/verify-factory/evidence/`，不进 Git）：`init.txt`、`init.rc`、`run.txt`、`run.rc` 直接落在那里。

### fac accept：主幕僚派验收

主幕僚在**项目根目录**（夹具里是 `$VF_PROJECT`）把验收任务书头部写上 `角色：验收`、`作者工作树：`（引擎默认不写，点名要带理由），`fac add <验收活名>` 放进队列，`fac pump` 等结果（泵在内部派 `fac accept`）。下面这块先造一个带验收 skill 的作者工作树和一件假改动。

```bash
[ -n "${FACTORY_ROOT:-}" ] && [ -n "${VF:-}" ] && [ -n "${VF_HOME:-}" ] && [ -n "${VF_PROJECT:-}" ] && [ -n "${VF_EV:-}" ] || { echo '先 source <夹具>/env'; exit 1; }
cd "$VF_PROJECT"
git -C "$VF_PROJECT" worktree remove --force "$VF_PROJECT/_tmp/wt-authorx" >/dev/null 2>&1 || :
git -C "$VF_PROJECT" branch -D factory/authorx >/dev/null 2>&1 || :
HOME="$VF_HOME" FAC_HOME="$VF_HOME/.config/factory" XDG_CONFIG_HOME="$VF_HOME/.config" XDG_RUNTIME_DIR="$VF/work/run" FAC_COMMANDS=off FAC_ENGINES='fakealpha fakebeta' \
  bash "$FACTORY_ROOT/scripts/fac" wt authorx > "$VF_EV/wt-authorx.txt" 2>&1
a=$?; echo "$a" > "$VF_EV/wt-authorx.rc"; cat "$VF_EV/wt-authorx.txt"; test "$a" = 0
mkdir -p "$VF_PROJECT/_tmp/wt-authorx/.agents/skills"
cp -a "$FACTORY_ROOT/.agents/skills/verify-factory" "$VF_PROJECT/_tmp/wt-authorx/.agents/skills/"
printf 'factory verifier fixture change\n' > "$VF_PROJECT/_tmp/wt-authorx/change.txt"
git -C "$VF_PROJECT/_tmp/wt-authorx" add -A
git -C "$VF_PROJECT/_tmp/wt-authorx" -c user.name=verify-factory -c user.email=verify-factory@example.invalid commit -qm '作者改动'
mkdir -p "$VF_PROJECT/_tmp/factory/acc1"
cat > "$VF_PROJECT/_tmp/factory/acc1/brief.md" <<EOF
角色：验收
引擎：fakebeta 示例点名
作者工作树：$VF_PROJECT/_tmp/wt-authorx
时限：10 分钟

# 验收 acc1
需要：无界面

资源：cpu=0.1 mem=0.1。
验证标记：VERIFY_FACTORY_BRIEF
VERIFY_FACTORY_ACCEPT

## 照样要能用的
没有收紧
EOF
# 夹具没有真的作者账：泵起的验收从派工账查作者，这里补一行（真项目里作者活是泵派的，账上本来就有）
printf '{"t":"x","job":"authorx","engine":"fakealpha","role":"作者","br":"factory-authorx","ver":"x"}\n' >> "$VF_PROJECT/_tmp/factory/tally.jsonl"
HOME="$VF_HOME" FAC_HOME="$VF_HOME/.config/factory" XDG_CONFIG_HOME="$VF_HOME/.config" XDG_RUNTIME_DIR="$VF/work/run" FAC_COMMANDS=off FAC_ENGINES='fakealpha fakebeta' \
  bash "$FACTORY_ROOT/scripts/fac" add acc1 > "$VF_EV/add-acc.txt" 2>&1
a=$?; echo "$a" > "$VF_EV/accept.rc"; cat "$VF_EV/add-acc.txt"; test "$a" = 0
HOME="$VF_HOME" FAC_HOME="$VF_HOME/.config/factory" XDG_CONFIG_HOME="$VF_HOME/.config" XDG_RUNTIME_DIR="$VF/work/run" FAC_COMMANDS=off FAC_ENGINES='fakealpha fakebeta' \
  bash "$FACTORY_ROOT/scripts/fac" pump 1 > "$VF_EV/pump-acc.txt" 2>&1
cat "$VF_EV/pump-acc.txt"; cp "$VF_PROJECT/.factory/pump/acc1.log" "$VF_EV/accept.txt" 2>/dev/null; test -s "$VF_EV/accept.txt"
grep -q '== 验收 acc1：VERIFIED' "$VF_EV/accept.txt"
grep -q '看过证据再开回执：fac receipt .*acc1' "$VF_EV/accept.txt"
```

泵日志（`accept.txt`）里有 `== 验收 acc1：VERIFIED` 且 `fac add acc1` 返回 0 才算验收活走通；它同时印出证据目录和下一步 `fac receipt`。

### fac receipt：主幕僚看过证据后开回执

不是验收工人跑 receipt。验收工人只写 verdict 和证据；泵派的 `fac accept` 收齐后，**主幕僚看过证据**，再在**项目根目录**跑：

```bash
[ -n "${FACTORY_ROOT:-}" ] && [ -n "${VF:-}" ] && [ -n "${VF_HOME:-}" ] && [ -n "${VF_PROJECT:-}" ] && [ -n "${VF_EV:-}" ] || { echo '先 source <夹具>/env'; exit 1; }
cd "$VF_PROJECT"
[ "$(cat "$VF_EV/accept.rc" 2>/dev/null)" = 0 ] || { echo '先跑 fac add acc1 命令块'; exit 1; }
HOME="$VF_HOME" FAC_HOME="$VF_HOME/.config/factory" XDG_CONFIG_HOME="$VF_HOME/.config" XDG_RUNTIME_DIR="$VF/work/run" FAC_COMMANDS=off FAC_ENGINES='fakealpha fakebeta' \
  bash "$FACTORY_ROOT/scripts/fac" receipt "$VF_PROJECT/_tmp/wt-authorx" acc1 > "$VF_EV/receipt.txt" 2>&1
a=$?; echo "$a" > "$VF_EV/receipt.rc"; cat "$VF_EV/receipt.txt"; test "$a" = 0
grep -q '已记：fakebeta 验 fakealpha' "$VF_EV/receipt.txt"
```

`receipt` 退出 0 且输出 `已记：fakebeta 验 fakealpha`，回执才开好。验收后改动再变过，`fac receipt` 会拒绝，要重新 `fac add acc1`。

## 收尾

主流程同步返回，正常情况下没有自己启动的常驻进程。只清本次夹具，不按名字杀进程，不删证据：

```bash
[ -n "${FACTORY_ROOT:-}" ] && [ -n "${VF:-}" ] && [ -n "${VF_EV:-}" ] || { echo '先 source <夹具>/env'; exit 1; }
bash "$FACTORY_ROOT/.agents/skills/verify-factory/ctl" clean "$FACTORY_ROOT"
test -d "$VF_EV" && test -s "$VF_EV/run.txt" && ! pgrep -f "$VF/work" >/dev/null
```

最后一条通过表示证据还在、夹具路径下没有剩进程。`clean` 只删 `_tmp/verify-factory/work`，下次还能重新 `setup`。

## 替身盖不住的

- `fakealpha/fakebeta` 只是 shell 替身：不证明真 `devin`、`zcode`、`agy`、`codex`、`opencode` 或 `claude` 的参数、登录态、额度、模型名和输出格式。改 `scripts/engines/`、模型/权限参数、工人登录或费用行为时，必须由主幕僚或项目负责人在有授权的机器上派一件最小的真工人活复验，留下真 `stdout/stderr/rc`。
- 本地裸仓库和假 `gh` 不覆盖 GitHub、CI、PR、release、npx 安装更新的真网络行为。改 `scripts/release`、`install.mjs`、`update.sh`、`.github/` 或代码平台接法时，必须在真仓库/CI 上验，由维护者验。
- 本流程不连云、不 ssh；远程打工机、场所插件、沙箱 `scripts/box/`、资源 cgroup 在替身里盖不住。改这些文件时必须到对应真机器或至少目标操作系统环境复验，由主幕僚安排。
- 同一份检出的夹具固定路径，不能并行两份；要并行就用两份独立检出。

## 安装后这份 skill 会怎样

`install.mjs` 把仓库整份克隆进 `skills/factory`（git clone），这份 skill 落在 `skills/factory/.agents/skills/verify-factory/`。技能扫描只看 skills 目录的直接一层（`skills/<名字>/SKILL.md`），不会进别的技能里面套着的 `.agents/skills/`，所以它不会被当成独立技能加载，不用排除。
