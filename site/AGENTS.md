# site/（L2）

> 2026-12-26 · 维护：主控 · GitHub Pages 零构建静态官网与双语文档站

## 职责与目录地图

| 路径 | 放什么 |
|---|---|
| `index.html` | 精密钟表等距机械官网首页：纯纸/石墨画布、跨视口连续双轨传送带与行进夹具小车、工位间机械交接桥、8 工位（`00`–`07` + `08` 快速上手）与 `file://` 零构建兼容 |
| `demo-board-en.html`、`demo-board-zh.html`、`demo-board.html` | 100% 脱敏可交互五层软件工厂复盘看板（纯英文与纯简体中文独立隔离页，随首页语言切换原子联动；以 `data-skip-iframe="1"` 引入 `js/analytics.js`，被首页嵌入时不重复计数） |
| `docs/index.html` | 中英纯隔离双语文档中心（30 秒快速上手、「1 项目 = 1 主控会话」新手引导卡 `.session-guide`、架构与十条原则、单兵 AI vs 软件工厂对照、安全与失败关闭脱敏白皮书） |
| `styles/tokens.css` | 浅色档案纸（`#FAFAFA`）与深色石墨（`#0B0B0B`）色彩/字体/线宽、Anatomy 等距表面令牌与全局传送带轨道令牌 |
| `styles/main.css` | 52px 顶栏、左侧目录与主轴读数、跨视口双轨传送脊线、行进夹具小车、工位交接桥、移动端吸顶微传送带与 `prefers-reduced-motion` 无障碍样式 |
| `js/figures-data.js` | 7 幅真 3D 投影瑞士精密机械线稿 SVG 图版数据（`fig0` 总装台、`fig1`–`fig6` 六道硬闸工位，含运动学基准坐标） |
| `js/motion.js` | 60fps 精密运动学引擎（可拖拽表冠、4 Hz 摆轮、`[E]` 爆炸拆解、各工位实操触发）与跨视口连续传送带/行进工件载体/交接桥/移动端微轨道联动引擎（带完整 `destroy()`） |
| `js/i18n.js` | 100% 纯英文与纯简体中文双语文案表（EN 模式下 DOM 零 CJK 字符），覆盖工位、交接桥、行进小车与移动端状态标签 |
| `js/app.js` | 首页主控制器：SVG 挂载、EN/ZH 切换与看板 iframe 原子切换、浅/深主题 `postMessage` 联动、键盘快捷键（`S`/`E`/`B`/`O`/`Q`/`R`/`Space`）与一键复制、命令框横向滚动提示（`syncCodeOverflow()`，`AF_app.destroy()` 清理） |
| `js/analytics.js` | Cloudflare Web Analytics 零 Cookie 入口（经典脚本，`defer` 引入）：内置公开 Cloudflare beacon（`CF_PUBLIC_BEACON`），默认仅在官方站域名 `dwdestiny.github.io` 生效；可用 `window.AF_ANALYTICS_CF_TOKEN` 覆盖为合法 32 位 hex，或设为空/关闭/非法值彻底关闭（不回落内置 beacon）；同时要求公网 http(s)、未开 DNT/GPC、不在 `data-skip-iframe="1"` 的 iframe 里，且有防重复注入；其余情况零网络请求、零控制台报错 |
| `assets/` | `favicon.svg` 与 `social-preview.png`（1200×630、1.91:1 社媒卡，供 GitHub Pages `og:image`，与 `assets/images/social-preview.png` 是同一份；改版升 `?v=` 并用 headless Chrome 重渲染） |

## 约束
- 纯静态零构建：全部脚本采用经典 `<script src="...">`（无 `type="module"`），`file://` 与 GitHub Pages 均可直接运行，不进 `package.json` `files`。
- 语言纯度：默认英文模式（EN）渲染 DOM 严格零 CJK 字符；切换中英文时文案、交接桥、文档链接与五层看板 iframe 同步原子切换。
- 严格脱敏：严禁出现任何私有机器名、IP、真实账号、公司/业务项目名或本地绝对路径（`python3 scripts/sanitize.py` 必过）。
- 动效规范：所有滚动/尺寸监听均带 `destroy()` 清理；开启 `prefers-reduced-motion: reduce` 时静止呈现终帧状态且无突兀位移。
