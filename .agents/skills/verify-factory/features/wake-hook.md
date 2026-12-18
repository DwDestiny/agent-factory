# wake-hook：Stop 叫醒守卫钩子

## 子功能

| 形态 × 入口 | 状态 |
|---|---|
| 本机命令行 × `fac hook stop --format agy\|claude\|plain`（panicking/防死循环/排队未读拦截） | 本文件覆盖 |
| 本机命令行 × `FAC_NO_WAKE_HOOK=1\|on\|true` 免检直接放行 | 本文件覆盖 |
| 本机命令行 × `FAC_WAKE_GRACE_S` 换棒宽限（默认 60 秒，0 关闭） | 本文件覆盖 |
| 本机命令行 × `fac hook status`、`fac hook install` / `--uninstall` 幂等安装 | 本文件覆盖 |
| 真 Antigravity / Claude Code 运行时 × Stop 钩子回调 | 替身盖不住，要真机复验 |

## 怎么到这里

工厂项目（有 `.factory/queue` 或 `.factory/pump`）的主管会话结束时，Antigravity 的 `hooks.json`（顶层键 `fac-wake-guard`）或 Claude Code 的 `settings.json`（`hooks.Stop`）会调用 `fac hook stop`。判断只读：监听是否活着看 `pump.listener_alive`（`.factory/pump/listener.json` 的 PID 必须是活着的 pump.py），在跑件数、排队件数、未读叫醒条数读项目现状，不改 `state.json` / `events.read`。

## 怎么操作

照 `../SKILL.md` 的“启动”搭好夹具后，判定的行为在 `scripts/selfcheck/wakehook.sh` 里有完整正反样本；`./fac selfcheck --only wakehook` 会真起停 pump、伪造死 PID、双格式断言。手工核对最常用的几条：

```bash
[ -n "${FACTORY_ROOT:-}" ] && [ -n "${VF:-}" ] || { echo '先 source <夹具>/env'; exit 1; }
cd "$VF_PROJECT"
# 有排队、无监听：agy -> {"decision":"continue",...}，claude -> {"decision":"block",...}，plain 退 2
printf '{"cwd":"%s"}' "$PWD" | bash "$FACTORY_ROOT/scripts/fac" hook stop --format plain
# 无头脚本不想被拦：
printf '{}' | FAC_NO_WAKE_HOOK=1 bash "$FACTORY_ROOT/scripts/fac" hook stop --format agy   # 输出 {} 退 0
# 换棒宽限：listener.json 是非活跃 PID 但刚退出（updated_at/exited_at 或文件 mtime 在 60 秒内），或正常退出留下的 listener.last.json 的 exited_at 在 60 秒内，且无未读叫醒时放行
FAC_WAKE_GRACE_S=0 bash "$FACTORY_ROOT/scripts/fac" hook stop --format plain            # 关掉宽限，照旧拦
```

- `FAC_NO_WAKE_HOOK` 认 `1`、`on`、`true`（大小写不敏感）：`agy` / `claude` 输出 `{}`，`plain` 打印“已跳过”，退出 0；别的值照常检查。
- 换棒宽限看两处：`.factory/pump/listener.json` 在、PID 已不活跃、`updated_at`/`exited_at`/文件 mtime 在宽限内；或正常退出删除 `listener.json` 后留下的 `.factory/pump/listener.last.json` 的 `exited_at` 在宽限内；两种情况都要求没有未读叫醒。超过宽限（默认 60 秒）、`FAC_WAKE_GRACE_S=0`、或有未读叫醒时立即按原规则拦截。
- 防死循环：agy 的 `continuationActive: true`、非 `NO_TOOL_CALL` 的终止原因，claude 的 `stop_hook_active: true` 一律放行；`terminationReason` 为 null/空串照常检查。

## 容易看错的地方

- 钩子只读：跑完不能多出 `state.json`、`events.read` 或 `.factory/pump/` 目录（只有 `.factory/queue` 的目录也判托管但只读）。
- `listener.json` 里的 PID 死了、或正常到点退出后 `listener.json` 被删只留 `listener.last.json`，都不等于立刻拦：宽限期内（默认 60 秒）且无未读叫醒时先放行；这正是旧 `fac pump 55` 到点退出、主控切新监听的窗口。超过宽限或出现未读事件马上拦。
- `plain` 触发退 2、正常/宽限放行退 0；`agy` / `claude` 的触发输出严格只有 `decision` 和 `reason` 两个字段。
- 安装/卸载保留文件里别的钩子和全部字段，不打印敏感内容；`fac hook status` 发现入口路径不存在会提示重新 `fac hook install`。
