# demo 与开源增长：30 秒零密钥试玩、多通道安装、双语发版与公开仓转化体检

## 子功能

| 形态 × 入口 | 状态 |
|---|---|
| `fac demo [--fast] [--no-open] [--keep] [--out <目录>] [--json]` × 非 git 目录零密钥 30 秒本地沙箱（3 路并行 worktree → 验收拦截修复 → 增量测试 → 合批 → 脱敏五层看板 HTML，SIGINT 清理） | 本文件覆盖 |
| `scripts/install.mjs --demo / --antigravity / --help` 与 `package.json` npm 公开发布元数据 × 离线直达试玩、未知参数退 2 不误装 | 本文件覆盖 |
| GitHub 社区信任模板（`.github/ISSUE_TEMPLATE/*.yml`、`PULL_REQUEST_TEMPLATE.md`、`CONTRIBUTING.md`、`SECURITY.md`、`CODE_OF_CONDUCT.md`、`CITATION.cff`）与 `README.md` / `README.zh-CN.md` 双语同步及双语 Release Notes | 本文件覆盖 |
| `scripts/repo-check.py` `scan_growth` × 公开仓首屏命令/演示媒体/ASCII 路径/社区模板/双语切换检查（联动 `references/visibility-checklist.md`，内部仓零打扰，`.factory/repo-ok` 豁免同步 `--json`） | 本文件覆盖 |
| 有桌面真机 `fac demo` 自动开浏览器、真网 `npx @destinydw/agent-factory` 与真 `gh release create` | 替身盖不住；发版前真机补验 |

## 怎么到这里

`scripts/demo.py` 通过 `scripts/fac` `demo` 与 `scripts/install.mjs --demo` 两种入口调用，复用 `board_ui.py` 与 `cli_ui.py` 输出脱敏五层看板。`scripts/release` 核对 `README.md` + `README.zh-CN.md` 同步与贡献者墙并生成中英双语 Release Notes。`scripts/repo-check.py` 的 `scan_growth` 在公开仓输出 `[开源转化]` 建议并指向 `references/visibility-checklist.md`（主桶 38,000 B 外单独限长 `<= 3,200` B）。

## 怎么操作

```bash
[ -n "${FACTORY_ROOT:-}" ] && [ -n "${VF_PROJECT:-}" ] && [ -n "${VF_EV:-}" ] || { echo '先 source <夹具>/env'; exit 1; }
bash "$FACTORY_ROOT/fac" demo --fast --no-open --json --out "$VF_EV/demo-out" > "$VF_EV/demo.json"
bash "$FACTORY_ROOT/scripts/selfcheck.sh" --only install > "$VF_EV/install.log" 2>&1
bash "$FACTORY_ROOT/scripts/selfcheck.sh" --only repo > "$VF_EV/repo.log" 2>&1
bash "$FACTORY_ROOT/scripts/selfcheck.sh" --only text > "$VF_EV/text.log" 2>&1
```

## 看到什么算过

- `demo.json` 含 `ok: true`、`board_html` 路径存在且非空、输出目录无工作树残留；
- `install.log`、`repo.log`、`text.log` 全部通过（含 `fac demo`、`install.mjs --demo/--help`、双语 Release Notes、`scan_growth` 四组正反用例、社区模板结构与主桶/独立清单字节上限）。

## 容易看错

- `fac demo` 默认在临时目录跑完即删，`--out <目录>` 不加 `--keep` 时也只能保留 `board.html`、不能残留 `fac-demo-work-*` 临时工作树；
- `references/visibility-checklist.md` 不计入 38,000 B 主桶，但在 `text.sh`、`gates_hard.sh`、`gates2c.sh` 三处必须同步排除，且独立上限 `<= 3,200` B；
- `README.md` 为英文默认、`README.zh-CN.md` 为中文伴生，`scripts/release` 与 `scripts/selfcheck/pick.sh` 均按此命名双向核对。
