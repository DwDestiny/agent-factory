// 量页面里的毛病：在页面里执行，返回接口第 10 节那种数组，一条是
//   {"page","state","width","kind","selector","text","box":[x,y,w,h],"detail","level":"卡点|改善"}
// kind 只有 overlap、clipped、contrast、misaligned、overflow-x、tap-size、broken-img、placeholder（console 不归这里）。用法：uiMeasure({page, state, width})，
// width 不写取窗口宽；width 不超过 480 才量点击区域。只读页面，不改它。
// 什么算卡点：字被切掉又没有省略号（看错）、一大块被盖住（办不成）、对比度不到 2（看不清）、整页横向溢出、破图、lorem ipsum/[object Object] 漏出。TODO/FIXME 和 undefined/NaN 只按改善提醒交终审，其余算改善。
//
// 认得出的“故意叠放”（都不报）：
//   弹层   dialog、role=dialog/alertdialog/tooltip/menu/listbox、aria-modal：它和里面的东西，跟外面的互不相报；被它盖住的不报
//   粘顶栏 position 是 fixed/sticky 的：只放过文档位置在它上面的（滚到它下面去的）；排在它后面还叠着，照报
//   角标   绝对定位、面积不超过所在那块的四分之一：盖住可点元素的框不报；压到字的笔画照报
//   字上的色块 文字所在那一块里面的子元素（色块、角标）写了定位、压到字：照报；没写定位的画在字下面，不算挡
//   头像堆 同一个父元素下、标签和类完全一样、都不超过 64px 的兄弟互相叠
//   装饰   没背景、不是图片图形的元素不算遮挡；data-measure="ignore" 里的整块不量
// 对不齐只比同一父元素下、标签和类完全一样的兄弟；背景是渐变或图片的，对比度标“没法量”，不瞎报。
(function (root) {
  const TAP = 24, TINY = 64, EPS = 1;
  const REPLACE = { IMG: 1, SVG: 1, VIDEO: 1, CANVAS: 1, PICTURE: 1, HR: 1 };
  const TOP = { dialog: 1, alertdialog: 1, tooltip: 1, menu: 1, listbox: 1 };
  const SKIP = { SCRIPT: 1, STYLE: 1, TEMPLATE: 1, NOSCRIPT: 1, HEAD: 1 };
  const PH_SKIP = { CODE: 1, PRE: 1, KBD: 1, SAMP: 1, SCRIPT: 1, STYLE: 1, TEMPLATE: 1, NOSCRIPT: 1, HEAD: 1 };
  const attr = (el, n) => (el.getAttribute ? el.getAttribute(n) : null);
  const tag = (el) => String(el.tagName || "").toUpperCase();
  const r1 = (v) => Math.round(v * 10) / 10;
  const area = (b) => b[2] * b[3];
  const inter = (a, b) => {
    const x = Math.max(a[0], b[0]), y = Math.max(a[1], b[1]);
    const w = Math.min(a[0] + a[2], b[0] + b[2]) - x, h = Math.min(a[1] + a[3], b[1] + b[3]) - y;
    return w > 0 && h > 0 ? [x, y, w, h] : null;
  };

  function selector(el) {
    const parts = [];
    for (let e = el; e && tag(e) && tag(e) !== "HTML" && parts.length < 3; e = e.parentNode) {
      const cls = (attr(e, "class") || "").trim().split(/\s+/).filter(Boolean);
      let s = tag(e).toLowerCase() + (attr(e, "id") ? "#" + attr(e, "id") : "") + (cls.length ? "." + cls.join(".") : "");
      const sib = e.parentNode ? [].filter.call(e.parentNode.childNodes || [], (n) => tag(n) === tag(e)) : [e];
      if (sib.length > 1) s += ":nth-of-type(" + (sib.indexOf(e) + 1) + ")";
      parts.unshift(s);
      if (attr(e, "id")) break;
    }
    return parts.length ? parts.join(" > ") : tag(el).toLowerCase();   // 文档根这些没有路径的，写标签
  }

  function color(str) {   // rgb()/rgba() 认得出；别的写法（oklch、color() 函数）返回 null
    const m = /^rgba?\(\s*([\d.]+)\s*,\s*([\d.]+)\s*,\s*([\d.]+)\s*(?:,\s*([\d.]+)\s*)?\)$/.exec(String(str || "").trim());
    return m ? [+m[1] / 255, +m[2] / 255, +m[3] / 255, m[4] === undefined ? 1 : +m[4]] : null;
  }
  const lum = (c) => 0.2126 * c[0] + 0.7152 * c[1] + 0.0722 * c[2];
  const lin = (v) => (v <= 0.03928 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4));
  const over = (top, bottom) => [0, 1, 2].map((i) => top[i] * top[3] + bottom[i] * (1 - top[3]));
  const hex = (c) => "#" + c.map((v) => Math.round(Math.min(1, Math.max(0, v)) * 255).toString(16).padStart(2, "0")).join("");
  function ratio(fg, bg) {
    const a = lum(fg.map(lin)), b = lum(bg.map(lin));
    return (Math.max(a, b) + 0.05) / (Math.min(a, b) + 0.05);
  }

  function measure(opt) {
    opt = opt || {};
    const doc = opt.document || (typeof document !== "undefined" ? document : null);
    const view = opt.view || (typeof window !== "undefined" ? window : null);
    if (!doc || !doc.body || !view) return [];
    const page = opt.page || "", state = opt.state || "";
    const width = opt.width === undefined ? view.innerWidth : opt.width;
    const narrow = +width > 0 && +width <= 480;
    const out = [];
    const push = (kind, el, box, detail, level, text) => out.push({ page, state, width, kind, selector: selector(el), text: text || "", box, detail, level });
    const cs = (el) => view.getComputedStyle(el);
    const box = (el) => { const r = el.getBoundingClientRect(); return [r1(r.left), r1(r.top), r1(r.width), r1(r.height)]; };
    const num = (v, d) => { const f = parseFloat(v); return f >= 0 ? f : d; };

    // 1. 走一遍页面，记下每个元素的框、算好的样式；看不见的、script 这些、data-measure="ignore" 里的都跳过
    const els = [], texts = [], phTexts = [];
    (function walk(node, ignored, noPh) {
      for (const n of node.childNodes || []) {
        if (n.nodeType === 3) {
          if (/\S/.test(n.data || "")) {
            texts.push({ node: n, parent: node });
            if (!noPh) phTexts.push({ node: n, parent: node });   // 占位残渣只看可见正文，跳过代码块与 aria-hidden 里
          }
          continue;
        }
        if (n.nodeType !== 1 || SKIP[tag(n)]) continue;
        const ig = ignored || attr(n, "data-measure") === "ignore";
        const s = cs(n), r = n.getBoundingClientRect();
        if (ig || s.display === "none" || s.visibility === "hidden" || num(s.opacity, 1) < 0.05 || r.width < 1 || r.height < 1) continue;
        els.push({ el: n, s, b: [r1(r.left), r1(r.top), r1(r.width), r1(r.height)] });
        walk(n, ig, noPh || !!PH_SKIP[tag(n)] || attr(n, "aria-hidden") === "true");
      }
    })(doc.body, false, !!PH_SKIP[tag(doc.body)] || attr(doc.body, "aria-hidden") === "true");
    const byEl = new Map(els.map((e) => [e.el, e]));
    const related = (a, b) => { const a0 = a; for (; a; a = a.parentNode) if (a === b) return true; for (; b; b = b.parentNode) if (b === a0) return true; return false; };
    const isClick = (el) => { const t = tag(el); return (t === "A" && el.hasAttribute("href")) || t === "BUTTON" || t === "INPUT" || t === "SELECT" || t === "TEXTAREA" || t === "LABEL" || t === "SUMMARY"
      || attr(el, "role") === "button" || el.hasAttribute("onclick") || (el.hasAttribute("tabindex") && attr(el, "tabindex") !== "-1"); };
    const topRoot = (el) => { for (let e = el; e && e.nodeType === 1; e = e.parentNode) if (tag(e) === "DIALOG" || TOP[attr(e, "role")] || attr(e, "aria-modal") === "true") return e; return null; };
    const inBar = (el) => { for (let e = el; e && e.nodeType === 1; e = e.parentNode) if (cs(e).position === "fixed" || cs(e).position === "sticky") return e; return null; };
    const sig = (el) => tag(el) + "|" + (attr(el, "class") || "").trim().split(/\s+/).sort().join(" ");
    const textOf = (el) => (el.textContent || "").replace(/\s+/g, " ").trim().slice(0, 40);

    // 2. 文字一行一个框（量截断和遮挡都用它）
    const range = doc.createRange ? doc.createRange() : null;
    const lines = [];
    for (const t of texts) {
      if (!byEl.has(t.parent)) continue;
      let rects = [];
      if (range) { range.selectNodeContents(t.node); rects = Array.from(range.getClientRects ? range.getClientRects() : []).filter((r) => r.width > 0 && r.height > 0); }
      lines.push({ parent: t.parent, text: t.node.data.replace(/\s+/g, " ").trim(), rects: rects.map((r) => [r1(r.left), r1(r.top), r1(r.width), r1(r.height)]) });
    }

    // 3. 整页横向溢出：只看文档根，局部横向滚动的不算
    const de = doc.documentElement;
    if (de && de.scrollWidth > de.clientWidth + EPS) push("overflow-x", de, [0, 0, r1(de.clientWidth), r1(view.innerHeight || 0)], "整页横向多出 " + r1(de.scrollWidth - de.clientWidth) + "px", "卡点");

    // 3b. 破图：要有真实 src/srcset 且已经加载完但 naturalWidth 是 0。没赋源的节点、还没触发的懒加载图、首屏外 native lazy 都不报
    const LAZY_DATA = ["data-src", "data-lazy-src", "data-original", "data-srcset"];
    for (const e of els) {
      if (tag(e.el) === "IMG" && e.el.complete === true && e.el.naturalWidth === 0) {
        const src = String(attr(e.el, "src") || "").trim(), srcset = String(attr(e.el, "srcset") || "").trim();
        if (!src && !srcset) continue;
        // 埋点像素（渲染出来宽高都不超过 2px）和整张落在视口左边、上边、右边外面的藏图（left:-9999px 这类）：不是给人看的正文图，404 了也不报。纵向还在下面的破图照报
        if (e.b[2] <= 2 && e.b[3] <= 2) continue;
        if (e.b[0] + e.b[2] <= 0 || e.b[1] + e.b[3] <= 0 || ((view.innerWidth || 0) > 0 && e.b[0] >= view.innerWidth)) continue;
        const outside = e.b[1] >= (view.innerHeight || 0) || e.b[1] + e.b[3] <= 0;
        const customLazy = LAZY_DATA.some((n) => attr(e.el, n) !== null);
        const lazyWaiting = customLazy && (!src || /^data:/i.test(src) || outside);
        const nativeWaiting = String(attr(e.el, "loading") || "").toLowerCase() === "lazy" && outside;
        if (lazyWaiting || nativeWaiting) continue;
        push("broken-img", e.el, e.b, "图片加载失败：已经加载完（complete=true）但 naturalWidth 为 0", "卡点", attr(e.el, "alt") || textOf(e.el));
      }
    }

    // 3c. 占位残渣分层：lorem ipsum/[object Object] 是 100% 客观漏出算卡点；TODO/FIXME 带冒号和说明、undefined/NaN 孤立渲染值或键值末尾可能是真实文案，算改善提醒
    const PH_HARD = [
      [/\blorem\s+ipsum\b/i, "lorem ipsum"],
      [/\[object Object\]/, "[object Object]"],
    ];
    const PH_SOFT = [
      [/(?:^|[\s(（\[【])(?:TODO|FIXME)\s*[:：]\s*\S/, "TODO/FIXME"],
    ];
    const PH_SOLO = /^(?:undefined|NaN)(?:\s*(?:%|px|元|条|个|次|ms|s))?$/;
    const PH_TAIL = /(?:[:：=]\s*)(?:undefined|NaN)(?:\s*(?:%|px|元|条|个|次|ms|s))?$/;
    for (const t of phTexts) {
      const raw = t.node.data || "";
      const par = t.parent;
      const hard = PH_HARD.filter((p) => p[0].test(raw));
      const soft = PH_SOFT.filter((p) => p[0].test(raw));
      const trimmed = raw.trim();
      if (PH_SOLO.test(trimmed) || PH_TAIL.test(trimmed)) soft.push([null, "undefined/NaN"]);
      const hit = hard.concat(soft);
      if (!hit.length) continue;
      push("placeholder", par, byEl.has(par) ? byEl.get(par).b : box(par), "占位残渣：" + hit.map((p) => p[1]).join("、"), hard.length ? "卡点" : "改善", raw.replace(/\s+/g, " ").trim().slice(0, 40));
    }

    // 4. 文字被截断：横着或竖着伸出了最近一个会裁的祖先的内框；有省略号的、要滚动才看得到的另标
    const scroll = (v) => v === "auto" || v === "scroll", clipSeen = new Set();
    for (const L of lines) {
      if (!L.rects.length) continue;
      const u = L.rects.reduce((a, r) => [Math.min(a[0], r[0]), Math.min(a[1], r[1]), Math.max(a[2], r[0] + r[2]), Math.max(a[3], r[1] + r[3])], [Infinity, Infinity, -Infinity, -Infinity]);   // 左、上、右、下；不给起点的话第一行按“宽、高”当成了右、下，三行起又把左、上加了两遍
      for (let a = L.parent; a && a.nodeType === 1 && a !== de; a = a.parentNode) {
        const s = cs(a), ox = s.overflowX, oy = s.overflowY, ar = a.getBoundingClientRect();
        if (ox === "visible" && oy === "visible") continue;
        const inner = [ar.left + num(s.borderLeftWidth, 0), ar.top + num(s.borderTopWidth, 0), ar.width - num(s.borderLeftWidth, 0) - num(s.borderRightWidth, 0), ar.height - num(s.borderTopWidth, 0) - num(s.borderBottomWidth, 0)];
        if (ox !== "visible" && (u[2] > inner[0] + inner[2] + EPS || u[0] < inner[0] - EPS)) {
          const cut = Math.max(u[2] - inner[0] - inner[2], inner[0] - u[0]);
          if (cut > 1.5 && cut / (u[2] - u[0]) > 0.03) {
            if (scroll(ox)) { if (!clipSeen.has(a)) { clipSeen.add(a); push("clipped", a, box(a), "这块要横向滚动才看得到，里面的字有一截在框外", "改善", textOf(a)); } }
            else { const ell = s.textOverflow === "ellipsis"; push("clipped", L.parent, box(L.parent), "横向截断 " + r1(cut) + "px，" + (ell ? "有省略号" : "没有省略号"), ell ? "改善" : "卡点", L.text); }
          }
          break;
        }
        if (oy !== "visible" && (u[3] > inner[1] + inner[3] + EPS || u[1] < inner[1] - EPS)) {
          const cut = Math.max(u[3] - inner[1] - inner[3], inner[1] - u[1]);
          if (cut > 1.5 && cut / (u[3] - u[1]) > 0.15) {
            const clamp = String(s.webkitLineClamp || "none") !== "none";
            if (scroll(oy)) { if (!clipSeen.has(a)) { clipSeen.add(a); push("clipped", a, box(a), "这块要竖向滚动才看得到，里面的字有一截在框外", "改善", textOf(a)); } }
            else push("clipped", L.parent, box(L.parent), "竖向截断 " + r1(cut) + "px，" + (clamp ? "多行截断，有省略号" : "没有省略号"), clamp ? "改善" : "卡点", L.text);
          }
          break;
        }
      }
    }
    for (const e of els) {   // 输入框里的字放不下：光标移过去看得到，算改善
      if ((tag(e.el) === "INPUT" || tag(e.el) === "TEXTAREA") && e.el.scrollWidth > e.el.clientWidth + EPS)
        push("clipped", e.el, e.b, "输入框里的字被截断，放不下", "改善", textOf(e.el));
    }

    // 5. 对比度（WCAG）：字色对实际背景。背景一层层往上找，半透明的叠起来算；路上碰到渐变、图片就“没法量”
    const vague = new Map();
    for (const L of lines) {
      if (!L.rects.length) continue;
      const p = L.parent, s = cs(p), fg = color(s.color), pb = byEl.get(p).b;
      let op = 1;
      for (let a = p; a && a.nodeType === 1; a = a.parentNode) op *= num(cs(a).opacity, 1);
      if (!fg || fg[3] * op < 0.05 || pb[2] * pb[3] < 4) continue;
      let disabled = false;
      for (let a = p, i = 0; a && i < 3 && !disabled; a = a.parentNode, i++) disabled = a.hasAttribute && (a.hasAttribute("disabled") || attr(a, "aria-disabled") === "true");
      if (disabled) continue;   // 禁用状态的字 WCAG 不要求
      const stack = [];
      let src = null;
      for (let a = p; a && a.nodeType === 1; a = a.parentNode) {
        const st = cs(a), bg = color(st.backgroundColor);
        if (st.backgroundImage && st.backgroundImage !== "none") { src = a; break; }
        if (bg && bg[3] > 0) { stack.push(bg); if (bg[3] >= 0.999) break; }
      }
      if (src) { vague.set(src, (vague.get(src) || 0) + 1); continue; }
      let bg = [1, 1, 1];
      for (const c of stack.slice().reverse()) bg = over(c, bg);
      const ink = over([fg[0], fg[1], fg[2], fg[3] * op], bg), r = ratio(ink, bg);
      const size = num(s.fontSize, 16), big = size >= 24 || (size >= 18.66 && num(s.fontWeight, 400) >= 700), need = big ? 3 : 4.5;
      if (r < need) push("contrast", p, pb, "对比度 " + r.toFixed(1) + "（" + hex(ink) + " 对 " + hex(bg) + "），" + (big ? "大字要 3" : "要 4.5"), r < 2 ? "卡点" : "改善", L.text);
    }
    for (const [src, n] of vague) push("contrast", src, byEl.get(src).b, "没法量：背景是渐变或图片，上面 " + n + " 处文字的对比度量不了，要人看", "改善", textOf(src));

    // 6. 同一排兄弟：顶边、高度、圆角。只比标签和类完全一样的；同一排 = 竖向重叠过半、横着不叠
    for (const { el: par } of els) {
      const kid = els.filter((e) => e.el.parentNode === par && e.s.position !== "absolute" && e.s.position !== "fixed" && e.s.display !== "inline" && e.s.cssFloat === "none");
      const rows = [];
      for (const k of kid) {
        const row = rows.find((R) => R.every((o) => Math.min(o.b[1] + o.b[3], k.b[1] + k.b[3]) - Math.max(o.b[1], k.b[1]) >= 0.5 * Math.min(o.b[3], k.b[3])
          && Math.min(o.b[0] + o.b[2], k.b[0] + k.b[2]) - Math.max(o.b[0], k.b[0]) <= 0));
        if (row) row.push(k); else rows.push([k]);
      }
      for (const R of rows) {
        const groups = new Map();
        for (const k of R) groups.set(sig(k.el), (groups.get(sig(k.el)) || []).concat(k));
        for (const G of groups.values()) {
          if (G.length < 2) continue;
          const hs = G.map((g) => g.b[3]).sort((a, b) => a - b), common = hs[Math.floor(hs.length / 2)], base = cs(par).alignItems === "baseline";   // 基线对齐的一排，高度本来就不一样
          for (const g of G) if (!base && Math.abs(g.b[3] - common) > 2) push("misaligned", g.el, g.b, "同一排的 " + G.length + " 个兄弟高度不一样：这个 " + r1(g.b[3]) + "px，中间的大约 " + r1(common) + "px", "改善", textOf(g.el));
          const rad = (g) => [g.s.borderTopLeftRadius, g.s.borderTopRightRadius, g.s.borderBottomRightRadius, g.s.borderBottomLeftRadius].map((v) => num(v, 0)).join();
          if (G.every((g) => area(g.b) >= 400)) for (const g of G) if (rad(g) !== rad(G[0])) push("misaligned", g.el, g.b, "同一排的兄弟圆角不一样：" + g.s.borderTopLeftRadius + "，第一个是 " + G[0].s.borderTopLeftRadius, "改善", textOf(g.el));
          if (!base) {
            const same = G.filter((g) => Math.abs(g.b[3] - common) <= 1), top = Math.min(...same.map((g) => g.b[1]));
            for (const g of same) if (same.length >= 2 && g.b[1] > top + 2) push("misaligned", g.el, g.b, "同一排一样高的兄弟顶边不齐：这个顶在 " + r1(g.b[1]) + "px，最高的在 " + r1(top) + "px", "改善", textOf(g.el));
          }
        }
      }
    }

    // 7. 遮挡：可点元素和文字，被别的元素压住多少。遮挡的有：有背景的、图片图形、别的可点元素、别的元素的文字
    // 文字矩形先按会裁剪的祖先裁成实际看得见的部分再算遮挡；第 4 步截断检测照旧用 lines 里未裁切的原始矩形
    // 裁剪沿 CSS 包含块链逐级向上，不是无条件走 parentNode：absolute 跳过 static 祖先，fixed 只认建立 fixed 包含块的祖先；横竖两轴独立裁
    const CLIP_OVERFLOW = { hidden: 1, clip: 1, scroll: 1, auto: 1 };
    const posOf = (s) => String(s.position || "").toLowerCase();
    const establishesCB = (s) => {
      if (String(s.transform || "none") !== "none") return true;
      if (String(s.perspective || "none") !== "none") return true;
      if (String(s.filter || "none") !== "none") return true;
      const bf = s.backdropFilter || s.webkitBackdropFilter;
      if (bf && String(bf) !== "none") return true;
      const solo = (v) => { const t = String(v == null ? "" : v).trim().toLowerCase(); return t !== "" && t !== "none"; };
      if (solo(s.translate) || solo(s.rotate) || solo(s.scale)) return true;
      const contain = String(s.contain || "").toLowerCase().split(/\s+/);
      if (contain.some((v) => v === "paint" || v === "layout" || v === "strict" || v === "content")) return true;
      const will = String(s.willChange || "").toLowerCase().split(/[\s,]+/);
      if (will.some((v) => v === "transform" || v === "perspective" || v === "filter" || v === "backdrop-filter" || v === "translate" || v === "rotate" || v === "scale")) return true;
      return false;
    };
    const clipBy = (el, b) => {
      const s = cs(el), ox = String(s.overflowX || "").toLowerCase(), oy = String(s.overflowY || "").toLowerCase();
      const cx = !!CLIP_OVERFLOW[ox], cy = !!CLIP_OVERFLOW[oy];
      if (!cx && !cy) return b;
      const ar = el.getBoundingClientRect();
      let x = b[0], y = b[1], w = b[2], h = b[3];
      if (cx) { const l = Math.max(x, ar.left), rr = Math.min(x + w, ar.left + ar.width); x = l; w = rr - l; }
      if (cy) { const t = Math.max(y, ar.top), bb = Math.min(y + h, ar.top + ar.height); y = t; h = bb - t; }
      if (w <= 0 || h <= 0) return null;
      return [x, y, w, h];
    };
    const visibleRect = (el, r, selfClip) => {
      let b = r, cur = el;
      while (cur && cur.nodeType === 1) {
        if (selfClip || cur !== el) {
          b = clipBy(cur, b);
          if (!b) return null;
        }
        const p = posOf(cs(cur));
        if (p === "absolute") {
          let a = cur.parentNode;
          for (; a && a.nodeType === 1; a = a.parentNode) {
            const as = cs(a);
            if (posOf(as) !== "static" || establishesCB(as)) break;
          }
          cur = a && a.nodeType === 1 ? a : null;
        } else if (p === "fixed") {
          let a = cur.parentNode;
          for (; a && a.nodeType === 1; a = a.parentNode) if (establishesCB(cs(a))) break;
          cur = a && a.nodeType === 1 ? a : null;
        } else {
          cur = cur.parentNode && cur.parentNode.nodeType === 1 ? cur.parentNode : null;
        }
      }
      return b;
    };
    const click = els.filter((e) => isClick(e.el));
    const painted = new Set(els.filter((e) => REPLACE[tag(e.el)] || (color(e.s.backgroundColor) || [0, 0, 0, 0])[3] >= 0.3).map((e) => e.el));
    const occ = [], subj = [];
    for (const e of els) if (painted.has(e.el)) {
      const vr = visibleRect(e.el, e.b, false);
      if (vr) occ.push({ el: e.el, b: vr, kind: "paint" });
    }
    for (const e of click) {
      const vr = visibleRect(e.el, e.b, false);
      if (!vr) continue;
      occ.push({ el: e.el, b: vr, kind: "link" });
      subj.push({ el: e.el, b: vr, kind: "link", text: textOf(e.el) });
    }
    for (const L of lines) if (L.rects.length) for (const r of L.rects) {
      const vr = visibleRect(L.parent, r, true);
      if (!vr) continue;
      occ.push({ el: L.parent, b: vr, kind: "text" });
      subj.push({ el: L.parent, b: vr, kind: "text", text: L.text });
    }
    const sib = (x, ref) => { for (let a = x; a && a.nodeType === 1 && a !== ref; a = a.parentNode) if (a.parentNode === ref.parentNode) return a; return null; };   // ref 自己不算它自己的兄弟：色块是 ref 里面的子元素时，往上走会碰上 ref 本身
    const inside = (a, b) => { for (let e = a.parentNode; e; e = e.parentNode) if (e === b) return true; return false; };
    const seen = new Set(), eids = new Map();   // 去重键里不能直接拼 DOM 节点：拼出来都是 [object HTMLDivElement]，同标签的第二处真遮挡会被当成报过
    const eid = (el) => { if (!eids.has(el)) eids.set(el, eids.size + 1); return eids.get(el); };
    const numericZ = (v) => {
      const t = String(v == null ? "" : v).trim();
      return /^-?(?:\d+|\d*\.\d+)$/.test(t) ? parseFloat(t) : null;
    };
    const scCache = new Map();
    const isStackCtx = (el) => {
      if (!el || el.nodeType !== 1) return false;
      if (el === de || !el.parentNode || el.parentNode.nodeType !== 1) return true;
      const s = cs(el);
      if (posOf(s) !== "static" && numericZ(s.zIndex) !== null) return true;
      if (num(s.opacity, 1) < 1) return true;
      if (String(s.transform || "none") !== "none") return true;
      if (String(s.filter || "none") !== "none") return true;
      const bf = s.backdropFilter || s.webkitBackdropFilter;
      if (bf && String(bf) !== "none") return true;
      if (String(s.perspective || "none") !== "none") return true;
      if (String(s.isolation || "none").toLowerCase() === "isolate") return true;
      const contain = String(s.contain || "").toLowerCase().split(/\s+/);
      if (contain.some((v) => v === "paint" || v === "layout" || v === "strict" || v === "content")) return true;
      return false;
    };
    const scStack = (el) => {
      if (scCache.has(el)) return scCache.get(el);
      const st = [];
      for (let e = el; e && e.nodeType === 1; e = e.parentNode) if (isStackCtx(e)) st.unshift(e);
      scCache.set(el, st);
      return st;
    };
    const nodeOrder = new Map(els.map((e, i) => [e.el, i]));
    const before = (a, b, xa, xb) => {
      if (a === b) return false;
      if (a && b && typeof a.compareDocumentPosition === "function") {
        const p = a.compareDocumentPosition(b);
        if (p & 4) return true;
        if (p & 2) return false;
      }
      const ia = nodeOrder.has(a) ? nodeOrder.get(a) : nodeOrder.get(xa);
      const ib = nodeOrder.has(b) ? nodeOrder.get(b) : nodeOrder.get(xb);
      return ia !== undefined && ib !== undefined && ia < ib;
    };
    const paintEntry = (el, c, st, k) => {
      let b = st.length > k ? st[k] : null;
      if (!b) {
        const path = [];
        for (let e = el; e && e !== c; e = e.parentNode) path.push(e);
        path.reverse();
        for (const e of path) {
          const s = cs(e);
          if (posOf(s) !== "static" || (s.cssFloat && String(s.cssFloat) !== "none")) { b = e; break; }
        }
      }
      if (!b) b = el;
      const s = cs(b), pos = posOf(s), nz = numericZ(s.zIndex);
      let layer, level = 0;
      if (pos !== "static" && nz !== null && nz < 0) { layer = 0; level = nz; }
      else if (pos !== "static" && nz !== null && nz > 0) { layer = 5; level = nz; }
      else if (isStackCtx(b) || pos !== "static") { layer = 4; level = 0; }
      else if (s.cssFloat && String(s.cssFloat) !== "none") { layer = 2; level = 0; }
      else {
        const d = String(s.display || "").toLowerCase();
        layer = d.indexOf("inline") === 0 ? 3 : 1;
        level = 0;
      }
      return { el: b, layer, level };
    };
    const paintsBehind = (xEl, sEl) => {
      const xs = scStack(xEl), ss = scStack(sEl);
      let k = 0;
      while (k < xs.length && k < ss.length && xs[k] === ss[k]) k++;
      let c = k > 0 ? xs[k - 1] : null;
      if (!c) for (let e = xEl; e; e = e.parentNode) if (e.nodeType === 1 && (e === de || !e.parentNode || e.parentNode.nodeType !== 1)) { c = e; break; }
      const xp = paintEntry(xEl, c, xs, k), sp = paintEntry(sEl, c, ss, k);
      if (xp.layer !== sp.layer) return xp.layer < sp.layer;
      if ((xp.layer === 0 || xp.layer === 5) && xp.level !== sp.level) return xp.level < sp.level;
      return before(xp.el, sp.el, xEl, sEl);   // 同一层里按文档序：都没定位的文档流块，后画的在上面（底部栏盖住前面溢出来的卡片）
    };
    const svgShape = { PATH: 1, RECT: 1, CIRCLE: 1, ELLIPSE: 1, POLYGON: 1, POLYLINE: 1, LINE: 1, TEXT: 1, TSPAN: 1, USE: 1, IMAGE: 1 };
    const collectShapes = (el) => {
      const list = [];
      const walk = (node) => {
        for (const n of node.childNodes || []) {
          if (n.nodeType !== 1) continue;
          if (svgShape[tag(n)]) list.push(n);
          walk(n);
        }
      };
      walk(el);
      return list;
    };
    const svgPaintOf = (sh, root, props) => {   // fill、stroke 是继承的属性：自己没有就往上找，找到 svg 根为止
      for (let e = sh; e && e.nodeType === 1; e = e.parentNode) {
        const s = cs(e);
        for (const p of props) if (s[p] !== undefined && s[p] !== null && String(s[p]) !== "") return s[p];
        if (e === root) break;
      }
      return null;
    };
    const svgFillOf = (sh, root) => svgPaintOf(sh, root, ["fill", "fillColor"]);
    const svgStrokeOf = (sh, root) => svgPaintOf(sh, root, ["stroke"]);
    const strokeWidthOf = (s) => { const w = parseFloat(s.strokeWidth); return isNaN(w) ? 0 : w; };
    const solidFill = (v) => {
      const t = String(v == null ? "" : v).trim().toLowerCase();
      if (!t || t === "none" || t === "transparent") return false;
      const c = color(t);
      return c ? c[3] >= 0.3 : true;
    };
    const decorativeSvg = (svg, I) => {
      const s = cs(svg), bg = color(s.backgroundColor);
      if (!bg || bg[3] >= 0.3) return false;
      if (String(s.pointerEvents || "").toLowerCase() !== "none") return false;
      let hidden = false;
      for (let e = svg; e && e.nodeType === 1; e = e.parentNode) if (attr(e, "aria-hidden") === "true") { hidden = true; break; }
      if (!hidden) return false;
      let shapes = [];
      if (typeof svg.querySelectorAll === "function") {
        try { shapes = Array.from(svg.querySelectorAll("path,rect,circle,ellipse,polygon,polyline,line,text,tspan,use,image")); } catch (e) { shapes = []; }
      }
      if (!shapes.length) shapes = collectShapes(svg);
      for (const sh of shapes) {
        const ss = cs(sh), filled = solidFill(svgFillOf(sh, svg)), sw = strokeWidthOf(ss), thick = solidFill(svgStrokeOf(sh, svg)) && !(parseFloat(ss.strokeOpacity) < 0.3) && sw >= 8;
        if (!filled && !thick) continue;   // 实心填充、实色粗描边（8px 起）压上来才算盖住；1–3px 的细线框还是装饰
        const op = parseFloat(filled ? ss.fillOpacity : ss.strokeOpacity);
        if (!isNaN(op) && op < 0.3) continue;
        if (typeof sh.getBoundingClientRect !== "function") return false;
        const br = sh.getBoundingClientRect(), pad = thick ? sw / 2 : 0;   // 描边有一半画在图形框外面：一条横线自身高是 0，粗描边照样压得住东西
        const r = [br.left - pad, br.top - pad, br.width + 2 * pad, br.height + 2 * pad];
        if (r[2] > 0 && r[3] > 0 && inter(r, I)) return false;
      }
      return true;
    };
    for (const S of subj) {
      const sb = byEl.get(S.el).b;
      for (const X of occ) {
        // 自己盖自己（背景是祖先的、里面的小块）不算。文字被所在那一块里面的子元素压住，子元素写了定位的才是真挡：色块、角标写在字后面；
        // 没写定位的子元素画在字下面，看不见挡。可点元素里面的照旧不算（卡里的缩略图、铺底的块）
        if (X.el === S.el || related(X.el, S.el) && !(S.kind === "text" && inside(X.el, S.el) && byEl.get(X.el).s.position !== "static")) continue;
        const I = inter(S.b, X.b);
        if (!I || I[2] <= 3 || I[3] <= 3) continue;
        if (X.kind !== "text" && paintsBehind(X.el, S.el)) continue;
        if (X.kind === "paint" && tag(X.el) === "SVG" && decorativeSvg(X.el, I)) continue;
        const f = area(I) / Math.max(area(S.b), 0.01), xs = byEl.get(X.el).s, abs = xs.position === "absolute" || xs.position === "fixed";
        if (X.kind === "link" && !(abs && f >= 0.5)) continue;   // 可点元素要绝对定位、盖住一大半才算挡（整块可点的透明链接压住按钮那种）
        if (X.kind === "link" && S.kind === "text" && !painted.has(X.el) && f < 0.5) continue;
        if (topRoot(X.el) !== topRoot(S.el)) continue;   // 一边在弹层里、一边在外面的，互不相报
        if (X.kind === "paint" && abs && S.kind === "link") {   // 角标：绝对定位、不超过所在那块的四分之一，盖的是可点元素的框
          let host = X.el.parentNode;
          while (host && cs(host).position === "static") host = host.parentNode;
          if (!host || X.b[2] <= 96 && X.b[3] <= 40 && area(X.b) <= 0.25 * area(box(host))) continue;
        }
        if (X.kind === "paint") {   // 头像堆：同一父元素下、标签和类一样、都小；小圆点细线也不算
          const Y = sib(X.el, S.el);
          if (Y && sig(Y) === sig(S.el) && area(box(Y)) <= TINY * TINY && area(sb) <= TINY * TINY) continue;
          if (area(X.b) < 9) continue;
        }
        const bar = inBar(X.el);
        if (bar && S.el.getBoundingClientRect().top + (view.scrollY || 0) < bar.getBoundingClientRect().top + (view.scrollY || 0) - EPS) continue;   // 滚到粘顶栏下面去的
        if (f < 0.15) continue;
        const key = eid(S.el) + "|" + eid(X.el) + "|" + X.kind + "|" + S.kind;
        if (seen.has(key)) continue;
        seen.add(key);
        push("overlap", S.el, S.b, "被 " + selector(X.el) + " 盖住 " + Math.round(f * 100) + "%" + (X.kind === "text" ? "（两处文字叠在一起）" : ""), (S.kind === "text" ? f >= 0.3 : f >= 0.5) ? "卡点" : "改善", S.text);
      }
    }

    // 8. 点击区域太小：只在窄屏量。链接在句子里的、四下离别的可点元素够远的（WCAG 2.5.8 的例外）不报
    if (narrow) {
      for (const c of click) {
        let R = c.b;
        for (let a = c.el.parentNode; a && a.nodeType === 1; a = a.parentNode) if (isClick(a) && byEl.has(a) && area(byEl.get(a).b) > area(R)) { R = byEl.get(a).b; break; }
        const w = R[2], h = R[3];
        if (Math.min(w, h) >= TAP) continue;
        if (tag(c.el) === "A" && c.s.display === "inline" && texts.some((t) => t.parent === c.el.parentNode)) continue;
        const fat = [R[0] - (TAP - w) / 2, R[1] - (TAP - h) / 2, TAP, TAP];
        if (!click.some((o) => o !== c && !related(o.el, c.el) && inter(fat, o.b))) continue;
        push("tap-size", c.el, R, w + "×" + h + "，不到 " + TAP, Math.min(w, h) < 16 ? "卡点" : "改善", textOf(c.el));
      }
    }
    return out.sort((a, b) => a.box[1] - b.box[1] || a.box[0] - b.box[0] || (a.kind < b.kind ? -1 : 1));
  }

  root.uiMeasure = measure;
  if (typeof module !== "undefined" && module.exports) module.exports = measure;
})(typeof globalThis !== "undefined" ? globalThis : this);
