#!/usr/bin/env node
// 按 ui.json 截各页各状态各宽度，写截图、manifest.json 和 measure.json。
import fs from 'node:fs';
import http from 'node:http';
import https from 'node:https';
import path from 'node:path';
import process from 'node:process';
import { execFileSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import { launchChrome } from './cdp.mjs';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const VIEWPORT_HEIGHT = 900;
const delay = ms => new Promise(resolve => setTimeout(resolve, ms));

function usage() {
  console.error('用法：shots.mjs --list ui.json --out <目录> [--only 页,页] [--commit 号]');
}

function parseArgs(argv) {
  const opts = { only: null, commit: null };
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i];
    if (a === '--list') opts.list = argv[++i];
    else if (a === '--out') opts.out = argv[++i];
    else if (a === '--only') opts.only = argv[++i];
    else if (a === '--commit') opts.commit = argv[++i];
    else if (a === '-h' || a === '--help') { usage(); process.exit(0); }
    else throw new Error(`不认识的参数：${a}`);
  }
  if (!opts.list || !opts.out) throw new Error('少了 --list 或 --out');
  return opts;
}

function oneLine(err, max = 160) {
  const s = String(err && err.message ? err.message : err).replace(/\s+/g, ' ').trim();
  return s.length > max ? s.slice(0, max - 1) + '…' : s;
}

function safeName(s, what) {
  if (typeof s !== 'string' || !/^[A-Za-z0-9._-]+$/.test(s) || s === '.' || s === '..') throw new Error(`${what} 的名字不对：${s}`);
  return s;
}

function readList(file, only) {
  let data;
  try { data = JSON.parse(fs.readFileSync(file, 'utf8')); } catch (err) { throw new Error(`清单读不了：${oneLine(err)}`); }
  if (!data || typeof data !== 'object') throw new Error('清单不是 JSON 对象');
  let base;
  try { base = new URL(data.base); } catch { throw new Error('清单 base 不是合法 URL'); }
  if (!/^https?:$/.test(base.protocol)) throw new Error('清单 base 只认 http/https');
  const widths = [...new Set((Array.isArray(data.widths) ? data.widths : []).map(Number).filter(n => Number.isInteger(n) && n > 0))];
  if (!widths.length) throw new Error('清单 widths 要有一个以上正整数');
  if (!Array.isArray(data.pages) || !data.pages.length) throw new Error('清单 pages 要是非空数组');
  const wanted = only ? new Set(String(only).split(',').map(x => x.trim()).filter(Boolean)) : null;
  const pages = [];
  for (const raw of data.pages) {
    if (!raw || typeof raw !== 'object') throw new Error('清单里有不是对象的页');
    const id = safeName(raw.id, '页');
    if (wanted && !wanted.has(id)) continue;
    const states = raw.states && typeof raw.states === 'object' ? raw.states : { normal: '' };
    const outStates = [];
    for (const [state, suffix] of Object.entries(states)) {
      safeName(state, `页 ${id} 的状态`);
      if (suffix != null && typeof suffix !== 'string') throw new Error(`页 ${id} 状态 ${state} 的后缀不是字符串`);
      outStates.push([state, suffix || '']);
    }
    const steps = [];
    for (const st of Array.isArray(raw.steps) ? raw.steps : []) {
      if (!st || typeof st !== 'object') throw new Error(`页 ${id} 里有不是对象的步骤`);
      const sid = safeName(st.id, `页 ${id} 的步骤`);
      if (!Array.isArray(st.do)) throw new Error(`页 ${id} 步骤 ${sid} 没有 do 数组`);
      steps.push({ id: sid, do: st.do, frames: st.frames });
    }
    pages.push({ id, path: typeof raw.path === 'string' ? raw.path : '/', states: outStates, steps });
  }
  if (!pages.length) throw new Error(`--only 没对上清单里的页：${only}`);
  return { base, widths, pages };
}

function detectCommit(given) {
  if (given) return given;
  try { return execFileSync('git', ['rev-parse', 'HEAD'], { encoding: 'utf8', stdio: ['ignore', 'pipe', 'ignore'] }).trim(); } catch { return ''; }
}

function stateUrl(base, pagePath, suffix) {
  let rel = pagePath.startsWith('/') ? pagePath : `/${pagePath}`;
  if (suffix) rel += suffix.startsWith('?') && rel.includes('?') ? `&${suffix.slice(1)}` : suffix;
  const u = new URL(rel, base);
  if (u.origin !== base.origin) throw new Error(`清单地址离开了 base：${u.href}`);
  return u.href;
}

function pushLimited(arr, item) {
  const key = JSON.stringify(item);
  if (!arr.some(x => JSON.stringify(x) === key) && arr.length < 100) arr.push(item);
}

function allowedUrl(url, baseOrigin) {
  try {
    const u = new URL(url);
    if (['data:', 'blob:', 'javascript:', 'about:'].includes(u.protocol)) return true;
    if (!/^https?:$/.test(u.protocol)) return false;
    return u.origin === baseOrigin;
  } catch {
    return true;
  }
}

function makeRecorder() {
  return {
    inflight: new Map(), paused: new Map(), lastActivity: Date.now(), consoleErrors: [], failedRequests: [], external: [], timeouts: [], crashed: false,
  };
}

function resetCapture(rec) {
  rec.inflight.clear();
  rec.paused.clear();
  rec.lastActivity = Date.now();
  rec.consoleErrors = [];
  rec.failedRequests = [];
  rec.external = [];
  rec.timeouts = [];
  rec.crashed = false;
}

function wireSession(cdp, sessionId, rec, baseOrigin) {
  const offs = [];
  const on = (method, cb) => offs.push(cdp.addListener(method, msg => {
    if (!msg.sessionId || msg.sessionId === sessionId) cb(msg);
  }));
  on('Network.requestWillBeSent', msg => {
    rec.inflight.set(msg.params.requestId, msg.params.request.url);
    rec.lastActivity = Date.now();
  });
  on('Network.responseReceived', msg => {
    rec.lastActivity = Date.now();
    const status = Number(msg.params.response.status || 0);
    if (status >= 400) pushLimited(rec.failedRequests, { url: msg.params.response.url, status });
  });
  const done = msg => {
    rec.inflight.delete(msg.params.requestId);
    rec.lastActivity = Date.now();
  };
  on('Network.loadingFinished', done);
  on('Network.loadingFailed', msg => {
    const url = rec.inflight.get(msg.params.requestId) || '';
    done(msg);
    pushLimited(rec.failedRequests, { url, error: msg.params.errorText || '加载失败' });
  });
  on('Fetch.requestPaused', msg => {
    const url = msg.params.request.url;
    const type = msg.params.resourceType || '';
    const requestId = msg.params.requestId;
    const item = { url, type, replied: false, replyError: '' };
    rec.paused.set(requestId, item);
    const done = () => { item.replied = true; rec.paused.delete(requestId); };
    const mark = err => { item.replyError = oneLine(err); };
    if (allowedUrl(url, baseOrigin)) {
      cdp.send('Fetch.continueRequest', { requestId }, sessionId, 5000).then(done).catch(err => {
        mark(err);
        cdp.send('Fetch.failRequest', { requestId, errorReason: 'Failed' }, sessionId, 3000).then(done).catch(mark);
      });
    } else {
      pushLimited(rec.external, { url, type, action: 'blocked' });
      cdp.send('Fetch.failRequest', { requestId, errorReason: 'BlockedByClient' }, sessionId, 5000).then(done).catch(mark);
    }
  });
  on('Runtime.consoleAPICalled', msg => {
    if (msg.params.type !== 'error') return;
    const text = (msg.params.args || []).map(a => a.value ?? a.description ?? a.type).join(' ');
    pushLimited(rec.consoleErrors, { text: oneLine(text || 'console.error', 240) });
  });
  on('Runtime.exceptionThrown', msg => {
    const d = msg.params.exceptionDetails || {};
    pushLimited(rec.consoleErrors, { text: oneLine((d.exception && (d.exception.description || d.exception.value)) || d.text || '页面异常', 240) });
  });
  on('Log.entryAdded', msg => {
    const e = msg.params.entry || {};
    if (e.level === 'error') pushLimited(rec.consoleErrors, { text: oneLine(e.text || '浏览器错误', 240), source: e.source || '' });
  });
  on('Inspector.targetCrashed', () => { rec.crashed = true; });
  return () => { for (const off of offs) off(); };
}

async function openTarget(cdp, width) {
  const created = await cdp.send('Target.createTarget', { url: 'about:blank' }, undefined, 10000);
  const targetId = created.targetId;
  const attached = await cdp.send('Target.attachToTarget', { targetId, flatten: true }, undefined, 10000);
  const sessionId = attached.sessionId;
  await cdp.send('Page.enable', {}, sessionId);
  await cdp.send('Runtime.enable', {}, sessionId);
  await cdp.send('Network.enable', {}, sessionId);
  try { await cdp.send('Log.enable', {}, sessionId); } catch {}
  try { await cdp.send('Inspector.enable', {}, sessionId); } catch {}
  await cdp.send('Emulation.setDeviceMetricsOverride', { width, height: VIEWPORT_HEIGHT, deviceScaleFactor: 1, mobile: width < 600 }, sessionId);
  return { targetId, sessionId };
}

async function closeTarget(cdp, target) {
  if (!target) return;
  try { await cdp.send('Target.closeTarget', { targetId: target.targetId }, undefined, 5000); } catch {}
}

function exceptionText(d) {
  return oneLine((d.exception && (d.exception.description || d.exception.value)) || d.text || '页面脚本执行失败', 240);
}

async function evaluate(cdp, sessionId, expression, timeoutMs = 5000) {
  const r = await cdp.send('Runtime.evaluate', { expression, returnByValue: true, awaitPromise: true }, sessionId, timeoutMs);
  if (r.exceptionDetails) throw new Error(exceptionText(r.exceptionDetails));
  return r.result ? r.result.value : undefined;
}

async function waitNetworkIdle(rec, quietMs = 350, timeoutMs = 7000) {
  const start = Date.now();
  while (Date.now() - start < timeoutMs) {
    if (rec.inflight.size === 0 && Date.now() - rec.lastActivity >= quietMs) return true;
    await delay(50);
  }
  rec.timeouts.push('network');
  return false;
}

async function waitFonts(cdp, sessionId, rec, timeoutMs = 3000) {
  const start = Date.now();
  while (Date.now() - start < timeoutMs) {
    try {
      if ((await evaluate(cdp, sessionId, 'document.fonts ? document.fonts.status : "loaded"')) === 'loaded') return true;
    } catch {}
    await delay(60);
  }
  rec.timeouts.push('fonts');
  return false;
}

async function waitAnimations(cdp, sessionId, rec, timeoutMs = 2000) {
  const start = Date.now();
  const expr = `document.getAnimations ? document.getAnimations().filter(a => a.playState === 'running').length : 0`;
  while (Date.now() - start < timeoutMs) {
    try {
      if ((await evaluate(cdp, sessionId, expr)) === 0) return true;
    } catch {}
    await delay(80);
  }
  rec.timeouts.push('animations');
  return false;
}

async function waitTwoFrames(cdp, sessionId) {
  try {
    await evaluate(cdp, sessionId, 'new Promise(resolve => requestAnimationFrame(() => requestAnimationFrame(() => resolve(true))))', 2500);
  } catch {}
}

async function settle(cdp, sessionId, rec, { animations = true } = {}) {
  await waitNetworkIdle(rec);
  await waitFonts(cdp, sessionId, rec);
  if (animations) await waitAnimations(cdp, sessionId, rec);
  await waitTwoFrames(cdp, sessionId);
  if (rec.crashed) throw new Error('页面目标崩了');
}

async function navigateOnce(cdp, sessionId, url, rec, timeoutMs) {
  const load = cdp.waitEvent('Page.loadEventFired', { sessionId, timeoutMs }).catch(err => ({ timeout: err }));
  const r = await cdp.send('Page.navigate', { url }, sessionId, timeoutMs);
  if (r.errorText) throw new Error(`导航失败：${r.errorText}`);
  const lv = await load;
  if (lv && lv.timeout) rec.timeouts.push('load');
  await settle(cdp, sessionId, rec, { animations: true });
}

function navFailure(err, url) {
  if (err && typeof err === 'object') err.navDiagUrl = url;
  return err;
}

async function navigate(cdp, sessionId, url, rec, { first = false } = {}) {
  const timeoutMs = first ? 20000 : 10000;
  try {
    await navigateOnce(cdp, sessionId, url, rec, timeoutMs);
    return;
  } catch (err) {
    if (!first || !/Page\.navigate 超时/.test(String(err && err.message || err))) throw navFailure(err, url);
  }
  rec.timeouts.push('navigate-first');
  try { await cdp.send('Page.stopLoading', {}, sessionId, 3000); } catch {}
  await delay(250);
  try {
    await navigateOnce(cdp, sessionId, url, rec, timeoutMs);
  } catch (err) {
    if (err && typeof err === 'object') err.message += '（首次打开重试一次后仍失败）';
    throw navFailure(err, url);
  }
}

function displayUrl(raw) {
  try {
    const u = new URL(String(raw));
    u.username = '';
    u.password = '';
    return u.href;
  } catch {
    return String(raw || '');
  }
}

function probeHttp(url, timeoutMs = 2500, maxBytes = 4096) {
  return new Promise(resolve => {
    const started = Date.now();
    let finished = false;
    const finish = row => {
      if (finished) return;
      finished = true;
      resolve({ ...row, ms: Date.now() - started });
    };
    let req = null;
    try {
      const u = new URL(url);
      const mod = u.protocol === 'https:' ? https : http;
      req = mod.get(u, { headers: { 'user-agent': 'fac-ui-shots-diagnostics' } }, res => {
        let body = '';
        res.setEncoding('utf8');
        res.on('data', chunk => { if (body.length < maxBytes) body += chunk.slice(0, maxBytes - body.length); });
        res.on('end', () => finish({ status: res.statusCode, body }));
      });
    } catch (err) {
      finish({ error: oneLine(err) });
      return;
    }
    req.on('error', err => finish({ error: oneLine(err) }));
    req.setTimeout(timeoutMs, () => {
      finish({ error: `探测 ${timeoutMs}ms 没回` });
      try { req.destroy(); } catch {}
    });
  });
}

function probeLine(probe) {
  if (probe.status) return `HTTP ${probe.status}（${probe.ms}ms）`;
  return `${probe.error || '没回'}（${probe.ms}ms）`;
}

async function fixtureDiagnostic(targetUrl, cache) {
  const u = new URL(targetUrl);
  const key = u.origin;
  if (cache.has(key)) return cache.get(key);
  const diagUrl = new URL('/__fac_ui_diag', `${u.origin}/`).href;
  const diag = await probeHttp(diagUrl, 2500);
  let out;
  if (diag.status === 200) {
    try {
      const data = JSON.parse(diag.body || '{}');
      const recent = Array.isArray(data.recent) ? data.recent : [];
      const targetPath = u.pathname + u.search;
      const hit = recent.some(x => x && x.path === targetPath);
      const total = Number.isFinite(Number(data.total)) ? Number(data.total) : recent.length;
      const tail = recent.slice(-5).map(x => `${x.method || '?'} ${x.path || '?'}`).join('，');
      out = `诊断端点 200，共收到 ${total} 个请求；目标路径在末尾请求里${hit ? '有' : '没有'}；末尾：${tail || '无'}`;
    } catch {
      out = `诊断端点 200，但回的不是预期 JSON：${oneLine(diag.body || '', 120)}`;
    }
  } else if (diag.status) {
    const direct = await probeHttp(targetUrl, 2000);
    out = `诊断端点 ${probeLine(diag)}；直连目标探测 ${probeLine(direct)}，只能证明截图器自己能到服务，证明不了浏览器那趟有没有到`;
  } else {
    out = `诊断端点没应答：${probeLine(diag)}；服务是不是收到浏览器请求不得而知`;
    cache.set(key, out);
  }
  return out;
}

function pausedLine(rec) {
  const rows = [...rec.paused.values()].slice(0, 8).map(x => `${x.type || '?'} ${displayUrl(x.url)}${x.replyError ? `（回拦截失败：${x.replyError}）` : ''}`);
  return rows.length ? rows.join('；') : '无';
}

function inflightLine(rec) {
  const rows = [...rec.inflight.values()].slice(0, 8).map(displayUrl);
  return rows.length ? rows.join('；') : '无';
}

async function printNavDiagnostics(browser, rec, err) {
  if (!err || !err.navDiagUrl) return;
  try {
    if (!browser.fixtureDiagCache) browser.fixtureDiagCache = new Map();
    const fixture = await fixtureDiagnostic(err.navDiagUrl, browser.fixtureDiagCache);
    const stderr = (browser.stderrTail ? browser.stderrTail() : '').trim();
    console.error([
      '导航诊断：',
      `目标地址：${displayUrl(err.navDiagUrl)}`,
      `拦截里还没回的请求：${pausedLine(rec)}`,
      `网络里还没完的请求：${inflightLine(rec)}`,
      `夹具：${fixture}`,
      `Chrome 的 stderr 末尾：${stderr ? stderr.split('\n').slice(-8).join('\n') : '（空）'}`,
    ].join('\n'));
  } catch (diagErr) {
    console.error(`导航诊断自己没跑成：${oneLine(diagErr)}`);
  }
}

function writeJson(file, value) {
  fs.mkdirSync(path.dirname(file), { recursive: true });
  const tmp = `${file}.tmp-${process.pid}`;
  fs.writeFileSync(tmp, `${JSON.stringify(value, null, 2)}\n`);
  fs.renameSync(tmp, file);
}

function baseEntry(ctx, commit) {
  return {
    file: null, page: ctx.page, state: ctx.state, width: ctx.width, commit,
    time: new Date().toISOString(), error: null, consoleErrors: [], failedRequests: [], external: [], timeouts: [],
  };
}

function finishEntry(entry, rec) {
  entry.consoleErrors = [...rec.consoleErrors];
  entry.failedRequests = [...rec.failedRequests];
  entry.external = [...rec.external];
  entry.timeouts = [...new Set(rec.timeouts)];
  return entry;
}

function failureEntry(ctx, commit, err, rec) {
  const entry = baseEntry(ctx, commit);
  entry.error = oneLine(err);
  return finishEntry(entry, rec);
}

// measure.js 两种写法都认：直接返回数组；或者只定义 uiMeasure（仓库自带的就是），这里带上页面、状态、宽度去调。两样都没有算出错，不当成“没毛病”
function measureExpression(source, ctx) {
  return `(async function(){
    const src = ${JSON.stringify(source)};
    const ctx = ${JSON.stringify({ page: ctx.page, state: ctx.state, width: ctx.width })};
    const arr = async v => {
      v = await v;
      return Array.isArray(v) ? v : (v && Array.isArray(v.default) ? v.default : undefined);
    };
    try {
      const asExpr = await arr((new Function('return (\\n' + src + '\\n);'))());
      if (asExpr) return asExpr;
    } catch (e) {}
    try {
      const asBody = await arr((new Function('return (async function(){\\n' + src + '\\n})()'))());
      if (asBody) return asBody;
      if (typeof globalThis.uiMeasure === 'function') return await arr(globalThis.uiMeasure(ctx));
      return undefined;
    } catch (e) {
      throw new Error('measure.js 执行失败：' + (e && e.message || e));
    }
  })()`;
}

async function runMeasure(cdp, sessionId, source, ctx) {
  const value = await evaluate(cdp, sessionId, measureExpression(source, ctx), 15000);
  if (!Array.isArray(value)) throw new Error('measure.js 没返回数组');
  return value;
}

async function shoot(cdp, sessionId, outDir, ctx, commit, rec, measureSource, measureOut) {
  let fileRel = `shots/${ctx.page}__${ctx.state}__${ctx.width}.png`;
  if (ctx.frame && ctx.frame > 1) fileRel = `shots/${ctx.page}__${ctx.state}__${ctx.width}.f${ctx.frame}.png`;
  const entry = baseEntry(ctx, commit);
  if (ctx.frame) entry.frame = ctx.frame;
  try {
    if (measureSource) {
      try {
        const rows = await runMeasure(cdp, sessionId, measureSource, ctx);
        for (const row of rows) {
          if (!row || typeof row !== 'object' || Array.isArray(row)) continue;
          const enriched = { page: ctx.page, state: ctx.state, width: ctx.width, file: fileRel, ...row };
          if (ctx.frame) enriched.frame = ctx.frame;
          measureOut.push(enriched);
        }
      } catch (err) { entry.measureError = oneLine(err); }
    }
    const shot = await cdp.send('Page.captureScreenshot', { format: 'png', fromSurface: true }, sessionId, 15000);
    fs.mkdirSync(path.join(outDir, 'shots'), { recursive: true });
    fs.writeFileSync(path.join(outDir, fileRel), Buffer.from(shot.data, 'base64'));
    entry.file = fileRel;
  } catch (err) {
    entry.error = oneLine(err);
  }
  return finishEntry(entry, rec);
}

async function enableFetch(cdp, sessionId) {
  await cdp.send('Fetch.enable', { patterns: [{ urlPattern: 'http://*' }, { urlPattern: 'https://*' }] }, sessionId);
}

async function captureState(browser, outDir, base, page, width, state, suffix, commit, measureSource, measureOut, navControl) {
  const rec = makeRecorder();
  const ctx = { page: page.id, state, width };
  let target = null;
  let unwire = () => {};
  try {
    target = await openTarget(browser.client, width);
    unwire = wireSession(browser.client, target.sessionId, rec, base.origin);
    await enableFetch(browser.client, target.sessionId);
    resetCapture(rec);
    const url = stateUrl(base, page.path, suffix);
    const first = navControl.first;
    navControl.first = false;
    await navigate(browser.client, target.sessionId, url, rec, { first });
    return [await shoot(browser.client, target.sessionId, outDir, ctx, commit, rec, measureSource, measureOut)];
  } catch (err) {
    await printNavDiagnostics(browser, rec, err);
    return [failureEntry(ctx, commit, err, rec)];
  } finally {
    unwire();
    await closeTarget(browser.client, target);
  }
}

async function waitForSelector(cdp, sessionId, selector, timeoutMs = 5000) {
  const start = Date.now();
  const expr = `!!document.querySelector(${JSON.stringify(selector)})`;
  while (Date.now() - start < timeoutMs) {
    if (await evaluate(cdp, sessionId, expr).catch(() => false)) return;
    await delay(80);
  }
  throw new Error(`等选择器超时：${selector}`);
}

async function clickSelector(cdp, sessionId, selector) {
  await waitForSelector(cdp, sessionId, selector);
  const expr = `(function(){
    const el = document.querySelector(${JSON.stringify(selector)});
    if (!el) return false;
    el.scrollIntoView({block:'center', inline:'center'});
    el.click();
    return true;
  })()`;
  if (!(await evaluate(cdp, sessionId, expr))) throw new Error(`点不到选择器：${selector}`);
}

async function runAction(cdp, sessionId, action) {
  if (!action || typeof action !== 'object') throw new Error('步骤里有不是对象的动作');
  if (typeof action.click === 'string') return clickSelector(cdp, sessionId, action.click);
  if (typeof action.wait === 'string') return waitForSelector(cdp, sessionId, action.wait);
  throw new Error(`不认识的动作：${Object.keys(action).join(',') || '空对象'}`);
}

function frameCount(step) {
  if (step.frames === true) return 5;
  const n = Number(step.frames || 1);
  if (!Number.isFinite(n) || n <= 1) return 1;
  return Math.min(10, Math.floor(n));
}

async function captureSteps(browser, outDir, base, page, width, commit, measureSource, measureOut, navControl) {
  if (!page.steps.length) return [];
  const rec = makeRecorder();
  let target = null;
  let unwire = () => {};
  const entries = [];
  try {
    target = await openTarget(browser.client, width);
    unwire = wireSession(browser.client, target.sessionId, rec, base.origin);
    await enableFetch(browser.client, target.sessionId);
    resetCapture(rec);
    const normal = page.states.find(([s]) => s === 'normal');
    const first = navControl.first;
    navControl.first = false;
    await navigate(browser.client, target.sessionId, stateUrl(base, page.path, normal ? normal[1] : ''), rec, { first });
  } catch (err) {
    await printNavDiagnostics(browser, rec, err);
    for (const step of page.steps) entries.push(failureEntry({ page: page.id, state: step.id, width }, commit, err, rec));
    unwire();
    await closeTarget(browser.client, target);
    return entries;
  }
  for (const step of page.steps) {
    resetCapture(rec);
    const ctx = { page: page.id, state: step.id, width };
    try {
      for (const action of step.do) await runAction(browser.client, target.sessionId, action);
      const frames = frameCount(step);
      if (frames > 1) {
        await settle(browser.client, target.sessionId, rec, { animations: false });
        for (let i = 1; i <= frames; i++) {
          if (i > 1) {
            try { await evaluate(browser.client, target.sessionId, 'new Promise(resolve => requestAnimationFrame(() => resolve(true)))', 2000); } catch {}
          }
          entries.push(await shoot(browser.client, target.sessionId, outDir, { ...ctx, frame: i }, commit, rec, measureSource, measureOut));
        }
      } else {
        await settle(browser.client, target.sessionId, rec, { animations: true });
        entries.push(await shoot(browser.client, target.sessionId, outDir, ctx, commit, rec, measureSource, measureOut));
      }
    } catch (err) {
      entries.push(failureEntry(ctx, commit, err, rec));
      break;
    }
  }
  unwire();
  await closeTarget(browser.client, target);
  return entries;
}

function summarize(entries) {
  const bad = entries.filter(e => e.error);
  const good = entries.length - bad.length;
  const why = bad.map(e => `${e.page}/${e.state}/${e.width}${e.frame ? `帧${e.frame}` : ''}: ${oneLine(e.error, 90)}`).join('；');
  return { good, bad: bad.length, line: `总结：${good} 张成，${bad.length} 张坏${bad.length ? `（${why}）` : ''}` };
}

function loopbackHost(hostname) {
  const h = String(hostname || '').toLowerCase().replace(/^\[/, '').replace(/\]$/, '');
  return h === 'localhost' || h.endsWith('.localhost') || h === '::1' || /^127\.\d+\.\d+\.\d+$/.test(h);
}

async function run(argv) {
  let opts;
  try { opts = parseArgs(argv); } catch (err) {
    usage();
    console.error(err.message);
    return 2;
  }
  let spec;
  try { spec = readList(opts.list, opts.only); } catch (err) {
    console.error(err.message);
    return 2;
  }
  const outDir = path.resolve(opts.out);
  fs.mkdirSync(path.join(outDir, 'shots'), { recursive: true });
  const commit = detectCommit(opts.commit);
  const measurePath = path.join(HERE, 'measure.js');
  let measureSource = null;
  try { measureSource = fs.readFileSync(measurePath, 'utf8'); } catch {
    console.error('没有 scripts/ui/measure.js，跳过量数');
  }
  let browser = null;
  try {
    const chromeArgs = loopbackHost(spec.base.hostname) ? ['--no-proxy-server'] : [];
    browser = await launchChrome({ extraArgs: chromeArgs });
  } catch (err) {
    console.error(err.message);
    console.log(`总结：0 张成，0 张坏（浏览器不可用：${oneLine(err, 100)}）`);
    return 2;
  }
  const entries = [];
  const measureOut = [];
  const navControl = { first: true };
  try {
    for (const page of spec.pages) {
      for (const width of spec.widths) {
        for (const [state, suffix] of page.states) {
          entries.push(...await captureState(browser, outDir, spec.base, page, width, state, suffix, commit, measureSource, measureOut, navControl));
        }
        entries.push(...await captureSteps(browser, outDir, spec.base, page, width, commit, measureSource, measureOut, navControl));
      }
    }
  } finally {
    try { if (browser) await browser.close(); } catch {}
  }
  writeJson(path.join(outDir, 'manifest.json'), entries);
  writeJson(path.join(outDir, 'measure.json'), measureOut);
  const sum = summarize(entries);
  console.log(sum.line);
  return sum.bad ? 1 : 0;
}

run(process.argv.slice(2)).then(code => { process.exitCode = code; }).catch(err => {
  console.error(oneLine(err, 400));
  process.exitCode = 2;
});
