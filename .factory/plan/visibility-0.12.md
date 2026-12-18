# 0.12 仓库可见度、搜索曝光与旗舰级双语 README 增长方案

> v0.1 · 2026-12-18 · 维护：主控（版本归属与需求评审见 `.factory/versions.md`）

## 1. 目标与核心判断

本方案排在 `0.12.0-beta.8`（紧接 `0.12` 全部核心能力落地、`0.12.0` 正式大版本发布之前），目标包含两层：

1. **先把 `agent-factory` 自己的 GitHub 搜索曝光、首屏转化率与开源分享传播度拉满**：拿 `0.12` 真实跑出的新一代看板截图、多引擎并行运转演示、增量 CI 省时与多账号防限流实测数据说话，零画饼。
2. **把“仓库可见度工程”沉淀为工厂通用能力**：接入 `fac repo` 公开仓库体检与独立指南，让后续用工厂开发的每一个开源项目天生自带高搜索曝光与高转化 README。

---

## 2. 为什么仓库搜不到、点进来留不住（四类根因）

| 环节 | 现状短板 | 影响 |
|---|---|---|
| **GitHub 搜索召回** | About 描述信息密度偏低、GitHub Topics 未填满高搜索量英文/生态热词、缺中英精准场景关键词覆盖 | 开发者在 GitHub / Google 搜 `multi-agent coding`、`claude code orchestrator`、`parallel coding agents` 时排不到前列 |
| **外链分享点击率** | 缺少定制 1280×640 Social Preview（OpenGraph 卡片） | 链接发到微信、飞书、X、Reddit、Hacker News、V2EX 时只露一张灰白默认文字卡，点击率低 |
| **3 秒首屏转化** | 现有 `README.md` / `README.en.md` 偏文字说明，缺少浅/深自适应主视觉、真实看板/流水线动态演示，以及“单兵 AI vs 软件工厂”量化对比 | 访客 5 秒内看不出与普通单 Agent 工具的代差，直接关页不点 Star |
| **社区信任与贡献摩擦** | 缺少结构化 `.github/ISSUE_TEMPLATE/` 表单、`PULL_REQUEST_TEMPLATE.md` 与中英双语 Release 模板 | 外部贡献者提问题/提 PR 门槛高，GitHub 仓库健康度与活跃信号未吃满 |

---

## 3. 三大工程模块设计（`VIS1`～`VIS3`）

### 3.1 `VIS1` · 旗舰级中英双语 README 重构（主控亲自设计，结合 `beautify-github-readme` 与 `crafting-effective-readmes`）

严格保留既有自检硬红线（`text.sh`）：**① 图片 URL 全 ASCII 无中文；② `README.md` 与 `README.en.md` 前 30 行内必含可直接复制的 `npx ` 安装命令；③ 中英文 100% 同步对齐。**

#### 黄金转化结构（控制总篇幅精炼、3 秒抓眼球、30 秒懂价值、3 分钟跑通）
1. **3 秒首屏（Hero + 定位 + 一键安装）**：
   - 浅/深色自适应主视觉（`<picture>` + `prefers-color-scheme`，存 `assets/images/`，纯 ASCII 路径）；
   - 一句话直击痛点的中英双语副标题（不是抽象口号，直接说清“把你的多款编程 Agent CLI 编排成全天候并行软件工厂：主幕僚拆活 + 跨厂独立审查验收 + 增量 CI + 常驻调度”）；
   - 精简核心徽章行（Latest Release、Dual-Platform CI、License MIT、Stars、支持主流编程 CLI）；
   - **第 20 行内给出复制即跑的 `npx` 安装与首跑命令**（满足 30 行自检硬约束）。
2. **30 秒看穿代差（视觉演示 + 真实对比）**：
   - **架构流图（纯 SVG，浅/深自适应）**：展示「需求 → 方案/专业设计团队冻结 → DAG 最大并行派工 → 独立审查/验收/完整测试硬闸 → 增量 CI → 自动合 PR → 新一代看板复盘」全闭环；
   - **真实界面实拍**：直接嵌入 `0.12.0-beta.6` 实机跑出的新一代五层交互看板高清截图（桌面 + 深色模式）与真实多活并行终端动图/录屏；
   - **“单兵用 AI 写代码 vs 软件工厂”实测对照表**：列出真实维度（并行吞吐、独立换家验收防自嗨、增量 CI 耗时、单件成本与防限流、全链路复盘数据），只写已验证过的真实机制与实测结论。
3. **核心能力分块（按用户真正关心的问题组织，不按内部模块名罗列）**：
   - 多引擎并行与动态防限流调度；
   - 质量硬闸（独立审验 + 完整测试四维核验 + 散文规范机械化拦截）；
   - 专业设计子代理双轨 UI 引擎 + 最大并行 DAG 解耦工具；
   - 新一代五层交互看板与一键版本复盘（`fac report` / `fac board`）。
4. **3 分钟上手 + 清晰站内导航 + 贡献者墙**：
   - 三步上手命令块（装 → 登记工人 → 开第一件活）；
   - 精简文档索引表（指向核心指南与示例）；
   - 保留并美化现有贡献者墙与 Star 引导。

### 3.2 `VIS2` · GitHub 搜索 SEO、社交卡片与社区健康度满配

1. **GitHub Metadata 与 Topics SEO 矩阵**（通过 `gh repo edit` 落地并同步写进指南）：
   - **英文为主 + 兼顾中文的 About Description**（控制在 160～220 字符，塞满高搜索权重核心词，无废话）；
   - **20 个满配 GitHub Topics**（优先选用 GitHub 真实高浏览量标准标签）：
     `agent-factory`、`multi-agent`、`coding-agent`、`ai-coding`、`claude-code`、`codex`、`opencode`、`autonomous-agents`、`software-engineering`、`developer-tools`、`workflow-automation`、`parallel-execution`、`ci-cd`、`code-review`、`automated-testing`、`llm-agents`、`cli`、`devops`、`agent-orchestration`、`ai-engineering`；
   - **Homepage 链接**指向精选文档或 Release 首页。
2. **1280×640 定制 Social Preview OpenGraph 卡片**（存 `assets/images/social-preview.png`）：
   - 干净高对比的浅/深工程视觉：产品名 + 10 字以内核心价值 + 3 个硬核数字/特性标签 + 清晰构图，保证缩成微信/X 小图依然一眼可读；由维护者在 GitHub Settings → Social Preview 上传生效（发版前核验清单记一笔）。
3. **社区健康度 100% 与传播基建**：
   - 新增 `.github/ISSUE_TEMPLATE/`（Bug 反馈 YAML 表单、功能建议 YAML 表单、`config.yml`）；
   - 新增 `.github/PULL_REQUEST_TEMPLATE.md`（附自检、证据与中英文 README 核对项）；
   - 核齐 `CONTRIBUTING.md`、`SECURITY.md`、`CODE_OF_CONDUCT.md`（若公开仓库缺失则补全，并同步放进 `text.sh:110` 根目录白名单核对，确保不破根目录自检）；
   - 规范 `scripts/release` 发版附带的中英双语 Release Notes 模板（含亮点截图、升级命令、致谢贡献者与全量变更链接），让每一次 Release 成为天然的动态曝光触点。

### 3.3 `VIS3` · 开源可见度体检沉淀进工厂（`fac repo` 复用能力）

把经验升级成对所有开源项目生效的机器体检，而不是一次性装修：

1. **扩充 `scripts/repo-check.py`（仅在公开仓库 `public=True` 时生效，内部仓库不打扰）**：
   - **README 转化检查**：前 30 行是否有一眼看懂的定位句与可复制安装/启动命令；是否包含至少 1 张真实示意图/架构图/截图（非死链且 URL 无中文）；是否有特性对照或快速上手章节；
   - **社区基建检查**：是否具备 `.github/ISSUE_TEMPLATE/` 与 `PULL_REQUEST_TEMPLATE.md`、`CHANGELOG`、`LICENSE`；
   - **可见度提示项**：提示检查 GitHub About、Topics（建议 ≥ 8 个）、Social Preview（1280×640）与双语版本（默认出 `建议` 级，绝不误拦老项目正常合并，支持 `.factory/repo-ok` 按需豁免）。
2. **独立开源可见度清单文档**：
   - 在 `references/` 下新增独立文档（不计入主桶 38,000 B 预算，与 `trial.md` / `issue.md` 同口径由 `text.sh` 单独控制字节上限 `≤ 3,200` B），沉淀 Topics 选词法、首屏转化结构、Social Preview 尺寸与首发发布清单（GitHub Releases / 社区分享规范），供所有公开项目复用。

---

## 4. 分期拆活与验收门槛（`0.12.0-beta.8`）

| 施工件 | 主要地盘 | 核心交付 | 独立验收硬门禁 |
|---|---|---|---|
| **`VIS1` 旗舰级中英双语 README 重构** | `README.md`、`README.en.md`、`assets/images/`（纯 ASCII 新视觉资产） | 主控亲定结构与视觉基准，落地浅/深自适应 Hero、真实看板截图、SVG 架构流图、单兵 vs 工厂对照表与双语同步 | `text.sh` 全绿（前 30 行含 `npx `、图片 URL 全 ASCII、0 死链）；`fac repo` 0 必须项；浅/深双主题下浏览器核验视觉清晰无破图；中英文核心信息 100% 对齐 |
| **`VIS2` GitHub SEO、Social Preview 与社区模板** | `.github/ISSUE_TEMPLATE/`、`.github/PULL_REQUEST_TEMPLATE.md`、`assets/images/social-preview.png`、`scripts/release`（双语 Release 模板） | 社区表单满配、1280×640 Social Preview 成图、双语 Release Notes 模板；并通过 `gh repo edit` 落盘本仓 About 描述与 20 个高搜 Topics | `.github` 表单 YAML 语法有效；Social Preview 精确 `1280×640` 且缩略可读；`gh repo view` 核对 Topics 与 About 已生效；`text.sh` / `repo.sh` 全绿 |
| **`VIS3` 工厂公开仓可见度体检沉淀** | `scripts/repo-check.py`、新增可见度参考指南、`scripts/selfcheck/repo.sh`、`scripts/selfcheck/text.sh` | `fac repo` 公开仓可见度体检项 + 独立可见度清单文档（独立预算不占主桶 38,000 B）+ 正/负向自检用例 | 缺图/缺社区模板/缺安装命令的公开假仓出明确 `建议`，内部仓（`FAC_PUBLIC=off`）零打扰；主桶严格 `≤ 38,000` B，`orphans.py` 0 孤儿 |
