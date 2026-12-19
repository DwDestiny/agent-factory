# 0.12 开源增长、仓库转化与极简机械线稿官网分批方案

> v0.2 · 2026-12-19 · 维护：主控（用户 2026-12-19 全面拍板：英文默认 README、npm 公开发布准备、分两批推进，以及极简机械线稿流水线视觉与主页设计方向）

## 1. 目标与两批节奏

本方案不局限于“被搜到”，目标直指 **Star 率、下载率、安装率与社区传播度** 的整体跃升，并建立 `agent-factory` 极具辨识度的**「极简精密机械线稿 + 纯色 + 少量撞色（浅/深双主题）」**统一品牌视觉。

按两批有序推进：

1. **第一批（`0.12.0-beta.9`，紧接 `beta.8` 内置自巡检之后）**：把 **GitHub 仓库本体** 做到满分——仓库配置满配、30 秒零密钥本地试玩（`demo` 子命令）、npm 发布就绪与零摩擦安装、英文默认旗舰双语 README、25 秒机械线稿核心闭环演示视频，以及沉淀进 `fac repo` 的公开仓转化体检。
2. **第二批（`0.12.0` 正式版发布后紧接）**：上线 **GitHub Pages 极简机械线稿流水线官网主页 + 双语文档站 + 浏览器免装可交互 5 层看板 Demo + 外部社区首发包（Launch Kit）**，零服务器成本、GitHub Actions 随发版自动部署，URL 填回 GitHub 仓库 `Homepage`。

---

## 2. 统一品牌视觉体系：极简机械线稿流水线（贯穿两批）

借鉴极简精密机械工程线稿与分层剖析动态技法，全线资产遵守同一套视觉语言：

- **色彩系统（浅/深双主题自适应，95% 留白与线条 + 5% 高辨识撞色）**：
  - **浅色工程图纸**：底色 `#FAF9F5` / `#FFFFFF`，主机械线条 `#141413`（`1.5px`），尺寸/导轨辅助线 `#C8C5BC`（`0.75px`）。
  - **深色石墨图纸**：底色 `#0D1117` / `#141922`，主机械线条 `#E6EDF3`（`1.5px`），辅助导轨线 `#2D3542`（`0.75px`）。
  - **克制撞色（只点在状态脉冲、活动关节与主行动按钮）**：工业安全橙 `#FF5A1F`（运转工位 / 主 CTA）、质检绿 `#10B981`（验收通过 / CI 绿灯）、拦截红 `#EF4444`（门禁拦截 / 弹回返工轨）。严禁廉价霓虹渐变与堆砌装饰。
- **动态机制**：纯函数式时间/滚动驱动 `render(progress)`（`pathLength=1` + `strokeDashoffset` 自绘线条 + 精密机械臂/导轨/卡尺/分拣挡板联动），同时兼容无头渲染输出 25 秒演示视频（`beta.9` README 用）与浏览器滚动驱动交互（第二批官网主页用）。

---

## 3. 第一批详细拆活（`0.12.0-beta.9`：仓库本体转化拉满）

四件按零文件重叠拆活，可并行推进并一次批量合批：

### 3.1 `G1` · GitHub 仓库配置、SEO 与社区信任满分
- **仓库元数据（`gh repo edit` 落盘）**：
  - 高转化英文为主 About 简介（覆盖 `Multi-agent software factory`、`Claude Code`、`Codex`、`parallel git worktrees`、`cross-model verification`、`incremental CI`、`live dashboard`）；
  - 填满 **20 个高搜 GitHub Topics**（`agent-factory`、`multi-agent`、`coding-agent`、`ai-coding`、`claude-code`、`codex`、`opencode`、`agent-skills`、`autonomous-agents`、`git-worktree`、`parallel-execution`、`code-review`、`automated-testing`、`ci-cd`、`workflow-automation`、`developer-tools`、`llm-agents`、`cli`、`devops`、`agent-orchestration`）；
  - 开启 **GitHub Discussions**（`Show & Tell`、`Ideas`、`Q&A`、`Announcements`）。
- **定制 1280×640 Social Preview**：落盘 `assets/images/social-preview.png`，采用极简机械线稿 + 少量撞色构图，确保缩成微信/飞书/X/HN 小图一眼可读。
- **社区模板与双语发版模板**：
  - 新增 `.github/ISSUE_TEMPLATE/`（`bug_report.yml` 无缝衔接 `beta.8` 自动提 Issue、`feature_request.yml`、`install_help.yml`、`config.yml`）、`.github/PULL_REQUEST_TEMPLATE.md`、`CONTRIBUTING.md`、`SECURITY.md`、`CODE_OF_CONDUCT.md`、`CITATION.cff`（同步核对 `text.sh` 根目录白名单）；
  - 升级 `scripts/release` 为**中英双语亮点 Release Notes 模板**（附截图、升级命令、贡献者致谢与完整变更链接）。

### 3.2 `G2` · 30 秒零密钥本地试玩（`demo` 子命令）+ 零摩擦多通道安装 + npm 发布就绪
- **本地试玩子命令 `demo`（`scripts/demo.py` + `scripts/fac` 接线 + 自检）**：
  - 不依赖付费 API、不碰用户真实仓库、不需远程机：在临时沙箱 30 秒跑完一整轮「3 路零重叠并行写代码 → 跨引擎独立审查验收 → 增量 CI → 自动合批 → 生成并打开全新 5 层看板静态页」，终端同步输出清晰可读的步骤进度条与结果对比。
  - 同步支持 `npx agent-factory --demo` / `scripts/install.mjs --demo` 一键直达试玩。
- **安装摩擦压到最低 & npm 公开就绪**：
  - 更新 `package.json`：移除 `"private": true`（做好 `0.12.0` 正式发 npm 准备，支持 `npx agent-factory` 短命令）、补齐英文 `description` 与 15+ 高搜 `keywords`、核实 `files`/`bin`/`engines` 清单；
  - `scripts/install.mjs` 兼容探测主流编程 CLI（Claude Code / Codex / Antigravity / OpenCode 等），并支持 `npx skills add DwDestiny/agent-factory` 与单行 `curl | bash` 安装脚本。

### 3.3 `G3` · 英文默认旗舰双语 README + 25 秒机械线稿演示视频 + 传播飞轮（主控亲控设计与视觉）
- **双语结构升级（用户 2026-12-19 拍板）**：
  - 根 `README.md` 改为**英文默认**（吃满全球 GitHub / Trending / HN / Reddit 流量），顶部第 1 行放最显眼的语言切换 `[English](README.md) | [简体中文](README.zh-CN.md)`；
  - 原中文说明升级为 `README.zh-CN.md`（同步更新 `text.sh` 与 `scripts/release` 的双语同步检查，100% 同步无漂移、前 30 行必含可复制 `npx ` 安装与试玩命令、全 ASCII 图片路径、0 死链、不写死自检项数）。
- **25 秒机械线稿核心闭环演示视频**：
  - 用函数式机械线稿动画 + 实机新版 5 层看板录屏，制作 25 秒横版演示视频（1 句需求进料 → DAG 5 路并行机械臂 → 独立验收激光卡尺打回并修过 → 5 层看板实时复盘），嵌入 README 首屏黄金位。
- **高转化首屏与裂变元素**：
  - 浅/深色自适应机械线稿 Hero SVG（`<picture>` + `prefers-color-scheme`）+ 精简实绩徽章（Release、CI、Stars、npm Downloads、License）；
  - 纯 SVG 机械流水线架构图 + `beta.7` 实机新版 5 层看板浅/深高清截图 + 「单兵 AI vs 软件工厂」真实数据对照表；
  - 开源裂变飞轮：提供可一键复制的 **`Built with Agent Factory`** 徽章片段 + Star History 曲线 + 贡献者墙。

### 3.4 `G4` · 工厂公开仓高转化体检沉淀（`scripts/repo-check.py` + 独立清单文档）
- 扩充 `scripts/repo-check.py`（仅对公开仓生效，内部仓零打扰）：核查 README 前 30 行定位与可复制安装/试玩命令、视觉演示图/视频与 ASCII 路径、社区健康模板（`.github/ISSUE_TEMPLATE/`、`PULL_REQUEST_TEMPLATE.md`、`CONTRIBUTING.md`、`SECURITY.md`）、GitHub Topics/Discussions/Social Preview 建议项（默认出 `建议` 级，支持 `.factory/repo-ok` 豁免）。
- 在 `references/` 新增独立公开仓增长与可见度清单（放主桶 38,000 B 之外、单独限长 `≤ 3,200` B），供所有工厂公开项目直接复用。

---

## 4. 第二批详细蓝图（`0.12.0` 正式版后紧接：机械线稿流水线官网主页 + 外部引爆）

### 4.1 官网主页：视角随滚动沿机械流水线推进（GitHub Pages 静态站点）
- **技术路线**：轻量静态站（VitePress 或 Astro + 纯 SVG/GSAP 滚动驱动引擎，零后端、GitHub Actions 随每次发版自动部署到 GitHub Pages，填入仓库 `Homepage`），严格遵守滚动动画生命周期清理与 `prefers-reduced-motion` 无障碍降级。
- **8 个连续机械流水线工位（一条贯通全页的精密导轨串联，支持横向/纵向平滑推进与浅/深切换）**：
  1. **Station 00 · 进料口（Hero）**：1 句需求落入精密进料斗，机械分拣闸开启，顶部常驻一键复制 `npx agent-factory` 与 30s Demo。
  2. **Station 01 · 图纸拆分台（Plan & DAG Split）**：线稿机械尺规把需求展开成多条平行导轨（演示 `fac split --graph` 零重叠最大并行）。
  3. **Station 02 · 多工位并行车间（Parallel Assembly & Dual-Track UI）**：最强模型专业设计台（冻结 `tokens` 与交互规范）+ 多条机械臂在隔离工作树里同步施工（动态防限流、自动换家）。
  4. **Station 03 · 独立质检龙门（Cross-Model Review / Accept / Fulltest）**：另一家模型驱动激光游标卡尺与视觉测量仪；不达标工件被分拣挡板精准弹回返工导轨，通过亮质检绿灯放行。
  5. **Station 04 · 增量 CI 扫描通道（Incremental CI）**：激光束只扫变更关联零件，旁侧实时刻度对照全量 vs 增量耗时。
  6. **Station 05 · 自动合批压机（Batch Land & Auto-Release）**：多条支线汇入主线压机，一次合批自动发版。
  7. **Station 06 · 24/7 中控巡检与实时五层看板（Zero-Session Patrol + Live Board）**：单实例跨项目巡检仪表盘 + **直接可点击交互的真实 5 层看板在线 Demo**（复用 `fac board` 自包含静态页与脱敏实测样本，访客免装即可切换时间窗/版本对比/健康分）+ 脱敏自动提 Issue 回路。
  8. **Station 07 · 出货台（CTA）**：30 秒本地试玩命令、一键安装、`Built with Agent Factory` 徽章与 GitHub Star 入口。
- **配套中英双语文档站**：承接 Google / Bing 长尾搜索（快速上手、架构原理、单 Agent vs 工厂对比、安全与脱敏白皮书）。

### 4.2 外部冷启动首发包（Launch Kit）
- 针对不同社区语境编写零水分实测首发稿：Show HN、Reddit（`r/ClaudeAI`、`r/LocalLLaMA`、`r/vibecoding`）、X（配 25 秒机械流水线演示视频 Thread）、V2EX、掘金、少数派；
- 提交收录至 `awesome-claude-code`、`awesome-ai-agents`、Agent Skills 目录等高流量导航榜。
