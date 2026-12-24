# 发版

1. 主线全绿，`fac health` 无“要处理”，条件兑现（`fac ready` 拦）。2. `fac trial` 过；默认行为变了须真环境用过；完整测试：`fac fulltest [--tier auto|L1|L2|L3]`（见 `references/acceptance.md`；`fac ready --beta` 走分级硬闸并拦截 `【无回执直推】`，队空时 `fac health`/`fac hook stop` 水位线告警；正式版 `fac ready` 查 HEAD VERIFIED，`FAC_NO_FULLTEST=理由` 记 `bypass.tsv`）。3. 首次公开或公开内容变了过第三道审查。4. 先升己用顺再发人，避开高峰。5. 升完核版本、日志、主线。

## 第三道审查：拿得出手吗
发出去的收不回来。先 `fac repo` 体检，“必须”改完，误报写 `.factory/repo-ok` 理由。列放行单（写清公开什么、给谁用），照 `assets/templates/brief-release.md` 派外人审一次：拿成品从头用一遍再看架构，查全。`fac ready <活名>` 放行才算；发版分支要 VERIFIED 回执，改一个字重来。

## 被拒、审出新问题、线上出事
先分权限、审核还是不合格；没改不重试、不换路；要用户点的讲一次。单子有洞：每条写哪一步该看见、为什么没看见；能机械判的补体检，不能的进审单子。线上出事先止血再取证；真实数据回放，确认会红再修。

正式版自动关已修 Issue；测试版只提醒。
