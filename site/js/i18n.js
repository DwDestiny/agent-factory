// Input: 语言键 en / zh. Output: 官网首页与文档站双语文案表. Pos: site/ 一键中英切换数据源
export const I18N = {
  en: {
    'nav.docs': 'Docs',
    'nav.demo': 'Live Board',
    'nav.star': 'Star on GitHub',
    'ctrl.lang': '中文',
    'ctrl.replay': 'Replay',
    'ctrl.copy': 'Copy',
    'ctrl.copied': 'Copied ✓',

    's0.meta': 'ST-00 · INTAKE HOPPER',
    's0.title': 'One lead directs. Parallel workers build, verify & ship.',
    's0.lead': 'Turn Claude Code, Codex, or Antigravity from a single-threaded coder into a disciplined software factory—isolated git worktrees, cross-model QA, incremental CI, and a live 5-tier dashboard.',
    's0.cmd1_comment': '# 30s local sandbox',
    's0.cmd2_comment': '# install',
    's0.cta_demo': 'Try Interactive Board',
    's0.cta_docs': 'Read Architecture Docs',
    's0.kpi1_k': 'PARALLELISM',
    's0.kpi1_v': '3–6× DAG',
    's0.kpi2_k': 'LEAD WEEKLY QUOTA',
    's0.kpi2_v': '7%',
    's0.kpi3_k': 'UNVERIFIED MERGES',
    's0.kpi3_v': '0 BYPASS',
    's0.kpi4_k': 'LOCAL SANDBOX',
    's0.kpi4_v': '30s · $0',

    's1.meta': 'ST-01 · BLUEPRINT SPLITTER',
    's1.title': 'Hard-gated zero-overlap DAG splitting.',
    's1.lead': 'Oversized tasks stall agents and create merge hell. Before a single worker starts, fac add enforces strict scope boundaries and computes conflict-free parallel waves.',
    's1.b1': 'Default hard-gate blocks briefs exceeding 600 LOC or 10 file scopes before queueing.',
    's1.b2': 'fac split --graph detects cyclic dependencies, hot files, and warns on unchained scope overlap.',
    's1.b3': 'Every brief carries explicit verifiable exit criteria—no vague "looks good" handoffs.',
    's1.k1': 'MAX SLICE', 's1.v1': '≤ 600 LOC',
    's1.k2': 'CONFLICT CHECK', 's1.v2': 'AUTO DAG',

    's2.meta': 'ST-02 · MULTI-BAY ASSEMBLY',
    's2.title': 'Parallel git worktrees + Dual-Track UI design freeze.',
    's2.lead': 'Your strongest model leads architecture and freezes UI design tokens; cheaper parallel workers implement isolated branches simultaneously while the dispatcher balances load and quota.',
    's2.b1': 'Dual-Track UI: specialized design team locks tokens.json, 6 UI states, and golden spec; fac ui gate blocks rogue hex colors.',
    's2.b2': 'Zero manual placement: dispatcher scores engines by cost tier, remaining quota, rate-limit health, and remote CPU/RAM.',
    's2.b3': 'Rework sessions auto-resume cleanly; repeated failures trip a circuit breaker back to cold start.',
    's2.k1': 'WORKTREE ISOLATION', 's2.v1': '100%',
    's2.k2': 'RATE-LIMIT ROUTING', 's2.v2': 'DYNAMIC',

    's3.meta': 'ST-03 · INDEPENDENT QA GANTRY',
    's3.title': 'Cross-model review, verification & automatic rework rail.',
    's3.lead': 'The agent that writes code never approves its own merge. Independent reviewers and verifiers execute real commands, collect machine-checked receipts, and automatically bounce defects back.',
    's3.b1': 'Cross-engine verification by default—different model family reviews diff and runs real acceptance tests.',
    's3.b2': 'Any blocker or failed check diverts the branch onto the rework rail automatically with exact reproduction steps.',
    's3.b3': 'Major releases enforce fac fulltest across 4 dimensions: reachable, functional, usable, and polished.',
    's3.k1': 'EVIDENCE RECEIPT', 's3.v1': 'REQUIRED',
    's3.k2': 'BYPASS TOLERANCE', 's3.v2': '0 TRUE',

    's4.meta': 'ST-04 · INCREMENTAL CI LASER',
    's4.title': 'Test only what changed—full dual-platform safety on merge.',
    's4.lead': 'Per-branch checks map touched files via .factory/impact.json to run only impacted test shards. Batch merges and releases always execute the complete Ubuntu + macOS matrix.',
    's4.b1': 'Cuts single-branch CI wait by 40–78% while keeping full-suite regression coverage on merge.',
    's4.b2': 'Smart 1× flake rerun automatically retries 1–2 transient matrix shards before bisecting a batch.',
    's4.b3': 'Miss-rate circuit breaker auto-falls back to 100% full CI if any escaped defect is detected.',
    's4.k1': 'BRANCH CI SAVINGS', 's4.v1': '-40% ~ -78%',
    's4.k2': 'RELEASE MATRIX', 's4.v2': '100% FULL',

    's5.meta': 'ST-05 · BATCH MERGE PRESS',
    's5.title': 'Land 3–5 verified branches in one CI pass.',
    's5.lead': 'Instead of queueing serialized PRs one by one, fac land --batch merges zero-overlap verified branches into a single batch PR, runs full dual-platform CI once, and ships bilingual releases.',
    's5.b1': 'One commit per verified slice in deterministic order—clean git history with automatic bisect on real conflicts.',
    's5.b2': 'Automated bilingual Release Notes, contributor wall guard, and upgrade auto-wake across active projects.',
    's5.b3': 'Worktrees, temporary branches, and stale artifacts clean up automatically after merge.',
    's5.k1': 'CI RUNS PER WAVE', 's5.v1': '1× BATCH',
    's5.k2': 'BILINGUAL RELEASE', 's5.v2': 'AUTO',

    's6.meta': 'ST-06 · 24/7 CONTROL ROOM & LIVE BOARD',
    's6.title': 'One daemon across all repos. Click the live 5-tier board below.',
    's6.lead': 'Install once and forget daemon sprawl: a single lightweight dispatcher and in-process patrol monitor every repo, self-heal dead leases, draft sanitized bug reports, and feed this real 5-tier decision board.',
    's6.b1': 'Single-instance architecture: 1 machine = 1 dispatch + 1 patrol, strict per-project wake isolation.',
    's6.b2': 'Fail-closed sanitization strips paths, hosts, and secrets before any bug draft ever leaves your machine.',
    's6.b3': 'Interact directly with the live 5-tier board below—switch 24h/7d/14d/30d windows, compare versions, and toggle Light/Dark.',
    's6.board_title': 'LIVE INTERACTIVE DEMO  ·  FAC BOARD (100% SYNTHETIC SANITIZED DATA)',
    's6.board_open': 'Open Fullscreen ↗',

    's7.meta': 'ST-07 · SHIPPING DOCK',
    's7.title': 'Try the 30-second local sandbox. Zero API keys.',
    's7.lead': 'See real parallel git worktrees, a cross-model rejection & fix loop, incremental tests, batch merge, and a generated 5-tier dashboard right on your machine.',
    's7.cmp_h1': 'Dimension', 's7.cmp_h2': 'Single-Agent Chat', 's7.cmp_h3': 'Agent Factory',
    's7.r1_1': 'Parallel throughput', 's7.r1_2': '1 task at a time', 's7.r1_3': '3–6× isolated worktrees (DAG)',
    's7.r2_1': 'Quality gate', 's7.r2_2': 'Author grades own work', 's7.r2_3': 'Cross-model review + receipt + CI',
    's7.r3_1': 'Lead model quota', 's7.r3_2': 'Exhausted mid-sprint', 's7.r3_3': '~7% weekly lead usage',
    's7.r4_1': 'Multi-repo ops', 's7.r4_2': 'Manual babysitting', 's7.r4_3': '1 single-instance daemon + patrol',
    's7.badge_label': 'Built with Agent Factory badge (copy into your README):',
    's7.contrib_title': 'Contributors',
    's7.c1_desc': 'First contributor · macOS support, ZCode & Pi engines (#2, #3)',
    's7.c2_desc': 'Codex lead support, Antigravity/DeepSeek engines & fac agents (#4)',
    'footer.note': 'MIT License · Open-source software engineering factory for AI coding agents.',
  },
  zh: {
    'nav.docs': '文档中心',
    'nav.demo': '在线看板',
    'nav.star': 'GitHub 点星',
    'ctrl.lang': 'EN',
    'ctrl.replay': '重播工位',
    'ctrl.copy': '复制',
    'ctrl.copied': '已复制 ✓',

    's0.meta': 'ST-00 · 进料斗',
    's0.title': '一个主管把关。多路工人并行施工、交叉验收、批量发版。',
    's0.lead': '把 Claude Code、Codex 或 Antigravity 从单兵聊天升级为工程化软件工厂——隔离 git worktree 并行、跨模型独立质检、增量 CI 与实机五层决策看板。',
    's0.cmd1_comment': '# 30 秒本地沙箱试玩',
    's0.cmd2_comment': '# 全局安装',
    's0.cta_demo': '体验在线五层看板',
    's0.cta_docs': '阅读架构与原理文档',
    's0.kpi1_k': '最大并行度',
    's0.kpi1_v': '3–6× DAG',
    's0.kpi2_k': '主管周额度占用',
    's0.kpi2_v': '7%',
    's0.kpi3_k': '未验合并',
    's0.kpi3_v': '0 绕闸',
    's0.kpi4_k': '本地沙箱试玩',
    's0.kpi4_v': '30秒 · 免费',

    's1.meta': 'ST-01 · 图纸拆分台',
    's1.title': '默认硬闸拆活，零重叠最大并行 DAG。',
    's1.lead': '大块任务既拖慢智能体又制造合并地狱。入队前 fac add 强制检查地盘与体量上限，并算出零冲突的并行波次。',
    's1.b1': '默认拆活硬闸：超 600 行或超 10 项地盘入队即退 2 拦截，强制拆小。',
    's1.b2': 'fac split --graph 自动查环依赖、热点争抢文件，并对未声明依赖的地盘重叠打预警。',
    's1.b3': '每份任务书自带可机核的验收判据，杜绝“看着差不多”的口头交差。',
    's1.k1': '单片上限', 's1.v1': '≤ 600 行',
    's1.k2': '冲突检测', 's1.v2': '自动 DAG',

    's2.meta': 'ST-02 · 多工位并行车间',
    's2.title': '隔离 worktree 并行施工 + 专业设计团队双轨 UI 冻结。',
    's2.lead': '最强模型主管统筹架构并带设计团队冻结 UI 令牌；高性价比工人并行在隔离工作树中编码，调度室动态均衡算力、额度与健康分。',
    's2.b1': '双轨 UI：设计团队先冻结 tokens.json、6 态规范与高保真样板，fac ui gate 硬拦野色值。',
    's2.b2': '零手工挑人：调度室按计费层级、余量、限流健康分与远程 CPU/内存自动择优派发。',
    's2.b3': '返工自动续接上下文；连续出错自动熔断回退冷启动，兼顾速度与质量。',
    's2.k1': '工作树隔离', 's2.v1': '100%',
    's2.k2': '防限流调度', 's2.v2': '动态选人',

    's3.meta': 'ST-03 · 独立质检龙门',
    's3.title': '跨模型独立审查、实跑验收与自动返工轨。',
    's3.lead': '写代码的模型绝不自己批准合并。另一家模型驱动独立审查与验收，实跑命令、留证盖戳；发现缺陷由红色分拣挡板自动打回返工轨。',
    's3.b1': '默认跨家审验：不同模型家族独立看 diff 并按功能地图实跑验证。',
    's3.b2': '任一阻断项自动合单退回原作者返工，无需人工来回粘贴报错。',
    's3.b3': '大版本发版前强制执行 fac fulltest，按能通、能用、好用、好看四维通关。',
    's3.k1': '验收回执', 's3.v1': '强校验',
    's3.k2': '真绕闸红线', 's3.v2': '0 容忍',

    's4.meta': 'ST-04 · 增量 CI 扫描通道',
    's4.title': '单件只扫变更面，合批与发版 100% 全量双平台兜底。',
    's4.lead': '单件分支按 .factory/impact.json 映射只跑受影响的自检分片；合批合并与发版始终执行完整的 Ubuntu + macOS 全量矩阵。',
    's4.b1': '单件 CI 耗时直降 40%–78%，合批与发版依然保有 100% 回归安全网。',
    's4.b2': '智能防抖：矩阵少量分片偶发失败先自动重跑 1 次，确认真红才二分排查。',
    's4.b3': '漏检熔断机制：一旦发现增量漏检超阈值，自动切回全量 CI。',
    's4.k1': '单件 CI 提速', 's4.v1': '-40% ~ -78%',
    's4.k2': '发版矩阵', 's4.v2': '100% 全量',

    's5.meta': 'ST-05 · 自动合批压机',
    's5.title': '3–5 条过验分支，一趟 CI 一次合批。',
    's5.lead': '告别逐条排队等 CI：fac land --batch 将多条零重叠过验分支压入同一合批 PR，只跑一趟双平台全量 CI，自动输出中英双语 Release Notes。',
    's5.b1': '主线保持一件一提交清晰历史，遇真实冲突自动精准二分定位，不连坐好分支。',
    's5.b2': '发版自动校验双语 README 同步与贡献者墙，重启后仅向活跃项目主控推送增量对齐提醒。',
    's5.b3': '合并完成自动回收 worktree、临时分支与过程产物。',
    's5.k1': '每波 CI 趟数', 's5.v1': '1 次合批',
    's5.k2': '双语发版说明', 's5.v2': '自动生成',

    's6.meta': 'ST-06 · 24/7 单实例巡检与实时五层看板',
    's6.title': '整台机器只跑 1 套调度与巡检。下方直接点击体验五层看板。',
    's6.lead': '多项目并行绝不起冗余进程：单实例调度室与同进程巡检统一看护所有仓库、自动修复死租约、强脱敏起草故障单，并驱动下方真实可交互的五层决策看板。',
    's6.b1': '单实例跨项目架构：1 台机器 = 1 调度室 + 1 巡检，告警按项目严格隔离不串台。',
    's6.b2': '失败关闭脱敏扫描：任何密钥、本机路径或主机名在出门前自动拦截熔断。',
    's6.b3': '下方嵌入真实 fac board 静态交互版——免安装即可切换 24h/7d/14d/30d 时间窗、做版本对比、联动浅深主题。',
    's6.board_title': '在线可交互演示  ·  FAC BOARD 五层决策看板（100% 脱敏合成数据）',
    's6.board_open': '全屏打开看板 ↗',

    's7.meta': 'ST-07 · 出货台',
    's7.title': '30 秒本地沙箱试玩，零密钥零成本。',
    's7.lead': '不花一分 API 费用、不碰真实仓库，30 秒在本地跑通并行 worktree、跨模型打回修复、增量测试、合批与五层看板全流程。',
    's7.cmp_h1': '维度', 's7.cmp_h2': '单兵 AI 对话', 's7.cmp_h3': 'Agent Factory 软件工厂',
    's7.r1_1': '并行吞吐', 's7.r1_2': '一次只做 1 件', 's7.r1_3': '3–6 路隔离 worktree 并行（DAG）',
    's7.r2_1': '质量门禁', 's7.r2_2': '作者自写自夸', 's7.r2_3': '跨模型审验 + 机核回执 + 双平台 CI',
    's7.r3_1': '主管额度消耗', 's7.r3_2': '做到一半就耗尽', 's7.r3_3': '周额度仅占约 7%',
    's7.r4_1': '多项目运维', 's7.r4_2': '人工盯守易丢活', 's7.r4_3': '全机单实例调度 + 自动巡检自愈',
    's7.badge_label': '欢迎把「Built with Agent Factory」徽章贴到你的项目 README：',
    's7.contrib_title': '贡献者墙',
    's7.c1_desc': '第一位贡献者 · macOS 兼容、ZCode 与 Pi 工人接入（#2、#3）',
    's7.c2_desc': 'Codex 主管支持、Antigravity/DeepSeek 工人与 fac agents（#4）',
    'footer.note': 'MIT 开源协议 · 面向 AI 编程智能体的工程化软件工厂。',
  },
};

export function detectLang() {
  const qs = new URLSearchParams(window.location.search);
  const q = (qs.get('lang') || '').toLowerCase();
  if (q === 'zh' || q === 'zh-cn') return 'zh';
  if (q === 'en') return 'en';
  try {
    const saved = localStorage.getItem('af-site-lang');
    if (saved === 'zh' || saved === 'en') return saved;
  } catch (_) {}
  return 'en';
}

export function applyLang(lang) {
  const dict = I18N[lang] || I18N.en;
  document.documentElement.lang = lang === 'zh' ? 'zh-CN' : 'en';
  document.querySelectorAll('[data-i18n]').forEach((node) => {
    const key = node.getAttribute('data-i18n');
    if (dict[key] !== undefined) node.textContent = dict[key];
  });
  try { localStorage.setItem('af-site-lang', lang); } catch (_) {}
}
