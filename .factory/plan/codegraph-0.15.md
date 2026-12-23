# 代码知识图谱（`codegraph` + `spannercg`）切入架构与并行拆活方案

> 2026-12-23 · 经 `Gemini Carbon (High)` 架构专家独立评审定稿 · 面向 `v0.14.0-beta.5`（最小前向接缝）与 `v0.15.0`（3 波次 8 路无冲突 DAG 完整落地）

## 一、版本切入策略、与 `#157` 的前向解耦及双后端分层

### 1.1 版本拍板：`0.14.0-beta.5` 留 2 处零膨胀接缝，`0.15.0` 完整落地
- **`v0.14.0-beta.5`（随 `#157` 顺手预留，≤ 15 行代码、0 新配置键、0 外部调用、0 主桶字节消耗）**：
  1. **接缝 ① `scripts/impact_chains.py` 的单调上推参数 `extra_signals=None`**：定档函数签名预留 `compute_chains(root, wt, base=None, extra_signals=None)`，约定可选字典 `{"non_leaf_callers": [...], "cross_tier_files": [...], "cross_repo_hits": [...], "uncovered_files": [...]}`。`beta.5` 传 `None` 走纯确定性规则；非空时**只许升档不许降档**（如命中 `leaf_ui_paths` 初判 `L1`，但存在非叶调用者或未覆盖文件则反证升 `L2`，存在跨仓引用则升 `L3`）。
  2. **接缝 ② `must-walk.json` 与 `impact.compute_plan` 顶层预留 `"graph"` 元数据槽位**：默认 `{"provider": "none", "fresh": false}`，`fulltest.py` 原样透传保留，到 `0.15.0` 直接注入图谱诊断与扩面链路，零破坏向下兼容。
- **`v0.15.0`（与 `#150` Phase 2、PR `#71` 同版并行推进）**：分 3 波次 8 路零冲突 DAG 完整落地双后端 Provider、增量 CI `∪` 扩面、`#157` 入边反证升档、`fac split --graph` 隐性符号耦合预警、`fac repo --arch|--graph` 体检、以及面向沙箱与远端工人的零凭据脱敏调用链简报。

### 1.2 项目画像自适应选档与三级平滑降级（`FAC_CODEGRAPH=auto`）

`FAC_CODEGRAPH=auto`（默认）不是被动等用户手工配好才用，而是**先对当前项目做轻量本地画像（< 200ms，纯只读）**，按四个客观维度自动判定该项目最匹配的等级，再按本机实际工具就绪情况自动启用或平滑降级：
- **画像四维**：① 语言覆盖率（TS/JS/Py/Go/Rust/Java/C#/C/C++/Swift 等 30+ 支持语言占比 vs Bash/Markdown）；② 索引规模（受支持代码文件数）；③ 多仓拓扑（是否配了 `.factory/topology.json` 跨仓契约）；④ 本机工具就绪度（`codegraph` CLI、`spannercg` CLI + 可达端点）。

| 项目画像（自动识别） | 目标等级 | 自动启用与平滑降级动作（零隐形联网、零自动拉 Docker、零 Git 污染） |
|---|---|---|
| **小仓 / 纯 Shell / 文档仓**<br>（受支持代码文件 `< 50`，或 Bash/Shell/文档占比 `> 80%`） | **Tier 3（内置确定性基线）** | 自动保持纯内置规则（`impact.py` + `#157` + `flow.py` + `repo-check.py`），不建 `.codegraph/`、零额外开销 |
| **中大型单仓业务项目**<br>（TS/Py/Go/Rust/Java 等受支持文件 `≥ 50` 且无跨仓拓扑） | **Tier 1（本地 `codegraph` SQLite）** | ① 本机已装 `codegraph` CLI：首次 `fac start` / `fac repo --graph` / `fac split --graph` 时**自动初始化本地 `.codegraph/`**（通过 `git rev-parse --git-path info/exclude` 自动排除，绝不脏工作树）并启用全链路图谱；可通过 `FAC_CODEGRAPH_AUTO_INIT=off` 关自动初始化；<br>② 未装 `codegraph`：平滑回退 Tier 3，在 `fac start`/`fac health` 给出一条精准安装提示（绝不偷偷下载二进制、绝不阻断开工） |
| **多仓协作 / 超大强类型仓**<br>（存在 `.factory/topology.json` 跨仓契约，或强类型代码文件 `≥ 1,500`） | **Tier 2（`spannercg` + `--scip`）** | ① 本机已配通 `spannercg`（本地免费 Spanner Omni 或团队只读 Cloud Spanner）：自动启用跨仓查询（`--repo <peer>`）与 `--scip` 精确入边，同时单仓工作树实时对账由 Tier 1 `codegraph` 互补；<br>② 未配通 `spannercg`：**自动平滑降级到 Tier 1 `codegraph`**（若 `codegraph` 亦未装再降 Tier 3），并在 `fac start`/`fac health` 提示可按需升级至 Tier 2（绝不自动起 Docker 或开通云资源） |

- `FAC_CODEGRAPH=off`：显式关闭，直接走 Tier 3，零子进程开销；显式写 `codegraph` 或 `spannercg` 时强制优先对应后端（不可用时仍安全回退 Tier 3 并留痕 `degraded_reason`，绝不阻断流水线）。

---

## 二、五大核心工程难题的架构解法

### 2.1 统一 Provider 抽象与规范 JSON 契约（`scripts/codegraph.py` ≤ 380 行）
纯 Python 标准库实现，零第三方依赖，严格遵守 `portability.py`（统一用 `subprocess.run(..., timeout=sec, stdin=subprocess.DEVNULL)`）与 `boundary.py`（`placing.guard_remove` / `read_uint` / `safe_text`）。

统一信封 Schema v1：
`{"schema": 1, "provider": "codegraph|spannercg|none", "ok": true, "fresh": true, "complete": false, "degraded_reason": "", "elapsed_ms": 0, "indexed_head": "", "target_head": "", "covered_files": [], "uncovered_files": []}`

五类标准能力方法：
1. `status(root, wt=None)`：探测可执行文件、`.codegraph/` 存在性、`spannercg status` 连通性、`worktree_mismatch` 及 `.scip` 提交号一致性。
2. `affected(root, wt, base_ref)`：喂 `git -C wt diff base_ref...HEAD -- <covered_files>` 给 `codegraph affected --stdin --cross-tier --json`（仅 `spannercg` 可用时退化为改动顶层符号查 `impact --depth 2 --json` 并按 `impact.is_test()` 过滤测试路径）；返回 `tests[]`、`cross_tier_files[]`、`callers[]`。
3. `impact(root, targets, depth=2, repos=())`：查导出符号/文件的入边冲击链，返回 `nodes[]`、`non_leaf_callers[]`、`cross_repo_hits[]`。
4. `cycles(root)`：调 `codegraph cycles --json` 归一化为环路径列表。
5. 简报与信号组装（拆入 `scripts/codegraph_brief.py` ≤ 260 行）：面向作者/审验渲染脱敏 Markdown 简报与 `#157` `extra_signals`。

### 2.2 Worktree 与索引新鲜度一致性 + 未覆盖语言 Fail-Closed
1. **禁止多工作树并发写 `ROOT/.codegraph/`**：
   - `fac add` / `fac split --graph` 只读查 `ROOT/.codegraph/`（若 `ROOT` 落后于 `HEAD`，在 `fcntl` 锁下跑一次 ≤ 5s 的增量 `codegraph sync`）。
   - `plan_checks` / `ci_main` / `fulltest` 面向工人工作树 `wt` 时：若 `ROOT/.codegraph/` 存在，先将 SQLite 干净快照拷入 `wt/.codegraph/`（用 `git -C wt rev-parse --git-path info/exclude` 排除，零脏状态、不进提交、不进 `_ref/`），随后在 `wt` 内跑一次百毫秒级增量 `codegraph sync`，确保分支新增调用边与删改符号精确可见。
2. **`spannercg` 与 `--scip` 陈旧识别**：遇到 `worktreeMismatchWarning` 或 `indexedCommit != target_head` 时立即标 `fresh = False, complete = False`；已知入边仍可并入扩面，但绝不采信“无其他影响”的零结论。`--scip` 仅在与基线 SHA 一致时标新鲜，过期则在 `fac repo --graph` 提示 `scip 已过期`。
3. **未覆盖语言与配置粘合层 Fail-Closed（硬铁律）**：
   - 提取内核不含 Bash/Shell（`.sh`/`.bash`/无后缀 `#!.*sh` 如 `scripts/fac`）也不理解 `.yml`/`.sql`/`.json`/`.toml`/`Dockerfile` 的语义引用。
   - 按内置 `SUPPORTED_EXTS` 拆分 `covered_files` 与 `uncovered_files`。只要 `uncovered_files` 非空：`complete = False`；在 `impact.py` 中，若未覆盖文件未被 `rules` 或 `derive()` 静态覆盖，即便图谱为已覆盖文件找到了测试也一律回退 `mode = "full"`；在 `#157` 定档中存在非纯文案/样式的未覆盖文件时，禁止判为 `L1`。

### 2.3 严格单调不减原则（`∪` 并集护栏）
图谱在全链路只有“扩面”和“升档”权，没有任何减法权：
- **增量 CI（`scripts/impact.py`）**：6 道既有硬全量闸优先短路；必测集 = `rules ∪ derive ∪ codegraph ∪ author`；图谱新增测试同样经 `_bad_sections()` 核验并记入 `metrics-incremental.jsonl` 的 `graph_tests` 字段，受同一漏检熔断器约束。
- **分级链路验收（`#157`）**：`Tier = max(static, graph)`，`MustWalk = static ∪ graph`；`L1` 叶路径经图谱 2 跳入边反证命中非叶调用者即升 `L2`，命中跨仓引用即升 `L3`。
- **拆活与体检（`scripts/flow.py` / `scripts/repo-check.py`）**：保留文件地盘硬互斥，对不重叠但存在 1 跳直接符号调用边的并行作者任务输出非阻断 `【符号耦合提醒】`（`fac split --graph` 输出 `symbol_couplings`）；`fac repo --arch` 循环依赖取 `scan_cycles ∪ codegraph.cycles()` 并集去重。

### 2.4 远端/`bwrap` 沙箱零凭据赋能与 KV Cache 前缀粘性
1. **全场所直达主通道**：主控侧在沙箱外生成 **≤ 45 行、≤ 3,200 B** 的 `## 代码图谱调用链简报（自动摘录，只读参考）`（仅含相对路径、符号名、行号与调用边方向，不摘录源码字面量），作者活由 `scripts/fac` 拼入 `brief.run.md` 动态尾段，审验活由 `scripts/pump.py` `gen_brief()` 紧跟作者交付摘要拼入（覆盖本机、SSH、插件场所与 GitHub 中转仓 100% 场景）。
2. **本机/SSH 扩展辅通道**：`$wt` 就绪后可选写入 ≤ 16 KB / ≤ 200 行只读 `$wt/_ref/codegraph-context.md`（写进 worktree `info/exclude`，`remote.sh` 自动同步并 `chmod a-w`，收尾不入提交；原 `brief.md` 不写 `_ref/` 字面量防入队误拦）。
3. **脱敏 Fail-Closed**：落盘前强制跑 `sanitize.scan_paths` + `placing.safe_text`，命中任何疑似密钥/私有词立即整份丢弃不发送。
4. **KV Cache 前缀粘性零退化**：`brief.run.md` 上半段静态前缀（`header.md → 角色规范 → craft → 结果表`）一字节不动，图谱简报严格放在动态尾段 `worker_brief` 与 `FAC_REVIEW_ITEMS` 之后，静态前缀 SHA256 100% 恒等。

### 2.5 热路径隔离与超时缓存表
- **严禁**在 `scripts/dispatch.py`（1s）、`scripts/patrol.py`（5m）、`scripts/proto.py`（1s）中 import 或调用 `codegraph`。
- 硬超时与缓存（存 `_tmp/factory/cg-cache/`）：`fac add` 1.5s、`fac split --graph` 3.0s、作者派工简报 3.0s、`plan_checks`/`gen_brief`/`ci_main` 5.0s（**交活算 1 次，三处 0ms 共享缓存**）、`fac fulltest` 8.0s、`fac repo --arch|--graph` 5.0s（`--graph-init`/`--graph-sync` 交互执行限 120s）。

---

## 三、模块边界、配置键、主桶 0 B 与最大并行 DAG

### 3.1 文件与主桶预算（新建文件均 ≤ 400 行，主桶净增 `0 B`）
- **新增**：`scripts/codegraph.py`（≤ 380 行）、`scripts/codegraph_brief.py`（≤ 260 行）、`codegraph-setup.md`（待建于 `assets/examples/`，不占 38,000 B 主桶）、`codegraph.sh`（待建于 `scripts/selfcheck/`，第 39 片，由 `partition.py` 自动匀入现有 CI 份数、0 新增 CI job）。
- **既有薄接线**（每处 ≤ 35 行）：`scripts/places.py`、`scripts/impact.py`、`scripts/impact_chains.py`、`scripts/flow.py`、`scripts/repo-check.py`、`scripts/pump.py`、`scripts/fac`、`scripts/selfcheck/common.sh`、`README.md`、`README.zh-CN.md`、`AGENTS.md`。
- **零新增顶层命令**：全部复用既有 `fac split --graph`、`fac repo`（扩展 `--graph`/`--graph-init`/`--graph-sync`）与 `fac fulltest`，`SKILL.md`/`references/`/`assets/templates/` 净增 `0 B`；`scripts/fac` → `scripts/codegraph_brief.py` → `scripts/codegraph.py` → 示例文档全链路 0 孤儿。

### 3.2 新增配置键（公开仓 vs 本机边界）
- **`PROJECT_KEYS`**（可进项目 `.factory/config`）：`FAC_CODEGRAPH`（`auto|codegraph|spannercg|off`）、`FAC_CODEGRAPH_AUTO_INIT`（`on|off`，默认 `on`，控制 `auto` 命中 Tier 1 时是否自动在 `info/exclude` 隔离下建 `.codegraph/`）、`FAC_CODEGRAPH_DEPTH`（`1..5`，默认 `2`）、`FAC_CODEGRAPH_BRIEF`（`on|off`，默认 `on`）。
- **`MACHINE_KEYS`**（仅认 `~/.config/factory/config` 或环境变量，项目写无效并告警）：`FAC_CODEGRAPH_` 前缀（`FAC_CODEGRAPH_BIN`/`FAC_CODEGRAPH_TIMEOUT_S`）、`FAC_SPANNERCG_` 前缀（`FAC_SPANNERCG_BIN`/`FAC_SPANNERCG_ENDPOINT`/`FAC_SPANNERCG_PROJECT`/`FAC_SPANNERCG_INSTANCE`/`FAC_SPANNERCG_DATABASE`）。

### 3.3 分波次零冲突最大并行 DAG

| 波次 | 切片名 | 地盘（同波 100% 零重叠） | 预估 | 前置依赖 | 交付出口判据 |
|---|---|---|---|---|---|
| 前置 `0.14.0-beta.5` | 并入 `#157` 切片 | `scripts/impact_chains.py` `scripts/impact.py` | +15 行 | 无 | `extra_signals=None` 单调上推与 `"graph"` 元数据槽位就绪 |
| `0.15` Wave 1 | `W1-A` `cg-config-keys` | `scripts/places.py` `scripts/selfcheck/places.sh` | 20 分 80 行 | 无 | 配置键归类与项目越权写 `FAC_SPANNERCG_*` 告警全绿 |
| `0.15` Wave 1 | `W1-B` `cg-provider-core` | `scripts/codegraph.py` | 40 分 350 行 | 无 | Schema v1 四方法、worktree 隔离副本、语言门卫与 SHA 缓存完备 |
| `0.15` Wave 1 | `W1-C` `cg-brief-sanitize` | `scripts/codegraph_brief.py` + 示例文档 `codegraph-setup.md`（待建于 `assets/examples/`） | 35 分 340 行 | 无 | ≤45 行/3.2KB 简报、`_ref/` 只读生成、`sanitize` 熔断与 `extra_signals` 完备 |
| `0.15` Wave 2 | `W2-A` `cg-wire-impact` | `scripts/impact.py` `scripts/impact_chains.py` `scripts/selfcheck/ci.sh` | 35 分 160 行 | `W1-A` `W1-B` `W1-C` | 增量 CI `∪` 扩面、`uncovered_files` 回退全量、`#157` L1→L2/L3 升档全绿 |
| `0.15` Wave 2 | `W2-B` `cg-wire-split` | `scripts/flow.py` `scripts/selfcheck/flow.sh` | 30 分 140 行 | `W1-A` `W1-B` | `fac add` 与 `fac split --graph` 输出跨地盘 `symbol_couplings` 提醒 |
| `0.15` Wave 2 | `W2-C` `cg-wire-repo` | `scripts/repo-check.py` `scripts/selfcheck/repo.sh` | 25 分 120 行 | `W1-A` `W1-B` `W1-C` | `fac repo --graph\|--graph-init\|--graph-sync` 与 `--arch` `cycles` 并集全绿 |
| `0.15` Wave 2 | `W2-D` `cg-wire-sandbox` | `scripts/fac` `scripts/pump.py` | 35 分 150 行 | `W1-A` `W1-B` `W1-C` | `brief.run.md` 尾段简报（前缀哈希不变）、审验简报与交活缓存复用 |
| `0.15` Wave 3 | `W3-A` `cg-selfcheck-docs` | 自检第 39 片 `codegraph.sh`（待建于 `scripts/selfcheck/`）、`scripts/selfcheck/common.sh` `README.md` `README.zh-CN.md` `AGENTS.md` | 40 分 360 行 | Wave 2 全部 | 假 `codegraph`/`spannercg` 替身双平台全绿，主桶 38,000B 与 0 孤儿全绿 |

---

## 四、反模式与明确不做清单
1. **绝不打包第三方二进制或增加 `package.json` 依赖**：保持纯标准库与零强制外部依赖。
2. **绝不由 `fac` 自动启停 Spanner Omni Docker 容器或偷偷联网下载二进制**：小仓/纯 Shell 仓自动走 Tier 3 零落盘；仅在项目画像命中 Tier 1 且本机已装 `codegraph` CLI（且未关 `FAC_CODEGRAPH_AUTO_INIT`）时才自动在 `info/exclude` 隔离下建 `.codegraph/`，保证 `git status` 永远干净。
3. **绝不把 GCP/Spanner 凭据、数据库连接或整份 `.codegraph/` 库塞进工人 `bwrap` 沙箱或远端打工机**。
4. **绝不用图谱做任何减法**：不减确定性测试、不绕 `core_full_paths`、不降 `#157` 验收档位、不把未覆盖语言当“0 影响”。
5. **绝不进调度热循环（`dispatch`/`patrol`/`proto`）与 `brief.run.md` 静态前缀段**。
6. **绝不在文档提前写未落地的 `fac <新子命令>` 字面量**，严守全仓 `text.sh` 门禁。
