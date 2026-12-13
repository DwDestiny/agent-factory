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

只读，一条命令：

```bash
bash "$FACTORY_ROOT/.agents/skills/verify-factory/ctl" check "$FACTORY_ROOT"
```

通过时输出一行 `VERIFY_FACTORY_CHECK_OK path=<这个工作树>/scripts/fac`。它核对：`scripts/fac` 语法和入口帮助可用、路径就是被验工作树里的跟踪文件、两个工人都是带 `VERIFY_FACTORY_FAKE` 标记的 shell 替身、夹具 origin 不是 http/GitHub 真远端。

## 操作

先完成“启动”并 `source` 了 `_tmp/verify-factory/env`。主流程走命令行真实入口 `scripts/fac`；抓手用固定字符串 `VERIFY_FACTORY_WORKER_OK`、活名 `smoke`、引擎名 `fakealpha`，不用序号。

```bash
mkdir -p "$VF_PROJECT/_tmp/factory/smoke"
cat > "$VF_PROJECT/_tmp/factory/smoke/brief.md" <<'EOF'
# 冒烟审查
资源：cpu=0.1 mem=0.1。
验证标记：VERIFY_FACTORY_BRIEF
EOF
HOME="$VF_HOME" FAC_HOME="$VF_HOME/.config/factory" XDG_CONFIG_HOME="$VF_HOME/.config" XDG_RUNTIME_DIR="$VF/work/run" FAC_COMMANDS=off FAC_ENGINES='fakealpha fakebeta' \
  bash "$FACTORY_ROOT/scripts/fac" run fakealpha smoke "$VF_PROJECT" 60 审查 > "$VF_EV/run.txt" 2>&1
a=$?; echo "$a" > "$VF_EV/run.rc"; cat "$VF_EV/run.txt"; test "$a" = 0
grep -q '== fakealpha smoke 退出 0' "$VF_EV/run.txt"
grep -q 'VERIFY_FACTORY_WORKER_OK' "$VF_PROJECT/_tmp/factory/smoke/out-fakealpha/stdout.txt"
[ "$(cat "$VF_PROJECT/_tmp/factory/smoke/out-fakealpha/rc")" = 0 ]
grep -q '"job":"smoke"' "$VF_PROJECT/_tmp/factory/cost.jsonl"
grep -q '"host":"local"' "$VF_PROJECT/_tmp/factory/cost.jsonl"
```

全过才算过：退出码是 0，终端记录有 `== fakealpha smoke 退出 0`，工人输出有固定标记，`out-fakealpha/rc` 是 0，`cost.jsonl` 记下这件活且场所是 local。

## 证据

`fac accept` 的实际流程：主幕僚跑 `fac accept <活名> <引擎> <作者工作树>`，`fac` 从作者工作树切出验收工作树 `_tmp/wt-acc-<活名>`，验收工人就在**那个目录**里干活——那时 `$FACTORY_ROOT` 就是验收工作树本身。工人结束后 `fac` 只读验收工作树的 `_tmp/evidence/`：`verdict` 写 VERIFIED/NOT_VERIFIED/INCONCLUSIVE，其余非空文件算证据份数（`must-real.txt` 不算份数）。所以 verdict 和证据一律写进 **`$FACTORY_ROOT/_tmp/evidence/`**——自己这棵被验的工作树。夹具假项目 `$VF_PROJECT` 只是原料产地，`fac` 不会去读它里面的 `_tmp/evidence`。操作步骤的最后一步：

```bash
mkdir -p "$FACTORY_ROOT/_tmp/evidence"
cp "$VF_PROJECT/_tmp/factory/smoke/brief.md" "$FACTORY_ROOT/_tmp/evidence/brief.md"
cp "$VF_PROJECT/_tmp/factory/smoke/out-fakealpha/stdout.txt" "$FACTORY_ROOT/_tmp/evidence/worker-stdout.txt"
cp "$VF_PROJECT/_tmp/factory/smoke/out-fakealpha/stderr.txt" "$FACTORY_ROOT/_tmp/evidence/worker-stderr.txt" 2>/dev/null || :
cp "$VF_PROJECT/_tmp/factory/smoke/out-fakealpha/rc" "$FACTORY_ROOT/_tmp/evidence/worker-rc.txt"
cp "$VF_PROJECT/_tmp/factory/cost.jsonl" "$FACTORY_ROOT/_tmp/evidence/cost.jsonl"
cp "$VF_EV/init.txt" "$VF_EV/run.txt" "$FACTORY_ROOT/_tmp/evidence/" 2>/dev/null || :
printf '替身盖不住真工人 CLI、真远端和远程/云端派工，见 SKILL.md「替身盖不住的」。\n' > "$FACTORY_ROOT/_tmp/evidence/must-real.txt"
printf 'VERIFIED\n' > "$FACTORY_ROOT/_tmp/evidence/verdict"   # 只是格式演示：真验收要自己判了再写
ls -l "$FACTORY_ROOT/_tmp/evidence"
```

`verdict` 只能写 `VERIFIED`、`NOT_VERIFIED` 或 `INCONCLUSIVE` 一个词——是验收人自己核完上面每条检查后的结论，不是照抄。写 `VERIFIED` 之前上面的检查必须真的全过；`must-real.txt` 写清哪些事替身盖不住、要谁复验。副作用要核 `cost.jsonl`；只看终端输出不算验过。

夹具的 fakealpha/fakebeta 任务书带 `VERIFY_FACTORY_ACCEPT` 时，会照这一节的样子把 `verdict` 和证据写进**它自己干活的工作树**的 `_tmp/evidence/`——所以用假工人真跑 `fac accept` 能走通收证据、判 VERIFIED、开回执的全链。这份备查流水同时留 `$VF_EV`（`_tmp/verify-factory/evidence/`，不进 Git）：`init.txt`、`init.rc`、`run.txt`、`run.rc` 直接落在那里。

## 收尾

主流程同步返回，正常情况下没有自己启动的常驻进程。只清本次夹具，不按名字杀进程，不删证据：

```bash
bash "$FACTORY_ROOT/.agents/skills/verify-factory/ctl" clean "$FACTORY_ROOT"
test -d "$VF_EV" && test -s "$VF_EV/run.txt" && ! pgrep -f "$VF/work" >/dev/null
```

最后一条通过表示证据还在、夹具路径下没有剩进程。`clean` 只删 `_tmp/verify-factory/work`，下次还能重新 `setup`。

## 替身盖不住的

- `fakealpha/fakebeta` 只是 shell 替身：不证明真 `devin`、`zcode`、`agy`、`codex` 或 `claude` 的参数、登录态、额度、模型名和输出格式。改 `scripts/engines/`、模型/权限参数、工人登录或费用行为时，必须由主幕僚或项目负责人在有授权的机器上派一件最小的真工人活复验，留下真 `stdout/stderr/rc`。
- 本地裸仓库和假 `gh` 不覆盖 GitHub、CI、PR、release、npx 安装更新的真网络行为。改 `scripts/release`、`install.mjs`、`update.sh`、`.github/` 或代码平台接法时，必须在真仓库/CI 上验，由维护者验。
- 本流程不连云、不 ssh；远程打工机、云端位、沙箱 `scripts/box/`、资源 cgroup 在替身里盖不住。改这些文件时必须到对应真机器或至少目标操作系统环境复验，由主幕僚安排。
- 同一份检出的夹具固定路径，不能并行两份；要并行就用两份独立检出。

## 安装后这份 skill 会怎样

`install.mjs` 把仓库整份克隆进 `skills/factory`（git clone），这份 skill 落在 `skills/factory/.agents/skills/verify-factory/`。技能扫描只看 skills 目录的直接一层（`skills/<名字>/SKILL.md`），不会进别的技能里面套着的 `.agents/skills/`，所以它不会被当成独立技能加载，不用排除。
