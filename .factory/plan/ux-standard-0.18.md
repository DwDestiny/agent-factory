# 0.18 体验标准单一真源（Wave 0-B）

> 2026-12-16 定稿 · 本单只沉淀标准，不跑分、不接线；与 Wave 0-A `scripts/ui/ux.py` 地盘正交，Wave 2 合流接线。

## 1. 背景：为何多版过单件验收 + `fac ui gate` 后，交工一对抗审仍爆大量体验/假通问题

六处断层：

1. **标尺分散**：验收、对抗审、成品终验各用各的字面，同一问题三处定义不一。
2. **目标脱链**：界面好看但不服务泳道图目标，装饰与解释成噪音。
3. **文案漂移**：术语一词多义、工程黑话 leaked 到终端屏，全站未同步改词。
4. **边界缺态**：6 态（正常/空态/加载/出错/超长大数据/窄屏）缺出路，不可逆动作无二次确认。
5. **视觉幻觉**：仅凭 DOM 文本断言通过，未真实截屏、未程序化实测。
6. **假通**：提示“已…”但未核真实请求与刷新持久，跨页数值/状态灯自相矛盾。

## 2. 一根主轴

泳道图目标 → 系统 × 角色 × 动作 × 交接 → 页面入口 → 功能地图。一切 UI、UX 与文案必须服务泳道图目标，脱离目标的装饰与解释均为噪音。

## 3. 三环节递进闭环

| 环节 | 时机 | 产物 | 审什么 | 不重复什么 |
|---|---|---|---|---|
| 1 设计前置 | 设计期 | `.factory/design/<模块>/goal-trace.json` | 目标→交接→入口→验收地图、术语一词一义、6 态文案与出路 | 不审视觉 |
| 2 设计后对抗审查 | 设计完、冻结前端开发前 | `.factory/design/<模块>/ux-review.json`（`stage=design`） | D1–D6 六维 + V1–V10 一票否决 + Q1–Q10 追问 | 不重做 goal-trace |
| 3 交工前成品终验 | 交工前、融入 `fac fulltest` 与 `waterline_active` | `.factory/design/<模块>/ux-review.json`（`stage=product`） | 真可用性、假通、路由可达、实网/真库零漂移 | 不重做设计期契约 |

`FAC_UI=no`（纯 CLI/API 项目）：跳过界面冻结闸，仅在交工终验跑精简版 `D1_goal:35 / D2_flow:35 / D3_copy:30`。

## 4. Wave 拆活与字节桶

- Wave 0-A：`scripts/ui/ux.py`（评分器核心，本单地盘正交）。
- Wave 0-B（本单）：`assets/ux-standard/` 四份单一真源 + `assets/commands/factory-ux.md` + `scripts/orphans.py` 扩 watch。
- Wave 1：评分器接入 `fac ui` 二级别名与 `fac fulltest`。
- Wave 2：对抗审/交工终验合流接线。

本单对三个文字桶净增均为 **0 B**：不改 `SKILL.md`、`references/`、`assets/templates/`。`.factory/plan/ux-standard-0.18.md`、`assets/ux-standard/` 与 `assets/commands/factory-ux.md` 均不计入主桶（`SKILL.md`+`references/`+`assets/templates/`）、`plan` 桶（`references/plan/`+`assets/templates/plan/`）和 `trial` 桶，只由 orphans 守卫覆盖。