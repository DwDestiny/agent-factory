# fac ui gate：设计冻结、令牌合规、视觉证据与成熟宿主扩展

## 子功能

| 形态 × 入口 | 状态 |
|---|---|
| 本机命令行 × `fac ui gate freeze <模块或工作树> [--module <名>] [--root <目录>] [--json]`：核验 `.factory/design/<模块>/` 的 `tokens.json`/`tokens.css`、`states.md` 六态、参考样板、`goal-trace.json`、设计期 `ux-review.json`（含新鲜 `target_digest`）与 `.factory/ui.tsv` 定稿记录 | 本文件覆盖 |
| 本机命令行 × `fac ui gate tokens <工作树或目录> [--base <提交>] [--mode strict\|warn\|host-extend] [--host-tokens <路径>]… [--brand-allow <路径>]… [--root <目录>] [--json]`：静态扫描新增/修改前端样式里的野色值、写死超宽像素；宿主扩展模式追加宿主令牌覆写与手画品牌 SVG 拦截 | 本文件覆盖（#121） |
| 本机命令行 × `fac ui gate verify <证据目录> [--require-pair] [--root <目录>] [--json]`：核验 `manifest.json`/`measure.json`、声明宽度显式 `width` 字段优先（缺省回退文件名宽度段：末尾段优先，其次两侧分隔符夹住的中间段如 `home-390-normal.png` 取 `390`，不受 `404__normal__1440.png` 开头页面编号影响）、截图真实图像头与结构尺寸（扩展名与魔数强一致，PNG 检头+`PLTE`/`tRNS` 并解压像素按视觉等效色防空白，JPEG 检 SOF+SOS+扫描载荷+EOI，WebP 检 RIFF 长度与 VP8/VP8L/VP8X 图像帧块载荷，兼容 1×/2×/3× HiDPI）、桌面 ≥1280px 与移动 ≤430px 双宽截图、拦截 1×1 过小与纯单色空白假图、0 卡点、可选盲比回执 `pair.json` | 本文件覆盖（#141） |
| 多场景证据 × 顶层无 `manifest.json` 时递归扫描子场景目录（含 `manifest.json`/`measure.json`/`pair.json`/`shots/`/截图），逐个子场景核验并点名缺件、缺宽或卡点 | 本文件覆盖（#112） |
| 量数脚本 × `scripts/ui/measure.js`（`fac ui shots` 产出 `measure.json`，`fac ui check` 对照意见）与自检分片 `./fac selfcheck --only uimeasure`：文本包含块裁剪、独立变换、遮挡与多场景正反回归 | 本文件覆盖（#105） |
| 设计双轨 × `assets/design-team/dual-track.md`、`assets/design-team/visual-system.md`、`references/plan/design.md`：`greenfield` 从 0 冻结，`host-extend` 继承宿主令牌与官方品牌组件并核对 Host Parity | 本文件覆盖 |
| 真 Chromium 桌面/移动渲染观感、真宿主页同框一致度与人工盲比 | 替身盖不住，需带浏览器的真环境复验 |

## 怎么到这里

`fac ui gate` 由 `scripts/fac` 的 `ui` 分派到 `scripts/ui/gate.py`（三个子命令：`freeze`、`tokens`、`verify`；另有同级的 `scripts/ui/shots.mjs`、`scripts/ui/check.py`、`scripts/ui/pair.py` 负责截双宽图、核对量数与盲比）。`freeze` 调同级 `scripts/ui/ux.py` 做目标链路与体验评分核验；`scripts/ui/ux.py` 是内部实现脚本，面向业务仓的用户命令一律写 `fac ui ux init-trace|validate-trace|digest|check`（由 `scripts/fac` 的 `ui` 转发同一实现）。三个子命令先看项目 `.factory/config` 或环境变量（环境变量优先）：`FAC_UI=no`（`off`/`false`/`0` 同义，纯命令行项目）或 `FAC_UI_DESIGN=off`（`no`/`false`/`0` 同义）时自动放行退 0；否则缺项、违规或用法错误退 2。

视觉证据的来源是 `fac ui shots`：按页面清单截桌面宽（≥1280px）与移动宽（≤430px）并写 `manifest.json`、`measure.json`；`scripts/ui/measure.js` 检出 `overlap`、`clipped`、`contrast`、`misaligned`、`overflow-x`、`tap-size`、`broken-img`、`placeholder` 八类（`console` 不归 measure，控制台/页面报错由 `shots.mjs` 记进 `manifest.json` 的 `consoleErrors`/`failedRequests`）；`placeholder` 里 `lorem ipsum`/`[object Object]` 标 `卡点`，`TODO:`/`FIXME:` 与独立渲染值 `undefined`/`NaN` 标 `改善` 提醒；埋点像素（宽高都 ≤2px）与整张落在视口左/上/右外的藏图 404 不算破图，每屏每宽都要有独立非空截图文件。判级与执行分两家：`measure.js` 按阈值把 `overlap`、`clipped`、`contrast`、`tap-size` 与上下文占位词判成 `"卡点"` 或 `"改善"`，`verify.py` 对这几类按 `level` 分层执行（`"卡点"` 或缺/未知 `level` 拦，`"改善"` 只提醒）；整页 `overflow-x`、`console-error`、`page-error`、`broken-img` 以及 `placeholder` 里命中 `lorem ipsum`/`[object Object]` 的条目由 `verify.py` 无视 `level` 强制拦截，手改成 `level:"改善"` 也照拦。`fac ui check` 用同一份量数核对模型意见（量到了、编造、要人看、没写种类照留），`fac ui pair` 做新旧左右随机盲比，`score --out-json` 写 `pair.json` 回执。

`#105` 的文本包含块裁剪在 `scripts/ui/measure.js` 的遮挡检测里：文字矩形先沿 CSS 包含块链逐级、横竖两轴独立裁剪成实际可见部分，再算遮挡；`position: absolute` 跳过 static 祖先，`position: fixed` 只认建立 fixed 包含块的祖先，`transform`/`perspective`/`filter`/`backdrop-filter` 非 `none`、`contain` 含 `paint`/`layout`/`strict`/`content`、独立变换 `translate`/`rotate`/`scale` 非 `none`，或 `will-change` 列了 `transform`/`perspective`/`filter`/`backdrop-filter`/`translate`/`rotate`/`scale` 之一，都算建立包含块。第 4 步截断检测仍用未裁剪原始矩形，因此 `text-overflow: ellipsis` 不再误报 `overlap`，绝对/固定定位文本也不会被非包含块祖先误裁漏报。

`#112` 的 `fac ui gate verify` 兼容两种证据目录：顶层有 `manifest.json` 时按单场景核验；顶层没有时递归找子场景目录（含 `manifest.json`/`measure.json`/`pair.json`、`shots/` 子目录或直接截图文件，跳过隐藏目录与 `shots` 自身），逐个场景核验并把每个子场景的缺件、缺宽、卡点点名到 `子场景 <相对路径>：…`；任一子场景不过整次退 2。

`#141` 的截图真实头核验只用 Python 标准库：`inspect_image()` 先强制扩展名与文件头魔数一致——`.png` 必须以 `PNG_SIGNATURE` 开头，`.jpg`/`.jpeg` 必须以 `\xff\xd8`（SOI）开头，`.webp` 必须以 `RIFF....WEBP` 开头，否则报「扩展名 `.<ext>` 与文件头格式不符」退 2；其他无扩展名文件仍按魔数分派并走完整结构校验。PNG 校验 8 字节魔数与首块长度 13 的 `IHDR`，核验 `IEND` 长度 0、CRC32（标准值 `0xAE426082`）且 `IEND` 后不得有多余尾部垃圾字节，解析并在 `IDAT` 前保存可选 `tRNS`（与 `PLTE` 一样严格校验 CRC32 与截断；索引色按索引给 alpha、超出 `tRNS` 长度的索引默认不透明 255，灰度 `tRNS` 长 2 字节表示透明灰度值，RGB `tRNS` 长 6 字节表示透明 RGB 值），流式受限解压 `IDAT`（带 decompression bomb 防护，支持 8/16-bit 灰度/真彩/索引/带 alpha、PNG 滤波器 `0..4` 与隔行 `interlace=1`）。索引色 `color_type=3` 必须存在合法 `PLTE` 块：位于 `IHDR` 之后、第一个 `IDAT` 之前、不得重复，长度 `>0`、为 3 的倍数且 `<=768`（最多 256 项）；读到 `IDAT` 时仍无合法 `PLTE`、`PLTE` 不合法或出现在 `IDAT` 之后，报「PNG 索引色缺少合法 PLTE 块」退 2；像素索引超出 `PLTE` 项数报「PNG 调色板索引越界」退 2。纯单色空白判定按视觉等效色而非原始索引/隐藏 RGB：调色板 PNG 把每个索引按 `PLTE`（及可选 `tRNS`）展开成 `(r,g,b,a)`，不同索引指向同一视觉颜色（如两项都白或都透明）仍判 `solid=True`；带 Alpha 的灰度+Alpha/RGBA（`color_type=4/6`，含 8/16-bit）凡 `alpha==0` 一律归一为同一个透明键，整张全透明图即使底层 RGB/灰度黑白各半也判 `solid=True`，非零 alpha 遇到首个视觉不同像素立即短路判非纯色；灰度/RGB 配合法 `tRNS` 时命中透明色的像素同样归一为透明键，无 `tRNS` 时保留原有字节快路径。JPEG 解析 `FFD8` 与 `SOF0..SOF15`（排除 `DHT`/`DAC`/`JPG`，宽高与分量 > 0）后继续扫描，必须读到长度 `>=6` 且完整读完的 `SOS`（`0xDA`），`SOS` 之后必须有至少 1 字节真实熵编码扫描载荷（正确跳过字节填充 `\xff\x00` 与重启标记 `\xff\xd0..\xff\xd7`）并存在合法 `EOI`（`\xff\xd9`），缺少 `SOF`/`SOS`/扫描数据/`EOI` 一律报错拦截。WebP 校验 `RIFF` 声明长度 `>=12` 且实际文件长度 `>= 8+riff_size`（防截断）：`VP8 ` 块要求 `size > 10`、签名 `\x9d\x01\x2a`、宽高 > 0；`VP8L` 块要求 `size > 5`、签名 `0x2F`、宽高 > 0；`VP8X` 扩展容器解析画布宽高后继续遍历后续块，必须至少有一个合法图像帧块（合法 `VP8 `、合法 `VP8L`，或 `size > 16` 且内嵌合法 `VP8 `/`VP8L` 帧块的 `ANMF`）才放行，仅有 `VP8X` 头的空壳直接拦截。非合法图像文件（纯文本假 `.png`、截断损坏头、17 字节纯头 JPEG、空 `VP8X` 等）报「不是合法图像文件」退 2；真实宽 `<300` 或高 `<200`（如 `1x1`）退 2 并写出实际尺寸；声明宽度 `declared_w` 按优先级取：`manifest.json` 条目的显式 `width`/`宽`/`viewport`/`vw`/`widths` 字段优先，只要给出有效正整数就只采用显式值，不再叠加文件名里的数字；未给显式宽度时才回退文件名，按 `file`/`文件`/`path`/`文件名` 优先于 `name` 只取第一个命中的宽度列表，且按两级优先级解析文件名宽度：先匹配末尾宽度段（优先 `__<3-4位数字>(?:px)?$`，其次 `(?:[_-])<3-4位数字>(?:px|x<3-4位数字>)?$`，或带单位/尺寸后缀的 `^<3-4位数字>(?:px|x<3-4位数字>)$`），`404__normal__1440.png` 只取末尾 `1440`；仅当末尾段未命中时，再匹配两侧均被分隔符夹住的中间宽度段 `(?<=[_-])<3-4位数字>(?:px|x<3-4位数字>)?(?=[_-])`，如 `home-390-normal.png` 命中中间 `-390-` → `[390]`；开头的页面编号（如 `404__normal.png` 与 `404__normal__1440.png` 的 `404`、`500-error-390.png` 的 `500`）和裸数字文件名（`shots/404.png`）因数字前没有 `[_-]` 分隔符仍返回 `[]`，不把页面编号当宽度；`shots/404.png` 未写 `width` 时按真实像素宽度参与判定。`declared_w` 必须匹配真实宽度 `declared_w × k`（`k ∈ {1,2,3}`，容差 `4 × k`，覆盖普通 1× 与 Retina 2×/3×），不匹配报「真实尺寸 `<real_w>x<real_h>` 与声明宽度 `<declared_w>` 不符」退 2；整张纯白/纯黑/单色空白的 PNG 报「纯单色空白假图」退 2；条目和文件名都未写宽度时按真实像素宽度参与桌面（≥1280）/移动（≤430）双宽判定。

`#121` 的成熟宿主 `host-extend` 模式：`.factory/ui-host.json`、`.factory/design/<模块>/host.json` 或 `.factory/ui.tsv` 里的 `mode=host-extend`，以及命令行 `--mode host-extend` 或 `--host-tokens` 启用。合法配置键只有 `mode`、`host_tokens`、`brand_allow`、`module_dirs`（值为字符串或字符串列表）；`mode` 省略时默认 `greenfield`，只允许 `greenfield`/`host-extend`，显式写 `""`、`null`、非字符串、未知值、未知键或断链配置软链接均 fail-closed 报错退 2。生效模式为 `host-extend` 时必须提供有效 `host_tokens`：缺字段、空串、空列表、路径不存在/是目录/读不了/无 `--*` 自定义变量、字段类型错均退 2 并点名配置来源。启用后 `host-token-override` 禁止业务模块重定义宿主 `host_tokens` 里已有的 `--*` 变量（纯增量变量如 `--mod-card-gap` 与 `var(--宿主令牌)` 引用放行）；`hand-drawn-brand` 拦截手画品牌 `<svg>`（起始标签属性、`<title>` 品牌词，以及文件名/组件名命中 `brand`/`logo`/`lockup`/`wordmark`/`brandmark` 线索的内联 SVG），`brand_allow` 列出的官方品牌组件文件放行；两者都可用 `.factory/ui-tokens-ok` 按 `路径:规则` 白名单放行。`module_dirs` 非空时 `host-token-override` 与 `hand-drawn-brand` 只扫这些业务模块目录（路径不存在、不是目录或越出项目根退 2；野色值/超宽像素仍全项目扫）；`--mode host-extend` 按 strict 拦截，`--mode warn` 只警告不拦截、退 0。

`#121` 同时把双轨设计流程分两种模式：`greenfield` 按双轨从 0 冻结 `tokens.json`/`tokens.css` 与关键页高保真样板；`host-extend`（成熟宿主加模块/页面）先登记宿主基线令牌与官方品牌组件，复用宿主壳层、页头/内容列与基础控件，不另造第二套样式体系；设计轨出 `.factory/design/<模块>/` 冻结包（`tokens.json`/`tokens.css`、`states.md` 六态、`golden/`，`host-extend` 另附 `host.json`）并写 `.factory/ui.tsv` 定稿记录，工程轨只照冻结物接线；设计子代理按 `assets/design-team/ui-critic.md` 做 Host Parity（同宽并排核对 Logo 几何、页头高度与左边线、正文水平边距、主/次按钮高度与圆角、容器边框与信息密度，脱档算阻断）。

## 怎么操作

先照 `../SKILL.md` 的“启动”搭好夹具，再在临时项目里真跑正反样本（不需要真浏览器）：

```bash
[ -n "${FACTORY_ROOT:-}" ] && [ -n "${VF_EV:-}" ] || { echo '先 source <夹具>/env'; exit 1; }
# 设计冻结包：缺件退 2，补齐 tokens/states.md/参考样板/goal-trace.json/ux-review.json/ui.tsv 后放行
T="$(mktemp -d)"; P="$T/proj"; mkdir -p "$P/.factory/design/home"
printf ':root{--color-bg:#fff;}\n' > "$P/.factory/design/home/tokens.css"
printf '正常 空态 加载 出错 超长或大数据 移动或窄屏\n' > "$P/.factory/design/home/states.md"
printf '<html>x</html>\n' > "$P/.factory/design/home/reference.html"
printf 'home\t定稿\n' > "$P/.factory/ui.tsv"
cat > "$P/.factory/design/home/goal-trace.json" <<'JSON'
{
  "v": 1,
  "module": "home",
  "source": "map.md",
  "goals": [
    {
      "id": "G1",
      "system": "订单工作台",
      "role": "运营专员",
      "action": "筛选待发货订单并批量打印面单",
      "handoff": "仓储履约系统",
      "in_scope": true,
      "entry_pages": ["orders"],
      "feature_maps": ["fulfillment"]
    }
  ],
  "glossary": {"面单": "仓库出库用的快递运单"}
}
JSON
DG="$(bash "$FACTORY_ROOT/scripts/fac" ui ux digest "$P/.factory/design/home" --json | python3 -c "import sys,json;print(json.load(sys.stdin)['digest'])")"
cat > "$P/.factory/design/home/ux-review.json" <<JSON
{
  "v": 1,
  "stage": "design",
  "dimensions": {
    "D1_goal": {"max": 18, "score": 18, "evidence": "目标覆盖完整"},
    "D2_flow": {"max": 16, "score": 16, "evidence": "主流程闭环"},
    "D3_copy": {"max": 16, "score": 16, "evidence": "叫法与术语表一致"},
    "D4_ux": {"max": 15, "score": 15, "evidence": "6 态均有出路"},
    "D5_visual": {"max": 15, "score": 15, "evidence": "与样板一致"},
    "D6_reality": {"max": 20, "score": 20, "evidence": "真实数据无占位"}
  },
  "vetos": [],
  "veto_triggered": false,
  "findings": [],
  "goals_checked": ["G1"],
  "goals_missing": [],
  "questions_answered": {"Q1":"a","Q2":"a","Q3":"a","Q4":"a","Q5":"a","Q6":"a","Q7":"a","Q8":"a","Q9":"a","Q10":"a"},
  "target_digest": "$DG"
}
JSON
bash "$FACTORY_ROOT/scripts/fac" ui gate freeze "$P" --root "$P" --json > "$VF_EV/ui-gate-freeze.json" 2>&1
# 令牌扫描：野色值 strict 退 2；宿主扩展重定义宿主变量、手画品牌 SVG 也退 2
printf '.x{color:#123456;}\n' > "$P/app.css"
bash "$FACTORY_ROOT/scripts/fac" ui gate tokens "$P" --root "$P" --mode strict > "$VF_EV/ui-gate-tokens.log" 2>&1; [ $? = 2 ]
# 视觉证据：桌面/移动两张独立截图 + measure.json 0 卡点；多场景缺一子目录也退 2
bash "$FACTORY_ROOT/scripts/fac" ui gate verify "$VF_EV/ui-shots" --json > "$VF_EV/ui-gate-verify.json" 2>&1
# 完整回归（包含块裁剪、独立变换、多场景、宿主扩展 F1–F4 / R1–R4、白名单与注释正反用例）
bash "$FACTORY_ROOT/scripts/selfcheck.sh" --only uimeasure > "$VF_EV/uimeasure.log" 2>&1
```

`fac ui gate freeze` 核验 `.factory/design/<模块>/`（非空 `tokens.json` 或非空 `tokens.css`、`states.md` 六态关键词“正常/空态/加载/出错/超长或大数据/移动或窄屏”、至少一份非空 `.html`/`.tsx`/`.vue`/`.jsx`/`.png`/`.webp` 或 `reference.*` 样板、`goal-trace.json` 经 `fac ui ux validate-trace <goal-trace.json>` 校验、设计期 `ux-review.json` 经 `fac ui ux check <ux-review.json> --stage design --mod-dir <mod_dir> --trace <goal-trace.json> --root .` 机算通过且含新鲜 `target_digest`）及 `.factory/ui.tsv` 中含模块名与“定稿”的记录。`fac ui gate tokens` 默认扫相对 `--base`（缺省主线/HEAD）的新增修改行与未跟踪前端文件；`--mode strict` 有违规退 2，`--mode host-extend` 启用宿主扩展并按 strict 拦截，`--mode warn` 列出问题但退 0。`fac ui gate verify` 核验 `manifest.json` 的条目/宽度（显式 `width`/`宽`/`viewport`/`vw`/`widths` 优先，缺省才回退文件名宽度段（末尾段优先并兼容中间分隔宽度段如 `home-390-normal.png`，不受 `404__normal__1440.png` 等页面编号影响））与无 `error`/`measureError`/`consoleErrors`/`failedRequests`、截图真实图像头、结构载荷与像素尺寸（扩展名与魔数强一致，PNG 检头、索引色必检 `PLTE`/可选 `tRNS` 并流式解压像素按视觉等效色防空白（全透明也拦），JPEG 检 `SOF`+`SOS`+扫描载荷+`EOI`，WebP 检 RIFF 声明长度与 `VP8`/`VP8L`/`VP8X` 帧块载荷；兼容 1×/2×/3× HiDPI，拦 1×1 过小、纯单色空白假图与伪装/空壳）、桌面与移动两张独立非空截图文件、`measure.json` 中 0 卡点（判级与执行分两家：`overflow-x`/`console-error`/`page-error`/`broken-img` 是强制拦截集合，`placeholder` 里 `detail`/`text` 命中 `lorem ipsum`/`[object Object]` 的条目同样强制拦截，这几类即使标 `改善` 也不豁免；`overlap`/`clipped`/`contrast`/`tap-size` 与上下文占位词（`TODO:`/`FIXME:`、`undefined`/`NaN`）由 `measure.js` 判级，`verify` 按条目 `level` 分层，缺/未知 `level` 按卡点、显式 `改善` 放行只提醒；顶层 `counts` 非 0 仍硬拦）；传 `--require-pair` 时还要求 `pair.json` 结论为赢或平。

## 容易看错的地方

- `fac ui gate verify` 的顶层目录没有 `manifest.json` 并不等于没证据：它会按多场景扫描子目录；只放一个 `shots/` 或只放 `pair.json` 的残缺子场景也会被列出并点名缺件，不能当成通过。
- `fac ui gate verify` 不只查截图文件存在且非空：声明宽度先取显式 `width` 等字段，缺省才认文件名宽度段：末尾段优先（`404__normal__1440.png` 取 `1440` 不取 `404`，裸数字 `404.png` 不取 `404` 而按真实宽度），末尾段未命中时兼容两侧分隔符夹住的中间段（`home-390-normal.png` 取 `390`，`404__normal.png` 前无分隔符仍不取 `404`）；PNG 读文件头、校验索引色 `PLTE`/`tRNS` 并流式解压像素按 `PLTE`/`tRNS`/Alpha 视觉等效色检查纯单色空白（整张全透明也算空白假图，索引色缺合法 `PLTE` 或索引越界按非法图像拦），JPEG 需 `SOF`+`SOS`+非空扫描载荷+`EOI`，WebP 需合法 RIFF 长度与 `VP8`/`VP8L`/`VP8X` 图像帧块载荷，且扩展名与魔数必须一致；声明宽度允许 1×/2×/3× HiDPI 缩放（容差 `4×k`），但 1×1 过小图、纯文本假 `.png`、17 字节纯头 JPEG、空 `VP8X` 空壳、扩展名伪装和整张纯单色空白 PNG 一律退 2。
- `measure.js` 的遮挡检测用“沿包含块链裁剪后的可见文字矩形”，第 4 步截断检测用原始矩形；只改其中一处会让省略号文本误报 `overlap` 或让绝对/固定定位文本被误裁漏报。
- `host-extend` 的配置校验是 fail-closed：`hostTokens` 这类拼错的键、非法/空/null/非字符串 mode、缺/空串/空列表/路径不存在/目录/读不了/无 `--*` 定义的 `host_tokens`、不在项目内/不存在/不是目录的 `module_dirs`、断链配置软链接都退 2；`module_dirs` 只限定 `host-token-override` 与 `hand-drawn-brand`，野色值/超宽像素仍照全项目扫；只有 `brand_allow` 里的官方品牌组件（或 `.factory/ui-tokens-ok` 白名单）能放行手画品牌 SVG，普通 `aria-label="Close"` 图标不算品牌。
- `greenfield` 与 `host-extend` 不是两套命令：同一套 `fac ui gate tokens/verify/freeze` 中，`host-extend` 由 `tokens` 的配置/参数切换宿主扩展校验，`freeze`/`verify` 用法不变；`FAC_UI=no` 或 `FAC_UI_DESIGN=off` 时三子命令自动放行。
- 设计双轨的冻结包与 `.factory/ui.tsv` 是工人接线的定稿基准：工人不得私造野色值、野字体、手画品牌 Logo 或绕开宿主 `PageHeader`/内容列/基础控件自造副本；Host Parity 任一脱档都算阻断。
- （T01）`fac ui ux init-trace --out <目标>` 在目标文件已存在时默认拒绝覆盖退 2（原文件保持不动，`--json` 回 `ok:false`），只有显式加 `--force` 才允许覆盖。
- （T02）`fac ui ux digest` 与设计期 `fac ui ux check`（核算 `target_digest` 时走 `compute_design_digest`）拦截**模块目录自身**（`.factory/design/<模块>`）是软链接，以及模块内目录/文件软链断链或指向模块外的软链；但**父目录 `.factory/design` 本身是软链接**不在 `digest`/`check` 的拦截范围：单跑 `fac ui ux digest`/`fac ui ux check` 在 `.factory/design` 为有效父目录软链且模块目录非软链时仍退 0。**父目录 `.factory/design` 本身是软链接**（及模块目录自身软链接）由 `fac ui gate freeze` 拒冻退 2、`fac adopt`（文本与 `--json` 将 `ux_standard` 标为 `missing`，不含 `symlink_escape` 字样；`symlink_escape` 为底层 `scripts/adopt_deep_audit.py` `inspect_ux_standard` 返回的内部 `missing_or_failed` 细项）、`fac report` 记 `design_invalid`。
- （T03）`findings` 的严重度 `低` 归一为 `轻` 放行（与 `轻`/`minor`/`low`/`建议` 同为允许级别，阻断/中危仍拦）；`goal-trace.json` 与 `ux-review.json` 顶层 `v` 严格要求整数 `1`（`type(v) is int`，`true`/`"1"` 都退 2）。
- （T04/T05）`fac ui gate freeze` 拦截 `init-trace` 默认占位 `goal-trace.json`（`system`/`role`/`action`/`handoff` 仍是默认占位四字段）；令牌与样板不是见到 0 字节就拦：令牌按 `tokens.json` 优先核验（存在时须为合法非空 JSON 对象，存在但 0 字节/空对象/非法 JSON 即使旁有非空 `tokens.css` 也退 2），仅缺 `tokens.json` 时才看 `tokens.css`（缺失或去空白为空退 2），按此读取顺序只有全部令牌文件（`tokens.json`/`tokens.css`）都缺失或为 0 字节/空、或者没有任何一份非空参考样板时，`fac ui gate freeze` 才报错退 2（合法非空 `tokens.json` 旁存在 0 字节 `tokens.css`、或合法非空 `reference.html` 旁存在 0 字节 `empty.html`，`freeze` 仍放行退 0）；设计期缺 `goal-trace.json` 时把「设计期必须提供有效的 goal-trace.json」排最前，不误报 `STALE_DIGEST`；漏答必答题精确点名题号（如「缺少必答题或答案为空：Q10」）；修复提示统一给业务仓可直跑的 `fac ui ux ...`。
- （T06）`_tmp` 或 `_tmp/evidence` 目录本身为软链接（含指向工作树内/外）时，由结果表证据路径核验（`scripts/forms.py` `norm_evidence`，即 `form check`/`form submit` 等结果表入口）fail-closed 拒收（报「证据目录 _tmp/evidence 是软链接或指到了工作树外」）；单独直接调用 `fac ui ux check --stage product` 或 `fac fulltest check` 不自带该父目录软链拦截，须换成真实目录走结果表流程，正常证据照收。
- 自检 `./fac selfcheck --only uimeasure` 只验脚本和替身能覆盖的规则，不证明真浏览器里的渲染观感；真页面要带 Chromium 跑 `fac ui shots` 并人验双宽截图。
