---
name: split-factory
description: agent-factory 项目拆活要点；写任务书、拆活前必看
---
# agent-factory 拆活要点

> 2026-12-18 · 维护：主控（≤ 4 KB；能机械判定的先升进 `.factory/brief-check.sh`，升完删对应文字）

## 模块地盘切法
- `scripts/pump.py`、`scripts/fac`、`scripts/selfcheck/common.sh` 为高并发核心入口：同一波尽量按独立子模块（如 `scripts/impact.py`、`scripts/sessions.py`）和独立自检片（`scripts/selfcheck/<节>.sh`）拆分，减少重叠写同一文件。
- 新项目模板/示例文件放 `assets/examples/`，不要塞进 `assets/templates/`（后者计入 `gates_hard` 38,000 B 主桶预算）。
- 仅对本机机器/账号成立的配置和借用平台插件放 `~/.config/factory/`，不进公开仓库。

## 任务书必查清单
- [ ] 涉及 shell 或跨平台路径：确认 macOS bash 3.2 / BSD 工具 / 无 `/proc` 场景，自检包含 `portability.py` 与 `boundary.py`。
- [ ] 新增文件或命令：确认从 `SKILL.md` / `scripts/fac` / `assets/commands/` 可达（`orphans.py .` 0 孤儿）。
- [ ] 修改 `scripts/engines/`、`scripts/box/` 或 `scripts/drivers/remote.sh`：必须附真命令/真 git 负向核对用例，不靠纯字符串断言。
- [ ] 修改自检时间窗口（冷却/重置）：先完成 `fac add` 再写入重置时间戳，避免慢速 macOS CI 超窗误红。

## 常见返工陷阱
- 陷阱：修改 `references/` 或 `assets/templates/` 导致主桶超过 38,000 B。
  - 反例：在 `assets/templates/` 新增 1 KB 模板或加长段说明，只跑 `--only 1`（48 KB）没跑 `--only gates_hard`。
  - 正例：新增示例放 `assets/examples/`；改主桶文件同步精简冗余句并跑 `--only gates_hard`。
- 陷阱：多字节 UTF-8 或边界值只用 ASCII / 宽松值测试，代码被改坏测试仍绿。
  - 反例：4 KB 字节闸只测 `"x"*4096/4097`，未测多字节汉字（`1365/1366` 汉字 = `4095/4098 B`）。
  - 正例：每条硬闸都写精确临界值与负向改坏必红样例。
- 陷阱：沙箱命令参数解析凭印象分类，与真实 `git -h` 不符。
  - 反例：把 `git checkout -l/-t` 当带值选项导致 `-lf`/`-tf` 绕过拦截。
  - 正例：先在真 `git` 核对 `-h` 选项表，再在 `gates_hard.sh` 用真 git 仓库做正反样本。
- 陷阱：在 `.factory/versions.md` 或文档里提前用反引号写未实现的 `fac <子命令>`，触发 `text.sh` 误红。
  - 正例：规划中尚未落地的子命令改写「某子命令（xxx）」，落代码后再写反引号。
- 陷阱：判据自创 `[机跑]` 验法或横切规则只改单层、只用合成目录自检。
  - 正例：验法只写 `[测试|接口|界面|实机|人看]` 五类（`brief-check.sh` 硬拦）；横切规则（冷却展示、动态并发、限流去重）逐入口列出全部文件并用真实 `out`（含 `placement.json`）做端到端回归。
