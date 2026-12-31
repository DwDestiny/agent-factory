# patrol：全机单实例跨项目自动巡检与安全自愈

## 子功能

| 形态 × 入口 | 状态 |
|---|---|
| `fac patrol [--once|--fix|--json]` × 全机唯一 `<FAC_HOME>/patrol/lock` 同进程挂载进唯一调度室 | 本文件覆盖 |
| 全局共享层每轮只扫 1 次 × 调度室活性、磁盘/inode、home ∪ 仓库全引擎冷却、跨项目倾斜与死租约清理 | 本文件覆盖 |
| 全机冷却归属 × 复用 `quota.engine_block_line(..., priority=True)` 与 `enginefault.active_fault_cooling` 唯一真源（额度冷却只认具体引擎名、工人故障按家族，消除跨账号连坐误报） | 本文件覆盖 |
| 上游故障认账的边界 × `scripts/enginefault.py` 逐行/逐块语义判定（`#250`）：代码、diff、Nginx `try_files /$1 =404;`、单测输出里的 404/401/403/5xx 不记 `engine-faults/`，真实响应头、多行 `not_found_error` 与带前缀的真实报错才记，所以巡检按家族读到的冷却都是真故障；细则与回归见 [health-score.md](health-score.md) | 本文件覆盖 |
| 项目隔离层与防自激去重 × 过滤 `巡检阻塞`/`队列空了`/`merged`，不雪球增生假 `event-<id>` | 本文件覆盖 |
| 多项目主人合并通知 × `FAC_NOTIFY_CMD` → `FAC_NOTIFY_WEBHOOK` → Linux `notify-send` / macOS `osascript` 回退，仅投递成功记冷却 | 本文件覆盖 |
| `fac dispatch status` / `fac health` / `fac board` × 顶部中文摘要、高优告警计数与告警栏展示 | 本文件覆盖 |
| 真机 systemd 用户会话拉起与真图形桌面弹窗 | 替身盖不住；发版前真机补验 |

## 怎么到这里

`scripts/patrol.py` 严格遵守「全机只跑 1 个调度室 + 同进程定时巡检」红线，不按项目派生子进程或定时器。全局冷却归属不再自写文件解析：`_cooling_until` 临时绑定传入的 `home`（`FAC_HOME`/`places.CFG`，`finally` 还原）调用派工唯一真源 `quota.engine_block_line("", engine, priority=True, now=now)`，再补查 `enginefault.active_fault_cooling(engine, now)` 认本家自身故障账本；这本账由 `scripts/enginefault.py` 逐行/逐块判定后写入（`#250`：代码、diff、Nginx 配置与单测输出里的 404/401/403/5xx 不记，真实响应头与多行 `not_found_error` 才记），边界细则与 `--only pstep` 回归见 [health-score.md](health-score.md)；额度冷却 `cooldown/`、`quota/` 只认具体引擎名（同家族兄弟账号、`-fast`/`-cloud` 等独立引擎不连坐），订阅同家族额度回退、免费不串读与 30 分钟快照新鲜度与派工同口径，工人故障 `engine-faults/` 则按 `places.family` 家族生效，避免跨账号误报 `all_workers_cooling`。`scripts/dispatch.py` 主循环按 `FAC_PATROL_INTERVAL_S`（缺省 300 秒）调用 `patrol.run_cycle()`；手动通过 `fac patrol --once --json` 或 `--fix` 触发。告警统一含 `id`/`level`/`kind`/`scope`/`project`/`title`/`detail`/`action`/`ts`/`message`，落盘 `<FAC_HOME>/patrol/alerts.json`。L1 自愈持项目泵锁重读最新文件后原子写回，避免覆盖并发 `inflight`/`verdicts`。安全拦截突发统计 `_security_burst_count` 只按文件名词表 `block`/`sanitize`/`security`/`leak`/`deny`/`denied` 收候选（不含 `gate`，`scripts/fac` 生成的 `gate-<key>.log`、`ui-gate*.log` 不扫）；`.tsv` 行按 `<ts>\t<gate>\t<job>[\t<extra>...]` 拆列，只核闸门列 `parts[1]` 与附加说明 `parts[3:]`，不核第 3 列作业/分支名 `parts[2]`（少于 2 列时按整行兜底）。

## 怎么操作

```bash
[ -n "${FACTORY_ROOT:-}" ] && [ -n "${VF_PROJECT:-}" ] && [ -n "${VF_EV:-}" ] || { echo '先 source <夹具>/env'; exit 1; }
FAC_HOME="$VF_PROJECT/_tmp/patrol-home" bash "$FACTORY_ROOT/fac" patrol --once --no-fix --json > "$VF_EV/patrol.json"
bash "$FACTORY_ROOT/scripts/selfcheck.sh" --only dloop > "$VF_EV/dloop.log" 2>&1
```

## 看到什么算过

- `patrol.json` 含 `schema == 1`、`global`、`projects`、`alerts`、`healed`、`pending_issues`；
- `dloop.log` 全部通过（含单实例锁、引擎并集、持锁重读合并、告警契约字段、通知失败不记冷却、双平台桌面通知回退、`--fix` 单实例拉起、防自激三轮不增长、`dispatch status` 中文标题，以及冷却归属复用 `quota.engine_block_line`/`enginefault.active_fault_cooling` 单一真源的跨账号不连坐回归，以及安全拦截突发边界：`gate-*.log`/`ui-gate*.log` 与 `blocked.tsv` 第 3 列作业名不误计，真实 `脱敏` 闸门行与 `security-gate.log` 照常计数并报 `security_burst`）。

## 容易看错

- 不要在真实 `~/.config/factory/` 跑 `--fix` 自检，否则可能触碰宿主机调度室或写入真实告警；自检一律传临时 `FAC_HOME` 与 `FAC_PATROL_DESKTOP_NOTIFY=off`。
- `patrol.py` 必须与 `dispatch.py` 同进程共享全机单实例锁，绝不能为每个项目另起定时子进程；空闲项目只含 `队列空了` 或巡检自产 `巡检阻塞` 时不得报 `stuck`/`unattended`。冷却归属只能走 `quota.engine_block_line(..., priority=True)` 与 `enginefault.active_fault_cooling` 单一真源，不要按引擎名连字符硬切（`devin-fast` 会被误连坐、`# 同一家` 家族故障会漏报）。巡检只读 `engine-faults/`，不改判：工人输出里引用一段代码或 Nginx 配置不该让这家的冷却被点亮，真上游故障不该漏——两种误判都在 `scripts/enginefault.py` 的 `#250` 逐行判定里拦，改判定去那里改并补 `--only pstep`，不要在 `patrol.py` 另写一套。
- `_security_burst_count` 不把正常全新检出日志 `_tmp/factory/gate-<key>.log`/`ui-gate*.log` 或 `blocked.tsv` 第 3 列作业/分支名里的 `security`/`denied`/`secret` 当安全拦截；真实闸门列（`脱敏`/`越界`/`安全`）与 `security.log`/`sanitize.log`/`leaks.log`/`denied.log`/`.factory/pump/security.log`/`security-gate.log` 仍照常计数。
