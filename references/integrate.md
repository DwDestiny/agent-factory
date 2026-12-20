# 分支和合并

**主线一行一件活，随时能发版，无无主分支。** 日常只往主线合，名字写 `config` 的 `FAC_BASE`。两条（develop/main）：日常进 develop，**发版时往 main 合一次，不往回合**。

一件活一分支/一树/一作者，用 `fac wt` 从最新主线开。超 800 行或两天没合就拆小。**不叠分支**。只在派审验前/合并前变基；审/验中不动。变基和推送分两步；失败 `git rebase --abort` 绝不推送。冲突交作者解。只变基，不把主线合进分支；只有自己的分支许 `--force-with-lease`，主线永不强推。

## 合并
**只走 `fac land`**；难用就告诉用户，不绕。每件压成一个提交：标题做什么，正文为什么、怎么验。攒几件 `--batch`：一次 CI，主线仍一件一提交；标题正文在 `_tmp/factory/<活名>/land.md`。CI 0 步取消不算红，`fac land` 自动重跑（`FAC_CI_RERUN`，缺省 2）；有 `pull_request` 触发只等 PR。顺序：主线→等的→小的。用完的工作树每天 `fac tidy` 收。

推前/改工作流 `fac ci precheck && fac ci check`；开工 `fac ci init` 建 CI Skill 与预算（`assets/commands/factory-ci.md`）。

## 主线红了
别的先停：分代码/测试/机器；机器重跑，代码退回再修。**被取消的运行不算绿**。主线不许直推、检查没过不许合；其余 `fac init` 查，【要改】归负责人。
