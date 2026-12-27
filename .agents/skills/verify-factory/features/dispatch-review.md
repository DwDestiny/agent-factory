# 派一件审查活并取回结果

## 子功能

| 形态 × 入口 | 状态 |
|---|---|
| 本机命令行 × `fac add` 入队 + `fac pump` 派审查活 | 本文件覆盖 |
| 远程/云端 × 审查活 | 收尾见 [remote-lifecycle](remote-lifecycle.md) |
| 命令行 × 作者活 | 还没写，改了先补 |

## 怎么到这里

用户在装了 factory 的项目命令行里写好 `_tmp/factory/<活名>/brief.md`，运行 `fac add <活名>` 放进队列，再用 `fac pump`（或 `fac pump 1`）让泵派一次；泵内部才调 `fac run`。验收里不改用户项目：`ctl setup` 造一个本地假项目，两个工人是 shell 替身，origin 是本机裸仓库。

## 怎么操作

照 `../SKILL.md` 的“启动”“操作”“证据”三节逐字执行（步骤只有那一份，这里不抄）。本功能特有、要额外核对的：

```bash
grep -q '== fakealpha smoke 退出 0' "$VF_EV/run.txt"
grep -q 'VERIFY_FACTORY_WORKER_OK' "$VF_PROJECT/_tmp/factory/smoke/out-fakealpha/stdout.txt"
[ "$(cat "$VF_PROJECT/_tmp/factory/smoke/out-fakealpha/rc")" = 0 ]
grep -q '"job":"smoke"' "$VF_PROJECT/_tmp/factory/cost.jsonl"
grep -q '"host":"local"' "$VF_PROJECT/_tmp/factory/cost.jsonl"
```

## 容易看错的地方

- 现行入口是 `fac add` + `fac pump`；从外面直接敲 `fac run ... 审查` 是旧写法，只转进队列并退出 64，不起工人。泵派工返回 0 但报告为空不算过，必须看到固定标记。
- 把命令接成管道会吃掉 `fac` 的退出码，所以正文先写 `run.txt` 再单独看。
- `cost.jsonl` 是副作用，漏记也算失败。
- 假工人不调真 CLI；它只证明 `fac` 的派工入口、任务书传递、输出和记账，不证明哪家真工人能用。
- 工厂生成的审查/验收任务书会内嵌 `## 作者任务摘要（自动摘录，供远程沙箱直读）`（从作者任务书 `## 起因`/`## 要做` 脱敏摘录）和 `## 作者交付摘要（自动摘录，供远程沙箱直读）`，并完整带上作者 `## 判据` 和改动文件清单；返工任务书会内嵌 `## 原任务要求摘要（自动摘录，供远程沙箱直读）` 与 `## 审验结论摘要（自动摘录，供远程沙箱直读）`（没过各道的 stdout/verdict 脱敏摘录）。远程工人看不到主控 `_tmp/factory/<活名>/out-*` 时照这些摘要也能核对。摘录只作参考，结论仍按判据和证据核。
- 自动生成的验收任务书时限保底 45 分钟（`FAC_ACCEPT_MIN_TMO` 可调，最长 180 分钟），不是照抄作者的短时限；审查任务书照旧沿用作者时限。
- 同一份检出的夹具路径固定，两个验收同时跑会互相覆盖；换两份独立检出再并行。
