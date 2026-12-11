# agent-factory（L1）

> 1.0.0 · 2026-12-11 · 仓库根目录就是 skill 目录

| 路径 | 放什么 |
|---|---|
| `SKILL.md` | 入口：谁做什么、遇到什么读哪份 |
| `principles.md`、`playbooks/` | 原则和分场景流程 |
| `templates/`、`acceptance/` | 任务书模板、验收守则 |
| `fac`、`engines/`、`box/` | 派工和闸门脚本、工人启动脚本、沙箱 |
| `audit.py` | 查用户说过的话、没用过的 skill（由 `fac` 调用） |
| `tests/check.sh` | 自检。改了任何文件都跑 `fac selfcheck` |
| `candidates.md` | 还不够格写进正文的教训 |
| `README.md`、`README.en.md` | 中英文说明，改一份就同步另一份 |
| `assets/` | README 配图（AI 生成），`-en` 是英文版 |

规矩：不收任何项目专属的内容，收录门槛见 `playbooks/learn.md`；`_tmp/` 不进 Git。
