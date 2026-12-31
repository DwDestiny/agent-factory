# cli-health：fac health 一屏体检与 dispatch status 对齐表

## 子功能

| 形态 × 入口 | 状态 |
|---|---|
| 本机命令行 × `fac health` 默认一屏（≤45 行，四区块：要处理 / 在跑与排队 / 资源与额度 / 条件与历史） | 本文件覆盖 |
| 本机命令行 × `fac health --holds [分支]`、`--holds --release` 逐条展开条件 | 本文件覆盖 |
| 本机命令行 × `fac health --full` 完整展开、`--json` 结构化计数 | 本文件覆盖 |
| 本机命令行 × 非 TTY / `NO_COLOR=1` / `TERM=dumb` 不上色，真 TTY 才上色 | 本文件覆盖 |
| 本机命令行 × `fac dispatch status` 对齐表、`--json`、未知选项退 2 且无副作用 | 本文件覆盖 |
| 本机命令行 × 队空水位线告警：队里没活在跑时，主检出 `fulltest.tsv` 的成品水位线落后于非文档直推，`fac health` 出 `【要处理】` + `【无回执直推】` 并点名补 `fac fulltest --tier auto` | 本文件覆盖（`scripts/selfcheck/gates2c.sh`） |
| 本机命令行 × 未启用仓零误报：没有验收 skill、没有 `fulltest.tsv`、也没有带非空 `chains` 的 `.factory/impact.json` 时，队空不报水位线 | 本文件覆盖 |
| 项目 `.factory/evidence.sh` × 巡园前跑的只读脱敏线上证据摘要：近 3 天 cost 分布、主桶/plan 字节余量、held 占用数量与最久保留时长、近几件活状态，零地址凭据输出 | 本文件覆盖 |
| 本机命令行 × `fac swept` 挂账提醒：只在台账状态列找提交/PR 号，`FAC_SWEPT_STRICT=1` 退 1 不记巡园时间 | 本文件覆盖 |
| 本机命令行 × `fac ci .` 拒绝主检出、`fac repo` 拒绝多余位置参数、`fac health` 作者:审验在跑配比提示 | 本文件覆盖 |
| 本机命令行 × `fac health --drop` 缺参退 2 并提示「写清活名和工人：fac health --drop <活名> <工人>」；`fac trial` 多余参数退 2 并提示「fac trial 只收一个版本号：fac trial <版本>」 | `scripts/selfcheck/gates2b.sh` 覆盖 |
| 本机命令行 × 老界面仓 `fac start --json` / `--status --json`：迁移提示只写 stderr，stdout 保持合法纯 JSON；`FAC_UI=no` 时不提示 | `scripts/selfcheck/gates2b.sh` 覆盖 |
| 开工状态只读提示 × T07（`7238d6e2`）：`fac start --status` 走 `check_m2(..., cache_only=True)`，本机已有候选工人时提示「跑 fac start 核一下已装工人（会真派一句话的活）」；无候选工人时提示「至少装一家工人（见 `<仓库绝对路径>/scripts/engines/README.md`），再跑 fac start（会真派一句话的活）」 | `scripts/selfcheck/start.sh` 覆盖 |
| 安装入口 × `scripts/install.mjs`：询问 CodeGraph 安装前先展示安装命令、来源（`colbymchenry/codegraph` 安装脚本或 npm 包）与 `FAC_CODEGRAPH=off` 跳过选项，尊重 `codegraph-declined` | `scripts/selfcheck/install.sh` 覆盖 |
| systemd 常驻调度室 × 真机安装与重启 | 要真机，替身盖不住 |

## 怎么到这里

在项目根目录直接运行 `fac health`（或 `fac dispatch status`）。`fac health` 读项目 `.factory/`、`_tmp/factory/` 和本机工厂登记：默认把已合分支的老合并前条件归档到 `_tmp/factory/holds/archive/`，活跃分支只报计数；`--holds` 才逐条展开。`fac dispatch status` 读 `~/.config/factory/dispatch/projects` 与各项目泵状态，不派工、不改登记。

## 怎么操作

先照 `../SKILL.md` 的“启动”建好夹具。最少核这几条：

```bash
[ -n "${FACTORY_ROOT:-}" ] || { echo '先 source <夹具>/env'; exit 1; }
cd "$VF_PROJECT"
HOME="$VF_HOME" FAC_HOME="$VF_HOME/.config/factory" XDG_CONFIG_HOME="$VF_HOME/.config" FAC_COMMANDS=off \
  bash "$FACTORY_ROOT/scripts/fac" health > "$VF_EV/health.txt" 2>&1
HOME="$VF_HOME" FAC_HOME="$VF_HOME/.config/factory" XDG_CONFIG_HOME="$VF_HOME/.config" FAC_COMMANDS=off \
  bash "$FACTORY_ROOT/scripts/fac" health --json > "$VF_EV/health.json" 2>&1
python3 -m json.tool "$VF_EV/health.json" >/dev/null
```

- 默认输出不超过 45 行，四块标题和条件计数都在；`--holds` 能看到逐条条件，`--full` 能看到归档历史，`--json` 合法且 `holds` / `release_holds` 计数对得上。
- 非 TTY 管道不带 ESC；TTY 下 `NO_COLOR=1` 或 `TERM=dumb` 也不带 ESC，普通 TTY 才上少量颜色。
- `fac dispatch status` 队列为空时不能误报“不放新活：宽度 0”；确有排队被拦时照旧点名原因；`--json` 合法；所有 `fac dispatch` 子命令带未知选项都退 2，不登记、不改配置、不装单元。

完整回归在 `scripts/selfcheck/cli_health.sh`：`./fac selfcheck --only cli_health`。

## 容易看错的地方

- T07（`7238d6e2`）只影响只读状态提示：`fac start --status` 用 `check_m2(..., cache_only=True)`，不真派试活；有无候选工人按 `engine_candidates()` 区分。已有候选工人时不能说“装一家”，只提示跑 `fac start` 核已装工人；没有候选工人（如 `FAC_ENGINES=none`）才提示至少装一家，并把仓库 `scripts/engines/README.md` 的绝对路径写进提示。回归在 `scripts/selfcheck/start.sh`。
- `fac health --drop` 缺参、`fac trial` 多余参数现在都是干净中文错误提示并退 2，不再暴露 bash 行号或静默忽略；`fac start --json` 的迁移提示只走 stderr，解析 stdout JSON 不会被污染。
- `scripts/install.mjs` 只在未装 CLI 且没有 `codegraph-declined` 时提示，并先列出安装命令、来源和 `FAC_CODEGRAPH=off` 选项；已装或已免打扰时静默。
- 默认一屏会自动归档老条件，归档后不再出现在默认输出里；看历史要 `--full` 或去 `_tmp/factory/holds/archive/`。从主线新开的 0 提交分支、同名复用分支在旧合入之后新挂的条件都不能归档（仍留在 `holds/`，`fac land` 仍被拦）。
- 旧的“宽度刹车”（按积压、按一次过比例限速）已经取消；别拿“不放新活：宽度 0”当常态。队列为空、只是 `state.json` 里留着降宽旧快照时，`dispatch status` 应显示“宽度上限降到 2”或不报，而不是误报不放新活。
- `fac health` 在非 TTY 里不上色是给脚本解析用的；拿不到颜色不等于没输出内容。
- `--separate-git-dir` 仓（`.git` 是文件、指向外部 git 目录）下 `fulltest.project_root` 仍解析到真主工作树而不是 gitdir 上一级，所以 `fac health` 的水位线行照常命中主工作树；这条由 `scripts/selfcheck/wakehook.sh` 23b 样本（真仓夹具）覆盖。
- `.factory/evidence.sh` 是项目自己的脚本（不进公开 skill）：纯本机只读不联网，几秒内跑完，数据不全也一样退出 0（各段写“无数据”）。摘要含近 3 天收工行 `rc=73/75/76/124/255` 分布、主桶与开工前几步（plan/）文字的字节和余量（与 `scripts/selfcheck/text.sh` 同一算法同一额度）、保留着的占用（leases/ 里 held 登记：本项目与本机全部项目分开数，按最早 `held_ts` 报最久一条保留了多久，登记主人还活着与只剩目录待收 idle 拆开）、`_tmp/factory/` 最近几件活的状态。只打计数、活名和状态；不打路径、密钥、主机地址，尾段再兜一遍地址/凭据脱敏。
- `fac swept` 的挂账提醒只认**状态列**：表格行按没转义的 `|` 拆列只看最后一列，列表行从“待园丁 PR / 并入园丁 PR”起到这句写完；「出现记录」列里的历史提交号是故障现场不是修好的凭据，不能拿来抵。提交号认 7 位以上带 a-f 的十六进制（纯数字多是日期时间），或 `#123` 的 PR 号；最近 5 次巡园段落里点名 ≥3 次才算挂账。默认只提醒退 0（老条目不误卡）；`FAC_SWEPT_STRICT=1` 退 1 且不记巡园时间；读不了台账、没有这类都退 0。
- `fac ci .`（或任何解析回主检出的路径）不支持：退出并说明“主检出不支持 `fac ci <工作树>`，本地预检请用 `fac ci check`”；`fac ci` 只认关联工作树。`fac repo` 固定体检当前仓库，多余的位置参数当场报错退 2（以前静默忽略照查当前仓，看着像查了别的目录）；查别的目录直接跑 `python3 scripts/repo-check.py <目录>`。`fac health` 在作者:审验在跑不足 2:1 时提醒一行（审验 = 审查 + 验收，两边加起来 ≥2 件才算失衡）：只提醒、不改退出码、`--json` 不加字段。
