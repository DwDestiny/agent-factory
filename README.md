<p align="center"><b>简体中文</b> · <a href="README.en.md">English</a></p>

<img src="assets/images/hero.webp" alt="智能体工厂：从一个想法到上线。先想清楚，造出来，验过再发" width="100%">

<p align="center">
  <a href="#安装"><img src="https://img.shields.io/badge/npx-%E4%B8%80%E9%94%AE%E5%AE%89%E8%A3%85-CB3837?logo=npm&logoColor=white" alt="npx 一键安装"></a>
  <a href="https://github.com/DwDestiny/agent-factory/releases"><img src="https://img.shields.io/github/v/release/DwDestiny/agent-factory?color=1F2A44&label=%E7%89%88%E6%9C%AC" alt="版本"></a>
  <a href="https://github.com/DwDestiny/agent-factory/actions/workflows/check.yml"><img src="https://github.com/DwDestiny/agent-factory/actions/workflows/check.yml/badge.svg" alt="自检"></a>
  <img src="https://img.shields.io/badge/license-MIT-1F2A44" alt="MIT 许可">
  <img src="https://img.shields.io/badge/%E5%B9%B3%E5%8F%B0-Linux%20%7C%20macOS-E8502E" alt="平台：Linux / macOS">
</p>

**智能体工厂是一个 AI 编程 skill，把一个想法一路做到上线。Claude Code、Codex、Antigravity 都能当主管，都实测过。**

它不只是写代码。先陪你把业务想清楚、把方案定下来、排好版本；再带着 AI 编程工具一版一版做：先跑 `fac start` 把开工几步过一遍，然后一家写、另一家真用一遍（只装一家就用同家新开的会话来验，回执标“同家验收”），验过才合；每版发之前，还让一群“挑剔用户”把成品走一遍。

- **全链路**：定义业务 → 梳理业务 → 方案设计 → 排版本 → 开发验收 → 发版前体验 → 发版，每步一条命令，想从哪步开始都行。
- **省额度**：主管只动嘴，写代码的是便宜的模型。4 个项目并行跑了一整夜，Claude Code 周额度（Max 100 美元档）只用掉 7%。
- **规矩写进脚本**：没验过、没体验过、没审过的，合不进去，也发不出去。

**一条命令装好：**

```bash
npx skills add DwDestiny/agent-factory -g
```

然后在你的项目里打开 Claude Code，说：**“开工厂。我想做一个……”**（用 Codex、Antigravity 的看[这里](#codex-和-antigravity)）

[它解决什么](#它解决什么问题) · [全链路](#一条龙从想法到上线) · [省额度](#贵的模型动嘴便宜的模型动手) · [开发怎么干](#开发这一段怎么干) · [发版前体验](#每一版发之前先让挑剔的用户走一遍) · [安装](#安装) · [命令](#常用命令) · [贡献者墙](#贡献者墙)

## 它解决什么问题

<img src="assets/images/pain.webp" alt="四格漫画：想法没理清，就开写；说做完了，一用就坏；件件都验过，合起来没法用；额度烧光，活还没干完" width="100%">

让一个 AI 写代码不难。难的是：想法还没理清它就开写，写完说“做完了”一用就坏，每件都验过合起来却没法用，最贵的模型干粗活，额度两天就见底。

这四件事我们自己全踩过。这套规矩，就是从几个真实项目、几百次派工里一条条磨出来的。

## 一条龙：从想法到上线

<img src="assets/images/chain.webp" alt="全链路流水线：定义业务、梳理业务、方案设计、排版本、开发验收、发版前体验、发版，发完回到排版本做下一版" width="100%">

想清楚了就直接开工；没想清楚，它陪你从头走。**每步一条命令，从哪步开始都行，想跳就跳**：

| 步骤 | 在 Claude Code 里打 | 做完你手里有什么 |
|---|---|---|
| 定义业务 | `/factory-define` | 一页纸：办成什么事、怎么算成、不做什么 |
| 必要性分析（可选） | `/factory-worth` | 挣谁的钱、账算不算得通、竞品缺什么，值不值得做 |
| 梳理业务 | `/factory-map` | 一套业务图：角色、泳道图、每个人的 SOP，拿真实场景走过 |
| 方案设计 | `/factory-design` | 功能、系统、页面、架构，拆好的施工单，排好的版本 |
| **开发** | `/factory` | 先 `fac start`，过了一版一版做；能换家就换家验，只有一家用同家新会话验 |
| 发版前体验 | `/factory-trial` | 扮成各种用户走一遍成品，出问题清单，修完再发 |

- 公司定了要做的，不用分析值不值得；自己的项目，建议先算算账。
- 前几步每步都有模板和过关标准，你点头了才进下一步。版本规划例外：排好告诉你一声，**不用等你点头**，你没意见就照着做。
- **需求一进来，先回到排版本**：issue、你临时提的、业务方要的，先对照目标和定过的规矩全局评审一遍；动产品方向、边界、放松监督、动你的东西的，先用大白话跟你对齐，你的原话记进评审表，才定结论（采纳、改了再用、不采纳、以后），再拆活。排过版本的项目，任务书点了没评审过的 issue 编号，`fac run` 不派；`fac health` 报还有哪几条没评审。
- 一句话说得清的小功能，不走这些，直接开发。

## 贵的模型动嘴，便宜的模型动手

<img src="assets/images/quota.webp" alt="一个拿喇叭的 Claude 机器人在台上指挥，五个便宜的机器人在下面写代码、验收、审查；油表显示周额度只用掉 7%" width="100%">

Claude Code 当主管：想清楚、派活、看证据、拍板合并，**不亲手写代码**。最费量的写代码、跑测试、真用一遍、挑毛病，交给 Devin、ZCode（GLM）、Pi、Antigravity、Codex 这些工人，花的是它们自己的额度。

| 谁 | 干什么 | 花谁的额度 |
|---|---|---|
| Claude Code（贵） | 理业务、定目标、派工、看证据、拍板 | Claude 订阅 |
| Devin、ZCode、Pi、Antigravity、Codex | 写代码、换人验收、审查 | 各自的额度 |

**实测**：用的是 Claude Code 的 Max 订阅（100 美元一个月），4 个项目并行跑了一整夜，周额度只用掉 7%。主管只看结论和证据，不读整份代码，所以项目再多，它的消耗也涨得慢。

## 开发这一段怎么干

<img src="assets/images/flow.webp" alt="流水线：定目标、派工、换人验收、过闸合并、长记性；没过就退回派工" width="100%">

1. **定目标**：先问这个功能该不该做，再写清怎样算做完（走过前几步的，直接从方案里抄）。
2. **派工**：你的 Claude Code（或 Codex、Antigravity）当主管，不写代码，只派活。
3. **换人验收**：换一家没写过这份代码的 AI，像用户一样真用一遍，留下证据；有第二家能用的照旧必须换家，第二家在歇就等它，真只有一家用同家新开的会话验（标“同家验收”）；风险是数据、权限、钱、对外接口的要用户原话才合。
4. **过闸合并**：脚本把关。没验过、主线坏了、分支叠着，都合不进去。
5. **长记性**：同样的错出现两次，就做成自动检查。

你只管三件事：定方向、定边界、定花不花钱。

## 每一版发之前，先让挑剔的用户走一遍

<img src="assets/images/trial.webp" alt="几个扮成不同用户的机器人在试用成品：拿手机的、赶时间的、不看说明的、想钻空子的；把问题贴到问题清单上，分这版修、以后修、要你定、不修" width="100%">

每件活都验过，合到一起给真人用，还是可能处处别扭。所以每一版发之前，做一次**发版前体验**（`/factory-trial`）：

1. 每个角色扮两三种人，比如不看说明的、赶时间的、只用手机的、想钻空子的，拿着成品从头办一遍事。
2. 界面、逻辑、缺的功能、交互上的毛病，汇成一张清单，分成这版修、以后修、要你定、核实过不修。
3. 清单先告诉你，然后修、再验、再发。该修的没复验完，`fac trial` 不过，发版也放不出去。

我们在一个真实项目上这么做过一次：五类用户加一家看架构，找出三十多条，大多是测试全绿也看不出来的。

## 三道审查，防的是白干

做得再快，方向错了也是白干。所以在三个最难回头的地方，各停一下：

| 什么时候 | 问什么 | 怎样算过 |
|---|---|---|
| **开工前** | 清楚了吗？给谁用、怎么走一遍、怎么算成 | 没有靠猜的地方，你点了头 |
| **动手前** | 做法对吗？能更简单吗、以后好改吗、量大了垮不垮 | 没参与的那家 AI 判 YES。只审难回头的设计 |
| **发布前** | 拿得出手吗？目录乱不乱、装不装得上、有没有漏出内部的东西 | 脚本体检过，再派一家 AI 扮成第一次听说它的人，从安装用到底 |

审查都照同一份守则：先看做没做对题，再看会不会出事，最后才看写得好不好。有一条要紧的就是 **NO**，没有就是 **YES**，不许说“基本可以”。

想让别的审查机器人也这么审，把 [references/review.md](references/review.md) 整份交给它就行，不装工厂也能用。比如 Claude 的代码审查，复制成仓库根目录的 `REVIEW.md`。

小活不用走这些。你自己也没想清楚的，它会先做个样子给你看。

## 看它拦一次

下面是真跑出来的（跑的时候验收还是 `fac accept` 直接派；现在同一件事是验收任务书头部写好、`fac add <活名>` 放进队列、`fac pump` 等结果，拦人的闸一样）。让 Devin 写一个聚餐算账的小工具，写完想直接合：

```console
$ fac land wt-split 算出每个人付多少 body.md
没有验收回执（改动变过就要重验）。验收任务书写好，fac add 放进队列，另一家来验……
```

**拦住了**。那让写代码的 Devin 自己验行不行？

```console
$ fac accept split-acc devin wt-split
devin 就是作者，换一家验
```

**也不行**。换 Claude 来验：

```console
$ fac accept split-acc claude wt-split
- 主场景：100 3 → 33.34 / 33.33 / 33.33，合计与总额分毫不差
- 手滑用法：人数为 0、金额“一百”、负数、缺参数……全部不放行
- 需求疑问（请你定）：所有错误都只打印同一行用法，不说具体哪里错了。
  你要的是“一句看得懂的话”，这行算不算够？
== 验收 split-acc：VERIFIED（claude 验 devin 写的，1 份证据，_tmp/factory/split-acc/evidence-…）
看过证据再开回执：fac receipt wt-split split-acc
```

最后那条疑问最值钱：测试全绿，它也不会告诉你“用户可能看不懂”。（输出是真的，有删节。）

## 好在哪

| 平时让 AI 写代码 | 用工厂 |
|---|---|
| 想法还没理清，AI 已经写了一堆 | **先理业务、再出方案**，每步你点头才往下走 |
| 全用最贵的模型，额度两天就见底 | **贵的指挥，便宜的干活**，一夜 4 个项目只花周额度的 7% |
| 写的人自己说“做完了” | **换一家 AI 真用一遍**，要有证据 |
| 规矩写在提示词里，忙起来就忘 | **写进脚本**，不合规矩就过不去 |
| 改完重测还是不重测，凭感觉 | 改动变了一个空格，**验收自动作废** |
| 审查越审越多，还说不清能不能合 | **最多两轮，只给 YES 或 NO**；用户中途加了功能，新加的部分从第一轮算 |
| 答应“合并前会测”，后来忘了 | **挂成条件**，没兑现就合不了，或者发不了版 |
| AI 卡住了，你不知道 | 远程每分钟记心跳；改动、输出、提交 20 分钟都没变就**提醒** |
| 查了半天被掐断，什么都没留下 | **查到一条记一条**，断了也在（本机跑的） |
| 写到一半到点或被停 | 先停干净工人，**剩余改动收成 WIP 提交**，交接清单写清下一步 |
| 工人那边模型下架、登录失效、服务器出错 | **自动换一家接着做**，不用你盯着 |
| 验收没过，停下来等你派返工 | **自动返工**：泵把验收、审查的意见合成一份返工任务书，派回作者接着改 |
| 几件活同时改同一个目录，合的时候打架 | **按类型派活**：任务书写类型、地盘、预估，地盘重叠的排队，不设默认宽度硬上限（按机器剩余资源与保留阈值放行） |
| 工人做界面，你说不清想要什么样 | 工人能**生图**先出概念图；`fac ui shots` 把各页各状态截下来量数，进证据包 |
| 做了半天，不是你要的 | **先说清楚再开工**，没说清不派人写 |
| 功能一件件都验过，合起来给人用还是别扭 | 每版发之前**扮成各种用户走一遍**，清单先给你看 |
| 发出去才发现目录乱、装不上 | **发布前体检**，再有人从头装一遍 |
| 合完留一堆分支 | 确认进了主线，**自动清掉** |

## 真的管用吗

先说实话：**流程改动还没有“用前用后”的对比数据**。每次派工和合并都会记下版本，`fac stats` 能直接比，攒够了就放上来。现在能拿出来的是这些：

- **省额度**：4 个项目并行跑了一整夜，Claude Code 的周额度（Max 100 美元档）只用掉 7%。写代码的都是便宜的工人。
- **主管换谁都行**：Codex、Antigravity 当主管都实测走通过。实测能干活的工人有 Devin、ZCode、Pi、Antigravity、Codex 五家。

- **为什么要改**：我们审过自己两个项目连续 8 小时的记录。其中一个项目派了 14 次审查，一次验收都没做。它的自动测试跑了 19 次，8 次是红的。有一件活审了 5 轮，没有大问题之后，又磨了一个半小时。
- **闸门真拦得住**：自检会把每道闸门都试着闯一遍，全过才能合，每次改动都自动重跑。
- **真活走通过**：上面那个算账小工具，从派工、验收到合并，用真的 Devin 和 Claude 跑完了。

## 适合谁

**适合：**
- 想让 AI 一口气做完一个功能，自己不用盯着
- 手上有 AI 编程工具，想让它们分工（一家也能开工；有两家就能换家验收）
- 一个人带好几条线，合并总是打架
- 想让 AI 通宵干活，早上敢看结果
- Claude 额度总不够用，想让便宜的模型多干活
- 只有一个想法，还没想清楚要做成什么样

**不适合：**
- 改个错字、写个一次性脚本：直接让 AI 写更快
- 只有一家 AI：能跑；验收用同家新开的会话，回执标“同家验收”；风险是数据、权限、钱、对外接口的活要你本人点头原话
- 用 Windows 干活：目前支持 Linux 和 macOS

## 安装

**先备好：**

| 要有什么 | 说明 |
|---|---|
| Linux / macOS | Windows 还不支持 |
| 一个当主管的 | [Claude Code](https://claude.com/claude-code)、[Codex](https://developers.openai.com/codex/skills/)、Antigravity CLI 任选一个，都实测过 |
| 一家 AI 编程工具当工人（有两家就能换家验） | [Devin CLI](https://devin.ai)、ZCode CLI、[Pi](https://pi.dev)（要 Node.js 22.19 以上）、Antigravity CLI、Codex CLI、[OpenCode CLI](https://opencode.ai)（免费模型，不用登录，推荐先装它）都实测过；DeepSeek Harness 是照文档接的，还没实测。只装一家也能开工：用同家新开的会话验收并标“同家验收”；第二家只是额度用完在歇就等它，不降级。装好登录以后，`fac agents` 看得到才算接上。没有免费工人时 `fac init`/`fac agents` 会提示装 OpenCode（不用登录，默认模型 `opencode/deepseek-v4.1-flash-free`；数据留存的官方说法是 OpenCode does not store any of your data，不存储你的任何数据；免费模型会突然下架，建议至少两个不同模型的免费工人） |
| Git 2.39、Node.js 18、Python 3 以上 | |
| 项目有个叫 `origin` 的远端 | 每件活从远端主线开分支。纯本地项目建一个本机裸仓库当远端就行 |
| `gh`，装好并登录 | 项目在 GitHub 上才需要 |

没有免费工人时，`fac init` / `fac agents` 会建议先装 OpenCode（一条命令，不用登录，默认模型 `opencode/deepseek-v4.1-flash-free`）：

```bash
curl -fsSL https://opencode.ai/install | bash
```

数据留存的官方说法：OpenCode does not store any of your data（不存储你的任何数据）。免费模型会突然下架，建议至少装两个不同模型的免费工人；第二个模型可在 `~/.config/factory/engines/` 放一个写 `# 同一家：` 和 `# 收费：免费` 的小包装，见 [工人说明](scripts/engines/README.md)。

> [!WARNING]
> **工人会自己执行命令，不再问你**。请在没有重要东西的机器或容器里用，先拿小项目试。

### Claude Code

**1. 装**

```bash
npx skills add DwDestiny/agent-factory -g
```

它会装到 `~/.claude/skills/factory`，看到“装好了”就行。

`/factory-define` 这几条快捷命令，第一次开工时会自动装上，**新开一个会话**才看得到。想现在就装，运行 `~/.claude/skills/factory/fac commands`。

**2. 用**：在你的项目里打开 Claude Code，说：

```text
开工厂。我想做一个……
```

第一次用，它会先把你机器上能用的 AI 工具和机器列出来，你说用哪些。然后跟你对一遍目标，开始干，需要你拍板时会问你。

不想要了，先运行 `~/.claude/skills/factory/fac commands --rm` 拿掉快捷命令，再删掉 `~/.claude/skills/factory`。

### Codex 和 Antigravity

两家当主管都实测走通过，用法一样：新开会话说“开工厂，先梳理业务”，或点名某一步。

**Antigravity**：用上面的 `npx skills add` 装好，在项目里打开 Antigravity，说“开工厂”。

**Codex**：用本仓库安装器时加 `--codex`，安装到 `~/.agents/skills/factory`。以后更新跑 `~/.agents/skills/factory/fac update`。这个目录如果是你自己建的软链接，安装器不动它，到它指向的那份里更新。

```bash
npx github:DwDestiny/agent-factory --codex
```

新开会话说“开工厂，先梳理业务”，或在 CLI 里用 `$factory 梳理业务`。上表各步骤都能直接说名字。Codex 不装 Claude 的斜杠命令。两端共用工厂的机器配置和更新通道。用上面的安装方式时，更新可直接跑 `~/.agents/skills/factory/fac update`。

| 谁干活 | 能做什么 | 在哪里看结果 |
|---|---|---|
| Codex（或 Antigravity）主管 | 定目标、写任务书、选人、核证据 | 在项目里运行 `~/.agents/skills/factory/fac agents`，只列本机候选，不调用模型 |
| [原生子 Agent](https://developers.openai.com/codex/subagents/) | 例如让两个子 Agent 分头只读查安装和测试，等齐后汇总。受当前会话权限和并发额度限制 | 主管会话，不进工厂派工记录 |
| 命令行工人 | 任务书头部写好，`fac add` 放进队列，泵派给工人；每件用不同活名和独立工作树 | `fac health` 看进度，报告在 `_tmp/factory/<活名>/out-<引擎>/` |

只有 Codex 也能规划、调研和分工。多个 Codex 会话或换模型都算同一家。正式验收要在验收任务书头部写另一家、`fac add` 放进队列，主管看过证据才开回执。具体限制见[工人说明](scripts/engines/README.md)。

## 更新

有新版它会自己发现（每天查一次），告诉你，你点头就更新。也可以自己来：

```bash
npx skills update factory -g
```

<details>
<summary><b>想试测试版，或者要出错自动退回？</b></summary>

<br>

换成我们自己的安装方式（已经装过的，先删掉 `~/.claude/skills/factory`）：

```bash
npx github:DwDestiny/agent-factory
```

下面这些只对这种装法有效。更新用 `~/.claude/skills/factory/fac update`；开着调度室时加 `--drain`，等在跑的活做完再换。新版跑不起来会自动退回旧版，你自己改过的文件不会被覆盖。

| 想要 | 怎么做 |
|---|---|
| 先试新功能 | `fac update beta` |
| 换回正式版通道 | `fac update stable` |
| 有新版直接更新，不用问 | 在 `~/.config/factory/config` 加一行 `FAC_AUTO_UPDATE=on` |

</details>

不想让它查新版，在 `~/.config/factory/config` 加一行 `FAC_UPDATE_CHECK=off`。每一版改了什么，看 [CHANGELOG.md](CHANGELOG.md)。

## 常用命令

平时不用自己敲，说“开工厂”主管会替你跑。想自己来，先 `fac start` 过开工流程（`fac init` 建目录），再照 [assets/templates/](assets/templates/) 写任务书，放进 `_tmp/factory/<活名>/brief.md`。“活名”是你给这件活起的名字，“工作树”是 `fac wt` 建的那份代码副本，“回执”是验过以后开的凭据。

在项目目录里运行。下文的 `fac` 指 `~/.claude/skills/factory/fac` 或 `~/.agents/skills/factory/fac`。

| 想做什么 | 命令 |
|---|---|
| 看看现在怎么样 | `fac health`（一屏；`--holds` 展开条件，`--full` 全部细节，`--json` 给脚本） |
| 看工厂现在怎么样（一页网页） | `fac board` 生成 `~/.config/factory/board/index.html`（内置离线多窗口/分项目/版本对比交互）；`fac board --serve` 提供浅/深双主题五层决策看板与同级鉴权 `/api/data`（只监听 127.0.0.1，默认 8790），启动时会说该直接开还是走穿透。远程穿透由用户的智能体选 ssh -L 或已有隧道/反代；出公网先告知用户并必须加 `--key-file <文件>`（一行至少 24 个字符，权限 600），第一次开 `/?k=<钥匙>` 后认 cookie |
| 一键复盘吞吐、返工与工人表现 | `fac report [--all] [--days N|--period day|week|month] [--project <名>] [--ver <版>] [--compare prev|vA..vB] [--md|--json] [--tz local|utc]`（`schema: 2`，与 `fac board` 同源数据口径） |
| 开工流程，一条命令一次一步 | `fac start [--json] [--小活]`；缺什么停在第一步并说怎么过 |
| 建目录，查缺什么 | `fac init` |
| 开一条新分支 | `fac wt <名字>`，建在 `_tmp/wt-<名字>` |
| 派人写 | 任务书开头几行写角色、时限（引擎默认不写，点名要带理由），`fac add <活名>` 放进队列（存在可执行 `.factory/brief-check.sh` 时自动先跑项目级硬检查；`fac run` 是旧写法，敲了也转进队列，退出 64） |
| 等结果，空出位子自动派下一件 | `fac pump`；用 `fac hook install --target both` 装客户端 Stop 钩子，防有活在跑却漏挂监听（`fac hook status` 查状态，`fac hook heartbeat` / `fac hook watchdog` 做主幕僚失联探活） |
| 停掉在跑的本机或远程活 | `fac stop <活名> [--reason <说明>] [--json]`（停整棵进程树、拉回 WIP、标主动停不算环境失败） |
| 初始化远程打工机并做环境体检 | `fac places init <名> [--apply] [--json]` |
| 看活的类型表、怎么拆活与并行度分析 | `fac types`、`fac split [--graph|--check-batch] [--dir <目录>] [--json]`（自动读取项目 `.agents/skills/split-*/SKILL.md` 拆活要点，超 4 KB 提醒先升 `.factory/brief-check.sh`；`--graph`/`--check-batch` 检出环依赖、缺失依赖、热点争抢文件与波次加速比） |
| 几个项目共用机器，按份额轮着派 | 各项目 `fac dispatch join`，再 `fac dispatch on`；`fac dispatch status` 看谁在跑、在排（在等什么）、在等额度（`--full` 全文，`--json` 给脚本）；`fac dispatch report --eff` 看 7 天效率、缓存与实改体量基线 |
| 升级工厂后按增量对齐本项目规范 | `fac adopt [--done|--json]`（截取 `旧版 → 新版` `CHANGELOG` 增量并机查本项目规范缺口；补齐后 `--done` 落盘对齐版本，自动令升级叫醒过期） |
| 换人验 | 验收任务书头部写 `角色：验收`、`作者工作树：<工作树>`，`fac add <活名>` |
| 验过后又改了几行 | 验收任务书头部加一行 `短验收：是`，`fac add <活名>` |
| 认可验收 | `fac receipt <工作树> <活名>` |
| 合并 | `fac land <工作树> <标题> <正文文件>`；攒几件一起合用 `fac land --batch`。远程那份已经取回来的，合完顺手清掉 |
| 给分支挂个条件，没兑现就拦 | `fac hold <分支> <条件>`；`--release` 是发版时才拦 |
| 远程那份拉不回来，不要了 | `fac health --drop <活名> <工人>` |
| 看开工前几步走到哪了 | `fac stage` |
| 查目标说清楚没有 | `fac goal` |
| 给仓库做体检与架构耦合扫描 | `fac repo [--arch] [--json]`（`--arch` 扫超大热点文件、高频共改耦合对与跨模块循环依赖） |
| 发版前体验过没过 | `fac trial` |
| 正式大版本前用测试账户跑完整测试 | `fac fulltest [--ver <版>] [--account <测试账号>]`（调项目测试 skill 走遍全流程，机器核能通/能用/好用/好看四维；`fac ready` 正式大版本必查） |
| 截界面图、量数、设计门禁与盲比 | `fac ui shots` 截各页各状态并量数；`fac ui gate freeze|tokens|verify` 核设计冻结、禁硬编码野色值与视觉证据；`fac ui pair` 盲比出机读 JSON；`fac ui` 列出全部界面工具 |
| 看本机能用哪些工人，记下你定的 | `fac agents`（对齐表列工人、计费/冷却；`--json` 给脚本）、`fac agents use <名字…>` |
| 给工厂提 issue（默认只预览） | `fac issue <草稿> [--send]` |
| 发布前放行 | `fac ready <审查活名>` |
| 给项目建验收手段 | `fac verifier <工人>` |
| 盯着有没有卡住 | `fac watch` |
| 清掉合完的 | `fac tidy` 先列出来，加 `--yes` 才删 |
| 看哪道闸门没用 | `fac gates` |
| 看新版有没有变好 | `fac stats` |
| 找出你说过两遍的话 | `fac said` |
| 找出没人用的 skill | `fac skills` |
| 全部命令和开关 | `fac help` |

**挑工人和额度**：每家启动脚本开头写一行 `# 收费：免费|订阅|按量`（本机配置 `FAC_COST_<家>` 可盖过，没标按订阅）；启动脚本支持 `--quota`，20 秒内打一行 JSON（`plan`、`windows` 的 `name`/`used_pct`/`resets_at`，可选 `left_usd`），查不了退 3，不打印密钥或邮箱。泵每 10 分钟查一次，存 `~/.config/factory/quota/<家>.json`，过期 30 分钟不算数，查询失败不影响派活。选人先避开作者那组、在歇的、并发满的：免费先（几家免费轮着来，不同模型优先岔开）→ 订阅按家族和归一化近期负载均衡穿插（同家族选当前最宽裕的账号，权重按这一家各账号剩余额度比例之和；健康但查不到额度的账号不会被饿死）→ 按量最后；订阅家族最宽裕账号用到 70% 时排到健康无 `--quota` 订阅家族之后；任一窗口用过 85% 只留给标了 `优先`/`最前` 的活，95% 停派；查不到额度的按最近派过的件数排；`FAC_PREFER` 点名的仍最先，过 85% 时让开。免费的同一件活没做成（不是工人自己的毛病）或验收没过，下一次自动换订阅的；额度用完有别家能接就马上换，不在 `fac run` 里原地等，没有别家才等。写过这条分支的工人记成一组，派审查、验收都避开：`改动作者：` 可以写空格隔开的几家，没写的从 tally 记录和 `out-*` 目录查全。带理由点名的工人只是最近限过流不换，真用完才换；同家族有更宽裕的账号且差值到 5 个百分点（或点名账号冷却/近限流/并发满/过 85%、双方都查不到但兄弟近期派得更少）时会自动改派并说明“同家族均衡”，写 `单账号`/`只用这个账号`/`仅此账号` 不换；理由是“只有那家能做”的等它恢复，不换。`fac agents` 和 `fac dispatch status` 每家一行，列收费方式、各窗口用了多少、几点重置（跨天带日期 `MM-DD HH:MM`）和按现在的用法哪天用完。工人调度结合近一段时间的限流频次、失败率与验收返工情况做动态健康评分，自动降权并收缩故障工人的有效并发，恢复后自动回弹；异族全部长冷却时可自动回退同家新会话审验，同家族不同账号独立额度遇限流时自动切往健康兄弟账号。

**调度室**：一台机器上开着几个项目时，以前各派各的，谁手快谁占满。开了调度室，一个常驻的循环替所有项目派活：平均分，也可以用 `fac dispatch share <项目> <份数>` 调；等太久的提到最前；一个项目出毛病不连累别的。`fac dispatch status` 看谁在等、等了多久、每件事的检查走到哪（“改完 → 审查过 → 验收在跑 → CI 绿”），也列出保留着的远程占用：哪件、哪台、多久了、下次什么时候再试；`fac dispatch off` 关掉。`on` 要 Linux 的 systemd；Mac 上用 `fac dispatch run` 在前台开着。保留着的占用由调度室隔一阵自己再收一次（头一次 5 分钟后、之后翻倍拉长，机器连得上才试，一次只收一件，不挡别的步子）。作者交活以后，审查、验收、改了界面加走查、CI 由工厂自己接着排，几道都有结果才合成一条结论叫醒主会话（全过“可以合了”，有没过“要返工”并写好返工任务书草稿；不自动返工，`.factory/config` 写 `FAC_AUTO_REWORK=on` 会先自动入队一轮，第二轮还没过才叫）。CI 推临时检查分支，前缀用 `.factory/config` 的 `FAC_CI_PREFIX`（缺省 `fac-check/`），推上去 3 分钟没看到在跑就记“CI 没触发”；项目没要 CI 不自动跑，也可写 `FAC_AUTO_CI=off` 关掉。每件活干完、判了结论、卡住了，都会叫醒主会话：主会话在项目里开着 `fac pump` 就收得到，调度室重启也不断；已经过去的叫醒（那件活后来又派了、过了、合了）合成一行，不再一条条打扰，明细看 `fac pump --expired`。给多少时间照任务书里写的“时限：N 分钟”，没写是 30 分钟。验收一次通过率偏低不再限宽：低于 30% 发质量提醒，低于 20% 且样本够自动唤醒园丁巡园（按失败集合去重，无新失败不重复刷屏；产出按“升硬拦 / 进拆活 / 进验收”三栏沉淀进项目脚本与 skill）；全厂工位、单项目宽度、主控积压三层人为限速已取消，改按机器保留阈值派活，队列里已移走的旧挂起项会自动清理；删除/拷回、从文件读数、终端输出统一走 `scripts/boundary.py` 边界闸，沙箱内危险 `git`（`push`/`stash`/`reset --hard`/`switch -f`/`checkout -f`）与 `pkill`/`killall` 由 `scripts/engines/git-guard.sh` 机械拦截。任务书静态前缀固定置顶、15 分钟同项目 0 等待平手软亲和（`FAC_AFFINITY_TTL=0` 关闭），支持同件返工 `--resume`、项目洁净基座 `--fork` 与 2 次连错自动熔断回冷启（`FAC_SESSION_REUSE=off` 一键关闭；跨小活温工位 `FAC_WARM_SLOT` 默认关闭），`fac dispatch report --eff` 输出 7 天效率与缓存基线；单件 CI（本机增量带 1800s 超时与 `FAC_INCR_CI_MAX=2` 并发上限）与单件/返工验收默认按 `.factory/impact.json` 增量聚焦并带漏检自动熔断回全量（`FAC_INCR_CI=off`、`FAC_INCR_ACCEPT=off` 退回全量，合批/发版/主线/核心文件始终 100% 全量），分支审满上限自动标 `SKIP` 交独立验收复验，不再卡队。远程推送与中转默认经 `scripts/sanitize.py` 脱敏扫描并按 `.factory/no-ship` 生成单提交快照（支持 `.factory/sanitize-allow` 与 `# fac-sanitize-ok` 精准豁免，工作树自动继承主仓白名单），命中敏感内容立即 `suspend` 叫醒并附 `文件:行号`，不再无谓重试；自动同步 `_ref/` 只读材料并在真实分叉时清理远程旧副本。调度室同进程内置全机单实例跨项目巡检（`fac patrol [--once|--fix|--json]`，绝不按项目派生冗余进程）：巡检调度室活性、磁盘、引擎冷却、死租约与跨项目阻塞，自产 `巡检阻塞`/`队列空了` 不自激，多项目告警合并一条摘要送往 `FAC_NOTIFY_CMD` / `FAC_NOTIFY_WEBHOOK` / 桌面通知，并在 `fac dispatch status`、`fac health` 与五层看板 `fac board` 顶部醒目呈现；工厂自身异常经白名单脱敏与 `sanitize.py` 复扫后由 `fac issue-report` 按 `ask`（默认草稿）/ `auto` / `off` 三档授权上报（首次 `fac start` 引导确认）。多台远程打工机支持软亲和失衡让步（`FAC_AFFINITY_MAX_SKEW_CPU`）与 `active_jobs` 次排序、起步全额预留窗缩短至 90/60 秒，下游自动生成的审查/验收/走查任务书采用轻量默认资源档（`0.5核/1G`、`1核/2G`、`1.5核/3G`），CI 等候自动按 `FAC_CI_WORKFLOW` 精确过滤目标工作流。合批 `fac land --batch` 遇到 GitHub 矩阵少量分片失败（`1..FAC_BATCH_FLAKE_MAX`，缺省 2）先自动 `gh run rerun --failed` 重跑 1 次再进二分（`FAC_BATCH_FLAKE_RERUN=0` 关闭）；作者交活时自动把实改体量落盘 `metrics-size.jsonl`（默认超 `1200` 行或 `12` 文件出 `【体量超标】` 提醒并透出至 `fac dispatch report --eff` / `fac report`）；调度室检测到版本升级重启后自动唤醒活跃项目主控按 `fac adopt` 做增量规范对齐（`FAC_UPGRADE_WAKE=off` 关闭，空闲项目免打扰并在 `fac health` 给单行提示）。

活放在哪跑：泵从队列派活时，从登记过又授权的场所里自动选（本机、远程打工机、共享机），选定后打一行说明——放在哪、按哪条规则、靠哪项授权、别处为什么出局、怎么改；排不上时说在等什么、排第几位。要改：任务书头部写 `场所：名` 限定一处，或 `FAC_LOCAL_RUN=on` 只在本机、`FAC_HOST=名` 限定一处，`FAC_PLACE_DENY=名,类型,*` 禁去；远程打工机要在 `migrate` 里给这个工人写“自动”。先看放哪：`fac plan <活名> <工人> <角色>`。

**按类型派活**：任务书头部还能写六行：类型、地盘、预估、风险、急、批（`fac types` 看类型表，`fac split` 照七步拆活）。`fac add` 默认启用拆活并行硬闸（`FAC_SPLIT_GATE=on`，缺 `地盘：`/`预估：` 行数、超 `FAC_SPLIT_MAX_LINES=600` 行或 `FAC_SPLIT_MAX_SCOPES=10` 项直接退 2 并引导 `fac split --graph`，显式 `绕过：任务过大 <理由>` 记账；入队自动比对活跃与排队作者地盘，未声明依赖的重叠立刻出 `【并行冲突预警】`）。地盘重叠的排队；默认不设全厂工位或单项目宽度硬上限（按机器可用资源扣保留阈值放行，需要时可用 `FAC_WIDTH`/`FAC_SEATS` 手动加帽），预估超过 60 分钟的作者活不收，先派一件开路活；时限任务书写了算数，没写才按类型给。验收判了没过，泵自动把验收、审查两边的意见合成返工任务书草稿（保留原 `地盘：`/`预估：`，`.factory/config` 写 `FAC_AUTO_REWORK=on` 时自动返工）。`FAC_FLOW=off` 回到老做法。

**界面和生图**：UI 与交互任务支持双轨协作（见 `assets/design-team/dual-track.md`）：主幕僚带设计团队先在 `.factory/design/` 冻结设计令牌与高保真样板，工厂工人并行实现，`fac ui gate` 在合并前硬核设计冻结、diff 无野色值与双宽截图量数，`fac ui pair` 盲比出机读 JSON。`fac ui shots` 按页面清单把各页、各状态、各宽度截下来，写截图和量数（`manifest.json`、`measure.json`）进证据包。任务书写“需要：生图”，fac 在主控机沙箱外面起一个转发，工人只拿到一次性令牌和本机回环地址，生图的密钥不进沙箱。

项目 origin 在公司内部代码平台上、而某个场所插件是自己去 origin 拉代码的（meta 写 `needs_origin=yes`）：那边没有凭据、拉不到，默认不派过去。要用你自己 GitHub 账号下的私有仓库中转，得你点头：`fac resources --grant relay-github=yes --relay-ack "<你同意时说的话>"`（原话和时间记进 `~/.config/factory/policy.ack`；手工改 policy 写的 yes 不算开），随时 `fac resources --grant relay-github=no` 关掉。代码会离开公司的代码平台，开之前自己确认公司允不允许；用完会删分支，但删分支不等于彻底抹掉。`fac health` 会列中转仓里还剩几条分支，满 3 天提醒清掉。接法见 [`scripts/places/README.md`](scripts/places/README.md)。

干完自动清理，磁盘和 inode 别用光：每件活的临时文件关在它自己的目录里（本机在 `_tmp/factory/<活名>/out-<工人>/tmp`，远程在 `~/fac/out/<活名>/tmp`），活一结束就删；远程的结果拉回、核对过以后，`~/fac/out/<活名>` 和 `~/fac/work/<活名>` 一起删，拉回失败、等恢复的留着，恢复成功再删。本机工作树已经收走了的，把远程的头取回存成 `refs/fac/<活名>`、没提交的改动存成补丁放进那件活的 out 目录再放占用；取回的提交本机和主线里都没有会叫醒主控一次，说清存在哪个引用。远程已退出满 30 分钟、主控机上没有占用登记的残留进程（工作目录还在这件活的 `~/fac/work/<活名>` 或 `~/fac/out/<活名>` 下，或带它的令牌）先 TERM 后 KILL 收掉并记一行，判断不了是谁的不动、别的目录不碰。每次往远程派工前顺手扫一遍：几天没动、没人在用、主控机上没有它的占用登记、工作目录没有未提交改动、没有被忽略的文件（`node_modules` 这类依赖缓存不算）、也没有没推回的提交的残留才删，有一样说不准就留下并说一句；只删这台主控机自己派的（结果目录里记着随机生成的主控机编号），别的机器派的不碰，没有标记的老目录满 14 天才动；裸仓库里过期的 `fac/mat-<提交号>` 材料分支也删。保留天数 `FAC_KEEP_DAYS`（缺省 3）。磁盘剩余、inode 剩余低于下限的场所不派（`FAC_DISK_MIN` 缺省 5G，`FAC_INODE_MIN` 缺省 10%），`fac health` 把本机和各处的这两样都列出来，低于下限标【要处理】。

`fac` 读的是主检出的 `.factory`：主检出停在别的分支、`.factory` 有没入库的文件，或和 `origin` 上的主线不一致时，`fac health` 会报，派作者和合并会拦；只有运行态 `queue/`、`pump/` 不用入库，被 `.gitignore` 排除的其他 `.factory` 文件照样算没入库。确要绕过，每次都要带 `FAC_FACTORY_MISMATCH=理由`；队列派的活在任务书头部写一行 `绕过：项目配置 <理由>`，只对这一件、这一版有效，验收、审查、合并、发版的闸不开。公开仓库里 `.factory` 不进 Git、只放本地的，你点头后跑一次 `fac factory local --ack <你的原话>`：以后不和主线比，只查本地那份齐不齐；`fac factory` 列出来，`fac factory rm` 撤掉。

接别的 AI 工具只要写一个小脚本（沙箱、转发这些共用的部分在 `engine-lib.sh`），见 [scripts/engines/README.md](scripts/engines/README.md)。不在 GitHub 上的项目也能用，见 [assets/templates/project-rules.md](assets/templates/project-rules.md)。

## 同一个坑，不踩第三次

<img src="assets/images/climb.webp" alt="台阶：同样的错犯第二次，就往上搬一级。写成提醒、写成测试、自动拦住、错不了" width="100%">

写给 AI 的提醒，忙起来一定会被忘。所以同样的错第二次出现，就把它往上搬一级，最好搬到**想错都错不了**。你说过两遍的话也算：第二遍就该变成检查，不用你说第三遍。

这个 skill 自己也这么管：一条教训要想写进来，得去掉项目细节还成立，还得在两个地方见过。

## 向土豆姐学了什么

土豆姐就是 Lauren Tan（[@poteto](https://x.com/poteto)），pstack 的作者。这套工厂的底子是从 TA 那里来的，pstack 很值得自己去读一遍。

| 从 pstack 学的 | 我们怎么用 |
|---|---|
| 先可信，再并行 | 第一件活从头走通，才开第二条线 |
| 给每个项目建一份验收 skill | `fac verifier` 一条命令派人去建 |
| 验收结论要跟着改动走 | 用改动的指纹开回执，变基不用重验，改内容、代码周围的实现变了就要 |
| 教训变成检查，别写成文字 | 反复出错就往上搬一级 |
| 按场景读流程，不一次全塞给 AI | 流程拆成小份，用到哪份读哪份 |

| 我们不一样的地方 | 为什么 |
|---|---|
| 规矩尽量写成脚本 | 写在文字里的，我们自己也没守住 |
| 写和验尽量不同家 | 有第二家能用的照旧必须换家，第二家在歇就等它；真只有一家用同家新会话验，标“同家验收”；风险是数据、权限、钱、对外接口的要用户原话 |
| 审查有轮数上限 | 让 AI 找问题，它总能找到，停不下来 |
| 中文 | 我们用中文干活 |

验收部分改写自 pstack 的 `create-verification-skill` 和 `maintain-verification-skill`（MIT 许可），出处见 [NOTICE.md](NOTICE.md)。给过程打分、按版本看效果，受 Warp 的 [Open Factory Spec](https://github.com/warpdotdev/open-factory-spec) 启发。这是独立项目，和 pstack、Cursor 没有隶属关系。

## 目前的限制

- macOS 刚支持：自检每次都在 macOS 上跑，真活由贡献者在自己的 Mac 上走通过。
- 没有 systemd 的环境（比如 macOS、容器）能跑，但不限制工人占多少资源。沙箱脚本也只能在 Linux 上用。
- 开工前的三步刚加上，还没有真实项目从头走完。
- 版本规划、发版前体验和“需求进来先全局评审”刚加上。按类型派活、自动返工、界面截图和生图也是这一版新加的；截图要本机装了 Chrome 或 Chromium。体验的做法在一个真实项目上手动走过一次，命令和检查是这一版才有的。
- 巡园（`fac sweep`）只在本机跑：它要读本机的台账和过程记录，本机忙就排队。没交结果的不算巡过。
- Codex、Antigravity 当主管时，不读会话历史做技能统计。巡园时在当前会话核对用户纠正、记入台账后用 `fac said --reviewed` 确认。
- 三道审查刚加上，发布前的放行要在发布前自己跑 `fac ready`，或写进项目的发布脚本；直接发布拦不住。
- 仓库体检里，装包入口只会查 npm 的。
- 派工先放本机，放不下才用远程打工机；远程机要自己装好项目用的工具链（Node、Java 等），没装的接不了要构建的活。`fac resources` 会列出每台远程机有哪些工具，`fac health` 会提示本机 CPU 被宿主机收走（突发型云机器额度用完）。
- 工人自己的沙箱把 `~/fac` 遮住的远程活，临时目录退回系统临时目录（远程 `driver.log` 里有一行说明），这种工人的临时文件收不住。过期的残留只在下次往那台机器派工时才扫，不派工就一直留着。
- 验收不能用一句理由绕过：合并、发版前都要有这份改动的 VERIFIED 回执。只改普通文档、版本号的由脚本认定，直接合；验过后又改了几行，验收任务书头部写 `短验收：是` 只验差异；你本人看过的，用 `fac receipt <工作树> --user <你的原话>`。验收任务书要写一节“照样要能用的”，没有收紧权限、护栏就写“没有收紧”。
- 派验收前任务书必须二选一：写 `需要：界面验收`（只放到能开浏览器的地方）或 `需要：无界面`；纯命令行项目在 `.factory/config` 写一次 `FAC_UI=no` 就可以不写。两样都没有 `fac add` 不收，`fac plan` 会提示写哪一行；哪处都放不下时 `fac plan` 会说只有几处能做界面验收。
- 直接用 `gh pr merge` 可以绕过闸门。想彻底堵住，给 GitHub 主线加保护规则。
- GitHub 上的合并这一段还没在真仓库里试过，上面走通的是普通 Git 仓库。
- 需求评审只认编号：任务书写成 `issue #N`、`issue N` 的才当 issue 编号（别的 `#数字`，gh 可用时 N 是本仓库打开的 issue 才算；带别的仓库名、别的仓库 issue 网址、前面紧挨“上游”的不算），口头提的需求、不写编号的活拦不住。`fac health` 只报 GitHub 上打开的 issue，gh 不可用就跳过。

用着不顺，欢迎[提 issue](https://github.com/DwDestiny/agent-factory/issues)。最想听到的是：**哪道闸门让你想绕过去？** 在 Claude Code 里打 `/factory-issue 发生了什么`（Codex、Antigravity 里说“给工厂提 issue”），它会帮你分清是没照规矩做还是规矩有漏洞，脱敏、查重，给你看过再发。

## 贡献者墙

<img src="assets/images/wall.webp" alt="贡献者墙：第一个相框里是拿扳手的机器人，后面五个空相框写着问号，挂着“下一个是你”的牌子；小机器人举着“欢迎提 PR”" width="100%">

**合进来一个 PR，你就上墙。** 名字和头像挂在这里，做了什么写在旁边，发版说明里也会点名感谢。

| 贡献者 | 做了什么 |
|:---:|---|
| <a href="https://github.com/McBonB"><img src="https://avatars.githubusercontent.com/u/71627420?v=4&s=160" width="80" alt="腹肌凡的头像"><br><b>腹肌凡</b></a> | 🥇 **第一位贡献者**<br>让工厂能在 macOS 上跑（[#2](https://github.com/DwDestiny/agent-factory/pull/2)）<br>接入 ZCode（[#2](https://github.com/DwDestiny/agent-factory/pull/2)）和 Pi（[#3](https://github.com/DwDestiny/agent-factory/pull/3)）两家工人 |
| <a href="https://github.com/Pidan0"><img src="https://avatars.githubusercontent.com/u/45560548?v=4&s=160" width="80" alt="升哥的头像"><br><b>升哥</b></a> | 让 Codex 也能当主管（[#4](https://github.com/DwDestiny/agent-factory/pull/4)）<br>接入 Antigravity 和 DeepSeek 两家工人（[#4](https://github.com/DwDestiny/agent-factory/pull/4)）<br>`fac agents` 列出能用的工人（[#4](https://github.com/DwDestiny/agent-factory/pull/4)） |
| **下一个是你？** | 挑一件下面的活，提个 PR 👇 |

<a href="https://github.com/DwDestiny/agent-factory/graphs/contributors"><img src="https://contrib.rocks/image?repo=DwDestiny/agent-factory" alt="所有贡献者的头像"></a>

### 想上墙，从这里挑

| 活 | 难度 | 怎么下手 |
|---|---|---|
| **接一家新工人**（Gemini CLI、Kimi……） | ⭐ | 照 [scripts/engines/README.md](scripts/engines/README.md) 写一个启动脚本，自检会替你查它守不守约定 |
| **把你踩过的坑写进来** | ⭐ | 你的项目里同一个错出现过两次？去掉项目名还成立，就提到 [references/candidates.md](references/candidates.md) |
| **让工厂在 Windows 上跑** | ⭐⭐⭐ | 现在只支持 Linux 和 macOS，macOS 是贡献者一手做起来的，Windows 等你 |
| **用它做一个真项目，写下哪里别扭** | ⭐⭐ | 从 `/factory-define` 走到发版，[提 issue](https://github.com/DwDestiny/agent-factory/issues) 讲哪道闸门让你想绕过去 |
| **翻译和改说明** | ⭐ | skill 本体是中文的，英文 README 和命令输出都欢迎改得更顺 |

**怎么提**：从 `beta` 分支拉代码，改完跑 `fac selfcheck`，全过了就往 `beta` 提 PR。我们会派另一家 AI 先审一遍，再由人看。

## fac check：重活不留在主控机

`fac check -- npm test` 把整套测试、全量 CI 这类重活送去有空位的打工机：挑机器、授权、占用登记照派工那一套；只传 Git 跟踪的文件加未提交的改动，`.env` 这类带密钥的和被忽略的不传；输出实时带回，退出码照原样；断线换一台重跑，没有一台能用退 78。没登记远程打工机就在本机跑，`--local` 才强制本机（限一件、降优先级）。`.factory/config` 里写 `FAC_CHECK=远程：<命令>`，`fac land` 合并前的检查就走这条路；老写法照旧。主控机上只跑单个测试文件。

## 许可

[MIT](LICENSE)。配图由 AI 生成。对了，图里那盆发芽的土豆，是给土豆姐的。
