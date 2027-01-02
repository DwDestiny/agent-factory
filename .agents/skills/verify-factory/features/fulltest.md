# fac fulltest：完整测试四维核验与正式大版本硬闸

## 子功能

| 形态 × 入口 | 状态 |
|---|---|
| 本机命令行 × `fac fulltest [--ver] [--account] [--engine] [--tier auto\|L1\|L2\|L3] [--base <ref>] [--dry-run]` 分级定档、生成任务书和 `must-walk.json` 并走 `fac add` | 本文件覆盖 |
| 本机命令行 × `fac fulltest check <证据目录> --round <令牌> [--must-walk <路径>] [--tier] [--chains] [--peer-shas] [--record] [--require-ux] [--cli-mode]` 核四维、必走清单与环节 3 成品体验硬闸并记 `fulltest.tsv` | 本文件覆盖 |
| 本机命令行 × `fac fulltest status [--sha/--ver] [--json]`、`fac fulltest gate --sha <提交> [--tier auto] [--check-direct-push]`、内部 `waterline` 成品水位线 | 本文件覆盖 |
| 本机命令行 × `fac ready --beta` 分级硬闸与正式大版本 L3 硬闸（`FAC_NO_FULLTEST` 记 `bypass.tsv`） | 本文件覆盖 |
| #238 `scripts/fulltest.py` 的 `line_proves_pass`（verdict 断言行与证据正文共用，第 11 轮两阶段默认拒绝收口）：先剥 ANSI 色码、`#269` 括号/并列正态子句与闭合双否定/零错/技术良性短语（`LINE_BENIGN_SUBS`：`没有出错`/`无异常`/`不会卡住`/`出错率 0`/`死循环检查通过`/`no errors`/`without error`/`0 tests failed, 12 passed`/`0 报错`/`必须改 0 项`/`孤儿 0 个`/`error rate 0.0% passed`/`0 percent`/`0% error rate`/`0.0 errors`/`用时 0 秒`/`elapsed 0.0s`/`non-empty`/`non-blank`/`non-zero`/`non-null`/`--no-open`/`no-cache`/`FAC_UI=(no|off|false|0)`/`NO_COLOR` 等（不区分大小写），中文一律替中性汉字 `"良"` 防粘连、英文/技术标志替单空格），再默认拒绝任意剩余中英文否定词素（`[不没未无非欠缺漏忘丢待否零勿毋甭]` 与独立英文否定词 `not`/`no`/`never`/`none`/`without`/`zero`/`naught`/`zilch` 等）、英文 `un*` 否定前缀（整词默认拒绝，仅闭合白名单放行 `unittest`/`unblocked`/`unchanged`/`unclaim`/`unlock`/`unpack`/`undo` 等非否定英文词，绝不放行 `unrun`/`unexecuted`/`untested`/`unverified`/`uncalled`/`unvalidated`/`unbuilt`/`undone`）、空/假执行状态词（`empty`/`blank`/`void`/`hollow`/`dummy`/`mocked`/`faked`/`bypassed`/`stubbed`/`ignored`/`disabled`/`suppressed`/`skipped`/`omitted`、`to be run/tested/verified`、`awaiting run/execution/test/verification` 及中文 `空跑`/`空测`/`空测试`/`空套件`/`空用例`/`空集`/`空结果`/`空白`/`测试为空`）、显式失败/未完成状态词、非 0 退出码与显式 false 键值及剩余独立数值零与零百分比（`_ZERO_PCT_RE` 拦 `0%`/`0.0%`/`0 percent`/`0 pct`，`_ZERO_FRAC_RE` 拦 `0/5`/`0.0/5`/`0/0`/`0 out of five`/`0 of ten`/`0 out of all`，`_NUM_ZERO` 拦剩余独立 `0`/`0.0`/`0.00`/`.0`，仅豁免紧跟 `rc=`/`exit`/`退出`/`check=`/`体检：` 的整数 `0` 与小数耗时 `0.000s`/`0.5`/版本号 `v0.18.0`/时间戳 `00:00:00`/`0.0.0.0`），最后才认 `核验通过`/`验证通过`/`检查通过`、`EXIT:0`/`exit=0` 与边界清楚的中文状态词；不再维护开放式否定短语黑名单，含剩余否定词素、英文 `un*`/空执行状态或零执行数值的行一律 fail-closed 判 False | `scripts/selfcheck/gates2b.sh`、`scripts/selfcheck/gates2c.sh` 覆盖 |
| Issue #269 括号负例边界：`line_proves_pass` 绝不整行盲剔 `失败提示`/`失败回退`/`失败保草稿`/`失败处理` 等短语；真实失败状态词（`未能`/`没有生效`/`不生效`/`未生效`/`没生效`/`失效`/`缺失`/`缺漏`/`没出来`/`未触发`/`没触发`/`未拦截`/`没拦截`/`未保住`/`丢失`/`无效`/`错误`/`异常`/`崩溃`）入否定检测；换层为严格结构白名单：仅当整行括号前已有明确正向通过结论（`过`/`通过`/`全过`/`PASS`/`OK`/`VERIFIED`），且括号内按 `、`/`，`/`,`/`；`/`;`/`/`/`与`/`和` 拆出的每个子项都严格匹配结构白名单（`失败不兜底`/`失败保草稿`/`失败回退`/`失败回滚`/`失败重试`/`失败兜底`/`失败降级`/`失败恢复`/`失败保护`/`失败提示`/`失败报错`/`失败拦截`/`失败处理`/`失败告警`、`报错提示`/`报错拦截`/`报错兜底`/`报错处理`/`报错校验`、`错误处理`/`错误提示`/`错误恢复`/`错误兜底`/`错误拦截`/`错误校验`）、整段不含任何否定/失败残词（`未能`/`没有`/`没`/`未`/`不生效`/`无效`/`失效`/`缺失`/`缺漏`/`异常`/`崩溃`/`不过`/`不通过`/`fail`/`error`/`rc=`/`exit` 等）时才允许剥离该括号段里的负向能力名词；任何子项多出 1 个白名单外的词（`未能生效`/`没有生效`/`不生效`/`错误`/`异常`/`无效`/`缺失` 等）整段括号一字不剥，交否定检测判 False | `scripts/selfcheck/gates2c.sh` 覆盖 |
| v018 发版前体验 T11–T14/F5：T11 `UI_OFF_VALUES=("no","off","false","0")` 对齐 `resolve_ui`/`cmd_generate` 与良性开关；T12/F5 同名多份证据 `assertion_evidence_file` 全量 fail-closed，`verify_must_walk` 冲突证据（`_evidence_file_has_explicit_fail`）优先判不过且禁被 `verdict` 救回（仅豁免单行「这不是执行记录」）；T13 `_CN_DOUBLE_NEG_PHRASE` 补 `无任何`/`没有任何`、`_UNPAREN_PREFIX_RE` 补全角/半角冒号、新增 `_strip_leading_benign_cap` 严格闭合冒号/已测正态；T14 `check --cli-mode` 传 `cli_mode=bool(cli_mode) or (not ui)`，`fulltest.tsv` 8/11/12 列兼容（第 12 列为可选 `ux_score`） | `scripts/selfcheck/gates2c.sh` 覆盖 |
| 真项目的测试 skill、独立测试账户与真工人全流程 | 替身盖不住；要到项目真环境复验 |

## 怎么到这里

`scripts/fac` 的 `fulltest)` 调 `scripts/fulltest.py`，任务书模板在 `assets/examples/brief-fulltest.md`。`fac fulltest` 先找项目 `.agents/skills/verify-*/SKILL.md` 及 `features/` 地图；缺 skill 或地图退 2 并提示先 `fac verifier`。项目配置读 `.factory/config` 的 `FAC_UI`、`FAC_TEST_ACCOUNT`：`UI_OFF_VALUES=("no","off","false","0")`，`FAC_UI` 命中其中任一值（大小写/空白不计）是纯命令行项目，缺账户按“本地临时夹具”记，任务书与提示按实际生效值展示 `FAC_UI=<值>`；有界面项目必须给专用测试账户（`--account`、`FAC_TEST_ACCOUNT` 或 verdict 的 `测试账户：`），空值或 `<...>` 占位一律拦下。生成的 `_tmp/factory/fulltest/brief.md` 默认调 `fac add fulltest` 入队，`--dry-run` 只落盘不入队。有 `.factory/design/<模块>/` 的界面项目（`FAC_UI` 未命中 `UI_OFF_VALUES`）即使缺 `goal-trace.json`，任务书也按 `_has_design_modules(root)` 输出环节 3 成品体验验收段并提示补齐/核对模块目标链路；`head_sha` 写真实提交号（不残留 `{{SHA}}`），自检命令为项目内可直接运行的工厂统一入口 `fac ui ux check _tmp/evidence/ux-review.json --stage product --expect-sha <真实SHA> --expect-round <令牌>`（`FAC_UI` 命中 `UI_OFF_VALUES` 时附 `--cli-mode`），体验标准与 JSON schema 查法指引为 `fac ui ux schema`（任意业务项目可直接运行，不依赖项目根目录自带 UI 脚本或标准文档）。

生成任务书前按 `scripts/impact_chains.py` 定档：`--tier auto`（默认）用 `--base`、最近一次 VERIFIED 水位线或 `origin/$FAC_BASE` 计算 L1/L2/L3；显式档位只许升不许降。`_tmp/factory/fulltest/must-walk.json` 原子写入 schema 1、`tier/reason/sha/base/chains/maps/assertions/peer_shas/missing_peers/doc_only/graph`；L3 仍是全部功能地图和 `FAC_INCR_ACCEPT=off`，L2 只收命中链路归一化后的地图，L1 是局部范围。`missing_peers` 非空时任务书明确要求写进 `must-real.txt`。机械断言分 `ui_hard`/`e2e_flow`/`cli_exec`/`restart_persist` 四类，证据文件名带类型或断言名，或 verdict 写明实跑结果。

`check` 核 verdict 第一行、这一轮令牌、体检 `0`、至少一份非空证据（`verdict`/`load.txt`/`must-real.txt` 不算证据）、四维（能通/能用/好用/好看）全为“过”和有效账户；缺一维或“过/不过”占位写法降 `INCONCLUSIVE`，任一维“不过”降 `NOT_VERIFIED`。`check` 缺省探测 `_tmp/factory/fulltest/must-walk.json`（也可 `--must-walk` 指定）并复用同一真源 `verify_must_walk()` / 内部子命令 `verify-must-walk`：必走地图被写入 `跳过的地图行：`（或 `跳过：`）、没有非空证据、机械断言既无对应证据也无实跑结果，或者清单 JSON 损坏，都 fail-closed；即便首行写 `VERIFIED` 也强制降级，绝不放行；同名多份断言证据全量 fail-closed（`assertion_evidence_file` 任一份带显式失败/未执行行即不认，仅单行「这不是执行记录」元说明豁免），`verify_must_walk` 先查冲突证据 `_evidence_file_has_explicit_fail`，冲突优先判该断言未通过并写明冲突文件名，绝不允许 `assertion_in_verdict` 救回；`fac accept` 发现 `_tmp/factory/<活名>/must-walk.json`（验收活名带 `-验收` 时回退原活名那份）也用同一机核把 VERIFIED 降 INCONCLUSIVE。清单文件不存在时按旧活兼容。环节 3 成品体验硬闸与 `cmd_check`、`waterline_active` 统一按 `_has_design_modules(root)`（界面项目）判定：含 `.factory/design/` 的界面项目必须交 `_tmp/evidence/ux-review.json`（`stage=product`，绑定当前 `head_sha` 与 `round`，总分 ≥ 85、6 维均 ≥ 75%、0 否决/阻断/中 finding、Q1–Q10 全答），缺件或不合格把 VERIFIED 降 `NOT_VERIFIED`；`--require-ux` 可强制要求（`cli_mode=bool(cli_mode) or (not ui)`：`FAC_UI` 命中 `UI_OFF_VALUES` 自动走 `--cli-mode`，有界面项目显式带 `--cli-mode` 时也走 3 维精简核验 D1_goal:35/D2_flow:35/D3_copy:30 + Q1/Q2/Q3/Q8/Q9，已有 `ux-review.json` 时自动触发）；合格时记下体验分 `ux_score`。

`--record` 追加 `_tmp/factory/fulltest.tsv`：8/11/12 列兼容（第 12 列为可选 `ux_score`）：L3 且无链路/兄弟仓/体验分元数据时沿用 8 列，非 L3 或带链路/兄弟仓时写 11 列（ts、ver、sha、engine、verdict、dims、account、evidence_dir、tier、chains、peer_shas；chains 逗号拼、peer_shas 紧凑 JSON），有环节 3 体验分时追加可选第 12 列 `ux_score`（如 `87/100`）；读取层向下兼容 8 列、11 列与 12 列旧记录。`status --json` 透出 `tier`、链条清单、`peer_shas`（另有 `chains_raw`/`peer_shas_raw`）与 `ux_score`（体验分），`status` 文本也显示体验分。`fac ready --beta` 用 `fulltest.py gate --tier auto --check-direct-push`：没有水位线、水位线后还有非文档改动或 `【无回执直推】` 都硬拦；纯文档/版本号领先放行，并提醒转正式版前补 L3。正式大版本用 `--tier L3 --check-direct-push`，HEAD 只有 L1/L2 记录不能顶替 L3；`FAC_NO_FULLTEST=理由` 绕闸记 `bypass.tsv`。linked worktree 与主检出共用同一份 `_tmp/factory/fulltest/` 和 `fulltest.tsv`。

`gate --tier auto` 先找当前提交祖先链上的 VERIFIED 成品水位线：之后只有纯文档/版本号提交就放行；有非文档改动则用 `impact_chains.compute_chains()` 算所需档位，当前提交已有四维全过、账户有效且记录档位不低于所需档位的 VERIFIED 才退 0。`audit_unreceipted_commits()` 会对照 `_tmp/factory/landed.tsv` 和 `_tmp/factory/receipts/v2-*` 查无异族 VERIFIED 回执或合入记录的直推提交，提示带 `【无回执直推】`。内部 `python3 scripts/fulltest.py waterline --root <dir> [--base <分支>] [--json]` 输出 `active/ahead/last_verified_sha/target_sha/required_tier/unreceipted/reason`；启用条件只有 `waterline_active()` 一处（先归一到 git common-dir 主检出），对含 `.factory/design/` 的界面仓（`FAC_UI` 未命中 `UI_OFF_VALUES`）自动启用（`FAC_UI` 命中 `UI_OFF_VALUES` 不启用）；`fac health` 与 `fac hook stop`（含 linked worktree）都复用它和 `waterline_data()`，队空领先非文档或有无回执直推时告警，不复制逻辑、不写盘。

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

- `--tier` 写 L1/L2 不是降档开关：`impact_chains` 只允许升档；L2 的链路地图认不出项目真实路径时不静默丢弃，空清单回退 L3 全量。
- 必走清单机核只看 `must-walk.json`：旧活没有这份文件照兼容放行；文件损坏是坏输入，按不过处理。`跳过：`/`跳过的地图行：` 命中任一必走地图，首行 `VERIFIED` 也会降 `INCONCLUSIVE`（四维有“不过”则 `NOT_VERIFIED`）。
- 占位账户 `<...>`、空值不算账户；只有 `FAC_UI` 命中 `UI_OFF_VALUES`（`no`/`off`/`false`/`0`，纯命令行项目）才允许空账户记“本地临时夹具”，任务书与提示展示实际生效的 `FAC_UI=<值>`。有界面项目必须显式给专用测试账户，不得使用生产/真实客户账号。
- 四维必须每维明确写“过”；模板原句“过/不过 + 证据”不会被当成过，会判“无效/缺”，不能记 VERIFIED。
- `check` 缺一维降 `INCONCLUSIVE`，任一维“不过”降 `NOT_VERIFIED`；同一提交最新一条记录说了算（先 VERIFIED 后 NOT_VERIFIED 会被 status 和 `fac ready` 一致拦下）。
- `verdict`、`load.txt`、`must-real.txt` 不算证据份数，至少还要一份非空证据；这一轮令牌和体检 `0` 缺一不可。
- `fac ready --beta` 也是硬闸：走 `gate --tier auto --check-direct-push`，纯文档/版本号才放行并提醒转正补 L3；正式大版本走 `--tier L3`，L1/L2 记录不能顶替。`FAC_NO_FULLTEST=理由` 都记进 `bypass.tsv`。
- linked worktree 与主检出共用同一份任务书目录和 `fulltest.tsv`，别在新 worktree 的 `_tmp` 里找；`fac fulltest` 只生成任务书，不替你写 verdict。
- Issue #269 括号负例：`line_proves_pass` 不再整行盲剔负向用例功能描述短语；换层为严格结构白名单：只有明确正向结论（`过`/`通过`/`全过`/`PASS`/`OK`/`VERIFIED`）之后的括号说明段、每个子项都严格匹配结构白名单（`失败不兜底`/`失败保草稿`/`失败回退`/`失败回滚`/`失败重试`/`失败兜底`/`失败降级`/`失败恢复`/`失败保护`/`失败提示`/`失败报错`/`失败拦截`/`失败处理`/`失败告警`、`报错提示`/`报错拦截`/`报错兜底`/`报错处理`/`报错校验`、`错误处理`/`错误提示`/`错误恢复`/`错误兜底`/`错误拦截`/`错误校验`）且整段不含否定/失败残词时才剥离；任何子项多出白名单外的词（`未能生效`/`没有生效`/`不生效`/`错误`/`异常`/`无效`/`缺失`）整段一字不剥并判 False；`失败提示缺失`、`失败回退未生效`、`提交失败保草稿未生效`、`选址失败`、`rc=1 失败提示` 一律不算过。
- 环节 3 成品体验硬闸：`check` 对含 `.factory/design/` 的界面项目强制核 `_tmp/evidence/ux-review.json`，缺件或总分/单维/veto/head_sha/round 任一不合格都降 `NOT_VERIFIED`；`--require-ux` 强制要求（`FAC_UI` 命中 `UI_OFF_VALUES` 自动 `--cli-mode`，有界面项目显式 `--cli-mode` 也走 3 维精简核验，已有 `ux-review.json` 时自动触发）；合格记录第 12 列 `ux_score` 并由 `status --json` 透出。
- v018 T11–T14/F5 口径：T11 `UI_OFF_VALUES=("no","off","false","0")` 统一 `resolve_ui`、`LINE_BENIGN_SUBS` 的 `FAC_UI=(no|off|false|0)` 与 `cmd_generate` 实值展示；T12/F5 同名多份证据全量 fail-closed（`assertion_evidence_file` 任一文件有显式 fail 即不认；`verify_must_walk` 先算 `conflict_paths`，非空直接判该断言未通过并写明冲突文件名，禁被 `assertion_in_verdict` 救回；`_NON_EXEC_NOTE_RE` 仅豁免单行「这不是执行记录」）；T13 放行 `通过：无任何异常`/`通过：没有任何错误`（`_CN_DOUBLE_NEG_PHRASE` 补 `无任何`/`没有任何`）、`通过：错误处理已实测`（`_UNPAREN_PREFIX_RE` 补 `：:`）及 `_strip_leading_benign_cap` 的 `失败重试：过`/`接口失败重试：通过`/`接口失败重试已测，通过`，`选址失败：过`/`失败提示缺失：过`/`失败重试：不过`/`失败重试：过，但没跑`/`接口失败重试未测，通过` 仍拦；T14 `fulltest check --cli-mode` 在 `cmd_check` 按 `cli_mode=bool(cli_mode) or (not ui)` 调用 `ux.evaluate_review(..., respect_bypass=False)`，有界面项目显式启用 3 维 CLI 口径。
- #238 `line_proves_pass` 第 11 轮两阶段默认拒绝：先剥 ANSI/BOM、`#269` 括号与 `#238` 并列正态子句，再按 `LINE_BENIGN_SUBS` 闭合替换双否定/零错/技术良性短语（中文替中性汉字 `"良"` 防粘连，英文/技术标志替单空格），覆盖良性零错误率（`error rate 0.0%`/`0 percent`/`0% error rate`）、零坏状态计数（`0.0 errors`/`0.0 报错`）、中文零需改/零孤儿/零违规计数（`必须改 0 项`/`孤儿 0 个`）、显式耗时 0 秒（`用时 0 秒`/`elapsed 0.0s`）及 `non-empty`/`non-blank`/`non-zero`/`non-null`；随后默认拒绝任意剩余中英文否定词素（`[不没未无非欠缺漏忘丢待否零勿毋甭]` 与独立英文否定词）、英文 `un*` 否定前缀（整词默认拒绝，仅放行闭合非否定白名单如 `unittest`/`unblocked`/`unchanged`/`unclaim`/`unlock`/`unpack`/`undo`）、空/假执行状态词（`empty`/`blank`/`void`/`hollow`/`dummy`/`mocked`/`faked`/`bypassed`/`unrun` 及中文 `空测试套件`/`空跑`/`为空`）以及剩余独立数值零与零百分比（`0`/`0.0`/`.0`/`0%`/`0 percent`/`0 pct`/`0 out of five` 等，仅豁免紧跟 `rc=`/`exit`/`退出`/`check=`/`体检：` 的整数 `0`）；最后认机器记录（`核验通过`/`EXIT:0` 算正向）或边界清楚的中文状态词，`0 failed, 0 passed` 与 `不是`/`并非`/`绝非`/`EXIT:1`/复数 `errors`/`failures` 一律不算；同行终结否定词（`NOT_VERIFIED`/`INCONCLUSIVE`/`BLOCKED`/`判不了`）、`not passed`、零分子分数及前导零与英文整词 `zero passed` 照旧严拦。
- 写只读参考副本前先写 `info/exclude`：`write_must_walk_reference()` 复用 `codegraph_brief._exclude` 把 `/_ref/` 写进这棵工作树本地 git 的 `info/exclude`；写不进去就不写副本，写完 `git status --porcelain -- _ref` 仍脏就撤回不写——保证 `git status` 干净、不拦 `fac ready`/`scripts/release`。写不成只在 stderr 提醒一行（远程打工机拿不到兜底副本），本机主路径 `_tmp/factory/fulltest/must-walk.json` 不受影响。
- 远端无 `_tmp/factory/` 沙箱的兜底机核：按模板原命令（不带 `--must-walk`）自检时，`_remote_ref_copy_required()` 在四件事同时成立才自动按清单机核——主清单不在、项目根下没有 `_tmp/factory`（远程打工机的沙箱没有主控台账；主检出和本地夹具有这个目录，绝不在这时自动要求清单）、`_ref/fulltest/must-walk.json` 参考副本安全（不是软链接、真路径严格在项目根内、读得出）、副本自己记的提交号对得上要核的提交。显式 `--must-walk` 走 `locate_must_walk()` 同一套软链接/根内/同提交 `sha` 核对。主检出删主清单绝不回退副本——照缺失 fail-closed；副本是别的提交的旧副本不拿来核；没要求清单的旧活照旧放行，参考目录里留着旧副本或是软链接都跟它无关。
