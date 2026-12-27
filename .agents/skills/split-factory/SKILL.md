---
name: split-factory
description: agent-factory 项目拆活要点；写任务书、拆活前必看
---
# agent-factory 拆活要点

> 2026-12-23 · 主控（≤ 4 KB；机械判定先升进 `.factory/brief-check.sh`）

## 模块地盘切法
- `scripts/pump.py`、`scripts/fac`、`scripts/selfcheck/common.sh` 为高并发核心入口：同波拆独立子模块（如 `scripts/impact.py`）与自检片；共用入口、同文档只放一支改。
- 跨分支依赖写明先合顺序、精确函数签名，强制**关键字传参**（防加参位置绑错）；需同步功能地图时在地盘写明是否放行，不让 A2 与文档要求打架。
- 新示例放 `assets/examples/`，勿塞 `assets/templates/`（后者占 `gates_hard` 38,000 B 主桶）。本机配置与平台插件放 `~/.config/factory/`，不进公开仓。

## 拆活硬闸（`fac add` 默认开）
- 作者书必写 `地盘：`（精确目录/文件）与 `预估：<分> <行>`，缺任一退 `2`。
- 超 `600` 行（`FAC_SPLIT_MAX_LINES`）或 `10` 项（`FAC_SPLIT_MAX_SCOPES`）退 `2`，按 `fac split --graph` 拆；确拆不开写 `绕过：任务过大 <理由>` 记 `bypass.tsv`。
- 无 `依赖：` 且地盘与活跃作者重叠时打 `【并行冲突预警】`；返工自动带出原地盘/预估；急修、返工、开工与 `FAC_SPLIT_GATE=off` 豁免。

## 任务书必查清单
- [ ] shell/跨平台改动：核 macOS bash 3.2 / BSD / 无 `/proc`，自检含 `portability.py`、`boundary.py`。
- [ ] 新增文件或命令：从 `SKILL.md` / `scripts/fac` / `assets/commands/` 可达（`orphans.py .` 0 孤儿）。
- [ ] 改 `engines/`、`box/`、`drivers/remote.sh`：附真命令/真 git 负向核对，不靠纯字符串断言。
- [ ] 改冷却/时间窗口自检：先 `fac add` 再写重置时间戳，防慢速 macOS CI 超窗误红。
- [ ] `--only <节名>` 先核 `fac selfcheck --list`；命令/参数/仓内路径入队前核实存在。
- [ ] 地盘内每个改动脚本：对照点名覆盖它的自检节。
- [ ] 共享目录（`.factory/queue/`、`cooldown/`、只读参考目录）新落文件：先 `rg` 搜全扫描/读取方。
- [ ] 一单只装一主题，拆小 PR；diff 基线写 `HEAD^...HEAD` 或显式提交号，不写易过期的 `origin/beta...HEAD`。
- [ ] 禁删断言代修代码；边界补空串/非法值/并发与正反顺序/旧实现必红负向核对（撤修必红、恢复必绿）。
- [ ] 多命令验收链交 `form check` 用单条 `bash -c "..."` 包住；30 分钟活到 70% 先交改动与报告。
- [ ] 任务书一致性：`地盘：` 与 A2 清单一致；跨文件引用先 `rg` 实证，阈值只写一处；硬上限与必改文档冲突先算差额；改地图/文档须同文件 `rg` 清旧口径；A2 整节自检写明“先单跑新用例，整节只跑 1 遍绿”且估时不超总时限四成；返工书挂齐审查/走查/验收 `[阻断]/[中]`，范围带提交号；同活 `brief.md`/`brief.run.md`/`rework-*.md` 时限与地盘同源一致，同一 finding 第 3 轮返工须换层/拆件。

## 常见返工陷阱
- 改 `references/` 或 `assets/templates/` 超主桶 38,000 B：新示例放 `assets/examples/`，同步精简并跑 `--only gates_hard`。
- 多字节 UTF-8/临界值（如 `1365/1366` 字对应 `4095/4098 B`）与沙箱 git 参数（核 `git -h`）须跑真仓正反样本。
- 文档勿提前用反引号写未实现 `fac <子命令>`，避免 `text.sh` 误红。
- 判据一律用 `## 判据` + `[测试|接口|界面|实机|人看]`，覆及用户入口与「照样要能用的」；多条件拆独立判据，解析复用权威入口（`pump.parse_brief`/`pump.scan_queue`）。
- 仅用标准库（禁 `import yaml`）；路径/主线名用 `os.path.relpath` 与 `.factory/config` 的 `FAC_BASE`，禁写死。
- 状态字段一字一义：改状态机前列全读写方，不让单字段兼担“已交活”与“审验代际”；返工第 2 轮须换层拆字段，不再原地打补丁。
