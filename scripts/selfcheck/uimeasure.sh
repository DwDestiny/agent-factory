echo "== 量数"
# 量数 scripts/ui/measure.js 和核对 scripts/ui/check.py。假页面在 node 里量（框和算好的样式由用例直接给，不走排版）；
# 真排版的测试页要有本机 Chrome 或 Chromium 才跑，没有就跳过说一声；窄屏套在 iframe 里量，量到的宽不是要的宽算红。假页面：node fake.js <measure.js>，一条用例不对退出 1
um="$T/um"; mkdir -p "$um"; cp "$H/scripts/ui/check.py" "$um/check.py"
have_node=1; command -v node >/dev/null 2>&1 || have_node=0
[ "$have_node" = 1 ] || echo "  跳过 量数·假页面：这台机器没有 node"
cat > "$um/fake.js" <<'JS'
// 假的页面：每个元素的框、算好的样式由用例直接给，不走排版。用法：node fake.js <measure.js>
const fs = require("fs"), vm = require("vm");
const sb = {}; vm.runInNewContext(fs.readFileSync(process.argv[2], "utf8"), sb); const measure = sb.uiMeasure;
const BASE = { display: "block", position: "static", visibility: "visible", opacity: "1", overflowX: "visible", overflowY: "visible", color: "rgb(0, 0, 0)",
  backgroundColor: "rgba(0, 0, 0, 0)", backgroundImage: "none", textOverflow: "clip", whiteSpace: "normal", fontSize: "16px", fontWeight: "400", cssFloat: "none",
  alignItems: "normal", borderLeftWidth: "0px", borderRightWidth: "0px", borderTopWidth: "0px", borderBottomWidth: "0px", webkitLineClamp: "none",
  borderTopLeftRadius: "0px", borderTopRightRadius: "0px", borderBottomLeftRadius: "0px", borderBottomRightRadius: "0px" };
function E(o) {
  const e = { nodeType: 1, tagName: (o.tag || "div").toUpperCase(), attrs: Object.assign({}, o.attrs || {}), childNodes: [], parentNode: null,
    getBoundingClientRect() { return { left: o.x, top: o.y, width: o.w, height: o.h }; },
    getAttribute(n) { return n in this.attrs ? this.attrs[n] : null; }, hasAttribute(n) { return n in this.attrs; },
    get textContent() { return this.childNodes.map((c) => (c.nodeType === 3 ? c.data : c.textContent)).join(""); },
    clientWidth: o.w, clientHeight: o.h, scrollWidth: o.sw === undefined ? o.w : o.sw, scrollHeight: o.sh === undefined ? o.h : o.sh, cs: Object.assign({}, BASE, o.cs || {}) };
  if ("complete" in o) e.complete = o.complete; if ("naturalWidth" in o) e.naturalWidth = o.naturalWidth;
  if (o.id) e.attrs.id = o.id; if (o.cls) e.attrs.class = o.cls;
  (o.kids || []).forEach((k) => { k.parentNode = e; e.childNodes.push(k); });
  return e;
}
function T(parent, data, rects) {   // rects：每行一个 [x, y, 宽, 高]，给成浏览器那种 DOMRect 的样子
  const t = { nodeType: 3, data, parentNode: parent, rects: rects.map((r) => ({ left: r[0], top: r[1], width: r[2], height: r[3], right: r[0] + r[2], bottom: r[1] + r[3] })) };
  parent.childNodes.push(t); return t; }
const rad = (n) => ({ borderTopLeftRadius: n + "px", borderTopRightRadius: n + "px", borderBottomLeftRadius: n + "px", borderBottomRightRadius: n + "px" });
const WHITE = { backgroundColor: "rgb(255, 255, 255)" }, WIDE = 1440;
function page(kids, sw) {   // 量一遍：m(宽, 竖向滚动) 返回量出来的数组
  const body = E({ tag: "body", x: 0, y: 0, w: WIDE, h: 2000, kids: kids });
  const html = E({ tag: "html", x: 0, y: 0, w: WIDE, h: 2000, sw: sw || WIDE, kids: [body] });
  const document = { documentElement: html, body, createRange() { return { selectNodeContents(n) { this.n = n; }, getClientRects() { return this.n.rects || []; } }; } };
  return (width, scrollY) => measure({ page: "t", state: "", width: width || WIDE, document, view: { innerWidth: width || WIDE, innerHeight: 800, scrollY: scrollY || 0, getComputedStyle: (e) => e.cs } });
}
const cases = [], add = (name, defect, run) => cases.push({ name, defect, run });
const of = (out, kind) => out.filter((f) => f.kind === kind), only = (out, kind, word) => out.filter((f) => f.kind === kind && String(f.detail).indexOf(word) >= 0);
const boxOk = (f) => Array.isArray(f.box) && f.box.length === 4 && ["page", "state", "width", "kind", "selector", "text", "box", "detail", "level"].every((k) => k in f) && (f.level === "卡点" || f.level === "改善");
const shape = (out) => out.every(boxOk);

// 埋的毛病：每一种都要量到
add("d1 人名横向截断、没有省略号", 1, () => { const c = E({ x: 10, y: 10, w: 200, h: 40, cs: { overflowX: "hidden" }, id: "name" }); T(c, "王小明 发来的消息", [[10, 20, 260, 16]]);
  const out = page([c])(); return only(of(out, "clipped"), "clipped", "没有省略号").length === 1 && of(out, "clipped")[0].level === "卡点" && of(out, "clipped")[0].selector === "div#name" && shape(out); });
add("d2 截断但有省略号：只算改善", 1, () => { const c = E({ x: 10, y: 10, w: 200, h: 40, cs: { overflowX: "hidden", textOverflow: "ellipsis" } }); T(c, "王小明 发来的消息", [[10, 20, 260, 16]]);
  const out = page([c])(); return of(out, "clipped").length === 1 && of(out, "clipped")[0].level === "改善" && String(of(out, "clipped")[0].detail).indexOf("有省略号") >= 0; });
add("d3 竖向截断：第三行被切", 1, () => { const c = E({ x: 10, y: 10, w: 200, h: 40, cs: { overflowY: "hidden" } }); T(c, "一二三四五六", [[10, 10, 200, 16], [10, 30, 200, 16], [10, 50, 200, 16]]);
  const out = page([c])(); return of(out, "clipped").length === 1 && of(out, "clipped")[0].level === "卡点" && String(of(out, "clipped")[0].detail).indexOf("竖向") === 0; });
add("d4 灰字对比度 2.6", 1, () => { const c = E({ x: 0, y: 0, w: 200, h: 40, cs: { color: "rgb(160, 160, 160)" } }); T(c, "次要说明", [[10, 10, 100, 16]]);
  const out = page([c])(); const f = of(out, "contrast"); return f.length === 1 && f[0].level === "改善" && String(f[0].detail).indexOf("2.6") === 4; });
add("d5 很淡的字对比度 1.2：卡点", 1, () => { const c = E({ x: 0, y: 0, w: 200, h: 40, cs: { color: "rgb(230, 230, 230)", ...WHITE } }); T(c, "水印", [[10, 10, 100, 16]]);
  const out = page([c])(); const f = of(out, "contrast"); return f.length === 1 && f[0].level === "卡点" && String(f[0].detail).indexOf("1.2") === 4; });
add("d6 同一排三张卡，第三张矮", 1, () => { const row = E({ x: 0, y: 100, w: 1000, h: 240, kids: [0, 310, 620].map((x, i) => E({ x, y: 100, w: 300, h: i === 2 ? 200 : 220, cls: "card" })) });
  const out = page([row])(); const f = of(out, "misaligned"); return f.length === 1 && String(f[0].selector).indexOf("div.card:nth-of-type(3)") >= 0 && String(f[0].detail).indexOf("高度") >= 0; });
add("d7 同一排圆角不一样", 1, () => { const row = E({ x: 0, y: 400, w: 400, h: 40, kids: [0, 100, 200].map((x, i) => E({ x, y: 400, w: 80, h: 32, cls: "chip", cs: rad(i === 2 ? 0 : 8) })) });
  const out = page([row])(); const f = of(out, "misaligned"); return f.length === 1 && String(f[0].selector).indexOf("div.chip:nth-of-type(3)") >= 0 && String(f[0].detail).indexOf("圆角") >= 0; });
add("d8 同一排顶边不齐", 1, () => { const row = E({ x: 0, y: 500, w: 400, h: 60, kids: [0, 100, 200].map((x, i) => E({ x, y: i === 1 ? 506 : 500, w: 80, h: 40, tag: "button", cls: "btn" })) });
  const out = page([row])(); const f = of(out, "misaligned"); return f.length === 1 && String(f[0].selector).indexOf("button.btn:nth-of-type(2)") >= 0 && String(f[0].detail).indexOf("顶边") >= 0; });
add("d9 整页横向溢出", 1, () => { const out = page([E({ x: 0, y: 0, w: 1600, h: 100 })], 1512)(); const f = of(out, "overflow-x");
  return f.length === 1 && String(f[0].detail).indexOf("72") >= 0 && f[0].level === "卡点"; });
add("d10 按钮被有背景的块盖住一半多", 1, () => { const b = E({ x: 100, y: 500, w: 120, h: 40, tag: "button", id: "buy" }), p = E({ x: 150, y: 500, w: 200, h: 60, cls: "banner", cs: WHITE });
  const out = page([b, p])(); const f = of(out, "overlap"); return f.length === 1 && f[0].selector === "button#buy" && f[0].level === "卡点" && String(f[0].detail).indexOf("58%") >= 0; });
add("d11 文字被色块压住", 1, () => { const p = E({ x: 100, y: 600, w: 200, h: 20 }); T(p, "一段说明文字", [[100, 600, 200, 16]]); const t = E({ x: 120, y: 596, w: 160, h: 24, cls: "tag", cs: WHITE });
  const out = page([p, t])(); const f = of(out, "overlap"); return f.length === 1 && f[0].level === "卡点" && String(f[0].detail).indexOf("80%") >= 0; });
add("d12 透明的整块链接压在按钮上", 1, () => { const b = E({ x: 100, y: 500, w: 120, h: 40, tag: "button", id: "buy" }), a = E({ x: 100, y: 500, w: 120, h: 40, tag: "a", cls: "stretched", attrs: { href: "#" }, cs: { position: "absolute" } });
  const out = page([b, a])(); const f = of(out, "overlap"); return f.length === 1 && f[0].selector === "button#buy" && f[0].level === "卡点"; });
add("d13 角标压到标题的字", 1, () => { const w = E({ x: 0, y: 0, w: 300, h: 200, cs: { position: "relative" }, kids: [] }), c = E({ x: 0, y: 0, w: 300, h: 200, tag: "a", cls: "card", attrs: { href: "#" } });
  T(c, "标题文字", [[100, 90, 120, 20]]); w.childNodes.push(c); c.parentNode = w; const b = E({ x: 100, y: 90, w: 40, h: 20, cls: "badge", cs: Object.assign({ position: "absolute" }, WHITE) }); w.childNodes.push(b); b.parentNode = w;
  const out = page([w])(); const f = of(out, "overlap"); return f.length === 1 && f[0].level === "卡点" && String(f[0].detail).indexOf("33%") >= 0; });
add("d14 粘顶栏盖住排在它后面的内容", 1, () => { const h = E({ x: 0, y: 0, w: 1440, h: 60, tag: "header", cls: "nav", cs: Object.assign({ position: "fixed" }, WHITE) }), d = E({ x: 100, y: 30, w: 200, h: 40, cls: "late" });
  T(d, "第一行", [[100, 40, 200, 16]]); const out = page([h, d])(); const f = of(out, "overlap"); return f.length === 1 && String(f[0].selector).indexOf("div.late") >= 0 && f[0].level === "卡点"; });
add("d15 窄屏上两个 14×14 的图标链接挨着", 1, () => { const a = E({ x: 10, y: 10, w: 14, h: 14, tag: "a", cls: "icon", attrs: { href: "#" } }), b = E({ x: 26, y: 10, w: 14, h: 14, tag: "a", cls: "icon", attrs: { href: "#" } });
  const out = page([a, b])(390); const f = of(out, "tap-size"); return f.length === 2 && f[0].level === "卡点" && f[0].width === 390 && String(f[0].detail).indexOf("14×14") === 0; });
// 真排版页上查出来的三处（2026-12-16）：多行文字的框合并错了（三行以上把左、上边界重复加进去，报成横向截断；一行时竖向的根本不比）；
// 文字被自己所在那一块里面的子元素（定位的色块、角标）压住，被 related 一刀跳过
add("d16 三行文字，第三行被切", 1, () => { const c = E({ x: 10, y: 10, w: 200, h: 36, cs: { overflowX: "hidden", overflowY: "hidden" } }); T(c, "一二三四五六七八九十", [[10, 10, 192, 19], [10, 28, 192, 19], [10, 46, 16, 19]]);
  const out = page([c])(); const f = of(out, "clipped"); return f.length === 1 && String(f[0].detail).indexOf("竖向截断") === 0 && f[0].level === "卡点" && shape(out); });
add("d17 一行字被竖向切掉", 1, () => { const c = E({ x: 10, y: 10, w: 200, h: 12, cs: { overflowY: "hidden" } }); T(c, "一行字", [[10, 14, 64, 19]]);
  const out = page([c])(); const f = of(out, "clipped"); return f.length === 1 && String(f[0].detail).indexOf("竖向截断") === 0 && f[0].level === "卡点" && shape(out); });
add("d18 文字被自己那块里定位的色块压住", 1, () => { const p = E({ x: 100, y: 600, w: 176, h: 20, cs: { position: "relative" } }); T(p, "这是一段要读的说明文字", [[100, 600, 176, 19]]);
  const t = E({ x: 120, y: 600, w: 160, h: 26, cls: "label", cs: Object.assign({ position: "absolute" }, WHITE) }); p.childNodes.push(t); t.parentNode = p;
  const out = page([p])(); const f = of(out, "overlap"); return f.length === 1 && f[0].level === "卡点" && String(f[0].detail).indexOf("89%") >= 0; });
add("d19 角标压到自己那块里的字", 1, () => { const w = E({ x: 0, y: 0, w: 300, h: 60, cs: { position: "relative" } }); T(w, "这里有一段标题文字", [[0, 0, 144, 19]]);
  const b = E({ x: 16, y: 0, w: 56, h: 20, cls: "hot", cs: Object.assign({ position: "absolute" }, WHITE) }); w.childNodes.push(b); b.parentNode = w;
  const out = page([w])(); const f = of(out, "overlap"); return f.length === 1 && f[0].level === "卡点" && String(f[0].detail).indexOf("39%") >= 0; });
add("d20 去掉 overflow:hidden，长标题真溢出压住右侧按钮，报遮挡", 1, () => { const c = E({ x: 10, y: 10, w: 160, h: 24, id: "title", cs: { textOverflow: "ellipsis", whiteSpace: "nowrap" } });
  T(c, "一条很长会被省略号截断的标题", [[10, 14, 260, 16]]);
  const b = E({ x: 190, y: 10, w: 80, h: 24, tag: "button", id: "go", cs: WHITE }); T(b, "按钮", [[196, 14, 68, 16]]);
  const out = page([c, b])(); const f = of(out, "overlap"); return f.some((x) => String(x.detail).indexOf("button#go") >= 0 && x.level === "卡点") && shape(out); });
add("d21 静态 overflow:hidden 祖先里的绝对定位文字不被误裁，仍报遮挡", 1, () => { const w = E({ x: 0, y: 0, w: 160, h: 24, cs: { overflowX: "hidden", overflowY: "hidden" } });
  const a = E({ x: 0, y: 0, w: 520, h: 24, cs: { position: "absolute" } }); T(a, "绝对定位的长文字会穿过按钮", [[0, 4, 384, 16]]); w.childNodes.push(a); a.parentNode = w;
  const b = E({ x: 190, y: 0, w: 80, h: 24, tag: "button", id: "go", cs: WHITE });
  const out = page([w, b])(); return of(out, "overlap").some((f) => f.selector === "button#go" && f.level === "卡点") && shape(out); });
add("d22 普通相对定位 overflow:hidden 祖先里的 fixed 文字不被误裁，仍报遮挡", 1, () => { const w = E({ x: 0, y: 0, w: 160, h: 24, cs: { position: "relative", overflowX: "hidden", overflowY: "hidden" } });
  const a = E({ x: 800, y: 0, w: 520, h: 24, cs: { position: "fixed" } }); T(a, "固定定位的长文字会穿过按钮", [[800, 4, 384, 16]]); w.childNodes.push(a); a.parentNode = w;
  const b = E({ x: 990, y: 0, w: 80, h: 24, tag: "button", id: "go", cs: WHITE });
  const out = page([w, b])(); return of(out, "overlap").some((f) => f.selector === "button#go" && f.level === "卡点") && shape(out); });
add("d23 overflow-x hidden overflow-y visible：只裁横向，纵向伸出的字照报遮挡", 1, () => { const w = E({ x: 0, y: 0, w: 160, h: 24, cs: { overflowX: "hidden", overflowY: "visible" } }); T(w, "这块的字纵向伸出去", [[10, 20, 100, 16]]);
  const b = E({ x: 50, y: 30, w: 80, h: 24, tag: "button", id: "go", cs: WHITE });
  const out = page([w, b])(); return of(out, "overlap").some((f) => f.selector === "button#go") && shape(out); });
add("d24 overflow-y hidden overflow-x visible：只裁纵向，横向伸出的字照报遮挡", 1, () => { const w = E({ x: 0, y: 0, w: 160, h: 24, cs: { overflowX: "visible", overflowY: "hidden" } }); T(w, "这块的字横向伸出去", [[140, 4, 120, 16]]);
  const b = E({ x: 200, y: 0, w: 80, h: 24, tag: "button", id: "go", cs: WHITE });
  const out = page([w, b])(); return of(out, "overlap").some((f) => f.selector === "button#go") && shape(out); });
add("d25 translate/rotate/scale 为 none 不建立包含块：相对定位 overflow:hidden 祖先里的 fixed 文字不被裁，仍报遮挡", 1, () => { const w = E({ x: 0, y: 0, w: 160, h: 24, cs: { position: "relative", overflowX: "hidden", overflowY: "hidden", translate: "none", rotate: "none", scale: "none", willChange: "auto" } });
  const a = E({ x: 800, y: 0, w: 520, h: 24, cs: { position: "fixed" } }); T(a, "固定定位的长文字会穿过按钮", [[800, 4, 384, 16]]); w.childNodes.push(a); a.parentNode = w;
  const b = E({ x: 990, y: 0, w: 80, h: 24, tag: "button", id: "go", cs: WHITE });
  const out = page([w, b])(); return of(out, "overlap").some((f) => f.selector === "button#go" && f.level === "卡点") && shape(out); });
add("d26 可见破图：complete=true 且 naturalWidth=0", 1, () => { const im = E({ x: 0, y: 0, w: 120, h: 80, tag: "img", complete: true, naturalWidth: 0, attrs: { alt: "产品图", src: "missing-product.png" } });
  const out = page([im])(); const f = of(out, "broken-img"); return f.length === 1 && f[0].level === "卡点" && String(f[0].selector).indexOf("img") >= 0 && shape(out); });
add("d27 占位残渣：lorem ipsum", 1, () => { const p = E({ x: 0, y: 0, w: 300, h: 40 }); T(p, "Lorem ipsum dolor sit amet", [[10, 10, 200, 16]]);
  const out = page([p])(); const f = of(out, "placeholder"); return f.length === 1 && f[0].level === "卡点" && String(f[0].detail).indexOf("lorem ipsum") >= 0 && shape(out); });
add("d28 占位残渣：看板 TODO 待办（改善提醒）", 1, () => { const p = E({ x: 0, y: 0, w: 300, h: 40 }); T(p, "TODO: 买牛奶", [[10, 10, 180, 16]]);
  const out = page([p])(); const f = of(out, "placeholder"); return f.length === 1 && f[0].level === "改善" && String(f[0].detail).indexOf("TODO") >= 0; });
add("d29 占位残渣：日志行 FIXME（改善提醒）", 1, () => { const p = E({ x: 0, y: 0, w: 300, h: 40 }); T(p, "[WARN] FIXME: remove", [[10, 10, 180, 16]]);
  const out = page([p])(); const f = of(out, "placeholder"); return f.length === 1 && f[0].level === "改善" && String(f[0].detail).indexOf("FIXME") >= 0; });
add("d30 占位残渣：[object Object]", 1, () => { const p = E({ x: 0, y: 0, w: 300, h: 40 }); T(p, "渲染结果 [object Object]", [[10, 10, 180, 16]]);
  const out = page([p])(); const f = of(out, "placeholder"); return f.length === 1 && f[0].level === "卡点" && String(f[0].detail).indexOf("[object Object]") >= 0; });
add("d31 占位残渣：JS 参考页标题 undefined（改善提醒）", 1, () => { const p = E({ x: 0, y: 0, w: 300, h: 40, tag: "h1" }); T(p, "undefined", [[10, 10, 80, 16]]);
  const out = page([p])(); const f = of(out, "placeholder"); return f.length === 1 && f[0].level === "改善" && String(f[0].detail).indexOf("undefined") >= 0; });
add("d32 占位残渣：孤立渲染值 NaN%（改善提醒）", 1, () => { const p = E({ x: 0, y: 0, w: 300, h: 40, tag: "span" }); T(p, "NaN%", [[10, 10, 80, 16]]);
  const out = page([p])(); const f = of(out, "placeholder"); return f.length === 1 && f[0].level === "改善" && String(f[0].detail).indexOf("NaN") >= 0; });
add("d33 占位残渣：键值末尾 余额：NaN（改善提醒）", 1, () => { const p = E({ x: 0, y: 0, w: 300, h: 40 }); T(p, "余额：NaN", [[10, 10, 100, 16]]);
  const out = page([p])(); const f = of(out, "placeholder"); return f.length === 1 && f[0].level === "改善" && String(f[0].detail).indexOf("NaN") >= 0; });
add("d34 占位残渣：导航链接孤立 NaN（改善提醒）", 1, () => { const p = E({ x: 0, y: 0, w: 300, h: 40, tag: "a", attrs: { href: "#nan" } }); T(p, "NaN", [[10, 10, 80, 16]]);
  const out = page([p])(); const f = of(out, "placeholder"); return f.length === 1 && f[0].level === "改善" && String(f[0].detail).indexOf("NaN") >= 0; });
add("d35 占位残渣：控件里的 TODO 冒号说明也量出（改善提醒）", 1, () => { const p = E({ x: 0, y: 0, w: 160, h: 32, tag: "button" }); T(p, "TODO: 接接口", [[10, 10, 100, 16]]);
  const out = page([p])(); const f = of(out, "placeholder"); return f.length === 1 && f[0].level === "改善" && String(f[0].detail).indexOf("TODO") >= 0; });
// #196 这一对是同一套几何（照真排版页量的：卡片顶边被按钮的外边距带着下移 12px，卡片 300 高伸出 240 高的中段，底部栏后画）：只差中段那一条 overflow
const x196 = (midCs) => {
  const mid = E({ x: 0, y: 50, w: 320, h: 240, cls: "mid", cs: Object.assign({ display: "flex", flexDirection: "column" }, midCs || {}) });
  const card = E({ x: 0, y: 62, w: 320, h: 300, tag: "article", cls: "card", cs: { backgroundColor: "rgb(255, 255, 255)", display: "flex", flexDirection: "column" } });
  const btn = E({ x: 16, y: 62, w: 120, h: 40, tag: "button", id: "buy", cls: "cta", cs: { backgroundColor: "rgb(230, 230, 230)" } });
  T(btn, "立即购买", [[24, 72, 80, 20]]);
  const far = E({ x: 16, y: 272, w: 120, h: 40, tag: "button", id: "overflow", cls: "far", attrs: { "aria-label": "底部按钮" }, cs: { backgroundColor: "rgb(230, 230, 230)" } });
  card.childNodes.push(btn, far); btn.parentNode = card; far.parentNode = card;
  mid.childNodes.push(card); card.parentNode = mid;
  const bar = E({ x: 0, y: 290, w: 320, h: 76, cls: "foot", cs: { flexShrink: "0", backgroundColor: "rgb(250, 250, 250)" } });
  T(bar, "底部固定栏的说明文字", [[16, 298, 176, 20]]);
  return E({ x: 0, y: 50, w: 320, h: 316, cls: "x196", cs: { display: "flex", flexDirection: "column" }, kids: [mid, bar] });
};
add("n44 #196 负例：overflow-y auto 滚动容器裁掉伸出底部的卡片和按钮，不误报盖住底部栏", 0, () => {
  const out = page([x196({ overflowY: "auto", overflowX: "hidden" })])();
  return of(out, "overlap").length === 0 && shape(out);
});
add("d36 #196 正例：去掉滚动容器 overflow 后，后画的底部栏真盖住伸出来的卡片里的按钮，必须按这个方向报卡点", 1, () => {
  const out = page([x196()])(), f = of(out, "overlap");
  const hit = f.filter((o) => o.level === "卡点" && o.selector.indexOf("button#overflow") === 0 && String(o.detail).indexOf("div.foot") >= 0);   // 被盖的是卡片里的按钮，盖它的是底部栏
  return hit.length === 1 && String(hit[0].detail).indexOf("55%") >= 0 && f.every((o) => o.selector.indexOf("button#overflow") === 0) && shape(out);   // 报的每一条被盖的都是卡片里的按钮（底部栏的字也压在它上面，算改善）；底部栏自己在上面，一条都不该报成被卡片盖住
});
add("n45 M-09 负例：z-index:-1 的全屏背景 svg 压在文字和按钮下不报遮挡", 0, () => {
  const bg = E({ x: 0, y: 0, w: 400, h: 300, tag: "svg", cls: "backdrop", cs: { position: "absolute", zIndex: "-1", backgroundColor: "rgb(235, 235, 235)" } });
  const box = E({ x: 20, y: 60, w: 300, h: 40, cls: "copy" });
  T(box, "页面标题文字", [[20, 60, 200, 20]]);
  const btn = E({ x: 20, y: 140, w: 140, h: 44, tag: "button", id: "go", cs: WHITE });
  T(btn, "查看详情", [[32, 152, 90, 20]]);
  const out = page([bg, box, btn])();
  return of(out, "overlap").length === 0 && shape(out);
});
add("n46 M-09 负例：aria-hidden 且 pointer-events:none 的纯 fill:none 线框 svg 跨过按钮不报遮挡", 0, () => {
  const btn = E({ x: 100, y: 200, w: 140, h: 44, tag: "button", id: "go", cs: WHITE });
  T(btn, "提交按钮", [[112, 212, 90, 20]]);
  const line = E({ x: 60, y: 170, w: 260, h: 110, tag: "path", cs: { fill: "none" } });
  const far = E({ x: 500, y: 500, w: 40, h: 40, tag: "rect", cs: { fill: "rgb(200, 30, 30)" } });
  const svg = E({ x: 80, y: 180, w: 240, h: 90, tag: "svg", cls: "wire", cs: { pointerEvents: "none" }, kids: [line, far] });
  const wrap = E({ x: 0, y: 0, w: 720, h: 720, cls: "deco", attrs: { "aria-hidden": "true" }, kids: [svg] });
  const out = page([btn, wrap])();
  return of(out, "overlap").length === 0 && shape(out);
});
add("n47 M-09 负例：细描边（2px）、很淡的粗描边（stroke-opacity .2）、不压上来的粗描边，都还是装饰不报", 0, () => {
  const btn = E({ x: 100, y: 200, w: 140, h: 44, tag: "button", id: "go", cs: WHITE }); T(btn, "提交按钮", [[112, 212, 90, 20]]);
  const thin = E({ x: 60, y: 170, w: 260, h: 110, tag: "path", cs: { fill: "none", stroke: "rgb(200, 30, 30)", strokeWidth: "2px" } });
  const faint = E({ x: 90, y: 180, w: 160, h: 90, tag: "circle", cs: { fill: "none", stroke: "rgb(200, 30, 30)", strokeWidth: "10px", strokeOpacity: "0.2" } });
  const clear = E({ x: 500, y: 500, w: 40, h: 40, tag: "rect", cs: { fill: "none", stroke: "rgb(200, 30, 30)", strokeWidth: "10px" } });
  const svg = E({ x: 80, y: 180, w: 240, h: 90, tag: "svg", cls: "wire", cs: { pointerEvents: "none" }, kids: [thin, faint, clear] });
  const wrap = E({ x: 0, y: 0, w: 720, h: 720, cls: "deco", attrs: { "aria-hidden": "true" }, kids: [svg] });
  return of(page([btn, wrap])(), "overlap").length === 0; });
add("d37 M-09 正例：高 z-index 且 pointer-events:none 的实心填充 svg 盖住按钮必须报卡点", 1, () => {
  const btn = E({ x: 100, y: 200, w: 140, h: 44, tag: "button", id: "go", cs: WHITE });
  T(btn, "提交按钮", [[112, 212, 90, 20]]);
  const fill = E({ x: 80, y: 180, w: 240, h: 90, tag: "rect", cs: { fill: "rgb(200, 30, 30)" } });
  const svg = E({ x: 80, y: 180, w: 240, h: 90, tag: "svg", cls: "mask", attrs: { "aria-hidden": "true" }, cs: { position: "absolute", zIndex: "10", pointerEvents: "none" }, kids: [fill] });
  const stage = E({ x: 0, y: 0, w: 720, h: 720, cls: "stage", cs: { position: "relative" }, kids: [btn, svg] });
  const out = page([stage])();
  return of(out, "overlap").some((f) => f.level === "卡点") && shape(out);
});
add("d38 M-09 正例：高 z-index 且 pointer-events:none 的实色背景 svg 盖住文字必须报卡点", 1, () => {
  const p = E({ x: 60, y: 120, w: 320, h: 40, cls: "lead" });
  T(p, "被遮罩盖住的标题文字", [[60, 120, 260, 20]]);
  const svg = E({ x: 40, y: 100, w: 360, h: 80, tag: "svg", cls: "mask", attrs: { "aria-hidden": "true" }, cs: { position: "absolute", zIndex: "10", pointerEvents: "none", backgroundColor: "rgb(255, 255, 255)" }, kids: [E({ x: 40, y: 100, w: 360, h: 80, tag: "path", cs: { fill: "none" } })] });
  const stage = E({ x: 0, y: 0, w: 720, h: 720, cls: "stage", cs: { position: "relative" }, kids: [p, svg] });
  const out = page([stage])();
  return of(out, "overlap").some((f) => f.level === "卡点") && shape(out);
});
add("d39 同一页两处标签一样的真遮挡（按钮被色块盖住、字被色块压住）各自报出，后一处不被前一处吞掉", 1, () => {
  const pair = (y, id) => [E({ x: 100, y, w: 120, h: 40, tag: "button", id, cls: "cta" }), E({ x: 100, y, w: 120, h: 40, cls: "cover", cs: WHITE })];
  const line = (y, txt) => { const p = E({ x: 100, y, w: 200, h: 20 }); T(p, txt, [[100, y, 200, 16]]); return [p, E({ x: 100, y: y - 4, w: 200, h: 24, cls: "cover", cs: WHITE })]; };
  const out = page([].concat(pair(500, "buy1"), pair(700, "buy2"), line(900, "第一处说明文字"), line(1000, "第二处说明文字")))(), f = of(out, "overlap");
  return f.length === 4 && f.every((o) => o.level === "卡点") && ["button#buy1", "button#buy2"].every((sel) => f.some((o) => o.selector.indexOf(sel) === 0))
    && [900, 1000].every((y) => f.some((o) => o.level === "卡点" && o.box[1] === y && o.box[3] === 16)) && shape(out);
});
add("d40 M-09 正例：aria-hidden 且 pointer-events:none、fill:none 但 10px 实色描边的 svg 压住按钮，照报卡点", 1, () => {
  const btn = E({ x: 100, y: 200, w: 140, h: 44, tag: "button", id: "go", cs: WHITE }); T(btn, "提交按钮", [[112, 212, 90, 20]]);
  const ring = E({ x: 90, y: 180, w: 160, h: 90, tag: "rect", cs: { fill: "none", stroke: "rgb(200, 30, 30)", strokeWidth: "10px" } });
  const svg = E({ x: 80, y: 180, w: 240, h: 90, tag: "svg", cls: "wire", cs: { pointerEvents: "none" }, kids: [ring] });
  const wrap = E({ x: 0, y: 0, w: 720, h: 720, cls: "deco", attrs: { "aria-hidden": "true" }, kids: [svg] });
  return of(page([btn, wrap])(), "overlap").some((f) => f.selector === "button#go" && f.level === "卡点"); });
add("d41 M-09 正例：自身高是 0 的一条横线，10px 实色描边横穿按钮正中，照报卡点", 1, () => {
  const btn = E({ x: 100, y: 200, w: 140, h: 44, tag: "button", id: "go", cs: WHITE }); T(btn, "提交按钮", [[112, 212, 90, 20]]);
  const rule = E({ x: 80, y: 222, w: 240, h: 0, tag: "line", cs: { fill: "none", stroke: "rgb(200, 30, 30)", strokeWidth: "10px" } });
  const svg = E({ x: 80, y: 180, w: 240, h: 90, tag: "svg", cls: "wire", cs: { pointerEvents: "none" }, kids: [rule] });
  const wrap = E({ x: 0, y: 0, w: 720, h: 720, cls: "deco", attrs: { "aria-hidden": "true" }, kids: [svg] });
  return of(page([btn, wrap])(), "overlap").some((f) => f.selector === "button#go" && f.level === "卡点"); });

// 长得像毛病、其实是正常设计：一种都不许报
add("n1 角标在卡片角上，没压到字", 0, () => { const w = E({ x: 0, y: 0, w: 300, h: 200, cs: { position: "relative" } }), c = E({ x: 0, y: 0, w: 300, h: 200, tag: "a", cls: "card", attrs: { href: "#" } });
  T(c, "标题", [[20, 20, 60, 20]]); const b = E({ x: 260, y: 0, w: 40, h: 20, cls: "badge", cs: Object.assign({ position: "absolute" }, WHITE) }); w.childNodes.push(c, b); c.parentNode = w; b.parentNode = w;
  return page([w])().length === 0; });
add("n2 头像堆", 0, () => { const mk = (x) => { const a = E({ x, y: 0, w: 40, h: 40, tag: "a", cls: "av", attrs: { href: "#" } }), i = E({ x, y: 0, w: 40, h: 40, tag: "img" }); a.childNodes.push(i); i.parentNode = a; return a; };
  return page([E({ x: 0, y: 0, w: 100, h: 40, kids: [mk(0), mk(12)] })])().length === 0; });
add("n3 弹层盖住后面的字", 0, () => { const p = E({ x: 250, y: 150, w: 100, h: 16 }); T(p, "后面的字", [[250, 150, 100, 16]]);
  const d = E({ x: 200, y: 100, w: 400, h: 300, attrs: { role: "dialog" }, cs: WHITE }); return page([p, d])().length === 0; });
add("n4 滚到粘顶栏下面去的", 0, () => { const h = E({ x: 0, y: 0, w: 1440, h: 60, tag: "header", cs: Object.assign({ position: "fixed" }, WHITE) }), d = E({ x: 100, y: -50, w: 200, h: 40, cls: "early" });
  T(d, "滚上去的字", [[100, -40, 200, 16]]); return page([h, d])().length === 0; });
add("n5 透明的装饰层压在按钮上", 0, () => { const b = E({ x: 100, y: 500, w: 120, h: 40, tag: "button" }), d = E({ x: 100, y: 500, w: 120, h: 40, cls: "deco", cs: { position: "absolute" } });
  return page([b, d])().length === 0; });
add("n6 渐变上的字：标没法量，不报数", 0, () => { const s = E({ x: 0, y: 0, w: 1440, h: 400, cls: "hero", cs: { backgroundImage: "linear-gradient(red, blue)" } }); T(s, "大标题", [[40, 40, 200, 40]]);
  const out = page([s])(); return out.length === 1 && out[0].kind === "contrast" && String(out[0].detail).indexOf("没法量") === 0 && out[0].level === "改善"; });
add("n7 横向滚动条里的卡片", 0, () => { const strip = E({ x: 0, y: 700, w: 600, h: 120, cls: "strip", cs: { overflowX: "auto" } });
  [0, 230, 460].forEach((x) => { const c = E({ x, y: 700, w: 220, h: 120, cls: "card" }); T(c, "卡片", [[x + 10, 720, 100, 16]]); strip.childNodes.push(c); c.parentNode = strip; });
  const out = page([strip])(); return out.length === 0; });
add("n8 图标挨着标题", 0, () => page([E({ x: 0, y: 800, w: 300, h: 40, kids: [E({ x: 0, y: 800, w: 24, h: 24, tag: "svg" }), E({ x: 40, y: 796, w: 200, h: 32, tag: "h2" })] })])().length === 0);
add("n9 基线对齐的一排，高低本来就不一样", 0, () => page([E({ x: 0, y: 900, w: 400, h: 60, cs: { alignItems: "baseline" }, kids: [
  E({ x: 0, y: 900, w: 80, h: 32, tag: "span", cls: "tab" }), E({ x: 100, y: 912, w: 80, h: 40, tag: "span", cls: "tab" })] })])().length === 0);
add("n10 句子里的链接（窄屏）", 0, () => { const p = E({ x: 0, y: 0, w: 300, h: 20 }); T(p, "见", [[10, 10, 16, 16]]); const a = E({ x: 26, y: 10, w: 14, h: 14, tag: "a", attrs: { href: "#" }, cs: { display: "inline" } });
  T(a, "详情", [[26, 10, 14, 14]]); p.childNodes.push(a); a.parentNode = p; return page([p])(390).length === 0; });
add("n11 孤零零的小按钮，四周离别的远（窄屏）", 0, () => page([E({ x: 10, y: 10, w: 20, h: 20, tag: "button" }), E({ x: 200, y: 10, w: 80, h: 40, tag: "button" })])(390).length === 0);
add("n12 半透明深色块上的黑字", 0, () => { const d = E({ x: 0, y: 0, w: 300, h: 100, cs: { backgroundColor: "rgba(0, 0, 0, 0.5)" } }); T(d, "黑字", [[10, 10, 100, 16]]);
  return page([d])().length === 0; });
add("n13 data-measure=ignore 里的不量", 0, () => { const w = E({ x: 0, y: 0, w: 100, h: 100, attrs: { "data-measure": "ignore" } }), c = E({ x: 10, y: 10, w: 200, h: 40, cs: { overflowX: "hidden" } });
  T(c, "王小明 发来的消息", [[10, 20, 260, 16]]); w.childNodes.push(c); c.parentNode = w; return page([w])().length === 0; });
add("n14 大字对比度 3.3：够了", 0, () => { const c = E({ x: 0, y: 0, w: 400, h: 40, cs: { color: "rgb(142, 142, 142)", fontSize: "24px" } }); T(c, "大标题", [[10, 10, 200, 32]]);
  return page([c])().length === 0; });
add("n15 宽屏不量点击区域", 0, () => page([E({ x: 10, y: 10, w: 14, h: 14, tag: "a", attrs: { href: "#" } }), E({ x: 26, y: 10, w: 14, h: 14, tag: "a", attrs: { href: "#" } })])(1440).filter((f) => f.kind === "tap-size").length === 0);
add("n16 三行文字都在框里", 0, () => { const c = E({ x: 10, y: 10, w: 200, h: 60, cs: { overflowX: "hidden", overflowY: "hidden" } }); T(c, "一二三四五六七八九十", [[10, 10, 192, 19], [10, 28, 192, 19], [10, 46, 16, 19]]); return page([c])().length === 0; });
add("n17 文字下面垫着的色块（自己那块的子元素，没写定位）", 0, () => { const p = E({ x: 100, y: 600, w: 176, h: 20 }); T(p, "这是一段要读的说明文字", [[100, 600, 176, 19]]);
  const t = E({ x: 100, y: 600, w: 176, h: 20, cls: "bg", cs: WHITE }); p.childNodes.push(t); t.parentNode = p;   // 没写定位的子元素画在字下面，挡不着
  return page([p])().length === 0; });
add("n18 角标在自己那块的角上，没压到字", 0, () => { const w = E({ x: 0, y: 0, w: 300, h: 60, cs: { position: "relative" } }); T(w, "这里有一段标题文字", [[0, 0, 144, 19]]);
  const b = E({ x: 240, y: 0, w: 56, h: 20, cls: "hot", cs: Object.assign({ position: "absolute" }, WHITE) }); w.childNodes.push(b); b.parentNode = w; return page([w])().length === 0; });
add("n19 单行省略号截断的长标题紧邻右侧按钮，不报遮挡", 0, () => { const c = E({ x: 10, y: 10, w: 160, h: 24, id: "title", cs: { overflowX: "hidden", overflowY: "hidden", textOverflow: "ellipsis", whiteSpace: "nowrap" } });
  T(c, "一条很长会被省略号截断的标题", [[10, 14, 260, 16]]);
  const b = E({ x: 190, y: 10, w: 80, h: 24, tag: "button", id: "go", cs: WHITE }); T(b, "按钮", [[196, 14, 68, 16]]);
  const out = page([c, b])(); const cl = of(out, "clipped"), f = of(out, "overlap"); return cl.length === 1 && cl[0].level === "改善" && String(cl[0].detail).indexOf("有省略号") >= 0 && f.length === 0 && shape(out); });
add("n20 相对定位 overflow:hidden 祖先成为包含块：绝对定位文字被裁，不误报遮挡", 0, () => { const w = E({ x: 0, y: 0, w: 160, h: 24, cs: { position: "relative", overflowX: "hidden", overflowY: "hidden" } });
  const a = E({ x: 0, y: 0, w: 520, h: 24, cs: { position: "absolute" } }); T(a, "绝对定位的长文字会穿过按钮", [[0, 4, 384, 16]]); w.childNodes.push(a); a.parentNode = w;
  const b = E({ x: 190, y: 0, w: 80, h: 24, tag: "button", id: "go", cs: WHITE });
  return of(page([w, b])(), "overlap").length === 0; });
add("n21 带 transform 的 overflow:hidden 祖先成为 fixed 包含块：固定定位文字被裁，不误报遮挡", 0, () => { const w = E({ x: 0, y: 0, w: 160, h: 24, cs: { transform: "translateZ(0)", overflowX: "hidden", overflowY: "hidden" } });
  const a = E({ x: 0, y: 0, w: 520, h: 24, cs: { position: "fixed" } }); T(a, "固定定位的长文字会穿过按钮", [[0, 4, 384, 16]]); w.childNodes.push(a); a.parentNode = w;
  const b = E({ x: 190, y: 0, w: 80, h: 24, tag: "button", id: "go", cs: WHITE });
  return of(page([w, b])(), "overlap").length === 0; });
add("n22 带 translate 的 overflow:hidden 祖先成为 fixed 包含块：固定定位文字被裁，不误报遮挡", 0, () => { const w = E({ x: 0, y: 0, w: 160, h: 24, cs: { translate: "1px", overflowX: "hidden", overflowY: "hidden" } });
  const a = E({ x: 0, y: 0, w: 520, h: 24, cs: { position: "fixed" } }); T(a, "固定定位的长文字会穿过按钮", [[0, 4, 384, 16]]); w.childNodes.push(a); a.parentNode = w;
  const b = E({ x: 190, y: 0, w: 80, h: 24, tag: "button", id: "go", cs: WHITE });
  return of(page([w, b])(), "overlap").length === 0; });
add("n23 带 rotate 的 overflow:hidden 祖先成为 fixed 包含块：固定定位文字被裁，不误报遮挡", 0, () => { const w = E({ x: 0, y: 0, w: 160, h: 24, cs: { rotate: "1deg", overflowX: "hidden", overflowY: "hidden" } });
  const a = E({ x: 0, y: 0, w: 520, h: 24, cs: { position: "fixed" } }); T(a, "固定定位的长文字会穿过按钮", [[0, 4, 384, 16]]); w.childNodes.push(a); a.parentNode = w;
  const b = E({ x: 190, y: 0, w: 80, h: 24, tag: "button", id: "go", cs: WHITE });
  return of(page([w, b])(), "overlap").length === 0; });
add("n24 带 scale 的 overflow:hidden 祖先成为 fixed 包含块：固定定位文字被裁，不误报遮挡", 0, () => { const w = E({ x: 0, y: 0, w: 160, h: 24, cs: { scale: "0.99", overflowX: "hidden", overflowY: "hidden" } });
  const a = E({ x: 0, y: 0, w: 520, h: 24, cs: { position: "fixed" } }); T(a, "固定定位的长文字会穿过按钮", [[0, 4, 384, 16]]); w.childNodes.push(a); a.parentNode = w;
  const b = E({ x: 190, y: 0, w: 80, h: 24, tag: "button", id: "go", cs: WHITE });
  return of(page([w, b])(), "overlap").length === 0; });
add("n25 will-change 写 translate 的 overflow:hidden 祖先成为 fixed 包含块：固定定位文字被裁，不误报遮挡", 0, () => { const w = E({ x: 0, y: 0, w: 160, h: 24, cs: { willChange: "translate", overflowX: "hidden", overflowY: "hidden" } });
  const a = E({ x: 0, y: 0, w: 520, h: 24, cs: { position: "fixed" } }); T(a, "固定定位的长文字会穿过按钮", [[0, 4, 384, 16]]); w.childNodes.push(a); a.parentNode = w;
  const b = E({ x: 190, y: 0, w: 80, h: 24, tag: "button", id: "go", cs: WHITE });
  return of(page([w, b])(), "overlap").length === 0; });
add("n26 loading=lazy 未加载完的图（complete=false）不报破图", 0, () => page([E({ x: 0, y: 0, w: 120, h: 80, tag: "img", complete: false, naturalWidth: 0, attrs: { loading: "lazy", src: "missing-product.png" } })])().length === 0);
add("n27 display:none 的破图不报", 0, () => page([E({ x: 0, y: 0, w: 120, h: 80, tag: "img", complete: true, naturalWidth: 0, cs: { display: "none" } })])().length === 0);
add("n28 data-measure=ignore 的破图不报", 0, () => page([E({ x: 0, y: 0, w: 120, h: 80, tag: "img", complete: true, naturalWidth: 0, attrs: { "data-measure": "ignore" } })])().length === 0);
add("n29 正常图片 complete=true 且 naturalWidth>0 不报", 0, () => page([E({ x: 0, y: 0, w: 120, h: 80, tag: "img", complete: true, naturalWidth: 120, attrs: { src: "ok.png" } })])().length === 0);
add("n30 code/pre 里的 lorem/TODO/undefined/NaN 不报", 0, () => { const c = E({ x: 0, y: 0, w: 400, h: 40, tag: "code" }); T(c, "lorem ipsum TODO: undefined NaN", [[10, 10, 300, 16]]);
  const p = E({ x: 0, y: 60, w: 400, h: 40, tag: "pre" }); T(p, "FIXME: [object Object]", [[10, 70, 300, 16]]); return page([c, p])().length === 0; });
add("n31 data-measure=ignore 里的占位残渣不报", 0, () => { const w = E({ x: 0, y: 0, w: 300, h: 40, attrs: { "data-measure": "ignore" } }); T(w, "lorem ipsum TODO:", [[10, 10, 200, 16]]); return page([w])().length === 0; });
add("n32 mastodon/banana/NaNcy 普通词子串不误报占位残渣", 0, () => { const p = E({ x: 0, y: 0, w: 400, h: 40 }); T(p, "mastodon banana NaNcy", [[10, 10, 220, 16]]); return of(page([p])(), "placeholder").length === 0; });
add("n33 极简大留白展示页：85% 留白、非对称构图、渐变没法量、2.6:1 弱字零卡点", 0, () => {
  const hero = E({ x: 0, y: 0, w: 1440, h: 220, cls: "hero", cs: { backgroundImage: "linear-gradient(#123,#789)" } }); T(hero, "大标题", [[80, 60, 300, 40]]);
  const side = E({ x: 900, y: 600, w: 360, h: 80, cls: "side" }); T(side, "次要说明", [[900, 620, 120, 16]]);
  const muted = E({ x: 900, y: 660, w: 360, h: 20, cs: { color: "rgb(160, 160, 160)" } }); T(muted, "弱说明字", [[900, 660, 80, 16]]);
  const out = page([hero, side, muted])();
  return out.filter((f) => f.level === "卡点").length === 0 && of(out, "contrast").some((f) => String(f.detail).indexOf("没法量") === 0) && of(out, "contrast").some((f) => String(f.detail).indexOf("2.6") === 4); });
add("n34 看板 TODO 列头、TODO 按钮与 FIXME (3) 计数不误报", 0, () => {
  const h = E({ x: 0, y: 0, w: 120, h: 32 }); T(h, "TODO", [[10, 10, 48, 16]]);
  const b = E({ x: 0, y: 40, w: 120, h: 32, tag: "button" }); T(b, "TODO", [[10, 50, 48, 16]]);
  const c = E({ x: 0, y: 80, w: 140, h: 32 }); T(c, "FIXME (3)", [[10, 90, 80, 16]]);
  return of(page([h, b, c])(), "placeholder").length === 0; });
add("n35 合法 JavaScript 正文里的 undefined/NaN 不误报", 0, () => { const p = E({ x: 0, y: 0, w: 500, h: 40 }); T(p, "In JavaScript, undefined and NaN are values.", [[10, 10, 330, 16]]);
  return of(page([p])(), "placeholder").length === 0; });
add("n37 自定义懒加载图 data-src 且 src 为空不报破图", 0, () => page([E({ x: 0, y: 0, w: 120, h: 80, tag: "img", complete: true, naturalWidth: 0,
  attrs: { src: "", "data-src": "real-product.png" } })])().length === 0);
add("n38 自定义懒加载图 data-src 且 src 是 data: 占位不报破图", 0, () => page([E({ x: 0, y: 0, w: 120, h: 80, tag: "img", complete: true, naturalWidth: 0,
  attrs: { src: "data:image/gif;base64,R0lGODlhAQABAAAAACw=", "data-src": "real-product.png" } })])().length === 0);
add("n39 自定义懒加载图在首屏外未触发不报破图", 0, () => page([E({ x: 0, y: 900, w: 120, h: 80, tag: "img", complete: true, naturalWidth: 0,
  attrs: { src: "missing-product.png", "data-original": "real-product.png" } })])().length === 0);
add("n40 原生 loading=lazy 且首屏外的图不报破图", 0, () => page([E({ x: 0, y: 900, w: 120, h: 80, tag: "img", complete: true, naturalWidth: 0,
  attrs: { src: "missing-product.png", loading: "lazy" } })])().length === 0);
add("n41 无 src/srcset 的未赋值 img 节点不报破图", 0, () => page([E({ x: 0, y: 0, w: 120, h: 80, tag: "img", complete: true, naturalWidth: 0 })])().length === 0);
add("n42 1×1 埋点像素 404 不报破图；只窄一边的 1×80 破图不算埋点，照报", 0, () => { const px = E({ x: 10, y: 10, w: 1, h: 1, tag: "img", complete: true, naturalWidth: 0, attrs: { src: "track.png" } });
  const bar = E({ x: 300, y: 10, w: 1, h: 80, tag: "img", complete: true, naturalWidth: 0, attrs: { src: "divider.png" } });
  const out = page([px, bar])(); const f = of(out, "broken-img"); return f.length === 1 && String(f[0].selector).indexOf("img:nth-of-type(2)") >= 0 && shape(out); });
add("n43 left:-9999px、top:-9999px 与视口右边外面的 404 藏图不报破图；纵向在首屏下面的照报", 0, () => { const img = (x, y, src) => E({ x, y, w: 120, h: 80, tag: "img", complete: true, naturalWidth: 0, attrs: { src } });
  const out = page([img(-9999, 10, "a.png"), img(10, -9999, "b.png"), img(1500, 10, "c.png"), img(10, 900, "d.png")])(); const f = of(out, "broken-img");
  return f.length === 1 && String(f[0].selector).indexOf("img:nth-of-type(4)") >= 0 && shape(out); });

let bad = 0; const miss = [], fp = [];
for (const c of cases) {
  let ok = false;
  try { ok = c.run() === true; } catch (e) { ok = false; process.stderr.write(c.name + " 抛了：" + e.message + "\n"); }
  if (!ok) { bad++; (c.defect ? miss : fp).push(c.name); } else process.stdout.write("  过 " + c.name + "\n");
}
const d = cases.filter((c) => c.defect).length, n = cases.length - d;
process.stdout.write("假页面：埋的毛病 " + d + " 种抓到 " + (d - miss.length) + "，正常设计 " + n + " 种误报 " + fp.length + "\n");
if (miss.length) process.stdout.write("没抓到：" + miss.join("；") + "\n");
if (fp.length) process.stdout.write("误报的：" + fp.join("；") + "\n");
process.exit(bad ? 1 : 0);
JS
if [ "$have_node" = 1 ]; then   # 没有 node 的机器开头说过跳过，靠它的这几项不报（退出码改对以后，不留这一手会红）
  node "$um/fake.js" "$H/scripts/ui/measure.js" > "$T/um/fake.out" 2>&1; r=$?
  [ $r = 0 ] && has "$(cat "$T/um/fake.out")" "误报 0"; r=$?; ok "量数：假页面里 41 种埋的毛病都抓到，46 种正常设计都不报 $(grep -E '没抓到|误报的|抛了' "$T/um/fake.out" | tr '\n' ' ')" $r   # 退出码先存进 r：名字里带命令替换时，后面直接写取到的是 cat、grep 的
  # 负向核对：把“没有省略号算卡点”改坏，d1 红
  sed 's/ell ? "改善" : "卡点"/"改善"/' "$H/scripts/ui/measure.js" > "$T/um/bad.js"
  node "$um/fake.js" "$T/um/bad.js" > "$T/um/bad.out" 2>&1; r=$?
  [ $r = 1 ] && has "$(cat "$T/um/bad.out")" 'd1 人名横向截断' && ! cmp -s "$H/scripts/ui/measure.js" "$T/um/bad.js"; r=$?; ok "量数负向核对：把“没有省略号算卡点”改坏，用例红" $r
  # 负向核对：把破图判定改坏，d26 红；把占位判定改坏，d27 红
  sed 's/e\.el\.complete === true && e\.el\.naturalWidth === 0/false/' "$H/scripts/ui/measure.js" > "$T/um/bad-img.js"
  node "$um/fake.js" "$T/um/bad-img.js" > "$T/um/bad-img.out" 2>&1; r=$?
  [ $r = 1 ] && has "$(cat "$T/um/bad-img.out")" 'd26 可见破图' && ! cmp -s "$H/scripts/ui/measure.js" "$T/um/bad-img.js"; r=$?; ok "量数负向核对：把破图判定改坏，d26 红" $r
  sed -e 's/        if (!src && !srcset) continue;//' -e 's/        if (lazyWaiting || nativeWaiting) continue;//' "$H/scripts/ui/measure.js" > "$T/um/bad-img-lazy.js"
  node "$um/fake.js" "$T/um/bad-img-lazy.js" > "$T/um/bad-img-lazy.out" 2>&1; r=$?
  [ $r = 1 ] && has "$(cat "$T/um/bad-img-lazy.out")" 'n37 自定义懒加载图' && has "$(cat "$T/um/bad-img-lazy.out")" 'n41 无 src/srcset' && ! cmp -s "$H/scripts/ui/measure.js" "$T/um/bad-img-lazy.js"; r=$?; ok "量数负向核对：撤掉懒加载与未赋源豁免，零误杀用例红" $r
  sed 's/const hit = hard\.concat(soft);/const hit = [];/' "$H/scripts/ui/measure.js" > "$T/um/bad-ph.js"
  node "$um/fake.js" "$T/um/bad-ph.js" > "$T/um/bad-ph.out" 2>&1; r=$?
  [ $r = 1 ] && has "$(cat "$T/um/bad-ph.out")" 'd27 占位残渣' && ! cmp -s "$H/scripts/ui/measure.js" "$T/um/bad-ph.js"; r=$?; ok "量数负向核对：把占位残渣判定改坏，d27 红" $r
  sed 's/hard\.length ? "卡点" : "改善"/"改善"/' "$H/scripts/ui/measure.js" > "$T/um/bad-ph-level.js"
  node "$um/fake.js" "$T/um/bad-ph-level.js" > "$T/um/bad-ph-level.out" 2>&1; r=$?
  [ $r = 1 ] && has "$(cat "$T/um/bad-ph-level.out")" 'd27 占位残渣' && ! cmp -s "$H/scripts/ui/measure.js" "$T/um/bad-ph-level.js"; r=$?; ok "量数负向核对：把 lorem ipsum 降成改善，分层用例红" $r
  python3 - "$H/scripts/ui/measure.js" "$T/um/bad-ph-wide.js" <<'PY'
import sys
src, out = sys.argv[1], sys.argv[2]
s = open(src, encoding='utf-8').read()
a = r'      [/(?:^|[\s(（\[【])(?:TODO|FIXME)\s*[:：]\s*\S/, "TODO/FIXME"],'
b = r'      [/\b(?:TODO|FIXME)\b\s*[:：]?/, "TODO/FIXME"],'
c = '      if (PH_SOLO.test(trimmed) || PH_TAIL.test(trimmed)) soft.push([null, "undefined/NaN"]);'
d = r'      if (/(?<![A-Za-z0-9_])(?:undefined|NaN)(?![A-Za-z0-9_])/.test(raw)) soft.push([null, "undefined/NaN"]);'
for x, y in ((a, b), (c, d)):
    if s.count(x) != 1:
        raise SystemExit('占位负向替换锚点不对：' + x[:40])
    s = s.replace(x, y, 1)
open(out, 'w', encoding='utf-8').write(s)
PY
  node "$um/fake.js" "$T/um/bad-ph-wide.js" > "$T/um/bad-ph-wide.out" 2>&1; r=$?
  [ $r = 1 ] && has "$(cat "$T/um/bad-ph-wide.out")" 'n34 看板 TODO' && has "$(cat "$T/um/bad-ph-wide.out")" 'n35 合法 JavaScript' && ! cmp -s "$H/scripts/ui/measure.js" "$T/um/bad-ph-wide.js"; r=$?; ok "量数负向核对：撤回占位残渣收紧，TODO/undefined/NaN 零误杀用例红" $r
  # 负向核对：撤掉埋点像素与视口外藏图的破图豁免，n42、n43 红（两条豁免各撤一次，再一起撤：少任何一条都有用例看得见）
  for rev in tiny offside both; do
    python3 - "$H/scripts/ui/measure.js" "$T/um/bad-img-$rev.js" "$rev" <<'PYNEG'
import sys
src, out, rev = sys.argv[1], sys.argv[2], sys.argv[3]
s = open(src, encoding='utf-8').read()
a = '        if (e.b[2] <= 2 && e.b[3] <= 2) continue;\n'
b = '        if (e.b[0] + e.b[2] <= 0 || e.b[1] + e.b[3] <= 0 || ((view.innerWidth || 0) > 0 && e.b[0] >= view.innerWidth)) continue;\n'
for name, x in (("tiny", a), ("offside", b)):
    if s.count(x) != 1:
        raise SystemExit('破图豁免负向替换锚点不对：' + name)
    if name == rev or rev == "both":
        s = s.replace(x, '', 1)
open(out, 'w', encoding='utf-8').write(s)
PYNEG
    case "$rev" in
      tiny) want='n42 1×1 埋点像素'; label="量数负向核对：撤掉埋点像素豁免，n42 红" ;;
      offside) want='n43 left:-9999px'; label="量数负向核对：撤掉视口外藏图豁免，n43 红" ;;
      both) want='n42 1×1 埋点像素'; label="量数负向核对：两条破图豁免一起撤掉，n42、n43 都红" ;;
    esac
    node "$um/fake.js" "$T/um/bad-img-$rev.js" > "$T/um/bad-img-$rev.out" 2>&1; nr=$?
    got="$(cat "$T/um/bad-img-$rev.out")"
    [ $nr = 1 ] && has "$got" "$want" && ! cmp -s "$H/scripts/ui/measure.js" "$T/um/bad-img-$rev.js"; r=$?
    [ "$rev" = both ] && { has "$got" 'n43 left:-9999px'; r=$((r | $?)); }
    ok "$label" $r
  done
  # #196、M-09 返工：五处修改各撤一次，对应用例必须红。sed 没对上（撤过的跟原文件一模一样）也算红，免得锚点挪了以后这几条白过
  neg() {   # neg <名字> <标签> <sed 表达式> <要红的用例名>…：退出 1、撤过的跟原文件不一样、每个用例名都出现在红名单里
    local name="$1" label="$2" expr="$3"; shift 3
    sed "$expr" "$H/scripts/ui/measure.js" > "$T/um/$name.js"
    node "$um/fake.js" "$T/um/$name.js" > "$T/um/$name.out" 2>&1; local nr=$? r=0 got; got="$(cat "$T/um/$name.out")"
    [ $nr = 1 ] && ! cmp -s "$H/scripts/ui/measure.js" "$T/um/$name.js" || r=1
    for w in "$@"; do has "$got" "$w" || r=1; done
    ok "$label $(grep -E '没抓到|误报的|抛了' "$T/um/$name.out" | tr '\n' ' ')" $r
  }
  neg bad-clip "量数负向核对：撤掉看得见的框的裁剪（visibleRect），滚动容器和 overflow:hidden 里伸出去的变成误报" 's/b = clipBy(cur, b);//' 'n44 #196 负例' 'n20 相对定位 overflow:hidden' 'n21 带 transform'
  neg bad-behind "量数负向核对：撤回同一层按文档序比先后（都没定位的文档流块不比），#196 正例的遮挡方向反过来，红" 's/^      return before(xp\.el, sp\.el, xEl, sEl);/      if (xp.layer === 1) return false; return before(xp.el, sp.el, xEl, sEl);/' 'd36 #196 正例'
  neg bad-deco "量数负向核对：撤掉装饰 svg 的豁免（49f8be8 之前的 measure.js 就是没有这一段），线框 svg 压住按钮变成误报" 's/decorativeSvg(X\.el, I)/false/' 'n46 M-09 负例' 'n47 M-09 负例'
  neg bad-stroke "量数负向核对：撤掉实色粗描边判定，粗描边压住按钮的两条正例红" 's/solidFill(svgStrokeOf(sh, svg)) && !(parseFloat(ss.strokeOpacity) < 0.3) && sw >= 8/false/' 'd40 M-09 正例' 'd41 M-09 正例'
  neg bad-key "量数负向核对：去重键改回直接拼 DOM 节点（拼出来都是 [object HTMLXxxElement]），同一页第二处同标签的真遮挡被吞，红" 's/eid(S\.el) + "|" + eid(X\.el)/S.el + "|" + X.el/' 'd39 同一页两处'
fi
# 核对：同屏同位置对上算量到；量过了没有算编造、记到那家名下；没法量、没量过的屏、控制台、宽屏上的点击区域、没写位置的算要人看；没人提的补成意见
cat > "$T/um/measure.json" <<'J'
[{"page":"home","state":"","width":1440,"kind":"clipped","selector":"#name","text":"王小明","box":[10,10,60,20],"detail":"横向截断 18px，没有省略号","level":"卡点"},
 {"page":"home","state":"","width":1440,"kind":"misaligned","selector":".card","text":"","box":[0,200,900,220],"detail":"同一排三张卡高度不一样","level":"改善"},
 {"page":"home","state":"","width":1440,"kind":"contrast","selector":".hero","text":"","box":[0,0,1440,400],"detail":"没法量：背景是渐变，上面 5 处文字量不了","level":"改善"},
 {"page":"home","state":"","width":390,"kind":"tap-size","selector":"#close","text":"","box":[350,10,16,16],"detail":"16×16，不到 24","level":"改善"}]
J
cat > "$T/um/opinions.jsonl" <<'J'
{"who":"甲","page":"home","state":"","width":1440,"type":"卡点","claim":"clipped","selector":".name","box":[12,12,50,16],"seen":"人名被截断","change":"","gain":"大","cost":"小","evidence":"x"}
{"who":"甲","page":"home","state":"","width":1440,"type":"改善","claim":"overflow-x","selector":"","box":null,"seen":"整页横向溢出","change":"","gain":"中","cost":"小","evidence":"x"}
{"who":"乙","page":"home","state":"","width":1440,"type":"改善","claim":"overlap","selector":"#hero .tag","box":[900,120,80,24],"seen":"角标压住标题","change":"","gain":"中","cost":"小","evidence":"x"}
{"who":"乙","page":"home","state":"","width":1440,"type":"改善","claim":"contrast","selector":".hero h1","box":[40,40,600,80],"seen":"渐变上的字看不清","change":"","gain":"大","cost":"中","evidence":"x"}
{"who":"丙","page":"home","state":"","width":1440,"type":"点子","claim":"","selector":"","box":null,"seen":"首屏可以更活","change":"加个动效","gain":"小","cost":"小","evidence":"x"}
{"who":"丙","page":"other","state":"","width":1440,"type":"改善","claim":"misaligned","selector":".a","box":[1,1,2,2],"seen":"没量过的屏","change":"","gain":"小","cost":"小","evidence":"x"}
{"who":"丙","page":"home","state":"","width":1440,"type":"卡点","claim":"console","selector":"","box":null,"seen":"控制台报错","change":"","gain":"小","cost":"小","evidence":"x"}
{"who":"丙","page":"home","state":"","width":1440,"type":"卡点","claim":"tap-size","selector":"#close","box":[350,10,16,16],"seen":"叉太小","change":"","gain":"中","cost":"小","evidence":"x"}
{"who":"丁","page":"home","state":"","width":1440,"type":"改善","claim":"misaligned","selector":"","box":null,"seen":"没写位置","change":"","gain":"小","cost":"小","evidence":"x"}
J
umcheck() {   # 核对一遍，打印：谁什么结论
  python3 "$um/check.py" --measure "$1" --opinions "$2" --out "$3" > "$3.say" 2>&1; echo "rc=$? $(cat "$3.say")"
  python3 - "$3" <<'PY'
import json, os, sys
for f in ("kept", "dropped"):
    for l in open(os.path.join(sys.argv[1], f + ".jsonl"), encoding="utf-8"):
        d = json.loads(l); print(f, d["who"], d.get("claim") or "-", d.get("check"), d.get("check_why", ""))
print(json.dumps(json.load(open(os.path.join(sys.argv[1], "fabrications.json"), encoding="utf-8")), ensure_ascii=False, sort_keys=True))
PY
}
mkdir -p "$T/um/o1"; got="$(umcheck "$T/um/measure.json" "$T/um/opinions.jsonl" "$T/um/o1")"
has "$got" "kept 甲 clipped 量到了" && has "$got" "dropped 甲 overflow-x 编造" && has "$got" "dropped 乙 overlap 编造" && has "$got" "kept 乙 contrast 要人看 这里的对比度量不了" && has "$got" "kept 丙 console 要人看" && has "$got" "kept 丙 misaligned 要人看 这一屏" && has "$got" "kept 丙 tap-size 要人看 点击区域只在窄屏" && has "$got" "kept 丁 misaligned 要人看 没写选择器也没写框" && has "$got" "kept 丙 -  " && has "$got" "kept measure misaligned 量到了" && has "$got" "kept measure tap-size 量到了" && ! has "$got" "kept measure clipped" && has "$got" '"丁": 0' && has "$got" '"乙": 1' && has "$got" '"甲": 1'; ok "核对：对上的量到，量过了没有的算编造记到那家名下，没法量、没量过的屏、控制台、宽屏上的点击区域、没写位置的算要人看，没人提的补成意见" $?
# 负向核对：把“编造”改成“量到了”，上面那条红
sed 's/return "编造", "这一屏量过了，这个位置没有%s" % claim, None/return "量到了", "", None/' "$um/check.py" > "$T/um/check-bad.py"
cp "$um/check.py" "$T/um/check-good.py"; cp "$T/um/check-bad.py" "$um/check.py"; mkdir -p "$T/um/o2"; nodeb="$(umcheck "$T/um/measure.json" "$T/um/opinions.jsonl" "$T/um/o2")"; cp "$T/um/check-good.py" "$um/check.py"
has "$nodeb" "kept 乙 overlap 量到了"; ok "核对负向核对：把编造改成量到了，用例红" $?
: > "$T/um/empty.jsonl"; mkdir -p "$T/um/o3"; e="$(umcheck "$T/um/measure.json" "$T/um/empty.jsonl" "$T/um/o3")"
has "$e" "rc=0" && has "$e" "没收到意见" && ! has "$e" "kept measure contrast"; ok "没有值得提的交空文件：合格，不记编造，“没法量”的不补成意见 $e" $?
python3 "$um/check.py" --measure "$T/um/opinions.jsonl" --opinions "$T/um/empty.jsonl" --out "$T/um/o4" >/dev/null 2>&1; [ $? = 2 ]; ok "量数文件坏了退出 2" $?
cat > "$T/um/measure_new.json" <<'J'
[{"page":"home","state":"","width":1440,"kind":"broken-img","selector":"img#hero","box":[0,0,120,80],"detail":"图片加载失败","level":"卡点"},
 {"page":"home","state":"","width":1440,"kind":"placeholder","selector":"#lede","box":[0,100,200,20],"detail":"占位残渣：lorem ipsum","level":"卡点"}]
J
cat > "$T/um/opinions_new.jsonl" <<'J'
{"who":"甲","page":"home","state":"","width":1440,"type":"卡点","claim":"broken-img","selector":"img#hero","box":[0,0,120,80],"seen":"破图","change":"","gain":"大","cost":"小","evidence":"x"}
{"who":"甲","page":"home","state":"","width":1440,"type":"卡点","claim":"placeholder","selector":"#lede","box":[0,100,200,20],"seen":"占位文案","change":"","gain":"中","cost":"小","evidence":"x"}
J
mkdir -p "$T/um/o5"; newgot="$(umcheck "$T/um/measure_new.json" "$T/um/opinions_new.jsonl" "$T/um/o5")"
has "$newgot" "kept 甲 broken-img 量到了" && has "$newgot" "kept 甲 placeholder 量到了" && ! has "$newgot" "dropped"; ok "核对识别新类别：broken-img/placeholder 对上量数算量到，不丢弃" $?
# 真排版的测试页：本机有 Chrome 或 Chromium 才跑（无头 --dump-dom 取结果）；没有就跳过说一声，不算红
chrome=""
for c in "${CHROME:-}" google-chrome google-chrome-stable chromium chromium-browser "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"; do
  [ -n "$c" ] || continue
  if [ "${c#/}" != "$c" ]; then [ -x "$c" ] && { chrome="$c"; break; }; else command -v "$c" >/dev/null 2>&1 && { chrome="$c"; break; }; fi
done
if [ -z "$chrome" ]; then echo "  跳过 量数·测试页：这台机器没有 Chrome 或 Chromium，真排版没量（有浏览器的机器上 fac selfcheck --only 量数 会跑）"
else
  cp "$H/scripts/ui/measure.js" "$um/measure.js"
  cat > "$um/page.html" <<'HTM'
<!doctype html><meta charset="utf-8"><title>量数测试页</title>
<style>
body{margin:0;font:16px/1.25 system-ui,sans-serif;color:#111;background:#fff}
.case{padding:12px 16px;border-bottom:1px solid #ddd}.cap{margin:0 0 8px;font-size:12px;color:#555}
.d1{width:80px;overflow:hidden;white-space:nowrap}.d2{width:80px;overflow:hidden;white-space:nowrap;text-overflow:ellipsis}
.d3{width:200px;height:36px;overflow:hidden;line-height:18px}.d4{color:#aaa}.d5{color:#eee}
.cards{display:flex;gap:10px;align-items:flex-start}.cards .card{width:120px;height:160px;background:#f2f2f2;border-radius:8px}
.chips{display:flex;gap:10px;align-items:flex-start}.chip{width:80px;height:32px;background:#eef;border-radius:8px}
.btns{display:flex;gap:10px;align-items:flex-start}.btn{width:80px;height:40px;background:#dde}
.wide{width:1600px;height:20px;background:#eee}
#d10{position:relative;height:60px;width:400px}#d10 button{position:absolute;left:20px;top:10px;width:120px;height:40px}#d10 .plate{position:absolute;left:60px;top:0;width:200px;height:60px;background:#fff;border:1px solid #ccc}
#d11{position:relative;height:40px;width:300px}#d11 .label{position:absolute;left:20px;top:0;width:160px;height:24px;background:#fff;border:1px solid #ccc}
#d12{position:relative;width:300px;height:80px}#d12 button{width:120px;height:40px}#d12 .stretch{position:absolute;inset:0}
#d13{position:relative;width:300px;height:60px}#d13 .hot{position:absolute;left:16px;top:0;width:56px;height:20px;background:#fdd}
a.n1{position:relative;display:block;width:300px;height:100px;border:1px solid #ccc;color:#111}.n1 .badge{position:absolute;right:0;top:0;width:40px;height:20px;background:#fdd}
.n2 a{display:inline-block;margin-left:-12px}.n2 img{width:40px;height:40px;border-radius:50%;background:#99c}
#n3{position:relative;height:60px;width:400px}#n3 .modal{position:absolute;left:50px;top:0;width:300px;height:60px;background:#fff;border:2px solid #333}
/* 顶栏写 z-index 才真盖在后面的内容上面；负边距的优先级要压过 .n4 p，不然段落规规矩矩排在顶栏下面，根本没叠上 */
.n4 .stick{position:sticky;top:0;z-index:1;height:40px;background:#fff;border:1px solid #ccc}.n4 p{margin:0;width:200px}.n4 .under-next{position:relative;margin-top:-20px}.n4 .under-prev{position:relative;margin-bottom:-10px}
#n5{position:relative;height:60px;width:300px}#n5 button{width:120px;height:40px}#n5 .deco{position:absolute;inset:0}
.n6{background:linear-gradient(#123,#789);color:#fff;padding:20px}.n7{display:flex;gap:10px;width:600px;overflow-x:auto}.n7 .card{flex:none;width:220px;height:100px;background:#f2f2f2}
.n8{display:flex;gap:16px;align-items:flex-start}.n8 svg{width:24px;height:24px;fill:#345}.n8 h2{margin:0;font-size:24px}
.n9{display:flex;gap:12px;align-items:baseline}.n9 span{background:#eef}.n9 .big{font-size:24px;padding:4px 8px}
.n10 a{color:#06c}.n11 button{width:20px;height:20px}.n11 .far{margin-left:180px;width:80px;height:40px}
.n12{background:rgba(0,0,0,.5);color:#000;padding:8px;width:300px}.n13{width:80px;overflow:hidden;white-space:nowrap}.n14{font-size:24px;color:#8e8e8e}
a.n15{display:inline-block;width:14px;height:14px;background:#345}
/* F1 包含块链正反回归：.p16 省略号常规流；.p17 相对定位裁剪；.p18 静态 overflow 不裁绝对定位；.p19 普通相对 overflow 不裁 fixed；.p20 transform 建立 fixed 包含块后裁剪；.p21 translate 建立 fixed 包含块后裁剪；.p22 去掉 translate 后不裁 fixed 文字 */
.p16,.p17,.p18{position:relative;width:340px;height:32px}.p16 .ell{width:160px;height:24px;overflow:hidden;text-overflow:ellipsis;white-space:nowrap}
.p17 .wrap{position:relative;width:160px;height:24px;overflow:hidden}.p18 .wrap{position:static;width:160px;height:24px;overflow:hidden}
.p17 .abs,.p18 .abs{position:absolute;left:0;top:0;width:520px;white-space:nowrap;line-height:24px}
.p16 .adj,.p17 .adj,.p18 .adj{position:absolute;left:190px;top:0;width:80px;height:24px}
.p19{position:relative;width:160px;height:24px;overflow:hidden}.p19 .fix{position:fixed;left:800px;top:0;width:520px;white-space:nowrap;line-height:24px}.p19 .adj{position:fixed;left:990px;top:0;width:80px;height:24px}
.p20{position:relative;width:160px;height:24px;overflow:hidden;transform:translateZ(0)}.p20 .fix{position:fixed;left:0;top:0;width:520px;white-space:nowrap;line-height:24px;margin:0}.p20 .adj{position:absolute;left:190px;top:0;width:80px;height:24px}
.p21{position:relative;width:160px;height:24px;overflow:hidden;translate:1px}.p21 .fix{position:fixed;left:0;top:0;width:520px;white-space:nowrap;line-height:24px;margin:0}.p21 .adj{position:fixed;left:190px;top:0;width:80px;height:24px}
.p22{position:relative;width:160px;height:24px;overflow:hidden}.p22 .fix{position:fixed;left:0;top:0;width:520px;white-space:nowrap;line-height:24px;margin:0}.p22 .adj{position:fixed;left:190px;top:0;width:80px;height:24px}
img.uisize{width:120px;height:80px;display:block;background:#eee}.todo-btn{min-width:88px;min-height:32px}
img.px{width:1px;height:1px;display:block}.off-left{position:absolute;left:-9999px;top:0;width:120px;height:80px;display:block}.off-top{position:absolute;left:0;top:-9999px;width:120px;height:80px;display:block}
/* #196 与 M-09 正反回归；.heavy 是 fill:none、只靠描边的装饰 svg，描边宽度写在图形自己的 stroke-width 上 */
.x196{display:flex;flex-direction:column;width:320px;height:300px}.x196 .mid{flex:1;height:240px}.x196 .mid.scroll{overflow-y:auto;overflow-x:hidden}
.x196 article{width:320px;height:300px;background:#fff}.x196 button{display:block;width:120px;height:40px;margin:12px 16px}
.x196 .far{margin-top:170px}
.x196 .foot{flex-shrink:0;height:60px;background:#fafafa;padding:8px 16px}
.m09{position:relative;width:320px;height:160px}.m09 p,.m09 .shield{margin:0;padding:8px 16px}.m09 button{width:120px;height:40px;margin:0 16px}
.m09 .bg{position:absolute;left:0;top:0;width:320px;height:160px;z-index:-1}
.m09 .wire,.m09 .solid{position:absolute;left:40px;top:20px;width:220px;height:80px}
.m09 .wire{pointer-events:none;fill:none;stroke:#999}.m09 .solid{pointer-events:none;z-index:10}
.m09 .plate{position:absolute;left:0;top:0;width:320px;height:160px;pointer-events:none;z-index:10;background:#fff}
.m09 .heavy{position:absolute;left:40px;top:20px;width:220px;height:80px;pointer-events:none;fill:none;stroke:#c81e1e}
.d39 .row{position:relative;width:300px;height:60px}.d39 .row button{position:absolute;left:0;top:0;width:120px;height:40px}.d39 .cover{position:absolute;left:0;top:0;width:120px;height:40px;background:#fdd}
</style>
<body>
<section class="case cd1" data-case="d1"><p class="cap">埋的毛病 1：人名被截断，没有省略号</p><div class="d1" id="d1">王小明发来的一条很长的消息</div></section>
<section class="case cd2" data-case="d2"><p class="cap">埋的毛病 2：截断，有省略号（只算改善）</p><div class="d2" id="d2">王小明发来的一条很长的消息</div></section>
<section class="case cd3" data-case="d3"><p class="cap">埋的毛病 3：竖向被切掉一行</p><div class="d3" id="d3">第一行文字第二行文字第三行文字第四行文字第五行文字第六行文字第七行文字第八行文字第九行文字第十行文字</div></section>
<section class="case cd4" data-case="d4"><p class="cap">埋的毛病 4：灰字对比度不够</p><div class="d4" id="d4">次要说明文字</div></section>
<section class="case cd5" data-case="d5"><p class="cap">埋的毛病 5：字几乎看不见</p><div class="d5" id="d5">水印一样的字</div></section>
<section class="case cd6" data-case="d6"><p class="cap">埋的毛病 6：同一排三张卡，第三张矮</p><div class="cards"><div class="card"></div><div class="card"></div><div class="card" style="height:120px"></div></div></section>
<section class="case cd7" data-case="d7"><p class="cap">埋的毛病 7：同一排圆角不一样</p><div class="chips"><div class="chip"></div><div class="chip"></div><div class="chip" style="border-radius:0"></div></div></section>
<section class="case cd8" data-case="d8"><p class="cap">埋的毛病 8：同一排顶边不齐</p><div class="btns"><button class="btn">甲</button><button class="btn" style="margin-top:12px">乙</button><button class="btn">丙</button></div></section>
<section class="case cd9" data-case="d9"><p class="cap">埋的毛病 9：整页横向溢出</p><div class="wide"></div></section>
<section class="case cd10" data-case="d10"><p class="cap">埋的毛病 10：按钮被有背景的块盖住</p><div id="d10"><button>买</button><div class="plate"></div></div></section>
<section class="case cd11" data-case="d11"><p class="cap">埋的毛病 11：文字被色块压住</p><div id="d11">这是一段要读的说明文字<div class="label"></div></div></section>
<section class="case cd12" data-case="d12"><p class="cap">埋的毛病 12：透明的整块链接压在按钮上</p><div id="d12"><button>详情</button><a class="stretch" href="#x"></a></div></section>
<section class="case cd13" data-case="d13"><p class="cap">埋的毛病 13：角标压到字上</p><div id="d13">这里有一段标题文字<span class="hot"></span></div></section>
<section class="case cd14" data-case="d14"><p class="cap">埋的毛病 14：粘顶栏盖住排在它后面的内容</p><div class="n4"><div class="stick"></div><p class="under-next">被顶栏压住的第一行</p></div></section>
<section class="case cd15" data-case="d15"><p class="cap">埋的毛病 15：窄屏上两个小图标链接挨着（只在窄屏量）</p><a class="n15" href="#a"></a><a class="n15" href="#b"></a></section>
<section class="case cd16" data-case="d16"><p class="cap">F1 正例：省略号常规流文字被裁剪，不误报 overlap</p><div class="p16"><div class="ell">这是一段很长很长会被省略号截断的标题文字</div><button class="adj">按钮</button></div></section>
<section class="case cd17" data-case="d17"><p class="cap">F1 正例：position:relative 祖先成为包含块，绝对定位文字被裁剪不报 overlap</p><div class="p17"><div class="wrap"><div class="abs">这是一段很长很长的绝对定位文字会穿过旁边的按钮区域</div></div><button class="adj">按钮</button></div></section>
<section class="case cd18" data-case="d18"><p class="cap">F1 反例：静态 overflow:hidden 祖先不裁绝对定位文字，必须报 overlap</p><div class="p18"><div class="wrap"><span class="abs">这是一段很长很长的绝对定位文字会穿过旁边的按钮区域</span></div><button class="adj">按钮</button></div></section>
<section class="case cd19" data-case="d19"><p class="cap">F1 反例：普通相对定位 overflow:hidden 祖先不裁 fixed 文字，必须报 overlap</p><div class="p19"><div class="fix">这是一段很长很长的固定定位文字会穿过旁边的按钮区域</div><button class="adj">按钮</button></div></section>
<section class="case cd20" data-case="d20"><p class="cap">F1 正例：transform 建立 fixed 包含块，fixed 文字被裁剪不报 overlap</p><div class="p20"><p class="fix">这是一段很长很长的固定定位文字会穿过旁边的按钮区域</p><button class="adj">按钮</button></div></section>
<section class="case cd21" data-case="d21"><p class="cap">F1 正例：translate 建立 fixed 包含块，fixed 文字被裁剪不报 overlap</p><div class="p21"><p class="fix">这是一段很长很长的固定定位文字会穿过旁边的按钮区域</p><button class="adj">按钮</button></div></section>
<section class="case cd22" data-case="d22"><p class="cap">F1 反例：去掉 translate 后 fixed 文字不被裁，压住按钮必须报 overlap</p><div class="p22"><p class="fix">这是一段很长很长的固定定位文字会穿过旁边的按钮区域</p><button class="adj">按钮</button></div></section>
<section class="case cd23" data-case="d23"><p class="cap">埋的毛病 23：真实 404 破图</p><img class="uisize" src="missing-product.png" alt="产品图"></section>
<section class="case cd24" data-case="d24"><p class="cap">埋的毛病 24：lorem ipsum 占位文案</p><div>Lorem ipsum dolor sit amet</div></section>
<section class="case cd25" data-case="d25"><p class="cap">埋的毛病 25：看板 TODO 待办（改善提醒）</p><div>TODO: 买牛奶</div></section>
<section class="case cd26" data-case="d26"><p class="cap">埋的毛病 26：JS 参考页标题 undefined（改善提醒）</p><h1>undefined</h1></section>
<section class="case cd27" data-case="d27"><p class="cap">埋的毛病 27：导航链接孤立 NaN（改善提醒）</p><nav><a href="#nan">NaN</a></nav></section>
<section class="case cd28" data-case="d28"><p class="cap">埋的毛病 28：键值末尾 NaN 渲染值（改善提醒）</p><div>余额：NaN</div></section>
<section class="case cd29" data-case="d29"><p class="cap">埋的毛病 29：[object Object] 漏出</p><div>渲染结果 [object Object]</div></section>
<section class="case cd30" data-case="d30"><p class="cap">埋的毛病 30：控件里的 TODO 冒号说明也量出（改善提醒）</p><button class="todo-btn">TODO: 接接口</button></section>
<section class="case cd31" data-case="d31"><p class="cap">埋的毛病 31：日志行 FIXME（改善提醒）</p><div>[WARN] FIXME: remove</div></section>
<section class="case cn1" data-case="n1"><p class="cap">正常设计 1：角标在卡片角上</p><a class="n1" href="#card"><span style="position:absolute;left:12px;top:12px">卡片标题</span><span class="badge"></span></a></section>
<section class="case cn2" data-case="n2"><p class="cap">正常设计 2：头像堆</p><div class="n2"><a href="#u1"><img src="data:image/gif;base64,R0lGODlhAQABAIAAAP///wAAACH5BAEAAAAALAAAAAABAAEAAAICRAEAOw==" alt=""></a><a href="#u2"><img src="data:image/gif;base64,R0lGODlhAQABAIAAAP///wAAACH5BAEAAAAALAAAAAABAAEAAAICRAEAOw==" alt=""></a><a href="#u3"><img src="data:image/gif;base64,R0lGODlhAQABAIAAAP///wAAACH5BAEAAAAALAAAAAABAAEAAAICRAEAOw==" alt=""></a></div></section>
<section class="case cn3" data-case="n3"><p class="cap">正常设计 3：弹层盖住后面的字</p><div id="n3">后面的说明文字<div class="modal" role="dialog"></div></div></section>
<section class="case cn4" data-case="n4"><p class="cap">正常设计 4：滚到粘顶栏下面去的</p><div class="n4"><p class="under-prev">已经滚上去的字</p><div class="stick"></div></div></section>
<section class="case cn5" data-case="n5"><p class="cap">正常设计 5：透明的装饰层压在按钮上</p><div id="n5"><button>保存</button><div class="deco"></div></div></section>
<section class="case cn6" data-case="n6"><p class="cap">正常设计 6：渐变上的字（标没法量）</p><div class="n6">渐变上的大标题</div></section>
<section class="case cn7" data-case="n7"><p class="cap">正常设计 7：横向滚动条里的卡片</p><div class="n7"><div class="card">一</div><div class="card">二</div><div class="card">三</div></div></section>
<section class="case cn8" data-case="n8"><p class="cap">正常设计 8：图标挨着标题</p><div class="n8"><svg viewBox="0 0 1 1"><rect width="1" height="1"/></svg><h2>标题</h2></div></section>
<section class="case cn9" data-case="n9"><p class="cap">正常设计 9：基线对齐的一排</p><div class="n9"><span>小</span><span class="big">大</span></div></section>
<section class="case cn10" data-case="n10"><p class="cap">正常设计 10：句子里的链接</p><p>详情见<a href="#d">这份说明</a>的后半部分。</p></section>
<section class="case cn11" data-case="n11"><p class="cap">正常设计 11：孤零零的小按钮</p><div class="n11"><button>+</button><button class="far">新建</button></div></section>
<section class="case cn12" data-case="n12"><p class="cap">正常设计 12：半透明深色块上的黑字</p><div class="n12">深色块上的黑字</div></section>
<section class="case cn13" data-case="n13"><p class="cap">正常设计 13：标了不量</p><div class="n13" data-measure="ignore">王小明发来的一条很长的消息</div></section>
<section class="case cn14" data-case="n14"><p class="cap">正常设计 14：大字对比度够 3</p><div class="n14">够大的灰字标题</div></section>
<section class="case cn15" data-case="n15"><p class="cap">正常设计 15：宽屏不量点击区域（窄屏上这两条算毛病 15 的同类，不算这里）</p><a href="#c" style="display:inline-block;width:14px;height:14px;background:#345"></a><a href="#e" style="display:inline-block;width:14px;height:14px;background:#345"></a></section>
<section class="case cn16" data-case="n16"><p class="cap">正常设计 16：TODO 列头、TODO 按钮与 FIXME (3) 计数</p><div class="board-col">TODO</div><button class="todo-btn">TODO</button><div>FIXME (3)</div></section>
<section class="case cn17" data-case="n17"><p class="cap">正常设计 17：合法 JavaScript 正文</p><div>In JavaScript, undefined and NaN are values.</div></section>
<section class="case cn18" data-case="n18"><p class="cap">正常设计 18：自定义懒加载 data-src 且 src 为空</p><img class="uisize" src="" data-src="real-product.png" alt="懒加载产品图"></section>
<section class="case cn19" data-case="n19"><p class="cap">正常设计 19：自定义懒加载 data-src 且 data: 占位</p><img class="uisize" src="data:image/gif;base64,AAAA" data-src="real-product.png" alt="懒加载产品图"></section>
<section class="case cn20" data-case="n20"><p class="cap">正常设计 20：首屏外原生 loading=lazy 图片</p><img class="uisize" loading="lazy" src="missing-product.png" alt="首屏外图片"></section>
<section class="case cn21" data-case="n21"><p class="cap">正常设计 21：TODO 按钮无冒号</p><button class="todo-btn">TODO</button></section>
<section class="case cn22" data-case="n22"><p class="cap">正常设计 22：1×1 的 404 埋点像素</p><img class="px" src="missing-pixel.png" width="1" height="1" alt=""></section>
<section class="case cn23" data-case="n23"><p class="cap">正常设计 23：left:-9999px 藏到画布左边的 404 统计图</p><img class="off-left" src="missing-hidden.png" alt="隐藏统计图"></section>
<section class="case cn24" data-case="n24"><p class="cap">正常设计 24：top:-9999px 藏到画布上方的 404 统计图</p><img class="off-top" src="missing-hidden.png" alt="隐藏统计图"></section>
<section class="case cn44" data-case="n44"><p class="cap">#196 负例：滚动容器 overflow-y:auto 裁掉超出底部的卡片和按钮，不误报盖住底部栏</p><div class="x196"><div class="mid scroll"><article><button>立即购买</button><button class="far" aria-label="底部按钮"></button></article></div><div class="foot">底部固定栏的说明文字</div></div></section>
<section class="case cd36" data-case="d36"><p class="cap">#196 正例：去掉滚动容器 overflow 后，卡片伸出中段，后画的底部栏盖住卡片里的按钮（Chrome 在相交处点到的是底部栏）</p><div class="x196"><div class="mid"><article><button>立即购买</button><button class="far" id="overflow" aria-label="底部按钮"></button></article></div><div class="foot">底部固定栏的说明文字</div></div></section>
<section class="case cn45" data-case="n45"><p class="cap">M-09 负例：z-index:-1 的全屏背景 svg 压在文字和按钮下</p><div class="m09"><svg class="bg" viewBox="0 0 320 160" aria-hidden="true"><rect width="320" height="160" fill="#eee"/></svg><p>页面标题文字</p><button>查看详情</button></div></section>
<section class="case cn46" data-case="n46"><p class="cap">M-09 负例：aria-hidden 且 pointer-events:none 的 fill:none 线框 svg 跨过文字和按钮</p><div class="m09"><p>标题文字</p><button>提交按钮</button><svg class="wire" viewBox="0 0 220 80" aria-hidden="true"><path d="M0 0 L220 80 L0 80 Z"/></svg></div></section>
<section class="case cd37" data-case="d37"><p class="cap">M-09 正例：高 z-index 且 pointer-events:none 的实心填充 svg 盖住按钮</p><div class="m09"><p>标题文字</p><button>提交按钮</button><svg class="solid" viewBox="0 0 220 80" aria-hidden="true"><rect width="220" height="80" fill="#fdd"/></svg></div></section>
<section class="case cd38" data-case="d38"><p class="cap">M-09 正例：高 z-index 且 pointer-events:none 的实色背景 svg 盖住文字</p><div class="m09"><div class="shield">被遮罩盖住的标题文字</div><svg class="plate" viewBox="0 0 320 160" aria-hidden="true"><path d="M0 0 L320 160"/></svg></div></section>
<section class="case cd39" data-case="d39"><p class="cap">同一页两处标签一样的真遮挡：两组按钮各被一个色块盖住，两处都要报</p><div class="d39"><div class="row"><button id="buy1">购买一</button><div class="cover"></div></div><div class="row"><button id="buy2">购买二</button><div class="cover"></div></div></div></section>
<section class="case cd40" data-case="d40"><p class="cap">M-09 正例：aria-hidden 且 pointer-events:none、fill:none 但 30px 实色描边的 svg 压住按钮</p><div class="m09"><p>标题文字</p><button>提交按钮</button><svg class="heavy" viewBox="0 0 220 80" aria-hidden="true"><path d="M10 45 Q110 15 210 45" stroke-width="30"/></svg></div></section>
<section class="case cn47" data-case="n47"><p class="cap">M-09 负例：细描边（2px）、很淡的粗描边（stroke-opacity .2）、不压上来的粗描边，都还是装饰</p><div class="m09"><p>标题文字</p><button>提交按钮</button><svg class="heavy" viewBox="0 0 220 80" aria-hidden="true"><path d="M0 0 L220 80" stroke-width="2"/><path d="M10 45 Q110 15 210 45" stroke-width="30" stroke-opacity="0.2"/><path d="M196 8 L216 8" stroke-width="12"/></svg></div></section>
<pre id="out"></pre>
<script src="measure.js"></script>
<script>
(function () {
  function imagesReady() {
    var imgs = document.querySelectorAll("img");
    for (var i = 0; i < imgs.length; i++) {
      var img = imgs[i];
      if (String(img.getAttribute("loading") || "").toLowerCase() === "lazy") continue;
      var src = String(img.getAttribute("src") || "").trim();
      if (!src || /^data:/i.test(src)) continue;
      if (!img.complete) return false;
    }
    return true;
  }
  var startedAt = Date.now(), ran = false;
  function run() {
    if (ran) return;
    ran = true;
    var found = uiMeasure({ page: "test", state: "", width: window.innerWidth }), hit = {};
  found.forEach(function (f) {
    var el = null, c = f.kind === "overflow-x" ? "d9" : "";
    try { el = document.querySelector(f.selector); } catch (e) {}
    if (!c && el) c = el.closest("[data-case]") ? el.closest("[data-case]").getAttribute("data-case") : "";
    if (String(f.detail).indexOf("没法量") === 0) c = "";   // 没法量不是毛病，不算误报
    (hit[c || "页面"] = hit[c || "页面"] || []).push(f.kind + "/" + f.level + " " + f.selector + "：" + f.detail);
  });
  var d = [], n = [], wide = window.innerWidth > 480;
  document.querySelectorAll("[data-case]").forEach(function (s) {
    var k = s.getAttribute("data-case");
    if (wide ? k === "d15" : k === "n15") return;   // 点击区域只在窄屏量：宽屏上毛病 15 不计；窄屏上“宽屏不量”那两条跟毛病 15 一样要报，不算正常设计
    (k.charAt(0) === "d" ? d : n).push(k);
  });
  var need = { d3: "竖向", d16: "有省略号", d17: "clipped", d18: "overlap", d19: "overlap", d20: "clipped", d21: "clipped", d22: "overlap",
    d23: "broken-img/卡点", d24: "placeholder/卡点", d25: "placeholder/改善", d26: "placeholder/改善", d27: "placeholder/改善", d28: "placeholder/改善", d29: "placeholder/卡点", d30: "placeholder/改善", d31: "placeholder/改善",
    d36: "overlap/卡点", d37: "overlap/卡点", d38: "overlap/卡点", d39: "overlap/卡点", d40: "overlap/卡点" };   // 不光要报，报的还得是这个毛病和这层：d3 埋的是竖向截断，报成横向的不算抓到
  // 遮挡方向和处数：每一对都要有一桩卡点，“：被 ”前面是被盖的、后面是盖它的。d36 是后画的底部栏盖住卡片里的按钮，反过来说底部栏被卡片盖住不算抓到；d39 两处都要报
  var face = { d36: [["button#overflow", "div.foot"]], d39: [["button#buy1", "div.cover"], ["button#buy2", "div.cover"]] };   // d36 的按钮写 id：不然它跟 n44 那个的三段选择器一模一样，报到谁头上分不清
  var faced = function (k) { return !face[k] || face[k].every(function (pr) { return (hit[k] || []).some(function (x) { var p = x.split("：被 "); return x.indexOf("overlap/卡点") === 0 && p.length === 2 && p[0].indexOf(pr[0]) >= 0 && p[1].indexOf(pr[1]) >= 0; }); }); };
  var ban = { d16: "overlap", d17: "overlap", d20: "overlap", d21: "overlap", d36: "div.foot:nth-of-type(2)：被 " };   // 正例同时不许误报 overlap；d36 底部栏在上面，不许报成它被卡片盖住
  var miss = d.filter(function (k) { return !hit[k] || (need[k] && !hit[k].some(function (x) { return x.indexOf(need[k]) >= 0; })) || !faced(k); }), fp = n.filter(function (k) { return hit[k]; });
  var wrong = d.filter(function (k) { return ban[k] && (hit[k] || []).some(function (x) { return x.indexOf(ban[k]) >= 0; }); });
  var caught = d.filter(function (k) { return miss.indexOf(k) < 0 && wrong.indexOf(k) < 0; }).length;
  var s = "UMBEGIN" + JSON.stringify({ width: window.innerWidth, caught: caught, defects: d.length, false: fp.length, normals: n.length, miss: miss, wrong: wrong, fp: fp, hit: hit }) + "UMEND";
  document.getElementById("out").textContent = s;
  if (window.parent !== window) parent.postMessage(s, "*");   // 套在 iframe 里量（窄屏）：结果交给外层
  }
  function waitAndRun() {
    if (ran) return;
    if (imagesReady() || Date.now() - startedAt >= 1500) { run(); return; }
    setTimeout(waitAndRun, 50);
  }
  if (document.readyState === "complete") waitAndRun();
  else {
    window.addEventListener("load", waitAndRun);   // 等 load 事件和图片加载（404 也是 complete=true）落地后再量，避免同步解析阶段读到未稳定状态
    setTimeout(waitAndRun, Math.max(0, 1500 - (Date.now() - startedAt)));   // 超时兜底，绝不挂死
  }
})();
</script>
HTM
  # 新版 Chrome 的窗口最窄只有 500：比它窄的宽度（390 这种）把页面放进这么宽的 iframe 里量，iframe 不受窗口下限影响；
  # 页面在框里时把结果 postMessage 给外层，--dump-dom 看的是外层。量到的宽不等于要的宽也算红
  cat > "$um/frame.html" <<'HTM'
<!doctype html><meta charset="utf-8"><title>量数测试页（套框）</title>
<style>html,body{margin:0}iframe{display:block;border:0}</style>
<iframe id="f"></iframe><pre id="out"></pre>
<script>
var f = document.getElementById("f"), w = +location.hash.slice(1);
f.style.width = w + "px"; f.style.height = "844px"; f.src = "page.html";
addEventListener("message", function (e) { if (e.source === f.contentWindow && typeof e.data === "string" && e.data.slice(-5) === "UMEND") document.getElementById("out").textContent = e.data; });
</script>
HTM
  cat > "$um/sum.py" <<'PY'
import json, re, sys
m = re.search(r"UMBEGIN(.*?)UMEND", open(sys.argv[1], encoding="utf-8").read(), re.S)
if not m: print("测试页没有量出结果（没跑到脚本，或者浏览器没起来）"); sys.exit(3)
d = json.loads(m.group(1)); want = int(sys.argv[2])
ok = d["caught"] == d["defects"] and d["false"] == 0 and d["width"] == want and not d.get("wrong")
print("宽 %d%s：埋的毛病 %d 种抓到 %d，正常设计 %d 种误报 %d%s%s%s%s" % (d["width"], "" if d["width"] == want else "（要 %d，没量到这么宽）" % want, d["defects"], d["caught"], d["normals"], d["false"],
      "；没抓到 " + " ".join(d["miss"]) if d["miss"] else "", "；不该报 " + " ".join(k + "（" + "；".join(d["hit"][k]) + "）" for k in d.get("wrong", [])) if d.get("wrong") else "",
      "；误报 " + " ".join(k + "（" + "；".join(d["hit"][k]) + "）" for k in d["fp"]) if d["fp"] else "", ""))
sys.exit(0 if ok else 1)
PY
  for w in 1440 390; do
    h=900; [ "$w" = 390 ] && h=844
    win=$w; url="file://$um/page.html"
    [ "$w" -lt 500 ] && { win=500; url="file://$um/frame.html#$w"; }
    "$H/scripts/compat/timeout" 90 "$chrome" --headless=new --disable-gpu --no-sandbox --allow-file-access-from-files --window-size="$win,$h" --virtual-time-budget=4000 --dump-dom "$url" 2>/dev/null > "$T/um/dom.$w"
    python3 "$um/sum.py" "$T/um/dom.$w" "$w" > "$T/um/sum.$w" 2>&1
    r=$?; ok "量数·测试页 $chrome 宽 ${w}：埋的毛病都抓到，正常设计都不报，量到的宽就是这么多 $(cat "$T/um/sum.$w" | head -c 600)" $r   # 退出码先存进 r，理由同上
  done
  # 负向核对：撤掉埋点像素与视口外藏图的破图豁免再真排版一遍，n22、n23、n24 必须变成误报，d23 照旧抓到
  python3 - "$H/scripts/ui/measure.js" "$um/measure-neg.js" <<'PYNEG'
import sys
src, out = sys.argv[1], sys.argv[2]
s = open(src, encoding='utf-8').read()
for x in ('        if (e.b[2] <= 2 && e.b[3] <= 2) continue;\n',
          '        if (e.b[0] + e.b[2] <= 0 || e.b[1] + e.b[3] <= 0 || ((view.innerWidth || 0) > 0 && e.b[0] >= view.innerWidth)) continue;\n'):
    if s.count(x) != 1:
        raise SystemExit('破图豁免负向替换锚点不对')
    s = s.replace(x, '', 1)
open(out, 'w', encoding='utf-8').write(s)
PYNEG
  sed 's/<script src="measure.js"><\/script>/<script src="measure-neg.js"><\/script>/' "$um/page.html" > "$um/page-neg.html"
  "$H/scripts/compat/timeout" 90 "$chrome" --headless=new --disable-gpu --no-sandbox --allow-file-access-from-files --window-size=1440,900 --virtual-time-budget=4000 --dump-dom "file://$um/page-neg.html" 2>/dev/null > "$T/um/dom.neg"
  python3 "$um/sum.py" "$T/um/dom.neg" 1440 > "$T/um/sum.neg" 2>&1; nr=$?
  [ $nr = 1 ] && ! cmp -s "$um/measure.js" "$um/measure-neg.js"; r=$?   # 撤过的脚本必须跟原脚本不一样
  [ $r = 0 ] && has "$(cat "$T/um/sum.neg")" '误报 n22（broken-img/卡点' && has "$(cat "$T/um/sum.neg")" ' n23（broken-img/卡点' && has "$(cat "$T/um/sum.neg")" ' n24（broken-img/卡点' && ! has "$(cat "$T/um/sum.neg")" '没抓到'; r=$((r | $?))
  ok "量数负向核对：撤掉埋点像素与视口外藏图的破图豁免，真排版里 n22、n23、n24 变误报、d23 照旧抓到 $(head -c 500 "$T/um/sum.neg")" $r
  # #196、M-09 返工：真排版上两处修改各撤一次。同一层文档序撤了，d36 的遮挡方向反过来算没抓到；装饰 svg 豁免撤了，n46、n47 变误报
  for rev in behind deco; do
    case "$rev" in
      behind) sed 's/^      return before(xp\.el, sp\.el, xEl, sEl);/      if (xp.layer === 1) return false; return before(xp.el, sp.el, xEl, sEl);/' "$H/scripts/ui/measure.js" > "$um/measure-$rev.js"; label="量数负向核对：撤回同一层按文档序比先后，真排版里 #196 正例多报一条“底部栏被卡片盖住”，方向反了，算没抓到" ;;
      deco) sed 's/decorativeSvg(X\.el, I)/false/' "$H/scripts/ui/measure.js" > "$um/measure-$rev.js"; label="量数负向核对：撤掉装饰 svg 的豁免，真排版里线框 svg 跨过按钮的 n46、n47 变误报、d36 照旧抓到" ;;
    esac
    sed "s/<script src=\"measure.js\"><\/script>/<script src=\"measure-$rev.js\"><\/script>/" "$um/page.html" > "$um/page-$rev.html"
    "$H/scripts/compat/timeout" 90 "$chrome" --headless=new --disable-gpu --no-sandbox --allow-file-access-from-files --window-size=1440,900 --virtual-time-budget=4000 --dump-dom "file://$um/page-$rev.html" 2>/dev/null > "$T/um/dom.$rev"
    python3 "$um/sum.py" "$T/um/dom.$rev" 1440 > "$T/um/sum.$rev" 2>&1; nr=$?
    got="$(cat "$T/um/sum.$rev")"
    [ $nr = 1 ] && ! cmp -s "$um/measure.js" "$um/measure-$rev.js"; r=$?   # 撤过的脚本必须跟原脚本不一样
    if [ "$rev" = behind ]; then has "$got" '不该报 d36（' && has "$got" 'div.foot:nth-of-type(2)：被 ' && ! has "$got" '；误报 '; r=$((r | $?))   # 汇总行里本来就有“误报 0”，要认的是“；误报 n…”那种真误报
    else has "$got" '误报 n46（overlap' && has "$got" ' n47（overlap' && ! has "$got" '没抓到'; r=$((r | $?)); fi
    ok "$label $(head -c 500 "$T/um/sum.$rev")" $r
  done
fi
# 文档口径：旧冲突词清零（DU2、严禁硬切、孤岛卡片、禁静态分割线）
oldhit="$(grep -nE 'DU2|严禁硬切|孤岛卡片|禁止每屏各自为政|仅用静态横线或分割线硬切' "$H/assets/ui/direction.md" "$H/assets/ui/polish.md" "$H/assets/ui/brief-ui.md" "$H/assets/design-team/ia-interaction.md" "$H/assets/design-team/dual-track.md" "$H/assets/design-team/visual-system.md" "$H/assets/design-team/ui-critic.md" || true)"
[ -z "$oldhit" ]; ok "文档口径对齐：七份 UI 文档无旧冲突词残留 $oldhit" $?
echo "== 界面硬闸"
# 界面硬闸（scripts/ui/gate.py，走 fac ui gate）：设计冻结核验 freeze、令牌野值静态扫描 tokens、视觉证据核验 verify 的正反用例，以及两个放行开关与 --json。
ug="$T/uigate"; mkdir -p "$ug"
uig() { bash "$F" ui gate "$@"; }
ul="$(bash "$F" ui 2>&1)"; ulrc=$?
printf '%s\n' "$ul" | grep -q '^gate'
ugr=$?
[ "$ugr" = 0 ] && ! has "$ul" 'Traceback' && ! has "$ul" 'gate_lib'
ugr=$?
ok "界面硬闸·fac ui 自动发现 gate 子命令且不把 gate_lib 内部模块列成子命令" $ugr
gh="$(bash "$F" ui gate --help 2>&1)"; gh_rc=$?
[ "$gh_rc" = 0 ] && has "$gh" 'freeze' && has "$gh" 'tokens' && has "$gh" 'verify' && ! has "$gh" 'Traceback'
ugr=$?
ok "界面硬闸·fac ui gate --help 退出 0 且无 Traceback" $ugr
bn="$(bash "$F" ui gate bogus 2>&1)"; bn_rc=$?
[ "$bn_rc" = 2 ] && ! has "$bn" 'Traceback'
ugr=$?
ok "界面硬闸·非法子命令退出 2" $ugr

fz="$ug/fz"; fmod="$fz/.factory/design/home"; mkdir -p "$fmod" "$fz/.factory"
cat > "$fmod/goal-trace.json" <<'EOF'
{
  "v": 1,
  "module": "home",
  "source": "map.md",
  "goals": [
    {
      "id": "G1",
      "system": "s",
      "role": "r",
      "action": "a",
      "handoff": "h",
      "in_scope": true,
      "entry_pages": ["index"],
      "feature_maps": ["main"]
    }
  ],
  "glossary": {}
}
EOF
cat > "$fmod/states.md" <<'EOF'
正常
空态
加载
出错
超长或大数据
移动或窄屏
EOF
printf '<!doctype html><title>ref</title>\n' > "$fmod/reference.html"
printf '2026-12-18 10:00\t home \t 定稿 \t abc1234\n' > "$fz/.factory/ui.tsv"
fo="$(uig freeze home --root "$fz" 2>&1)"; frc=$?
[ "$frc" = 2 ] && has "$fo" '缺 tokens' && has "$fo" 'tokens.json'
ugr=$?
ok "界面硬闸·freeze 缺 tokens 退出 2 并指明缺项" $ugr
printf '{"ink":"#111"}\n' > "$fmod/tokens.json"
dg="$(python3 "$H/scripts/ui/ux.py" digest "$fmod" --json | python3 -c "import sys,json;print(json.load(sys.stdin)['digest'])")"
cat > "$fmod/ux-review.json" <<EOF
{
  "v": 1,
  "stage": "design",
  "dimensions": {
    "D1_goal": {"max": 18, "score": 18, "evidence": "goal"},
    "D2_flow": {"max": 16, "score": 16, "evidence": "flow"},
    "D3_copy": {"max": 16, "score": 16, "evidence": "copy"},
    "D4_ux": {"max": 15, "score": 15, "evidence": "ux"},
    "D5_visual": {"max": 15, "score": 15, "evidence": "visual"},
    "D6_reality": {"max": 20, "score": 20, "evidence": "reality"}
  },
  "vetos": [],
  "veto_triggered": false,
  "findings": [],
  "goals_checked": ["G1"],
  "goals_missing": [],
  "questions_answered": {"Q1":"a","Q2":"a","Q3":"a","Q4":"a","Q5":"a","Q6":"a","Q7":"a","Q8":"a","Q9":"a","Q10":"a"},
  "target_digest": "$dg"
}
EOF
fo="$(uig freeze home --root "$fz" 2>&1)"; frc=$?
[ "$frc" = 0 ] && has "$fo" '通过'
ugr=$?
ok "界面硬闸·freeze 补齐 tokens 后通过退 0" $ugr
rm -f "$fmod/states.md"
fo="$(uig freeze home --root "$fz" 2>&1)"; frc=$?
[ "$frc" = 2 ] && has "$fo" 'states.md'
ugr=$?
ok "界面硬闸·freeze 缺 states.md 退出 2 并指明缺项" $ugr
cat > "$fmod/states.md" <<'EOF'
正常
空态
加载
出错
EOF
fo="$(uig freeze home --root "$fz" 2>&1)"; frc=$?
[ "$frc" = 2 ] && has "$fo" 'states.md 少状态' && has "$fo" '移动或窄屏'
ugr=$?
ok "界面硬闸·freeze states.md 少状态关键字退出 2 并指明缺哪几态" $ugr
cat > "$fmod/states.md" <<'EOF'
正常
空态
加载
出错
超长或大数据
移动或窄屏
EOF
rm -f "$fmod/reference.html"
fo="$(uig freeze home --root "$fz" 2>&1)"; frc=$?
[ "$frc" = 2 ] && has "$fo" '参考样板'
ugr=$?
ok "界面硬闸·freeze 缺参考样板退出 2 并指明缺项" $ugr
printf '<!doctype html><title>ref</title>\n' > "$fmod/reference.html"
rm -f "$fz/.factory/ui.tsv"
fo="$(uig freeze home --root "$fz" 2>&1)"; frc=$?
[ "$frc" = 2 ] && has "$fo" 'ui.tsv' && has "$fo" '定稿'
ugr=$?
ok "界面硬闸·freeze 缺 .factory/ui.tsv 文件退出 2 并指明缺定稿记录" $ugr
printf '2026-12-18 10:00\t home \t 草稿 \t abc1234\n' > "$fz/.factory/ui.tsv"
fo="$(uig freeze home --root "$fz" 2>&1)"; frc=$?
[ "$frc" = 2 ] && has "$fo" 'ui.tsv' && has "$fo" '定稿'
ugr=$?
ok "界面硬闸·freeze .factory/ui.tsv 没有该页定稿记录退出 2 并指明缺项" $ugr
printf '2026-12-18 10:00\t home \t 定稿 \t abc1234\n' > "$fz/.factory/ui.tsv"
fo="$(uig freeze "$fz" 2>&1)"; frc=$?
[ "$frc" = 0 ] && has "$fo" '通过'
ugr=$?
ok "界面硬闸·freeze 传工作树自动核查全部模块全齐后通过退 0" $ugr
for stage in 未定稿 待定稿 非定稿; do
  printf '2026-12-18 10:00\t home \t %s \t abc1234\n' "$stage" > "$fz/.factory/ui.tsv"
  fo="$(uig freeze home --root "$fz" 2>&1)"; frc=$?
  [ "$frc" = 2 ] && has "$fo" 'ui.tsv' && has "$fo" '定稿'
  ok "界面硬闸·freeze ui.tsv 阶段写 $stage 拒绝退 2（不按子串放行）" $?
done
printf '2026-12-18 10:00\t home \t 定稿 \t abc1234\n' > "$fz/.factory/ui.tsv"
fo="$(uig freeze home --root "$fz" 2>&1)"; frc=$?
[ "$frc" = 0 ] && has "$fo" '通过'
ugr=$?
ok "界面硬闸·freeze ui.tsv 阶段精确写 定稿 通过退 0" $ugr
# ---- UX 硬闸正反回归（goal-trace.json + ux-review.json）----
# 缺 goal-trace.json
mv "$fmod/goal-trace.json" "$ug/goal-trace.bak"
fo="$(uig freeze home --root "$fz" 2>&1)"; frc=$?
[ "$frc" = 2 ] && has "$fo" 'goal-trace.json'
ugr=$?
ok "界面硬闸·freeze 缺 goal-trace.json 退 2 并点名 goal-trace.json" $ugr
[ "$frc" = 2 ] && has "$fo" 'fac ui ux validate-trace' && ! has "$fo" 'python3 scripts/ui/ux.py'
ugr=$?
ok "界面硬闸·freeze 缺 goal-trace.json 报错指引给可直接执行的 fac ui ux validate-trace" $ugr
mv "$ug/goal-trace.bak" "$fmod/goal-trace.json"
# 非法 goal-trace.json
cp "$fmod/goal-trace.json" "$ug/gt.valid"
printf '{bad json' > "$fmod/goal-trace.json"
fo="$(uig freeze home --root "$fz" 2>&1)"; frc=$?
[ "$frc" = 2 ] && has "$fo" 'goal-trace'
ugr=$?
ok "界面硬闸·freeze 非法 goal-trace.json 退 2" $ugr
cp "$ug/gt.valid" "$fmod/goal-trace.json"
# 缺 ux-review.json
mv "$fmod/ux-review.json" "$ug/uxr.bak"
fo="$(uig freeze home --root "$fz" 2>&1)"; frc=$?
[ "$frc" = 2 ] && has "$fo" 'ux-review.json'
ugr=$?
ok "界面硬闸·freeze 缺 ux-review.json 退 2 并点名 ux-review.json" $ugr
[ "$frc" = 2 ] && has "$fo" 'fac ui ux check' && ! has "$fo" 'python3 scripts/ui/ux.py'
ugr=$?
ok "界面硬闸·freeze 缺 ux-review.json 报错指引给可直接执行的 fac ui ux check" $ugr
mv "$ug/uxr.bak" "$fmod/ux-review.json"
# 总分 84
python3 - "$fmod/ux-review.json" <<'PY'
import json,sys
p=sys.argv[1]; d=json.load(open(p))
d['dimensions']['D1_goal']['score']=18
d['dimensions']['D2_flow']['score']=14
d['dimensions']['D3_copy']['score']=13
d['dimensions']['D4_ux']['score']=12
d['dimensions']['D5_visual']['score']=12
d['dimensions']['D6_reality']['score']=15
json.dump(d,open(p,'w'))
PY
fo="$(uig freeze home --root "$fz" 2>&1)"; frc=$?
[ "$frc" = 2 ] && has "$fo" 'ux-review'
ugr=$?
ok "界面硬闸·freeze ux-review 总分 84 退 2" $ugr
python3 - "$fmod/ux-review.json" <<'PY'
import json,sys
p=sys.argv[1]; d=json.load(open(p))
d['dimensions']['D1_goal']['score']=18
d['dimensions']['D2_flow']['score']=16
d['dimensions']['D3_copy']['score']=16
d['dimensions']['D4_ux']['score']=15
d['dimensions']['D5_visual']['score']=15
d['dimensions']['D6_reality']['score']=20
json.dump(d,open(p,'w'))
PY
# 单维低于 75%
python3 - "$fmod/ux-review.json" <<'PY'
import json,sys
p=sys.argv[1]; d=json.load(open(p)); d['dimensions']['D1_goal']['score']=13; json.dump(d,open(p,'w'))
PY
fo="$(uig freeze home --root "$fz" 2>&1)"; frc=$?
[ "$frc" = 2 ] && has "$fo" 'ux-review'
ugr=$?
ok "界面硬闸·freeze 单维低于 75% 退 2" $ugr
python3 - "$fmod/ux-review.json" <<'PY'
import json,sys
p=sys.argv[1]; d=json.load(open(p)); d['dimensions']['D1_goal']['score']=18; json.dump(d,open(p,'w'))
PY
# veto V3
python3 - "$fmod/ux-review.json" <<'PY'
import json,sys
p=sys.argv[1]; d=json.load(open(p)); d['vetos']=['V3']; json.dump(d,open(p,'w'))
PY
fo="$(uig freeze home --root "$fz" 2>&1)"; frc=$?
[ "$frc" = 2 ] && has "$fo" 'ux-review'
ugr=$?
ok "界面硬闸·freeze 命中 veto 退 2" $ugr
python3 - "$fmod/ux-review.json" <<'PY'
import json,sys
p=sys.argv[1]; d=json.load(open(p)); d['vetos']=[]; json.dump(d,open(p,'w'))
PY
# [中] finding
python3 - "$fmod/ux-review.json" <<'PY'
import json,sys
p=sys.argv[1]; d=json.load(open(p)); d['findings']=[{"severity":"中","title":"x"}]; json.dump(d,open(p,'w'))
PY
fo="$(uig freeze home --root "$fz" 2>&1)"; frc=$?
[ "$frc" = 2 ] && has "$fo" 'ux-review'
ugr=$?
ok "界面硬闸·freeze 含 [中] finding 退 2" $ugr
python3 - "$fmod/ux-review.json" <<'PY'
import json,sys
p=sys.argv[1]; d=json.load(open(p)); d['findings']=[]; json.dump(d,open(p,'w'))
PY
# stale digest：篡改 states.md
cp "$fmod/states.md" "$ug/states.bak"
printf '正常\n空态\n加载\n出错\n超长或大数据\n移动或窄屏\nextra\n' > "$fmod/states.md"
fo="$(uig freeze home --root "$fz" 2>&1)"; frc=$?
[ "$frc" = 2 ] && has "$fo" 'STALE_DIGEST'
ugr=$?
ok "界面硬闸·freeze 篡改 states.md 导致 STALE_DIGEST 退 2" $ugr
cp "$ug/states.bak" "$fmod/states.md"
# 恢复合法 ux-review（新鲜 digest）
dg="$(python3 "$H/scripts/ui/ux.py" digest "$fmod" --json | python3 -c "import sys,json;print(json.load(sys.stdin)['digest'])")"
python3 - "$fmod/ux-review.json" "$dg" <<'PY'
import json,sys
p=sys.argv[1]; dg=sys.argv[2]; d=json.load(open(p)); d['target_digest']=dg; json.dump(d,open(p,'w'))
PY
# 合法后退 0 且 --json ux.total_score >=85
fo="$(bash "$F" ui gate freeze home --root "$fz" --json 2>&1)"; frc=$?
[ "$frc" = 0 ]
ugr=$?
python3 - "$fo" <<'PY'
import json,sys
d=json.loads(sys.argv[1]); assert d.get('ok') is True; assert d.get('modules', [{}])[0].get('ux',{}).get('total_score',0) >= 85
PY
ugr=$?
ok "界面硬闸·freeze 补齐合法 goal-trace + 新鲜 ux-review 后退 0 且 --json ux.total_score>=85" $ugr
fo="$(uig freeze home --root "$fz" 2>&1)"; frc=$?
[ "$frc" = 0 ] && has "$fo" 'goal-trace.json' && has "$fo" 'ux-review.json'
ugr=$?
ok "界面硬闸·freeze 通过文案点名 goal-trace.json 与设计期 ux-review.json 已核验" $ugr
# T05：freeze 拒未编辑占位模板、0 字节 tokens.json/tokens.css/样板文件
cp "$fmod/goal-trace.json" "$ug/gt.saved"
cat > "$fmod/goal-trace.json" <<'EOF'
{"v":1,"module":"home","source":"map.md","goals":[{"id":"G1","system":"系统","role":"用户","action":"完成核心任务","handoff":"下一步","in_scope":true,"entry_pages":["index"],"feature_maps":["main"]}],"glossary":{}}
EOF
fo="$(uig freeze home --root "$fz" 2>&1)"; frc=$?
[ "$frc" = 2 ] && has "$fo" 'goal-trace.json 仍是 init-trace 默认占位模板，请改写成真实泳道目标后再冻结'
ugr=$?
ok "界面硬闸·freeze 拒未编辑的 init-trace 默认中文占位 goal-trace.json" $ugr
cp "$ug/gt.saved" "$fmod/goal-trace.json"
cp "$fmod/tokens.json" "$ug/tok.saved"
: > "$fmod/tokens.json"
fo="$(uig freeze home --root "$fz" 2>&1)"; frc=$?
[ "$frc" = 2 ] && has "$fo" 'tokens.json' && has "$fo" '非空'
ugr=$?
ok "界面硬闸·freeze 拒 0 字节 tokens.json" $ugr
rm -f "$fmod/tokens.json"
printf '   \n' > "$fmod/tokens.css"
fo="$(uig freeze home --root "$fz" 2>&1)"; frc=$?
[ "$frc" = 2 ] && has "$fo" 'tokens.css' && has "$fo" '为空'
ugr=$?
ok "界面硬闸·freeze 拒仅空白 tokens.css" $ugr
rm -f "$fmod/tokens.css"
cp "$ug/tok.saved" "$fmod/tokens.json"
cp "$fmod/reference.html" "$ug/ref.saved"
: > "$fmod/reference.html"
fo="$(uig freeze home --root "$fz" 2>&1)"; frc=$?
[ "$frc" = 2 ] && has "$fo" '参考样板'
ugr=$?
ok "界面硬闸·freeze 拒 0 字节样板文件" $ugr
cp "$ug/ref.saved" "$fmod/reference.html"
# T02：模块目录本身（或 .factory/design）为软链接 fail-closed 拒绝
srm="$ug/symlink-mod"; srp="$ug/symlink-pkg"; mkdir -p "$srm/.factory/design" "$srp"
ln -s "$srp" "$srm/.factory/design/home"
fo="$(uig freeze home --root "$srm" 2>&1)"; frc=$?
[ "$frc" = 2 ] && has "$fo" '软链接' && has "$fo" 'fail-closed'
ugr=$?
ok "界面硬闸·freeze 模块目录本身是软链接按 fail-closed 拒绝退 2" $ugr
sdr="$ug/symlink-design"; sdt="$ug/symlink-design-target"; mkdir -p "$sdr/.factory" "$sdt/home"
printf '{"ink":"#111"}\n' > "$sdt/home/tokens.json"
ln -s "$sdt" "$sdr/.factory/design"
fo="$(uig freeze home --root "$sdr" 2>&1)"; frc=$?
[ "$frc" = 2 ] && has "$fo" '软链接' && has "$fo" 'fail-closed'
ugr=$?
ok "界面硬闸·freeze .factory/design 本身是软链接按 fail-closed 拒绝退 2" $ugr
# bypass
bp="$ug/bp"; mkdir -p "$bp/.factory/design/home" "$bp/.factory"
printf 'FAC_UI=no\n' > "$bp/.factory/config"
fo="$(bash "$F" ui gate freeze home --root "$bp" 2>&1)"; frc=$?
[ "$frc" = 0 ]
ugr=$?
ok "界面硬闸·FAC_UI=no 缺 goal-trace/ux-review 仍自动放行退 0" $ugr
bp2="$ug/bp2"; mkdir -p "$bp2/.factory/design/home" "$bp2/.factory"
printf 'FAC_UI_DESIGN=off\n' > "$bp2/.factory/config"
fo="$(env FAC_UI_DESIGN=off bash "$F" ui gate freeze home --root "$bp2" 2>&1)"; frc=$?
[ "$frc" = 0 ]
ugr=$?
ok "界面硬闸·FAC_UI_DESIGN=off 缺 goal-trace/ux-review 仍自动放行退 0" $ugr

mkdir -p "$fz/admin"
fo="$(cd "$fz" && bash "$F" ui gate freeze admin 2>&1)"; frc=$?


[ "$frc" = 2 ] && has "$fo" 'admin' && has "$fo" '.factory/design/admin'
ugr=$?
ok "界面硬闸·freeze 裸模块名遇到 cwd 同名目录 admin/ 仍按模块查、缺设计包退 2" $ugr

tok="$ug/tok"; mkdir -p "$tok/.factory" "$tok/src"; git init -q "$tok"
printf 'base\n' > "$tok/README.md"
git -C "$tok" add -A; git -C "$tok" commit -qm init
printf '.wild { color: #ff00aa; }\n' > "$tok/src/wild.css"
to="$(uig tokens "$tok" --mode strict --root "$tok" 2>&1)"; trc=$?
[ "$trc" = 2 ] && has "$to" 'src/wild.css' && has "$to" '#ff00aa' && has "$to" ':1 '
ugr=$?
ok "界面硬闸·tokens strict 检出新增 .css 硬编码 #ff00aa 退 2，列出文件/行号/命中片段" $ugr
to="$(uig tokens "$tok" --mode warn --root "$tok" 2>&1)"; trc=$?
[ "$trc" = 0 ] && has "$to" '#ff00aa' && has "$to" 'warn'
ugr=$?
ok "界面硬闸·tokens warn 模式只警告退 0" $ugr
printf 'FAC_UI_TOKEN_GATE=warn\n' > "$tok/.factory/config"
to="$(uig tokens "$tok" --root "$tok" 2>&1)"; trc=$?
[ "$trc" = 0 ] && has "$to" 'warn' && has "$to" '#ff00aa'
ugr=$?
ok "界面硬闸·tokens 默认模式读 .factory/config 的 FAC_UI_TOKEN_GATE=warn" $ugr
printf 'FAC_UI_TOKEN_GATE=strict\n' > "$tok/.factory/config"
printf '.w { width: 1600px; }\n' > "$tok/src/wide.css"
to="$(uig tokens "$tok" --root "$tok" --mode strict 2>&1)"; trc=$?
[ "$trc" = 2 ] && has "$to" 'width' && has "$to" '1600px' && has "$to" 'wide.css'
ugr=$?
ok "界面硬闸·tokens 检出写死超宽像素 width:1600px 退 2" $ugr
rm -f "$tok/src/wild.css" "$tok/src/wide.css"
printf ':root { --ink: #ff00aa; }\n' > "$tok/src/tokens.css"
printf '.a { --local: #ff00aa; color: var(--ink, #ff00aa); /* #ff00aa */ }\n' > "$tok/src/app.css"
to="$(uig tokens "$tok" --root "$tok" --mode strict 2>&1)"; trc=$?
[ "$trc" = 0 ] && has "$to" '通过'
ugr=$?
ok "界面硬闸·tokens 放行 tokens.css、CSS 变量定义/引用 var(--...) 与注释退 0" $ugr
printf '.x { color: #ff00aa; }\n' > "$tok/src/legacy.css"
printf 'src/legacy.css:hex\n' > "$tok/.factory/ui-tokens-ok"
to="$(uig tokens "$tok" --root "$tok" --mode strict 2>&1)"; trc=$?
[ "$trc" = 0 ] && has "$to" '通过'
ugr=$?
ok "界面硬闸·tokens 按 路径:规则 白名单放行退 0" $ugr
printf 'src/legacy.css\n' > "$tok/.factory/ui-tokens-ok"
to="$(uig tokens "$tok" --root "$tok" --mode strict 2>&1)"; trc=$?
[ "$trc" = 0 ] && has "$to" '通过'
ugr=$?
ok "界面硬闸·tokens 按文件前缀白名单放行退 0" $ugr
printf '.t { color: var(--ink); }\n' > "$tok/src/tracked.css"
git -C "$tok" add -A; git -C "$tok" commit -qm tracked
printf '.t { color: var(--ink); }\n.t2 { color: #ff00aa; }\n' > "$tok/src/tracked.css"
to="$(uig tokens "$tok" --root "$tok" --mode strict --base HEAD 2>&1)"; trc=$?
[ "$trc" = 2 ] && has "$to" 'tracked.css' && has "$to" '2 [hex] #ff00aa'
ugr=$?
ok "界面硬闸·tokens 按 --base HEAD 扫已跟踪文件新增行退 2" $ugr
printf '.t { color: var(--ink); }\n' > "$tok/src/tracked.css"

tsel="$ug/tok_sel"; mkdir -p "$tsel/.factory" "$tsel/src"
cat > "$tsel/src/safe.css" <<'EOF'
#bad { color: var(--ink); }
#fade.active { background: url(#fade); }
.icon { fill: url(#fade); }
EOF
to="$(uig tokens "$tsel" --root "$tsel" --mode strict 2>&1)"; trc=$?
[ "$trc" = 0 ] && has "$to" '通过'
ugr=$?
ok "界面硬闸·tokens 放行 CSS ID 选择器 #bad 与 url(#fade) 退 0" $ugr
tmin="$ug/tok_min"; mkdir -p "$tmin/.factory" "$tmin/src"
printf '.a { min-width:1600px; }\n' > "$tmin/src/min.css"
to="$(uig tokens "$tmin" --root "$tmin" --mode strict 2>&1)"; trc=$?
[ "$trc" = 2 ] && has "$to" 'min-width' && has "$to" '1600px'
ugr=$?
ok "界面硬闸·tokens strict 检出 min-width:1600px 退 2" $ugr
tinl="$ug/tok_inline"; mkdir -p "$tinl/.factory" "$tinl/src"
printf '.b { inline-size:1500px; }\n' > "$tinl/src/inline.css"
to="$(uig tokens "$tinl" --root "$tinl" --mode strict 2>&1)"; trc=$?
[ "$trc" = 2 ] && has "$to" 'inline-size' && has "$to" '1500px'
ugr=$?
ok "界面硬闸·tokens strict 检出 inline-size:1500px 退 2" $ugr
ttsx="$ug/tok_tsx"; mkdir -p "$ttsx/.factory" "$ttsx/src"
cat > "$ttsx/src/Card.tsx" <<'EOF'
export const A = () => <div style={{ width: 1600 }} />;
export const B = () => <div style={{ minWidth: 1600 }} />;
export const C = () => <div style={ { width: 1600 } } />;
EOF
to="$(uig tokens "$ttsx" --root "$ttsx" --mode strict 2>&1)"; trc=$?
[ "$trc" = 2 ] && has "$to" 'Card.tsx' && has "$to" '3 处违规'
ugr=$?
ok "界面硬闸·tokens strict 检出 TSX style 对象数值宽 width:1600、minWidth:1600 与带空白双括号写法退 2" $ugr
tmedia="$ug/tok_media"; mkdir -p "$tmedia/.factory" "$tmedia/src"
cat > "$tmedia/src/media.css" <<'EOF'
@media (min-width: 1400px) {
  .a { width: 100%; }
}
EOF
to="$(uig tokens "$tmedia" --root "$tmedia" --mode strict 2>&1)"; trc=$?
[ "$trc" = 0 ] && has "$to" '通过'
ugr=$?
ok "界面硬闸·tokens @media 媒体查询条件行 min-width:1400px 不误报退 0" $ugr
twl="$ug/tok_wl"; mkdir -p "$twl/.factory" "$twl/src"
printf 'src/legacy.css:hex\n' > "$twl/.factory/ui-tokens-ok"
printf '.x { color: #ff00aa; }\n' > "$twl/src/legacy.css"
to="$(uig tokens "$twl" --root "$twl" --mode strict 2>&1)"; trc=$?
[ "$trc" = 0 ] && has "$to" '通过'
ugr=$?
ok "界面硬闸·tokens 白名单 src/legacy.css:hex 精确放行 src/legacy.css 退 0" $ugr
printf '.y { color: #ff00aa; }\n' > "$twl/src/legacy.css.bak"
to="$(uig tokens "$twl" --root "$twl" --mode strict 2>&1)"; trc=$?
[ "$trc" = 2 ] && has "$to" 'legacy.css.bak'
ugr=$?
ok "界面硬闸·tokens 白名单按路径边界不放行 src/legacy.css.bak 退 2" $ugr
twld="$ug/tok_wl_dir"; mkdir -p "$twld/.factory" "$twld/src/legacy.css.bak" "$twld/src/styles"
printf 'src/legacy.css:hex\n' > "$twld/.factory/ui-tokens-ok"
printf '.z { color: #ff00aa; }\n' > "$twld/src/legacy.css.bak/nested.css"
to="$(uig tokens "$twld" --root "$twld" --mode strict 2>&1)"; trc=$?
[ "$trc" = 2 ] && has "$to" 'legacy.css.bak/nested.css'
ugr=$?
ok "界面硬闸·tokens 白名单按目录边界不放行 src/legacy.css.bak/ 下的文件退 2" $ugr
twldir="$ug/tok_wl_dir2"; mkdir -p "$twldir/.factory" "$twldir/src/styles"
printf 'src/styles\n' > "$twldir/.factory/ui-tokens-ok"
printf '.ok { color: #ff00aa; }\n' > "$twldir/src/styles/a.css"
to="$(uig tokens "$twldir" --root "$twldir" --mode strict 2>&1)"; trc=$?
[ "$trc" = 0 ] && has "$to" '通过'
ugr=$?
ok "界面硬闸·tokens 白名单目录前缀 src/styles 放行目录内文件退 0" $ugr

vp="$ug/vp"; mkdir -p "$vp/.factory"
# #141 夹具：uipng 在 common.sh（默认 1-bit 双色非空白；white 8-bit RGB 纯白；另支持滤波/调色板/16-bit/Adam7）
cat > "$T/bin/uijpg" <<'PYJPG'
#!/usr/bin/env python3
import struct, sys
path, w, h = sys.argv[1], int(sys.argv[2]), int(sys.argv[3])
mode = sys.argv[4] if len(sys.argv) > 4 else "full"
# SOF0：精度 8、高、宽、1 个分量（长度 11）；head 模式只留 SOI+SOF0+EOI 共 17 字节
sof = b"\xff\xc0\x00\x0b\x08" + struct.pack(">HH", h, w) + b"\x01\x01\x11\x00"
if mode == "head":
    open(path, "wb").write(b"\xff\xd8" + sof + b"\xff\xd9")
else:
    # SOI + SOF0 + SOS（1 分量，长度 8）+ 含字节填充 FF00/重启标记 FFD0 的扫描载荷 + EOI
    sos = b"\xff\xda\x00\x08\x01\x01\x00\x00\x3f\x00"
    scan = b"\x12\x34\xff\x00\x56\xff\xd0\x78\x9a"
    open(path, "wb").write(b"\xff\xd8" + sof + sos + scan + b"\xff\xd9")
PYJPG
chmod +x "$T/bin/uijpg"
ui_jpg() { "$T/bin/uijpg" "$@"; }
cat > "$T/bin/uiwebp" <<'PYWEBP'
#!/usr/bin/env python3
import struct, sys
path, w, h = sys.argv[1], int(sys.argv[2]), int(sys.argv[3])
mode = sys.argv[4] if len(sys.argv) > 4 else "vp8l"
def chunk(fourcc, payload):
    out = fourcc + struct.pack("<I", len(payload)) + payload
    if len(payload) % 2:
        out += b"\x00"
    return out
def vp8l_payload(w, h):
    bits = (w - 1) | ((h - 1) << 14)
    return b"\x2f" + struct.pack("<I", bits) + b"\x00\x01"   # 5 字节头 + 非空位流载荷
def vp8_payload(w, h):
    hdr = b"\x00\x00\x00\x9d\x01\x2a" + struct.pack("<HH", w, h)   # 10 字节帧头
    return hdr + b"\x10\x20"   # 非空位流载荷
def riff(body):
    return b"RIFF" + struct.pack("<I", len(body)) + body
if mode == "emptyvp8x":
    vx = b"\x00" * 4 + (w - 1).to_bytes(3, "little") + (h - 1).to_bytes(3, "little")
    open(path, "wb").write(riff(b"WEBP" + chunk(b"VP8X", vx)))
elif mode == "vp8":
    open(path, "wb").write(riff(b"WEBP" + chunk(b"VP8 ", vp8_payload(w, h))))
elif mode == "vp8x":
    vx = b"\x00" * 4 + (w - 1).to_bytes(3, "little") + (h - 1).to_bytes(3, "little")
    open(path, "wb").write(riff(b"WEBP" + chunk(b"VP8X", vx) + chunk(b"VP8L", vp8l_payload(w, h))))
else:
    open(path, "wb").write(riff(b"WEBP" + chunk(b"VP8L", vp8l_payload(w, h))))
PYWEBP
chmod +x "$T/bin/uiwebp"
ui_webp() { "$T/bin/uiwebp" "$@"; }
ev1="$ug/ev1"; mkdir -p "$ev1/shots"
uipng "$ev1/shots/home__normal__1440.png" 1440 900
uipng "$ev1/shots/home__normal__390.png" 390 844
cat > "$ev1/manifest.json" <<'EOF'
[{"file":"shots/home__normal__1440.png","page":"home","state":"normal","width":1440},
 {"file":"shots/home__normal__390.png","page":"home","state":"normal"}]
EOF
cat > "$ev1/measure.json" <<'EOF'
[{"kind":"misaligned","level":"改善","detail":"轻微"}]
EOF
vo="$(uig verify "$ev1" --root "$vp" 2>&1)"; vrc=$?
[ "$vrc" = 0 ] && has "$vo" '通过' && has "$vo" '1440' && has "$vo" '390'
ugr=$?
ok "界面硬闸·verify 双宽齐且 0 卡点（manifest 宽字段与文件名都认）退 0" $ugr
ui_scene() {   # 造一个双宽齐、0 卡点的场景包目录
  mkdir -p "$1/shots"
  uipng "$1/shots/home__normal__1440.png" 1440 900
  uipng "$1/shots/home__normal__390.png" 390 844
  cat > "$1/manifest.json" <<'EOF'
[{"file":"shots/home__normal__1440.png","page":"home","state":"normal","width":1440},
 {"file":"shots/home__normal__390.png","page":"home","state":"normal","width":390}]
EOF
  printf '[]\n' > "$1/measure.json"
}
evm="$ug/ev_multi"; rm -rf "$evm"; mkdir -p "$evm/.hidden/shots" "$evm/shots"
ui_scene "$evm/ui-fresh"; ui_scene "$evm/ui-gate"; ui_scene "$evm/nested/extra"
printf 'not json\n' > "$evm/.hidden/manifest.json"; printf '[]\n' > "$evm/.hidden/measure.json"   # 隐藏目录不扫
printf 'PNG-HIDDEN' > "$evm/.hidden/shots/home__normal__1440.png"
printf '[]\n' > "$evm/shots/measure.json"; printf 'PNG-TOP' > "$evm/shots/home__normal__1440.png"   # shots 目录本身不扫
vo="$(uig verify "$evm" --root "$vp" 2>&1)"; vrc=$?
[ "$vrc" = 0 ] && has "$vo" '通过' && has "$vo" '3 个场景' && has "$vo" 'ui-fresh' && has "$vo" 'ui-gate' && has "$vo" 'nested/extra'
ugr=$?
ok "界面硬闸·verify 顶层无 manifest 时扫描子目录：ui-fresh/ui-gate/嵌套子场景双宽齐且 0 卡点全过退 0，跳过隐藏目录与 shots" $ugr
evm_bad="$ug/ev_multi_bad"; rm -rf "$evm_bad"; mkdir -p "$evm_bad"
ui_scene "$evm_bad/ui-fresh"; ui_scene "$evm_bad/ui-gate"
rm -f "$evm_bad/ui-gate/shots/home__normal__390.png"
cat > "$evm_bad/ui-gate/manifest.json" <<'EOF'
[{"file":"shots/home__normal__1440.png","page":"home","state":"normal","width":1440}]
EOF
vo="$(uig verify "$evm_bad" --root "$vp" 2>&1)"; vrc=$?
[ "$vrc" = 2 ] && has "$vo" 'ui-gate' && has "$vo" '缺移动宽截图'
ugr=$?
ok "界面硬闸·verify 多场景中 ui-gate 缺 390px 移动宽截图退 2 并点名 ui-gate" $ugr
evm_blk="$ug/ev_multi_blk"; rm -rf "$evm_blk"; mkdir -p "$evm_blk"
ui_scene "$evm_blk/ui-fresh"; ui_scene "$evm_blk/ui-gate"
cat > "$evm_blk/ui-gate/measure.json" <<'EOF'
[{"page":"home","state":"normal","width":390,"kind":"overlap","selector":".card","detail":"卡片重叠 40%","level":"卡点"}]
EOF
vo="$(uig verify "$evm_blk" --root "$vp" 2>&1)"; vrc=$?
[ "$vrc" = 2 ] && has "$vo" 'ui-gate' && has "$vo" 'overlap' && has "$vo" '卡点'
ugr=$?
ok "界面硬闸·verify 多场景中 ui-gate 含 overlap 卡点退 2 并点名 ui-gate" $ugr
evm_part="$ug/ev_multi_partial"; rm -rf "$evm_part"; mkdir -p "$evm_part/ui-partial/shots"
ui_scene "$evm_part/ui-fresh"
uipng "$evm_part/ui-partial/shots/home__normal__1440.png" 1440 900
uipng "$evm_part/ui-partial/shots/home__normal__390.png" 390 844
vo="$(uig verify "$evm_part" --root "$vp" 2>&1)"; vrc=$?
[ "$vrc" = 2 ] && has "$vo" 'ui-partial' && has "$vo" '缺 manifest.json' && has "$vo" '缺 measure.json'
ugr=$?
ok "界面硬闸·verify 完整场景 + 仅含 shots 双宽截图却缺 manifest/measure 的残缺场景退 2 并点名残缺子场景" $ugr
evm_img="$ug/ev_multi_img"; rm -rf "$evm_img"; mkdir -p "$evm_img/ui-imgonly"
ui_scene "$evm_img/ui-fresh"
uipng "$evm_img/ui-imgonly/home__normal__1440.png" 1440 900
uipng "$evm_img/ui-imgonly/home__normal__390.png" 390 844
vo="$(uig verify "$evm_img" --root "$vp" 2>&1)"; vrc=$?
[ "$vrc" = 2 ] && has "$vo" 'ui-imgonly' && has "$vo" '缺 manifest.json' && has "$vo" '缺 measure.json'
ugr=$?
ok "界面硬闸·verify 子场景目录直接放截图文件但缺 manifest/measure 也退 2 并点名" $ugr
evm_pair="$ug/ev_multi_pair"; rm -rf "$evm_pair"; mkdir -p "$evm_pair/ui-paironly"
ui_scene "$evm_pair/ui-fresh"
printf '{"conclusion":"赢"}\n' > "$evm_pair/ui-paironly/pair.json"
vo="$(uig verify "$evm_pair" --root "$vp" 2>&1)"; vrc=$?
[ "$vrc" = 2 ] && has "$vo" 'ui-paironly' && has "$vo" '缺 manifest.json' && has "$vo" '缺 measure.json'
ugr=$?
ok "界面硬闸·verify 子场景目录只有 pair.json 也按残缺场景退 2 并点名" $ugr
evm_none="$ug/ev_multi_none"; rm -rf "$evm_none"; mkdir -p "$evm_none/shots" "$evm_none/.hidden"
vo="$(uig verify "$evm_none" --root "$vp" 2>&1)"; vrc=$?
[ "$vrc" = 2 ] && has "$vo" 'manifest.json'
ugr=$?
ok "界面硬闸·verify 顶层与子目录都没有场景包照旧退 2" $ugr
evmiss="$ug/ev_miss"; mkdir -p "$evmiss"
printf '[]\n' > "$evmiss/measure.json"
cat > "$evmiss/manifest.json" <<'EOF'
[{"file":"shots/home__normal__1440.png","page":"home","state":"normal","width":1440},
 {"file":"shots/home__normal__390.png","page":"home","state":"normal"}]
EOF
vo="$(uig verify "$evmiss" --root "$vp" 2>&1)"; vrc=$?
[ "$vrc" = 2 ] && has "$vo" '截图文件不存在' && has "$vo" '1440.png' && has "$vo" '390.png'
ugr=$?
ok "界面硬闸·verify 截图 PNG 不存在退 2 并列出具体条目与原因" $ugr
evzero="$ug/ev_zero"; mkdir -p "$evzero/shots"
uipng "$evzero/shots/home__normal__1440.png" 1440 900
: > "$evzero/shots/home__normal__390.png"
cp "$ev1/manifest.json" "$evzero/manifest.json"
printf '[]\n' > "$evzero/measure.json"
vo="$(uig verify "$evzero" --root "$vp" 2>&1)"; vrc=$?
[ "$vrc" = 2 ] && has "$vo" '0 字节' && has "$vo" '390.png'
ugr=$?
ok "界面硬闸·verify 截图文件 0 字节退 2 并指明空文件" $ugr
evnull="$ug/ev_null"; mkdir -p "$evnull"
printf 'null\n' > "$evnull/manifest.json"
printf '[]\n' > "$evnull/measure.json"
vo="$(uig verify "$evnull" --root "$vp" 2>&1)"; vrc=$?
[ "$vrc" = 2 ] && has "$vo" 'null' && has "$vo" 'manifest.json'
ugr=$?
ok "界面硬闸·verify manifest.json 为 null 退 2" $ugr
evbadman="$ug/ev_badman"; mkdir -p "$evbadman"
printf '{not json\n' > "$evbadman/manifest.json"
printf '[]\n' > "$evbadman/measure.json"
vo="$(uig verify "$evbadman" --root "$vp" 2>&1)"; vrc=$?
[ "$vrc" = 2 ] && has "$vo" 'manifest.json' && has "$vo" 'JSON'
ugr=$?
ok "界面硬闸·verify manifest.json 坏格式退 2" $ugr
evman="$ug/ev_manerr"; mkdir -p "$evman/shots"
uipng "$evman/shots/home__normal__1440.png" 1440 900
uipng "$evman/shots/home__normal__390.png" 390 844
printf '[]\n' > "$evman/measure.json"
cat > "$evman/manifest.json" <<'EOF'
[{"file":"shots/home__normal__1440.png","page":"home","state":"normal","width":1440,"error":"页面崩了"},
 {"file":"shots/home__normal__390.png","page":"home","state":"normal"}]
EOF
vo="$(uig verify "$evman" --root "$vp" 2>&1)"; vrc=$?
[ "$vrc" = 2 ] && has "$vo" 'error' && has "$vo" '页面崩了' && has "$vo" '第 1 条'
ugr=$?
ok "界面硬闸·verify manifest 条目有 error 退 2 并指明条目" $ugr
cat > "$evman/manifest.json" <<'EOF'
[{"file":"shots/home__normal__1440.png","page":"home","state":"normal","width":1440,"measureError":"量数挂了"},
 {"file":"shots/home__normal__390.png","page":"home","state":"normal"}]
EOF
vo="$(uig verify "$evman" --root "$vp" 2>&1)"; vrc=$?
[ "$vrc" = 2 ] && has "$vo" 'measureError' && has "$vo" '第 1 条'
ugr=$?
ok "界面硬闸·verify manifest 条目有 measureError 退 2 并指明条目" $ugr
cat > "$evman/manifest.json" <<'EOF'
[{"file":"shots/home__normal__1440.png","page":"home","state":"normal","width":1440},
 {"file":"shots/home__normal__390.png","page":"home","state":"normal","consoleErrors":[{"text":"boom"}]}]
EOF
vo="$(uig verify "$evman" --root "$vp" 2>&1)"; vrc=$?
[ "$vrc" = 2 ] && has "$vo" 'consoleErrors' && has "$vo" '第 2 条'
ugr=$?
ok "界面硬闸·verify manifest 条目 consoleErrors 非空退 2 并指明条目" $ugr
cat > "$evman/manifest.json" <<'EOF'
[{"file":"shots/home__normal__1440.png","page":"home","state":"normal","width":1440},
 {"file":"shots/home__normal__390.png","page":"home","state":"normal","failedRequests":[{"url":"/api/x","status":500}]}]
EOF
vo="$(uig verify "$evman" --root "$vp" 2>&1)"; vrc=$?
[ "$vrc" = 2 ] && has "$vo" 'failedRequests' && has "$vo" '第 2 条'
ugr=$?
ok "界面硬闸·verify manifest 条目 failedRequests 非空退 2 并指明条目" $ugr
ev2="$ug/ev2"; mkdir -p "$ev2/shots"
uipng "$ev2/shots/home__normal__1440.png" 1440 900
cat > "$ev2/manifest.json" <<'EOF'
[{"file":"shots/home__normal__1440.png","page":"home","state":"normal","width":1440}]
EOF
printf '[]\n' > "$ev2/measure.json"
vo="$(uig verify "$ev2" --root "$vp" 2>&1)"; vrc=$?
[ "$vrc" = 2 ] && has "$vo" '缺移动宽截图'
ugr=$?
ok "界面硬闸·verify 缺移动宽截图退 2 并指明缺项" $ugr
ev3="$ug/ev3"; mkdir -p "$ev3"; cp "$ev1/manifest.json" "$ev3/manifest.json"; cp -R "$ev1/shots" "$ev3/shots"
vo="$(uig verify "$ev3" --root "$vp" 2>&1)"; vrc=$?
[ "$vrc" = 2 ] && has "$vo" '缺 measure.json'
ugr=$?
ok "界面硬闸·verify 缺 measure.json 退 2 并指明缺项" $ugr
ev4="$ug/ev4"; mkdir -p "$ev4"; cp "$ev1/manifest.json" "$ev4/manifest.json"; cp -R "$ev1/shots" "$ev4/shots"
cat > "$ev4/measure.json" <<'EOF'
[{"page":"home","state":"normal","width":390,"kind":"overlap","selector":".card","detail":"卡片重叠 40%","level":"卡点"}]
EOF
vo="$(uig verify "$ev4" --root "$vp" 2>&1)"; vrc=$?
[ "$vrc" = 2 ] && has "$vo" 'overlap' && has "$vo" '卡点'
ugr=$?
ok "界面硬闸·verify measure.json 含 overlap 卡点退 2 并指明缺项" $ugr
ev5="$ug/ev5"; mkdir -p "$ev5"; cp "$ev1/manifest.json" "$ev5/manifest.json"; cp -R "$ev1/shots" "$ev5/shots"
cat > "$ev5/measure.json" <<'EOF'
[{"page":"home","state":"normal","width":1440,"kind":"overflow-x","selector":"html","detail":"整页横向多出 72px","level":"改善"}]
EOF
vo="$(uig verify "$ev5" --root "$vp" 2>&1)"; vrc=$?
[ "$vrc" = 2 ] && has "$vo" 'overflow-x' && has "$vo" '改善'
ugr=$?
ok "界面硬闸·verify 不豁免 level=改善 的 overflow-x 退 2" $ugr
cat > "$ev5/measure.json" <<'EOF'
[{"page":"home","state":"normal","width":1440,"kind":"overlap","selector":".card","detail":"重叠 15%","level":"改善"}]
EOF
vo="$(uig verify "$ev5" --root "$vp" 2>&1)"; vrc=$?
[ "$vrc" = 0 ] && has "$vo" '通过'
ugr=$?
ok "界面硬闸·verify level=改善 的 overlap 按提醒放行退 0" $ugr
cat > "$ev5/measure.json" <<'EOF'
[{"page":"home","state":"normal","width":1440,"kind":"overlap","selector":".card","detail":"重叠 40%","level":"卡点"}]
EOF
vo="$(uig verify "$ev5" --root "$vp" 2>&1)"; vrc=$?
[ "$vrc" = 2 ] && has "$vo" 'overlap' && has "$vo" '卡点'
ugr=$?
ok "界面硬闸·verify level=卡点 的 overlap 退 2" $ugr
cat > "$ev5/measure.json" <<'EOF'
[{"page":"home","state":"normal","width":1440,"kind":"overlap","selector":".card","detail":"重叠 40%"}]
EOF
vo="$(uig verify "$ev5" --root "$vp" 2>&1)"; vrc=$?
[ "$vrc" = 2 ] && has "$vo" 'overlap'
ugr=$?
ok "界面硬闸·verify 缺 level 的 overlap 按卡点退 2" $ugr
cat > "$ev5/measure.json" <<'EOF'
[{"page":"home","state":"normal","width":1440,"kind":"contrast","selector":".muted","detail":"对比度 2.6","level":"改善"}]
EOF
vo="$(uig verify "$ev5" --root "$vp" 2>&1)"; vrc=$?
[ "$vrc" = 0 ] && has "$vo" '通过'
ugr=$?
ok "界面硬闸·verify level=改善 的 contrast 按提醒放行退 0" $ugr
cat > "$ev5/measure.json" <<'EOF'
[{"page":"home","state":"normal","width":1440,"kind":"contrast","selector":".muted","detail":"对比度 1.4","level":"卡点"}]
EOF
vo="$(uig verify "$ev5" --root "$vp" 2>&1)"; vrc=$?
[ "$vrc" = 2 ] && has "$vo" 'contrast' && has "$vo" '卡点'
ugr=$?
ok "界面硬闸·verify level=卡点 的 contrast 退 2" $ugr
cat > "$ev5/measure.json" <<'EOF'
[{"page":"home","state":"normal","width":1440,"kind":"contrast","selector":".muted","detail":"对比度 1.4"}]
EOF
vo="$(uig verify "$ev5" --root "$vp" 2>&1)"; vrc=$?
[ "$vrc" = 2 ] && has "$vo" 'contrast'
ugr=$?
ok "界面硬闸·verify 缺 level 的 contrast 按卡点退 2" $ugr
cat > "$ev5/measure.json" <<'EOF'
[{"page":"home","state":"normal","width":1440,"kind":"broken-img","selector":"img#hero","detail":"图片加载失败：complete=true 但 naturalWidth=0","level":"卡点"}]
EOF
vo="$(uig verify "$ev5" --root "$vp" 2>&1)"; vrc=$?
[ "$vrc" = 2 ] && has "$vo" 'broken-img' && has "$vo" '破图'
ugr=$?
ok "界面硬闸·verify 破图 broken-img 卡点退 2" $ugr
cat > "$ev5/measure.json" <<'EOF'
[{"page":"home","state":"normal","width":1440,"kind":"placeholder","selector":"#lede","detail":"占位残渣：lorem ipsum","level":"卡点"}]
EOF
vo="$(uig verify "$ev5" --root "$vp" 2>&1)"; vrc=$?
[ "$vrc" = 2 ] && has "$vo" 'placeholder' && has "$vo" '占位残渣'
ugr=$?
ok "界面硬闸·verify 占位残渣 placeholder 卡点退 2" $ugr
cat > "$ev5/measure.json" <<'EOF'
[{"page":"home","state":"normal","width":1440,"kind":"placeholder","selector":"#lede","detail":"占位残渣：lorem ipsum"}]
EOF
vo="$(uig verify "$ev5" --root "$vp" 2>&1)"; vrc=$?
[ "$vrc" = 2 ] && has "$vo" 'placeholder'
ugr=$?
ok "界面硬闸·verify 缺 level 的 placeholder 按卡点退 2" $ugr
cat > "$ev5/measure.json" <<'EOF'
[{"page":"home","state":"normal","width":1440,"kind":"broken-img","selector":"img#hero","detail":"图片加载失败：complete=true 但 naturalWidth=0","level":"改善"}]
EOF
vo="$(uig verify "$ev5" --root "$vp" 2>&1)"; vrc=$?
[ "$vrc" = 2 ] && has "$vo" 'broken-img' && has "$vo" '破图'
ugr=$?
ok "界面硬闸·verify level=改善 的 broken-img 仍强制拦截退 2" $ugr
cat > "$ev5/measure.json" <<'EOF'
[{"page":"board","state":"normal","width":1440,"kind":"placeholder","selector":"div","detail":"占位残渣：TODO/FIXME","level":"改善"},
 {"page":"log","state":"normal","width":1440,"kind":"placeholder","selector":"div","detail":"占位残渣：TODO/FIXME","level":"改善"},
 {"page":"js-ref","state":"normal","width":1440,"kind":"placeholder","selector":"h1","detail":"占位残渣：undefined/NaN","level":"改善"},
 {"page":"js-ref","state":"normal","width":1440,"kind":"placeholder","selector":"nav a","detail":"占位残渣：undefined/NaN","level":"改善"},
 {"page":"account","state":"normal","width":1440,"kind":"placeholder","selector":"div","detail":"占位残渣：undefined/NaN","level":"改善"}]
EOF
vo="$(uig verify "$ev5" --root "$vp" 2>&1)"; vrc=$?
[ "$vrc" = 0 ] && has "$vo" '通过'
ugr=$?
ok "界面硬闸·verify 看板 TODO、日志 FIXME、JS 参考 undefined/NaN 与余额 NaN 的 placeholder 改善提醒零误杀退 0" $ugr
# v014-b5 R3：客观占位词 lorem ipsum/[object Object] 手写成 level=改善 也硬拦；上下文占位词 TODO:/FIXME:/undefined/NaN 写改善照旧放行
cat > "$ev5/measure.json" <<'EOF'
[{"page":"home","state":"normal","width":1440,"kind":"placeholder","selector":"#lede","detail":"占位残渣：lorem ipsum","level":"改善"}]
EOF
vo="$(uig verify "$ev5" --root "$vp" 2>&1)"; vrc=$?
[ "$vrc" = 2 ] && has "$vo" 'placeholder' && has "$vo" '占位残渣' && has "$vo" 'level=改善'
ugr=$?
ok "界面硬闸·verify 手写 level=改善 的 lorem ipsum placeholder 仍硬拦退 2，回执点明改善也不放行" $ugr
cat > "$ev5/measure.json" <<'EOF'
[{"page":"home","state":"normal","width":1440,"kind":"placeholder","selector":"#lede","detail":"占位残渣：[object Object]","level":"改善"},
 {"page":"acct","state":"normal","width":1440,"kind":"placeholder","selector":"#name","text":"账户 [object Object]","level":"改善"}]
EOF
vo="$(uig verify "$ev5" --root "$vp" 2>&1)"; vrc=$?
[ "$vrc" = 2 ] && has "$vo" '页 home' && has "$vo" '页 acct' && has "$vo" 'object Object'
ugr=$?
ok "界面硬闸·verify 手写 level=改善 的 [object Object] placeholder 仍硬拦退 2（词只写在 text 里也拦）" $ugr
cat > "$ev5/measure.json" <<'EOF'
[{"page":"board","state":"normal","width":1440,"kind":"placeholder","selector":"div","detail":"占位残渣：TODO: 买牛奶","level":"改善"},
 {"page":"log","state":"normal","width":1440,"kind":"placeholder","selector":"div","detail":"占位残渣：FIXME: remove","level":"改善"},
 {"page":"js-ref","state":"normal","width":1440,"kind":"placeholder","selector":"h1","detail":"占位残渣：undefined","level":"改善"},
 {"page":"account","state":"normal","width":1440,"kind":"placeholder","selector":"div","detail":"占位残渣：余额 NaN","level":"改善"}]
EOF
vo="$(uig verify "$ev5" --root "$vp" 2>&1)"; vrc=$?
[ "$vrc" = 0 ] && has "$vo" '通过'
ugr=$?
ok "界面硬闸·verify detail 含 TODO:/FIXME:/undefined/NaN 且手写 level=改善 的 placeholder 仍退 0 放行" $ugr
vb2="$ug/fac-ph-hard"; rm -rf "$vb2"; mkdir -p "$vb2/scripts"
cp "$H/scripts/fac" "$vb2/scripts/fac"; cp -R "$H/scripts/ui" "$vb2/scripts/ui"
python3 - "$vb2/scripts/ui/gate_lib/verify.py" <<'PYNEG'
import sys
p = sys.argv[1]
s = open(p, encoding='utf-8').read()
a = '        forced = forced or hard_ph\n'
if s.count(a) != 1:
    raise SystemExit('占位硬拦负向替换锚点不对')
open(p, 'w', encoding='utf-8').write(s.replace(a, '', 1))
PYNEG
cat > "$ev5/measure.json" <<'EOF'
[{"page":"home","state":"normal","width":1440,"kind":"placeholder","selector":"#lede","detail":"占位残渣：lorem ipsum","level":"改善"},
 {"page":"acct","state":"normal","width":1440,"kind":"placeholder","selector":"#name","detail":"占位残渣：[object Object]","level":"改善"}]
EOF
vbo="$(bash "$vb2/scripts/fac" ui gate verify "$ev5" --root "$vp" 2>&1)"; vbrc=$?
[ "$vbrc" = 0 ] && ! cmp -s "$H/scripts/ui/gate_lib/verify.py" "$vb2/scripts/ui/gate_lib/verify.py"; r=$?
ok "界面硬闸负向核对：撤掉客观占位词硬拦，lorem ipsum 与 [object Object] 手写改善的用例红（变成退 0）" $r
vb="$ug/fac-forced"; rm -rf "$vb"; mkdir -p "$vb/scripts"
cp "$H/scripts/fac" "$vb/scripts/fac"; cp -R "$H/scripts/ui" "$vb/scripts/ui"
python3 - "$vb/scripts/ui/gate_lib/verify.py" <<'PYNEG'
import sys
p = sys.argv[1]
s = open(p, encoding='utf-8').read()
a = 'FORCED_BLOCK_GROUPS = ("overflow", "console-error", "page-error", "broken-img")'
b = 'FORCED_BLOCK_GROUPS = ("overflow", "console-error", "page-error", "broken-img", "placeholder")'
if s.count(a) != 1:
    raise SystemExit('verify 负向替换锚点不对')
open(p, 'w', encoding='utf-8').write(s.replace(a, b, 1))
PYNEG
vbo="$(bash "$vb/scripts/fac" ui gate verify "$ev5" --root "$vp" 2>&1)"; vbrc=$?
[ "$vbrc" = 2 ] && has "$vbo" 'placeholder' && has "$vbo" '占位残渣' && ! cmp -s "$H/scripts/ui/gate_lib/verify.py" "$vb/scripts/ui/gate_lib/verify.py"; r=$?
ok "界面硬闸负向核对：把 placeholder 放回强制拦截集合，改善提醒零误杀用例红" $r
cat > "$ev5/measure.json" <<'EOF'
[{"page":"home","state":"normal","width":1440,"kind":"clipped","selector":".name","detail":"横向截断 18px，没有省略号","level":"卡点"}]
EOF
vo="$(uig verify "$ev5" --root "$vp" 2>&1)"; vrc=$?
[ "$vrc" = 2 ] && has "$vo" 'clipped' && has "$vo" '卡点'
ugr=$?
ok "界面硬闸·verify level=卡点 的 clipped 退 2" $ugr
cat > "$ev5/measure.json" <<'EOF'
[{"page":"home","state":"normal","width":390,"kind":"tap-size","selector":"#close","detail":"16×16，不到 24","level":"卡点"}]
EOF
vo="$(uig verify "$ev5" --root "$vp" 2>&1)"; vrc=$?
[ "$vrc" = 2 ] && has "$vo" 'tap-size' && has "$vo" '卡点'
ugr=$?
ok "界面硬闸·verify level=卡点 的 tap-size 退 2" $ugr
cat > "$ev5/measure.json" <<'EOF'
[{"page":"home","state":"normal","width":1440,"kind":"clipped","selector":".name","detail":"有省略号","level":"改善"}]
EOF
vo="$(uig verify "$ev5" --root "$vp" 2>&1)"; vrc=$?
[ "$vrc" = 0 ] && has "$vo" '通过'
ugr=$?
ok "界面硬闸·verify level=改善 的 clipped 仍按改善放行退 0" $ugr
evf="$ug/ev_fmt"; mkdir -p "$evf"; cp "$ev1/manifest.json" "$evf/manifest.json"; cp -R "$ev1/shots" "$evf/shots"
badfmt=0
for payload in 'null' '42' '"hello"' '{}' '{"meta":"x"}'; do
  printf '%s\n' "$payload" > "$evf/measure.json"
  vo="$(uig verify "$evf" --root "$vp" 2>&1)"; vrc=$?
  { [ "$vrc" = 2 ] && has "$vo" 'measure.json' && has "$vo" '格式'; } || badfmt=1
done
ok "界面硬闸·verify measure.json 非规范结构 null/42/字符串/{}/{\"meta\":\"x\"} 报格式错误退 2" $badfmt
printf '{"counts":{"clipped":2}}\n' > "$evf/measure.json"
vo="$(uig verify "$evf" --root "$vp" 2>&1)"; vrc=$?
[ "$vrc" = 2 ] && has "$vo" 'measure.json 有 截断 卡点：违规数 2'
ugr=$?
ok "界面硬闸·verify measure.json 规范 counts 里 clipped=2 按违规退 2" $ugr
badlabel=0
for k in broken-img placeholder; do
  label=破图; [ "$k" = placeholder ] && label=占位残渣
  printf '{"counts":{"%s":2}}\n' "$k" > "$evf/measure.json"
  vo="$(uig verify "$evf" --root "$vp" 2>&1)"; vrc=$?
  { [ "$vrc" = 2 ] && has "$vo" "measure.json 有 $label 卡点：违规数 2" && ! has "$vo" "$label 卡点：$label"; } || badlabel=1
done
ok "界面硬闸·verify counts 违规输出统一中文标签且不重复前缀" $badlabel
cat > "$evf/measure.json" <<'EOF'
[{"counts":{"broken-img":2}}]
EOF
vo="$(uig verify "$evf" --root "$vp" 2>&1)"; vrc=$?
[ "$vrc" = 2 ] && has "$vo" '缺少 kind 字段' && has "$vo" 'counts' && has "$vo" '顶层对象' && ! has "$vo" 'kind=None'
ugr=$?
ok "界面硬闸·verify 列表条目缺 kind 提示 counts 应放顶层对象且不输出 kind=None" $ugr
cat > "$evf/measure.json" <<'EOF'
{"counts":{"clipped":0,"tap-size":0,"misaligned":0,"overlap":0,"overflow":0,"overflow-x":0,"contrast":0,"console-error":0,"page-error":0,"broken-img":0,"placeholder":0}}
EOF
vo="$(uig verify "$evf" --root "$vp" 2>&1)"; vrc=$?
[ "$vrc" = 0 ] && has "$vo" '通过'
ugr=$?
ok "界面硬闸·verify measure.json 规范 counts 全 0 通过退 0" $ugr
cat > "$evf/measure.json" <<'EOF'
[{"kind":"clipped"}]
EOF
vo="$(uig verify "$evf" --root "$vp" 2>&1)"; vrc=$?
[ "$vrc" = 2 ] && has "$vo" 'clipped'
ugr=$?
ok "界面硬闸·verify 无 level 的 clipped 按卡点退 2" $ugr
cat > "$evf/measure.json" <<'EOF'
[{"kind":"tap-size"}]
EOF
vo="$(uig verify "$evf" --root "$vp" 2>&1)"; vrc=$?
[ "$vrc" = 2 ] && has "$vo" 'tap-size'
ugr=$?
ok "界面硬闸·verify 无 level 的 tap-size 按卡点退 2" $ugr
cat > "$evf/measure.json" <<'EOF'
[{"kind":"misaligned","level":""}]
EOF
vo="$(uig verify "$evf" --root "$vp" 2>&1)"; vrc=$?
[ "$vrc" = 2 ] && has "$vo" 'misaligned'
ugr=$?
ok "界面硬闸·verify 空 level 的 misaligned 按卡点退 2" $ugr
cat > "$evf/measure.json" <<'EOF'
[{"kind":"misaligned","level":"轻微"}]
EOF
vo="$(uig verify "$evf" --root "$vp" 2>&1)"; vrc=$?
[ "$vrc" = 2 ] && has "$vo" 'misaligned'
ugr=$?
ok "界面硬闸·verify 未知 level 的 misaligned 按卡点退 2" $ugr
cat > "$evf/measure.json" <<'EOF'
[{"kind":"misaligned","level":"改善"}]
EOF
vo="$(uig verify "$evf" --root "$vp" 2>&1)"; vrc=$?
[ "$vrc" = 0 ] && has "$vo" '通过'
ugr=$?
ok "界面硬闸·verify 显式 level=改善 的 misaligned 放行退 0" $ugr
evsame="$ug/ev_same"; mkdir -p "$evsame/shots"
uipng "$evsame/shots/a.png" 1440 900
cat > "$evsame/manifest.json" <<'EOF'
[{"file":"shots/a.png","page":"home","state":"normal","width":1440},
 {"file":"./shots/a.png","page":"home","state":"normal","width":390}]
EOF
printf '[]\n' > "$evsame/measure.json"
vo="$(uig verify "$evsame" --root "$vp" 2>&1)"; vrc=$?
[ "$vrc" = 2 ] && has "$vo" '独立'
ugr=$?
ok "界面硬闸·verify 桌面与移动截图经 os.path.realpath 规范化后指向同一文件退 2" $ugr
vo="$(uig verify "$ev1" --root "$vp" --require-pair 2>&1)"; vrc=$?
[ "$vrc" = 2 ] && has "$vo" 'pair.json' && has "$vo" '盲比'
ugr=$?
ok "界面硬闸·verify --require-pair 缺 pair.json 退 2" $ugr
printf '{"conclusion":"输"}\n' > "$ev1/pair.json"
vo="$(uig verify "$ev1" --root "$vp" --require-pair 2>&1)"; vrc=$?
[ "$vrc" = 2 ] && has "$vo" '结论为输'
ugr=$?
ok "界面硬闸·verify --require-pair 盲比结论输退 2" $ugr
printf '{"conclusion":"赢"}\n' > "$ev1/pair.json"
vo="$(uig verify "$ev1" --root "$vp" --require-pair 2>&1)"; vrc=$?
[ "$vrc" = 0 ] && has "$vo" '赢'
ugr=$?
ok "界面硬闸·verify --require-pair 盲比结论赢退 0" $ugr
printf '{"conclusion":"平"}\n' > "$ev1/pair.json"
vo="$(uig verify "$ev1" --root "$vp" --require-pair 2>&1)"; vrc=$?
[ "$vrc" = 0 ] && has "$vo" '平'
ugr=$?
ok "界面硬闸·verify --require-pair 盲比结论平退 0" $ugr

# #141 真实图像头尺寸与空白假图拦截正负回归
r141n1="$ug/r141_1x1"; rm -rf "$r141n1"; mkdir -p "$r141n1/shots"
uipng "$r141n1/shots/home__normal__1280.png" 1 1 white
uipng "$r141n1/shots/home__normal__390.png" 1 1 white
cat > "$r141n1/manifest.json" <<'EOF'
[{"file":"shots/home__normal__1280.png","page":"home","state":"normal","width":1280},
 {"file":"shots/home__normal__390.png","page":"home","state":"normal","width":390}]
EOF
printf '[]\n' > "$r141n1/measure.json"
vo="$(uig verify "$r141n1" --root "$vp" 2>&1)"; vrc=$?
[ "$vrc" = 2 ] && has "$vo" '1x1' && has "$vo" '不符' && has "$vo" '纯单色空白假图'
ugr=$?
ok "#141 verify 两张 1x1 空白 PNG + 手写 manifest 声明 1280/390 + measure [] 退 2，报 1x1 与不符/纯单色空白假图" $ugr
r141n2="$ug/r141_text"; rm -rf "$r141n2"; mkdir -p "$r141n2/shots"
printf 'PNG-DESKTOP' > "$r141n2/shots/home__normal__1440.png"
uipng "$r141n2/shots/home__normal__390.png" 390 844
cat > "$r141n2/manifest.json" <<'EOF'
[{"file":"shots/home__normal__1440.png","page":"home","state":"normal","width":1440},
 {"file":"shots/home__normal__390.png","page":"home","state":"normal","width":390}]
EOF
printf '[]\n' > "$r141n2/measure.json"
vo="$(uig verify "$r141n2" --root "$vp" 2>&1)"; vrc=$?
[ "$vrc" = 2 ] && has "$vo" '不是合法图像文件'
ugr=$?
ok "#141 verify 纯文本假 .png（PNG-DESKTOP）退 2 并报不是合法图像文件" $ugr
r141n3="$ug/r141_white"; rm -rf "$r141n3"; mkdir -p "$r141n3/shots"
uipng "$r141n3/shots/home__normal__1440.png" 1440 900 white
uipng "$r141n3/shots/home__normal__390.png" 390 844 white
cat > "$r141n3/manifest.json" <<'EOF'
[{"file":"shots/home__normal__1440.png","page":"home","state":"normal","width":1440},
 {"file":"shots/home__normal__390.png","page":"home","state":"normal","width":390}]
EOF
printf '[]\n' > "$r141n3/measure.json"
vo="$(uig verify "$r141n3" --root "$vp" 2>&1)"; vrc=$?
[ "$vrc" = 2 ] && has "$vo" '纯单色空白假图' && has "$vo" '空白' && has "$vo" '纯色'
ugr=$?
ok "#141 verify 真实尺寸 1440x900 与 390x844 但整张纯白单色 PNG 退 2 并报空白/纯色" $ugr
r141n4="$ug/r141_mismatch"; rm -rf "$r141n4"; mkdir -p "$r141n4/shots"
uipng "$r141n4/shots/home__normal__1280.png" 400 300
uipng "$r141n4/shots/home__normal__390.png" 390 844
cat > "$r141n4/manifest.json" <<'EOF'
[{"file":"shots/home__normal__1280.png","page":"home","state":"normal","width":1280},
 {"file":"shots/home__normal__390.png","page":"home","state":"normal","width":390}]
EOF
printf '[]\n' > "$r141n4/measure.json"
vo="$(uig verify "$r141n4" --root "$vp" 2>&1)"; vrc=$?
[ "$vrc" = 2 ] && has "$vo" '真实尺寸 400x300 与声明宽度 1280 不符'
ugr=$?
ok "#141 verify 真实尺寸 400x300 非空白 PNG 却声明 width 1280 退 2，报真实尺寸 400x300 与声明宽度 1280 不符" $ugr
r141p5="$ug/r141_hidpi"; rm -rf "$r141p5"; mkdir -p "$r141p5/shots"
uipng "$r141p5/shots/home__normal__1280.png" 2560 1600
uipng "$r141p5/shots/home__normal__390.png" 780 1688
cat > "$r141p5/manifest.json" <<'EOF'
[{"file":"shots/home__normal__1280.png","page":"home","state":"normal","width":1280},
 {"file":"shots/home__normal__390.png","page":"home","state":"normal","width":390}]
EOF
printf '[]\n' > "$r141p5/measure.json"
vo="$(uig verify "$r141p5" --root "$vp" 2>&1)"; vrc=$?
[ "$vrc" = 0 ] && has "$vo" '通过'
ugr=$?
ok "#141 verify 2× HiDPI 非空白 PNG（2560x1600 声明 1280、780x1688 声明 390）退 0 通过" $ugr
r141p6="$ug/r141_nowidth"; rm -rf "$r141p6"; mkdir -p "$r141p6/shots"
uipng "$r141p6/shots/desk.png" 1440 900
uipng "$r141p6/shots/mob.png" 390 844
cat > "$r141p6/manifest.json" <<'EOF'
[{"file":"shots/desk.png","page":"home","state":"normal"},
 {"file":"shots/mob.png","page":"home","state":"normal"}]
EOF
printf '[]\n' > "$r141p6/measure.json"
vo="$(uig verify "$r141p6" --root "$vp" 2>&1)"; vrc=$?
[ "$vrc" = 0 ] && has "$vo" '通过' && has "$vo" '1440' && has "$vo" '390'
ugr=$?
ok "#141 verify 条目与文件名都无声明宽度时按真实像素宽度参与桌面/移动双宽判定退 0" $ugr

# #141 F1 返工：404 页面文件名不再把开头页面编号当声明宽度；显式 width 优先，缺省只认文件名末尾宽度段
r141f1="$ug/r141_404_explicit"; rm -rf "$r141f1"; mkdir -p "$r141f1/shots"
uipng "$r141f1/shots/404__normal__1440.png" 1440 900
uipng "$r141f1/shots/404__normal__390.png" 390 844
cat > "$r141f1/manifest.json" <<'EOF'
[{"file":"shots/404__normal__1440.png","page":"404","state":"normal","width":1440},
 {"file":"shots/404__normal__390.png","page":"404","state":"normal","width":390}]
EOF
printf '[]\n' > "$r141f1/measure.json"
vo="$(uig verify "$r141f1" --root "$vp" 2>&1)"; vrc=$?
[ "$vrc" = 0 ] && has "$vo" '通过' && has "$vo" '1440' && has "$vo" '390' && ! has "$vo" '声明宽度 404'
ugr=$?
ok "#141 F1 verify 404__normal__1440/390.png 带显式 width 1440/390 退 0，不把页面编号 404 当声明宽度" $ugr
r141f2="$ug/r141_404_nowidth"; rm -rf "$r141f2"; mkdir -p "$r141f2/shots"
uipng "$r141f2/shots/404__normal__1440.png" 1440 900
uipng "$r141f2/shots/404__normal__390.png" 390 844
cat > "$r141f2/manifest.json" <<'EOF'
[{"file":"shots/404__normal__1440.png","page":"404","state":"normal"},
 {"file":"shots/404__normal__390.png","page":"404","state":"normal"}]
EOF
printf '[]\n' > "$r141f2/measure.json"
vo="$(uig verify "$r141f2" --root "$vp" 2>&1)"; vrc=$?
[ "$vrc" = 0 ] && has "$vo" '通过' && has "$vo" '1440' && has "$vo" '390' && ! has "$vo" '声明宽度 404'
ugr=$?
ok "#141 F1 verify 404__normal__1440/390.png 不带显式 width 时回退文件名末尾宽度 1440/390 退 0" $ugr
r141f3="$ug/r141_404_mismatch"; rm -rf "$r141f3"; mkdir -p "$r141f3/shots"
uipng "$r141f3/shots/404__normal__1440.png" 400 300
uipng "$r141f3/shots/404__normal__390.png" 390 844
cat > "$r141f3/manifest.json" <<'EOF'
[{"file":"shots/404__normal__1440.png","page":"404","state":"normal"},
 {"file":"shots/404__normal__390.png","page":"404","state":"normal"}]
EOF
printf '[]\n' > "$r141f3/measure.json"
vo="$(uig verify "$r141f3" --root "$vp" 2>&1)"; vrc=$?
[ "$vrc" = 2 ] && has "$vo" '真实尺寸 400x300 与声明宽度 1440 不符' && ! has "$vo" '声明宽度 404'
ugr=$?
ok "#141 F1 verify 404__normal__1440.png 实为 400x300 退 2 并报与声明宽度 1440 不符，不报 404" $ugr
r141f4="$ug/r141_file_first"; rm -rf "$r141f4"; mkdir -p "$r141f4/shots"
uipng "$r141f4/shots/404__normal__1440.png" 1440 900
uipng "$r141f4/shots/404__normal__390.png" 390 844
cat > "$r141f4/manifest.json" <<'EOF'
[{"file":"shots/404__normal__1440.png","page":"404","state":"normal","name":"404__normal__390.png"},
 {"file":"shots/404__normal__390.png","page":"404","state":"normal","name":"404__normal__1440.png"}]
EOF
printf '[]\n' > "$r141f4/measure.json"
vo="$(uig verify "$r141f4" --root "$vp" 2>&1)"; vrc=$?
[ "$vrc" = 0 ] && has "$vo" '通过'
ugr=$?
ok "#141 F1 verify 未给显式宽度时 file 字段宽度优先于 name 回退，不把两者数字混进声明宽度" $ugr
r141j1="$ug/r141_jpeg_ok"; rm -rf "$r141j1"; mkdir -p "$r141j1/shots"
ui_jpg "$r141j1/shots/home__normal__1440.jpg" 1440 900
ui_jpg "$r141j1/shots/home__normal__390.jpg" 390 844
cat > "$r141j1/manifest.json" <<'EOF'
[{"file":"shots/home__normal__1440.jpg","page":"home","state":"normal","width":1440},
 {"file":"shots/home__normal__390.jpg","page":"home","state":"normal","width":390}]
EOF
printf '[]\n' > "$r141j1/measure.json"
vo="$(uig verify "$r141j1" --root "$vp" 2>&1)"; vrc=$?
[ "$vrc" = 0 ] && has "$vo" '通过'
ugr=$?
ok "#141 verify 完整 JPEG（SOI+SOF0+SOS+扫描载荷含 FF00/FFD0+EOI，1440x900/390x844）放行退 0" $ugr
r141j2="$ug/r141_jpeg_bad"; rm -rf "$r141j2"; mkdir -p "$r141j2/shots"
ui_jpg "$r141j2/shots/home__normal__1280.jpg" 400 300
ui_jpg "$r141j2/shots/home__normal__390.jpg" 390 844
cat > "$r141j2/manifest.json" <<'EOF'
[{"file":"shots/home__normal__1280.jpg","page":"home","state":"normal","width":1280},
 {"file":"shots/home__normal__390.jpg","page":"home","state":"normal","width":390}]
EOF
printf '[]\n' > "$r141j2/measure.json"
vo="$(uig verify "$r141j2" --root "$vp" 2>&1)"; vrc=$?
[ "$vrc" = 2 ] && has "$vo" '真实尺寸 400x300 与声明宽度 1280 不符'
ugr=$?
ok "#141 verify JPEG 真实尺寸 400x300 声明 1280 不符退 2" $ugr
r141w1="$ug/r141_webp_ok"; rm -rf "$r141w1"; mkdir -p "$r141w1/shots"
ui_webp "$r141w1/shots/home__normal__1440.webp" 1440 900 vp8x
ui_webp "$r141w1/shots/home__normal__390.webp" 390 844 vp8x
cat > "$r141w1/manifest.json" <<'EOF'
[{"file":"shots/home__normal__1440.webp","page":"home","state":"normal","width":1440},
 {"file":"shots/home__normal__390.webp","page":"home","state":"normal","width":390}]
EOF
printf '[]\n' > "$r141w1/measure.json"
vo="$(uig verify "$r141w1" --root "$vp" 2>&1)"; vrc=$?
[ "$vrc" = 0 ] && has "$vo" '通过'
ugr=$?
ok "#141 verify 合法 VP8X+VP8L 非空载荷 WebP（1440x900/390x844）放行退 0" $ugr
r141w2="$ug/r141_webp_bad"; rm -rf "$r141w2"; mkdir -p "$r141w2/shots"
ui_webp "$r141w2/shots/home__normal__1280.webp" 400 300
ui_webp "$r141w2/shots/home__normal__390.webp" 390 844
cat > "$r141w2/manifest.json" <<'EOF'
[{"file":"shots/home__normal__1280.webp","page":"home","state":"normal","width":1280},
 {"file":"shots/home__normal__390.webp","page":"home","state":"normal","width":390}]
EOF
printf '[]\n' > "$r141w2/measure.json"
vo="$(uig verify "$r141w2" --root "$vp" 2>&1)"; vrc=$?
[ "$vrc" = 2 ] && has "$vo" '真实尺寸 400x300 与声明宽度 1280 不符'
ugr=$?
ok "#141 verify WebP 真实尺寸 400x300 声明 1280 不符退 2" $ugr

# F1 返工：WebP VP8L / VP8 完整正例；PNG 滤波/调色板/16-bit/Adam7 分支；伪装与空壳 4 条负向；404.png 裸文件名回归
r141w3="$ug/r141_webp_vp8l"; rm -rf "$r141w3"; mkdir -p "$r141w3/shots"
ui_webp "$r141w3/shots/home__normal__1440.webp" 1440 900
ui_webp "$r141w3/shots/home__normal__390.webp" 390 844
cat > "$r141w3/manifest.json" <<'EOF'
[{"file":"shots/home__normal__1440.webp","page":"home","state":"normal","width":1440},
 {"file":"shots/home__normal__390.webp","page":"home","state":"normal","width":390}]
EOF
printf '[]\n' > "$r141w3/measure.json"
vo="$(uig verify "$r141w3" --root "$vp" 2>&1)"; vrc=$?
[ "$vrc" = 0 ] && has "$vo" '通过'
ugr=$?
ok "#141 verify 合法 VP8L 非空载荷 WebP（1440x900/390x844）放行退 0" $ugr
r141w4="$ug/r141_webp_vp8"; rm -rf "$r141w4"; mkdir -p "$r141w4/shots"
ui_webp "$r141w4/shots/home__normal__1440.webp" 1440 900 vp8
ui_webp "$r141w4/shots/home__normal__390.webp" 390 844 vp8
cat > "$r141w4/manifest.json" <<'EOF'
[{"file":"shots/home__normal__1440.webp","page":"home","state":"normal","width":1440},
 {"file":"shots/home__normal__390.webp","page":"home","state":"normal","width":390}]
EOF
printf '[]\n' > "$r141w4/measure.json"
vo="$(uig verify "$r141w4" --root "$vp" 2>&1)"; vrc=$?
[ "$vrc" = 0 ] && has "$vo" '通过'
ugr=$?
ok "#141 verify 合法 VP8 有损非空载荷 WebP（1440x900/390x844）放行退 0" $ugr

for rf in 1 2 3 4; do
  rd="$ug/r141_png_filter$rf"; rm -rf "$rd"; mkdir -p "$rd/shots"
  uipng "$rd/shots/home__normal__1440.png" 1440 900 two filter=$rf
  uipng "$rd/shots/home__normal__390.png" 390 844 two filter=$rf
  cat > "$rd/manifest.json" <<'EOF'
[{"file":"shots/home__normal__1440.png","page":"home","state":"normal","width":1440},
 {"file":"shots/home__normal__390.png","page":"home","state":"normal","width":390}]
EOF
  printf '[]\n' > "$rd/measure.json"
  vo="$(uig verify "$rd" --root "$vp" 2>&1)"; vrc=$?
  [ "$vrc" = 0 ] && has "$vo" '通过'
  ugr=$?
  ok "#141 verify PNG 滤波器 $rf 非空白（1440x900/390x844）正确反滤波放行退 0" $ugr
done
for rf in 1 2 3 4; do
  rd="$ug/r141_png_solid_filter$rf"; rm -rf "$rd"; mkdir -p "$rd/shots"
  uipng "$rd/shots/home__normal__1440.png" 1440 900 solid filter=$rf
  uipng "$rd/shots/home__normal__390.png" 390 844 solid filter=$rf
  cat > "$rd/manifest.json" <<'EOF'
[{"file":"shots/home__normal__1440.png","page":"home","state":"normal","width":1440},
 {"file":"shots/home__normal__390.png","page":"home","state":"normal","width":390}]
EOF
  printf '[]\n' > "$rd/measure.json"
  vo="$(uig verify "$rd" --root "$vp" 2>&1)"; vrc=$?
  [ "$vrc" = 2 ] && has "$vo" '纯单色空白假图'
  ugr=$?
  ok "#141 verify PNG 滤波器 $rf 滤波后仍是纯单色空白假图退 2" $ugr
done
r141pal="$ug/r141_png_palette"; rm -rf "$r141pal"; mkdir -p "$r141pal/shots"
uipng "$r141pal/shots/home__normal__1440.png" 1440 900 palette
uipng "$r141pal/shots/home__normal__390.png" 390 844 palette
cat > "$r141pal/manifest.json" <<'EOF'
[{"file":"shots/home__normal__1440.png","page":"home","state":"normal","width":1440},
 {"file":"shots/home__normal__390.png","page":"home","state":"normal","width":390}]
EOF
printf '[]\n' > "$r141pal/measure.json"
vo="$(uig verify "$r141pal" --root "$vp" 2>&1)"; vrc=$?
[ "$vrc" = 0 ] && has "$vo" '通过'
ugr=$?
ok "#141 verify PNG 调色板 color_type=3（1440x900/390x844）非空白放行退 0" $ugr
r141p16="$ug/r141_png_16bit"; rm -rf "$r141p16"; mkdir -p "$r141p16/shots"
uipng "$r141p16/shots/home__normal__1440.png" 1440 900 16bit
uipng "$r141p16/shots/home__normal__390.png" 390 844 16bit
cat > "$r141p16/manifest.json" <<'EOF'
[{"file":"shots/home__normal__1440.png","page":"home","state":"normal","width":1440},
 {"file":"shots/home__normal__390.png","page":"home","state":"normal","width":390}]
EOF
printf '[]\n' > "$r141p16/measure.json"
vo="$(uig verify "$r141p16" --root "$vp" 2>&1)"; vrc=$?
[ "$vrc" = 0 ] && has "$vo" '通过'
ugr=$?
ok "#141 verify PNG 16-bit（1440x900/390x844）非空白放行退 0" $ugr
r141ad="$ug/r141_png_adam7"; rm -rf "$r141ad"; mkdir -p "$r141ad/shots"
uipng "$r141ad/shots/home__normal__1440.png" 1440 900 adam7
uipng "$r141ad/shots/home__normal__390.png" 390 844 adam7
cat > "$r141ad/manifest.json" <<'EOF'
[{"file":"shots/home__normal__1440.png","page":"home","state":"normal","width":1440},
 {"file":"shots/home__normal__390.png","page":"home","state":"normal","width":390}]
EOF
printf '[]\n' > "$r141ad/measure.json"
vo="$(uig verify "$r141ad" --root "$vp" 2>&1)"; vrc=$?
[ "$vrc" = 0 ] && has "$vo" '通过'
ugr=$?
ok "#141 verify PNG Adam7 隔行 interlace=1（1440x900/390x844）非空白放行退 0" $ugr

r141x1="$ug/r141_jpghead_as_png"; rm -rf "$r141x1"; mkdir -p "$r141x1/shots"
ui_jpg "$r141x1/shots/home__normal__1440.png" 1440 900 head
uipng "$r141x1/shots/home__normal__390.png" 390 844
cat > "$r141x1/manifest.json" <<'EOF'
[{"file":"shots/home__normal__1440.png","page":"home","state":"normal","width":1440},
 {"file":"shots/home__normal__390.png","page":"home","state":"normal","width":390}]
EOF
printf '[]\n' > "$r141x1/measure.json"
vo="$(uig verify "$r141x1" --root "$vp" 2>&1)"; vrc=$?
[ "$vrc" = 2 ] && has "$vo" '扩展名 .png 与文件头格式不符'
ugr=$?
ok "#141 F1 17 字节 JPEG SOF0 头伪装命名为 home__normal__1440.png 退 2 拦截扩展名与格式不符" $ugr
r141x2="$ug/r141_jpg_no_sos"; rm -rf "$r141x2"; mkdir -p "$r141x2/shots"
ui_jpg "$r141x2/shots/home__normal__1440.jpg" 1440 900 head
ui_jpg "$r141x2/shots/home__normal__390.jpg" 390 844
cat > "$r141x2/manifest.json" <<'EOF'
[{"file":"shots/home__normal__1440.jpg","page":"home","state":"normal","width":1440},
 {"file":"shots/home__normal__390.jpg","page":"home","state":"normal","width":390}]
EOF
printf '[]\n' > "$r141x2/measure.json"
vo="$(uig verify "$r141x2" --root "$vp" 2>&1)"; vrc=$?
[ "$vrc" = 2 ] && has "$vo" '不是合法图像文件' && has "$vo" 'SOS'
ugr=$?
ok "#141 F1 17 字节无 SOS/无扫描数据 JPEG 命名为 .jpg 退 2 拦截" $ugr
r141x3="$ug/r141_webp_empty_vp8x"; rm -rf "$r141x3"; mkdir -p "$r141x3/shots"
ui_webp "$r141x3/shots/home__normal__1440.webp" 1440 900 emptyvp8x
ui_webp "$r141x3/shots/home__normal__390.webp" 390 844
cat > "$r141x3/manifest.json" <<'EOF'
[{"file":"shots/home__normal__1440.webp","page":"home","state":"normal","width":1440},
 {"file":"shots/home__normal__390.webp","page":"home","state":"normal","width":390}]
EOF
printf '[]\n' > "$r141x3/measure.json"
vo="$(uig verify "$r141x3" --root "$vp" 2>&1)"; vrc=$?
[ "$vrc" = 2 ] && has "$vo" 'VP8X' && has "$vo" '缺少合法图像帧块'
ugr=$?
ok "#141 F1 30 字节空 VP8X 无图像帧块命名为 .webp 退 2 拦截" $ugr
r141x4="$ug/r141_png_as_jpg"; rm -rf "$r141x4"; mkdir -p "$r141x4/shots"
uipng "$r141x4/shots/home__normal__1440.jpg" 1440 900
ui_jpg "$r141x4/shots/home__normal__390.jpg" 390 844
cat > "$r141x4/manifest.json" <<'EOF'
[{"file":"shots/home__normal__1440.jpg","page":"home","state":"normal","width":1440},
 {"file":"shots/home__normal__390.jpg","page":"home","state":"normal","width":390}]
EOF
printf '[]\n' > "$r141x4/measure.json"
vo="$(uig verify "$r141x4" --root "$vp" 2>&1)"; vrc=$?
[ "$vrc" = 2 ] && has "$vo" '扩展名 .jpg 与文件头格式不符'
ugr=$?
ok "#141 F1 合法 PNG 改名为 .jpg 退 2 拦截扩展名与文件头格式不符" $ugr
r141x5="$ug/r141_webp_as_png"; rm -rf "$r141x5"; mkdir -p "$r141x5/shots"
ui_webp "$r141x5/shots/home__normal__1440.png" 1440 900
uipng "$r141x5/shots/home__normal__390.png" 390 844
cat > "$r141x5/manifest.json" <<'EOF'
[{"file":"shots/home__normal__1440.png","page":"home","state":"normal","width":1440},
 {"file":"shots/home__normal__390.png","page":"home","state":"normal","width":390}]
EOF
printf '[]\n' > "$r141x5/measure.json"
vo="$(uig verify "$r141x5" --root "$vp" 2>&1)"; vrc=$?
[ "$vrc" = 2 ] && has "$vo" '扩展名 .png 与文件头格式不符'
ugr=$?
ok "#141 F1 合法 WebP 改名为 .png 退 2 拦截扩展名与文件头格式不符" $ugr

r141f5="$ug/r141_404_bare"; rm -rf "$r141f5"; mkdir -p "$r141f5/shots"
uipng "$r141f5/shots/404.png" 1440 900
uipng "$r141f5/shots/home__normal__390.png" 390 844
cat > "$r141f5/manifest.json" <<'EOF'
[{"file":"shots/404.png","page":"404","state":"normal"},
 {"file":"shots/home__normal__390.png","page":"home","state":"normal"}]
EOF
printf '[]\n' > "$r141f5/measure.json"
vo="$(uig verify "$r141f5" --root "$vp" 2>&1)"; vrc=$?
[ "$vrc" = 0 ] && has "$vo" '通过' && has "$vo" '1440' && has "$vo" '390' && ! has "$vo" '声明宽度 404'
ugr=$?
ok "#141 F4 shots/404.png 无 width 真实 1440x900 按真实像素宽度 1440 参与双宽判定放行退 0" $ugr
r141f6="$ug/r141_404_bare_negative"; rm -rf "$r141f6"; mkdir -p "$r141f6/shots"
uipng "$r141f6/shots/404.png" 400 300
uipng "$r141f6/shots/home__normal__390.png" 390 844
cat > "$r141f6/manifest.json" <<'EOF'
[{"file":"shots/404.png","page":"404","state":"normal"},
 {"file":"shots/home__normal__390.png","page":"home","state":"normal"}]
EOF
printf '[]\n' > "$r141f6/measure.json"
vo="$(uig verify "$r141f6" --root "$vp" 2>&1)"; vrc=$?
[ "$vrc" = 2 ] && has "$vo" '缺桌面宽截图' && ! has "$vo" '声明宽度 404'
ugr=$?
ok "#141 F4 shots/404.png 无 width 真实 400x300 不会被误当声明宽度 404，按真实宽度报缺桌面宽退 2" $ugr

# hotfix-141 第 3 轮：PNG 索引色 PLTE 校验、按 PLTE/tRNS/Alpha 视觉等效判纯色空白、文件名中间宽度段
cat > "$T/bin/uipngx" <<'PYPNGX'
#!/usr/bin/env python3
import struct, sys, zlib
path, w, h, mode = sys.argv[1], int(sys.argv[2]), int(sys.argv[3]), sys.argv[4]
def chunk(tag, data):
    return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data) & 0xffffffff)
def png(ct, bd, rows, plte=None, trns=None, plte_after=False):
    raw = b"".join(b"\x00" + r for r in rows)
    out = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, bd, ct, 0, 0, 0))
    if plte is not None and not plte_after:
        out += chunk(b"PLTE", plte)
    if trns is not None:
        out += chunk(b"tRNS", trns)
    out += chunk(b"IDAT", zlib.compress(raw))
    if plte is not None and plte_after:
        out += chunk(b"PLTE", plte)
    out += chunk(b"IEND", b"")
    open(path, "wb").write(out)
if mode == "palwhite":
    png(3, 8, [bytes(i % 2 for i in range(w))] * h, plte=b"\xff\xff\xff\xff\xff\xff")
elif mode == "paltrans":
    png(3, 8, [bytes(i % 2 for i in range(w))] * h, plte=b"\xff\x00\x00\x00\xff\x00", trns=b"\x00\x00")
elif mode == "noplte":
    png(3, 8, [bytes(w)] * h)
elif mode == "plteafter":
    png(3, 8, [bytes(i % 2 for i in range(w))] * h, plte=b"\xff\xff\xff\xff\xff\xff", plte_after=True)
elif mode == "paloob":
    png(3, 8, [bytes([5]) + bytes(w - 1)] * h, plte=b"\xff\xff\xff\xff\xff\xff")
elif mode == "rgbatrans":
    half = w // 2
    png(6, 8, [(b"\x00\x00\x00\x00" * half) + (b"\xff\xff\xff\x00" * (w - half))] * h)
elif mode == "rgbatext":
    rows = []
    for y in range(h):
        row = bytearray(b"\x00\x00\x00\x00" * w)
        if y < 4:
            for x in range(min(8, w)):
                row[x * 4:x * 4 + 4] = b"\x11\x22\x33\xff"
        rows.append(bytes(row))
    png(6, 8, rows)
else:
    raise SystemExit("unknown mode " + mode)
PYPNGX
chmod +x "$T/bin/uipngx"
ui_pngx() { "$T/bin/uipngx" "$@"; }
r141pw="$ug/r141_png_palette_white_solid"; rm -rf "$r141pw"; mkdir -p "$r141pw/shots"
ui_pngx "$r141pw/shots/home__normal__1440.png" 1440 900 palwhite
ui_pngx "$r141pw/shots/home__normal__390.png" 390 844 palwhite
cat > "$r141pw/manifest.json" <<'EOF'
[{"file":"shots/home__normal__1440.png","page":"home","state":"normal","width":1440},
 {"file":"shots/home__normal__390.png","page":"home","state":"normal","width":390}]
EOF
printf '[]\n' > "$r141pw/measure.json"
vo="$(uig verify "$r141pw" --root "$vp" 2>&1)"; vrc=$?
[ "$vrc" = 2 ] && has "$vo" '纯单色空白假图'
ugr=$?
ok "#141 verify PNG 调色板两项 PLTE 同为白色且像素索引 0/1 交替退 2 拦截纯单色空白假图" $ugr
r141pt="$ug/r141_png_palette_transparent"; rm -rf "$r141pt"; mkdir -p "$r141pt/shots"
ui_pngx "$r141pt/shots/home__normal__1440.png" 1440 900 paltrans
ui_pngx "$r141pt/shots/home__normal__390.png" 390 844 paltrans
cat > "$r141pt/manifest.json" <<'EOF'
[{"file":"shots/home__normal__1440.png","page":"home","state":"normal","width":1440},
 {"file":"shots/home__normal__390.png","page":"home","state":"normal","width":390}]
EOF
printf '[]\n' > "$r141pt/measure.json"
vo="$(uig verify "$r141pt" --root "$vp" 2>&1)"; vrc=$?
[ "$vrc" = 2 ] && has "$vo" '纯单色空白假图'
ugr=$?
ok "#141 verify PNG 调色板两项 tRNS alpha=0 全透明且像素索引 0/1 交替退 2 拦截纯单色空白假图" $ugr
r141rt="$ug/r141_png_rgba_transparent"; rm -rf "$r141rt"; mkdir -p "$r141rt/shots"
ui_pngx "$r141rt/shots/home__normal__1440.png" 1440 900 rgbatrans
ui_pngx "$r141rt/shots/home__normal__390.png" 390 844 rgbatrans
cat > "$r141rt/manifest.json" <<'EOF'
[{"file":"shots/home__normal__1440.png","page":"home","state":"normal","width":1440},
 {"file":"shots/home__normal__390.png","page":"home","state":"normal","width":390}]
EOF
printf '[]\n' > "$r141rt/measure.json"
vo="$(uig verify "$r141rt" --root "$vp" 2>&1)"; vrc=$?
[ "$vrc" = 2 ] && has "$vo" '纯单色空白假图'
ugr=$?
ok "#141 verify PNG RGBA 整张 alpha=0、底层 RGB 黑白各半退 2 拦截纯单色空白假图" $ugr
r141rx="$ug/r141_png_rgba_text"; rm -rf "$r141rx"; mkdir -p "$r141rx/shots"
ui_pngx "$r141rx/shots/home__normal__1440.png" 1440 900 rgbatext
ui_pngx "$r141rx/shots/home__normal__390.png" 390 844 rgbatext
cat > "$r141rx/manifest.json" <<'EOF'
[{"file":"shots/home__normal__1440.png","page":"home","state":"normal","width":1440},
 {"file":"shots/home__normal__390.png","page":"home","state":"normal","width":390}]
EOF
printf '[]\n' > "$r141rx/measure.json"
vo="$(uig verify "$r141rx" --root "$vp" 2>&1)"; vrc=$?
[ "$vrc" = 0 ] && has "$vo" '通过'
ugr=$?
ok "#141 verify PNG RGBA 透明背景 + 不透明文字块（真实截图形态）放行退 0" $ugr
r141np="$ug/r141_png_no_plte"; rm -rf "$r141np"; mkdir -p "$r141np/shots"
ui_pngx "$r141np/shots/home__normal__1440.png" 1440 900 noplte
ui_pngx "$r141np/shots/home__normal__390.png" 390 844 noplte
cat > "$r141np/manifest.json" <<'EOF'
[{"file":"shots/home__normal__1440.png","page":"home","state":"normal","width":1440},
 {"file":"shots/home__normal__390.png","page":"home","state":"normal","width":390}]
EOF
printf '[]\n' > "$r141np/measure.json"
vo="$(uig verify "$r141np" --root "$vp" 2>&1)"; vrc=$?
[ "$vrc" = 2 ] && has "$vo" '不是合法图像文件' && has "$vo" 'PLTE'
ugr=$?
ok "#141 verify color_type=3 缺少 PLTE 块退 2 拦截非法索引色 PNG" $ugr
r141pa="$ug/r141_png_plte_after_idat"; rm -rf "$r141pa"; mkdir -p "$r141pa/shots"
ui_pngx "$r141pa/shots/home__normal__1440.png" 1440 900 plteafter
ui_pngx "$r141pa/shots/home__normal__390.png" 390 844 plteafter
cat > "$r141pa/manifest.json" <<'EOF'
[{"file":"shots/home__normal__1440.png","page":"home","state":"normal","width":1440},
 {"file":"shots/home__normal__390.png","page":"home","state":"normal","width":390}]
EOF
printf '[]\n' > "$r141pa/measure.json"
vo="$(uig verify "$r141pa" --root "$vp" 2>&1)"; vrc=$?
[ "$vrc" = 2 ] && has "$vo" 'PLTE'
ugr=$?
ok "#141 verify color_type=3 的 PLTE 出现在 IDAT 之后退 2 拦截非法索引色 PNG" $ugr
r141po="$ug/r141_png_palette_oob"; rm -rf "$r141po"; mkdir -p "$r141po/shots"
ui_pngx "$r141po/shots/home__normal__1440.png" 1440 900 paloob
ui_pngx "$r141po/shots/home__normal__390.png" 390 844 paloob
cat > "$r141po/manifest.json" <<'EOF'
[{"file":"shots/home__normal__1440.png","page":"home","state":"normal","width":1440},
 {"file":"shots/home__normal__390.png","page":"home","state":"normal","width":390}]
EOF
printf '[]\n' > "$r141po/measure.json"
vo="$(uig verify "$r141po" --root "$vp" 2>&1)"; vrc=$?
[ "$vrc" = 2 ] && has "$vo" '不是合法图像文件' && has "$vo" '调色板索引越界'
ugr=$?
ok "#141 verify PNG 调色板像素索引越界退 2 拦截非法索引色 PNG" $ugr
# v014 PNG IEND 严格校验：破坏 IEND CRC32 与合法 PNG 末尾追加 JUNKTRAIL 都必须退 2；正常 PNG/JPEG/WebP 正例照旧退 0
cat > "$T/bin/uipng_tamper" <<'PYTAMP'
#!/usr/bin/env python3
import sys
path, mode = sys.argv[1], sys.argv[2]
data = bytearray(open(path, "rb").read())
i = data.rfind(b"IEND")
if i < 4 or i + 8 > len(data):
    raise SystemExit("no IEND")
if mode == "badcrc":
    data[i + 4] ^= 0xff
elif mode == "trail":
    data += b"JUNKTRAIL"
else:
    raise SystemExit("unknown mode " + mode)
open(path, "wb").write(data)
PYTAMP
chmod +x "$T/bin/uipng_tamper"
ui_tamper() { "$T/bin/uipng_tamper" "$@"; }
r141icrc="$ug/r141_png_iend_crc"; rm -rf "$r141icrc"; mkdir -p "$r141icrc/shots"
uipng "$r141icrc/shots/home__normal__1440.png" 1440 900
uipng "$r141icrc/shots/home__normal__390.png" 390 844
ui_tamper "$r141icrc/shots/home__normal__1440.png" badcrc
cat > "$r141icrc/manifest.json" <<'EOF'
[{"file":"shots/home__normal__1440.png","page":"home","state":"normal","width":1440},
 {"file":"shots/home__normal__390.png","page":"home","state":"normal","width":390}]
EOF
printf '[]\n' > "$r141icrc/measure.json"
vo="$(uig verify "$r141icrc" --root "$vp" 2>&1)"; vrc=$?
[ "$vrc" = 2 ] && has "$vo" 'IEND 校验和不对'
ugr=$?
ok "v014 verify PNG IEND CRC32 被篡改退 2 并报 IEND 校验和不对" $ugr
r141itrail="$ug/r141_png_iend_trail"; rm -rf "$r141itrail"; mkdir -p "$r141itrail/shots"
uipng "$r141itrail/shots/home__normal__1440.png" 1440 900
uipng "$r141itrail/shots/home__normal__390.png" 390 844
ui_tamper "$r141itrail/shots/home__normal__390.png" trail
cat > "$r141itrail/manifest.json" <<'EOF'
[{"file":"shots/home__normal__1440.png","page":"home","state":"normal","width":1440},
 {"file":"shots/home__normal__390.png","page":"home","state":"normal","width":390}]
EOF
printf '[]\n' > "$r141itrail/measure.json"
vo="$(uig verify "$r141itrail" --root "$vp" 2>&1)"; vrc=$?
[ "$vrc" = 2 ] && has "$vo" 'IEND 后存在多余尾部数据'
ugr=$?
ok "v014 verify 合法 PNG 末尾追加 JUNKTRAIL 尾部垃圾退 2 并报 IEND 后存在多余尾部数据" $ugr
r141mw="$ug/r141_mid_width"; rm -rf "$r141mw"; mkdir -p "$r141mw/shots"
uipng "$r141mw/shots/404__normal__1440.png" 1440 900
uipng "$r141mw/shots/404.png" 1440 900
uipng "$r141mw/shots/404__normal.png" 1440 900
uipng "$r141mw/shots/home-390-normal.png" 780 1688
cat > "$r141mw/manifest.json" <<'EOF'
[{"file":"shots/404__normal__1440.png","page":"404","state":"normal"},
 {"file":"shots/404.png","page":"404","state":"normal"},
 {"file":"shots/404__normal.png","page":"404","state":"normal"},
 {"file":"shots/home-390-normal.png","page":"home","state":"normal"}]
EOF
printf '[]\n' > "$r141mw/measure.json"
vo="$(uig verify "$r141mw" --root "$vp" 2>&1)"; vrc=$?
[ "$vrc" = 0 ] && has "$vo" '通过' && has "$vo" '1440' && has "$vo" '390' && ! has "$vo" '声明宽度 404'
ugr=$?
ok "#141 verify 中间分隔宽度段 home-390-normal.png（2× 780x1688）放行退 0，404__normal__1440.png/404.png/404__normal.png 不误判 404" $ugr

bp="$ug/bp"; mkdir -p "$bp/.factory" "$bp/src"
printf '.wild { color: #ff00aa; }\n' > "$bp/src/wild.css"
printf 'FAC_UI=no\n' > "$bp/.factory/config"
b1="$(uig freeze home --root "$bp" 2>&1)"; b1r=$?
b2="$(uig tokens "$bp" --mode strict --root "$bp" 2>&1)"; b2r=$?
b3="$(uig verify "$bp/noev" --require-pair --root "$bp" 2>&1)"; b3r=$?
[ "$b1r" = 0 ] && [ "$b2r" = 0 ] && [ "$b3r" = 0 ] && has "$b1" 'FAC_UI=no' && has "$b2" '放行' && has "$b3" '放行'
ugr=$?
ok "界面硬闸·FAC_UI=no 时 freeze/tokens/verify 三子命令自动放行退 0" $ugr
printf 'FAC_UI_DESIGN=off\n' > "$bp/.factory/config"
b1="$(uig freeze home --root "$bp" 2>&1)"; b1r=$?
b2="$(uig tokens "$bp" --mode strict --root "$bp" 2>&1)"; b2r=$?
b3="$(uig verify "$bp/noev" --require-pair --root "$bp" 2>&1)"; b3r=$?
[ "$b1r" = 0 ] && [ "$b2r" = 0 ] && [ "$b3r" = 0 ] && has "$b1" 'FAC_UI_DESIGN=off' && has "$b2" '放行' && has "$b3" '放行'
ugr=$?
ok "界面硬闸·FAC_UI_DESIGN=off 配置时 freeze/tokens/verify 三子命令自动放行退 0" $ugr
bp2="$ug/bp2"; mkdir -p "$bp2/.factory"
e1="$(env FAC_UI_DESIGN=off bash "$F" ui gate freeze home --root "$bp2" 2>&1)"; e1r=$?
e2="$(env FAC_UI_DESIGN=off bash "$F" ui gate tokens "$bp2" --root "$bp2" 2>&1)"; e2r=$?
e3="$(env FAC_UI_DESIGN=off bash "$F" ui gate verify "$bp2/noev" --root "$bp2" 2>&1)"; e3r=$?
[ "$e1r" = 0 ] && [ "$e2r" = 0 ] && [ "$e3r" = 0 ] && has "$e1" 'FAC_UI_DESIGN=off' && has "$e2" '放行' && has "$e3" '放行'
ugr=$?
ok "界面硬闸·环境变量 FAC_UI_DESIGN=off 时 freeze/tokens/verify 三子命令自动放行退 0" $ugr

mkdir -p .factory
cfgsave="$ug/config.before"; hadcfg=0; [ ! -f .factory/config ] || { cp .factory/config "$cfgsave"; hadcfg=1; }
printf 'FAC_UI_TOKEN_GATE=strict\nFAC_UI_DESIGN=on\n' > .factory/config
gout="$(bash "$F" gates 2>&1)"; grc=$?
pk="$(python3 -c 'import sys; sys.path.insert(0, sys.argv[1]+"/scripts"); import places, placing; keys=("FAC_UI_TOKEN_GATE","FAC_UI_DESIGN"); got=placing.read_project_config("."); bad=[k for k in keys if not places.project_key(k) or places.key_class(k)!="project" or k not in got]; print("MISSING:"+",".join(bad) if bad else "ok"); sys.exit(1 if bad else 0)' "$H" 2>&1)"; pkrc=$?
if [ "$hadcfg" = 1 ]; then cp "$cfgsave" .factory/config; else rm -f .factory/config; fi
{ [ "$grc" = 0 ] || [ "$grc" = 1 ]; } && ! has "$gout" '这些是机器级的键' && [ "$pkrc" = 0 ] && has "$pk" 'ok'
ugr=$?
ok "界面硬闸·项目 .factory/config 写 FAC_UI_TOKEN_GATE/FAC_UI_DESIGN 归项目键，fac gates 与 places.py 不报机器级的键" $ugr

printf '.bad { color: #ff00aa; }\n' > "$tok/src/bad.css"
bash "$F" ui gate freeze home --root "$fz" --json > "$ug/j_freeze.json" 2>&1
bash "$F" ui gate tokens "$tok" --mode strict --root "$tok" --json > "$ug/j_tokens.json" 2>&1
bash "$F" ui gate verify "$ev1" --root "$vp" --json > "$ug/j_verify.json" 2>&1
python3 - "$ug/j_freeze.json" "$ug/j_tokens.json" "$ug/j_verify.json" <<'PY' > "$ug/json.out" 2>&1
import json, sys
for p in sys.argv[1:]:
    with open(p, encoding="utf-8") as f:
        d = json.load(f)
    if not isinstance(d, dict) or "ok" not in d:
        raise SystemExit("JSON 缺 ok：%s" % p)
t = json.load(open(sys.argv[2], encoding="utf-8"))
if t.get("ok") is not False or not t.get("violations"):
    raise SystemExit("tokens JSON 没有记下违规")
print("json_ok=1")
PY
jrc=$?
ok "界面硬闸·--json 三个子命令都输出合法 JSON $(cat "$ug/json.out")" $jrc

# fac land / fac accept 界面硬闸接线：缺设计冻结包拦、默认 strict 拦野色值、warn 放行、FAC_UI=no 与 FAC_UI_DESIGN=off 放行；accept 缺 manifest.json 拦 VERIFIED、齐备放行
uw="$ug/wire"; rm -rf "$uw"; mkdir -p "$uw/repo" "$uw/origin.git"
git -C "$uw/repo" init -q
git -C "$uw/repo" config user.name t; git -C "$uw/repo" config user.email t@example.invalid
printf '_tmp/\n' > "$uw/repo/.gitignore"
git -C "$uw/repo" add .gitignore; git -C "$uw/repo" commit -qm init
git -C "$uw/repo" branch -M main
printf '%s\n' '正文' > "$uw/body"
git init -q --bare "$uw/origin.git"
git -C "$uw/repo" remote add origin "$uw/origin.git"
git -C "$uw/repo" push -q origin main; git -C "$uw/repo" fetch -q
mkdir -p "$uw/repo/_tmp/factory"; date +%s > "$uw/repo/_tmp/factory/last-sweep"
lwire_add() { local br="$1" css="$2"; git -C "$uw/repo" worktree add -q "_tmp/wt-$br" -b "factory/$br" main; printf '%s\n' "$css" > "$uw/repo/_tmp/wt-$br/site.css"; git -C "$uw/repo/_tmp/wt-$br" add site.css; git -C "$uw/repo/_tmp/wt-$br" commit -qm "$br"; }
lwire_land() { local br="$1"; shift; (cd "$uw/repo" && env -u FAC_UI -u FAC_UI_TOKEN_GATE -u FAC_UI_DESIGN -u FAC_FACTORY_MISMATCH "$@" bash "$F" land "_tmp/wt-$br" 标题 "$uw/body" 2>&1); }
lwire_add clean '.a { color: var(--ink); }'
lwout="$(lwire_land clean)"; lwrc=$?
[ "$lwrc" != 0 ] && has "$lwout" '设计冻结核验未通过：' && has "$lwout" '缺 .factory/design/' && [ "$(printf '%s\n' "$lwout" | grep -c '设计冻结核验未通过：')" = 1 ]
ok "界面硬闸·fac land 有界面改动且无设计冻结包必拦（不再因缺目录跳过 freeze），报缺设计冻结包，前缀只出一遍" $?
lwire_add wild '.wild { color: #ff00aa; }'
lwout="$(lwire_land wild)"; lwrc=$?
[ "$lwrc" != 0 ] && has "$lwout" '界面令牌野色值硬闸未通过' && has "$lwout" 'FAC_UI_TOKEN_GATE=strict' && has "$lwout" '#ff00aa'
ok "界面硬闸·fac land 未配 FAC_UI_TOKEN_GATE 缺省按 strict 拦野色值" $?
mkdir -p "$uw/repo/.factory/design/home"
printf '{"ink":"#111"}\n' > "$uw/repo/.factory/design/home/tokens.json"
printf '正常\n空态\n加载\n出错\n超长或大数据\n移动或窄屏\n' > "$uw/repo/.factory/design/home/states.md"
printf '<!doctype html><title>ref</title>\n' > "$uw/repo/.factory/design/home/reference.html"
printf '{ "v":1,"module":"home","source":"map.md","goals":[{"id":"G1","system":"s","role":"r","action":"a","handoff":"h","in_scope":true,"entry_pages":["index"],"feature_maps":["main"]}],"glossary":{}}\n' > "$uw/repo/.factory/design/home/goal-trace.json"
printf '2026-12-18 10:00\t home \t 定稿 \t abc1234\n' > "$uw/repo/.factory/ui.tsv"
dg="$(python3 "$H/scripts/ui/ux.py" digest "$uw/repo/.factory/design/home" --json | python3 -c "import sys,json;print(json.load(sys.stdin)['digest'])")"
python3 - "$uw/repo/.factory/design/home/ux-review.json" "$dg" <<'PY'
import json,sys
p=sys.argv[1]; dg=sys.argv[2]
d={"v":1,"stage":"design","dimensions":{"D1_goal":{"max":18,"score":18,"evidence":"g"},"D2_flow":{"max":16,"score":16,"evidence":"f"},"D3_copy":{"max":16,"score":16,"evidence":"c"},"D4_ux":{"max":15,"score":15,"evidence":"u"},"D5_visual":{"max":15,"score":15,"evidence":"v"},"D6_reality":{"max":20,"score":20,"evidence":"r"}},"vetos":[],"veto_triggered":False,"findings":[],"goals_checked":["G1"],"goals_missing":[],"questions_answered":{"Q1":"a","Q2":"a","Q3":"a","Q4":"a","Q5":"a","Q6":"a","Q7":"a","Q8":"a","Q9":"a","Q10":"a"},"target_digest":dg}
json.dump(d,open(p,'w'))
PY
git -C "$uw/repo" add .factory/design .factory/ui.tsv; git -C "$uw/repo" commit -qm design; git -C "$uw/repo" push -q origin main; git -C "$uw/repo" fetch -q
lwire_add wildwarn '.w { color: #ff00aa; }'
lwout="$(lwire_land wildwarn FAC_UI_TOKEN_GATE=warn)"; lwrc=$?
[ "$lwrc" != 0 ] && has "$lwout" '没有验收回执' && ! has "$lwout" '界面硬闸' && ! has "$lwout" '界面令牌野色值硬闸未通过' && has "$lwout" 'warn' && has "$lwout" '#ff00aa'
ok "界面硬闸·fac land 传 FAC_UI_TOKEN_GATE=warn 时野色值只告警放行（过界面闸后因缺回执停）" $?
lwout="$(lwire_land wildwarn FAC_UI=no)"; lwrc=$?
[ "$lwrc" != 0 ] && has "$lwout" '没有验收回执' && ! has "$lwout" '界面硬闸' && ! has "$lwout" '#ff00aa' && ! has "$lwout" '设计冻结核验'
ok "界面硬闸·fac land 配 FAC_UI=no 放行界面硬闸" $?
lwout="$(lwire_land wildwarn FAC_UI_DESIGN=off)"; lwrc=$?
[ "$lwrc" != 0 ] && has "$lwout" '没有验收回执' && ! has "$lwout" '界面硬闸' && ! has "$lwout" '#ff00aa' && ! has "$lwout" '设计冻结核验'
ok "界面硬闸·fac land 配 FAC_UI_DESIGN=off 放行界面硬闸" $?
# 设计冻结包只在主检出 $ROOT（.factory 只放本地不进 Git）：单件 fac land 用主检出那份核 freeze，不因工作树没有 .factory/design 误拦
ul="$ug/landlocal"; rm -rf "$ul"; mkdir -p "$ul/repo" "$ul/origin.git"
git -C "$ul/repo" init -q
git -C "$ul/repo" config user.name t; git -C "$ul/repo" config user.email t@example.invalid
printf '_tmp/\n.factory/\n' > "$ul/repo/.gitignore"
git -C "$ul/repo" add .gitignore; git -C "$ul/repo" commit -qm init
git -C "$ul/repo" branch -M main
printf '%s\n' '正文' > "$ul/body"
git init -q --bare "$ul/origin.git"
git -C "$ul/repo" remote add origin "$ul/origin.git"
git -C "$ul/repo" push -q origin main; git -C "$ul/repo" fetch -q
mkdir -p "$ul/repo/_tmp/factory" "$ul/repo/.factory/design/home"
date +%s > "$ul/repo/_tmp/factory/last-sweep"
printf '# 项目规矩\n' > "$ul/repo/.factory/rules.md"
printf 'FAC_UI_DESIGN=on\n' > "$ul/repo/.factory/config"
printf '{"ink":"#111"}\n' > "$ul/repo/.factory/design/home/tokens.json"
printf '正常\n空态\n加载\n出错\n超长或大数据\n移动或窄屏\n' > "$ul/repo/.factory/design/home/states.md"
printf '<!doctype html><title>ref</title>\n' > "$ul/repo/.factory/design/home/reference.html"
printf '{ "v":1,"module":"home","source":"map.md","goals":[{"id":"G1","system":"s","role":"r","action":"a","handoff":"h","in_scope":true,"entry_pages":["index"],"feature_maps":["main"]}],"glossary":{}}\n' > "$ul/repo/.factory/design/home/goal-trace.json"
printf '2026-12-18 10:00\t home \t 定稿 \t abc1234\n' > "$ul/repo/.factory/ui.tsv"
dg="$(python3 "$H/scripts/ui/ux.py" digest "$ul/repo/.factory/design/home" --json | python3 -c "import sys,json;print(json.load(sys.stdin)['digest'])")"
python3 - "$ul/repo/.factory/design/home/ux-review.json" "$dg" <<'PY'
import json,sys
p=sys.argv[1]; dg=sys.argv[2]
d={"v":1,"stage":"design","dimensions":{"D1_goal":{"max":18,"score":18,"evidence":"g"},"D2_flow":{"max":16,"score":16,"evidence":"f"},"D3_copy":{"max":16,"score":16,"evidence":"c"},"D4_ux":{"max":15,"score":15,"evidence":"u"},"D5_visual":{"max":15,"score":15,"evidence":"v"},"D6_reality":{"max":20,"score":20,"evidence":"r"}},"vetos":[],"veto_triggered":False,"findings":[],"goals_checked":["G1"],"goals_missing":[],"questions_answered":{"Q1":"a","Q2":"a","Q3":"a","Q4":"a","Q5":"a","Q6":"a","Q7":"a","Q8":"a","Q9":"a","Q10":"a"},"target_digest":dg}
json.dump(d,open(p,'w'))
PY
(cd "$ul/repo" && bash "$F" factory local --ack '自检：.factory 只放本地') >/dev/null 2>&1
git -C "$ul/repo" worktree add -q "_tmp/wt-local" -b factory/local main
printf '.a { color: var(--ink); }\n' > "$ul/repo/_tmp/wt-local/site.css"
git -C "$ul/repo/_tmp/wt-local" add site.css; git -C "$ul/repo/_tmp/wt-local" commit -qm local
lwout="$( (cd "$ul/repo" && env -u FAC_UI -u FAC_UI_TOKEN_GATE -u FAC_UI_DESIGN -u FAC_FACTORY_MISMATCH bash "$F" land "_tmp/wt-local" 标题 "$ul/body" 2>&1) )"; lwrc=$?
[ -d "$ul/repo/.factory/design" ] && [ ! -e "$ul/repo/_tmp/wt-local/.factory/design" ] && [ "$lwrc" != 0 ] && has "$lwout" '没有验收回执' && ! has "$lwout" '设计冻结核验未通过' && ! has "$lwout" '界面硬闸'
ok "界面硬闸·设计冻结包只在主检出 ROOT 目录、工作树无 .factory/design 时单件 fac land 用主检出核 freeze 并放行（停在缺回执）" $?
(cd "$ul/repo" && bash "$F" factory rm) >/dev/null 2>&1 || :
# fac accept 收尾：界面改动缺 manifest.json 必拦 VERIFIED 并输出缺项；视觉证据齐备则放行 VERIFIED
uiwt="_tmp/wt-uia"; git worktree add -q "$uiwt" -b factory/uia main 2>/dev/null || git worktree add -q "$uiwt" factory/uia
printf '.ui { color: #ff00aa; }\n' > "$uiwt/site.css"; git -C "$uiwt" add site.css; git -C "$uiwt" commit -qm uia
for uj in uiacc_none uiacc_full; do mkdir -p "_tmp/factory/$uj"; printf '# 验收\n资源：cpu=0.1 mem=0.1。\n需要：界面验收\n## 照样要能用的\n没有收紧\n' > "_tmp/factory/$uj/brief.md"; done
cat > "$EN/engui" <<'EUI'
#!/usr/bin/env bash
tok="$(sed -n 's/^轮次：//p' "$2" | head -1)"
mkdir -p "$1/_tmp/evidence"
{ printf 'VERIFIED\n轮次：%s\n体检：0\n' "$tok"; } > "$1/_tmp/evidence/verdict"
if [ "${FAKE_UI_EV:-none}" = full ]; then
  mkdir -p "$1/_tmp/evidence/shots"
  uipng "$1/_tmp/evidence/shots/home__normal__1440.png" 1440 900
  uipng "$1/_tmp/evidence/shots/home__normal__390.png" 390 844
  cat > "$1/_tmp/evidence/manifest.json" <<'MAN'
[{"file":"shots/home__normal__1440.png","page":"home","state":"normal","width":1440},
 {"file":"shots/home__normal__390.png","page":"home","state":"normal","width":390}]
MAN
  printf '[]\n' > "$1/_tmp/evidence/measure.json"
fi
echo 证据 > "$1/_tmp/evidence/1.txt"
cp "$2" "$3/got.md"; echo 0 > "$3/rc"
EUI
chmod +x "$EN/engui"
uo="$(FAC_UI=yes FAC_UI_DESIGN=on FAC_AUTHOR=engb FAKE_UI_EV=full bash "$F" accept uiacc_full engui "$uiwt" 60 2>&1)"; urc=$?
has "$uo" '验收 uiacc_full：VERIFIED'
[ "$urc" = 0 ] && [ "$(cut -f6 _tmp/factory/uiacc_full/accept.tsv 2>/dev/null)" = VERIFIED ]
ok "界面硬闸·fac accept 界面改动且 manifest/双宽截图/measure.json 齐备：收尾 verify 放行 VERIFIED" $?
uo="$(FAC_UI=yes FAC_UI_DESIGN=on FAC_AUTHOR=engb FAKE_UI_EV=none bash "$F" accept uiacc_none engui "$uiwt" 60 2>&1)"; urc=$?
has "$uo" '界面硬闸 verify 没过' && has "$uo" '缺 manifest.json'
[ "$urc" != 0 ] && [ "$(cut -f6 _tmp/factory/uiacc_none/accept.tsv 2>/dev/null)" = INCONCLUSIVE ]
ok "界面硬闸·fac accept 界面改动缺 manifest.json：不再以文件存在为前提，拦住 VERIFIED 并输出缺项" $?

# #121 成熟宿主扩展模式（host-extend）：禁止重定义宿主 :root 令牌与手画品牌 SVG，官方品牌组件白名单/普通图标/警告模式/绿地零回归
h121="$ug/h121"; rm -rf "$h121"; mkdir -p "$h121/.factory" "$h121/host" "$h121/mod"
cat > "$h121/.factory/ui-host.json" <<'EOF'
{"mode": "host-extend", "host_tokens": ["host/tokens.css"], "brand_allow": ["host/BrandLockup.tsx"]}
EOF
cat > "$h121/host/tokens.css" <<'EOF'
:root {
  --app-control-h-md: 32px;
  --app-column-inline: 800px;
}
EOF
cat > "$h121/host/BrandLockup.tsx" <<'EOF'
export const BrandLockup = () => <svg aria-label="Brand"><path d="M0 0" /></svg>;
EOF
cat > "$h121/mod/tokens.css" <<'EOF'
/* 模块自己新建的 tokens 文件也要照扫 */
:root { --app-control-h-md: 36px; }
EOF
ho="$(uig tokens "$h121" --root "$h121" --mode strict 2>&1)"; hrc=$?
[ "$hrc" = 2 ] && has "$ho" 'host-token-override' && has "$ho" '--app-control-h-md' && has "$ho" 'mod/tokens.css:2' && has "$ho" 'host/tokens.css'
ok "#121 host-extend 模块 mod/tokens.css 重定义宿主 --app-control-h-md 退 2，指出变量与文件行号及宿主基线" $?
cat > "$h121/mod/tokens.css" <<'EOF'
:root { --mod-card-gap: 12px; }
.mod { padding: var(--app-control-h-md); }
EOF
ho="$(uig tokens "$h121" --root "$h121" --mode strict 2>&1)"; hrc=$?
[ "$hrc" = 0 ] && has "$ho" '通过'
ok "#121 host-extend 纯增量 --mod-card-gap 与 var(--app-control-h-md) 引用退 0" $?
cat > "$h121/mod/Header.tsx" <<'EOF'
export const Header = () => (
  <svg aria-label="Brand" viewBox="0 0 24 24"><path d="M0 0" /></svg>
);
EOF
ho="$(uig tokens "$h121" --root "$h121" --mode strict 2>&1)"; hrc=$?
[ "$hrc" = 2 ] && has "$ho" 'hand-drawn-brand' && has "$ho" 'mod/Header.tsx:2' && has "$ho" '官方品牌组件'
ok "#121 host-extend 模块手写 <svg aria-label=Brand> 退 2，指出 hand-drawn-brand、行号并提示改从宿主官方品牌组件导入" $?
cat > "$h121/mod/Header.tsx" <<'EOF'
export const Header = () => (
  <svg aria-label="Close" viewBox="0 0 24 24"><path d="M0 0" /></svg>
);
EOF
ho="$(uig tokens "$h121" --root "$h121" --mode strict 2>&1)"; hrc=$?
[ "$hrc" = 0 ] && has "$ho" '通过' && ! has "$ho" 'hand-drawn-brand'
ok "#121 host-extend 官方 host/BrandLockup.tsx 在 brand_allow 内与模块普通 <svg aria-label=Close> 均放行退 0" $?
printf ':root { --app-column-inline: 900px; }\n' > "$h121/mod/tokens.css"
ho="$(uig tokens "$h121" --root "$h121" --mode warn 2>&1)"; hrc=$?
[ "$hrc" = 0 ] && has "$ho" 'host-token-override' && has "$ho" '--app-column-inline' && has "$ho" 'warn'
ok "#121 host-extend --mode warn 告警宿主令牌覆写仍退 0" $?
printf ':root { --mod-card-gap: 12px; }\n' > "$h121/mod/tokens.css"
h121g="$ug/h121_green"; rm -rf "$h121g"; mkdir -p "$h121g/.factory" "$h121g/src"
printf ':root { --app-control-h-md: 36px; }\n' > "$h121g/src/tokens.css"
printf '<svg aria-label="Brand"><title>Brand Logo</title></svg>\n' > "$h121g/src/Header.tsx"
ho="$(uig tokens "$h121g" --root "$h121g" --mode strict 2>&1)"; hrc=$?
[ "$hrc" = 0 ] && has "$ho" '通过'
ok "#121 未配 host-extend 的普通 greenfield 项目行为零回归（tokens.css 与 Brand SVG 照旧放行退 0）" $?
h121m="$ug/h121_modcfg"; rm -rf "$h121m"; mkdir -p "$h121m/.factory/design/home" "$h121m/host" "$h121m/mod"
printf ':root { --app-control-h-md: 32px; }\n' > "$h121m/host/tokens.css"
cat > "$h121m/.factory/design/home/host.json" <<'EOF'
{"mode": "host-extend", "host_tokens": ["host/tokens.css"], "brand_allow": ["host/BrandLockup.tsx"]}
EOF
printf ':root { --app-control-h-md: 36px; }\n' > "$h121m/mod/tokens.css"
ho="$(uig tokens "$h121m" --root "$h121m" --mode strict 2>&1)"; hrc=$?
[ "$hrc" = 2 ] && has "$ho" 'host-token-override' && has "$ho" '--app-control-h-md'
ok "#121 .factory/design/<模块>/host.json 声明 host-extend 同样拦宿主令牌覆写退 2" $?
h121c="$ug/h121_cli"; rm -rf "$h121c"; mkdir -p "$h121c/.factory" "$h121c/host" "$h121c/mod"
printf ':root { --app-control-h-md: 32px; }\n' > "$h121c/host/tokens.css"
printf ':root { --app-control-h-md: 36px; }\n' > "$h121c/mod/tokens.css"
ho="$(uig tokens "$h121c" --root "$h121c" --host-tokens host/tokens.css --brand-allow host/BrandLockup.tsx --mode strict 2>&1)"; hrc=$?
[ "$hrc" = 2 ] && has "$ho" 'host-token-override' && has "$ho" '--app-control-h-md'
ok "#121 命令行 --host-tokens 直接启用宿主扩展校验并拦覆写退 2" $?
h121t="$ug/h121_tsv"; rm -rf "$h121t"; mkdir -p "$h121t/.factory" "$h121t/host" "$h121t/mod"
printf ':root { --app-control-h-md: 32px; }\n' > "$h121t/host/tokens.css"
printf '{"host_tokens": ["host/tokens.css"]}\n' > "$h121t/.factory/ui-host.json"
printf '2026-12-20 10:00\t home \t 定稿 \t abc1234 \t mode=host-extend\n' > "$h121t/.factory/ui.tsv"
printf '<svg aria-label="Brand"></svg>\n' > "$h121t/mod/Header.tsx"
ho="$(uig tokens "$h121t" --root "$h121t" --mode strict 2>&1)"; hrc=$?
[ "$hrc" = 2 ] && has "$ho" 'hand-drawn-brand' && has "$ho" 'mod/Header.tsx:1'
ok "#121 .factory/ui.tsv 带 mode=host-extend 记录也启用宿主扩展校验（拦手画品牌 SVG 退 2）" $?
h121w="$ug/h121_wl"; rm -rf "$h121w"; mkdir -p "$h121w/.factory" "$h121w/host" "$h121w/mod"
printf ':root { --app-control-h-md: 32px; }\n' > "$h121w/host/tokens.css"
cat > "$h121w/.factory/ui-host.json" <<'EOF'
{"mode": "host-extend", "host_tokens": ["host/tokens.css"], "brand_allow": []}
EOF
printf ':root { --app-control-h-md: 36px; }\n' > "$h121w/mod/tokens.css"
printf '<svg aria-label="Brand"></svg>\n' > "$h121w/mod/Header.tsx"
printf 'mod/tokens.css:host-token-override\nmod/Header.tsx:hand-drawn-brand\n' > "$h121w/.factory/ui-tokens-ok"
ho="$(uig tokens "$h121w" --root "$h121w" --mode strict 2>&1)"; hrc=$?
[ "$hrc" = 0 ] && has "$ho" '通过'
ok "#121 .factory/ui-tokens-ok 支持 host-token-override 与 hand-drawn-brand 别名白名单放行退 0" $?

# #121 返工：host_tokens 缺失/目录/空文件/错类型 fail-closed，mode/键名配置校验，Logo 文件名线索，// 注释不误报
h121f1="$ug/h121_f1"; rm -rf "$h121f1"; mkdir -p "$h121f1/.factory" "$h121f1/mod"
printf '<svg aria-label="Close"></svg>\n' > "$h121f1/mod/Icon.tsx"
printf '{"mode": "host-extend", "host_tokens": ["host/missing.css"]}\n' > "$h121f1/.factory/ui-host.json"
ho="$(uig tokens "$h121f1" --root "$h121f1" --mode strict 2>&1)"; hrc=$?
[ "$hrc" = 2 ] && has "$ho" 'host/missing.css' && has "$ho" '不存在'
ok "#121 F1 host_tokens 路径不存在 fail-closed 退 2 并点名路径" $?
mkdir -p "$h121f1/host/tokensdir"
printf '{"mode": "host-extend", "host_tokens": ["host/tokensdir"]}\n' > "$h121f1/.factory/ui-host.json"
ho="$(uig tokens "$h121f1" --root "$h121f1" --mode strict 2>&1)"; hrc=$?
[ "$hrc" = 2 ] && has "$ho" 'host/tokensdir' && has "$ho" '目录'
ok "#121 F1 host_tokens 指向目录 fail-closed 退 2 并点名路径" $?
: > "$h121f1/host/empty.css"
printf '{"mode": "host-extend", "host_tokens": ["host/empty.css"]}\n' > "$h121f1/.factory/ui-host.json"
ho="$(uig tokens "$h121f1" --root "$h121f1" --mode strict 2>&1)"; hrc=$?
[ "$hrc" = 2 ] && has "$ho" 'host/empty.css' && has "$ho" 'CSS 自定义变量'
ok "#121 F1 host_tokens 空文件无 --* 定义 fail-closed 退 2 并点名路径" $?
printf '/* 只有注释 --app-comment: 1px */\n' > "$h121f1/host/empty.css"
ho="$(uig tokens "$h121f1" --root "$h121f1" --mode strict 2>&1)"; hrc=$?
[ "$hrc" = 2 ] && has "$ho" 'host/empty.css' && has "$ho" 'CSS 自定义变量'
ok "#121 F1 host_tokens 只有注释没有 --* 定义 fail-closed 退 2" $?
printf '{"mode": "host-extend", "host_tokens": 123}\n' > "$h121f1/.factory/ui-host.json"
ho="$(uig tokens "$h121f1" --root "$h121f1" --mode strict 2>&1)"; hrc=$?
[ "$hrc" = 2 ] && has "$ho" 'host_tokens' && has "$ho" '.factory/ui-host.json'
ok "#121 F1 host_tokens 字段类型错（非 list/str）退 2 并点名字段" $?
printf '{"mode": "host-extend", "brand_allow": {"a": 1}, "module_dirs": 7}\n' > "$h121f1/.factory/ui-host.json"
ho="$(uig tokens "$h121f1" --root "$h121f1" --mode strict 2>&1)"; hrc=$?
[ "$hrc" = 2 ] && has "$ho" 'brand_allow' && has "$ho" 'module_dirs'
ok "#121 F1 brand_allow / module_dirs 字段类型错同样退 2" $?
printf '{"mode": "host-extend", "host_tokens": ["host/tokens.css"]}\n' > "$h121f1/.factory/ui-host.json"
printf ':root { --app-x: 1px; }\n' > "$h121f1/host/tokens.css"
ho="$(uig tokens "$h121f1" --root "$h121f1" --host-tokens host/absent.css --mode strict 2>&1)"; hrc=$?
[ "$hrc" = 2 ] && has "$ho" 'host/absent.css' && has "$ho" '不存在'
ok "#121 F1 命令行 --host-tokens 路径不存在 fail-closed 退 2 并点名路径" $?
h121f1m="$ug/h121_f1_hostjson"; rm -rf "$h121f1m"; mkdir -p "$h121f1m/.factory/design/home" "$h121f1m/mod"
printf '{"mode": "host-extend", "host_tokens": ["host/no-tokens.css"]}\n' > "$h121f1m/.factory/design/home/host.json"
printf '<svg aria-label="Close"></svg>\n' > "$h121f1m/mod/Icon.tsx"
ho="$(uig tokens "$h121f1m" --root "$h121f1m" --mode strict 2>&1)"; hrc=$?
[ "$hrc" = 2 ] && has "$ho" 'host/no-tokens.css' && has "$ho" '不存在'
ok "#121 F1 .factory/design/<模块>/host.json 声明的 host_tokens 缺失同样退 2 点名路径" $?

h121f2="$ug/h121_f2"; rm -rf "$h121f2"; mkdir -p "$h121f2/.factory" "$h121f2/mod"
printf '<svg aria-label="Close"></svg>\n' > "$h121f2/mod/Icon.tsx"
printf '{"mode": "host_exten"}\n' > "$h121f2/.factory/ui-host.json"
ho="$(uig tokens "$h121f2" --root "$h121f2" --mode strict 2>&1)"; hrc=$?
[ "$hrc" = 2 ] && has "$ho" 'host_exten' && has "$ho" 'greenfield' && has "$ho" 'host-extend'
ok "#121 F2 配置 mode 写错 host_exten 退 2 并列出合法值" $?
printf '{"mode": "host extend"}\n' > "$h121f2/.factory/ui-host.json"
ho="$(uig tokens "$h121f2" --root "$h121f2" --mode strict 2>&1)"; hrc=$?
[ "$hrc" = 2 ] && has "$ho" 'host extend' && has "$ho" 'greenfield' && has "$ho" 'host-extend'
ok "#121 F2 配置 mode 写错 host extend 退 2 并列出合法值" $?
printf '{"mode": "host-extend", "hostTokens": ["host/tokens.css"]}\n' > "$h121f2/.factory/ui-host.json"
ho="$(uig tokens "$h121f2" --root "$h121f2" --mode strict 2>&1)"; hrc=$?
[ "$hrc" = 2 ] && has "$ho" 'hostTokens' && has "$ho" 'host_tokens' && has "$ho" 'brand_allow' && has "$ho" 'mode'
ok "#121 F2 未知配置键 hostTokens 退 2 并列出合法键" $?

h121f3="$ug/h121_f3"; rm -rf "$h121f3"; mkdir -p "$h121f3/.factory" "$h121f3/host" "$h121f3/mod"
printf ':root { --app-control-h-md: 32px; }\n' > "$h121f3/host/tokens.css"
printf 'export const BrandLockup = () => <svg aria-label="Brand"></svg>;\n' > "$h121f3/host/BrandLockup.tsx"
printf '{"mode": "host-extend", "host_tokens": ["host/tokens.css"], "brand_allow": ["host/BrandLockup.tsx"]}\n' > "$h121f3/.factory/ui-host.json"
printf 'export const Logo = () => <svg viewBox="0 0 24 24"><path d="M0 0" /></svg>;\n' > "$h121f3/mod/Logo.tsx"
ho="$(uig tokens "$h121f3" --root "$h121f3" --mode strict 2>&1)"; hrc=$?
[ "$hrc" = 2 ] && has "$ho" 'hand-drawn-brand' && has "$ho" 'mod/Logo.tsx:1'
ok "#121 F3 文件名 Logo.tsx 内联 <svg> 无品牌属性也必拦退 2" $?
printf '{"mode": "host-extend", "host_tokens": ["host/tokens.css"], "brand_allow": ["host/BrandLockup.tsx", "mod/Logo.tsx"]}\n' > "$h121f3/.factory/ui-host.json"
ho="$(uig tokens "$h121f3" --root "$h121f3" --mode strict 2>&1)"; hrc=$?
[ "$hrc" = 0 ] && has "$ho" '通过' && ! has "$ho" 'hand-drawn-brand'
ok "#121 F3 品牌文件名文件列入 brand_allow 白名单放行退 0" $?
rm -f "$h121f3/mod/Logo.tsx"
printf '{"mode": "host-extend", "host_tokens": ["host/tokens.css"], "brand_allow": ["host/BrandLockup.tsx"]}\n' > "$h121f3/.factory/ui-host.json"
printf 'export const Icon = () => <svg viewBox="0 0 24 24"><path d="M0 0" /></svg>;\n' > "$h121f3/mod/Icon.tsx"
ho="$(uig tokens "$h121f3" --root "$h121f3" --mode strict 2>&1)"; hrc=$?
[ "$hrc" = 0 ] && has "$ho" '通过' && ! has "$ho" 'hand-drawn-brand'
ok "#121 F3 普通 Icon.tsx 无品牌字样内联 <svg> 不误拦退 0" $?
printf 'export const BrandMark = () => <svg viewBox="0 0 24 24"><path d="M0 0" /></svg>;\n' > "$h121f3/mod/Widget.tsx"
ho="$(uig tokens "$h121f3" --root "$h121f3" --mode strict 2>&1)"; hrc=$?
[ "$hrc" = 2 ] && has "$ho" 'hand-drawn-brand' && has "$ho" 'mod/Widget.tsx:1'
ok "#121 F3 组件名 BrandMark 命中品牌线索的内联 <svg> 也必拦退 2" $?

h121f4="$ug/h121_f4"; rm -rf "$h121f4"; mkdir -p "$h121f4/.factory" "$h121f4/host" "$h121f4/mod"
printf ':root { --app-control-h-md: 32px; }\n' > "$h121f4/host/tokens.css"
printf '{"mode": "host-extend", "host_tokens": ["host/tokens.css"], "brand_allow": ["host/BrandLockup.tsx"]}\n' > "$h121f4/.factory/ui-host.json"
printf '// <svg aria-label="Brand"></svg>\nconst u = "https://example.com/a";\n' > "$h121f4/mod/Header.tsx"
ho="$(uig tokens "$h121f4" --root "$h121f4" --mode strict 2>&1)"; hrc=$?
[ "$hrc" = 0 ] && has "$ho" '通过' && ! has "$ho" 'hand-drawn-brand'
ok "#121 F4 // 注释里的品牌 <svg> 不误报，https:// URL 不被误当注释" $?
printf 'const u = "https://example.com/a";\n<svg aria-label="Brand"></svg>\n' > "$h121f4/mod/Header.tsx"
ho="$(uig tokens "$h121f4" --root "$h121f4" --mode strict 2>&1)"; hrc=$?
[ "$hrc" = 2 ] && has "$ho" 'hand-drawn-brand' && has "$ho" 'mod/Header.tsx:2'
ok "#121 F4 真实未注释的品牌 <svg> 仍必拦退 2" $?

# #121 第二轮返工：F1 缺/空 host_tokens 与断链配置 fail-closed，F2 JSX 表达式的 > 不截断，F3 module_dirs 生效与校验，F4 显式空/null mode 退 2
h121r1="$ug/h121_r1"; rm -rf "$h121r1"; mkdir -p "$h121r1/.factory" "$h121r1/mod"
printf '<svg aria-label="Close"></svg>\n' > "$h121r1/mod/Icon.tsx"
printf '{"mode":"host-extend"}\n' > "$h121r1/.factory/ui-host.json"
ho="$(uig tokens "$h121r1" --root "$h121r1" --mode strict 2>&1)"; hrc=$?
[ "$hrc" = 2 ] && has "$ho" 'host_tokens' && has "$ho" '.factory/ui-host.json'
ok "#121 R1 F1 host-extend 缺 host_tokens 退 2，点名缺 host_tokens 与来源 .factory/ui-host.json" $?
printf '{"mode":"host-extend","host_tokens":[]}\n' > "$h121r1/.factory/ui-host.json"
ho="$(uig tokens "$h121r1" --root "$h121r1" --mode strict 2>&1)"; hrc=$?
[ "$hrc" = 2 ] && has "$ho" 'host_tokens' && has "$ho" '.factory/ui-host.json'
ok "#121 R1 F1 host_tokens 空列表 [] 退 2，点名缺 host_tokens 与配置来源" $?
printf '{"mode":"host-extend","host_tokens":""}\n' > "$h121r1/.factory/ui-host.json"
ho="$(uig tokens "$h121r1" --root "$h121r1" --mode strict 2>&1)"; hrc=$?
[ "$hrc" = 2 ] && has "$ho" 'host_tokens' && has "$ho" '.factory/ui-host.json'
ok "#121 R1 F1 host_tokens 空串退 2，点名缺 host_tokens 与配置来源" $?
h121r2="$ug/h121_r2"; rm -rf "$h121r2"; mkdir -p "$h121r2/.factory" "$h121r2/mod"
printf '2026-12-20 10:00\t home \t 定稿 \t abc1234 \t mode=host-extend\n' > "$h121r2/.factory/ui.tsv"
printf '<svg aria-label="Brand"></svg>\n' > "$h121r2/mod/Header.tsx"
ho="$(uig tokens "$h121r2" --root "$h121r2" --mode strict 2>&1)"; hrc=$?
[ "$hrc" = 2 ] && has "$ho" 'host_tokens' && has "$ho" '.factory/ui.tsv'
ok "#121 R1 F1 仅 .factory/ui.tsv 写 mode=host-extend 且无 host_tokens 退 2，点名来源 .factory/ui.tsv" $?
h121r3="$ug/h121_r3"; rm -rf "$h121r3"; mkdir -p "$h121r3/.factory" "$h121r3/mod"
ln -s missing-host.json "$h121r3/.factory/ui-host.json"
printf '<svg aria-label="Close"></svg>\n' > "$h121r3/mod/Icon.tsx"
ho="$(uig tokens "$h121r3" --root "$h121r3" --mode strict 2>&1)"; hrc=$?
[ "$hrc" = 2 ] && has "$ho" '.factory/ui-host.json' && has "$ho" '软链接'
ok "#121 R1 F1 .factory/ui-host.json 是断链软链接 fail-closed 退 2 并点名路径" $?
h121r3d="$ug/h121_r3d"; rm -rf "$h121r3d"; mkdir -p "$h121r3d/.factory/design/home" "$h121r3d/mod"
ln -s missing-host.json "$h121r3d/.factory/design/home/host.json"
printf '<svg aria-label="Close"></svg>\n' > "$h121r3d/mod/Icon.tsx"
ho="$(uig tokens "$h121r3d" --root "$h121r3d" --mode strict 2>&1)"; hrc=$?
[ "$hrc" = 2 ] && has "$ho" '.factory/design/home/host.json' && has "$ho" '软链接'
ok "#121 R1 F1 设计目录 host.json 是断链软链接 fail-closed 退 2 并点名路径" $?
h121r4="$ug/h121_r4"; rm -rf "$h121r4"; mkdir -p "$h121r4/mod"
ho="$(uig tokens "$h121r4" --root "$h121r4" --mode host-extend 2>&1)"; hrc=$?
[ "$hrc" = 2 ] && has "$ho" 'host_tokens' && has "$ho" '--mode host-extend'
ok "#121 R1 F1 命令行 --mode host-extend 未传 --host-tokens 退 2，点名缺 host_tokens 与命令行来源" $?
h121r5="$ug/h121_r5"; rm -rf "$h121r5"; mkdir -p "$h121r5/.factory" "$h121r5/host" "$h121r5/mod"
printf ':root { --app-x: 1px; }\n' > "$h121r5/host/tokens.css"
printf '{"mode":"host-extend","host_tokens":["host/tokens.css"]}\n' > "$h121r5/.factory/ui-host.json"
printf 'export const Header = () => <svg onClick={() => go()} aria-label="Brand Logo"><path d="M0 0" /></svg>;\n' > "$h121r5/mod/Header.tsx"
ho="$(uig tokens "$h121r5" --root "$h121r5" --mode strict 2>&1)"; hrc=$?
[ "$hrc" = 2 ] && has "$ho" 'hand-drawn-brand' && has "$ho" 'mod/Header.tsx:1'
ok "#121 R2 F2 单行 <svg onClick={() => go()} aria-label=\"Brand Logo\"> 不被 JSX 箭头截断，报 hand-drawn-brand 退 2" $?
printf 'export const Header = () => (\n  <svg\n    onClick={() => setOpen(value > 10 ? "big > small" : `a > b`)}\n    aria-label="Brand Logo"\n  >\n    <path d="M0 0" />\n  </svg>\n);\n' > "$h121r5/mod/Header.tsx"
ho="$(uig tokens "$h121r5" --root "$h121r5" --mode strict 2>&1)"; hrc=$?
[ "$hrc" = 2 ] && has "$ho" 'hand-drawn-brand' && has "$ho" 'mod/Header.tsx:2'
ok "#121 R2 F2 多行 JSX 箭头/比较符/引号表达式里的 > 不截断，后续 aria-label 品牌属性照常拦退 2" $?
printf 'export const Header = () => <svg onClick={() => go()}><path d="M0 0" /></svg>;\n' > "$h121r5/mod/Header.tsx"
ho="$(uig tokens "$h121r5" --root "$h121r5" --mode strict 2>&1)"; hrc=$?
[ "$hrc" = 0 ] && has "$ho" '通过' && ! has "$ho" 'hand-drawn-brand'
ok "#121 R2 F2 普通无品牌属性 <svg onClick={() => go()}><path/></svg> 不误报退 0" $?
h121r6="$ug/h121_r6"; rm -rf "$h121r6"; mkdir -p "$h121r6/.factory" "$h121r6/host" "$h121r6/mod-a" "$h121r6/other"
printf ':root { --app-control-h-md: 32px; }\n' > "$h121r6/host/tokens.css"
printf '{"mode":"host-extend","host_tokens":["host/tokens.css"],"module_dirs":["mod-a"]}\n' > "$h121r6/.factory/ui-host.json"
printf '<svg aria-label="Brand Logo"></svg>\n' > "$h121r6/other/Header.tsx"
printf ':root { --app-control-h-md: 36px; }\n' > "$h121r6/other/tokens.css"
printf '<svg aria-label="Close"></svg>\n' > "$h121r6/mod-a/Icon.tsx"
ho="$(uig tokens "$h121r6" --root "$h121r6" --mode strict 2>&1)"; hrc=$?
[ "$hrc" = 0 ] && has "$ho" '通过' && ! has "$ho" 'hand-drawn-brand' && ! has "$ho" 'host-token-override'
ok "#121 R3 F3 module_dirs:[mod-a] 只扫 mod-a，other/ 的品牌 SVG 与宿主令牌覆写均不扫退 0" $?
printf '<svg aria-label="Brand Logo"></svg>\n' > "$h121r6/mod-a/Header.tsx"
ho="$(uig tokens "$h121r6" --root "$h121r6" --mode strict 2>&1)"; hrc=$?
[ "$hrc" = 2 ] && has "$ho" 'hand-drawn-brand' && has "$ho" 'mod-a/Header.tsx:1' && ! has "$ho" 'other/Header.tsx'
ok "#121 R3 F3 module_dirs 列出的 mod-a 内品牌 SVG 照常拦退 2，不点名 other/" $?
printf '{"mode":"host-extend","host_tokens":["host/tokens.css"],"module_dirs":["mod-missing"]}\n' > "$h121r6/.factory/ui-host.json"
ho="$(uig tokens "$h121r6" --root "$h121r6" --mode strict 2>&1)"; hrc=$?
[ "$hrc" = 2 ] && has "$ho" 'module_dirs' && has "$ho" 'mod-missing' && has "$ho" '不存在'
ok "#121 R3 F3 module_dirs 含不存在路径退 2 并点名 module_dirs 与路径" $?
printf 'x\n' > "$h121r6/mod-a/notdir.txt"
printf '{"mode":"host-extend","host_tokens":["host/tokens.css"],"module_dirs":["mod-a/notdir.txt"]}\n' > "$h121r6/.factory/ui-host.json"
ho="$(uig tokens "$h121r6" --root "$h121r6" --mode strict 2>&1)"; hrc=$?
[ "$hrc" = 2 ] && has "$ho" 'module_dirs' && has "$ho" '不是目录'
ok "#121 R3 F3 module_dirs 指向非目录退 2" $?
printf '{"mode":"host-extend","host_tokens":["host/tokens.css"],"module_dirs":["../outside"]}\n' > "$h121r6/.factory/ui-host.json"
ho="$(uig tokens "$h121r6" --root "$h121r6" --mode strict 2>&1)"; hrc=$?
[ "$hrc" = 2 ] && has "$ho" 'module_dirs' && has "$ho" '越出项目根'
ok "#121 R3 F3 module_dirs 越出项目根退 2" $?
h121r7="$ug/h121_r7"; rm -rf "$h121r7"; mkdir -p "$h121r7/.factory" "$h121r7/host" "$h121r7/mod"
printf ':root { --app-x: 1px; }\n' > "$h121r7/host/tokens.css"
printf '{"mode":"","host_tokens":["host/tokens.css"]}\n' > "$h121r7/.factory/ui-host.json"
ho="$(uig tokens "$h121r7" --root "$h121r7" --mode strict 2>&1)"; hrc=$?
[ "$hrc" = 2 ] && has "$ho" 'mode' && has "$ho" 'greenfield' && has "$ho" 'host-extend' && has "$ho" '""'
ok "#121 R4 F4 显式 mode 空串退 2 并列出合法值 greenfield / host-extend" $?
printf '{"mode":null,"host_tokens":["host/tokens.css"]}\n' > "$h121r7/.factory/ui-host.json"
ho="$(uig tokens "$h121r7" --root "$h121r7" --mode strict 2>&1)"; hrc=$?
[ "$hrc" = 2 ] && has "$ho" 'mode' && has "$ho" 'null' && has "$ho" 'greenfield' && has "$ho" 'host-extend'
ok "#121 R4 F4 显式 mode null 退 2 并列出合法值 greenfield / host-extend" $?
printf '{"mode":123,"host_tokens":["host/tokens.css"]}\n' > "$h121r7/.factory/ui-host.json"
ho="$(uig tokens "$h121r7" --root "$h121r7" --mode strict 2>&1)"; hrc=$?
[ "$hrc" = 2 ] && has "$ho" 'mode' && has "$ho" 'greenfield' && has "$ho" 'host-extend'
ok "#121 R4 F4 显式 mode 非字符串类型退 2 并列出合法值" $?

# #121 第三轮返工：host_tokens 越出项目根（相对/绝对/外指软链接/命令行）与业务组件/模块内文件自豁免一律 fail-closed 退 2
h121x="$ug/h121_bound/proj"; rm -rf "$ug/h121_bound"; mkdir -p "$h121x/.factory" "$h121x/host" "$h121x/mod"
printf ':root { --app-control-h-md: 32px; }\n' > "$h121x/host/tokens.css"
printf ':root { --outside-secret: 1px; }\n' > "$ug/h121_bound/outside-tokens.css"
printf '{"mode":"host-extend","host_tokens":["../outside-tokens.css"]}\n' > "$h121x/.factory/ui-host.json"
ho="$(uig tokens "$h121x" --root "$h121x" --mode strict 2>&1)"; hrc=$?
[ "$hrc" = 2 ] && has "$ho" '../outside-tokens.css' && has "$ho" '越出项目根' && has "$ho" '.factory/ui-host.json'
ok "#121 X1 host_tokens ../outside-tokens.css 越出项目根 fail-closed 退 2，点名路径与配置来源" $?
printf '{"mode":"host-extend","host_tokens":["%s"]}\n' "$ug/h121_bound/outside-tokens.css" > "$h121x/.factory/ui-host.json"
ho="$(uig tokens "$h121x" --root "$h121x" --mode strict 2>&1)"; hrc=$?
[ "$hrc" = 2 ] && has "$ho" 'outside-tokens.css' && has "$ho" '越出项目根' && has "$ho" '.factory/ui-host.json'
ok "#121 X2 host_tokens 根外绝对路径越出项目根 fail-closed 退 2，点名路径与配置来源" $?
ln -s ../../outside-tokens.css "$h121x/host/escape.css"
printf '{"mode":"host-extend","host_tokens":["host/escape.css"]}\n' > "$h121x/.factory/ui-host.json"
ho="$(uig tokens "$h121x" --root "$h121x" --mode strict 2>&1)"; hrc=$?
[ "$hrc" = 2 ] && has "$ho" 'host/escape.css' && has "$ho" '越出项目根' && has "$ho" '.factory/ui-host.json'
ok "#121 X3 host_tokens 指向根外的软链接越出项目根 fail-closed 退 2，点名路径与配置来源" $?
printf '{"mode":"host-extend","host_tokens":["host/tokens.css"]}\n' > "$h121x/.factory/ui-host.json"
ho="$(uig tokens "$h121x" --root "$h121x" --host-tokens ../outside-tokens.css --mode strict 2>&1)"; hrc=$?
[ "$hrc" = 2 ] && has "$ho" '../outside-tokens.css' && has "$ho" '越出项目根' && has "$ho" '命令行 --host-tokens'
ok "#121 X4 命令行 --host-tokens ../outside-tokens.css 越出项目根 fail-closed 退 2，点名路径与命令行来源" $?
printf 'export const Header = () => <svg aria-label="Brand"></svg>;\n' > "$h121x/mod/Header.tsx"
printf '{"mode":"host-extend","host_tokens":["mod/Header.tsx"]}\n' > "$h121x/.factory/ui-host.json"
ho="$(uig tokens "$h121x" --root "$h121x" --mode strict 2>&1)"; hrc=$?
[ "$hrc" = 2 ] && has "$ho" 'mod/Header.tsx' && has "$ho" '仅支持样式表文件' && has "$ho" '.factory/ui-host.json'
ok "#121 X5 业务组件 mod/Header.tsx 写进 host_tokens 借自豁免退 2，点名路径与仅支持样式表文件" $?
printf '{"mode":"host-extend","host_tokens":["host/tokens.css"]}\n' > "$h121x/.factory/ui-host.json"
ho="$(uig tokens "$h121x" --root "$h121x" --host-tokens mod/Header.tsx --mode strict 2>&1)"; hrc=$?
[ "$hrc" = 2 ] && has "$ho" 'mod/Header.tsx' && has "$ho" '仅支持样式表文件' && has "$ho" '命令行 --host-tokens'
ok "#121 X6 命令行 --host-tokens mod/Header.tsx 非样式表文件退 2，点名路径与来源" $?
rm -f "$h121x/mod/Header.tsx"
printf ':root { --app-control-h-md: 36px; }\n' > "$h121x/mod/tokens.css"
printf '{"mode":"host-extend","host_tokens":["mod/tokens.css"],"module_dirs":["mod"]}\n' > "$h121x/.factory/ui-host.json"
ho="$(uig tokens "$h121x" --root "$h121x" --mode strict 2>&1)"; hrc=$?
[ "$hrc" = 2 ] && has "$ho" 'mod/tokens.css' && has "$ho" 'module_dirs' && has "$ho" '不能冒充宿主基线' && has "$ho" '.factory/ui-host.json'
ok "#121 X7 module_dirs:[mod] 时 host_tokens mod/tokens.css 位于 module_dirs 内不能冒充宿主基线，退 2 点名路径" $?
printf ':root { --mod-card-gap: 12px; }\n' > "$h121x/mod/tokens.css"
printf '{"mode":"host-extend","host_tokens":["host/tokens.css"],"module_dirs":["mod"]}\n' > "$h121x/.factory/ui-host.json"
ho="$(uig tokens "$h121x" --root "$h121x" --mode strict 2>&1)"; hrc=$?
[ "$hrc" = 0 ] && has "$ho" '通过'
ok "#121 X8 合法宿主样式表 host/tokens.css（根内、样式表扩展名、不在 module_dirs 内）继续退 0 通过" $?
rm -rf "$ug/h121_bound"
