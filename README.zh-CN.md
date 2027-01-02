<p align="center"><a href="README.md">English</a> · <b>简体中文</b> · <a href="https://dwdestiny.github.io/agent-factory/?lang=zh">交互官网 ↗</a> · <a href="https://dwdestiny.github.io/agent-factory/demo-board-zh.html">实时看板 ↗</a></p>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="assets/images/hero-dark.webp">
  <source media="(prefers-color-scheme: light)" srcset="assets/images/hero-light.webp">
  <img src="assets/images/hero-light.webp" alt="Agent Factory：一位主管定图纸，一条精密流水线交付。" width="100%">
</picture>

<p align="center">
  <a href="https://github.com/DwDestiny/agent-factory/releases"><img src="https://img.shields.io/github/v/release/DwDestiny/agent-factory?style=flat-square&label=release&labelColor=525258&color=161618" alt="版本"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-161618?style=flat-square&labelColor=525258" alt="MIT 协议"></a>
  <img src="https://img.shields.io/badge/platform-Linux%20%7C%20macOS-161618?style=flat-square&labelColor=525258" alt="平台：Linux | macOS">
</p>

**一位主管定图纸，一条精密流水线交付。** 装上之后，Claude Code、Codex 和 Antigravity 就不再只是单线程陪你写代码，而是变成一条受控的多智能体软件流水线——多路工人在隔离的 `git worktree` 里并行施工，另一家独立模型负责实测验收，规矩全部写成挡得住的硬闸。

```bash
npx @destinydw/agent-factory --demo        # 30 秒零密钥本地沙箱试玩
npx skills add DwDestiny/agent-factory -g  # 全局安装（Claude Code / Codex / Antigravity）
```

<p align="center"><a href="#流水线演示">流水线演示</a> · <a href="#单兵与工厂">单兵与工厂</a> · <a href="#六道工位">六道工位</a> · <a href="#五层看板">五层看板</a> · <a href="#快速上手">快速上手</a> · <a href="#命令参考">命令参考</a> · <a href="#开放控制协议">开放控制协议</a> · <a href="#贡献者墙">贡献者墙</a></p>

---

## 流水线演示

每份需求都会顺着六道硬闸，从原始说明一路走到发版上线。想亲手操作每一道闸门，可以打开[精密流水线交互官网](https://dwdestiny.github.io/agent-factory/?lang=zh)。

<img src="assets/images/demo-pipeline.webp" alt="Agent Factory 流水线动态演示：进料卡尺硬闸检查零重叠地盘、3 路隔离 worktree 并行施工、异族模型在审验台拦截缺陷并踢入返工轨、复验通过、增量 CI 与五层实时看板。" width="100%">

<sub>需求进入进料卡尺核查地盘零重叠 → 3 路隔离 worktree 并行写代码 → 异族模型在审验台实测抓出缺陷（<code>FAIL · F1</code>）并踢回返工轨，修完复验亮绿灯（<code>VERIFIED ✓</code>）→ 增量 CI 只跑受影响分片 → 一次合批上主线并刷新五层看板。</sub>

---

## 单兵与工厂

| 对比项 | 单兵编程智能体 | 智能体工厂（Agent Factory） |
|---|---|---|
| **主控额度** | 最贵的模型自己改每行代码、跑测试 | **Claude Max 周额度约耗 7%**（4 个仓库并行跑一整夜实测） |
| **并行方式** | 串行一件接一件，大改动容易滚成巨石 | **3–6× DAG 并行**，`fac add` 入队卡住体量（≤ 600 行、≤ 10 处地盘） |
| **质量验收** | 作者自己给自己打分，合并后容易坏 | **异族模型实测并签 `fac receipt`**；`FAC_CROSS_FAMILY=prefer`（默认）异族空闲优先异族，异族暂不可用（短/长冷却、95% 停派、并发满、近限流、试跑锁、放不下）时 0 秒启用健康同家独立新会话并标「同家验收」（点名审验不回退作者家、高风险合并保留用户原话红线，`FAC_CROSS_FAMILY=strict` 可按项目/全局切回严格等待；同家替补跳过并发满与额度停派引擎） |
| **规则执行** | 写给模型的散文提醒，忙起来就会漏 | **全部做成可执行硬闸**：未验收、硬编码色值、主线红灯和涉密快照一律合不进去 |
| **CI 与抖动** | 改两行也跑全量矩阵，单分片抖动白等 | **增量 CI**（`.factory/impact.json`），少量分片失败先自动 **重跑 1 次**再二分 |
| **日常运维** | 开一堆终端手动盯活，忘了挂监听就停摆 | **全机单实例调度室 + 同进程 `fac patrol` 巡检**，配 `fac board` 与 `fac adopt` 升级对齐 |

---

## 六道工位

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="assets/images/arch-dark.webp">
  <source media="(prefers-color-scheme: light)" srcset="assets/images/arch-light.webp">
  <img src="assets/images/arch-light.webp" alt="Agent Factory 六道工位结构图：进料与拆活闸、隔离并行舱、跨模型审验与返工轨、增量 CI 与合批压机、全机单实例巡检、四镜全测与发版。" width="100%">
</picture>

| 工位 | 负责什么 | 怎么把关 |
|---|---|---|
| **ST-01 · 进料与拆活闸** | 范围与体量 | 作者与设计任务书共守拆活硬闸：入队自动核查零重叠 DAG 地盘、控制在 ≤ 600 行 / ≤ 10 处地盘以内（支持 `FAC_SPLIT_ALLOW_BYPASS=off` 禁绕闸） |
| **ST-02 · 隔离并行舱** | 多路并行写码 | 每份活独占一个 `git worktree`，按节点实时 CPU、内存余量与健康分派单 |
| **ST-03 · 跨模型审验** | 独立实测留证 | 作者不能自批合并；发现缺陷就踢回返工轨，修到新轮次令牌过检为止 |
| **ST-04 · 增量 CI 与合批** | 快速校验上线 | 按 diff 只跑受影响的测试分片，抖动分片先重跑 1 次，整波再一次合批 |
| **ST-05 · 全机巡检调速** | 单实例自愈 | 一台机器只跑一套常驻调度室，同进程巡检并记录限流解封时间自动复工 |
| **ST-06 · 四镜全测与发版** | 上线前验收 | 用新测试账号走遍能通、能用、好用、好看四维，双平台 CI 绿灯后同步文档发版 |

<details>
<summary><b>展开查看：全流程指令链、双轨界面设计与升级对齐</b></summary>

<br>

- **从哪一步开始都行，不需要的环节可以跳过**：`/factory-define`（定义业务）→ `/factory-worth`（评估必要性，可选）→ `/factory-map`（梳理角色与泳道图）→ `/factory-design`（方案设计与排版本）→ `/factory`（并行开发、跨模型审验、合批）→ `/factory-trial`（发版前挑剔用户体验）→ `fac fulltest`（大版本前四维实机全测）。三层决策边界（[assets/examples/decision-boundaries.md](assets/examples/decision-boundaries.md)）明确「工厂服务/脚本、主幕僚 AI、用户本人」分工；调度室支持 `FAC_DISPATCH_STEP_MAX=3`（1–8）单拍多发，泵默认 `FAC_AUTO_REWORK=2`（0|1|2，设 0 关闭）并由 `scripts/pump_rework.py` 五道硬护栏守边界，`fac split --graph` 对 ≥3 步串行链输出 Wave-0 契约先行引导（[assets/examples/split-parallel-contracts.md](assets/examples/split-parallel-contracts.md)）。
- **双轨界面设计**（[assets/design-team/dual-track.md](assets/design-team/dual-track.md)）：主控先带设计子代理在 `.factory/design/<模块>/` 冻结设计令牌、交互状态与样板（支持全新项目 `greenfield` 与成熟宿主扩展 **`host-extend`** 两种模式），再放并行工人写代码；合并前由 `fac ui gate` 拦住硬编码色值、覆写宿主令牌、手画品牌 SVG 与漏交双宽截图的改动。
- **三环节同标体验标准与对抗评分硬闸**（[assets/ux-standard/README.md](assets/ux-standard/README.md)、[assets/commands/factory-ux.md](assets/commands/factory-ux.md)）：体验标准单一真源落在 `assets/ux-standard/`，含六维 100 分制、V1–V10 一票否决、Q1–Q10 必答与通用反 AI 味清单，`/factory-ux` 与 `fac ui ux` 对任意项目开放。默认放行硬线为总分 ≥ 85 且单维得分率均 ≥ 75%，并支持用 `FAC_UX_MIN_SCORE` 提档。它贯穿**环节 1** 设计前置（`goal-trace.json` 与 `fac ui gate freeze` 强闸，拦占位模板、0 字节令牌/样板与软链逃逸）、**环节 2** `scripts/flow.py` 前端派工硬闸与审查/验收 `goal_trace_summary` 注入、**环节 3** `scripts/fulltest.py` 成品体验对抗硬闸与 `waterline_active` 自动水位线、纯命令行仓 `fac fulltest check --cli-mode` 精简模式，并补齐 `fac adopt` 只读体验体检及 `fac report`/`fac board` 体验分展示（含 `design_invalid` 隔离与 Markdown/HTML 转义）。
- **可选 CodeGraph 代码知识图谱**（[assets/examples/codegraph-setup.md](assets/examples/codegraph-setup.md)）：统一纯标准库 Provider（`codegraph` / `spannercg`），通过 `FAC_CODEGRAPH=auto|codegraph|spannercg|off` 按项目画像三级平滑降级，零额外依赖、不阻断开工；`fac repo --graph` 做环依赖体检，`fac split --graph` 给出 1 跳隐性符号耦合预警，工人侧拿到脱敏 ≤45 行调用链简报（静态前缀 SHA256 恒等，主桶净增 `0 B`）。未安装 `codegraph` CLI 时，`install.mjs`、`fac start` 与 `fac health` 会显式告知（绝不静默降级或偷偷下载）；`install.mjs` 交互时可确认本机全局安装/配置（选 `N` 仅跳过本次并打印安装命令），写入 `<FAC_HOME>/codegraph-declined` 的永久免打扰由 `fac start --decline-codegraph`（或交互式 `fac start` 选择免打扰）完成，且 `install.mjs` 会尊重已有的 `codegraph-declined` 标记并在配置成功后清理旧标记。`scripts/codegraph.py` 已对齐真实 `colbymchenry/codegraph` v1.6.7 CLI 契约。本机全局一次授权写入 `<FAC_HOME>/codegraph-configured` 并对 `bin:` 强制绝对路径校验；`fac start --setup-codegraph` / `--decline-codegraph` 可直接配置或免打扰，同步后简报会报告新鲜度（默认超时 10s）。远程打工机探测远端 `codegraph` 版本，按 `FAC_REMOTE_CODEGRAPH=auto|off` 在 `~/fac/codegraph/<repo_key>` 维护共享缓存并向各工作树隔离拷贝（缺 CLI 或超时无感降级）；Tier 2 可降级用本机 `codegraph` 建库，首次建库独立超时 `FAC_CODEGRAPH_INIT_TIMEOUT_S`（默认 300s），并严拒 `/proc` 动态 cwd 语义路径。本机全局授权就位后，Tier 1/2 项目缺省自动建 `.codegraph/`（`should_auto_init()` 是单一真源，`impact`、`flow` 与 `fac run` 尾段都问它；明写 `FAC_CODEGRAPH_AUTO_INIT=off` 仍拦）。`fac land` / `fac land --batch` 合入后，`land_sync_codegraph` 在 `FAC_CODEGRAPH=off`（含 `0`/`no`/`false`），或主仓既无 `.codegraph/` 又无 `<FAC_HOME>/codegraph-configured` 且 `FAC_CODEGRAPH_AUTO_INIT` 非真值时直接返回、不快进也不起 Python；只有启用条件满足且干净主检出位于主线分支、不领先于 `origin/<base>`（HEAD 是 `origin/<base>` 的祖先）时，才静默快进到 `origin/<base>` 并调用非阻断 `sync-root`（脏树或非主线分支不动工作树、直接跳过）。被杀掉的 `init` 留下的半截 `.codegraph/` 会补跑 `init` 自愈，而 `database is locked` 绝不触发重建。
- **项目内 CI 治理与远程依赖缓存**：`fac ci init` 按仓库可用 CI 资源生成 `.factory/ci-budget.json` 与项目内 `.agents/skills/ci-<项目>/SKILL.md`（配 `.claude`/`.agent` 相对软链接，不污染全局 `$HOME`），`fac ci audit|precheck|check` 静态核对 workflow 分片预算；远程打工机默认自动同步 `ui-shots` 并按 lockfile 哈希共享只读 `node_modules`/`.venv` 缓存（`FAC_REMOTE_DEPS=auto`，`bwrap` 只读挂载）。远端 CI 失败日志自动摘录关键失败行并按作业分桶，审验与返工任务书自动内嵌脱敏任务摘要与审验结论，远程沙箱不再缺上下文；验收跳行核对收拢至单一标准库模块 `scripts/skip_check.py`，双平台 CI 自检分片 `pstep` 拆为两片以缩短 macOS 单片耗时。远程依赖递归扫描子目录 lockfile，并按 `FAC_NODE_MIN` / `.nvmrc` / `.node-version` / `package.json#engines.node` 探测切换远程 Node 主版本（选满足要求的最高已装版本）；本机显式白名单 `FAC_REMOTE_SKILLS` 把全局技能脱敏同步到工作树 `_ref/skills` 只读目录（硬拒 `lark-*`/`wecomcli-*`/隐藏文件/`.env*`/超 256KB/二进制/逃逸软链，封闭 `sanitize` 复扫，经 `info/exclude` 保持零脏树；见 [assets/examples/remote-skills.md](assets/examples/remote-skills.md)）。远程命令传输在 `scripts/drivers/remote.sh` 的 `rsh_t()` 改为经 stdin 传 base64 并外层套 `sh -c '...'`（仅 102 B 命令行），避开 Linux 128 KB 单参数上限并兼容 `csh`/`tcsh`/`fish` 非 POSIX 登录 shell；`remote_deps_apply prepare` 对齐 `fac_path cli` 补齐非交互 SSH 的工人 `PATH`，并对工具目录做重复斜杠归一化与根/家目录/相对路径纵深守卫。
- **同进程跨项目巡检**：全机只有 1 个常驻调度室，同进程定期跑 `fac patrol` 看护全部登记项目——清理死租约、提醒卡住的队列，遇到工厂自身故障则经白名单脱敏和 `scripts/sanitize.py` 复扫后走 `fac issue-report` 生成草稿；巡检还会自动安全回收超龄已合干净工作树与超龄超大非活跃 `raw.ndjson` 日志（脏树、未跟踪文件和正在跑的活一律保留），手动回收用 `fac tidy --yes`。安全拦截突发统计排除全新检出测试日志 `gate-*.log`，且只核对 `blocked.tsv` 的闸门列与附加说明列，正常合入不再触发误告警。巡检还会对每个已有 `.codegraph/` 的登记项目按项目冷却做非阻断增量索引同步（`FAC_PATROL_CG_SYNC_S`，缺省 900 秒）：绝不新建索引，`root.lock` 被占用时立刻跳过且不记冷却，兼容 `.git` 文件工作树，只在 `patrol.jsonl` 记一行 `codegraph_sync`（不告警）。
- **升级后增量对齐与幂等迁移补丁**：`fac update` 升版收尾会自动输出已登记项目的只读对齐汇总（`fac adopt --summary-all`）并提示 `fac adopt --patch --dry-run`，没开常驻调度室也能一眼看出哪些项目落后或有缺口；开着调度室时也会自动唤醒活跃项目主控跑 `fac adopt` 查看新版 `CHANGELOG` 增量。`fac adopt --patch` 按版本号幂等执行无损安全补丁（如补齐 `.claude/.agent/skills/*` 相对软链且为 `fac factory local` 仓自动写入 `.git/info/exclude`、将 `.codegraph/` 写入 `info/exclude`，遇越界软链或实体目录冲突 fail-closed 拒绝覆盖），同时只读体检空转开关/缺字段（如已有设计资产却 `FAC_UI_DESIGN=off`、`impact.json` 缺 `chains`）、自定义引擎覆盖漂移与远程场所缓存引擎缺口，绝不擅自篡改高风险开关或用户脚本。`fac adopt --done` 默认在存在未补规范缺口时拦截落盘（确需跳过须带 `--force --reason <理由>`）。`fac commands [--rm]` 同步安装或清理 Claude Code 快捷命令，若本机已存在 `~/.gemini`（或 `GEMINI_CONFIG_DIR`，或 `FAC_LEAD=agy|gemini`）也会同步维护 Gemini 命令目录，不凭空建目录也不动同名用户文件。
- **发版前体验安全加固与新手引导收口**：全仓 5 路本地 `info/exclude` 写入统一收口到 fail-closed 入口（`codegraph._exclude_target` / `codegraph.append_exclude`），拦截 `.git`/`.git/info`/`info/exclude` 软链与仓外写盘，同时兼容真实 `git worktree`。根仓只读活同步豁免 `.factory/pump`（目标为仓根或命中 `out` 仍拒），清除待叫醒事件时核对 `guard_remove` 返回值并在未删成时原子兜底写 `"[]\n"`，根治 `events.pending.json` 反复叫醒死循环。体验修复同步收紧假提交号核验、包壳密钥识别、`..` 路径穿越拦截与返工 `TEST_SKIP_RE`，全仓引擎扫描只认普通文件（不把 `__pycache__` 目录当引擎），`CI_WAIT_S` 提至 `3600`，并让 `fac adopt --patch`、引擎漂移与 `fac start` 工人指引直接给出下一步入口。
- **配额粘性与故障隔离**：限流统计与 `effective_cap` 按具体引擎名独立归桶，同家族姐妹账号不再互相连坐；识别上游可重试报错与单请求连续 2 次零产出超时，触发短冷却熔断并自动换家；热引擎健康且双方都查不到 `--quota` 时保持 KV 前缀缓存粘性，全冷却兜底按最早恢复时刻选择。 SSH ControlMaster 本机复用套接字故障自动清理并重试 1 次，同时豁免远端场所被误冷却 600 秒；免费额度引擎（如 OpenCode）按 UTC 当日阶梯冷却并把阶梯计数挪到 `$FAC_HOME/free-streak/`（不再放进 `cooldown/`），解冻后的首件同步原子单飞试跑、并发后续活改派健康异家，未落地启动时自动释放己方免费引擎单飞占位并跨项目共享首试通过标记、不因短单飞窗口误回退长冷却引擎；等额度期间定时重探异家是否恢复（`FAC_QUOTA_ALT_CHECK_S`），一旦可用即零惩罚交回泵改派（单件最多换 1 次，防乒乓）。HTTP 402 钱包/余额不足经 `scripts/engines/engine-classify.py` 四层结构化解析与 `scripts/engines/engine-relay.py` 分流进 `scripts/enginefault.py` 30 分钟上游故障冷却（不再污染免费日额度冷却）；免费引擎同一 UTC 日连撞限流达到 `FAC_FREE_DAY_TRIP` 降居健康订阅之后，包装引擎各记各的；`#188` 第二阶段新增同角色 24h 净耗时平手裁决 `role_speed_tiebreak`（健康分差 `< 8` 锚定传递带）与独立 6h 滑窗单点 `(engine, host)` 故障避让 `place_fault_avoid`；瞬态放不下不再停泵、`stuck_key` 去掉实时负载数字、`quota_hold` 记真实选中引擎、`scripts/brief_context.py` 补复审摘录且 `fac accept` 自动注入 `fac ui shots` 命令，`fac stop` 同步清理 `quota-wait` 睡眠进程并兼容 7 列旧格式；`scripts/enginefault.py` 改为逐行/块故障判定（404 响应头顺序、Anthropic 单行/多行 pretty JSON `not_found_error`、线性围栏清洗与有界正则防 200KB ReDoS、孤立缩进 JSON 状态属性保护），`scripts/engines/engine-classify.py` 兼容非 dict state 文件并在 `rc=0` 保护完工行防 402 示例误熔断，`scripts/quota.py` 排除上游故障等非额度冷却不计入免费日限流，`scripts/remote_deps.py` 跳过 `.venv`/`venv`/`.tox`/`.mypy_cache`。`FAC_CROSS_FAMILY=prefer` 下同家兜底区分 `near`/`quota85` 软提醒与硬阻塞：异族全部冷却、停派或被排除且作者家只带软提醒时 0 秒兜底，底层叠有任一硬阻塞（`cooling`/`trial`/`capped`/`solo`/`quota95`）时照旧拦住并保留 `until`。`pump_round` 收口后立即落盘，调度单步超时不再丢掉本轮已收的卷和新起的 CI；同轮账号并发满只试放一次（任务书点名 `场所：`、`FAC_HOST` 或 `FAC_LOCAL_RUN` 收窄过的试放不记）；手写审验单只写作者工作树时自动反查作者家族，悬置无 `rc` 的 CI 进程自动按 `ENV` 收口重试，工人退出但 stdout 为空时按已落盘的真实结论解析。返工护栏②只剥字面 `./`，`.factory/`、`.agents/` 等点目录不再被误报越界；`FAC_DISPATCH_STEP_MAX` / `FAC_AUTO_REWORK` 越界值钳位并往 stderr 提示一行。
- **完整文档与十条原则**：查看[简体中文在线文档](https://dwdestiny.github.io/agent-factory/docs/index.html?lang=zh)。

</details>

---

## 五层看板

`fac board` 会生成一份零外部依赖的离线 HTML 报告；如果跑 `fac board --serve`，则会在本机 `127.0.0.1:8790` 开出实时看板，支持浅色与深色主题、`1d` / `7d` / `30d` 时间窗、按项目筛选、版本对比，还能一键导出 `.md` 或 JSON 复盘报告（和 `fac report` 共用 `schema: 2` 数据口径）。

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="assets/images/board-zh-dark.webp">
  <source media="(prefers-color-scheme: light)" srcset="assets/images/board-zh-light.webp">
  <img src="assets/images/board-zh-light.webp" alt="Agent Factory 五层软件工厂复盘看板（纯简体中文版）：核心指标卡、实时机器池、每日趋势与 6 桶失败浪费拆解、工人效能矩阵与跨版本效率对比。" width="100%">
</picture>

<p align="center"><a href="https://dwdestiny.github.io/agent-factory/demo-board-zh.html"><b>打开纯简体中文交互五层看板 ↗</b></a></p>

---

## 快速上手

### 01 · 30 秒本地零密钥试玩

不花 API 费用，不连远程机，也不会改动你的任何真实仓库：

```bash
npx @destinydw/agent-factory --demo
```

命令会在临时目录里建一个隔离的 Git 仓库，完整跑通 3 路并行 worktree 施工、独立审验抓出缺陷并返工过检、增量 CI 和原子合批，最后吐出一份可以直接用浏览器打开的五层看板 HTML。

### 02 · 全局安装（支持 Linux 与 macOS）

| 主管 CLI | 安装命令 | 在项目里怎么启动 |
|---|---|---|
| **Claude Code** | `npx skills add DwDestiny/agent-factory -g`（或 `npx @destinydw/agent-factory`） | `/factory 我想做一个……` |
| **Codex CLI** | `npx @destinydw/agent-factory --codex` | `$factory 我想做一个……` |
| **Antigravity** | `npx @destinydw/agent-factory --antigravity` | 直接说：`开工厂。我想做一个……` |
| **测试版通道** | 末尾加 `--beta`（如 `npx @destinydw/agent-factory --beta`） | 随时跑 `fac update beta` 切换 |

<sub>环境需要 <code>git</code>、<code>bash</code>、<code>python3</code> 和 <code>node &gt;= 18</code>（自动操作 GitHub PR 与 CI 另需 <code>gh</code>；界面截图需要 Chrome 或 Chromium）。</sub>

### 03 · 在仓库里第一次启动

切到你的项目根目录，运行 `~/.claude/skills/factory/fac`（或 `~/.agents/skills/factory/fac`，下文简称 `fac`）：

```bash
fac agents                             # 查看已装工人和各窗口额度
fac resources                          # 探测本机与可选远程机的资源
fac start                              # 按引导一步步建好项目配置
fac hook install                       # 装上 Stop 钩子，防止队列在跑却漏挂监听
fac dispatch join && fac dispatch on   # 接入全机唯一常驻调度室
```

> [!IMPORTANT]
> **1 项目 = 1 主控会话（One Project = One Lead Session）**：一个完整项目只需在唯一主仓开这 1 个常驻主控会话，按 4 步（`/factory-define` → `/factory-map` → `/factory-design` → `/factory`）持续迭代所有需求，**无需手建工作树**，也不要重复克隆或另开主控会话——并行工作树全由工厂自动建、自动合、自动清。只读查看当前进度用 `fac start --status`。

<details>
<summary><b>可选：派工选人与零成本免费工人</b></summary>

<br>

写派活任务书时，引擎默认不写，让调度室按计费档位、实时额度和健康分自动挑。想零成本多配一个免费工人，可以装 OpenCode（`curl -fsSL https://opencode.ai/install | bash`，不用登录，默认模型 `opencode/deepseek-v4.1-flash-free`；官方说明 *OpenCode does not store any of your data*；自动适配 OpenCode v2.6+ 与 v1.x，不用手工改参数）。因为免费模型可能突然下架，建议你至少装两个不同模型的免费工人，接法见 [scripts/engines/README.md](scripts/engines/README.md)。

</details>

---

## 命令参考

| 要做什么 | 命令 |
|---|---|
| 30 秒零密钥本地试玩 | `fac demo [--fast] [--no-open] [--out <目录>] [--json]` |
| 按引导初始化项目（本机全局一次授权 CodeGraph：`--setup-codegraph` / `--decline-codegraph`，写 `<FAC_HOME>/codegraph-configured` 并强制 `bin:` 绝对路径校验，同步后简报报告新鲜度） | `fac start [--json] [--小活] [--status] [--setup-codegraph\|--decline-codegraph]` |
| 入队派活（带拆活硬闸与冲突检查） | `fac add <活名>` |
| 挂监听等审查、验收与 CI 唤醒 | `fac pump` |
| 签验收回执并合批上主线 | `fac receipt <工作树> <活名>` → `fac land <工作树> <标题> <正文>`（`--batch`） |
| 生成离线或实时五层看板 | `fac board [--out <文件>] [--serve [端口]]` |
| 导出复盘与跨版本对比 | `fac report [--all] [--days N\|--period day\|week\|month] [--ver <版>] [--compare prev\|vA..vB] [--md\|--json]` |
| 开放控制协议（stdio NDJSON 上的 YCP v1） | `fac proto` · `ssh -T -o BatchMode=yes host '~/.claude/skills/factory/fac proto'` |

<details>
<summary><b>展开查看：全部命令速查</b></summary>

<br>

| 用途 | 命令 |
|---|---|
| 一屏看全厂与当前项目体检；丢弃远程没拉回的分支（删前重核） | `fac health [--holds] [--full] [--json]` · `fac health --drop <活名> <工人>` |
| DAG 波次分析与合批热点预警 | `fac split --graph` · `fac split --check-batch` |
| Stop 钩子、心跳与看门狗；登记主管会话归属 | `fac hook install` / `status` / `heartbeat` / `watchdog` · `fac hook claim --session-id <id> [--force]` / `unclaim` |
| 全机单实例调度与效率基线 | `fac dispatch [status\|on\|off\|join\|share\|report --eff]` |
| 跨项目巡检与安全自愈 | `fac patrol [--once\|--fix\|--json]` |
| 升级后增量对齐、深度体检与幂等安全迁移补丁（有缺口默认拦 `--done`） | `fac adopt [--patch [--dry-run]\|--done [--force --reason <理由>]\|--summary-all\|--json]` |
| 安装或移除快捷命令（同步 Claude Code 与已存在的 Gemini 命令目录） | `fac commands [--rm]` |
| 工厂自身故障脱敏开单管理 | `fac issue-report [list\|show\|send\|dismiss\|mode]` |
| 安全停掉本机或远程活并收 WIP（`--drop` 永久取消不回队，取消的检查步标 `DROPPED` 留在链上，不算可以合） | `fac stop <活名> [--drop] [--reason <说明>] [--json]` |
| 项目内 CI 审计、生成 CI Skill 与预算核查 | `fac ci [audit\|init\|precheck\|check]` |
| 界面截图、设计门禁、体验标准与盲比 | `fac ui shots` · `fac ui gate freeze\|tokens\|verify` · `fac ui ux [schema\|init-trace\|validate-trace\|digest\|check]` · `fac ui pair` |
| 仓库体检、架构耦合与代码图谱分析 | `fac repo [--arch] [--graph\|--graph-status\|--graph-init] [--json]` |
| 发版前体验、四维全测与放行 | `fac trial` · `fac fulltest [--tier auto\|L1\|L2\|L3]` · `fac fulltest check [--cli-mode]` · `fac ready <外人审活名>` |
| 工人、新机接入、清理、更新与自检 | `fac agents` · `fac places init <名>` · `fac tidy` · `fac update` · `fac selfcheck` |

完整参数和自定义工人接法请看 `fac help`、[SKILL.md](SKILL.md)、[scripts/places/README.md](scripts/places/README.md) 与 [scripts/engines/README.md](scripts/engines/README.md)。

</details>

<details>
<summary><b>展开查看：安全边界与当前限制</b></summary>

<br>

- **密钥不出本机**：往远程或可选 GitHub 中转推送代码前，会按 `.factory/no-ship` 生成单提交脱敏快照，再用 [scripts/sanitize.py](scripts/sanitize.py) 扫描拦截（支持 `.factory/sanitize-allow` 与 `# fac-sanitize-ok` 白名单）；生图密钥留在沙箱外的本机回环转发里。
- **靠脚本挡住越界操作**：工人沙箱内的危险命令（`git push`、`git reset --hard`、`git stash`、`pkill` / `killall`）由 [scripts/engines/git-guard.sh](scripts/engines/git-guard.sh) 直接拦下；文件删除、读数字和终端文字清洗都统一走 `scripts/boundary.py`；`fac ci <工作树>` 做关联工作树双向核验，`fac hook stop` 只拦认领了队列的主管会话（`fac hook claim`），默认零宽限期严格拦住未读叫醒，旁观会话直接放行、不会把 `fac pump` 拉成双开，远程依赖软链经 `git rev-parse --git-path info/exclude` 隔离不污染工作区，`fac ui gate` 同时锁住 `host_tokens` 项目根内样式表边界，并对 PNG/JPEG/WebP 强制校验扩展名与文件头一致性及真实图像结构载荷、对 PNG 额外拦截纯单色与全透明视觉空白假图。
- **调度与审验护栏**：**异族审验默认 `FAC_CROSS_FAMILY=prefer`**：异族空闲优先异族，异族暂不可用（短/长冷却、95% 停派、并发满、近限流、试跑锁、放不下）时 0 秒启用健康同家独立新会话并标「同家验收」，点名审验不回退作者家，高风险合并仍保留用户原话红线；`FAC_CROSS_FAMILY=strict`（项目或全局）可切回严格等待；同家替补跳过并发满与额度停派引擎。`fac stop --drop` 把取消的检查步标成 `DROPPED` 留在检查链里，查了一半的活不会被报成“可以合了”；工人只留下自动 WIP 抢救提交或被截断的尾巴算未交卷（最多自动重派一次，再没有就叫醒主控、不派生三路审验），旧一轮晚归的验收直接丢弃，不放行当前提交；`作者` 与 `设计` 岗任务书共守 `fac add` 拆活硬闸（支持 `FAC_SPLIT_ALLOW_BYPASS=off` 禁止头部绕过，地盘列 ≥ 4 项代码路径且预估 < 100 行时给低估软提醒），收工进审验前自动拦截误提交的 `_tmp/`、`.factory/pump/`、`.factory/queue/` 等运行临时产物，`FAC_DIFF_SIZE_GATE=block`（默认 `warn`）在实改体量超标时阻断派生审查与验收，`metrics-size.jsonl` 在报表与监控汇总时按唯一分支去重避免多轮返工重复计账；429 周/月/日长窗口配额耗尽立刻写冷却并退出 `75`；同家回退验收按费用档次限制替补，绝不把免费或订阅工人切到按量档。 分级成品验与验收漏斗封口：L1/L2/L3 影响面分级驱动 `fac fulltest --tier`，`must-walk.json` 为机器唯一真源，未走全直接降级 `INCONCLUSIVE`，`fac ready --beta` 接入分级硬闸，`fac health` 与 `fac hook stop` 共用 `waterline_active` 单真源审计无回执直推（工人 linked worktree 放行豁免，支持 `--separate-git-dir` 仓库）。双轨界面设计补充《什么是优雅》审美分级验收与零误杀机械硬护栏边界。效率优先调度：`85%`（`FAC_QUOTA_WARN_PCT`）仅警示与同档降权不硬拦（`95%`/`100%` 照旧硬停派）、`FAC_PICK_MODE=efficiency|cost`（默认 `efficiency`）、分角色有效率底线与大活/返工升订阅、按量垫底、纯尾部突发检测（`TAIL_RUNS=8`）、限流阶梯回弹（`1→2→3→6`）、以及 `FAC_PREFER` 动态健康分与分角色有效率守卫（开启 `FAC_DYN_PICK` 的非紧急单让路更健康替代，`FAC_DYN_PICK=off` 或无健康替代时兜底放行）。发版收口：本机 CLI 封禁（`YCP_BLOCKED_HARNESSES`/`FAC_BLOCKED_CLIS`）把路径条目归一到去掉目录的名字和解开软链后的真文件名，软链别名绕不过去；`fac fulltest` 遇到 `must-walk.json` 为空、被删或档位非法一律 fail-closed，证据里的「过」只是「过程」「完成情况」这类长词的一部分、不是机器记录的也不认。近期加固：返工任务书显式带理由改派新引擎不再被覆盖回原引擎（未点名且上轮报 `ENV` 时优先切异家、单引擎独苗安全回退）；`scripts/ui/measure.js` 对背景块与可点元素按祖先滚动容器裁剪、按真实 CSS 堆叠与同层文档序判定绘制先后、豁免透明 `aria-hidden` 细线框 `<svg>`（保留实心填充与不透明粗描边拦截）并改用节点数字 ID 去重。 僵尸保留租约按单轮拉回标记自动结案，不再被旧拉回日志拖死；合批持锁窗口内 `fac hook stop` 改用非阻塞共享锁（`LOCK_SH | LOCK_NB`）探测，合批等待期不再误拦 Stop 钩子（`EACCES` 严格 fail-closed）；跨平台门禁拦截 `$( ... <<TAG ... )` here-doc 正文里会触发 macOS bash 3.2 报错的 `\'`、奇数单引号与 `${{`，并严格排除 `<<<` here-string 避免吞行与误报。门禁加固：`scripts/forms.py` 识别散文括号/标点附注结论并强制未派出/无表落 `valid=false`；老界面仓 `fac accept` 保留 `VERIFIED` 并给迁移提示（`uigate_accept_strict`，`uigate_land` 不动，`fac start --json` 提示走 stderr 保持纯 JSON stdout）；`skill_links_check` 把 `.claude`/`.agent` 技能相对软链接入 `fac ready` 与 `scripts/release` 硬闸；`scripts/fulltest.py` 的 `line_proves_pass` 剥离零/空错误字段与中文场景短语，识别 `核验通过`/`EXIT:0`，严拦 `0 failed, 0 passed` 与 `不是`/`并非`/`绝非`/`EXIT:1`/复数 `errors`/`failures`；`skill_links_check` 目录级 fail-closed（`.claude/skills`/`.agent/skills` 或其父目录缺失、断链、指向仓外绝对软链退 1 拦截，合法相对软链放行）；`scripts/fulltest.py` 的 `line_proves_pass` 剥 ANSI 色码并严拦 `exit code 1`、同行终结否定词（`NOT_VERIFIED`/`INCONCLUSIVE`/`BLOCKED`/`判不了`）、`not passed`、零分子分数及前导零（`00 passed`/`tests passed: 00`/`00/10 tests passed`）与英文整词 `zero passed`；`scripts/pump_rework.py` 护栏对空/半坏/无明确 `FAIL` 的 `plan` fail-closed、拦正文「阻断」、防空/伪造 `fail_sig` 绕过，并整文件逐行识别长多行断言改写、测试函数早退 `return` 与词界 `skip`。入队硬闸：`fac add` 拦下 `[测试]`/`[接口]` 判据里无断言、恒退 0 的裸 `git status` 与不带 `--exit-code`/`--quiet` 的 `git diff`（工作树脏了、改了地盘外文件它们照样退 0），真断言与 `[人看]`/`[界面]`/`[实机]` 判据照常放行；`fac trial` 机核「这版修」点名的修复提交都在当前 `HEAD` 祖先链内，`fac receipt` 先核作者工作树存在。 v0.18.0 加固口径：`scripts/fulltest.py` 将 `line_proves_pass` 升级为两阶段默认拒绝架构（`#269`）、多份冲突证据禁被 `verdict` 救回并统一对齐 `UI_OFF_VALUES`（`no`/`off`/`false`/`0`）；`scripts/forms.py` 拒 `/dev/null` 与 `_tmp/evidence` 软链逃逸并新增 `form resolve` finding 核销；`scripts/pump_rework.py` 零提交返工硬拦；`scripts/flow.py` 环境变量优先、头部限定「需要：无界面」与宽地盘 fail-closed；`ciwait` 支持 `FAC_CI_MIN > FAC_CI_WAIT_S > FAC_CI_WAIT > 30`；`.factory/brief-check.sh` 补 `新118`（含无断言 `git -c`/`--config-env`/`GIT_CONFIG*`/`git config alias.*` 与 `git diff --`）、`新97` 多节估时求和、`新117` 符号核与 `ux.py` 子命令实证校验。
- **目前还有这些限制**：目前只支持 Linux 和 macOS（Linux 用 systemd 做资源限制和沙箱隔离；macOS 用 `fac dispatch run` 在前台跑调度室）；`npx @destinydw/agent-factory --demo` 零密钥离线可跑，全局安装工厂 skill 需要 `git` 与访问 GitHub 的网络；巡园 `fac sweep` 只在本机跑；`fac ui shots` 需要本机装有 Chrome 或 Chromium；如果直接运行 `gh pr merge` 会绕过本地门禁，建议配合 GitHub 分支保护规则使用。

</details>

---

## 开放控制协议

`fac proto` 用 YCP v1 JSON-RPC 2.0 控制通道暴露整套工厂能力：stdio 上每行一帧 JSON（NDJSON），不需要 TTY，可直接通过 `ssh -T` 直连：

```bash
fac proto
ssh -T -o BatchMode=yes host '~/.claude/skills/factory/fac proto'
```

- **Phase 2 传输**：除 stdio 外，`fac proto --unix <套接字>` 在本地 Unix 域套接字上提供多连接 NDJSON（父目录 0700、socket 0600），`fac proto --http 127.0.0.1:<端口>` 提供只绑环回的 HTTP JSON-RPC + SSE 事件流，内置 Bearer Token 与来源（Origin）校验（`--token-file` / `--token-fd` / `YCP_PROTO_TOKEN`，`--allow-origin` / `YCP_ALLOW_ORIGINS`）。在 `--unix` 多连接模式下，`ycp/shutdown` 仅关闭当前客户端连接，停止整个 UDS 监听请发 `SIGINT`/`SIGTERM`。
- **握手与无损增量事件**：`initialize` 协商 YCP v1，返回 `bootId`、`domains` 与 `capabilities`（含 `factory` 能力清单）。`ycp/subscribe` 推送 1s 轮询同步的无损增量事件并支持按 `sinceSeq` 续播；配合 `factory.snapshot` 按 `event.seq > snapshot.seq` 续播，不漏不重。内置 `ycp/ping`、`$/cancelRequest`，写操作方法支持 `clientRequestId` 幂等键。
- **工厂控制**：`factory.snapshot` 读状态、`factory.resources.scan` 发起资源扫描；`factory.worker.add` / `factory.worker.toggle` / `factory.worker.rename` 管理工人，`factory.place.toggle` 管理场所；`factory.task.dispatch` 派发任务、`factory.task.action` 操作任务；`factory.dispatch.toggle` 暂停或恢复调度；`factory.report.query` 查询复盘数据。
- **本机策略护栏**：`YCP_BLOCKED_HARNESSES`（及 `FAC_BLOCKED_CLIS`）在本机拦下点名的 CLI 工人，远端场所照常放行。
- **重同步与参考客户端**：客户端遇到 `resyncRequired: true` 或 `ycp.stream.resync_required` 事件时，应重新拉取 `factory.snapshot` 快照并重新订阅后再继续；参考客户端见 `assets/examples/proto_client.py`。

**请求**（把这几行喂给 `fac proto`）：

```json
{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"1.0"}}
{"jsonrpc":"2.0","id":2,"method":"ycp/subscribe","params":{}}
{"jsonrpc":"2.0","id":3,"method":"factory.snapshot","params":{}}
{"jsonrpc":"2.0","id":4,"method":"ycp/ping","params":{}}
{"jsonrpc":"2.0","id":5,"method":"ycp/shutdown","params":{}}
```

**响应**（示例值；boot ID 与列表随本机状态变化）：

```json
{"jsonrpc":"2.0","method":"ycp/ready","params":{"bootId":"boot-1"}}
{"jsonrpc":"2.0","id":1,"result":{"protocolVersion":"1.0","bootId":"boot-1","serverInfo":{"name":"agent-factory","version":"x.y.z"},"domains":["factory"],"capabilities":{"factory":["snapshot","events","cursorReplay","resourcesScan","workerManage","placeManage","dispatch","taskAction","dispatchToggle","reportQuery"]},"deprecations":[]}}
{"jsonrpc":"2.0","id":2,"result":{"subscriptionId":"boot-1-1","bootId":"boot-1","seq":0,"resyncRequired":false,"replayed":0,"events":[]}}
{"jsonrpc":"2.0","id":3,"result":{"workers":[{"id":"pi","harness":"pi","model":"","displayName":"pi","family":"pi","enabled":true,"status":"idle","quota":null,"stats7d":{"done":0,"total":0,"merged":0,"rate":null,"medianS":null,"avgS":null,"firstPassPct":null,"byKind":{"arch":0,"dev":0,"review":0,"test":0,"debug":0}},"cost":"订阅"}],"places":[{"id":"local","name":"本机","type":"local","enabled":true,"status":"unknown","cpu":null,"mem":null,"load":null,"free":null,"stale":true,"tags":[]}],"ciPipelines":[],"projects":[],"idleWorkerIds":["pi"],"recentFeed":[],"dispatchPaused":false,"summary":{"workers":1,"workersEnabled":1,"workersBlocked":0,"places":1,"placesEnabled":1,"projects":0,"queued":0,"running":0,"waiting":0,"idleWorkers":1,"dispatchPaused":false,"recentFeed":0},"bootId":"boot-1","seq":0}}
{"jsonrpc":"2.0","id":4,"result":{"pong":true,"bootId":"boot-1","seq":0,"ts":1700000000.0}}
{"jsonrpc":"2.0","id":5,"result":{"ok":true}}
```

启动时 stdout 先发 `ycp/ready` 帧；之后每个请求与响应各占一行，stdout 只写协议帧，诊断信息全部走 stderr。

---

## 贡献者墙

**合进来一个 PR，你就上墙**，发版说明里也会点名致谢。

| 贡献者 | 贡献内容 |
|:---:|---|
| <a href="https://github.com/McBonB"><img src="https://avatars.githubusercontent.com/u/71627420?v=4&s=160" width="72" alt="腹肌凡的头像"><br><b>腹肌凡</b></a> | **第一位贡献者** — 补齐 macOS 兼容（[#2](https://github.com/DwDestiny/agent-factory/pull/2)），接入 ZCode（[#2](https://github.com/DwDestiny/agent-factory/pull/2)）和 Pi（[#3](https://github.com/DwDestiny/agent-factory/pull/3)）两家工人 |
| <a href="https://github.com/Pidan0"><img src="https://avatars.githubusercontent.com/u/45560548?v=4&s=160" width="72" alt="升哥的头像"><br><b>升哥</b></a> | 让 Codex 也能当主管（[#4](https://github.com/DwDestiny/agent-factory/pull/4)），接入 Antigravity 与 DeepSeek 工人（[#4](https://github.com/DwDestiny/agent-factory/pull/4)），新增 `fac agents`（[#4](https://github.com/DwDestiny/agent-factory/pull/4)），拆活硬闸、健康度守卫与升版对齐（[#189](https://github.com/DwDestiny/agent-factory/pull/189)、[#190](https://github.com/DwDestiny/agent-factory/pull/190)、[#191](https://github.com/DwDestiny/agent-factory/pull/191)、[#192](https://github.com/DwDestiny/agent-factory/pull/192)），GitHub 私有中转仓设计（[#71](https://github.com/DwDestiny/agent-factory/pull/71)）、enginefault 逐行故障判定（[#251](https://github.com/DwDestiny/agent-factory/pull/251)）、远程 stdin 脚本传输与依赖 PATH 对齐（[#254](https://github.com/DwDestiny/agent-factory/pull/254)）、版本化幂等迁移补丁与升版深度体检（[#252](https://github.com/DwDestiny/agent-factory/pull/252)） |
| **下一个是你？** | 接入新工人（[指南](scripts/engines/README.md)）、补齐 Windows 支持，或提交一条通用踩坑教训（[候选教训](references/candidates.md)） |

<p align="center"><a href="https://github.com/DwDestiny/agent-factory/graphs/contributors"><img src="https://contrib.rocks/image?repo=DwDestiny/agent-factory" alt="所有贡献者的头像"></a></p>

---

<details>
<summary><b>Built with Agent Factory 徽章</b></summary>

<br>

如果你的开源项目也在用 Agent Factory 推进，可以把下面这枚徽章放进你的 README：

```markdown
[![Built with Agent Factory](https://img.shields.io/badge/Built_with-Agent_Factory-161618?style=flat-square&labelColor=525258)](https://github.com/DwDestiny/agent-factory)
```

[![Built with Agent Factory](https://img.shields.io/badge/Built_with-Agent_Factory-161618?style=flat-square&labelColor=525258)](https://github.com/DwDestiny/agent-factory)

</details>

<sub>验收流程借鉴了 Lauren Tan（<a href="https://x.com/poteto">@poteto</a>）的 <a href="https://github.com/poteto/pstack">pstack</a>（MIT 协议，见 <a href="NOTICE.md">NOTICE.md</a>）；过程打分与版本对照受 Warp 的 <a href="https://github.com/warpdotdev/open-factory-spec">Open Factory Spec</a> 启发。本项目独立维护，与 pstack 和 Cursor 无隶属关系。</sub>

<sub><a href="LICENSE">MIT 协议</a> · <a href="https://dwdestiny.github.io/agent-factory/docs/index.html?lang=zh">在线文档</a> · <a href="CONTRIBUTING.md">参与贡献</a> · <a href="SECURITY.md">安全指引</a> · <a href="CODE_OF_CONDUCT.md">行为准则</a></sub>
