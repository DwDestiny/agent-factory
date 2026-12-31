# 代码图谱（codegraph / spannercg）：选档降级、单调扩面与脱敏简报

## 子功能

| 形态 × 入口 | 状态 |
|---|---|
| 项目画像选档 × `python3 scripts/codegraph.py profile --root <仓库>`：受支持源码不足 50 个或 Shell/文档占比超 0.8 是 Tier 3；`.factory/topology.json` 在或强类型文件满 1500 是 Tier 2；其余 Tier 1 | 本文件覆盖 |
| 三级降级 × `FAC_CODEGRAPH=auto/codegraph/spannercg/off`：Tier 2 先 `spannercg`（要同时有 `FAC_SPANNERCG_BIN` 与 `FAC_SPANNERCG_ENDPOINT`），缺了降 `codegraph`，再缺用内置基线；`off` 零子进程 | 本文件覆盖 |
| worktree 索引隔离 × `ensure_worktree_index`：主仓 `.codegraph/` 隔离复制到 worktree，`.codegraph/` 写进 `info/exclude`，工作树保持干净 | 本文件覆盖 |
| 全仓本地 `info/exclude` 软链防线 × T03（`c3a8aa70`）：`scripts/codegraph.py` 的 `_exclude_target` / `append_exclude` 与 CLI 子命令 `append-exclude` 统一承担 fail-closed 落点核验与通用追加；`.git`、`.git/info`、`info/exclude` 软链或越出 `git common dir` 都拒写，合法 linked worktree 落主仓 common dir；`codegraph.py`、`scripts/fac` 的 `fac init`、`scripts/start.py` 的 `check_p1` 走 `append_exclude`，`codegraph_brief.py`、`skill_sync.py` 复用 `_exclude_target` 落点核验；`scripts/selfcheck/codegraph.sh` 覆盖这五路软链回归与静态防回退守卫 | 本文件覆盖 |
| 主仓非阻断增量同步 × `python3 scripts/codegraph.py sync-root --root <仓库>`，三处入口都接到 `sync_root_index`：`fac land` / `fac land --batch` 合入收尾（`scripts/fac` 的 `land_sync_codegraph`）当 `FAC_CODEGRAPH=off`（含 `0`/`no`/`false`，不分大小写），或主仓既无 `.codegraph/` 又无 `<FAC_HOME>/codegraph-configured` 且 `FAC_CODEGRAPH_AUTO_INIT` 不是 `on`/`1`/`yes`/`true`（不分大小写）时直接 `return 0`，不快进主检出、也不起 Python；满足启用条件且主检出干净、位于 `$BASE`、`HEAD` 是 `origin/$BASE` 的祖先（相等或只落后、未分叉）时，才静默 `git merge --ff-only origin/$BASE` 再非阻断调用，脏树/非主线/分叉不动树跳过，调了不成只当没同步、合入照常算成；`fac patrol`（`scripts/patrol.py` 的 `_sync_project_codegraph`）对已有 `.codegraph/` 的仓按 `FAC_PATROL_CG_SYNC_S`（缺省 900 秒）做非阻断增量同步，只同步已有索引、不建库不自愈；以及本子命令和自检。已有 `.codegraph/` 就在锁内 `codegraph sync` 并补 `info/exclude`；没有时只在 `should_auto_init()` 为真（本机全局授权或项目明写开，明写 off 仍拦）且画像 Tier 1/2 才 `init` + `sync`，其余跳过。已有 `.codegraph/` 是半截空壳（`sync` 报没初始化，`init` 中途被杀留下的）且允许自动建库时补一次 `init` 再 `sync` 自愈（信封 `self_healed=True`），`database is locked` 不重跑 `init`、照常降级。不成就回降级信封、不抛异常；跳过一律 `ok=True`、`synced=False`、`skipped=True`（锁被占时另带 `lock_busy=True`）。`--root` 指的目录不存在：往 stderr 说一句、信封 `degraded_reason` 写「目标目录不存在」并退 `2` | 本文件覆盖 |
| 远程打工机按需共享建库 × `scripts/drivers/remote.sh prepare` + `places.py` `PROBE_SH`：探测记录 `codegraph=ok` 与版本（PATH、`~/.local/bin`、`~/.cargo/bin`、`FAC_TOOLS_DIR/*/bin`）；Tier 1/2 且 `FAC_REMOTE_CODEGRAPH != off` 时在远端 `~/fac/codegraph/<REPO_KEY>` 初始化/增量 `init -y --local-only .` + `sync`，start 复制快照到工作树并写 `info/exclude`、把 codegraph 所在 bin 写进 `run.env` 的 `FAC_EXTRA_PATH`；缺 CLI/sync 失败或超时只打一行非阻断诊断照常派工；off 直接跳过不建库 | 本文件覆盖 |
| `fac repo --graph` / `--graph-status` / `--graph-init` × 循环依赖和静态扫描归一化去重后并集 | `--graph`、`--graph-status` 本文件覆盖；`--graph-init` 见 `repo-arch.md` |
| `fac split --graph` × 并行任务间的 1 跳跨地盘调用边给符号耦合预警；没探成的原因写在 `graph.degraded_reason` | 本文件覆盖 |
| `impact` / `impact_chains` × 图谱给的测试只增不减；改到未覆盖语言回退全量；图谱信号只升不降（L1→L2、跨仓→L3） | 本文件覆盖，链路口径见 `impact-autocheck.md` |
| 脱敏简报与只读参考 × `scripts/codegraph_brief.py`：简报不超过 45 行 3200 B；像环境变量赋值、连接串、跳过扫描标记的项整份丢弃；参考文件 `_ref/codegraph-context.md` 只读，空内容或熔断时删旧文件 | 本文件覆盖 |
| 本机全局一次授权引导 × `fac start --setup-codegraph` / `--decline-codegraph` 与 `install.mjs`：写 `<FAC_HOME>/codegraph-configured`（`bin:` 强制绝对路径 `os.path.isabs` + `realpath` 普通可执行文件校验，拒绝 `/proc` 动态 cwd 语义路径）或 `codegraph-declined`；未授权只读提示 | 本文件覆盖 |
| 自动建库的判定 × `scripts/codegraph.py` 的 `global_configured()` / `should_auto_init()`：前者判本机全局一次授权成不成立（`<FAC_HOME>/codegraph-configured` 在、`mcp_installed` 为 true 且解析得出可用 CLI，查不到、读不了、认不出一律算没授权）；后者是项目没明说时要不要自动建 `.codegraph/` 的单一真源（`impact`、`flow`、`sync_root_index` 都问它）：`FAC_CODEGRAPH_AUTO_INIT` 留空或 `auto` 跟本机授权走，明写 `on`/`1`/`true`/`yes` 放行、明写 `off`/`0`/`false`/`no` 仍拦，别的词认不出按拦 | 本文件覆盖 |
| worktree 同步后新鲜度简报 × `scripts/fac` 注入段（`fCG4`）：新建关联工作树先 `ensure_worktree_index` 再出简报与只读参考（同步后 `新鲜：是/完整：是`），未设 `FAC_CODEGRAPH_TIMEOUT_S` 时 ensure 默认超时 10s | 本文件覆盖 |
| 真 `codegraph` / `spannercg` CLI 的索引质量、新鲜度判断是否准 | 替身盖不住；自检只用假 CLI 验接法和护栏 |

## 怎么到这里

`scripts/codegraph.py` 是图谱核心，给统一信封（`provider`、`ok`、`fresh`、`complete`、`degraded_reason`、`covered_files`、`uncovered_files`）；接入方是 `scripts/repo-check.py`、`scripts/flow.py`、`scripts/impact.py`、`scripts/impact_chains.py`。`scripts/dispatch.py`、`proto.py` 不加载图谱模块；`scripts/patrol.py` 仅在 `_sync_project_codegraph` 中按需延迟导入。配置分两处：项目 `.factory/config` 写 `FAC_CODEGRAPH`、`FAC_CODEGRAPH_AUTO_INIT`、`FAC_CODEGRAPH_DEPTH`、`FAC_CODEGRAPH_BRIEF`、`FAC_REMOTE_CODEGRAPH`（`auto|off`，默认 `auto`；`off` 时远端 prepare 不建索引）；本机 `~/.config/factory/config` 写 `FAC_CODEGRAPH_BIN`、`FAC_CODEGRAPH_TIMEOUT_S`、`FAC_CODEGRAPH_INIT_TIMEOUT_S`（首次建库与紧随首轮 sync 的独立超时，默认 300s，也用作远端 prepare 的建库/sync 超时）和 `FAC_SPANNERCG_*`，写进项目配置不生效。`scripts/codegraph.py remote-plan --root <仓库>` 给出远端计划（`enabled`、`tier`、`mode`、`reason`、`timeout_s`）；远端共享缓存目录名只由 `scripts/drivers/remote.sh` 的 `REPO_KEY` 算一份（依赖缓存与 codegraph 共用，Python 侧不另算）。全文见 `assets/examples/codegraph-setup.md`。本机全局一次授权走 `fac start --setup-codegraph`（安装 CLI、`codegraph install -y` 接入全局 MCP、原子写 `<FAC_HOME>/codegraph-configured`，记 `mcp_installed` 与 `bin:` 绝对路径）或 `fac start --decline-codegraph`（写 `codegraph-declined`，本机不再提示）；`install.mjs` 交互确认同样落这份全局配置。读取 `codegraph-configured` 的 `bin:` 时强制 `os.path.isabs` 与 `realpath` 普通可执行文件校验，拒绝 `/proc/self/`、`/proc/thread-self/`、`/proc/<pid>/cwd` 等动态 cwd 语义路径（含归一化与前导 `//` 折叠、任意中间目录软链接逐跳目标与 realpath 校验），相对路径不生效。任务书注入段先 `ensure_worktree_index` 同步 worktree 索引再取状态，同步后新鲜度简报（`fCG4`）按同步后状态给 `新鲜：是/完整：是`；未设 `FAC_CODEGRAPH_TIMEOUT_S` 时 ensure 默认超时 10 秒，显式配置则严格按配置值。

全仓本地 `info/exclude` 的集中防线在 `scripts/codegraph.py`：`_exclude_target` 先定真实落点并 fail-closed 核验，`.git`、`git common dir`、`.git/info`、`info/exclude` 是软链、类型不对或真实路径越出 `git common dir` 都拒写；合法 linked worktree 落到主仓 common dir。`append_exclude` 与 CLI 子命令 `append-exclude` 是通用追加入口：`codegraph.py` 的 `.codegraph/`、`scripts/fac` 的 `fac init`、`scripts/start.py` 的 `check_p1` 走它；`scripts/codegraph_brief.py` 与 `scripts/skill_sync.py` 复用 `_exclude_target` 核验后写 `_ref/` 行。`scripts/selfcheck/codegraph.sh` 覆盖这五路的软链回归，并用静态守卫拦住新增裸写口。

## 怎么操作

离线自检不装真 CLI：假 `codegraph`/`spannercg` 替身和假 git 仓都建在临时目录里。

```bash
[ -n "${FACTORY_ROOT:-}" ] && [ -n "${VF_PROJECT:-}" ] && [ -n "${VF_EV:-}" ] || { echo '先 source <夹具>/env'; exit 1; }
cd "$FACTORY_ROOT"
./fac selfcheck --only codegraph > "$VF_EV/codegraph.out" 2>&1; [ $? = 0 ]
grep -qE '片「代码知识图谱双后端与集成自检（codegraph）」共 [0-9]+ 项，全过' "$VF_EV/codegraph.out"
[ "$(grep -c '^  过' "$VF_EV/codegraph.out")" -ge 19 ]
grep -q 'FAC_CODEGRAPH=off：五个入口都退 provider=none，零子进程' "$VF_EV/codegraph.out"
grep -q '图谱 tests 只增不减，未覆盖语言回退全量' "$VF_EV/codegraph.out"
grep -q '图谱信号只升不降' "$VF_EV/codegraph.out"
grep -q '共耗时' "$VF_EV/codegraph.out" && ! grep -q '^  没过' "$VF_EV/codegraph.out"
```

按编号跑同一节：`./fac selfcheck --only 39`。本机装了真 CLI 时看画像和状态：`fac repo --graph-status`。

## 容易看错的地方

- `symbol_coupling_warnings` 回空列表不等于“无耦合”，要先看 `symbol_coupling_probe(...)["graph"]["degraded_reason"]` 是不是空串。
- Tier 2 的 `spannercg` 要二进制和端点都有才算配通；只给端点不算。
- 画像里 Tier 3、两个后端都缺时，原因写在 `hint`，到 `status()` 的信封里才挪进 `degraded_reason`。
- 远端 prepare 只在项目画像 Tier 1/2、`FAC_REMOTE_CODEGRAPH != off` 且远端 PATH/`~/.local/bin`/`~/.cargo/bin`/`FAC_TOOLS_DIR/*/bin`（prepare 与 `PROBE_SH` 同口径加载 `fac-path.sh`）找得到 `codegraph` 时建 `~/fac/codegraph/<REPO_KEY>` 共享缓存；远端没装、sync 失败或超时会打一行诊断并退 0，照常派工，沿用主控机注入尾段的脱敏简报；`off` 时直接跳过远端建库（不调用 codegraph）；start 只在快照复制成功时把 codegraph 所在 bin 写进 `run.env` 的 `FAC_EXTRA_PATH`。
- Tier 2 降级 `provider="codegraph"` 时 `ensure_worktree_index(..., auto_init=True)` 与 `fac repo --graph-init` 成功初始化建库；`FAC_CODEGRAPH_TIMEOUT_S` 只保护日常查询，首次建库与紧随首次建库后的首轮 `sync` 用独立 `FAC_CODEGRAPH_INIT_TIMEOUT_S`（环境变量优先，其次本机 `~/.config/factory/config`，不读项目配置，默认 300s）。`ensure_worktree_index(auto_init=True)` 的 `auto_init` 只是调用方传入的开关，自身不读全局授权，只在 `FAC_CODEGRAPH_AUTO_INIT` 明写 `off`/`0`/`false`/`no` 时仍拦；本机全局授权后 `FAC_CODEGRAPH_AUTO_INIT` 留空或 `auto` 给 Tier 1/2 自动建库，是调用方 `should_auto_init()`（`impact`、`flow`、`sync_root_index`）先判授权再把布尔传给 `ensure_worktree_index(auto_init=...)`，没授权的机器仍是拦；显式 `--graph-init`（`force_init=True`）放行。
- 简报里“两词”的条目（如 `import os`）会被按“路径 符号名”解析照实渲染；它不是密钥，但别把简报当成“绝无源码片段”的证明。
- 图谱只扩面：`impact.py` 的清单不会比关掉图谱时短，`impact_chains.py` 的档只会升不会降。
- `<FAC_HOME>/codegraph-configured` 的 `bin:` 必须是绝对路径的普通可执行文件，且不能是指向 `/proc/self`、`/proc/thread-self`、`/proc/<pid>/cwd` 的动态 cwd 语义路径（前导 `//`、`..`/`.` 归一化与任意中间目录软链接逐跳都会被看穿）；相对路径（如 `./evilcg`）即使存在也不生效，避免按当前项目目录执行。
