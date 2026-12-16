echo "== UI 截图"
# fac ui 的转发和清单截图。真浏览器用例要 node 22+ 和本机 Chrome/Chromium；没有就跳过并照实说，不算红。
ui_out="$T/ui-fac.out"
bash "$H/scripts/fac" ui >"$ui_out" 2>&1; ui_rc=$?
[ "$ui_rc" -ne 0 ] && has "$(cat "$ui_out")" cdp && has "$(cat "$ui_out")" 找本机 && has "$(cat "$ui_out")" shots && has "$(cat "$ui_out")" 按 ui.json; ok "fac ui 不带名字时列出已有子命令和第一行说明" $?
bash "$H/scripts/fac" ui no-such >"$ui_out" 2>&1; ui_rc=$?
[ "$ui_rc" -ne 0 ] && has "$(cat "$ui_out")" 没有这个界面子命令 && has "$(cat "$ui_out")" shots; ok "fac ui 名字不对时报错并列清单" $?
bash "$H/scripts/fac" ui ../shots >"$ui_out" 2>&1; ui_rc=$?
[ "$ui_rc" -ne 0 ] && has "$(cat "$ui_out")" 用法; ok "fac ui 子命令名不许穿目录" $?
bash "$H/scripts/fac" ui shots --help >"$ui_out" 2>&1; ui_rc=$?
[ "$ui_rc" = 0 ] && has "$(cat "$ui_out")" '用法：shots.mjs --list ui.json --out'; ok "fac ui shots 把参数转给 scripts/ui/shots.mjs" $?

ui_node_ok() { "$1" -e 'process.exit(Number(process.versions.node.split(".")[0]) >= 22 ? 0 : 1)' >/dev/null 2>&1; }
ui_find_node() {
  local c
  c="$(command -v node 2>/dev/null || true)"
  if [ -n "$c" ] && ui_node_ok "$c"; then printf '%s\n' "$c"; return 0; fi
  for c in "${NVM_DIR:-$HOME/.nvm}"/versions/node/*/bin/node /usr/local/bin/node /opt/homebrew/bin/node; do
    [ -x "$c" ] || continue
    if ui_node_ok "$c"; then printf '%s\n' "$c"; return 0; fi
  done
  return 1
}
UI_NODE="$(ui_find_node 2>/dev/null || true)"
UI_CHROME_OK=0
if [ -n "$UI_NODE" ] && "$UI_NODE" "$H/scripts/ui/cdp.mjs" --check >"$T/cdp-check.out" 2>&1; then UI_CHROME_OK=1; fi
if [ -z "$UI_NODE" ] || [ "$UI_CHROME_OK" != 1 ]; then
  why=""
  [ -z "$UI_NODE" ] && why="没有 node 22 以上"
  [ -z "$why" ] && why="找不到 Chrome/Chromium" || why="${why}，找不到 Chrome/Chromium"
  echo "  跳过 UI 截图真浏览器用例：$why"
  ok "跳过 UI 截图真浏览器用例：$why" 0
else
  ui_smoke="$("$UI_NODE" "$H/scripts/ui/cdp.mjs" --smoke 2>&1)"; ui_rc=$?
  ui_pid="$(printf '%s\n' "$ui_smoke" | sed -n 's/^CDP_OK pid=\([0-9][0-9]*\).*$/\1/p')"
  ui_dir="$(printf '%s\n' "$ui_smoke" | sed -n 's/^CDP_OK pid=[0-9][0-9]* userDir=//p')"
  ui_alive=1; [ -n "$ui_pid" ] && kill -0 "$ui_pid" 2>/dev/null && ui_alive=0
  [ "$ui_rc" = 0 ] && has "$ui_smoke" CDP_CLOSED && has "$ui_smoke" userDirGone=yes && [ -n "$ui_pid" ] && [ -n "$ui_dir" ] && [ ! -e "$ui_dir" ] && [ "$ui_alive" = 1 ]; ok "cdp 找得到 Chrome，无头连 DevTools，关闭后进程和临时用户目录都收掉" $?

  mkdir -p "$T/fakehome/.cache/ms-playwright/chromium-1/chrome-linux" "$T/fakehome/.agent-browser/chrome/123/chrome-linux" "$T/fakehome/Applications/Google Chrome.app/Contents/MacOS" "$T/fakebin"
  printf '#!/bin/sh\nexit 0\n' > "$T/fakehome/.cache/ms-playwright/chromium-1/chrome-linux/chrome"
  printf '#!/bin/sh\nexit 0\n' > "$T/fakehome/.agent-browser/chrome/123/chrome-linux/chrome"
  printf '#!/bin/sh\nexit 0\n' > "$T/fakehome/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
  printf '#!/bin/sh\nexit 0\n' > "$T/fakebin/chrome-custom"
  chmod +x "$T/fakehome/.cache/ms-playwright/chromium-1/chrome-linux/chrome" "$T/fakehome/.agent-browser/chrome/123/chrome-linux/chrome" "$T/fakehome/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" "$T/fakebin/chrome-custom"
  cat > "$T/ui-scan-test.mjs" <<'JS'
import { pathToFileURL } from 'node:url';
const mod = await import(pathToFileURL(process.argv[2]).href);
const home = process.argv[3];
const env = { PATH: '/none' };
console.log('---linux');
console.log(mod.chromeCandidates({ env, home, platform: 'linux' }).join('\n'));
console.log('---darwin');
console.log(mod.chromeCandidates({ env, home, platform: 'darwin' }).join('\n'));
console.log('---fac');
console.log('FAC=' + mod.findChrome({ env: { PATH: '/none', FAC_CHROME: process.argv[4] }, home, platform: 'linux' }));
JS
  ui_candidates="$("$UI_NODE" "$T/ui-scan-test.mjs" "$H/scripts/ui/cdp.mjs" "$T/fakehome" "$T/fakebin/chrome-custom" 2>&1)"; ui_rc=$?
  [ "$ui_rc" = 0 ] && has "$ui_candidates" '/.cache/ms-playwright/chromium-1/chrome-linux/chrome' && has "$ui_candidates" '/.agent-browser/chrome/123/chrome-linux/chrome' && has "$ui_candidates" 'Applications/Google Chrome.app/Contents/MacOS/Google Chrome' && has "$ui_candidates" "FAC=$T/fakebin/chrome-custom"; ok "cdp 的 Chrome 搜索：FAC_CHROME 优先，常见位置外还找 playwright、agent-browser 和 macOS 应用" $?

  mkdir -p "$T/uifix"
  cat > "$T/uifix/server.py" <<'PY'
import json
import socketserver
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import urlparse, parse_qs

class LoopbackHTTPServer(ThreadingHTTPServer):
    def server_bind(self):
        socketserver.TCPServer.server_bind(self)
        self.server_name = '127.0.0.1'
        self.server_port = self.server_address[1]

class H(BaseHTTPRequestHandler):
    def log_message(self, *a): pass
    def address_string(self): return self.client_address[0]
    def send(self, code, body, ctype='text/html; charset=utf-8'):
        b = body.encode()
        self.send_response(code)
        self.send_header('content-type', ctype)
        self.send_header('content-length', str(len(b)))
        self.end_headers()
        self.wfile.write(b)
    def do_GET(self):
        u = urlparse(self.path)
        with self.server.lock:
            self.server.seen.append({'method': 'GET', 'path': self.path, 'at': round(time.time(), 3)})
            self.server.total += 1
            del self.server.seen[:-200]
        if u.path == '/__fac_ui_diag':
            with self.server.lock:
                recent = list(self.server.seen)
                total = self.server.total
            self.send(200, json.dumps({'total': total, 'recent': recent[-30:]}), 'application/json; charset=utf-8')
            return
        q = parse_qs(u.query)
        mock = (q.get('mock') or [''])[0]
        if u.path == '/slow-data':
            time.sleep(1.2)
            self.send(200, 'SLOW_READY', 'text/plain; charset=utf-8')
            return
        if u.path == '/missing':
            self.send(404, 'missing', 'text/plain; charset=utf-8')
            return
        if u.path == '/close':
            self.connection.close()
            return
        if u.path != '/':
            self.send(404, 'no', 'text/plain; charset=utf-8')
            return
        code = 200
        extra = ''
        if mock == 'empty':
            body = '<h1>空状态</h1><p style="color:#eee;background:#fff">现在没有要跟进的人</p>'
        elif mock == 'slow':
            body = '<h1>加载</h1><div id=slow>加载中</div><script>fetch("/slow-data").then(r=>r.text()).then(t=>{document.querySelector("#slow").textContent=t})</script>'
        elif mock == 'error':
            code = 500
            body = '<h1>出错了，请稍后再试</h1>'
            extra = '<script>console.error("fixture console boom");fetch("/missing")</script>'
        elif mock == 'outside':
            body = '<h1>准备跳走</h1><script>setTimeout(function(){location.href="http://example.invalid/"},30)</script>'
        elif mock == 'late':
            with self.server.lock:
                first_late = not self.server.late_done
                self.server.late_done = True
            if first_late:
                time.sleep(8)
            body = '<h1>LATE_READY</h1>'
        elif mock == 'hang':
            time.sleep(90)
            return
        else:
            body = '''<h1>首页</h1><button id="open-detail">打开详情</button><div id="detail" hidden>详情弹层</div>
<style>#detail{position:fixed;inset:30%;background:white;border:2px solid #333;animation:pop .45s}@keyframes pop{from{opacity:0}to{opacity:1}}</style>
<script>document.querySelector('#open-detail').onclick=function(){document.querySelector('#detail').hidden=false}</script>'''
        self.send(code, '<!doctype html><meta charset=utf-8><link rel=icon href=data:>' + body + extra)

s = LoopbackHTTPServer(('127.0.0.1', 0), H)
s.lock = threading.Lock()
s.seen = []
s.total = 0
s.late_done = False
print('READY', flush=True)
print(s.server_port, flush=True)
s.serve_forever()
PY
  python3 "$T/uifix/server.py" >"$T/uifix/port.txt" 2>"$T/uifix/server.err" & ui_spid=$!
  ui_port=""; ui_n=0
  while [ "$ui_n" -lt 300 ]; do
    ui_port="$(tail -1 "$T/uifix/port.txt" 2>/dev/null | tr -d '[:space:]')"
    case "$ui_port" in ''|*[!0-9]*) ui_port="";; *) break;; esac
    kill -0 "$ui_spid" 2>/dev/null || break
    ui_n=$((ui_n+1)); sleep 0.1
  done
  [ -n "$ui_port" ] || echo "  夹具没起来：$(tail -5 "$T/uifix/server.err" 2>/dev/null | tr '\n' ' ')" >&2
  [ -n "$ui_port" ]; ok "本地小静态页夹具起来了" $?
  if [ -n "$ui_port" ]; then
    cat > "$T/uifix/ui-main.json" <<EOF
{"base":"http://127.0.0.1:$ui_port","widths":[390,1440],"pages":[
{"id":"home","path":"/","states":{"normal":"","empty":"?mock=empty","slow":"?mock=slow","error":"?mock=error","outside":"?mock=outside"},"steps":[{"id":"open-detail","frames":5,"do":[{"click":"#open-detail"},{"wait":"#detail:not([hidden])"}]}]},
{"id":"bad","path":"/close","states":{"normal":""}}
]}
EOF
    cat > "$T/uifix/ui-tiny.json" <<EOF
{"base":"http://127.0.0.1:$ui_port","widths":[390],"pages":[
{"id":"home","path":"/","states":{"normal":""}},
{"id":"bad","path":"/close","states":{"normal":""}}
]}
EOF
    cat > "$T/uifix/ui-slow.json" <<EOF
{"base":"http://127.0.0.1:$ui_port","widths":[390],"pages":[{"id":"home","path":"/","states":{"slow":"?mock=slow"}}]}
EOF
    cat > "$T/uifix/ui-late.json" <<EOF
{"base":"http://127.0.0.1:$ui_port","widths":[390],"pages":[{"id":"late","path":"/","states":{"normal":"?mock=late"}}]}
EOF
    cat > "$T/uifix/ui-hang.json" <<EOF
{"base":"http://127.0.0.1:$ui_port","widths":[390],"pages":[{"id":"warm","path":"/","states":{"normal":""}},{"id":"hang","path":"/","states":{"normal":"?mock=hang"}}]}
EOF
    ui_ndir="$(dirname "$UI_NODE")"
    PATH="$ui_ndir:$PATH" bash "$H/scripts/fac" ui shots --list "$T/uifix/ui-main.json" --out "$T/out-main" --commit abc123 >"$T/ui-main.out" 2>&1; ui_main_rc=$?
    python3 - "$T/out-main" <<'PY' >"$T/ui-main.pyout" 2>&1
import json, os, sys
root = sys.argv[1]
entries = json.load(open(os.path.join(root, 'manifest.json'), encoding='utf-8'))
assert len(entries) == 22, len(entries)
need = {'file','page','state','width','commit','time','error'}
assert all(need <= set(x) for x in entries)
assert all(x['commit'] == 'abc123' for x in entries)
bad = [x for x in entries if x['error']]
assert len(bad) == 2 and all(x['page'] == 'bad' and x['state'] == 'normal' for x in bad), bad
home = [x for x in entries if x['page'] == 'home']
assert len(home) == 20 and all(not x['error'] for x in home)
assert all(x['file'] and os.path.exists(os.path.join(root, x['file'])) for x in home)
for width in (390, 1440):
    states = {x['state'] for x in home if x['width'] == width and x['state'] != 'open-detail'}
    assert states == {'normal','empty','slow','error','outside'}, (width, states)
    frames = [x for x in home if x['width'] == width and x['state'] == 'open-detail']
    assert len(frames) == 5 and sorted(x.get('frame') for x in frames) == [1,2,3,4,5]
err = next(x for x in home if x['state'] == 'error' and x['width'] == 390)
assert any(x.get('status') == 500 for x in err['failedRequests'])
assert any(x.get('status') == 404 for x in err['failedRequests'])
assert any('fixture console boom' in x.get('text','') for x in err['consoleErrors'])
out = next(x for x in home if x['state'] == 'outside' and x['width'] == 390)
assert any('example.invalid' in x.get('url','') and x.get('action') == 'blocked' for x in out['external'])
rows = json.load(open(os.path.join(root, 'measure.json'), encoding='utf-8'))   # 仓库自带的 measure.js 真的被调到：空状态那行浅灰字量得出来
assert any(r['kind'] == 'contrast' and r['state'] == 'empty' and r['width'] == 390 and '现在没有要跟进的人' in r['text'] for r in rows), rows
assert not any(x.get('measureError') for x in entries), [x.get('measureError') for x in entries]
PY
    ui_main_pyrc=$?
    ui_main_text="$(cat "$T/ui-main.out")"
    [ "$ui_main_rc" = 1 ] && [ "$ui_main_pyrc" = 0 ] && has "$ui_main_text" '总结：20 张成，2 张坏' && has "$ui_main_text" 'bad/normal'; r=$?; [ $r = 0 ] || { echo "--18 main rc=$ui_main_rc py=$ui_main_pyrc--"; tail -3 "$T/ui-main.pyout" "$T/ui-main.out"; }
    [ $r = 0 ]; ok "按清单截每页每状态每宽度、steps 连拍 5 帧；控制台和失败请求进 manifest；坏页隔离开；外链只记不访问；自带的量数真的跑到，量得出看不清的字" $?

    "$UI_NODE" "$H/scripts/ui/shots.mjs" --list "$T/uifix/ui-late.json" --out "$T/out-late" --commit abc123 >"$T/ui-late.out" 2>&1; ui_late_rc=$?
    python3 - "$T/out-late" <<'PY' >"$T/ui-late.pyout" 2>&1
import json, os, sys
entries = json.load(open(os.path.join(sys.argv[1], 'manifest.json'), encoding='utf-8'))
assert len(entries) == 1 and not entries[0]['error'] and entries[0]['file'] and os.path.exists(os.path.join(sys.argv[1], entries[0]['file']))
PY
    ui_late_pyrc=$?
    [ "$ui_late_rc" = 0 ] && [ "$ui_late_pyrc" = 0 ] && has "$(cat "$T/ui-late.out")" '总结：1 张成，0 张坏'; ok "夹具晚 8 秒回第一个请求，首次打开放宽限时后截图照样成功" $?

    "$UI_NODE" "$H/scripts/ui/shots.mjs" --list "$T/uifix/ui-hang.json" --out "$T/out-hang" --commit abc123 >"$T/ui-hang.out" 2>&1; ui_hang_rc=$?
    python3 - "$T/out-hang" <<'PY' >"$T/ui-hang.pyout" 2>&1
import json, os, sys
entries = json.load(open(os.path.join(sys.argv[1], 'manifest.json'), encoding='utf-8'))
assert len(entries) == 2, entries
assert entries[0]['page'] == 'warm' and not entries[0]['error']
assert entries[1]['page'] == 'hang' and 'Page.navigate 超时' in entries[1]['error']
PY
    ui_hang_pyrc=$?
    ui_hang_text="$(cat "$T/ui-hang.out")"
    [ "$ui_hang_rc" = 1 ] && [ "$ui_hang_pyrc" = 0 ] && has "$ui_hang_text" '目标地址：' && has "$ui_hang_text" '拦截里还没回的请求：' && has "$ui_hang_text" '夹具：' && has "$ui_hang_text" 'GET /?mock=hang' && has "$ui_hang_text" 'Chrome 的 stderr 末尾：'; r=$?; [ $r = 0 ] || { echo "--hang rc=$ui_hang_rc py=$ui_hang_pyrc--"; tail -12 "$T/ui-hang.out"; }
    [ $r = 0 ]; ok "夹具不回时，报错带目标地址、拦截未回请求、夹具收信情况和 Chrome stderr 末尾" $?

    PATH="$ui_ndir:$PATH" bash "$H/scripts/fac" ui shots --list "$T/uifix/ui-tiny.json" --out "$T/out-only" --only home --commit abc123 >"$T/ui-only.out" 2>&1; ui_only_rc=$?
    python3 - "$T/out-only" <<'PY' >"$T/ui-only.pyout" 2>&1
import json, os, sys
entries = json.load(open(os.path.join(sys.argv[1], 'manifest.json'), encoding='utf-8'))
assert len(entries) == 1 and entries[0]['page'] == 'home' and entries[0]['file'] and not entries[0]['error']
PY
    ui_only_pyrc=$?
    [ "$ui_only_rc" = 0 ] && [ "$ui_only_pyrc" = 0 ] && has "$(cat "$T/ui-only.out")" '总结：1 张成，0 张坏'; ok "--only 只截点名的页，全成时退出 0" $?

    mkdir -p "$T/ui-copy"
    cp "$H/scripts/ui/shots.mjs" "$H/scripts/ui/cdp.mjs" "$T/ui-copy/"
    cat > "$T/ui-copy/measure.js" <<'EOF'
return [{
  kind: 'tap-size', selector: '#open-detail', text: document.body.innerText,
  box: [0, 0, 10, 10], detail: 'probe', level: '改善'
}];
EOF
    "$UI_NODE" "$T/ui-copy/shots.mjs" --list "$T/uifix/ui-slow.json" --out "$T/out-measure" --commit abc123 >"$T/ui-measure.out" 2>&1; ui_measure_rc=$?
    python3 - "$T/out-measure" <<'PY' >"$T/ui-measure.pyout" 2>&1
import json, os, sys
rows = json.load(open(os.path.join(sys.argv[1], 'measure.json'), encoding='utf-8'))
assert len(rows) == 1 and rows[0]['kind'] == 'tap-size' and 'SLOW_READY' in rows[0]['text']
assert rows[0]['page'] == 'home' and rows[0]['state'] == 'slow' and rows[0]['width'] == 390
man = json.load(open(os.path.join(sys.argv[1], 'manifest.json'), encoding='utf-8'))
assert 'measureError' not in man[0]
PY
    ui_measure_pyrc=$?
    [ "$ui_measure_rc" = 0 ] && [ "$ui_measure_pyrc" = 0 ]; ok "measure.js 在就注入执行，返回数组补上下文合进 measure.json；慢请求完了才截" $?

    cp -a "$T/ui-copy" "$T/ui-mut"
    python3 - "$T/ui-mut/shots.mjs" <<'PY'
import sys
p = sys.argv[1]
s = open(p, encoding='utf-8').read()
old = 'await waitNetworkIdle(rec);'
assert s.count(old) == 1
open(p, 'w', encoding='utf-8').write(s.replace(old, '/* mutant: no network wait */'))
PY
    "$UI_NODE" "$T/ui-mut/shots.mjs" --list "$T/uifix/ui-slow.json" --out "$T/out-mut" --commit abc123 >"$T/ui-mut.out" 2>&1; ui_mut_rc=$?
    python3 - "$T/out-measure" "$T/out-mut" <<'PY' >"$T/ui-mut.pyout" 2>&1
import json, os, sys
good = json.load(open(os.path.join(sys.argv[1], 'measure.json'), encoding='utf-8'))[0]['text']
mut = json.load(open(os.path.join(sys.argv[2], 'measure.json'), encoding='utf-8'))[0]['text']
assert 'SLOW_READY' in good
assert 'SLOW_READY' not in mut, mut
PY
    ui_mut_pyrc=$?
    [ "$ui_mut_rc" = 0 ] && [ "$ui_mut_pyrc" = 0 ]; ok "负向核对：把网络静下来的等待改没，慢页面检查就红（正向有 SLOW_READY、变体没有）" $?
  fi
  kill "$ui_spid" 2>/dev/null; wait "$ui_spid" 2>/dev/null || :
fi
