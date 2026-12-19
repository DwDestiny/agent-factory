# patrol：全机单实例跨项目自动巡检与安全自愈

## 子功能

| 形态 × 入口 | 状态 |
|---|---|
| `fac patrol [--once|--fix|--json]` × 全机唯一 `<FAC_HOME>/patrol/lock` 同进程挂载进唯一调度室 | 本文件覆盖 |
| 全局共享层每轮只扫 1 次 × 调度室活性、磁盘/inode、home ∪ 仓库全引擎冷却、跨项目倾斜与死租约清理 | 本文件覆盖 |
| 项目隔离层与防自激去重 × 过滤 `巡检阻塞`/`队列空了`/`merged`，不雪球增生假 `event-<id>` | 本文件覆盖 |
| 多项目主人合并通知 × `FAC_NOTIFY_CMD` → `FAC_NOTIFY_WEBHOOK` → Linux `notify-send` / macOS `osascript` 回退，仅投递成功记冷却 | 本文件覆盖 |
| `fac dispatch status` / `fac health` / `fac board` × 顶部中文摘要、高优告警计数与告警栏展示 | 本文件覆盖 |
| 真机 systemd 用户会话拉起与真图形桌面弹窗 | 替身盖不住；发版前真机补验 |

## 怎么到这里

`scripts/patrol.py` 严格遵守「全机只跑 1 个调度室 + 同进程定时巡检」红线，不按项目派生子进程或定时器。`scripts/dispatch.py` 主循环按 `FAC_PATROL_INTERVAL_S`（缺省 300 秒）调用 `patrol.run_cycle()`；手动通过 `fac patrol --once --json` 或 `--fix` 触发。告警统一含 `id`/`level`/`kind`/`scope`/`project`/`title`/`detail`/`action`/`ts`/`message`，落盘 `<FAC_HOME>/patrol/alerts.json`。L1 自愈持项目泵锁重读最新文件后原子写回，避免覆盖并发 `inflight`/`verdicts`。

## 怎么操作

```bash
[ -n "${FACTORY_ROOT:-}" ] && [ -n "${VF_PROJECT:-}" ] && [ -n "${VF_EV:-}" ] || { echo '先 source <夹具>/env'; exit 1; }
FAC_HOME="$VF_PROJECT/_tmp/patrol-home" bash "$FACTORY_ROOT/fac" patrol --once --no-fix --json > "$VF_EV/patrol.json"
bash "$FACTORY_ROOT/scripts/selfcheck.sh" --only dloop > "$VF_EV/dloop.log" 2>&1
```

## 看到什么算过

- `patrol.json` 含 `schema == 1`、`global`、`projects`、`alerts`、`healed`、`pending_issues`；
- `dloop.log` 全部通过（含单实例锁、引擎并集、持锁重读合并、告警契约字段、通知失败不记冷却、双平台桌面通知回退、`--fix` 单实例拉起、防自激三轮不增长、`dispatch status` 中文标题）。

## 容易看错

- 不要在真实 `~/.config/factory/` 跑 `--fix` 自检，否则可能触碰宿主机调度室或写入真实告警；自检一律传临时 `FAC_HOME` 与 `FAC_PATROL_DESKTOP_NOTIFY=off`。
- `patrol.py` 必须与 `dispatch.py` 同进程共享全机单实例锁，绝不能为每个项目另起定时子进程；空闲项目只含 `队列空了` 或巡检自产 `巡检阻塞` 时不得报 `stuck`/`unattended`。
