// Input: SVG DOM 容器与工位数组. Output: 纯函数 render(p) 绘图工具集与可销毁滚动驱动器. Pos: 官网 8 工位机械线稿动效内核
export const NS = 'http://www.w3.org/2000/svg';

export const clamp = (v, a = 0, b = 1) => (v < a ? a : v > b ? b : v);
export const seg = (t, a, b) => clamp((t - a) / (b - a));
export const lerp = (a, b, p) => a + (b - a) * p;
export const eio = (p) => (p < 0.5 ? 2 * p * p : 1 - Math.pow(-2 * p + 2, 2) / 2);
export const eo3 = (p) => 1 - Math.pow(1 - p, 3);

export function el(tag, attrs, parent) {
  const n = document.createElementNS(NS, tag);
  if (attrs) {
    for (const [k, v] of Object.entries(attrs)) n.setAttribute(k, String(v));
  }
  if (parent) parent.appendChild(n);
  return n;
}

export function txt(content, attrs, parent) {
  const n = el('text', attrs, parent);
  n.textContent = content;
  return n;
}

export function along(pts, p) {
  const lens = [];
  let tot = 0;
  for (let i = 0; i < pts.length - 1; i++) {
    const d = Math.hypot(pts[i + 1][0] - pts[i][0], pts[i + 1][1] - pts[i][1]);
    lens.push(d);
    tot += d;
  }
  let target = clamp(p) * tot;
  for (let i = 0; i < lens.length; i++) {
    if (target <= lens[i] || i === lens.length - 1) {
      const u = lens[i] ? target / lens[i] : 0;
      return [
        pts[i][0] + (pts[i + 1][0] - pts[i][0]) * u,
        pts[i][1] + (pts[i + 1][1] - pts[i][1]) * u,
      ];
    }
    target -= lens[i];
  }
  return pts[pts.length - 1];
}

export function setupSheet(svg, prefix, dwgCode) {
  const defs = el('defs', {}, svg);
  const mkArr = (suffix, colorVar) => {
    const m = el('marker', {
      id: `${prefix}-${suffix}`,
      viewBox: '0 0 8 8',
      refX: 7,
      refY: 4,
      markerWidth: 6.5,
      markerHeight: 6.5,
      orient: 'auto-start-reverse',
    }, defs);
    el('path', { d: 'M0,1 L7,4 L0,7 Z', fill: `var(${colorVar})` }, m);
  };
  mkArr('ink', '--ink');
  mkArr('mut', '--muted');
  mkArr('o', '--orange');
  mkArr('g', '--green');
  mkArr('r', '--red');

  const pat = el('pattern', {
    id: `${prefix}-hatch`,
    width: 8,
    height: 8,
    patternUnits: 'userSpaceOnUse',
    patternTransform: 'rotate(45)',
  }, defs);
  el('line', { x1: 0, y1: 0, x2: 0, y2: 8, stroke: 'var(--guide)', 'stroke-width': 1.1 }, pat);

  // Outer blueprint frame + corner fiducials + footer datum
  el('rect', { x: 14, y: 14, width: 692, height: 432, rx: 10, class: 'dw-frame' }, svg);
  el('line', { x1: 14, y1: 48, x2: 706, y2: 48, class: 'dw-guide' }, svg);
  el('line', { x1: 14, y1: 416, x2: 706, y2: 416, class: 'dw-guide' }, svg);
  el('line', { x1: 28, y1: 232, x2: 692, y2: 232, class: 'dw-cl', opacity: '0.55' }, svg);

  txt(dwgCode, { x: 28, y: 35, class: 'dw-lbl' }, svg);
  txt('SCALE 1:1  ·  ORTHOGRAPHIC', { x: 692, y: 35, 'text-anchor': 'end', class: 'dw-mut' }, svg);
  txt('AGENT FACTORY  ·  DWG AF-012', { x: 28, y: 435, class: 'dw-mut' }, svg);

  return {
    arr: (k) => `url(#${prefix}-${k})`,
    hatch: `url(#${prefix}-hatch)`,
  };
}

export function drawLine(node) {
  node.setAttribute('pathLength', '1');
  node.style.strokeDasharray = '1 2';
  node.style.strokeDashoffset = '1';
  return node;
}

export function setDraw(node, p) {
  const u = eo3(clamp(p));
  node.style.strokeDashoffset = String(1 - u);
  node.style.opacity = u > 0.01 ? '1' : '0';
}

export function setFade(node, p, maxOp = 1) {
  node.style.opacity = String(clamp(p) * maxOp);
}

export function addDimH(svg, kit, x1, x2, y, label) {
  const g = el('g', {}, svg);
  el('line', { x1, y1: y - 7, x2: x1, y2: y + 10, class: 'dw-ext' }, g);
  el('line', { x1: x2, y1: y - 7, x2: x2, y2: y + 10, class: 'dw-ext' }, g);
  el('line', {
    x1: x1 + 3, y1: y, x2: x2 - 3, y2: y,
    class: 'dw-dim', 'marker-start': kit.arr('mut'), 'marker-end': kit.arr('mut'),
  }, g);
  const mx = (x1 + x2) / 2;
  const w = Math.max(66, label.length * 6.8 + 14);
  el('rect', { x: mx - w / 2, y: y - 9, width: w, height: 17, fill: 'var(--bg)' }, g);
  txt(label, { x: mx, y: y + 3.5, 'text-anchor': 'middle', class: 'dw-mut' }, g);
  return g;
}

export function createScrollDriver(entries, opts = {}) {
  const reduced = window.matchMedia && window.matchMedia('(prefers-reduced-motion: reduce)').matches;
  const onGlobalProgress = opts.onGlobalProgress || (() => {});
  const onActiveChange = opts.onActiveChange || (() => {});
  let rafId = 0;
  let replayTimers = new Map();
  let lastActive = -1;

  const setStationProgress = (entry, p) => {
    const clamped = clamp(p);
    entry.progress = clamped;
    entry.render(clamped);
    if (entry.pctEl) entry.pctEl.textContent = `${Math.round(clamped * 100)}%`;
  };

  if (reduced) {
    entries.forEach((e) => setStationProgress(e, 1));
    onGlobalProgress(1);
    return {
      replay(entry) { setStationProgress(entry, 1); },
      destroy() {},
    };
  }

  const update = () => {
    rafId = 0;
    const vh = window.innerHeight || 800;
    const docH = Math.max(1, document.documentElement.scrollHeight - vh);
    const sy = window.scrollY || window.pageYOffset || 0;
    onGlobalProgress(clamp(sy / docH));

    let bestIdx = 0;
    let bestDist = Infinity;
    entries.forEach((entry, idx) => {
      const rect = entry.section.getBoundingClientRect();
      const centerDist = Math.abs((rect.top + rect.height * 0.42) - vh * 0.48);
      if (centerDist < bestDist) {
        bestDist = centerDist;
        bestIdx = idx;
      }
      if (replayTimers.has(entry.id)) return;
      // Smoothly map section traversal across viewport -> [0.15, 1.0] (Hero starts lively at 0.35+)
      const startY = vh * 0.88;
      const endY = vh * 0.16;
      const raw = (startY - rect.top) / (startY - endY + rect.height * 0.22);
      const floor = idx === 0 && sy < 40 ? 0.42 : 0.08;
      setStationProgress(entry, clamp(Math.max(floor, raw), 0, 1));
    });

    if (bestIdx !== lastActive) {
      lastActive = bestIdx;
      onActiveChange(bestIdx);
    }
  };

  const schedule = () => {
    if (!rafId) rafId = window.requestAnimationFrame(update);
  };

  const replay = (entry) => {
    if (replayTimers.has(entry.id)) {
      window.cancelAnimationFrame(replayTimers.get(entry.id));
      replayTimers.delete(entry.id);
    }
    const t0 = performance.now();
    const dur = 3200;
    const step = (now) => {
      const u = clamp((now - t0) / dur);
      setStationProgress(entry, u);
      if (u < 1) {
        replayTimers.set(entry.id, window.requestAnimationFrame(step));
      } else {
        replayTimers.delete(entry.id);
      }
    };
    replayTimers.set(entry.id, window.requestAnimationFrame(step));
  };

  window.addEventListener('scroll', schedule, { passive: true });
  window.addEventListener('resize', schedule, { passive: true });
  // Initial subtle intro animation for Station 00 on page load
  replay(entries[0]);
  schedule();

  return {
    replay,
    destroy() {
      window.removeEventListener('scroll', schedule);
      window.removeEventListener('resize', schedule);
      if (rafId) window.cancelAnimationFrame(rafId);
      replayTimers.forEach((id) => window.cancelAnimationFrame(id));
      replayTimers.clear();
    },
  };
}
