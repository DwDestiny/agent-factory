# 更新记录

版本号：`x.y.z` 是正式版，`x.y.z-beta.n` 是测试版。测试版用满 3 天没问题，才转正式版。修 bug 的直接发正式版。

## 0.18.0 · 2027-01-02

> 正式版（用户批准提前转，原话「同意，至于版本你自己排，不要停，一直去，只要有需求，只要有现在咱俩已经定好的需求还没做，你就一直排版发版就行了。」，跳过 3 天测试观察期）：落地三环节同标全维度体验标准与对抗评分硬闸体系（`/factory-ux`、`fac ui ux`）、根治 Issue #269 两阶段默认拒绝防线、落地巡园结构性硬闸与四路发版前体验 T01–T15 全量收口，并同步第 62 次巡园功能地图。

- **三环节同标全维度体验标准与对抗评分硬闸体系（提交 `7a51c2dd`、`0bfc8dfa`、`c11867d8`、`605e3321`、`e8905482`、`37037ece`、`e08d64f5`）**：新建 `assets/ux-standard/` 单一真源（六维 100 分制、V1–V10 一票否决、Q1–Q10 必答与通用反 AI 味清单）、`/factory-ux` 命令（`assets/commands/factory-ux.md`）与纯标准库评分核验内核 `scripts/ui/ux.py`（主桶/`plan` 桶/`trial` 桶 0 增长，第 43 片独立自检 `scripts/selfcheck/ux_gate.sh`）；贯穿**环节 1** 设计前置目标追踪契约（`goal-trace.json`）与 `fac ui gate freeze` 强闸 → **环节 2** `scripts/flow.py` 前端派工体验硬闸与审查/验收 `goal_trace_summary` 注入 → **环节 3** `scripts/fulltest.py` 成品体验对抗硬闸、`waterline_active` 自动水位线、`fulltest.tsv` 12 列 `ux_score` 与纯命令行仓 `--cli-mode` 精简模式；补齐 `fac adopt` 只读体验审计及 `fac report`/`fac board` 体验分展示。
- **根治 Issue `#269` 两阶段默认拒绝防线（PR `#276`，提交 `e08d64f5`，`Closes #269`）**：将 `scripts/fulltest.py` 的 `line_proves_pass` 升级为两阶段默认拒绝架构（第一阶段剥离闭合双否定/零错/技术良性短语并用中性字防粘连，第二阶段默认拒绝任意剩余中英文否定词素、`un*` 否定前缀、空/假执行与非退出码数值零），同步补齐平铺括号校验、双阶段零宽字符防绕过与 `scripts/selfcheck/gates2c.sh` 独立证据隔离（`新123`）。
- **结构性园丁硬闸与 CI/表单/返工治理（提交 `1734a32a`、`f215b212`、`08eb15da`、`742c8e86`）**：`.factory/brief-check.sh` 落地 `新118` 词法换层、`新97` 多节自检估时求和硬拦、`新117` 符号/默认值核对与 `ux.py` 子命令实证硬拦；校准 `scripts/selfcheck/common.sh` `wakehook` 估时；`scripts/ci_kit.py` 联动校验 `CI_WAIT_S` 与 workflow `timeout-minutes`；`.factory/evidence.sh` 清理非活目录口径与退出码明细（`新122`）；`scripts/forms.py` 拒记 `/dev/null` 并新增 `form resolve` finding 去向核销（`新124`）；`scripts/pump_rework.py` 落地返工提交数闸（`新125`）；修复 `scripts/selfcheck/codegraph.sh` 锁抖动。
- **四路发版前体验 `T01`–`T15` 全量收口与第 62 次巡园功能地图同步（PR `#277` `9fa75182`/`be223ffb`、PR `#278` `99ddc240`、PR `#279` `a740c98c`/`b5d09589`）**：`init-trace` 拒静默覆盖并增 `--force`、`.factory/design` 与 `_tmp/evidence` 软链目录逃逸全链路 fail-closed、占位 `goal-trace.json` 与 0 字节令牌/样板禁冻结、`"v": true` 严格判 `int`、严重度补「低」别名、`flow.py` 环境变量优先/头部限定无界面声明/宽地盘 fail-closed、`report.py` 异常模块不拉低均分与 Markdown HTML 转义、`pump_rework.py` 零提交返工一律拦截、`ciwait` 优先级 `FAC_CI_MIN > FAC_CI_WAIT_S > FAC_CI_WAIT > 30`、`fulltest.py` 对齐 `UI_OFF_VALUES`（`no`/`off`/`false`/`0`）/多份冲突证据禁被 verdict 救回/恢复合法正向表达/`fulltest check --cli-mode`、`.factory/brief-check.sh` 按约定形状收口 POSIX 反斜杠脱壳与无断言 `git -c`/`--config-env`/`GIT_CONFIG*`/`git config alias.*` 与 `git diff --`，并同步 6 份体验功能地图与命令文档。

## 0.17.0 · 2027-01-01

> 正式版（用户批准提前转，原话「同意，至于版本你自己排，不要停，一直去，只要有需求，只要有现在咱俩已经定好的需求还没做，你就一直排版发版就行了。」，跳过 3 天测试观察期）：整合 0.17.0-beta.1 全部 13 路 Wave 1/2 能力、社区 PR #252（版本化幂等迁移补丁与升版深度体检）、三路发版前体验 T01–T07 安全与新用户收口、根仓活叫醒死循环根治、线上 CI/引擎扫描/自动返工护栏加固与七页验收功能地图同步。感谢社区贡献者 [@Pidan0](https://github.com/Pidan0)（PR #252）。

- **整合 `0.17.0-beta.1` 全部 13 路 Wave 1/2 能力与社区 PR `#252`（提交 `140f7b05`，感谢 `@Pidan0`）**：`fac adopt --patch [--dry-run]` 幂等迁移与只读深度体检、CodeGraph 全局授权自动建库/`fac land` 满足启用条件且不领先于 `origin/$BASE` 时静默快进与非阻断 `sync-root`/`fac patrol` 非阻断增量同步/半截空壳自愈、`FAC_CROSS_FAMILY=prefer` 软提醒与硬阻塞区分、`pump_round` 收口即落盘与同轮并发满短路、点目录自动返工修复、`fac trial` 祖先链机核与 `fac receipt` 工作树校验、入队硬闸 `新115`/`新113`/`新97`/`新118` 与主桶精简；
- **三路发版前体验红队安全加固与全仓本地 `info/exclude` 软链统一防线（PR `#267`，提交 `c3a8aa70`）**：`T01` `trial_ancestors` 纯字母十六进制核验与 5 词窄白名单、`T02` `sanitize.py` 包壳夹带高熵段拦截、`T03` `codegraph._exclude_target`/`append_exclude` 全仓 5 路统一防线与静态守卫、`T04` `pump_rework` `_in_territory` 拒 `..` 穿越段；
- **根仓活 `events.pending.json` 死循环根治、新用户体验 `T05`–`T07` 与线上加固（PR `#266`，提交 `7238d6e2`、`67eedbb0`）**：`placing.path_in_use` 豁免 `rr/.factory/pump` 与 `wakes._write_pending` 兜底原子写 `"[]\n"`；`adopt.py`/`adopt_deep_audit.py`/`start.py` `T05`–`T07` 指引收口；`TEST_SKIP_RE` 收准、全仓引擎扫描拒目录、`CI_WAIT_S=3600`；
- **中英文文档与七页验收功能地图精准对齐（PR `#268`，提交 `451eed4c`、`2e1faf6f`）**：`codegraph.md`/`prose-gates.md`/`sanitize.md`/`wake-hook.md`/`dispatch-room.md`/`adopt.md`/`cli-health.md` 与中英文 `README` 对齐 `land_sync_codegraph` 真实放行条件及全部新门禁口径。

## 0.17.0-beta.1 · 2026-12-31

> 测试版：版本化幂等迁移补丁与升版深度体检、CodeGraph 全局授权自动建库与主仓自动同步及半截空壳自愈、调度韧性与软提醒兜底及点目录自动返工修复、入队硬闸与体验机核及主桶精简，共 13 路 Wave 1/2 能力。感谢社区贡献者 [@Pidan0](https://github.com/Pidan0)（PR `#252` 版本化幂等迁移补丁与升版深度体检）。

- **版本化幂等迁移补丁与升版深度体检（社区 PR `#252`，提交 `140f7b05`，感谢 `@Pidan0`）**：新增 `scripts/adopt_migrations.py` 与 `scripts/adopt_deep_audit.py`，`fac adopt --patch [--dry-run]` 支持幂等无损迁移（`.claude`/`.agent` 相对软链、`.codegraph/` 忽略、`fac factory local` 仓 `.git/info/exclude` 保护、越界/实体目录 fail-closed），同步输出只读深度体检（空转开关/缺字段、自定义引擎覆写漂移、远程场所缓存缺口）与 `fac update` 升版收尾提示。
- **CodeGraph 全局授权自动建库、主仓自动同步与半截空壳自愈（提交 `95516b9f`、`5f75c969`、`02eb1c17`）**：`scripts/codegraph.py` 抽离单一真源 `global_configured()` / `should_auto_init()` 与 `sync-root`（不存在目录退 2）；`scripts/fac` 在 `fac land` / `fac land --batch` 合入收尾先按 `FAC_CODEGRAPH=off`（含 `0`/`no`/`false`）或主仓既无 `.codegraph/` 又无 `<FAC_HOME>/codegraph-configured` 且 `FAC_CODEGRAPH_AUTO_INIT` 非真值直接 `return 0`（不快进、不起 Python）；满足启用条件且主检出干净、位于 `$BASE` 且不领先于 `origin/$BASE`（HEAD 是 `origin/$BASE` 的祖先，可被快进）时才静默快进 `origin/$BASE` 并调用非阻断 `sync-root`（脏树/非主线不动树跳过），`fac run` 尾段复用 `should_auto_init()`；`scripts/patrol.py` 按 `FAC_PATROL_CG_SYNC_S`（缺省 900 秒）对已有 `.codegraph/` 的仓做非阻断增量同步（遇锁跳过不写冷却、不触发 15s 截断建库，支持 `.git` 文件工作树）；`scripts/codegraph.py` 支持半截空壳 `.codegraph/` 补 `init` 自愈而 `database is locked` 绝不误重建；`scripts/impact_chains.py` 同步校验 `synced` 早退口径。
- **调度韧性、软提醒兜底与点目录自动返工修复（提交 `6115ef3e`、`1391f971`、`875d5fd3`、`40b88f57`）**：`scripts/quota.py` 在 `FAC_CROSS_FAMILY=prefer` 下区分 `near`/`quota85` 软提醒与硬阻塞、避免误拦同家兜底；`scripts/dispatch.py` 与 `scripts/pump_rework.py` 对 `FAC_DISPATCH_STEP_MAX`/`FAC_AUTO_REWORK` 越界钳位往 stderr 提示；`scripts/pump.py` 补齐手写审验单反查作者家族、悬置无 rc 的 CI 自动收口与空 stdout 结论兜底，并在 `pump_round` 收口阶段即落盘 `save_state()` 及按轮记忆同家账号并发满短路（不误伤点名场所/本机活）；`scripts/pump_rework.py` 剥离字面 `./` 修复 `.factory/`/`.agents/` 点目录被护栏②误报越界。
- **入队硬闸、体验机核、主桶精简与双平台自检校准（提交 `fd0711f8`、`7a437463`、`25be47f8`、`d7860ba5`、`ceda1ff3`）**：`scripts/fac` 修复 `fac trial` 提交祖先链机核（同步 `references/trial.md`）与 `fac receipt` 先核工作树存在性；`scripts/forms.py` 清理散文结论残余 `**`、`scripts/start.py` 调整非 JSON 老界面仓提示顺位、`scripts/sanitize.py` 收紧包壳全大写占位低熵判定；`.factory/brief-check.sh` 补齐 `新115`/`新113`/`新97` 与 `新118`，收紧 `fac add` 对 `[测试]`/`[接口]` 判据中无断言恒退 0 的 `git status` 与不带 `--exit-code`/`--quiet` 的 `git diff` 的入队硬拦截（真断言与 `[人看]`/`[界面]`/`[实机]` 照常放行）；主桶零信息损失精简至 `36,797 B`，校准 `scripts/selfcheck/common.sh` 分片估时并修复 `scripts/selfcheck/ci.sh` 将 `__pycache__` 目录误判为可执行脚本的故障。

## 0.16.0 · 2026-12-30

> 正式版（用户批准提前转，原话「直接发正式吧」，跳过 3 天测试观察期）：整合 0.16.0-beta.1 全部能力、社区 PR #251（#250 enginefault 逐行故障判定与边界加固）、社区 PR #254（远程 rsh_t stdin base64 传输与依赖 PATH 对齐，PR #258）及三路发版前体验 T01–T08 安全与门禁收口。感谢社区贡献者 [@Pidan0](https://github.com/Pidan0)（PR #251 修复 #250、PR #254 经 PR #258 整合）。

- **整合 0.16.0-beta.1 全部 13 路 Wave 1/2 能力**：`#199` 三层决策边界与 `FAC_DISPATCH_STEP_MAX=3` 单拍多发、默认 2 轮五道硬护栏自动返工 `FAC_AUTO_REWORK=2` 及 Wave-0 契约并行引导；远程打工机 CodeGraph 共享缓存与白名单 `FAC_REMOTE_SKILLS` 脱敏同步；HTTP 402 钱包/余额计费分流与 `#224` 免费引擎同日限流降居及 `quota_hold` 真实引擎记账；第二阶段速度平手裁决 `role_speed_tiebreak` 与单点场所避让 `place_fault_avoid`；`#225` 远端递归子目录 lockfile 与 Node 主版本探测切换；`#226` 老界面仓 `fac accept` 不误降级与抓图注入、`skill_links_check` 接入 `fac ready`/`scripts/release`；`#227` 散文括号结论与瞬态放不下不停泵；`#232` Tier 2 本机 `codegraph` 建库与独立超时；`#238` `scripts/fulltest.py` 的 `line_proves_pass` 精准修复；`fac stop` 清理 `quota-wait`。
- **社区 PR #251 / Issue #250（合入提交 `58152654`，感谢 `@Pidan0`）**：`scripts/enginefault.py` 改为逐行/块语义判定，根治正常 Nginx `try_files /$1 =404;` 与代码/单测输出误封引擎 24h，并补齐 Cloudflare `Report-To`/`Location` 404 响应头顺序、Anthropic 单行/多行 pretty JSON `not_found_error`、线性围栏清洗与有界正则消除 200KB ReDoS、孤立缩进 JSON 状态属性防误封与 `client.go:142:` 报错保留。
- **社区 PR #254（经 PR #258 整合，合入提交 `daeb97fc`，感谢 `@Pidan0`）**：`scripts/drivers/remote.sh` 的 `rsh_t()` 改为经 stdin 传 base64 并在外层套 `sh -c '...'`（仅 102 B 命令行，彻底避开 Linux 128 KB 单参数上限且兼容 `csh`/`tcsh`/`fish` 登录 shell）；`remote_deps_apply prepare` 对齐 `fac_path cli` 补齐非交互 SSH 的 `PATH`；统一 `remote_node_select`/`deps_script_body`/`tools_resolve` 重复斜杠归一化及根/家目录/相对路径纵深守卫。
- **三路发版前体验 T01–T08 收口**（`v016-trial-runtime-fix` 提交 `080c08d0` 与 `v016-trial-gates-fix` PR `#257` 提交 `31d650df`）：`skill_links_check` 补目录级缺失/断链/仓外绝对软链 fail-closed；`scripts/fulltest.py` `line_proves_pass` 剥 ANSI 色码并严拦 `exit code 1`、同行终结否定词（`NOT_VERIFIED`/`INCONCLUSIVE`/`BLOCKED`/`判不了`）、`not passed`、零分子分数及前导零/`zero passed`；`scripts/pump_rework.py` 护栏①对空/半坏/无明确 `FAIL` 的 `plan` fail-closed、护栏②拦正文「阻断」、护栏③防空/伪造 `fail_sig` 绕过、护栏④整文件逐行识别长多行断言改写与测试函数早退 `return` 并词界识别 `skip`；`scripts/engines/engine-classify.py` 兼容非 dict state 文件并在 `rc=0` 拦截完工行防 402 示例误熔断；`scripts/quota.py` 排除上游故障等非额度冷却不计入免费日限流；`scripts/remote_deps.py` 跳过 `.venv`/`venv`/`.tox`/`.mypy_cache`；`fac repo`/`fac agents`/`scripts/start.py` M2 输出绝对路径与直白 0 工人提示。

## 0.16.0-beta.1 · 2026-12-29

> 测试版：三层决策边界与默认 2 轮护栏自动返工、单拍多发与长链 Wave-0 契约引导、远程打工机 CodeGraph 与白名单全局 Skill 脱敏同步、HTTP 402 计费故障独立冷却与免费引擎同日限流降居、#188 第二阶段平手裁决与单点场所避让、远程子目录依赖与 Node 主版本切换、Tier 2 本机建库与表单/门禁/fulltest 精准修复（13 路切片）。

- **三层决策边界、单拍多发与默认 2 轮护栏自动返工（`#199`，PR `#248`）**：`SKILL.md` 与 `assets/examples/decision-boundaries.md` 明确「工厂服务/脚本、主幕僚 AI、用户本人」三层边界；`scripts/dispatch.py` 新增 `FAC_DISPATCH_STEP_MAX=3`（1..8）单拍多发并将 `health_score.py` 纳入 `WATCHED_FILES`；`scripts/pump_rework.py` 与 `scripts/pump.py` 默认开启 `FAC_AUTO_REWORK=2`（0|1|2，设 0 关闭）加 5 道硬护栏（拒 `block=True`/阻断、`fail_sig` 只哈希 FAIL 步、审计无条件直写 `.factory/pump/events.jsonl`、全分支区间 `before_head..HEAD` 禁止删改断言或新增 skip/xfail、连续满 2 轮升级主控 AI）；`scripts/flow.py` 对 ≥3 步串行链输出 Wave-0 契约并行引导并链接 `assets/examples/split-parallel-contracts.md`。
- **远程打工机 CodeGraph 与白名单全局技能脱敏同步（PR `#247`、`#246`）**：`scripts/places.py` 探测远端 `codegraph` 版本，`scripts/drivers/remote.sh` 按 `FAC_REMOTE_CODEGRAPH=auto|off` 在远端 `~/fac/codegraph/<repo_key>` 维护共享缓存并向工作树隔离拷贝（缺 CLI/超时无感降级）；新增 `scripts/skill_sync.py` 按本机显式白名单 `FAC_REMOTE_SKILLS` 脱敏同步全局技能到工作树只读技能目录（即 `_ref` 下的 `skills` 子目录，硬拒 `lark-*`/`wecomcli-*`/隐藏文件/`.env*`/超 256KB/二进制/逃逸软链，走 `info/exclude` 零脏树与封闭 `sanitize` 复扫，配置见 `assets/examples/remote-skills.md`）。
- **多仓调度、计费分流与 `#188` 第二阶段（`#224`、`#227`、`#188`，PR `#241`、`#244`、`#246`）**：HTTP 402 钱包/余额不足通过 `scripts/engines/engine-classify.py` 四层结构化解析与 `scripts/engines/engine-relay.py` 分流进 `scripts/enginefault.py` 30 分钟上游故障冷却（不再污染免费日额度冷却）；免费引擎同一 UTC 日连撞限流达到 `FAC_FREE_DAY_TRIP` 降居健康订阅之后，且包装引擎各记各的；`scripts/health_score.py` 新增同角色 24h 净耗时平手裁决 `role_speed_tiebreak`（健康分差 `< 8` 锚定传递带）与独立 6h 滑窗单点 `(engine, host)` 故障避让 `place_fault_avoid`；瞬态放不下不再停泵、`stuck_key` 去掉实时负载数字防刷屏、`quota_hold` 记真实选中引擎、`scripts/brief_context.py` 补复审摘录与 `fac accept` 自动注入 `fac ui shots` 命令；`scripts/stop_job.py` 让 `fac stop` 同步清理 `quota-wait` 睡眠进程并兼容 7 列旧格式。
- **远程依赖、CodeGraph 建库、表单/门禁与 `fulltest` 精准修复（`#225`、`#226`、`#227`、`#232`、`#238`，PR `#241`、`#243`、`#247`）**：`scripts/remote_deps.py` 与 `scripts/drivers/remote.sh` 递归扫描子目录 lockfile 并按 `FAC_NODE_MIN`/`.nvmrc`/`package.json` 探测切换远程 Node 主版本；`scripts/codegraph.py` 放行 Tier 2 降级本机 `codegraph` 建库、新增独立首次建库超时 `FAC_CODEGRAPH_INIT_TIMEOUT_S`（默认 300s）并严拒 `/proc` 动态 cwd 语义路径；`scripts/forms.py` 识别散文括号/标点附注结论并强制未派出/无表落 `valid=false`；老界面仓 `fac accept` 新增 `uigate_accept_strict` 保留 `VERIFIED` 并提示迁移（`scripts/start.py --json` 提示走 stderr 保持纯 JSON），泛化 `skill_links` 并把 `skill_links_check` 接入 `fac ready` 与 `scripts/release` 硬闸，补齐 `.agent/skills/split-factory` 软链与 `fac health --drop` / `fac trial` / `scripts/install.mjs` 提示优化；`scripts/fulltest.py` 修复 `line_proves_pass` 对零错误/空错误数组、中文场景短语、`核验通过`/`EXIT:0` 的误判，并严格拦截零通过与 `不是`/`并非`/`EXIT:1` 否定前缀。

## 0.15.0 · 2026-12-28

> 正式版（用户批准提前转，原话「直接推一个正式版把」「别等了，塞进去加紧发版吧」，跳过 3 天测试观察期）：整合 0.15.0-beta.1 ～ 0.15.0-beta.3 全部能力、本机全局一次授权 CodeGraph 配置、默认异族优先不空等审验调度（FAC_CROSS_FAMILY=prefer|strict）及三路发版前体验安全收口。感谢社区贡献者 [@Pidan0](https://github.com/Pidan0)（PR #189、#190、#191、#192 与 #71）。

- **审验默认异族优先不空等（`FAC_CROSS_FAMILY=prefer|strict`，PR `#235`）**：异族立即可用优先派异族，冷却/停派/并发满/近限流/试跑锁/放不下时 0 秒启用同家独立新会话并标「同家验收」（点名审验 `#200` 与高风险合并用户原话红线不变，`FAC_CROSS_FAMILY=strict` 可按项目/全局切回严格等待）；修复 `fac accept` 同家替补跳过并发满与额度停派引擎。
- **可选代码知识图谱（`codegraph` v1.6.7 + `spannercg`）与本机全局一次授权引导**：三级画像选档平滑降级、worktree 索引隔离与同步后新鲜度简报（默认超时 10s）、增量 CI 与 L1→L2/L3 单调扩面、`fac split --graph` 符号耦合预警、脱敏 ≤45 行调用链简报（静态前缀 SHA256 恒等、主桶 0 增长）；新增 `fac start --setup-codegraph` / `--decline-codegraph` 与 `install.mjs` 全局一次授权配置（写 `<FAC_HOME>/codegraph-configured` 并强制 `bin:` 绝对路径校验）。
- **拆活硬闸、健康度守卫与升版对齐（感谢 `@Pidan0`，PR `#189`～`#192`，关 `#181`、`#187`，并落地 Issue 188 第一层守卫（线上已关闭，后续分层排入 0.16））**；
- **开放控制协议 `#150` Phase 2**（`fac proto --unix` 多连接 UDS 与 `--http` 环回 Token/Origin 校验 SSE）；
- **GitHub 私有中转仓与新手强引导（PR `#71` 及 Issue 194 第一阶段新手强引导与工作树三档审计（线上已关闭，后续分层排入 0.16））**（1 项目 = 1 主控会话、`fac start --status`、`fac tidy` 三档工作树审计）；
- **远端通道/配额韧性与双平台 CI 治理**（SSH mux 自愈、免费阶梯冷却与原子单飞、等额度重探异家、远端 CI 失败摘录、审验上下文摘要、单源 `skip_check.py`、巡检安全统计去噪、`.agent/skills/verify-factory` 软链、`pstep`/`pump` 拆分与 `portability.py` heredoc 拦截）；
- **三路发版前体验安全收口（`v015-trial-cg-sec`，PR `#236`）**：`<FAC_HOME>/codegraph-configured` 的 `bin:` 强制绝对路径防相对路径执行，细化已有 `.codegraph` 跳过提示。

## 0.15.0-beta.3 · 2026-12-28

> 测试版：CodeGraph 真实 CLI 契约对齐与显式安装确认、免费引擎单飞占位与巡检安全统计去噪、远端 CI 失败摘录与沙箱上下文补齐，以及验证单源化、桶余量治理与双平台自检提速。

- **CodeGraph 真实 CLI 对齐与显式安装确认（PR `#229`）**：
  - `scripts/codegraph.py` 与 `scripts/codegraph_brief.py` 对齐真实 `colbymchenry/codegraph` v1.6.7 契约（`status --json` 识别 `pendingChanges`/`worktreeMismatch`/`rebuildInProgress`/`index.state`、`ensure_worktree_index` 首次建库先走 `codegraph init -y --local-only`、`affected --stdin` 改喂逐行相对路径并合并 `affectedTests`、`impact` 查文件按 `-f <path> --json <basename>` 还原 `definitions[].edges` 节点 ID、`cycles --json` 接受检出环依赖的退出码 `1` 与合法 JSON），同步补齐 `scripts/selfcheck/codegraph.sh`、`scripts/selfcheck/flow.sh` 离线回归与 `assets/examples/codegraph-setup.md` 安装命令；
  - 消除 CodeGraph 静默降级：`scripts/install.mjs` 新增未装 CLI 时的交互 `[y/N]` 确认与非交互双语安装说明、`scripts/start.py` 与 `references/start.md` 在 `fac start`/`--status`/`--json` 输出 `codegraph_prompt`（交互三选一支持立即安装或写入 `<FAC_HOME>/codegraph-declined` 免打扰，非交互/AI 主控打印 `【可选增强待确认】`）、`scripts/fac` 的 `fac health`/`--json` 同步非阻断提示，并在 `scripts/selfcheck/install.sh` 与 `scripts/selfcheck/cli_health.sh` 补离线正反向回归。
- **远端 CI 诊断、沙箱上下文、调度与巡检去噪（PR `#220`、`#221`、`#223`、`#229`）**：
  - `scripts/pump.py` 新增 `ci_extract_failure_excerpt()`（`CI_TAIL_LINES=30`，统一 `_GHA_PREFIX_RE`）：远端 CI 失败日志优先保留 `没过 `、`没过:`、`-- ac ... --`、`##[error]`、Traceback 与异常行，排除 `过 ` 与 `0 failed` 误匹配，多作业轮转分桶并附截断提示，短日志（`<= CI_LOG_LINES`）完整保留；同步清理 `scripts/selfcheck/autocheck.sh` 绿测标题里的字面错误注解避免 GitHub Actions 误挂红叉；
  - `scripts/pump.py` 新增 `brief_task_summary()`：派生审验与返工任务书（`gen_brief()` / `write_rework()`）时自动内嵌脱敏后的作者任务摘要（起因/要做）与未过步骤的审查/验收结论，远程无 `_tmp/factory` 沙箱不再缺上下文；
  - `scripts/patrol.py` 的 `_security_burst_count` 去掉文件名通配词 `"gate"`（不再误扫 `scripts/fac` 写出的全新检出测试日志 `gate-*.log` 与 `ui-gate*.log`），且对 `.tsv`（如 `blocked.tsv`）仅核对闸门列与附加说明列、不核对第 3 列作业/分支名，消除正常合入后触发假 `security_burst` 与 `巡检阻塞` 叫醒（同步补齐 `scripts/selfcheck/dloop.sh` 正反向回归与 `.agents/skills/verify-factory/features/patrol.md` 口径）。
  - `scripts/quota.py` 与 `scripts/pump.py` 修复免费引擎 `solo-trial` 三重自锁：`try_start` 中 `max_n` 前移至选人前且未落地退出时通过 `release_free_solo()` 释放己方占位；`_free_trial_succeeded_since()` 跨项目共享 `<FAC_HOME>/free-streak/<eng>.ok`（`note_free_solo_ok()` 忽略 `start-m2` 探针）；全员受阻存在短 `solo` 候选时不误回退长冷却引擎（`WAIT_STALL_KINDS` 纳入 `"solo"`），并在 `scripts/selfcheck/pick.sh` 补 3 组回归。
- **验证单源化、常设规则口径与桶余量治理（PR `#220`、`#221`）**：
  - 新增纯标准库单一真源 `scripts/skip_check.py`，统一承接 `scripts/fac` 的 `hold_skips()` 与 `.agents/skills/verify-factory/ctl` 的 `check-skip`，消除双份跳过项核对漂移并在 `scripts/selfcheck/gates2b.sh` 补齐正反向回归；
  - 统一 `assets/templates/header.md`、`scripts/engines/safety-header.md`、`assets/craft/test.md` 与 `assets/templates/brief-author.md` 的测试范围口径（工人按任务书判据跑对应范围 1 遍，全量回归留给 CI）；
  - 零信息损失精简 `references/plan/*.md` 与 `assets/templates/plan/*.md`（`plan` 桶 `15,959 B → 14,784 B`，净缩减 `1,175 B`，距 `16,000 B` 上限余量 `1,216 B`），并在 `.factory/brief-check.sh` 抽离 `_territory_buckets()` 统一主桶与 `plan` 桶分类、新增 `plan` 桶 `<500 B` 余量预警、在 `scripts/selfcheck/cli_health.sh` 补齐主桶非空转实测夹具。
- **双平台 CI 提速、自检去抖与验证地图对齐（PR `#220`、`#221`、`#222`、`#223`）**：
  - 将慢分片 `scripts/selfcheck/pstep.sh`（76 项断言）拆为 `scripts/selfcheck/pstep.sh`（24 项）与 `scripts/selfcheck/pstep_b.sh`（52 项，公共无断言夹具抽入 `scripts/selfcheck/pstep_lib.sh` 并在 `scripts/selfcheck/partition.py` 列入 `INTERNAL`、`scripts/selfcheck/common.sh` 登记第 41 片），显著压缩 macOS CI 单片耗时；`scripts/selfcheck/cli_health.sh` 与 `scripts/selfcheck/pstep_b.sh` 改为动态读取 `common.sh` 估时，消除字面估时硬编码脆断；
  - 修复 `scripts/selfcheck/ci.sh` 三处 `watch` 用例在慢机 macOS 上的竞态抖动，以及 `scripts/selfcheck/text.sh` `root_ok()` 在非 git 目录（如源码压缩包）误报只读参考目录已跟踪的问题；
  - 同步修正 `.agents/skills/verify-factory/features/` 下 12 份功能地图的夹具操作与口径细节（含 `fulltest` r11 与巡园 #43/#44 发现项）。

## 0.15.0-beta.2 · 2026-12-27

> 测试版：远程通道与配额调度韧性、审验回执与 CI 归档稳定化、跨平台门禁与巡园基建加固，以及主桶零信息损失瘦身。

- **远程通道与配额调度韧性（PR `#208`、`#210`、`#212`、`#216`）**：
  - `scripts/drivers/remote.sh` 与 `scripts/places.py` 补齐 SSH ControlMaster 本机复用套接字故障自愈：受控清理死套接字，仅在 `rc=255` 且命中本机 mux 报错时最多重试 1 次，非 mux 错误绝不重跑；`stage_failure_verdict` 对此类故障返回不冷却，豁免远端场所 600 秒误冷却；
  - `scripts/engines/opencode-run.py` 与 `scripts/quota.py` 将免费额度（如 OpenCode）改为按 UTC 当日阶梯冷却（默认 `1h → 3h → 6h`，`FAC_OPENCODE_FREE_BACKOFF_S` 可配，超出档数按最后一档）并把阶梯计数迁至 `$FAC_HOME/free-streak/`（显式排除 `*.free-streak`/`*.solo-trial` 防幽灵工人）；解冻后首件无论迟到多久都走无时限同步原子占位单飞，并发后续活改派健康异家；
  - `scripts/fac` 与 `scripts/pump.py` 在等额度期间按 `FAC_QUOTA_ALT_CHECK_S`（默认 60 秒）定时重探异家恢复，一旦可用立即清理登记、零惩罚交回泵改派（单件 `quota_switch` 最多 1 次防乒乓）；验收路径早退 `75` 不写 `INCONCLUSIVE` 台账；
  - `scripts/dispatch.py` 与 `scripts/placing.py` 为 `scripts/fac held-recover` 引入按轮分隔标记（`HELD_ATTEMPT_MARK`），按单轮尝试切出最近一次拉回输出，准确结案无头僵尸保留租约，不再被旧拉回日志拖死。
- **审验回执、CI 归档与全量自检稳定化（PR `#208`、`#209`、`#212`、`#214`、`#216`）**：
  - `scripts/forms.py` 与 `scripts/audit.py` 收口 0 字节/空白输出强制 `BLOCKED`、审查步骤含 `[阻断]`/`[中]` 禁交 `PASS` 的审验互核、`form check` 同树同命令复用（引用 `_tmp/` 路径时不盲目复用）及过程打分抽样去噪（跳过 `rc=73/75/76/124`、配额耗尽与双空轮次）；
  - `scripts/hook.py` 对合批持锁窗口改用非阻塞共享锁探测（`LOCK_SH | LOCK_NB`），仅在锁被独占时判定合批中，`EACCES`/软链接/不可读一律 fail-closed，避免 `fac land` 等待期 Stop 钩子误拦并同步「合批中」状态；
  - `scripts/fulltest.py` 写入只读参考副本前通过本地 `info/exclude` 保持零脏树，远端无 `_tmp/factory` 沙箱时自动回退核对同提交参考副本；
  - `scripts/pump.py` 与自检分片收口 6 件原子 CI 归档及按路径边界重写 `out-ci/ci.log`/`check.log` 指针（不误改 `.bak`）、修复 `FAC_AUTO_REWORK` 解析与收活重置逻辑、对超过宽限的空队列目录安全清理（含 `meta.json` 等非空目录静默跳过），并将 `pump.sh` 拆为两片（`pump.sh` + `pump_b.sh`）提速双平台 CI；
  - `.agents/skills/verify-factory/ctl` 新增只读 `check-skip` 交叉核对跳过项与本次改动文件（缺 verdict/非 git/无效基准 fail-closed），并同步对齐 7 页验证功能地图口径。
- **跨平台门禁、巡园基建与主桶瘦身（PR `#209`、`#210`、`#217`）**：
  - `scripts/portability.py` 新增 `heredoc-cmdsub-quote` 规则，拦截 `$( ... <<TAG ... )` 中会触发 macOS bash 3.2 报错的 `\'`、奇数单引号与 `${{`，并在 heredoc 与括号深度扫描中严格排除 `<<<` here-string 防吞行与误报；
  - 落地零泄露本机脱敏线上证据脚本 `.factory/evidence.sh`（含全机跨项目最久保留占用与本项目占用统计）、强化 `.factory/brief-check.sh` 入队检查与提醒规则（共享目录写入方/旁支文件、慢自检节预警、`DEFAULT_SPLIT_MAX_LINES` 核对等），并修齐 `scripts/orphans.py` 缺参数退 2、`fac ci`/`fac repo`/`fac swept`/`fac health` 边界与 `scripts/report.py` 冷却兜底过滤（排除 `*.solo-trial` 与 `*.free-streak`）；
  - 主桶与 `trial` 副桶零信息损失瘦身（主桶 `37,976 B → 36,872 B`，释放 `1,104 B`，余量扩至 `1,128 B`；`trial` 副桶降至 `3,012 B`），同步更新 `.agents/skills/split-factory/SKILL.md`。

## 0.15.0-beta.1 · 2026-12-26

> 测试版：可选代码知识图谱集成、拆活硬闸与健康度守卫、开放控制协议 Phase 2 传输、GitHub 私有中转仓与新手引导、官网与巡厂门禁加固。感谢社区贡献者 [@Pidan0](https://github.com/Pidan0)（PR `#189`、`#190`、`#191`、`#192` 与 PR `#71` GitHub 中转设计）。

- **可选代码知识图谱集成（`codegraph` + `spannercg`）**：新增统一纯标准库 Provider（`FAC_CODEGRAPH=auto|codegraph|spannercg|off`），按项目画像三级平滑降级、零依赖不阻断；worktree 隔离增量同步并通过 `info/exclude` 保持零脏状态；未覆盖语言 Fail-Closed；`impact.py` 增量 CI 采用单调 `∪` 并集，并接入 `#157` L1→L2/L3 入边反证升档；`fac split --graph` 给出 1 跳隐性符号耦合预警；`fac repo --graph`/`--graph-status`/`--graph-init` 支持体检与环依赖去重；面向沙箱输出脱敏 ≤45 行调用链简报（静态前缀 SHA256 恒等，主桶净增 `0 B`），并新增第 39 片离线自检 `codegraph.sh`。
- **拆活硬闸、健康度守卫与升版对齐（感谢 `@Pidan0`，PR `#189`、`#190`、`#191`、`#192`，关 `#181`、`#187`、`#188`）**：设计岗纳入拆活硬闸并支持 `FAC_SPLIT_ALLOW_BYPASS=off`；收工脏文件与实改体量硬闸生效，返工体量去重计账；`FAC_PREFER` 接入健康分落差与分角色有效率让路守卫；`fac adopt --done` 缺口退 2 拦截并补齐 `fac update` 升版对齐汇总、`fac commands` Gemini 兼容；`codex`/`agy` `--probe` 探活与远程路径兜底生效。
- **开放控制协议 `#150` Phase 2**：`fac proto` 扩展本地 Unix 域套接字（`--unix`）与带 Bearer Token 及 Origin 校验的环回 HTTP JSON-RPC + SSE 传输（`scripts/proto_transport.py`），并完成 macOS 安全覆盖与多实例隔离加固。
- **GitHub 私有中转仓与新手引导（PR `#71` 整合、`#194`）**：补齐私有中转仓默认分支、自动识别入口、`install.mjs` 首次安装 `gh` 权限引导与全协议脱敏；补齐「1 个项目 = 1 个主控会话持续迭代、不手建工作树」强引导、`fac start --status` 只读模式、4 步进度导航、子工作树/重复克隆预警与 `fac tidy` 三档只读工作树审计（含活跃进程占用保护）。
- **官网与巡厂门禁加固（`#200` 及巡厂热修项）**：官网精修 M-02/M-03/M-04/M-05、1200×630 社媒图与零 Cookie Cloudflare Web Analytics；修复 `#200` 审验换家硬排除作者家族、`portability.py` 拦截 GNU 单行 `sed i/a/c`（含真 macOS BSD `/usr/bin/sed` 实跑回归）、`sanitize.py` 遵循 git 忽略与未跟踪 `_tmp`（根扫描提速至 ~1.4s）及 `--all` 扫 `.git/config` + `remote.sh` 传输双防、`wakes.py` 单例聚合「该合一批」去重、`stop_job` 停 `inflight` `-ci`、`scripts/release` 按发版分支筛选贡献者墙、`fulltest.py` 豁免 `.factory/versions.md` 水位线、`receiptid.py` 放行 `SKILL.md` 单行版本头、`fac ready` 读当前工作树版本、`fac health --drop` 清理已毁 `wt-acc-*` 以及 `scripts/ui/` 非界面脚本识别。

## 0.14.1 · 2026-12-26

> 正式热修版（从 `v0.14.0` 主线 `main` 开 `hotfix` 分支修复 2 个线上边界缺陷：`#197`、`#196`，不携带 `beta` 未转正功能）。

- **返工显式带理由改派新引擎不再被覆盖回原引擎，且上轮 `ENV` 自动优先换家（`#197`，`scripts/pump.py`、`scripts/selfcheck/pick.sh`）**：
  - 修复函数 `choose_engine` 中 `orig = ae` 漏缩进导致的无条件覆写漏洞：返工任务书显式写明 `引擎：<新引擎> <理由>` 时严格尊重改派，不再覆盖回原引擎；同时限制 `rework_return_reason(reason)` 仅在未改派异引擎时生效，避免理由含「原引擎/返工」字样误触发返工回派；
  - 新增 `_prev_author_env`（校验 `round` 一致性与 `forms.result_status == (0, "ENV")`）：未显式点名且原作者上轮报 `ENV` 时，经 `alt_excl` 优先切异家健康引擎，单引擎独苗场景安全回退原引擎不死锁。
- **界面遮挡量数补齐滚动容器裁剪、同层绘制序、元素去重键与装饰 SVG 粗描边识别（`#196`，`scripts/ui/measure.js`、`scripts/selfcheck/uimeasure.sh`）**：
  - 泛化 `visibleRect` 对 `painted` 背景块与 `click` 可点元素同样沿祖先包含块链裁剪 `overflow: auto/hidden/clip/scroll`，根治移动端三段式 flex 滚动列表已滚出可视区卡片误报 100% 遮挡卡点；
  - 新增 `paintsBehind` 按真实 CSS stacking context 与同层文档序判定绘制前后（消除遮挡方向反报），并对透明 `aria-hidden` + `pointer-events: none` 线框 `<svg>` 精准豁免，同时保留实心填充与不透明粗描边（`stroke-width >= 8px`）覆盖拦截；
  - 修复 `seen` 去重键把 DOM 节点直接字符串化为 `[object HTMLDivElement]` 导致同标签组合后续真遮挡被吞掉的历史缺陷，改为 `Map` 节点数字 ID 去重并补齐 5 处 `sed` 负向回归。

## 0.14.0 · 2026-12-25

> 正式版（用户批准提前转，原话「没必要」让 0.14.0-beta.5 观察满 3 天）：整合 0.14.0-beta.1 ～ 0.14.0-beta.5 全部能力、修复与三路发版前体验 T01–T05 安全边界收口（Issue `#151`、`#154`、`#157`、`#158`、`#161`、`#162`、`#163`、`#164`、`#165`、`#171`、`#172`）。

- **开放控制协议 `fac proto`（Issue 150 Phase 1 MVP，YCP v1）**：纯标准库 JSON-RPC 2.0 传输内核（`scripts/proto.py`）、`factory.*` 10 项能力域与 `StateHub` 增量事件枢纽（`scripts/proto_factory.py`）、工人三元组与本机配置原子落盘（`scripts/proto_store.py`），配 64 行纯标准库参考客户端 `assets/examples/proto_client.py` 与独立自检片 `scripts/selfcheck/proto.sh`；Phase 2（本地套接字与本机 HTTP 传输）顺延至 `0.15.0` 继续推进，不随本版收口；
- **L1/L2/L3 分级影响面与验收发版漏斗封口（Issue `#157`、`#172`）**：`scripts/impact_chains.py` 分级链路影响面与跨仓契约联动，`fac fulltest --tier auto|L1|L2|L3` 生成机器唯一真源 `must-walk.json`，`fac accept` 机核必走清单、未走全直接降级 `INCONCLUSIVE`，`fac ready --beta` 接入分级硬闸，`fac health`/`fac hook stop` 共用 `waterline_active` 审计无回执直推；随发版前体验 T01–T03 收口：机械断言的证据正文与 `verdict` 行统一走 `line_proves_pass`（否定优先，正向只认机器记录与词边界状态词），`must-walk.json` 被删、空 `maps` 或档位非法一律 fail-closed，非 git 目录跑 `gate`/`status` 明说原因并退 2；
- **双轨界面《什么是优雅》审美验收与零误杀机械护栏（Issue `#158`）**：`assets/design-team/ui-critic.md` 升级为 6 条优雅标准与 Page/App 双标，脚本（`measure.js`/`gate.py`）只拦客观硬故障、零误杀，强审美模型一次终审，盲比改为按需触发；
- **效率优先派工与调度门禁止血（Issue `#154`、`#161`、`#162`、`#163`、`#164`、`#165`、`#171`）**：85% 额度只警示并在同档降权（95%/100% 照旧硬停），`FAC_PICK_MODE=efficiency|cost` 默认效率优先，按量严格垫底；429 周/月/日长窗口耗尽立刻写冷却并退出 `75`，上游故障与短冷却只等不挂；Stop 钩子按主管会话归属隔离旁观会话（`fac hook claim`）；`fac stop --drop` 把取消的检查步标 `DROPPED`、不再误判可以合，自动 WIP 与截断尾巴算未交卷、不进三路审验；
- **开工、兼容与发版自动化（Issue `#151`）**：成熟仓库新克隆免重跑 P6 并修复试跑死锁，OpenCode v2.6+ 自动适配，已合工作树与超大日志安全自动清理，GitHub Actions npm Trusted Publishing OIDC 零密钥自动发包，`0.14.0` 老项目开工硬拦截（`LEGACY_BLOCK_FROM`）正式生效；
- **发版前体验 T04–T05 收口**：本机 CLI 封禁（`YCP_BLOCKED_HARNESSES`/`FAC_BLOCKED_CLIS`）的路径条目归一到去掉目录的名字与解开软链后的真名，软链别名绕不过；`fac start` P1 识别 `_tmp/` 已被 Git 追踪并给出 `git rm -r --cached _tmp` 解绑命令。

## 0.14.0-beta.5 · 2026-12-24

> 测试版：审美验收方法论与脚本护栏、分级链路影响面引擎、L1/L2/L3 分级成品验与验收发版漏斗封口、效率优先派工改造，以及从 `main` 合回的 `0.13.2` 正式热修（Issue `#157`、`#158`、`#172`；PR `#178`、`#179`、`#180`、`#182`、`#183`）。

- **审美验收方法论与零误杀脚本护栏（Issue `#158`，PR `#179`）**：建立《什么是优雅》UI/UX 验收体系，明确脚本机械硬护栏与主观品味评审的边界、Page/App 双标，以及强模型盲评与终审分工；
- **分级链路影响面引擎与 `ready.tsv` 残留清理（Issue `#157` Wave 1、`#172`，PR `#178`）**：新增 `scripts/impact_chains.py`（L1/L2/L3 分级链路与跨仓契约联动，预留 `0.15` 图谱 `extra_signals` 与 `"graph"` 两个零膨胀前向接缝）；非分支任务不再写 `ready.tsv`，`prune_ready` 自动清理历史非分支/短验收残留；
- **L1/L2/L3 分级成品验与验收发版漏斗封口（Issue `#157` Wave 2A/2B，PR `#180`、`#183`）**：`fac fulltest --tier auto|L1|L2|L3` 生成机器唯一真源 `must-walk.json` 并记录档位；`fac accept` 机核必走清单覆盖率，未走全直接降级 `INCONCLUSIVE`；`fac ready --beta` 接入 `gate --tier auto` 分级硬闸，正式版严核档位并拒绝 `<8` 列残缺与畸形档位行；`fac health` 与 `fac hook stop` 共用 `waterline_active` 单真源审计无回执直推（`【无回执直推】`），保留工人 linked worktree 的 Stop 放行豁免并支持 `--separate-git-dir` 仓库；
- **效率优先派工改造（PR `#182`）**：`85%`（`FAC_QUOTA_WARN_PCT`）改为「警示 + 同档降权」不再硬停派（`95%`/`100%` 照旧硬停）；新增 `FAC_PICK_MODE=efficiency|cost`（默认 `efficiency`）与分角色（`author`/`judge`）24h 滑窗有效率底线、大作者切片（`>300` 行）与免费原作者返工自动升给健康订阅、`按量` 严格垫底；纯滑窗尾部突发检测（`TAIL_RUNS=8`）与限流阶梯回弹（`1→2→3→6`）；
- **同步包含从 `main` 合回的 `0.13.2` 正式热修**：官网绝对 URL 分享卡片、通用无版本号预览图与中英文 `README` 清理不稳定徽章。

## 0.14.0-beta.4 · 2026-12-23

> 测试版：门禁与调度止血，7 项修复与改进（Issue `#171`、`#165`、`#164`、`#163`、`#162`、`#161`、`#154`；PR `#174`、`#175`、`#176`）：`--drop` 审验误判“可以合了”、自动 WIP 未交卷进审验、429 长窗口配额耗尽、上游故障与短冷却饿死后排作者活。

- **`fac stop --drop` 取消检查步标 `DROPPED`、自动 WIP/截断未交卷拦截与审验代际分离（`scripts/pump.py`，Issue `#171`、`#165`，PR `#175`）**：取消审查/验收步时保留占位并标 `DROPPED`，不从检查链弹出，不再误判“可以合了”或写 `ready.tsv`；重入队只清已收口旧轮标记，未 `finalize` 的旧轮保留 `dropped_by_user`，不误伤同名新轮；作者 `rc=0` 却只留自动 WIP 抢救提交（`fac 在被掐断时替工人保存：`）或尾部畸形截断的判为未交卷，最多自动重派 1 次，仍未交卷就叫醒主控、不派生三路审验；状态模型新增独立单调水位 `judge_cutoff` 与 `author_done` 解耦，未交卷时推进 `judge_cutoff` 并清空 `author_done`/`checks`/`verdicts`/`ready.tsv`，早先开工的旧验收晚归必被 `stale_judge_result` 丢弃，`own_author_done` 不再放行队列中带依赖的验收；
- **429 周/月/日长窗口配额耗尽快速写冷却退出 `75`、额度 100% 用尽停派（`scripts/engines/engine-relay.py` / `engine-classify.py` / `engine-lib.sh`、`scripts/quota.py`，Issue `#164`，PR `#174`、`#176`）**：转发层读 429 响应体识别 `weekly_credit_limit`/`monthly_credit_limit`/`daily_credit_limit`/`model_daily_limit` 等长窗口耗尽并缓存耗尽线路，多线路混判与轮转顺序无关，仅全线路长窗口耗尽时判 `quota` 并取最早重置时刻；日期/关键词单一真源统一，支持无 `UTC` 的 `refills at`、`refill in N hours` 与带时区偏移（如 `+08:00`）的 ISO 精确换算；命中后无视报告长度强写冷却并统一退出 `75`，月度冷却钳位至 `<= 691200` 秒；`quota.py` 对未过期且 `used_pct >= 100` 的窗口沿用 `quota95` 冷却至重置时刻，`fac agents`、`fac next --job` 与 `long-cooled` 一致识别用尽并在重置后自动恢复；
- **上游零提交故障不计入作者、短冷却/故障冷却只等不挂、工作树路径读任务书（`scripts/pump.py`、`scripts/quota.py`，Issue `#163`，PR `#174`、`#176`）**：`authors` / `collect_authors` 顶层与 `old/<round>` 各自独立判定实跑，纯上游故障零提交不污染作者列表（旧轮实跑失败仍计入作者，防同家放水）；审验活排除作者后剩余候选全在短冷却或故障冷却（`WAIT_STALL_KINDS`）时进入带最早恢复时刻 `_wait_until` 的自动等待，不再项目级 `stop` 饿死后排作者活，也不误进永久 `suspended`；全员皆作者时 `--step` 单件挂起并把逐家原因写进 `suspended[job].reason`；`author_tree()` 优先读任务书头部 `工作树：` 并校验路径仍在仓库根目录内（防 `../` 或软链逃逸）；
- **尊重作者任务书“需要：无界面”、补排除生成与连接目录、`sweep_last` 兼容 `q` 前缀（`scripts/fac`、`scripts/pump.py`，Issue `#162`、`#161`，PR `#174`、`#176`）**：`plan_checks` / `gen_brief` 尊重作者任务书的 `需要：无界面`，跳过走查并向验收任务书透传；`uigate_changed()` 与 `UI_GATE_SKIP_DIRS` 补充排除 `/generated/` 与 `/conn/`（`.tsx/.jsx/.css/.html` 等真实界面文件照旧严拦）；`sweep_last()` 识别泵自动入队的 `garden-sweep-qMMDD-HHMM` 目录（剥离可选 `q` 前缀），按归一化时间戳排序并统一采用 UTC；
- **Stop 钩子按主管会话归属隔离旁观会话（`scripts/hook.py`，Issue `#154`，PR `#174`）**：`stop` 保持只读，新增 `fac hook claim [--force]` / `unclaim`（登记或刷新 `.factory/pump/lead-session.json`，TTL 1～86400 秒，覆写他人未过期归属需 `--force`）与 `heartbeat --session-id` 同会话校验；只有“有效归属 + 同会话未超时 working 心跳 + 合法且不同于归属的 payload 会话号”同时满足才放行旁观会话（不诱发双开 `fac pump`），其余一律 fail-closed 拦截，对主管会话完整保留 `#137` 的 0 秒宽限；`lead-session.lock`（`fcntl.flock`）串行化 `claim` / `unclaim` / `heartbeat` 读改写，根治并发认领竞态；
- **调度与门禁打磨（`scripts/fac`、`scripts/pump.py`，PR `#176`）**：`fac accept` 同家回退保留不在作者名单且可用的原选引擎，需换同家替补时按费用档次（`免费 < 订阅 < 按量`）限制，绝不把免费或订阅工人误升到按量引擎；`ciran_state` 与 `CI_JOBS_JQ` 将 `cancelled` 且无 `failure`/`timed_out` 步的 CI 作业判为 `notrun`（不再造假 FAIL）；修复 `fac health --drop` 校验里 `$CF` 笔误为 `$CFG`，消除 `set -u` 下未定义变量崩溃；`fac run` 写侧对 8 天以上、1 年以内的月度长冷却钳位至 `now + 691200 - 60`，与 5 处读侧 `< now + 691200` 口径统一；`gate_sig()` 纳入 `_tmp/factory/start.json`、`.factory/start.done` 与 `_tmp/factory/landed.tsv`，P6 过关后挂起自动解挂。

## 0.14.0-beta.3 · 2026-12-23

> 测试版：Issue `#150` 开放控制协议（`fac proto`，YCP v1）Phase 1 MVP 全部 8 个切片合入（PR `#167`、`#168`、`#169`）。

- **顶层 `fac proto` 入口与纯标准库 YCP v1 JSON-RPC 2.0 传输内核（`scripts/proto.py`，PR `#167`）**：OS `fd 1` 隔离、8 MiB 上限、单连接并发、`$/cancelRequest`、`clientRequestId` `0600` 幂等、`EventBus` 环与背压；
- **`factory.*` 10 项能力域与 `StateHub` 1s `os.stat` 增量事件枢纽（`scripts/proto_factory.py`，PR `#168`）**：出口脱敏零 `conn`/密钥；
- **工人三元组与本机配置原子落盘（`scripts/proto_store.py`，PR `#167`）**：`ENGINE_KEY_REF` 穿过清洗与 `ENGINE_DISPLAY_NAME`；
- **场所停用开关 `FAC_DISABLED_PLACES`、`FAC_ENGINES=none` 零回退、持久暂停与本机 CLI 策略护栏 `YCP_BLOCKED_HARNESSES`/`FAC_BLOCKED_CLIS`（PR `#167`）**；
- **复盘自定义窗口 `from/to`、`byKind` 5 维与逐笔 `deliveries[]` 明细（`scripts/report.py`、`scripts/pump.py`，PR `#167`）**；
- **64 行纯标准库参考客户端 `assets/examples/proto_client.py` 与独立自检第 38 片 `scripts/selfcheck/proto.sh`（17 项正负覆盖）（PR `#169`）**。

## 0.14.0-beta.2 · 2026-12-22

> 测试版：成熟仓库免重跑 P6 与 `#151` 试跑死锁修复、OpenCode v2.6+ 兼容、已合工作树与超大日志安全自动清理、GitHub Actions npm Trusted Publishing OIDC 零密钥自动发包、任务书质量硬检与拆活防返工沉淀（PR `#156` + `#151`）。

- **成熟仓库免重跑 P6 与 `#151` 试跑死锁修复（PR `#156` + `#151`）**：`scripts/start.py` 识别已有主线交付历史的成熟仓库新克隆不再强插无意义 `START-TRIAL.md`；修复历史孤儿 `_tmp/factory/start-trial/out-*` 导致的 `trial_started()` 永久 300s 死锁并加固清理 `landed.tsv`/`receipts/` 后的 7 天 `p6.json` 缓存耐久；
- **OpenCode v2.6+ 兼容并兼顾 v1.x（PR `#156`）**：`scripts/engines/opencode-run.py` 启动前自动探测 `opencode run --help`，v2.6+ 切换 `--standalone`/`--archived`/`-m model#variant`/小写 `--log-level error` 并补齐缺 `tokens.total` 的求和统计，v1.x 照旧走 `--pure`/`--variant`/`ERROR`；
- **已合工作树与超大日志安全自动清理（PR `#156`）**：`scripts/fac`（`land_clean`/`accept`/`tidy --yes`）统一带 `--force` 且按 `git status --porcelain --untracked-files=all` 退出 0 fail-closed 护盘；`scripts/patrol.py` 读项目 `.factory/config` 的 `FAC_BASE`、与 `inbase` 同口径识别 `squash` 合入、基于 `os.path.relpath` 保护含 `/factory/` 路径在跑活，自动回收超龄已合干净工作树与超龄超大非活跃 `raw.ndjson`；
- **GitHub Actions npm Trusted Publishing OIDC 零密钥自动发包（PR `#156`）**：新增 `.github/workflows/npm-publish.yml`，监听 `release: published` 与 `workflow_dispatch`，固定 `npm@11.5.1`、`--provenance` 与 `-beta.` 自动分流 `beta` dist-tag，`$GITHUB_OUTPUT` + `if:` 门控实现已发布版本幂等跳过；
- **任务书质量硬检与拆活防返工沉淀（PR `#156`）**：`.factory/brief-check.sh` 补拦三点 `origin/<branch>...HEAD`，`.agents/skills/split-factory/SKILL.md` 沉淀仅标准库、`os.path.relpath` 与 `FAC_BASE` 规范。

## 0.14.0-beta.1 · 2026-12-22

> 测试版：`0.14.0` 老项目开工硬拦截正式生效，并收口永久取消任务、按引擎隔离限流与上游故障熔断、无额度热引擎缓存粘性、巡园单一真源冷却与远程/图像/表单/发版收口（PR `#143`～`#148`）。

- **`0.14.0` 老项目开工硬拦截正式生效（PR `#145`）**：`LEGACY_BLOCK_FROM = "0.14.0"` 正式启用，补齐 `start`/`queue`/`pick`/`gates2c` 老项目夹具并修复中文路径 `%q` 恢复命令断言；
- **`fac stop <活名> --drop` 永久取消与按引擎名隔离 `free-failed`（PR `#147`）**：支持本机/远程任务永久取消（远程经 `destroy stop → pull → destroy files` 安全收口）、排队未跑任务同步清理 `state.json` 检查链、落盘带轮次与精确 epoch 的 `stopped_by_user`/`dropped_by_user` 防止回队与误杀新轮；`free-failed` 细化到具体免费引擎名；
- **保护无额度热引擎 KV 前缀缓存粘性与全冷却最早恢复兜底（PR `#148`）**：`balance_family_engine` 与 `select_engine` 的 `stays_hot` 在双方无 `--quota` 且热引擎健康时不按派工次数乒乓切换（故障/限流/满并发/超 85%/过期立刻零等待让步）；全冷却放宽兜底按 `until` 选最早恢复时刻（含 60 秒并列宽容）；
- **限流按引擎隔离与上游可重试故障/连续超时熔断（PR `#143`）**：`health_score.py` 按具体引擎名独立归桶统计限流与 `effective_cap`；`engine-classify.py` 与 `enginefault.py` 识别上游可重试报错与单请求连续 2 次超时自动熔断换家；
- **`patrol` 复用 `quota` 唯一真源消除跨账号连坐误报（PR `#146`）**：`scripts/patrol.py` `_cooling_until` 复用 `quota.engine_block_line(..., priority=True)` 与 `enginefault.active_fault_cooling`，避免高用量姐妹账号连坐健康免费引擎误报 `all_workers_cooling`；
- **远程基线引用对齐、PNG `IEND` 完整性校验、表单/任务书预检与正式版自动关单（PR `#143`、`#144`）**：`remote.sh` 按真实 `origin/$BASE` 保留基线引用并独立同步真实 `origin/main`；`verify.py` 校验 PNG `IEND` CRC32 与尾部垃圾字节；`forms.py` 空 stdout 判 `valid=false`；`.factory/brief-check.sh` 增加仓库路径存在性预检；`scripts/release` 正式发版自动关闭本次已修开放 Issue（支持 `FAC_CLOSE_ISSUES=off`），`fac` 修复 `wtpath "."` 根仓解析。

## 0.13.2 · 2026-12-24

> 正式热修版（从 `v0.13.1` 主线 `main` 开 `hotfix` 分支修复官网社媒分享卡片并清理 `README` 顶栏徽章，不携带 `beta` 未转正功能）。

- **修复官网分享卡片并更新无版本号通用预览图（`site/index.html`、`site/docs/index.html`、`site/assets/social-preview.png`、`assets/images/social-preview.png`）**：补齐 `canonical`、`og:url`、`og:site_name`、`og:image:secure_url`、`og:image:type`、`og:image:width`/`height`（`1280×640`）、`og:image:alt` 与 `twitter:title`/`description`/`image`/`image:alt`，将相对 `og:image` 改为绝对 HTTPS URL（带 `?v=2` 破缓存），修复 X / 微信 / 飞书 / Telegram / Discord 抓取退化为灰白占位卡的问题；同步将 `social-preview.png` 右上角与左上角徽标更新为无版本号通用文案（`MULTI-AGENT LINE · 0 BYPASSES` 与 `OPEN-SOURCE SKILL · PARALLEL WORKTREES`），双份保持字节级一致。
- **清理中英文 `README` 顶部不稳定徽章（`README.md`、`README.zh-CN.md`）**：移除顶部 `ci` 与 `stars` 徽章，仅保留 `release`、`MIT` 与 `Linux | macOS` 三枚稳定徽章。

## 0.13.1 · 2026-12-21

> 正式热修版（从 `v0.13.0` 主线 `main` 开 `hotfix` 分支修复 3 个线上边界缺陷：`#137`、`#139`、`#141`，不携带 `beta` 未转正功能）。

- **`Stop` 钩子未读叫醒默认严格拦截（`#137`，`scripts/hook.py`、`scripts/selfcheck/wakehook.sh`）**：将 `DEFAULT_WAKE_GRACE_S` 默认值从 `60` 秒收紧为 `0` 秒——`fac pump` 刚退出后只要仍有未读叫醒或排队活，主控立刻被 `Stop` 钩子拦住提醒续挂监听，不再因 60 秒换棒宽限期被静默放行；仍支持显式配置 `FAC_WAKE_GRACE_S > 0` 按需开启宽限。
- **远程工作树共享依赖软链防误记未跟踪改动（`#139`，`scripts/drivers/remote.sh`、`scripts/selfcheck/check.sh`）**：远程 `add_exclude` 改用 `git rev-parse --git-path info/exclude` 兼容 linked worktree，`wip_save_remote` 自动将未跟踪的 `node_modules`/`.venv` 依赖软链写入局部排除表，`rstate` 精准过滤顶层未跟踪依赖软链，消除只读依赖缓存挂接后被误判工作区脏或漏带真实文件的问题。
- **视觉证据硬闸真图解析与防伪造加固（`#141`，`scripts/ui/gate_lib/verify.py`、`scripts/selfcheck/{common,uimeasure,uipair}.sh`）**：
  - 扩展名与文件头魔数强制一致（`.png` 必走完整 PNG 校验，堵死 17 字节 JPEG 头伪装 `.png` 绕过）；
  - 纯 Python 标准库完整解析 PNG `IHDR`/`PLTE`/`tRNS`/`IDAT`/`IEND`（支持滤波 0–4、调色板、8/16-bit、Adam7 隔行与 decompression bomb 限流），按视觉等效色（展开 `PLTE`/`tRNS` 且将全 `alpha=0` 归一透明）拦截 `1×1` 伪图、纯单色/全透明空白图与缺 `PLTE` 非法索引图；
  - JPEG 校验 `SOF`+`SOS`+扫描数据+`EOI`，WebP 校验 RIFF 长度与真实 `VP8`/`VP8L`/`VP8X` 帧块载荷，拒绝无像素空壳；
  - 声明宽度按显式 `width` 优先，缺省时依次回退末尾宽度段与中间分隔宽度段（兼容 `home-390-normal.png` 2× HiDPI，同时不把 `404__normal__1440.png` 或裸 `shots/404.png` 的页面编号误判成宽度 `404`）。

## 0.13.0 · 2026-12-21

> 用户批准提前转（2026-12-21，从 `v0.13.0-beta.1` 转正；已完成三路独立发版前体验、阻断与中等级项全部修净复验、`fac fulltest` 四维完整测试、跨家外人终审 `YES` 与双平台 8/8 CI 全绿，全程 0 绕过）。

在 `0.13.0-beta.1` 全部特性与 8 个跨项目实测 Issue 修复（`#104`、`#105`、`#106`、`#111`、`#112`、`#121`、`#123`、`#127`）基础上，随正式版一并合入发版前体验挖出的三项安全与体验加固（PR #136、#138、#140）：

- **`fac ci` 关联工作树双向安全核验（PR #136、#138）**：收紧 `fac ci` 入口分发与工作树校验——无参、未知子命令、仓库内普通目录、`_tmp/..` 路径穿越回主检出、以及仓库外或已登记路径伪造 `.git` 指向主仓/串指他树元数据全部退 2 提示可用子命令并严格零推送；仅放行经 `git worktree list --porcelain` 与 `.git` 双向回链核验通过的本仓真实关联工作树。
- **`host-extend` 宿主令牌边界加固（PR #138）**：`host_tokens`（含配置文件与 `--host-tokens` 参数）严格限制在项目根真实路径内、仅允许样式表扩展名（拒绝 `.tsx`/`.jsx` 等业务组件）、且不得落入 `module_dirs` 被检业务目录，堵死越界读取与自豁免绕过。
- **`ci_kit` 标准库 `ast` 测试风格判定与防假绿收口（PR #140）**：改用 Python 标准库 `ast` 递归扫描 `tests/` 全部 `test_*.py` / `*_test.py` / 嵌套目录 / pytest 纯类与 `unittest` 别名，混合或不确定目录统一回落 `pytest` 不漏跑红测；统一拦截 Python 3.11/3.12 的 `unittest` 零用例退出码 0/5 假绿、空 `local_precheck` 改明确“未配置本地预检项（0 条），未执行验证”；重复 `fac ci init` 自动清理过期自动测试命令并保留用户手工命令；补齐软链冲突中文文案、缺预算改提示 `fac ci init --root .` 并清掉模板“Wave 2”过期措辞。

## 0.13.0-beta.1 · 2026-12-21

> 落地项目内 CI 资源治理（`fac ci` 命令族与项目级 `ci-<项目>` Skill）、成熟设计系统宿主扩展硬闸（`host-extend`）、远程打工机 `ui-shots` 同步与按 lockfile 共享只读依赖缓存、macOS 三片拆分 CI 提速，并集中根治 8 个跨项目实测 Issue（`#104`、`#105`、`#106`、`#111`、`#112`、`#121`、`#123`、`#127`）与多项调度配额缺陷。

- **项目内 CI 资源治理与命令族（`fac ci audit|init|precheck|check`、`scripts/ci_kit.py`、`scripts/adopt.py`）**：
  - 按仓库实际可用 CI 资源生成 `.factory/ci-budget.json` 与项目内 `.agents/skills/ci-<项目>/SKILL.md`（同步建 `.claude/skills/`、`.agent/skills/` 相对软链接，严禁写入全局 `$HOME`），并纳入 `fac adopt` 升级缺口体检与开工/合并 SOP；
  - `fac ci audit` 统计各 workflow 排队/准备/运行三段耗时与重跑浪费；`fac ci check` 静态求值 `runs-on` 与 `matrix` 表达式（大小写无关 `==`/`!=`、`fromJSON`，无法展开项 fail-closed）防止超分片；`fac ci <工作树>` 原有推送等 CI 路径完整向后兼容。
- **macOS CI 提速与抖动根治（`scripts/selfcheck/{sched,sched_b,sched_c,common,start,board}.sh`）**：
  - 将最慢单节 `sched.sh` 拆分为 `sched`、`sched_b`、`sched_c` 三片并按实测权重回填分片表，双平台 8/8 CI 全量耗时压至约 13–15 分钟；同步放宽 `start.sh A17` 与 `board.sh` 读超时至 20 秒消除 macOS 并发抖动；修复 `package.json` `repository` 标准对象格式。
- **远程打工机工具包同步与按 lockfile 共享只读依赖缓存（`#106`，`scripts/drivers/remote.sh`）**：
  - 按指纹幂等同步 `scripts/ui/` 至远端 `$FAC_TOOLS_DIR/ui-shots` 并通过 `run.env` 导出 `FAC_UI_SHOTS_DIR`；
  - 新增 `FAC_REMOTE_DEPS`（默认 `auto`）按 `package-lock.json` / `requirements*.txt` sha256 构建只读共享缓存（`$FAC_TOOLS_DIR/deps/<repo-key>/<kind>-<hash>`），经 `deps-manifest` 暂存校验、软链接边界防逃逸、内核锁保护与 `bwrap --ro-bind` 挂载进沙箱，工作树软链 `node_modules`/`.venv` 保持干净。
- **成熟宿主 UI 扩展模式与三阶段创意流程（`#121`、`scripts/ui/gate.py`、`assets/design-team/`）**：
  - `fac ui gate` 新增 `host-extend` 模式（支持 `.factory/ui-host.json`、`host.json`、`.factory/ui.tsv`、`--mode host-extend` / `--host-tokens`），拦截业务模块覆写宿主 `:root` 令牌（`host-token-override`）与手画品牌 `<svg>`（`hand-drawn-brand`，支持 JSX `{...}` 表达式状态机、文件名线索与 `//` 注释剥离），缺基线/空配置/断链/无效 `mode` 与 `module_dirs` 全部严格 fail-closed 退出 2；
  - 双轨设计规范升级为三阶段创意工作流（核心表达→整体载体→跨屏连贯交互），补充第 8 项 Host Parity 同框一致度检查；
  - 修复 `#105` 文本包含块裁剪与独立变换遮挡误报、修复 `#112` 多场景子目录双宽证据校验。
- **调度、配额、故障分类与门禁全链路根治（`#104`、`#111`、`#123`、`#127`）**：
  - `scripts/placing.py` 与 `scripts/quota.py` 统一静态账号并发上限真源、放宽兜底优先非冷却在役引擎、`has_alternative` 全阻塞态校验、修复 `balance_family_engine` 高周占比反换（`86.4% → 94.8%`）；
  - `scripts/engines/engine-classify.py` 支持每日免费额度耗尽（`model_daily_limit` / `daily free allowance` 耗尽语境）与 `resets at HH:MM UTC` 精确解析；`scripts/enginefault.py` 避免把 traceback 源码 `502` 误判为上游故障并自愈孤儿试跑锁；
  - 修复 `#127`：`fac stop` 停活释放同家族试跑锁、`patrol.py` 清理失活孤儿试跑锁、`fac accept` 同步检查 `enginetrial` 消除 `exit 75` 死锁；
  - 修复 `#104` 嵌套工作树 `path_in_use` 误拦、`#111` 判据箭头空格容错与入队预检、`#123` 验收尊重「需要：无界面」与 `uigate_changed` 排除非 UI 模块，并同步 `forms.py` / `.factory/brief-check.sh` 判据别名与空判据拦截、`out-ci/old/` 重跑归档、`impact.py` 非节名回退全量与 0.13 验收功能地图（新增 `ui-gate.md` 等）。

## 0.12.3 · 2026-12-20

> 将 GitHub 仓库双语 README、全套品牌配图、官网实录动图与 1280×640 社媒预览卡全面对齐新版官网的瑞士精密钟表图纸视觉体系（纯文档与视觉资产升级，功能零变动）。

- **双语旗舰 README 降密重构（`README.md`、`README.zh-CN.md`）**：统一为瑞士精密画册排版，改用克制单色元信息徽章条、前 21 行直出 `npx` 试玩与全局安装命令、6 行工位速查表与折叠进阶命令区；英文与简体中文 README 分别严格绑定纯英文/纯简体中文看板配图与文档站入口。
- **全套 2× 同源瑞士钟表品牌配图与官网实录动图（`assets/images/`）**：直接由官网 Anatomy 精密引擎与瑞士表盘双语看板渲染替换全部旧图——含浅/深双主题 `hero-{light,dark}.webp`、`arch-{light,dark}.webp`、`board-{en,zh}-{light,dark}.webp`，以及 96 帧官网实录四幕交互动图 `demo-pipeline.webp`（体积自 2.0 MB 压降至 1.03 MB，涵盖总装运转、`[E]` 四层爆炸拆解、`[B]` 缺陷踢回返工轨与表盘停靠）。
- **全新 1280×640 社媒预览卡（`assets/images/social-preview.png`、`site/assets/social-preview.png`）**：纸白底 + 角标基准线 + 巨幅悬浮 `Fig 00` 总装台 + `$ npx @destinydw/agent-factory --demo`，同步更新 GitHub Pages `og:image` 与仓库社媒预览图。

## 0.12.2 · 2026-12-20

> 修复官网内嵌看板中英混杂、`file://` 本地打开模块跨域、以及 GitHub Pages 发版竞态取消问题，同步将官网全面升级为跨屏连续机械流水线交互体验。

- **瑞士钟表级跨屏连续机械流水线官网（`site/`）**：基于等距精密线稿重制 7 张机械解剖总图与工位特写（`Fig 00` 悬浮总装台配可拖拽表冠 / `[S]` 慢放 / `[E]` 四层 Z 轴爆炸拆解，`Fig 01`～`Fig 06` 六道交互硬闸含 `[O]` 超标卡尺拦停、`1/3/6` 路并行切换、`[B]` 缺陷注入踢入返工轨、6 针增量 CI 选针压机、`[Q]` 限流自愈棘轮与 `[R]` 四镜光学全测钢印）；新增贯穿整页的**随滚动实时推进精密传送带 + 活体工件托盘 + 7 道工位机械交接桥**（移动端自动切换顶部连续微型传送轨），消除板块割裂感。
- **100% 纯语言隔离双语五层看板与 `file://` 零构建修复**：拆分并重制 `site/demo-board-en.html`（实测 0 中文字符）与 `site/demo-board-zh.html`（纯简体中文），统一至 `#FAFAFA` / `#0B0B0B` 极简机械仪表盘视觉体系；首页切换 `EN / 中文` 与浅/深主题时原子联动内嵌看板与文档页 `site/docs/index.html`；全站改为零外部依赖经典脚本，直接双击 `file://` 与 GitHub Pages 表现一致。
- **修复 GitHub Pages 发版竞态取消（`.github/workflows/pages.yml`）**：移除与 `push: main` 冲突的 `release: [published]` 重复触发器，避免发版推 `main` 时标签事件抢占取消 Pages 部署。

## 0.12.1 · 2026-12-20

> 用户批准随 `0.12.1` 正式版同步上线机械线稿官网、`@destinydw/agent-factory` 更名与四项修复（PR #124 / #125 / #126）。

- **极简机械线稿 8 工位官网、在线 5 层看板与双语文档（PR #124）**：新增 `site/` 静态官网（1440px / 390px 响应式、Light / Dark 双主题、中英双语切换、SVG 机械流水线滚动动画、内嵌离线 5 层看板 `site/demo-board.html` 与双语文档 `site/docs/index.html`）及 `.github/workflows/pages.yml` GitHub Pages 自动部署。
- **npm 包更名 `@destinydw/agent-factory` 与 README 精简（PR #125）**：包名与所有 `npx` 安装/试玩命令统一迁至 `@destinydw/agent-factory`（`scripts/install.mjs` 保留对旧名 `agent-factory` 的升级兼容）；移除中英文 README 中过早展示的 Star History 图表，`references/visibility-checklist.md` 调整为达百星后按需开启。
- **验收与结果表防假失败修复（PR #125）**：`fac accept` 遇排队超时未派发（`rc=75` 且 `envfail` 标明没派出去/排队超时、无工人输出）时不再向 `accepts.tsv` 追加失败行污染一次过率；`scripts/forms.py` 新增 `stale_shared_result`，忽略共享工作树里跨任务/跨阶段遗留的旧 `result.json`（保留同任务同阶段错轮次的反伪造拦截）。
- **CI 自检分片权重实测校准（PR #126）**：按 35 节自检实测耗时重标 `scripts/selfcheck/common.sh` `sc_shards()` 权重，解决 `sched.sh` 等重节旧估时过小导致单分片拥堵失衡的问题。
- **通用配额重置时间解析、退 0 限额拦截与自动探活复工（PR #126）**：`scripts/engines/engine-classify.py` 补齐 `reset in N minutes/hours/days`、`at HH:MM UTC`、`YYYY-MM-DD HH:MM 恢复` 解析，收紧额度短语避免误拦含「上限/余额/credit/balance/billing」的正常短报告并修复 `scrub` 误伤「额度/余额不足」等并列短语；`engine-lib.sh` 拦截退 0 短额度报错为 `rc=75` 并写冷却；`scripts/quota.py` + `scripts/dispatch.py` 新增 `probe_expired_cooldowns()` 周期自动复核复工（退 3 无额度接口到期自动复工、退 0 `<95%` 复工 / `>=95%` 续冷、查询超时/错误/坏 JSON 保持冷却）并记录 `recovered.log`，`report.py` / `board.py` 共用 `is_cooldown_file` 过滤避免把日志列成工人。

## 0.12.0 · 2026-12-20

> 用户批准提前转（2026-12-20，从 `v0.12.0-beta.10` 直接转正；23 页功能地图 `fac fulltest` 四维全过、三路发版前体验 0 阻断、双平台 8/8 CI 全绿）。

`0.12.0` 是 `agent-factory` 的首个常驻调度与工程化大版本，将多项目并发调度、跨模型独立质量闸、增量提效、专业设计双轨 UI、零厂长自巡检与开源零摩擦体验全部收口落地：

- **全机单实例常驻调度与资源动态放行**：统一常驻调度室（`fac dispatch` + `systemd`）跨项目公平派工，取消人为宽度与积压刹车，按真实 CPU/内存、动态健康评分、同家族均衡与多机软亲和失衡让步自动放行并支持多引擎自动换家。
- **默认拆活硬闸、DAG 并行分析与合批压机**：`fac add` 默认开启拆活硬闸（`≤600` 行 / `≤10` 项地盘 + `【并行冲突预警】`），配合 `fac split --graph`、`fac repo --arch` 架构耦合扫描、交活实改体量记账与 `fac land --batch`（矩阵少量分片抖动先重跑 1 次再二分）。
- **专业设计团队双轨 UI 引擎与质量硬护栏**：`assets/design-team/` 四角色卡 + `.factory/design/` 设计冻结契约 + `fac ui gate`（拦野色值、缺冻结与缺双宽截图）+ `fac fulltest` 四维完整测试硬闸 + `Stop` 钩子防漏接听与边界棘轮。
- **增量 CI / 增量验收、缓存基线与五层决策看板**：`impact.py` 增量分片映射与漏检熔断、前缀固定与会话复用熔断、`fac report` 同源复盘与版本对比、`fac board` 浅/深双主题五层决策看板。
- **内置单实例跨项目自动巡检、强制脱敏上报与升级自动对齐**：`fac patrol` 同进程单实例跨项目守护、L1 安全自愈、`fac issue-report` 白名单 + 失败关闭脱敏上报、`fac adopt` 升级启动自动唤醒活跃项目对齐规范。
- **30 秒零密钥试玩与开源旗舰体验**：新增 `fac demo` / `npx agent-factory --demo` 离线 30 秒本地沙箱、`package.json` 公开就绪 npm 发布、英文默认旗舰 `README.md` + 同步 `README.zh-CN.md`、极简机械线稿浅/深视觉套件、双语 Release Notes 与 `fac repo` 公开仓转化体检。
- **正式版前安全与兼容收口（PR #122）**：将老项目开工闸拦截顺延至 `0.13.0`（保留 `0.12.x` 完整提示缓冲期）并承认成熟仓库真实 `landed.tsv` 与分支匹配的 `VERIFIED` `v2-*` 回执作为 P6 证据；修复无 `origin`/远端不可达仓库下 `fac health` 误报 `remote` 与无 `origin` 切分支删 `.factory` 漏检；收紧 `scripts/sanitize.py` 对已知密钥前缀（除 `npm_` 纯小写标识符外）的严格 fail-closed 拦截。
- **贡献者致谢**：感谢 [@McBonB](https://github.com/McBonB)（#2、#3）与 [@Pidan0](https://github.com/Pidan0)（#4）在 macOS 兼容、多引擎接入与工人发现上的贡献！

## 0.12.0-beta.10 · 2026-12-20

- **30 秒零密钥本地试玩 `fac demo` 与 npm 发布就绪（`G2`，PR #118）**：
  - 新增 `scripts/demo.py` 与 `fac demo [--fast] [--no-open] [--keep] [--out <目录>] [--json]`（非 git 目录亦可零密钥、离线运行）：在隔离临时目录 30 秒内真实走完「3 路独立 git worktree 并行施工 → 独立验收拦截修复 → 增量测试 → 自动合批 → 生成 100% 脱敏五层决策看板 HTML」，支持 `SIGINT` 干净清理；
  - `scripts/install.mjs` 新增 `--demo`（零联网直达试玩）、`--antigravity` 与 `--help`（未知参数/非法值退 2 不误装）；`package.json` 移除 `"private": true`、补齐英文高转化简介与 18 个高搜 `keywords` 及独立试玩 `files` 清单，做好 `0.12.0` 正式发布 npm 准备。
- **英文默认旗舰双语 README、极简机械线稿视觉套件与双语发版模板（`G3`，PR #119）**：
  - 根 `README.md` 升级为英文默认旗舰说明，原中文说明同步迁至 `README.zh-CN.md`（删除 `README.en.md` 与 16 张旧卡通图），顶部显眼双语切换，前 30 行提供可复制 `npx agent-factory --demo` 与一键安装命令，新增 `Built with Agent Factory` 徽章与 Star History；
  - `assets/images/` 全面替换为浅/深双主题自适应的**极简精密机械线稿**视觉套件（`hero-{light,dark}.svg`、`arch-{light,dark}.svg`、`social-preview.png`、`board-{light,dark}.png`、2.0 MB 函数式机械流水线动图 `demo-pipeline.webp`），并新增独立清单 `references/visibility-checklist.md`（主桶 38,000 B 外单独限长 `<= 3,200` B）；
  - `scripts/release` 适配 `README.md` + `README.zh-CN.md` 同步与贡献者墙校验，升级 GitHub Release Notes 为中英双语亮点与 Quick Try 模板；同步清理 `AGENTS.md`、`CONTRIBUTING.md`、`SECURITY.md`、`.github/SECURITY.md` 的 `README.en.md` 链接。
- **GitHub 社区信任模板与 `fac repo` 公开仓增长体检（`G1`、`G4`，PR #118、#119）**：
  - 新增 `.github/ISSUE_TEMPLATE/{bug_report,feature_request,install_help,config}.yml`（衔接 `fac issue-report` 脱敏字段并指向 Discussions 与 Security Advisories）、`.github/PULL_REQUEST_TEMPLATE.md`、`CONTRIBUTING.md`、`SECURITY.md`、`CODE_OF_CONDUCT.md`、`CITATION.cff`，并完成 GitHub 仓库英文 About、20 个高搜 Topics 与 Discussions 配置；
  - `scripts/repo-check.py` 新增公开仓转化体检 `scan_growth`（仅公开仓出 `建议 [开源转化]`，内部仓零打扰）：核查前 30 行真实 CLI 安装/试玩命令（拒绝英文散文误判）、视觉演示图/视频与纯 ASCII 媒体路径、社区模板、双语切换链接并联动 `references/visibility-checklist.md`，支持 `.factory/repo-ok` 豁免且 `--json` 字段完全一致。
- **第十四次巡园实锤边界修复与地图同步（`G5`，PR #119）**：
  - 修复 `scripts/efficiency.py` `_git_run` 与 `record-size` 传入空串/空白/`None` 工作树时 `git -C ""` 回落当前目录写假样本的问题，恢复空串 fail-closed 自检断言；
  - 修复 `scripts/pump.py` `maybe_queue_quality_sweep` 生成 `prod-evidence.txt` 时按是否存在 `.factory/evidence.sh` 区分文案，补充两态回归用例；
  - 同步刷新 `.agents/skills/verify-factory/features/`（`adopt.md` 补 `--only ci`、新增 `demo.md`）与 `.agents/skills/split-factory/SKILL.md`（纳入 E1 默认拆活硬闸、并行冲突预警、返工保留地盘与基线写法）。

## 0.12.0-beta.9 · 2026-12-19

- **拆活与最大并行升级为 `fac add` 默认硬闸及入队冲突预警（`E1`，PR #114）**：
  - `scripts/flow.py` 与 `scripts/pump.py` 默认开启作者拆活硬闸（`FAC_SPLIT_GATE=on`、`FAC_SPLIT_MAX_LINES=600`、`FAC_SPLIT_MAX_SCOPES=10`，均登记为 `PROJECT_KEYS`）：缺 `地盘：` / 缺 `预估：`（含行数）或超体量线直接退 2 拦截并引导 `fac split --graph`，显式 `绕过：任务过大 <理由>` 记入 `bypass.tsv`（返工、急修、开工自用与 `FAC_SPLIT_GATE=off` 豁免）；
  - 入队自动比对活跃与排队作者活地盘，重叠且未写 `依赖：` 时打印 `【并行冲突预警】` 点名冲突路径与解耦/依赖改法。
- **交活实改体量硬记账与复盘透出（`E2`、`E4`，PR #114、#116）**：
  - `scripts/efficiency.py` 新增 `parse_shortstat`、`measure_wt_diff`（非 git/不可读 diff 失败关闭返回 `None`）、`record_diff_size`、`diff_size_summary` 与 `record-size` 子命令，默认阈值 `FAC_MAX_DIFF_LINES=1200` / `FAC_MAX_DIFF_FILES=12`，超标打 `【体量超标】`；
  - `scripts/pump.py` `plan_checks` 在作者交活时自动落盘 `_tmp/factory/metrics-size.jsonl`，`fac dispatch report --eff`、`scripts/report.py`（文本/`--md`/`--json`）与 `scripts/metrics.py` `aggregate()` 全面透出体量中位/P90/超标统计与复盘提醒。
- **合批 CI 少量分片失败先自动重跑 1 次再二分（`E3`、`E4`，PR #114、#116）**：
  - `scripts/fac` `land --batch` 在 GitHub 矩阵 CI（总分片 ≥ 3）首次真红且失败分片在 `1..FAC_BATCH_FLAKE_MAX`（默认 2，且 `FAC_BATCH_FLAKE_RERUN != 0`，两键均登记为 `PROJECT_KEYS`）时，先执行一次 `gh run rerun <id> --failed` 重跑失败分片，通过即直接合并，仍红才进入二分拆批。
- **工厂升级自动增量唤醒与 `fac adopt` 规范对齐（`E5`，PR #117）**：
  - 新增 `scripts/adopt.py` 与 `fac adopt [--done|--json]`：自动截取 `旧版 → 新版` `CHANGELOG.md` 增量（保留 `<FAC_HOME>/dispatch/prev-version` 防止唤醒后读空），机查本项目标准化缺口（`.factory/{goal,versions,weeds}.md`、`impact.json`、`brief-check.sh`、`verify-*`/`split-*` skill、`.factory/design/<模块>/` 冻结包、`fac hook install`、`issue-report` 档位），补齐后 `fac adopt --done` 落盘 `.factory/pump/synced-version` 并令升级叫醒在 `wakes.py` 自动过期；
  - `scripts/dispatch.py` 启动检测 `SKILL.md` 版本真正升高时，仅向活跃项目主控（复用 `pump.listener_alive` 判活或有在跑/排队活）发去重叫醒 `工厂已升级`（`FAC_UPGRADE_WAKE=off` 可关，同版本重启静默）；空闲项目免打扰并在下次 `fac health` 给单行被动提示；`scripts/patrol.py` 将 `工厂已升级` 列入非阻塞事件，绝不雪球告警。
- **生产故障根治与命令行可读性收口（`E4`、`E5`，PR #116、#117）**：
  - 修复 `scripts/pump.py` `finalize_finished` 迭代中因 `plan_checks` 弹出旧提交 `-ci` 引发的 `KeyError` 死循环崩溃；
  - 修复 `scripts/quota.py` `list_engines()` 在 `FAC_ENGINES` 未进环境变量时未回退读 `$FAC_HOME/config` 导致 `fac dispatch status` 误列停用引擎的问题；
  - `scripts/dispatch.py` `check_lines(root, full=False)` 补齐 `thing`/`factory-<thing>`/`factory/<thing>` 匹配并默认跳过已完成且无工作树的独立审验历史项，消除刷屏；`write_rework` 保留原任务书 `地盘：`/`预估：`；`flow.py` 复用 `start.SELF_JOBS`；未配 `.factory/evidence.sh` 时 `prod-evidence.txt` 写明提示不再留 0 字节空文件。

## 0.12.0-beta.8 · 2026-12-19

- **全机单实例跨项目自动巡检与 L1 安全自愈（`PT1`、`PT3`、`PT4`，PR #110、#113）**：
  - 新增 `scripts/patrol.py` 与 `fac patrol [--once|--fix|--json]`，按全机唯一 `<FAC_HOME>/patrol/lock` 同进程挂载进唯一常驻调度室（绝不按项目派生冗余进程）：全局共享层每轮只扫 1 次（调度室活性、磁盘/inode、home ∪ 仓库全引擎冷却、跨项目饥饿与倾斜、死租约清理），项目隔离层按项目精准写叫醒且过滤巡检自产 `巡检阻塞`/`队列空了`/`merged` 防止空闲项目自激雪球；
  - 多项目告警合并 1 条主人摘要（出口顺序 `FAC_NOTIFY_CMD` → `FAC_NOTIFY_WEBHOOK` → Linux `notify-send` / macOS `osascript` 桌面回退，仅投递成功才记冷却）；L1 自愈持项目泵锁重读最新磁盘状态再写回，避免覆盖并发 `inflight`/`verdicts`；`fac dispatch status` 顶部单行显示中文告警摘要，`fac health` 与五层看板 `fac board` 同步展示高优告警与待确认 Bug 草稿数。
- **工厂内部故障归因、强制脱敏自动提 Issue 与首次三选一授权（`PT2`、`PT3`，PR #110、#113）**：
  - 新增 `scripts/issue_report.py` 与 `fac issue-report [list|show|send|dismiss|mode]`：严格只认安装目录真实工厂栈帧，排除用户项目同名脚本与业务异常；结构化白名单脱敏 + `sanitize.py` 失败关闭复扫 + 全机 12 位指纹去重与 24 小时日限 3 条；
  - `fac start` 首次引导三选一授权档位（`ask` 默认生成草稿待确认 / `auto` 脱敏自动提交 / `off` 关闭，兼容 `gh` 与预填 GitHub Issue URL 双通道）。
- **多机均衡调度、并发提速与审验轻量资源档（`balance-places`、`PT3`，PR #110、#113）**：
  - 修复多台远程打工机软亲和粘性失衡：`scripts/placing.py` 热机软亲和在空核差超过 `FAC_AFFINITY_MAX_SKEW_CPU`（缺省 `1.0`）或在跑件数差 `≥ 2` 时立即让步，`sort_key` 新增 `active_jobs` 次排序破平手，机器级配置键全部登记至 `scripts/places.py` `MACHINE_KEYS`；
  - 起步全额预留窗从 `300s/120s` 缩短至 `90s/60s`（可配 `FAC_STARTING_CPU_S`/`FAC_STARTING_MEM_S`），同步更新 `scripts/places/README.md`；`scripts/pump.py` `gen_brief` 不再照抄作者 `cpu=2 mem=4`，自动生成审查默认 `0.5核/1G`、无界面验收 `1核/2G`、有界面验收/走查 `1.5核/3G`，实测多机负载拉齐、并发显著提升。
- **生产故障根治与自检稳定性加固（`#102`、`#103`、`PT3`、`PT4`，PR #110、#113）**：
  - 修复 Issue `#102`：`scripts/sanitize.py` 消除全大写环境变量名常量、纯小写键名（含 `npm_*`）、常见客户端 UA（含 4 段版本号）及 Cloudflare 公开 `data-cf-beacon` 的误报，同时严拦真密钥，且 worktree 场景合并读取主仓 `.factory/sanitize-allow`；`pump.py` 识别 `推送必败：脱敏扫描命中敏感内容` 立即 `suspend` 叫醒并附 `文件:行号` 与豁免指引，不再白重派 3 次；
  - 修复 Issue `#103`：`scripts/fac` `ciwait()` 补 `${FAC_CI_WORKFLOW:+-w "$FAC_CI_WORKFLOW"}` 精准过滤目标工作流；修复 `fac said --reviewed` 非 Codex 下崩溃；`plan_checks` 按进程组杀旧 SHA CI 整棵进程树；`gate_sig` 兼看 `<job>/premise.md`；`prune_ready` 清理已合 `-reacc`/`rel-*`；`portability.py` 新增跨行 `$(` + `<<TAG` 未配对 `)` 拦截；根治 `engines.sh:118`、`pstep.sh:423`、`pump.sh:473` 三处高频抖动自检。

## 0.12.0-beta.7 · 2026-12-19

- **专业设计团队双轨 UI 引擎与端到端试点（`DU1`～`DU3`，PR #96、#100、#101）**：
  - `DU1`：新增 `assets/design-team/`（信息架构与交互、视觉与设计系统、极端用户挑刺、双轨协作 4 张角色卡）与 `.factory/design/` 设计冻结契约（`tokens.json`、`tokens.css`、`states.md`、`golden/` 高保真样板），在 `SKILL.md`、`references/plan/design.md`、`references/acceptance.md` 与 `assets/ui/polish.md` 捋顺“主幕僚最强模型带专业设计团队定冻结契约并终审、工厂工人并行实现纯技术与后端”的双轨主线；
  - `DU2` / `DU3`：新增 `scripts/ui/gate.py`（`fac ui gate freeze|tokens|verify`）硬拦截缺设计冻结、diff 硬编码野色值与缺双宽视觉证据，并接进 `fac land` / `fac accept`（支持 `FAC_UI=no`、`FAC_UI_DESIGN=off`、`FAC_UI_TOKENS_ALLOW` 豁免）；`fac ui pair score` 新增 `--out-json` 机读盲比回执；在五层看板上跑通首个双轨试点（冻结设计包 + 10 项 UI Critic 问题 `UC-01`～`UC-10` 清零 + 8:0 盲比胜出），同步修复无 Chrome 环境下 `board.sh` 节点模拟对 `#compare-panel` 的就地更新兼容。
- **工人会话复用熔断与增量 CI 收口（`E4`、`E5`、`新38`，PR #100）**：
  - 新增 `scripts/session_reuse.py` 并在 `scripts/engines/{pi,claude,engine-lib.sh}`、`scripts/pump.py` 与 `scripts/drivers/remote-runner.sh` 全链路透传会话复用策略：支持同件返工 `--resume`（`pi` 互斥 `--fork`/`--session`，`claude` 冷启随机 UUID、分叉只写新 UUID `--resume <base> --fork-session --session-id <new>`）、项目洁净基座 `--fork` 与 2 次连错自动熔断回退冷启（`FAC_SESSION_REUSE=off` 一键关闭）；跨小活温工位 `E5` 默认关闭（`FAC_WARM_SLOT=off`）；
  - 修复 `metrics-incremental.jsonl` 中 `est_saved_s` 省时统计（`fac dispatch report --eff` 实时产出有效省时）；本机增量 CI 补 1800s 超时保护与 `FAC_INCR_CI_MAX=2` 并发上限；`该合一批` 叫醒按就绪集合去重。
- **远程安全脱敏快照、停活、主控看门狗与新机初始化（`#43`、`#70`、`#76`、`#78`、`#79`、`#82`、`D8`，PR #100、#101）**：
  - 新增 `scripts/sanitize.py` 与 `.factory/no-ship` 脱敏快照机制：远程推送与 GitHub 中转默认剔除不出门文件并扫描密钥，拉回按差异合回、遇 `"推送必败："` 不冷却换处；二次根治表达式/测试夹具误报并支持 `.factory/sanitize-allow` 与 `# fac-sanitize-ok` 精准豁免，同时补齐 `#!/usr/bin/env sh|bash|zsh` 全形态脚本检测；远程派工自动同步 `_ref/` 只读材料（防软链逃逸）并在真实历史分叉时自动重置远程旧副本（保护严格快进提交），补 Docker `root` 临时残留清理容错；
  - 新增 `fac stop <活名>`（`scripts/stop_job.py`）支持安全停掉本机/远程整棵进程树、拉回 WIP、写 `stopped_by_user` 标记且不记入环境失败；
  - 新增 `fac hook heartbeat` / `fac hook watchdog`（`scripts/hook.py`，支持 `--notify-cmd`、`--json`、默认不绑短命子 shell PID 防误判）与 `fac places init <名> [--apply] [--json]`（`scripts/places.py` 新机环境一键体检初始化）。
- **门禁精度、CI 防抖与仓内验收地图刷新（`新13`、`新21`、`新31`、`新33`、`新35`、`新37`，PR #96、#97、#98、#100）**：
  - 批合并 CI 等超时（`brc=3`）不再误触发二分拆批；`pump.py` 加固 CI 失败留证、早停取消与精准清分支并修复 `envfail` 护栏；`wakes.py` 修复 CI 失败误判过期；`gates`/`brief-check` 严核空判据与节名；`fac accept` 兼容独立整行轮次令牌；`text.sh` 补齐 `fac ui <子命令>` 二级入口校验与路径去误报；刷新 `.agents/skills/verify-factory/features/` 与 `split-factory/SKILL.md` 全量覆盖 `beta.5`～`beta.6` 新能力。

## 0.12.0-beta.6 · 2026-12-18

- **复盘分析与版本对比引擎（`A1`，PR #92）**：修复 `scripts/metrics.py` 与 `scripts/report.py` 将 `bypass.tsv` 中 `^条件` 兑现行混入绕闸的历史口径（拆分为 `bypass_true` 真绕闸与 `hold_resolved` 条件兑现）；升级至 `schema: 2`，整合缓存命中（`metrics-cache.jsonl`）、增量 CI/验收省时与熔断（`metrics-incremental.jsonl`）、动态健康分与有效并发、过程打分与园丁待拔根闭环以及可选本机 `<FAC_HOME>/pricing.json` 费用参考；`fac report` 新增 `--period`、`--ver`、`--compare prev|vA..vB`、`--md`、`--tz`，与看板保持 100% 同源数据契约。
- **新一代五层决策交互看板 UI（`A2`，PR #94）**：将视图层独立抽离至 `scripts/board_ui.py`，基于 `schema: 2` 构建浅/深双主题五层决策看板（Sticky 顶栏时间窗/项目筛选/版本对比/导出复盘 `.md` 与 JSON → 5 张北极星 KPI 决策卡 → 实时告警横条、保留阈值机器池与在跑排队 → 纯 SVG 趋势与 6 桶失败浪费 → 12 列工人效能矩阵与项目明细）；新增与 `/` 同级鉴权的只读 `/api/data` 接口与防 `</script>` 注入的 `--out` 静态离线双模式（含 1d/7d/30d、按项目与版本对照）；同步修复 `scripts/ui/measure.js` 中既有 `related()` 祖先检测不对称导致假报重叠的根因。
- **最大并行解耦工程体系（`PA1`～`PA3`，PR #92、PR #93）**：
  - `PA1`：在 `references/plan/design.md`、`references/dispatch.md`、`assets/craft/code.md` 写入并行解耦四原则（Wave-0 契约先行、消灭热点神文件、垂直切片 + 末端薄接线、最小地盘）与 DAG 五步拆活法，补齐 `SKILL.md` 的 `fac report` 与 `fac split [--graph|--check-batch]` 独立命令行；
  - `PA2`：`scripts/flow.py` 新增 `fac split --graph` / `--check-batch` / `--dir` / `--json`，直接复用 `pump.parse_brief` 与 `pump.scan_queue` 权威口径，自动检出环依赖/缺失依赖/头部写错（退出 2）、排除传递依赖的热点争抢文件榜、波次模拟/关键路径/并行加速比与热点剥离反事实提速建议；`scripts/fac` 为 `split)` 与 `repo)` 透传 `"$@"`；
  - `PA3`：`scripts/repo-check.py` 新增 `fac repo --arch [--json]`，检出超大热点源码文件（排除注释有效代码行）、Git 高频共改耦合对与 Python/JS 跨模块循环依赖。

## 0.12.0-beta.5 · 2026-12-18

- **账本规整与一键复盘（`fac report`，#87）**：规范 `cost.jsonl`（开工行明确 `rc=null`、结构化 `fail_kind`、落盘主机核数）与 `accepts.tsv`（带 `job` 与列数兜底）；新增 `fac report [--days N] [--project <名>] [--all] [--json]` 一键输出吞吐、一次通过率、失败分类、耗时分布与各工人表现；`fac board` 接入 `report.py` 统一数据口径；冷却时间跨天自动显示 `MM-DD HH:MM` 与原因；验收触发限流不再误记失败，归入 `环境失败` 自动换家。
- **工人动态健康评分与自适应并发（`scripts/health_score.py`，#88）**：按滑动窗口综合各工人限流频次、真失败率、验收一次通过率与返工轮次动态评分，自动收缩低健康工人的有效并发（`min(static_cap, effective_cap)`）并随恢复回弹；异族全部长冷却时自动回退同家新会话审验（与 `fac accept` 硬闸口径一致）；同家族多账号具备独立额度时遇到单账号限流自动切往健康兄弟账号（`has_alternative`）；修复 `collect_authors` 误收零改动失败记录与 `impact.py` 辅助脚本回退全量，去重三处账本限流计数。
- **流程防卡与一致性收口（#86）**：园丁巡园（`fac sweep`）本机执行豁免 `FAC_PLACE_DENY`；远端审验任务书内嵌作者判据与改动摘要，避免远端读不到主控目录；单件验收默认时限保底 45 分钟；Stop 钩子补换棒 60 秒宽限与 `FAC_NO_WAKE_HOOK` 开关；解耦 `FAC_INCR_CI`/`FAC_INCR_ACCEPT` 并纳入项目配置白名单；统一主桶 38,000 字节硬阈值并刷新本仓验收地图。
- **完整测试子命令与正式大版本硬闸（`fac fulltest`，#89）**：新增 `scripts/fulltest.py` 与 `fac fulltest [--ver] [--account] [--engine] [--dry-run] | check | status`，在正式大版本发版前、结束工厂任务前或用户要求「完整测试」时调用项目测试 skill，使用独立测试账户走遍全流程并按「能通 / 能用 / 好用 / 好看」四维机器核验落盘 `fulltest.tsv`；`fac ready` 发正式大版本时强制拦截未过完整测试的提交（`--beta` 测试版不强拦）。

## 0.12.0-beta.4 · 2026-12-18

- **前缀固定、0 等待软亲和与 7 天效率基线（`E1`）**：`scripts/fac` 重排 `brief.run.md`，将静态安全规则、角色规范、手艺短文与结果表说明固定置顶，动态轮次、任务正文与阻断项沉底，提高前缀缓存命中；新增 `scripts/efficiency.py`，支持 15 分钟同项目 0 等待平手软亲和（忙/冷却/超 85% 立即改派别家，绝不干等，`FAC_AFFINITY_TTL=0` 一键关闭）；主控侧与 `engine-lib.sh` 统一落盘 `metrics-cache.jsonl`（兼容 camelCase/snake_case 用量，`FAC_CACHE_FROM_FAC=1` 防重复记行），新增 `fac dispatch report --eff [--json]` 输出 5 项北极星效率基线对照表。
- **增量 CI 分片与漏检熔断（`E2`）**：新增 `scripts/impact.py` 与 `.factory/impact.json` 影响面映射规范（支持规则映射 ∪ 自动推导 ∪ 作者 `_tmp/evidence/impact.json` 扩面，作者不可缩减底线）；单件 CI 仅在全新临时检出跑命中的分片，碰核心/跨平台/超 12 文件、合批、发版、主线推送或 `FAC_INCR_CI=off` 一律 100% 全量；审查或验收已判 `FAIL` 时 CI 自动早停 `SKIP`；落盘 `metrics-incremental.jsonl`，近 20 件漏检 >5% 或连漏 2 件自动熔断回全量并叫醒主控补映射。
- **增量单件验收、返工分级与复审满上限 `SKIP`（`E3`）**：单件首轮验收按命中地图 ∪ 作者风险点 + 1 条相邻回归聚焦，第 2 轮返工聚焦上轮失败项与新改动影响面，第 3 轮起、影响面全量或 `FAC_INCR_ACCEPT=off` 自动回退完整单件全量验收（合批与发版前保持全量）；分支审满 `FAC_MAX_REVIEWS` 轮且无手写新审查单时，自动将审查标为 `SKIP` 直接由独立验收复验上一轮阻断项，消除队列卡死；同步记录验收增量遥测。
- **稳定性与单家族兼容修复**：修复 `scripts/audit.py` 在 `landed.tsv` 短行时的 `IndexError` 崩溃并补回归自检；修复单家族启用（如仅配同一家引擎）遇到历史多作者分支时无法回退同家新会话审验的问题（同时保持 `A9` 与 `ps22` 兼容）。

## 0.12.0-beta.3 · 2026-12-18

- **命令行一屏可读（`cli-health`）**：`scripts/cli_ui.py` 统一排版；`fac health` 默认收成一屏四区块（要处理 / 在跑与排队 / 资源与额度 / 条件与历史折叠），已合分支的老条件自动归档（保护 0 提交新分支与同名复用分支），提供 `--holds` / `--full` / `--json`；`fac dispatch status` 改为对齐表并支持 `--full` / `--json`，修空队列误报与未知选项静默吞掉问题。
- **Stop 叫醒守卫钩子（`wake-hook`）**：`pump.py` 落盘并判活 `.factory/pump/listener.json`；新增 `fac hook stop|status|install`（兼容 Antigravity `hooks.json` 与 Claude Code `settings.json`，自带防死循环保护），`fac dispatch status` 醒目标注“无人接听”；修复 `fac pump` 超过 30 分钟后未续期导致叫醒被暂存、`交活了` 结论误判过期问题。
- **散文规范转硬拦截（`prose-gates`）**：`scripts/engines/git-guard.sh` 与沙箱 `box/bin/{git,pkill,killall}` 机械拦截 `git push/stash/reset --hard/switch -f/checkout -f`（含缩写与短参数组合）及恢复已删跟踪文件；`parse_brief` 拦截空话判据、漏写 `材料：` 行与无理由点名警告；`verify-check.sh` 拦截绝对路径软链；`round_result` 指出审查报告格式错；主桶规范压至 38,000 字节内。
- **单项目质量沉淀闭环（`project-loop`）**：`fac add` 入队前自动跑 `<项目根>/.factory/brief-check.sh`（支持超时与 `FAC_BRIEF_CHECK_TMO`、透出报错、无 `+x` 温和提示）；新增 `assets/examples/split-skill.md` 模板，`fac split` 自动读取项目 `.agents/skills/split-*/SKILL.md` 并执行 4 KB 字节体积告警；园丁巡园模板固定「升硬拦 / 进拆活 / 进验收」三栏；`emit_quality_signal` 改为按 `accepts.tsv` 失败集合去重，无新失败不再每小时刷屏。
- **同家族额度均衡与上游故障识别（`quota-balance` + `enginefault`）**：订阅按家族与归一化近期负载均衡穿插，同家族最宽裕账号到 70% 时排到健康无 `--quota` 订阅后，非单账号点名自动切往更宽裕兄弟账号，免费引擎不再串读同家族订阅额度；`enginefault.py` / `opencode-run.py` 扫描 `driver-remote.log` 并将 `model is unavailable` / `overloaded` 判为上游故障自动换家；`pump.py --ci` 修复 `push` 与 `workflow_dispatch` 双触发自取消；`fac accept` 透传 `rc=75` 与完整作者组。
- **自检提速与稳定性**：`orphans.py`（70s → 1.6s）与 `portability.py`（23s → 4.9s）剪枝跳过 `_tmp/` 并加子串预筛；修复 `pick.sh` `13a`/`13c` macOS 3 秒竞态、`queue.sh` 自动检查残留、`text.sh` 未排除 `queue`/`pump` 与 `__pycache__` 目录。

## 0.12.0-beta.2 · 2026-12-17

- **低一次过不再限宽**：验收一次过低于 30% 只发质量提醒，样本够且低于 20% 自动唤醒园丁巡园；全厂工位、单项目宽度、主控积压三层人为限速取消，改按机器保留阈值（本机 1 核/2G、打工机 10% 核/1G）派活，冷却到期秒级触发。
- **旧挂起自动清理**：已不在 `.factory/queue/` 的旧 `suspended` 记录自动清掉，不再锁死新活（`prune_suspended`，回归 `flow.sh` `f6b`）。
- **检查归工厂、统一叫醒**：作者交活后自动排审查、验收、走查、CI；结果只认 `result.json`，几道都有结果只叫一次（可以合了/要返工/要决定），叫醒统一由 `scripts/wakes.py` 判断；环境失败自动重跑最多 2 次不算一轮，主控停掉/没结论不算轮次，`premise.md` 等闸要文件补上自动解挂。
- **结构化结果表与冲突提醒**：工人用 `form` 逐条填表；表与散文结论相反时记录冲突，泵叫醒与 `fac result`/`fac receipt` 以表为准并显式提醒；无效表带出 `errors` 首条原因。
- **`fac check`**：整套测试、全量 CI 送去有空位的打工机跑，断线换机、退出码原样带回；`FAC_CHECK=远程：<命令>` 让 `fac land` 合并前检查也走远程，主控机只跑单文件。
- **多作者避开与额度自动换家**：写过分支的工人记成一组，审查验收全部避开；免费/订阅/按量收费与额度查询、85%/95% 留队、额度用完自动换家；没有免费工人时提示装 OpenCode。
- **边界闸 `boundary.py`**：删除/拷回、从文件读数、给人看的文字统一走边界函数，自检棘轮只许减；README 中英文同步（去除过时的默认宽度 5 说明）。
- **放置与防跳过反思加固**：任务书 `场所：local/本机` 在试放阶段即收窄到本机且 `FAC_HOST` 优先于 `FAC_PLACE_ONLY`；质量提醒、唤醒园丁、园丁交活与第 3 轮返工叫醒补齐具体失败名单与必做清单，防主控跳过反思；修复 `fac start` P6 试跑对检查归工厂 `要返工`/`要决定` 事件的识别及 `fac check` 看门狗断线竞态。

## 0.12.0-beta.1 · 未发

- **自动返工接上了机器核过的验收结论**。泵派的验收判了没过，泵把验收、审查两边的问题合成一份返工任务书派回作者，不用接手；判了判不了的（没写结论、轮次不对）照收尾核出来的原因叫醒，不换地方白重派。
- **泵自动生成的验收任务书**带上“照样要能用的”一节和“需要：”那一行，照新规矩派得出去。
- 泵自动生成的验收、审查任务书里，作者的原任务书头部改成引用行。以前顶格留着会被当成这一件自己的头部：角色、资源重复，验收被钉回作者那家。
- **泵按类型派活**。任务书头部多了六行可写：类型、地盘、预估、风险、急、批（`fac types` 看类型表，`fac split` 照七步拆活）：地盘重叠的排队，同时在做的主活有宽度上限，预估超 60 分的活不收、先派开路活。时限还是任务书写了就算数；没写才按类型给。`FAC_FLOW=off` 回到老做法。
- **自己接一家工人更容易**：zcode、devin、pi 的启动脚本共用一份 `engine-lib.sh`（沙箱、转发都在里面），远程机器上要带的工具包、密钥遮蔽和启动脚本的分类探测也补齐了；接法写在 `scripts/engines/README.md`。
- **界面截图进证据包**：`fac ui shots` 按页面清单把各页、各状态、各宽度截下来，写截图和量数（manifest.json、measure.json）；连浏览器的部分是仓库自带的 `scripts/ui/cdp.mjs`，界面子命令都从 `fac ui <子命令>` 进。
- **工人能生图**：任务书写“需要：生图”，fac 在主控机沙箱外面起一个转发，工人只拿到一次性令牌和本机回环地址，密钥不进沙箱；生图配置派工时现看，上游给的相对图片地址也接得住。
- **开工流程（`fac start`）和 0.12 的泵合在一起**：老项目在测试版照旧只提示不拦，`0.12.0` 正式版起才拦；开工试跑（P6）不计进“等主控处理满 3 件”的刹车，也不自动返工——审查、验收判了没过就停下来报给主控，修好再敲 `fac start` 重试。

## 0.11.0-beta.14 · 未发

- **选工人先用免费的，订阅的按剩余额度均衡**。启动脚本写一行 `# 收费：免费|订阅|按量`（本机 `FAC_COST_<家>` 能盖过）：免费的先，几家轮着来；订阅的挑“剩得多、快重置”的先用；按量的最后。任何一个额度窗口用过 85%，只留给标了优先的活，95% 停派。
- 启动脚本可以支持 `--quota` 报额度，10 分钟查一次；`fac agents` 和 `fac dispatch status` 每家一行写收费方式、用了多少、几点重置、按现在的用法哪天用完。查不到照旧派活。
- 免费工人把一件活做砸一次，下一次自动换订阅的；额度用完有别家能接就马上换，不原地等（#74）。
- 凡写过这条分支的工人都算作者，审查、验收全部避开；`改动作者：` 能写几家（#73）。
- 带理由点名的工人只是最近限过流，不换人；真用完才换。“只有那家能做”的等它恢复。
- 没有免费工人时，`fac init`、`fac agents` 给出装 OpenCode 的一条命令。

## 0.11.0-beta.13 · 未发

- **检查这一段全归工厂：审查、验收、走查、CI 不叫醒主控，有结果只叫一次**。作者交活，工厂按作者任务书的判据、功能地图碰到的行、改动文件生成审查、验收任务书（改了界面加走查），主控事先写好的优先；项目有 CI 的自己推一条临时检查分支跑一趟，跑完删，没有 CI 的写明跳过。环境失败、证据没拉回、没写结论、CI 排队被取消自动重跑最多 2 次，不算一轮没过。几道都有结果只叫一次：全过是“可以合了”（改了什么、各道结果、证据、挂着的条件、要敲的一条命令），有没过的是“要返工”加一份去重合成好的返工任务书草稿，不自动返工（`.factory/config` 写 `FAC_AUTO_REWORK=on` 的照旧自动）。`fac dispatch status` 一件事一行写清走到哪。“队列空了”并在那一次的末尾。
- **工人交活改成填表，不再交一篇散文**。任务书里写了 `A1 [测试] 怎么做 → 期望` 这样带编号的标准，工人就用 `form` 命令逐条填：测试类由脚本自己跑命令、记退出码和提交号，别的要附证据文件，问题按固定格式记，最后交 `PASS / FAIL / BLOCKED / ENV` 之一。收活时主控拿 git 和文件再核一遍，对不上的不算数。没写编号的老任务书照旧。

## 0.11.0-beta.12 · 未发

- **新命令 `fac start`：开工流程一次走一步，没走完不收活**。按 M1、M2、P1 到 P6 的顺序核，停在第一个没过的，只说这一步做什么、敲哪条命令、过了是什么样子。`fac add`、直接放队列、调度收活三处用同一道关，写理由绕不过，只认用户原话和急修。小活走短的一档（`--小活`：M1、M2、P1、P3，一次一件，不发版）。已经在用工厂的老项目这几版只提示，0.12.0 起才拦。
- 目标、版本写好了还没推上主线，`fac start` 先叫提交推送（给出整条命令），再叫派工人；验收 skill 建好后给出合进主线的那一条命令；模板给绝对路径。从空仓库只照它打印的命令敲，自检里真走到头。试跑停过一回，修好再敲 `fac start` 就重试；运行记录放 `_tmp/factory/start.json`，不进 Git。
- **只有一家工人也能开工**：验收用同一家新开的会话，台账、回执、合并说明都标“同家验收”。装了第二家就必须换家验；第二家只是额度用完在歇，就等它。碰数据、权限、钱、对外接口的活，只有同家验收不够，合并前要用户一句话。
- `.factory` 只是落后远端主线、本地没改过的，自动对齐，不再当“项目配置不一致”拦下；两边真有分歧的照拦。
- **探测超时不再一口咬定机器连不上**：机器上的活 3 分钟内还有动静，就照旧派；探不到先用两倍限时再试一次，前两次只歇 60 秒，连着三次才歇 5 分钟；几台同时超时、或者主控机自己太忙，不怪机器。冷却时只说“连不上，几秒后再试”，不再列一串缺这缺那。
- CI 自检拆到几台机器上跑：Ubuntu 3 份、macOS 4 份，最后由 ci-ok 核每一份都过。合并、放行、发版照旧认整趟结论。本机 `fac selfcheck` 用法不变。

## 0.11.0-beta.11 · 未发

- **工人自己出毛病，工厂自动换人，不再叫醒主控**（#75）。模型下架、登录失效、上游 5xx、一步没干就退，都算工人的毛病：马上换另一家接着做，这家全厂先歇着，到点放一件试试。验收、审查照样避开作者那家。只有一家都派不出去、或者要登录时才叫醒。
- 同一句叫醒一小时最多一次；只有钟点变了也算同一句。一件活在等别的活做完，不再报“派不动”。
- `opencode` 带错误码退出时，写明是哪种毛病，调度照它换人。
- 修：`opencode` 做长活时上下文满了会自动压缩再接着干，原来把压缩后的那句提示当成做完，几分钟就收掉还算做成。现在等它真做完。

## 0.11.0-beta.10 · 未发

- **新命令 `fac board`：一页网页看清工厂现在怎么样**。读本机已有的登记、占用、费用和合并记录，生成自带样式的静态页（默认 `~/.config/factory/board/index.html`）；`fac board --serve [端口]` 只监听本机，每 60 秒刷新，数据按看的人的时区显示。首行改成“现在 N 件在跑，N 件在等。近 24 小时做成 N 件，合了 N 件。”，数字不上色；两张图固定 12px 字、约 160px 高；调度室每轮把占用账里活着的件数记进 `~/.config/factory/dispatch/running.tsv`（最多一分钟一行、只留 8 天，写失败不影响派活），同时在跑有采样就按每个小时桶的最高值画，没采样的时段留空并写明从几点有记录，没有采样照旧按做完的账本估算并写明，折线末点是真圆；没做成按超时、中途停掉、没起来、工人报错退出、其他、原因没记分，验收/审查判不通过算做成并单列“验收没过”，额度用完和转进队列不算做完也不算没做成，近 7 天比例同一口径。机器加上本机排第一，占用账里的 local 和登记里的本机合成一行，正好占满不标橙、超过总核数才标；在跑和在等去掉项目列，没开工的留空，等着的原因补清；按工人加“现在”显示额度冷却到几点（按浏览器时区），没用过但启用的工人也列，不在启用名单或启动脚本没了的写“已停用”；项目表加“没合”（写代码做成了、本地分支还在且没合没清），git 读取限时 2 秒、超时留空；表头改短名（做成、合了、没合、做成率、通常多久）。公网用 `fac board --serve [端口] --key-file <文件>`：钥匙一行至少 24 个字符、权限 600 才启动；第一次 `/?k=<钥匙>` 对了种 sha256 的 HttpOnly/Secure/SameSite=Lax 一年 cookie 并 302 到 `/`，之后认 cookie，没有或不对一律 404；`/health` 免钥匙只回 ok，响应带 `Referrer-Policy: no-referrer`，访问日志抹掉 `?k=` 的值；不给 `--key-file` 照旧。`--serve` 启动时按本机/远程无桌面环境打印该怎么打开；服务只监听 127.0.0.1，远程穿透由用户一侧选 `ssh -L` 或已有隧道/反向代理，仓库不带通道配置。
- **接入 OpenCode CLI 当工人（`opencode`，实测过写文件并提交）**：默认用免费模型 `opencode/deepseek-v4.1-flash-free`，不登录就能跑，可用 `FAC_OPENCODE_MODEL` 换（如 `opencode/muse-ember-1.1-free`）。每轮通过 `OPENCODE_CONFIG_CONTENT` 传配置，把 `model`、`small_model`、压缩和起标题的 agent 都锁在选定模型上，`enabled_providers` 只放行它的 provider，不写用户自己的配置文件。支持 `--probe`。报告取最后一条非空 `text`，原始事件存 `raw.ndjson`，用量存 `usage.json`；空回复或最后是 error 事件不算做成。看到最后一条 `step_finish` 且 `reason=stop` 后 60 秒还不退就收掉整组进程、按做成算；短限流 429 会等一会儿用 `-s` 接着跑（最多 4 次、间隔递增、不越过总时限），撞过写 `ratelimit.txt`，一直限流写 `cooldown`（有恢复时刻用它，没有记一小时后）和 `quota-exhausted.txt`，非 0 退出。
- **同一个模型的两家不能互相验收**：启动脚本开头写一行 `# 同一家：pi`（独占一行、顶格），`scripts/fac` 的 `fam()` 和 `scripts/places.py` 的 `family()` 都认，验收、审查、选人、返工避开、发版放行按家比；额度冷却、并发上限、派过几件各算各的，命令和登录按自己的脚本查。链子和自指不死循环。没写这行的和以前一样，随带的 `opencode` 默认不写。`scripts/engines/README.md` 给了另接模型的小脚本（`opencode-ember`）完整例子。
- 工人清单、规则表、场所探测和 README 中英文都补上 `opencode`。
- **“需要：”写了工厂不认识的词，当场就说**。以前会当成所有机器都缺这个工具，一直排着没人知道；现在 `fac add` 拒收并提示相近的词，直接进队列的由泵挂起并叫醒。别家仓库的 issue 编号和网址、前面写着“上游”的编号，不再算成本仓库的需求。
- **说明书改成“主控和工厂怎么配合”**（`references/dispatch.md`）：主控写清要什么、怎么算做完，工厂决定谁做、在哪做。主控不指定工人和思考档，例外只有用户点名、对照试验、只有那家能做。任务书模板的判据改成逐条编号，标明验法和期望看到什么。
- **等额度时改了任务书，不用再等旧的那一轮跑完**。一件活额度用完在等恢复，主控往队列里放了改过的同名任务书（第 2 轮要求）时，泵会删掉等额度登记让旧的退出，按改过的任务书重新派，不再先拿旧任务书跑一整轮再跑新的。旧的那一轮收尾时不当失败、不占重派名额，也不叫醒；内容没变的照旧等到恢复。工作树里的进度留着，新一轮接着用；那家还在冷却就给别家，引擎写了理由点名的照旧等。

## 0.11.0-beta.9 · 2026-12-16

- **远程的活在写证据、接着改同一个文件时，不再误报“20 分钟没进展”**。以前只看输出日志长短和改动文件的个数，验收人一直在留证据也像卡住。
- 自检里一条卡秒表的断言改成数调用次数：慢机器上不再偶尔红。

## 0.11.0-beta.8 · 2026-12-16

- **`fac dispatch status` 和 `fac health` 写明排着的活在等什么**：等哪件先做完、那件在不在跑，还是没机器放得下。以前只有“排队 1，最久等了 41 分钟”，看着像卡死。
- 等额度恢复的登记带上进程启动时间：进程号被别的程序占了，不再误当成“还有人在等”。登记写坏了，体检照样能跑完。

## 0.11.0-beta.7 · 2026-12-16

- **派活只留一个入口：放进队列**。主控写好任务书（开头几行是头部：角色、时限、类型；引擎默认不写，点名才带理由；可选放哪台 `场所：`、插到最前 `最前：是`、`短验收：是`、`作者工作树：`、账上查不到谁写的改动写 `改动作者：`），`fac add <活名>` 核一遍放进队列，说一声前面还有几件；`fac pump` 等结果。缺角色、时限写错、同名已在队或在跑，当场说清怎么写，不放进去等它失败。验收任务书缺“需要：”“照样要能用的”也一样当场退。
- **任务书的“引擎：”要带理由才算数**。只写一个工人名字、没写理由（如 `引擎：pi 用户点名`）时，不当写明写：`fac add` 当场提示，泵派活时按 `FAC_PREFER`、各家额度和最近派过多少挑，并在派工那行说一句“任务书写了 pi 没写理由，按规矩挑了 X”。任务书里写明理由就照写的派（写死的遇上额度用完还没恢复时仍会给别家）。模板和说明里改成默认不写引擎，点名再写理由。
- **调度室按角色和任务书头部的“类型：”一起挑人**：`FAC_PREFER=小改=pi` 时，写 `类型：小改` 的作者活先给 pi，别的作者活不受影响；这家在冷却、最近限流过、或者同时并发满了就先给别家。验收、审查照旧不给作者那一家。项目地址在 `FAC_AVOID` 里避开的那家，自动选、优先、类型、写死的都不派（除了没别家）。某家最近一次限流（输出目录留下 `ratelimit.txt`）也会记下来，当成额度快用完先让别家，不等彻底用完才换。
- **`fac dispatch status` 多一行**：今天各家各接了几件。问远程工人进度的间隔 `FAC_DRIVER_POLL` 默认从 5 秒改成 15 秒，自检夹具里明写小的，跑得更省。
- **从外面敲 `fac run`、`fac accept` 不再起工人**：转成放进队列，命令行上的引擎、秒数、角色、`--short` 照样带过去（写进头部），`FAC_HOST` 变成 `场所：`、`FAC_FACTORY_MISMATCH` 变成 `绕过：项目配置 <理由>`，带不过去的环境变量点名说出、不悄悄丢。退出码 64 的意思是“排进去了，还没跑”，和跑完的退出码分得开。这两个旧写法下一版删掉。
- **没有绕开队列的例外，也不加“直接派”的开关**。真正把一件活跑起来的那段成了内部零件，只有泵、调度室和 fac 自己（巡园、建验收 skill、换场所重选、等额度恢复后接着跑）调得动；外面环境里伪造记号没用。调度室没在跑时 `fac add` 照样放得进去，并说一句 `fac dispatch on` 怎么拉起来，或者 `fac pump` 自己从队列派。
- 发测试版时，另一家对这个提交验过 VERIFIED 的也放行（`fac ready <验收活名> --beta`）。以前只认审查 YES，而审查满两轮就不让再审，改完最后一处反而发不出去。

## 0.11.0-beta.6 · 2026-12-16

- **参考资料里有中文或带空格的文件名，收尾不再卡住**。以前会把 `_ref/` 里这种文件当成“远程还有没提交的东西”，占用一直留着，同一件活派不出去。从 `_ref/` 里改名出来的产品文件不算参考资料，没提交也照样收回来。
- 在等额度恢复的活，不再误报“收尾卡住”“干完没人收”。
- 发版时认回执：头一件是纯文档、后面几件和它合开一张回执的，也认得出。验收人写“与本改动无关”时冒号后多个空格也认。
- **巡园默认只在本机跑**（#34）。巡园要读的是本机上的台账、费用记录和最近几件活的报告，这些不在仓库里：派到远程机上，工人读不到，写的结果也拿不回来，以前却显示成功。现在 `fac sweep` 不写去哪儿就只放本机，本机忙就排队等。用 `FAC_HOST=名` 明写了要去别处也照办，但会先核对这些材料带不带得过去，带不齐就不派，并说缺哪几样。
- **巡园没交结果不再算成功**。巡园的活目录里没有 `weeds-new.md`，就不算做成（退出码是 1），并说缺哪个文件、怎么重跑。`fac swept` 只认最近一次巡园目录里的结果，那一次没交就拒绝、说清是哪一次；以前会把更早一次留下的结果捡来，记成“巡过了”。`fac health` 也会提醒最近一次巡园没交结果。
- **自检的跨平台检查补了漏、去了误报**。查 macOS 自带 bash 3.2 下会出错的那种 `case` 写法时：行尾注释、here-doc 里的括号不再算数（以前括号外面写对了的 `case` 也被报）；补上两种以前漏掉的写法——`case … in` 写在行尾、分支另起一行没写左括号，和 `<(case … in 甲) …)` 写在一行。

## 0.11.0-beta.5 · 2026-12-16

- **一件活不会再把整个调度室卡住**（#67）。有件审查中途撞过限流、等了一会儿最后做完了，却被当成“额度用完”退回重派，重派又被闸拦下，一直转圈，全机所有项目停派了 15 分钟。现在：做完的就照收，不看中途那张限流标记；真用完额度的退回队列，记着几点恢复，到点再派（有别家能接就先给别家），只说一次；连着 4 次都因为额度没跑完就停下来叫人。同一轮里一件活反复起，先放下这个项目，别的项目照样轮到；一轮里一个项目最多派 20 件。调度室每走一步都报一次活着。攒下的一模一样的叫醒合成一行。
- **作者活和它的验收可以一起放进队列**（#66）。验收任务书写“依赖：<作者活>”，作者交活就派验收；以前会等它合并，而合并又要先过验收，互相等到永远，也没有提示。一起入队的，也不再误报“没配验收”。
- **`fac dispatch status` 写明哪件在等额度、到几点**。以前只看得到“跑了 196 分钟”，像卡死了。
- **验收人写着“与本改动无关”的地图行，不再一条条挂成合并前条件**（#65）。以前地图 22 行的项目，一次验收多出十几条“没走到的功能地图行：…：与本改动无关”，真要办的条件埋在里面。现在写着无关的并成一条“验收人判定无关的地图行（N 行）：甲、乙…”，主幕僚兑现这一条就行；没写原因的、写走不到的照旧逐条挂。防滥用：这次改动碰到的文件，在地图那一行里列着却写成无关的，不并进汇总，单独挂并点名“改动碰到了哪个文件”。
- **合并成功以后，顺手收掉“只剩文件”的占用**。作者活在远程交了提交、本机分支分叉拉不回来时，占用登记会留着护住远程目录；主幕僚自己把内容捡回来合进主线以后，这条登记和远程目录以前没人收，几小时后还在，看着像跑了几个小时。现在 `fac land`（单件和批合）合成功以后会看这件活有没有这种占用：远程那份提交已经在本机、对得上丢弃记录，就自动收掉并说一句；对不上、连不上的留着，说清留了什么、怎么收。收不掉不影响合并。
- **发版分支件数多时，认回执快了**。40 件各有回执的以前要 20 多秒，现在 1 秒多；13 件合开一张回执的也认得出。另修一处：查不清这段有哪些提交时，以前被当成“没有要认的”放行，现在照拦并说原因。

## 0.11.0-beta.4 · 2026-12-15

- **活停了，它自己开的浏览器、服务也跟着停**。以前只停带着这件活令牌的进程，工人另起的会留在删掉的目录里一直跑：有一个占了 6.5 个核一小时四十多分钟，调度以为那台机器满了，不再往上派活。现在按工作目录认，每次派活前也顺手扫一遍。
- 工人在远程打的标签，收尾时也取回来。
- **`.factory` 不进 Git 的项目，作者活不用再一件件写理由**（#64）。公开仓库里 `.factory` 只放本地的，用户点头后在项目里跑 `fac factory local --ack <用户原话>`，记在本机。以后派作者、合并不再拿 `.factory` 和主线比，只查本地那份齐不齐。主线上又出现一份 `.factory`、或者只写在项目自己的 `.factory/config` 里，照样拦并说清；`fac factory` 列，`fac factory rm` 撤。
- **验收结论写成 `verdict.txt`、`verdict.md` 也认了**（#50）。以前名字不正好叫 `verdict` 就记成判不了；一份都没认出来时，会把证据目录里像结论的文件（比如 `result.txt`）点名说出来。
- **写句理由就能绕过验收的口子关了**（#55）。`FAC_NO_ACCEPT`、`FAC_ACCEPT=off` 不再起作用，合并、批合、发版前一律要这份改动的 VERIFIED 回执。同时给了三条快的正路：验收过以后又改几行，`fac accept … --short` 只验差异；只改普通文档、版本号的，合并时脚本自己认定；你本人看过的，照旧用你的原话开回执。发版分支按段认：单件验过的修复后面跟个升版本号的提交，不用整段重验。
- **验收任务书要写一节“照样要能用的”**：收紧权限、护栏这类改动，列出平时能用、改完还得能用的；没有就写“没有收紧”。
- 自检自己也改了：一开头先用本机的 bash 过一遍语法（装了 `bash3.2` 的再用它过一遍），语法错几秒就红；一片卡住超过 25 分钟会自己停下、把输出打出来（`FAC_SC_MAX` 可改）。

## 0.11.0-beta.3 · 2026-12-15
接着修**活停在半路**。

- **队列任务书头部可以写一行 `绕过：项目配置 <理由>`**（和角色、引擎那几行放在一起）。只对这一件、这一版任务书有效，照记进 `bypass.tsv`。理由空的、名单外的闸（验收、审查、合并、发版一律不开）、写在正文里的都不算，当场说。工人拿到的任务书里没有这一行。
- **闸拦下时，叫醒的第一句就是停住的原因**，接着是该加的那一行，日志路径放最后；不再叫人把理由写进机器级的配置（那会让这台机器上所有项目一起放行）。
- **远程留着上一轮的旧目录，不再挡住同名活**：里面干净、提交早在本机的，直接接着派；有没提交的东西照样拦着不删。
- **大成果拉得回来**：几件活共用的通道上，先打包再限速取。以前几十兆的提交每次断在半路，还连累同一台上别的活掉线；没取回来时也不再说“留在本机、没丢”。
- **机器少留空位**：跑稳的活按登记核数的三成扣（以前四成半），照近两天 176 件活的实测定的；机器真忙时照旧按实测。
- **`fac dispatch join` 先查一遍主检出的 `.factory` 和主线一不一致**，不一致当场说清；join 照样成功。
- **调度室派的验收，过了就能接着合**（#59）。以前过了也开不出合并要的回执，只能重验一遍或绕闸；没过的会把没过的是哪一条带回来。
- **合进一件，后面几件的验收不再跟着作废**（#63）。隔壁行变了不算你改的；代码周围的实现变了仍要重验，旧回执继续认。

## 0.11.0-beta.2 · 2026-12-15
专修一件事：**活干完了没人知道**。调度室上线第一天，四个项目有八件活干完以后没通知或晚了一个多小时，主会话干等。

- **远程没收干净的活，结果照收照通知**。以前收尾一失败就一直算“在跑”，永远没人收；工人确认停了的也不再占着核，后面的活不用白排队。
- **活名带中文的远程活能收干净了**。远程临时目录和证据目录的中文名以前被写成一串转义符：目录删不掉，验收证据也悄悄没拉回来（工厂自己起的“×-验收”全中招）。
- **作者交活、一道验收通过、两道都过可以合了，都会叫醒主会话**。以前没配下一道的，只写在日志里。
- **验收写的 VERIFIED、NOT_VERIFIED 认得了**，不再一律报“判不了”。
- **第二轮结果和上一轮一字不差，也照样通知**。以前同一句话只说一次。
- **时限照任务书写的给**。任务书写 90 分钟就给 90 分钟，以前泵一律掐在 30 分钟，还往任务书里加一行 30 分钟。
- **调度室重启，等着的主会话接着等**（2 分钟内），不再以为没事了。
- **主会话自己派的活，调度室不再接手**。以前主会话停掉自己派的活，调度室会把它塞回队列重派一份。
- **工人干完、收尾卡住超过 10 分钟，也会叫醒主会话**，报告先能看。
- 停一件远程活只停它自己的进程，不会照着继承来的令牌停到别人；停不掉的不再当成停了。活名里不许带空格、引号、`$` 这类命令行记号。
- `fac health` 多报一样：干完 5 分钟还没人收的活。

## 0.11.0-beta.1 · 2026-12-15
机器自己选、活自己接着派，几个项目不再互相抢位子。

**派活**
- **活放在哪，自动选**：登记过又授权的机器（本机、远程打工机、共享机）里挑放得下的，打一行说明放在哪、为什么、怎么改。先看放哪用 `fac plan`。
- **调度室**（`fac dispatch`）：一个常驻循环替这台机器上的所有项目按份额派活，等太久的提到最前，一个项目出毛病不连累别的。`on` 要 Linux 的 systemd；Mac 上用 `fac dispatch run` 开在前台。
- **泵**（`fac pump`）：把任务书排进队列，空出位子就派；写完自动接审查和验收，要人判断时才叫你。
- **派工前先试读材料**：任务书里“材料：”写明的文件、提交、分支，工人在沙箱里读不到就不派，当场说清是哪个。
- **快速档、优先给谁**：`<家>-fast` 赶时间时点名用；`FAC_PREFER` 写哪类活先给哪家。
- **额度用完，到点接着跑**：被打断的活进度留着，恢复以后自己接上。
- **自己加的工人也去得了远程**：启动脚本写明用的是哪个命令就行。

**远程**
- 远程打工机的驱动进了仓库；结果断了能续传，拉不回来会说清怎么再取。
- 本机压过提交、变基以后再派同一台，不再误拦（#34、#35）；那份不要了用 `fac health --drop`。
- 派工前看磁盘和 inode，用完的目录自己清，说不准的留着。
- 公司内部平台上的项目，可以经你自己账号下的私有 GitHub 仓库中转。**缺省关，要你同意才开**。

**验收和合并**
- 验收证据由机器核，结论只认结论文件；证据没拉回来就说没拉回来，不当成没验（#42）。
- **条件分两档**（#23）：合并前没兑现合不了，发版前没兑现发不了；兑现要逐条写清怎么做到的。
- `fac land --batch`：攒几件只跑一次 CI，红了自己找出是哪件、剔掉再合。
- 网页活验收时要不要真点，二选一写明（#17）。

**工厂自己**
- 项目配置只认主线上的那份（#9）。
- 自检拆成一节一个文件并行跑，快一半以上。

**还没在真环境验过的**：Mac 当远程打工机时的自动清理；GitHub 中转。

## 0.10.3 · 2026-12-13
修 bug：派工看不出机器其实跑不动。

- **宿主机收走的 CPU 算占用**：突发型云机器额度用完后，CPU 有一半以上被宿主机收走（steal），以前派工准入把这部分算成空闲，照样往本机放活，结果负载堆到核数的好几倍。现在算作占用。`fac resources` 显示收走了多少，`fac health` 超过两成就提示，并按派工记录列出近一天本机、各台远程各多少件（远程的记录由远程扩展写）。
- **登记了几台远程就探几台**：`fac plan` 探远程机用的 ssh 会吃掉 hosts 文件后面的行，登记两台以上时只探得到第一台。
- `fac resources` 列出每台远程打工机的核数、负载、内存和装了哪些工具（node、java、docker）。

## 0.10.2 · 2026-12-12
只改说明，功能没变。README 中英文按实测结果更新：

- **省额度**：用的是 Claude Code Max 订阅（100 美元一个月），4 个项目并行跑了一整夜，周额度只用掉 7%。配图上的数字一起改了。
- **主管**：Claude Code、Codex、Antigravity 当主管都实测走通过，去掉了 Codex 的“还在试”，加上 Antigravity 的用法。
- **工人**：实测过的有 Devin、ZCode、Pi、Antigravity、Codex；DeepSeek Harness 还没实测。

## 0.10.1 · 2026-12-12
修 bug（#8）：审查轮数闸按分支累计，用户在审过以后加了功能，新加的部分一轮没审也被当成复审拦下，只能写理由绕过。

- 派审查时写 `FAC_NEW_SCOPE=新加了什么`，轮数从这次重新算，不记进绕闸。要真有新东西：和上次说的范围不一样、上次审完以后改过代码，否则照样拦。
- 这句话连同上次审到的提交，会自动写进任务书，审的人对着差异把新加的部分当第一轮审、旧问题只复核；名不副实（其实只是在改旧问题）的单列一条 [中]。同一条分支第二次起再说范围变了，记一笔绕闸。
- 同一个原因的另一面：轮数按分支名记，以前用过同名分支（比如上一次的 `hotfix`）审过的轮数，会算到新分支头上。现在只算这一代：这个分支名用 `fac land` 合过，或某一轮审的提交已经在主线上（发版审的就是发出去的提交），那一轮和以前的都是上一代，不算；压成一个提交合并也认得出。这一代的照算，改署名、合主线都不清零。
- `fac health` 把“说过范围变了”单列，不和绕闸次数混在一起。方案设计第 6 步同步写上。

## 0.10.0 · 2026-12-12
0.10.0-beta.1 转正式版（没等满 3 天，按维护者要求提前转）。感谢升哥（[@Pidan0](https://github.com/Pidan0)）的 PR #4，已上贡献者墙。转正前另补了：

- **没有孤儿文件**：开工前每一步的做法里都写上自己的示例在哪（`assets/examples/<那一步>.md`），`fac stage` 没写全时直接打出模板、示例和写法规范的路径。自检新加一项：每个规范、模板、示例、脚本都要能从 `SKILL.md`、`fac`、快捷命令顺着引用找到（`scripts/orphans.py`）。
- **发版查贡献者**：上一个正式版之后合进来的别人的 PR，作者不在中英文 README 的贡献者墙上，`scripts/release` 不让发。
- macOS 上认主管、自检插行的两处问题；脱敏查内网 IPv6 时，句末带标点的也拦得住。

## 0.10.0-beta.1 · 2026-12-12
Codex 也能当主管了，工人多了两家（来自贡献者升哥的 PR #4，维护者改过再合）：

- **Codex 当主管**（还在试）：`npx github:DwDestiny/agent-factory --codex` 装进 `~/.agents/skills/factory`，在 Codex 里说“开工厂”或 `$factory 梳理业务`。谁当主管：写了 `FAC_LEAD` 就听它，在 Claude Code 里跑的是 claude，从 `~/.agents/skills` 路径叫的是 codex；不按文件实际放在哪判断，`npx skills add` 的装法下 Claude 照旧是 Claude。
- **新工人**：Antigravity CLI（`agy`，实测过写文件并提交）、DeepSeek Harness（`dsh`，照文档接的，没实测）。Codex 工人加了 `--ephemeral`，仍没实测。
- **第一次用先列资源**：新用户第一次开工，`fac health` 会提醒主幕僚把能用的工人和机器列给用户看；用户定了用哪些，`fac agents use <名字…>` 记下。
- `fac agents` 看本机候选工人；`FAC_LOCAL_RUN=on` 只在本机派工，不走云端、远程，也不推备份。
- 工人报告按字节截尾时，不再把中文截成乱码。
- **提 issue**（`/factory-issue`，`fac issue`）：用工厂时发现没照规矩做、规矩有漏洞，照 `references/issue.md` 整理：分清是哪一种、脱敏、查重，给用户看过再 `--send`。漏了本机路径、邮箱、密钥、项目名的不让发。
- **验收关卡写进脚本**（#7）：项目的验收 skill 不齐（`verify-check.sh` 现在要求“替身盖不住的”一节、功能文件四节都写了内容，只有标题的空壳不算），`fac accept` 不派（空仓库先做最小程序：`FAC_NO_VERIFIER=理由`）。验收守则删掉“没有就自己想办法”的退路，最多判 INCONCLUSIVE；功能地图按“形态 × 入口”每个组合一行；报“跑通”要附走了几行、没走几行。
- **开工前几步的文档和图，有了写法规范和整套示例**：`assets/examples/` 放“写法和图的规范”（第一屏写结论、编号能引用、一个东西一个名字、各份多长；泳道图、状态图、系统图、页面流程图各该怎么画、不要怎么画），和一套填完的“小区报修”：定义、必要性、业务图（两张泳道图）、方案、版本、目标。`fac stage` 多查两样：方案里要有系统图和页面流程图，业务图的场景要编号；自检会拿示例跑一遍，模板改了示例没跟上就报错。
- **泳道图要放真图**（#6）：业务图模板去掉 mermaid 示例，改成用 `assets/swimlane/swim.py` 出图放进来；`fac stage map` 查泳道图一节有没有图。

## 0.9.0 · 2026-12-12
0.9.0-beta.1 转正式版（没等满 3 天，按维护者要求提前转），内容见下一节，功能没有再改。

## 0.9.0-beta.1 · 2026-12-12
开发改成按版本走，每一版发之前先让“刁钻用户”走一遍：

- **排版本**：不是一个小功能的，方案定下来（或开工时）就写 `.factory/versions.md`：每一版发完谁能做成什么、含哪几件、怎样算完。告诉用户一声就照着做，不等点头。`fac stage design` 会连它一起查。
- **发版前体验**（`/factory-trial`）：每个角色扮两三种人，拿成品从头办一遍事；问题汇成清单，分这版修、以后修、要用户定、核实过不修。清单先告诉用户，再修、再验、再发。
- **`fac trial`**：清单写全了、这版修的每条都复验过才算过。有版本规划的项目，`fac ready` 要先过它；确实不用写 `FAC_NO_TRIAL=理由`。
- 说明重写，围绕从想法到上线的全链路讲；配图换成新的一套（全链路、省额度、发版前体验、贡献者墙），贡献者一栏改成“贡献者墙”，列了想上墙可以挑的活。
- 在工作树里跑 `scripts/release` 也找得到放行记录；安装目录能写不能进时，也一句话说清。
- 发版流程里原来的“预发探索”换成发版前体验。为腾字数，删了几处和别处重复的说明；发版前体验的文字单独算额度（3200 字节）。

## 0.8.1 · 2026-12-12
- 修：活名带 `/` 或 `..` 时，`fac run` 清理旧目录会删到工作树外面。现在这样的活名直接报错。
- 修：安装时配置目录没有写权限，不再吐一大段报错，改成一句话说清。

## 0.8.0 · 2026-12-12
0.8.0-beta.1 转正式版（没等满 3 天，按维护者要求提前转），内容见下一节。另外：

- 快捷命令参数写错会报错，不再照装；跳过某一步的理由不加引号也能记全。
- 说明里补上从想法到上线的全流程，和省额度的实测：4 个项目并行跑一整夜，Claude Code 周额度只用掉百分之十几。

## 0.8.0-beta.1 · 2026-12-11
工厂往前接了三步，从“我有个想法”就能开始：

- **定义业务**（`/factory-define`）：要办成什么事，怎么算成。
- **必要性分析**（`/factory-worth`，可选）：自己的项目，先查竞品和缺口、算清账，再决定做不做。别人已经定了要做的不用走。
- **梳理业务**（`/factory-map`）：角色、泳道图、SOP，再拿真实场景走几遍补漏。
- **方案设计**（`/factory-design`）：功能、系统、页面、架构，最后出施工单。

每步都写了怎么做、交什么、怎样算过，附模板。从哪步开始都行，想跳就跳；`/factory` 还是直接开发。`fac stage` 看走到哪了。

## 0.7.0 · 2026-12-11
- **支持 macOS**，系统自带的工具就够，不用另装。
- **多了两家工人**：Pi 和 ZCode，装了就能用。
- 以上都来自 [腹肌凡](https://github.com/McBonB) 的贡献（#2、#3）。合的时候补了几处：macOS 26 上目标审查会漏、超时停不干净、旧版 ZCode 会报错或卡住。
- 说明里加了“贡献者”一栏。

## 0.6.1 · 2026-12-11
- 修：没有 systemd 的机器（比如容器）上，工人还在跑，更新却照样换版本。
- 修：旧版本派的审查，`fac ready` 会误报“审的不是这个提交”，现在会说清要重派。
- 审查别人提的 PR 也照审查守则来，报告要逐层写结论。

## 0.6.0 · 2026-12-11
加了三道审查：

- **开工前：清楚了吗**。先写清给谁用、怎么走一遍、怎么算成，没说清的新项目不派人写代码（`fac goal`）。已经在干的老项目不受影响。
- **动手前：做法对吗**。难回头的设计，派没参与的一家照五个问题审，没过审不派人写。
- **发布前：拿得出手吗**。`fac repo` 一条命令给仓库做体检；再派一家扮成第一次听说它的人，从安装用到底。两样都过，`fac ready` 才放行。

另外：

- **审查守则**：查什么、怎么查、怎么排轻重、怎么判 YES 或 NO，写成一份。派审查时自动附上，也能单独交给审查机器人用。
- **审查说 NO 就合不了**：改过才行；核过是审查错了，写明理由可以驳回。
- **急修快车道**：用户正被影响的 bug，写 `FAC_URGENT=理由` 就不用等巡园和前两道审查。验收不能省。
- **给闸门打分**：`fac gates` 看每道闸拦过几次、被绕过几次，没用的就改或删。
- 审查轮数用完，不等于可以合：剩下的问题修完，要换一家重跑一遍上一轮的复现。
- 敲错命令、路径、角色时说人话并报错，不再装作成功。
- 仓库补上了贡献说明和安全说明。

修了审查、验收超时后什么都没留下的问题（#1）：

- **查到一条记一条**：本机跑的审查、验收、调研被掐断，已经记下的也在。
- **到七成时间会提醒工人收尾**，工人每记一条都能看到还剩多久。
- **超时会说清**：最后一次动手是什么时候、记下了什么、接下来怎么办。
- `fac ready` 自己认审的是哪个提交，任务书里不用再写提交号。
- **看门更准**：工人卡住、只是反复重试，`fac watch` 现在报得出来。

## 0.5.2 · 2026-12-11
- 安装命令改成通用的 `npx skills add DwDestiny/agent-factory -g`。主分支从此就是正式版，不用再写 `#stable`。

## 0.5.1 · 2026-12-11
- 目录改成标准 skill 结构：脚本在 scripts/，流程在 references/，模板和图片在 assets/。`fac` 的用法不变。
- 支持用通用的 `npx skills add` 安装。
- README 重排：安装命令放到最前面，修好显示不出来的版本标识。

## 0.5.0 · 2026-12-11
第一个正式版。之前内部用过 1.x 到 3.x 的编号，从这一版起重新算。

- 一条 `npx` 命令就能装。
- 自动发现新版：`fac health` 每天查一次，`fac update` 一键更新，新版有问题自动退回。
- 分正式版和测试版，随时可以换。
- 干得慢的工人不再被误报成卡死；给过程打的差评自动进台账。
