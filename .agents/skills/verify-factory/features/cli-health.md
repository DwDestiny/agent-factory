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

- 默认一屏会自动归档老条件，归档后不再出现在默认输出里；看历史要 `--full` 或去 `_tmp/factory/holds/archive/`。从主线新开的 0 提交分支、同名复用分支在旧合入之后新挂的条件都不能归档（仍留在 `holds/`，`fac land` 仍被拦）。
- 旧的“宽度刹车”（按积压、按一次过比例限速）已经取消；别拿“不放新活：宽度 0”当常态。队列为空、只是 `state.json` 里留着降宽旧快照时，`dispatch status` 应显示“宽度上限降到 2”或不报，而不是误报不放新活。
- `fac health` 在非 TTY 里不上色是给脚本解析用的；拿不到颜色不等于没输出内容。
- `--separate-git-dir` 仓（`.git` 是文件、指向外部 git 目录）下 `fulltest.project_root` 仍解析到真主工作树而不是 gitdir 上一级，所以 `fac health` 的水位线行照常命中主工作树；这条由 `scripts/selfcheck/wakehook.sh` 23b 样本（真仓夹具）覆盖。
