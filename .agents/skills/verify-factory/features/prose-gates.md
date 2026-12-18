# git-guard 沙箱与 brief-check 硬拦截

## 子功能

| 形态 × 入口 | 状态 |
|---|---|
| 沙箱命令行 × `git-guard.sh` 与引擎 shim 硬拦禁用 git 命令、恢复已删跟踪文件 | 本文件覆盖 |
| 项目入队 × `.factory/brief-check.sh` 在 `fac add` 前硬检查任务书 | 本文件覆盖 |
| 任务书解析 × `parse_brief` 拦空话判据、缺 `材料：` 行、无理由点名警告 | 本文件覆盖 |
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
# 验收 skill 结构体检
bash "$FACTORY_ROOT/scripts/verify-check.sh" "$FACTORY_ROOT/.agents/skills/verify-factory"
```

完整回归：`./fac selfcheck --only gates_hard`（git-guard 对真 git、拦下后改动真没被丢、brief-check 与任务书材料/判据硬拦、verify-check 正反样本）。

## 容易看错的地方

- `git-guard.sh` 按真 git 的选项解析来判断 `-f` 和分支名：`-lf`、`-qlf`、`-tf` 里的 `f` 也是强制，`-b` / `-c` / `-C` 后面才是分支名；别只按字面参数列表写测试。
- 拦截默认算拦：`git checkout -- <文件>`、`git checkout <文件>`、`git restore`、`git clean -fd`、`git worktree prune/repair`、`pkill`、`killall` 都拦，放行的命令退出码必须和真命令一致。
- `.factory/brief-check.sh` 只在该项目里存在时才跑；不存在或有但没有 `+x` 时行为按 `fac add` 的提示来，不能悄悄当通过。检查带超时 `FAC_BRIEF_CHECK_TMO`，超时要透出。
- 只读 `verify-check.sh` 的结构检查不能替代真跑；验收 skill 的节写空、功能地图目录里没链接到某个页、链接指向不存在的文件都会红。
