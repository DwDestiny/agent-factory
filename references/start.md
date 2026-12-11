# 开工

1. 读项目入口文档，跑 `fac init`、`fac resources`、`fac health`。
2. 没有 `.factory/` 就照 `assets/templates/project-rules.md` 建。**先写 `config`**：主线叫什么、CI 哪个工作流、不是 GitHub 的写 `FAC_CHECK` 和 `land` 脚本。闸门接不上这个项目，后面一定会被绕过。再照 `references/integrate.md` 最后一节设好仓库。
3. **对齐目标**。用自己的话写给用户：要解决什么、谁用、退出标准（能判真假）、主线是哪几步、要用户拍板什么。没对齐不派活。
4. **资源**：缺钱、账号、机器、授权的，照 `assets/templates/resource-request.md` 一次问清，免得做到一半卡住。都够就直接开工。
5. **先建验收手段**：第一件活是 `fac verifier <引擎>`，派工人建项目的验收 skill 和功能地图。空仓库先做出能启动的最小程序再建。它跑不通，不谈并行。
6. **先串后并**：第一件活从头走到合并，走通了再开第二条。

接手老项目：先看主线绿不绿、有哪些没合的分支、台账里有什么；没合的分支先收口，再开新活。
