# wake-hook：Stop 叫醒守卫钩子

## 子功能

| 形态 × 入口 | 状态 |
|---|---|
| 本机命令行 × `fac hook stop --format agy\|claude\|plain`（panicking/防死循环/排队未读拦截） | 本文件覆盖 |
| 本机命令行 × `FAC_NO_WAKE_HOOK=1\|on\|true` 免检直接放行 | 本文件覆盖 |
| 本机命令行 × `FAC_WAKE_GRACE_S` 换棒宽限（Stop 钩子默认关闭 0 秒，仅显式设正数才开启） | 本文件覆盖 |
| 本机命令行 × `fac hook status`、`fac hook install` / `--uninstall` 幂等安装 | 本文件覆盖 |
| 本机命令行 × `fac hook claim --session-id <id> [--ttl-s <秒>] [--force]`、`fac hook unclaim`（同 `claim --clear`）：主管会话归属 `.factory/pump/lead-session.json` | 本文件覆盖 |
| 本机命令行 × `fac hook heartbeat --state working\|idle [--session-id <id>]`：主幕僚心跳 `.factory/pump/lead-heartbeat.json`，`working` 且带 `--session-id` 才让归属生效 | 本文件覆盖 |
| 本机命令行 × 队空水位线拦截：在跑/排队/未读都是 0、监听没在跑，而主检出 `fulltest.tsv` 的成品水位线落后于非文档直推时，`fac hook stop` 同样拦下要 `fac fulltest --tier auto` | 本文件覆盖 |
| 本机命令行 × 合批持锁窗口豁免：主工作树 `_tmp/factory/land.lock` 正被 `fac land` / `land --batch` 独占持有时，队空的 Stop 钩子不按水位线拦，`fac hook status` 显示“合批中：是”；撤锁后照常拦 | 本文件覆盖（`scripts/selfcheck/wakehook.sh`） |
| 本机命令行 × 工人 linked worktree 豁免：root 只按 `resolve_root(args.root, payload)` 落脚（不再归一到主检出），不含 `.factory/queue`/`.factory/pump` 的工人工作树一律判“不在工厂项目”输出 `{}` 退 0 | 本文件覆盖（`scripts/selfcheck/wakehook.sh`） |
| 根仓活 `events.pending.json` 防死循环 × `7238d6e2`：根仓只读活（登记工作树 `rp == rr`）占仓根时，`path_in_use()` 除 `rr/_tmp` 外同步豁免 `rr/.factory/pump`；`_write_pending(root, [])` 核对 `guard_remove` 返回值，没删成时兜底原子写入 `"[]\n"` | `scripts/selfcheck/wakehook.sh` 第 24 节覆盖 |
| 真 Antigravity / Claude Code 运行时 × Stop 钩子回调 | 替身盖不住，要真机复验 |

## 怎么到这里

工厂项目（有 `.factory/queue` 或 `.factory/pump`）的主管会话结束时，Antigravity 的 `hooks.json`（顶层键 `fac-wake-guard`）或 Claude Code 的 `settings.json`（`hooks.Stop`）会调用 `fac hook stop`。判断只读：监听是否活着看 `pump.listener_alive`（`.factory/pump/listener.json` 的 PID 必须是活着的 pump.py），在跑件数、排队件数、未读叫醒条数读项目现状，不改 `state.json` / `events.read`。主管会话归属（`fac hook claim`）有效、带同会话的新鲜 `working` 心跳、且当前 payload 会话号与归属不同时才放行旁观者（输出 `{}`）；归属或心跳缺失/过期/对不上、payload 无会话号一律照常检查。

队空时的水位线拦截还有一道合批窗口豁免：`fac land` / `land --batch` 等 CI、合并期间队列常是空的，所以主工作树的 `_tmp/factory/land.lock` 正被独占持有时，Stop 钩子先不按水位线拦，`fac hook status` 显示“合批中：是”。判“正被持有”靠对 `land.lock` 做一次 `LOCK_SH | LOCK_NB` 共享非阻塞探锁：只和 `fac land` 的独占锁（`flock -n 9`）冲突，并发的 `hook status` / `hook stop` 只读探针互相不争锁。豁免只放水位线这一支，未读叫醒和 `running/queued` 的失联告警照常拦。

## 怎么操作

照 `../SKILL.md` 的“启动”搭好夹具后，判定的行为在 `scripts/selfcheck/wakehook.sh` 里有完整正反样本；`./fac selfcheck --only wakehook` 会真起停 pump、伪造死 PID、双格式断言。手工核对最常用的几条：

```bash
[ -n "${FACTORY_ROOT:-}" ] && [ -n "${VF:-}" ] || { echo '先 source <夹具>/env'; exit 1; }
cd "$VF_PROJECT"
# 有排队、无监听：agy -> {"decision":"continue",...}，claude -> {"decision":"block",...}，plain 退 2
printf '{"cwd":"%s"}' "$PWD" | bash "$FACTORY_ROOT/scripts/fac" hook stop --format plain
# 无头脚本不想被拦：
printf '{}' | FAC_NO_WAKE_HOOK=1 bash "$FACTORY_ROOT/scripts/fac" hook stop --format agy   # 输出 {} 退 0
# 换棒宽限默认关闭（0 秒）：即使旧泵 10 秒前刚退出、无未读叫醒，漏挂监听也立刻拦
FAC_WAKE_GRACE_S=60 bash "$FACTORY_ROOT/scripts/fac" hook stop --format plain          # 显式设正数才开启宽限
```

- `FAC_NO_WAKE_HOOK` 认 `1`、`on`、`true`（大小写不敏感）：`agy` / `claude` 输出 `{}`，`plain` 打印“已跳过”，退出 0；别的值照常检查。
- 换棒宽限默认关闭（0 秒），只有显式在环境变量或机器 config 设正数 `FAC_WAKE_GRACE_S`（如 `60`）才开启；项目 `.factory/config` 里写不算。开启后看两处：`.factory/pump/listener.json` 在、PID 已不活跃、`updated_at`/`exited_at`/文件 mtime 在宽限内；或正常退出删除 `listener.json` 后留下的 `.factory/pump/listener.last.json` 的 `exited_at` 在宽限内；两种情况都要求没有未读叫醒。默认下即使旧泵 10 秒前刚退出也立刻拦截；超过宽限、写 `0`/负数/非法值、或有未读叫醒时立即按原规则拦截。
- 防死循环：agy 的 `continuationActive: true`、非 `NO_TOOL_CALL` 的终止原因，claude 的 `stop_hook_active: true` 一律放行；`terminationReason` 为 null/空串照常检查。
- 谁在什么时候认领：只有主管会话认领。主管开工挂监听那一步跑 `fac hook claim --session-id <本会话号>`，之后每次 `fac hook heartbeat --state working --session-id <本会话号>` 刷新心跳和归属；归属生效要两者同时成立——`lead-session.json` 未过期，且 `lead-heartbeat.json` 是同会话、未超时（`FAC_LEAD_STALE_S`，缺省 1800 秒）的 `working` 心跳。别的会话不认领、不带 `--session-id` 发心跳。
- 主管换会话：旧归属未过期时新会话的 `claim` 会被拒绝（退 2），要用 `fac hook claim --session-id <新会话号> --force` 接管；`heartbeat --state working --session-id` 遇到别人的未过期归属只记心跳、不改归属。收工用 `fac hook unclaim`（或 `fac hook heartbeat --state idle`）清掉归属。有效期 `--ttl-s` / `FAC_LEAD_SESSION_TTL_S` 只认 1～86400 秒，缺省 14400。

## 容易看错的地方

- 根仓活 `events.pending.json` 防死循环（`7238d6e2`）：`scripts/placing.py` 的 `path_in_use()` 只有在跑登记的工作树就是仓根（`rp == rr`）时，才把仓根下的 `rr/_tmp` 与 `rr/.factory/pump` 当豁免；目标为仓根本身，或目标等于/包含这件活的 `out` 目录，仍算在用并拒绝。`scripts/wakes.py` 的 `_write_pending(root, [])` 先看 `guard_remove` 返回值：没删成且文件还在，就兜底原子写入 `"[]\n"`，避免 `fac pump` 与调度室下一拍重复物化旧待办事件。回归在 `scripts/selfcheck/wakehook.sh` 第 24 节。
- 钩子只读：跑完不能多出 `state.json`、`events.read` 或 `.factory/pump/` 目录（只有 `.factory/queue` 的目录也判托管但只读）；`lead-session.json` 不创建、不改写，`lead-heartbeat.json` 同样只读不碰。
- `listener.json` 里的 PID 死了、或正常到点退出后 `listener.json` 被删只留 `listener.last.json`，默认都不放行：Stop 钩子换棒宽限默认关闭（0 秒），旧泵 10 秒前刚退出也立刻拦。只有显式设正数 `FAC_WAKE_GRACE_S` 才有宽限窗口，超过宽限或出现未读事件马上拦。
- `plain` 触发退 2、正常/宽限放行退 0；`agy` / `claude` 的触发输出严格只有 `decision` 和 `reason` 两个字段。
- 队空水位线拦截只在主管侧成立：`is_factory(root)` 为真（有 `.factory/queue` 或 `.factory/pump`）且没被别的触发条件命中时，才用 `fulltest.project_root(root)` 去查主检出的 `waterline_active` / `waterline_data`；水位线落后的提示带 `需要 L3 成品验 → fac fulltest --tier auto`（`waterline_data` 的 `reason` 里已经写了“需要 <档位> 成品验”就不再补一遍）。工人 linked worktree 里没有这两个目录，永远走“不在工厂项目”放行，绝不被主检出的水位线误拦。
- “合批中”严格 fail-closed：只有探锁明确报“被占”（`EAGAIN` / `EWOULDBLOCK`）才算合批中；`EACCES`、`EPERM` 和别的任何错误，`land.lock` 是软链接、不可读、打不开、没有这个文件，一律算“否”（照常按水位线拦），残留的无主 `land.lock` 也不算。探锁只以只读打开锁文件、探完即放，不写它一个字节。
- `--separate-git-dir` 仓（`.git` 是文件、指向外部 git 目录）下 `fulltest.project_root` 仍解析到真主工作树，而不是 gitdir 上一级，所以 `fac hook stop` 的水位线拦截照常命中主工作树；这条由 `scripts/selfcheck/wakehook.sh` 23b 样本（真仓夹具）覆盖。
- 安装/卸载保留文件里别的钩子和全部字段，不打印敏感内容；`fac hook status` 发现入口路径不存在会提示重新 `fac hook install`。
