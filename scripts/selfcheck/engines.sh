echo "== 工人启动脚本（假命令、假上游，不联网）"
# 假 pi/zcode/devin：按 FAKE_MODE 演正常、超时、限流、额度、空报告、环境检查、转发检查。真命令、真密钥、真智能体都不用
EB="$T/engbin"; mkdir -p "$EB" "$T/wt-e" "$T/briefs"
cat > "$EB/fakecli" <<'ECLI'
#!/usr/bin/env bash
[ "${1:-}" = --help ] && { echo "${FAKE_HELP:-}"; exit 0; }
mode="${FAKE_MODE:-normal}"
case "$mode" in
  slow) sleep 5 ;;
  ratelimit) if [ ! -e "$FAKE_MARK" ]; then touch "$FAKE_MARK"; echo 'rate limit, try again' >&2; exit 9; fi ;;
  quota) echo 'exceeded your current quota, retry after 2 seconds' >&2; exit 9 ;;
  empty) exit 0 ;;
  envtest)
    printf 'token=%s runtoken=%s sandbox=%s secret=%s key=%s\n' "${FAKE_API_TOKEN:-none}" "${FAC_RUN_TOKEN:-none}" "${FACENG_SANDBOXED:-?}" "$([ -e "$HOME/secret" ] && echo visible || echo hidden)" "$([ -r "$FAKE_KEY_PATH" ] && echo visible || echo hidden)"
    echo report; exit 0 ;;
  apitest)
    python3 - <<'PYAPI'
import os,sys,urllib.request,urllib.error,time
base=os.environ.get('FAKE_BASE','')
def post(model):
    r=urllib.request.Request(base+'/v1/chat',data=('{"model":"%s"}'%model).encode(),headers={'Content-Type':'application/json'})
    try: return urllib.request.urlopen(r,timeout=4).status
    except urllib.error.HTTPError as e: return e.code
    except Exception: return 999
print('free=%s paid=%s token=%s key=%s sandbox=%s' % (post('free-m'),post('paid-m'),os.environ.get('FAKE_TOKEN','none'),'visible' if os.path.exists(os.environ.get('FAKE_KEY_PATH','/none')) else 'hidden',os.environ.get('FACENG_SANDBOXED','?')))
time.sleep(float(os.environ.get('FAKE_WAIT','0')))
PYAPI
    echo report; exit 0 ;;
esac
echo "report-${0##*/}"
echo "cwd=$(basename "$PWD")"
echo "args=$*"
[ "${0##*/}" = pi ] && echo "input=$(cat)"
echo err >&2
exit "${FAKE_RC:-0}"
ECLI
chmod +x "$EB/fakecli"
for w in pi zcode devin; do cp "$EB/fakecli" "$EB/$w"; chmod +x "$EB/$w"; done
printf '# 任务\n' > "$T/brief.md"
ENGP="$EB:/usr/bin:/bin"
runpi() { env -i HOME="$HOME" PATH="$ENGP" ENGINE_SANDBOX=off FAKE_MODE="$1" FAKE_MARK="${FAKE_MARK:-}" ENGINE_RATE_WAIT=0 bash "$H/scripts/engines/pi" "$T/wt-e" "$T/brief.md" "$2" "${3:-20}" >"$2.callout" 2>"$2.callerr"; }
# 正常完成：三家都在工作树里跑、报告和错误分开、退出码原样带回
bads=""
for w in pi zcode devin; do mkdir -p "$T/o-$w"; env -i HOME="$HOME" PATH="$ENGP" ENGINE_SANDBOX=off bash "$H/scripts/engines/$w" "$T/wt-e" "$T/brief.md" "$T/o-$w" 20 >/dev/null 2>/dev/null; r=$?
  [ $r = 0 ] && grep -q "report-$w" "$T/o-$w/stdout.txt" && grep -q '^cwd=wt-e' "$T/o-$w/stdout.txt" && grep -q '^err' "$T/o-$w/stderr.txt" || bads="$bads$w(rc=$r) "; done
[ -z "$bads" ]; ok "假 pi/zcode/devin 正常完成：工作树、stdout/stderr、退出码都对${bads:+（${bads}）}" $?
# 超时：总时限封住，退出 124
mkdir -p "$T/o-timeout"; FAKE_MODE=slow runpi slow "$T/o-timeout" 1; a=$?; [ "$a" = 124 ]; ok "工人超时退出 124" $?
# 限流：第一次退 9，第二次在同一输出里成功，第一遍错误留 attempt1
mkdir -p "$T/o-rate"; : > "$T/rate.mark"; rm "$T/rate.mark"; FAKE_MARK="$T/rate.mark" runpi ratelimit "$T/o-rate" 20; a=$?; grep -q report-pi "$T/o-rate/stdout.txt" && grep -q 'rate limit' "$T/o-rate/stderr.attempt1"; b=$?; [ "$a$b" = 00 ]; ok "限流后接着跑：重跑成功，第一轮输出留档" $?
# 额度用完：cooldown 一行是未来的 epoch 和原因
mkdir -p "$T/o-quota"; runpi quota "$T/o-quota" 20; a=$?; read -r cu cw < "$T/o-quota/cooldown" 2>/dev/null; [ "$a" != 0 ] && [ "$cu" -gt "$(date +%s)" ] && [ -n "$cw" ]; ok "额度用完写 cooldown（恢复时刻和原因）" $?
# 自己退 0 但没出报告：按失败处理
mkdir -p "$T/o-empty"; runpi empty "$T/o-empty" 20; a=$?; [ "$a" = 41 ] && grep -q '没出报告' "$T/o-empty/stderr.txt"; ok "工人退 0 但没出报告按失败处理" $?
# 环境里的令牌不跟进去；git stash 被拦；真把 bwrap 从 PATH 里拿掉时退回直接跑、说一句没上沙箱
NB="$T/no-bwrap"; mkdir -p "$NB"; for c in bash env python3 sed git cat mkdir dirname readlink sleep wc date rm cp tr grep awk cut tail head chmod mktemp touch ls basename; do command -v "$c" >/dev/null 2>&1 && ln -s "$(command -v "$c")" "$NB/$c"; done
[ ! -e "$NB/bwrap" ] || rm "$NB/bwrap"
echo secret > "$HOME/secret"; mkdir -p "$T/o-env"
env -i HOME="$HOME" PATH="$NB:$EB" ENGINE_SANDBOX=auto FAKE_API_TOKEN=fake-token FAC_RUN_TOKEN=fac-run FAKE_MODE=envtest bash "$H/scripts/engines/pi" "$T/wt-e" "$T/brief.md" "$T/o-env" 20 >/dev/null 2>"$T/o-env.callerr"; a=$?
grep -q 'token=none' "$T/o-env/stdout.txt" && grep -q 'runtoken=fac-run' "$T/o-env/stdout.txt" && grep -q '没上沙箱' "$T/o-env.callerr"; b=$?
printf 'if git stash list >/dev/null 2>&1; then echo stash-ok; else echo stash-blocked; fi\necho report\n' > "$T/stashprobe"
env -i HOME="$HOME" PATH="$ENGP" ENGINE_SANDBOX=off bash "$H/scripts/engines/pi" --probe 'if git stash list >/dev/null 2>&1; then echo stash-ok; else echo stash-blocked; fi' > "$T/probe.out" 2>/dev/null; grep -q stash-blocked "$T/probe.out"; c=$?
[ "$a$b$c" = 000 ] || { echo "--envtest rc=$a$b$c--"; cat "$T/o-env.callerr" "$T/o-env.callout" 2>/dev/null; }
[ "$a$b$c" = 000 ]; ok "环境里的假令牌没跟进去；git stash 被拦；没有沙箱的退路有一句说明" $?
# --probe 和正式跑看到的环境一致：同在直接跑退路时 token、FACENG_SANDBOXED 一样
env -i HOME="$HOME" PATH="$ENGP" ENGINE_SANDBOX=off FAKE_API_TOKEN=fake-token bash "$H/scripts/engines/pi" --probe 'printf "token=%s sandbox=%s\n" "${FAKE_API_TOKEN:-none}" "${FACENG_SANDBOXED:-?}"' > "$T/probe.env" 2>/dev/null
grep -Eq '^token=none( .*)? sandbox=0' "$T/probe.env" && grep -Eq '^token=none( .*)? sandbox=0' "$T/o-env/stdout.txt"; ok "--probe 和正式跑看到的环境一致" $?
# 沙箱：真家目录里的假密钥读不到，配置盖住的文件读不到。机器 bwrap 起不了时跳过但照实说
mkdir -p "$T/o-sbox" "$T/hidden-dir"; echo cloud-token > "$T/hidden-dir/token"; mkdir -p "$HOME/.config/factory/engines.d"; printf 'ENGINE_HIDE=%s\n' "$T/hidden-dir/token" > "$HOME/.config/factory/engines.d/pi.env"
if bwrap --dev-bind / / -- true >/dev/null 2>&1; then
  env -i HOME="$HOME" PATH="$ENGP" FAKE_API_TOKEN=fake-token FAKE_MODE=envtest FAKE_KEY_PATH="$T/hidden-dir/token" bash "$H/scripts/engines/pi" "$T/wt-e" "$T/brief.md" "$T/o-sbox" 20 >/dev/null 2>/dev/null; a=$?
  grep -q 'token=none sandbox=1 secret=hidden key=hidden' "$T/o-sbox/stdout.txt"; b=$?
  [ "$a$b" = 00 ]; ok "沙箱里读不到家目录假密钥和配置盖住的路径，环境令牌也没进去" $?
else
  ok "跳过沙箱遮密钥：这台机器的 bwrap 起不了沙箱；macOS 退路已由上一组核" 0
fi
rm -f "$HOME/.config/factory/engines.d/pi.env"
# 笔记软链接：fac 造的笔记目录搬到输出目录，原路径成软链接
mkdir -p "$T/wt-e/_tmp/notes/notejob-pi" "$T/notejob/out-pi"; echo x > "$T/wt-e/_tmp/notes/notejob-pi/note.sh"
env -i HOME="$HOME" PATH="$ENGP" ENGINE_SANDBOX=off bash "$H/scripts/engines/pi" "$T/wt-e" "$T/brief.md" "$T/notejob/out-pi" 20 >/dev/null 2>/dev/null
[ -L "$T/wt-e/_tmp/notes/notejob-pi" ] && [ -f "$T/notejob/out-pi/notes/note.sh" ]; ok "笔记目录挂成输出目录的软链接" $?
rm -rf "$T/wt-e/_tmp"
# 转发：两条线路，第一条限流换第二条；白名单外型号不放行；密钥只在密钥文件里，不进日志、spec、命令行，也读不进沙箱
cat > "$T/upstream.py" <<'EUP'
import threading,sys
from http.server import BaseHTTPRequestHandler,ThreadingHTTPServer
log=sys.argv[1]
class H(BaseHTTPRequestHandler):
    def log_message(self,*a): pass
    def do_POST(self):
        n=int(self.headers.get('content-length') or 0); body=self.rfile.read(n)
        open(log,'a').write('port=%s auth=%s body=%s\n'%(self.server.server_port,self.headers.get('Authorization'),body.decode()))
        if getattr(self.server,'first',False):
            data=b''; self.send_response(429); self.send_header('Retry-After','1')
        else:
            data=b'{}'; self.send_response(200); self.send_header('Content-Type','application/json')
        self.send_header('Content-Length',str(len(data))); self.end_headers(); self.wfile.write(data)
s1=ThreadingHTTPServer(('127.0.0.1',0),H); s1.first=True; threading.Thread(target=s1.serve_forever,daemon=True).start()
s2=ThreadingHTTPServer(('127.0.0.1',0),H); threading.Thread(target=s2.serve_forever,daemon=True).start()
print(s1.server_address[1]); print(s2.server_address[1]); sys.stdout.flush(); threading.Event().wait()
EUP
python3 "$T/upstream.py" "$T/up.log" > "$T/ports" 2>"$T/up.err" & upid=$!
i=0; while [ "$(wc -l < "$T/ports" 2>/dev/null | tr -d ' ')" -lt 2 ] && [ $i -lt 300 ] && kill -0 "$upid" 2>/dev/null; do sleep 0.1; i=$((i+1)); done
[ "$(wc -l < "$T/ports" 2>/dev/null | tr -d ' ')" -ge 2 ] || echo "  假上游没起来：$(tail -5 "$T/up.err" 2>/dev/null | tr '\n' ' ')" >&2
p1=$(sed -n 1p "$T/ports"); p2=$(sed -n 2p "$T/ports")
echo key-one > "$T/key1"; echo key-two > "$T/key2"; mkdir -p "$HOME/.config/factory/engines.d" "$T/o-relay"
cat > "$HOME/.config/factory/engines.d/pi.env" <<ECFG
ENGINE_BASE_ENV=FAKE_BASE
ENGINE_TOKEN_ENV=FAKE_TOKEN
ENGINE_MODEL=free-m
ENGINE_MODELS=free-m
ENGINE_RATE_WAIT=0
ENGINE_LINE=one|http://127.0.0.1:$p1|$T/key1
ENGINE_LINE=two|http://127.0.0.1:$p2|$T/key2
ECFG
env -i HOME="$HOME" PATH="$ENGP" FAKE_MODE=apitest FAKE_KEY_PATH="$T/key1" FAKE_WAIT=1 bash "$H/scripts/engines/pi" "$T/wt-e" "$T/brief.md" "$T/o-relay" 20 >/dev/null 2>"$T/relay.callerr" & rp=$!
i=0; while [ ! -s "$T/o-relay/tmp/relay.pid" ] && [ $i -lt 300 ] && kill -0 "$rp" 2>/dev/null; do sleep 0.1; i=$((i+1)); done
relpid=$(cat "$T/o-relay/tmp/relay.pid" 2>/dev/null); ps -o command= -p "$relpid" 2>/dev/null > "$T/relay.cmd"; wait "$rp"; rr=$?
grep -q 'free=200 paid=403' "$T/o-relay/stdout.txt"; a1=$?
grep -q 'auth=Bearer key-one' "$T/up.log" && grep -q 'auth=Bearer key-two' "$T/up.log"; a2=$?
! grep -q 'key-one\|key-two' "$T/o-relay/relay.log" && ! grep -q 'key-one\|key-two' "$T/relay.cmd" && ! grep -q 'key-one\|key-two' "$T/o-relay/tmp/relay.spec"; a3=$?
if grep -q 'sandbox=1' "$T/o-relay/stdout.txt"; then grep -q 'key=hidden' "$T/o-relay/stdout.txt"; a4=$?; else grep -q 'key=visible\|key=hidden' "$T/o-relay/stdout.txt"; a4=$?; fi
[ "$rr$a1$a2$a3$a4" = 00000 ] || { echo "--relay debug rr=$rr a=$a1$a2$a3$a4--"; cat "$T/o-relay/stdout.txt" 2>/dev/null; echo --up; cat "$T/up.log" 2>/dev/null; echo --call; cat "$T/relay.callerr" 2>/dev/null; echo --log; cat "$T/o-relay/relay.log" 2>/dev/null; echo --cmd; cat "$T/relay.cmd" 2>/dev/null; }
[ "$rr$a1$a2$a3$a4" = 00000 ]; ok "转发换线、白名单外型号不放行；真密钥不进沙箱、日志、spec 或命令行" $?
# 白名单配错：没配型号、或型号不在白名单，工人不启动
mkdir -p "$T/o-badcfg"; sed 's/^ENGINE_MODEL=free-m$/ENGINE_MODEL=paid-m/' "$HOME/.config/factory/engines.d/pi.env" > "$T/bad.env"; cp "$T/bad.env" "$HOME/.config/factory/engines.d/pi.env"
env -i HOME="$HOME" PATH="$ENGP" bash "$H/scripts/engines/pi" "$T/wt-e" "$T/brief.md" "$T/o-badcfg" 20 >/dev/null 2>"$T/bad.err"; a=$?
[ "$a" != 0 ] && grep -q '不在白名单' "$T/bad.err" && [ ! -e "$T/o-badcfg/stdout.txt" ]; ok "型号白名单配错就不启动" $?
rm -f "$HOME/.config/factory/engines.d/pi.env"; kill "$upid" 2>/dev/null; wait "$upid" 2>/dev/null
# 变体：软链接加几行配置就是另一个名字，不抄脚本；配置里的型号进到命令参数
mkdir -p "$T/o-var"; ln -s "$H/scripts/engines/pi" "$EN/pi-free"; mkdir -p "$HOME/.config/factory/engines.d"; printf 'ENGINE_MODEL=free-m\nENGINE_SANDBOX=off\n' > "$HOME/.config/factory/engines.d/pi-free.env"
env -i HOME="$HOME" PATH="$ENGP" bash "$EN/pi-free" "$T/wt-e" "$T/brief.md" "$T/o-var" 20 >/dev/null 2>/dev/null; a=$?
[ "$a" = 0 ] && grep -q -- '--model free-m' "$T/o-var/stdout.txt"; ok "同一个命令用软链接加几行配置当另一个名字" $?
rm -f "$EN/pi-free" "$HOME/.config/factory/engines.d/pi-free.env"
# 自定义命令前缀：本机企业包装这类接法不进仓库，配置给在命令前面
mkdir -p "$T/o-prefix"; cat > "$T/prefix" <<'EPR'
#!/usr/bin/env bash
echo prefix-ran >> "$FAKE_PREFIX_LOG"
exec "$@"
EPR
chmod +x "$T/prefix"; mkdir -p "$HOME/.config/factory/engines.d"; printf 'ENGINE_CMD_PREFIX=%s
ENGINE_SANDBOX=off
' "$T/prefix" > "$HOME/.config/factory/engines.d/pi.env"
FAKE_PREFIX_LOG="$T/prefix.log"; export FAKE_PREFIX_LOG
env -i HOME="$HOME" PATH="$ENGP" FAKE_PREFIX_LOG="$T/prefix.log" bash "$H/scripts/engines/pi" "$T/wt-e" "$T/brief.md" "$T/o-prefix" 20 >/dev/null 2>/dev/null; a=$?
[ "$a" = 0 ] && grep -q prefix-ran "$T/prefix.log" && grep -q report-pi "$T/o-prefix/stdout.txt"; ok "自定义命令前缀由本机配置给" $?
rm -f "$HOME/.config/factory/engines.d/pi.env"
