# Issue #150 开放控制协议入口（`proto` 子命令 / YCP v1 `factory.*` 能力域）架构设计与并行拆活方案

> 2026-12-22 · 面向 Phase 1 MVP（stdio NDJSON + `ssh -T` 直连 + 10 项 `factory.*` 方法 + `<=80` 行参考客户端 + 独立协议自检片）

## 一、全仓门禁红线与隐蔽约束（实读核实）
1. **主桶 38,000B 预算仅剩 61B**：`SKILL.md` 当前 `4,606 B`，但 `text.sh`/`gates_hard.sh` 统计的主桶（`SKILL.md + references/** + assets/templates/**`）实测 `37,939 / 38,000 B`。严禁在 `references/` 或 `assets/templates/` 新增文档；参考客户端放 `assets/examples/proto_client.py`；凡改 `SKILL.md` 的任务书判据必须带 `./fac selfcheck --only gates_hard`。
2. **`scripts/fac` 顶层分发位置**：`proto) exec python3 "$HERE/proto.py" "${@:2}";;` 必须挂在顶层 `case`（L31–47，与 `board)`/`dispatch)` 同级），位于 Git 仓库根拦截（L71）与静态 `config` 导出（L90）之前，确保远端 `ssh -T` 在 `$HOME` 非 Git 目录正常启动且配置热更新生效。
3. **`FAC_ENGINES=none` 全仓 7 处统一**：`scripts/fac:L106`、`board.py:L598`、`quota.py:L497`、`report.py:L956`、`patrol.py:L450`、`start.py:L225`，以及 `dispatch.py:L1246`/`placing.py:L1453` 同步排除 `"none"` 哨兵，全关不回退、不误报假引擎 `none`。
4. **`engine-lib.sh` 键白名单与跨引擎模型桥接**：`scripts/engines/engine-lib.sh:L138` 白名单补 `ENGINE_DISPLAY_NAME`；`worker.add` 生成的包装脚本把 `ENGINE_MODEL` 桥接导出为 `FAC_<HARNESS>_MODEL`，覆盖不走 `faceng_init` 的 `opencode`/`codex`/`claude`/`agy`。
5. **`portability.py` & `boundary.py`**：新 `.py` 文件禁止在列表/元组中裸写独立 `"timeout"` 字符串；禁用 `shutil.rmtree` / 裸 `int(open)` / 裸 `\x1b`，一律走 `placing.guard_remove` / `read_uint` / `safe_text`。

## 二、核心技术契约
1. **OS 级 `fd 1` 物理隔离**：入口先 `proto_fd = os.dup(1)` → `os.set_inheritable(proto_fd, False)` → `os.dup2(2, 1)` → `sys.stdout = sys.stderr`，`ProtoWriter` 独立叶子锁循环写全帧；`8 MiB` 入站单行上限（超限排空并返 `-32600 FRAME_TOO_LARGE`）；`BrokenPipeError`/EOF 静默退 `0` 且绝不杀后台任务；启动先自举 PATH 并输出 `ycp/ready`。
2. **统一锁 `StateHub` 无损切流**：`_state_lock` 保护 `(bootId, seq, prev_norm, last_sig, ring[2048])`。`1s` 轮询与 `factory.snapshot` 共用 `_sync_locked()`（仅读本地文件 `(st_ino, st_mtime_ns, st_size)`，零 SSH/网络调用）；`snapshot.seq = S` 严格对应已结算变更，保证客户端按 `event.seq > snapshot.seq` 零漏不乱序。有界发送队列（512）支持同 `placeId` 高频 `factory.place.telemetry` 合并（去旧追尾保序）与溢出发 `ycp.stream.resync_required`。
3. **单连接并发与取消**：主线程快路径处理未握手 `-32007`、`initialize`（`"1.x"` 向下兼容，非 `"1"` 返 `-32001`）、`ycp/ping`、`$/cancelRequest`、`ycp/shutdown`/`ycp/exit`；`ThreadPoolExecutor(max_workers=8)` 处理并发 `factory.*` 请求；`resources.scan` 后台单飞线程异步探测并即刻返回 `{scanId, startedAt}`；严格单向锁序 `L1(_cfg_lock) -> L2(_state_lock) -> L3(_q_lock) -> L4(ProtoWriter._lock)` 根绝死锁。
4. **工人三元组与两处底层开关**：
   - 工人三元组：`id`（不可变文件名 `^[a-z0-9][a-z0-9_-]{0,47}$`，禁 `none`/`engine`）、`harness`（`# 用的命令：`）、`model`（`engines.d/<id>.env` 的 `ENGINE_MODEL`）、`displayName`（`ENGINE_DISPLAY_NAME`，`worker.rename` 仅改此项不动文件名）；
   - 家族头规则：显式 `family` → `# 同一家：<family>`；未传 `family` 但有 `model` → `# 同一家：<id>`；均未传 → `# 同一家：<harness>`；
   - 密钥隔离：`envKeys` 拦截危险系统变量，写入 `~/.config/factory/keys/<id>/<KEY>.key`（目录 `0700`、文件 `0600` 原子替换），响应与 `.env` 永不回显密钥；
   - 场所停用：`FAC_DISABLED_PLACES` 入 `MACHINE_KEYS`，`read_places()` 标 `enabled`，`eval_place()` 对停用场所（含合成 `local`/`本机`）硬淘汰 `"已停用"` 并入 `NEVER_WAITS`。
5. **本机 CLI 策略护栏（`YCP_BLOCKED_HARNESSES` / `FAC_BLOCKED_CLIS`）**：
   - `places.resolve_blocked_local_harness()` 结合 `shlex` + `shutil.which` + `os.path.realpath` 堵死软链与 `env` 包装绕过；
   - 在 `local_facts`/`box_result`、`quota._query_engine_result`/`start.engine_probe`、`placing.eval_place(typ=="local")`、`scripts/fac` 本机分支、`proto_factory` (`worker.add`/`task.dispatch`) 全路径前置短路，强行调用返 `-32004` + `{code:"POLICY_BLOCKED", policy:"blocked_harness", exitCode:126}`；远端 SSH 场所完全放行。
6. **幂等键（`clientRequestId`）**：全写操作支持，参数剔除 `clientRequestId` 后规范化 JSON 取 `sha256`（不落明文密钥），内存 + `0600` `~/.config/factory/proto/idempotency.json`（保留 24h / 2048 条）；同键同参重放首次成功结果，同键异参返 `-32003 CONFLICT`。
7. **`Worker.stats7d.byKind` & `report.query.deliveries[]`**：`pump.write_rework` 补 `类型：返工`；`report.normalize_cost` 保留 `type` 并同源产出 5 维 `by_kind`；`report.snapshot()` 支持 `from_ts`/`to_ts` 并按同分支跨代窗口关联 `landed.tsv` × `metrics-size.jsonl` × `cost.jsonl` × `accepts.tsv` 输出逐笔 `deliveries[]`。
8. **`task.dispatch` / `task.action` / `dispatch.toggle`**：`task.dispatch` 走真实 `fac add` 并在 `.factory/queue/<job>/meta.json` + `_tmp/factory/<job>/meta.json` 双写 `externalRef`；`task.action` 复用 `stop_job.py` / 返工解挂 / `fac land`；`dispatch.set_paused` 写持久 `manual <ts> <reason>` 哨兵（保护活跃 `fac update --drain` 数字 pid 锁，冲突返 `-32003`）。

## 三、模块拆分（单文件均 <= 400 行，远低于 600 行红线）与最大并行 DAG

| 波次 | 切片名 | 地盘（严格不相交） | 预估行数 | 前置依赖 |
|---|---|---|---:|---|
| Wave 1 | `W1-A` `proto-switches-places` | `scripts/places.py` `scripts/placing.py` `scripts/selfcheck/places.sh` | ~180 | 无 |
| Wave 1 | `W1-B` `proto-switches-engines` | `scripts/quota.py` `scripts/board.py` `scripts/start.py` `scripts/patrol.py` `scripts/dispatch.py` `scripts/engines/engine-lib.sh` `scripts/selfcheck/pick.sh` | ~160 | 无 |
| Wave 1 | `W1-C` `proto-report-deliveries` | `scripts/report.py` `scripts/pump.py` `scripts/selfcheck/metrics.sh` | ~220 | 无 |
| Wave 1 | `W1-D` `proto-transport-core` | `scripts/fac` `scripts/proto.py` | ~380 | 无 |
| Wave 1 | `W1-E` `proto-worker-store` | `scripts/proto_store.py` `scripts/engines/README.md` | ~320 | 无 |
| Wave 2 | `W2-A` `proto-factory-domain` | `scripts/proto_factory.py` | ~385 | Wave 1 全部 |
| Wave 2 | `W2-B` `proto-docs` | `SKILL.md` `README.md` `README.zh-CN.md` `AGENTS.md` | ~90 | `W1-D` |
| Wave 3 | `W3-A` `proto-client-selfcheck` | `assets/examples/proto_client.py`、`proto.sh`（待建于 `scripts/selfcheck/`）、`scripts/selfcheck/common.sh` | ~385 | `W2-A`, `W2-B` |
