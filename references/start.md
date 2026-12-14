# 开工

1. 读项目入口文档，跑 `fac init`、`fac resources`、`fac health`。
2. 没有 `.factory/` 就照 `assets/templates/project-rules.md` 建，**先写 `config`**：闸门接不上，后面一定会被绕过。再照 `references/integrate.md` 最后一节设好仓库。
3. **过第一道审查**（见下）。
4. **资源**：缺钱、账号、机器、授权的，照 `assets/templates/resource-request.md` 一次问清；要发布的，现在就走到发布平台最后一步前。
5. **排版本**：不是一个小功能的就排，照 `assets/templates/plan/versions.md`，样子见 `assets/examples/versions.md`。
6. **先建验收手段**：第一件活是 `fac verifier <引擎>`。空仓库先做能启动的最小程序。
7. **先串后并**：第一件活从头走到合并，走通了再开第二条。

## 第一道审查：清楚了吗
防的是：干了很久，做出来不是用户要的。新项目、换方向、开一批新活时做；单个小活不用。

有 `.factory/plan/` 的，`goal.md` 从里面抄，问过的不重问。

1. 读完用户说过的话，照 `assets/templates/goal.md` 写 `.factory/goal.md`（样子见 `assets/examples/goal.md`）。
2. 问法照 `references/plan/rules.md` 第 2 条。
3. 照模板的三节戳它：**走一遍**，写不下去的地方就是没想清楚；**走歪一遍**，会出坏结果，先改设计；**换家复述**，讲得不一样的地方就是没写清楚。
4. **过关**：复述对得上，用户点了头，`fac goal` 通过。

接手老项目：先看主线绿不绿、有哪些没合的分支、台账里有什么；没合的分支先收口，再开新活。
