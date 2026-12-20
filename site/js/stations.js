// Input: SVG 容器与工位 ID. Output: 8 个精密机械线稿工位（S00–S07）的纯函数 render(p) 构造器. Pos: site/ 机械流水线核心视觉
import {
  el, txt, clamp, seg, lerp, eio, eo3, along,
  setupSheet, drawLine, setDraw, setFade, addDimH,
} from './motion-engine.js';

function gearPath(cx, cy, rOuter, rInner, teeth) {
  let d = '';
  const step = (Math.PI * 2) / teeth;
  for (let i = 0; i < teeth; i++) {
    const a0 = i * step;
    const a1 = a0 + step * 0.22;
    const a2 = a0 + step * 0.45;
    const a3 = a0 + step * 0.72;
    const pts = [
      [cx + rInner * Math.cos(a0), cy + rInner * Math.sin(a0)],
      [cx + rOuter * Math.cos(a1), cy + rOuter * Math.sin(a1)],
      [cx + rOuter * Math.cos(a2), cy + rOuter * Math.sin(a2)],
      [cx + rInner * Math.cos(a3), cy + rInner * Math.sin(a3)],
    ];
    pts.forEach(([x, y], j) => {
      d += (i === 0 && j === 0 ? 'M' : 'L') + x.toFixed(1) + ',' + y.toFixed(1) + ' ';
    });
  }
  return d + 'Z';
}

/* ── STATION 00: Feed Hopper & Intake Shutter ── */
function buildS00(svg) {
  const kit = setupSheet(svg, 's0', 'ST-00  ·  FEED HOPPER & GOAL INTAKE');
  addDimH(svg, kit, 86, 266, 86, 'HOPPER W=180');
  addDimH(svg, kit, 310, 624, 86, 'CONVEYOR L=314');

  // Hopper body & hatch chute
  el('path', { d: 'M98,128 L254,128 L220,214 L132,214 Z', fill: kit.hatch, stroke: 'var(--ink)', 'stroke-width': 1.8 }, svg);
  el('rect', { x: 132, y: 214, width: 88, height: 84, rx: 6, class: 'dw-obj' }, svg);
  txt('INTAKE', { x: 176, y: 252, 'text-anchor': 'middle', class: 'dw-lbl' }, svg);
  txt('GOAL.MD', { x: 176, y: 270, 'text-anchor': 'middle', class: 'dw-mut' }, svg);

  // Sliding mechanical shutter gate
  const shutter = el('rect', { x: 136, y: 204, width: 80, height: 10, rx: 2, class: 'dw-badge-o' }, svg);

  // Rotating drive gear
  const gearG = el('g', { transform: 'translate(274,316)' }, svg);
  el('path', { d: gearPath(0, 0, 26, 20, 10), class: 'dw-obj' }, gearG);
  el('circle', { cx: 0, cy: 0, r: 7, class: 'dw-badge-o' }, gearG);

  // Outbound conveyor rail & sensor arch
  const rail = drawLine(el('path', { d: 'M220,256 L618,256', class: 'dw-pipe-o', 'marker-end': kit.arr('o') }, svg));
  el('rect', { x: 356, y: 196, width: 132, height: 118, rx: 10, class: 'dw-obj' }, svg);
  el('rect', { x: 372, y: 212, width: 100, height: 26, rx: 5, class: 'dw-badge-o' }, svg);
  txt('LEAD BRIEF', { x: 422, y: 229, 'text-anchor': 'middle', class: 'dw-o-txt' }, svg);
  txt('SCOPE + EXIT', { x: 422, y: 266, 'text-anchor': 'middle', class: 'dw-mut' }, svg);
  txt('NO DIRECT EDIT', { x: 422, y: 286, 'text-anchor': 'middle', class: 'dw-mut' }, svg);

  // Exit port box
  el('rect', { x: 540, y: 224, width: 92, height: 64, rx: 8, class: 'dw-obj' }, svg);
  const readyTag = el('rect', { x: 552, y: 242, width: 68, height: 26, rx: 5, class: 'dw-badge-g' }, svg);
  const readyTxt = txt('QUEUED ✓', { x: 586, y: 259, 'text-anchor': 'middle', class: 'dw-g-txt' }, svg);

  // Moving Requirement Packet dropping into hopper then riding rail
  const pkt = el('g', {}, svg);
  el('rect', { x: -48, y: -18, width: 96, height: 36, rx: 6, class: 'dw-badge-o' }, pkt);
  txt('1 PROMPT', { x: 0, y: 4, 'text-anchor': 'middle', class: 'dw-o-txt' }, pkt);

  const statusTxt = txt('GATE: SEALED', { x: 692, y: 435, 'text-anchor': 'end', class: 'dw-o-txt' }, svg);

  return (p) => {
    setDraw(rail, seg(p, 0.05, 0.55));
    const open = eio(seg(p, 0.12, 0.36));
    shutter.setAttribute('transform', `translate(${(open * 48).toFixed(1)}, 0)`);
    gearG.setAttribute('transform', `translate(274,316) rotate(${(p * 240).toFixed(1)})`);
    const pt = along([[176, 108], [176, 256], [422, 256], [586, 256]], eio(seg(p, 0.08, 0.88)));
    pkt.setAttribute('transform', `translate(${pt[0].toFixed(1)}, ${pt[1].toFixed(1)})`);
    const q = seg(p, 0.78, 0.96);
    setFade(readyTag, q);
    setFade(readyTxt, q);
    statusTxt.textContent = p > 0.82 ? 'GATE: OPEN  ·  DISPATCH READY' : `FEED STROKE: ${Math.round(p * 100)}%`;
  };
}

/* ── STATION 01: Blueprint DAG Splitter ── */
function buildS01(svg) {
  const kit = setupSheet(svg, 's1', 'ST-01  ·  PLAN & ZERO-OVERLAP DAG SPLIT');
  addDimH(svg, kit, 56, 210, 86, 'HARD GATE');
  addDimH(svg, kit, 290, 650, 86, '3 PARALLEL RAILS · 0 OVERLAP');

  // Left Hard-Gate Box
  el('rect', { x: 54, y: 158, width: 158, height: 152, rx: 10, class: 'dw-obj' }, svg);
  el('rect', { x: 68, y: 174, width: 130, height: 28, rx: 5, class: 'dw-badge-o' }, svg);
  txt('FAC SPLIT GATE', { x: 133, y: 192, 'text-anchor': 'middle', class: 'dw-o-txt' }, svg);
  txt('MAX 600 LOC', { x: 133, y: 230, 'text-anchor': 'middle', class: 'dw-lbl' }, svg);
  txt('MAX 10 SCOPES', { x: 133, y: 252, 'text-anchor': 'middle', class: 'dw-lbl' }, svg);
  const zeroBadge = el('rect', { x: 76, y: 270, width: 114, height: 24, rx: 4, class: 'dw-badge-g' }, svg);
  const zeroTxt = txt('0 CONFLICT ✓', { x: 133, y: 286, 'text-anchor': 'middle', class: 'dw-g-txt' }, svg);

  // 3 Manifold Pipes fanning out
  const lanes = [
    { y: 146, code: 'WT-01', scope: 'api/routes.py', loc: '210 LOC' },
    { y: 234, code: 'WT-02', scope: 'ui/panel.tsx', loc: '280 LOC' },
    { y: 322, code: 'WT-03', scope: 'tests/e2e.py', loc: '165 LOC' },
  ];
  const pipes = [];
  const cards = [];
  lanes.forEach((ln) => {
    const d = `M212,234 L268,234 L268,${ln.y} L342,${ln.y}`;
    pipes.push(drawLine(el('path', { d, class: 'dw-pipe', 'marker-end': kit.arr('ink') }, svg)));
    const g = el('g', {}, svg);
    el('rect', { x: 348, y: ln.y - 30, width: 298, height: 60, rx: 8, class: 'dw-obj' }, g);
    el('rect', { x: 360, y: ln.y - 16, width: 58, height: 32, rx: 5, class: 'dw-badge-o' }, g);
    txt(ln.code, { x: 389, y: ln.y + 4, 'text-anchor': 'middle', class: 'dw-o-txt' }, g);
    txt(ln.scope, { x: 432, y: ln.y - 4, class: 'dw-lbl' }, g);
    txt(`ISOLATED WORKTREE · ${ln.loc}`, { x: 432, y: ln.y + 14, class: 'dw-mut' }, g);
    el('circle', { cx: 628, cy: ln.y, r: 5, fill: 'var(--green)' }, g);
    cards.push(g);
  });

  // Animated vertical drafting cursor sweeping across cards
  const ruler = el('line', { x1: 348, y1: 108, x2: 348, y2: 374, stroke: 'var(--orange)', 'stroke-width': 1.5, 'stroke-dasharray': '5 4' }, svg);
  const speedTxt = txt('WAVE SPEEDUP: 3.0×', { x: 692, y: 435, 'text-anchor': 'end', class: 'dw-g-txt' }, svg);

  return (p) => {
    lanes.forEach((_, i) => {
      setDraw(pipes[i], seg(p, 0.08 + i * 0.1, 0.5 + i * 0.1));
      const cp = eo3(seg(p, 0.25 + i * 0.12, 0.72 + i * 0.08));
      cards[i].setAttribute('transform', `translate(${lerp(28, 0, cp).toFixed(1)}, 0)`);
      setFade(cards[i], cp);
    });
    const rx = lerp(348, 646, eio(seg(p, 0.3, 0.92)));
    ruler.setAttribute('x1', rx.toFixed(1));
    ruler.setAttribute('x2', rx.toFixed(1));
    setFade(ruler, p > 0.28 && p < 0.98 ? 1 : 0);
    const ok = seg(p, 0.7, 0.95);
    setFade(zeroBadge, ok);
    setFade(zeroTxt, ok);
    setFade(speedTxt, ok);
  };
}

/* ── STATION 02: Multi-Bay Parallel Arms + Design Team Freeze ── */
function buildS02(svg) {
  const kit = setupSheet(svg, 's2', 'ST-02  ·  PARALLEL WORKTREES & DUAL-TRACK UI');

  // Top Design Team Freeze Jig
  el('rect', { x: 44, y: 66, width: 632, height: 64, rx: 8, class: 'dw-sub' }, svg);
  el('rect', { x: 58, y: 80, width: 158, height: 36, rx: 6, class: 'dw-badge-g' }, svg);
  txt('DESIGN FREEZE JIG', { x: 137, y: 102, 'text-anchor': 'middle', class: 'dw-g-txt' }, svg);
  txt('TOKENS.JSON  ·  STATES.MD  ·  GOLDEN SPEC', { x: 234, y: 95, class: 'dw-lbl' }, svg);
  txt('STRONGEST LEAD MODEL LOCKS UI CONTRACT BEFORE BUILD', { x: 234, y: 112, class: 'dw-mut' }, svg);
  const lockPin = el('circle', { cx: 652, cy: 98, r: 7, fill: 'var(--green)' }, svg);

  // 3 Parallel Worktree Bays with true 2-link articulated mechanical arms
  const bays = [
    { x: 48,  label: 'BAY 01 · ENGINE A', sub: 'WT-01', phase: 0.0 },
    { x: 266, label: 'BAY 02 · ENGINE B', sub: 'WT-02', phase: 0.33 },
    { x: 484, label: 'BAY 03 · AUTO-ROUTE', sub: 'WT-03', phase: 0.66 },
  ];
  const arms = [];
  const bars = [];
  bays.forEach((b) => {
    el('rect', { x: b.x, y: 154, width: 190, height: 236, rx: 10, class: 'dw-obj' }, svg);
    el('line', { x1: b.x, y1: 186, x2: b.x + 190, y2: 186, class: 'dw-guide' }, svg);
    txt(b.label, { x: b.x + 12, y: 174, class: 'dw-lbl' }, svg);
    // Workpiece block on lower table
    el('rect', { x: b.x + 26, y: 312, width: 138, height: 34, rx: 5, fill: kit.hatch, stroke: 'var(--ink)', 'stroke-width': 1.4 }, svg);
    txt(b.sub, { x: b.x + 95, y: 333, 'text-anchor': 'middle', class: 'dw-lbl' }, svg);
    // Progress rail
    el('rect', { x: b.x + 20, y: 362, width: 150, height: 8, rx: 4, class: 'dw-sub' }, svg);
    const bar = el('rect', { x: b.x + 20, y: 362, width: 0, height: 8, rx: 4, fill: 'var(--orange)' }, svg);
    bars.push(bar);

    // Pivot shoulder at top center of bay
    const sx = b.x + 95, sy = 204;
    el('circle', { cx: sx, cy: sy, r: 7, class: 'dw-obj' }, svg);
    const link1 = el('line', { x1: sx, y1: sy, x2: sx, y2: sy + 52, class: 'dw-pipe' }, svg);
    const link2 = el('line', { x1: sx, y1: sy + 52, x2: sx, y2: sy + 98, class: 'dw-pipe-o' }, svg);
    const elbow = el('circle', { cx: sx, cy: sy + 52, r: 5, class: 'dw-obj' }, svg);
    const tip = el('circle', { cx: sx, cy: sy + 98, r: 4.5, fill: 'var(--orange)' }, svg);
    arms.push({ sx, sy, link1, link2, elbow, tip, phase: b.phase });
  });

  const footTxt = txt('LEAD QUOTA: 7%  ·  3 WORKERS ACTIVE', { x: 692, y: 435, 'text-anchor': 'end', class: 'dw-o-txt' }, svg);

  return (p) => {
    setFade(lockPin, seg(p, 0.05, 0.25));
    arms.forEach((a, i) => {
      const sweep = Math.sin((p * 2.2 + a.phase) * Math.PI);
      const t1 = Math.PI / 2 + sweep * 0.42;
      const t2 = Math.PI / 2 - sweep * 0.36;
      const ex = a.sx + 52 * Math.cos(t1);
      const ey = a.sy + 52 * Math.sin(t1);
      const tx = ex + 48 * Math.cos(t2);
      const ty = ey + 48 * Math.sin(t2);
      a.link1.setAttribute('x2', ex.toFixed(1));
      a.link1.setAttribute('y2', ey.toFixed(1));
      a.elbow.setAttribute('cx', ex.toFixed(1));
      a.elbow.setAttribute('cy', ey.toFixed(1));
      a.link2.setAttribute('x1', ex.toFixed(1));
      a.link2.setAttribute('y1', ey.toFixed(1));
      a.link2.setAttribute('x2', tx.toFixed(1));
      a.link2.setAttribute('y2', ty.toFixed(1));
      a.tip.setAttribute('cx', tx.toFixed(1));
      a.tip.setAttribute('cy', ty.toFixed(1));
      const fillW = lerp(18, 150, eo3(seg(p, 0.05 + i * 0.06, 0.92)));
      bars[i].setAttribute('width', fillW.toFixed(1));
      bars[i].setAttribute('fill', fillW > 142 ? 'var(--green)' : 'var(--orange)');
    });
    footTxt.textContent = p > 0.88 ? '3 WORKTREES COMMITTED  ·  READY FOR QA' : `PARALLEL BUILD: ${Math.round(p * 100)}%`;
  };
}

/* ── STATION 03: Independent Cross-Model QA Gantry & Red Rework Loop ── */
function buildS03(svg) {
  const kit = setupSheet(svg, 's3', 'ST-03  ·  CROSS-MODEL QA CALIPER & REWORK RAIL');
  addDimH(svg, kit, 232, 476, 86, 'QA GANTRY · DIFFERENT MODEL');

  // Main rail in -> gantry -> green exit
  el('line', { x1: 42, y1: 214, x2: 244, y2: 214, class: 'dw-pipe', 'marker-end': kit.arr('ink') }, svg);
  const greenOut = drawLine(el('line', { x1: 472, y1: 214, x2: 666, y2: 214, class: 'dw-pipe-g', 'marker-end': kit.arr('g') }, svg));

  // QA Gantry frame
  el('rect', { x: 248, y: 122, width: 220, height: 184, rx: 12, class: 'dw-obj' }, svg);
  txt('INDEPENDENT QA', { x: 358, y: 146, 'text-anchor': 'middle', class: 'dw-lbl' }, svg);

  // Moving Vernier Caliper Jaws (upper & lower)
  const jawTop = el('path', { d: 'M304,160 L412,160 L412,174 L304,174 Z', class: 'dw-badge-o' }, svg);
  const jawBot = el('path', { d: 'M304,254 L412,254 L412,268 L304,268 Z', class: 'dw-badge-o' }, svg);
  const laserBeam = el('line', { x1: 358, y1: 174, x2: 358, y2: 254, stroke: 'var(--orange)', 'stroke-width': 2 }, svg);

  // Diverter Baffle at right side of gantry
  const baffle = el('line', { x1: 468, y1: 214, x2: 506, y2: 214, stroke: 'var(--red)', 'stroke-width': 3.5, 'stroke-linecap': 'round' }, svg);

  // Red Rework Return Loop (bottom unobstructed corridor)
  const reworkPts = [[468, 214], [520, 278], [520, 366], [122, 366], [122, 214], [248, 214]];
  const reworkPath = drawLine(el('path', {
    d: 'M468,214 L520,278 L520,366 L122,366 L122,214',
    class: 'dw-pipe-r', 'marker-end': kit.arr('r'),
  }, svg));
  const reworkPill = el('g', {}, svg);
  el('rect', { x: 234, y: 350, width: 176, height: 30, rx: 6, class: 'dw-badge-r' }, reworkPill);
  txt('AUTO REWORK LOOP', { x: 322, y: 369, 'text-anchor': 'middle', class: 'dw-r-txt' }, reworkPill);

  // Verdict badge right
  const passBadge = el('g', {}, svg);
  el('rect', { x: 544, y: 158, width: 134, height: 34, rx: 6, class: 'dw-badge-g' }, passBadge);
  txt('VERIFIED ✓', { x: 611, y: 179, 'text-anchor': 'middle', class: 'dw-g-txt' }, passBadge);

  // Moving workpiece packet
  const pkt = el('g', {}, svg);
  const pktBox = el('rect', { x: -34, y: -16, width: 68, height: 32, rx: 5, class: 'dw-badge-o' }, pkt);
  const pktTxt = txt('DIFF', { x: 0, y: 4, 'text-anchor': 'middle', class: 'dw-o-txt' }, pkt);

  const statusTxt = txt('INSPECTING...', { x: 692, y: 435, 'text-anchor': 'end', class: 'dw-mut' }, svg);

  return (p) => {
    // Phase 1 (0..0.30): enter gantry -> detect defect
    // Phase 2 (0.30..0.68): red baffle swings down, rides rework rail back
    // Phase 3 (0.68..1.00): re-enters gantry -> VERIFIED green -> exits right
    let pos = [100, 214];
    let mode = 'inspect';
    if (p < 0.30) {
      pos = along([[74, 214], [358, 214]], eio(seg(p, 0.0, 0.28)));
      mode = p > 0.22 ? 'reject' : 'inspect';
    } else if (p < 0.68) {
      pos = along([[358, 214], [468, 214], [520, 278], [520, 366], [122, 366], [122, 214], [358, 214]], eio(seg(p, 0.30, 0.68)));
      mode = 'reject';
    } else {
      pos = along([[358, 214], [612, 214]], eio(seg(p, 0.76, 0.98)));
      mode = 'pass';
    }
    pkt.setAttribute('transform', `translate(${pos[0].toFixed(1)}, ${pos[1].toFixed(1)})`);

    // Caliper clamp motion
    const clampIn = (p > 0.16 && p < 0.32) || (p > 0.66 && p < 0.80) ? 16 : 0;
    jawTop.setAttribute('transform', `translate(0, ${clampIn})`);
    jawBot.setAttribute('transform', `translate(0, ${-clampIn})`);

    const divAngle = mode === 'reject' ? 42 : 0;
    baffle.setAttribute('transform', `rotate(${divAngle} 468 214)`);
    setDraw(reworkPath, seg(p, 0.24, 0.56));
    setFade(reworkPill, seg(p, 0.32, 0.48));
    setDraw(greenOut, seg(p, 0.72, 0.94));
    setFade(passBadge, seg(p, 0.78, 0.94));

    if (mode === 'reject') {
      pktBox.setAttribute('class', 'dw-badge-r');
      pktTxt.setAttribute('class', 'dw-r-txt');
      pktTxt.textContent = 'FIX R2';
      laserBeam.setAttribute('stroke', 'var(--red)');
      statusTxt.setAttribute('class', 'dw-r-txt');
      statusTxt.textContent = 'GATE: INTERCEPTED → AUTO REWORK';
    } else if (mode === 'pass') {
      pktBox.setAttribute('class', 'dw-badge-g');
      pktTxt.setAttribute('class', 'dw-g-txt');
      pktTxt.textContent = 'PASS ✓';
      laserBeam.setAttribute('stroke', 'var(--green)');
      statusTxt.setAttribute('class', 'dw-g-txt');
      statusTxt.textContent = 'GATE: VERIFIED  ·  RECEIPT STAMPED';
    } else {
      pktBox.setAttribute('class', 'dw-badge-o');
      pktTxt.setAttribute('class', 'dw-o-txt');
      pktTxt.textContent = 'DIFF';
      laserBeam.setAttribute('stroke', 'var(--orange)');
      statusTxt.setAttribute('class', 'dw-o-txt');
      statusTxt.textContent = 'CALIPER SCANNING WORKPIECE...';
    }
  };
}

/* ── STATION 04: Incremental CI Laser Scanner ── */
function buildS04(svg) {
  const kit = setupSheet(svg, 's4', 'ST-04  ·  INCREMENTAL CI LASER CHANNEL');
  addDimH(svg, kit, 58, 468, 86, '7-SHARD MATRIX · ONLY 2 IMPACTED');

  // Overhead rail for optical laser head
  el('line', { x1: 58, y1: 122, x2: 472, y2: 122, class: 'dw-pipe' }, svg);
  const head = el('g', {}, svg);
  el('rect', { x: -24, y: 108, width: 48, height: 24, rx: 5, class: 'dw-badge-o' }, head);
  el('polygon', { points: '-14,132 14,132 32,206 -32,206', fill: 'var(--orange)', opacity: '0.16' }, head);
  el('line', { x1: 0, y1: 132, x2: 0, y2: 206, stroke: 'var(--orange)', 'stroke-width': 2 }, head);

  // 7 Matrix Shards
  const shards = [
    { name: 'UBU 1', hit: false },
    { name: 'UBU 2', hit: true },
    { name: 'UBU 3', hit: false },
    { name: 'MAC 1', hit: false },
    { name: 'MAC 2', hit: true },
    { name: 'MAC 3', hit: false },
    { name: 'MAC 4', hit: false },
  ];
  const shardEls = shards.map((sh, i) => {
    const x = 62 + i * 58;
    const g = el('g', {}, svg);
    const box = el('rect', { x, y: 208, width: 50, height: 112, rx: 6, class: 'dw-sub' }, g);
    txt(sh.name, { x: x + 25, y: 234, 'text-anchor': 'middle', class: 'dw-mut' }, g);
    const st = txt(sh.hit ? 'RUN' : 'SKIP', { x: x + 25, y: 298, 'text-anchor': 'middle', class: 'dw-mut' }, g);
    return { sh, x: x + 25, box, st };
  });

  // Right Telemetry Comparison Panel
  el('rect', { x: 492, y: 118, width: 190, height: 266, rx: 10, class: 'dw-obj' }, svg);
  txt('CI DURATION', { x: 512, y: 146, class: 'dw-lbl' }, svg);
  txt('FULL MATRIX (7/7)', { x: 512, y: 178, class: 'dw-mut' }, svg);
  el('rect', { x: 512, y: 186, width: 150, height: 14, rx: 3, class: 'dw-sub' }, svg);
  txt('19 min', { x: 662, y: 178, 'text-anchor': 'end', class: 'dw-mut' }, svg);

  txt('INCREMENTAL (2/7)', { x: 512, y: 230, class: 'dw-o-txt' }, svg);
  el('rect', { x: 512, y: 238, width: 150, height: 14, rx: 3, class: 'dw-sub' }, svg);
  const incrBar = el('rect', { x: 512, y: 238, width: 0, height: 14, rx: 3, fill: 'var(--green)' }, svg);
  txt('4 min', { x: 662, y: 230, 'text-anchor': 'end', class: 'dw-g-txt' }, svg);

  const savePill = el('rect', { x: 512, y: 274, width: 150, height: 34, rx: 6, class: 'dw-badge-g' }, svg);
  const saveTxt = txt('-78% CI TIME', { x: 587, y: 296, 'text-anchor': 'middle', class: 'dw-g-txt' }, svg);
  txt('BATCH / RELEASE:', { x: 512, y: 340, class: 'dw-mut' }, svg);
  txt('ALWAYS 100% FULL', { x: 512, y: 358, class: 'dw-lbl' }, svg);

  const footTxt = txt('IMPACT MAP ACTIVE', { x: 692, y: 435, 'text-anchor': 'end', class: 'dw-g-txt' }, svg);

  return (p) => {
    const hx = lerp(87, 435, eio(seg(p, 0.05, 0.86)));
    head.setAttribute('transform', `translate(${hx.toFixed(1)}, 0)`);
    shardEls.forEach((item) => {
      const scanned = hx >= item.x - 16;
      if (!scanned) {
        item.box.setAttribute('class', 'dw-sub');
        item.st.setAttribute('class', 'dw-mut');
        item.st.textContent = '...';
      } else if (item.sh.hit) {
        const done = p > 0.82;
        item.box.setAttribute('class', done ? 'dw-badge-g' : 'dw-badge-o');
        item.st.setAttribute('class', done ? 'dw-g-txt' : 'dw-o-txt');
        item.st.textContent = done ? 'PASS ✓' : 'RUN';
      } else {
        item.box.setAttribute('class', 'dw-sub');
        item.st.setAttribute('class', 'dw-mut');
        item.st.textContent = 'SKIP';
      }
    });
    incrBar.setAttribute('width', lerp(0, 44, eo3(seg(p, 0.35, 0.88))).toFixed(1));
    const s = seg(p, 0.72, 0.94);
    setFade(savePill, s);
    setFade(saveTxt, s);
    footTxt.textContent = p > 0.82 ? '2/7 IMPACTED SHARDS GREEN  ·  0 MISSED' : 'SCANNING IMPACT GRAPH...';
  };
}

/* ── STATION 05: Batch Synchronization Merge Press ── */
function buildS05(svg) {
  const kit = setupSheet(svg, 's5', 'ST-05  ·  BATCH LAND PRESS & AUTO RELEASE');
  addDimH(svg, kit, 250, 470, 86, '3-IN-1 HYDRAULIC PRESS');

  // 3 Converging intake tracks
  const ys = [164, 244, 324];
  const pipes = ys.map((y) => drawLine(el('path', { d: `M54,${y} L196,${y} L246,244 L298,244`, class: 'dw-pipe' }, svg)));
  const inPkts = ys.map((y, i) => {
    const g = el('g', {}, svg);
    el('rect', { x: -34, y: -13, width: 68, height: 26, rx: 5, class: 'dw-badge-g' }, g);
    txt(`BR-0${i + 1}`, { x: 0, y: 4, 'text-anchor': 'middle', class: 'dw-g-txt' }, g);
    return { g, pts: [[86, y], [196, y], [246, 244], [360, 244]] };
  });

  // Hydraulic Press Housing
  el('rect', { x: 298, y: 118, width: 124, height: 248, rx: 10, class: 'dw-obj' }, svg);
  el('rect', { x: 312, y: 298, width: 96, height: 52, rx: 5, fill: kit.hatch, stroke: 'var(--ink)', 'stroke-width': 1.4 }, svg);
  txt('ANVIL', { x: 360, y: 328, 'text-anchor': 'middle', class: 'dw-lbl' }, svg);

  // Moving Top Platen & Piston Rod
  const piston = el('g', {}, svg);
  el('rect', { x: 346, y: 120, width: 28, height: 64, class: 'dw-sub' }, piston);
  el('rect', { x: 314, y: 178, width: 92, height: 34, rx: 5, class: 'dw-badge-o' }, piston);
  txt('PRESS', { x: 360, y: 199, 'text-anchor': 'middle', class: 'dw-o-txt' }, piston);

  // Outbound Merged Release Rail
  const outPipe = drawLine(el('line', { x1: 422, y1: 244, x2: 530, y2: 244, class: 'dw-pipe-g', 'marker-end': kit.arr('g') }, svg));
  const releaseCrate = el('g', {}, svg);
  el('rect', { x: 538, y: 194, width: 142, height: 100, rx: 10, class: 'dw-badge-g' }, releaseCrate);
  txt('PR #118 MERGED', { x: 609, y: 224, 'text-anchor': 'middle', class: 'dw-g-txt' }, releaseCrate);
  txt('v0.12.0 TAG', { x: 609, y: 248, 'text-anchor': 'middle', class: 'dw-lbl' }, releaseCrate);
  txt('1× CI · 0 BYPASS', { x: 609, y: 272, 'text-anchor': 'middle', class: 'dw-mut' }, releaseCrate);

  const footTxt = txt('STAGING BATCH...', { x: 692, y: 435, 'text-anchor': 'end', class: 'dw-o-txt' }, svg);

  return (p) => {
    pipes.forEach((ln, i) => setDraw(ln, seg(p, 0.04 + i * 0.05, 0.35 + i * 0.05)));
    const feedU = eio(seg(p, 0.08, 0.50));
    inPkts.forEach((pk) => {
      const pt = along(pk.pts, feedU);
      pk.g.setAttribute('transform', `translate(${pt[0].toFixed(1)}, ${pt[1].toFixed(1)})`);
      setFade(pk.g, p < 0.62 ? 1 : 1 - seg(p, 0.62, 0.72));
    });
    // Press stroke down then retract slightly
    const down = eio(seg(p, 0.45, 0.66));
    const up = eio(seg(p, 0.72, 0.88));
    const strokeY = (down - up * 0.45) * 62;
    piston.setAttribute('transform', `translate(0, ${strokeY.toFixed(1)})`);

    setDraw(outPipe, seg(p, 0.66, 0.86));
    const outU = eo3(seg(p, 0.70, 0.96));
    releaseCrate.setAttribute('transform', `translate(${lerp(-24, 0, outU).toFixed(1)}, 0)`);
    setFade(releaseCrate, outU);
    footTxt.textContent = p > 0.78 ? 'BATCH LANDED  ·  RELEASE STAMPED' : 'SYNCHRONIZING 3 BRANCHES...';
  };
}

/* ── STATION 06: 24/7 Single-Instance Patrol Control Room ── */
function buildS06(svg) {
  const kit = setupSheet(svg, 's6', 'ST-06  ·  SINGLE-INSTANCE PATROL & SANITIZED ALERT');

  // Central Governor Hub (1 Daemon + 1 Patrol)
  const cx = 248, cy = 232;
  el('circle', { cx, cy, r: 78, class: 'dw-obj' }, svg);
  const wheel = el('g', { transform: `translate(${cx},${cy})` }, svg);
  el('path', { d: gearPath(0, 0, 56, 48, 16), class: 'dw-sub' }, wheel);
  el('circle', { cx: 0, cy: 0, r: 36, class: 'dw-obj' }, wheel);
  txt('1 DAEMON', { x: cx, y: cy - 4, 'text-anchor': 'middle', class: 'dw-lbl' }, svg);
  txt('1 PATROL', { x: cx, y: cy + 12, 'text-anchor': 'middle', class: 'dw-o-txt' }, svg);
  el('rect', { x: 170, y: 334, width: 156, height: 28, rx: 6, class: 'dw-badge-g' }, svg);
  txt('0 REDUNDANT PROCS', { x: 248, y: 352, 'text-anchor': 'middle', class: 'dw-g-txt' }, svg);

  // 4 Isolated Project Chambers on left & right
  const repos = [
    { x: 36,  y: 108, name: 'REPO-A', state: 'OK',   alert: false },
    { x: 36,  y: 286, name: 'REPO-B', state: 'IDLE', alert: false },
    { x: 416, y: 108, name: 'REPO-C', state: 'STALLED', alert: true },
    { x: 416, y: 286, name: 'REPO-D', state: 'OK',   alert: false },
  ];
  const busLines = [];
  let stalledBox = null;
  repos.forEach((r) => {
    const px = r.x < cx ? r.x + 114 : r.x;
    const py = r.y + 34;
    const ex = r.x < cx ? cx - 78 : cx + 78;
    busLines.push(drawLine(el('path', {
      d: `M${ex},${cy} L${(ex + px) / 2},${cy} L${(ex + px) / 2},${py} L${px},${py}`,
      class: r.alert ? 'dw-pipe-o' : 'dw-pipe',
    }, svg)));
    const box = el('rect', { x: r.x, y: r.y, width: 114, height: 68, rx: 8, class: 'dw-obj' }, svg);
    if (r.alert) stalledBox = box;
    txt(r.name, { x: r.x + 57, y: r.y + 28, 'text-anchor': 'middle', class: 'dw-lbl' }, svg);
    txt(r.state, { x: r.x + 57, y: r.y + 48, 'text-anchor': 'middle', class: r.alert ? 'dw-o-txt' : 'dw-g-txt' }, svg);
  });

  // Sanitize Filter & Auto-Issue Gate on Far Right
  const sanPipe = drawLine(el('line', { x1: 530, y1: 142, x2: 572, y2: 142, class: 'dw-pipe-o', 'marker-end': kit.arr('o') }, svg));
  const sanBox = el('g', {}, svg);
  el('rect', { x: 576, y: 102, width: 114, height: 162, rx: 10, class: 'dw-obj' }, sanBox);
  el('rect', { x: 586, y: 116, width: 94, height: 28, rx: 5, class: 'dw-badge-g' }, sanBox);
  txt('SANITIZE', { x: 633, y: 134, 'text-anchor': 'middle', class: 'dw-g-txt' }, sanBox);
  txt('0 SECRETS', { x: 633, y: 170, 'text-anchor': 'middle', class: 'dw-mut' }, sanBox);
  txt('0 PATHS', { x: 633, y: 190, 'text-anchor': 'middle', class: 'dw-mut' }, sanBox);
  txt('12-CHAR FP', { x: 633, y: 210, 'text-anchor': 'middle', class: 'dw-mut' }, sanBox);
  el('rect', { x: 586, y: 226, width: 94, height: 26, rx: 5, class: 'dw-badge-o' }, sanBox);
  txt('ISSUE DRAFT', { x: 633, y: 243, 'text-anchor': 'middle', class: 'dw-o-txt' }, sanBox);

  const footTxt = txt('CROSS-PROJECT ISOLATION ACTIVE', { x: 692, y: 435, 'text-anchor': 'end', class: 'dw-g-txt' }, svg);

  return (p) => {
    wheel.setAttribute('transform', `translate(${cx},${cy}) rotate(${(p * 180).toFixed(1)})`);
    busLines.forEach((ln, i) => setDraw(ln, seg(p, 0.05 + i * 0.06, 0.45 + i * 0.06)));
    if (stalledBox) {
      stalledBox.setAttribute('class', p > 0.35 && p < 0.85 ? 'dw-badge-o' : 'dw-obj');
    }
    setDraw(sanPipe, seg(p, 0.48, 0.74));
    setFade(sanBox, seg(p, 0.56, 0.86));
    footTxt.textContent = p > 0.78 ? 'ONLY REPO-C WOKEN · CLEAN ISSUE DRAFTED' : 'PATROL SWEEP RUNNING...';
  };
}

/* ── STATION 07: Outbound Shipping Dock ── */
function buildS07(svg) {
  const kit = setupSheet(svg, 's7', 'ST-07  ·  SHIPPING DOCK & ECOSYSTEM');
  addDimH(svg, kit, 86, 634, 86, 'READY TO INSTALL IN 30 SECONDS');

  // Overhead gantry crane
  el('line', { x1: 68, y1: 120, x2: 652, y2: 120, class: 'dw-pipe' }, svg);
  const trolley = el('g', {}, svg);
  el('rect', { x: -28, y: 108, width: 56, height: 22, rx: 4, class: 'dw-obj' }, trolley);
  const cable = el('line', { x1: 0, y1: 130, x2: 0, y2: 204, class: 'dw-pipe-o' }, trolley);
  const crate = el('g', {}, trolley);
  el('rect', { x: -84, y: 204, width: 168, height: 84, rx: 10, class: 'dw-badge-g' }, crate);
  txt('AGENT FACTORY', { x: 0, y: 234, 'text-anchor': 'middle', class: 'dw-lbl' }, crate);
  txt('@destinydw/agent-factory', { x: 0, y: 256, 'text-anchor': 'middle', class: 'dw-g-txt' }, crate);
  txt('MIT · OPEN SOURCE', { x: 0, y: 274, 'text-anchor': 'middle', class: 'dw-mut' }, crate);

  // Shipping Roller Deck
  el('line', { x1: 68, y1: 334, x2: 652, y2: 334, class: 'dw-pipe' }, svg);
  const rollers = [];
  for (let x = 96; x <= 624; x += 48) {
    const g = el('g', { transform: `translate(${x},348)` }, svg);
    el('circle', { cx: 0, cy: 0, r: 10, class: 'dw-obj' }, g);
    el('line', { x1: -7, y1: 0, x2: 7, y2: 0, class: 'dw-guide' }, g);
    rollers.push({ g, x });
  }
  const seal = el('g', {}, svg);
  el('rect', { x: 472, y: 158, width: 174, height: 42, rx: 8, class: 'dw-badge-g' }, seal);
  txt('SHIPPED · VERIFIED ✓', { x: 559, y: 183, 'text-anchor': 'middle', class: 'dw-g-txt' }, seal);

  return (p) => {
    const tx = lerp(190, 360, eio(seg(p, 0.05, 0.62)));
    const drop = lerp(0, 44, eo3(seg(p, 0.45, 0.86)));
    trolley.setAttribute('transform', `translate(${tx.toFixed(1)}, 0)`);
    cable.setAttribute('y2', (204 + drop).toFixed(1));
    crate.setAttribute('transform', `translate(0, ${drop.toFixed(1)})`);
    rollers.forEach((r) => {
      r.g.setAttribute('transform', `translate(${r.x},348) rotate(${(p * 360).toFixed(1)})`);
    });
    setFade(seal, seg(p, 0.72, 0.96));
  };
}

export const STATION_BUILDERS = {
  s0: buildS00,
  s1: buildS01,
  s2: buildS02,
  s3: buildS03,
  s4: buildS04,
  s5: buildS05,
  s6: buildS06,
  s7: buildS07,
};
