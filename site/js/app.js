// Input: index.html DOM、i18n.js、stations.js、motion-engine.js. Output: 交互控制与滚动驱动绑定. Pos: site/index.html 入口脚本
import { detectLang, applyLang, I18N } from './i18n.js';
import { createScrollDriver } from './motion-engine.js';
import { STATION_BUILDERS } from './stations.js';

let currentLang = detectLang();
let currentTheme = (() => {
  try {
    const s = localStorage.getItem('af-site-theme');
    if (s === 'light' || s === 'dark') return s;
  } catch (_) {}
  return window.matchMedia && window.matchMedia('(prefers-color-scheme: dark)').matches ? 'dark' : 'light';
})();

const boardFrame = document.getElementById('live-board-iframe');
const themeBtn = document.getElementById('btn-theme');
const langBtn = document.getElementById('btn-lang');
const progressBar = document.getElementById('scroll-progress-bar');
const railFill = document.getElementById('guide-rail-fill');
const pills = Array.from(document.querySelectorAll('.station-pill'));
const sections = Array.from(document.querySelectorAll('section.station'));

function syncBoardTheme(theme) {
  if (!boardFrame || !boardFrame.contentWindow) return;
  try {
    boardFrame.contentWindow.postMessage({ type: 'af-theme', theme }, '*');
  } catch (_) {}
}

function applyTheme(theme) {
  currentTheme = theme;
  document.documentElement.setAttribute('data-theme', theme);
  if (themeBtn) {
    themeBtn.textContent = theme === 'dark' ? '☀ Light' : '☾ Dark';
    themeBtn.setAttribute('aria-label', theme === 'dark' ? 'Switch to light blueprint theme' : 'Switch to dark graphite theme');
  }
  try { localStorage.setItem('af-site-theme', theme); } catch (_) {}
  syncBoardTheme(theme);
}

applyTheme(currentTheme);
applyLang(currentLang);

if (boardFrame) {
  boardFrame.addEventListener('load', () => syncBoardTheme(currentTheme));
}

if (themeBtn) {
  themeBtn.addEventListener('click', () => applyTheme(currentTheme === 'dark' ? 'light' : 'dark'));
}

if (langBtn) {
  langBtn.addEventListener('click', () => {
    currentLang = currentLang === 'en' ? 'zh' : 'en';
    applyLang(currentLang);
  });
}

// Copy-to-clipboard buttons
document.querySelectorAll('[data-copy]').forEach((btn) => {
  btn.addEventListener('click', async () => {
    const text = btn.getAttribute('data-copy') || '';
    try {
      await navigator.clipboard.writeText(text);
    } catch (_) {
      const ta = document.createElement('textarea');
      ta.value = text;
      ta.style.position = 'fixed';
      ta.style.opacity = '0';
      document.body.appendChild(ta);
      ta.select();
      try { document.execCommand('copy'); } catch (__) {}
      document.body.removeChild(ta);
    }
    const dict = I18N[currentLang] || I18N.en;
    btn.classList.add('is-copied');
    btn.textContent = dict['ctrl.copied'];
    window.setTimeout(() => {
      btn.classList.remove('is-copied');
      btn.textContent = (I18N[currentLang] || I18N.en)['ctrl.copy'];
    }, 1600);
  });
});

// Build all 8 precision mechanical SVG stations & mount scroll driver
const entries = sections.map((sec) => {
  const id = sec.getAttribute('data-station');
  const svg = sec.querySelector('svg.plate-svg');
  const pctEl = sec.querySelector('.plate-pct');
  const builder = STATION_BUILDERS[id];
  const render = svg && builder ? builder(svg) : () => {};
  return { id, section: sec, svg, pctEl, render, progress: 0 };
});

const driver = createScrollDriver(entries, {
  onGlobalProgress(p) {
    const pct = `${(p * 100).toFixed(2)}%`;
    if (progressBar) progressBar.style.width = pct;
    if (railFill) railFill.style.height = pct;
  },
  onActiveChange(idx) {
    sections.forEach((s, i) => s.classList.toggle('is-active', i === idx));
    pills.forEach((p, i) => p.classList.toggle('is-active', i === idx));
  },
});

// Wire individual Replay buttons on every mechanical drafting plate
entries.forEach((entry) => {
  const btn = entry.section.querySelector('.plate-replay');
  if (btn) btn.addEventListener('click', () => driver.replay(entry));
});

// Clean lifecycle teardown (strictly zero leaked listeners/RAF)
window.addEventListener('pagehide', () => driver.destroy());
