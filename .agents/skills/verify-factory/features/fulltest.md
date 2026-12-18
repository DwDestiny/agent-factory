# fac fulltest：完整测试四维核验与正式大版本硬闸

## 子功能

| 形态 × 入口 | 状态 |
|---|---|
| 本机命令行 × `fac fulltest [--ver] [--account] [--engine] [--dry-run]` 生成任务书并走 `fac add` | 本文件覆盖 |
| 本机命令行 × `fac fulltest check <证据目录> --round <令牌> [--sha] [--ver] [--account] [--engine] [--record]` 核四维并记 `fulltest.tsv` | 本文件覆盖 |
| 本机命令行 × `fac fulltest status [--sha/--ver] [--json]`、`fac fulltest gate --sha <提交>` | 本文件覆盖 |
| 本机命令行 × `fac ready` 正式大版本硬闸（`--beta` 只提醒，`FAC_NO_FULLTEST` 记 `bypass.tsv`） | 本文件覆盖 |
| 真项目的测试 skill、独立测试账户与真工人全流程 | 替身盖不住；要到项目真环境复验 |

## 怎么到这里

`scripts/fac` 的 `fulltest)` 调 `scripts/fulltest.py`，任务书模板在 `assets/examples/brief-fulltest.md`。`fac fulltest` 先找项目 `.agents/skills/verify-*/SKILL.md` 及 `features/` 地图；缺 skill 或地图退 2 并提示先 `fac verifier`。项目配置读 `.factory/config` 的 `FAC_UI`、`FAC_TEST_ACCOUNT`：`FAC_UI=no` 是纯命令行项目，缺账户按“本地临时夹具”记；有界面项目必须给专用测试账户（`--account`、`FAC_TEST_ACCOUNT` 或 verdict 的 `测试账户：`），空值或 `<...>` 占位一律拦下。生成的 `_tmp/factory/fulltest/brief.md` 默认调 `fac add fulltest` 入队，`--dry-run` 只落盘不入队。

`check` 核 verdict 第一行、这一轮令牌、体检 `0`、至少一份非空证据（`verdict`/`load.txt`/`must-real.txt` 不算证据）、四维（能通/能用/好用/好看）全为“过”和有效账户；缺一维或“过/不过”占位写法降 `INCONCLUSIVE`，任一维“不过”降 `NOT_VERIFIED`。`--record` 追加 8 列 `_tmp/factory/fulltest.tsv`（ts、ver、sha、engine、verdict、dims、account、evidence_dir）。`fac ready` 正式大版本时用 `fulltest.py gate --sha <HEAD>` 硬拦；`--beta` 只提醒；`FAC_NO_FULLTEST=理由` 记 `bypass.tsv`。linked worktree 与主检出共用同一份 `_tmp/factory/fulltest/` 和 `fulltest.tsv`。

## 怎么操作

照 `../SKILL.md` 的“启动”建好夹具后，在夹具项目里补一个最小验收 skill 并手工造证据：

```bash
[ -n "${FACTORY_ROOT:-}" ] && [ -n "${VF_HOME:-}" ] && [ -n "${VF_PROJECT:-}" ] && [ -n "${VF_EV:-}" ] || { echo '先 source <夹具>/env'; exit 1; }
cd "$VF_PROJECT"
fenv() { env HOME="$VF_HOME" FAC_HOME="$VF_HOME/.config/factory" XDG_CONFIG_HOME="$VF_HOME/.config" XDG_RUNTIME_DIR="$VF/work/run" FAC_COMMANDS=off FAC_ENGINES='fakealpha fakebeta' bash "$FACTORY_ROOT/scripts/fac" "$@"; }
mkdir -p .agents/skills/verify-ft/features .factory
printf 'FAC_UI=yes\nFAC_TEST_ACCOUNT=tester@example.invalid\n' > .factory/config
printf -- '---\nname: verify-ft\ndescription: d\n---\n' > .agents/skills/verify-ft/SKILL.md
printf '# 地图\n- [主流程](flow.md)\n' > .agents/skills/verify-ft/features/README.md
printf '## 子功能\nx\n## 怎么到这里\nx\n## 怎么操作\nx\n## 容易看错的地方\nx\n' > .agents/skills/verify-ft/features/flow.md
fenv fulltest --ver 1.0.0 --account tester@example.invalid --dry-run > "$VF_EV/fulltest-dry.txt" 2>&1
test -s _tmp/factory/fulltest/brief.md
grep -q 'tester@example.invalid' _tmp/factory/fulltest/brief.md
grep -q '能通：' _tmp/factory/fulltest/brief.md && grep -q '好看：' _tmp/factory/fulltest/brief.md
# 占位账户拦下，退非 0
fenv fulltest --dry-run --account '<测试账户>' >/dev/null 2>&1; [ $? -ne 0 ]
# 四维全过、轮次对、体检 0、证据非空，check --record 才记 VERIFIED
mkdir -p "$VF_EV/ft-evidence"; echo 截图 > "$VF_EV/ft-evidence/1.txt"
printf 'VERIFIED\n轮次：tok-ft\n体检：0\n能通：过\n能用：过\n好用：过\n好看：过\n' > "$VF_EV/ft-evidence/verdict"
fenv fulltest check "$VF_EV/ft-evidence" --round tok-ft --ver 1.0.0 --account tester@example.invalid --engine fakealpha --record > "$VF_EV/fulltest-check.txt" 2>&1
grep -q '完整测试核验：VERIFIED' "$VF_EV/fulltest-check.txt"
grep -qE $'\tVERIFIED\t能通=过;能用=过;好用=过;好看=过\ttester@example.invalid' _tmp/factory/fulltest.tsv
fenv fulltest status --sha "$(git rev-parse HEAD)" --json > "$VF_EV/fulltest-status.json" 2>&1
python3 -m json.tool "$VF_EV/fulltest-status.json" >/dev/null
grep -q '"passed": true' "$VF_EV/fulltest-status.json"
fenv fulltest gate --sha "$(git rev-parse HEAD)"
```

## 容易看错的地方

- 占位账户 `<...>`、空值不算账户；只有 `FAC_UI=no`（纯命令行项目）才允许空账户记“本地临时夹具”。有界面项目必须显式给专用测试账户，不得使用生产/真实客户账号。
- 四维必须每维明确写“过”；模板原句“过/不过 + 证据”不会被当成过，会判“无效/缺”，不能记 VERIFIED。
- `check` 缺一维降 `INCONCLUSIVE`，任一维“不过”降 `NOT_VERIFIED`；同一提交最新一条记录说了算（先 VERIFIED 后 NOT_VERIFIED 会被 status 和 `fac ready` 一致拦下）。
- `verdict`、`load.txt`、`must-real.txt` 不算证据份数，至少还要一份非空证据；这一轮令牌和体检 `0` 缺一不可。
- `fac ready` 的硬闸只对正式大版本（不带 `--beta`）；`--beta` 只提醒“转正式版前要补完整测试”，`FAC_NO_FULLTEST=理由` 记进 `bypass.tsv`。
- linked worktree 与主检出共用同一份任务书目录和 `fulltest.tsv`，别在新 worktree 的 `_tmp` 里找；`fac fulltest` 只生成任务书，不替你写 verdict。
