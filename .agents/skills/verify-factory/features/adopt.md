# adopt：升级自动增量唤醒、拆活硬闸、体量记账与合批防抖重跑

## 子功能

| 形态 × 入口 | 状态 |
|---|---|
| `fac adopt [--done|--json]` × 截取 `旧版 → 新版` `CHANGELOG` 增量、机查项目标准化缺口、落盘 `.factory/pump/synced-version` 并令升级叫醒过期 | 本文件覆盖 |
| `scripts/dispatch.py` 升级启动唤醒 × 仅版本号真正升高时唤醒活跃项目（复用 `pump.listener_alive` 防 PID 复用），空闲项目免打扰并在 `fac health` 给单行提示，`FAC_UPGRADE_WAKE=off` 可关 | 本文件覆盖 |
| `fac add` 默认拆活硬闸与并行冲突预警 × `FAC_SPLIT_GATE=on`（`600` 行 / `10` 项上限）、`绕过：任务过大` 记账、未写依赖重叠打 `【并行冲突预警】` | 本文件覆盖 |
| 交活实改体量记账与合批 CI 智能重跑 × `plan_checks` 自动落 `metrics-size.jsonl`（非 git 失败关闭）、`fac land --batch` 1～2 分片失败先重跑 1 次再二分 | 本文件覆盖 |
| 真机 `fac update` 重启常驻调度室全链路、真 GitHub `gh run rerun --failed` 与远程 `.factory/config` 覆盖 | 替身盖不住；发版前真机补验 |

## 怎么到这里

`scripts/adopt.py` 承接 `fac adopt [--done|--json]` 与升级唤醒逻辑；`scripts/dispatch.py` 启动检测 `SKILL.md` 版本超过 `<FAC_HOME>/dispatch/last-version` 时保存 `prev-version` 并仅唤醒活跃项目（`scripts/patrol.py` 排除 `工厂已升级` 防雪球，`scripts/wakes.py` 在 `--done` 后自动判定过期）。`scripts/flow.py` 与 `scripts/pump.py` 落地默认拆活硬闸、`finalize_finished` 防 `KeyError` 护栏与交活体量落盘；`scripts/fac` `land --batch` 在矩阵 CI 少量分片失败时先调 `gh run rerun --failed` 一次。

## 怎么操作

```bash
[ -n "${FACTORY_ROOT:-}" ] && [ -n "${VF_PROJECT:-}" ] && [ -n "${VF_EV:-}" ] || { echo '先 source <夹具>/env'; exit 1; }
bash "$FACTORY_ROOT/fac" adopt --json > "$VF_EV/adopt.json"
bash "$FACTORY_ROOT/scripts/selfcheck.sh" --only flow > "$VF_EV/flow.log" 2>&1
bash "$FACTORY_ROOT/scripts/selfcheck.sh" --only eff_cache > "$VF_EV/eff.log" 2>&1
bash "$FACTORY_ROOT/scripts/selfcheck.sh" --only ci > "$VF_EV/ci.log" 2>&1
bash "$FACTORY_ROOT/scripts/selfcheck.sh" --only dloop > "$VF_EV/dloop.log" 2>&1
```

## 看到什么算过

- `adopt.json` 含 `cur_version`、`audit`、`missing`、`prev_version`、`synced_version`、`changelog`、`reread`、`root` 字段且 JSON 合法；
- `flow.log`、`eff.log`、`dloop.log` 全部通过（含 `E1` 拆活硬闸与冲突预警、`E2/E4` 实改体量失败关闭与交活落盘、`E5` 升级唤醒/`fac adopt --done` 过期/`patrol` 非阻塞/`check_lines` 历史项过滤）；
- `ci.log` 覆盖 `E3` 合批防抖重跑与 `FAC_BATCH_FLAKE_*`（`FAC_BATCH_FLAKE_RERUN`/`FAC_BATCH_FLAKE_MAX` 边界）并全部通过。

## 容易看错

- 调度室升级唤醒会先推进 `<FAC_HOME>/dispatch/last-version`，必须同步记录 `prev-version`，否则被唤醒项目首次跑 `fac adopt` 会因 `prev == cur` 读不到增量日志。
- `.factory/design/<模块>/tokens.json|tokens.css` 是设计冻结的真实目录契约（`FAC_UI=no` 记 `skip`），不可误查根 `.factory/design/tokens.json` 或误导 `fac ui gate freeze` 会生成冻结包。
- `fac adopt --done` 只写运行态 `.factory/pump/synced-version`，绝不修改 Git 跟踪文件、不触发 `factory_sync` 告警。
- `measure_wt_diff("")` 空串路径必须失败关闭返回 `None`（`git -C ""` 会回落当前进程目录，不能把仓根目录当工作树记假样本）；自动巡园 `prod-evidence.txt` 须按项目下是否存在 `.factory/evidence.sh` 区分文案（存在写「本次自动巡园未执行 .factory/evidence.sh，无自动线上证据」/ 不存在写「该项目未配置 .factory/evidence.sh，无自动线上证据」）。
