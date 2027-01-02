# adopt：升级自动增量唤醒、拆活硬闸、体量记账与合批防抖重跑

## 子功能

| 形态 × 入口 | 状态 |
|---|---|
| `fac adopt [--done|--json]` × 截取 `旧版 → 新版` `CHANGELOG` 增量、机查项目标准化缺口、落盘 `.factory/pump/synced-version` 并令升级叫醒过期 | 本文件覆盖 |
| 升版迁移补丁与深度体检 × `fac adopt --patch [--dry-run]`：`scripts/adopt_migrations.py` 跑版本化幂等的安全迁移补丁（`--dry-run` 只预览不写盘），`scripts/adopt_deep_audit.py` 只读深度体检（空转开关、自定义引擎漂移、远程场所能力对齐）；`scripts/update.sh` 升版收尾在有待对齐项目时提示进项目执行 `fac adopt --patch --dry-run` 预览 | 本文件覆盖 |
| 新用户升版提示 × T05/T06（`7238d6e2`）：`fac adopt --patch` 在仍有基础规范缺口未更新 `synced-version` 时提示先运行 `fac adopt` 看说明、补齐后执行 `fac adopt --done`；`inspect_engine_drift` 对 `override` 引擎漂移的建议带 `scripts/engines/README.md` 入口 | `scripts/selfcheck/adopt_patch.sh` 覆盖 |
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
```

## 看到什么算过

- `adopt.json` 含 `cur_version`、`audit`、`missing`、`prev_version`、`synced_version`、`changelog`、`reread`、`root` 字段且 JSON 合法；
- `fac adopt --patch --dry-run`（只预览不写盘）与正式 `--patch` 的版本化幂等迁移、安全防线（软链写仓外、子目录越界、不可读 exclude）和深度体检走 `./fac selfcheck --only adopt_patch`（`scripts/adopt_migrations.py` 打补丁、`scripts/adopt_deep_audit.py` 体检，含 `scripts/update.sh` 收尾提示的行为回归）；
- `flow`/`eff_cache`/`dloop`/`ci` 节的整节自检回归交 CI 或定向改动时单跑（`./fac selfcheck --only flow|eff_cache|ci|dloop`），覆盖 `E1` 拆活硬闸与冲突预警、`E2/E4` 实改体量失败关闭与交活落盘、`E3` 合批防抖重跑与 `FAC_BATCH_FLAKE_*`（`FAC_BATCH_FLAKE_RERUN`/`FAC_BATCH_FLAKE_MAX` 边界）、`E5` 升级唤醒/`fac adopt --done` 过期/`patrol` 非阻塞/`check_lines` 历史项过滤。

## 容易看错

- T05/T06（`7238d6e2`）是提示口径收紧：`fac adopt --patch` 仍有基础规范缺口且没更新 `synced-version` 时，不止列缺口 ID，还会输出「运行 fac adopt 查看各项说明与补齐方式，补齐后执行 fac adopt --done 确认对齐」。`scripts/adopt_deep_audit.py` 的 `inspect_engine_drift` 对 `override` 漂移建议「对比 diff、合并新版能力或改软链/6 行 exec 包装」，并补「（见 scripts/engines/README.md）」入口；回归在 `scripts/selfcheck/adopt_patch.sh`。
- 调度室升级唤醒会先推进 `<FAC_HOME>/dispatch/last-version`，必须同步记录 `prev-version`，否则被唤醒项目首次跑 `fac adopt` 会因 `prev == cur` 读不到增量日志。
- `.factory/design/<模块>/tokens.json|tokens.css` 是设计冻结的真实目录契约（`FAC_UI=no` 记 `skip`），不可误查根 `.factory/design/tokens.json` 或误导 `fac ui gate freeze` 会生成冻结包。
- `fac adopt --done` 只写运行态 `.factory/pump/synced-version`，绝不修改 Git 跟踪文件、不触发 `factory_sync` 告警。
- `measure_wt_diff("")` 空串路径必须失败关闭返回 `None`（`git -C ""` 会回落当前进程目录，不能把仓根目录当工作树记假样本）；自动巡园 `prod-evidence.txt` 须按项目下是否存在 `.factory/evidence.sh` 区分文案（存在写「本次自动巡园未执行 .factory/evidence.sh，无自动线上证据」/ 不存在写「该项目未配置 .factory/evidence.sh，无自动线上证据」）。


## v0.18.0 新增（体验标准只读体检）

- `scripts/adopt_deep_audit.py`：`inspect_ux_standard` 只读核查设计包 `goal-trace.json`、`ux-review.json` 覆盖率与过期摘要；对 `.factory/design` 或 `.factory/design/<模块>` 目录本身为软链接的逃逸按 fail-closed 报 `symlink_escape` 只读拦截（T02），全程只读不写盘；占位 `goal-trace.json`（`init-trace` 默认模板）会由 `validate_goal_trace` 标 `has_placeholder` 并由 `fac ui gate freeze` 拒绝冻结（T05），修复建议统一给业务仓可直跑的 `fac ui ux ...`。
- `scripts/adopt.py`：`audit_project` 中的 `ux_standard` 只读体检项（含 `fac adopt --json` 输出）；`FAC_UI=no` 或无 `.factory/design/<模块>` 时记 `skip`。
