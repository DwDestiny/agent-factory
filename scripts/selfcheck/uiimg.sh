echo "== 生图和来源"
# 生图转发和来源表：假上游只记“密钥对不对”的布尔值，不记密钥；假密钥只进密钥文件，不进环境、命令行、输出和日志。
IMGKEY="fk-selfcheck-0123456789abcdef"
printf '%s' "$IMGKEY" > "$T/imgkey"; chmod 600 "$T/imgkey"
IMGKEYSHA="$(python3 - "$T/imgkey" <<'PY'
import hashlib,sys
print(hashlib.sha256(open(sys.argv[1],'rb').read().strip()).hexdigest())
PY
)"
mkdir -p _tmp/factory/imgplan
cat > _tmp/factory/imgplan/brief.md <<'E'
# 生图调度测试
资源：cpu=0.1 mem=0.1。
需要：生图
E
printf 'far host far\n' > "$HOME/.config/factory/places"
python3 - "$H/scripts" <<'PY'
import sys,time
sys.path.insert(0,sys.argv[1]); import places
now=time.time()
st={"os":"linux","arch":"x86_64","cpu":"4","memtot":"8","python3":"ok","node":"no","claude":"no"}
dy={"memfree":"8","diskfree":"40","inodefree":"80","steal":"0","loadfree":"4","net":"no","yieldfree":"ok","cli.devin":"yes"}
places.write_cache("far",{"state":"ok","ts":now,"static":st,"static_ts":now,"dynamic":dy,"dynamic_ts":now},conn="far",typ="host")
PY
bash "$F" plan imgplan enga > "$T/plan-noimg.out" 2>&1; pno=$?
python3 - "$T/plan-noimg.out" <<'PY' > "$T/plan-noimg.sum"
import sys
x=open(sys.argv[1],encoding='utf-8').read()
print('needimage=%s farreason=%s localreason=%s' % ('yes' if '、生图' in x else 'no','yes' if 'far：' in x and '没有生图' in x else 'no','yes' if '本机：' in x and '没有生图' in x else 'no'))
PY
[ "$pno" -ne 0 ] && [ "$(cat "$T/plan-noimg.sum")" = "needimage=yes farreason=yes localreason=yes" ]; ok "需要：生图被认成能力不是构建工具；没配的场所写明“没有生图”（不是调度程序失败）" $?

cat > "$T/imgup.py" <<'E'
import base64,json,os
from http.server import BaseHTTPRequestHandler,HTTPServer
class H(BaseHTTPRequestHandler):
    def log_message(self,*args): return
    def do_POST(self):
        n=int(self.headers.get('Content-Length','0') or 0); body=self.rfile.read(n)
        key=open(os.environ['IMGUP_KEY_FILE'],'rb').read().strip().decode('utf-8')
        rec={'path':self.path,'auth_ok':self.headers.get('Authorization')=='Bearer '+key,'ctype':self.headers.get('Content-Type','').split(';')[0]}
        try:
            payload=json.loads(body.decode('utf-8'))
            rec['model']=payload.get('model'); rec['n']=payload.get('n'); rec['size']=payload.get('size')
        except Exception:
            pass
        with open(os.environ['IMGUP_HITS'],'a',encoding='utf-8') as f: f.write(json.dumps(rec,sort_keys=True)+'\n')
        mode=''
        try: mode=open(os.environ['IMGUP_MODE'],encoding='utf-8').read().strip()
        except OSError: pass
        flag=os.environ['IMGUP_MODE']+'.done'
        if mode=='429once' and not os.path.exists(flag):
            open(flag,'w').write('x')
            data=json.dumps({'error':'rate limited'}).encode()
            self.send_response(429); self.send_header('Retry-After','0'); self.send_header('Content-Type','application/json'); self.send_header('Content-Length',str(len(data))); self.end_headers(); self.wfile.write(data); return
        data=json.dumps({'data':[{'b64_json':base64.b64encode(('img-'+str(os.getpid())+'-'+str(len(body))).encode()).decode()}]}).encode()
        self.send_response(200); self.send_header('Content-Type','application/json'); self.send_header('Content-Length',str(len(data))); self.end_headers(); self.wfile.write(data)
srv=HTTPServer(('127.0.0.1',0),H)
open(os.environ['IMGUP_PORT'],'w').write(str(srv.server_address[1]))
srv.serve_forever()
E
: > "$T/up.hits"; : > "$T/up.mode"
IMGUP_PORT="$T/up.port" IMGUP_HITS="$T/up.hits" IMGUP_MODE="$T/up.mode" IMGUP_KEY_FILE="$T/imgkey" python3 "$T/imgup.py" >"$T/up.log" 2>&1 & upid=$!
upport=""; ir=0
while [ "$ir" -lt 300 ]; do
  upport="$(cat "$T/up.port" 2>/dev/null | tr -d '[:space:]')"
  case "$upport" in ''|*[!0-9]*) upport="";; *) break;; esac
  kill -0 "$upid" 2>/dev/null || break
  ir=$((ir+1)); sleep 0.1
done
[ -n "$upport" ] || echo "  假上游没起来：$(tail -5 "$T/up.log" 2>/dev/null | tr '\n' ' ')" >&2
cat > "$HOME/.config/factory/image.env" <<E
UPSTREAM=http://127.0.0.1:$upport
KEY_FILE=$T/imgkey
MODELS=img-test,img-alt
SOFT_LIMIT=99
HARD_LIMIT=99
E
rm -rf "$HOME/.config/factory/probe"
python3 - "$H/scripts" <<'PYCACHE'
import sys,time
sys.path.insert(0,sys.argv[1]); import places
now=time.time()
st={"os":"linux","arch":"x86_64","cpu":"4","memtot":"8","python3":"ok","node":"no","claude":"no"}
dy={"memfree":"8","diskfree":"40","inodefree":"80","steal":"0","loadfree":"4","net":"no","yieldfree":"ok","cli.devin":"yes"}
places.write_cache("far",{"state":"ok","ts":now,"static":st,"static_ts":now,"dynamic":dy,"dynamic_ts":now},conn="far",typ="host")
PYCACHE
bash "$F" plan imgplan enga > "$T/plan-img.out" 2>&1; pimg=$?
python3 - "$T/plan-img.out" <<'PY' > "$T/plan-img.sum"
import sys
x=open(sys.argv[1],encoding='utf-8').read()
print('local=%s far=%s' % ('yes' if '决定：local' in x else 'no','yes' if 'far：' in x and '没有生图' in x else 'no'))
PY
[ "$pimg" = 0 ] && [ "$(cat "$T/plan-img.sum")" = "local=yes far=yes" ]; ok "配了 image.env 的主控机能放生图活；没配的远程仍写“没有生图”" $?

start_relay() {   # 参数：脚本、账、日志。fd7 是父进程拿着的写端；它一关，relay 的 stdin 见 EOF 就退
  local script="$1" ledger="$2" log="$3" ctl=""
  ctl="$T/ctl.$RANDOM.$RANDOM"; mkfifo "$ctl" || return 1
  ( exec 7>&-; env FAC_IMG_TOKEN=imgtok FAC_IMG_LEDGER="$ledger" python3 "$script" <"$ctl" >"$log" 2>&1 ) & RELAY_PID=$!
  exec 7>"$ctl" || { kill "$RELAY_PID" 2>/dev/null; rm -f "$ctl"; return 1; }
  RELAY_URL=""; ir=0
  while [ "$ir" -lt 300 ]; do
    RELAY_URL="$(sed -n 's/^FAC_IMG_URL=//p' "$log" 2>/dev/null | head -1)"
    [ -n "$RELAY_URL" ] && break
    kill -0 "$RELAY_PID" 2>/dev/null || break
    ir=$((ir+1)); sleep 0.1
  done
  RELAY_FIFO="$ctl"; export RELAY_URL RELAY_PID RELAY_FIFO
  [ -n "$RELAY_URL" ] || echo "  转发进程没起来：$(tail -5 "$log" 2>/dev/null | tr '\n' ' ')" >&2
  [ -n "$RELAY_URL" ]
}
stop_relay() {
  exec 7>&-
  [ -z "${RELAY_PID:-}" ] || { for ir in $(seq 1 40); do kill -0 "$RELAY_PID" 2>/dev/null || break; sleep 0.05; done; wait "$RELAY_PID" 2>/dev/null || :; }
  [ -z "${RELAY_FIFO:-}" ] || rm -f "$RELAY_FIFO"
  RELAY_PID=""; RELAY_FIFO=""
}
# 整链：假上游 ← 沙箱外转发 ← img.py；密钥只由转发进程从文件读
start_relay "$H/scripts/ui/image-relay.py" "$T/job-images.jsonl" "$T/relay.log"; rr=$?
FAC_IMG_URL="$RELAY_URL" FAC_IMG_TOKEN=imgtok FAC_IMG_SOURCE_ROOT="$T" python3 "$H/scripts/ui/img.py" gen --prompt '一只蓝色小鸟' --out "$T/assets/a.png" --size 1024x1024 >"$T/img.out" 2>"$T/img.err"; grc=$?
python3 - "$T/up.hits" "$T/job-images.jsonl" "$T/assets/SOURCES.tsv" <<'PY' > "$T/chain.sum"
import json,sys,os
hits=[json.loads(x) for x in open(sys.argv[1],encoding='utf-8') if x.strip()]
rows=[json.loads(x) for x in open(sys.argv[2],encoding='utf-8') if x.strip()]
src=open(sys.argv[3],encoding='utf-8').read() if os.path.exists(sys.argv[3]) else ''
h=hits[-1] if hits else {}; r=rows[-1] if rows else {}
need=['t','purpose','prompt','model','size','hash','duration_s']
print('hit=%s auth=%s model=%s ledger=%s src=%s' % (h.get('path'),h.get('auth_ok'),h.get('model'),'yes' if all(k in r for k in need) and r.get('model')=='img-test' else 'no','yes' if 'assets/a.png\tgenerated\timg-test\tgenerated\t' in src else 'no'))
PY
[ "$rr" = 0 ] && [ "$grc" = 0 ] && [ -s "$T/assets/a.png" ] && [ "$(cat "$T/chain.sum")" = "hit=/v1/images/generations auth=True model=img-test ledger=yes src=yes" ]; ok "生图整链：默认型号、真密钥只到上游、账和 sources 行都写好" $?
python3 "$H/scripts/ui/sources.py" "$T" > "$T/src.out" 2>&1; srcrc=$?
[ "$srcrc" = 0 ] && grep -q '^来源表齐：' "$T/src.out"; ok "img.py 自动写好的来源行过 sources.py" $?
python3 - "$RELAY_PID" "$T/imgkey" <<'PY' > "$T/procscan.sum"
import os,subprocess,sys
pid=sys.argv[1]; key=open(sys.argv[2],'rb').read().strip()
def scan():
    if os.path.isdir('/proc'):
        try:
            env=open('/proc/%s/environ'%pid,'rb').read()
            cmd=open('/proc/%s/cmdline'%pid,'rb').read()
            return env,cmd
        except OSError: return b'',b''
    try:
        env=subprocess.check_output(['ps','eww','-p',pid],stderr=subprocess.DEVNULL)
    except Exception: env=b''
    try:
        cmd=subprocess.check_output(['ps','-p',pid,'-o','command='],stderr=subprocess.DEVNULL)
    except Exception: cmd=b''
    return env,cmd
env,cmd=scan()
print('envkey=%s argskey=%s' % ('yes' if key and key in env else 'no','yes' if key and key in cmd else 'no'))
PY
python3 - "$T/imgkey" "$T/relay.log" "$T/img.out" "$T/img.err" "$T/up.log" <<'PY' > "$T/logscan.sum"
import sys,os
key=open(sys.argv[1],'rb').read().strip(); bad=[]
for p in sys.argv[2:]:
    try:
        if key and key in open(p,'rb').read(): bad.append(os.path.basename(p))
    except OSError: pass
print('logkey=' + ('yes' if bad else 'no'))
PY
[ "$(cat "$T/procscan.sum")" = "envkey=no argskey=no" ] && [ "$(cat "$T/logscan.sum")" = "logkey=no" ]; ok "假密钥不在转发进程环境、进程参数、输出和日志里" $?
# 令牌、路径、型号：三样不对都拒，到不了上游
before=$(wc -l < "$T/up.hits" | tr -d ' ')
FAC_IMG_URL="$RELAY_URL" FAC_IMG_TOKEN=wrong python3 "$H/scripts/ui/img.py" gen --prompt 'x' --out "$T/assets/wrong.png" >"$T/wtok.out" 2>"$T/wtok.err"; wrc=$?
cat > "$T/imgpost.py" <<'E'
import json,sys,urllib.request,urllib.error
url,token,path,payloadfile=sys.argv[1:5]
payload=open(payloadfile,'rb').read()
req=urllib.request.Request(url.rstrip('/')+path,data=payload,headers={'Content-Type':'application/json','Authorization':'Bearer '+token},method='POST')
try:
    with urllib.request.urlopen(req,timeout=5) as r: st=r.status; body=r.read()
except urllib.error.HTTPError as e: st=e.code; body=e.read()
except Exception: st=0; body=b''
try: msg=json.loads(body.decode()).get('error','')
except Exception: msg=''
print(str(st)+' '+str(msg))
E
python3 - <<'PY' > "$T/payload.json"
import json
print(json.dumps({'prompt':'测试','model':'not-allowed','size':'1024x1024'}))
PY
pbad="$(python3 "$T/imgpost.py" "$RELAY_URL" imgtok /v1/models "$T/payload.json")"
mbad="$(python3 "$T/imgpost.py" "$RELAY_URL" imgtok /gen "$T/payload.json")"
after=$(wc -l < "$T/up.hits" | tr -d ' ')
[ "$wrc" -ne 0 ] && grep -q '令牌不对' "$T/wtok.err" && [ "${pbad%% *}" = 404 ] && [ "${mbad%% *}" = 403 ] && [ "$before" = "$after" ]; ok "令牌不对、路径不对、型号不在配置里都拒，且不碰上游（${pbad%% *}/${mbad%% *}）" $?
# 客户端先拦三类提示词；绕过客户端直接打转发，转发也拦并说类别
for kind in path mail secret; do
  case "$kind" in path) pr='照 /home/example/in.png 画'; want='本机路径';; mail) pr='发给 test@example.invalid 看'; want='邮箱';; secret) pr='写上 sk-test-abcdef0123456789abcdef'; want='像密钥的串';; esac
  FAC_IMG_URL="$RELAY_URL" FAC_IMG_TOKEN=imgtok python3 "$H/scripts/ui/img.py" gen --prompt "$pr" --out "$T/assets/bad.png" >/dev/null 2>"$T/pr.$kind.err"; echo "$?:$(grep -o "$want" "$T/pr.$kind.err" | head -1)"
done > "$T/prompt-client.sum"
python3 - <<'PY' > "$T/payload-bad.json"
import json
print(json.dumps({'prompt':'画 /home/example/in.png','size':'1024x1024'}))
PY
prelay="$(python3 "$T/imgpost.py" "$RELAY_URL" imgtok /gen "$T/payload-bad.json")"
[ "$(cat "$T/prompt-client.sum")" = "2:本机路径
2:邮箱
2:像密钥的串" ] && [ "${prelay%% *}" = 400 ] && case "$prelay" in *本机路径*) true;; *) false;; esac; ok "提示词里的本机路径、邮箱、像密钥的串：客户端和转发进程都拦并说类别" $?
# 上游限流：客户端自动等再试；改图走 edits，multipart 到上游
printf '429once' > "$T/up.mode"; rm -f "$T/up.mode.done"
FAC_IMG_URL="$RELAY_URL" FAC_IMG_TOKEN=imgtok FAC_IMG_SOURCE_ROOT="$T" python3 "$H/scripts/ui/img.py" gen --prompt '限流后成功' --out "$T/assets/rate.png" >"$T/rate.out" 2>"$T/rate.err"; rrc=$?
printf '' > "$T/up.mode"
FAC_IMG_URL="$RELAY_URL" FAC_IMG_TOKEN=imgtok FAC_IMG_SOURCE_ROOT="$T" python3 "$H/scripts/ui/img.py" edit --prompt '把背景换成蓝色' --out "$T/assets/edit.png" --ref "$T/assets/a.png" >"$T/edit.out" 2>"$T/edit.err"; erc=$?
python3 - "$T/up.hits" <<'PY' > "$T/re.sum"
import json,sys
hits=[json.loads(x) for x in open(sys.argv[1],encoding='utf-8') if x.strip()]
print('edit=%s ctype=%s hits=%d' % ('yes' if any(h.get('path')=='/v1/images/edits' for h in hits) else 'no',next((h.get('ctype') for h in hits if h.get('path')=='/v1/images/edits'),'-'),len(hits)))
PY
[ "$rrc" = 0 ] && grep -q '限流' "$T/rate.err" && [ "$erc" = 0 ] && [ "$(cat "$T/re.sum")" = "edit=yes ctype=multipart/form-data hits=4" ]; ok "限流自动等再试；改图只走 edits，参考图按 multipart 送上游" $?
# 负向核对：同一份实现改成不验令牌， wrong token 就会被放过去——上面“令牌不对”那条不是空测
sed 's/if not hmac.compare_digest(supplied, self.server.token):/if False:/' "$H/scripts/ui/image-relay.py" > "$T/relay-bad.py"
stop_relay
start_relay "$T/relay-bad.py" "$T/bad-images.jsonl" "$T/relay-bad.log" && FAC_IMG_URL="$RELAY_URL" FAC_IMG_TOKEN=wrong python3 "$H/scripts/ui/img.py" gen --prompt 'x' --out "$T/assets/badrelay.png" >/dev/null 2>&1; brc=$?
stop_relay
[ "$brc" = 0 ]; ok "负向核对：把转发的令牌核对改坏， wrong token 就会放行（证明上面的拒绝用例会红）" $?
# 额度：软额度超了照生但提醒，硬额度才拒；缺省 12/36，两个数都能配
cat > "$HOME/.config/factory/image.env" <<E
UPSTREAM=http://127.0.0.1:$upport
KEY_FILE=$T/imgkey
MODELS=img-test
SOFT_LIMIT=2
HARD_LIMIT=3
E
mkdir -p "$T/quota"
start_relay "$H/scripts/ui/image-relay.py" "$T/quota/images.jsonl" "$T/relay-quota.log" && {
  for qn in 1 2 3 4; do FAC_IMG_URL="$RELAY_URL" FAC_IMG_TOKEN=imgtok FAC_IMG_SOURCE_ROOT="$T/quota" python3 "$H/scripts/ui/img.py" gen --prompt "额度$qn" --out "$T/quota/$qn.png" >/dev/null 2>"$T/q$qn.err"; echo $?; done
} > "$T/quota.rcs"
stop_relay
python3 - "$T/quota/images.jsonl" <<'PY' > "$T/quota.sum"
import json,sys
rows=[json.loads(x) for x in open(sys.argv[1],encoding='utf-8') if x.strip()]
print('rows=%d over=%s' % (len(rows),'yes' if rows and rows[-1].get('over_soft') is True else 'no'))
PY
qrcs="$(tr '\n' ',' < "$T/quota.rcs")"
[ "$qrcs" = "0,0,0,1," ] && grep -q '超过软额度 2 张；报告里写理由' "$T/q3.err" && grep -q '硬上限 3 张' "$T/q4.err" && [ "$(cat "$T/quota.sum")" = "rows=3 over=yes" ]; ok "按活记账和额度：超软额度照生、记账并提醒写理由，到 3 倍硬上限才拒" $?
python3 - "$H/scripts/ui/image-relay.py" "$T/imgkey" "$upport" <<'PY' > "$T/default-quota.sum"
import importlib.util,os,sys,tempfile
spec=importlib.util.spec_from_file_location('relay',sys.argv[1]); m=importlib.util.module_from_spec(spec); spec.loader.exec_module(m)
d=tempfile.mkdtemp(); os.makedirs(os.path.join(d,'factory'))
cfg=os.path.join(d,'factory','image.env')
open(cfg,'w').write('UPSTREAM=http://127.0.0.1:%s\nKEY_FILE=%s\nMODELS=m\n' % (sys.argv[3],sys.argv[2]))
os.environ['FAC_IMAGE_ENV']=cfg
c=m.load_config()
print('soft=%s hard=%s' % (c.get('soft'),c.get('hard')))
PY
[ "$(cat "$T/default-quota.sum")" = "soft=12 hard=36" ]; ok "额度缺省每件 12 张、3 倍 36 张；image.env 里两个数都能改" $?
# 标准输入关了就退：启动后关掉写端，进程自己没了
start_relay "$H/scripts/ui/image-relay.py" "$T/stdin-images.jsonl" "$T/relay-stdin.log"; sr=$?
spid="$RELAY_PID"; stop_relay
kill -0 "$spid" 2>/dev/null; salive=$?
[ "$sr" = 0 ] && [ "$salive" -ne 0 ]; ok "转发的标准输入关了就退，不留孤儿进程" $?
# 没配置：说这台机器没有生图，退出 0、错误输出为空
mkdir -p "$T/nohome"
( HOME="$T/nohome" XDG_CONFIG_HOME= FAC_HOME= env -u FAC_IMAGE_ENV python3 "$H/scripts/ui/image-relay.py" </dev/null >"$T/nocfg.out" 2>"$T/nocfg.err" ); nrc=$?
[ "$nrc" = 0 ] && [ "$(cat "$T/nocfg.out")" = "这台机器没有生图" ] && [ ! -s "$T/nocfg.err" ]; ok "这台机器没配生图时只说“这台机器没有生图”，不当错误" $?
# fac run 整链：派工起转发、工人只拿地址令牌、收工关掉；沙箱环境没有密钥
cat > "$EN/imgw" <<'E'
#!/usr/bin/env bash
wt="$1"; out="$3"
python3 - "$out/keyenv" <<'PY'
import hashlib,os,sys
want=os.environ.get('IMG_KEY_SHA','')
leak=any(v and hashlib.sha256(v.encode('utf-8','surrogateescape')).hexdigest()==want for v in os.environ.values())
open(sys.argv[1],'w').write('yes' if leak else 'no')
PY
rc=0
if [ -z "${FAC_IMG_URL:-}" ] || [ -z "${FAC_IMG_TOKEN:-}" ] || [ -z "${FAC_IMG_SOURCE_ROOT:-}" ]; then rc=41
else python3 "$IMG_CLIENT" gen --prompt '集成测试小图' --out "$wt/assets/integration.png" > "$out/img.out" 2> "$out/img.err" || rc=$?; fi
printf 'url=%s token=%s root=%s img_rc=%s\n' "${FAC_IMG_URL:+yes}" "${FAC_IMG_TOKEN:+yes}" "${FAC_IMG_SOURCE_ROOT:+yes}" "$rc" > "$out/stdout.txt"
echo "$rc" > "$out/rc"; exit "$rc"
E
chmod +x "$EN/imgw"
cat > "$HOME/.config/factory/image.env" <<E
UPSTREAM=http://127.0.0.1:$upport
KEY_FILE=$T/imgkey
MODELS=img-test
SOFT_LIMIT=10
HARD_LIMIT=30
E
mkdir -p _tmp/factory/imgjob
cat > _tmp/factory/imgjob/brief.md <<'E'
# 生图派工测试
资源：cpu=0.1 mem=0.1。
需要：生图
E
IMG_CLIENT="$H/scripts/ui/img.py" IMG_KEY_SHA="$IMGKEYSHA" FAC_ENGINES=imgw FAC_NO_GOAL=自检 FAC_FACTORY_MISMATCH=自检 FAC_LOCAL_RUN=on bash "$F" run imgw imgjob "$PWD" 90 作者 >"$T/facrun.out" 2>"$T/facrun.err"; frc=$?
python3 - "_tmp/factory/imgjob/images.jsonl" <<'PY' > "$T/afterproc.sum"
import os,subprocess,sys
needle=os.path.abspath(sys.argv[1]).encode()
found=[]
if os.path.isdir('/proc'):
    for n in os.listdir('/proc'):
        if not n.isdigit(): continue
        try:
            env=open('/proc/%s/environ'%n,'rb').read(); st=open('/proc/%s/stat'%n,'rb').read()
            if needle in env and b'image-relay' in open('/proc/%s/cmdline'%n,'rb').read(): found.append(n)
        except OSError: pass
else:
    try: out=subprocess.check_output(['ps','eww'],stderr=subprocess.DEVNULL)
    except Exception: out=b''
    if needle in out and b'image-relay' in out: found.append('mac')
print('left=' + ('yes' if found else 'no'))
PY
python3 - "$T/imgkey" "$T/facrun.out" "$T/facrun.err" "_tmp/factory/imgjob/out-imgw/image-relay.log" "_tmp/factory/imgjob/out-imgw/stdout.txt" "_tmp/factory/imgjob/out-imgw/img.out" "_tmp/factory/imgjob/out-imgw/img.err" <<'PY' > "$T/facscan.sum"
import sys,os
key=open(sys.argv[1],'rb').read().strip(); bad=[]
for p in sys.argv[2:]:
    try:
        if key and key in open(p,'rb').read(): bad.append(os.path.basename(p))
    except OSError: pass
print('fackey=' + ('yes' if bad else 'no'))
PY
frcok=0
[ "$frc" = 0 ] && [ "$(cat _tmp/factory/imgjob/out-imgw/keyenv 2>/dev/null)" = no ] && [ -s assets/integration.png ] && [ -s _tmp/factory/imgjob/images.jsonl ] && grep -q 'url=yes token=yes root=yes img_rc=0' _tmp/factory/imgjob/out-imgw/stdout.txt && [ "$(cat "$T/afterproc.sum")" = "left=no" ] && [ "$(cat "$T/facscan.sum")" = "fackey=no" ] || frcok=1
frcdiag="frc=$frc keyenv=$(cat _tmp/factory/imgjob/out-imgw/keyenv 2>/dev/null) asset=$([ -s assets/integration.png ] && echo yes || echo no) ledger=$([ -s _tmp/factory/imgjob/images.jsonl ] && echo yes || echo no) stdout=$(cat _tmp/factory/imgjob/out-imgw/stdout.txt 2>/dev/null | tr '\n' ' ') proc=$(cat "$T/afterproc.sum" 2>/dev/null) scan=$(cat "$T/facscan.sum" 2>/dev/null) runtail=$(tail -2 "$T/facrun.err" 2>/dev/null | tr '\n' ' ' | cut -c1-160)"
ok "fac run：派工起转发、工人只拿地址令牌、密钥不进沙箱，收工转发跟着退（${frcdiag}）" "$frcok"
# sources.py 独立闸：缺行、哈希错、第三方没许可都列出来并退非 0；基线可带旧文件
SP="$T/srcprod"; mkdir -p "$SP/assets"; printf 'old' > "$SP/assets/old.png"; printf 'pic' > "$SP/assets/pic.png"
python3 "$H/scripts/ui/sources.py" "$SP" >"$T/src-miss.out" 2>&1; sm=$?
cat > "$SP/assets/SOURCES.tsv" <<'E'
file	source	model_or_url	license	hash
baseline	project	-	-	baseline
E
python3 "$H/scripts/ui/sources.py" "$SP" >"$T/src-base.out" 2>&1; sb=$?
rm -f "$SP/assets/SOURCES.tsv"
oldhash="$(python3 - "$SP/assets/old.png" <<'PY'
import hashlib,sys
print(hashlib.sha256(open(sys.argv[1],'rb').read()).hexdigest())
PY
)"
pichash="$(python3 - "$SP/assets/pic.png" <<'PY'
import hashlib,sys
print(hashlib.sha256(open(sys.argv[1],'rb').read()).hexdigest())
PY
)"
cat > "$SP/assets/SOURCES.tsv" <<E
file	source	model_or_url	license	hash
assets/old.png	project	-	-	0000
assets/pic.png	third-party	https://example.invalid/pic.png		$pichash
E
python3 "$H/scripts/ui/sources.py" "$SP" >"$T/src-bad.out" 2>&1; sbad=$?
cat > "$SP/assets/SOURCES.tsv" <<E
file	source	model_or_url	license	hash
assets/old.png	project	-	-	$oldhash
assets/pic.png	third-party	https://example.invalid/pic.png	MIT	$pichash
E
python3 "$H/scripts/ui/sources.py" "$SP" >"$T/src-good.out" 2>&1; sgood=$?
[ "$sm" -ne 0 ] && grep -q '缺这一行' "$T/src-miss.out" && [ "$sb" = 0 ] && [ "$sbad" -ne 0 ] && grep -q '哈希对不上' "$T/src-bad.out" && grep -q '第三方来源没写许可' "$T/src-bad.out" && [ "$sgood" = 0 ]; ok "sources.py：缺行、哈希错、第三方没许可都拦；项目旧文件可用一条基线带过" $?
cat > "$SP/assets/SOURCES.tsv" <<E
file	source	model_or_url	license	hash
assets/old.png	project	-	-	0000
assets/pic.png	third-party	https://example.invalid/pic.png	MIT	$pichash
E
cp "$H/scripts/ui/sources.py" "$T/sources-bad.py"
python3 - "$T/sources-bad.py" <<'PY'
import sys
p=sys.argv[1]; x=open(p,encoding='utf-8').read(); x=x.replace('if want != got:', 'if False:')
open(p,'w',encoding='utf-8').write(x)
PY
python3 "$T/sources-bad.py" "$SP" >/dev/null 2>&1; nsrc=$?
python3 "$H/scripts/ui/sources.py" "$SP" >/dev/null 2>&1; orc=$?
[ "$nsrc" = 0 ] && [ "$orc" -ne 0 ]; ok "sources.py 负向核对：把哈希比对改坏，哈希错误就会被放过（证明上面的用例会红）" $?
kill "$upid" 2>/dev/null; wait "$upid" 2>/dev/null || :
