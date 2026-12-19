# 0.12 零厂长会话内置自巡检、阻塞告警与脱敏自动提 Issue 方案

> v0.1 · 2026-12-19 · 维护：主控（用户 2026-12-19 拍板排入 `0.12.0-beta.8`，随后 `0.12.0-beta.9` 落地仓库可见度与旗舰 README）

## 1. 目标与使用场景

外部用户安装 `agent-factory` 后，只在自己的项目里执行 `fac start` 并启动工厂模式，不会额外开启一个“厂长会话”人工盯盘。

本方案将原来依赖维护者本机外挂脚本与人工巡厂的能力内置进常驻调度室，达成三个目标：

1. **开工厂即有自动巡检**：调度室每 5 分钟自动巡查阻塞、卡死、质量巡园、安全健康与主控失联，不要求用户另开会话。
2. **三段分级闭环**：可安全自愈的故障当场自动解开；项目级阻塞立即回报该项目主控；主控失联、久解不开或疑似工厂自身故障时直接告警主人。
3. **工厂自身 Bug 安全上报**：在严格区分“工厂错与项目错”、强制脱敏复扫、指纹去重与频控四道硬闸下，支持半自动确认提交（默认）或全自动向 `DwDestiny/agent-factory` 提交 Issue。

---

## 2. 总体架构：全机单实例 + 跨项目全局巡检与项目级精准投递

> **硬性架构红线**：用户同时在多个项目里开启工厂模式时，**整台机器永远只有 1 个常驻调度室（`fac dispatch`）和 1 套同进程巡检逻辑**，靠机器级锁文件（`~/.config/factory/dispatch/lock` 与 `~/.config/factory/patrol/lock`）保证单实例。严禁按项目起多个守护进程、多个定时器或多个巡检进程。

巡检一轮分成「全机跨项目一层」与「各项目独立一层」，一次扫全厂、不重复探测机器、不串项目、不炸屏：

```text
全机唯一常驻调度室 (dispatch.py 单实例，每 5 分钟同进程跑 1 轮 patrol.run_cycle)
  │
  ├─► [全局层：全机只扫 1 次，跨 ~/.config/factory/dispatch/projects 全厂视图]
  │     ├─ 调度室自身活性、全机磁盘与 inode、全部场所健康与跨项目负载倾斜
  │     ├─ 跨项目饥饿与公平性：某项目长期有空位却干排着 / 某台远程机闲着别处挤
  │     ├─ 全机账号限流/冷却、跨项目僵尸占用/死租约
  │     └─ 工厂 Bug 全局指纹去重与全机 24h 上限（5 个项目撞同 1 个 Bug 只算 1 条、只报 1 次）
  │
  ├─► [项目层：逐项目扫描，严格隔离投递]
  │     ├─ 单项目阻塞/挂起停滞、主线 .factory 一致性、质量一次过率与连合 ≥6 件未巡园
  │     ├─ 单项目主控在线检查（各自 listener.json + watchdog 心跳）
  │     └─ 项目 A 的阻塞只叫醒项目 A 自己的主控会话，绝不串到项目 B
  │
  ├─► [三段分级处置]
  │     ├─ L1 自愈：清已合入残留 ready/suspended、放无进程死租约、拉起异常停掉的唯一调度室
  │     ├─ L2 报主控：精准写入对应项目叫醒队列（30 分钟同指纹去重）
  │     └─ L3 警报主人：同一轮多项目异常合并成 1 条摘要发给主人（不轰炸）+ 写入全局 alerts.json
  │
  └─► [工厂自身 Bug 上报 (scripts/issue_report.py)]
        ├─ 闸 1：只认工厂内部故障（scripts/* Traceback/崩溃/内部门禁错），排除任何项目业务失败
        ├─ 闸 2：强制脱敏 + sanitize.py 二次复扫（绝不泄露或混入任意项目私有信息）
        ├─ 闸 3：全机共享指纹去重 + 全机 24h 上限 3 条
        └─ 闸 4：三档授权 ask(默认)/auto/off × 双通道(gh CLI / 预填网页 URL)
```

---

## 3. 零重叠三模块设计（`PT1`～`PT3`，目标版 `0.12.0-beta.8`）

### 3.1 `PT1` · 全机单实例跨项目巡检与安全自愈引擎（`scripts/patrol.py` 与 `scripts/selfcheck/` 下的 `patrol.sh`）

1. **单实例与跨项目扫描机制（零冗余进程）**：
   - `patrol.run_cycle()` 直接由唯一的 `dispatch.py` 主循环按 `FAC_PATROL_INTERVAL_S`（默认 `300` 秒）在同进程内触发，并持有 `~/.config/factory/patrol/lock` 非阻塞文件锁（防止手动跑 `patrol` 子命令与调度室重叠执行）；严禁为每个项目派生常驻进程或 cron。
   - 一轮巡检先扫**全机共享层**（每台场所/磁盘/账号额度只读 1 次，不随项目数线性倍增），再遍历 `~/.config/factory/dispatch/projects` 里的全部已登记项目做**项目层扫描**。
2. **四类巡检项与跨项目检查（均支持机器级配置覆写）**：
   - **跨项目阻塞与资源均衡**：有空位却有项目队列干排超过 `FAC_PATROL_STUCK_MIN`（默认 `15` 分钟）；某远程机空转而别处拥堵的跨项目放置倾斜；跨项目僵尸/死租约；某件活被闸挂起长期未动。
   - **质量与巡园**：沿用单项目一次过率质量叫醒与自动排本地园丁；新增检测某项目“距上次 `fac swept` 已合并 `≥6` 个提交”时发周期巡园提醒（按项目 24 小时去重）。
   - **安全与健康**：全机磁盘 `<5 GB` 或 inode `<10%`、各项目主检出 `.factory` 未与主线同步、近 1 小时脱敏/越界拦截突发、全部可用工人同时冷却停摆。
   - **主控在线**：按项目核对各自的 `listener.json` 与 `hook.py watchdog` 心跳，发现某项目有未读叫醒或阻塞且无人接听超过 `FAC_PATROL_UNATTENDED_MIN`（默认 `15` 分钟）。
3. **安全自愈白名单（仅执行幂等、零数据丢失动作）**：
   - 清理各项目 `ready.tsv` 中已合入主线的独立重验残留记录与队列外失效 `suspended` 记录；
   - 释放全机租约目录中经确认本机 PID 已死且非保留恢复态的死锁租约；
   - 唯一调度室异常退出时由 `patrol --fix` 尝试单实例拉起（显式 `fac dispatch off` 停用的不拉）；
   - 所有自愈动作写入机器级 `~/.config/factory/patrol/patrol.jsonl` 台账，绝不修改任何项目的业务代码、分支或任务书。
4. **精准投递与防轰炸通知**：
   - **报项目主控（严格按项目隔离）**：只向出问题的对应项目写入结构化 `巡检阻塞` 事件叫醒该项目的 `fac pump`（按 `项目 + 阻塞指纹` 30 分钟去重），写清卡点、阻挡原因与建议操作；
   - **警报主人（全机合并防轰炸）**：同一轮巡检若多个项目同时触发高优告警，合并成一条带项目分组的摘要通知经统一出口发送（`FAC_NOTIFY_CMD` → `FAC_NOTIFY_WEBHOOK` → 桌面通知），同时写入全局 `~/.config/factory/patrol/alerts.json` 供看板顶栏与命令行首行展示。

### 3.2 `PT2` · 工厂自身 Bug 判定、强制脱敏与自动提 Issue（`scripts/issue_report.py` 与 `scripts/selfcheck/` 下的 `issue_report.sh`）

> **警告**：绝对禁止将用户私有代码片段、项目名称、本地路径、IP/主机名、用户名或凭证随 Issue 外发。任何脱敏复扫不通过的报告必须熔断为纯本地草稿。

1. **工厂内部故障识别规则（白名单式匹配，零业务误报）**：
   - 仅当错误来源于 `agent-factory` 自身时才进入上报候选：
     - `scripts/*.py` 的未捕获 Python Traceback；
     - `scripts/fac` 或内置驱动脚本的未预期语法/内部退出错误；
     - `dispatch.py` / `pump.py` / `patrol.py` 循环异常崩溃或连续自检内部断言失败。
   - 用户项目自身单测失败、构建报错、业务代码冲突、审查 `NO`、验收 `NOT_VERIFIED`、第三方 CLI 限流或额度耗尽一律判定为 `not_factory_bug`，绝不生成 Issue。
2. **强制脱敏流水线 + 二次复扫**：
   - **结构化提取**：仅提取 `agent-factory` 版本、OS/内核类型、Python/Bash 版本、子命令名、错误类型与裁剪后的内部文件行号（相对 `scripts/` 路径）；
   - **字段清洗**：正则替换全部 `$HOME` 与绝对路径为 `<PATH>`，替换所有已登记项目名、机器名、IPv4/IPv6、邮箱、URL 凭证、疑似 Token 为 `<REDACTED>`；
   - **二次硬扫描**：将生成的标题与正文送入 `scripts/sanitize.py` 扫描；若命中任何敏感模式或包含本机 `~/.config/factory/places` 中的私有机器名/地址，立即拒绝外发，保留在 `~/.config/factory/patrol/issue-drafts/<fp>.md` 并标明拦截原因。
3. **全机共享指纹去重与频率熔断（跨项目只报 1 次）**：
   - 指纹账本与草稿目录统一存放在机器级 `~/.config/factory/patrol/issue-drafts/`（不按项目各自散放），按 `错误类 + 脱敏后关键堆栈帧` 计算 12 位稳定指纹 `fac-fp:<hash>`；
   - 多个项目同时撞上同一个工厂 Bug 时，全机共用同一条指纹、只生成 1 份草稿/只提 1 个 Issue，绝不 N 个项目重复报 N 遍；
   - 提交前若 `gh` 可用，先查询目标仓（默认 `DwDestiny/agent-factory`，测试可设 `FAC_UPSTREAM_REPO`）open issue 中是否已含同一 `fac-fp:<hash>`；命中则跳过重复开单并记录本地回执；
   - 全机每 24 小时最多自动提交 `FAC_AUTO_ISSUE_DAILY_CAP`（默认 `3`）条；超限仅保留本地草稿并提醒主人。
4. **三档授权模式与双提交路径**：
   - `FAC_AUTO_ISSUE=ask`（**缺省默认**）：生成脱敏草稿，通知主控与主人预览，确认后执行 `issue-report send <id>` 一键提交；
   - `FAC_AUTO_ISSUE=auto`（显式开启）：通过四道硬闸后自动调用提交并记录回执（含 Issue 链接）通知主人；
   - `FAC_AUTO_ISSUE=off`：仅存本地草稿，不执行任何网络查询或提交。
   - **双通道**：`gh auth status` 正常时调用 `gh issue create -R <repo> --label bug,auto-report`；无 `gh` 或未登录时生成截断安全长度的 GitHub 预填链接（`https://github.com/<repo>/issues/new?template=bug_report.yml&title=...&body=...`）附在草稿与主人通知中。

### 3.3 `PT3` · 全链路接线、看板告警栏与顺手根治缺陷

1. **调度室与入口接线（`scripts/dispatch.py`、`scripts/fac`、`scripts/start.py`）**：
   - `dispatch.py` 常驻循环按 `FAC_PATROL_INTERVAL_S` 定时执行 `patrol.run_cycle()`（异常隔离，不影响正常派工）；
   - `scripts/fac` 新增巡检子命令（`patrol [--once|--fix|--json|--quiet]`）与故障上报子命令（`issue-report [list|show|send|dismiss]`）薄路由；当存在未确认高优告警时，`fac health` / `fac dispatch status` 首行给出单行摘要提示；
   - `scripts/start.py` 首次启动向导新增一次三选一授权提问（自动上报工厂 Bug：`ask` 推荐 / `auto` / `off`），写进本机配置，不重复追问。
2. **五层看板顶栏告警接入（`scripts/board.py`、`scripts/board_ui.py`）**：
   - 读取 `alerts.json` 与待确认 Issue 草稿数，在看板顶栏状态条展示活跃阻塞/工厂告警及一键处理提示（无告警时不增加视觉噪音）。
3. **顺手根治 0.12.0-beta.7 收尾期间抓到的 4 处真实小缺陷**：
   - `scripts/pump.py`：`gate_sig` 同时监测 `<job>/premise.md` 与 `<thing>/premise.md`，解决单写 `<job>/premise.md` 不自动解挂的问题；
   - `scripts/pump.py`：`prune_ready` 自动清理已合入主线的独立重验项（如 `*-reacc`），杜绝残留 `该合一批` 叫醒；
   - `scripts/pump.py`：`plan_checks` 为同一分支启动新提交 CI 时，先停掉并取消仍在等待旧提交的残留 `pump.py --ci` 与旧 GitHub Actions run；
   - `scripts/portability.py`：新增 macOS Bash 3.2 静态拦截规则——禁止在 `$( ... <<'EOF' ... )` 内出现未转义 ASCII `)`，杜绝跨平台 `unbound variable` 回归。

---

## 4. 拆活边界与验收门槛（`0.12.0-beta.8`）

三件按零文件重叠拆分，可同步并行开发后一次批量合批：

| 施工件 | 独占文件范围 | 核心交付 | 独立验收硬门禁 |
|---|---|---|---|
| **`PT1` 自巡检与安全自愈** | `scripts/patrol.py`、自检节 `patrol.sh` | 四类自动巡检、白名单安全自愈、主控阻塞叫醒 + 主人多通道告警与冷却去重 | 假阻塞/假僵尸租约/假主控失联/假已合残留均准确检出与处置；冷却期内不刷屏；自愈绝不改代码分支；`patrol.sh` 全绿 |
| **`PT2` 故障脱敏与自动提 Issue** | `scripts/issue_report.py`、自检节 `issue_report.sh` | 工厂错 vs 项目错判定、强制脱敏+`sanitize.py`复扫、指纹去重与 24h 限额、三档授权与 `gh`/URL 双通道 | 业务单测红/审查 NO 判 `not_factory_bug`；含密钥或私有路径必熔断降级草稿；同指纹去重与日限 3 条生效；假 `gh` 与无 `gh` 预填 URL 全过 |
| **`PT3` 调度/向导/看板接线与缺陷根治** | `scripts/dispatch.py`、`scripts/pump.py`、`scripts/start.py`、`scripts/fac`、`scripts/board.py`、`scripts/board_ui.py`、`scripts/portability.py` 及对应自检 | 调度室定时巡检、首次三选一向导、`patrol`/`issue-report` 路由、看板顶栏告警、4 处真实小缺陷修复 | `dispatch` 常驻触发巡检不拖垮派工；`start` 向导三选一落盘；`gate_sig`/`prune_ready`/旧 SHA CI 取消/Bash 3.2 静态拦截正反回归全过；看板双宽零溢出 |

---

## 5. 版本排期衔接（用户 2026-12-19 拍板“按 A”）

1. **`0.12.0-beta.7`（已合待发）**：全部 12 件无绕闸落地并发布测试版。
2. **`0.12.0-beta.8`（本方案）**：并行落地 `PT1`～`PT3`，让外部用户在项目里零额外会话即可获得全机单实例跨项目巡检、阻塞自愈告警与脱敏自动提 Issue。
3. **`0.12.0-beta.9`（`.factory/plan/visibility-0.12.md`）**：并行落地 `G1`～`G4`（英文默认旗舰双语 README + 25 秒机械线稿视频、30 秒零密钥本地试玩、GitHub SEO/Topics/Social Preview/npm 就绪与公开仓转化体检），把 `0.12` 含内置自巡检在内的全部能力作为卖点完整呈现。
4. **`0.12.0` 正式大版本**：补齐发版前真机复验与 `fac fulltest` 四维全流程通关，推 `main` 与 `stable`；随后立刻启动第二批（GitHub Pages 极简机械线稿流水线官网主页 + 免装交互看板 Demo + 外部 Launch Kit）。
