# git-guard 沙箱与 brief-check 硬拦截

## 子功能

| 形态 × 入口 | 状态 |
|---|---|
| 沙箱命令行 × `git-guard.sh` 与引擎 shim 硬拦禁用 git 命令、恢复已删跟踪文件 | 本文件覆盖 |
| 项目入队 × `.factory/brief-check.sh` 在 `fac add` 前硬检查任务书 | 本文件覆盖 |
| 任务书解析 × `parse_brief` 拦空话判据、缺 `材料：` 行、无理由点名警告 | 本文件覆盖 |
| 判据规则同源 × `scripts/forms.py` 与 `.factory/brief-check.sh`：判据节别名（`## 判据`/`## 完成判据`/`## 验收判据`/`## 完成/验收判据` 与 `## 验收标准`/`## 完成标准`/`## 交付标准`，带冒号/括号都认）、`→` 两侧 0 个或多个空白、空判据节必拒 | 本文件覆盖 |
| 验收 skill 结构 × `scripts/verify-check.sh` 拦绝对路径软链接、缺节、目录链接不存在 | 本文件覆盖 |
| 真沙箱资源限制（cgroup/bwrap）与真远程机器上的 shim | 替身盖不住，要真机复验 |

## 怎么到这里

工人启动脚本（`scripts/engines/engine-lib.sh`）在沙箱 PATH 前面放 `git` / `pkill` / `killall` 的 shim，`scripts/engines/git-guard.sh` 解析参数后在真正调用 git 前拦下危险命令；项目可以在自己的 `.factory/brief-check.sh` 里加入队前的项目专属硬检查，由 `fac add` 入队前调用（`queue_add`），泵扫队列不调用。`scripts/verify-check.sh <verify-skill目录>` 做验收 skill 的结构体检。

## 怎么操作

直接对着真命令和真 git 核行为（不只 grep 文案）：

```bash
[ -n "${FACTORY_ROOT:-}" ] || { echo '先 source <夹具>/env'; exit 1; }
# 拦下：退 2 且说明替代做法；放行：原样转给真 git，退出码原样
bash "$FACTORY_ROOT/scripts/engines/git-guard.sh" --real "$(command -v git)" git push
bash "$FACTORY_ROOT/scripts/engines/git-guard.sh" --real "$(command -v git)" git status --short
# 任务书硬检查：缺箭头/依赖作者报告/两点 diff 的判据被拒，写清第几行
printf '%s\n' "角色：作者" "资源：cpu=1 mem=1" "## 判据" "- A1 验证通过" > "$VF_EV/bad.md"
bash "$FACTORY_ROOT/.factory/brief-check.sh" "$VF_EV/bad.md" 作者 作者   # 退出 2，打印原因
# 别名节 + 箭头紧贴：## 验收标准 下 - A1 [测试] true→退出 0 照常放行；空判据节退 2
printf '%s\n' "角色：作者" "资源：cpu=1 mem=1" "## 验收标准" "- A1 [测试] true→退出 0" > "$VF_EV/alias-ok.md"
bash "$FACTORY_ROOT/.factory/brief-check.sh" "$VF_EV/alias-ok.md" 作者 作者   # 退出 0
printf '%s\n' "角色：作者" "资源：cpu=1 mem=1" "## 验收标准" "- 一切正常" > "$VF_EV/alias-empty.md"
bash "$FACTORY_ROOT/.factory/brief-check.sh" "$VF_EV/alias-empty.md" 作者 作者   # 退出 2，报空判据
# 验收 skill 结构体检
bash "$FACTORY_ROOT/scripts/verify-check.sh" "$FACTORY_ROOT/.agents/skills/verify-factory"
```

完整回归：`./fac selfcheck --only gates_hard`（git-guard 对真 git、拦下后改动真没被丢、brief-check 与任务书材料/判据硬拦、verify-check 正反样本）与 `./fac selfcheck --only forms`（`scripts/forms.py` 判据别名节、箭头空格容错、空判据/非法验法必报）；`--only` 节名检查在 `./fac selfcheck --only pstep_b`；慢节估时提醒由 `./fac selfcheck --only cli_health` 按 `common.sh` 分片表实时估时核对（不写死秒数）。负向核对：去掉别名节、把 `A→B` 改回要求两侧空格、去掉空判据拦截或 `--only` 节名核验时对应断言变红。

## 容易看错的地方

- `git-guard.sh` 按真 git 的选项解析来判断 `-f` 和分支名：`-lf`、`-qlf`、`-tf` 里的 `f` 也是强制，`-b` / `-c` / `-C` 后面才是分支名；别只按字面参数列表写测试。
- 拦截默认算拦：`git checkout -- <文件>`、`git checkout <文件>`、`git restore`、`git clean -fd`、`git worktree prune/repair`、`pkill`、`killall` 都拦，放行的命令退出码必须和真命令一致。
- `.factory/brief-check.sh` 只在该项目里存在时才跑；不存在或有但没有 `+x` 时行为按 `fac add` 的提示来，不能悄悄当通过。检查带超时 `FAC_BRIEF_CHECK_TMO`，超时要透出。
- 判据节标题不只 `## 判据`：`## 完成判据`、`## 验收判据`、`## 完成/验收判据`（可带冒号/括号/说明后缀）以及 `## 验收标准`、`## 完成标准`、`## 交付标准` 都按判据节扫；只扫到下一个 `^## ` 标题为止，围栏代码块里的示例不算判据，也不报 `## 作者报告`/`## 作者交付摘要` 摘录里的 A1 行。
- `→` 两侧允许 0 个或多个水平空白（`A1 [测试] 做法→期望`、中文标点紧贴都认）；`->` 不算箭头；空做法（`→` 前没写怎么做）、空期望（`→` 后没写看到什么）、非法 `[验法]` 与缺箭头都会报。旧文案“`→` 两侧须留空格”已作废，不要再按它改任务书。
- 含判据节却没有任何一条有效 `- A<数字> [测试|接口|界面|实机|人看] ... → ...` 判据行（空判据，包含空标题或只写空话/空行）时，入队预检报错并拦下（`brief-check.sh` 退 2）；`scripts/forms.py` 对节内有实质条目却零条有效判据同样记 `parse_errors` 并拒收 `form submit PASS`。没有判据节的旧简短任务书照旧放行。`作者报告` 出现在判据节仍算依赖作者报告而被拒，出现在节外摘要里不算。
- 只读 `verify-check.sh` 的结构检查不能替代真跑；验收 skill 的节写空、功能地图目录里没链接到某个页、链接指向不存在的文件都会红。
- `.factory/brief-check.sh` 预警/硬检清单（巡园新26/新27/新92/新96）：地盘触及写共享目录的核心脚本（`scripts/pump.py`、`scripts/quota.py`、`scripts/fulltest.py`、`scripts/engines/`、`scripts/proto_store.py`）时，正文必须写清谁还扫/消费方/读取方与兼容同口径，否则提醒（新96）；判据点名估时 ≥240 秒的自检节只提醒先单跑新用例、整节只跑 1 遍（新27）；拆活硬闸上限必须与 `scripts/flow.py` 的 `DEFAULT_SPLIT_MAX_LINES`（当前 600）一致，写旧值（如 800）提醒（新92）；脚本 CLI 形态校验拦截 `portability.py a.sh b.sh`、把文件当仓库根、裸调 `orphans`/`boundary`/`repo-check`/`partition.py` 等错写（新92）；主桶（`SKILL.md` + `references/` + `assets/templates/`，38,000 B）与 `plan` 桶（`references/plan/` + `assets/templates/plan/`，16,000 B）余量 < 500 B 时只往 stderr 提醒不拦（新26）；主桶/`plan` 桶分类统一走 `_territory_buckets(territory)`，`references/plan`、`references/plan/...`、`references/plan*`、`assets/templates/plan*` 与纯目录 `references/`/`assets/templates/`（同时触及两桶）按同一口径判定。
