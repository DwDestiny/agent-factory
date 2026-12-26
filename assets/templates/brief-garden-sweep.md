# 巡园（只读）：<日期>

只读，不改仓/不提交/不联网/不起智能体；产出写到 <产出>。

材料（自 <上次> 起全读）：`_tmp/factory/*/out-*/stdout.txt`；主线（`FAC_BASE`，缺省 `origin/main`）自 <上次> 以来的提交：`git log origin/main --since="<上次>"`；**线上证据**（最重要）<线上证据>；CHANGELOG；台账 <台账路径>。

1. 归入台账类或提新类（类名、错处、记录）；同异常单列。
2. 拦法又漏标“拦法失效”；对照合并列 `.agents/skills/verify-*` 地图漏写/写错；流程草归类。
3. 末尾固定三栏（无写无）：
- **升硬拦**：机械可判反复返工进 `.factory/brief-check.sh`（入队）或 `.agents/skills/verify-<项目>/ctl`（验收）。
- **进拆活**：切法/上下文陷阱整节重写进 `.agents/skills/split-<项目>/SKILL.md`（≤4 KB；能硬拦先硬拦）。
- **进验收**：漏验补已有 `.agents/skills/verify-<项目>/` 的 `features/` 或 `SKILL.md`，不另建第二套验收 skill。
4. 列最值派园丁 PR 3 件；报告≤10行。
