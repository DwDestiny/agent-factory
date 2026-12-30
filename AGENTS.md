# agent-factory（L1）

> 2026-12-11 · 仓库根目录就是 skill 目录

| 路径 | 放什么 |
|---|---|
| `agents/openai.yaml` | Codex 技能显示名和调用提示 |
| `SKILL.md` | 入口：谁做什么、遇到什么读哪份 |
| `references/` | 原则、分场景流程、验收守则、候选教训（`candidates.md`）；`plan/` 是开工前几步的做法 |
| `scripts/` | `fac` 和它调用的脚本；`adopt.py` / `adopt_migrations.py` / `adopt_deep_audit.py` 负责升版增量对齐、版本化幂等迁移补丁（`fac adopt --patch [--dry-run]`）与深度体检（空转开关、自定义引擎漂移、远程场所能力对齐）；`proto.py` / `proto_factory.py` / `proto_store.py` 是 YCP v1 `fac proto` 开放控制协议入口、`factory.*` 能力域与工人/场所配置存储，`proto_transport.py` 是它的本机多连接传输（Unix 域套接字 NDJSON、环回 HTTP+SSE），`codegraph.py` 是代码图谱核心（项目画像选档、`codegraph`/`spannercg` 双后端信封、worktree 索引隔离，没装工具就降级不报错），`codegraph_brief.py` 出脱敏简报、只读参考和只升不降的信号；配置见 `assets/examples/codegraph-setup.md`；`skill_sync.py` 按本机显式白名单 `FAC_REMOTE_SKILLS` 把全局 Skill 脱敏同步到工作树 `_ref/skills/`（硬过滤与脱敏复扫，配置见 `assets/examples/remote-skills.md`）；`engines/` 工人启动脚本和接法说明，`box/` 沙箱 |
| `scripts/selfcheck.sh`、`scripts/selfcheck/` | 自检，按节切片并行跑（各节正文在 `selfcheck/<节>.sh`，分片表在 `common.sh`）。改了任何文件都跑 `fac selfcheck`；改了哪一节先只跑它：`fac selfcheck --only <节名或编号>`（`--list` 列节名；新增一节要在 `common.sh` 的分片表登记，漏了 `partition.py --check` 不过、整份不跑；要用到外部 CLI 的节照 `proto.sh`、`codegraph.sh` 的写法放假 CLI 替身，全程离线）。CI 上分几台机器跑：`fac selfcheck --part <第几份>/<共几份>`（分法在 `selfcheck/partition.py`，哪几份在 `.github/workflows/check.yml`，最后的汇总作业 `ci-ok` 用 `scripts/ci-ok.py` 核每份都过） |
| `scripts/install.mjs`、`update.sh`、`release` | npx 安装、更新、维护者发版 |
| `scripts/repo-check.py` | 仓库体检，`fac repo` 调用 |
| `.agents/skills/verify-factory/` | 本仓库的验收 skill；`.claude/skills/verify-factory` 与 `.agent/skills/verify-factory` 均为相对软链接 |
| `assets/` | `templates/` 任务书模板（`plan/` 是开工前几步的交付模板），`commands/` 快捷命令，`images/` README 配图（AI 生成，`-en` 是英文版），`swimlane/` 业务图泳道图的生成脚本和样例，`examples/` 开工前几步的写法、图的规范和一套填完的示例（`examples/proto_client.py` 是参考协议客户端），`craft/` 按活附给工人的手艺短文（`FAC_CRAFT=off` 关掉，项目自己的放 `.factory/craft/<同名>.md`） |
| `site/` | 极简机械线稿 8 工位官网、在线 5 层看板演示与双语文档（GitHub Pages 部署源，见 `site/AGENTS.md`） |
| `fac` | 快捷入口，转给 `scripts/fac` |
| `README.md`、`README.zh-CN.md` | 英文默认与中文说明，改一份就同步另一份 |

## 公开仓库和本机配置的边界（用户 2026-12-13）

| 放公开仓库（通用方法和工具） | 放本机 `~/.config/factory/`（我们自己这一套） |
|---|---|
| 调度、探测、派工、远程驱动、工作区、自检的代码和规则表 | 机器登记（`places`、`hosts`）、ssh 别名和密钥、借用平台的会话号 |
| 场所类型、授权项有哪些、怎么问、怎么记 | 用户给的授权答案（`migrate`、`policy`） |
| 工人启动脚本的通用接法（`scripts/engines/`） | 工人登录态、本机专属的模型和并发设置（`config`、`MACHINE.md`） |
| 场所插件口：仓库不认识的场所类型交给本机插件 | 借用别家平台机器的接法（例：把某家智能体的云端机器当场所用），放 `ext/places/`（用户 2026-12-14） |

- 判断标准：换一个用户装上就能用的，进仓库；只对我们这几台机器、这几个账号成立的，放本机。
- 本机 `ext/` 放两类：还没做成通用的临时接法（做成通用就搬进仓库，本机那份删掉）；借用别家平台的适配（永远留在本机）。
- 自检会拿本机登记过的机器名、地址、会话号去搜仓库，搜到就不过。

规矩：不收任何项目专属的内容，收录门槛见 `references/learn.md`；`_tmp/` 不进 Git。新加的规范、模板、示例、脚本，要在用到它的那一步的文件里写上路径，从 `SKILL.md`、`fac`、快捷命令能顺着找到；找不到的是孤儿，自检会报（`scripts/orphans.py`）。

## 发版
- `main` 永远是正式版，用户装的就是它，只由 `scripts/release` 推（`stable` 同步跟着，给老用户留的）。平时改完推 `beta`。攒到三五件、或满一天就发测试版，不攒大的：版本号改成 `x.y.z-beta.n`，外人审过 YES，`fac ready <活名> --beta`，这个提交的 CI 绿过一次就跑 `scripts/release`。体验和真机补验放在测试期，转正式版时才拦（用户 2026-12-15：“现在发个版也太难了吧？”）。
- 测试版用满 3 天、没再改功能，才去掉 `-beta.n` 发正式版，命令一样。用户点名批准的可以提前转，CHANGELOG 写明“用户批准提前转”。
- **修 bug 的升末位，直接发正式版**（如 `0.6.1`），不等测试期，免得用户一直用坏的；审查、自检、CI 照做。一律从 `main` 开 `hotfix` 分支修，不带 `beta` 上的新功能；发完把 `main` 合回 `beta`，删掉 `hotfix`。
- 只做规整的（文档、目录、排版，功能没变）可以不等测试期，直接发正式版：`scripts/release --now <理由>`。
- **每次发版都更新 README**，中英文一起：装法、命令、效果、限制，对着这一版过一遍。上一版之后动了功能却没改，`scripts/release` 不让发。
- **合进别人的 PR，那一版就把他加上贡献者墙**（中英文 README 各一行：头像、名字、做了什么、PR 号），CHANGELOG 里点名感谢。没加 `scripts/release` 不让发。
- 版本号写在 `SKILL.md`、`package.json`、`CHANGELOG.md` 三处，自检会核对。修 bug 升末位，加功能升中间一位。
