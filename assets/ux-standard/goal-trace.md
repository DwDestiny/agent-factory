# 环节 1 契约：goal-trace.json

> 从业务图抽出 `.factory/design/<模块>/goal-trace.json`，作为一切设计与验收的根。

## 1. 来源与抽取顺序

1. 有业务图 `map.md` → 从泳道图目标开始；跳过则取 `goal.md`。
2. 目标 → 系统 × 角色 × 动作 × 交接（输入/输出）。
3. 交接 → 页面入口 `entry_pages`。
4. 入口 → 验收地图 `feature_maps`。
5. 全程维护术语表 `glossary`（一词一义）。

字段详情与最小合法 JSON 见 `review-schema.md`。`goal-trace.json` v1 只认 `v`/`module`/`source`/`goals`/`glossary` 等字段，6 态清单写在同目录 `states.md`（正常/空态/加载/出错/超长大数据/≤430px 窄屏 6 态），不是 `goal-trace.json` 的字段。

## 2. 设计前置 5 项必出清清单

1. **角色与多入口覆盖**：桌面/移动端/命令行与图形客户端，每角色至少一个入口，不漏入口。
2. **不可逆动作与终态只读**：人工二次确认 + 终态锁只读边界，写清谁可撤回、撤回窗口。
3. **6 态真实文案与出路**：正常/空态/加载/出错/超长大数据/≤430px 窄屏，每态有真实文案与下一步出路，不用占位符，落在同目录 `states.md`。
4. **核心作业区宽屏实宽保护与空项折叠**：核心编辑/作业区在宽屏保持实宽，大量空项折叠汇总，不被三面侧栏挤窄。
5. **host-extend 宿主一致性约束**：首页/二级页/弹窗/独立授权页与宿主同框对齐；深色模式官方 Logo 保原色；宿主提供的导航/权限/会话复用，不另起炉灶。

## 3. 完成判定

- `goal-trace.json` 通过 `validate-trace`（`python3 "$UX_PY" validate-trace .factory/design/<模块>/goal-trace.json --root .`）。
- 术语表无一词多义；同目录 `states.md` 的 6 态文案与出路齐全。
- 5 项必出清清单逐条有证据，缺一则不进入环节 2。
- 本期目标是否漏项由 `ux-review.json` 的 `goals_missing == []` 判定（不在 `goal-trace.json` 里）。
