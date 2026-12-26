/* Agent Factory — Homepage Application Controller
 * Wires horological SVG mounting, Global Cross-Viewport Continuous Transfer-Line sync,
 * 100% pure EN/ZH switching (with atomic demo-board-en.html <-> demo-board-zh.html swap),
 * Light/Dark theme sync, tactile bench triggers, keyboard shortcuts (S/E/B/O/Q/R/Space),
 * mobile sticky micro-conveyor navigation, and the clipped-command scroll hint (`.step-code`).
 */
(function () {
  "use strict";

  var figs = window.AF_FIGURES || {};
  var dict = window.AF_I18N || {};

  function getInitialLang() {
    try {
      var q = new URLSearchParams(window.location.search).get("lang");
      if (q === "zh" || q === "en") return q;
      var saved = window.localStorage.getItem("af-site-lang");
      if (saved === "zh" || saved === "en") return saved;
    } catch (_) {}
    return "en";
  }

  function getInitialTheme() {
    try {
      var q = new URLSearchParams(window.location.search).get("theme");
      if (q === "dark" || q === "light") return q;
      var saved = window.localStorage.getItem("af-site-theme");
      if (saved === "dark" || saved === "light") return saved;
    } catch (_) {}
    return "light";
  }

  var currentLang = getInitialLang();
  var currentTheme = getInitialTheme();
  var motion = null;

  function t(key) {
    var table = dict[currentLang] || dict.en || {};
    return table[key] !== undefined ? table[key] : ((dict.en && dict.en[key]) || key);
  }

  function mountFigures() {
    var slots = [
      ["slot-fig0", "fig0"],
      ["slot-fig1", "fig1"],
      ["slot-fig2", "fig2"],
      ["slot-fig3", "fig3"],
      ["slot-fig4", "fig4"],
      ["slot-fig5", "fig5"],
      ["slot-fig6", "fig6"],
    ];
    slots.forEach(function (pair) {
      var host = document.getElementById(pair[0]);
      var fig = figs[pair[1]];
      if (host && fig && fig.svg) {
        host.innerHTML = fig.svg;
      }
    });
  }

  function syncBoardIframe() {
    var iframe = document.getElementById("board-iframe");
    var fullLink = document.getElementById("board-full-link");
    var navBoard = document.getElementById("nav-board-link");
    var footBoard = document.getElementById("footer-board-link");
    var targetFile = currentLang === "zh" ? "demo-board-zh.html" : "demo-board-en.html";
    var fullUrl = targetFile + "?theme=" + currentTheme;

    if (fullLink) fullLink.setAttribute("href", fullUrl);
    if (navBoard) navBoard.setAttribute("href", fullUrl);
    if (footBoard) footBoard.setAttribute("href", fullUrl);

    if (iframe) {
      if (iframe.getAttribute("data-board-file") !== targetFile) {
        iframe.setAttribute("data-board-file", targetFile);
        iframe.setAttribute("src", fullUrl);
      } else {
        try {
          iframe.contentWindow.postMessage({ type: "af-theme", theme: currentTheme }, "*");
        } catch (_) {}
      }
    }
  }

  function syncDocsLinks() {
    var href = "docs/index.html?lang=" + currentLang + "&theme=" + currentTheme;
    ["nav-docs-link", "footer-docs-link"].forEach(function (id) {
      var el = document.getElementById(id);
      if (el) el.setAttribute("href", href);
    });
  }

  function applyTheme(theme) {
    currentTheme = theme === "dark" ? "dark" : "light";
    document.documentElement.setAttribute("data-theme", currentTheme);
    document.body.setAttribute("data-theme", currentTheme);
    try { window.localStorage.setItem("af-site-theme", currentTheme); } catch (_) {}
    var themeBtn = document.getElementById("btn-theme");
    if (themeBtn) {
      themeBtn.innerHTML = currentTheme === "dark"
        ? ('<span class="theme-icon">☀</span><span class="theme-label"> ' + t("themeToLight") + '</span>')
        : ('<span class="theme-icon">☾</span><span class="theme-label"> ' + t("themeToDark") + '</span>');
    }
    syncBoardIframe();
    syncDocsLinks();
  }

  function getCarrierStateText(st) {
    var s = st.activeStation || 0;
    if (s === 1 && st.s1Jam) return t("carrierState1Jam");
    if (s === 3 && st.s3Bug) return t("carrierState3Bug");
    if (s === 5 && st.s5State === "trip") return t("carrierState5Trip");
    return t("carrierState" + s);
  }

  function renderTransferLineLabels(st) {
    var s = st.activeStation || 0;

    // Carrier compact tag (centered strictly inside the 64px track lane)
    var tag = document.getElementById("carrier-tag");
    if (tag) {
      if (s === 1 && st.s1Jam) tag.textContent = "JAM";
      else if (s === 3 && st.s3Bug) tag.textContent = "REWORK";
      else if (s === 6 || s === 7) tag.textContent = "v0.12.1";
      else tag.textContent = "ST-0" + s;
    }

    // Left TOC telemetry live workpiece state
    var tocState = document.getElementById("toc-state-text");
    if (tocState) {
      tocState.textContent = getCarrierStateText(st);
    }

    // Mobile sticky micro-conveyor live station label
    var mobTag = document.getElementById("mobile-station-tag");
    if (mobTag) {
      mobTag.textContent = t("mob" + s);
    }

    // Inter-station hand-off bridge state tags (STANDBY / HAND-OFF / PASSED)
    var bridgeIds = ["bridge-01", "bridge-12", "bridge-23", "bridge-34", "bridge-45", "bridge-56", "bridge-67"];
    for (var i = 0; i < bridgeIds.length; i++) {
      var br = document.getElementById(bridgeIds[i]);
      if (!br) continue;
      var stEl = br.querySelector("[data-bridge-state]");
      if (!stEl) continue;
      if (br.classList.contains("is-passing")) {
        stEl.textContent = t("bridgePassing");
      } else if (br.classList.contains("is-passed")) {
        stEl.textContent = t("bridgePassed");
      } else {
        stEl.textContent = t("bridgeStandby");
      }
    }
  }

  function renderDynamicStates() {
    if (!motion) return;
    var st = motion.state;

    // Transfer-line carrier, bridge, TOC & mobile labels
    renderTransferLineLabels(st);

    // Hero controls & live telemetry
    var btnSlow = document.getElementById("btn-slow");
    var btnApart = document.getElementById("btn-apart");
    var btnPause = document.getElementById("btn-pause");
    if (btnSlow) btnSlow.classList.toggle("is-on", st.slow);
    if (btnApart) btnApart.classList.toggle("is-on", st.exploded);
    if (btnPause) {
      btnPause.classList.toggle("is-on", st.paused);
      var lbl = btnPause.querySelector("[data-pause-label]");
      if (lbl) lbl.textContent = st.paused ? t("keyResume") : t("keyPause");
    }
    var telLine = document.getElementById("hero-telemetry-line");
    var telStage = document.getElementById("hero-telemetry-stage");
    if (telLine) {
      telLine.textContent = st.exploded
        ? t("heroTelemetryExploded")
        : (st.slow ? t("heroTelemetrySlow") : t("heroTelemetryBase"));
    }
    if (telStage) {
      telStage.textContent = t("heroStage" + st.heroStageIdx);
    }

    // Station 01: Oversized PR jam
    var btnS1 = document.getElementById("btn-s1-jam");
    var stS1 = document.getElementById("status-s1");
    if (btnS1) {
      btnS1.classList.toggle("is-active", st.s1Jam);
      var lbl1 = btnS1.querySelector("[data-btn-text]");
      if (lbl1) lbl1.textContent = st.s1Jam ? t("s1BtnReset") : t("s1Btn");
    }
    if (stS1) {
      stS1.textContent = st.s1Jam ? t("s1Jam") : t("s1Ok");
      stS1.className = "station-status " + (st.s1Jam ? "is-alarm" : "is-pass");
    }

    // Station 02: Concurrency bays
    [1, 3, 6].forEach(function (n) {
      var b = document.getElementById("btn-s2-" + n);
      if (b) b.classList.toggle("is-on", st.s2Bays === n);
    });
    var stS2 = document.getElementById("status-s2");
    if (stS2) {
      stS2.textContent = t("s2Stat" + st.s2Bays);
      stS2.className = "station-status is-pass";
    }

    // Station 03: [B] Inject Bug
    var btnS3 = document.getElementById("btn-s3-bug");
    var stS3 = document.getElementById("status-s3");
    if (btnS3) {
      btnS3.classList.toggle("is-active", st.s3Bug);
      var lbl3 = btnS3.querySelector("[data-btn-text]");
      if (lbl3) lbl3.textContent = st.s3Bug ? t("s3BtnReset") : t("s3Btn");
    }
    if (stS3) {
      stS3.textContent = st.s3Bug ? t("s3Fail") : t("s3Ok");
      stS3.className = "station-status " + (st.s3Bug ? "is-alarm" : "is-pass");
    }

    // Station 04: 6-pin Incremental CI
    var engagedCount = 0;
    for (var i = 0; i < 6; i++) {
      var chip = document.getElementById("btn-s4-pin-" + i);
      if (chip) chip.classList.toggle("is-engaged", !!st.s4Pins[i]);
      if (st.s4Pins[i]) engagedCount++;
    }
    var stS4 = document.getElementById("status-s4");
    if (stS4) {
      if (engagedCount === 6) {
        stS4.textContent = t("s4StatAll");
        stS4.className = "station-status";
      } else {
        var pct = Math.round(((6 - engagedCount) / 6) * 86);
        stS4.textContent = t("s4StatTpl").replace("{n}", String(engagedCount)).replace("{pct}", String(pct));
        stS4.className = "station-status is-pass";
      }
    }

    // Station 05: Rate-limit patrol
    var btnS5 = document.getElementById("btn-s5-limit");
    var stS5 = document.getElementById("status-s5");
    if (btnS5) {
      btnS5.classList.toggle("is-active", st.s5State === "trip");
      btnS5.classList.toggle("is-pass", st.s5State === "recovered");
      var lbl5 = btnS5.querySelector("[data-btn-text]");
      if (lbl5) lbl5.textContent = st.s5State === "trip" ? t("s5BtnBusy") : t("s5Btn");
    }
    if (stS5) {
      stS5.textContent = st.s5State === "trip" ? t("s5Trip") : (st.s5State === "recovered" ? t("s5Rec") : t("s5Ok"));
      stS5.className = "station-status " + (st.s5State === "trip" ? "is-alarm" : "is-pass");
    }

    // Station 06: 4-lens optical turret & stamp
    var btnS6 = document.getElementById("btn-s6-stamp");
    var stS6 = document.getElementById("status-s6");
    if (btnS6) {
      btnS6.classList.toggle("is-active", st.s6Step >= 0 && st.s6Step < 4);
      btnS6.classList.toggle("is-pass", st.s6Step === 4);
      var lbl6 = btnS6.querySelector("[data-btn-text]");
      if (lbl6) lbl6.textContent = (st.s6Step >= 0 && st.s6Step < 4) ? t("s6BtnBusy") : t("s6Btn");
    }
    if (stS6) {
      if (st.s6Step === -1) {
        stS6.textContent = t("s6Idle");
        stS6.className = "station-status";
      } else if (st.s6Step < 4) {
        stS6.textContent = t("s6Lens" + st.s6Step);
        stS6.className = "station-status is-alarm";
      } else {
        stS6.textContent = t("s6Done");
        stS6.className = "station-status is-pass";
      }
    }
  }

  function applyLang(lang) {
    currentLang = lang === "zh" ? "zh" : "en";
    document.documentElement.lang = currentLang === "zh" ? "zh-CN" : "en";
    document.title = t("metaTitle");
    try { window.localStorage.setItem("af-site-lang", currentLang); } catch (_) {}

    var nodes = document.querySelectorAll("[data-i18n]");
    for (var i = 0; i < nodes.length; i++) {
      var key = nodes[i].getAttribute("data-i18n");
      nodes[i].textContent = t(key);
    }

    var btnEn = document.getElementById("btn-lang-en");
    var btnZh = document.getElementById("btn-lang-zh");
    if (btnEn) {
      btnEn.textContent = t("langBtnEn");
      btnEn.classList.toggle("is-on", currentLang === "en");
      btnEn.setAttribute("aria-pressed", currentLang === "en" ? "true" : "false");
    }
    if (btnZh) {
      btnZh.textContent = t("langBtnZh");
      btnZh.classList.toggle("is-on", currentLang === "zh");
      btnZh.setAttribute("aria-pressed", currentLang === "zh" ? "true" : "false");
    }

    applyTheme(currentTheme);
    renderDynamicStates();
    syncBoardIframe();
    syncDocsLinks();

    // Re-measure corridor geometry after bilingual text reflow so detents & bridges stay exact
    if (motion && motion.measure) {
      window.requestAnimationFrame(function () { motion.measure(); });
    }
    // Command boxes reflow with the translated copy button: refresh the clipped-end flag
    window.requestAnimationFrame(syncCodeOverflow);
  }

  function bindCopyButtons() {
    var btns = document.querySelectorAll("[data-copy]");
    btns.forEach(function (btn) {
      btn.addEventListener("click", function () {
        var text = btn.getAttribute("data-copy") || "";
        var finish = function () {
          btn.classList.add("is-copied");
          btn.textContent = t("cmdCopied");
          setTimeout(function () {
            btn.classList.remove("is-copied");
            btn.textContent = t("cmdCopy");
          }, 1600);
        };
        if (navigator.clipboard && navigator.clipboard.writeText) {
          navigator.clipboard.writeText(text).then(finish, finish);
        } else {
          finish();
        }
      });
    });
  }

  // M-05 · scroll affordance for one-line commands (`.step-code > code`).
  // syncCodeOverflow() is the only writer of `has-overflow-r` and is idempotent, so a scroll
  // event racing a ResizeObserver callback just sets the same class twice.
  var codeOverflowCleanup = null;

  function syncCodeOverflow() {
    if (!codeOverflowCleanup) return;
    document.querySelectorAll(".step-code code").forEach(function (code) {
      var wrap = code.parentNode;
      if (!wrap) return;
      var clipped = code.scrollWidth - code.clientWidth - code.scrollLeft;
      wrap.classList.toggle("has-overflow-r", clipped > 1);
    });
  }

  function bindCodeOverflow() {
    var codes = document.querySelectorAll(".step-code code");
    if (!codes.length) return;
    var onScroll = function () { syncCodeOverflow(); };
    var observer = typeof window.ResizeObserver === "function" ? new window.ResizeObserver(syncCodeOverflow) : null;
    codes.forEach(function (code) {
      code.addEventListener("scroll", onScroll, { passive: true });
      if (observer) observer.observe(code);
    });
    if (!observer) window.addEventListener("resize", onScroll);
    codeOverflowCleanup = function () {
      codes.forEach(function (code) {
        code.removeEventListener("scroll", onScroll);
        if (code.parentNode) code.parentNode.classList.remove("has-overflow-r");
      });
      if (observer) observer.disconnect();
      else window.removeEventListener("resize", onScroll);
      codeOverflowCleanup = null;
    };
    syncCodeOverflow();
  }

  function bindControls() {
    var on = function (id, fn) {
      var el = document.getElementById(id);
      if (el) el.addEventListener("click", fn);
    };

    on("btn-lang-en", function () { applyLang("en"); });
    on("btn-lang-zh", function () { applyLang("zh"); });
    on("btn-theme", function () { applyTheme(currentTheme === "dark" ? "light" : "dark"); });

    // Hero controls
    on("btn-slow", function () { motion.toggleSlow(); });
    on("btn-apart", function () { motion.toggleExplode(); });
    on("btn-pause", function () { motion.togglePause(); });

    // Per-station tactile triggers
    on("btn-s1-jam", function () { motion.toggleOversized(); });
    on("btn-s2-1", function () { motion.setBays(1); });
    on("btn-s2-3", function () { motion.setBays(3); });
    on("btn-s2-6", function () { motion.setBays(6); });
    on("btn-s3-bug", function () { motion.toggleBug(); });
    for (var i = 0; i < 6; i++) {
      (function (idx) {
        on("btn-s4-pin-" + idx, function () { motion.togglePin(idx); });
      })(i);
    }
    on("btn-s5-limit", function () { motion.triggerRateLimit(); });
    on("btn-s6-stamp", function () { motion.triggerStamp(); });

    // Keyboard shortcuts (ignore when typing in input/textarea)
    window.addEventListener("keydown", function (ev) {
      var tag = ev.target && ev.target.tagName;
      if (tag === "INPUT" || tag === "TEXTAREA" || tag === "SELECT" || ev.metaKey || ev.ctrlKey || ev.altKey) return;
      var k = (ev.key || "").toLowerCase();
      if (k === "s") { ev.preventDefault(); motion.toggleSlow(); }
      else if (k === "e") { ev.preventDefault(); motion.toggleExplode(); }
      else if (k === "b") { ev.preventDefault(); motion.toggleBug(); }
      else if (k === "o") { ev.preventDefault(); motion.toggleOversized(); }
      else if (k === "q") { ev.preventDefault(); motion.triggerRateLimit(); }
      else if (k === "r") { ev.preventDefault(); motion.triggerStamp(); }
      else if (ev.code === "Space" && document.activeElement === document.body) {
        ev.preventDefault();
        motion.togglePause();
      }
    });

    // Re-send theme after iframe finishes loading
    var iframe = document.getElementById("board-iframe");
    if (iframe) {
      iframe.addEventListener("load", function () {
        try {
          iframe.contentWindow.postMessage({ type: "af-theme", theme: currentTheme }, "*");
        } catch (_) {}
      });
    }
  }

  function init() {
    mountFigures();
    motion = window.AF_createMotion(figs, function () {
      renderDynamicStates();
    });
    motion.mount();
    bindControls();
    bindCopyButtons();
    bindCodeOverflow();
    applyLang(currentLang);
  }

  // Scroll/size listeners above are removable so an embedding host can tear the page down.
  window.AF_app = {
    syncCodeOverflow: syncCodeOverflow,
    destroy: function () { if (codeOverflowCleanup) codeOverflowCleanup(); },
  };

  if (document.readyState === "loading") {
    document.addEventListener("DOMContentLoaded", init);
  } else {
    init();
  }
})();
