# 代码图谱（`codegraph` / `spannercg`）接入

> `scripts/codegraph_brief.py` 按这一页的配置出简报、只读参考和升档信号；为什么这样定见 `.factory/plan/codegraph-0.15.md`。

## 开关 `FAC_CODEGRAPH`

- `auto`（默认）：先给项目画像，自动选档；本机没装工具就平滑降级，不报错、不阻断。
- `codegraph`：强制本地 `codegraph`，没装回退内置规则。
- `spannercg`：强制 `spannercg`，没配通降到 `codegraph`，再降内置规则。
- `off`：关掉，简报给空串。

| 画像 | 档 | 动作 |
|---|---|---|
| 小仓、纯 Shell、文档仓（受支持代码文件不到 50 个） | Tier 3 | 只用内置规则，不建索引 |
| 中大型单仓（受支持文件 50 个以上，没有跨仓拓扑） | Tier 1 | 装了 `codegraph` 且 `should_auto_init()` 为真（本机全局授权或项目明写 `on`；明写 `off` 仍拦）时在 `info/exclude` 隔离下自动建索引 |
| 多仓或超大仓（有 `.factory/topology.json`，或强类型文件 1,500 个以上） | Tier 2 | `spannercg` 配通就查跨仓入边 |

## 安装与验证（`colbymchenry/codegraph` v1.6.7）

```bash
# 一键安装（官方安装脚本）
curl -fsSL https://raw.githubusercontent.com/colbymchenry/codegraph/main/install.sh | sh
# 或用 npm 全局安装
npm i -g @colbymchenry/codegraph
# 验证 CLI 与版本，再让 fac 看一眼画像与本机工具就绪情况
codegraph --version
codegraph status --json
fac repo
```

## 写在哪

- 项目 `.factory/config`：`FAC_CODEGRAPH`、`FAC_CODEGRAPH_AUTO_INIT`（`on`/`off`/`auto`；留空或 `auto` 跟本机全局授权走，见「本机全局配置」）、`FAC_CODEGRAPH_DEPTH`（1 到 5，默认 2）、`FAC_CODEGRAPH_BRIEF`（`on`/`off`）。
- 本机 `~/.config/factory/config`：`FAC_CODEGRAPH_BIN`、`FAC_CODEGRAPH_TIMEOUT_S`、`FAC_CODEGRAPH_INIT_TIMEOUT_S`（首次建库与紧随首轮 sync 的独立超时，默认 300 秒）和 `FAC_SPANNERCG_BIN`、`FAC_SPANNERCG_ENDPOINT`、`FAC_SPANNERCG_PROJECT`、`FAC_SPANNERCG_INSTANCE`、`FAC_SPANNERCG_DATABASE`。本机这份的键（端点、项目号、init 超时等）写进项目配置无效并告警；`FAC_CODEGRAPH_INIT_TIMEOUT_S` 只认环境变量与本机配置，日常查询超时仍由 `FAC_CODEGRAPH_TIMEOUT_S` 管。

```ini
# .factory/config（跟仓库走）
FAC_CODEGRAPH=auto
FAC_CODEGRAPH_DEPTH=2
```

```ini
# ~/.config/factory/config（不进仓库，不写密钥）
FAC_CODEGRAPH_TIMEOUT_S=5
FAC_CODEGRAPH_INIT_TIMEOUT_S=300
FAC_SPANNERCG_ENDPOINT=localhost:9010
```

## 联调

```bash
fac repo          # 体检：看画像落在哪一档、本机工具就绪没有
fac split --graph # 拆活：并行任务之间有直接符号调用边时给【符号耦合提醒】
fac fulltest      # 分级链路按图谱入边只升不降
```

工人拿到的简报不超过 45 行、3,200 字节，本机工作树里另有只读的 `_ref/codegraph-context.md`（已进 `info/exclude`，`git status` 保持干净）。两样只有相对路径、符号名、行号和 `caller -> callee` 方向；发出前过 `sanitize` 扫描，命中疑似密钥就整份丢弃。

## 本机全局配置（一次授权）

用户授权后运行 `fac start --setup-codegraph`：安装 CLI → `codegraph install -y` 接入全局 MCP → 原子写 `<FAC_HOME>/codegraph-configured`；Tier 1/2 仓额外跑 `codegraph init -y --local-only .`。读取 `bin:` 时强制绝对路径与普通可执行文件校验，并拒绝 `/proc/self`、`/proc/thread-self`、`/proc/<pid>/cwd` 等动态 cwd 语义路径（含前导 `//` 归一化与任意中间目录软链接逐跳）。暂不用运行 `fac start --decline-codegraph`（写 `codegraph-declined`，本机全局不再提示）。

授权过以后，项目没明写时 `FAC_CODEGRAPH_AUTO_INIT` 留空或 `auto`，`scripts/codegraph.py` 的 `should_auto_init()` 就给 Tier 1/2 自动建库：其中 `global_configured()` 判 `<FAC_HOME>/codegraph-configured` 授权（文件在、`mcp_installed` 为 true、解析得出可用 CLI），`impact`、`flow`、`sync-root` 都问它，再把结果传给 `ensure_worktree_index(auto_init=...)`；没授权的机器仍是拦，明写 `off` 照旧拦、明写 `on` 放行。`ensure_worktree_index(auto_init=True)` 本身不读全局授权，只按传入参数与 `FAC_CODEGRAPH_AUTO_INIT` 明写 `off` 拦。

主仓的日常同步用 `python3 scripts/codegraph.py sync-root --root <仓库>`（`sync_root_index` 的注释说是给 `fac land`、`fac patrol` 用的，这一版这两处还没调用，现在这样手动调）：非阻断增量同步，已有 `.codegraph/` 就地 `sync` 并补 `info/exclude`，没有时按上面的口径建库或跳过，不成就回降级信封、不抛异常。`--root` 指的目录不存在时退 `2`（stderr 说明，信封 `degraded_reason` 写「目标目录不存在」）。
