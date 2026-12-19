# issue-report：工厂内部故障归因、强制脱敏与自动提 Issue

## 子功能

| 形态 × 入口 | 状态 |
|---|---|
| `fac issue-report list|show|send|dismiss|mode` × 草稿落盘 `<FAC_HOME>/patrol/issue-drafts/<fp12>.{json,md}` 与台账 `ledger.jsonl` | 本文件覆盖 |
| 工厂归因硬边界 × 只认安装目录真实工厂栈帧，排除用户项目同名脚本与业务异常 | 本文件覆盖 |
| 强制脱敏与失败关闭 × 结构化白名单外发 + `sanitize.py` 复扫命中即熔断不发 | 本文件覆盖 |
| 全机去重与防刷 × 12 位稳定指纹去重、24 小时日限 3 条与文件锁并发保护 | 本文件覆盖 |
| `fac start` 首次三选一授权 × `ask`（默认）/ `auto` / `off` 与 `gh`/预填 URL 双通道 | 本文件覆盖 |
| 真 GitHub 仓库 `gh issue create --label bug,auto-report` 与查重实发 | 替身盖不住；发版前真机补验 |

## 怎么到这里

`scripts/issue_report.py` 负责故障归因、脱敏起草与上报，由 `scripts/fac` 的 `issue-report` 薄路由直连；`scripts/start.py` 在首次开工时引导确认 `FAC_AUTO_ISSUE` 档位（默认 `ask` 生成草稿待确认，从不未经同意静默外发）。`fac health` 与 `fac board` 只读取 `issue-drafts/*.json` 中 `status=="draft"` 数量，不暴露草稿正文与路径。

## 怎么操作

```bash
[ -n "${FACTORY_ROOT:-}" ] && [ -n "${VF_PROJECT:-}" ] && [ -n "${VF_EV:-}" ] || { echo '先 source <夹具>/env'; exit 1; }
FAC_HOME="$VF_PROJECT/_tmp/ir-home" bash "$FACTORY_ROOT/fac" issue-report list --json > "$VF_EV/ir-list.json"
bash "$FACTORY_ROOT/scripts/selfcheck.sh" --only start > "$VF_EV/start.log" 2>&1
```

## 看到什么算过

- `ir-list.json` 含 `mode == "ask"`、`daily_cap == 3`、`pending`、`sent_24h`、`drafts`；
- `start.log` 全绿（覆盖工厂归因边界、用户同名脚本排除、脱敏与失败关闭复扫、指纹去重/日限 3 条/并发锁、三档授权与预填 URL 回退）。

## 容易看错

- 不要把用户项目里的同名脚本（如用户仓 `scripts/start.py`）当成工厂 Bug 归因；只有指向工厂安装目录的栈帧才允许进入草稿/自动上报。
- 不要在测试时连真实 GitHub 仓库或跳过 `sanitize.py` 复扫；测试用临时 `FAC_HOME`、`--dry-run` 或假 `gh` 替身验证。
