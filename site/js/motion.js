/* Agent Factory — Swiss Horological Kinematics & Global Transfer-Line Engine
 * 1. 60fps smooth exponential-follow kinematics for Fig 00 — Fig 06:
 *    - Draggable Hero crown, 4 Hz balance wheel, meshing gears, riding billet,
 *      3 reciprocating worktree spindles, live dial comparator, 4-layer [E] explode.
 *    - Interactive triggers on Stations 01–06 ([O], 1/3/6 bays, [B] Inject Bug,
 *      6-pin Incremental CI matrix, [Q] Rate-Limit Auto-Resume, [R] 4-Lens Stamp).
 * 2. Global Cross-Viewport Continuous Transfer-Line System (00 -> 07):
 *    - Twin-rail vertical conveyor spine with 1:1 scroll-coupled chain teeth.
 *    - Smooth scroll-driven Traveling Workpiece Carrier + Articulated Gripper Carriage
 *      that physically morphs from Raw Billet -> 3 Mini-Billets -> Parallel Wave ->
 *      Dial Gauge (detours onto red Rework Return Loop on [B]) -> 6-Pin Atomic Block ->
 *      Governor Pulse -> Emerald v0.12.1 PASS Stamp -> Telemetry Dock.
 *    - Inter-station mechanical hand-off bridges illuminating as carrier crosses each seam.
 *    - Sticky mobile micro-transfer rail (<= 860px) with gliding billet marker.
 * Honors prefers-reduced-motion: reduce and provides full destroy() cleanup.
 */
(function () {
  "use strict";

  var REDUCED = window.matchMedia && window.matchMedia("(prefers-reduced-motion: reduce)").matches;
  var PI = Math.PI;
  var TAU = PI * 2;
  var SVG_NS = "http://www.w3.org/2000/svg";

  function clamp(v, a, b) { return v < a ? a : (v > b ? b : v); }
  function lerp(a, b, t) { return a + (b - a) * t; }
  function fmt(n) { return (Math.round(n * 100) / 100).toString(); }

  function setTranslate(el, dx, dy) {
    if (!el) return;
    el.setAttribute("transform", "translate(" + fmt(dx) + " " + fmt(dy) + ")");
  }

  function setRotateAround(el, deg, cx, cy) {
    if (!el) return;
    el.setAttribute("transform", "rotate(" + fmt(deg) + " " + fmt(cx) + " " + fmt(cy) + ")");
  }

  function updateDialNeedle(el, dial, angleRad) {
    if (!el || !dial) return;
    var ca = Math.cos(angleRad), sa = Math.sin(angleRad);
    var r = dial.r;
    var tipX = dial.cx + (dial.vx[0] * ca + dial.vy[0] * sa) * r;
    var tipY = dial.cy + (dial.vx[1] * ca + dial.vy[1] * sa) * r;
    var tailX = dial.cx - (dial.vx[0] * ca + dial.vy[0] * sa) * (r * 0.24);
    var tailY = dial.cy - (dial.vx[1] * ca + dial.vy[1] * sa) * (r * 0.24);
    el.setAttribute("d", "M" + fmt(tailX) + " " + fmt(tailY) + "L" + fmt(tipX) + " " + fmt(tipY));
  }

  function svgEl(tag, attrs) {
    var el = document.createElementNS(SVG_NS, tag);
    if (attrs) {
      for (var k in attrs) {
        if (Object.prototype.hasOwnProperty.call(attrs, k)) {
          el.setAttribute(k, String(attrs[k]));
        }
      }
    }
    return el;
  }

  function createMotionEngine(figs, onStateChange) {
    var state = {
      // Hero master bench
      phase: 0.22,
      phaseVel: 0.085,
      draggingCrown: false,
      dragStartY: 0,
      dragStartPhase: 0,
      slow: false,
      paused: REDUCED,
      exploded: false,
      explodeProgress: 0,
      heroStageIdx: 1,

      // Global continuous transfer-line telemetry
      activeStation: 0,
      scrollProgress: 0,
      carrierY: 140,
      carrierX: 0,
      targetCarrierY: 140,
      beltOffset: 0,
      gripperOpen: 0,
      passingBridgeIdx: -1,

      // Station 01: [O] Oversized PR jam
      s1Jam: false,
      s1JamAmt: 0,

      // Station 02: Concurrency mode (1, 3, 6)
      s2Bays: 3,

      // Station 03: [B] Inject Bug -> needle spikes & carrier detours onto rework loop!
      s3Bug: false,
      s3BugAmt: 0,

      // Station 04: 6 interactive CI pins
      s4Pins: [false, true, false, false, true, false],
      s4PinPos: [0, 1, 0, 0, 1, 0],

      // Station 05: [Q] Rate limit + auto-resume countdown
      s5State: "ok", // "ok" | "trip" | "recovered"
      s5TripAmt: 0,
      s5Timer: null,

      // Station 06: [R] 4-lens fulltest & stamp
      s6Step: -1, // -1 idle, 0..3 lenses, 4 stamped
      s6StampAmt: 0,
      s6Timers: [],
    };

    var dom = {};
    var geo = {
      corridorTop: 0,
      corridorH: 1000,
      railStartY: 70,
      railEndY: 940,
      detents: [],
      bridges: [],
      measured: false,
    };

    var lastTime = performance.now();
    var lastScrollY = window.scrollY || 0;
    var accum = 0;
    var rafId = null;
    var resizeObserver = null;
    var cleanupFns = [];

    function cacheDom() {
      var byId = function (id) { return document.getElementById(id); };
      dom = {
        // Transfer corridor & global conveyor
        corridor: byId("transfer-corridor"),
        spine: byId("conveyor-spine"),
        railSvg: byId("conveyor-rail-svg"),
        carrier: byId("traveling-carrier"),
        carrierTag: byId("carrier-tag"),
        tcJawL: byId("tc-jaw-l"),
        tcJawR: byId("tc-jaw-r"),
        tcGovWheel: byId("tc-gov-wheel"),
        tcDialNeedle: byId("tc-dial-needle"),
        tcStages: [0, 1, 2, 3, 4, 5, 6, 7].map(function (i) { return byId("tc-stage-" + i); }),
        tcS1Normal: byId("tc-s1-normal"),
        tcS1Jam: byId("tc-s1-jam"),
        tcS2Bars: byId("tc-s2-bars"),
        tcS3Normal: byId("tc-s3-normal"),
        tcS3Bug: byId("tc-s3-bug"),
        tcPins: [0, 1, 2, 3, 4, 5].map(function (i) { return byId("tc-pin-" + i); }),
        tcS5Normal: byId("tc-s5-normal"),
        tcS5Trip: byId("tc-s5-trip"),

        // Sections & Hand-off bridges
        sections: [0, 1, 2, 3, 4, 5, 6, 7].map(function (i) { return byId("s" + i); }),
        bridges: [
          byId("bridge-01"),
          byId("bridge-12"),
          byId("bridge-23"),
          byId("bridge-34"),
          byId("bridge-45"),
          byId("bridge-56"),
          byId("bridge-67"),
        ],
        tocLinks: Array.prototype.slice.call(document.querySelectorAll(".toc-link[data-station]")),
        tocProgressFill: byId("toc-progress-fill"),
        tocPosVal: byId("toc-pos-val"),
        tocStateText: byId("toc-state-text"),

        // Mobile micro-conveyor
        mobFill: byId("mobile-rail-fill"),
        mobDot: byId("mobile-carrier-dot"),
        mobNodes: Array.prototype.slice.call(document.querySelectorAll(".mobile-node[data-station]")),
        mobTag: byId("mobile-station-tag"),

        // Hero Fig 00
        h0L0: byId("h0-L0"),
        h0L1: byId("h0-L1"),
        h0L2: byId("h0-L2"),
        h0L3: byId("h0-L3"),
        h0Crown: byId("h0-crown"),
        h0Balance: byId("h0-balance"),
        h0G1: byId("h0-gear-1"),
        h0G2: byId("h0-gear-2"),
        h0G3: byId("h0-gear-3"),
        h0Billet: byId("h0-billet"),
        h0Sp0: byId("h0-spindle-0"),
        h0Sp1: byId("h0-spindle-1"),
        h0Sp2: byId("h0-spindle-2"),
        h0Plunger: byId("h0-plunger"),
        h0Needle: byId("h0-needle"),
        h0Stamp: byId("h0-stamp"),

        // Fig 01
        f1Billet: byId("f1-billet"),
        f1Jaw: byId("f1-jaw"),
        f1Diverter: byId("f1-diverter"),
        f1Out0: byId("f1-out-0"),
        f1Out1: byId("f1-out-1"),
        f1Out2: byId("f1-out-2"),
        svg1: byId("svg-fig1"),

        // Fig 02
        f2Pal: [byId("f2-pallet-0"), byId("f2-pallet-1"), byId("f2-pallet-2")],
        f2Head: [byId("f2-head-0"), byId("f2-head-1"), byId("f2-head-2")],

        // Fig 03
        f3Carriage: byId("f3-carriage"),
        f3Plunger: byId("f3-plunger"),
        f3Needle: byId("f3-needle"),
        f3Reject: byId("f3-reject"),
        svg3: byId("svg-fig3"),

        // Fig 04
        f4Pins: [0, 1, 2, 3, 4, 5].map(function (i) { return byId("f4-pin-" + i); }),
        f4Batch: [0, 1, 2].map(function (i) { return byId("f4-batch-" + i); }),

        // Fig 05
        f5Gov: byId("f5-governor"),
        f5Bal: byId("f5-balance"),
        f5Ratchet: byId("f5-ratchet"),
        f5Pawl: byId("f5-pawl"),
        svg5: byId("svg-fig5"),

        // Fig 06
        f6Stamp: byId("f6-stamp"),
        f6Billet: byId("f6-billet"),
        svg6: byId("svg-fig6"),
      };
    }

    /* =====================================================================
     * BUILD & MEASURE FULL-HEIGHT TWIN-RAIL CONVEYOR SVG (00 -> 07)
     * ===================================================================== */
    function rebuildConveyorSvg() {
      var svg = dom.railSvg;
      if (!svg || !geo.measured) return;

      var H = Math.max(400, Math.ceil(geo.corridorH));
      var y0 = geo.railStartY;
      var y1 = geo.railEndY;
      var span = Math.max(40, y1 - y0);

      svg.setAttribute("viewBox", "0 0 64 " + H);
      svg.setAttribute("height", String(H));

      // Clear previous dynamic children
      while (svg.firstChild) svg.removeChild(svg.firstChild);

      // 1. Defs: scroll-coupled precision conveyor chain teeth pattern
      var defs = svgEl("defs");
      var pat = svgEl("pattern", {
        id: "conveyor-teeth-pattern",
        width: "14",
        height: "12",
        patternUnits: "userSpaceOnUse",
        patternTransform: "translate(0 " + fmt(state.beltOffset) + ")",
      });
      // Left/right chain sprocket rungs + center drive pin
      pat.appendChild(svgEl("line", { x1: "2", y1: "6", x2: "12", y2: "6", class: "rail-chain-tick" }));
      pat.appendChild(svgEl("circle", { cx: "7", cy: "6", r: "1.1", fill: "var(--rail-tooth)" }));
      defs.appendChild(pat);
      svg.appendChild(defs);
      dom.teethPattern = pat;

      // 2. Track shaded bed + moving belt teeth fill
      svg.appendChild(svgEl("rect", {
        x: "25", y: fmt(y0), width: "14", height: fmt(span),
        class: "rail-core-bg", rx: "2",
      }));
      svg.appendChild(svgEl("rect", {
        x: "25", y: fmt(y0), width: "14", height: fmt(span),
        fill: "url(#conveyor-teeth-pattern)",
        opacity: "0.78",
      }));

      // 3. Twin precision vertical steel guide rails (x=24 & x=40)
      svg.appendChild(svgEl("line", { x1: "24", y1: fmt(y0), x2: "24", y2: fmt(y1), class: "rail-frame-line" }));
      svg.appendChild(svgEl("line", { x1: "40", y1: fmt(y0), x2: "40", y2: fmt(y1), class: "rail-frame-line" }));

      // Top intake pulley roller & bottom telemetry dock cradle
      svg.appendChild(svgEl("rect", {
        x: "21", y: fmt(y0 - 6), width: "22", height: "6", rx: "2",
        class: "rail-frame-line", fill: "var(--surface)",
      }));
      svg.appendChild(svgEl("circle", { cx: "32", cy: fmt(y0 - 3), r: "1.4", fill: "var(--ink-secondary)" }));

      svg.appendChild(svgEl("path", {
        d: "M21 " + fmt(y1) + " L21 " + fmt(y1 + 8) + " L43 " + fmt(y1 + 8) + " L43 " + fmt(y1),
        class: "rail-frame-line",
      }));
      svg.appendChild(svgEl("circle", { cx: "32", cy: fmt(y1 + 4), r: "2", fill: "var(--pass)" }));

      // 4. Station 03 Parallel Rework Return Loop (curves out to x=56 beside ST-03)
      var s3y = geo.detents[3] || (y0 + span * 0.48);
      var loopBot = Math.min(y1 - 24, s3y + 68);
      var loopTop = Math.max(y0 + 24, s3y - 68);
      var loopD =
        "M40 " + fmt(loopBot) +
        " C49 " + fmt(loopBot) + " 55 " + fmt(loopBot - 8) + " 55 " + fmt(loopBot - 18) +
        " L55 " + fmt(loopTop + 18) +
        " C55 " + fmt(loopTop + 8) + " 49 " + fmt(loopTop) + " 40 " + fmt(loopTop);
      svg.appendChild(svgEl("path", { d: loopD, class: "rework-loop-path" }));
      // Upward return chevrons along rework loop
      var midLoop = (loopTop + loopBot) * 0.5;
      svg.appendChild(svgEl("path", {
        d: "M52.2 " + fmt(midLoop + 3) + " L55 " + fmt(midLoop - 2) + " L57.8 " + fmt(midLoop + 3),
        class: "rework-loop-arrow",
      }));
      svg.appendChild(svgEl("path", {
        d: "M44 " + fmt(loopTop - 2.6) + " L40.5 " + fmt(loopTop) + " L44 " + fmt(loopTop + 2.6),
        class: "rework-loop-arrow",
      }));

      // 5. Live inked progress spine from railStartY down to traveling carrier
      var progLine = svgEl("line", {
        x1: "32", y1: fmt(y0), x2: "32", y2: fmt(y0),
        class: "rail-progress-line",
      });
      svg.appendChild(progLine);
      dom.railProgressLine = progLine;

      // 6. Machined Jewel Detent Sockets at every Station 00..07
      dom.detentGroups = [];
      for (var i = 0; i < geo.detents.length; i++) {
        var dy = geo.detents[i];
        var g = svgEl("g", { class: "detent-group", "data-station": String(i) });
        // Horizontal alignment notch from jewel bushing toward station content
        g.appendChild(svgEl("line", {
          x1: "40", y1: fmt(dy), x2: "50", y2: fmt(dy),
          class: "rail-frame-line", opacity: "0.65",
        }));
        g.appendChild(svgEl("circle", { cx: "32", cy: fmt(dy), r: "5.2", class: "detent-ring" }));
        g.appendChild(svgEl("circle", { cx: "32", cy: fmt(dy), r: "2", class: "detent-core" }));
        var lbl = svgEl("text", { x: "18.5", y: fmt(dy + 3), class: "detent-label" });
        lbl.textContent = "0" + i;
        g.appendChild(lbl);
        svg.appendChild(g);
        dom.detentGroups.push(g);
      }
    }

    function measureCorridor() {
      if (!dom.corridor) return;
      var cRect = dom.corridor.getBoundingClientRect();
      var sy = window.scrollY || 0;
      geo.corridorTop = cRect.top + sy;
      geo.corridorH = dom.corridor.offsetHeight || 1000;

      geo.detents = [];
      for (var i = 0; i < dom.sections.length; i++) {
        var sec = dom.sections[i];
        if (!sec) {
          geo.detents.push(100 + i * 400);
          continue;
        }
        var r = sec.getBoundingClientRect();
        var topLocal = r.top + sy - geo.corridorTop;
        var offset = i === 0 ? Math.min(148, r.height * 0.25)
          : (i === 7 ? Math.min(92, r.height * 0.14) : Math.min(132, r.height * 0.32));
        geo.detents.push(Math.round(topLocal + offset));
      }

      geo.bridges = [];
      for (var b = 0; b < dom.bridges.length; b++) {
        var br = dom.bridges[b];
        if (!br) {
          geo.bridges.push(0);
          continue;
        }
        var brRect = br.getBoundingClientRect();
        geo.bridges.push(Math.round(brRect.top + sy - geo.corridorTop + brRect.height * 0.5));
      }

      geo.railStartY = Math.max(24, (geo.detents[0] || 120) - 56);
      geo.railEndY = Math.min(geo.corridorH - 24, (geo.detents[7] || (geo.corridorH - 120)) + 44);
      geo.measured = true;

      rebuildConveyorSvg();
      updateScrollTarget(true);
    }

    function updateScrollTarget(snap) {
      if (!geo.measured) return;
      var sy = window.scrollY || 0;
      var vh = window.innerHeight || 900;
      var minY = geo.railStartY + 18;
      var maxY = geo.railEndY - 18;

      // Smoothly anchor near Hero detent at top of page, then follow 34% viewport focal line!
      var heroAnchor = geo.detents[0] || minY;
      var focalLocal = sy + vh * 0.34 - geo.corridorTop;
      var topBlend = clamp(sy / 220, 0, 1);
      var rawTarget = lerp(heroAnchor, focalLocal, topBlend);

      // Gently reach final receiver dock when scrolled near bottom of page
      var docMaxScroll = Math.max(1, document.documentElement.scrollHeight - vh);
      var bottomProgress = clamp((sy - (docMaxScroll - 320)) / 320, 0, 1);
      if (bottomProgress > 0) {
        rawTarget = lerp(rawTarget, geo.detents[7] || maxY, bottomProgress);
      }

      state.targetCarrierY = clamp(rawTarget, minY, maxY);
      state.scrollProgress = clamp((state.targetCarrierY - minY) / Math.max(1, maxY - minY), 0, 1);

      if (snap || REDUCED) {
        state.carrierY = state.targetCarrierY;
      }
    }

    function bindCrownDrag() {
      var crown = dom.h0Crown;
      var svg0 = document.getElementById("svg-fig0");
      if (!crown || !svg0) return;

      var onDown = function (ev) {
        ev.preventDefault();
        state.draggingCrown = true;
        state.dragStartY = ev.clientY !== undefined ? ev.clientY : (ev.touches ? ev.touches[0].clientY : 0);
        state.dragStartPhase = state.phase;
        document.body.style.cursor = "ns-resize";
      };
      var onMove = function (ev) {
        if (!state.draggingCrown) return;
        var y = ev.clientY !== undefined ? ev.clientY : (ev.touches ? ev.touches[0].clientY : state.dragStartY);
        var dy = state.dragStartY - y;
        state.phase = state.dragStartPhase + dy * 0.0042;
      };
      var onUp = function () {
        if (!state.draggingCrown) return;
        state.draggingCrown = false;
        document.body.style.cursor = "";
      };

      crown.addEventListener("pointerdown", onDown);
      window.addEventListener("pointermove", onMove, { passive: true });
      window.addEventListener("pointerup", onUp);
      window.addEventListener("pointercancel", onUp);

      cleanupFns.push(function () {
        crown.removeEventListener("pointerdown", onDown);
        window.removeEventListener("pointermove", onMove);
        window.removeEventListener("pointerup", onUp);
        window.removeEventListener("pointercancel", onUp);
      });
    }

    function bindScrollAndResize() {
      var onScroll = function () {
        var sy = window.scrollY || 0;
        var dy = sy - lastScrollY;
        lastScrollY = sy;

        // 1:1 lockstep conveyor belt teeth movement with window.scrollY
        state.beltOffset = ((sy * 0.65) % 12 + 12) % 12;

        // Subtle mechanical shaft coupling into Hero bench phase when scrolling
        if (!REDUCED && !state.paused && !state.draggingCrown) {
          state.phase += clamp(dy, -48, 48) * 0.00042;
        }

        updateScrollTarget(false);
        if (REDUCED) {
          renderTransferLine(1);
        }
      };

      var resizeTimer = null;
      var onResize = function () {
        if (resizeTimer) clearTimeout(resizeTimer);
        resizeTimer = setTimeout(measureCorridor, 80);
      };

      window.addEventListener("scroll", onScroll, { passive: true });
      window.addEventListener("resize", onResize, { passive: true });
      window.addEventListener("load", measureCorridor);

      if (window.ResizeObserver && dom.corridor) {
        resizeObserver = new window.ResizeObserver(onResize);
        resizeObserver.observe(dom.corridor);
      }

      cleanupFns.push(function () {
        window.removeEventListener("scroll", onScroll);
        window.removeEventListener("resize", onResize);
        window.removeEventListener("load", measureCorridor);
        if (resizeObserver) {
          resizeObserver.disconnect();
          resizeObserver = null;
        }
      });
    }

    /* =====================================================================
     * RENDER GLOBAL CONTINUOUS TRANSFER LINE & TRAVELING WORKPIECE CARRIER
     * ===================================================================== */
    function renderTransferLine(easeRate) {
      if (!geo.measured) return;

      // Smooth exponential follow for traveling carrier along vertical rail
      state.carrierY = lerp(state.carrierY, state.targetCarrierY, easeRate);
      var cy = state.carrierY;

      // Update 1:1 scroll-coupled conveyor chain teeth pattern offset
      if (dom.teethPattern) {
        dom.teethPattern.setAttribute("patternTransform", "translate(0 " + fmt(state.beltOffset) + ")");
      }

      // Update active progress ink spine
      if (dom.railProgressLine) {
        dom.railProgressLine.setAttribute("y2", fmt(Math.max(geo.railStartY, cy)));
      }

      // Determine active station (0..7) by comparing carrier center against the 7 hand-off bridges
      var stationIdx = 0;
      for (var b = 0; b < geo.bridges.length; b++) {
        if (cy >= geo.bridges[b]) {
          stationIdx = b + 1;
        }
      }

      // Check proximity to nearest hand-off bridge for mechanical gripper articulation & bridge glow
      var passingIdx = -1;
      var nearestDist = 9999;
      for (var bi = 0; bi < geo.bridges.length; bi++) {
        var dist = Math.abs(cy - geo.bridges[bi]);
        if (dist < nearestDist) nearestDist = dist;
        var brEl = dom.bridges[bi];
        if (!brEl) continue;
        var isPassing = dist < 88;
        var isPassed = cy > geo.bridges[bi] + 64;
        if (isPassing) passingIdx = bi;
        brEl.classList.toggle("is-passing", isPassing);
        brEl.classList.toggle("is-passed", !isPassing && isPassed);
      }

      var wantGripOpen = nearestDist < 84 ? (1 - nearestDist / 84) : 0;
      state.gripperOpen = lerp(state.gripperOpen, wantGripOpen, easeRate);

      // Station 03 [B] Inject Bug -> carrier visibly detours onto red dashed Rework Return Loop (+14px right!)
      var onRework = state.s3Bug && stationIdx === 3;
      var wantX = onRework ? 14 : 0;
      state.carrierX = lerp(state.carrierX, wantX, easeRate);
      var reworkLift = onRework && !REDUCED ? Math.sin(accum * 4.2) * 5 : 0;

      if (dom.spine) {
        dom.spine.classList.toggle("is-rework-active", state.s3Bug);
      }

      // Position Traveling Carrier smoothly on the twin rail
      if (dom.carrier) {
        var carrierTop = cy - 38 + reworkLift;
        dom.carrier.style.transform = "translate3d(" + fmt(state.carrierX) + "px," + fmt(carrierTop) + "px,0)";

        var isAlarm = (stationIdx === 1 && state.s1Jam)
          || (stationIdx === 3 && state.s3Bug)
          || (stationIdx === 5 && state.s5State === "trip");
        var isPass = stationIdx === 6 || stationIdx === 7 || (stationIdx === 5 && state.s5State === "recovered");
        dom.carrier.classList.toggle("is-alarm", isAlarm);
        dom.carrier.classList.toggle("is-pass", !isAlarm && isPass);
      }

      // Articulate mechanical gripper jaws during inter-station hand-offs
      var jawSpread = state.gripperOpen * 2.6;
      setTranslate(dom.tcJawL, -jawSpread, 0);
      setTranslate(dom.tcJawR, jawSpread, 0);

      // Toggle visible morphing payload stage (0..7) inside traveling carrier SVG
      for (var s = 0; s < dom.tcStages.length; s++) {
        if (dom.tcStages[s]) {
          dom.tcStages[s].classList.toggle("is-shown", s === stationIdx);
        }
      }

      // Stage 01: toggle normal 3-slice vs vermilion JAM caliper clamp
      if (dom.tcS1Normal && dom.tcS1Jam) {
        dom.tcS1Normal.style.display = state.s1Jam ? "none" : "";
        dom.tcS1Jam.style.display = state.s1Jam ? "" : "none";
      }

      // Stage 02: show 1, 3, or 6 synchronized parallel worktree bars inside carrier
      if (dom.tcS2Bars) {
        var bars = dom.tcS2Bars.querySelectorAll("[data-bay-tier]");
        for (var k = 0; k < bars.length; k++) {
          var tier = parseInt(bars[k].getAttribute("data-bay-tier"), 10);
          bars[k].style.opacity = tier <= state.s2Bays ? "1" : "0.14";
        }
      }

      // Stage 03: toggle clean dial vs red rework detour pulse + animate mini comparator needle
      if (dom.tcS3Normal && dom.tcS3Bug) {
        dom.tcS3Normal.style.display = state.s3Bug ? "none" : "";
        dom.tcS3Bug.style.display = state.s3Bug ? "" : "none";
      }
      if (dom.tcDialNeedle) {
        var miniAng = state.s3Bug ? (44 + Math.sin(accum * 22) * 8) : (-22 + Math.sin(accum * 2.4) * 6);
        setRotateAround(dom.tcDialNeedle, miniAng, 32, 40);
      }

      // Stage 04: live 6 CI pin dots matching user's exact engaged pins!
      for (var p = 0; p < 6; p++) {
        if (dom.tcPins[p]) {
          dom.tcPins[p].classList.toggle("is-engaged", !!state.s4Pins[p]);
        }
      }

      // Stage 05: spinning horological balance/governor ring
      if (dom.tcGovWheel && !REDUCED) {
        var govDeg = (accum * (state.s5State === "trip" ? 45 : 135)) % 360;
        setRotateAround(dom.tcGovWheel, govDeg, 32, 40);
      }
      if (dom.tcS5Normal && dom.tcS5Trip) {
        dom.tcS5Normal.style.display = state.s5State === "trip" ? "none" : "";
        dom.tcS5Trip.style.display = state.s5State === "trip" ? "" : "none";
      }

      // Update Jewel Detents + Station in-view flags + TOC + Mobile sticky micro-conveyor
      var pct = Math.round(state.scrollProgress * 100);
      if (dom.tocProgressFill) dom.tocProgressFill.style.width = pct + "%";
      if (dom.tocPosVal) dom.tocPosVal.textContent = "0" + stationIdx + " / 07 · " + pct + "%";
      if (dom.mobFill) dom.mobFill.style.width = pct + "%";
      if (dom.mobDot) dom.mobDot.style.left = pct + "%";

      if (stationIdx !== state.activeStation || passingIdx !== state.passingBridgeIdx) {
        state.activeStation = stationIdx;
        state.passingBridgeIdx = passingIdx;

        for (var i = 0; i < dom.sections.length; i++) {
          if (dom.sections[i]) {
            dom.sections[i].classList.toggle("is-inview", i === stationIdx);
          }
          if (dom.detentGroups && dom.detentGroups[i]) {
            dom.detentGroups[i].classList.toggle("is-active", i === stationIdx);
            dom.detentGroups[i].classList.toggle("is-passed", i < stationIdx);
          }
        }
        dom.tocLinks.forEach(function (a) {
          var idx = parseInt(a.getAttribute("data-station"), 10);
          a.classList.toggle("is-active", idx === stationIdx);
          a.classList.toggle("is-passed", idx < stationIdx);
        });
        dom.mobNodes.forEach(function (n) {
          var idx = parseInt(n.getAttribute("data-station"), 10);
          n.classList.toggle("is-active", idx === stationIdx);
          n.classList.toggle("is-passed", idx < stationIdx);
        });

        if (onStateChange) onStateChange("transferLine", state);
      }
    }

    function renderFrame(dt) {
      var speedMul = state.slow ? 0.25 : 1.0;
      if (!state.paused && !state.draggingCrown) {
        state.phase += state.phaseVel * speedMul * dt;
      }
      if (!state.paused) {
        accum += dt * speedMul;
      }

      var easeRate = REDUCED ? 1 : Math.min(1, dt * 8.5);
      state.explodeProgress = lerp(state.explodeProgress, state.exploded ? 1 : 0, easeRate);
      state.s1JamAmt = lerp(state.s1JamAmt, state.s1Jam ? 1 : 0, easeRate);
      state.s3BugAmt = lerp(state.s3BugAmt, state.s3Bug ? 1 : 0, easeRate);
      state.s5TripAmt = lerp(state.s5TripAmt, state.s5State === "trip" ? 1 : 0, easeRate);
      state.s6StampAmt = lerp(state.s6StampAmt, state.s6Step === 4 ? 1 : 0, easeRate);
      for (var p = 0; p < 6; p++) {
        state.s4PinPos[p] = lerp(state.s4PinPos[p], state.s4Pins[p] ? 1 : 0, easeRate);
      }

      // Render Global Cross-Viewport Continuous Transfer-Line
      renderTransferLine(REDUCED ? 1 : Math.min(1, dt * 10.5));

      // ================================================================
      // FIG 00 · HERO MASTER BENCH
      // ================================================================
      var f0 = figs.fig0;
      if (f0) {
        var ph = ((state.phase % 1) + 1) % 1;
        var ex = state.explodeProgress;
        var vz0 = f0.vecZ;
        setTranslate(dom.h0L0, 0, 0);
        setTranslate(dom.h0L1, vz0[0] * 24 * ex, vz0[1] * 24 * ex);
        setTranslate(dom.h0L2, vz0[0] * 50 * ex, vz0[1] * 50 * ex);
        setTranslate(dom.h0L3, vz0[0] * 82 * ex, vz0[1] * 82 * ex);

        var travelX = -104 + ph * 218;
        setTranslate(dom.h0Billet, f0.vecX[0] * travelX, f0.vecX[1] * travelX);

        var stageIdx = ph < 0.24 ? 0 : (ph < 0.56 ? 1 : (ph < 0.80 ? 2 : 3));
        if (stageIdx !== state.heroStageIdx) {
          state.heroStageIdx = stageIdx;
          if (onStateChange) onStateChange("heroStage", state);
        }

        var balAng = Math.sin(accum * TAU * 2.0) * 14;
        if (f0.balanceCenter && dom.h0Balance) {
          setRotateAround(dom.h0Balance, balAng, f0.balanceCenter[0], f0.balanceCenter[1]);
        }
        var gearPulse = Math.sin(state.phase * TAU * 6) * 1.4;
        setTranslate(dom.h0G1, 0, gearPulse * 0.5);
        setTranslate(dom.h0G2, 0, -gearPulse * 0.5);
        setTranslate(dom.h0G3, 0, gearPulse * 0.6);

        var sp0 = Math.sin(state.phase * TAU * 3.0) * 5.5;
        var sp1 = Math.sin(state.phase * TAU * 3.0 + 2.1) * 5.5;
        var sp2 = Math.sin(state.phase * TAU * 3.0 + 4.2) * 5.5;
        setTranslate(dom.h0Sp0, vz0[0] * sp0, vz0[1] * sp0);
        setTranslate(dom.h0Sp1, vz0[0] * sp1, vz0[1] * sp1);
        setTranslate(dom.h0Sp2, vz0[0] * sp2, vz0[1] * sp2);

        var nearDial = Math.exp(-Math.pow((ph - 0.72) / 0.085, 2));
        var plLift = nearDial * 8;
        setTranslate(dom.h0Plunger, vz0[0] * plLift, vz0[1] * plLift);
        var needleAng = -1.25 + nearDial * 0.92 + Math.sin(accum * 5) * 0.04;
        updateDialNeedle(dom.h0Needle, f0.dial, needleAng);

        var nearStamp = Math.exp(-Math.pow((ph - 0.88) / 0.06, 2));
        setTranslate(dom.h0Stamp, vz0[0] * (-nearStamp * 10), vz0[1] * (-nearStamp * 10));
      }

      // ================================================================
      // FIG 01 · INTAKE ARM & VERNIER CALIPER GATE ([O] Oversized PR)
      // ================================================================
      var f1 = figs.fig1;
      if (f1) {
        var jam = state.s1JamAmt;
        var f1Cycle = (Math.sin(accum * 1.4) * 0.5 + 0.5);
        var bSlide = lerp(f1Cycle * 26 - 8, 28 + Math.sin(accum * 34) * 1.2, jam);
        setTranslate(dom.f1Billet, f1.vecX[0] * bSlide, f1.vecX[1] * bSlide);
        var jawZ = lerp(-2 - f1Cycle * 4, -14, jam);
        setTranslate(dom.f1Jaw, f1.vecZ[0] * jawZ, f1.vecZ[1] * jawZ);
        var outSlide = (1 - jam) * (Math.sin(accum * 1.8) * 10 + 6);
        setTranslate(dom.f1Out0, f1.vecX[0] * outSlide, f1.vecX[1] * outSlide);
        setTranslate(dom.f1Out1, f1.vecX[0] * (outSlide * 1.15), f1.vecX[1] * (outSlide * 1.15));
        setTranslate(dom.f1Out2, f1.vecX[0] * (outSlide * 0.9), f1.vecX[1] * (outSlide * 0.9));
        if (dom.svg1) dom.svg1.classList.toggle("is-alarm", state.s1Jam);
      }

      // ================================================================
      // FIG 02 · 3-BAY PARALLEL WORKTREE BENCH (1 / 3 / 6 Bays)
      // ================================================================
      var f2 = figs.fig2;
      if (f2) {
        var bayRate = state.s2Bays === 6 ? 2.4 : (state.s2Bays === 3 ? 1.45 : 0.85);
        for (var bi2 = 0; bi2 < 3; bi2++) {
          var activeBay = state.s2Bays === 1 ? (bi2 === 1) : true;
          var wave = activeBay ? Math.sin(accum * bayRate + bi2 * 2.1) : 0;
          var px = wave * (state.s2Bays === 6 ? 24 : 18);
          var hz = activeBay ? Math.cos(accum * bayRate * 1.8 + bi2 * 1.7) * 7 : 6;
          setTranslate(dom.f2Pal[bi2], f2.vecX[0] * px, f2.vecX[1] * px);
          setTranslate(dom.f2Head[bi2], f2.vecZ[0] * hz, f2.vecZ[1] * hz);
        }
      }

      // ================================================================
      // FIG 03 · CROSS-MODEL DIAL COMPARATOR & REWORK ESCAPEMENT ([B])
      // ================================================================
      var f3 = figs.fig3;
      if (f3) {
        var bug = state.s3BugAmt;
        var scanX = (1 - bug) * Math.sin(accum * 1.2) * 14 + bug * (-22);
        var kickY = bug * (-44);
        var cx3 = f3.vecX[0] * scanX + f3.vecY[0] * kickY;
        var cy3 = f3.vecX[1] * scanX + f3.vecY[1] * kickY;
        setTranslate(dom.f3Carriage, cx3, cy3);
        var pZ3 = lerp(Math.sin(accum * 2.4) * 2.5, 11, bug);
        setTranslate(dom.f3Plunger, f3.vecZ[0] * pZ3, f3.vecZ[1] * pZ3);
        var nAng3 = lerp(-1.15 + Math.sin(accum * 2.4) * 0.14, 0.78 + Math.sin(accum * 26) * 0.08, bug);
        updateDialNeedle(dom.f3Needle, f3.dial, nAng3);
        var rejY = bug * (-12);
        setTranslate(dom.f3Reject, f3.vecY[0] * rejY, f3.vecY[1] * rejY);
        if (dom.svg3) dom.svg3.classList.toggle("is-alarm", state.s3Bug);
      }

      // ================================================================
      // FIG 04 · SELECTIVE 6-PIN INCREMENTAL CI MATRIX
      // ================================================================
      var f4 = figs.fig4;
      if (f4) {
        for (var pi = 0; pi < 6; pi++) {
          var engaged = state.s4PinPos[pi];
          var pz = lerp(10, -21, engaged);
          setTranslate(dom.f4Pins[pi], f4.vecZ[0] * pz, f4.vecZ[1] * pz);
        }
        var bPulse = Math.sin(accum * 1.5) * 3;
        setTranslate(dom.f4Batch[0], f4.vecX[0] * bPulse, f4.vecX[1] * bPulse);
        setTranslate(dom.f4Batch[2], f4.vecX[0] * (-bPulse), f4.vecX[1] * (-bPulse));
      }

      // ================================================================
      // FIG 05 · CENTRIFUGAL PATROL GOVERNOR & AUTO-RESUME
      // ================================================================
      var f5 = figs.fig5;
      if (f5) {
        var trip = state.s5TripAmt;
        var bal5 = Math.sin(accum * TAU * lerp(2.0, 0.7, trip)) * 13;
        if (f5.balanceCenter && dom.f5Bal) {
          setRotateAround(dom.f5Bal, bal5, f5.balanceCenter[0], f5.balanceCenter[1]);
        }
        var govZ = lerp(Math.sin(accum * 1.8) * 4 + 2, -10, trip);
        setTranslate(dom.f5Gov, f5.vecZ[0] * govZ, f5.vecZ[1] * govZ);
        var pawlLift = trip > 0.1 ? (Math.sin(accum * 14) > 0 ? 3.5 : 0) : 0;
        setTranslate(dom.f5Pawl, f5.vecZ[0] * pawlLift, f5.vecZ[1] * pawlLift);
        if (dom.svg5) dom.svg5.classList.toggle("is-alarm", state.s5State === "trip");
      }

      // ================================================================
      // FIG 06 · 4-LENS OPTICAL TURRET & MICROMETER STAMP
      // ================================================================
      var f6 = figs.fig6;
      if (f6) {
        var stAmt = state.s6StampAmt;
        var idleBob = state.s6Step === -1 ? Math.sin(accum * 1.6) * 2.5 : (state.s6Step < 4 ? 5 : 0);
        var stZ = lerp(idleBob, -14.5, stAmt);
        setTranslate(dom.f6Stamp, f6.vecZ[0] * stZ, f6.vecZ[1] * stZ);
        if (dom.svg6) dom.svg6.classList.toggle("is-pass-flash", state.s6Step === 4);
      }
    }

    function tick(now) {
      var dt = clamp((now - lastTime) / 1000, 0, 0.05);
      lastTime = now;
      renderFrame(dt);
      rafId = window.requestAnimationFrame(tick);
    }

    return {
      state: state,
      measure: measureCorridor,
      mount: function () {
        cacheDom();
        bindCrownDrag();
        bindScrollAndResize();
        measureCorridor();
        renderFrame(0.016);
        if (!rafId) {
          lastTime = performance.now();
          rafId = window.requestAnimationFrame(tick);
        }
      },
      destroy: function () {
        if (rafId) {
          window.cancelAnimationFrame(rafId);
          rafId = null;
        }
        cleanupFns.forEach(function (fn) { try { fn(); } catch (_) {} });
        cleanupFns = [];
        if (state.s5Timer) clearTimeout(state.s5Timer);
        state.s6Timers.forEach(clearTimeout);
      },
      toggleSlow: function () {
        state.slow = !state.slow;
        if (onStateChange) onStateChange("heroCtrl", state);
      },
      toggleExplode: function () {
        state.exploded = !state.exploded;
        if (REDUCED) renderFrame(0.016);
        if (onStateChange) onStateChange("heroCtrl", state);
      },
      togglePause: function () {
        state.paused = !state.paused;
        if (onStateChange) onStateChange("heroCtrl", state);
      },
      toggleOversized: function () {
        state.s1Jam = !state.s1Jam;
        if (REDUCED) renderFrame(0.016);
        if (onStateChange) onStateChange("s1", state);
      },
      setBays: function (n) {
        state.s2Bays = n;
        if (REDUCED) renderFrame(0.016);
        if (onStateChange) onStateChange("s2", state);
      },
      toggleBug: function () {
        state.s3Bug = !state.s3Bug;
        if (REDUCED) renderFrame(0.016);
        if (onStateChange) onStateChange("s3", state);
      },
      togglePin: function (idx) {
        state.s4Pins[idx] = !state.s4Pins[idx];
        if (REDUCED) renderFrame(0.016);
        if (onStateChange) onStateChange("s4", state);
      },
      triggerRateLimit: function () {
        if (state.s5Timer) clearTimeout(state.s5Timer);
        state.s5State = "trip";
        if (REDUCED) renderFrame(0.016);
        if (onStateChange) onStateChange("s5", state);
        state.s5Timer = setTimeout(function () {
          state.s5State = "recovered";
          if (REDUCED) renderFrame(0.016);
          if (onStateChange) onStateChange("s5", state);
          state.s5Timer = setTimeout(function () {
            state.s5State = "ok";
            if (REDUCED) renderFrame(0.016);
            if (onStateChange) onStateChange("s5", state);
          }, 3600);
        }, 2800);
      },
      triggerStamp: function () {
        state.s6Timers.forEach(clearTimeout);
        state.s6Timers = [];
        var steps = [0, 1, 2, 3, 4];
        steps.forEach(function (step, i) {
          var t = setTimeout(function () {
            state.s6Step = step;
            if (REDUCED) renderFrame(0.016);
            if (onStateChange) onStateChange("s6", state);
          }, i * 520);
          state.s6Timers.push(t);
        });
        state.s6Timers.push(setTimeout(function () {
          state.s6Step = -1;
          if (REDUCED) renderFrame(0.016);
          if (onStateChange) onStateChange("s6", state);
        }, 5600));
      },
    };
  }

  window.AF_createMotion = createMotionEngine;
})();
