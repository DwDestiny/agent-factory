---
name: split-factory
description: agent-factory 项目拆活要点；写任务书、拆活前必看
---
# agent-factory 拆活要点

> 2026-12-18 · 维护：主控（≤ 4 KB；能机械判定的先升进 `.factory/brief-check.sh`，升完删对应文字）

## 模块地盘切法
- `scripts/pump.py`、`scripts/fac`、`scripts/selfcheck/common.sh` 为高并发核心入口：同一波拆独立子模块（如 `scripts/impact.py`、`scripts/sessions.py`）和独立自检片（`scripts/selfcheck/<节>.sh`）；共用入口、同一份文档只放一支改。
- 跨分支有依赖（A 用 B 的透传/接口）写明先合哪支或先合接口骨架，别让两边审验互相等。
- 新模板/示例放 `assets/examples/`，别塞 `assets/templates/`（后者计入 `gates_hard` 38,000 B 主桶预算）。
- 仅本机机器/账号成立的配置和借用平台插件放 `~/.config/factory/`，不进公开仓库。

## 任务书必查清单
- [ ] 涉及 shell 或跨平台路径：确认 macOS bash 3.2 / BSD 工具 / 无 `/proc`，自检含 `portability.py` 与 `boundary.py`。
- [ ] 新增文件或命令：从 `SKILL.md` / `scripts/fac` / `assets/commands/` 可达（`orphans.py .` 0 孤儿）。
- [ ] 改 `scripts/engines/`、`scripts/box/` 或 `scripts/drivers/remote.sh`：附真命令/真 git 负向核对用例，不靠纯字符串断言。
- [ ] 改自检时间窗口（冷却/重置）：先完成 `fac add` 再写重置时间戳，免慢速 macOS CI 超窗误红。
- [ ] 判据引用 `--only <节名>`：先对照 `fac selfcheck --list` 核实，不臆造节名/别名。

## 常见返工陷阱
- 陷阱：改 `references/` 或 `assets/templates/` 致主桶超 38,000 B。
  - 反例：往 `assets/templates/` 加 1 KB 模板或长说明，只跑 `--only 1` 没跑 `--only gates_hard`。
  - 正例：新示例放 `assets/examples/`；改主桶同步精简并跑 `--only gates_hard`。
- 陷阱：多字节 UTF-8 或边界值只用 ASCII/宽松值测，代码坏了测试仍绿。
  - 反例：4 KB 闸只测 `"x"*4096/4097`，未测汉字 `1365/1366`（`4095/4098 B`）。
  - 正例：硬闸写精确临界值和负向改坏必红样例。
- 陷阱：沙箱命令参数凭印象分类，与真 `git -h` 不符。
  - 反例：把 `git checkout -l/-t` 当带值选项致 `-lf`/`-tf` 绕过拦截。
  - 正例：先核对真 `git -h`，再在 `gates_hard.sh` 用真 git 仓库做正反样本。
- 陷阱：在 `.factory/versions.md` 或文档提前用反引号写未实现的 `fac <子命令>`，触发 `text.sh` 误红。
  - 正例：未落地子命令改写「某子命令（xxx）」，落代码后再写反引号。
- 陷阱：判据自创 `[机跑]` 验法或横切规则只改单层、只用合成目录自检。
  - 正例：验法只写 `[测试|接口|界面|实机|人看]` 五类（`brief-check.sh` 硬拦）；横切规则（冷却展示、动态并发、限流去重）逐入口列全并用真实 `out`（含 `placement.json`）端到端回归。
- 陷阱：返工只修同一 finding 的一半条件（如只对齐分隔符漏补依赖存在性校验）。
  - 正例：返工单把同一 finding 的多条改好条件拆成独立 A 判据，逐条可核。
- 陷阱：第二轮同类解析又写一份（依赖分隔符/头部字段），和权威入口分叉。
  - 正例：直接换层复用单一权威入口（`pump.parse_brief`/`pump.scan_queue`）。
