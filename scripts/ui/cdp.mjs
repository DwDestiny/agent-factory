#!/usr/bin/env node
// 找本机 Chrome/Chromium，无头启动并用 node 自带 WebSocket 连 DevTools，关闭时按进程号收尾。
import { spawn, execFileSync } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import process from 'node:process';
import { fileURLToPath, pathToFileURL } from 'node:url';

const EXEC_NAMES = new Set(['chrome', 'chromium', 'headless_shell', 'Google Chrome', 'Chromium']);

function executable(file) {
  try {
    const st = fs.statSync(file);
    return st.isFile() && (process.platform === 'win32' || (st.mode & 0o111) !== 0);
  } catch {
    return false;
  }
}

function resolveCommand(cmd, env = process.env) {
  if (!cmd) return null;
  if (cmd.includes('/') || cmd.includes('\\')) return executable(cmd) ? path.resolve(cmd) : null;
  for (const dir of String(env.PATH || '').split(path.delimiter)) {
    if (!dir) continue;
    const p = path.join(dir, cmd);
    if (executable(p)) return p;
  }
  return null;
}

function scanTree(root, depth, out) {
  if (!root || depth < 0) return;
  let entries;
  try { entries = fs.readdirSync(root, { withFileTypes: true }); } catch { return; }
  for (const ent of entries) {
    const p = path.join(root, ent.name);
    let isDir = ent.isDirectory();
    if (ent.isSymbolicLink()) {
      try { isDir = fs.statSync(p).isDirectory(); } catch { isDir = false; }
    }
    if (isDir) {
      if (depth > 0) scanTree(p, depth - 1, out);
    } else if (EXEC_NAMES.has(ent.name) && executable(p)) out.push(p);
  }
}

export function chromeCandidates({ env = process.env, platform = process.platform, home = os.homedir() } = {}) {
  const out = [];
  const add = p => { if (p && !out.includes(p)) out.push(p); };
  if (env.FAC_CHROME) {
    const direct = env.FAC_CHROME.includes('/') || env.FAC_CHROME.includes('\\') ? env.FAC_CHROME : resolveCommand(env.FAC_CHROME, env);
    if (direct) add(direct);
    return out;
  }
  for (const name of ['google-chrome', 'google-chrome-stable', 'chromium', 'chromium-browser', 'chrome']) add(resolveCommand(name, env));
  for (const p of [
    '/usr/bin/google-chrome', '/usr/bin/google-chrome-stable', '/usr/bin/chromium', '/usr/bin/chromium-browser',
    '/opt/google/chrome/chrome', '/snap/bin/chromium',
  ]) add(executable(p) ? p : null);
  if (platform === 'darwin') {
    for (const p of [
      '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome',
      '/Applications/Chromium.app/Contents/MacOS/Chromium',
      path.join(home, 'Applications/Google Chrome.app/Contents/MacOS/Google Chrome'),
      path.join(home, 'Applications/Chromium.app/Contents/MacOS/Chromium'),
    ]) add(executable(p) ? p : null);
  }
  const roots = [];
  if (env.PLAYWRIGHT_BROWSERS_PATH) roots.push(env.PLAYWRIGHT_BROWSERS_PATH);
  roots.push(platform === 'darwin' ? path.join(home, 'Library/Caches/ms-playwright') : path.join(home, '.cache/ms-playwright'));
  for (const key of ['AGENT_BROWSER_CACHE_DIR', 'AGENT_BROWSER_HOME', 'AGENT_BROWSER_DATA_DIR']) if (env[key]) roots.push(env[key]);
  roots.push(
    path.join(home, '.cache/agent-browser'), path.join(home, '.agent-browser'), path.join(home, '.local/share/agent-browser'),
    path.join(home, '.config/agent-browser'),
  );
  for (const root of roots) scanTree(root, 7, out);
  return [...new Set(out)];
}

export function findChrome(opts = {}) {
  const env = opts.env || process.env;
  if (env.FAC_CHROME) {
    const p = chromeCandidates(opts)[0];
    if (!p) throw new Error(`FAC_CHROME 指向的 Chrome/Chromium 不可执行：${env.FAC_CHROME}`);
    return p;
  }
  return chromeCandidates(opts)[0] || null;
}

export class CDPClient {
  constructor(ws) {
    this.ws = ws;
    this.nextId = 0;
    this.pending = new Map();
    this.waiters = [];
    this.listeners = new Map();
    this.closed = false;
    ws.addEventListener('message', ev => this.onMessage(ev));
    ws.addEventListener('close', () => this.onClose(new Error('DevTools WebSocket 关上了')));
    ws.addEventListener('error', () => {});
  }

  static connect(url, timeoutMs = 5000) {
    if (typeof WebSocket === 'undefined') {
      return Promise.reject(new Error('node 没有自带 WebSocket：要 node 22 以上'));
    }
    return new Promise((resolve, reject) => {
      const ws = new WebSocket(url);
      const timer = setTimeout(() => {
        try { ws.close(); } catch {}
        reject(new Error('连 DevTools 超时'));
      }, timeoutMs);
      ws.addEventListener('open', () => {
        clearTimeout(timer);
        resolve(new CDPClient(ws));
      }, { once: true });
      ws.addEventListener('error', () => {
        clearTimeout(timer);
        reject(new Error('连不上 DevTools WebSocket'));
      }, { once: true });
    });
  }

  onMessage(ev) {
    let msg;
    try { msg = JSON.parse(typeof ev.data === 'string' ? ev.data : String(ev.data)); } catch { return; }
    if (msg.id) {
      const p = this.pending.get(msg.id);
      if (!p) return;
      this.pending.delete(msg.id);
      clearTimeout(p.timer);
      if (msg.error) p.reject(new Error(`${p.method}：${msg.error.message || JSON.stringify(msg.error)}`));
      else p.resolve(msg.result || {});
      return;
    }
    if (!msg.method) return;
    const cbs = this.listeners.get(msg.method);
    if (cbs) for (const cb of [...cbs]) {
      try { cb(msg); } catch {}
    }
    this.waiters = this.waiters.filter(w => {
      if (w.method !== msg.method) return true;
      if (w.sessionId && w.sessionId !== msg.sessionId) return true;
      if (w.predicate && !w.predicate(msg)) return true;
      clearTimeout(w.timer);
      w.resolve(msg);
      return false;
    });
  }

  onClose(err) {
    if (this.closed) return;
    this.closed = true;
    for (const p of this.pending.values()) {
      clearTimeout(p.timer);
      p.reject(err);
    }
    this.pending.clear();
    for (const w of this.waiters) {
      clearTimeout(w.timer);
      w.reject(err);
    }
    this.waiters = [];
  }

  send(method, params = {}, sessionId = undefined, timeoutMs = 10000) {
    if (this.closed) return Promise.reject(new Error('DevTools WebSocket 已关'));
    const id = ++this.nextId;
    const msg = { id, method, params };
    if (sessionId) msg.sessionId = sessionId;
    return new Promise((resolve, reject) => {
      const timer = setTimeout(() => {
        this.pending.delete(id);
        reject(new Error(`${method} 超时`));
      }, timeoutMs);
      this.pending.set(id, { resolve, reject, timer, method });
      try { this.ws.send(JSON.stringify(msg)); } catch (err) {
        clearTimeout(timer);
        this.pending.delete(id);
        reject(err);
      }
    });
  }

  addListener(method, cb) {
    if (!this.listeners.has(method)) this.listeners.set(method, new Set());
    this.listeners.get(method).add(cb);
    return () => this.listeners.get(method)?.delete(cb);
  }

  waitEvent(method, { sessionId = undefined, timeoutMs = 10000, predicate = undefined } = {}) {
    if (this.closed) return Promise.reject(new Error('DevTools WebSocket 已关'));
    return new Promise((resolve, reject) => {
      const w = { method, sessionId, predicate, resolve, reject, timer: null };
      w.timer = setTimeout(() => {
        this.waiters = this.waiters.filter(x => x !== w);
        reject(new Error(`等 ${method} 超时`));
      }, timeoutMs);
      this.waiters.push(w);
    });
  }

  close() {
    if (this.closed) return;
    try { this.ws.close(); } catch {}
    this.onClose(new Error('DevTools WebSocket 已关'));
  }
}

function waitChildExit(child, timeoutMs) {
  if (child.exitCode !== null || child.signalCode !== null) return Promise.resolve(true);
  return new Promise(resolve => {
    const timer = setTimeout(() => {
      child.removeListener('exit', done);
      resolve(false);
    }, timeoutMs);
    function done() {
      clearTimeout(timer);
      resolve(true);
    }
    child.once('exit', done);
  });
}

export class ChromeBrowser {
  constructor({ child, userDir, client, chromePath, detached, stderrTail = null }) {
    this.child = child;
    this.pid = child.pid;
    this.userDir = userDir;
    this.client = client;
    this.chromePath = chromePath;
    this.detached = !!detached;
    this.stderrTail = stderrTail || (() => '');
    this.closed = false;
    this.exitCleanup = () => {
      if (this.closed) return;
      try { killChrome(this); } catch {}
      try { fs.rmSync(this.userDir, { recursive: true, force: true }); } catch {}
    };
    process.on('exit', this.exitCleanup);
  }

  async close() {
    if (this.closed) return;
    this.closed = true;
    process.removeListener('exit', this.exitCleanup);
    try { this.client.close(); } catch {}
    if (this.pid) {
      try { process.kill(this.detached ? -this.pid : this.pid, 'SIGTERM'); } catch {}
      if (this.child.exitCode === null && this.child.signalCode === null) {
        await waitChildExit(this.child, 1800);
      }
      try { process.kill(this.detached ? -this.pid : this.pid, 'SIGKILL'); } catch {}
      await waitChildExit(this.child, 2000);
    }
    await removeDir(this.userDir);
  }
}

function killChrome(b) {
  if (!b.pid) return;
  try { process.kill(b.detached ? -b.pid : b.pid, 'SIGKILL'); } catch {}
  try { process.kill(b.pid, 'SIGKILL'); } catch {}
}

const delayMs = ms => new Promise(resolve => setTimeout(resolve, ms));

async function removeDir(dir, tries = 30) {
  for (let i = 0; i < tries; i++) {
    try { fs.rmSync(dir, { recursive: true, force: true }); } catch {}
    if (!fs.existsSync(dir)) return true;
    await delayMs(100);
  }
  return !fs.existsSync(dir);
}

export async function launchChrome({ chromePath = null, timeoutMs = 30000, extraArgs = [] } = {}) {
  if (typeof WebSocket === 'undefined') throw new Error('node 没有自带 WebSocket：要 node 22 以上');
  const resolved = chromePath || findChrome();
  if (!resolved) throw new Error('找不到本机的 Chrome 或 Chromium：可设 FAC_CHROME=<路径>');
  const userDir = fs.mkdtempSync(path.join(os.tmpdir(), 'fac-ui-chrome-'));
  const args = [
    '--headless', '--disable-gpu', '--disable-dev-shm-usage', '--hide-scrollbars', '--mute-audio',
    '--no-first-run', '--no-default-browser-check', '--disable-extensions', '--disable-background-networking',
    '--disable-component-update', '--disable-sync', '--metrics-recording-only',
    // 不碰系统钥匙串：macOS 上没人点“允许”，读 cookie 会一直等，所有网络请求跟着卡住
    '--use-mock-keychain', '--password-store=basic',
    '--remote-debugging-address=127.0.0.1', '--remote-debugging-port=0', `--user-data-dir=${userDir}`,
    ...extraArgs, 'about:blank',
  ];
  if (process.getuid && process.getuid() === 0) args.unshift('--no-sandbox');
  const detached = process.platform !== 'win32';
  const child = spawn(resolved, args, { stdio: ['ignore', 'ignore', 'pipe'], detached });
  let stderr = '';
  const keepStderr = chunk => {
    stderr = (stderr + chunk.toString()).slice(-12000);
  };
  let browser = null;
  try {
    const wsUrl = await new Promise((resolve, reject) => {
      const timer = setTimeout(() => reject(new Error(`Chrome 没能在 ${timeoutMs}ms 内开出 DevTools${stderr ? '：' + stderr.trim().slice(-400) : ''}`)), timeoutMs);
      child.stderr.on('data', chunk => {
        keepStderr(chunk);
        const m = stderr.match(/DevTools listening on (ws:\/\/\S+)/);
        if (m) {
          clearTimeout(timer);
          resolve(m[1]);
        }
      });
      child.once('error', err => {
        clearTimeout(timer);
        reject(err);
      });
      child.once('exit', (code, signal) => {
        clearTimeout(timer);
        reject(new Error(`Chrome 启动后退出（code=${code} signal=${signal}）${stderr ? '：' + stderr.trim().slice(-400) : ''}`));
      });
    });
    const client = await CDPClient.connect(wsUrl, Math.min(timeoutMs, 5000));
    browser = new ChromeBrowser({ child, userDir, client, chromePath: resolved, detached, stderrTail: () => stderr.slice(-1600) });
    return browser;
  } catch (err) {
    if (!browser) {
      try { if (child.pid) process.kill(detached ? -child.pid : child.pid, 'SIGKILL'); } catch {}
      try { if (child.pid) process.kill(child.pid, 'SIGKILL'); } catch {}
      await waitChildExit(child, 800);
      await removeDir(userDir);
    }
    throw err;
  }
}

function usage() {
  console.error('用法：cdp.mjs --check|--smoke');
}

async function main(argv) {
  if (argv[0] === '--check') {
    const p = findChrome();
    if (!p) throw new Error('找不到本机的 Chrome 或 Chromium：可设 FAC_CHROME=<路径>');
    let version = '';
    try { version = execFileSync(p, ['--version'], { encoding: 'utf8', timeout: 3000 }).trim(); } catch {}
    console.log(`CDP_CHROME ${p}${version ? ` ${version}` : ''}`);
    return;
  }
  if (argv[0] === '--smoke') {
    const b = await launchChrome();
    console.log(`CDP_OK pid=${b.pid} userDir=${b.userDir}`);
    const pid = b.pid;
    const dir = b.userDir;
    await b.close();
    console.log(`CDP_CLOSED pid=${pid} userDirGone=${fs.existsSync(dir) ? 'no' : 'yes'}`);
    return;
  }
  usage();
  process.exitCode = 2;
}

if (process.argv[1] && fileURLToPath(import.meta.url) === path.resolve(process.argv[1])) {
  main(process.argv.slice(2)).catch(err => {
    console.error(err && err.message ? err.message : String(err));
    process.exitCode = 1;
  });
}
