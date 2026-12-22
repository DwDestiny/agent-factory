---
name: split-factory
description: agent-factory 项目拆活要点；写任务书、拆活前必看
---
# agent-factory 拆活要点

> 2026-12-20 · 主控（≤ 4 KB；机械判定先升进 `.factory/brief-check.sh`）

## 模块地盘切法
- `scripts/pump.py`、`scripts/fac`、`scripts/selfcheck/common.sh` 为高并发核心入口：同波拆独立子模块（如 `scripts/impact.py`）与自检片（`scripts/selfcheck/<节>.sh`）；共用入口、同文档只放一支改。
- 跨分支依赖（A 用 B 的接口）写明先合哪支或接口骨架，别让两边审验互等。
- 新模板/示例放 `assets/examples/`，别塞 `assets/templates/`（后者计入 `gates_hard` 38,000 B 主桶预算）。
- 仅本机机器/账号成立的配置和借用平台插件放 `~/.config/factory/`，不进公开仓库。

## 拆活硬闸（`fac add` 默认开）
- 作者任务书必写 `地盘：`（精确目录或文件）与 `预估：<分> <行>`（如 `预估：25 分 200 行`），缺任一退 `2`。
- 预估超 `600` 行（`FAC_SPLIT_MAX_LINES`）或 `地盘：` 超 `10` 项（`FAC_SPLIT_MAX_SCOPES`）退 `2`，提示按 `fac split --graph` 拆；确拆不开头部写 `绕过：任务过大 <理由>` 放行并记 `_tmp/factory/bypass.tsv`。
- 未写 `依赖：` 且地盘与其他活跃作者活重叠时打 `【并行冲突预警】`（点名活与路径，补 `依赖：<活>` 或抽薄接线解耦）。
- 返工单自动保留原 `地盘：` / `预估：`（`write_rework` 在 `工作树：` 后带出），原书没写不补；急修、返工、开工自用与 `FAC_SPLIT_GATE=off` 豁免。

## 任务书必查清单
- [ ] 涉及 shell 或跨平台路径：确认 macOS bash 3.2 / BSD 工具 / 无 `/proc`，自检含 `portability.py`、`boundary.py`。
- [ ] 新增文件或命令：从 `SKILL.md` / `scripts/fac` / `assets/commands/` 可达（`orphans.py .` 0 孤儿）。
- [ ] 改 `scripts/engines/`、`scripts/box/` 或 `scripts/drivers/remote.sh`：附真命令/真 git 负向核对，不靠纯字符串断言。
- [ ] 改自检时间窗口（冷却/重置）：先 `fac add` 再写重置时间戳，免慢速 macOS CI 超窗误红。
- [ ] 判据引用 `--only <节名>`：先对照 `fac selfcheck --list` 核实，不臆造节名/别名。
- [ ] 一单只装一个主题，拆小 PR；无关改动另开任务书，不混出大 PR。
- [ ] 判据里的命令、参数、仓内路径入队前先核实真实存在（含 `scripts/`、`references/`、`.agents/skills/`）。
- [ ] 判据 diff 基线写 `HEAD^...HEAD` 或显式基线提交号，不写可能过期的 `origin/beta...HEAD`。
- [ ] 禁止删断言代替修代码；边界补空串 / 非法值 / 旧实现必红负向核对（撤回修复必红、恢复必绿）。

## 常见返工陷阱
- 改 `references/` 或 `assets/templates/` 致主桶超 38,000 B：新示例放 `assets/examples/`，改主桶同步精简并跑 `--only gates_hard`。
- 多字节 UTF-8 或边界值只测宽松值：硬闸补精确临界值（如汉字 `1365/1366` 对应 `4095/4098 B`）与撤回必红样例。
- 沙箱命令参数凭印象分类：先核 `git -h`，在 `gates_hard.sh` 用真 git 仓做正反样本。
- 文档提前用反引号写未实现 `fac <子命令>` 触发 `text.sh` 误红：未落地先写文字，落代码后再加反引号。
- 判据自创验法或改用 `## 验收标准` 致 `criteria=[]` 跳机核：一律 `## 判据` + 五类 `[测试|接口|界面|实机|人看]`（验收/返工同过 `brief-check`），覆及用户入口与「照样要能用的」；正文 `--only` 节名也先核 `fac selfcheck --list`。
- 返工漏修 finding 后半句或重复写第二套解析：多条件拆独立 A 判据；解析复用权威入口（`pump.parse_brief`/`pump.scan_queue`）。
- 自检/脚本禁引第三方库（如 `import yaml`），仅用标准库或复用 `ci_kit` 兜底。
- 切路径活名与主线名禁写死（如 `parts.index("factory")`、硬编码 `main`），改用 `os.path.relpath` 相对 `_tmp/factory` 及读 `.factory/config` 的 `FAC_BASE`。
