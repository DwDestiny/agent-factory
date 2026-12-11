# agent-factory（L1）

> 1.1.0 · 2026-12-11 · 仓库根目录就是 skill 目录

| 路径 | 放什么 |
|---|---|
| `SKILL.md` | 入口：谁做什么、遇到什么读哪份 |
| `principles.md`、`playbooks/` | 原则和分场景流程 |
| `templates/`、`acceptance/` | 任务书模板、验收守则 |
| `fac`、`engines/`、`box/` | 派工和闸门脚本、工人启动脚本、沙箱 |
| `audit.py` | 查用户说过的话、没用过的 skill（由 `fac` 调用） |
| `tests/check.sh` | 自检。改了任何文件都跑 `fac selfcheck` |
| `bin/`、`package.json` | npx 安装 |
| `update.sh` | 查新版、更新、换通道（由 `fac` 调用） |
| `tools/release`、`CHANGELOG.md` | 维护者发版 |
| `candidates.md` | 还不够格写进正文的教训 |
| `README.md`、`README.en.md` | 中英文说明，改一份就同步另一份 |
| `assets/` | README 配图（AI 生成），`-en` 是英文版 |

规矩：不收任何项目专属的内容，收录门槛见 `playbooks/learn.md`；`_tmp/` 不进 Git。

## 发版
- 平时改完推 `main`。攒够一批，先发测试版：版本号改成 `x.y.z-beta.n`，CI 绿了跑 `tools/release`。
- 测试版用满 3 天、没再改功能，才去掉 `-beta.n` 发正式版，命令一样。`stable` 分支只由它推。
- **每次发版都更新 README**，中英文一起：装法、命令、效果、限制，对着这一版过一遍。上一版之后动了功能却没改，`tools/release` 不让发。
- 版本号写在 `SKILL.md`、`package.json`、`CHANGELOG.md` 三处，自检会核对。只加修补升末位，加功能升中间一位。
