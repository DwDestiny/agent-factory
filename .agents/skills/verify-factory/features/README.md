# 功能地图

## 已写
- [派一件审查活并取回结果](dispatch-review.md)
- [选场所的说明行和排队提示](dispatch-place.md)
- [调度室：全厂一个循环按份额派活](dispatch-room.md)
- [主检出 .factory 和主线一致](factory-sync.md)（合并前·主幕僚，沙箱单活跳过）
- [fac plan：验收要不要在网页上点是二选一，没写怎么提示、放哪](plan-ui-acceptance.md)
- [远程活收尾、卡住和没派出去](remote-lifecycle.md)
- [fac accept 机器核 verdict：带这一轮令牌、体检退出码、没走到的地图行；只认同一令牌的结果](accept-verdict.md)
- [cli-health：fac health 一屏体检与 dispatch status 对齐表](cli-health.md)
- [wake-hook：Stop 叫醒守卫钩子](wake-hook.md)
- [git-guard 沙箱与 brief-check 硬拦截](prose-gates.md)
- [fac split 拆活闭环与单项目质量沉淀](project-loop.md)
- [impact 增量 CI 与 autocheck 增量验收](impact-autocheck.md)
- [eff_cache：任务书静态前缀、同项目软亲和与效率基线](eff-cache.md)
- [fac fulltest：完整测试四维核验与正式大版本硬闸](fulltest.md)
- [fac report 与 fac board：同源复盘、版本对比与五层看板](report-board.md)
- [health_score：动态健康评分与自适应并发](health-score.md)
- [fac split --graph/--check-batch：DAG 波次、热点与批次自检](split-graph.md)
- [fac repo --arch：大文件热点、共改耦合与循环依赖](repo-arch.md)
- [patrol：全机单实例跨项目自动巡检与安全自愈](patrol.md)
- [issue-report：工厂内部故障归因、强制脱敏与自动提 Issue](issue-report.md)
- [adopt：升级自动增量唤醒、拆活硬闸、体量记账与合批防抖重跑](adopt.md)
- [demo 与开源增长：30 秒零密钥试玩、多通道安装、双语发版与公开仓转化体检](demo.md)
- [ci-kit：项目内 CI 资源清单、项目专属 CI Skill 与推送前预检](ci-kit.md)
- [fac ui gate：设计冻结、令牌合规、视觉证据与成熟宿主扩展](ui-gate.md)
- [代码图谱（codegraph / spannercg）：选档降级、单调扩面与脱敏简报](codegraph.md)
- [脱敏：出门前扫描与无历史快照（sanitize）](sanitize.md)

## 以后补
- 派作者活写代码并拿回提交
- fac plan 的容量/在用/预留明细写得对不对（决定行、说明行已写）
- 需求进来先评审：作者任务书提了没评审、或不采纳的 issue 编号不派；写理由（`FAC_NO_INTAKE`）能过并进 `bypass.tsv`，`fac gates` 算得出
- `fac health` 报打开的 issue 里没进范围表（`FAC_SCOPE`，缺省 `.factory/versions.md`）需求评审表的（gh 不可用就跳过）
- fac selfcheck 本身怎么验（改动自检脚本时；成文页以后补，先照这几步做）：
  1. `./fac selfcheck --list` 核节名；新节要在 `scripts/selfcheck/common.sh` 的分片表登记，改了分片表跑 `bash -c '. scripts/selfcheck/common.sh >/dev/null 2>&1; sc_shards' | python3 scripts/selfcheck/partition.py --dir scripts/selfcheck --check`
  2. 改动节先单跑新用例，再做撤修对照：拷一份副本，撤掉改动那一段，对应用例必红；从副本恢复后必绿
  3. 整节只跑 1 遍 `./fac selfcheck --only <节名>`，记下实测耗时，同步 `common.sh` 的估时
- 场所插件的更多形态和沙箱派工
