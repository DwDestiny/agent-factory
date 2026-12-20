# 公开仓库高转化与可见度清单

> 1.0 · 2026-12-19 · 维护：agent-factory（放主桶 38,000 B 外，限长 ≤ 3,200 B）

只用于公开开源仓库（内部仓跳过）。目标是让首次路过的开发者 **30 秒看懂、60 秒跑通、愿意 Star 与安装**。

## 1. 仓库元数据（GitHub About / SEO）
- **About 一句话**：写清「给谁用 + 核心机制 + 差异化关键词」（英文为主优先触达全球搜索）。
- **Topics 填满 20 个**：覆盖核心品类、生态 CLI（如 `claude-code`、`codex`）、技术关键词（如 `git-worktree`、`ci-cd`）。
- **开启 Discussions**：承接 Q&A、Ideas、Show & Tell，不让咨询淹没 Issue 列表。
- **1280×640 Social Preview**：大标题 + 3 步核心示意 + 高对比度，缩成 320px 卡片一眼可读。

## 2. README 首屏转化（前 30 行定生死）
- **双语切换放第 1 行**：英文默认 `README.md` 配 `[English](README.md) | [简体中文](README.zh-CN.md)`；全仓媒体路径纯 ASCII、0 死链、不写死测试项数。
- **浅/深双主题主视觉**：用 `<picture>` + `prefers-color-scheme` 适配双主题，保持克制品牌视觉。
- **可复制的一键安装与 30 秒零密钥试玩**：前 30 行必须给出单行安装命令与免配密钥的本地体验命令（如 `npx <pkg> --demo`）。
- **用证据说话**：放实拍截图 / 实测对比表 / 端到端动态演示，少喊口号。

## 3. 零摩擦安装与发包就绪
- **多通道安装**：支持 `npx` / `brew` / `pip` / 单行脚本，探测主流环境、失败给一句可执行修法。
- **公开包体检**：移除 `"private": true`，补齐 `description`、`keywords`、`homepage`、`bugs`、`license`、`files`，过 `npm pack --dry-run` 与 `fac repo` 必须项 0 报错。

## 4. 社区信任与传播飞轮
- **标准信任件**：`.github/ISSUE_TEMPLATE/`（Bug / 需求 / 安装求助 + `config.yml`）、`.github/PULL_REQUEST_TEMPLATE.md`、`CONTRIBUTING.md`、`SECURITY.md`、`CODE_OF_CONDUCT.md`、`CITATION.cff`。
- **裂变钩子**：提供可一键复制的 `Built with <Project>` 徽章、贡献者墙与双语亮点 Release Notes；达百星后再按需开启 Star History。

## 5. 自动核查
- 公开仓在合入与发版前跑 `fac repo`（`FAC_PUBLIC=on`）核对 `[开源转化]` 建议项；确实不适用的条目写入 `.factory/repo-ok` 注明理由，内部仓 `FAC_PUBLIC=off` 零打扰。
