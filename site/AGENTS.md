# site/（L2）

> 2026-12-20 · 维护：主控 · GitHub Pages 零构建静态官网与双语文档站

## 职责与目录地图

| 路径 | 放什么 |
|---|---|
| `index.html` | 8 工位滚动驱动极简机械线稿流水线首页（英文默认，一键切简体中文与浅/深主题） |
| `demo-board.html` | 真实 `scripts/board.py` + `board_ui.py` 产出的 100% 脱敏可交互 5 层看板静态页（Station 06 内嵌） |
| `docs/index.html` | 中英双语文档中心（快速上手、架构与十条原则、单兵 AI vs 软件工厂对照、安全与脱敏白皮书） |
| `styles/tokens.css` | 浅色工程图纸（`#FAF9F5`）与深色石墨图纸（`#0D1117`）色彩/字体/线宽令牌（95% 线条留白 + 5% 克制撞色） |
| `styles/main.css` | 顶栏工程标题栏、连续精度导轨、8 工位双栏排版、移动端响应与 `prefers-reduced-motion` 无障碍样式 |
| `js/motion-engine.js` | 纯函数 `render(progress)` 动效内核、`pathLength=1` 自绘器与可销毁滚动驱动器 |
| `js/stations.js` | 8 个独立精密机械线稿 SVG 工位构造器与运动学渲染（`S00`～`S07`） |
| `js/i18n.js` | 完整英/中双语文案表与 `?lang=zh/en` 实时切换 |
| `js/app.js` | 主题、语言、一键复制、工位跳转与内嵌看板 `postMessage` 主题联动 |
| `assets/` | `favicon.svg` 与 `social-preview.png`（供 GitHub Pages `og:image`） |

## 约束
- 纯静态零构建：直接由 `.github/workflows/pages.yml` 部署至 GitHub Pages，不进 `package.json` `files`（不增 npm 包体积）。
- 严格脱敏：严禁出现任何私有机器名、IP、真实账号、公司/业务项目名或本地绝对路径。
- 动效规范：所有滚动监听均带 `destroy()` 清理；开启 `prefers-reduced-motion: reduce` 时静止呈现完整终帧（`progress=1`）。
