# 做一个功能

1. **问该不该做**（原则 1）。三问答不出，先找用户对齐。
2. **定形状**。容易改的直接写；难回头的过第二道审查（见下）。
3. **写约定**：`assets/templates/contract.md`，写死用户场景、验收入口、停止线。
4. **拆活入队**：照 `fac split` 的七步和尺度线，整波写好任务书（派工照 `references/dispatch.md`）。
5. **工人先交复述**：要解决什么、怎么判定做完。对不上就叫停。
6. **作者交了，验收和评审同时派**。验收照 `references/acceptance.md`、模板 `assets/templates/brief-acceptance.md`，报“跑通”附地图走了几行。评审照 `assets/templates/brief-review.md`。
7. 两边的问题合成一张单退给作者，一次改完；都过了就合（`references/integrate.md`）。

## 第二道审查：做法对吗
防代码每行都对、搭法错了。**难回头的才做**：数据格式、对外接口、权限、拆成几个包几个服务、公开哪些名字；还有新项目的第一版骨架。

1. 两家各做一个能跑的原型或接口骨架，写清取舍，不审空谈。
2. 照 `assets/templates/brief-design.md` 派没参与的那家，角色写 审查。
3. 作者任务书写“方案审：<活名>”，不过审派不出去。
4. 取舍和理由记进项目的架构文档。

有“新做”的页：先照 `assets/ui/polish.md` 出界面定稿，后端照 Mock 契约写。
